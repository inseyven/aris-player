// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// The box office: a checkout, its code once paid, a code played, a purchase
// found again, and how far people watch (to sum up at night).
//
//   POST /estrenos/checkout {film, offer, tip, viewer}  → {session, url, test}
//   POST /estrenos/claim    {session}                   → {status, code, …}
//   POST /estrenos/redeem   {code}                      → {code, film, offer, …}
//   POST /estrenos/play     {film, code, viewer}        → {streams, start, until}
//   POST /estrenos/recover  {email, order}              → {purchases: […]}
//   POST /estrenos/events   {viewer, film, minute, finished}
//   GET  /pay                 Paddle's checkout (your default payment link)
//   GET  /pay/done?txn=…      where the buyer goes back to Aris
//   GET  /pay/test/<session>  a checkout without money (no Paddle set up yet)

import { addonId, film, studioName, currency } from './db.js';
import { externalId, internalId } from './addon.js';
import { muxReady, muxStreamUrl } from './mux.js';
import { paddleReady, paddleSandbox, paddleCheckout, paddleTransaction, paddleRefund } from './paddle.js';
import { offersOf, tipsOf, windowFor, check, untilOf, OFFER_NAMES } from './offers.js';
import { body, json, fail, html, token, code as newCode, normalizeCode, sha256, esc, money, day, origin } from './util.js';
import { page } from './page.js';

// what plays: your Mux film signed for a while, or its plain link
export async function playable(env, f, seconds) {
    if (f.video?.mux && muxReady(env))
        return [{ url: await muxStreamUrl(env, f.video.mux, seconds), title: f.title, name: studioName(env) }];
    if (f.video?.url) return [{ url: f.video.url, title: f.title, name: studioName(env) }];
    return [];
}

function viewerId(v) {
    const s = String(v || '');
    return /^[A-Za-z0-9_-]{8,64}$/.test(s) ? s : '';
}

export async function checkout(env, request) {
    const b = await body(request);
    const f = await film(env, await internalId(env, b.film));
    if (!f || !['on_sale', 'free'].includes(f.status) || f.sales?.stopped) return fail('not_on_sale', 404);
    const offer = offersOf(f).find((o) => o.id === b.offer && o.kind !== 'free');
    const tips = tipsOf(f);
    let tip = Math.round(Number(b.tip) || 0);
    if (tip < 0 || tip > 100000) return fail('bad_tip');
    if (tip > 0 && (!tips || tip < tips.minimum)) return fail('bad_tip');
    if (!offer && !(b.offer === 'tip' && tip > 0)) return fail('no_such_offer', 404);
    if (offer && !offer.onSale) return fail('not_yet', 409, { from: offer.from });
    const amount = offer ? offer.amount : 0;
    const cur = currency(env);
    const session = token(18);
    await env.DB.prepare(`INSERT INTO sessions (id, film, offer, amount, tip, currency, status, created)
        VALUES (?, ?, ?, ?, ?, ?, 'open', ?)`).bind(session, f.id, offer ? offer.id : 'tip', amount, tip, cur, Date.now()).run();

    if (!paddleReady(env))
        return json({ session, url: `${origin(request)}/pay/test/${session}`, test: true });

    try {
        const offerName = offer ? OFFER_NAMES[offer.kind] : 'Tip';
        const { txn, url } = await paddleCheckout(env, { session, film: f, offerName, amount: amount || tip, tip: offer ? tip : 0, currency: cur, studio: studioName(env) });
        await env.DB.prepare('UPDATE sessions SET txn = ? WHERE id = ?').bind(txn, session).run();
        return json({ session, url, test: paddleSandbox(env) });
    } catch (e) {
        await env.DB.prepare("UPDATE sessions SET status = 'failed' WHERE id = ?").bind(session).run();
        return fail('checkout_failed', 502, { message: String(e.message || e) });
    }
}

// a session paid: what Paddle left, the buyer's code (once, whoever says it first)
export async function finalize(env, session, paid) {
    const s = await env.DB.prepare('SELECT * FROM sessions WHERE id = ?').bind(session).first();
    if (!s || s.status === 'paid' || s.status === 'refused') return s;
    const f = await film(env, s.film);
    const emailHash = paid.email ? await sha256(paid.email.trim().toLowerCase()) : '';
    const excluded = (f?.sales?.exclude || []).includes((paid.country || '').toUpperCase());
    if (excluded && s.txn && !paid.test) {
        try { await paddleRefund(env, s.txn, 'Not sold in this country'); } catch { /* refunded by hand then */ }
        await env.DB.prepare("UPDATE sessions SET status = 'refused', paid = ?, country = ? WHERE id = ? AND status = 'open'")
            .bind(Date.now(), paid.country || '', session).run();
        return { ...s, status: 'refused' };
    }
    let c = null;
    if (s.offer !== 'tip') {
        c = newCode();
        const w = windowFor(f, s.offer);
        await env.DB.prepare(`INSERT INTO codes (code, film, offer, session, created, valid_from, valid_until, hours)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)`).bind(c, s.film, s.offer, session, Date.now(), w.valid_from, w.valid_until, w.hours).run();
    }
    const gross = paid.total || s.amount + s.tip;
    const r = await env.DB.prepare(`UPDATE sessions SET status = 'paid', code = ?, paid = ?, country = ?, email = ?, total = ?,
            tax = ?, fee = ?, earnings = ?, invoice = ?, test = ? WHERE id = ? AND status = 'open'`)
        .bind(c, Date.now(), (paid.country || '').toUpperCase(), emailHash, gross, paid.tax || 0, paid.fee || 0,
            paid.earnings || gross, paid.invoice || '', paid.test ? 1 : 0, session).run();
    if (!r.meta.changes && c) await env.DB.prepare('DELETE FROM codes WHERE code = ?').bind(c).run(); // someone was quicker
    return env.DB.prepare('SELECT * FROM sessions WHERE id = ?').bind(session).first();
}

