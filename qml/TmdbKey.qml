// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Aris: the user's TMDB key, got and given in three steps — an account, the
// key, pasted here — asked of TMDB at once to say whether it works. One key for
// all of Aris (Settings › Library, and its own add-ons that use it).
import QtQuick
import QtQuick.Layouts
import VISIV.Core

ColumnLayout {
    id: root
    property var sec: Theme.sections.addons
    readonly property bool given: Settings.tmdbKey.length > 0
    readonly property string check: Details.tmdbState
    property bool changing: false
    readonly property bool steps: !given || changing || check === "bad"
    spacing: Theme.dp(8)
    Component.onCompleted: if (given && check === "") Details.checkTmdb()

    function give(text) {
        const key = text.trim()
        if (key === Settings.tmdbKey)
            return
        Settings.tmdbKey = key
        changing = false
    }

    component Step: RowLayout {
        id: step
        property int number: 1
        property string text: ""
        default property alias side: sideRow.data
        Layout.fillWidth: true
        spacing: Theme.dp(12)
        SoftRect {
            implicitWidth: Theme.dp(26)
            implicitHeight: Theme.dp(26)
            radius: Theme.dp(9)
            color: Theme.alpha(Theme.ink, 0.1)
            Label {
                anchors.centerIn: parent
                text: step.number
                font.pixelSize: Theme.dp(13)
                font.weight: Font.Bold
                color: Theme.ink
            }
        }
        Label {
            Layout.fillWidth: true
            text: step.text
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(13.5)
            color: Theme.ink
        }
        RowLayout { id: sideRow; spacing: Theme.dp(6) }
    }

    Step {
        visible: root.steps
        number: 1
        text: qsTr("Create your TMDB account. It is free.")
        NoteChip {
            text: qsTr("Create an account")
            onClicked: Qt.openUrlExternally("https://www.themoviedb.org/signup")
        }
    }
    Step {
        visible: root.steps
        number: 2
        text: qsTr("Ask for your key there and copy it: “API key” or “API read access token”, either one.")
        NoteChip {
            text: qsTr("Get my key")
            onClicked: Qt.openUrlExternally("https://www.themoviedb.org/settings/api")
        }
    }
    Step {
        visible: root.steps
        number: 3
        text: qsTr("Paste it here.")
        NoteChip {
            text: qsTr("Paste")
            Accessible.name: qsTr("Paste the TMDB key")
            onClicked: {
                input.selectAll()
                input.paste()
                root.give(input.text)
            }
        }
    }
    SoftRect {
        visible: root.steps
        Layout.fillWidth: true
        implicitHeight: Theme.dp(42)
        radius: Theme.dp(14)
        color: Theme.alpha(Theme.ink, 0.07)
        border.width: input.activeFocus ? Theme.dp(2) : 0
        border.color: Theme.alpha(Theme.ink, 0.45)
        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: Theme.dp(14)
            anchors.rightMargin: Theme.dp(14)
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            text: Settings.tmdbKey
            echoMode: TextInput.Password
            font.family: Theme.fontFamily
            font.pixelSize: Theme.dp(14)
            color: Theme.ink
            selectByMouse: true
            selectionColor: Theme.alpha(root.sec.fill, 0.9)
            selectedTextColor: Theme.ink
            Accessible.role: Accessible.EditableText
            Accessible.name: qsTr("TMDB key")
            onEditingFinished: root.give(text)
            Label {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                visible: input.text.length === 0
                text: qsTr("API key or token")
                color: Theme.inkSoft
                font.pixelSize: Theme.dp(14)
            }
        }
    }
    RowLayout {
        visible: root.given
        Layout.fillWidth: true
        spacing: Theme.dp(8)
        IconLabel {
            visible: root.check === "ok"
            text: Icons.check
            font.pixelSize: Theme.dp(13)
            color: Theme.ink
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(13.5)
            font.weight: Font.DemiBold
            color: Theme.ink
            text: root.check === "ok" ? qsTr("Your key works.")
                : root.check === "bad" ? qsTr("TMDB does not take this key. Copy it again, whole.")
                : root.check === "offline" ? qsTr("TMDB does not answer now. Your key is kept.")
                : qsTr("Asking TMDB…")
        }
        NoteChip {
            visible: !root.steps
            text: qsTr("Change it")
            onClicked: root.changing = true
        }
        NoteChip {
            text: qsTr("Remove")
            Accessible.name: qsTr("Remove the TMDB key")
            onClicked: { Settings.tmdbKey = ""; root.changing = false }
        }
    }
    // (TMDB asks for its logo and these words)
    RowLayout {
        Layout.fillWidth: true
        Layout.topMargin: Theme.dp(4)
        spacing: Theme.dp(12)
        Image {
            source: "qrc:/brand/tmdb.png"
            Layout.preferredWidth: Theme.dp(77)
            Layout.preferredHeight: Theme.dp(10)
            fillMode: Image.PreserveAspectFit
            mipmap: true
            Accessible.name: "TMDB"
        }
        Label {
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            font.pixelSize: Theme.dp(11.5)
            color: Theme.inkSoft
            text: qsTr("This product uses the TMDB API but is not endorsed or certified by TMDB.")
        }
    }
}
