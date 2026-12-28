// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: a note that comes while ARIS is open — taped for a few seconds at the
// top of the sheet (it stays among the notes on the rail). Never over a video
// that plays: it waits (`held`) for the library to be in front again.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root

    signal navigateTo(string page)
    property bool held: false

    property var queue: []
    property var current: null
    readonly property bool shown: current !== null && !held

    implicitWidth: Theme.dp(372)
    implicitHeight: card.implicitHeight
    visible: opacity > 0.01
    opacity: shown ? 1 : 0
    Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutQuad } }
    // (it comes down a little, settling like a note laid on the sheet)
    transform: [
        Translate { y: root.shown ? 0 : -Theme.dp(18); Behavior on y { NumberAnimation { duration: 340; easing.type: Easing.OutBack; easing.overshoot: 1.3 } } }
    ]

    Connections {
        target: Notices
        function onArrived(n) {
            if (!Settings.notifyBanners)
                return
            // (a few at most: the newest)
            root.queue = root.queue.concat([n]).slice(-3)
            root.next()
        }
    }
    function next() {
        if (current !== null || held || queue.length === 0)
            return
        current = queue[0]
        queue = queue.slice(1)
        hideTimer.restart()
    }
    function done() {
        current = null
        Qt.callLater(next)
    }
    onHeldChanged: held ? hideTimer.stop() : (current !== null ? hideTimer.restart() : next())
    Timer {
        id: hideTimer
        interval: 6500
        onTriggered: if (card.hovered) restart(); else root.done()
    }

    readonly property var n: current || ({})
    readonly property var sec: n.kind === "library" ? Theme.sections.explore : n.kind === "soon" ? Theme.sections.music
                               : n.kind === "version" ? Theme.sections.settings : Theme.sections.video
    readonly property string picture: {
        if (n.kind !== "library")
            return n.picture || ""
        Details.revision
        const d = Details.of(n.show ? "series" : "movie", n.name || "", n.year || 0)
        return d && d.background ? d.background : (d && d.poster ? d.poster : Theme.thumbnail(n.url || ""))
    }
    readonly property string eyebrow: {
        const h = new Date().getHours()
        const now = h >= 17 || h < 5 ? qsTr("Tonight") : qsTr("Today")
        return ({ episode: n.today ? qsTr("%1 · New episode").arg(now) : qsTr("New episode"), soon: qsTr("Tomorrow"),
                  library: qsTr("In your folders"), addon: qsTr("%1 · This week").arg(n.addon || qsTr("Add-ons")),
                  version: qsTr("New version") })[n.kind || "episode"] || ""
    }

    T.AbstractButton {
        id: card
        width: parent.width
        implicitHeight: Math.max(Theme.dp(78), body.implicitHeight + Theme.dp(28))
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        rotation: Theme.tilt(-1)
        Accessible.role: Accessible.AlertMessage
        Accessible.name: root.n.title || ""
        onClicked: {
            Notices.markSeen(root.n.id)
            if (root.n.page)
                root.navigateTo(root.n.page)
            root.done()
        }
        background: Item {
            Shade {
                target: face
                cornerRadius: face.cornerRadius
                color: root.sec.deep
                strength: 0.26
                spread: Theme.dp(18)
                offsetY: Theme.dp(10)
            }
            Face {
                id: face
                anchors.fill: parent
                tilted: card.rotation !== 0
                color: card.hovered ? Theme.mix(Theme.notePaper, root.sec.soft, 0.6) : Theme.notePaper
                printColor: root.sec.deep
                cornerRadius: Theme.dp(20)
                guilloche: "none"
            }
            Rectangle {
                x: Theme.dp(54)
                y: -Theme.dp(9)
                width: Theme.dp(62)
                height: Theme.dp(20)
                radius: Theme.dp(3)
                rotation: 3
                antialiasing: true
                color: Theme.alpha(root.sec.fill, 0.9)
            }
        }
        contentItem: Item {
            RowLayout {
                id: body
                x: Theme.dp(14)
                y: (parent.height - height) / 2
                width: parent.width - Theme.dp(22)
                spacing: Theme.dp(12)
                // its picture, in a round window
                Item {
                    visible: root.n.kind !== "version"
                    implicitWidth: Theme.dp(52)
                    implicitHeight: Theme.dp(52)
                    Rectangle {
                        anchors.fill: parent
                        radius: width / 2
                        color: Theme.alpha(root.sec.fill, 0.6)
                        border.width: 1
                        border.color: Theme.alpha(root.sec.deep, 0.35)
                        IconLabel {
                            anchors.centerIn: parent
                            visible: !thumb.visible
                            text: root.n.kind === "addon" ? Icons.topbar_discover : Icons.topbar_video
                            font.pixelSize: Theme.dp(18)
                            color: root.sec.deep
                        }
                    }
                    RoundedImage {
                        id: thumb
                        anchors.fill: parent
                        anchors.margins: Theme.dp(2)
                        radius: width / 2
                        inset: card.rotation !== 0 ? 1 : 0
                        source: root.picture
                        fillMode: Image.PreserveAspectCrop
                        visible: root.picture !== "" && status === Image.Ready
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(2)
                    Label {
                        Layout.fillWidth: true
                        text: root.eyebrow.toUpperCase()
                        font.pixelSize: Theme.dp(11)
                        font.weight: Font.ExtraBold
                        font.letterSpacing: 0.05 * Theme.dp(11)
                        color: root.sec.deep
                        elide: Text.ElideRight
                    }
                    Label {
                        Layout.fillWidth: true
                        text: root.n.title || ""
                        font.pixelSize: Theme.dp(14.5)
                        font.weight: Font.Bold
                        color: Theme.ink
                        elide: Text.ElideRight
                    }
                    Label {
                        Layout.fillWidth: true
                        visible: text.length > 0
                        text: root.n.detail || ""
                        font.pixelSize: Theme.dp(12.5)
                        color: Theme.inkSoft
                        elide: Text.ElideRight
                    }
                }
                CardButton {
                    visible: root.n.kind === "episode"
                    filled: true
                    implicitHeight: Theme.dp(32)
                    glyph: Icons.play_filled
                    text: qsTr("Play")
                    onClicked: {
                        Notices.markSeen(root.n.id)
                        Addons.playBest(root.n.item)
                        root.done()
                    }
                }
                ToolButton {
                    Layout.alignment: Qt.AlignTop
                    size: Theme.dp(24)
                    radius: size / 2
                    iconText: Icons.close
                    iconSize: Theme.dp(9)
                    iconColor: Theme.inkSoft
                    description: qsTr("Put it away")
                    onClicked: root.done()
                }
            }
        }
    }
}
