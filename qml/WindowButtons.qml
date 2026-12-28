// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// window controls: round buttons in traffic light colors (amber minimize,
// green maximize, red close), colored on hover or always (Settings)
import QtQuick
import QtQuick.Templates as T
import QtQuick.Window
import VISIV.Core

Row {
    id: root

    property Window window: null
    property color color: Theme.secondary
    property color hoverColor: Theme.hover   // (kept for callers)

    readonly property bool lights: Settings.windowButtons === 1
    spacing: lights ? Theme.dp(8) : Theme.dp(4)

    HoverHandler { id: groupHover }

    component WinButton: T.AbstractButton {
        id: b
        property string glyph
        property color tint
        property string description
        readonly property bool showGlyph: !root.lights || groupHover.hovered || b.visualFocus

        implicitWidth: root.lights ? Theme.dp(14) : Theme.dp(28)
        implicitHeight: root.lights ? Theme.dp(14) : Theme.dp(28)
        anchors.verticalCenter: parent ? parent.verticalCenter : undefined
        hoverEnabled: true
        focusPolicy: Qt.NoFocus
        Accessible.name: description

        background: SoftRect {
            radius: root.lights ? width / 2 : Theme.disc(width)
            color: root.lights ? (b.pressed ? Qt.darker(b.tint, 1.25) : b.tint)
                               : (b.pressed ? Qt.darker(b.tint, 1.2) : (b.hovered ? b.tint : "transparent"))
            border.width: root.lights ? 1 : 0
            border.color: Qt.rgba(0, 0, 0, 0.12)
            Behavior on color { ColorAnimation { duration: Theme.durationShort } }
        }
        contentItem: IconLabel {
            text: b.glyph
            visible: b.showGlyph
            font.pixelSize: root.lights ? Theme.dp(9) : Theme.dp(13)
            color: root.lights ? Qt.rgba(0, 0, 0, 0.6) : (b.hovered ? "white" : root.color)
        }

        Tip { text: b.description; visible: b.hovered && !root.lights; y: b.height + Theme.dp(6) }
    }

    WinButton {
        glyph: Icons.window_minimize
        tint: "#F5A524"
        description: qsTr("Minimize")
        onClicked: root.window.showMinimized()
    }

    WinButton {
        readonly property bool maximized: root.window && (root.window.visibility === Window.Maximized
                                                          || root.window.visibility === Window.FullScreen)
        glyph: maximized ? Icons.window_restore : Icons.window_maximize
        tint: "#30B95A"
        description: maximized ? qsTr("Restore") : qsTr("Maximize")
        onClicked: {
            if (root.window.visibility === Window.FullScreen)
                root.window.showNormal()
            else
                Platform.setMaximized(root.window, root.window.visibility !== Window.Maximized)
        }
    }

    WinButton {
        glyph: Icons.window_close
        tint: "#E5484D"
        description: qsTr("Close")
        onClicked: root.window.close()
    }
}
