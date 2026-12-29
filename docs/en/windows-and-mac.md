# One add-on for Windows and Mac

An add-on is a script and a few pictures, and Aris runs it the same way on both. **You
make one `.arise` file, and it works on both.** This guide is about the few things that
do change, and how to try them.

Never made one? Begin with [your first add-on](first-addon.md).

## What is the same

Catalogs, pages, streams, subtitles, manga, filters, settings, permissions, storage and
its own tab. If your add-on only uses `aris.http`, you have nothing to change.

## What changes

| | Windows | Mac |
|---|---|---|
| `aris.system` | `"windows"` | `"macos"` |
| `aris.browser.render` loads the page in | Microsoft Edge (WebView2) | WebKit, as in Safari |
| Protected video | PlayReady, Widevine | FairPlay |
| Needs | Windows 10 or 11, 64-bit | Apple silicon, macOS 15 or later |

`aris.system` and pages on a Mac came with **Aris 1.5.0**. Before that, `aris.system`
is `undefined`.

## Pages that need a browser

`aris.browser.render` is written the same for both. As each uses a different browser:

- **Wait for something you need**, not for a time: `waitFor: ".player"`.
- **Do not trust the page to be identical.** Some websites send other pages to Safari.
- **Take the `headers` that come with each video** and pass them on as they are. They
  carry the name of the browser that asked, and some websites check it.
- **Write the `script` in its place**, as `script: function () { … }`. It runs in the
  page, so it does not see your variables.

```js
aris.browser.render("https://video.example.com/watch/123", {
    waitFor: ".player",
    capture: "media"
}).then(function (r) {
    var v = r.media[0];
    return { streams: v ? [{ url: v.url,
                             behaviorHints: { proxyHeaders: { request: v.headers } } }] : [] };
});
```

On Windows, a computer without WebView2 cannot load pages, and Aris says so. Windows 11
brings it.

## Protected video

No protection works on both, so your service needs FairPlay for Macs and PlayReady or
Widevine for Windows. Give each one its own:

```js
aris.stream(function (q) {
    var mac = aris.system === "macos";
    return { streams: [{
        title: "HD",
        url: mac ? "https://cdn.example.com/film/master.m3u8"
                 : "https://cdn.example.com/film/manifest.mpd",
        drm: mac ? { system: "fairplay",
                     licenseUrl: "https://licence.example.com/fairplay",
                     certificateUrl: "https://licence.example.com/fairplay.cer" }
                 : { system: "widevine",
                     licenseUrl: "https://licence.example.com/widevine" }
    }] };
});
```

If you have only one of them, answer `{ streams: [] }` on the other system and say in
your add-on's description where it plays: it is better than a video that fails. The rest
is in [the reference](../addons.md#protected-video-in-testing).

## Ask what it can do, not where it is

Use `aris.system` only to choose between two things that exist, as above. For the rest,
try it and have a way out:

```js
aris.browser.render(url, { waitFor: "h1" }).catch(function (e) {
    aris.log("no page:", e.message);
    return null;                       // and go on with what you have
});
```

## The package

1. Write file names the same everywhere, capitals too: `Logo.png` is not `logo.png`.
2. Zip the folder. On Windows, *Compress to ZIP file*; on a Mac, *Compress*. What Finder
   adds of its own is left out by Aris.
3. Change `.zip` to `.arise`. If Windows does not show the ending, turn on *View › Show ›
   File name extensions* in Explorer.

It is the same file for both: do not make two. On either, it opens with a double click,
or from *Add-ons › Add › .arise file…*.

## Try it on both

[`examples/windows-and-mac`](../../examples/windows-and-mac) is an add-on that tries
everything on this page and says what works on the computer it is on. Add it from
*Add-ons › Add › From a folder…*.

No Mac, or no Windows? Ask someone to add your add-on from its folder, not from the
`.arise` file: only then do its settings show what your script writes, and they can send
it to you.

## When it fails on one of them

| Aris, or your add-on's log, says | It is usually |
|---|---|
| *The add-on does not answer this request* (before 1.5.2, *Not found there (404)*) | Your script has nothing for it. The manifest offers a catalog, say, and there is no `aris.catalog(…)` |
| *The add-on ran into a problem* | An error in your script. Its log says the line |
| *The page was not ready in time* | What you wait for in `waitFor` is not on that page. Look at `r.html` with `waitFor: "load"` |
| *Rendering pages needs Microsoft Edge WebView2* | That Windows does not have it |
| It plays on one and not on the other | The stream's `drm`, or `headers` you wrote by hand |

**Is it Aris or your add-on?** Add the example above. If it says yes to everything, look
in your add-on.

Aris's own warnings are in:

- Windows: `%APPDATA%\ARIS\ARIS\messages.txt`
- Mac: `~/Library/Application Support/ARIS/ARIS/messages.txt`

They may hold names of your files: look at them before sharing them.

## Before you hand it out

- [ ] One `.arise` file, tried on Windows and on a Mac.
- [ ] Protected video: a stream for each system, or none and the description says so.
- [ ] No `headers` with a browser's name written by hand.
- [ ] If it needs `aris.system` or pages on a Mac, say “Aris 1.5.0 or later” in its description.
- [ ] Only what is yours, free or used with permission.
