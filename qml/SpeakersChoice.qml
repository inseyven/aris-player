// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// In the player's menus: how many speakers the sound is mixed for — a film's
// 5.1 down to stereo, say (the setting of Settings › Audio, "Speakers")
import QtQuick
import VISIV.Core

GlassMenu.Choices {
    id: root
    signal osd(string text)
    plain: true
    text: qsTr("Speakers")
    readonly property var names: ({ "auto-safe": qsTr("Auto"), "stereo": qsTr("Stereo"), "5.1": "5.1", "7.1": "7.1" })
    model: [ { text: qsTr("Auto"), value: "auto-safe" }, { text: qsTr("Stereo"), value: "stereo" },
             { text: "5.1", value: "5.1" }, { text: "7.1", value: "7.1" } ]
    value: Settings.audioChannels || "auto-safe"
    onPicked: (v) => {
        Settings.audioChannels = v
        root.osd(Player.audioBitstream ? qsTr("Speakers: %1 (not while Dolby and DTS go to the receiver)").arg(root.names[v])
                                       : qsTr("Speakers: %1").arg(root.names[v]))
    }
}
