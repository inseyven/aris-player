// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: the cast and crew as a film's end titles — on black, the part on one
// side and the name on the other, centered; in two or three columns when the
// page is wide and the list long
import QtQuick
import QtQuick.Layouts
import VISIV.Core

SoftRect {
    id: root
    property string title: ""
    // [{role, name}]
    property var lines: []
    // (a long list: the first ones, and the rest on asking)
    property int shown: 18
    // the names open the person
    property bool linked: false
    signal person(string name)

    readonly property var visibleLines: lines.slice(0, shown)
    readonly property real inner: width - Theme.dp(48)
    readonly property real gap: Theme.dp(56)
    readonly property int columns: Math.max(1, Math.min(3, Math.floor((inner + gap) / (Theme.dp(400) + gap)),
                                                        Math.ceil(visibleLines.length / 4)))
    readonly property real columnWidth: Math.min(Theme.dp(620), (inner - gap * (columns - 1)) / columns)
    // down each column, then across (a column that starts within a part
    // says it again)
    readonly property var groups: {
        const out = [], per = Math.ceil(visibleLines.length / columns)
        let last = ""
        for (let c = 0; c < columns; ++c) {
            const part = visibleLines.slice(c * per, (c + 1) * per).map((l, i) => {
                const role = l.role || (i === 0 ? last : "")
                if (l.role)
                    last = l.role
                return { role: role, name: l.name }
            })
            if (part.length > 0)
                out.push(part)
        }
        return out
    }

    implicitHeight: column.implicitHeight + Theme.dp(76)
    radius: Theme.dp(24)
    color: "#15111C"

    ColumnLayout {
        id: column
        anchors.horizontalCenter: parent.horizontalCenter
        y: Theme.dp(36)
        width: root.inner
        spacing: Theme.dp(22)
        Label {
            visible: text.length > 0
            Layout.alignment: Qt.AlignHCenter
            text: root.title.toUpperCase()
            font.family: Theme.cineFamily
            font.weight: Font.DemiBold
            font.pixelSize: Theme.dp(14)
            font.letterSpacing: Theme.dp(5)
            color: "#9C93AE"
            Accessible.role: Accessible.Heading
        }
        Row {
            Layout.alignment: Qt.AlignHCenter
            spacing: root.gap
            Repeater {
                model: root.groups
                delegate: GridLayout {
                    id: group
                    required property var modelData
                    width: root.columnWidth
                    columns: 2
                    columnSpacing: Theme.dp(28)
                    rowSpacing: Theme.dp(10)
                    // (each line two cells: its part, its name)
                    Repeater {
                        model: {
                            const out = []
                            for (const l of group.modelData)
                                out.push({ text: String(l.role || "").toUpperCase(), role: true }, { text: l.name || "", role: false })
                            return out
                        }
                        delegate: Label {
                            id: cell
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            font.underline: nameHover.hovered
                            HoverHandler {
                                id: nameHover
                                enabled: root.linked && !cell.modelData.role && cell.modelData.text.length > 0
                                cursorShape: Qt.PointingHandCursor
                            }
                            TapHandler {
                                enabled: root.linked && !cell.modelData.role && cell.modelData.text.length > 0
                                onTapped: root.person(cell.modelData.text)
                            }
                            text: modelData.text
                            horizontalAlignment: modelData.role ? Text.AlignRight : Text.AlignLeft
                            elide: modelData.role ? Text.ElideLeft : Text.ElideRight
                            font.family: modelData.role ? Theme.cineFamily : Theme.fontFamily
                            font.weight: modelData.role ? Font.Medium : Font.Bold
                            font.pixelSize: modelData.role ? Theme.dp(14) : Theme.dp(16)
                            font.letterSpacing: modelData.role ? Theme.dp(2) : 0
                            color: modelData.role ? "#9C93AE" : "#F3EDFA"
                        }
                    }
                }
            }
        }
        PillButton {
            visible: root.lines.length > root.shown
            Layout.alignment: Qt.AlignHCenter
            text: qsTr("Show %n more", "", root.lines.length - root.shown)
            onClicked: root.shown = root.lines.length
        }
    }
}
