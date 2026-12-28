// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Vigilante: films and series to look through. Information only: no videos,
// no links to them.
//
// - Without a key: series, from TVmaze (CC BY-SA 4.0), in English.
// - With the user's own TMDB key: films too, and all of it in their language.
//
// Its ids are IMDb's (tt…) whenever there is one, which most add-ons know, so
// theirs and these are the same film. This product uses the TMDB API but is
// not endorsed or certified by TMDB.

var MAZE = "https://api.tvmaze.com", TMDB = "https://api.themoviedb.org/3", PICTURES = "https://image.tmdb.org/t/p/";
var HOUR = 3600 * 1000, PAGE = 40;

function key() { return String(aris.settings().tmdbKey || "").trim() }
function lang() { return (aris.language || "en").slice(0, 2) }
function locale() { return { en: "en-US", es: "es-ES", de: "de-DE", fr: "fr-FR", it: "it-IT", pt: "pt-PT", ro: "ro-RO" }[lang()] || "en-US" }
function list(v) { return v === undefined || v === "" ? [] : [].concat(v) }
function plain(s) {
    return String(s || "").replace(/<br\s*\/?>|<\/p>\s*<p>/gi, "\n").replace(/<[^>]+>/g, "")
        .replace(/&nbsp;/g, " ").replace(/&quot;/g, "\"").replace(/&#0?39;/g, "'").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&").trim();
}
// "2026", "2010-2019" or "-1949" → [first, last]
function years(v) {
    var m = /^(\d*)(-?)(\d*)$/.exec(String(v || ""));
    if (!v || !m) return null;
    return m[2] ? [Number(m[1]) || 0, Number(m[3]) || 9999] : [Number(m[1]), Number(m[1])];
}
function day(offset) { return new Date(Date.now() + offset * 24 * HOUR).toISOString().slice(0, 10) }

// ---- kept for a while (its own storage; too full: the oldest go) -----------------
function kept(name, hours) {
    var v = aris.storage.get(name);
    return v && Date.now() - v.at < hours * HOUR ? v.value : null;
}
function keep(name, value) {
    try { aris.storage.set(name, { at: Date.now(), value: value }) } catch (e) {
        aris.storage.remove("ids");
        try { aris.storage.set(name, { at: Date.now(), value: value }) } catch (e2) { aris.log("not kept: " + name) }
    }
}
// asked once at a time: whoever asks meanwhile gets the same answer
var asking = {};
function once(name, start) {
    if (!asking[name]) {
        var done = function () { delete asking[name] };
        asking[name] = start();
        asking[name].then(done, done);
    }
    return asking[name];
}

// ---- TVmaze ------------------------------------------------------------------------
// (it takes 20 requests every 10 seconds; told to wait, it waits once)
function maze(path, again) {
    return aris.http.get(MAZE + path).then(function (r) {
        if (r.status === 429 && !again) return aris.delay(5000).then(function () { return maze(path, true) });
        if (r.status === 404) return null;
        if (!r.ok) throw new Error("TVmaze answered " + r.status);
        return r.json();
    });
}
var GENRES = {
    "Action": ["Acción", "Action", "Action", "Azione", "Ação", "Acțiune"], "Adventure": ["Aventura", "Abenteuer", "Aventure", "Avventura", "Aventura", "Aventură"],
    "Anime": ["Anime", "Anime", "Anime", "Anime", "Anime", "Anime"], "Comedy": ["Comedia", "Komödie", "Comédie", "Commedia", "Comédia", "Comedie"],
    "Crime": ["Crimen", "Krimi", "Policier", "Crime", "Crime", "Crimă"], "Drama": ["Drama", "Drama", "Drame", "Dramma", "Drama", "Dramă"],
    "Family": ["Familia", "Familie", "Famille", "Famiglia", "Família", "Familie"], "Fantasy": ["Fantasía", "Fantasy", "Fantastique", "Fantasy", "Fantasia", "Fantezie"],
    "History": ["Historia", "Geschichte", "Histoire", "Storia", "História", "Istorie"], "Horror": ["Terror", "Horror", "Horreur", "Horror", "Terror", "Groază"],
    "Legal": ["Abogados", "Justiz", "Judiciaire", "Legale", "Tribunal", "Avocați"], "Medical": ["Médicos", "Arztserie", "Médical", "Medico", "Médicos", "Medical"],
    "Music": ["Música", "Musik", "Musique", "Musica", "Música", "Muzică"], "Mystery": ["Misterio", "Mystery", "Mystère", "Mistero", "Mistério", "Mister"],
    "Romance": ["Romance", "Romanze", "Romance", "Romantico", "Romance", "Dragoste"], "Science-Fiction": ["Ciencia ficción", "Science-Fiction", "Science-fiction", "Fantascienza", "Ficção científica", "SF"],
    "Supernatural": ["Sobrenatural", "Übernatürliches", "Surnaturel", "Soprannaturale", "Sobrenatural", "Supranatural"], "Thriller": ["Thriller", "Thriller", "Thriller", "Thriller", "Thriller", "Thriller"],
    "War": ["Bélica", "Krieg", "Guerre", "Guerra", "Guerra", "Război"], "Western": ["Western", "Western", "Western", "Western", "Western", "Western"]
};
function genre(g) { var i = ["es", "de", "fr", "it", "pt", "ro"].indexOf(lang()); return i >= 0 && GENRES[g] ? GENRES[g][i] : g }

// what is kept of a show, short: there are many
function brief(s) {
    return { i: s.id, t: s.externals && s.externals.imdb || "", n: s.name, p: s.image ? s.image.medium : "", g: s.genres || [],
             w: s.weight || 0, r: s.rating && s.rating.average || 0, d: s.premiered || "" };
}
function tale(s) { return ["Scripted", "Animation", "Documentary"].indexOf(s.type) >= 0 && !(s.schedule && s.schedule.days && s.schedule.days.length > 3) }
function shown(b) {
    return { id: b.t || "tvmaze:" + b.i, type: "series", name: b.n, poster: b.p.replace("medium_portrait", "original_untouched"), genres: b.g.map(genre),
             releaseInfo: b.d.slice(0, 4), released: b.d, imdbRating: b.r ? b.r.toFixed(1) : "" };
}
// this week's: what streams and what American channels air, a day each
function airing() {
    var k = kept("maze-airing", 12);
    if (k) return Promise.resolve(k);
    return once("airing", function () {
        return aris.task(function* () {
            var seen = {}, out = [];
            for (var i = -5; i <= 1; ++i) {
                var both = yield Promise.all([maze("/schedule/web?date=" + day(i)), maze("/schedule?country=US&date=" + day(i))]);
                both.forEach(function (episodes) {
                    (episodes || []).forEach(function (e) {
                        var s = e.show || (e._embedded && e._embedded.show);
                        if (s && !seen[s.id] && s.image && tale(s)) { seen[s.id] = true; out.push(brief(s)) }
                    });
                });
            }
            out.sort(function (a, b) { return b.w - a.w });
            out = out.slice(0, 200);
            keep("maze-airing", out);
            return out;
        });
    });
}
// the best known: from the first shows TVmaze wrote down, and this week's
function known() {
    var k = kept("maze-known", 24 * 7);
    var first = k ? Promise.resolve(k) : once("known", function () {
        return aris.task(function* () {
            var out = [];
            for (var page = 0; page < 5; ++page)
                (yield maze("/shows?page=" + page) || []).forEach(function (s) { if (s.image && tale(s) && s.weight >= 85) out.push(brief(s)) });
            keep("maze-known", out);
            return out;
        });
    });
    return Promise.all([first, airing()]).then(function (r) {
        var have = {};
        return r[0].concat(r[1]).filter(function (b) { return have[b.i] ? false : (have[b.i] = true) });
    });
}
function mazeCatalog(q) {
    var x = q.extra || {}, skip = Number(x.skip) || 0;
    if (x.search)
        return maze("/search/shows?q=" + encodeURIComponent(x.search)).then(function (r) {
            return { metas: skip ? [] : (r || []).map(function (e) { return shown(brief(e.show)) }) };
        });
    return (q.id === "airing" ? airing() : known()).then(function (all) {
        var wanted = list(x.genre), span = years(x.year);
        all = all.filter(function (b) {
            var y = Number(b.d.slice(0, 4));
            return wanted.every(function (g) { return b.g.map(genre).indexOf(g) >= 0 }) && (!span || (y >= span[0] && y <= span[1]));
        });
        if (q.id === "popular")
            all = all.sort(x.sort === "rating" ? function (a, b) { return b.r - a.r || b.w - a.w }
                         : x.sort === "new" ? function (a, b) { return a.d < b.d ? 1 : a.d > b.d ? -1 : 0 }
                         : function (a, b) { return b.w - a.w || b.r - a.r });
        return { metas: all.slice(skip, skip + PAGE).map(shown) };
    });
}
function mazeMeta(id) {
    var find = id.indexOf("tvmaze:") === 0 ? Promise.resolve({ id: id.slice(7).split(":")[0] })
                                           : maze("/lookup/shows?imdb=" + encodeURIComponent(id.split(":")[0]));
    return find.then(function (s) {
        return s ? maze("/shows/" + encodeURIComponent(s.id) + "?embed[]=episodes&embed[]=cast&embed[]=images") : null;
    }).then(function (s) {
        if (!s) return { meta: null };
        var e = s._embedded || {}, own = s.externals && s.externals.imdb || "tvmaze:" + s.id;
        var wide = (e.images || []).filter(function (i) { return i.type === "background" })[0];
        var where = s.webChannel || s.network;
        return { meta: {
            id: own, type: "series", name: s.name, description: plain(s.summary), genres: (s.genres || []).map(genre),
            poster: s.image ? s.image.original : "", background: wide ? wide.resolutions.original.url : "",
            releaseInfo: (s.premiered || "").slice(0, 4) + (s.ended ? "–" + s.ended.slice(0, 4) : s.premiered ? "–" : ""), released: s.premiered || "",
            runtime: s.averageRuntime ? s.averageRuntime + " min" : "", imdbRating: s.rating && s.rating.average ? s.rating.average.toFixed(1) : "",
            language: s.language || "", country: where && where.country ? where.country.name : "",
            cast: (e.cast || []).slice(0, 12).map(function (c) { return c.person.name }),
            credits: (e.cast || []).slice(0, 12).map(function (c) { return { role: c.character.name, name: c.person.name } }),
            videos: (e.episodes || []).filter(function (v) { return v.number }).map(function (v) {
                return { id: own + ":" + v.season + ":" + v.number, title: v.name, season: v.season, episode: v.number,
                         released: v.airdate || "", thumbnail: v.image ? v.image.original : "", overview: plain(v.summary) };
            })
        } };
    });
}

// ---- TMDB --------------------------------------------------------------------------
function tmdb(path, args) {
    var k = key(), token = k.slice(0, 2) === "ey" && k.length > 60, q = Object.assign({ language: locale() }, args || {});
    if (!token) q.api_key = k;
    var url = TMDB + path + "?" + Object.keys(q).filter(function (n) { return q[n] !== undefined && q[n] !== "" })
        .map(function (n) { return n + "=" + encodeURIComponent(q[n]) }).join("&");
    return aris.http.get(url, { headers: token ? { "Authorization": "Bearer " + k } : {} }).then(function (r) {
        if (r.status === 404) return null;
        if (r.status === 401) throw new Error("TMDB does not take this key");
        if (!r.ok) throw new Error("TMDB answered " + r.status);
        return r.json();
    });
}
function picture(size, path) { return path ? PICTURES + size + path : "" }
function kind(type) { return type === "movie" ? "movie" : "tv" }
// its genres, in the user's language: [{ id, name }]
function genres(type) {
    var name = "genres-" + type + "-" + lang(), k = kept(name, 24 * 30);
    if (k) return Promise.resolve(k);
    return tmdb("/genre/" + kind(type) + "/list").then(function (r) {
        var out = r && r.genres || [];
        if (out.length) keep(name, out);
        return out;
    });
}
// TMDB's lists do not say the IMDb id: asked for each, once and for all
function imdbIds(type, items) {
    var ids = aris.storage.get("ids") || {}, letter = type === "movie" ? "m" : "s", fresh = false;
    return Promise.all(items.map(function (i) {
        var k = letter + i.id;
        if (ids[k] !== undefined) return ids[k];
        return tmdb("/" + kind(type) + "/" + i.id + "/external_ids", { language: "" }).then(function (r) {
            fresh = true;
            return ids[k] = r && /^tt\d+$/.test(r.imdb_id || "") ? r.imdb_id : "";
        }, function () { return "" });
    })).then(function (out) {
        if (fresh) {
            var names = Object.keys(ids);
            names.slice(0, Math.max(0, names.length - 20000)).forEach(function (n) { delete ids[n] });
            // (one without it today may have it another day)
            Object.keys(ids).forEach(function (n) { if (!ids[n]) delete ids[n] });
            try { aris.storage.set("ids", ids) } catch (e) { aris.storage.remove("ids") }
        }
        return out;
    });
}
function tmdbCatalog(q) {
    var x = q.extra || {}, film = q.type === "movie", page = Math.ceil((Number(x.skip) || 0) / 20) + 1;
    if (page > 500) return { metas: [] };
    return genres(q.type).then(function (names) {
        var args = { page: page, include_adult: "false" };
        if (x.search) { args.query = x.search; return tmdb("/search/" + kind(q.type), args) }
        if (q.id === "cinemas") return tmdb("/movie/now_playing", args);
        if (q.id === "airing") return tmdb("/tv/on_the_air", args);
        var first = film ? "primary_release_date" : "first_air_date", span = years(x.year);
        args.sort_by = x.sort === "rating" ? "vote_average.desc" : x.sort === "new" ? first + ".desc" : "popularity.desc";
        args["vote_count.gte"] = x.sort === "rating" ? 300 : x.sort === "new" ? 5 : "";
        args[first + ".lte"] = day(0);
        if (span) {
            args[first + ".gte"] = span[0] ? span[0] + "-01-01" : "";
            args[first + ".lte"] = span[1] < Number(day(0).slice(0, 4)) ? span[1] + "-12-31" : span[0] > Number(day(0).slice(0, 4)) ? span[1] + "-12-31" : day(0);
        }
        if (q.id === "upcoming") { args[first + ".gte"] = day(1); args[first + ".lte"] = day(180) }
        // (talk and news: not what one looks for here)
        if (!film) args.without_genres = "10763,10767";
        args.with_genres = list(x.genre).map(function (g) { return (names.filter(function (n) { return n.name === g })[0] || {}).id }).filter(Boolean).join(",");
        return tmdb("/discover/" + kind(q.type), args);
    }).then(function (r) {
        var items = (r && r.results || []).filter(function (i) { return !i.adult });
        return Promise.all([imdbIds(q.type, items), genres(q.type)]).then(function (both) {
            return { metas: items.map(function (i, n) {
                var date = (film ? i.release_date : i.first_air_date) || "";
                return { id: both[0][n] || "tmdb:" + i.id, type: q.type, name: film ? i.title : i.name, description: i.overview || "",
                         poster: picture("w500", i.poster_path), background: picture("w1280", i.backdrop_path), releaseInfo: date.slice(0, 4), released: date,
                         genres: (i.genre_ids || []).map(function (g) { return (both[1].filter(function (o) { return o.id === g })[0] || {}).name }).filter(Boolean),
                         imdbRating: i.vote_average ? i.vote_average.toFixed(1) : "" };
            }) };
        });
    });
}
function tmdbMeta(type, id) {
    var film = type === "movie", base = id.split(":")[0] === "tmdb" ? id.split(":").slice(0, 2).join(":") : id.split(":")[0];
    var find = base.indexOf("tmdb:") === 0 ? Promise.resolve(base.slice(5))
        : tmdb("/find/" + encodeURIComponent(base), { external_source: "imdb_id" }).then(function (r) {
            var hit = r && r[film ? "movie_results" : "tv_results"][0];
            return hit ? hit.id : null;
        });
    return find.then(function (n) {
        if (!n) return null;
        var pictures = { include_image_language: lang() + ",en,null", include_video_language: lang() + ",en,null" };
        var more = "credits,external_ids,videos,images,translations" + (film ? ",release_dates" : "");
        return tmdb("/" + kind(type) + "/" + n, Object.assign({ append_to_response: more }, pictures));
    }).then(function (o) {
        if (!o) return { meta: null };
        var imdb = o.imdb_id || (o.external_ids || {}).imdb_id || "", own = /^tt\d+$/.test(imdb) ? imdb : "tmdb:" + o.id;
        var crew = (o.credits || {}).crew || [], cast = ((o.credits || {}).cast || []).slice(0, 12);
        function by(jobs) { return crew.filter(function (c) { return jobs.indexOf(c.job) >= 0 }).map(function (c) { return c.name }) }
        // (not told in the user's language: in English)
        var english = (((o.translations || {}).translations || []).filter(function (t) { return t.iso_639_1 === "en" })[0] || {}).data || {};
        var logos = ((o.images || {}).logos || []).filter(function (l) { return !/\.svg$/i.test(l.file_path) });
        var logo = logos.filter(function (l) { return l.iso_639_1 === lang() })[0] || logos.filter(function (l) { return l.iso_639_1 === "en" })[0];
        var date = (film ? o.release_date : o.first_air_date) || "", last = o.last_air_date || "";
        var minutes = film ? o.runtime : (o.episode_run_time || [])[0];
        var meta = {
            id: own, type: type, name: film ? o.title : o.name, description: o.overview || english.overview || "", tagline: o.tagline || "",
            poster: picture("w500", o.poster_path), background: picture("w1280", o.backdrop_path), logo: logo ? picture("w500", logo.file_path) : "",
            genres: (o.genres || []).map(function (g) { return g.name }), released: date,
            releaseInfo: film ? date.slice(0, 4) : date.slice(0, 4) + (/^(Ended|Canceled)$/.test(o.status) ? "–" + last.slice(0, 4) : date ? "–" : ""),
            runtime: minutes ? minutes + " min" : "", imdbRating: o.vote_average ? o.vote_average.toFixed(1) : "",
            cast: cast.map(function (c) { return c.name }), director: film ? by(["Director"]) : (o.created_by || []).map(function (c) { return c.name }),
            writer: by(["Screenplay", "Writer"]), country: (o.production_countries || []).map(function (c) { return c.name }),
            language: (o.spoken_languages || []).map(function (l) { return l.name || l.english_name }).filter(Boolean),
            credits: cast.map(function (c) { return { role: c.character, name: c.name } }),
            trailerStreams: ((o.videos || {}).results || []).filter(function (v) { return v.site === "YouTube" && v.type === "Trailer" })
                .map(function (v) { return { title: v.name, ytId: v.key } })
        };
        if (film) return { meta: meta };
        // its episodes: up to twenty seasons a request
        var seasons = (o.seasons || []).map(function (s) { return s.season_number }).filter(function (n) { return n > 0 }), asks = [];
        for (var i = 0; i < seasons.length; i += 20) asks.push(seasons.slice(i, i + 20));
        return Promise.all(asks.map(function (part) {
            return tmdb("/tv/" + o.id, { append_to_response: part.map(function (n) { return "season/" + n }).join(",") }).then(function (r) {
                return part.map(function (n) { return (r || {})["season/" + n] }).filter(Boolean);
            });
        })).then(function (all) {
            meta.videos = [];
            all.forEach(function (some) { some.forEach(function (s) { (s.episodes || []).forEach(function (e) {
                meta.videos.push({ id: own + ":" + e.season_number + ":" + e.episode_number, title: e.name, season: e.season_number, episode: e.episode_number,
                                   released: e.air_date || "", thumbnail: picture("w300", e.still_path), overview: e.overview || "" });
            }) }) });
            return { meta: meta };
        });
    });
}

// ---- what Aris asks ------------------------------------------------------------------
// without a key there are no films: their catalogs are not offered
aris.manifest(function (m) {
    function withGenres(type, names) {
        m.catalogs.forEach(function (c) {
            if (c.type === type) c.extra.forEach(function (e) { if (e.name === "genre") e.options = names });
        });
    }
    function alone() {
        m.catalogs = m.catalogs.filter(function (c) { return c.type !== "movie" });
        withGenres("series", Object.keys(GENRES).map(genre).sort());
        return m;
    }
    if (!key()) return alone();
    return Promise.all([genres("movie"), genres("series")]).then(function (r) {
        withGenres("movie", r[0].map(function (g) { return g.name }));
        withGenres("series", r[1].map(function (g) { return g.name }));
        return m;
    }, function (e) { aris.log(e.message); return alone() });
});
// (a key TMDB does not take, or TMDB down: the series all the same)
aris.catalog(function (q) {
    if (!key()) return q.type === "series" ? mazeCatalog(q) : { metas: [] };
    return tmdbCatalog(q).catch(function (e) { if (q.type !== "series") throw e; aris.log(e.message); return mazeCatalog(q) });
});
aris.meta(function (q) {
    var tv = q.type === "series";
    if (q.id.indexOf("tvmaze:") === 0) return mazeMeta(q.id);
    if (!key()) return tv && q.id.indexOf("tt") === 0 ? mazeMeta(q.id) : { meta: null };
    return tmdbMeta(q.type, q.id).then(function (r) { return !r.meta && tv && q.id.indexOf("tt") === 0 ? mazeMeta(q.id) : r },
        function (e) { if (!tv || q.id.indexOf("tt") !== 0) throw e; aris.log(e.message); return mazeMeta(q.id) });
});
// a page of TMDB, TVmaze or IMDb, pasted
aris.link(function (q) {
    var m = /themoviedb\.org\/(movie|tv)\/(\d+)/.exec(q.url);
    if (m) return key() ? { type: m[1] === "movie" ? "movie" : "series", id: "tmdb:" + m[2] } : {};
    m = /tvmaze\.com\/shows\/(\d+)/.exec(q.url);
    if (m) return { type: "series", id: "tvmaze:" + m[1] };
    m = /imdb\.com\/title\/(tt\d+)/.exec(q.url);
    if (!m) return {};
    if (!key()) return maze("/lookup/shows?imdb=" + m[1]).then(function (s) { return s ? { type: "series", id: m[1] } : {} });
    return tmdb("/find/" + m[1], { external_source: "imdb_id" }).then(function (r) {
        return !r ? {} : r.movie_results.length ? { type: "movie", id: m[1] } : r.tv_results.length ? { type: "series", id: m[1] } : {};
    });
});
