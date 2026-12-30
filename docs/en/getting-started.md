# Getting started with Aris Player

Aris Player is a player for Windows and Mac: your videos and your music, and comics and
manga too. It is free, open source and has no ads. It brings no films, series
or comics: you put in yours, or those of the add-ons you add.

## What you need

- Windows 10 or 11, 64-bit, or [a Mac](#on-a-mac).
- For HDR, an HDR display with “Use HDR” turned on in Windows.
- For RTX Video, an NVIDIA RTX graphics card. Without one, the rest works the same.

## Install

1. Download `Aris-Player-Setup` from the official page.
2. Open it. **Windows may warn that it does not recognize the app**: it does not
   carry a signature Windows knows yet. Choose *More info*, then *Run anyway*,
   only if you got it from the official page.
3. It installs for your user, with no administrator rights.

To make sure your copy is the real one, open *Settings › Advanced*: *This copy*
has to say “Official, signed by Seyven”.

### On a Mac

It needs a Mac with Apple silicon (M1 or
later) and macOS 15 or later.

1. Open `Aris-Player-…-mac.dmg` and drag Aris to Applications.
2. Open it. **macOS says it cannot check it**, because Apple does not know its
   signature. Close that message.
3. Go to *System Settings › Privacy & Security*, find Aris at the bottom and choose
   *Open Anyway*. Only if you got it from the official page.

RTX Video is only on Windows: on a Mac, Apple's own upscaling does that work. A Mac
plays protected video only with FairPlay.

## The first time

The introduction asks three things, and all of them can be changed later:

- **A mood**: the colors of the app.
- **Your folders**: Aris looks through them and sorts films, series and albums.
  It moves and renames nothing.
- **The picture**: Super Resolution and RTX Video HDR, if your computer can.

## Two sides

![Home](../img/en/home.webp)

By the search there are two buttons:

- **Player**: what is on your computer. Music, Video, Playlists and Sources.
- **Online**: what comes through add-ons. Discover, Read and Calendar.

Home is on both. Add-ons and Settings are always at the bottom left.

## Playing

![The player](../img/en/player.webp)

| To | Do |
|---|---|
| Open one thing | Drop it on the window, or `Ctrl+O` |
| Open a link | Paste it in the search, or `Ctrl+U` |
| Pause | Click the picture, or `Space` |
| Full screen | Double click |
| See every option | Right click on the picture, or the “…” button |
| Do something else while it plays | The back arrow: the video stays at the foot of the page |

On a Mac, `⌘` does what `Ctrl` does here.

In the menu, the pin of each option keeps it in the row of controls. The other
shortcuts are in *Settings › Shortcuts*.

## Reading

![The reader, with Pepper&Carrot by David Revoy (CC BY 4.0)](../img/en/reader.webp)

*Read* has your comics: `.cbz` files and folders of pictures, or an add-on's.
Read by the page, two pages at a time or as one strip. The lamp changes the
light and the place you read in.

*Translate* reads the bubbles and letters them in your language **on your
computer**: no page leaves it. The first time it downloads the translator
(about 2 GB for the fast one, more for the careful one).

- **A whole chapter ahead**: in the same note, this chapter or the next one. You can go
  on reading, or close the reader: it goes on while Aris is open.
- **A bubble that reads wrong**: click it with the right button and write it yourself.
  *As It Was* gives back the translator's.

## On the TV

![TV mode](../img/en/tv.webp)

The screen button at the bottom left opens TV mode: everything big, for a
controller. Connecting one offers it too.

## Torrents and your VPN

If you use a VPN, Aris can send torrents only through it: *Settings › Network &
Streaming › Your VPN*.

1. Connect your VPN in its own app, as always. Aris does not bring one.
2. Turn on *Torrents only through your VPN*. Aris says which one it found; if you
   have several (your work's, say), choose it there.

If the VPN disconnects, torrents stop at once and go on when it is back. It covers
torrents: add-ons and websites use the network as the computer does. Aris cannot
tell how good a VPN is, nor whether it keeps records.

## When something goes wrong

- Hold `Shift` while Aris opens to start in safe mode, with add-ons paused.
- `%APPDATA%\ARIS\ARIS\messages.txt` (on a Mac,
  `~/Library/Application Support/ARIS/ARIS/messages.txt`) keeps the warnings of the last session. It
  may hold names of your files: look at it before sharing it.

The folder is called `ARIS` because that was the program's name. It is the same one.
