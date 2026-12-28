// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// IPTV: the channels of an M3U playlist (the address in its settings, its
// file, or both), in their groups, with their pictures; the list kept for a
// few hours. Its own tab: what is on now, the guide (XMLTV: its address in
// the settings, or the one the playlist names on its own server), the
// channels of each group.

var cache = { key: "", at: 0, channels: [], guideUrl: "", fileGuide: "" };
var guideCache = { url: "", at: 0, byChannel: {} };

var words = {
    en: { all: "All", live: "On now", guide: "Guide", channels: "Channels", settings: "Settings", again: "Try again",
          none: "Your channels, here",
          noneText: "Give IPTV the address of your playlist (M3U), or its file: the one your TV provider gives you, or a list of free channels.",
          empty: "No channels in it", emptyText: "The playlist has no channels ARIS can play. Is it an M3U list, with an address for each channel?",
          guideTitle: "Its TV guide", guideText: "Your playlist file names a TV guide. To see what is on, keep its address in IPTV’s settings.", useGuide: "Use it",
          failed: "The playlist could not be read", count: function (n) { return n === 1 ? "1 channel" : n + " channels" } },
    es: { all: "Todos", live: "En directo", guide: "Guía", channels: "Canales", settings: "Ajustes", again: "Reintentar",
          none: "Tus canales, aquí",
          noneText: "Dale a IPTV la dirección de tu lista (M3U), o su archivo: la que te da tu proveedor de TV, o una lista de canales gratuitos.",
          empty: "No tiene canales", emptyText: "La lista no tiene canales que ARIS pueda reproducir. ¿Es una lista M3U, con una dirección para cada canal?",
          guideTitle: "Su guía de TV", guideText: "Tu archivo de lista nombra una guía de TV. Para ver qué echan, guarda su dirección en los ajustes de IPTV.", useGuide: "Usarla",
          failed: "No se pudo leer la lista", count: function (n) { return n === 1 ? "1 canal" : n + " canales" } },
    de: { all: "Alle", live: "Läuft jetzt", guide: "Programm", channels: "Sender", settings: "Einstellungen", again: "Erneut versuchen",
          none: "Deine Sender, hier",
          noneText: "Gib IPTV die Adresse deiner Playlist (M3U) oder ihre Datei: die deines TV-Anbieters oder eine Liste freier Sender.",
          empty: "Keine Sender darin", emptyText: "Die Playlist hat keine Sender, die ARIS abspielen kann. Ist es eine M3U-Liste mit einer Adresse pro Sender?",
          guideTitle: "Ihr TV-Programm", guideText: "Deine Playlist-Datei nennt ein TV-Programm. Um zu sehen, was läuft, speichere seine Adresse in den Einstellungen von IPTV.", useGuide: "Übernehmen",
          failed: "Die Playlist konnte nicht gelesen werden", count: function (n) { return n === 1 ? "1 Sender" : n + " Sender" } },
    fr: { all: "Toutes", live: "En direct", guide: "Guide", channels: "Chaînes", settings: "Réglages", again: "Réessayer",
          none: "Vos chaînes, ici",
          noneText: "Donnez à IPTV l’adresse de votre playlist (M3U), ou son fichier : celle de votre fournisseur TV, ou une liste de chaînes gratuites.",
          empty: "Aucune chaîne", emptyText: "La playlist n’a aucune chaîne qu’ARIS puisse lire. Est-ce une liste M3U, avec une adresse pour chaque chaîne ?",
          guideTitle: "Son guide TV", guideText: "Votre fichier de playlist indique un guide TV. Pour voir ce qui passe, gardez son adresse dans les réglages d’IPTV.", useGuide: "L’utiliser",
          failed: "Impossible de lire la playlist", count: function (n) { return n === 1 ? "1 chaîne" : n + " chaînes" } },
    it: { all: "Tutti", live: "In diretta", guide: "Guida", channels: "Canali", settings: "Impostazioni", again: "Riprova",
          none: "I tuoi canali, qui",
          noneText: "Dai a IPTV l’indirizzo della tua playlist (M3U), o il suo file: quello del tuo fornitore TV, o un elenco di canali gratuiti.",
          empty: "Nessun canale", emptyText: "La playlist non ha canali che ARIS possa riprodurre. È un elenco M3U, con un indirizzo per ogni canale?",
          guideTitle: "La sua guida TV", guideText: "Il file della tua playlist indica una guida TV. Per vedere cosa danno, salva il suo indirizzo nelle impostazioni di IPTV.", useGuide: "Usala",
          failed: "Impossibile leggere la playlist", count: function (n) { return n === 1 ? "1 canale" : n + " canali" } },
    pt: { all: "Todos", live: "Em direto", guide: "Guia", channels: "Canais", settings: "Definições", again: "Tentar de novo",
          none: "Os teus canais, aqui",
          noneText: "Dá ao IPTV o endereço da tua lista (M3U), ou o seu ficheiro: a do teu fornecedor de TV, ou uma lista de canais gratuitos.",
          empty: "Sem canais", emptyText: "A lista não tem canais que o ARIS possa reproduzir. É uma lista M3U, com um endereço para cada canal?",
          guideTitle: "O seu guia de TV", guideText: "O ficheiro da tua lista indica um guia de TV. Para veres o que está a dar, guarda o endereço dele nas definições do IPTV.", useGuide: "Usá-lo",
          failed: "Não foi possível ler a lista", count: function (n) { return n === 1 ? "1 canal" : n + " canais" } },
    ro: { all: "Toate", live: "Acum", guide: "Ghid", channels: "Canale", settings: "Setări", again: "Încearcă din nou",
          none: "Canalele tale, aici",
          noneText: "Dă-i lui IPTV adresa listei tale (M3U) sau fișierul ei: cea de la furnizorul tău de TV sau o listă de canale gratuite.",
          empty: "Niciun canal", emptyText: "Lista nu are canale pe care ARIS să le poată reda. E o listă M3U, cu o adresă pentru fiecare canal?",
          guideTitle: "Ghidul ei TV", guideText: "Fișierul listei tale numește un ghid TV. Ca să vezi ce rulează, păstrează-i adresa în setările IPTV.", useGuide: "Folosește-l",
          failed: "Lista nu a putut fi citită", count: function (n) { return n === 1 ? "1 canal" : n + " canale" } }
};
function say() { return words[(aris.language || "en").slice(0, 2)] || words.en }

