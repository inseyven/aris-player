// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS's logo: an A with a rabbit's ears, play cut into it. In the cozy style
// it is printed in one ink, the mood's; in the sober style it keeps its own
// colors (its sunset), as the app's icon does. Drawn by the arismark image
// provider from the SVGs in the resources, at the size it is shown.
import QtQuick
import QtQuick.Window

Image {
    id: root
    property real size: Theme.dp(26)
    // (kept for callers: the logo needs no tile)
    property bool tile: false
    width: size
    height: size
    Accessible.ignored: true
    smooth: true

    readonly property color stamp: Theme.mood.stamp
    // the mood's ink: its light pastel by night; by day a middle tone of its
    // stamp, strong enough on a pale ground
    readonly property color ink: Theme.dark ? (Theme.mood.pattern || Qt.lighter(stamp, 1.5))
                                            : Qt.hsla(stamp.hslHue, Math.max(0.35, Math.min(0.55, stamp.hslSaturation * 0.6)), 0.55, 1)
    // (its ears are cream: on a pale ground they take the ink of the text)
    readonly property color ears: Theme.dark ? "#FFEBC9" : Theme.mood.ink

    function hex(c) { return c.toString().replace("#", "") }
    source: Theme.sober ? "image://arismark/logo-" + hex(ears) : "image://arismark/mono-" + hex(ink)
    sourceSize: Qt.size(Math.ceil(size * Screen.devicePixelRatio), Math.ceil(size * Screen.devicePixelRatio))
}
