// Your first add-on. Aris asks four things; each is answered with plain data.
// Put your own films here: `file` is a video's name in your folder.
var films = [
    { id: "shorts:first", name: "First Film", year: "2026", file: "first.mp4",
      about: "What it is about, in a sentence or two." },
    { id: "shorts:second", name: "Second Film", year: "2025", file: "second.mp4",
      about: "Another one." }
];

// the address written in the add-on's settings, with its slash
function folder() {
    var at = aris.settings().folder || "http://127.0.0.1:8000/";
    return at.slice(-1) === "/" ? at : at + "/";
}
function card(f) {
    return { id: f.id, type: "movie", name: f.name, year: f.year, description: f.about,
             poster: folder() + f.file.replace(".mp4", ".jpg") };
}
function find(id) {
    return films.filter(function (f) { return f.id === id; })[0];
}

// 1. what there is (and what a search finds)
aris.catalog(function (q) {
    var words = ((q.extra && q.extra.search) || "").toLowerCase();
    return { metas: films.filter(function (f) { return f.name.toLowerCase().indexOf(words) >= 0; }).map(card) };
});

// 2. one of them, for its page
aris.meta(function (q) {
    var f = find(q.id);
    return { meta: f ? card(f) : null };
});

// 3. where it plays from
aris.stream(function (q) {
    var f = find(q.id);
    aris.log("asked for", q.id);
    return { streams: f ? [{ url: folder() + f.file, title: "My copy" }] : [] };
});
