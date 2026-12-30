# Aris Player add-ons — the reference

New to this? Begin with [your first add-on](en/first-addon.md). One package works on
Windows and Mac: [what changes between them](en/windows-and-mac.md).

An Aris add-on is a small package that runs **inside Aris**: a folder with a
`manifest.json`, a script and its pictures. It can give Aris catalogs of films,
series or channels, their pages, where they play and their subtitles, and a
**tab of its own** in Video with its own layout and colors. Aris draws
everything; the add-on gives the data.

It runs closed off: each add-on has a JavaScript engine of its own on a thread
of its own, with no files, no programs, no other add-on and nothing of the
computer in reach. It reaches the web only at the addresses its manifest names,
which the user sees before adding it.

## The package

```
my-addon/
  manifest.json
  main.js
  icon.png        (optional)
  logo.png        (optional: its tab's)
```

### manifest.json

```json
{
  "aris": 1,
  "id": "com.example.tv",
  "version": "1.0.0",
  "name": { "en": "Example TV", "es": "Example TV" },
  "description": { "en": "Our channels, live and on demand." },
  "author": "Example",
  "icon": "icon.png",
  "main": "main.js",
  "resources": ["catalog", "meta", "stream", "subtitles"],
  "types": ["tv", "movie", "series"],
  "idPrefixes": ["example:"],
  "catalogs": [
    { "type": "tv", "id": "live", "name": { "en": "Live" },
      "extra": [{ "name": "genre" }, { "name": "search" }, { "name": "skip" }] }
  ],
  "settings": [
    { "key": "account", "type": "text", "title": { "en": "Account" } },
    { "key": "password", "type": "password", "title": { "en": "Password" } },
    { "key": "hd", "type": "toggle", "title": { "en": "HD" }, "default": true },
    { "key": "region", "type": "choice", "title": { "en": "Region" }, "default": "north",
      "options": [{ "value": "north", "title": { "en": "North" } }, { "value": "south", "title": { "en": "South" } }] },
    { "key": "server", "type": "url", "title": { "en": "Your server" }, "placeholder": "https://…" },
    { "key": "list", "type": "file", "title": { "en": "Your list" }, "accept": ["m3u", "m3u8"] }
  ],
  "permissions": {
    "network": ["api.example.com", "*.cdn.example.com", "setting:server"],
    "localNetwork": false
  },
  "tab": { "accent": "#2F6FDB", "logo": "logo.png" }
}
```

- `id`: lowercase letters, digits, dots and dashes. It is the add-on's name for
  Aris: keep it.
- Any text the user reads (`name`, `description`, titles) can be one string or
  an object by language (`en`, `es`, `de`, `fr`, `it`, `pt`, `ro`…). Aris takes
  the interface's language, else English, else the first.