// a channel's id that stays the same from one list to the next (FNV-1a)
function hash(s) {
    var h = 0x811c9dc5;
    for (var i = 0; i < s.length; i++) {
        h ^= s.charCodeAt(i);
        h = Math.imul(h, 0x01000193) >>> 0;
    }
    return h.toString(16);
}

function attribute(line, name) {
    var m = new RegExp(name + '="([^"]*)"', "i").exec(line);
    return m ? m[1].trim() : "";
}

// #EXTM3U url-tvg="…" (its guide), then for each channel #EXTINF:-1 tvg-id="…"
// tvg-logo="…" group-title="…",Name, its options (#EXTVLCOPT), its address
function parse(text) {
    var lines = text.split(/\r?\n/), out = [], seen = {}, info = null, headers = {}, guide = "";
    for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (!line)
            continue;
        if (line.indexOf("#EXTM3U") === 0) {
            guide = (attribute(line, "url-tvg") || attribute(line, "x-tvg-url")).split(",")[0].trim();
        } else if (line.indexOf("#EXTINF") === 0) {
            // (the name after the attributes: their values may hold commas)
            var quote = line.lastIndexOf('"');
            var comma = line.indexOf(",", quote > 0 ? quote : 0);
            info = {
                name: comma >= 0 ? line.slice(comma + 1).trim() : "",
                logo: attribute(line, "tvg-logo"),
                group: attribute(line, "group-title"),
                tvgId: attribute(line, "tvg-id")
            };
            if (!info.name)
                info.name = attribute(line, "tvg-name");
            headers = {};
        } else if (line.indexOf("#EXTVLCOPT:") === 0) {
            var option = line.slice(11), eq = option.indexOf("=");
            var key = option.slice(0, eq).toLowerCase(), value = option.slice(eq + 1);
            if (key === "http-user-agent")
                headers["User-Agent"] = value;
            else if (key === "http-referrer")
                headers["Referer"] = value;
        } else if (line.charAt(0) !== "#") {
            if (info && /^https?:\/\//i.test(line)) {
                var id = "iptv:" + hash((info.tvgId || info.name) + "|" + line);
                if (!seen[id]) {
                    seen[id] = true;
                    out.push({ id: id, name: info.name || line, logo: info.logo, group: info.group, tvgId: info.tvgId,
                               url: line, headers: headers });
                }
            }
            info = null;
            headers = {};
        }
    }
    return { channels: out, guide: guide };
}

