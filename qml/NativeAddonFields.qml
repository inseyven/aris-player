// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the fields one of ARIS's own add-ons asks for in its manifest (an
// address, a word, a choice, on or off, a file), each kept as it is left —
// in its settings note, and on its page in Add-ons
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

ColumnLayout {
    id: root
    property string addonId: ""
    property var sec: Theme.sections.addons
    // words its page filled in (a guide's address, say)
    property var fill: ({})
    property string fileError: ""
    readonly property var pkg: NativeAddons.packages.find(p => p.id === addonId) || null
    readonly property int count: fields.count
    spacing: Theme.dp(10)
    // the field being typed in, and what the add-on filled in: kept
    function keepAll() {
        for (let i = 0; i < fields.count; ++i)
            if (fields.itemAt(i))
                fields.itemAt(i).keep()
    }

    Repeater {
        id: fields
        model: root.pkg ? root.pkg.settings : []
        delegate: ColumnLayout {
            id: field
            required property var modelData
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(6)
            spacing: Theme.dp(6)
            readonly property bool textual: ["text", "url", "password"].indexOf(modelData.type) >= 0
            readonly property bool filled: textual && typeof root.fill[modelData.key] === "string"
            readonly property var file: modelData.type === "file" && modelData.value && modelData.value.name ? modelData.value : null
            function keep() { if (field.textual) input.keep() }
            Label {
                Layout.fillWidth: true
                text: field.modelData.title || field.modelData.key
                font.pixelSize: Theme.dp(14.5)
                font.weight: Font.Bold
                color: Theme.ink
                wrapMode: Text.Wrap
            }
            Label {
                visible: text.length > 0
                Layout.fillWidth: true
                text: field.modelData.description || ""
                font.pixelSize: Theme.dp(12.5)
                color: Theme.inkSoft
                wrapMode: Text.Wrap
            }
            // a word or an address: kept when it is left (or Enter)
            SoftRect {
                visible: field.textual
                Layout.fillWidth: true
                implicitHeight: Theme.dp(46)
                radius: Theme.dp(23)
                color: Theme.alpha(root.sec.soft, 0.6)
                border.width: input.activeFocus ? Theme.dp(2) : Math.max(1, Theme.dp(1.5))
                border.color: input.activeFocus ? root.sec.deep : Theme.alpha(Theme.ink, 0.16)
                TextInput {
                    id: input
                    anchors.fill: parent
                    anchors.leftMargin: Theme.dp(18)
                    anchors.rightMargin: Theme.dp(18)
                    verticalAlignment: TextInput.AlignVCenter
                    clip: true
                    text: field.filled ? root.fill[field.modelData.key]
                                       : field.modelData.value !== undefined && field.modelData.value !== null ? String(field.modelData.value) : ""
                    echoMode: field.modelData.type === "password" ? TextInput.Password : TextInput.Normal
                    inputMethodHints: field.modelData.type === "url" ? Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase : Qt.ImhNone
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.dp(14.5)
                    color: Theme.ink
                    selectionColor: Theme.alpha(root.sec.fill, 0.9)
                    selectedTextColor: Theme.ink
                    selectByMouse: true
                    Accessible.role: Accessible.EditableText
                    Accessible.name: field.modelData.title
                    function keep() {
                        if (text !== String(field.modelData.value || ""))
                            NativeAddons.setSetting(root.addonId, field.modelData.key, text.trim())
                    }
                    onEditingFinished: keep()
                    Label {
                        anchors.fill: parent
                        verticalAlignment: Text.AlignVCenter
                        visible: input.text.length === 0
                        text: field.modelData.placeholder || ""
                        elide: Text.ElideRight
                        color: Theme.inkSoft
                        font.pixelSize: Theme.dp(14.5)
                    }
                }
            }
            Label {
                visible: field.filled && input.text !== String(field.modelData.value || "")
                Layout.fillWidth: true
                text: qsTr("Filled in by the add-on: kept when you press Done.")
                font.pixelSize: Theme.dp(12.5)
                font.weight: Font.DemiBold
                color: root.sec.deep
                wrapMode: Text.Wrap
            }
            // the user's TMDB key, the same as in Settings (Aris's own add-ons')
            Loader {
                active: field.modelData.type === "tmdb" && !!root.pkg && root.pkg.builtIn
                visible: active
                Layout.fillWidth: true
                sourceComponent: Component { TmdbKey { sec: root.sec } }
            }
            // a file: copied in when it is chosen (its name, its size, when)
            RowLayout {
                visible: field.modelData.type === "file"
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                SoftRect {
                    Layout.fillWidth: true
                    implicitHeight: Theme.dp(46)
                    radius: Theme.dp(23)
                    color: Theme.alpha(root.sec.soft, 0.6)
                    border.width: Math.max(1, Theme.dp(1.5))
                    border.color: Theme.alpha(Theme.ink, 0.16)
                    Label {
                        x: Theme.dp(18)
                        width: parent.width - Theme.dp(36)
                        anchors.verticalCenter: parent.verticalCenter
                        elide: Text.ElideMiddle
                        font.pixelSize: Theme.dp(14.5)
                        color: field.file ? Theme.ink : Theme.inkSoft
                        text: field.file
                              ? field.file.name + "  ·  " + Theme.formatSize(field.file.size) + "  ·  "
                                + new Date(field.file.at).toLocaleDateString(Qt.locale(Language.current), "d MMM")
                              : qsTr("No file yet")
                    }
                }
                NoteChip {
                    text: field.file ? qsTr("Another…") : qsTr("Choose…")
                    Accessible.name: field.modelData.title + ": " + text
                    onClicked: root.fileError = NativeAddons.chooseFile(root.addonId, field.modelData.key)
                }
                NoteChip {
                    visible: !!field.file
                    text: qsTr("Remove")
                    Accessible.name: field.modelData.title + ": " + text
                    onClicked: { root.fileError = ""; NativeAddons.removeFile(root.addonId, field.modelData.key) }
                }
            }
            Label {
                visible: field.modelData.type === "file" && root.fileError.length > 0
                Layout.fillWidth: true
                text: root.fileError
                font.pixelSize: Theme.dp(12.5)
                font.weight: Font.DemiBold
                color: root.sec.deep
                wrapMode: Text.Wrap
            }
            // on or off
            T.AbstractButton {
                id: toggle
                visible: field.modelData.type === "toggle"
                implicitWidth: Theme.dp(44)
                implicitHeight: Theme.dp(26)
                checkable: true
                checked: !!field.modelData.value
                hoverEnabled: true
                focusPolicy: Qt.TabFocus
                Accessible.role: Accessible.CheckBox
                Accessible.name: field.modelData.title
                Accessible.checked: checked
                onToggled: NativeAddons.setSetting(root.addonId, field.modelData.key, checked)
                background: SoftRect {
                    radius: Theme.pill(height)
                    color: toggle.checked ? Theme.ink : Theme.alpha(Theme.ink, 0.18)
                    border.width: toggle.visualFocus ? Theme.dp(2) : 0
                    border.color: root.sec.deep
                    SoftRect {
                        width: parent.height - Theme.dp(6)
                        height: width
                        radius: Theme.disc(width)
                        y: Theme.dp(3)
                        x: toggle.checked ? parent.width - width - Theme.dp(3) : Theme.dp(3)
                        Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
                        color: toggle.checked ? Theme.paper : Theme.notePaper
                    }
                }
            }
            // one of its choices
            Flow {
                visible: field.modelData.type === "choice"
                Layout.fillWidth: true
                spacing: Theme.dp(6)
                Repeater {
                    model: field.modelData.options || []
                    delegate: NoteChip {
                        required property var modelData
                        text: modelData.title || String(modelData.value)
                        selected: field.modelData.value === modelData.value
                        Accessible.role: Accessible.RadioButton
                        onClicked: NativeAddons.setSetting(root.addonId, field.modelData.key, modelData.value)
                    }
                }
            }
        }
    }
}
