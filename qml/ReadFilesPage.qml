// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Leer — your own comics (the folders read from, the files opened:
// .cbz archives and folders of pictures, no add-on needed) and the chapters
// downloaded to read offline
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Flickable {
    id: root
    property real bottomInset: 0
    signal navigateTo(string page)
    signal settingsRequested(int page)

    clip: true
    boundsBehavior: Flickable.StopAtBounds
    contentWidth: width
    contentHeight: column.implicitHeight + bottomInset + Theme.dp(72)
    function toTop() { contentY = 0 }

    readonly property var sec: Theme.section("read")
    readonly property var works: Reader.localWorks
    readonly property var folders: Reader.folders
    readonly property var downloads: Reader.downloads
    readonly property var active: downloads.filter(d => d.state !== "done")
    readonly property var done: downloads.filter(d => d.state === "done")
    // the works of each folder (and of the files opened one by one)
    readonly property var groups: {
        const out = folders.map(f => ({ title: f, path: f, works: works.filter(w => w.root === f) }))
        const loose = works.filter(w => w.kind === "file")
        if (loose.length > 0)
            out.push({ title: qsTr("Opened One by One"), path: "", works: loose })
        return out
    }
    function size(bytes) {
        return bytes > 1e9 ? (bytes / 1e9).toFixed(1) + " GB" : Math.max(1, Math.round(bytes / 1e6)) + " MB"
    }
    function progressOf(w) {
        const chapters = w.chapters || []
        if (chapters.length === 0)
            return 0
        const read = Reader.readMap(w.key)
        return chapters.filter(c => read[c.id]).length / chapters.length
    }
    property int revision: 0
    Connections {
        target: Reader
        function onShelfChanged() { root.revision++ }
    }

    // a file or folder dropped on the page: read
    DropArea {
        anchors.fill: parent
        onDropped: (drop) => {
            for (const u of drop.urls) {
                const key = Reader.openPath(decodeURIComponent(String(u).replace(/^file:\/\/(?=\/)|^file:\/\/\/(?=[A-Za-z]:)/, "")))
                if (key) {
                    root.navigateTo("rwork|" + key)
                    return
                }
            }
        }
    }

    ColumnLayout {
        id: column
        x: Theme.pageMargin
        width: root.width - 2 * Theme.pageMargin
        spacing: Theme.dp(26)

        LibraryTitle {
            Layout.fillWidth: true
            title: qsTr("Your Files")
            showScan: false
            showPlus: false
            windowKind: "none"
            detail: Reader.scanning ? qsTr("Looking through your folders…")
                    : ((root.works.length) === 1 ? qsTr("1 work") : qsTr("%n works", "", root.works.length)) + " · " + ((root.folders.length) === 1 ? qsTr("1 folder") : qsTr("%n folders", "", root.folders.length))
                      + (root.done.length > 0 ? " · " + qsTr("%1 downloaded").arg(root.size(Reader.downloadedBytes)) : "")
            Row {
                spacing: Theme.dp(10)
                PillButton {
                    accent: true
                    text: qsTr("Open a File…")
                    onClicked: {
                        const key = Reader.chooseFile()
                        if (key)
                            root.navigateTo("rwork|" + key)
                    }
                }
                PillButton {
                    text: qsTr("Add a Folder…")
                    onClicked: Reader.chooseFolder()
                }
                PillButton {
                    visible: root.folders.length > 0
                    text: qsTr("Look Again")
                    onClicked: Reader.rescan()
                }
            }
        }

        Label {
            visible: root.works.length === 0 && !Reader.scanning
            Layout.fillWidth: true
            Layout.maximumWidth: Theme.dp(680)
            wrapMode: Text.Wrap
            text: qsTr("Add a folder with your comics, or drop a .cbz file here. Each archive, and each folder of pictures, is a work: the archives or the folders inside it are its chapters.")
            font.pixelSize: Theme.dp(15)
            color: Theme.inkSoft
        }

        // ---- the folders ----
        Repeater {
            model: root.groups
            delegate: SoftRect {
                id: group
                required property var modelData
                Layout.fillWidth: true
                implicitHeight: groupColumn.implicitHeight + Theme.dp(40)
                radius: Theme.dp(22)
                color: Theme.alpha(root.sec.fill, 0.28)
                ColumnLayout {
                    id: groupColumn
                    x: Theme.dp(20)
                    y: Theme.dp(20)
                    width: parent.width - Theme.dp(40)
                    spacing: Theme.dp(14)
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.dp(10)
                        IconLabel {
                            text: Icons.folder
                            font.pixelSize: Theme.dp(17)
                            color: root.sec.deep
                        }
                        Label {
                            Layout.fillWidth: true
                            text: group.modelData.title
                            elide: Text.ElideMiddle
                            font.pixelSize: Theme.dp(15)
                            font.weight: Font.ExtraBold
                            color: Theme.ink
                        }
                        Label {
                            text: ((group.modelData.works.length) === 1 ? qsTr("1 work") : qsTr("%n works", "", group.modelData.works.length))
                            font.pixelSize: Theme.dp(12.5)
                            color: Theme.inkSoft
                        }
                        ToolButton {
                            visible: group.modelData.path !== ""
                            size: Theme.dp(34)
                            radius: size / 2
                            iconText: Icons.close
                            iconSize: Theme.dp(13)
                            description: qsTr("Stop Reading From This Folder")
                            onClicked: Reader.removeFolder(group.modelData.path)
                        }
                    }
                    Flow {
                        Layout.fillWidth: true
                        spacing: Theme.dp(20)
                        Repeater {
                            model: group.modelData.works
                            delegate: Column {
                                required property var modelData
                                width: Theme.dp(112)
                                spacing: Theme.dp(8)
                                ReadTomo {
                                    width: parent.width
                                    height: Math.round(width * 1.5)
                                    work: modelData
                                    progress: { root.revision; return root.progressOf(modelData) || -1 }
                                    fresh: 0
                                    onClicked: root.navigateTo("rwork|" + modelData.key)
                                }
                                Label {
                                    width: parent.width
                                    text: modelData.name
                                    elide: Text.ElideRight
                                    font.pixelSize: Theme.dp(13)
                                    font.weight: Font.Bold
                                    color: Theme.ink
                                }
                                Label {
                                    width: parent.width
                                    text: modelData.chapters.length === 1 ? qsTr("1 part") : qsTr("%n parts", "", modelData.chapters.length)
                                    font.pixelSize: Theme.dp(12)
                                    color: Theme.inkSoft
                                }
                            }
                        }
                    }
                }
            }
        }

        // ---- offline ----
        ColumnLayout {
            visible: root.downloads.length > 0
            Layout.fillWidth: true
            spacing: Theme.dp(6)
            RowLayout {
                Layout.fillWidth: true
                Label {
                    text: qsTr("Downloads")
                    font.pixelSize: Theme.dp(20)
                    font.weight: Font.ExtraBold
                    color: Theme.ink
                }
                Item { Layout.fillWidth: true }
                Label {
                    text: root.size(Reader.downloadedBytes)
                    font.pixelSize: Theme.dp(13)
                    color: Theme.inkSoft
                }
            }
            Label {
                Layout.fillWidth: true
                text: qsTr("What is downloaded is read without a connection, and without asking its add-on.")
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(13)
                color: Theme.inkSoft
            }
            Repeater {
                model: root.downloads
                delegate: SoftRect {
                    required property var modelData
                    required property int index
                    readonly property bool working: modelData.state === "loading" || modelData.state === "queued"
                    Layout.fillWidth: true
                    implicitHeight: Theme.dp(working ? 64 : 50)
                    radius: Theme.dp(14)
                    color: working ? Theme.alpha(Theme.sections.lists.fill, 0.5) : index % 2 === 0 ? Theme.alpha(root.sec.fill, 0.18) : "transparent"
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.dp(14)
                        anchors.rightMargin: Theme.dp(8)
                        spacing: Theme.dp(12)
                        Column {
                            Layout.fillWidth: true
                            spacing: Theme.dp(5)
                            Label {
                                width: parent.width
                                text: "<b>" + modelData.name + "</b> · " + modelData.title
                                textFormat: Text.StyledText
                                elide: Text.ElideRight
                                font.pixelSize: Theme.dp(14)
                                color: Theme.ink
                            }
                            Rectangle {
                                visible: parent.parent.parent.working
                                width: parent.width
                                height: Theme.dp(5)
                                radius: height / 2
                                color: Theme.alpha(Theme.sections.lists.deep, 0.15)
                                Rectangle {
                                    width: parent.width * (modelData.total > 0 ? modelData.done / modelData.total : 0)
                                    height: parent.height
                                    radius: height / 2
                                    color: Theme.sections.lists.deep
                                }
                            }
                        }
                        Label {
                            text: modelData.state === "failed" ? (modelData.error || qsTr("It could not be downloaded"))
                                  : modelData.state === "queued" ? qsTr("Waiting")
                                  : modelData.state === "loading" ? (modelData.total > 0 ? qsTr("%1 of %2 pages").arg(modelData.done).arg(modelData.total) : qsTr("Asking for its pages…"))
                                  : root.size(modelData.bytes)
                            font.pixelSize: Theme.dp(12.5)
                            color: modelData.state === "failed" ? Theme.sections.video.deep : Theme.inkSoft
                        }
                        PillButton {
                            implicitHeight: Theme.dp(34)
                            text: parent.parent.working ? qsTr("Cancel") : modelData.state === "failed" ? qsTr("Remove") : qsTr("Delete")
                            onClicked: {
                                if (parent.parent.working || modelData.state === "failed")
                                    Reader.cancelDownload(modelData.key, modelData.chapterId)
                                else
                                    Reader.removeDownload(modelData.key, modelData.chapterId)
                            }
                        }
                    }
                }
            }
        }
    }
}
