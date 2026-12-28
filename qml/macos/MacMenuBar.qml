// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// macOS: the menu bar of the system (loaded only there: Main.qml)
import QtQuick
import QtQuick.Window
import Qt.labs.platform as Native
import VISIV.Core

Native.MenuBar {
    id: bar
    property var win: null
    property var settingsWindow: null

    Native.Menu {
        title: qsTr("File")
        Native.MenuItem {
            text: qsTr("Open File…")
            shortcut: StandardKey.Open
            onTriggered: bar.win.openFiles()
        }
        // (moved by the system to the ARIS menu)
        Native.MenuItem {
            text: qsTr("Settings…")
            role: Native.MenuItem.PreferencesRole
            shortcut: "Ctrl+,"
            onTriggered: bar.settingsWindow.open()
        }
    }
    Native.Menu {
        title: qsTr("Playback")
        Native.MenuItem {
            text: Player.paused ? qsTr("Play") : qsTr("Pause")
            enabled: !Player.idle
            onTriggered: Player.togglePause()
        }
        Native.MenuItem {
            text: qsTr("Next")
            enabled: !Player.idle
            onTriggered: Player.next()
        }
        Native.MenuItem {
            text: qsTr("Previous")
            enabled: !Player.idle
            onTriggered: Player.previous()
        }
        Native.MenuSeparator {}
        Native.MenuItem {
            text: qsTr("Super Resolution (MetalFX)")
            visible: Platform.enhancementsSupported
            checkable: true
            checked: Settings.superResolution
            onTriggered: Settings.superResolution = !Settings.superResolution
        }
        Native.MenuItem {
            text: qsTr("Smooth motion")
            checkable: true
            checked: Settings.frameInterpolation
            onTriggered: Settings.frameInterpolation = !Settings.frameInterpolation
        }
    }
    Native.Menu {
        title: qsTr("View")
        Native.MenuItem {
            text: bar.win && bar.win.visibility === Window.FullScreen ? qsTr("Exit Full Screen") : qsTr("Enter Full Screen")
            shortcut: "Meta+Ctrl+F"
            onTriggered: bar.win.visibility === Window.FullScreen ? bar.win.showNormal() : bar.win.showFullScreen()
        }
        Native.MenuItem {
            text: qsTr("TV Mode")
            onTriggered: bar.win.enterTv()
        }
    }
    Native.Menu {
        title: qsTr("Window")
        Native.MenuItem {
            text: qsTr("Minimize")
            shortcut: "Ctrl+M"
            onTriggered: bar.win.showMinimized()
        }
        Native.MenuItem {
            text: qsTr("Zoom")
            onTriggered: bar.win.visibility === Window.Maximized ? bar.win.showNormal() : bar.win.showMaximized()
        }
    }
}
