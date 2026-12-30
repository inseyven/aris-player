// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Leer — one page: its picture (decoded at the width it is shown),
// paper while it comes, and a way to ask again when it does not
import QtQuick
import VISIV.Core

Item {
    id: page
    property string source: ""
    property int index: 0
    property int decodeWidth: 1200
    // in a strip: no shadow, no gap
    property bool flat: false
    // its width over its height, once known (0 before)
    readonly property real implicitRatio: image.status === Image.Ready && image.implicitHeight > 0 ? image.implicitWidth / image.implicitHeight : 0
    // here, or not coming: nothing to wait for
    readonly property bool settled: image.status === Image.Ready || image.status === Image.Error
    readonly property bool wide: implicitRatio > 1.05
    property int attempt: 0
    // translated on this computer: the page without its words, and them in another language
    property bool lensOn: false
    property string lensFrom: "ja"
    property string lensTo: "es"
    property string lensEngine: "fast"
    property string lensNames: ""
    property var lensPage: ({})
    property var lensWords: ({})
    readonly property bool lensShown: lensOn && lensPage.state === "done" && lensWords.state === "done"
    // choosing a bubble to put right by hand: they show where they are, and a click on one asks
    // for it (a right click does at any time). `at`: its place, in the page
    property bool correcting: false
    property bool correctable: false
    signal bubbleAsked(int index, rect at)
    readonly property var corrected: lensWords.corrected || []
    function lensAsk() {
        if (!lensOn || !source || image.status !== Image.Ready) {
            lensPage = ({}); lensWords = ({})
            return
        }
        lensPage = Lens.page(source, lensFrom)
        lensWords = Lens.translation(source, lensFrom, lensTo, lensEngine, lensNames)
    }
    onLensOnChanged: lensAsk()
    onLensFromChanged: lensAsk()
    onLensToChanged: lensAsk()
    onLensEngineChanged: lensAsk()
    onLensNamesChanged: lensAsk()
    onSourceChanged: lensAsk()
    Connections {
        target: Lens
        enabled: page.lensOn
        function onPageReady(src, language) { if (src === page.source) page.lensAsk() }
        function onTranslationReady(src, to) { if (src === page.source) page.lensAsk() }
        // (just installed: asked again)
        function onChanged() { if (page.lensPage.state === "failed" || page.lensWords.state === "failed") page.lensAsk() }
    }

    Rectangle {
        visible: !page.flat
        anchors.fill: parent
        anchors.margins: -1
        color: "transparent"
        border.width: 0
        // its shadow on the room
        Rectangle {
            anchors.fill: parent
            anchors.topMargin: Theme.dp(10)
            anchors.leftMargin: Theme.dp(6)
            anchors.rightMargin: Theme.dp(6)
            anchors.bottomMargin: -Theme.dp(8)
            radius: Theme.dp(4)
            color: Qt.rgba(0, 0, 0, 0.35)
            z: -1
        }
    }
    SoftRect {
        anchors.fill: parent
        color: "#FBF8F3"
        radius: page.flat ? 0 : Theme.dp(2)
        visible: image.status !== Image.Ready || image.paintedWidth < width - 1
    }
    Image {
        id: image
        anchors.fill: parent
        source: page.source ? page.source + (page.attempt > 0 ? "?again=" + page.attempt : "") : ""
        sourceSize.width: page.decodeWidth
        asynchronous: true
        cache: false
        smooth: true
        mipmap: true
        fillMode: Image.PreserveAspectFit
        onStatusChanged: if (status === Image.Ready) page.lensAsk()
    }
    // the same page, its words wiped, and lettered again over the bubbles
    Item {
        id: lettering
        // (shown once the wiped page is there: never the new words over the old ones)
        visible: page.lensShown && cleaned.status === Image.Ready
        x: (page.width - image.paintedWidth) / 2
        y: (page.height - image.paintedHeight) / 2
        width: image.paintedWidth
        height: image.paintedHeight
        Image {
            id: cleaned
            anchors.fill: parent
            source: page.lensShown ? page.lensPage.clean : ""
            sourceSize.width: page.decodeWidth
            asynchronous: true
            cache: false
            smooth: true
            mipmap: true
        }
        // a bubble's own color under its new words, in case a letter of the old ones was left
        Repeater {
            model: page.lensShown ? page.lensPage.blocks : []
            delegate: SoftRect {
                required property var modelData
                required property int index
                visible: !!modelData.flat && ((page.lensWords.texts || [])[index] || "").length > 0
                x: (modelData.x - modelData.w * 0.06) * lettering.width
                y: (modelData.y - modelData.h * 0.06) * lettering.height
                width: modelData.w * 1.12 * lettering.width
                height: modelData.h * 1.12 * lettering.height
                radius: Math.min(width, height) * 0.3
                color: modelData.bg || "#ffffff"
            }
        }
        // (how wide its words are, at a size to scale from: none broken in two)
        FontMetrics {
            id: wordSizes
            font.family: Theme.comicFont
            font.weight: Font.Bold
            font.pixelSize: 100
        }
        Repeater {
            model: page.lensShown ? page.lensPage.blocks : []
            delegate: Text {
                required property var modelData
                required property int index
                readonly property string said: (page.lensWords.texts || [])[index] || ""
                // (more room than the old words had: other languages run longer,
                // and the bubble around them is wiped clean too)
                readonly property real growW: 0.25
                readonly property real growH: modelData.lines > 1 ? 0.25 : 0.5
                readonly property real lineH: modelData.lineHeight > 0 ? modelData.lineHeight * lettering.height : 0
                // (a column of Japanese or Chinese: lettered across, so wider)
                // (kept near the bubble: a column's bubble is about as wide as a few of its columns more)
                // (a bubble's room, when the reader found it: the new words fill the bubble, a little in from its edge)
                readonly property var room: modelData.room && modelData.room.length === 4 ? modelData.room : null
                readonly property real boxW: room ? Math.max(room[2] * 0.88, Math.min(room[2] * 1.35, most * wanted * 0.85 / 96 / lettering.width))
                                           : modelData.vertical ? Math.min(modelData.w * 1.6, Math.max(modelData.w * (1 + growW), modelData.h * 0.7 * lettering.height / lettering.width))
                                                                : modelData.w * (1 + growW)
                readonly property real boxH: room ? room[3] * 0.92 : modelData.h * (modelData.vertical ? 1.1 : 1 + growH)
                readonly property real midX: room ? room[0] + room[2] / 2 : modelData.x + modelData.w / 2
                readonly property real midY: room ? room[1] + room[3] / 2 : modelData.y + modelData.h / 2
                // (the size at which its longest word still fits across)
                readonly property real most: {
                    const words = (modelData.caps ? said.toUpperCase() : said).split(/\s+/)
                    let most = 1
                    for (const w of words)
                        most = Math.max(most, wordSizes.advanceWidth(w))
                    return most
                }
                readonly property real widest: 100 * width * 0.96 / most
                // (a column's letters fill their square, Latin ones don't: bigger for those)
                readonly property real wanted: Math.max(8, lineH > 0 ? lineH * (modelData.vertical ? 1.45 : 1.2) : height / 3)
                x: (midX - boxW / 2) * lettering.width
                y: (midY - boxH / 2) * lettering.height
                width: boxW * lettering.width
                height: boxH * lettering.height
                visible: said.length > 0
                // (the lettering has no "ș": the one with the cedilla, near the same)
                text: said.replace(/\u0219/g, "\u015F").replace(/\u0218/g, "\u015E")
                color: modelData.fg || "#111111"
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                fontSizeMode: Text.Fit
                // (never much smaller than the original letters)
                // (its lines' ink is about a capital's height: the letters a little bigger than that)
                font.pixelSize: Math.max(6, Math.min(wanted, widest))
                minimumPixelSize: Math.min(font.pixelSize, Math.max(6, lineH * 0.75))
                font.family: Theme.comicFont
                font.weight: Font.Bold
                font.capitalization: modelData.caps ? Font.AllUppercase : Font.MixedCase
                lineHeight: 0.92
            }
        }
        Repeater {
            model: page.lensShown && page.correctable ? page.lensPage.blocks : []
            delegate: MouseArea {
                id: spot
                required property var modelData
                required property int index
                readonly property var room: modelData.room && modelData.room.length === 4 ? modelData.room : [modelData.x - modelData.w * 0.1, modelData.y - modelData.h * 0.1, modelData.w * 1.2, modelData.h * 1.2]
                x: room[0] * lettering.width
                y: room[1] * lettering.height
                width: room[2] * lettering.width
                height: room[3] * lettering.height
                acceptedButtons: page.correcting ? Qt.LeftButton | Qt.RightButton : Qt.RightButton
                hoverEnabled: page.correcting
                cursorShape: page.correcting ? Qt.PointingHandCursor : undefined
                onClicked: page.bubbleAsked(index, Qt.rect(lettering.x + x, lettering.y + y, width, height))
                SoftRect {
                    visible: page.correcting
                    anchors.fill: parent
                    anchors.margins: -Theme.dp(3)
                    radius: Theme.dp(14)
                    color: spot.containsMouse ? Qt.rgba(244 / 255, 207 / 255, 152 / 255, 0.28) : "transparent"
                    border.width: Theme.dp(spot.containsMouse ? 3 : 2)
                    border.color: page.corrected.indexOf(spot.index) >= 0 ? "#2E7D4F" : "#C2571A"
                }
            }
        }
    }
    // reading it: a small sign in the corner
    LoadingDots {
        visible: page.lensOn && image.status === Image.Ready && !page.lensShown && page.lensWords.state !== "failed" && page.lensPage.state !== "failed"
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.dp(10)
        color: "#B8AFA3"
    }
    LoadingDots {
        anchors.centerIn: parent
        visible: image.status === Image.Loading
        color: "#B8AFA3"
    }
    Column {
        anchors.centerIn: parent
        spacing: Theme.dp(10)
        visible: image.status === Image.Error
        Label {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("This page did not come")
            font.pixelSize: Theme.dp(14)
            font.weight: Font.Bold
            color: "#5C5561"
        }
        PillButton {
            anchors.horizontalCenter: parent.horizontalCenter
            text: qsTr("Try Again")
            onClicked: page.attempt++
        }
    }
}