- `settings`: fields the user fills in, in *Manage add-ons › … › Settings*:
  `text`, `url`, `password`, `toggle`, `choice`, `file`. They are kept on the
  user's computer and given to the script (`aris.settings()`).
  - `file`: the user chooses a file (`accept`: its extensions, without the
    dot) and Aris copies it into the add-on's own folder, up to 8 MB. The
    script reads it with `aris.file(key)`; its setting is `{ name, size, at }`
    (the file's name, its bytes, when it was chosen). The add-on never learns
    where the file was, and reads no other. Users see “Read the file you give
    it”.
- `permissions.network`: where the script may connect.
  - `"api.example.com"`: that host. `"*.example.com"`: its subdomains.
  - `"setting:server"`: the address the user writes in that setting (a user's
    own server, even at home).
  - `"*"`: any website. Users see “Connect to any website”: ask for it only
    if you must.
  - Only https, except for the addresses from settings. The home network
    (`192.168.…`, `localhost`, `router.lan`, a name that leads there) only
    with `"localNetwork": true`.
- `tab`: the add-on has its own tab (below). `accent` is its color (Aris makes
  its notes from it, softened as Aris draws them); `logo` a picture of the
  package.

## The script

The script runs once when the add-on is first needed, and registers what it
answers. The engine is standard JavaScript (ES2016-ish) without `async`/`await`:
use promises, or `aris.task` with a generator.

```js
aris.catalog(function (q) {         // q: { type, id, extra: { genre, search, skip } }
    return aris.http.get("https://api.example.com/live").then(function (r) {
        return { metas: r.json().map(function (c) {
            return { id: "example:" + c.id, type: "tv", name: c.name, poster: c.logo, posterShape: "square" };
        }) };
    });
});

aris.meta(function (q) {            // q: { type, id }
    return { meta: { id: q.id, type: q.type, name: "…", description: "…", poster: "…", background: "…" } };
});
// A film's page shows, when the meta has them: genres, year, runtime,
// imdbRating, tagline, director, writer, cast, language, country,
// ageRating, credits ([{ role, name }]) and trailerStreams ([{ title, ytId }]).

aris.stream(function (q) {          // q: { type, id }
    return { streams: [{ url: "https://cdn.example.com/live/1.m3u8", title: "HD",
                         behaviorHints: { proxyHeaders: { request: { "User-Agent": "Example/1.0" } } } }] };
});

aris.subtitles(function (q) {
    return { subtitles: [{ id: "es", lang: "spa", url: "https://…/es.srt" }] };
});
```

What it has:

| | |
|---|---|
| `aris.http.get(url, { headers })`, `.post(url, body, { headers })`, `.request(method, url, { headers, body })` | A promise of `{ status, ok, text, json() }`. Redirects are followed by Aris, each one checked again. 8 MB, 20 s. |
| `aris.xmltv(url, { channels, past, hours })` | A TV guide (XMLTV, `.xml` or `.xml.gz`) read by Aris: `{ channels: { id: { name, icon } }, matched: { asked: id }, programmes: { id: [{ start, end, title, subtitle, description, category, image }] } }`. `channels`: the ids or names wanted; `past` / `hours` around now. Up to 64 MB. |
| `aris.browser.render(url, { waitFor, script, capture, challenge, timeout })` | A page loaded by Aris out of sight (Windows and Mac, with the `browser` permission): see below. |
| `aris.storage.get(key)`, `.set(key, value)`, `.remove(key)` | Its own storage (2 MB), kept between runs. |
| `aris.file(key)` | A promise of the text of the file the user gave it in that `file` setting (UTF-8, or else Latin-1), or `null` when there is none. |
| `aris.settings()` | What the user filled in. |
| `aris.delay(ms)` | A promise that settles after `ms`. |
| `aris.task(function* () { var r = yield promise; … })` | `async`/`await` with a generator. |
| `aris.log(…)`, `console.log/warn/error(…)` | Its log (shown in developer mode). |
| `aris.id`, `aris.version`, `aris.arisVersion`, `aris.language` | |
| `aris.system` (1.5.0) | `"windows"`, `"macos"` or `"linux"`. |
| `aris.manifest(function (manifest) { … })` | Change its catalogs (their genres, say) before Aris reads them. |

Limits: a script that keeps its thread for more than 4 s is stopped; an answer
that does not come in 30 s (100 s for a page of its tab) is given up.

What Aris keeps of the answers: links to the web (http/https), a torrent's
hash, a YouTube id, pages opened in the browser over https; headers without
line breaks; pictures and links at home only where its permissions say.

### Pages that need a browser: `aris.browser.render`

Some websites only fill in their pages with their own scripts. With
`"permissions": { "browser": true }` (shown to the user when they add it),
an add-on can have Aris load such a page out of sight (in Microsoft Edge
WebView2 on Windows, in WebKit on a Mac) and get data back. Nothing of the page is ever shown in Aris:
what the add-on answers (catalogs, metas, streams, pages) Aris draws itself.

```js
aris.browser.render("https://video.example.com/watch/123", {
    waitFor: ".player",            // a CSS selector, "load" (the default) or "idle" (no requests for 0.8 s)
    script: function () {          // run in the page once it is ready (it may return a promise)
        return document.querySelector("h1").textContent;
    },
    capture: "media",              // also the videos and songs the page asks for
    timeout: 20000                 // up to 25 s
}).then(function (r) {
    // r.url (where it ended), r.status, r.html (up to 4 MB), r.result (the script's, as JSON),
    // r.media: [{ url, type: "hls" | "dash" | "file", mime, headers: { Referer, Origin, User-Agent, Cookie } }]
    var v = r.media[0];
    return { streams: v ? [{ url: v.url, behaviorHints: { proxyHeaders: { request: v.headers } } }] : [] };
});
```

- Its page goes only where its `network` permissions let it; its frames and
  what they load, anywhere on the web but never at home (without
  `localNetwork`). No windows, downloads, sound, camera or the like;
  protected video does not play in it.
- Each add-on has a browser profile of its own: its cookies are its own,
  never the user's browser's.
- A page that asks to check that a person is there (the usual kinds, or the
  `challenge` selector) gets a few seconds to pass by itself; then Aris shows
  it in a sheet of its own for the person to do it, and the sheet closes by
  itself once it is done (its answer waits meanwhile). Aris never answers a
  check itself.
- Two pages load at a time; the rest wait their turn. On Linux it says
  it cannot, for now.
- `script` is a function written in its place, as above, or its text. It runs in
  the page's browser: `async` and arrows work in it, and nothing of the add-on's
  own (its variables) is there. Before 1.5.0 only its text worked.

### Videos kept on other websites

What a stream points at decides how it plays:

| | |
|---|---|
| `url` to a video file, an HLS or DASH playlist or a stream | Played as it is, with its `proxyHeaders`. The best: give Aris the file itself whenever the add-on can find it (a host's page resolved by the add-on to its video's address, with the headers it needs). |
| `url` or `externalUrl` to MEGA (`mega.nz/file/…#key`, `mega.nz/folder/…#key[/file/…]`) | Read and decrypted by Aris itself with the key in the link, as the player asks for it (seeking too). A folder plays its first video; a pasted folder link queues all of them, in order. MEGA's free transfer quota applies. |
| `externalUrl` to a page with a video (a video site, YouTube) | Played in Aris through yt-dlp, which the user downloads once from the note Aris shows (or Settings › Network & Streaming), or one already on the computer. Ranked below direct links. |
| `externalUrl` to a streaming service, a shop or the add-on's own site | Opened in the browser, as before. |

**So that a video has its whole length and can be moved through**, its server should
answer `Range` requests with `206` and `Content-Range`, and an HLS film should end with
`#EXT-X-ENDLIST`. Since 1.6.0 Aris makes up for what is often missing: it asks the
server for a piece when it does not say it gives them, and closes the list of a film
that was left open. A server that only gives the file from its beginning cannot be
moved past what has loaded. In `proxyHeaders`, headers of one request alone (`Range`,
`If-Range`, `Host`, `Content-Length`, `Accept-Encoding`…) are left out: a `Range` copied
from a browser would make every jump start from the same place.

Aris does not take videos apart from pages itself: what a host's terms
allow, the add-on (or yt-dlp) does. Protected video is never read this way.

### Protected video (in testing)

Each system plays only its own protection, so an add-on for both gives the stream
that fits `aris.system`:

| | |
|---|---|
| Windows | PlayReady or Widevine, in DASH or HLS with common encryption |
| Mac (1.5.0) | FairPlay, in HLS. Macs have neither PlayReady nor Widevine |

It says so with `drm`:

```js
aris.system === "macos"
? { url: "https://cdn.example.com/film/master.m3u8", title: "HD",
    drm: { system: "fairplay",
           licenseUrl: "https://licence.example.com/fairplay",
           certificateUrl: "https://licence.example.com/fairplay.cer", // the service's certificate
           headers: { "Authorization": "Bearer …" },  // sent with each licence request
           request: "",                               // how its request (SPC) is sent: "" its bytes, "form" or "json"
           contentId: "" } }                          // the key's name, when it is not what follows skd://
: { url: "https://cdn.example.com/film/manifest.mpd", title: "HD",
    drm: { system: "playready",                       // or "widevine"
           licenseUrl: "https://licence.example.com/rightsmanager",
           headers: { "Authorization": "Bearer …" },
           robustness: "" } }                         // "2000" software (the default), "3000" hardware
```

With `"form"` the request goes as `spc=…&assetId=…`; with `"json"`, as
`{ "spc": "…", "assetId": "…" }`. The licence may come as its bytes, as Base64, in
`<ckc>…</ckc>` or in JSON (`ckc` or `license`).

Aris plays it with the system's own protected player (the Microsoft Edge WebView2
of Windows, AVFoundation on a Mac), in the video's window and with Aris's controls;
the keys stay inside the system. The licence server and the certificate must be
https (at home only with `localNetwork`); up to 16 headers. Only add-ons that run
inside Aris (packages like this one) can give protected streams, not add-ons on the
web. On Linux it says it cannot play them.

