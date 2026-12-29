# Comparing monitors with VS mode

VS mode puts the same video on two monitors at once, in sync, and gives each one
**the picture made for it**: its HDR, its brightness and its resolution. It is
for people who review displays, compare them on video or are choosing one.

Duplicating (or mirroring) the screen is no good for this: it makes both share the
same signal.

## Getting ready

1. Connect both monitors and choose **Extend** in Windows (not Duplicate). On a Mac,
   *System Settings › Displays*, with none of them mirrored.
2. Set each to its own resolution and refresh rate. Turn HDR on where there is one.
3. In Aris: *Settings › Advanced › VS mode*, turn on *VS button in the player*.
4. Open a video and press **VS**.

## The VS note

![The VS note over the player](../img/en/vs.webp)

| What | What for |
|---|---|
| The two cards | Resolution, refresh rate, HDR or SDR, bits, and the peak, the black and the SDR white each monitor declares |
| The arrow on the second card | With three monitors or more, goes to the next one |
| Show on Both | Starts and ends it. Above, how many milliseconds they are apart |
| Untouched picture | Takes away upscaling, added frames, RTX HDR and color changes. HDR goes out as it was mastered |
| Test pictures | Five, made for this |

Pause, seeks, speed and subtitles go together on both. The sound comes from the
main one. A double click on the second picture: with or without the taskbar.

> **“Declared” is not “measured”.** It is what the monitor tells the computer, and it
> is not always true.

## The test pictures

| Picture | What to look at |
|---|---|
| Blacks | The first step you can tell from black. Do it in the dark |
| Highlights | Each patch holds a slightly darker square. Where it disappears, the monitor has no more to give |
| Gradients | That they rise without steps, and that the gray leans to no color |
| Motion | Three speeds. Follow the bars with your eyes: the fewer trails, the better |
| SDR | The ten darkest steps and the ten brightest. All twenty should show |

They are 4K videos in 10 bits: HDR10, all but the last. The still ones are stored
without loss, so a step in a gradient comes from the monitor or its connection,
not from the file. The value of each patch is in
[`tools/patterns.py`](../../tools/patterns.py).

The test pictures are always seen as they are: no upscaling, no made frames and no
added sharpness, even when you have those on.

## A fair comparison

1. Leave both on for half an hour.
2. Turn on **Untouched picture**.
3. On the monitors, turn off dynamic contrast, the light sensor and power saving.
4. Start with Blacks and Highlights; then a scene you know well.
5. If you film it, set the camera's exposure and white balance by hand.

## What it does not do

It does not measure or calibrate, and is no replacement for a probe. With three
monitors it compares two: the window's and another. The two videos follow each
other by a few milliseconds, not to the exact frame, so it is no good for
measuring lag.
