// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: the settings that matter from the sofa, with the controller:
// the languages wanted for audio and subtitles, and a few switches
import QtQuick
import VISIV.Core

Item {
    id: root
    signal toRail()
    signal choose(string title, string subtitle, var list)

    // the languages offered (ISO 639-2, as the player reads them)
    readonly property var languages: [
        { c: "spa", t: qsTr("Spanish") }, { c: "eng", t: qsTr("English") }, { c: "fra", t: qsTr("French") },
        { c: "deu", t: qsTr("German") }, { c: "ita", t: qsTr("Italian") }, { c: "por", t: qsTr("Portuguese") },
        { c: "ron", t: qsTr("Romanian") }, { c: "cat", t: qsTr("Catalan") }, { c: "jpn", t: qsTr("Japanese") },
        { c: "kor", t: qsTr("Korean") }, { c: "zho", t: qsTr("Chinese") }, { c: "rus", t: qsTr("Russian") },
        { c: "pol", t: qsTr("Polish") }, { c: "nld", t: qsTr("Dutch") }, { c: "tur", t: qsTr("Turkish") },
        { c: "ara", t: qsTr("Arabic") }, { c: "hin", t: qsTr("Hindi") }
    ]
    function first(list) { return String(list || "").split(",")[0].trim().toLowerCase() }
    function named(list) {
        const c = first(list)
        if (!c) return ""
        const l = languages.find(x => x.c === c)
        return l ? l.t : (Player.describeLanguages(list) || list)
    }
    // a language chosen goes first; the ones there before stay after it
    function prefer(list, code) {
        const rest = String(list || "").split(",").map(x => x.trim()).filter(x => x && x.toLowerCase() !== code)
        return [code].concat(rest).slice(0, 3).join(", ")
    }

    readonly property var rows: [
        { key: "audio", t: qsTr("Audio language"), v: named(Settings.audioLanguage) || qsTr("As the video comes"),
          d: qsTr("The first a video has is chosen.") },
        { key: "subs", t: qsTr("Subtitle language"), v: named(Settings.subtitleLanguage) || qsTr("None"),
          d: qsTr("The first a video has is turned on; subtitles found online come in it first.") },
        { key: "subLook", t: qsTr("Subtitle style"), v: subStyles.find(x => x.v === Settings.subtitleStyle) ? subStyles.find(x => x.v === Settings.subtitleStyle).t : "",
          d: qsTr("For subtitles without a look of their own; styled ones (ASS) keep theirs.") },
        { key: "subColor", t: qsTr("Subtitle color"), v: (subColors.find(x => x.c === Settings.subtitleColor.toUpperCase()) || { t: Settings.subtitleColor }).t,
          d: qsTr("Light colors on paper, and dark ones on the dark, are made readable.") },
        { key: "subFont", t: qsTr("Subtitle typeface"), v: (subFonts.find(x => x.v === Settings.subtitleFont) || subFonts[0]).t, d: "" },
        { key: "subBack", t: qsTr("Behind the subtitles"), v: (subBacks.find(x => x.v === Settings.subtitleBack) || subBacks[0]).t,
          d: Settings.subtitleStyle === "outline" ? qsTr("For the box and the bubble.") : "" },
        { key: "seriesTracks", t: qsTr("Remember the tracks of each series"), on: Settings.seriesTracks,
          d: qsTr("The audio and subtitles chosen for an episode stay for the next ones.") },
        { key: "superResolution", t: qsTr("Sharper video"), on: Settings.superResolution,
          d: Platform.mac ? qsTr("Apple MetalFX upscaling, on the Mac’s GPU.")
                          : qsTr("RTX or Intel Video Super Resolution, where the graphics card has it.") },
        { key: "style", t: qsTr("Style"), v: Settings.style === 1 ? qsTr("Sober") : qsTr("Cozy"),
          d: qsTr("Cozy, with its moods and touches, or sober and plain.") },
        { key: "nsfw", t: qsTr("Show NSFW"), on: Addons.showNsfw,
          d: qsTr("Add-ons and works marked as NSFW, until Aris closes.") },
        { key: "tvAsk", t: qsTr("Ask when a controller is connected"), on: Settings.tvAsk,
          d: qsTr("A controller plugged in or paired asks whether to switch to TV mode.") }
    ]
    readonly property var subStyles: [{ v: "outline", t: qsTr("Outline") }, { v: "box", t: qsTr("Box") }, { v: "bubble", t: qsTr("Bubble") }]
    readonly property var subColors: [{ c: "#FFFFFF", t: qsTr("White") }, { c: "#FFF1CF", t: qsTr("Cream") }, { c: "#FFE45C", t: qsTr("Yellow") },
                                      { c: "#A9E1FF", t: qsTr("Sky") }, { c: "#FFC4DD", t: qsTr("Pink") }, { c: "#BDF3D2", t: qsTr("Mint") },
                                      { c: "#1F1B24", t: qsTr("Ink") }]
    readonly property var subFonts: [{ v: "sans", t: qsTr("Sans") }, { v: "serif", t: qsTr("Serif") }, { v: "mono", t: qsTr("Typewriter") },
                                     { v: "comic", t: qsTr("Comic") }]
    readonly property var subBacks: [{ v: "dark", t: qsTr("Dark") }, { v: "black", t: qsTr("Black") }, { v: "paper", t: qsTr("Paper") }]
    property int index: 0
    function activate(i) {
        const r = rows[i]
        switch (r.key) {
        case "subLook":
            root.choose(r.t, r.d, subStyles.map(x => ({ label: x.t, checked: Settings.subtitleStyle === x.v, run: () => Settings.subtitleStyle = x.v })))
            break
        case "subColor":
            root.choose(r.t, r.d, subColors.map(x => ({ label: x.t, checked: Settings.subtitleColor.toUpperCase() === x.c, run: () => Settings.subtitleColor = x.c })))
            break
        case "subFont":
            root.choose(r.t, "", subFonts.map(x => ({ label: x.t, checked: Settings.subtitleFont === x.v, run: () => Settings.subtitleFont = x.v })))
            break
        case "subBack":
            root.choose(r.t, r.d, subBacks.map(x => ({ label: x.t, checked: Settings.subtitleBack === x.v, run: () => Settings.subtitleBack = x.v })))
            break
        case "audio":
            root.choose(r.t, r.d, [{ label: qsTr("As the video comes"), checked: !first(Settings.audioLanguage), run: () => Settings.audioLanguage = "" }]
                        .concat(languages.map(l => ({ label: l.t, checked: first(Settings.audioLanguage) === l.c,
                                                      run: () => Settings.audioLanguage = root.prefer(Settings.audioLanguage, l.c) }))))
            break
        case "subs":
            root.choose(r.t, r.d, [{ label: qsTr("None"), checked: !first(Settings.subtitleLanguage), run: () => Settings.subtitleLanguage = "" }]
                        .concat(languages.map(l => ({ label: l.t, checked: first(Settings.subtitleLanguage) === l.c,
                                                      run: () => Settings.subtitleLanguage = root.prefer(Settings.subtitleLanguage, l.c) }))))
            break
        case "seriesTracks": Settings.seriesTracks = !Settings.seriesTracks; break
        case "superResolution": Settings.superResolution = !Settings.superResolution; break
        case "style": Settings.style = Settings.style === 1 ? 0 : 1; break
        case "nsfw": Addons.showNsfw = !Addons.showNsfw; break
        case "tvAsk": Settings.tvAsk = !Settings.tvAsk; if (Settings.tvAsk) Settings.tvNeverAsk = []; break
        }
    }
    // B: back to the top first (false: there already)
    function toTop() {
        if (index === 0)
            return false
        index = 0
        return true
    }
    readonly property bool atTop: index === 0
    function handle(action) {
        if (action === "up") { index = Math.max(0, index - 1); return true }
        if (action === "down") { index = Math.min(rows.length - 1, index + 1); return true }
        if (action === "left") { root.toRail(); return true }
        if (action === "accept" || action === "right") { activate(index); return true }
        return false
    }

    Text {
        id: heading
        x: TvStyle.px(40)
        y: TvStyle.px(44)
        text: qsTr("Settings")
        color: TvStyle.ink
        font.family: Theme.displayFamily
        font.pixelSize: TvStyle.px(46)
        font.weight: Font.ExtraBold
    }
    // (more rows than the screen holds: the focused one kept in view)
    Item {
        id: rowsView
        y: heading.y + heading.height + TvStyle.px(16)
        width: root.width
        height: root.height - y - TvStyle.px(120)
        clip: true
    Column {
        id: settingsColumn
        readonly property real step: TvStyle.px(116)
        x: TvStyle.px(40)
        y: TvStyle.px(14) - Math.max(0, Math.min(root.index * step + step - rowsView.height + TvStyle.px(28),
                                                 implicitHeight - rowsView.height + TvStyle.px(28)))
        Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        width: Math.min(root.width - TvStyle.px(80), TvStyle.px(1100))
        spacing: TvStyle.px(12)
        Repeater {
            model: root.rows
            delegate: SoftRect {
                required property var modelData
                required property int index
                readonly property bool focused: root.index === index
                width: parent.width
                height: TvStyle.px(104)
                radius: TvStyle.px(TvStyle.radius)
                color: focused ? TvStyle.raised : "transparent"
                scale: focused ? 1.015 : 1
                Behavior on scale { NumberAnimation { duration: 140 } }
                SoftRect {
                    anchors.fill: parent
                    anchors.margins: -TvStyle.px(7)
                    radius: parent.radius + TvStyle.px(7)
                    color: "transparent"
                    border.width: TvStyle.px(4)
                    border.color: TvStyle.ink
                    visible: parent.focused
                }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    x: TvStyle.px(30)
                    width: parent.width - TvStyle.px(420)
                    spacing: TvStyle.px(4)
                    Text {
                        text: modelData.t
                        color: TvStyle.ink
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(28)
                        font.weight: Font.Bold
                    }
                    Text {
                        width: parent.width
                        text: modelData.d
                        color: TvStyle.soft
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(20)
                        elide: Text.ElideRight
                    }
                }
                // a value to choose, or a switch
                Row {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    anchors.rightMargin: TvStyle.px(30)
                    spacing: TvStyle.px(12)
                    visible: modelData.on === undefined
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.v || ""
                        color: TvStyle.ink
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(26)
                        font.weight: Font.DemiBold
                    }
                    IconLabel {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Icons.ic_fluent_chevron_right_24
                        color: TvStyle.soft
                        font.pixelSize: TvStyle.px(24)
                    }
                }
                Rectangle {
                    visible: modelData.on !== undefined
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    anchors.rightMargin: TvStyle.px(30)
                    width: TvStyle.px(76); height: TvStyle.px(42)
                    radius: height / 2
                    color: modelData.on ? TvStyle.primary : Theme.alpha(TvStyle.ink, 0.2)
                    Rectangle {
                        width: TvStyle.px(32); height: width
                        radius: width / 2
                        anchors.verticalCenter: parent.verticalCenter
                        x: modelData.on ? parent.width - width - TvStyle.px(5) : TvStyle.px(5)
                        Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        color: modelData.on ? TvStyle.primaryInk : TvStyle.ink
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: if (Gamepad.pointer) root.index = index
                    onClicked: { root.index = index; root.activate(index) }
                }
            }
        }
    }
    }
}