To try it on a computer: `ARIS.exe --drm-test` (PlayReady, Microsoft's test
server), `--drm-test=widevine`, `--drm-test=axinom` (a licence server that asks for a
header) or `--drm-test=3000` (hardware PlayReady); on a Mac,
`/Applications/ARIS.app/Contents/MacOS/ARIS --drm-test=fairplay`. What the computer
can play and what happened go to Aris's log.

## What a catalog can be asked for: `extra`

Each catalog of the manifest says it in `extra`. Aris draws the menus and the
fields, and asks with what the user chose. A complete add-on to copy from is in
`examples/catalog-filters`.

```json
{ "type": "comic", "id": "all", "name": "All",
  "extra": [
    { "name": "search" },
    { "name": "sort", "default": "new", "options": [
        { "value": "new", "title": { "en": "Newest first" } },
        { "value": "old", "title": { "en": "Oldest first" } } ] },
    { "name": "genre", "options": ["Drama", "Horror"], "optionsLimit": 3, "custom": true },
    { "name": "status", "title": { "en": "Status" }, "options": [
        { "value": "ongoing", "title": { "en": "Ongoing" } },
        { "value": "done", "title": { "en": "Finished" } } ] },
    { "name": "tag", "title": { "en": "Tags" }, "custom": true, "optionsLimit": 5 },
    { "name": "skip" } ] }
```

