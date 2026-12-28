// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the sheet of stickers — take one and leave it on the page. Out while
// Theme.sticking is on; the pages can be changed and scrolled meanwhile.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root
    // the layer of the page shown
    property StickerLayer page: null
    readonly property var names: {
        const every = ["cat", "mug", "popcorn", "star", "moon", "flower", "butterfly", "carrot", "candy", "gift"]
        const own = { halloween: ["pumpkin", "ghost", "bat", "spider", "corn", "hat"], christmas: ["tree", "snowman", "bauble", "bell", "candycane", "stocking", "gingerbread"],
                      easter: ["bunny", "chick", "egg", "tulip", "basket"] }
        // (the holiday's first, in its time)
        const order = Theme.festiveOn ? [Theme.festive].concat(Theme.festiveOrder.filter(k => k !== Theme.festive)) : Theme.festiveOrder
        return (Theme.festiveOn ? own[order[0]].concat(every) : every.concat(own[order[0]])).concat(own[order[1]], own[order[2]])
    }
    readonly property bool out: Theme.sticking && !Theme.sober
    visible: opacity > 0
    opacity: out ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 180 } }
    Keys.onEscapePressed: Theme.sticking = false
    onOutChanged: if (out) forceActiveFocus()
    width: Theme.dp(306)
    height: Math.min(parent ? parent.height - Theme.dp(48) : 600, body.implicitHeight + Theme.dp(40))

    Shade { target: paper; cornerRadius: Theme.dp(26); strength: 0.3; spread: Theme.dp(26); offsetY: Theme.dp(12) }
    SoftRect { id: paper; anchors.fill: parent; radius: Theme.dp(26); color: Theme.notePaper }
    // (its clicks are its own)
    MouseArea { anchors.fill: parent; hoverEnabled: true; onWheel: (e) => e.accepted = true }

    ColumnLayout {
        id: body
        x: Theme.dp(20)
        y: Theme.dp(18)
        width: parent.width - 2 * x
        height: Math.min(implicitHeight, parent.height - Theme.dp(38))
        spacing: Theme.dp(4)
        Label { Layout.fillWidth: true; text: qsTr("Your sheet of stickers"); font.family: Theme.displayFamily; font.weight: Font.ExtraBold; font.pixelSize: Theme.dp(20); color: Theme.ink; elide: Text.ElideRight }
        Label { Layout.fillWidth: true; text: qsTr("Drag one to the page. Click one already there to turn it, make it larger or take it off."); wrapMode: Text.Wrap; font.pixelSize: Theme.dp(13); color: Theme.inkSoft }
        Flickable {
            id: flick
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: Theme.dp(8)
            Layout.preferredHeight: grid.height
            Layout.minimumHeight: Theme.dp(140)
            contentHeight: grid.height
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Grid {
                id: grid
                columns: 4
                spacing: Theme.dp(6)
                Repeater {
                    model: root.names
                    delegate: SoftRect {
                        id: cell
                        required property string modelData
                        width: (flick.width - 3 * grid.spacing) / 4
                        height: width
                        radius: Theme.dp(16)
                        color: Theme.alpha(Theme.ink, cellHover.hovered ? 0.11 : 0.055)
                        Image {
                            anchors.fill: parent
                            anchors.margins: Theme.dp(6)
                            source: "qrc:/stickers/" + cell.modelData + ".png"
                            sourceSize: Qt.size(128, 128)
                            smooth: true
                            mipmap: true
                            opacity: take.active ? 0.25 : 1
                        }
                        HoverHandler { id: cellHover; cursorShape: Qt.OpenHandCursor }
                        // (clicked: in the middle of what is seen)
                        TapHandler { onTapped: root.leave(cell.modelData, null) }
                        DragHandler {
                            id: take
                            target: null
                            dragThreshold: 3
                            onActiveChanged: {
                                if (active) {
                                    ghost.name = cell.modelData
                                } else if (ghost.name) {
                                    const n = ghost.name, at = Qt.point(ghost.x + ghost.width / 2, ghost.y + ghost.height / 2)
                                    ghost.name = ""
                                    if (!root.contains(root.mapFromItem(ghost.parent, at.x, at.y)))
                                        root.leave(n, ghost.parent.mapToItem(null, at.x, at.y))
                                }
                            }
                            onCentroidChanged: if (active) {
                                const p = ghost.parent.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y)
                                ghost.x = p.x - ghost.width / 2
                                ghost.y = p.y - ghost.height / 2
                            }
                        }
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(10)
            spacing: Theme.dp(8)
            PillButton {
                visible: !!root.page && root.page.here.length > 0
                text: qsTr("Clear this page")
                onClicked: root.page.save(root.page.all.filter(s => s.p !== root.page.page))
            }
            Item { Layout.fillWidth: true }
            PillButton { accent: true; text: qsTr("Done"); onClicked: Theme.sticking = false }
        }
    }
    // left where the pointer let it go (scene), or in the middle of the page seen
    function leave(name, scene) {
        if (!page)
            return
        const p = scene ? page.mapFromItem(null, scene.x, scene.y)
                        : page.mapFromItem(root.parent, root.parent.width * 0.4, root.parent.height * 0.42)
        if (p.x > 0 && p.x < page.width && p.y > 0)
            page.put(name, p.x, p.y)
    }
    Image {
        id: ghost
        property string name: ""
        parent: root.parent
        z: 90
        visible: name !== ""
        width: Theme.dp(92)
        height: width
        rotation: -6
        source: name ? "qrc:/stickers/" + name + ".png" : ""
        sourceSize: Qt.size(256, 256)
        smooth: true
    }
}
