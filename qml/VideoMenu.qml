// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// the ⋯ menu of the video (also on right click): picture, subtitles, audio, tools
import QtQuick
import VISIV.Core

GlassMenu {
    id: root

    width: Theme.dp(340)

    signal mediaInfoRequested()
    signal jumpRequested()
    signal osd(string text)
    signal outputsRequested(Item from)
    // "picture" (brightness, contrast…), "enhance" (super resolution, HDR…),
    // "sleep" (sleep timer) or "equalizer"
    signal submenuRequested(Item from, string kind)
    signal castRequested()
    // (a narrow window: what left the bar is here, first)
    property bool slim: false

    // outputs of the audio driver in use (mpv also lists every other driver's)
    readonly property var outputs: {
        const all = t.audioDevices || []
        const prefix = (t.ao || "") + "/"
        return all.filter(d => d.name === "auto" || (t.ao && d.name.startsWith(prefix)))
    }
    readonly property string outputName: {
        for (const d of outputs)
            if (d.name === t.audioDevice)
                return d.name === "auto" ? qsTr("System default") : d.description
        return qsTr("System default")
    }

    readonly property var t: Player.tuning

    function fmtDelay(v) {
        const ms = Math.round((v || 0) * 1000)
        return (ms > 0 ? "+" : "") + ms + " ms"
    }

    // video-aspect-override comes back as a number (-1 / 0: none)
    readonly property string aspectKey: {
        const a = Number(t.aspect)
        if (!(a > 0)) return "no"
        const known = { "16:9": 16 / 9, "4:3": 4 / 3, "21:9": 64 / 27, "2.35:1": 2.35, "1:1": 1 }
        for (const k in known)
            if (Math.abs(known[k] - a) < 0.01) return k
        return "other"
    }
    readonly property string fitKey: t.keepaspect === false ? "stretch" : (Number(t.panscan) > 0.5 ? "fill" : "fit")

    GlassMenu.Header { visible: root.slim; text: qsTr("Playback") }
    GlassMenu.Entry {
        id: speedEntry
        visible: root.slim
        text: qsTr("Playback speed")
        trailingText: (+Player.speed.toFixed(2)) + "×"
        hasSubmenu: true
        closeOnClick: false
        onClicked: root.submenuRequested(speedEntry, "speed")
    }
    GlassMenu.Choices {
        visible: root.slim
        plain: true
        text: qsTr("Repeat")
        model: [ { text: qsTr("Off"), value: 0 }, { text: qsTr("This one"), value: 2 }, { text: qsTr("All"), value: 1 } ]
        value: Player.repeatMode
        onPicked: (v) => { Player.repeatMode = v; root.osd(v === 2 ? qsTr("Repeat this video") : (v === 1 ? qsTr("Repeat all") : qsTr("Repeat off"))) }
    }
    GlassMenu.Entry {
        visible: root.slim
        text: qsTr("Play on a TV")
        trailingText: Cast.device !== "" ? Cast.deviceName : ""
        onClicked: root.castRequested()
    }
    GlassMenu.Header { text: qsTr("Picture") }
    GlassMenu.Choices {
        plain: true
        text: qsTr("Aspect")
        model: [ { text: qsTr("Auto"), value: "no" }, { text: "16:9", value: "16:9" }, { text: "4:3", value: "4:3" },
                 { text: "21:9", value: "21:9" }, { text: "1:1", value: "1:1" } ]
        value: root.aspectKey
        onPicked: (v) => { Player.setOption("video-aspect-override", v); root.osd(qsTr("Aspect ratio: %1").arg(v === "no" ? qsTr("Auto") : v)) }
    }
    GlassMenu.Choices {
        plain: true
        text: qsTr("Size")
        model: [ { text: qsTr("Fit"), value: "fit" }, { text: qsTr("Fill"), value: "fill" }, { text: qsTr("Stretch"), value: "stretch" } ]
        value: root.fitKey
        onPicked: (v) => {
            Player.setOption("keepaspect", v !== "stretch")
            Player.setOption("panscan", v === "fill" ? 1.0 : 0.0)
            root.osd(v === "fill" ? qsTr("Fill the window") : (v === "stretch" ? qsTr("Stretch") : qsTr("Fit in the window")))
        }
    }
    // turned by hand (0° is as the file has it), or to the window's shape
    GlassMenu.Choices {
        plain: true
        text: qsTr("Rotate")
        model: [ { text: qsTr("Auto"), value: "auto" }, { text: "0°", value: "0" }, { text: "90°", value: "90" },
                 { text: "180°", value: "180" }, { text: "270°", value: "270" } ]
        value: Settings.autoRotate ? "auto" : String(Number(root.t.rotation) || 0)
        onPicked: (v) => root.osd(Player.rotateTo(v))
    }
    GlassMenu.Entry {
        id: pictureEntry
        text: qsTr("Adjustments")
        trailingText: [root.t.brightness, root.t.contrast, root.t.saturation, root.t.gamma]
                      .some(v => Math.abs(Number(v) || 0) > 0) ? qsTr("Custom") : qsTr("Original")
        hasSubmenu: true
        closeOnClick: false
        onClicked: root.submenuRequested(pictureEntry, "picture")
    }
    GlassMenu.Entry {
        id: enhanceEntry
        text: qsTr("Video Quality")
        trailingText: {
            const on = []
            if (Settings.superResolution && Settings.upscaler > 0) on.push(["", "FSR", "ArtCNN", "Anime4K"][Settings.upscaler])
            else if (Platform.windows && Settings.superResolution) on.push(qsTr("VSR"))
            else if (Platform.mac && Settings.superResolution) on.push("MetalFX")
            if ((Platform.mac || Platform.windows) && Settings.frameInterpolation) on.push(qsTr("Smooth motion"))
            if (Settings.sharpen) on.push(qsTr("Sharpened"))
            if (Platform.windows && Settings.rtxHdr) on.push(qsTr("RTX HDR"))
            if (Player.dolbyVisionSwitchable && !Settings.dolbyVision) on.push(qsTr("DV off"))
            if (Settings.hdrMode === 1) on.push(qsTr("HDR as mastered"))
            return on.length ? on.join(" · ") : (Settings.hardwareDecoding ? qsTr("Standard") : qsTr("Software"))
        }
        hasSubmenu: true
        closeOnClick: false
        onClicked: root.submenuRequested(enhanceEntry, "enhance")
    }
    GlassMenu.Entry {
        text: qsTr("Crop Black Bars")
        trailingText: !Settings.autoCrop ? qsTr("Off") : (Player.cropped !== "" ? qsTr("Cropped") : qsTr("Auto"))
        checked: Settings.autoCrop
        closeOnClick: false
        onClicked: {
            Settings.autoCrop = !Settings.autoCrop
            root.osd(Settings.autoCrop ? qsTr("Black bars are cropped when the picture has them") : qsTr("The whole frame is shown"))
        }
    }
    GlassMenu.Entry {
        text: qsTr("Deinterlace")
        trailingText: root.t.deinterlace === "yes" ? qsTr("On") : qsTr("Auto")
        checked: root.t.deinterlace === "yes"
        closeOnClick: false
        onClicked: Player.setOption("deinterlace", root.t.deinterlace === "yes" ? "auto" : "yes")
    }

    GlassMenu.Separator { }
    GlassMenu.Header { text: qsTr("Subtitles") }
    GlassMenu.Stepper {
        text: qsTr("Delay")
        valueText: root.fmtDelay(root.t.subDelay)
        isDefault: Math.abs(Number(root.t.subDelay) || 0) < 0.0005
        onDecrease: Player.adjust("sub-delay", -0.1)
        onIncrease: Player.adjust("sub-delay", 0.1)
        onReset: Player.setOption("sub-delay", 0.0)
    }
    GlassMenu.Stepper {
        text: qsTr("Size")
        valueText: Math.round((Number(root.t.subScale) || 1) * 100) + " %"
        isDefault: Math.abs((Number(root.t.subScale) || 1) - 1) < 0.005
        onDecrease: Player.setOption("sub-scale", Math.max(0.3, (Number(root.t.subScale) || 1) - 0.1))
        onIncrease: Player.setOption("sub-scale", Math.min(3, (Number(root.t.subScale) || 1) + 0.1))
        onReset: Player.setOption("sub-scale", 1.0)
    }

    GlassMenu.Separator { }
    GlassMenu.Header { text: qsTr("Audio") }
    GlassMenu.Stepper {
        text: qsTr("Delay")
        valueText: root.fmtDelay(root.t.audioDelay)
        isDefault: Math.abs(Number(root.t.audioDelay) || 0) < 0.0005
        onDecrease: Player.adjust("audio-delay", -0.05)
        onIncrease: Player.adjust("audio-delay", 0.05)
        onReset: Player.setOption("audio-delay", 0.0)
    }
    SpeakersChoice { onOsd: (text) => root.osd(text) }
    GlassMenu.Entry {
        text: qsTr("Night Mode")
        trailingText: !Settings.nightMode ? qsTr("Off") : (Player.audioBitstream ? qsTr("Not with passthrough") : qsTr("On"))
        checked: Settings.nightMode
        closeOnClick: false
        onClicked: {
            Settings.nightMode = !Settings.nightMode
            root.osd(Settings.nightMode ? qsTr("Night mode: quiet dialogue louder, loud scenes softer") : qsTr("Night mode off"))
        }
    }
    GlassMenu.Entry {
        id: equalizerEntry
        text: qsTr("Equalizer")
        trailingText: !Settings.equalizer ? qsTr("Off")
                      : Player.audioBitstream ? qsTr("Not with passthrough")
                      : (Settings.equalizerPreset === "custom" ? qsTr("Custom")
                         : ((Player.equalizerPresets.find(p => p.id === Settings.equalizerPreset) || {}).name || qsTr("On")))
        checked: Settings.equalizer
        hasSubmenu: true
        closeOnClick: false
        onClicked: root.submenuRequested(equalizerEntry, "equalizer")
    }
    GlassMenu.Entry {
        id: outputEntry
        visible: root.outputs.length > 1
        text: qsTr("Output")
        trailingText: root.outputName
        hasSubmenu: true
        closeOnClick: false
        onClicked: root.outputsRequested(outputEntry)
    }

    GlassMenu.Separator { }
    GlassMenu.Entry {
        text: qsTr("Take Screenshot")
        trailingText: "S"
        onClicked: {
            const f = Player.screenshot(true)
            if (f) root.osd(qsTr("Screenshot saved to Pictures/ARIS"))
        }
    }
    GlassMenu.Entry {
        text: (Number(root.t.abA) >= 0 && Number(root.t.abB) >= 0) ? qsTr("Clear A-B Loop")
              : (Number(root.t.abA) >= 0 ? qsTr("Set Loop End (B)") : qsTr("Set Loop Start (A)"))
        trailingText: "L"
        onClicked: Player.cycleAbLoop()
    }
    GlassMenu.Entry { text: qsTr("Jump to Time…"); trailingText: "Ctrl+T"; onClicked: root.jumpRequested() }
    GlassMenu.Entry {
        id: sleepEntry
        text: qsTr("Sleep Timer")
        trailingText: Player.sleepTimer < 0 ? qsTr("End of video")
                      : (Player.sleepTimer > 0 ? qsTr("%1 min").arg(Player.sleepTimer) : qsTr("Off"))
        checked: Player.sleepTimer !== 0
        hasSubmenu: true
        closeOnClick: false
        onClicked: root.submenuRequested(sleepEntry, "sleep")
    }
    GlassMenu.Entry {
        visible: Player.learnedIntro.end !== undefined
        text: qsTr("Forget the Learned Intro")
        onClicked: {
            Player.forgetIntro()
            root.osd(qsTr("The intro of this series will be learned again"))
        }
    }
    GlassMenu.Entry { text: qsTr("Media Information"); trailingText: "Ctrl+I"; onClicked: root.mediaInfoRequested() }
    GlassMenu.Entry {
        visible: Player.url.toString().startsWith("file:")
        text: qsTr("Get Info…")
        onClicked: Tags.openEditor([Player.url.toString()])
    }
    GlassMenu.Entry {
        text: qsTr("Keep on Top")
        checked: Platform.onTop
        onClicked: Platform.onTop = !Platform.onTop
    }
}
