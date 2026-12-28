// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Leer — a work as a volume on the shelf: its cover (or its title set
// in type on a note's color), the spine's fold on its left, a ribbon that
// marks how far it has been read, and a sticker for its new chapters
import QtQuick
import QtQuick.Effects
import QtQuick.Templates as T
import VISIV.Core

T.AbstractButton {
    id: tomo
    // {key, name, poster, author, readCount, chapterCount, newCount, last}
    property var work: ({})
    // 0..1 (-1: no ribbon)
    property real progress: {
        const n = work.chapterCount || 0
        if (n <= 0)
            return work.last && work.last.pages ? (work.last.page + 1) / work.last.pages : -1
        return Math.min(1, (work.readCount || 0) / n)
    }
    property int fresh: work.newCount || 0
    property bool tv: false
    // marked NSFW: its cover blurred where it still shows, unless they are shown (the shelf's button)
    readonly property string workKey: work.key || (work.type && work.id ? Reader.keyOf(work.type, work.id, work.addonUrl || "") : "")
    readonly property bool censored: !Reader.showNsfw
                                     && (work.nsfw === true || (workKey !== "" && Reader.nsfwKeys.indexOf(workKey) >= 0))
    // a little askew, as books stand
    property real lean: 0
    // its menu (NSFW, off the shelf): by the right button, or a "…" on hover
    property bool hasMenu: false
    signal menuAsked(Item from, real x, real y)

    readonly property var sec: {
        const k = String(work.key || work.name || "")
        let h = 0
        for (let i = 0; i < k.length; ++i)
            h = (h * 31 + k.charCodeAt(i)) % 9973
        return Theme.cycleNote(h)
    }
    readonly property bool hasCover: cover.status === Image.Ready

    implicitWidth: Theme.dp(tv ? 180 : 132)
    implicitHeight: Math.round(width * 1.5)
    hoverEnabled: true
    focusPolicy: Qt.TabFocus
    rotation: Theme.tilt(lean)
    scale: pressed ? 0.97 : hovered || visualFocus || activeFocus ? 1.035 : 1
    Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    Accessible.name: (work.name || "") + (work.author ? ", " + work.author : "") + (censored ? ", NSFW" : "")
                     + (fresh > 0 ? ". " + ((fresh) === 1 ? qsTr("1 new chapter") : qsTr("%n new chapters", "", fresh)) : "")

    background: Item {
        Shade {
            target: face
            cornerRadius: Theme.dp(10)
            color: tomo.sec.deep
            strength: tomo.hovered ? 0.32 : 0.22
            spread: Theme.dp(12)
            offsetY: Theme.dp(8)
        }
        SoftRect {
            id: face
            anchors.fill: parent
            radius: Theme.dp(10)
            color: tomo.sec.fill
            antialiasing: true
        }
    }

    contentItem: Item {
        // its cover, when it has one
        RoundedImage {
            id: cover
            anchors.fill: parent
            radius: Theme.dp(10)
            inset: tomo.rotation !== 0 ? 1 : 0
            fillMode: Image.PreserveAspectCrop
            source: tomo.work.poster || ""
            decodeSize: Qt.size(Theme.dp(tomo.tv ? 360 : 280), Theme.dp(tomo.tv ? 540 : 420))
            // (NSFW: blurred past telling, inside its own edges)
            layer.enabled: tomo.censored
            layer.effect: MultiEffect {
                autoPaddingEnabled: false
                blurEnabled: true
                blur: 1
                blurMax: 64
                saturation: -0.25
            }
        }
        // (and a veil of its color over it)
        SoftRect {
            visible: tomo.censored && tomo.hasCover
            anchors.fill: parent
            radius: Theme.dp(10)
            color: Theme.alpha(tomo.sec.deep, 0.35)
        }
        // else its title, set in type
        Column {
            visible: !tomo.hasCover
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.leftMargin: Theme.dp(tomo.tv ? 28 : 22)
            anchors.rightMargin: Theme.dp(12)
            anchors.bottomMargin: Theme.dp(14)
            spacing: Theme.dp(5)
            Label {
                width: parent.width
                text: tomo.work.name || ""
                wrapMode: Text.WordWrap
                maximumLineCount: 4
                elide: Text.ElideRight
                fontSizeMode: Text.HorizontalFit
                minimumPixelSize: Theme.dp(tomo.tv ? 16 : 12)
                font.family: Theme.displayFamily
                font.pixelSize: Theme.dp(tomo.tv ? 26 : 19)
                font.weight: Font.ExtraBold
                lineHeight: 0.95
                color: tomo.sec.onFill
            }
            Label {
                visible: text.length > 0
                width: parent.width
                text: String(tomo.work.author || (tomo.work.local ? qsTr("Your file") : "")).toUpperCase()
                elide: Text.ElideRight
                font.pixelSize: Theme.dp(tomo.tv ? 14 : 10.5)
                font.weight: Font.Bold
                font.letterSpacing: Theme.dp(0.8)
                color: tomo.sec.onFill
            }
        }
        // the spine's fold
        Rectangle {
            x: Theme.dp(tomo.tv ? 12 : 9)
            width: Math.max(1, Theme.dp(1.5))
            height: parent.height
            color: Qt.rgba(1, 1, 1, 0.42)
        }
        SoftRect {
            x: 0
            width: Theme.dp(tomo.tv ? 12 : 9)
            height: parent.height
            radius: Theme.dp(10)
            color: Qt.rgba(0, 0, 0, 0.1)
        }
        // the ribbon: as far as it has been read
        Item {
            visible: tomo.progress >= 0
            x: parent.width - width - Theme.dp(tomo.tv ? 22 : 16)
            y: -Theme.dp(2)
            width: Theme.dp(tomo.tv ? 16 : 12)
            height: Math.max(Theme.dp(18), (parent.height + Theme.dp(2)) * Math.max(0.08, tomo.progress))
            Behavior on height { NumberAnimation { duration: 380; easing.type: Easing.OutCubic } }
            Rectangle {
                anchors.fill: parent
                anchors.bottomMargin: Theme.dp(5)
                color: tomo.sec.deep
            }
            // its notched end
            Rectangle {
                width: parent.width / Math.SQRT2
                height: width
                rotation: 45
                x: (parent.width - width) / 2
                y: parent.height - Theme.dp(5) - height / 2
                color: tomo.sec.deep
            }
        }
        // NSFW: a label in the middle
        Rectangle {
            visible: tomo.censored
            anchors.horizontalCenter: parent.horizontalCenter
            y: tomo.hasCover ? (parent.height - height) / 2 : Theme.dp(tomo.tv ? 22 : 16)
            width: tomo.width >= Theme.dp(80) ? nsfwRow.implicitWidth + Theme.dp(tomo.tv ? 24 : 18) : height
            height: Theme.dp(tomo.tv ? 36 : tomo.width >= Theme.dp(80) ? 28 : 22)
            radius: height / 2
            color: Theme.alpha(tomo.sec.card, 0.92)
            Row {
                id: nsfwRow
                anchors.centerIn: parent
                spacing: Theme.dp(5)
                EyeOffIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    width: Theme.dp(tomo.tv ? 18 : 14)
                    height: width
                    stroke: Theme.dp(1.5)
                    color: tomo.sec.deep
                }
                Label {
                    // (a small cover: the eye alone)
                    visible: tomo.width >= Theme.dp(80)
                    anchors.verticalCenter: parent.verticalCenter
                    text: "NSFW"
                    font.pixelSize: Theme.dp(tomo.tv ? 15 : 11.5)
                    font.weight: Font.ExtraBold
                    font.letterSpacing: Theme.dp(0.8)
                    color: tomo.sec.deep
                }
            }
        }
        // new chapters: a sticker
        Rectangle {
            visible: tomo.fresh > 0
            x: -Theme.dp(12)
            y: -Theme.dp(12)
            width: Theme.dp(tomo.tv ? 46 : 36)
            height: width
            radius: width / 2
            rotation: -9
            color: Theme.sections.home.candy
            Label {
                anchors.centerIn: parent
                text: "+" + tomo.fresh
                font.pixelSize: Theme.dp(tomo.tv ? 17 : 13)
                font.weight: Font.ExtraBold
                color: Theme.sections.home.onFill
            }
        }
        // focus (keyboard, remote)
        SoftRect {
            visible: tomo.visualFocus || (tomo.tv && tomo.activeFocus)
            anchors.fill: parent
            anchors.margins: -Theme.dp(tomo.tv ? 9 : 5)
            radius: Theme.dp(tomo.tv ? 18 : 14)
            color: "transparent"
            border.width: Theme.dp(tomo.tv ? 5 : 2.5)
            border.color: tomo.tv ? "#F3EDFA" : Theme.accent
        }
    }

    // (a MouseArea: the right button kept from the button, which would also "click")
    MouseArea {
        anchors.fill: parent
        z: 10
        enabled: tomo.hasMenu
        acceptedButtons: Qt.RightButton
        onClicked: (mouse) => tomo.menuAsked(tomo, mouse.x, mouse.y)
    }
    ToolButton {
        id: moreButton
        z: 11
        visible: tomo.hasMenu && (tomo.hovered || hovered)
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.dp(8)
        size: Theme.dp(28)
        radius: size / 2
        baseColor: Theme.alpha(tomo.sec.card, 0.92)
        hoverColor: tomo.sec.card
        iconText: Icons.ellipsis
        iconSize: Theme.dp(14)
        iconColor: tomo.sec.deep
        description: qsTr("More")
        onClicked: tomo.menuAsked(moreButton, 0, moreButton.height + Theme.dp(4))
    }
}