- `search`: text. It comes with `sort` at most, never with the filters.
- `sort` (Aris 0.11.56): the orders the add-on knows, up to 20. It is not sent
  while the user keeps the `default` one (the first, without a `default`).
  Order everything before cutting the page. In films and series it takes the
  place of Aris's own order, which only knows what is already loaded.
- `genre`: `options` are plain words, sent as written.
- Any other name (letters, digits, `_`, `-`): a filter of the add-on's own
  (0.11.56), up to 6 a catalog. It needs a `title`, and `options` (words, or
  `{ value, title }`) or `custom`.
- `year` (0.11.57), as `{ "name": "year" }` alone: Aris's own menu of years,
  asked of the add-on. It comes as `"2026"`, `"2010-2019"` or `"-1949"` (that
  year and before). Without it, Aris's Year filter only sorts out what has
  loaded, page after page.
- `"custom": true` (0.11.56), on `genre` or a filter of its own: the user can
  write one that is not among the `options` (up to 60 characters, as written:
  compare it without minding the case).
- `"optionsLimit": n`: up to that many at once. The key comes once for each; a
  native add-on gets a list when there are two or more, a string when one.
- `skip`: how many works Aris already has. An empty `metas` ends the list.
- `"isRequired": true`: on `genre`, there is no "All"; on anything else, the
  catalog is not shown for browsing.

Aris before 0.11.56 leaves `sort`, `custom` and the add-on's own filters out:
the catalog is asked without them, so answer your default.

## Manga and comics: Leer

Aris has a section to read in, **Leer** (Read). It brings no works of its
own: they come from add-ons and from the user's own files (.cbz archives and
folders of pictures). An add-on gives works to read with the types `manga`
or `comic`, their chapters in its meta, and a resource of its own, `pages`:

```json
"resources": ["catalog", "meta", "pages"],
"types": ["manga"],
"idPrefixes": ["example:"],
"catalogs": [{ "type": "manga", "id": "popular", "name": "Popular",
               "extra": [{ "name": "search" }, { "name": "genre", "options": ["Romance", "Mystery"] }, { "name": "skip" }] }]
```

