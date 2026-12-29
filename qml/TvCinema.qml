// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS TV mode, 2.0, Home: what is looked at fills the screen, its picture
// ending in hills of cut paper where the first row stands; further down, the
// rows, and the picture far out of focus behind them. What is in it, and what
// the buttons do, is TvHome's.
import QtQuick
import VISIV.Core

Item {
    id: root
    property var home
    // (the first row under the words: with it the picture stays; one that opens needs the room)
    readonly property bool opens: home.rows.length > 0 && !!home.rows[0].look
    readonly property int still: opens ? 0 : 1
    readonly property bool up: home.row <= still
    readonly property var lead: home.lead
    // (what plays has its own words)
    readonly property bool playing: home.playing && home.row === 0
    readonly property var seen: home.row > still && rowItem(home.row) && rowItem(home.row).current && !rowItem(home.row).current.more && !rowItem(home.row).current.toStart
                                ? rowItem(home.row).current : lead
    function rowItem(i) { const l = i >= 1 ? repeater.itemAt(i - 1) : null; return l ? l.item : null }
    TvFacts { id: facts; item: root.lead }
    TvFacts { id: behind; item: root.seen }
    readonly property real stand: TvStyle.px(opens ? 414 : 330)      // the first row, at the foot of the screen
    readonly property color hillBack: Theme.sober ? TvStyle.sheet : Theme.mix(TvStyle.sheet, "#5A4C8C", 0.28)

    TvBackdrop {
        id: backdrop
        anchors.fill: parent
        readonly property string playArt: root.playing ? (Addons.playingArt || (Player.url.toString().startsWith("file:") ? Theme.thumbnail(Player.url) : "")) : ""
        // (as the cards are gone along, once it stops)
        property string next: playArt || behind.wide || behind.poster
        onNextChanged: later.restart()
        Component.onCompleted: source = next
        Timer { id: later; interval: root.up ? 160 : 420; onTriggered: { backdrop.soft = !backdrop.playArt && behind.wide === ""; backdrop.source = backdrop.next } }
        away: !root.up
    }
    Rectangle {
        anchors.fill: parent
        opacity: root.up ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 320 } }
        gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: Theme.alpha(TvStyle.sheet, 0.94) }
            GradientStop { position: 0.3; color: Theme.alpha(TvStyle.sheet, 0.68) }
            GradientStop { position: 0.62; color: Theme.alpha(TvStyle.sheet, 0) }
        }
    }
    Rectangle {
        width: parent.width
        height: TvStyle.px(200)
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.alpha(TvStyle.sheet, 0.62) }
            GradientStop { position: 1; color: Theme.alpha(TvStyle.sheet, 0) }
        }
    }
    // what the rows lie on
    Item {
        id: hills
        width: parent.width
        height: TvStyle.px(150)
        y: root.height - root.stand - TvStyle.px(92) - flick.contentY
        Image {
            visible: !Theme.sober
            anchors.fill: parent
            source: visible && width > 0 ? "image://valley/ridge-" + String(root.hillBack).slice(-6) + "-" + String(TvStyle.sheet).slice(-6) + "-41" : ""
            sourceSize: Qt.size(Math.ceil(width * Screen.devicePixelRatio), Math.ceil(height * Screen.devicePixelRatio))
        }
        Rectangle {
            visible: Theme.sober
            y: -TvStyle.px(220)
            width: parent.width
            height: parent.height - y
            gradient: Gradient {
                GradientStop { position: 0; color: Theme.alpha(TvStyle.sheet, 0) }
                GradientStop { position: 1; color: TvStyle.sheet }
            }
        }
        opacity: root.up ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 260 } }
    }
    Rectangle {
        y: root.up ? hills.y + hills.height - 1 : 0
        width: parent.width
        height: parent.height - Math.min(parent.height, y)
        visible: root.up
        color: TvStyle.sheet
    }
    Rectangle {
        anchors.fill: parent
        opacity: root.up ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 320 } }
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.alpha(TvStyle.sheet, 0.74) }
            GradientStop { position: 0.4; color: Theme.alpha(TvStyle.sheet, 0.86) }
            GradientStop { position: 0.8; color: TvStyle.sheet }
        }
    }

    // ---- the words over the picture ----
    Column {
        id: words
        x: TvStyle.px(80)
        anchors.bottom: parent.bottom
        anchors.bottomMargin: root.stand + TvStyle.px(94) + (root.up ? 0 : TvStyle.px(90))
        Behavior on anchors.bottomMargin { NumberAnimation { duration: 320; easing.type: Easing.OutCubic } }
        opacity: root.up ? 1 : 0
        visible: opacity > 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        width: Math.min(TvStyle.px(900), root.width * 0.52)
        spacing: TvStyle.px(16)
        SoftRect {
            readonly property string said: (root.playing ? qsTr("Now playing") : root.home.going.length > 0 && root.home.rows[0] && root.home.rows[0].key === "going" ? qsTr("Continue Watching")
                                            : root.lead ? qsTr("For tonight") : root.home.greeting).toUpperCase()
            width: kick.implicitWidth + TvStyle.px(Theme.sober ? 0 : 36)
            height: TvStyle.px(34)
            radius: TvStyle.px(4)
            rotation: Theme.tilt(-1.6)
            antialiasing: true
            color: Theme.sober ? "transparent" : TvStyle.primary
            Text {
                id: kick
                anchors.centerIn: parent
                text: parent.said
                color: Theme.sober ? "#F2CF73" : TvStyle.primaryInk
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(18)
                font.weight: Font.ExtraBold
                font.letterSpacing: TvStyle.px(1.6)
            }
        }
        Item {
            width: parent.width
            height: lettering.visible ? lettering.height : name.height
            Image {
                id: lettering
                visible: status === Image.Ready && !root.playing
                width: TvStyle.px(640)
                height: TvStyle.px(210)
                source: facts.logo
                sourceSize: Qt.size(1280, 0)
                fillMode: Image.PreserveAspectFit
                horizontalAlignment: Image.AlignLeft
                verticalAlignment: Image.AlignBottom
                asynchronous: true
                mipmap: true
            }
            Text {
                id: name
                visible: !lettering.visible
                width: parent.width
                text: root.playing ? Player.title : root.lead ? facts.title : qsTr("What shall we put on?")
                color: "#F7F2FD"
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                lineHeight: 0.94
                font.family: Theme.displayFamily
                font.weight: Font.ExtraBold
                font.pixelSize: TvStyle.px(text.length < 16 ? 118 : text.length < 34 ? 84 : 66)
                font.letterSpacing: -0.024 * TvStyle.px(text.length < 16 ? 118 : text.length < 34 ? 84 : 66)
            }
        }
        Row {
            visible: !root.playing && !!root.lead
            spacing: TvStyle.px(14)
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: text.length > 0
                width: Math.min(implicitWidth, TvStyle.px(620))
                elide: Text.ElideRight
                text: [facts.sub, facts.line].filter(t => t).join("  ·  ")
                color: "#F7F2FD"
                font.family: TvStyle.font
                font.pixelSize: TvStyle.px(25)
                font.weight: Font.DemiBold
            }
            TvTag { anchors.verticalCenter: parent.verticalCenter; star: true; text: facts.rating }
        }
        Text {
            visible: text.length > 0 && !root.playing
            width: Math.min(parent.width, TvStyle.px(740))
            text: root.lead ? facts.about : qsTr("Your library and your add-ons, with the controller.")
            color: "#E6DEF2"
            wrapMode: Text.Wrap
            maximumLineCount: name.lineCount > 1 && !lettering.visible ? 2 : 3
            elide: Text.ElideRight
            lineHeight: 1.24
            font.family: TvStyle.font
            font.pixelSize: TvStyle.px(26)
        }
        Row {
            topPadding: TvStyle.px(12)
            spacing: TvStyle.px(22)
            Repeater {
                model: root.home.heroButtons
                delegate: TvButton {
                    required property var modelData
                    required property int index
                    implicitHeight: TvStyle.px(74)
                    text: modelData.t
                    glyph: index === 0 ? modelData.g : ""
                    primary: index === 0
                    onPicture: true
                    focused: root.home.lit && root.home.row === 0 && root.home.heroButton === index
                    onClicked: root.home.heroAction(modelData.a)
                    onPointed: { root.home.row = 0; root.home.heroButton = index }
                }
            }
            Column {
                readonly property real part: root.playing ? 0 : (root.lead && root.lead.progress) || 0
                visible: part > 0
                anchors.verticalCenter: parent.verticalCenter
                leftPadding: TvStyle.px(8)
                Rectangle {
                    width: TvStyle.px(200)
                    height: TvStyle.px(7)
                    radius: height / 2
                    color: Qt.rgba(1, 1, 1, 0.26)
                    Rectangle { width: parent.width * Math.min(1, parent.parent.part); height: parent.height; radius: height / 2; color: Theme.sober ? "#F2CF73" : TvStyle.primary }
                }
            }
        }
    }
    // only a poster: it, as a photograph, over its own colors
    Item {
        visible: opacity > 0 && poster.status === Image.Ready
        opacity: root.up && !root.playing && facts.wide === "" && facts.poster !== "" ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 260 } }
        x: root.width * 0.62
        y: TvStyle.px(170)
        width: TvStyle.px(350)
        height: TvStyle.px(513)
        rotation: Theme.tilt(1.8)
        Shade { target: photo; cornerRadius: photo.radius; strength: 0.5; spread: TvStyle.px(30); offsetY: TvStyle.px(16) }
        SoftRect { id: photo; anchors.fill: parent; radius: TvStyle.px(22); color: TvStyle.photo; antialiasing: true }
        RoundedImage { id: poster; anchors.fill: parent; anchors.margins: TvStyle.px(12); radius: TvStyle.px(14); source: facts.poster; inset: 1; fillMode: Image.PreserveAspectCrop }
        TvTape { place: 1; x: (parent.width - width) / 2 }
    }
    // what comes out today, on a note
    Item {
        id: today
        readonly property var list: root.home.week.filter(w => w.today).slice(0, 3)
        visible: opacity > 0
        opacity: root.up && list.length > 0 ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 220 } }
        anchors.right: parent.right
        anchors.rightMargin: TvStyle.px(80)
        y: TvStyle.px(150)
        width: TvStyle.px(310)
        height: noted.height + TvStyle.px(56)
        rotation: Theme.tilt(2.2)
        Shade { target: sheet; cornerRadius: sheet.radius; strength: 0.4; spread: TvStyle.px(22); offsetY: TvStyle.px(12) }
        SoftRect { id: sheet; anchors.fill: parent; radius: TvStyle.px(Theme.sober ? 22 : 8); antialiasing: true; color: Theme.sober ? Qt.rgba(0.14, 0.145, 0.16, 0.86) : "#FCE9B5" }
        TvTape { place: 0; x: (parent.width - width) / 2 }
        Column {
            id: noted
            x: TvStyle.px(26)
            y: TvStyle.px(32)
            width: parent.width - 2 * x
            spacing: TvStyle.px(8)
            Text {
                text: qsTr("Out today")
                color: Theme.sober ? "#F2CF73" : "#4A3507"
                font.family: Theme.displayFamily
                font.weight: Font.Bold
                font.pixelSize: TvStyle.px(30)
            }
            Repeater {
                model: today.list
                delegate: Column {
                    required property var modelData
                    width: noted.width
                    Text { width: parent.width; elide: Text.ElideRight; text: modelData.title; color: Theme.sober ? TvStyle.ink : "#4A3507"; font.family: TvStyle.font; font.pixelSize: TvStyle.px(22); font.weight: Font.Bold }
                    Text { width: parent.width; elide: Text.ElideRight; text: modelData.sub; color: Theme.sober ? TvStyle.soft : "#7A6430"; font.family: TvStyle.font; font.pixelSize: TvStyle.px(19); font.weight: Font.DemiBold }
                }
            }
        }
    }

    // ---- the rows ----
    Flickable {
        id: flick
        anchors.fill: parent
        interactive: false
        clip: true
        contentHeight: column.y + column.height + TvStyle.px(160)
        Column {
            id: column
            y: root.height - root.stand
            width: root.width
            spacing: TvStyle.px(38)
            Repeater {
                id: repeater
                model: root.home.rows.length
                delegate: Loader {
                    id: line
                    required property int index
                    readonly property var spec: root.home.rows[index] || ({})
                    readonly property real rest: item ? (item.rest || item.implicitHeight) : 0
                    width: column.width
                    height: item ? item.implicitHeight : 0
                    // (the ones left above are gone from under the sections)
                    opacity: root.up || index + 1 >= root.home.row ? 1 : 0
                    Behavior on opacity { NumberAnimation { duration: 240 } }
                    sourceComponent: spec.look ? shelf : plain
                }
            }
        }
    }
    Component {
        id: shelf
        TvShelf {
            readonly property var line: parent
            readonly property var spec: line ? line.spec : ({})
            readonly property int row: line ? line.index + 1 : -1
            width: root.width
            title: spec.title || ""
            items: spec.items || []
            loading: !!spec.loading
            ten: spec.look === "ten"
            startIndex: spec.start || 0
            focused: root.home.lit && root.home.row === row
            onPointed: root.home.row = row
            onActivated: (item, i) => { root.home.row = row; if (item.toStart) goStart(); else root.home.act("open", item) }
        }
    }
    Component {
        id: plain
        TvRow {
            readonly property var line: parent
            readonly property var spec: line ? line.spec : ({})
            readonly property int row: line ? line.index + 1 : -1
            x: TvStyle.px(54)
            width: root.width - x
            title: spec.title || ""
            items: spec.items || []
            shape: spec.shape || "wide"
            loading: !!spec.loading
            startIndex: spec.start || 0
            focused: root.home.lit && root.home.row === row
            onCurrentChanged: if (row === 1) root.home.pick = currentIndex
            onPointed: root.home.row = row
            onActivated: (item, i) => { root.home.row = row; if (item.toStart) goStart(); else root.home.act("open", item) }
        }
    }
    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: TvStyle.px(150)
        opacity: root.up ? 0 : 1
        Behavior on opacity { NumberAnimation { duration: 260 } }
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.alpha(TvStyle.sheet, 0) }
            GradientStop { position: 0.55; color: Theme.alpha(TvStyle.sheet, 0.94) }
            GradientStop { position: 1; color: TvStyle.sheet }
        }
    }
    function follow() {
        let y = 0
        if (home.row > still) {
            y = root.height - root.stand - TvStyle.px(136)
            for (let i = 0; i < home.row - 1; ++i) {
                const l = repeater.itemAt(i)
                y += (l ? l.rest : 0) + column.spacing
            }
        }
        glide.to = y
        glide.restart()
    }
    NumberAnimation { id: glide; target: flick; property: "contentY"; duration: 380; easing.type: Easing.OutCubic }
}