function playlist() { return String(aris.settings().playlist || "").trim() }
// the file given in its settings ({ name, size, at }), or null
function playlistFile() {
    var f = aris.settings().playlistFile;
    return f && f.name ? f : null;
}
function hasList() { return !!(playlist() || playlistFile()) }

// the channels of the address and of the file (both: the two lists, once
// each); the address's again after a few hours, the file's when it is new
function channels() {
    var url = playlist(), file = playlistFile();
    var key = url + "|" + (file ? file.at : "");
    if (!url && !file)
        return Promise.resolve([]);
    if (cache.key === key && (!url || Date.now() - cache.at < 6 * 3600 * 1000))
        return Promise.resolve(cache.channels);
    var fromUrl = !url ? Promise.resolve(null) : aris.http.get(url).then(function (r) {
        if (!r.ok)
            throw new Error("the playlist answered " + r.status);
        return parse(r.text);
    }).then(null, function (e) {
        // (with a file, its channels all the same)
        if (!file)
            throw e;
        aris.log("the playlist's address: " + e.message);
        return null;
    });
    var fromFile = !file ? Promise.resolve(null) : aris.file("playlistFile").then(function (text) {
        return text === null ? null : parse(text);
    });
    return Promise.all([fromUrl, fromFile]).then(function (lists) {
        var out = [], seen = {};
        lists.forEach(function (list) {
            if (list)
                list.channels.forEach(function (c) {
                    if (!seen[c.id]) {
                        seen[c.id] = true;
                        out.push(c);
                    }
                });
        });
        var a = lists[0], b = lists[1];
        aris.log((a ? a.channels.length + " channels at the address" : "") + (a && b ? ", " : "")
                 + (b ? b.channels.length + " in the file" : ""));
        cache = { key: key, at: Date.now(), channels: out, guideUrl: a ? a.guide : "", fileGuide: b ? b.guide : "" };
        return out;
    });
}

// what is on each channel (by its id), for the hours around now; none: {}
function guide(list) {
    var url = String(aris.settings().epg || "").trim() || cache.guideUrl || cache.fileGuide;
    if (!url)
        return Promise.resolve({});
    if (guideCache.url === url && Date.now() - guideCache.at < 30 * 60 * 1000)
        return Promise.resolve(guideCache.byChannel);
    var asked = [];
    list.forEach(function (c) {
        if (c.tvgId) asked.push(c.tvgId);
        asked.push(c.name);
    });
    return aris.xmltv(url, { channels: asked.slice(0, 4000), past: 1, hours: 8 }).then(function (g) {
        var byChannel = {};
        list.forEach(function (c) {
            var id = (c.tvgId && g.matched[c.tvgId.toLowerCase()]) || g.matched[c.name.toLowerCase()];
            if (id && g.programmes[id])
                byChannel[c.id] = g.programmes[id];
        });
        aris.log("the guide has " + Object.keys(byChannel).length + " of the channels");
        guideCache = { url: url, at: Date.now(), byChannel: byChannel };
        return byChannel;
    }, function (e) {
        aris.log("no guide: " + e.message);
        // (asked again in a while, not at every page)
        guideCache = { url: url, at: Date.now(), byChannel: {} };
        return {};
    });
}

function onNow(shows, now) {
    for (var i = 0; shows && i < shows.length; i++)
        if (shows[i].start <= now && shows[i].end > now)
            return shows[i];
    return null;
}

function byId(list, id) {
    for (var i = 0; i < list.length; i++)
        if (list[i].id === id)
            return list[i];
    return null;
}

function meta(c) {
    var m = { id: c.id, type: "tv", name: c.name, posterShape: "square", genres: c.group ? [c.group] : [] };
    if (c.logo && /^https?:\/\//i.test(c.logo)) {
        m.poster = c.logo;
        m.logo = c.logo;
    }
    var shows = guideCache.byChannel[c.id], show = onNow(shows, Date.now());
    if (show) {
        m.description = show.title + (show.description ? " — " + show.description : "");
        m.now = { title: show.title, start: show.start, end: show.end };
        var after = onNow(shows, show.end + 1000);
        if (after)
            m.next = { title: after.title, start: after.start, end: after.end };
    }
    return m;
}

function groupsOf(list) {
    var groups = [];
    list.forEach(function (c) {
        if (c.group && groups.indexOf(c.group) < 0)
            groups.push(c.group);
    });
    return groups.sort(function (a, b) { return a.localeCompare(b) });
}

