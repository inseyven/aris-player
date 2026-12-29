# Your first add-on

In ten minutes you will have a catalog of yours in Aris, with its page and its
play button. All it takes is a text editor. The finished thing is in
[`examples/first-addon`](../../examples/first-addon).

## How it works

An add-on is a folder with two files. `manifest.json` says what it is and where
it connects. `main.js` answers when Aris asks:

| Aris asks | You answer |
|---|---|
| `catalog`: what is there? | A list of small cards |
| `meta`: what is this one like? | The whole card |
| `stream`: where does it play from? | One or more video addresses |

You draw nothing: Aris does, and so your add-on looks right in every style and
on the TV.

## 1. Put your videos at hand

Make a folder with `first.mp4` and `second.mp4`, and a picture of each with the
same name: `first.jpg` and `second.jpg`. To serve it on your computer, open a
terminal in it. With [Python](https://www.python.org) installed:

```sh
python -m http.server 8000 --bind 127.0.0.1
```

## 2. The manifest

In another folder, `my-shorts`, make `manifest.json`:

```json
{
  "aris": 1,
  "id": "com.example.shorts",
  "version": "1.0.0",
  "name": "My Shorts",
  "description": "Two films to learn with.",
  "author": "Your name",
  "resources": ["catalog", "meta", "stream"],
  "types": ["movie"],
  "idPrefixes": ["shorts:"],
  "catalogs": [
    { "type": "movie", "id": "all", "name": "My Shorts", "extra": [{ "name": "search" }] }
  ],
  "settings": [
    { "key": "folder", "type": "url", "title": "Where your films are",
      "placeholder": "http://127.0.0.1:8000/" }
  ],
  "permissions": { "network": ["setting:folder"], "localNetwork": true }
}
```

- `id` is its name for good. Change it for one of yours, then leave it alone.
- `idPrefixes` tells Aris which cards are yours.
- `permissions` is what people see before adding it. Here it only asks for the
  address they write themselves. **Ask for the least.**

## 3. The script

Beside it, make `main.js`:

```js
var films = [
    { id: "shorts:first", name: "First Film", year: "2026", file: "first.mp4", about: "What it is about." },
    { id: "shorts:second", name: "Second Film", year: "2025", file: "second.mp4", about: "Another one." }
];
function folder() {
    var at = aris.settings().folder || "http://127.0.0.1:8000/";
    return at.slice(-1) === "/" ? at : at + "/";
}
function card(f) {
    return { id: f.id, type: "movie", name: f.name, year: f.year, description: f.about,
             poster: folder() + f.file.replace(".mp4", ".jpg") };
}
function find(id) { return films.filter(function (f) { return f.id === id; })[0]; }

aris.catalog(function (q) {
    var words = ((q.extra && q.extra.search) || "").toLowerCase();
    return { metas: films.filter(function (f) { return f.name.toLowerCase().indexOf(words) >= 0; }).map(card) };
});
aris.meta(function (q) {
    var f = find(q.id);
    return { meta: f ? card(f) : null };
});
aris.stream(function (q) {
    var f = find(q.id);
    aris.log("asked for", q.id);
    return { streams: f ? [{ url: folder() + f.file, title: "My copy" }] : [] };
});
```

## 4. Try it

![The example add-on in Discover](../img/en/first.webp)

1. In Aris: *Add-ons › Add › From a folder…* and choose `my-shorts`.
2. It shows under *In development*. Add it.
3. In its settings, write `http://127.0.0.1:8000/`.
4. Go to *Discover*: there are your two films.

When you change the code, press **Read Again** in its settings. What you write
with `aris.log` shows there too.

## When it does not show

| You see | It is usually |
|---|---|
| No add-on at all | A comma missing in `manifest.json`, or the file is not at the top of the folder |
| It is there, but empty | The script failed: look at its log |
| Cards with no picture | The address is not in `permissions`, or the `.jpg` has another name |
| It does not play | Open the video's address in a browser: if it fails there, it fails in Aris |

## 5. Hand it out

Zip the folder and rename it to `my-shorts.arise`. Whoever gets it opens it with
a double click. To update it, raise `version` and hand out the new file: each
person's settings stay.

Before you share it:

- Only what is yours, free or used with permission. You answer for what you hand out.
- No keys in the code: ask for them in a setting of type `password`.
- Just the permissions it needs. “Any website” scares people, and rightly so.

## And then

This one already works on Windows and Mac. If yours loads pages or protected video, read
[one add-on for both](windows-and-mac.md).

In the [reference](../addons.md): series and episodes, TV channels, subtitles,
manga, filters, and a tab of its own in your colors. If you need a server
(accounts, sales, a catalog that changes for everyone), make a web add-on. If
you want to sell your films, go on to [Your box office](box-office.md).
