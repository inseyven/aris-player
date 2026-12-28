// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Your admin page (/admin): your films, your devices for Studio, your data
// to take elsewhere. Behind ADMIN_PASSWORD, which only you set (in your
// Cloudflare account): nobody else, Aris included, can get in or lock you out.

import { addonId, film, films, saveFilm, setting, setSetting, studioName, currency } from './db.js';
import { muxReady, muxUploadsReady, muxCreateUpload, muxUploadState } from './mux.js';
import { paddleReady, paddleSandbox } from './paddle.js';
import { body, json, fail, html, token, sha256, hmacHex, same, slug, esc, origin } from './util.js';
import { page } from './page.js';

const COOKIE = 'aris_admin';
const TABLES = ['settings', 'films', 'sessions', 'codes', 'daily', 'retention', 'devices'];

async function signed(env, expiry) {
    return hmacHex(env.ADMIN_PASSWORD, `admin.${expiry}`);
}

async function loggedIn(env, request) {
    if (!env.ADMIN_PASSWORD) return false;
    const cookie = (request.headers.get('cookie') || '').split(/;\s*/).find((c) => c.startsWith(COOKIE + '='));
    if (!cookie) return false;
    const [expiry, sig] = cookie.slice(COOKIE.length + 1).split('.');
    return Number(expiry) > Date.now() && same(sig, await signed(env, expiry));
}

function secureFlag(request) {
    const host = new URL(request.url).hostname;
    return host === 'localhost' || host === '127.0.0.1' ? '' : '; Secure';
}

async function login(env, request) {
    const form = await request.formData().catch(() => null);
    const password = String(form?.get('password') || '');
    if (!env.ADMIN_PASSWORD || !same(await sha256(password), await sha256(env.ADMIN_PASSWORD))) {
        await new Promise((r) => setTimeout(r, 1000));
        return loginPage(env, 'That is not the password.');
    }
    const expiry = Date.now() + 14 * 24 * 3600 * 1000;
    return new Response(null, {
        status: 303,
        headers: { location: '/admin', 'set-cookie': `${COOKIE}=${expiry}.${await signed(env, expiry)}; HttpOnly; SameSite=Strict; Path=/${secureFlag(request)}; Max-Age=1209600` },
    });
}

function loginPage(env, error = '') {
    if (!env.ADMIN_PASSWORD)
        return page(env, 'Admin', `<section class="center"><h1>Set your password first</h1>
            <p>Add a secret named <code>ADMIN_PASSWORD</code> to this Worker in your Cloudflare dashboard
            (Workers › ${esc('aris-estrenos')} › Settings › Variables and secrets), then come back.</p></section>`);
    return page(env, 'Admin', `<section class="center">
        <p class="kicker">Aris Estrenos</p><h1>${esc(studioName(env))}</h1>
        ${error ? `<p style="color:var(--red)">${esc(error)}</p>` : '<p class="quiet">Your add-on’s admin page.</p>'}
        <form method="post" action="/admin/login" style="display:flex;flex-direction:column;gap:12px;margin-top:18px">
          <input type="password" name="password" placeholder="Password" autofocus autocomplete="current-password">
          <button>Sign in</button>
        </form>
        <p class="quiet" style="margin-top:18px">Forgot it? Change <code>ADMIN_PASSWORD</code> in your Cloudflare dashboard.</p>
      </section>`);
}

async function state(env, request) {
    const o = origin(request);
    const { results: devices } = await env.DB.prepare('SELECT id, name, created, seen FROM devices WHERE revoked = 0 ORDER BY created').all();
    return {
        studio: studioName(env),
        currency: currency(env),
        addonId: await addonId(env),
        manifest: `${o}/manifest.json`,
        payments: { ready: paddleReady(env), sandbox: paddleSandbox(env), webhook: `${o}/paddle/webhook`, payLink: `${o}/pay` },
        video: { ready: muxReady(env), uploads: muxUploadsReady(env) },
        films: await films(env),
        devices,
        movedTo: await setting(env, 'movedTo'),
        description: await setting(env, 'description'),
        logo: await setting(env, 'logo'),
    };
}

