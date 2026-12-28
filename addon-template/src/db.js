// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// The add-on's database (Cloudflare D1): made on the first request, so a new
// deployment needs no step of its own.
//
// What it keeps, and what it does not:
// - films: what you publish and how you sell each one;
// - sessions: each checkout (its film, its price, and once paid what Paddle
//   says it left you; the buyer's email only as a hash, to find a purchase
//   again; the country of the bill);
// - codes: what a buyer has (a ticket, a rental, a purchase, a screener);
// - watch: one line per viewer, film and day, summed up every night and then
//   deleted (a viewer is a random id Aris makes for your add-on alone);
// - no IP addresses, no names, no cards.

import { slug } from './util.js';

const SCHEMA = [
    `CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT)`,
    `CREATE TABLE IF NOT EXISTS films (id TEXT PRIMARY KEY, title TEXT, info TEXT, sales TEXT, video TEXT,
        status TEXT DEFAULT 'draft', position INTEGER DEFAULT 0, created INTEGER)`,
    `CREATE TABLE IF NOT EXISTS sessions (id TEXT PRIMARY KEY, film TEXT, offer TEXT, amount INTEGER, tip INTEGER,
        currency TEXT, txn TEXT, status TEXT, code TEXT, created INTEGER, paid INTEGER, country TEXT, email TEXT,
        total INTEGER, tax INTEGER, fee INTEGER, earnings INTEGER, invoice TEXT, test INTEGER DEFAULT 0, checked INTEGER)`,
    `CREATE INDEX IF NOT EXISTS sessions_txn ON sessions(txn)`,
    `CREATE INDEX IF NOT EXISTS sessions_paid ON sessions(paid)`,
    `CREATE TABLE IF NOT EXISTS codes (code TEXT PRIMARY KEY, film TEXT, offer TEXT, session TEXT, created INTEGER,
        valid_from INTEGER, valid_until INTEGER, hours INTEGER, first_play INTEGER, revoked INTEGER DEFAULT 0, label TEXT)`,
    `CREATE TABLE IF NOT EXISTS watch (film TEXT, viewer TEXT, day TEXT, minute INTEGER, finished INTEGER,
        PRIMARY KEY (film, viewer, day))`,
    `CREATE TABLE IF NOT EXISTS daily (film TEXT, day TEXT, viewers INTEGER, minutes INTEGER, half INTEGER,
        finished INTEGER, PRIMARY KEY (film, day))`,
    `CREATE TABLE IF NOT EXISTS retention (film TEXT, minute INTEGER, viewers INTEGER, PRIMARY KEY (film, minute))`,
    `CREATE TABLE IF NOT EXISTS devices (id TEXT PRIMARY KEY, name TEXT, key_hash TEXT, created INTEGER, seen INTEGER,
        revoked INTEGER DEFAULT 0)`,
];

let ready = false;

export async function ensureSchema(env) {
    if (ready) return;
    await env.DB.batch(SCHEMA.map((s) => env.DB.prepare(s)));
    ready = true;
}

export async function setting(env, key, fallback = null) {
    const row = await env.DB.prepare('SELECT value FROM settings WHERE key = ?').bind(key).first();
    return row ? JSON.parse(row.value) : fallback;
}

export async function setSetting(env, key, value) {
    if (value === null || value === undefined)
        await env.DB.prepare('DELETE FROM settings WHERE key = ?').bind(key).run();
    else
        await env.DB.prepare('INSERT INTO settings (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value')
            .bind(key, JSON.stringify(value)).run();
}

// the add-on's id for Aris: made once from the studio's name, then kept
// (renaming the studio later keeps viewers' purchases where they are)
export async function addonId(env) {
    let id = await setting(env, 'addonId');
    if (!id) {
        id = 'estrenos.' + slug(env.STUDIO_NAME || 'studio');
        await setSetting(env, 'addonId', id);
    }
    return id;
}

export function studioName(env) {
    return env.STUDIO_NAME || 'My Films';
}

export function currency(env) {
    return (env.CURRENCY || 'EUR').toUpperCase();
}

// a film as stored, its JSON fields read
export function readFilm(row) {
    if (!row) return null;
    return {
        id: row.id,
        title: row.title,
        status: row.status,
        position: row.position,
        created: row.created,
        info: JSON.parse(row.info || '{}'),
        sales: JSON.parse(row.sales || '{}'),
        video: JSON.parse(row.video || '{}'),
    };
}

export async function film(env, id) {
    return readFilm(await env.DB.prepare('SELECT * FROM films WHERE id = ?').bind(id).first());
}

export async function films(env, { published = false } = {}) {
    const q = published
        ? "SELECT * FROM films WHERE status IN ('on_sale', 'free') ORDER BY position, created DESC"
        : 'SELECT * FROM films ORDER BY position, created DESC';
    const { results } = await env.DB.prepare(q).all();
    return results.map(readFilm);
}

export async function saveFilm(env, f) {
    await env.DB.prepare(`INSERT INTO films (id, title, info, sales, video, status, position, created)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET title = excluded.title, info = excluded.info, sales = excluded.sales,
                video = excluded.video, status = excluded.status, position = excluded.position`)
        .bind(f.id, f.title, JSON.stringify(f.info || {}), JSON.stringify(f.sales || {}), JSON.stringify(f.video || {}),
            f.status || 'draft', f.position || 0, f.created || Date.now())
        .run();
}
