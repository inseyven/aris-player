# Search, order, filters and pages in an Aris catalog

A working add-on to read and copy from. It uses made-up works, so it runs with
no website. It needs **Aris 0.11.56** or later for `sort`, filters of your own
and written ones, and **0.11.57** for `year`; earlier versions leave those out
and ask without them.

**The add-on draws nothing.** Its `manifest.json` says what each catalog takes
(`extra`); Aris draws the search field and the menus, and calls the add-on with
what the user chose.

| You write in `extra` | Aris shows | You get in `q.extra` |
|---|---|---|
| `{ "name": "search" }` | a search field in Leer; your results in Aris's own search | `search: "text"` |
| `{ "name": "sort", "options": [ … ] }` | the menu of your orders | `sort: "old"` |
| `{ "name": "genre", "options": ["Drama", "Horror"] }` | the genres | `genre: "Drama"` |
| `{ "name": "year" }` | Aris's menu of years and decades | `year: "2010-2019"` |
| `{ "name": "status", "title": "Status", "options": [ … ] }` | a menu of your own, with that title | `status: "done"` |
| `{ "name": "tag", "title": "Tags", "custom": true }` | a menu with a field to write in | `tag: "robots"` |
| `{ "name": "skip" }` | more works on scrolling, and *Load More* | `skip: 40` |

## Newest and oldest: `sort`

```json
{ "name": "sort", "default": "new", "options": [
    { "value": "new", "title": { "en": "Newest first", "es": "Nuevos primero" } },
    { "value": "old", "title": { "en": "Oldest first", "es": "Antiguos primero" } } ] }
```

- Up to 20 orders, whichever you have: popular, by name, last updated…
- `value` is what you get; `title`, what the user reads.
- **With the `default` one, `sort` does not come.** Take it as your default:
  `extra.sort || "new"`. Without a `default`, it is the first.
- **Order first, cut the page after.** The other way round, each page is in order
  and the whole is not.
- In films and series your orders take the place of Aris's own *Order* menu,
  which only orders what is already loaded.

## Years: `year`

`{ "name": "year" }`, with nothing else: Aris puts the years in. You get one of:

- `"2026"`: that year;
- `"2010-2019"`: from one to the other, both included;
- `"-1949"`: that year and before.

`years()` in `main.js` turns the three into a first and a last year. Without it,
films and series still get a Year filter, but Aris can only pick from what it has
loaded: it asks for page after page to find them. Asked of you, it is quicker.
Need other choices? Give it your own `options`, as any other filter.

## Filters of your own

Any other name (letters, digits, `_` and `-`), up to 6 in a catalog, with:

- `title`: the menu's name. Needed.
- `options`: words (`["school", "travel"]`), or `{ "value", "title" }`.
- `"custom": true`: **the user can write one** that is not among the `options`.
  With no `options`, it is only a field. It works on `genre` too.
- `"optionsLimit": 5`: up to five at once. You get a list with two or more, and
  a string with one: `list()` in `main.js` makes it always a list.

What is written comes as it was typed, up to 60 characters. Compare it without
minding the case, and answer an empty `metas` when nothing fits.

## Rules worth knowing

- **`skip` is a count of works, not a page number.** For numbered pages:
  `Math.floor(skip / PAGE) + 1`.
- **An empty `metas` ends the list.** Always answer the same number of works
  until then.
- **`search` comes with `sort` at most**, never with the filters.
- **Put `search` in one catalog of each type.** Aris asks every catalog that has
  it, so two would show each result twice. Leer uses the first one.
- **`genre` comes exactly as you wrote it in `options`.** Keep the names your
  API understands, or turn them into its ids in your script.
- **Give each work its `genres`.** In Leer, if the user picks more than your
  `optionsLimit`, Aris matches the rest on them.
- **Films and series: give each one `releaseInfo`** (`"2026"`). Without
  `year` in `extra`, Aris's own Year filter works on it.
- `"isRequired": true` on `genre` leaves out "All". On anything else, the catalog
  is only for searching. On `sort` it does nothing.

## In a web add-on

The same `extra` in `manifest.json`. What was chosen comes in the address, each
value percent-encoded, joined with `&`:

```
/catalog/comic/all.json
/catalog/comic/all/search=glass%20garden.json
/catalog/comic/all/genre=Drama&genre=Horror.json
/catalog/comic/all/genre=Drama&skip=40&sort=old&tag=rock%20%26%20roll.json
```

```js
// Node, with no packages:
// /catalog/<type>/<id>/<extra>.json → q, the same one a native add-on gets
function read(path) {
    var m = /^\/catalog\/([^\/]+)\/([^\/]+?)(?:\/([^\/]+))?\.json$/.exec(path);
    if (!m)
        return null;
    var extra = {};
    (m[3] || "").split("&").filter(Boolean).forEach(function (pair) {
        var at = pair.indexOf("="), key = decodeURIComponent(pair.slice(0, at));
        var value = decodeURIComponent(pair.slice(at + 1));
        extra[key] = key in extra ? [].concat(extra[key], value) : value;
    });
    return { type: decodeURIComponent(m[1]), id: decodeURIComponent(m[2]), extra: extra };
}
```

Pass it the path as it came (`req.url`), before anything decodes it. From there
on, `asked(q)` in `main.js` and the rest are the same.

## Try it

*Add-ons › From a folder…*, and choose this folder. The films are in Discover;
the comics, in Leer. *Read Again*, in its settings, reads your changes.
