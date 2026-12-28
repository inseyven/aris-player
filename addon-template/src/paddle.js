// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Paddle: it sells for you (it is the seller of record): the checkout, the
// VAT of each country, receipts, refunds and your payouts. This add-on asks
// it for a checkout, hears when it is paid, and keeps what it left you.

import { hmacHex, same } from './util.js';

export function paddleReady(env) {
    return !!(env.PADDLE_API_KEY && env.PADDLE_CLIENT_TOKEN && env.PADDLE_WEBHOOK_SECRET);
}

export function paddleSandbox(env) {
    return (env.PADDLE_ENV || 'sandbox') !== 'live';
}

function api(env) {
    return paddleSandbox(env) ? 'https://sandbox-api.paddle.com' : 'https://api.paddle.com';
}

async function paddle(env, method, path, payload) {
    const r = await fetch(api(env) + path, {
        method,
        headers: { authorization: `Bearer ${env.PADDLE_API_KEY}`, 'content-type': 'application/json' },
        body: payload ? JSON.stringify(payload) : undefined,
    });
    const data = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(data?.error?.detail || `Paddle answered ${r.status}`);
    return data.data;
}

// a transaction for a ticket (and a tip): its checkout opens on your
// add-on's /pay page (your default payment link in Paddle)
export async function paddleCheckout(env, { session, film, offerName, amount, tip, currency, studio }) {
    const product = { name: film.title, tax_category: env.PADDLE_TAX_CATEGORY || 'standard' };
    const items = [{
        quantity: 1,
        price: {
            name: offerName,
            description: `${film.title} — ${offerName}`,
            unit_price: { amount: String(amount), currency_code: currency },
            product,
        },
    }];
    if (tip > 0)
        items.push({
            quantity: 1,
            price: {
                name: 'Tip',
                description: `A tip for ${studio}`,
                unit_price: { amount: String(tip), currency_code: currency },
                product: { name: `Tip for ${studio}`, tax_category: env.PADDLE_TAX_CATEGORY || 'standard' },
            },
        });
    const txn = await paddle(env, 'POST', '/transactions', { items, custom_data: { session, film: film.id } });
    if (!txn.checkout?.url)
        throw new Error('Paddle has no default payment link: set it to this add-on’s /pay page (Checkout settings).');
    return { txn: txn.id, url: txn.checkout.url };
}

// the transaction once paid, with its buyer and address: what is kept of it
export async function paddleTransaction(env, id) {
    const t = await paddle(env, 'GET', `/transactions/${encodeURIComponent(id)}?include=customer,address`);
    const totals = t.details?.totals || {};
    return {
        status: t.status,
        session: t.custom_data?.session,
        email: t.customer?.email || '',
        country: t.address?.country_code || '',
        total: Number(totals.grand_total || totals.total || 0),
        tax: Number(totals.tax || 0),
        fee: Number(totals.fee || 0),
        earnings: Number(totals.earnings || 0),
        invoice: t.invoice_number || '',
    };
}

// a full refund (a country you do not sell in)
export async function paddleRefund(env, txn, reason) {
    return paddle(env, 'POST', '/adjustments', { action: 'refund', transaction_id: txn, reason, type: 'full' });
}

// Paddle-Signature: ts=…;h1=… — HMAC-SHA256 of "ts:body"; five minutes either way
export async function paddleVerify(env, request, raw) {
    const header = request.headers.get('paddle-signature') || '';
    const parts = Object.fromEntries(header.split(';').map((p) => p.split('=')).filter((p) => p.length === 2));
    const ts = Number(parts.ts);
    if (!ts || Math.abs(Date.now() / 1000 - ts) > 300) return false;
    const expected = await hmacHex(env.PADDLE_WEBHOOK_SECRET, `${parts.ts}:${raw}`);
    return header.split(';').some((p) => p.startsWith('h1=') && same(p.slice(3), expected));
}
