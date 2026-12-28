// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// The add-on as Aris (and other players) read it: what it is, its films,
// each film's page with its box office.

import { addonId, film, films, studioName, currency, setting } from './db.js';
import { muxReady, muxToken } from './mux.js';
import { paddleReady } from './paddle.js';
import { offersOf, tipsOf } from './offers.js';
import { json } from './util.js';

// the film's id for Aris: the add-on's id, a colon, the film's own
export async function externalId(env, id) {
    return `${await addonId(env)}:${id}`;
}

export async function internalId(env, external) {
    const prefix = (await addonId(env)) + ':';
    const s = String(external || '');
    return s.startsWith(prefix) ? s.slice(prefix.length) : s;
}

export async function manifest(env, request) {
    const id = await addonId(env);
    const name = studioName(env);
    const moved = await setting(env, 'movedTo');
    const out = {
        id,
        version: '1.0.0',
        name,
        description: (await setting(env, 'description')) || `Films by ${name}.`,
        logo: (await setting(env, 'logo')) || undefined,
        resources: ['catalog', 'meta', 'stream'],
        types: ['movie'],
        idPrefixes: [id + ':'],
        catalogs: [{ type: 'movie', id: 'estrenos', name }],
        behaviorHints: { configurable: false },
        // what Aris reads to show a box office and Studio
        estrenos: {
            version: 1,
            seller: name,
            platform: paddleReady(env) ? 'Paddle' : 'Test',
            test: !paddleReady(env),
            currency: currency(env),
            recover: true,
            studio: true,
        },
    };
    if (moved) out.movedTo = moved;
    return json(out);
}

async function poster(env, f) {
    if (f.info.poster) return f.info.poster;
    return '';
}

async function background(env, f) {
    if (f.info.background) return f.info.background;
    if (f.video?.mux && muxReady(env)) {
        const token = await muxToken(env, f.video.mux, 't', 30 * 24 * 3600);
        return `https://image.mux.com/${f.video.mux}/thumbnail.jpg?width=1920&time=${f.info.still || 60}&token=${token}`;
    }
    return '';
}

async function preview(env, f) {
    return {
        id: await externalId(env, f.id),
        type: 'movie',
        name: f.title,
        poster: await poster(env, f),
        background: await background(env, f),
        description: f.info.description || '',
        releaseInfo: f.info.year ? String(f.info.year) : '',
        genres: f.info.genres || [],
    };
}

export async function catalog(env) {
    const list = await films(env, { published: true });
    const metas = [];
    for (const f of list) metas.push(await preview(env, f));
    return json({ metas }, 200, { 'cache-control': 'public, max-age=60' });
}

export async function boxOffice(env, f) {
    if (f.sales?.free && !tipsOf(f)) return { seller: studioName(env), free: true, offers: [{ id: 'free', kind: 'free', amount: 0 }] };
    return {
        seller: studioName(env),
        platform: paddleReady(env) ? 'Paddle' : 'Test',
        test: !paddleReady(env),
        currency: currency(env),
        offers: offersOf(f),
        tips: tipsOf(f),
        terms: f.info.terms || undefined,
    };
}

export async function meta(env, externalFilmId) {
    const f = await film(env, await internalId(env, externalFilmId));
    if (!f || !['on_sale', 'free', 'stopped'].includes(f.status)) return json({ meta: null }, 404);
    const i = f.info;
    const m = {
        ...(await preview(env, f)),
        runtime: i.runtime ? `${i.runtime} min` : '',
        year: i.year || undefined,
        tagline: i.tagline || '',
        director: i.director || [],
        writer: i.writer || [],
        cast: i.cast || [],
        credits: i.credits || [],
        country: i.country || '',
        language: i.language || '',
        ageRating: i.ageRating || '',
        trailerStreams: (i.trailers || []).map((t) => ({ ytId: t.ytId, title: t.title || 'Trailer' })),
        boxOffice: await boxOffice(env, f),
    };
    return json({ meta: m }, 200, { 'cache-control': 'public, max-age=30' });
}

// a player that knows nothing of the box office: free films only
export async function stream(env, externalFilmId) {
    const { playable } = await import('./estrenos.js');
    const f = await film(env, await internalId(env, externalFilmId));
    if (!f || !f.sales?.free) return json({ streams: [] });
    const streams = await playable(env, f, 6 * 3600);
    return json({ streams });
}