```js
aris.meta(function (q) {           // q: { type, id }: the work
    return { meta: {
        id: q.id, type: "manga", name: "…", poster: "…", description: "…",
        author: ["…"], genres: ["…"], status: "Ongoing",
        readingDirection: "rtl",   // "rtl" (most manga) or "ltr"; the reader may change it
        chapters: [                 // in reading order (by `number` when every one has one)
            { id: "example:w1:c1", number: 1, title: "…", volume: "1", released: "2026-01-14",
              language: "en", group: "…", pages: 32 } ] } };
});

aris.pages(function (q) {          // q: { type, id }: the chapter
    return { pages: ["https://cdn.example.com/w1/c1/01.jpg",
                     { url: "https://cdn.example.com/w1/c1/02.jpg", headers: { "Referer": "https://example.com/" } }],
             layout: "paged",       // "paged" (one or two pages) or "strip" (a long strip: webtoons)
             direction: "rtl" };
});
```

A web add-on answers the same at `<base>/pages/<type>/<chapter id>.json`.

Several genres at once: a catalog whose `genre` extra has `"optionsLimit": 3`
(say) is asked for up to that many, the key once for each
(`/catalog/manga/popular/genre=Romance&genre=Mystery.json`; a native add-on
gets `extra.genre` as a list). With no `optionsLimit` it is asked for the
first one, and Aris keeps the works whose `genres` have the others too, so
give the catalog's works their `genres`.

### Links pasted: `links` and `link`

An add-on can open the address of a work, a chapter or a film as its website
has it. It says which in its manifest, and answers with what of its own it is:

```json
"resources": ["catalog", "meta", "pages", "link"],
"links": ["https://example.org/title/*", "https://*.example.org/chapter/*"]
```

```js
aris.link(function (q) {           // q: { url }
    var m = /\/chapter\/(\w+)/.exec(q.url);
    return m ? { type: "manga", id: "ex:w1", chapter: "ex:" + m[1], page: 3 } : {};
});
```

- `links`: up to 20, `http` or `https`. The host is written whole, or `*.` and
  one for its subdomains; after it, `*` stands for anything.
- The answer: the `type` and `id` of its `meta`; `chapter` (the id of one of its
  chapters) and `page` (from 1) open the reader there. `{}`: not one it knows.
- Only the add-ons whose `links` fit are asked, and only when the user opens
  the link: from the search, Open URL (Ctrl+U), dropped on the window, or
  pasted in Leer. Aris never opens the website itself.
- A web add-on answers at `<base>/link/<the address, encoded>.json`.

### What to know

- The pages are pictures (JPEG, PNG, WebP, GIF) that **Aris** fetches, not the
  script: each address goes through the add-on's network permissions like
  its posters (at home only with `localNetwork`), with at most 8 headers of
  its own, without line breaks. Up to 2000 pages a chapter, 32 MB a page.
- `layout` and `direction` are what the add-on proposes; the reader chooses
  (page, two pages or strip; right to left or left to right) and Aris keeps
  that for the work.
- Works kept on the shelf are asked for their meta again every few hours:
  chapters that were not there before show as new.
- Chapters can be downloaded to read offline: their pages are kept by Aris
  and read without asking the add-on.
- A manga or a comic found anywhere (a search, a row) opens in Leer, not in
  Video; their catalogs show only in Leer.

Aris's own example (`assets/addons/peppercarrot` in the source) reads
Pepper&Carrot, David Revoy's free webcomic (CC BY 4.0): one work, its
episodes as chapters, each in the reader's language when it is translated.
It is in Aris but not added: the user adds it from Leer.

## Its own tab

With `"tab"` in its manifest, the add-on is a tab of Video (added to the rail
when it is added). The tab shows the page its script gives:

```js
aris.page(function (q) {            // q: { path, args, language }
    return {
        title: "Example TV",
        subtitle: "42 channels",
        sections: [
            { type: "chips", items: [
                { title: "All", selected: q.path === "", action: { page: "", replace: true } },
                { title: "Sports", selected: q.path === "sports", action: { page: "sports", replace: true } } ] },
            { type: "hero", items: [
                { type: "tv", id: "example:1", title: "Evening news", subtitle: "Channel One", badge: "On now",
                  image: "https://…/logo.png", background: "https://…/still.jpg",
                  start: 1764950400000, end: 1764954000000, action: { play: { type: "tv", id: "example:1", title: "Channel One" } } } ] },
            { type: "guide", title: "Guide", channels: [
                { type: "tv", id: "example:1", title: "Channel One", image: "https://…/logo.png", action: "play",
                  programmes: [{ start: 1764950400000, end: 1764954000000, title: "Evening news" }] } ] },
            { type: "row", title: "Films", shape: "poster", items: [
                { type: "movie", id: "example:m1", title: "…", subtitle: "2025", image: "https://…/poster.jpg" } ],
              more: { page: "films", title: "Films" } },
            { type: "grid", title: "Channels", shape: "square", items: [ /* … */ ] },
            { type: "text", title: "Sign in", text: "Fill in your account in its settings.",
              actions: [{ title: "Settings", action: { settings: true } }] }
        ]
    };
});

aris.action(function (q) {          // q: { name, args }: a button with { call: name, args }
    return { message: "Done", refresh: true };          // or { action: { … } }
});
```

