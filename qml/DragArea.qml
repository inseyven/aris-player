// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// empty areas of the custom title bar: move the window, double click maximizes
import QtQuick
import QtQuick.Window
import VISIV.Core

Item {
    id: root
    property Window window: null

    // (TV mode: the window stays where it is, full screen)
    TapHandler {
        enabled: !Gamepad.tvMode
        gesturePolicy: TapHandler.DragThreshold
        onDoubleTapped: Platform.titleBarDoubleClicked(root.window)
    }

    DragHandler {
        enabled: !Gamepad.tvMode
        target: null
        grabPermissions: PointerHandler.CanTakeOverFromAnything
        onActiveChanged: if (active) root.window.startSystemMove()
    }
}