// asks Paddle about a transaction (the notification may be on its way)
export async function settleTxn(env, txn) {
    const t = await paddleTransaction(env, txn);
    if (!t.session || !['completed', 'paid'].includes(t.status)) return null;
    return finalize(env, t.session, t);
}

async function codeInfo(env, row) {
    const f = await film(env, row.film);
    return {
        code: row.code,
        film: await externalId(env, row.film),
        title: f?.title || '',
        offer: row.offer,
        validFrom: row.valid_from || null,
        validUntil: untilOf(row),
        hours: row.hours || null,
        started: !!row.first_play,
        label: row.label || undefined,
    };
}

export async function claim(env, request) {
    const b = await body(request);
    let s = await env.DB.prepare('SELECT * FROM sessions WHERE id = ?').bind(String(b.session || '')).first();
    if (!s) return fail('no_such_session', 404);
    // pending a while: ask Paddle (once every 10 s at most)
    if (s.status === 'open' && s.txn && paddleReady(env) && Date.now() - (s.checked || 0) > 10000) {
        await env.DB.prepare('UPDATE sessions SET checked = ? WHERE id = ?').bind(Date.now(), s.id).run();
        try { s = (await settleTxn(env, s.txn)) || s; } catch { /* the notification will come */ }
    }
    if (s.status === 'open') return json({ status: 'pending' });
    if (s.status === 'failed') return json({ status: 'failed' });
    if (s.status === 'refused') return json({ status: 'refused', reason: 'region' });
    if (!s.code) return json({ status: 'paid', tip: true });
    const row = await env.DB.prepare('SELECT * FROM codes WHERE code = ?').bind(s.code).first();
    return json({ status: 'paid', ...(await codeInfo(env, row)) });
}

export async function redeem(env, request) {
    const b = await body(request);
    const c = normalizeCode(b.code);
    const row = c && (await env.DB.prepare('SELECT * FROM codes WHERE code = ? AND revoked = 0').bind(c).first());
    if (!row) return fail('invalid', 404);
    return json(await codeInfo(env, row));
}

export async function play(env, request) {
    const b = await body(request);
    const f = await film(env, await internalId(env, b.film));
    if (!f) return fail('invalid', 404);
    const at = Date.now();
    let until = null;
    if (!f.sales?.free) {
        const c = normalizeCode(b.code);
        const row = c && (await env.DB.prepare('SELECT * FROM codes WHERE code = ?').bind(c).first());
        const ok = check(row, f, at);
        if (!ok.ok) return fail(ok.error, 403, { showtime: ok.showtime, until: ok.until });
        if (row.hours && !row.first_play) {
            row.first_play = at;
            await env.DB.prepare('UPDATE codes SET first_play = ? WHERE code = ? AND first_play IS NULL').bind(at, row.code).run();
        }
        until = untilOf(row);
    }
    const seconds = Math.max(300, Math.min(6 * 3600, until ? Math.floor((until - at) / 1000) : 6 * 3600));
    const streams = await playable(env, f, seconds);
    if (!streams.length) return fail('no_video', 503);
    // a premiere watched together: where the showing is now
    let start = 0;
    const p = f.sales?.premiere;
    if (p?.together && p.showtime && at > p.showtime && f.info.runtime && at < p.showtime + f.info.runtime * 60000)
        start = Math.floor((at - p.showtime) / 1000);
    return json({ streams, start, until });
}

export async function recover(env, request) {
    const b = await body(request);
    const email = String(b.email || '').trim().toLowerCase();
    const order = String(b.order || '').trim();
    if (!email || !order) return fail('missing');
    const hash = await sha256(email);
    const { results } = await env.DB.prepare(`SELECT code FROM sessions WHERE email = ? AND (txn = ? OR invoice = ? OR id = ?)
            AND status = 'paid' AND code IS NOT NULL`).bind(hash, order, order, order).all();
    if (!results.length) {
        await new Promise((r) => setTimeout(r, 800)); // no quick guessing
        return fail('not_found', 404);
    }
    // the same buyer's other purchases come too
    const { results: all } = await env.DB.prepare(`SELECT c.* FROM codes c JOIN sessions s ON s.code = c.code
            WHERE s.email = ? AND s.status = 'paid' AND c.revoked = 0`).bind(hash).all();
    const purchases = [];
    for (const row of all) purchases.push(await codeInfo(env, row));
    return json({ purchases });
}

