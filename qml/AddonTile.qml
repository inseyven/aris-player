// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: an add-on's picture on its own color (or its initials)
import QtQuick
import VISIV.Core

SoftRect {
    id: root
    property var addon: null
    property string picture: addon ? (addon.logo || addon.icon || "") : ""
    property real size: Theme.dp(44)
    readonly property var tint: Theme.addonTint(addon)
    implicitWidth: size
    implicitHeight: size
    width: size
    height: size
    radius: size * 0.27
    color: image.status === Image.Ready && image.whole ? "transparent" : tint.fill
    readonly property string initials: {
        const name = String(addon && addon.name || "?")
        const words = name.replace(/[^A-Za-z0-9\u00C0-\u024F ]/g, " ").trim().split(/\s+/)
        return (words.length > 1 ? words[0].charAt(0) + words[1].charAt(0) : name.slice(0, 2)).toUpperCase()
    }
    Label {
        anchors.centerIn: parent
        visible: image.status !== Image.Ready
        text: root.initials
        font.family: Theme.cineFamily
        font.pixelSize: root.size * 0.5
        font.weight: Font.Bold
        color: root.tint.onFill
    }
    RoundedImage {
        id: image
        readonly property bool whole: true
        anchors.fill: parent
        radius: root.radius
        source: root.picture
        fillMode: Image.PreserveAspectFit
        visible: status === Image.Ready
    }
}
