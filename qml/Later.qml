// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: something of the window made when it is first needed, not when ARIS
// opens (now()), or a little at a time once all is quiet (warm)
import QtQuick

Loader {
    property bool warm: false
    active: false
    asynchronous: true
    onWarmChanged: if (warm) active = true
    function now() {
        asynchronous = false
        active = true
        return item
    }
}