// the playlist's groups, to choose from
aris.manifest(function (manifest) {
    return channels().then(function (list) {
        var groups = groupsOf(list);
        manifest.catalogs.forEach(function (catalog) {
            catalog.extra = [{ name: "genre", options: groups }, { name: "search" }, { name: "skip" }];
        });
        return manifest;
    }, function () { return manifest });
});

aris.catalog(function (q) {
    return channels().then(function (list) {
        var extra = q.extra || {};
        if (extra.genre)
            list = list.filter(function (c) { return c.group === extra.genre });
        if (extra.search) {
            var s = extra.search.toLowerCase();
            list = list.filter(function (c) { return c.name.toLowerCase().indexOf(s) >= 0 });
        }
        var skip = extra.skip || 0;
        list = list.slice(skip, skip + 100);
        // (with what is on each now, when there is a guide)
        return channels().then(guide).then(function () { return { metas: list.map(meta) } });
    });
});

aris.meta(function (q) {
    return channels().then(function (list) {
        var c = byId(list, q.id);
        return { meta: c ? meta(c) : null };
    });
});

aris.stream(function (q) {
    return channels().then(function (list) {
        var c = byId(list, q.id);
        if (!c)
            return { streams: [] };
        var s = { url: c.url, name: "IPTV", title: c.name, behaviorHints: { notWebReady: true } };
        if (Object.keys(c.headers).length > 0)
            s.behaviorHints.proxyHeaders = { request: c.headers };
        return { streams: [s] };
    });
});

// its tab: on now, the guide, the channels; a group of them ("group/<name>")
aris.page(function (q) {
    var t = say();
    if (!hasList())
        return { sections: [{ type: "text", title: t.none, text: t.noneText,
                              actions: [{ title: t.settings, action: { settings: true } }] }] };
    return aris.task(function* () {
        var list;
        try {
            list = yield channels();
        } catch (e) {
            return { sections: [{ type: "text", title: t.failed, text: e.message,
                                  actions: [{ title: t.again, action: { page: q.path, replace: true } },
                                            { title: t.settings, action: { settings: true } }] }] };
        }
        if (list.length === 0)
            return { sections: [{ type: "text", title: t.empty, text: t.emptyText,
                                  actions: [{ title: t.settings, action: { settings: true } }] }] };
        var shows = yield guide(list);
        var groups = groupsOf(list);
        var group = q.path.indexOf("group/") === 0 ? decodeURIComponent(q.path.slice(6)) : "";
        var shown = group ? list.filter(function (c) { return c.group === group }) : list;
        var now = Date.now();
        var sections = [];
        if (groups.length > 1)
            sections.push({ type: "chips", items: [{ title: t.all, selected: !group, action: { page: "", replace: true } }].concat(
                groups.map(function (g) {
                    return { title: g, selected: g === group, action: { page: "group/" + encodeURIComponent(g), replace: true } };
                })) });
        // the guide a file names, out of its reach until it is kept in its
        // settings (an address given by the user)
        if (Object.keys(shows).length === 0 && cache.fileGuide && !cache.guideUrl && !String(aris.settings().epg || "").trim())
            sections.push({ type: "text", title: t.guideTitle, text: t.guideText,
                            actions: [{ title: t.useGuide, action: { settings: true, fill: { epg: cache.fileGuide } } }] });
        // on now, from the guide
        var live = [];
        shown.forEach(function (c) {
            var show = onNow(shows[c.id], now);
            if (show && live.length < 8)
                live.push({ type: "tv", id: c.id, title: show.title, subtitle: c.name + (show.subtitle ? " · " + show.subtitle : ""),
                            description: show.description || "", image: c.logo, background: show.image || "", badge: t.live,
                            start: show.start, end: show.end, action: { play: { type: "tv", id: c.id, title: c.name } } });
        });
        if (live.length > 0)
            sections.push({ type: "hero", items: live });
        var guided = shown.filter(function (c) { return shows[c.id] });
        if (guided.length > 0)
            sections.push({ type: "guide", title: t.guide, channels: guided.slice(0, 150).map(function (c) {
                return { type: "tv", id: c.id, title: c.name, image: c.logo, action: "play", programmes: shows[c.id] };
            }) });
        sections.push({ type: "grid", title: group || t.channels, shape: "square", items: shown.map(function (c) {
            var show = onNow(shows[c.id], now);
            return { type: "tv", id: c.id, title: c.name, image: c.logo, subtitle: show ? show.title : (group ? "" : c.group),
                     progress: show ? (now - show.start) / (show.end - show.start) : -1, action: "play" };
        }) });
        return { title: group, subtitle: t.count(shown.length), sections: sections };
    });
});