**Sections**: `chips` (the first one goes on the header card), `hero` (what it
features, one at a time), `row` and `grid` (`shape`: `poster`, `square`,
`landscape`; a `row` can name one of its catalogs instead of items:
`catalog: { id, type, genre }`), `guide` (channels and their programmes along
the hours), `text` (a note with up to four buttons).

**Cinema's sections**, for an add-on of films:

```js
{ type: "marquee", title: "Now showing", items: [            // a cinema's marquee, one at a time
    { type: "movie", id: "example:m1", title: "…", image: "https://…/poster.jpg",
      kicker: "Premiere", tags: ["Today · 20:30", "VOSE · 4K"], description: "…", action: "play",
      buttons: [{ title: "Trailer", action: { link: "https://…" } }] } ] },
{ type: "poster", title: "Posters", more: { page: "films" }, items: [  // whole posters, taped
    { type: "movie", id: "example:m1", title: "…", subtitle: "2026 · Thriller", image: "https://…/poster.jpg",
      tagline: "…", credits: "A film by …", badge: "Audience Award" } ] },
{ type: "tickets", title: "Coming soon", items: [            // tickets: a date or a word on the stub
    { type: "movie", id: "example:m2", title: "…", subtitle: "Drama · 1h 48m", kicker: "Premiere",
      date: "2026-12-12", buttons: [{ title: "Remind me", action: { call: "remind" } }] },
    { title: "Four films, four Fridays", stub: "4×", action: { page: "season" } } ] },
{ type: "filmstrip", title: "Trailers", items: [             // frames of a strip of film
    { title: "…", subtitle: "2:14", image: "https://…/still.jpg", action: { link: "https://…" } } ] },
{ type: "slate", production: "…", fields: [                  // a clapperboard (up to 9 facts)
    { label: "Director", value: "…" }, { label: "Year", value: "2026" } ] },
{ type: "credits", title: "Cast and crew", lines: [          // end titles
    { role: "Elena", name: "…" }, { role: "Music", name: "…" } ] }
```

A poster without a picture is set in type from its `title`, `tagline` and
`credits`; `badge` is a sash across its corner.

**Items**: `type` and `id` (its own things: opened or played through its
catalog, meta and stream), `title`, `subtitle`, `description`, `image`,
`background`, `badge`, `progress` (0–1), `start` / `end` (milliseconds since
1970, or ISO dates), `action`. Pictures are web addresses or files of its
package.

**Actions**: `"open"` / `"play"` (the item itself), `{ open: { type, id } }`,
`{ play: { type, id, title } }`, `{ page: path, title, replace }` (another page
of its tab: one step in, or in place), `{ link: "https://…" }` (the browser),
`{ call: name, args }` (its `aris.action`), `{ settings: true }`, or
`{ settings: true, fill: { epg: "https://…" } }`: its settings with those
fields filled in (text and addresses only), kept only if the user presses
Done.

The tab is drawn on the desktop and in TV mode (for the remote), in the
add-on's color. When its settings change, its pages are asked again.

## Trying it: developer mode

*Add-ons › Add › From a folder…* reads an add-on from its folder. It shows
under “In development”: add it (its permissions are asked, as for any other),
and in its settings *Read Again* reads the folder again and shows what its
script writes (`aris.log`, `console`).

Aris's own IPTV add-on (`assets/addons/iptv` in the source) is a complete
example: a playlist, its groups, a TV guide, and its tab.

## Handing it out: the `.arise` file