async function api(env, request, path) {
    const m = request.method;
    if (path === '/admin/api/state') return json(await state(env, request));

    if (path === '/admin/api/films' && m === 'POST') {
        const b = await body(request);
        const id = b.id || slug(b.title);
        const old = (await film(env, id)) || { id, created: Date.now(), sales: {}, video: {}, info: {} };
        if (!b.id && (await film(env, id))) return fail('A film with that name exists already.', 409);
        await saveFilm(env, {
            ...old,
            title: String(b.title || old.title || '').slice(0, 200),
            info: { ...old.info, ...(b.info || {}) },
            sales: b.sales ? { ...old.sales, ...b.sales } : old.sales,
            video: b.video ? { ...old.video, ...b.video } : old.video,
            status: ['draft', 'on_sale', 'free', 'stopped'].includes(b.status) ? b.status : old.status || 'draft',
        });
        return json({ ok: true, id });
    }
    const fm = path.match(/^\/admin\/api\/films\/([^/]+)$/);
    if (fm && m === 'DELETE') {
        await env.DB.prepare('DELETE FROM films WHERE id = ?').bind(decodeURIComponent(fm[1])).run();
        return json({ ok: true });
    }
    if (path === '/admin/api/upload' && m === 'POST') {
        if (!muxUploadsReady(env)) return fail('Add MUX_TOKEN_ID and MUX_TOKEN_SECRET to upload from here.');
        const b = await body(request);
        const up = await muxCreateUpload(env, origin(request));
        const f = await film(env, b.film);
        if (f) {
            f.video = { ...f.video, upload: up.id };
            await saveFilm(env, f);
        }
        return json({ id: up.id, url: up.url });
    }
    const um = path.match(/^\/admin\/api\/upload\/([^/]+)$/);
    if (um) {
        const st = await muxUploadState(env, um[1]);
        if (st.state === 'ready' && st.playbackId) {
            const all = await films(env);
            const f = all.find((x) => x.video?.upload === um[1]);
            if (f) {
                f.video = { mux: st.playbackId, asset: st.assetId };
                if (!f.info.runtime && st.duration) f.info.runtime = Math.round(st.duration / 60);
                await saveFilm(env, f);
            }
        }
        return json(st);
    }
    if (path === '/admin/api/devices' && m === 'POST') {
        const b = await body(request);
        const key = token(32);
        const id = token(8);
        const name = String(b.name || 'Aris').slice(0, 60);
        await env.DB.prepare('INSERT INTO devices (id, name, key_hash, created) VALUES (?, ?, ?, ?)').bind(id, name, await sha256(key), Date.now()).run();
        const link = `aris://studio/link?addon=${encodeURIComponent(`${origin(request)}/manifest.json`)}&key=${encodeURIComponent(key)}`;
        return json({ id, name, link });
    }
    const dm = path.match(/^\/admin\/api\/devices\/([^/]+)$/);
    if (dm && m === 'DELETE') {
        await env.DB.prepare('UPDATE devices SET revoked = 1 WHERE id = ?').bind(dm[1]).run();
        return json({ ok: true });
    }
    if (path === '/admin/api/settings' && m === 'POST') {
        const b = await body(request);
        if ('description' in b) await setSetting(env, 'description', String(b.description || '').slice(0, 500) || null);
        if ('logo' in b) await setSetting(env, 'logo', String(b.logo || '').slice(0, 500) || null);
        if ('movedTo' in b) {
            const to = String(b.movedTo || '').trim();
            if (to && !/^https:\/\/[^/]+\/manifest\.json$/.test(to)) return fail('The new address ends in /manifest.json and starts with https://.');
            await setSetting(env, 'movedTo', to || null);
        }
        return json({ ok: true });
    }
    if (path === '/admin/api/export') {
        const out = { aris: 'estrenos-export', version: 1, at: Date.now(), addonId: await addonId(env), tables: {} };
        for (const t of TABLES) out.tables[t] = (await env.DB.prepare(`SELECT * FROM ${t}`).all()).results;
        return new Response(JSON.stringify(out), {
            headers: { 'content-type': 'application/json', 'content-disposition': `attachment; filename="estrenos-${new Date().toISOString().slice(0, 10)}.json"` },
        });
    }
    if (path === '/admin/api/import' && m === 'POST') {
        const b = await body(request);
        if (b.aris !== 'estrenos-export' || !b.tables) return fail('This is not an export of Aris Estrenos.');
        const statements = [];
        for (const t of TABLES) {
            const rows = b.tables[t];
            if (!Array.isArray(rows)) continue;
            statements.push(env.DB.prepare(`DELETE FROM ${t}`));
            for (const r of rows) {
                const cols = Object.keys(r).filter((c) => /^[a-z_]+$/.test(c));
                if (!cols.length) continue;
                statements.push(env.DB.prepare(`INSERT INTO ${t} (${cols.join(',')}) VALUES (${cols.map(() => '?').join(',')})`)
                    .bind(...cols.map((c) => r[c])));
            }
        }
        for (let i = 0; i < statements.length; i += 90) await env.DB.batch(statements.slice(i, i + 90));
        return json({ ok: true });
    }
    return fail('not_found', 404);
}

