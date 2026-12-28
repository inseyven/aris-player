// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// the window's edge as glass: lit from above, and it catches the light of the
// pointer when it comes near (no input: it only draws)
import QtQuick
import QtQuick.Window
import VISIV.Core

Squircle {
    id: rim
    property Window window: null
    anchors.fill: parent
    z: 1000
    visible: window !== null && window.visibility === Window.Windowed && !Settings.reduceTransparency
    fill: "transparent"
    // Windows 11 rounds windows with circular 8 px corners; elsewhere the scene does
    cornerRadius: Platform.windows ? 8 : Theme.windowRadius
    smoothness: 2
    liquid: true
    sheenStrength: Theme.dark ? 0.22 : 0.12
    pointerStrength: 0.5
    pointerReach: Theme.dp(70)
    bevelWidth: Theme.dp(1.6)
    innerGlow: 0
    glassLight: Qt.rgba(1, 1, 1, Theme.dark ? 0.5 : 0.4)
}
