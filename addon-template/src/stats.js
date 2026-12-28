// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Your figures, from what this add-on keeps: sales from Paddle's answers,
// viewing from Aris's events summed up per film and day.

import { film as getFilm, films as allFilms, currency, studioName, addonId } from './db.js';
import { externalId } from './addon.js';
import { offersOf } from './offers.js';
import { day } from './util.js';
import { paddleReady, paddleSandbox } from './paddle.js';
import { muxReady } from './mux.js';

const DAY = 24 * 3600 * 1000;

// every night: yesterday's (and older) lines summed up, then deleted
export async function nightly(env) {
    const today = day();
    const { results: days } = await env.DB.prepare('SELECT DISTINCT film, day FROM watch WHERE day < ?').bind(today).all();
    for (const { film, day: d } of days) {
        const f = await getFilm(env, film);
        const runtime = f?.info?.runtime || 0;
        const { results: rows } = await env.DB.prepare('SELECT minute, finished FROM watch WHERE film = ? AND day = ?').bind(film, d).all();
        const viewers = rows.length;
        const minutes = rows.reduce((n, r) => n + r.minute, 0);
        const half = runtime ? rows.filter((r) => r.minute >= runtime / 2).length : 0;
        const finished = rows.filter((r) => r.finished).length;
        // how many reached each minute (counted from the furthest each one got)
        const reached = new Map();
        for (const r of rows) reached.set(r.minute, (reached.get(r.minute) || 0) + 1);
        const top = Math.max(0, ...rows.map((r) => r.minute));
        const statements = [
            env.DB.prepare(`INSERT INTO daily (film, day, viewers, minutes, half, finished) VALUES (?, ?, ?, ?, ?, ?)
                ON CONFLICT(film, day) DO UPDATE SET viewers = viewers + excluded.viewers, minutes = minutes + excluded.minutes,
                half = half + excluded.half, finished = finished + excluded.finished`).bind(film, d, viewers, minutes, half, finished),
        ];
        let still = viewers;
        for (let m = 0; m <= top; m++) {
            statements.push(env.DB.prepare(`INSERT INTO retention (film, minute, viewers) VALUES (?, ?, ?)
                ON CONFLICT(film, minute) DO UPDATE SET viewers = viewers + excluded.viewers`).bind(film, m, still));
            still -= reached.get(m) || 0;
        }
        statements.push(env.DB.prepare('DELETE FROM watch WHERE film = ? AND day = ?').bind(film, d));
        for (let i = 0; i < statements.length; i += 90) await env.DB.batch(statements.slice(i, i + 90));
    }
}

// viewing per film in a range of days: summed days and today's lines
async function viewing(env, from, film = null) {
    const fromDay = day(from);
    const where = film ? 'AND film = ?' : '';
    const args = film ? [fromDay, film] : [fromDay];
    const { results: summed } = await env.DB.prepare(`SELECT film, SUM(viewers) v, SUM(minutes) m, SUM(half) h, SUM(finished) f
        FROM daily WHERE day >= ? ${where} GROUP BY film`).bind(...args).all();
    const { results: live } = await env.DB.prepare(`SELECT film, COUNT(*) v, SUM(minute) m, SUM(finished) f
        FROM watch WHERE day >= ? ${where} GROUP BY film`).bind(...args).all();
    const out = new Map();
    for (const r of [...summed, ...live]) {
        const o = out.get(r.film) || { viewers: 0, minutes: 0, half: 0, finished: 0 };
        o.viewers += r.v || 0;
        o.minutes += r.m || 0;
        o.half += r.h || 0;
        o.finished += r.f || 0;
        out.set(r.film, o);
    }
    return out;
}

function sum(map) {
    const o = { viewers: 0, minutes: 0, finished: 0 };
    for (const v of map.values()) {
        o.viewers += v.viewers;
        o.minutes += v.minutes;
        o.finished += v.finished;
    }
    return o;
}

