// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// How a film is sold, and what a buyer's code lets them watch.
//
// film.sales: {
//   premiere: { enabled, amount, showtime, until, together },   // a showing: on sale now, watched in its window
//   rental:   { enabled, amount, hours, from },                 // `hours` from the first play
//   purchase: { enabled, amount, from },                        // theirs, whenever
//   tips:     { enabled, minimum, suggested: [cents…] },        // on top of a ticket, or alone when free
//   free:     false,                                            // anyone may watch it
//   exclude:  ['FR'],                                           // countries you hold no rights in
//   stopped:  false                                             // no longer sold (buyers keep theirs)
// }
// Amounts in cents; times in milliseconds since 1970.

export const KINDS = ['premiere', 'rental', 'purchase'];

export const OFFER_NAMES = { premiere: 'Premiere ticket', rental: 'Rental', purchase: 'Purchase', screener: 'Press screener' };

// the offers a viewer can see now (sold or coming)
export function offersOf(film, at = Date.now()) {
    const s = film.sales || {};
    const out = [];
    if (s.free) out.push({ id: 'free', kind: 'free', amount: 0 });
    for (const kind of KINDS) {
        const o = s[kind];
        if (!o || !o.enabled || !(o.amount > 0)) continue;
        if (kind === 'premiere') {
            if (o.until && at > o.until) continue; // the window is over
            out.push({ id: kind, kind, amount: o.amount, showtime: o.showtime || null, until: o.until || null,
                together: !!o.together, onSale: !s.stopped });
        } else {
            out.push({ id: kind, kind, amount: o.amount, hours: kind === 'rental' ? o.hours || 48 : undefined,
                from: o.from || null, onSale: !s.stopped && (!o.from || at >= o.from) });
        }
    }
    return out;
}

export function tipsOf(film) {
    const t = film.sales?.tips;
    if (!t || !t.enabled) return null;
    return { minimum: t.minimum || 0, suggested: (t.suggested || []).filter((n) => n > 0).slice(0, 4) };
}

// a new code's window for an offer
export function windowFor(film, offer, at = Date.now()) {
    const s = film.sales || {};
    if (offer === 'premiere') return { valid_from: s.premiere?.showtime || at, valid_until: s.premiere?.until || null, hours: null };
    if (offer === 'rental') return { valid_from: at, valid_until: null, hours: s.rental?.hours || 48 };
    return { valid_from: at, valid_until: null, hours: null }; // purchase, tip-only (free film)
}

// can this code play now? {ok} or {error, showtime}
export function check(code, film, at = Date.now()) {
    if (!code || code.revoked) return { error: 'invalid' };
    if (code.film !== film.id) return { error: 'invalid' };
    if (code.valid_from && at < code.valid_from) return { error: 'not_yet', showtime: code.valid_from };
    const until = untilOf(code);
    if (until && at > until) return { error: 'expired', until };
    return { ok: true, until };
}

// when a code stops playing (null: never, or not started yet for a rental)
export function untilOf(code) {
    if (code.hours && code.first_play) return code.first_play + code.hours * 3600 * 1000;
    return code.valid_until || null;
}
