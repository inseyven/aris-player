// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Pepper&Carrot, the free webcomic by David Revoy (CC BY 4.0,
// https://www.peppercarrot.com): an example of an add-on for Leer. One work,
// its episodes as chapters, each episode's pages in the reader's language
// when it has been translated (else in English). The list of episodes comes
// from the site's own index (https://www.peppercarrot.com/0_sources/episodes.json)
// and is kept a few hours.

var SITE = "https://www.peppercarrot.com/0_sources/";
var WORK = "peppercarrot:series";

var words = {
    en: { description: "Pepper, a young witch of the Chaosah school, and her cat Carrot, in a world of magic and potions. A free webcomic: anyone may read, share and adapt it.",
          credit: "Pepper&Carrot by David Revoy, licensed under Creative Commons Attribution 4.0. www.peppercarrot.com" },
    es: { description: "Pepper, una joven bruja de la escuela Chaosah, y su gato Carrot, en un mundo de magia y pociones. Un webcómic libre: cualquiera puede leerlo, compartirlo y adaptarlo.",
          credit: "Pepper&Carrot por David Revoy, con licencia Creative Commons Atribución 4.0. www.peppercarrot.com" },
    de: { description: "Pepper, eine junge Hexe der Chaosah-Schule, und ihr Kater Carrot, in einer Welt voller Magie und Tränke. Ein freier Webcomic: Jeder darf ihn lesen, teilen und bearbeiten.",
          credit: "Pepper&Carrot von David Revoy, lizenziert unter Creative Commons Namensnennung 4.0. www.peppercarrot.com" },
    fr: { description: "Pepper, une jeune sorcière de l’école Chaosah, et son chat Carrot, dans un monde de magie et de potions. Un webcomic libre : chacun peut le lire, le partager et l’adapter.",
          credit: "Pepper&Carrot par David Revoy, sous licence Creative Commons Attribution 4.0. www.peppercarrot.com" },
    it: { description: "Pepper, una giovane strega della scuola Chaosah, e il suo gatto Carrot, in un mondo di magia e pozioni. Un webcomic libero: chiunque può leggerlo, condividerlo e adattarlo.",
          credit: "Pepper&Carrot di David Revoy, con licenza Creative Commons Attribuzione 4.0. www.peppercarrot.com" },
    pt: { description: "Pepper, uma jovem bruxa da escola Chaosah, e o seu gato Carrot, num mundo de magia e poções. Uma webcomic livre: qualquer pessoa a pode ler, partilhar e adaptar.",
          credit: "Pepper&Carrot por David Revoy, com licença Creative Commons Atribuição 4.0. www.peppercarrot.com" },
    ro: { description: "Pepper, o tânără vrăjitoare a școlii Chaosah, și pisicul ei Carrot, într-o lume a magiei și a poțiunilor. O bandă desenată liberă: oricine o poate citi, împărtăși și adapta.",
          credit: "Pepper&Carrot de David Revoy, sub licența Creative Commons Atribuire 4.0. www.peppercarrot.com" }
};
function say() { return words[(aris.language || "en").slice(0, 2)] || words.en }

// the site's codes for a language (most are its ISO code)
function code() {
    var l = (aris.language || "en").slice(0, 2);
    return { zh: "cn", ko: "kr" }[l] || l;
}

function pad(n) { return n < 10 ? "0" + n : String(n) }

// the episodes: [{ name, total_pages, translated_languages }], oldest first
function episodes() {
    var kept = aris.storage.get("episodes");
    if (kept && Date.now() - kept.at < 6 * 3600 * 1000)
        return Promise.resolve(kept.list);
    return aris.http.get(SITE + "episodes.json").then(function (r) {
        if (!r.ok)
            throw new Error("peppercarrot.com answered " + r.status);
        var list = r.json().filter(function (e) {
            return /^ep\d+_[A-Za-z0-9-]+$/.test(e.name) && e.total_pages > 0;
        });
        aris.storage.set("episodes", { at: Date.now(), list: list });
        return list;
    }).catch(function (e) {
        if (kept)
            return kept.list; // (offline: what was kept)
        throw e;
    });
}

function numberOf(e) { return parseInt(e.name.slice(2), 10) }
function titleOf(e) { return e.name.replace(/^ep\d+_/, "").replace(/-/g, " ") }
function langOf(e) {
    var l = code();
    return (e.translated_languages || []).indexOf(l) >= 0 ? l : "en";
}
function file(e, lang, page, res) {
    var n = numberOf(e);
    return SITE + e.name + "/" + res + "/" + lang + "_Pepper-and-Carrot_by-David-Revoy_E" + pad(n)
           + (page === undefined ? "" : "P" + pad(page)) + ".jpg";
}
function cover(e) { return file(e, langOf(e), undefined, "low-res") }
function artOnly(e) {
    return SITE + e.name + "/low-res/gfx-only/gfx_Pepper-and-Carrot_by-David-Revoy_E" + pad(numberOf(e)) + ".jpg";
}

function work(list) {
    var latest = list[list.length - 1];
    return {
        id: WORK, type: "comic", name: "Pepper&Carrot",
        poster: artOnly(list[0]), posterShape: "landscape", background: artOnly(latest),
        description: say().description,
        author: ["David Revoy"], genres: ["Fantasy", "Humour"],
        releaseInfo: "2014–", readingDirection: "ltr",
        links: [{ name: say().credit, url: "https://www.peppercarrot.com" }]
    };
}

aris.catalog(function (q) {
    return episodes().then(function (list) { return { metas: list.length ? [work(list)] : [] } });
});

aris.meta(function (q) {
    if (q.id !== WORK)
        return { meta: null };
    return episodes().then(function (list) {
        var m = work(list);
        m.chapters = list.map(function (e) {
            return { id: "peppercarrot:" + e.name, number: numberOf(e), title: titleOf(e),
                     language: langOf(e), pages: e.total_pages + 1 };
        });
        m.tagline = say().credit;
        return { meta: m };
    });
});

aris.pages(function (q) {
    var name = String(q.id).replace(/^peppercarrot:/, "");
    return episodes().then(function (list) {
        var e = list.filter(function (x) { return x.name === name })[0];
        if (!e)
            throw new Error("no such episode");
        var res = aris.settings().hd ? "hi-res" : "low-res";
        var lang = langOf(e), pages = [];
        // its header (00), then its pages: drawn to be read as one long strip
        for (var p = 0; p <= e.total_pages; p++)
            pages.push(file(e, lang, p, res));
        return { pages: pages, layout: "strip", direction: "ltr" };
    });
});

// a page of its website, pasted: the episode, or all of them
aris.link(function (q) {
    var m = /\/webcomic\/([^\/?#]+?)(?:\.html)?(?:[?#].*)?$/.exec(q.url);
    if (!m)
        return { type: "comic", id: WORK };
    return episodes().then(function (list) {
        var e = list.filter(function (x) { return x.name === m[1] })[0];
        return e ? { type: "comic", id: WORK, chapter: "peppercarrot:" + e.name } : { type: "comic", id: WORK };
    });
});
