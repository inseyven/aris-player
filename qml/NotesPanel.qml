// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Notes for you — beside the rail's note, a taped note holding what
// there is to see: a new episode (Play, Seen it), what came into your
// folders, one coming tomorrow, what is new this week in an add-on, a new
// version. Each a little note of its section's color, its picture in a round
// window; put away one by one or all of them.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

T.Popup {
    id: root

    signal navigateTo(string page)
    signal settingsRequested()

    property Item anchorItem: null
    // (hangs: from the band's bell, down from it; else beside the rail's note, its foot by it)
    property bool hangs: false
    function openFrom(item, down) {
        anchorItem = item
        hangs = down === true
        open()
    }
    onOpenedChanged: Theme.openDialogs = Math.max(0, Theme.openDialogs + (opened ? 1 : -1))

    parent: T.Overlay.overlay
    width: Math.min(Theme.dp(452), (parent ? parent.width : 480) - Theme.dp(24))
    readonly property point anchorAt: anchorItem && parent ? anchorItem.mapToItem(parent, anchorItem.width, anchorItem.height) : Qt.point(0, 0)
    x: hangs ? Math.max(Theme.dp(12), Math.min((parent ? parent.width : 800) - width - Theme.dp(12), anchorAt.x - width))
             : Math.min((parent ? parent.width : 800) - width - Theme.dp(12), anchorAt.x + Theme.dp(14))
    height: Math.min(implicitHeight, (parent ? parent.height : 800) - Theme.dp(32))
    // its foot by the rail's note (as high as it needs, never off the window)
    y: hangs ? Math.max(Theme.dp(16), Math.min(anchorAt.y + Theme.dp(10), (parent ? parent.height : 800) - Theme.dp(16) - height))
             : Math.max(Theme.dp(16), Math.min(anchorAt.y + Theme.dp(10), (parent ? parent.height : 800) - Theme.dp(16)) - height)
    implicitHeight: list.contentHeight + topPadding + bottomPadding
    // (it shrinks once the notes put away have left, and grows softly)
    Behavior on height { enabled: root.opened; NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
    Behavior on y { enabled: root.opened; NumberAnimation { duration: 360; easing.type: Easing.OutCubic } }
    // (the list reaches the edges: the notes' tilt and shadows have room)
    padding: Theme.dp(10)
    topPadding: Theme.dp(26)
    bottomPadding: Theme.dp(16)
    modal: true
    focus: true
    closePolicy: T.Popup.CloseOnEscape | T.Popup.CloseOnPressOutside
    // looked at: none of them is new any more
    onClosed: Notices.markAllSeen()
    transformOrigin: T.Popup.BottomLeft

    enter: Transition {
        NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 160; easing.type: Easing.OutQuad }
        NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 300; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
    }
    exit: Transition {
        NumberAnimation { property: "opacity"; from: 1; to: 0; duration: 120; easing.type: Easing.InQuad }
        NumberAnimation { property: "scale"; from: 1; to: 0.97; duration: 120; easing.type: Easing.InQuad }
    }
    T.Overlay.modal: SoftRect {
        radius: Theme.mainCorner
        color: Qt.rgba(0.12, 0.09, 0.08, Theme.dark ? 0.32 : 0.18)
    }

    background: Item {
        PaperNote {
            anchors.fill: parent
            cornerRadius: Theme.dp(26)
            printColor: Theme.sections.music.deep
        }
        Rectangle {
            x: parent.width / 2 - width / 2 - Theme.dp(10)
            y: -Theme.dp(10)
            width: Theme.dp(80)
            height: Theme.dp(22)
            radius: Theme.dp(3)
            rotation: -2
            antialiasing: true
            color: Theme.alpha(Theme.sections.music.fill, 0.9)
        }
    }

    // ---- the notes as a model kept up to date in place: one put away
    // slides off and the rest close up, one that comes settles in ----
    ListModel { id: rows; dynamicRoles: true }
    function sync() {
        const want = Notices.items
        for (let i = 0; i < want.length; ++i) {
            const d = want[i]
            let j = -1
            for (let k = i; k < rows.count; ++k)
                if (rows.get(k).n.id === d.id) { j = k; break }
            if (j < 0)
                rows.insert(i, { n: d })
            else {
                if (j !== i)
                    rows.move(j, i, 1)
                const old = rows.get(i).n
                if (old.unseen !== d.unseen || old.title !== d.title || old.detail !== d.detail || old.time !== d.time || old.picture !== d.picture)
                    rows.setProperty(i, "n", d)
            }
        }
        while (rows.count > want.length)
            rows.remove(rows.count - 1)
    }
    Connections {
        target: Notices
        function onChanged() { if (root.opened || root.visible) root.sync() }
    }
    Component.onCompleted: sync()
    onAboutToShow: sync()

    // ---- what each says ----
    function sectionOf(n) {
        switch (n.kind) {
        case "episode": return Theme.sections.video
        case "library": return Theme.sections.explore
        case "soon": return Theme.sections.music
        case "addon": {
            const list = Addons.installed.filter(a => a.enabled && a.hasCatalogs)
            const i = list.findIndex(a => a.url === n.addonUrl)
            return i >= 0 ? Theme.addonTint(list[i], i) : Theme.sections.settings
        }
        }
        return Theme.sections.settings
    }
    function eyebrowOf(n) {
        const h = new Date().getHours()
        const now = h >= 17 || h < 5 ? qsTr("Tonight") : qsTr("Today")
        switch (n.kind) {
        case "episode": return n.today ? qsTr("%1 · New episode").arg(now) : qsTr("New episode")
        case "soon": return qsTr("Tomorrow")
        case "library": {
            const d = new Date(n.time)
            const t = new Date()
            return d.toDateString() === t.toDateString() ? qsTr("Today · In your folders") : qsTr("In your folders")
        }
        case "addon": return qsTr("%1 · This week").arg(n.addon || qsTr("Add-ons"))
        case "version": return qsTr("New version")
        }
        return ""
    }
    function pictureOf(n) {
        if (n.kind !== "library")
            return n.picture || ""
        Details.revision
        const d = Details.of(n.show ? "series" : "movie", n.name || "", n.year || 0)
        return d && d.background ? d.background : (d && d.poster ? d.poster : Theme.thumbnail(n.url || ""))
    }
    function activate(n) {
        Notices.markSeen(n.id)
        if (n.page)
            root.navigateTo(n.page)
        root.close()
    }

    contentItem: ListView {
        id: list
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height
        spacing: Theme.dp(12)
        model: rows
        remove: Transition {
            SequentialAnimation {
                PauseAnimation { duration: Math.max(0, Math.min(260, ViewTransition.index * 34)) }
                ParallelAnimation {
                    NumberAnimation { property: "x"; to: list.width * 0.5; duration: 260; easing.type: Easing.InCubic }
                    NumberAnimation { property: "rotation"; to: 6; duration: 260; easing.type: Easing.InCubic }
                    NumberAnimation { property: "opacity"; to: 0; duration: 220; easing.type: Easing.InQuad }
                }
            }
        }
        removeDisplaced: Transition {
            SequentialAnimation {
                PauseAnimation { duration: 140 }
                NumberAnimation { properties: "y"; duration: 340; easing.type: Easing.OutCubic }
            }
        }
        add: Transition {
            ParallelAnimation {
                NumberAnimation { property: "opacity"; from: 0; to: 1; duration: 260; easing.type: Easing.OutQuad }
                NumberAnimation { property: "scale"; from: 0.94; to: 1; duration: 380; easing.type: Easing.OutBack; easing.overshoot: 1.2 }
            }
        }
        addDisplaced: Transition { NumberAnimation { properties: "y"; duration: 340; easing.type: Easing.OutCubic } }
        move: Transition { NumberAnimation { properties: "y"; duration: 340; easing.type: Easing.OutCubic } }
        moveDisplaced: Transition { NumberAnimation { properties: "y"; duration: 340; easing.type: Easing.OutCubic } }
        displaced: Transition { NumberAnimation { properties: "y"; duration: 340; easing.type: Easing.OutCubic } }
        header: Item {
            width: list.width
            height: Theme.dp(52)
            RowLayout {
                x: Theme.dp(12)
                width: parent.width - Theme.dp(24)
                height: Theme.dp(34)
                spacing: Theme.dp(10)
                Label {
                    text: qsTr("Notes for you")
                    font.family: Theme.displayFamily
                    font.pixelSize: Theme.dp(26)
                    font.weight: Font.Bold
                    font.letterSpacing: -0.02 * Theme.dp(26)
                    color: Theme.ink
                    Accessible.role: Accessible.Heading
                }
                Rectangle {
                    visible: Notices.unseen > 0
                    implicitWidth: newLabel.implicitWidth + Theme.dp(18)
                    implicitHeight: Theme.dp(24)
                    radius: height / 2
                    rotation: -4
                    antialiasing: true
                    color: Theme.sections.video.candy
                    Label {
                        id: newLabel
                        anchors.centerIn: parent
                        text: qsTr("%1 new").arg(Notices.unseen).toUpperCase()
                        font.pixelSize: Theme.dp(12)
                        font.weight: Font.ExtraBold
                        color: Theme.sections.video.onFill
                    }
                }
                Item { Layout.fillWidth: true }
                LinkButton {
                    visible: Notices.items.length > 0
                    text: qsTr("Put them away")
                    onClicked: Notices.dismissAll()
                }
            }
        }
        footer: ColumnLayout {
            x: Theme.dp(12)
            width: list.width - Theme.dp(24)
            spacing: 0
            // nothing to see
            ColumnLayout {
                visible: Notices.items.length === 0
                Layout.fillWidth: true
                Layout.topMargin: Theme.dp(6)
                Layout.bottomMargin: Theme.dp(10)
                spacing: Theme.dp(6)
                Label {
                    text: qsTr("Nothing new")
                    font.pixelSize: Theme.dp(16)
                    font.weight: Font.Bold
                    color: Theme.ink
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    font.pixelSize: Theme.dp(13.5)
                    color: Theme.inkSoft
                    text: qsTr("New episodes of your series, what comes into your folders and what is new in your add-ons are left here as notes.")
                }
            }
            LinkButton {
                Layout.topMargin: Theme.dp(16)
                soft: true
                text: qsTr("Notification settings…")
                onClicked: { root.close(); root.settingsRequested() }
            }
        }
        delegate: NoteCard {}
    }

    // one note
    component NoteCard: Item {
        id: card
        required property var model
        required property int index
        readonly property var n: model.n
        readonly property var sec: root.sectionOf(n)
        readonly property string picture: root.pictureOf(n)
        readonly property bool big: n.kind === "episode" || n.kind === "library"
        readonly property bool hasPicture: n.kind !== "version"
        width: list.width
        implicitHeight: noteColumn.implicitHeight + Theme.dp(28)

        Item {
            id: note
            x: Theme.dp(12)
            width: card.width - Theme.dp(24)
            height: card.height
            rotation: Theme.tilt([-0.6, 0.5, -0.4, 0.6, -0.3][((card.index % 5) + 5) % 5])
            HoverHandler { id: cardHover }
            TapHandler { onTapped: root.activate(card.n) }

            Shade {
                target: paper
                cornerRadius: paper.radius
                color: card.sec.deep
                strength: Theme.dark ? 0.22 : 0.12
                spread: Theme.dp(12)
                offsetY: Theme.dp(6)
            }
            SoftRect {
                id: paper
                anchors.fill: parent
                radius: Theme.dp(18)
                antialiasing: true
                color: Theme.mix(card.sec.card, card.sec.fill, (Theme.dark ? 0.1 : 0) + (cardHover.hovered ? (Theme.dark ? 0.08 : 0.25) : 0))
                Behavior on color { ColorAnimation { duration: 140 } }
            }
            // its picture, in a round window with its rings
            Item {
                visible: card.hasPicture
                readonly property real size: card.big ? Theme.dp(80) : Theme.dp(64)
                x: note.width - width - Theme.dp(14)
                y: (note.height - height) / 2
                width: size + Theme.dp(14)
                height: width
                Rectangle {
                    anchors.fill: parent
                    radius: width / 2
                    color: "transparent"
                    border.width: 1
                    border.color: Theme.alpha(card.sec.deep, 0.28)
                }
                Rectangle {
                    anchors.centerIn: parent
                    width: parent.size + Theme.dp(2)
                    height: width
                    radius: width / 2
                    color: Theme.alpha(card.sec.fill, 0.5)
                    border.width: 1
                    border.color: Theme.alpha(card.sec.deep, 0.4)
                    IconLabel {
                        anchors.centerIn: parent
                        visible: !windowImage.visible
                        text: card.n.kind === "addon" ? Icons.topbar_discover : card.n.kind === "library" ? Icons.folder : Icons.topbar_video
                        font.pixelSize: parent.width * 0.32
                        color: card.sec.deep
                    }
                }
                RoundedImage {
                    id: windowImage
                    anchors.centerIn: parent
                    width: parent.size
                    height: width
                    radius: width / 2
                    inset: note.rotation !== 0 ? 1 : 0
                    source: card.picture
                    fillMode: Image.PreserveAspectCrop
                    visible: card.picture !== "" && status === Image.Ready
                }
            }
            ColumnLayout {
                id: noteColumn
                x: Theme.dp(16)
                y: Theme.dp(14)
                width: note.width - x - (card.hasPicture ? (card.big ? Theme.dp(120) : Theme.dp(104)) : Theme.dp(16))
                spacing: 0
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(6)
                    Rectangle {
                        visible: card.n.unseen
                        implicitWidth: Theme.dp(7)
                        implicitHeight: Theme.dp(7)
                        radius: width / 2
                        color: Theme.sections.video.candy
                    }
                    Rectangle {
                        visible: card.n.kind === "addon"
                        implicitWidth: Theme.dp(8)
                        implicitHeight: Theme.dp(8)
                        radius: Theme.dp(3)
                        color: card.sec.fill
                    }
                    Label {
                        Layout.fillWidth: true
                        text: root.eyebrowOf(card.n).toUpperCase()
                        font.pixelSize: Theme.dp(11.5)
                        font.weight: Font.ExtraBold
                        font.letterSpacing: 0.05 * Theme.dp(11.5)
                        color: card.sec.deep
                        elide: Text.ElideRight
                    }
                }
                Label {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(4)
                    text: card.n.title
                    font.pixelSize: Theme.dp(15)
                    font.weight: Font.Bold
                    color: Theme.ink
                    elide: Text.ElideRight
                }
                Label {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(2)
                    visible: text.length > 0
                    text: card.n.detail || ""
                    font.pixelSize: Theme.dp(13)
                    color: Theme.mix(Theme.inkSoft, card.sec.deep, 0.35)
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                }
                Flow {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(10)
                    visible: card.n.kind !== "soon"
                    spacing: Theme.dp(6)
                    NoteButton {
                        visible: card.n.kind === "episode"
                        filled: true
                        glyph: Icons.play_filled
                        text: qsTr("Play")
                        onClicked: { Notices.markSeen(card.n.id); Addons.playBest(card.n.item); root.close() }
                    }
                    NoteButton {
                        visible: card.n.kind === "episode"
                        tint: card.sec
                        text: qsTr("Seen it")
                        onClicked: { Addons.setWatched(card.n.item, true); Notices.dismiss(card.n.id) }
                    }
                    NoteButton {
                        visible: card.n.kind === "library"
                        tint: card.sec
                        text: qsTr("Show them")
                        onClicked: root.activate(card.n)
                    }
                    NoteButton {
                        visible: card.n.kind === "addon"
                        tint: card.sec
                        text: qsTr("Open Discover")
                        onClicked: root.activate(card.n)
                    }
                    NoteButton {
                        visible: card.n.kind === "version"
                        tint: card.sec
                        text: qsTr("Install")
                        onClicked: { Notices.markSeen(card.n.id); Updater.install(); root.close() }
                    }
                }
            }
            // put away
            ToolButton {
                visible: cardHover.hovered
                x: note.width - width + Theme.dp(6)
                y: -Theme.dp(6)
                size: Theme.dp(24)
                radius: size / 2
                iconText: Icons.close
                iconSize: Theme.dp(9)
                iconColor: Theme.ink
                baseColor: Theme.notePaper
                hoverColor: Theme.mix(Theme.notePaper, card.sec.fill, 0.4)
                description: qsTr("Put it away")
                onClicked: Notices.dismiss(card.n.id)
            }
        }
    }

    component NoteButton: T.AbstractButton {
        id: nb
        property bool filled: false
        property string glyph: ""
        property var tint: null
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        implicitHeight: Theme.dp(30)
        implicitWidth: nbRow.implicitWidth + Theme.dp(26)
        Accessible.name: text
        scale: pressed ? 0.96 : 1
        Behavior on scale { NumberAnimation { duration: 120 } }
        background: SoftRect {
            radius: Theme.pill(height)
            color: nb.filled ? (nb.hovered ? Qt.tint(Theme.ink, Theme.alpha(Theme.paper, 0.12)) : Theme.ink)
                             : (nb.hovered ? Theme.alpha(Theme.ink, 0.08) : "transparent")
            border.width: nb.visualFocus ? Theme.dp(2) : (nb.filled ? 0 : Math.max(1, Theme.dp(1.5)))
            border.color: nb.visualFocus ? Theme.ink : Theme.alpha(nb.tint ? nb.tint.deep : Theme.ink, 0.4)
        }
        contentItem: Item {
            Row {
                id: nbRow
                anchors.centerIn: parent
                spacing: Theme.dp(6)
                IconLabel {
                    visible: nb.glyph.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: nb.glyph
                    font.pixelSize: Theme.dp(9)
                    color: nb.filled ? Theme.paper : Theme.ink
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: nb.text
                    font.pixelSize: Theme.dp(13)
                    font.weight: nb.filled ? Font.Bold : Font.DemiBold
                    color: nb.filled ? Theme.paper : Theme.ink
                }
            }
        }
    }

    component LinkButton: T.AbstractButton {
        id: lb
        property bool soft: false
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        implicitWidth: lbLabel.implicitWidth
        implicitHeight: Theme.dp(24)
        Accessible.role: Accessible.Link
        Accessible.name: text
        background: Item {}
        contentItem: Label {
            id: lbLabel
            text: lb.text
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: Theme.dp(13.5)
            font.weight: lb.soft ? Font.DemiBold : Font.Bold
            font.underline: !lb.soft || lb.hovered || lb.visualFocus
            color: lb.soft ? Theme.inkSoft : Theme.ink
        }
    }
}
