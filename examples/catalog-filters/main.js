// Search, order, filters and pages in an Aris catalog.
//
// The add-on draws nothing: its manifest says what each catalog takes
// ("extra"), Aris draws the search field and the menus, and calls
// aris.catalog() with what the user chose. Free to copy into your own add-on.

var PAGE = 40;   // how many works to answer each time

// ---- 1. what Aris asks, made easy to use ------------------------------------
//
// q = { type: "comic", id: "all", extra: { search, sort, genre, year, status, tag, skip } }
// Whatever was not chosen is not there. A filter with "optionsLimit" over 1
// comes as a list; with only one chosen, as that one: list() makes it always a list.
function list(v) { return v === undefined || v === "" ? [] : [].concat(v) }

// "2026", "2010-2019" or "-1949" → [first, last]; not there: any
function years(v) {
    var m = /^(\d*)(-?)(\d*)$/.exec(String(v || ""));
    if (!v || !m)
        return [0, 9999];
    return m[2] ? [Number(m[1]) || 0, Number(m[3]) || 9999] : [Number(m[1]), Number(m[1])];
}

function asked(q) {
    var extra = q.extra || {};
    return {
        search: String(extra.search || "").trim().toLowerCase(),
        sort: extra.sort || "new",                       // not there: your default
        genres: list(extra.genre),
        years: years(extra.year),
        status: extra.status || "",
        tags: list(extra.tag).map(function (t) { return t.toLowerCase() }),   // written by hand: any case
        skip: Number(extra.skip) || 0                    // how many works Aris already has
    };
}

// ---- 2. the catalog -----------------------------------------------------------

function hasAll(have, wanted) {
    return wanted.every(function (w) { return have.indexOf(w) >= 0 });
}
var ORDERS = {
    "new": function (x, y) { return x.released < y.released ? 1 : x.released > y.released ? -1 : 0 },
    "old": function (x, y) { return x.released < y.released ? -1 : x.released > y.released ? 1 : 0 },
    "name": function (x, y) { return x.name < y.name ? -1 : x.name > y.name ? 1 : 0 }
};

aris.catalog(function (q) {
    var a = asked(q);
    var found = WORKS.filter(function (w) {
        var year = Number(w.released.slice(0, 4));
        return w.type === q.type
            && (!a.search || w.name.toLowerCase().indexOf(a.search) >= 0)
            && hasAll(w.genres, a.genres)
            && year >= a.years[0] && year <= a.years[1]
            && (!a.status || w.status === a.status)
            && hasAll(w.tags, a.tags);
    });
    // order everything BEFORE cutting the page
    found.sort(ORDERS[a.sort] || ORDERS["new"]);
    // an empty list says there are no more
    return { metas: found.slice(a.skip, a.skip + PAGE).map(preview) };
});

function preview(w) {
    return {
        id: w.id, type: w.type, name: w.name, genres: w.genres,
        released: w.released, releaseInfo: w.released.slice(0, 4)   // the year shown
        // poster: "https://…/cover.jpg"   (its host goes in permissions.network)
    };
}

aris.meta(function (q) {
    var w = WORKS.filter(function (x) { return x.id === q.id })[0];
    if (!w)
        return { meta: null };
    var m = preview(w);
    m.description = "A made-up work, to try the catalogs. Tags: " + w.tags.join(", ");
    if (w.type === "comic")
        m.chapters = [{ id: w.id + ":1", number: 1, title: "One" }];
    return { meta: m };
});

// (an add-on needs "pages" to have its place in Leer; this one has none to read)
aris.pages(function (q) {
    return { pages: [] };
});

// ---- 3. the same, asking a website's API ------------------------------------
//
// Let the server search, filter and order, and pass its answer on. Add its host
// to permissions.network ("api.example.com") and use this instead of 2:
//
// var SORTS = { "new": "date_desc", "old": "date_asc", "name": "title" };   // yours → the API's
// aris.catalog(function (q) {
//     var a = asked(q);
//     var url = "https://api.example.com/works?type=" + q.type +
//               "&limit=" + PAGE + "&offset=" + a.skip + "&sort=" + (SORTS[a.sort] || SORTS["new"]);
//     if (a.search) url += "&q=" + encodeURIComponent(a.search);
//     if (a.status) url += "&status=" + encodeURIComponent(a.status);
//     url += "&from=" + a.years[0] + "&to=" + a.years[1];
//     a.genres.forEach(function (g) { url += "&genre=" + encodeURIComponent(g) });
//     a.tags.forEach(function (t) { url += "&tag=" + encodeURIComponent(t) });
//     return aris.http.get(url).then(function (r) {
//         if (!r.ok)
//             throw new Error("The server answered " + r.status);
//         return { metas: r.json().map(function (w) {
//             return { id: "example:" + w.id, type: q.type, name: w.title, poster: w.cover,
//                      genres: w.genres, released: w.date, releaseInfo: String(w.date).slice(0, 4) };
//         }) };
//     });
// });
//
// An API with numbered pages instead of an offset: page = Math.floor(a.skip / PAGE) + 1
// (always answer PAGE works, except in the last one).
//
// ---- 4. choices that come from the API --------------------------------------
//
// aris.manifest(function (manifest) {
//     return aris.http.get("https://api.example.com/genres").then(function (r) {
//         var names = r.json().map(function (g) { return g.name });
//         manifest.catalogs.forEach(function (c) {
//             c.extra.forEach(function (e) { if (e.name === "genre") e.options = names });
//         });
//         return manifest;
//     });
// });

// ---- made-up works, to try it with no website -------------------------------

var WORKS = (function () {
    var genres = ["Comedy", "Drama", "Horror", "Mystery", "Romance"];
    var tags = ["school", "travel", "food", "robots", "rock & roll", "day/night"];
    var a = ["Night", "River", "Glass", "North", "Paper", "Salt", "Winter", "Echo"];
    var b = ["Garden", "Letters", "Harbour", "Signal", "Orchard", "Lantern", "Stairs"];
    var out = [];
    ["movie", "comic"].forEach(function (type) {
        for (var n = 0; n < 120; n++) {
            var year = 1940 + (n * 17) % 87, month = 1 + (n * 5) % 12;
            out.push({
                id: "example:" + type + ":" + n, type: type,
                name: a[n % a.length] + " " + b[n % b.length] + " " + (n + 1),
                genres: [genres[n % 5], genres[(n + 1 + n % 3) % 5]],
                tags: [tags[n % 6], tags[(n + 2) % 6]],
                status: n % 3 ? "done" : "ongoing",
                released: year + "-" + (month < 10 ? "0" : "") + month + "-15"
            });
        }
    });
    return out;
})();
