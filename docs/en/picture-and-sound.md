# Picture and sound

Nearly all of it is in *Settings › Video* and *Settings › Audio*. What is used
most changes while you watch: right click on the picture.

## HDR

Aris shows HDR10, HLG and Dolby Vision. It takes an HDR display and “Use HDR”
turned on in *Windows Settings › System › Display*. On an ordinary display, HDR
video is converted by itself.

| In *Settings › Video* | What it does | For whom |
|---|---|---|
| Fit Display | Aris fits the highlights to what your monitor says it reaches | Nearly everyone |
| As Mastered | The signal goes out as it is and the monitor adapts it | TVs and monitors with good tone mapping of their own |

If the picture looks dull, first check that Windows has HDR on.

## Sharper

- **Super Resolution** enlarges the video to the size of your screen. With an
  NVIDIA RTX it uses RTX Video; with an Intel, theirs. It does nothing when the
  video is that size already.
- **Upscaling** picks another method, for any graphics card: FSR (light),
  ArtCNN (careful) or Anime4K (animation).
- **RTX Video HDR** turns ordinary video into HDR. It takes an NVIDIA RTX and an
  HDR display. It is an interpretation, not the HDR of the original.

## Smoother

**Smooth motion** takes the judder out of 24 pictures a second. It normally
blends frames. Its best quality, RIFE, makes new ones in between: it is
downloaded separately (about 51 MB) and wants a good graphics card. If it cannot
keep up, it goes down to blending by itself.

## What is being applied

In the player, the tags by the bar say what is really happening: 4K, HDR10,
Dolby Vision, RTX Video. If you turn something on and its tag does not show,
that video or that computer does not allow it. `Ctrl+I` gives all the details.

## Subtitles

*Subtitles and audio › How they look*: outline, box or bubble; typeface, size,
height, color and **brightness**, so they do not glare in HDR. Those with a style
of their own (ASS) keep it, unless you choose yours.

## Sound

- **Send Dolby and DTS to the receiver** passes the sound to it untouched.
- **Night mode** makes dialogue louder and explosions softer.
- **Exclusive mode** keeps the audio output for Aris alone.
