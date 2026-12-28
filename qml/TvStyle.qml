// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode: sizes for a screen seen from the sofa (1 unit = 1 px of a
// 1080-line screen) and the night's colors of the mood, or Graphite when sober
pragma Singleton
import QtQuick
import VISIV.Core

QtObject {
    id: tv
    // set by the TV shell from the window's height
    property real u: 1
    function px(v) { return Math.round(v * u) }

    readonly property var m: Theme.mood
    readonly property bool sober: Theme.sober
    readonly property color ground: Theme.ground
    readonly property color sheet: m.sheet || Theme.ground
    readonly property color card: sober ? m.paper : Theme.section("home").card
    readonly property color note: m.note || m.paper
    readonly property color raised: Theme.mix(note, ink, 0.1)
    readonly property color ink: Theme.ink
    readonly property color soft: Theme.inkSoft
    readonly property color quiet: Theme.alpha(Theme.inkSoft, 0.7)
    // the button that acts: the Home note's pastel (sober: the ink)
    readonly property color primary: sober ? ink : Theme.section("home").fill
    readonly property color primaryInk: sober ? ground : Theme.section("home").onFill
    // a photograph's white edge, by night 
    readonly property color photo: sober ? "#2E3035" : "#3A3452"
    readonly property color scrim: Qt.rgba(0.05, 0.04, 0.09, 0.7)
    readonly property real radius: sober ? 16 : 22
    readonly property string font: Theme.fontFamily
    // the pastels the placeholders and the rail take, in turn
    readonly property var notes: ["home", "music", "video", "explore", "lists", "settings"]
    function noteOf(i) { return Theme.section(notes[((i % notes.length) + notes.length) % notes.length]) }

    // what a button is called on the controller in hand (or the key, without one)
    function glyph(action) {
        const f = Gamepad.connected ? Gamepad.family : "keys"
        const names = {
            accept:   { xbox: "A", playstation: "✕", nintendo: "A", generic: "A", keys: qsTr("Enter") },
            back:     { xbox: "B", playstation: "○", nintendo: "B", generic: "B", keys: qsTr("Esc") },
            play:     { xbox: "X", playstation: "□", nintendo: "Y", generic: "X", keys: qsTr("Space") },
            options:  { xbox: "Y", playstation: "△", nintendo: "X", generic: "Y", keys: "O" },
            prev:     { xbox: "LB", playstation: "L1", nintendo: "L", generic: "LB", keys: qsTr("Home") },
            next:     { xbox: "RB", playstation: "R1", nintendo: "R", generic: "RB", keys: qsTr("End") },
            pageUp:   { xbox: "LT", playstation: "L2", nintendo: "ZL", generic: "LT", keys: qsTr("Page Up") },
            pageDown: { xbox: "RT", playstation: "R2", nintendo: "ZR", generic: "RT", keys: qsTr("Page Down") },
            menu:     { xbox: "≡", playstation: "Options", nintendo: "+", generic: "≡", keys: "F1" },
            sections: { xbox: "⧉", playstation: "Create", nintendo: "−", generic: "⧉", keys: "Tab" },
            left:     { xbox: "←", playstation: "←", nintendo: "←", generic: "←", keys: "←" },
            right:    { xbox: "→", playstation: "→", nintendo: "→", generic: "→", keys: "→" },
            up:       { xbox: "↑", playstation: "↑", nintendo: "↑", generic: "↑", keys: "↑" },
            down:     { xbox: "↓", playstation: "↓", nintendo: "↓", generic: "↓", keys: "↓" },
            search:   { xbox: "L3", playstation: "L3", nintendo: "L3", generic: "L3", keys: "/" },
            extra:    { xbox: "R3", playstation: "R3", nintendo: "R3", generic: "R3", keys: "S" }
        }
        const n = names[action]
        return n ? (n[f] || n.generic) : ""
    }
}
