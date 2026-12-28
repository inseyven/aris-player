// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Studio: what Aris asks for you, with the key of one of your devices.
// Each device has its own key (made on the admin page, kept by Aris in the
// system's credential store); revoking one leaves the others.
//
//   GET    /studio/whoami
//   GET    /studio/overview?days=30
//   GET    /studio/films/<id>/stats?days=30
//   GET    /studio/films/<id>/sales        PUT the same to change it
//   POST   /studio/films/<id>/screeners {label, days}   DELETE /studio/films/<id>/screeners/<code>
//   GET    /studio/devices                 DELETE /studio/devices/<id>

import { addonId, film, saveFilm, studioName, currency } from './db.js';
import { externalId } from './addon.js';
import { overview, filmStats } from './stats.js';
import { KINDS } from './offers.js';
import { body, json, fail, sha256, code as newCode, origin } from './util.js';

async function device(env, request) {
    const auth = request.headers.get('authorization') || '';
    const key = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
    if (key.length < 20) return null;
    const row = await env.DB.prepare('SELECT * FROM devices WHERE key_hash = ? AND revoked = 0').bind(await sha256(key)).first();
    if (row && Date.now() - (row.seen || 0) > 3600 * 1000)
        await env.DB.prepare('UPDATE devices SET seen = ? WHERE id = ?').bind(Date.now(), row.id).run();
    return row;
}

const int = (v, lo, hi) => Math.max(lo, Math.min(hi, Math.round(Number(v) || 0)));
const time = (v) => (v ? Math.max(0, Math.round(Number(v)) || 0) || null : null);

// what may be changed from Studio, checked
function cleanSales(s, old) {
    const out = { ...old };
    for (const kind of KINDS) {
        const o = s[kind];
        if (!o) continue;
        out[kind] = {
            enabled: !!o.enabled,
            amount: int(o.amount, 0, 100000),
            ...(kind === 'premiere' ? { showtime: time(o.showtime), until: time(o.until), together: !!o.together } : {}),
            ...(kind === 'rental' ? { hours: int(o.hours || 48, 1, 24 * 30), from: time(o.from) } : {}),
            ...(kind === 'purchase' ? { from: time(o.from) } : {}),
        };
    }
    if (s.tips)
        out.tips = { enabled: !!s.tips.enabled, minimum: int(s.tips.minimum, 0, 100000),
            suggested: (s.tips.suggested || []).map((n) => int(n, 0, 100000)).filter((n) => n > 0).slice(0, 4) };
    if ('free' in s) out.free = !!s.free;
    if ('stopped' in s) out.stopped = !!s.stopped;
    if (Array.isArray(s.exclude)) out.exclude = s.exclude.map((c) => String(c).toUpperCase().slice(0, 2)).filter((c) => /^[A-Z]{2}$/.test(c)).slice(0, 250);
    return out;
}

async function screeners(env, id) {
    const { results } = await env.DB.prepare("SELECT * FROM codes WHERE film = ? AND offer = 'screener' AND revoked = 0 ORDER BY created DESC")
        .bind(id).all();
    return results.map((r) => ({ code: r.code, label: r.label || '', until: r.valid_until, created: r.created }));
}

export async function studio(env, request, path) {
    const dev = await device(env, request);
    if (!dev) return fail('unauthorized', 401);
    const url = new URL(request.url);
    const days = Number(url.searchParams.get('days')) || 30;
    const m = path.match(/^\/studio\/films\/([^/]+)(\/.*)?$/);

    if (path === '/studio/whoami')
        return json({ studio: studioName(env), addon: { id: await addonId(env), manifest: `${origin(request)}/manifest.json` },
            device: { id: dev.id, name: dev.name }, currency: currency(env) });
    if (path === '/studio/overview') return json(await overview(env, request, days));
    if (path === '/studio/devices' && request.method === 'GET') {
        const { results } = await env.DB.prepare('SELECT id, name, created, seen FROM devices WHERE revoked = 0 ORDER BY created').all();
        return json({ devices: results.map((d) => ({ ...d, current: d.id === dev.id })) });
    }
    const d = path.match(/^\/studio\/devices\/([^/]+)$/);
    if (d && request.method === 'DELETE') {
        await env.DB.prepare('UPDATE devices SET revoked = 1 WHERE id = ?').bind(d[1]).run();
        return json({ ok: true });
    }
    if (!m) return fail('not_found', 404);

    const id = decodeURIComponent(m[1]);
    const rest = m[2] || '';
    const f = await film(env, id);
    if (!f) return fail('not_found', 404);

    if (rest === '/stats') return json(await filmStats(env, id, days));
    if (rest === '/sales' && request.method === 'GET')
        return json({ id, external: await externalId(env, id), title: f.title, status: f.status, currency: currency(env),
            runtime: f.info.runtime || 0, genre: (f.info.genres || [])[0] || '', poster: f.info.poster || '',
            sales: f.sales || {}, screeners: await screeners(env, id) });
    if (rest === '/sales' && request.method === 'PUT') {
        const b = await body(request);
        f.sales = cleanSales(b.sales || {}, f.sales || {});
        if (f.status !== 'draft') f.status = f.sales.free ? 'free' : f.sales.stopped ? 'stopped' : 'on_sale';
        if (b.publish && f.status === 'draft' && (f.video?.mux || f.video?.url)) f.status = f.sales.free ? 'free' : 'on_sale';
        await saveFilm(env, f);
        return json({ ok: true, status: f.status, sales: f.sales });
    }
    if (rest === '/screeners' && request.method === 'POST') {
        const b = await body(request);
        const c = newCode();
        const until = Date.now() + int(b.days || 14, 1, 120) * 24 * 3600 * 1000;
        await env.DB.prepare(`INSERT INTO codes (code, film, offer, created, valid_from, valid_until, label)
            VALUES (?, ?, 'screener', ?, ?, ?, ?)`).bind(c, id, Date.now(), Date.now(), until, String(b.label || '').slice(0, 60)).run();
        const link = `aris://estrenos/redeem?addon=${encodeURIComponent(`${origin(request)}/manifest.json`)}&code=${encodeURIComponent(c)}`;
        return json({ code: c, until, link });
    }
    const s = rest.match(/^\/screeners\/([A-Z0-9-]+)$/);
    if (s && request.method === 'DELETE') {
        await env.DB.prepare("UPDATE codes SET revoked = 1 WHERE code = ? AND film = ? AND offer = 'screener'").bind(s[1], id).run();
        return json({ ok: true });
    }
    return fail('not_found', 404);
}
