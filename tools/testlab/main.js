// ARIS Test Lab — films, series and channels made to try ARIS.
// Open films by the Blender Foundation (CC BY), Google's sample clips and
// public test streams (Mux, Apple). Each film is a case: what its links are
// is in its description.

var G = "https://commondatastorage.googleapis.com/gtv-videos-bucket/sample/";
var IMG = G + "images/";
var TR = "&tr=udp%3A%2F%2Ftracker.opentrackr.org%3A1337&tr=udp%3A%2F%2Fexplodie.org%3A6969" +
         "&tr=udp%3A%2F%2Ftracker.leechers-paradise.org%3A6969&tr=wss%3A%2F%2Ftracker.openwebtorrent.com" +
         "&ws=https%3A%2F%2Fwebtorrent.io%2Ftorrents%2F";
function magnet(hash, name) { return "magnet:?xt=urn:btih:" + hash + "&dn=" + encodeURIComponent(name) + TR }

var es = aris.language === "es";
function say(en, s) { return es ? s : en }

// ---- the films: each one a case ------------------------------------------------

var FILMS = [
    { id: "lab:bbb", name: "Big Buck Bunny", year: 2008, genre: "Direct", runtime: "10 min",
      poster: IMG + "BigBuckBunny.jpg", ytId: "aqz-KE-bpKQ",
      case: say("Two versions: a direct link and a torrent. A trailer on YouTube.",
                "Dos versiones: un enlace directo y un torrent. Un tráiler en YouTube."),
      streams: [
          { kind: "direct", name: "Google\n720p", title: "BigBuckBunny.mp4\n💾 150 MB", url: G + "BigBuckBunny.mp4" },
          { kind: "torrent", name: "Torrent\n1080p", title: "Big Buck Bunny\n👤 seeds vary",
            url: magnet("dd8255ecdc7ca55fb0bbf81323d87062db1f6d1c", "Big Buck Bunny") }] },
    { id: "lab:sintel", name: "Sintel", year: 2010, genre: "Direct", runtime: "15 min",
      poster: IMG + "Sintel.jpg", ytId: "eRsGyueVLvQ",
      case: say("A big file (1080p MKV, about 1 GB) and a smaller one; a torrent with its subtitles inside.",
                "Un archivo grande (MKV 1080p, cerca de 1 GB) y otro más pequeño; un torrent con sus subtítulos dentro."),
      streams: [
          { kind: "direct", name: "Blender\n1080p", title: "Sintel.2010.1080p.mkv\n💾 1.1 GB",
            url: "https://download.blender.org/durian/movies/Sintel.2010.1080p.mkv" },
          { kind: "direct", name: "Google\n720p", title: "Sintel.mp4\n💾 180 MB", url: G + "Sintel.mp4" },
          { kind: "torrent", name: "Torrent\n720p", title: "Sintel (with subtitles)\n👤 seeds vary",
            url: magnet("08ada5a7a6183aae1e09d831df6748d566095a10", "Sintel") }] },
    { id: "lab:tos", name: "Tears of Steel", year: 2012, genre: "Torrent", runtime: "12 min",
      poster: IMG + "TearsOfSteel.jpg", ytId: "R6MlUcmOul8",
      case: say("A torrent first, then two direct links. Subtitles from the add-on in six languages.",
                "Primero un torrent, luego dos enlaces directos. Subtítulos del add-on en seis idiomas."),
      subtitles: [["en", "eng"], ["es", "spa"], ["de", "ger"], ["fr-orig", "fre"], ["it", "ita"], ["PT-PT", "por"]].map(function (l) {
          return { id: "tos-" + l[0], lang: l[1], url: "https://download.blender.org/demo/movies/ToS/subtitles/TOS-" + l[0] + ".srt" };
      }),
      streams: [
          { kind: "torrent", name: "Torrent\n1080p", title: "Tears of Steel\n👤 seeds vary",
            url: magnet("209c8226b299b308beaf2b9cd3fb49212dbd13ec", "Tears of Steel") },
          { kind: "direct", name: "Blender\n720p", title: "tears_of_steel_720p.mov\n💾 372 MB",
            url: "https://download.blender.org/demo/movies/ToS/tears_of_steel_720p.mov" },
          { kind: "direct", name: "Google\n720p", title: "TearsOfSteel.mp4\n💾 185 MB", url: G + "TearsOfSteel.mp4" }] },
    { id: "lab:ed", name: "Elephants Dream", year: 2006, genre: "Direct", runtime: "11 min",
      poster: "https://download.blender.org/ED/cover.jpg",
      case: say("Direct links only, three sizes (104 MB to 170 MB): Blender's server takes a download up again where it stopped.",
                "Solo enlaces directos, tres tamaños (de 104 MB a 170 MB): el servidor de Blender retoma una descarga donde se quedó."),
      streams: [{ kind: "direct", name: "Blender\n720p", title: "elephantsdream-720-h264-st-aac.mov\n💾 152 MB",
                  url: "https://download.blender.org/ED/elephantsdream-720-h264-st-aac.mov" },
                { kind: "direct", name: "Blender\n480p", title: "elephantsdream-480-h264-st-aac.mov\n💾 104 MB",
                  url: "https://download.blender.org/ED/elephantsdream-480-h264-st-aac.mov" },
                { kind: "direct", name: "Google\n720p", title: "ElephantsDream.mp4\n💾 170 MB", url: G + "ElephantsDream.mp4" }] },
    { id: "lab:hls", name: say("Only a stream", "Solo un directo"), year: 2024, genre: "Stream", runtime: "10 min",
      poster: IMG + "ForBiggerBlazes.jpg",
      case: say("An HLS stream (Mux test stream): it plays, but it cannot be downloaded.",
                "Un directo HLS (prueba de Mux): se reproduce, pero no se puede descargar."),
      streams: [{ kind: "direct", name: "Mux\nHLS", title: "x36xhzz.m3u8", url: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8" }] },
    { id: "lab:bipbop", name: say("Languages and subtitles", "Idiomas y subtítulos"), year: 2024, genre: "Stream", runtime: "30 min",
      poster: IMG + "ForBiggerFun.jpg",
      case: say("Apple's test stream: several audio tracks and subtitles inside the stream, several qualities.",
                "El directo de prueba de Apple: varias pistas de audio y subtítulos dentro del directo, varias calidades."),
      streams: [{ kind: "direct", name: "Apple\nHLS", title: "bipbop advanced (fMP4)",
                  url: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8" }] },
    { id: "lab:broken", name: say("A broken link", "Un enlace roto"), year: 2024, genre: "Broken", runtime: "1 min",
      poster: IMG + "ForBiggerMeltdowns.jpg",
      case: say("Its only link answers 404: playing and downloading it should say so.",
                "Su único enlace responde 404: al reproducirlo y al descargarlo debe decirlo."),
      streams: [{ kind: "direct", name: "Google\n720p", title: "DoesNotExist.mp4", url: G + "DoesNotExist.mp4" }] },
    { id: "lab:fallback", name: say("Broken, then good", "Roto y luego bueno"), year: 2024, genre: "Broken", runtime: "1 min",
      poster: IMG + "ForBiggerJoyrides.jpg",
      case: say("The first link is broken, the second works: ARIS should go on to the second.",
                "El primer enlace está roto y el segundo funciona: ARIS debería pasar al segundo."),
      streams: [{ kind: "direct", name: "Google\n1080p", title: "Gone.mp4", url: G + "Gone.mp4" },
                { kind: "direct", name: "Google\n720p", title: "ForBiggerJoyrides.mp4\n💾 2.5 MB", url: G + "ForBiggerJoyrides.mp4" }] },
    { id: "lab:youtube", name: say("Only on YouTube", "Solo en YouTube"), year: 2008, genre: "Other", runtime: "10 min",
      poster: IMG + "BigBuckBunny.jpg",
      case: say("A YouTube video as its only version.", "Un vídeo de YouTube como única versión."),
      streams: [{ kind: "youtube", name: "YouTube", title: "Big Buck Bunny", ytId: "aqz-KE-bpKQ" }] },
    { id: "lab:external", name: say("Only on the web", "Solo en la web"), year: 2010, genre: "Other", runtime: "15 min",
      poster: IMG + "Sintel.jpg",
      case: say("A page to open in the browser, nothing to play here.", "Una página para abrir en el navegador, nada que reproducir aquí."),
      streams: [{ kind: "external", name: "Web", title: "durian.blender.org", externalUrl: "https://durian.blender.org/" }] },
    { id: "lab:short", name: say("Short clip", "Clip corto"), year: 2013, genre: "Direct", runtime: "15 s",
      poster: IMG + "ForBiggerEscapes.jpg",
      case: say("15 seconds, 2 MB: to try downloads and the end of a film in a moment.",
                "15 segundos, 2 MB: para probar descargas y el final de una película en un momento."),
      streams: [{ kind: "direct", name: "Google\n720p", title: "ForBiggerEscapes.mp4\n💾 2 MB", url: G + "ForBiggerEscapes.mp4" }] },
    { id: "lab:own", name: say("Your own link", "Tu enlace"), year: 2026, genre: "Other", runtime: "",
      poster: IMG + "WhatCarCanYouGetForAGrand.jpg",
      case: say("The link in this add-on's settings (“A link of your own”).", "El enlace de los ajustes de este add-on («Un enlace tuyo»)."),
      streams: [] }
];

// ---- the series ------------------------------------------------------------------

var CLIPS = [["ForBiggerBlazes", "Blazes"], ["ForBiggerEscapes", "Escapes"], ["ForBiggerFun", "Fun"],
             ["ForBiggerJoyrides", "Joyrides"], ["ForBiggerMeltdowns", "Meltdowns"]];
var CARS = [["SubaruOutbackOnStreetAndDirt", "Subaru Outback"], ["VolkswagenGTIReview", "Volkswagen GTI"],
            ["WeAreGoingOnBullrun", "Bullrun"], ["WhatCarCanYouGetForAGrand", "A car for a grand"]];
var OPEN = [["BigBuckBunny", "Big Buck Bunny"], ["ElephantsDream", "Elephants Dream"], ["Sintel", "Sintel"], ["TearsOfSteel", "Tears of Steel"]];

function day(n) { var d = new Date(Date.now() + n * 86400000); return d.toISOString().slice(0, 10) + "T00:00:00.000Z" }

var SERIES = [
    { id: "lab:clips", name: say("Short episodes", "Capítulos cortos"), poster: IMG + "ForBiggerBlazes.jpg",
      case: say("Two seasons and a special, 15 s to 10 min each: for “Up next”, seen marks and downloading a whole season. One episode comes out next week.",
                "Dos temporadas y un especial, de 15 s a 10 min cada uno: para «A continuación», las marcas de visto y descargar una temporada entera. Un capítulo sale la semana que viene."),
      videos: CLIPS.map(function (c, i) { return { season: 1, episode: i + 1, title: c[1], file: c[0], released: day(-60 + i * 7) } })
          .concat(CARS.map(function (c, i) { return { season: 2, episode: i + 1, title: c[1], file: c[0], released: day(-14 + i * 7) } }))
          .concat([{ season: 0, episode: 1, title: say("A special", "Un especial"), file: "ForBiggerFun", released: day(-30) }]) },
    { id: "lab:open", name: say("Open movies", "Películas libres"), poster: IMG + "TearsOfSteel.jpg",
      case: say("The Blender Foundation's films as one season: long episodes, direct links.",
                "Las películas de la Blender Foundation como una temporada: capítulos largos, enlaces directos."),
      videos: OPEN.map(function (c, i) { return { season: 1, episode: i + 1, title: c[1], file: c[0], released: day(-400 + i * 30) } }) }
];

// ---- the channels ------------------------------------------------------------------

var CHANNELS = [
    { id: "lab:tv:mux", name: "Mux Test", logo: IMG + "ForBiggerBlazes.jpg", url: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8" },
    { id: "lab:tv:apple", name: "Apple Bip Bop", logo: IMG + "ForBiggerFun.jpg",
      url: "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8" }
];

// ---- a long catalog: 300 films, for pages, filters and search -------------------

var GENRES = ["Drama", "Comedy", "Horror", "Science fiction", "Documentary", "Animation"];
var PICS = ["BigBuckBunny", "ElephantsDream", "Sintel", "TearsOfSteel", "ForBiggerBlazes", "ForBiggerEscapes",
            "ForBiggerFun", "ForBiggerJoyrides", "ForBiggerMeltdowns", "SubaruOutbackOnStreetAndDirt",
            "VolkswagenGTIReview", "WeAreGoingOnBullrun", "WhatCarCanYouGetForAGrand"];
var WORDS = ["Night", "River", "Glass", "North", "Harbour", "Paper", "Salt", "Winter", "Orchard", "Lantern", "Echo", "Signal"];
function many(n) {
    var g = GENRES[n % GENRES.length];
    return { id: "lab:many:" + n, type: "movie", name: WORDS[n % 12] + " " + WORDS[(n * 7 + 3) % 12] + " " + (n + 1),
             genres: [g], releaseInfo: String(1960 + (n * 13) % 66), poster: IMG + PICS[n % PICS.length] + ".jpg",
             description: say("Film number ", "Película número ") + (n + 1) + " · " + g };
}

// ---- answers ---------------------------------------------------------------------------

function filmMeta(f) {
    var m = { id: f.id, type: "movie", name: f.name, poster: f.poster, background: f.poster, posterShape: "poster",
              genres: [f.genre], year: f.year, releaseInfo: String(f.year), runtime: f.runtime,
              description: f.case, tagline: say("A test case", "Un caso de prueba"),
              director: ["Blender Foundation"], cast: ["ARIS"], country: "NL" };
    if (f.ytId)
        m.trailerStreams = [{ title: say("Trailer", "Tráiler"), ytId: f.ytId }];
    return m;
}
function seriesMeta(s) {
    return { id: s.id, type: "series", name: s.name, poster: s.poster, background: s.poster, description: s.case,
             genres: ["Test"], releaseInfo: "2024–", year: 2024,
             videos: s.videos.map(function (v) {
                 return { id: s.id + ":" + v.season + ":" + v.episode, title: v.title, season: v.season, episode: v.episode,
                          released: v.released, thumbnail: IMG + v.file + ".jpg",
                          overview: say("Episode with the clip ", "Capítulo con el clip ") + v.file + ".mp4" };
             }) };
}
function find(list, id) { for (var i = 0; i < list.length; i++) if (list[i].id === id) return list[i]; return null }

aris.catalog(function (q) {
    var extra = q.extra || {};
    var list;
    if (q.id === "cases") list = FILMS.map(filmMeta);
    else if (q.id === "series") list = SERIES.map(seriesMeta);
    else if (q.id === "channels") list = CHANNELS.map(function (c) { return { id: c.id, type: "tv", name: c.name, poster: c.logo, posterShape: "square" } });
    else { list = []; for (var n = 0; n < 300; n++) list.push(many(n)) }
    if (extra.genre)
        list = list.filter(function (m) { return (m.genres || []).indexOf(extra.genre) >= 0 });
    if (extra.search) {
        var s = String(extra.search).toLowerCase();
        list = list.filter(function (m) { return m.name.toLowerCase().indexOf(s) >= 0 });
    }
    var skip = Number(extra.skip || 0);
    return { metas: list.slice(skip, skip + 100) };
});

aris.meta(function (q) {
    var f = find(FILMS, q.id);
    if (f) return { meta: filmMeta(f) };
    var s = find(SERIES, q.id);
    if (s) return { meta: seriesMeta(s) };
    var c = find(CHANNELS, q.id);
    if (c) return { meta: { id: c.id, type: "tv", name: c.name, poster: c.logo, posterShape: "square",
                            description: say("A public test stream.", "Un directo público de prueba.") } };
    if (q.id.indexOf("lab:many:") === 0) return { meta: many(Number(q.id.slice(9))) };
    return { meta: null };
});

function streamsOf(q) {
    var settings = aris.settings();
    var keep = settings.quality || "all";
    var f = find(FILMS, q.id);
    if (f) {
        var list = f.streams;
        if (f.id === "lab:own")
            list = settings.own ? [{ kind: "direct", name: say("Yours", "Tuyo"), title: settings.own, url: settings.own }] : [];
        return list.filter(function (s) { return keep === "all" || s.kind !== (keep === "direct" ? "torrent" : "direct") })
                   .map(function (s) {
                       var out = { name: s.name, title: s.title };
                       if (s.url) out.url = s.url;
                       if (s.ytId) out.ytId = s.ytId;
                       if (s.externalUrl) out.externalUrl = s.externalUrl;
                       return out;
                   });
    }
    var c = find(CHANNELS, q.id);
    if (c) return [{ name: "Live", title: c.name, url: c.url, behaviorHints: { notWebReady: true } }];
    // an episode: "lab:clips:1:3"
    var p = q.id.split(":");
    var s = find(SERIES, p[0] + ":" + p[1]);
    if (s) {
        var v = s.videos.filter(function (x) { return x.season === Number(p[2]) && x.episode === Number(p[3]) })[0];
        if (v) return [{ name: "Google\n720p", title: v.file + ".mp4", url: G + v.file + ".mp4" }];
    }
    if (q.id.indexOf("lab:many:") === 0)
        return [{ name: "Google\n720p", title: "ForBiggerBlazes.mp4\n💾 2.5 MB", url: G + "ForBiggerBlazes.mp4" }];
    return [];
}

aris.stream(function (q) {
    var out = { streams: streamsOf(q) };
    return aris.settings().slow ? aris.delay(6000).then(function () { return out }) : out;
});

aris.subtitles(function (q) {
    var f = find(FILMS, q.id);
    return { subtitles: f && f.subtitles ? f.subtitles : [] };
});

// ---- its tab: the cases, and a check of every link --------------------------------

function allLinks() {
    var links = [];
    FILMS.forEach(function (f) { f.streams.forEach(function (s) { if (s.url && s.url.indexOf("http") === 0) links.push({ what: f.name, url: s.url }) }) });
    OPEN.concat(CLIPS, CARS).forEach(function (c) { links.push({ what: c[1], url: G + c[0] + ".mp4" }) });
    return links;
}

aris.action(function (q) {
    if (q.name !== "check")
        return { message: "?" };
    return aris.task(function* () {
        var links = allLinks(), bad = [], good = 0;
        for (var i = 0; i < links.length; i++) {
            var status = 0;
            try {
                var r = yield aris.http.request("HEAD", links[i].url, {});
                status = r.status;
            } catch (e) { status = 0 }
            var expected = links[i].url.indexOf("DoesNotExist") >= 0 || links[i].url.indexOf("Gone.mp4") >= 0;
            if ((status >= 200 && status < 400) !== !expected) bad.push(links[i].what + " (" + (status || "—") + ")");
            else good++;
        }
        aris.storage.set("check", { at: Date.now(), good: good, bad: bad });
        return { message: bad.length === 0 ? say("All links answer as they should", "Todos los enlaces responden como deben")
                                           : say(bad.length + " links do not answer as they should", bad.length + " enlaces no responden como deben"),
                 refresh: true };
    });
});

aris.page(function (q) {
    var check = aris.storage.get("check");
    var films = FILMS.map(function (f) { return { type: "movie", id: f.id, title: f.name, subtitle: f.genre, image: f.poster, action: "open" } });
    var sections = [
        { type: "chips", items: [
            { title: say("Cases", "Casos"), selected: q.path === "", action: { page: "", replace: true } },
            { title: say("Long catalog", "Catálogo largo"), selected: q.path === "many", action: { page: "many", replace: true } } ] }
    ];
    if (q.path === "many") {
        sections.push({ type: "row", title: say("A long catalog", "Un catálogo largo"), shape: "poster", catalog: { id: "many", type: "movie" } });
        sections.push({ type: "row", title: "Drama", shape: "poster", catalog: { id: "many", type: "movie", genre: "Drama" } });
        return { title: say("ARIS Test Lab", "Laboratorio de pruebas"), sections: sections };
    }
    sections.push({ type: "marquee", title: say("Today's cases", "Los casos de hoy"), items: FILMS.slice(0, 4).map(function (f) {
        return { type: "movie", id: f.id, title: f.name, image: f.poster, kicker: f.genre, tags: [String(f.year), f.runtime],
                 description: f.case, action: "play", buttons: f.ytId ? [{ title: say("Trailer", "Tráiler"), action: { link: "https://www.youtube.com/watch?v=" + f.ytId } }] : [] };
    }) });
    sections.push({ type: "grid", title: say("Every case", "Todos los casos"), shape: "poster", items: films });
    sections.push({ type: "row", title: say("Series", "Series"), shape: "poster",
                    items: SERIES.map(function (s) { return { type: "series", id: s.id, title: s.name, image: s.poster, action: "open" } }) });
    sections.push({ type: "row", title: say("Channels", "Canales"), shape: "square",
                    items: CHANNELS.map(function (c) { return { type: "tv", id: c.id, title: c.name, image: c.logo, action: "play" } }) });
    sections.push({ type: "tickets", title: say("Coming soon", "Próximamente"), items: [
        { type: "series", id: "lab:clips", title: say("Short episodes · S2 E4", "Capítulos cortos · T2 E4"), kicker: say("New episode", "Capítulo nuevo"), date: day(7).slice(0, 10) },
        { title: say("Check every link", "Comprobar los enlaces"), stub: "✓", action: { call: "check" } } ] });
    sections.push({ type: "text", title: say("Its links", "Sus enlaces"),
                    text: check ? say("Last checked: ", "Última comprobación: ") + new Date(check.at).toLocaleString() + " · " + check.good + " OK" +
                                  (check.bad.length ? " · " + say("not as expected: ", "no como se esperaba: ") + check.bad.join(", ") : "")
                                : say("The open films and test streams are on other people's servers: if a case fails, check its links first.",
                                      "Las películas libres y los directos de prueba están en servidores ajenos: si un caso falla, comprueba antes sus enlaces."),
                    actions: [{ title: say("Check links", "Comprobar enlaces"), action: { call: "check" } },
                              { title: say("Settings", "Ajustes"), action: { settings: true } }] });
    sections.push({ type: "credits", title: say("Credits", "Créditos"), lines: [
        { role: say("Open movies", "Películas libres"), name: "© Blender Foundation · CC BY" },
        { role: say("Sample clips", "Clips de muestra"), name: "Google (gtv-videos-bucket)" },
        { role: say("Test streams", "Directos de prueba"), name: "Mux · Apple" } ] });
    return { title: say("ARIS Test Lab", "Laboratorio de pruebas"), subtitle: FILMS.length + say(" cases", " casos"), sections: sections };
});