To give an add-on to others, zip its folder and name the zip
`<name>.arise` (a plain `.zip` works too, and `.arisaddon`, its first name). Double-clicking it opens Aris
(Windows and macOS), or *Add-ons › Add › .arise file…* picks it: Aris
unpacks it into its own folder, shows what it may reach and adds it. The
folder the user downloaded it to can go afterwards.

- `manifest.json` at the top of the zip, or inside its one folder
  (`my-addon/manifest.json`, as zipping a folder makes it).
- Plain zip only (stored or deflate): no passwords, no zip64, no links,
  nothing outside its folder (`..`, absolute paths). At most 64 MB packed,
  256 MB unpacked, 4000 files. Finder's `__MACOSX` and `.DS_Store` are left out.
- A newer file of the same `id` replaces the installed one; its settings
  and what it keeps (`aris.storage`, its files) stay. An older one is
  installed too, and the user is told.
- An `id` read from a folder (developer mode) is not replaced by a file:
  the folder is forgotten first.

## Web add-ons: an add-on at an address

A web add-on is a service on the web that answers Aris in JSON: for what needs
a server of its own (accounts, sales, a catalog kept up to date for everyone).
The user adds it in *Add-ons › Add* with `https://…/manifest.json`. Aris reads
the add-on format most media players share, so most add-ons written for it
work as they are.

Everything is a `GET` at the base address (the manifest's, without
`/manifest.json`), each type and id percent-encoded:

| Address | Answer |
|---|---|
| `/manifest.json` | `id`, `version`, `name`, `description`, `logo`, `types`, `catalogs`, `resources`, `idPrefixes`, `behaviorHints` |
| `/catalog/<type>/<catalog id>.json` | `{metas: [...]}`, one page |
| `/catalog/<type>/<catalog id>/<extra>.json` | filtered: `search=…`, `sort=…`, `genre=…` (once per genre), your own filters, `skip=100`, joined with `&` |
| `/meta/<type>/<id>.json` | `{meta}` (a series with `videos: [{id, title, season, episode, released, thumbnail}]`) |
| `/stream/<type>/<id>.json` | `{streams: [...]}` (a series: the episode's `videos[].id`) |
| `/subtitles/<type>/<id>.json` | `{subtitles: [{id, lang, url}]}` |
| `/pages/<type>/<chapter id>.json` | `{pages, layout, direction}` (Leer) |
| `/link/<address, encoded>.json` | `{type, id, chapter, page}`: a page of a website it opens (`links` in the manifest) |
| `/configure` | its settings page, in the browser |

A catalog names the filters it takes in `extra`. A stream carries `url`, or
`infoHash` + `fileIdx` (`sources`: `tracker:udp://…`), or `ytId`, or
`externalUrl`; `name`, `title`; `behaviorHints`: `filename`, `videoSize`,
`bingeGroup`, `proxyHeaders.request`. Settings live in the address
(`/configure` builds `https://…/<settings>/manifest.json`);
`behaviorHints.configurable` shows *Settings*, `configurationRequired` opens it
before adding, `adult` marks it NSFW. HTTPS on the web, HTTP for your own
computer or network while you build it; no CORS needed.

A channel (`"type": "tv"`) can say what is on: `now` and `next`, each
`{ "title": "…", "start": 1766400000000, "end": 1766403600000 }` in
milliseconds. Aris shows the programme and how far into it, and moves on to
`next` by itself.

## Selling films: Aris Estrenos

A **web add-on** (a service at an address, like the template in
`addon-template/`) can sell its films in Aris: a premiere ticket, a rental, a
purchase, tips. The add-on, its payment platform and its video host do the
selling and the streaming; Aris shows the box office, sends the buyer to the
checkout in the browser, keeps the buyer's code on their computer and plays
with it. Aris receives no payment and no sale.

The template (`addon-template/README.md`) is a complete one: Cloudflare
Workers, Paddle and Mux, with an admin page and Studio.

### What it says

The manifest says it sells:

```json
"estrenos": { "version": 1, "seller": "Aurora Films", "platform": "Paddle", "test": false,
              "currency": "EUR", "recover": true, "studio": true }
```

Each film's meta carries its box office:

```json
"boxOffice": {
  "seller": "Aurora Films", "platform": "Paddle", "test": false, "currency": "EUR",
  "offers": [
    { "id": "premiere", "kind": "premiere", "amount": 600, "showtime": 1797703973104,
      "until": 1797876773104, "together": true, "onSale": true },
    { "id": "rental", "kind": "rental", "amount": 399, "hours": 48, "from": null, "onSale": true },
    { "id": "purchase", "kind": "purchase", "amount": 999, "from": null, "onSale": true }
  ],
  "tips": { "minimum": 200, "suggested": [200, 500, 1000] },
  "terms": "https://…/terms"
}
```

Amounts in cents of `currency`; times in milliseconds since 1970. `kind` is
`premiere` (watched from `showtime` to `until`; `together`: everyone at the
same point of the film), `rental` (`hours` from the first play), `purchase`
or `free` (anyone plays it). `from`: on sale from then. `test`: a checkout
without money (Aris says so).

### What Aris asks

All `POST` with a JSON body, at the add-on's address (its manifest's, without
`/manifest.json`):

