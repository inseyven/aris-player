// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Aris Estrenos — your own add-on to sell your films in Aris.
// Runs on your Cloudflare account; Paddle sells, Mux streams, this add-on
// connects them. Aris shows it, and receives nothing of it.

import { ensureSchema, setting } from './db.js';
import { manifest, catalog, meta, stream } from './addon.js';
import { checkout, claim, redeem, play, recover, events, payPage, payDone, testPage, finalize } from './estrenos.js';
import { studio } from './studio.js';
import { admin } from './admin.js';
import { nightly } from './stats.js';
import { paddleReady, paddleVerify, paddleTransaction } from './paddle.js';
import { json, fail } from './util.js';

async function webhook(env, request) {
    if (!paddleReady(env)) return fail('not_set_up', 404);
    const raw = await request.text();
    if (!(await paddleVerify(env, request, raw))) return fail('bad_signature', 401);
    const event = JSON.parse(raw);
    if (event.event_type === 'transaction.completed' || event.event_type === 'transaction.paid') {
        const t = await paddleTransaction(env, event.data.id);
        if (t.session && ['completed', 'paid'].includes(t.status)) await finalize(env, t.session, t);
    }
    return json({ ok: true });
}

function dropExtension(segment) {
    return decodeURIComponent(segment.replace(/\.json$/, ''));
}

export default {
    async fetch(request, env, ctx) {
        await ensureSchema(env);
        const url = new URL(request.url);
        const path = url.pathname.replace(/\/+$/, '') || '/';
        const method = request.method;
        if (method === 'OPTIONS')
            return new Response(null, { status: 204, headers: { 'access-control-allow-origin': '*', 'access-control-allow-headers': 'content-type, authorization', 'access-control-allow-methods': 'GET, POST, PUT, DELETE' } });

        if (path === '/admin' || path.startsWith('/admin/')) return admin(env, request, path);

        // moved: everything else answers from the new address
        const moved = await setting(env, 'movedTo');
        if (moved && path !== '/manifest.json' && !path.startsWith('/paddle/') && !path.startsWith('/pay'))
            return Response.redirect(new URL(path + url.search, new URL(moved).origin).toString(), 308);

        try {
            if (path === '/' || path === '/manifest.json') return manifest(env, request);
            let m;
            if ((m = path.match(/^\/catalog\/movie\/estrenos(\/.*)?\.json$/))) return catalog(env);
            if ((m = path.match(/^\/meta\/movie\/([^/]+)$/))) return meta(env, dropExtension(m[1]));
            if ((m = path.match(/^\/stream\/movie\/([^/]+)$/))) return stream(env, dropExtension(m[1]));

            if (method === 'POST') {
                if (path === '/estrenos/checkout') return checkout(env, request);
                if (path === '/estrenos/claim') return claim(env, request);
                if (path === '/estrenos/redeem') return redeem(env, request);
                if (path === '/estrenos/play') return play(env, request);
                if (path === '/estrenos/recover') return recover(env, request);
                if (path === '/estrenos/events') return events(env, request);
                if (path === '/paddle/webhook') return webhook(env, request);
            }
            if (path === '/pay') return payPage(env, request);
            if (path === '/pay/done') return payDone(env, request);
            if ((m = path.match(/^\/pay\/test\/([A-Za-z0-9_-]+)$/))) return testPage(env, request, m[1]);
            if (path.startsWith('/studio/')) return studio(env, request, path);
            return fail('not_found', 404);
        } catch (e) {
            console.error(e);
            return fail('error', 500, { message: String(e.message || e) });
        }
    },

    async scheduled(event, env, ctx) {
        await ensureSchema(env);
        ctx.waitUntil(nightly(env));
    },
};
