// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Mux: your films are stored and streamed by your Mux account. A link to
// play one is signed here with your signing key and lasts a few hours; the
// key never leaves this add-on.

import { b64url, b64urlText } from './util.js';

export function muxReady(env) {
    return !!(env.MUX_SIGNING_KEY_ID && env.MUX_SIGNING_KEY);
}

export function muxUploadsReady(env) {
    return !!(env.MUX_TOKEN_ID && env.MUX_TOKEN_SECRET);
}

// DER: a length, and an element of a type with its bytes
function derLength(n) {
    if (n < 0x80) return [n];
    const out = [];
    while (n > 0) {
        out.unshift(n & 0xff);
        n >>= 8;
    }
    return [0x80 | out.length, ...out];
}
function der(type, bytes) {
    return [type, ...derLength(bytes.length), ...bytes];
}

// Mux gives the key as base64 of a PEM: PKCS#1 ("RSA PRIVATE KEY") or PKCS#8
function pkcs8(keyB64) {
    let pem = keyB64.trim();
    if (!pem.includes('-----BEGIN')) pem = atob(pem);
    const pkcs1 = pem.includes('BEGIN RSA PRIVATE KEY');
    const b64 = pem.replace(/-----[^-]+-----/g, '').replace(/\s+/g, '');
    const raw = Uint8Array.from(atob(b64), (c) => c.charCodeAt(0));
    if (!pkcs1) return raw;
    // PrivateKeyInfo { version 0, AlgorithmIdentifier { rsaEncryption, NULL }, OCTET STRING { RSAPrivateKey } }
    const algorithm = der(0x30, [0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00]);
    return new Uint8Array(der(0x30, [0x02, 0x01, 0x00, ...algorithm, ...der(0x04, [...raw])]));
}

let cachedKey = null;

async function signingKey(env) {
    if (!cachedKey)
        cachedKey = await crypto.subtle.importKey('pkcs8', pkcs8(env.MUX_SIGNING_KEY),
            { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' }, false, ['sign']);
    return cachedKey;
}

// a token for a playback id: aud "v" (video), "t" (thumbnail)
export async function muxToken(env, playbackId, audience = 'v', seconds = 6 * 3600) {
    const header = { alg: 'RS256', typ: 'JWT', kid: env.MUX_SIGNING_KEY_ID };
    const claims = { sub: playbackId, aud: audience, exp: Math.floor(Date.now() / 1000) + seconds, kid: env.MUX_SIGNING_KEY_ID };
    const unsigned = b64urlText(JSON.stringify(header)) + '.' + b64urlText(JSON.stringify(claims));
    const sig = await crypto.subtle.sign('RSASSA-PKCS1-v1_5', await signingKey(env), new TextEncoder().encode(unsigned));
    return unsigned + '.' + b64url(new Uint8Array(sig));
}

export async function muxStreamUrl(env, playbackId, seconds) {
    return `https://stream.mux.com/${encodeURIComponent(playbackId)}.m3u8?token=${await muxToken(env, playbackId, 'v', seconds)}`;
}

// ---- uploads from the admin page (straight from the browser to Mux) ----

async function muxApi(env, method, path, payload) {
    const r = await fetch('https://api.mux.com' + path, {
        method,
        headers: {
            authorization: 'Basic ' + btoa(`${env.MUX_TOKEN_ID}:${env.MUX_TOKEN_SECRET}`),
            'content-type': 'application/json',
        },
        body: payload ? JSON.stringify(payload) : undefined,
    });
    const data = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(data?.error?.messages?.join(' ') || `Mux answered ${r.status}`);
    return data.data;
}

// a place to upload one file to; signed playback only
export async function muxCreateUpload(env, corsOrigin) {
    return muxApi(env, 'POST', '/video/v1/uploads', {
        cors_origin: corsOrigin,
        new_asset_settings: { playback_policy: ['signed'], video_quality: 'basic' },
    });
}

// where an upload is: {state, playbackId, duration}
export async function muxUploadState(env, uploadId) {
    const upload = await muxApi(env, 'GET', `/video/v1/uploads/${encodeURIComponent(uploadId)}`);
    if (!upload.asset_id) return { state: upload.status === 'errored' ? 'errored' : 'uploading' };
    const asset = await muxApi(env, 'GET', `/video/v1/assets/${encodeURIComponent(upload.asset_id)}`);
    const signed = (asset.playback_ids || []).find((p) => p.policy === 'signed');
    return {
        state: asset.status === 'ready' ? 'ready' : asset.status === 'errored' ? 'errored' : 'processing',
        assetId: asset.id,
        playbackId: signed?.id || '',
        duration: Math.round(asset.duration || 0),
    };
}
