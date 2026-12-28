// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS Estrenos' notes: a checkout under way in the browser (and what came
// of it), a code typed in, purchases found again, and the links that add an
// add-on or link Studio, confirmed first.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import VISIV.Core

Item {
    id: root
    // (the window's message line)
    signal message(string text)
    // play the film just bought
    signal playNow(string addonUrl, string film, var item)
    // a film's page, or Studio
    signal openFilm(string addonUrl, string film)
    signal openStudio()

    readonly property var sec: Theme.sections.video
    readonly property var co: Estrenos.checkout

    function openCode(addonUrl) {
        code.addonUrl = addonUrl
        codeField.text = ""
        code.error = ""
        code.busy = false
        code.open()
    }
    function openRecover(addonUrl) {
        recover.addonUrl = addonUrl
        emailField.text = ""
        orderField.text = ""
        recover.error = ""
        recover.busy = false
        recover.open()
    }

    function when(ms) {
        return ms > 0 ? new Date(ms).toLocaleString(Qt.locale(Language.current), Locale.ShortFormat) : ""
    }

    // ---- a field of the notes ----
    component Field: SoftRect {
        id: fieldBox
        property alias text: input.text
        property string placeholder
        property alias input: input
        signal accepted()
        Layout.fillWidth: true
        implicitHeight: Theme.dp(46)
        radius: Theme.dp(16)
        color: Theme.alpha(root.sec.soft, 0.7)
        border.width: Theme.dp(2)
        border.color: input.activeFocus ? root.sec.deep : Theme.alpha(Theme.ink, 0.18)
        TextInput {
            id: input
            anchors.fill: parent
            anchors.leftMargin: Theme.dp(16)
            anchors.rightMargin: Theme.dp(16)
            verticalAlignment: TextInput.AlignVCenter
            color: Theme.ink
            selectionColor: root.sec.fill
            font.family: Theme.fontFamily
            font.pixelSize: Theme.dp(15)
            selectByMouse: true
            clip: true
            onAccepted: fieldBox.accepted()
            Label {
                anchors.fill: parent
                verticalAlignment: Text.AlignVCenter
                visible: input.text.length === 0
                text: fieldBox.placeholder
                color: Theme.inkSoft
                font.pixelSize: Theme.dp(15)
            }
        }
    }
    component Note: Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        font.pixelSize: Theme.dp(15)
        lineHeight: 1.25
        color: Theme.inkSoft
    }

    // ---- the checkout ----
    NoteDialog {
        id: checkout
        sec: root.sec
        readonly property string state: root.co.state || ""
        visible: state.length > 0
        closePolicy: T.Popup.NoAutoClose
        eyebrow: state === "paid" || state === "thanks" ? qsTr("Paid") : qsTr("Box office")
        title: state === "opening" ? qsTr("Opening the checkout…")
               : state === "waiting" ? qsTr("Finish paying in your browser")
               : state === "paid" ? qsTr("It’s yours")
               : state === "thanks" ? qsTr("Thank you")
               : state === "refused" ? qsTr("Not sold where you are")
               : qsTr("The purchase did not go through")
        onClosed: if (state.length > 0) Estrenos.cancelCheckout()

        Note {
            visible: checkout.state === "opening" || checkout.state === "waiting"
            text: checkout.state === "opening" ? (root.co.title || "")
                  : qsTr("“%1” waits here: Aris comes back by itself once it is paid. You pay the seller in your browser; Aris never sees your card.").arg(root.co.title || "")
        }
        Note {
            visible: checkout.state === "waiting" && !!root.co.test
            text: qsTr("This add-on’s checkout is a test: no real money moves.")
            color: root.sec.deep
        }
        LoadingDots {
            visible: checkout.state === "opening" || checkout.state === "waiting"
            running: visible
            color: root.sec.deep
        }
        Note {
            visible: checkout.state === "paid"
            text: {
                const c = root.co
                if ((c.validFrom || 0) > Date.now())
                    return qsTr("Your ticket for “%1” plays from %2.").arg(c.title || "").arg(root.when(c.validFrom))
                if (c.hours > 0)
                    return qsTr("Your %1 hours of “%2” start when you press play.").arg(c.hours).arg(c.title || "")
                return qsTr("“%1” is ready to watch.").arg(c.title || "")
            }
        }
        Note {
            visible: checkout.state === "thanks"
            text: qsTr("Your tip went to the seller.")
        }
        Note {
            visible: checkout.state === "refused"
            text: qsTr("The seller has no rights to sell it in your country. The payment was refunded.")
        }
        Note {
            visible: checkout.state === "error" || checkout.state === "failed"
            text: root.co.error || qsTr("Nothing was charged.")
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: Theme.dp(6)
            spacing: Theme.dp(10)
            PillButton {
                visible: checkout.state === "waiting"
                text: qsTr("Open the checkout again")
                onClicked: Estrenos.reopenCheckout()
            }
            Item { Layout.fillWidth: true }
            PillButton {
                text: checkout.state === "opening" || checkout.state === "waiting" ? qsTr("Cancel") : qsTr("Close")
                onClicked: Estrenos.cancelCheckout()
            }
            PillButton {
                visible: checkout.state === "paid" && !((root.co.validFrom || 0) > Date.now())
                accent: true
                text: qsTr("Play now")
                onClicked: {
                    const c = root.co
                    Estrenos.cancelCheckout()
                    root.playNow(c.addonUrl, c.film, c.item || {})
                }
            }
        }
    }

    // ---- a code typed in ----
    NoteDialog {
        id: code
        sec: root.sec
        property string addonUrl
        property string error
        property bool busy: false
        eyebrow: qsTr("Box office")
        title: qsTr("Enter your code")
        onOpened: codeField.input.forceActiveFocus()
        function accept() {
            if (busy || codeField.text.trim().length === 0)
                return
            busy = true
            error = ""
            Estrenos.redeem(addonUrl, codeField.text)
        }
        Note { text: qsTr("The code you got when you paid (on the seller’s page or in your receipt), or a screener’s.") }
        Field {
            id: codeField
            placeholder: "XXXX-XXXX-XXXX"
            input.font.family: Theme.cineFamily
            input.font.letterSpacing: Theme.dp(2)
            input.font.capitalization: Font.AllUppercase
            onAccepted: code.accept()
        }
        Note { visible: code.error.length > 0; text: code.error; color: root.sec.deep }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(10)
            Item { Layout.fillWidth: true }
            LoadingDots { visible: code.busy; running: visible; color: root.sec.deep }
            PillButton { text: qsTr("Cancel"); onClicked: code.close() }
            PillButton { accent: true; text: qsTr("Add"); onClicked: code.accept() }
        }
    }

    // ---- purchases found again ----
    NoteDialog {
        id: recover
        sec: root.sec
        property string addonUrl
        property string error
        property bool busy: false
        eyebrow: qsTr("Box office")
        title: qsTr("Recover my purchases")
        onOpened: emailField.input.forceActiveFocus()
        function accept() {
            if (busy || emailField.text.trim().length === 0 || orderField.text.trim().length === 0)
                return
            busy = true
            error = ""
            Estrenos.recover(addonUrl, emailField.text, orderField.text)
        }
        Note { text: qsTr("A new computer, or Aris installed again? The email you paid with and the order number of one receipt bring back everything you bought from this seller.") }
        Field { id: emailField; placeholder: qsTr("Email"); onAccepted: orderField.input.forceActiveFocus() }
        Field { id: orderField; placeholder: qsTr("Order number (on the receipt)"); onAccepted: recover.accept() }
        Note { visible: recover.error.length > 0; text: recover.error; color: root.sec.deep }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(10)
            Item { Layout.fillWidth: true }
            LoadingDots { visible: recover.busy; running: visible; color: root.sec.deep }
            PillButton { text: qsTr("Cancel"); onClicked: recover.close() }
            PillButton { accent: true; text: qsTr("Recover"); onClicked: recover.accept() }
        }
    }

    Connections {
        target: Estrenos
        function onCodeAsked(addonUrl) { root.openCode(addonUrl) }
        function onRecoverAsked(addonUrl) { root.openRecover(addonUrl) }
        function onRedeemed(ok, text, addonUrl, film) {
            code.busy = false
            if (!ok) {
                if (code.opened)
                    code.error = text
                else
                    root.message(text)
                return
            }
            code.close()
            root.message(qsTr("“%1” is yours").arg(text))
            if (film.length > 0)
                root.openFilm(addonUrl, film)
        }
        function onRecovered(count, error) {
            recover.busy = false
            if (error.length > 0) {
                recover.error = error
                return
            }
            recover.close()
            root.message(count === 1 ? qsTr("1 purchase is back") : qsTr("%1 purchases are back").arg(count))
        }
    }

    // ---- a link that adds an add-on (a screener), or links Studio ----
    NoteDialog {
        id: link
        sec: Theme.sections.settings
        readonly property var e: Estrenos.pendingLink
        readonly property var s: Studio.pendingLink
        readonly property bool studio: Object.keys(s).length > 0
        visible: studio || Object.keys(e).length > 0
        closePolicy: T.Popup.NoAutoClose
        eyebrow: studio ? qsTr("Studio") : qsTr("Screener")
        title: studio ? (s.error ? qsTr("This link does not work") : s.checking ? qsTr("Checking the link…")
                                 : qsTr("Link Studio to %1?").arg(s.studio))
                      : qsTr("A screener from %1").arg(e.host || "")
        Note {
            text: link.studio
                  ? (link.s.error || (link.s.checking ? link.s.host
                     : qsTr("This computer will show the sales and figures of %1, and change how its films are sold. The key stays in this system’s credential store; you can take it away from your add-on’s admin page.").arg(link.s.studio)))
                  : (link.e.installed ? qsTr("Its film will be yours to watch until the link expires.")
                                      : qsTr("Aris adds the add-on at %1 and its film will be yours to watch until the link expires.").arg(link.e.host || ""))
        }
        Note {
            visible: link.studio && !!link.s.host && !link.s.error && !link.s.checking
            text: link.s.host + (link.s.deviceName ? " · " + link.s.deviceName : "")
            font.family: Theme.cineFamily
            font.letterSpacing: Theme.dp(1)
        }
        LoadingDots { visible: link.studio && !!link.s.checking; running: visible; color: link.sec.deep }
        RowLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(10)
            Item { Layout.fillWidth: true }
            PillButton {
                text: link.studio && link.s.error ? qsTr("Close") : qsTr("Cancel")
                onClicked: link.studio ? Studio.declineLink() : Estrenos.declineLink()
            }
            PillButton {
                visible: !(link.studio && (link.s.error || link.s.checking))
                accent: true
                text: link.studio ? qsTr("Link this computer") : qsTr("Add")
                onClicked: link.studio ? Studio.acceptLink() : Estrenos.acceptLink()
            }
        }
    }
    Connections {
        target: Studio
        function onOpened() { root.openStudio() }
    }
}