// earnings split between a ticket and its tip
function split(s) {
    const gross = (s.amount || 0) + (s.tip || 0);
    const net = s.earnings || 0;
    const tip = gross ? Math.round((net * (s.tip || 0)) / gross) : 0;
    return { ticket: net - tip, tip };
}

async function sales(env, from, to, film = null) {
    const where = film ? 'AND film = ?' : '';
    const args = film ? [from, to, film] : [from, to];
    const { results } = await env.DB.prepare(`SELECT * FROM sessions WHERE status = 'paid' AND paid >= ? AND paid < ? ${where}`)
        .bind(...args).all();
    return results;
}

export function runtimeText(min) {
    if (!min) return '';
    const h = Math.floor(min / 60), m = min % 60;
    return h ? `${h} h ${m} min` : `${m} min`;
}

function statusOf(f, at = Date.now()) {
    if (f.status === 'draft') return f.video?.upload && !f.video?.mux ? { key: 'processing' } : { key: 'draft' };
    if (f.sales?.stopped || f.status === 'stopped') return { key: 'stopped' };
    if (f.sales?.free) return { key: 'free' };
    const p = f.sales?.premiere;
    if (p?.enabled && p.showtime && at < p.showtime) return { key: 'premiere', at: p.showtime };
    return { key: 'on_sale' };
}

export async function overview(env, request, days = 30) {
    days = Math.max(1, Math.min(3650, days));
    const to = Date.now(), from = to - days * DAY, before = from - days * DAY;
    const list = await allFilms(env);
    const [now, prev] = [await viewing(env, from), await viewing(env, before)];
    // (the period before: what was seen then = from `before` minus this period)
    const all = sum(now), allBefore = sum(prev);
    const prevOnly = { viewers: allBefore.viewers - all.viewers, minutes: allBefore.minutes - all.minutes, finished: allBefore.finished - all.finished };
    const current = await sales(env, from, to), earlier = await sales(env, before, from);
    const earnings = (rows) => rows.reduce((n, s) => n + (s.earnings || 0), 0);

    // day by day, by kind
    const daily = [];
    for (let i = days - 1; i >= 0; i--) daily.push({ day: day(to - i * DAY), premiere: 0, rental: 0, purchase: 0, tip: 0 });
    const index = new Map(daily.map((d, i) => [d.day, i]));
    const byKind = { premiere: 0, rental: 0, purchase: 0, tip: 0 };
    for (const s of current) {
        const d = daily[index.get(day(s.paid))];
        const { ticket, tip } = split(s);
        const kind = s.offer === 'tip' ? 'tip' : s.offer;
        if (kind in byKind) byKind[kind] += ticket;
        byKind.tip += tip;
        if (d) {
            if (kind in d) d[kind] += ticket;
            d.tip += tip;
        }
    }

    const filmsOut = [];
    let next = null;
    for (const f of list) {
        const v = now.get(f.id) || { viewers: 0, minutes: 0, finished: 0 };
        const fs = current.filter((s) => s.film === f.id);
        const st = statusOf(f);
        filmsOut.push({
            id: f.id,
            external: await externalId(env, f.id),
            title: f.title,
            poster: f.info.poster || '',
            genre: (f.info.genres || [])[0] || '',
            runtime: f.info.runtime || 0,
            status: st.key,
            statusAt: st.at || null,
            offers: offersOf(f).map((o) => ({ kind: o.kind, amount: o.amount })).concat(f.sales?.tips?.enabled ? [{ kind: 'tip' }] : []),
            viewers: v.viewers,
            earnings: earnings(fs),
            finished: v.viewers ? Math.round((100 * v.finished) / v.viewers) : null,
        });
        const p = f.sales?.premiere;
        if (p?.enabled && p.showtime && p.showtime > Date.now() && (!next || p.showtime < next.showtime)) {
            const { results: sold } = await env.DB.prepare("SELECT COUNT(*) n FROM sessions WHERE film = ? AND offer = 'premiere' AND status = 'paid'").bind(f.id).all();
            next = { id: f.id, external: await externalId(env, f.id), title: f.title, poster: f.info.poster || '', showtime: p.showtime, sold: sold[0].n };
        }
    }
    const url = new URL(request.url);
    return {
        studio: studioName(env),
        currency: currency(env),
        days,
        kpis: {
            earnings: earnings(current), earningsBefore: earnings(earlier),
            viewers: all.viewers, viewersBefore: prevOnly.viewers,
            hours: Math.round(all.minutes / 60), hoursBefore: Math.round(prevOnly.minutes / 60),
            finished: all.viewers ? Math.round((100 * all.finished) / all.viewers) : null,
            finishedBefore: prevOnly.viewers ? Math.round((100 * prevOnly.finished) / prevOnly.viewers) : null,
        },
        daily,
        byKind,
        films: filmsOut,
        next,
        parts: {
            addon: { state: 'online', host: url.host, id: await addonId(env), manifest: `${url.origin}/manifest.json`, admin: `${url.origin}/admin` },
            payments: { platform: 'Paddle', state: paddleReady(env) ? (paddleSandbox(env) ? 'sandbox' : 'connected') : 'missing' },
            video: { platform: 'Mux', state: muxReady(env) ? 'connected' : 'missing', films: list.filter((f) => f.video?.mux).length },
        },
    };
}

