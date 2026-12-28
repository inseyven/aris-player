// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a media item's menu, made the first time it is asked for (each page
// has one, and most are never opened)
import QtQuick

QtObject {
    id: root
    property MediaMenuSheet sheet: null
    readonly property bool opened: sheet !== null && sheet.opened
    signal openFolderRequested(string path)

    property Component made: Component {
        MediaMenuSheet { onOpenFolderRequested: (path) => root.openFolderRequested(path) }
    }
    // `options`: as MediaMenuSheet's
    function show(item, x, y, options) {
        if (!sheet)
            sheet = made.createObject(item.Window.contentItem)
        sheet.show(item, x, y, options)
    }
    Component.onDestruction: if (sheet) sheet.destroy()
}
