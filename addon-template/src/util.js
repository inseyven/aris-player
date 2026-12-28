// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Small helpers shared by every part of the add-on.

const enc = new TextEncoder();

export function json(data, status = 200, headers = {}) {
    return new Response(JSON.stringify(data), {
        status,
        headers: { 'content-type': 'application/json; charset=utf-8', 'access-control-allow-origin': '*', ...headers },
    });
}

export function html(body, status = 200, headers = {}) {
    return new Response(body, {
        status,
        headers: { 'content-type': 'text/html; charset=utf-8', 'x-frame-options': 'DENY', 'referrer-policy': 'no-referrer', ...headers },
    });
}

export function fail(error, status = 400, extra = {}) {
    return json({ error, ...extra }, status);
}

export async function body(request) {
    try {
        return await request.json();
    } catch {
        return {};
    }
}

export function now() {
    return Date.now();
}

export function day(ms = Date.now()) {
    return new Date(ms).toISOString().slice(0, 10);
}

// random letters for ids and keys (base64url)
export function token(bytes = 24) {
    const b = crypto.getRandomValues(new Uint8Array(bytes));
    return b64url(b);
}

// a code people can type: AAAA-BBBB-CCCC (no 0/O/1/I)
export function code() {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    const b = crypto.getRandomValues(new Uint8Array(12));
    let out = '';
    for (let i = 0; i < 12; i++) {
        if (i && i % 4 === 0) out += '-';
        out += alphabet[b[i] % alphabet.length];
    }
    return out;
}

export function normalizeCode(c) {
    const s = String(c || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
    return s.length === 12 ? s.match(/.{4}/g).join('-') : '';
}

export function b64url(bytes) {
    let s = '';
    for (const b of bytes) s += String.fromCharCode(b);
    return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

export function b64urlText(text) {
    return b64url(enc.encode(text));
}

export async function sha256(text) {
    const d = await crypto.subtle.digest('SHA-256', enc.encode(text));
    return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

export async function hmacHex(secret, text) {
    const key = await crypto.subtle.importKey('raw', enc.encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
    const sig = await crypto.subtle.sign('HMAC', key, enc.encode(text));
    return [...new Uint8Array(sig)].map((b) => b.toString(16).padStart(2, '0')).join('');
}

// the same length and letters, compared in constant time
export function same(a, b) {
    a = String(a || '');
    b = String(b || '');
    if (a.length !== b.length) return false;
    let diff = 0;
    for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
    return diff === 0;
}

export function slug(text) {
    return String(text || '')
        .normalize('NFD')
        .replace(/[̀-ͯ]/g, '')
        .toLowerCase()
        .replace(/[^a-z0-9]+/g, '-')
        .replace(/^-+|-+$/g, '')
        .slice(0, 48) || 'film';
}

export function esc(text) {
    return String(text ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
}

// the add-on's own name for Aris (stable: the studio's name made into an id
// the first time, then kept in the database)
export function origin(request) {
    return new URL(request.url).origin;
}

export function money(cents, currency) {
    try {
        return new Intl.NumberFormat('en', { style: 'currency', currency }).format((cents || 0) / 100);
    } catch {
        return `${((cents || 0) / 100).toFixed(2)} ${currency}`;
    }
}