export async function filmStats(env, id, days = 30) {
    const f = await getFilm(env, id);
    if (!f) return null;
    days = Math.max(1, Math.min(3650, days));
    const to = Date.now(), from = to - days * DAY;
    const v = (await viewing(env, from, id)).get(id) || { viewers: 0, minutes: 0, half: 0, finished: 0 };
    const s = await sales(env, from, to, id);
    const runtime = f.info.runtime || 0;
    // who is still watching, minute by minute (all time, summed nights)
    const { results: ret } = await env.DB.prepare('SELECT minute, viewers FROM retention WHERE film = ? ORDER BY minute').bind(id).all();
    const first = ret[0]?.viewers || 0;
    const retention = ret.filter((r) => r.minute <= Math.max(runtime, 1)).map((r) => ({ minute: r.minute, share: first ? r.viewers / first : 0 }));
    // the biggest drop over five minutes
    let drop = null;
    for (let i = 5; i < retention.length; i++) {
        const d = retention[i - 5].share - retention[i].share;
        if (d > 0.04 && (!drop || d > drop.points)) drop = { minute: retention[i - 5].minute, points: d };
    }
    const money = {};
    for (const x of s) {
        const { ticket, tip } = split(x);
        const kind = x.offer === 'tip' ? 'tip' : x.offer;
        money[kind] = money[kind] || { count: 0, earnings: 0 };
        if (kind !== 'tip') { money[kind].count++; money[kind].earnings += ticket; }
        if (tip) { money.tip = money.tip || { count: 0, earnings: 0 }; money.tip.count++; money.tip.earnings += tip; }
    }
    const countries = {};
    for (const x of s) if (x.country) countries[x.country] = (countries[x.country] || 0) + 1;
    const total = Object.values(countries).reduce((a, b) => a + b, 0);
    return {
        id, external: await externalId(env, id), title: f.title, runtime, genre: (f.info.genres || [])[0] || '',
        poster: f.info.poster || '', status: statusOf(f).key, currency: currency(env), days,
        kpis: {
            viewers: v.viewers, hours: Math.round(v.minutes / 60),
            finished: v.viewers ? Math.round((100 * v.finished) / v.viewers) : null,
            earnings: s.reduce((n, x) => n + (x.earnings || 0), 0),
            sales: s.filter((x) => x.offer !== 'tip').length,
        },
        retention, drop,
        money: Object.entries(money).map(([kind, m]) => ({ kind, ...m })),
        funnel: { started: v.viewers, half: v.half, finished: v.finished },
        countries: Object.entries(countries).sort((a, b) => b[1] - a[1]).slice(0, 8)
            .map(([country, n]) => ({ country, sales: n, share: total ? n / total : 0 })),
    };
}
