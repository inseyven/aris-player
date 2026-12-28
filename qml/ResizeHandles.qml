// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// resize borders of the frameless window
import QtQuick
import QtQuick.Window
import VISIV.Core

Item {
    id: root
    property Window window: null
    property int size: 6
    anchors.fill: parent
    // (macOS: the system's window resizes itself)
    visible: !Platform.mac && window && window.visibility === Window.Windowed

    component Edge: MouseArea {
        property int edges
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        onPressed: root.window.startSystemResize(edges)
    }

    Edge { edges: Qt.LeftEdge; cursorShape: Qt.SizeHorCursor; x: 0; y: root.size; width: root.size; height: parent.height - 2 * root.size }
    Edge { edges: Qt.RightEdge; cursorShape: Qt.SizeHorCursor; x: parent.width - root.size; y: root.size; width: root.size; height: parent.height - 2 * root.size }
    Edge { edges: Qt.TopEdge; cursorShape: Qt.SizeVerCursor; x: root.size; y: 0; width: parent.width - 2 * root.size; height: root.size }
    Edge { edges: Qt.BottomEdge; cursorShape: Qt.SizeVerCursor; x: root.size; y: parent.height - root.size; width: parent.width - 2 * root.size; height: root.size }
    Edge { edges: Qt.LeftEdge | Qt.TopEdge; cursorShape: Qt.SizeFDiagCursor; x: 0; y: 0; width: root.size * 2; height: root.size * 2 }
    Edge { edges: Qt.RightEdge | Qt.BottomEdge; cursorShape: Qt.SizeFDiagCursor; x: parent.width - root.size * 2; y: parent.height - root.size * 2; width: root.size * 2; height: root.size * 2 }
    Edge { edges: Qt.RightEdge | Qt.TopEdge; cursorShape: Qt.SizeBDiagCursor; x: parent.width - root.size * 2; y: 0; width: root.size * 2; height: root.size * 2 }
    Edge { edges: Qt.LeftEdge | Qt.BottomEdge; cursorShape: Qt.SizeBDiagCursor; x: 0; y: parent.height - root.size * 2; width: root.size * 2; height: root.size * 2 }
}