export async function admin(env, request, path) {
    if (path === '/admin/login' && request.method === 'POST') return login(env, request);
    if (path === '/admin/logout')
        return new Response(null, { status: 303, headers: { location: '/admin', 'set-cookie': `${COOKIE}=; Path=/; Max-Age=0` } });
    if (!(await loggedIn(env, request))) return path.startsWith('/admin/api/') ? fail('unauthorized', 401) : loginPage(env);
    if (path.startsWith('/admin/api/')) {
        try {
            return await api(env, request, path);
        } catch (e) {
            return fail(String(e.message || e), 500);
        }
    }
    return adminPage(env);
}

function adminPage(env) {
    return page(env, 'Admin', `
<div class="wrap">
  <div class="row" style="justify-content:space-between;margin-bottom:22px">
    <div><p class="kicker">Aris Estrenos · your add-on</p><h1 id="studio">${esc(studioName(env))}</h1></div>
    <div class="row"><a class="button ghost" href="/admin/logout">Sign out</a></div>
  </div>

  <div class="grid">
    <section class="card"><h2>Setup</h2><div id="setup"></div></section>
    <section class="card"><h2>Studio in Aris</h2>
      <p>Each computer or phone gets its own link. Open it on that device and Aris keeps the key; you can take it away here at any time.</p>
      <div class="row" style="margin-bottom:12px"><input id="devname" placeholder="This device’s name (e.g. Studio Mac)" style="flex:1;min-width:180px"><button id="link">Link a device</button></div>
      <div id="newlink"></div><table id="devices"></table>
    </section>
  </div>

  <section class="card">
    <div class="row" style="justify-content:space-between"><h2>Films</h2><button id="new">New film</button></div>
    <table id="films"></table>
  </section>

  <section class="card" id="editor" hidden></section>

  <div class="grid">
    <section class="card"><h2>Your data</h2>
      <p>Everything this add-on keeps (films, sales, codes, figures and devices) in one file. Import it into a new deployment to move.</p>
      <div class="row"><a class="button ghost" href="/admin/api/export">Export everything</a>
        <label class="button ghost" style="flex-direction:row;color:var(--ink);font-size:13px">Import…<input id="import" type="file" accept=".json" hidden></label></div>
    </section>
    <section class="card"><h2>Moving</h2>
      <p>If this add-on moves to a new address, write the new one here. This one then tells Aris where it went, and buyers keep their tickets.</p>
      <div class="row"><input id="moved" placeholder="https://new.example.com/manifest.json" style="flex:1;min-width:200px"><button class="ghost" id="saveMoved">Save</button></div>
    </section>
  </div>
</div>
<script>
var S = null;
function $(id) { return document.getElementById(id); }
function e(t) { var d = document.createElement('div'); d.textContent = t == null ? '' : String(t); return d.innerHTML; }
function call(path, method, data) {
  return fetch(path, { method: method || 'GET', headers: { 'content-type': 'application/json' }, body: data ? JSON.stringify(data) : undefined })
    .then(function (r) { return r.json().then(function (j) { if (!r.ok) throw new Error(j.error || r.status); return j; }); });
}
function money(c) { try { return new Intl.NumberFormat(undefined, { style: 'currency', currency: S.currency }).format((c || 0) / 100); } catch (x) { return (c / 100) + ' ' + S.currency; } }
function load() { return call('/admin/api/state').then(function (s) { S = s; draw(); }); }
function stateTag(ok, yes, no) { return '<span class="state ' + (ok ? 'ok' : 'wait') + '">' + (ok ? yes : no) + '</span>'; }
function draw() {
  $('setup').innerHTML =
    '<table><tr><td>Add-on address<br><code>' + e(S.manifest) + '</code></td><td>' + stateTag(true, 'Online') + '</td></tr>' +
    '<tr><td>Payments · Paddle' + (S.payments.ready ? '' : '<br><span class="quiet">Add PADDLE_API_KEY, PADDLE_CLIENT_TOKEN and PADDLE_WEBHOOK_SECRET. Until then, a test checkout without money.</span>') +
      '<br><span class="quiet">Default payment link: <code>' + e(S.payments.payLink) + '</code> · Notifications: <code>' + e(S.payments.webhook) + '</code> (transaction.completed)</span></td><td>' +
      stateTag(S.payments.ready, S.payments.sandbox ? 'Sandbox' : 'Live', 'Not yet') + '</td></tr>' +
    '<tr><td>Video · Mux' + (S.video.ready ? '' : '<br><span class="quiet">Add MUX_SIGNING_KEY_ID and MUX_SIGNING_KEY for signed playback.</span>') +
      (S.video.uploads ? '' : '<br><span class="quiet">MUX_TOKEN_ID and MUX_TOKEN_SECRET let you upload from here.</span>') + '</td><td>' +
      stateTag(S.video.ready, 'Connected', 'Not yet') + '</td></tr></table>';
  $('devices').innerHTML = S.devices.map(function (d) {
    return '<tr><td>' + e(d.name) + '<br><span class="quiet">Linked ' + new Date(d.created).toLocaleDateString() +
      (d.seen ? ' · last seen ' + new Date(d.seen).toLocaleDateString() : '') + '</span></td><td style="text-align:right"><button class="danger" data-dev="' + e(d.id) + '">Take away</button></td></tr>';
  }).join('');
  $('films').innerHTML = '<tr><th>Film</th><th>State</th><th>Video</th><th>Prices</th><th></th></tr>' + S.films.map(function (f) {
    var s = f.sales || {}, p = [];
    if (s.free) p.push('Free');
    ['premiere', 'rental', 'purchase'].forEach(function (k) { if (s[k] && s[k].enabled) p.push({ premiere: 'Ticket', rental: 'Rent', purchase: 'Buy' }[k] + ' ' + money(s[k].amount)); });
    var v = f.video && f.video.mux ? stateTag(true, 'Mux') : f.video && f.video.upload ? '<span class="state wait">Processing</span>' : f.video && f.video.url ? '<span class="state">Link</span>' : '<span class="state bad">None</span>';
    return '<tr><td><b>' + e(f.title) + '</b><br><span class="quiet">' + e(f.id) + '</span></td><td><span class="state">' +
      e({ draft: 'Draft', on_sale: 'On sale', free: 'Free', stopped: 'Stopped' }[f.status] || f.status) + '</span></td><td>' + v + '</td><td>' +
      e(p.join(' · ') || '—') + '</td><td style="text-align:right"><button class="ghost" data-edit="' + e(f.id) + '">Edit</button></td></tr>';
  }).join('');
  $('moved').value = S.movedTo || '';
  document.querySelectorAll('[data-edit]').forEach(function (b) { b.onclick = function () { edit(S.films.find(function (f) { return f.id === b.dataset.edit; })); }; });
  document.querySelectorAll('[data-dev]').forEach(function (b) { b.onclick = function () { if (confirm('Take this device’s key away? Studio on it stops working.')) call('/admin/api/devices/' + b.dataset.dev, 'DELETE').then(load); }; });
  S.films.forEach(function (f) { if (f.video && f.video.upload && !f.video.mux) setTimeout(function () { call('/admin/api/upload/' + f.video.upload).then(function (st) { if (st.state === 'ready') load(); }); }, 4000); });
}
function list(v) { return (v || []).join(', '); }
function split(v) { return v.split(',').map(function (x) { return x.trim(); }).filter(Boolean); }
function cents(v) { return Math.round(parseFloat(String(v).replace(',', '.')) * 100) || 0; }
function local(ms) { if (!ms) return ''; var d = new Date(ms); d.setMinutes(d.getMinutes() - d.getTimezoneOffset()); return d.toISOString().slice(0, 16); }
function edit(f) {
  f = f || { id: '', title: '', info: {}, sales: {}, video: {}, status: 'draft' };
  var i = f.info, s = f.sales, p = s.premiere || {}, r = s.rental || {}, b = s.purchase || {}, t = s.tips || {};
  var x = $('editor'); x.hidden = false;
  x.innerHTML = '<h2>' + (f.id ? e(f.title) : 'New film') + '</h2>' +
    '<div class="fields"><label>Title<input id="f_title" value="' + e(f.title) + '"></label><label>Year<input id="f_year" value="' + e(i.year || '') + '"></label>' +
    '<label>Length (minutes)<input id="f_runtime" value="' + e(i.runtime || '') + '"></label><label>Age<input id="f_age" value="' + e(i.ageRating || '') + '"></label></div>' +
    '<label style="margin-bottom:12px">What happens in it<textarea id="f_desc">' + e(i.description || '') + '</textarea></label>' +
    '<div class="fields"><label>Its line<input id="f_tagline" value="' + e(i.tagline || '') + '"></label><label>Genres<input id="f_genres" value="' + e(list(i.genres)) + '"></label>' +
    '<label>Director<input id="f_director" value="' + e(list(i.director)) + '"></label><label>Cast<input id="f_cast" value="' + e(list(i.cast)) + '"></label>' +
    '<label>Country<input id="f_country" value="' + e(i.country || '') + '"></label><label>Language<input id="f_language" value="' + e(i.language || '') + '"></label>' +
    '<label>Poster (image address)<input id="f_poster" value="' + e(i.poster || '') + '"></label><label>Background (image address)<input id="f_bg" value="' + e(i.background || '') + '"></label>' +
    '<label>Trailers (YouTube ids)<input id="f_trailers" value="' + e((i.trailers || []).map(function (t) { return t.ytId; }).join(', ')) + '"></label>' +
    '<label>Your terms of sale (address)<input id="f_terms" value="' + e(i.terms || '') + '"></label></div>' +
    '<h2 style="margin-top:18px">Video</h2><div class="fields"><label>Mux playback id (signed)<input id="f_mux" value="' + e(f.video.mux || '') + '"></label>' +
    '<label>Or a plain link (not protected)<input id="f_url" value="' + e(f.video.url || '') + '"></label>' +
    '<label>Or upload a file to Mux<input id="f_file" type="file" accept="video/*"' + (S.video.uploads && f.id ? '' : ' disabled') + '></label></div><div id="f_progress" class="quiet"></div>' +
    '<h2 style="margin-top:18px">How it is sold <span class="quiet">(also from Studio in Aris)</span></h2>' +
    '<div class="fields"><label>Premiere ticket price<input id="p_amount" value="' + (p.enabled ? p.amount / 100 : '') + '" placeholder="empty: none"></label>' +
    '<label>Showtime<input id="p_show" type="datetime-local" value="' + local(p.showtime) + '"></label><label>Can be watched until<input id="p_until" type="datetime-local" value="' + local(p.until) + '"></label>' +
    '<label style="flex-direction:row;align-items:center;gap:8px"><input id="p_together" type="checkbox" style="width:auto"' + (p.together !== false ? ' checked' : '') + '>Everyone starts together</label></div>' +
    '<div class="fields"><label>Rental price<input id="r_amount" value="' + (r.enabled ? r.amount / 100 : '') + '" placeholder="empty: none"></label><label>Hours from the first play<input id="r_hours" value="' + (r.hours || 48) + '"></label>' +
    '<label>Purchase price<input id="b_amount" value="' + (b.enabled ? b.amount / 100 : '') + '" placeholder="empty: none"></label><label>Rental and purchase from<input id="r_from" type="datetime-local" value="' + local(r.from || b.from) + '"></label></div>' +
    '<div class="fields"><label style="flex-direction:row;align-items:center;gap:8px"><input id="s_free" type="checkbox" style="width:auto"' + (s.free ? ' checked' : '') + '>Free to watch</label>' +
    '<label style="flex-direction:row;align-items:center;gap:8px"><input id="t_on" type="checkbox" style="width:auto"' + (t.enabled ? ' checked' : '') + '>Tips</label>' +
    '<label>Smallest tip<input id="t_min" value="' + ((t.minimum || 200) / 100) + '"></label><label>Suggested tips<input id="t_sug" value="' + (t.suggested || [200, 500, 1000]).map(function (c) { return c / 100; }).join(', ') + '"></label></div>' +
    '<div class="row" style="margin-top:14px"><label style="flex-direction:row;align-items:center;gap:8px"><input id="f_pub" type="checkbox" style="width:auto"' + (f.status !== 'draft' ? ' checked' : '') + '>Published</label>' +
    '<span style="flex:1"></span>' + (f.id ? '<button class="danger" id="f_del">Delete</button>' : '') + '<button class="ghost" id="f_cancel">Cancel</button><button id="f_save">Save</button></div>';
  x.scrollIntoView({ behavior: 'smooth' });
  $('f_cancel').onclick = function () { x.hidden = true; };
  if ($('f_del')) $('f_del').onclick = function () { if (confirm('Delete this film? Buyers lose it.')) call('/admin/api/films/' + encodeURIComponent(f.id), 'DELETE').then(function () { x.hidden = true; load(); }); };
  $('f_file').onchange = function () { upload(f, this.files[0]); };
  $('f_save').onclick = function () {
    function t(ms) { return ms ? new Date(ms).getTime() : null; }
    var free = $('s_free').checked;
    var data = { id: f.id || undefined, title: $('f_title').value.trim(),
      info: { year: parseInt($('f_year').value) || null, runtime: parseInt($('f_runtime').value) || null, ageRating: $('f_age').value.trim(),
        description: $('f_desc').value.trim(), tagline: $('f_tagline').value.trim(), genres: split($('f_genres').value), director: split($('f_director').value),
        cast: split($('f_cast').value), country: $('f_country').value.trim(), language: $('f_language').value.trim(), poster: $('f_poster').value.trim(),
        background: $('f_bg').value.trim(), terms: $('f_terms').value.trim(),
        trailers: split($('f_trailers').value).map(function (y) { return { ytId: y, title: 'Trailer' }; }) },
      video: { mux: $('f_mux').value.trim() || undefined, url: $('f_url').value.trim() || undefined },
      sales: { free: free,
        premiere: { enabled: cents($('p_amount').value) > 0, amount: cents($('p_amount').value), showtime: t($('p_show').value), until: t($('p_until').value), together: $('p_together').checked },
        rental: { enabled: cents($('r_amount').value) > 0, amount: cents($('r_amount').value), hours: parseInt($('r_hours').value) || 48, from: t($('r_from').value) },
        purchase: { enabled: cents($('b_amount').value) > 0, amount: cents($('b_amount').value), from: t($('r_from').value) },
        tips: { enabled: $('t_on').checked, minimum: cents($('t_min').value), suggested: split($('t_sug').value).map(cents) } },
      status: $('f_pub').checked ? (free ? 'free' : 'on_sale') : 'draft' };
    if (!data.title) { alert('A film needs its title.'); return; }
    call('/admin/api/films', 'POST', data).then(function () { x.hidden = true; load(); }, function (err) { alert(err.message); });
  };
}
function upload(f, file) {
  if (!file) return;
  call('/admin/api/upload', 'POST', { film: f.id }).then(function (u) {
    var xhr = new XMLHttpRequest(); xhr.open('PUT', u.url);
    xhr.upload.onprogress = function (ev) { $('f_progress').textContent = 'Uploading… ' + Math.round(100 * ev.loaded / ev.total) + ' %'; };
    xhr.onload = function () { $('f_progress').textContent = 'Uploaded. Mux is preparing it: it shows here when it is ready.'; load(); };
    xhr.onerror = function () { $('f_progress').textContent = 'The upload stopped. Try again.'; };
    xhr.send(file);
  }, function (err) { alert(err.message); });
}
$('new').onclick = function () { edit(null); };
$('link').onclick = function () {
  call('/admin/api/devices', 'POST', { name: $('devname').value.trim() || 'Aris' }).then(function (d) {
    $('newlink').innerHTML = '<p>Open this on the device (it is shown only now):</p><p><a class="button" href="' + e(d.link) + '">Open in Aris</a></p>' +
      '<p class="quiet">Or copy it: <code>' + e(d.link) + '</code></p>';
    load();
  });
};
$('saveMoved').onclick = function () { call('/admin/api/settings', 'POST', { movedTo: $('moved').value.trim() }).then(load, function (err) { alert(err.message); }); };
$('import').onchange = function () {
  var file = this.files[0]; if (!file || !confirm('Replace everything here with this file?')) return;
  file.text().then(function (t) { return call('/admin/api/import', 'POST', JSON.parse(t)); }).then(function () { alert('Imported.'); load(); }, function (err) { alert(err.message); });
};
load();
</script>`);
}
