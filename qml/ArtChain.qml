// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the pictures something may be shown with, the best first — one that
// does not come (its address is dead) gives way to the next: a series with a
// poster is never left blank for want of its wide picture
import QtQuick

QtObject {
    id: root
    property var pictures: []
    // (told from the image: its status)
    property int status: Image.Null
    readonly property var list: (pictures || []).map(p => String(p || "")).filter((p, i, all) => p.length > 0 && all.indexOf(p) === i)
    readonly property string key: list.join("\n")
    property int at: 0
    readonly property string source: list[Math.min(at, Math.max(0, list.length - 1))] || ""
    onKeyChanged: at = 0
    onStatusChanged: if (status === Image.Error) Qt.callLater(next)
    function next() { if (status === Image.Error && at < list.length - 1) at++ }
}
