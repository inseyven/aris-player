// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// what is new this week on the add-ons, at the top of Discover — one
// of them big, with its picture, and the posters of the rest beside it
import QtQuick
import QtQuick.Layouts
import VISIV.Core

ColumnLayout {
    id: week
    // Home's page (it knows what is new, and opens it)
    property var page
    readonly property var list: page && page.weekList ? page.weekList : []
    readonly property int fresh: page && page.slides ? page.slides.length : 0
    readonly property var first: list[0] || null
    readonly property real gap: Theme.dp(20)
    readonly property real tall: Theme.dp(236)
    visible: list.length > 0
    spacing: Theme.dp(16)
    function lineOf(m) {
        return m ? [m.type === "series" ? qsTr("Series") : qsTr("Film"), m.year, (m.genres || [])[0] || ""].filter(t => t).join(" · ") : ""
    }
    Label {
        text: week.fresh === 0 ? qsTr("Picked from Your Add-ons") : week.fresh < week.list.length && big.shown >= week.fresh
              ? qsTr("New This Week, and More from Your Add-ons") : qsTr("New this week")
        font.family: Theme.displayFamily
        font.weight: Font.Bold
        font.pixelSize: Theme.dp(22)
        font.letterSpacing: -0.02 * Theme.dp(22)
        color: Theme.ink
        Accessible.role: Accessible.Heading
    }
    Item {
        Layout.fillWidth: true
        implicitHeight: week.tall
        BigCard {
            id: big
            // (as many posters as fit; what is left over, this one's)
            readonly property real least: Math.min(parent.width, Theme.dp(parent.width > Theme.dp(1500) ? 480 : 400))
            readonly property int shown: Math.min(week.list.length - 1, Math.max(0, Math.floor((parent.width - least) / (others.cell + week.gap))))
            width: Math.max(least, Math.min(Theme.dp(parent.width > Theme.dp(1500) ? 760 : 520), parent.width - shown * (others.cell + week.gap)))
            height: week.tall
            pal: Theme.sections.lists
            image: week.first ? week.first.background || week.first.poster : ""
            spares: week.first ? [week.first.poster] : []
            kicker: week.first ? [week.fresh === 0 ? "" : week.page.ago(week.page.dateMs(week.first.released), true), week.page.addonName(week.first.addonUrl)].filter(t => t).join(" · ") : ""
            title: week.first ? week.first.name : ""
            line: week.lineOf(week.first)
            playText: qsTr("Details")
            onPlay: week.page.openItem(week.first)
            onClicked: week.page.openItem(week.first)
        }
        Row {
            id: others
            x: big.width + week.gap
            spacing: week.gap
            readonly property real cell: Math.round((week.tall - Theme.dp(44)) / 1.5)
            Repeater {
                model: week.list.slice(1, 1 + big.shown)
                delegate: Poster {
                    required property var modelData
                    required property int index
                    width: others.cell
                    place: index
                    title: modelData.name
                    subtitle: week.lineOf(modelData)
                    image: modelData.poster || modelData.background
                    taped: index + 1 < week.fresh
                    tapeText: week.page.ago(week.page.dateMs(modelData.released), true)
                    onClicked: week.page.openItem(modelData)
                }
            }
        }
    }
}
