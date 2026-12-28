# Backgrounds for the reader (Leer)

A background is the place the pages lie on in Aris's reader: a table, a window,
a corner of a room. Anyone can make one, give it away or sell it wherever they
like. Aris sells none, lists none and takes no part of it: whoever has the file
puts it in from the reader (*Lamp › Yours and from Artists › +*), by choosing
it, by pasting its https link, or by dropping it on the window.

## The file

An `.arisroom` file is a plain zip (stored or deflate, no password) with a
`room.json` at its root and one or two pictures:

```
lighthouse.arisroom
├── room.json
├── page.jpg
└── spread.jpg
```

```json
{
    "room": 1,
    "name": "The Lighthouse",
    "artist": "Your name",
    "link": "https://example.com/you",
    "license": "Personal use",
    "color": "#22345E",
    "page": "page.jpg",
    "spread": "spread.jpg"
}
```

- `room`: always `1`. `name`: up to 60 characters. Both are needed, and `page`.
- `artist` and `link` (https): shown under the backgrounds while yours is on;
  the name opens the link.
- `license`: a few words on what may be done with it, shown next to your name.
- `color`: what is seen while the picture comes, and what the reader's light
  takes as the room's. Without it, Aris takes it from the picture.
- `page`: for one page and for the long strip. `spread`: for two pages open.
  Without a `spread`, `page` is used for both.

## The pictures

- JPEG or PNG, sRGB, up to 24 MB each and 8192 pixels a side (60 MB the file).
  3840 × 2160 is a good size; Aris shows no more than that.
- They fill the window, cut at the edges as its shape asks: keep what matters
  away from the very edge, and think of 16:9 up to 21:9.
- The middle is under the pages. With one page of a manga at 16:9 it covers
  about the middle 45 % of the width; with two pages, about 85 %, so in
  `spread` what is seen is a band at each side, and above and below nearly
  nothing. The strip covers what the reader chooses, 62 % at first.
- The tray with the ruler comes up over the bottom centre when the mouse moves.
- The reader's lights (candle, moon, rain…) are laid over it by Aris: leave
  the light of the picture soft, or it is lit twice.

A second file with the same `name` and `artist` takes the place of the first:
that is how to send a new version.