| | |
|---|---|
| `/estrenos/checkout` `{film, offer, tip, viewer}` | `{session, url, test}`: Aris opens `url` in the browser. `offer` `"tip"` with a free film: a tip alone. |
| `/estrenos/claim` `{session}` | `{status: "pending" \| "paid" \| "failed" \| "refused", code, film, title, offer, validFrom, validUntil, hours}` — asked every few seconds while the buyer pays. |
| `/estrenos/redeem` `{code}` | What a code is (the same fields), for a code typed in or a screener's link. |
| `/estrenos/play` `{film, code, viewer}` | `{streams: [{url, title}], start, until}`; or an error: `not_yet` (with `showtime`), `expired`, `invalid`. `start`: seconds into the film (a premiere watched together). |
| `/estrenos/recover` `{email, order}` | `{purchases: [...]}`: a buyer's codes again (a new computer). |
| `/estrenos/events` `{viewer, film, minute, finished}` | How far someone watched (unless they turned it off in Aris). |

`viewer` is a random id Aris makes for each add-on (two add-ons can't match
their viewers). When the checkout is paid, the page in the browser goes back
to Aris with `aris://estrenos/return?addon=<add-on id>&session=<session>`;
Aris was asking already, so the link only brings it to the front.

A screener (a press link) is `aris://estrenos/redeem?addon=<manifest>&code=<code>`.

### Studio

Studio is the creator's side, inside Aris. It is in the sidebar once a device
is linked, or before that from Settings › General (with an example studio and
a field to paste the link). The add-on's admin page makes a link for each
device: `aris://studio/link?addon=<manifest>&key=<key>`. Aris keeps the key in the system's credential store and sends it as
`Authorization: Bearer <key>`:

| | |
|---|---|
| `GET /studio/whoami` | `{studio, addon: {id, manifest}, device: {id, name}, currency}` |
| `GET /studio/overview?days=30` | `{kpis, daily, byKind, films, next, parts}` |
| `GET /studio/films/<id>/stats?days=30` | `{kpis, retention, drop, money, funnel, countries}` |
| `GET` / `PUT /studio/films/<id>/sales` | how it is sold (`{sales}`), its screeners |
| `POST /studio/films/<id>/screeners` `{label, days}` | `{code, until, link}` |
| `GET /studio/devices`, `DELETE /studio/devices/<id>` | its devices; taking one's key away |

An add-on that moves says so in its manifest (`"movedTo":
"https://…/manifest.json"`, the same `id`): Aris follows it, with the
buyers' codes.

### Trying it on your own computer

The template runs locally as Cloudflare would run it, with no account: a test
checkout without money (no Paddle), films from plain links (no Mux).

1. [Node.js](https://nodejs.org) 18 or later.
2. In `addon-template/`: `ADMIN_PASSWORD=<a password>` in `.dev.vars`, then
   `npm install` and `npx wrangler dev --port 8787`.
3. `http://127.0.0.1:8787/admin`: a film with a plain link, its prices, *Published*.
4. *Link a device* and open its `aris://studio/link?…` link: Aris asks, links
   Studio and adds the add-on.
5. Buy a ticket in Aris: the test checkout opens; *Pay (test)*.

Studio and Estrenos take HTTP only at `localhost` and `127.0.0.1`. With no
add-on at all, *Settings › General › Show Studio in the sidebar* opens an
example studio.