export async function events(env, request) {
    const b = await body(request);
    const viewer = viewerId(b.viewer);
    const id = await internalId(env, b.film);
    const minute = Math.max(0, Math.min(1000, Math.floor(Number(b.minute) || 0)));
    if (!viewer || !id) return new Response(null, { status: 204 });
    await env.DB.prepare(`INSERT INTO watch (film, viewer, day, minute, finished) VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(film, viewer, day) DO UPDATE SET minute = MAX(minute, excluded.minute), finished = MAX(finished, excluded.finished)`)
        .bind(id, viewer, day(), minute, b.finished ? 1 : 0).run();
    return new Response(null, { status: 204 });
}

// ---- pages in the buyer's browser ----

async function back(env, session) {
    return `aris://estrenos/return?addon=${encodeURIComponent(await addonId(env))}&session=${encodeURIComponent(session)}`;
}

function returnPage(env, link, title, text) {
    return page(env, title, `
        <section class="center">
          <div class="mark ok">✓</div>
          <h1>${esc(title)}</h1>
          <p>${esc(text)}</p>
          <a class="button" href="${esc(link)}">Back to Aris</a>
          <p class="quiet">If Aris does not open by itself, go back to it: your ticket is there.</p>
        </section>
        <script>setTimeout(function () { location.href = ${JSON.stringify(link)}; }, 600);</script>`);
}

// Paddle's checkout, opened by Paddle.js from the transaction in the address
export async function payPage(env, request) {
    if (!paddleReady(env)) return html('<p>Payments are not set up yet.</p>', 404);
    return page(env, 'Checkout', `
        <section class="center" id="wait">
          <h1>${esc(studioName(env))}</h1>
          <p class="quiet">Opening the checkout…</p>
        </section>
        <script src="https://cdn.paddle.com/paddle/v2/paddle.js"></script>
        <script>
          ${paddleSandbox(env) ? "Paddle.Environment.set('sandbox');" : ''}
          var txn = new URLSearchParams(location.search).get('_ptxn');
          Paddle.Initialize({
            token: ${JSON.stringify(env.PADDLE_CLIENT_TOKEN)},
            checkout: { settings: { displayMode: 'overlay', theme: 'dark', allowLogout: false } },
            eventCallback: function (e) {
              if (e.name === 'checkout.completed') location.href = '/pay/done?txn=' + encodeURIComponent(txn);
              if (e.name === 'checkout.closed') document.getElementById('wait').innerHTML =
                '<h1>Checkout closed</h1><p class="quiet">Nothing was charged. You can close this page.</p>';
            }
          });
        </script>`);
}

export async function payDone(env, request) {
    const txn = new URL(request.url).searchParams.get('txn') || '';
    const s = txn && (await env.DB.prepare('SELECT * FROM sessions WHERE txn = ?').bind(txn).first());
    if (!s) return page(env, 'Not found', '<section class="center"><h1>We could not find this purchase</h1></section>', 404);
    if (s.status === 'open') {
        try { await settleTxn(env, txn); } catch { /* Aris asks again */ }
    }
    return returnPage(env, await back(env, s.id), 'Paid', 'Thank you. Your ticket is waiting in Aris.');
}

// a checkout without money: only while Paddle is not set up
export async function testPage(env, request, session) {
    if (paddleReady(env)) return html('', 404);
    const s = await env.DB.prepare('SELECT * FROM sessions WHERE id = ?').bind(session).first();
    if (!s) return html('', 404);
    const f = await film(env, s.film);
    if (request.method === 'POST') {
        await finalize(env, session, { test: true, total: s.amount + s.tip });
        return returnPage(env, await back(env, session), 'Paid (test)', 'No money moved: this add-on has no payments set up yet.');
    }
    const name = s.offer === 'tip' ? 'Tip' : OFFER_NAMES[s.offer];
    return page(env, 'Test checkout', `
        <section class="center">
          <span class="tag">Test checkout · no real money</span>
          <h1>${esc(f?.title || '')}</h1>
          <p>${esc(name)}${s.tip && s.offer !== 'tip' ? ' + tip ' + esc(money(s.tip, s.currency)) : ''}</p>
          <p class="price">${esc(money(s.amount + s.tip, s.currency))}</p>
          <form method="post"><button class="button">Pay (test)</button></form>
          <p class="quiet">When ${esc(studioName(env))} connects Paddle, this page becomes the real checkout.</p>
        </section>`);
}
