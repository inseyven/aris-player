// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Get Info: the details and the cover of one or several songs or videos,
// written into the files (Tags, src/tageditor.h)
import QtQuick
import QtQuick.Window
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Window {
    id: root

    title: qsTr("Get Info")
    width: Theme.dp(620)
    height: Math.min(Theme.dp(720), screen ? screen.desktopAvailableHeight - Theme.dp(60) : Theme.dp(720))
    minimumWidth: Theme.dp(520)
    minimumHeight: Theme.dp(460)
    flags: Platform.mac ? (Qt.Window | Qt.ExpandedClientAreaHint | Qt.NoTitleBarBackgroundHint)
                        : (Qt.Window | Qt.FramelessWindowHint)
    color: linuxCorners.active ? "transparent" : Theme.contentBase
    LinuxCorners { id: linuxCorners; window: root; sceneColor: Theme.contentBase }
    Component.onCompleted: Platform.prepareWindow(root, true)
    onVisibilityChanged: Platform.setWindowRounded(root, root.visibility === Window.Windowed)

    property var urls: []
    readonly property bool many: urls.length > 1
    property var info: ({})                 // Tags.read() of the first file
    property var fields: ({})               // what the form shows
    property var original: ({})             // … and what the files had
    property var mixed: ({})                // key -> true: the files differ (several)
    property string cover: ""               // "" keep, "remove", or an image url
    property bool clearOthers: false
    property var removedKeys: []
    property string message: ""
    property bool failed: false
    readonly property string kind: info.kind || "audio"
    readonly property bool changed: cover !== "" || clearOthers || removedKeys.length > 0
                                    || Object.keys(fields).some(k => (fields[k] || "") !== (original[k] || ""))

    function edit(list) {
        urls = list
        const first = Tags.read(list[0])
        const f = Object.assign({}, first.fields)
        const differ = {}
        // several files: the details they share; the rest shows as "mixed"
        for (let i = 1; i < list.length && i < 400; ++i) {
            const other = Tags.read(list[i]).fields
            for (const k in f)
                if ((other[k] || "") !== (f[k] || "")) {
                    differ[k] = true
                    f[k] = ""
                }
        }
        info = first
        mixed = differ
        fields = f
        original = Object.assign({}, f)
        cover = ""
        clearOthers = false
        removedKeys = []
        message = ""
        failed = false
        if (!visible && transientParent) {
            const p = transientParent
            x = Math.round(p.x + (p.width - width) / 2)
            y = Math.round(p.y + Math.max(Theme.dp(20), (p.height - height) / 2))
        }
        visible = true
        raise()
        requestActivate()
    }
    function setField(key, value) {
        const f = Object.assign({}, fields)
        f[key] = value
        fields = f
    }
    function save() {
        // one file: every detail (an empty one is removed); several: only
        // what was changed, so each keeps its own title and number
        const out = {}
        for (const k in fields)
            if (!root.many || (fields[k] || "") !== (original[k] || ""))
                out[k] = fields[k] || ""
        message = ""
        failed = false
        Tags.save(urls, out, cover, clearOthers, removedKeys)
    }

    Connections {
        target: Tags
        function onAllSaved(ok, failedCount, text) {
            if (!root.visible)
                return
            root.failed = failedCount > 0
            root.message = text
            if (failedCount === 0)
                closeTimer.start()
        }
    }
    Timer { id: closeTimer; interval: 1100; onTriggered: root.close() }
    onClosing: (close) => {
        if (Tags.busy) {
            close.accepted = false
            root.message = qsTr("Saving… it finishes in a moment.")
        }
    }

    // (only while it is the window in use: see SettingsWindow)
    Shortcut { sequences: ["Esc"]; enabled: root.visible && root.active; onActivated: if (!Tags.busy) root.close() }
    Shortcut { sequences: ["Ctrl+Return", "Ctrl+Enter", "Ctrl+S"]; onActivated: if (root.changed && !Tags.busy) root.save() }

    // opening: the content settles in
    onVisibleChanged: if (visible) enter.restart()
    ParallelAnimation {
        id: enter
        NumberAnimation { target: root.contentItem; property: "opacity"; from: 0; to: 1; duration: 180; easing.type: Easing.OutQuad }
        NumberAnimation { target: root.contentItem; property: "scale"; from: 0.985; to: 1; duration: 300; easing.type: Easing.OutCubic }
    }

    component FieldLabel: Label {
        font.pixelSize: Theme.dp(11)
        font.weight: Font.Medium
        color: Theme.secondary
    }

    // a labelled text field of the form
    component Field: ColumnLayout {
        id: field
        property string key
        property string label
        property bool multiline: false
        property bool numeric: false
        spacing: Theme.dp(5)
        Layout.fillWidth: true
        Layout.preferredWidth: Theme.dp(100) // the columns share the width evenly
        FieldLabel { text: field.label }
        SoftRect {
            Layout.fillWidth: true
            implicitHeight: field.multiline ? Theme.dp(72) : Theme.dp(32)
            radius: Theme.dp(8)
            color: Theme.field
            border.width: input.activeFocus ? Theme.dp(2) : 1
            border.color: input.activeFocus ? Theme.accent : Theme.separator
            Behavior on border.color { ColorAnimation { duration: 120 } }
            Flickable {
                id: flick
                anchors.fill: parent
                anchors.margins: Theme.dp(8)
                anchors.leftMargin: Theme.dp(10)
                anchors.rightMargin: Theme.dp(10)
                contentWidth: width
                contentHeight: input.implicitHeight
                clip: true
                interactive: field.multiline && contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                TextEdit {
                    id: input
                    width: flick.width
                    height: Math.max(flick.height, implicitHeight)
                    verticalAlignment: field.multiline ? TextEdit.AlignTop : TextEdit.AlignVCenter
                    wrapMode: field.multiline ? TextEdit.Wrap : TextEdit.NoWrap
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.dp(13)
                    color: Theme.text
                    selectByMouse: true
                    selectionColor: Theme.accentFill
                    selectedTextColor: Theme.textOn(Theme.accentFill)
                    inputMethodHints: field.numeric ? Qt.ImhDigitsOnly : Qt.ImhNone
                    text: root.fields[field.key] || ""
                    onTextChanged: if (text !== (root.fields[field.key] || "")) root.setField(field.key, field.multiline ? text : text.replace(/\n/g, " "))
                    Keys.onReturnPressed: (event) => { if (!field.multiline) event.accepted = true; else event.accepted = false }
                    Keys.onTabPressed: (event) => { nextItemInFocusChain(true).forceActiveFocus(); event.accepted = true }
                    Label {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: input.text.length === 0 && !input.activeFocus
                        text: root.mixed[field.key] ? qsTr("Mixed") : ""
                        color: Theme.secondary
                        font.italic: true
                    }
                }
            }
        }
    }

    // ---- layout ----
    DragArea {
        window: root
        anchors { top: parent.top; left: parent.left; right: parent.right }
        height: Theme.dp(44)
    }
    ResizeHandles { window: root; z: 100 }

    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // title bar
        Item {
            Layout.fillWidth: true
            implicitHeight: Theme.dp(48)
            Label {
                anchors.left: parent.left
                // (macOS: beside the traffic lights)
                anchors.leftMargin: Platform.mac ? 84 : Theme.dp(24)
                anchors.verticalCenter: parent.verticalCenter
                text: root.many ? qsTr("Get Info · %n items", "", root.urls.length) : qsTr("Get Info")
                font.pixelSize: Theme.dp(15)
                font.weight: Font.Bold
            }
            ToolButton {
                anchors.right: parent.right
                anchors.rightMargin: Theme.dp(14)
                anchors.verticalCenter: parent.verticalCenter
                implicitWidth: Theme.dp(32)
                implicitHeight: Theme.dp(28)
                radius: Theme.dp(7)
                iconText: Icons.window_close
                iconSize: Theme.dp(14)
                iconColor: Theme.secondary
                description: qsTr("Close")
                enabled: !Tags.busy
                visible: !Platform.mac  // (macOS: the traffic lights)
                onClicked: root.close()
            }
        }

        Flickable {
            id: body
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            contentHeight: form.implicitHeight + Theme.dp(24)
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: form
                x: Theme.dp(24)
                width: body.width - 2 * x
                spacing: Theme.dp(18)

                // cover and names
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.dp(4)
                    spacing: Theme.dp(18)

                    ColumnLayout {
                        spacing: Theme.dp(8)
                        Layout.alignment: Qt.AlignTop
                        Item {
                            id: coverBox
                            readonly property real ratio: root.kind === "video" && !root.info.hasCover && root.cover === "" ? 16 / 9 : 1
                            Layout.preferredWidth: Theme.dp(140)
                            Layout.preferredHeight: Math.round(Theme.dp(140) / ratio)
                            Squircle {
                                anchors.fill: parent
                                cornerRadius: Theme.dp(12)
                                fill: Theme.tile
                            }
                            IconLabel {
                                anchors.centerIn: parent
                                visible: art.status !== Image.Ready
                                text: root.kind === "video" ? Icons.topbar_video : Icons.topbar_music
                                font.pixelSize: Theme.dp(34)
                                color: Theme.secondary
                            }
                            RoundedImage {
                                id: art
                                anchors.fill: parent
                                radius: Theme.dp(12)
                                visible: status === Image.Ready
                                source: root.cover === "remove" ? ""
                                        : root.cover !== "" ? root.cover
                                        : (root.urls.length > 0 ? Theme.thumbnail(root.urls[0]) : "")
                            }
                            // drop an image on it
                            DropArea {
                                id: coverDrop
                                anchors.fill: parent
                                onDropped: (drop) => {
                                    if (drop.hasUrls && /\.(jpe?g|png|webp|bmp|gif)$/i.test(drop.urls[0].toString()))
                                        root.cover = drop.urls[0].toString()
                                }
                            }
                            SoftRect {
                                anchors.fill: parent
                                radius: Theme.dp(12)
                                color: "transparent"
                                border.width: Theme.dp(2)
                                border.color: Theme.accent
                                visible: coverDrop.containsDrag
                            }
                        }
                        RowLayout {
                            Layout.preferredWidth: coverBox.width
                            spacing: Theme.dp(6)
                            PillButton {
                                Layout.fillWidth: true
                                implicitHeight: Theme.dp(28)
                                text: root.info.hasCover || root.cover !== "" ? qsTr("Change…") : qsTr("Add Cover…")
                                onClicked: {
                                    const u = Tags.pickImage()
                                    if (u.toString().length > 0)
                                        root.cover = u.toString()
                                }
                            }
                            PillButton {
                                visible: (root.info.hasCover && root.cover !== "remove") || (root.cover !== "" && root.cover !== "remove")
                                implicitHeight: Theme.dp(28)
                                implicitWidth: Theme.dp(34)
                                iconText: Icons.close
                                text: ""
                                onClicked: root.cover = root.info.hasCover ? "remove" : ""
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: Theme.dp(4)
                        Label {
                            Layout.fillWidth: true
                            text: root.many ? qsTr("%n items", "", root.urls.length)
                                            : (root.fields.title || root.info.fileName || "")
                            font.pixelSize: Theme.dp(20)
                            font.weight: Font.Bold
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                        }
                        Label {
                            Layout.fillWidth: true
                            text: root.kind === "video"
                                  ? [root.fields.show || "", root.fields.season_number ? qsTr("Season %1").arg(root.fields.season_number) : "",
                                     root.fields.episode_sort ? qsTr("Episode %1").arg(root.fields.episode_sort) : ""].filter(s => s).join(" · ")
                                  : [root.fields.artist || "", root.fields.album || ""].filter(s => s).join(" — ")
                            color: Theme.secondary
                            font.pixelSize: Theme.dp(14)
                            visible: text.length > 0
                        }
                        Label {
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.dp(6)
                            text: root.many ? "" : [root.info.format || "", root.info.duration ? Theme.formatTime(root.info.duration) : "",
                                                    root.info.size ? Theme.formatSize(root.info.size) : ""].filter(s => s).join(" · ")
                            color: Theme.secondary
                            font.pixelSize: Theme.dp(12)
                            visible: text.length > 0
                        }
                        Label {
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.dp(10)
                            text: !root.info.writable ? qsTr("This format cannot hold these details: Aris keeps them in its library.")
                                  : root.kind === "video" ? qsTr("Saved into the file and into Aris's library, which names videos after their files otherwise.")
                                  : !root.info.coverInFile ? qsTr("Saved into the file. The cover stays in Aris's library: this format has no room for one.")
                                  : qsTr("Saved into the file, so other apps and devices show it too. The original goes to the Recycle Bin.")
                            color: Theme.secondary
                            font.pixelSize: Theme.dp(12)
                            wrapMode: Text.Wrap
                        }
                    }
                }

                Rectangle { Layout.fillWidth: true; height: 1; color: Theme.separator }

                // details
                GridLayout {
                    id: grid
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: Theme.dp(14)
                    rowSpacing: Theme.dp(14)
                    visible: root.kind === "audio"

                    Field { key: "title"; label: qsTr("Title"); Layout.columnSpan: 2; visible: !root.many }
                    Field { key: "artist"; label: qsTr("Artist") }
                    Field { key: "album_artist"; label: qsTr("Album Artist") }
                    Field { key: "album"; label: qsTr("Album"); Layout.columnSpan: 2 }
                    Field { key: "genre"; label: qsTr("Genre") }
                    Field { key: "date"; label: qsTr("Year"); numeric: true }
                    Field { key: "track"; label: qsTr("Track"); numeric: true; visible: !root.many }
                    Field { key: "disc"; label: qsTr("Disc"); numeric: true }
                    Field { key: "composer"; label: qsTr("Composer"); Layout.columnSpan: root.many ? 1 : 2 }
                    Field { key: "comment"; label: qsTr("Comments"); Layout.columnSpan: 2; multiline: true }
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    columnSpacing: Theme.dp(14)
                    rowSpacing: Theme.dp(14)
                    visible: root.kind === "video"

                    Field { key: "title"; label: qsTr("Title"); Layout.columnSpan: 2; visible: !root.many }
                    Field { key: "show"; label: qsTr("Show", "the series an episode belongs to"); Layout.columnSpan: 2 }
                    Field { key: "season_number"; label: qsTr("Season"); numeric: true }
                    Field { key: "episode_sort"; label: qsTr("Episode"); numeric: true; visible: !root.many }
                    Field { key: "date"; label: qsTr("Year"); numeric: true }
                    Field { key: "genre"; label: qsTr("Genre") }
                    Field { key: "artist"; label: qsTr("Director or Studio"); Layout.columnSpan: 2 }
                    Field { key: "description"; label: qsTr("Description"); Layout.columnSpan: 2; multiline: true }
                }

                // the other tags of the file
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(8)
                    visible: !root.many && root.info.writable === true
                    readonly property var others: (root.info.others || []).filter(o => root.removedKeys.indexOf(o.key) < 0)
                    FieldLabel { text: qsTr("OTHER TAGS"); visible: parent.others.length > 0 }
                    Repeater {
                        model: parent.others
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.dp(10)
                            opacity: root.clearOthers ? 0.4 : 1
                            Label {
                                Layout.preferredWidth: Theme.dp(140)
                                text: modelData.key
                                color: Theme.secondary
                                font.pixelSize: Theme.dp(12)
                            }
                            Label {
                                Layout.fillWidth: true
                                text: modelData.value
                                font.pixelSize: Theme.dp(12)
                                maximumLineCount: 1
                            }
                            ToolButton {
                                size: Theme.dp(24)
                                radius: size / 2
                                iconText: Icons.close
                                iconSize: Theme.dp(12)
                                iconColor: Theme.secondary
                                description: qsTr("Remove this tag")
                                onClicked: root.removedKeys = root.removedKeys.concat([modelData.key])
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: root.info.writable === true
                    spacing: Theme.dp(12)
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(2)
                        Label { text: qsTr("Remove every other tag") }
                        Label {
                            Layout.fillWidth: true
                            text: qsTr("Only the details above stay: comments, encoder names, ratings and the like go.")
                            color: Theme.secondary
                            font.pixelSize: Theme.dp(12)
                            wrapMode: Text.Wrap
                        }
                    }
                    T.Switch {
                        id: clearSwitch
                        checked: root.clearOthers
                        onToggled: root.clearOthers = checked
                        implicitWidth: Theme.dp(42)
                        implicitHeight: Theme.dp(26)
                        indicator: SoftRect {
                            anchors.fill: parent
                            radius: Theme.pill(height)
                            color: clearSwitch.checked ? Theme.accentSurface : Theme.off
                            Behavior on color { ColorAnimation { duration: 150 } }
                            SoftRect {
                                x: clearSwitch.checked ? parent.width - width - Theme.dp(2) : Theme.dp(2)
                                anchors.verticalCenter: parent.verticalCenter
                                width: parent.height - Theme.dp(4); height: width; radius: Theme.disc(width)
                                color: "white"
                                Behavior on x { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                            }
                        }
                    }
                }
            }
        }

        // footer
        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.separator }
        RowLayout {
            Layout.fillWidth: true
            Layout.margins: Theme.dp(16)
            Layout.leftMargin: Theme.dp(24)
            spacing: Theme.dp(10)

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(6)
                Label {
                    Layout.fillWidth: true
                    visible: text.length > 0
                    text: Tags.busy ? (root.many ? qsTr("Saving… %1 %").arg(Math.round(Tags.progress * 100)) : qsTr("Saving…")) : root.message
                    color: root.failed ? "#E5484D" : Theme.secondary
                    font.pixelSize: Theme.dp(12)
                    wrapMode: Text.Wrap
                }
                Rectangle {
                    Layout.fillWidth: true
                    visible: Tags.busy
                    height: Theme.dp(4)
                    radius: height / 2
                    color: Theme.track
                    Rectangle {
                        width: parent.width * Tags.progress
                        height: parent.height
                        radius: height / 2
                        color: Theme.accent
                        Behavior on width { NumberAnimation { duration: 200 } }
                    }
                }
            }
            PillButton {
                text: Tags.busy ? qsTr("Stop") : qsTr("Cancel")
                onClicked: Tags.busy ? Tags.cancel() : root.close()
            }
            PillButton {
                accent: true
                text: qsTr("Save")
                enabled: root.changed && !Tags.busy
                opacity: enabled ? 1 : 0.5
                onClicked: root.save()
            }
        }
    }
}
