<p align="center"><img src="assets/brand/ARIS-App.png" width="128" alt=""></p>
<h1 align="center">Aris Player</h1>
<p align="center">A cozy video and music player for Windows and Mac, with a reader for manga and comics.<br>Free, open source, no ads.</p>
<p align="center"><a href="https://inseyven.github.io/aris-player/">Website</a> · <a href="docs/README.md">Guides</a> · <a href="docs/en/first-addon.md">Make an add-on</a> · <a href="docs/en/box-office.md">Sell your films</a> · <a href="https://ko-fi.com/G2G21TWPA">Support it on Ko-fi</a></p>

<!-- pictures: docs/img (made with invented films; see tools/showcase) -->
![Home, on tinted glass over a dusk wallpaper](docs/img/en/home.webp)

[Español, más abajo](#en-español)

## What it does

- **Plays what you have.** Your films, series and music, in order, with their
  posters and covers. Built on [mpv](https://mpv.io).
- **Looks after the picture.** HDR10, HLG and Dolby Vision; RTX Video and other
  upscalers; smooth motion; subtitles that do not glare in HDR.
- **Reads.** Manga and comics from your files or from add-ons, with a lamp to read
  under, and their bubbles translated on your computer.
- **Lets your wallpaper through.** Moods on paint cards, or one of your own, on
  tinted or clear glass. And a sober style with none of the drawings.
- **On the TV.** Everything big, with a controller.
- **Asks for no account.** No sign-up, no statistics: your library and your history
  are kept on your computer.
- **Grows with add-ons**, which Aris draws in its own way. It starts with none
  turned on. You can [share yours](docs/en/using-addons.md#sharing-them) with a friend.

| | |
|---|---|
| ![The same Home over another wallpaper](docs/img/en/home-fjord.webp) | ![A night mood on clear glass](docs/img/en/home-night.webp) |
| ![The sober style](docs/img/en/home-sober.webp) | ![TV mode](docs/img/en/tv.webp) |

## Get it

Both are in the [latest release](https://github.com/inseyven/aris-player/releases/latest):

- **Windows** 10 or 11, 64-bit: `Aris-Player-Setup`.
- **Mac** with Apple silicon (M1 or later) and macOS 15 or later: the one that ends
  in `mac.dmg`. It is a new version: if something fails, [tell us](https://github.com/inseyven/aris-player/issues).

Each system may warn that it does not know the app yet; [this is why, and what to
do](docs/en/getting-started.md#install).

**Only the copies from this page are official.** In *Settings › Advanced*, *This
copy* says whether yours is signed by Seyven.

## For those who make things

- **Add-ons.** Two files are enough: [your first one](docs/en/first-addon.md) takes
  ten minutes, and it works [on Windows and Mac](docs/en/windows-and-mac.md).
  Then, the [reference](docs/addons.md). Most add-ons made for Stremio
  work too: [how to add one](docs/en/using-addons.md#add-ons-made-for-stremio).
- **Films.** Sell yours from [your own box office](docs/en/box-office.md):
  premieres, rentals, purchases and tips. Aris takes nothing.
- **Drawings.** [Backgrounds for the reader](docs/reader-backgrounds.md), with your
  name and your link on them.

## For those who test monitors

[VS mode](docs/en/comparing-monitors.md) plays the same video on two monitors, in
sync, each with the picture made for it. It shows what each one declares, can
leave the picture untouched, and brings five test pictures. It is for comparing
by eye: it does not measure or calibrate.

## Support it

One person makes Aris Player, with no ads. If it keeps you company, you can help
it go on. It unlocks nothing: you already have it all.

[![Support me on Ko-fi](https://ko-fi.com/img/githubbutton_sm.svg)](https://ko-fi.com/G2G21TWPA)

## Build it

Qt 6.8 or later, libmpv, FFmpeg, libtorrent and CMake. The Windows build is made
with MinGW-w64 (`installer/mingw-w64.cmake`); `installer/build.sh` makes the
installers.

```sh
cmake -B build -G Ninja && cmake --build build
```

A build of your own says so in *Settings › Advanced*, and does not update itself
from the official page.

## License

© 2026 Seyven. [GPL-3.0 or later](LICENSE.txt), with additional terms: keep the
authorship, and mark a modified version as not the official one. The names and
logos are not part of the license. [Third-party notices](THIRD-PARTY-NOTICES.txt).

Aris is a player: it hosts, indexes and recommends no content. Each person
answers for what they play and for the add-ons they add. Stremio is a trademark
of Smart Code OOD. Aris Player is not affiliated with it, nor with Software GmbH
or its ARIS products.

The comic in the pictures is [Pepper&Carrot](https://www.peppercarrot.com) by
David Revoy, CC BY 4.0. The films are invented.

---

## En español

Un reproductor acogedor de vídeo y música para Windows y Mac, con un lector de manga y
cómic. Gratis, de código abierto y sin anuncios.

- [Empezar](docs/es/empezar.md): instalarlo y orientarte.
- [Imagen y sonido](docs/es/imagen-y-sonido.md): HDR, reescalado, fluidez, subtítulos.
- [A tu gusto](docs/es/a-tu-gusto.md): ambientes, cristal, pegatinas, estilo sobrio.
- [Usar add-ons](docs/es/usar-addons.md), también los hechos para Stremio.
- [Tu primer add-on](docs/es/primer-addon.md), en diez minutos.
- [Un add-on para Windows y Mac](docs/es/windows-y-mac.md).
- [Tu cartelera](docs/es/tu-cartelera.md): vende tus películas; Aris no se queda nada.
- [Comparar monitores](docs/es/comparar-monitores.md) con el modo VS.

Sin cuentas ni estadísticas: tu biblioteca y tu historial se guardan en tu
ordenador. Y tus add-ons puedes [compartirlos](docs/es/usar-addons.md#compartirlos)
con un amigo.

Aris Player lo hace una sola persona. Si te acompaña, puedes
[ayudar a que siga](https://ko-fi.com/G2G21TWPA). No desbloquea nada: ya lo
tienes todo.
