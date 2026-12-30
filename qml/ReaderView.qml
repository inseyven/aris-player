// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Leer — the reader. A chapter's pages in a room of their own: one
// page at a time, two side by side as in the volume, or a long strip; right
// to left for manga. The light the pages are read under (a lamp, a candle,
// a window…) falls on them from the room. The bars come with the pointer
// and go after a few seconds; the keys, the wheel, a click on either side
// and the remote turn the pages. How a work is read is kept for it.
import QtQuick
import QtQuick.Layouts
import QtQuick.Templates as T
import QtQuick.Window
import VISIV.Core

FocusScope {
    id: root
    visible: false
    focus: visible
    onVisibleChanged: Theme.readerOpen = visible
    Component.onDestruction: Theme.readerOpen = false
    // (over the window; TV mode draws it bigger)
    property bool tv: false
    signal closed()

    property var work: ({})
    property var chapter: ({})
    property var chapters: []
    readonly property string workKey: work.key || Reader.keyOf(work.type || "", work.id || "", work.addonUrl || "")
    readonly property int chapterIndex: chapters.findIndex(c => c.id === chapter.id)
    readonly property var nextChapter: chapterIndex >= 0 && chapterIndex + 1 < chapters.length ? chapters[chapterIndex + 1] : null
    readonly property var previousChapter: chapterIndex > 0 ? chapters[chapterIndex - 1] : null

    property var pages: []
    property bool loading: false
    property string error: ""
    property int request: -1
    property bool offline: false
    // 0-based; in two pages, the first of the pair
    property int page: 0
    property bool atEnd: false            // the chapter's end card
    property bool fromEnd: false          // opened going back: at its last page
    property string suggestedLayout: ""
    property string suggestedDirection: ""

    // how it is read (this work's)
    property var prefs: ({})
    readonly property string mode: prefs.mode || "page"
    readonly property bool rtl: prefs.direction === "rtl"
    readonly property string fit: prefs.fit || "height"
    readonly property string ambience: prefs.ambience || "none"
    readonly property real level: prefs.level !== undefined ? prefs.level : 0.8
    readonly property bool motion: prefs.motion !== false
    // (the table)
    readonly property var ownRoom: (prefs.room || "").startsWith("own:") ? Rooms.list.find(r => r.key === prefs.room) || null : null
    readonly property bool hasTable: !Theme.sober && !tv
    readonly property string room: {
        const own = prefs.room || "night"
        // (an artist's, or a picture of one's own: anywhere, while it is here)
        if (own.startsWith("own:"))
            return ownRoom ? own : hasTable ? "table" : "night"
        const place = ["table", "rain", "tree", "evening"].indexOf(own) >= 0
        return hasTable ? (prefs.roomChosen ? own : "table") : place ? "night" : own
    }
    readonly property real stripWidth: prefs.stripWidth || 0.62
    // translated on this computer (Lens): from what, to what, by which translator
    readonly property string appLanguage: (Settings.language || Qt.locale().name).substring(0, 2)
    readonly property string tFrom: prefs.tFrom || (work.type === "comic" ? "en" : "ja")
    readonly property string tTo: prefs.tTo && prefs.tTo !== tFrom ? prefs.tTo
                                  : appLanguage !== tFrom ? appLanguage : tFrom === "en" ? "es" : "en"
    readonly property string tEngine: {
        const want = prefs.tEngine || ""
        if (want === "server" && Lens.serverUrl) return want
        if (want && Lens.kits.indexOf(want) >= 0) return want
        return Lens.kits.indexOf("fast") >= 0 ? "fast" : Lens.kits.indexOf("careful") >= 0 ? "careful" : Lens.serverUrl ? "server" : ""
    }
    // the names left as they are, for this work (as Lens.translation takes them)
    readonly property string tNames: prefs.tNames || ""
    readonly property bool translating: Lens.supported && Lens.enabled && prefs.translate === true && Lens.kits.indexOf("lens") >= 0 && tEngine !== ""
    // ---- the strip by itself (for a manhwa): it goes down at the pace
    // chosen, waits for a page still coming, and at the chapter's end goes on
    // to the next one. The wheel and the keys still move it: it takes up again
    // from there ----
    property bool autoOn: false           // its control is out
    property bool autoGoing: false        // (or paused)
    property int autoLeft: -1             // at the chapter's end: seconds to the next
    readonly property int autoSpeed: Math.max(1, Math.min(20, prefs.autoSpeed || 8))
    // (even steps to the eye: each a fifth more; 8 is about 11 s a screen)
    readonly property real autoPace: Theme.dp(18) * Math.pow(1.2, autoSpeed)
    readonly property bool autoMoving: autoOn && autoGoing && visible && mode === "strip" && !loading && !error && !noteOpen
    onAutoMovingChanged: Reader.keepAwake(autoMoving)
    function autoToggle() {
        if (mode !== "strip") {
            notice(qsTr("Auto-scroll is for the strip"))
            return
        }
        autoLeft = -1
        if (autoOn && autoGoing) {
            autoGoing = false
        } else {
            autoOn = true
            autoGoing = true
            autoHeld.stop()
            rest()
        }
        autoShow.restart()
    }
    function autoStop() {
        autoOn = false
        autoGoing = false
        autoLeft = -1
    }
    function autoFaster(by) {
        setPref("autoSpeed", Math.max(1, Math.min(20, autoSpeed + by)))
        autoShow.restart()
    }
    // (moved by hand: a moment, and on)
    Timer { id: autoHeld; interval: 700 }
    // (its control: while it is used, paused, or the pointer moves)
    Timer { id: autoShow; interval: 2200 }
    FrameAnimation {
        running: root.autoMoving && !autoHeld.running && !strip.moving && !strip.dragging && !stripGlide.running && root.autoLeft < 0
        onTriggered: {
            const end = strip.contentHeight - strip.height + strip.originY
            if (strip.contentY >= end - 1) {
                root.save()
                if (root.nextChapter) {
                    root.autoLeft = 5
                    autoShow.restart()
                } else {
                    root.autoStop()
                }
                return
            }
            // (a page still on its way at the foot of the window: wait for it)
            const foot = strip.itemAt(strip.width / 2, strip.contentY + strip.height - 2)
            if (foot && foot.settled === false)
                return
            strip.contentY = Math.min(end, strip.contentY + root.autoPace * Math.min(frameTime, 0.05))
        }
    }
    Timer {
        interval: 1000
        repeat: true
        running: root.autoLeft >= 0 && root.autoMoving
        onTriggered: {
            if (!root.stripAtEnd) {         // (gone back up meanwhile)
                root.autoLeft = -1
            } else if (--root.autoLeft <= 0) {
                root.autoLeft = -1
                root.onToNext()
            }
        }
    }
    function setPref(name, value) {
        Reader.setPref(workKey, name, value)
        prefs = Reader.prefs(workKey, suggestedLayout, suggestedDirection)
    }

    // ---- opening ----
    function open(w, c, list) {
        work = w
        chapters = list && list.length ? list : [c]
        fromEnd = false
        visible = true
        takeKeys()
        load(c)
    }
    function load(c) {
        chapter = c
        pages = []
        error = ""
        atEnd = false
        loading = true
        page = 0
        zoom.reset()
        request = Reader.open(work, c)
    }
    function close() {
        autoStop()
        save()
        visible = false
        closed()
    }
    Connections {
        target: Reader
        function onOpened(request, result, error) {
            if (request !== root.request)
                return
            root.loading = false
            if (error) {
                root.error = error
                return
            }
            root.suggestedLayout = result.layout || ""
            root.suggestedDirection = result.direction || ""
            root.prefs = Reader.prefs(root.workKey, root.suggestedLayout, root.suggestedDirection)
            root.offline = !!result.offline
            root.pages = result.pages || []
            // where it was left (unless it was finished: then from the start)
            const p = Reader.progressOf(root.workKey, root.chapter.id)
            let start = 0
            if (root.fromEnd)
                start = root.pages.length - 1
            else if (root.chapter.atPage > 0)     // (a link to a page of it)
                start = Math.min(root.chapter.atPage, root.pages.length) - 1
            else if (p.pages && !p.read && p.page < root.pages.length)
                start = p.page
            root.fromEnd = false
            root.goTo(start)
            strip.positionViewAtIndex(start, ListView.Beginning)
            root.save()
            root.wake()
            root.notice(root.chapterName(root.chapter))
        }
    }
    Connections {
        target: Reader
        function onPrefsChanged() { if (root.visible) root.prefs = Reader.prefs(root.workKey, root.suggestedLayout, root.suggestedDirection) }
    }

    // ---- the pages ----
    // two pages: the first alone (its cover), then pairs; a wide page alone
    property var wide: ({})
    readonly property var spreads: {
        const out = []
        let i = 0
        while (i < pages.length) {
            if (i === 0 || wide[i] || wide[i + 1] || i + 1 >= pages.length) {
                out.push([i])
                i += 1
            } else {
                out.push([i, i + 1])
                i += 2
            }
        }
        return out
    }
    readonly property int spreadIndex: Math.max(0, spreads.findIndex(s => s.indexOf(page) >= 0))
    readonly property var shownPages: mode === "spread" ? (spreads[spreadIndex] || [page]) : [page]
    // the last page in sight (for the progress)
    readonly property int seenTo: mode === "strip" ? stripIndex : shownPages[shownPages.length - 1]
    property int stripIndex: 0

    function goTo(p) {
        if (pages.length === 0)
            return
        p = Math.max(0, Math.min(pages.length - 1, p))
        atEnd = false
        if (mode === "spread")
            p = (spreads.find(s => s.indexOf(p) >= 0) || [p])[0]
        page = p
        zoom.reset()
        saveSoon.restart()
        Reader.prefetch(pages.slice(page + 1, page + 6))
    }
    // a chapter's name, for a notice ("Ch. 3 · The Storm")
    function chapterName(c) {
        if (!c)
            return ""
        const n = c.number > 0 ? qsTr("Ch. %1").arg(c.number) : ""
        return n && c.title ? n + " · " + c.title : (n || c.title || "")
    }
    // past the chapter's end: the next one, or a word that there is none
    function onToNext() {
        save()
        if (nextChapter)
            load(nextChapter)
        else if (atEnd || (mode === "strip" && stripAtEnd))
            nudge.restart()             // (the card says so already: it shakes its head)
        else
            notice(qsTr("That was the last chapter"))
    }
    property real nudgeX: 0
    SequentialAnimation {
        id: nudge
        NumberAnimation { target: root; property: "nudgeX"; to: -Theme.dp(9); duration: 70; easing.type: Easing.OutQuad }
        NumberAnimation { target: root; property: "nudgeX"; to: Theme.dp(7); duration: 110; easing.type: Easing.InOutQuad }
        NumberAnimation { target: root; property: "nudgeX"; to: -Theme.dp(4); duration: 100; easing.type: Easing.InOutQuad }
        NumberAnimation { target: root; property: "nudgeX"; to: 0; duration: 90; easing.type: Easing.OutQuad }
    }
    // the strip: its ends, and a screen at a time, gliding
    readonly property bool stripAtEnd: strip.contentY + strip.height >= strip.contentHeight + strip.originY - Theme.dp(4)
    readonly property bool stripAtStart: strip.contentY <= strip.originY + Theme.dp(4)
    function stripBy(f) {
        stripGlide.stop()
        stripGlide.to = Math.max(strip.originY, Math.min(strip.contentHeight - strip.height + strip.originY, strip.contentY + strip.height * f))
        stripGlide.start()
    }
    NumberAnimation { id: stripGlide; target: strip; property: "contentY"; duration: 320; easing.type: Easing.OutCubic }
    function next() {
        if (mode === "strip") {
            if (stripAtEnd)
                onToNext()
            else
                stripBy(0.85)
            return
        }
        if (atEnd) {
            onToNext()
            return
        }
        const last = mode === "spread" ? spreadIndex >= spreads.length - 1 : page >= pages.length - 1
        if (last) {
            save()
            atEnd = true
            return
        }
        if (mode === "spread")
            turnTo(spreads[spreadIndex + 1][0], true)
        else
            goTo(page + 1)
    }
    function previous() {
        if (mode === "strip") {
            if (stripAtStart) {
                if (previousChapter) {
                    fromEnd = true
                    load(previousChapter)
                }
            } else {
                stripBy(-0.85)
            }
            return
        }
        if (atEnd) {
            atEnd = false
            return
        }
        const first = mode === "spread" ? spreadIndex === 0 : page === 0
        if (first) {
            if (previousChapter) {
                fromEnd = true
                load(previousChapter)
            }
            return
        }
        if (mode === "spread")
            turnTo(spreads[spreadIndex - 1][0], false)
        else
            goTo(page - 1)
    }

    // ---- two pages: a leaf turned over, as in a book ----
    // (the spread shown is kept as a picture while the leaf turns; a cover or
    // a wide page alone, or zoomed in: no turning)
    property bool turning: false
    property bool turnForward: true
    property real turn: 0                 // 0 .. 1
    // the leaf on the right half, going over to the left (forward in a book
    // read left to right; back in one read right to left), or the other way
    readonly property bool leafOnRight: turnForward !== rtl
    function turnTo(p, forward) {
        const from = shownPages
        const to = spreads.find(s => s.indexOf(p) >= 0) || [p]
        if (turning || holding || zoom.scale > 1 || from.length !== 2 || to.length !== 2) {
            if (turning)
                turnAnim.complete()
            if (holding)
                frameWait.stop()
            holding = false
            goTo(p)
            return
        }
        // the spread as it is, held in a picture (drawn in the next frame,
        // still the old pages); then the new pages under it, and the leaf
        turnForward = forward
        turn = 0
        oldFrame.scheduleUpdate()
        holding = true
        turning = true
        frameWait.page = p
        frameWait.frames = 0
        frameWait.restart()
    }
    // (the picture is held: on to the page, the leaf turning over it)
    property bool holding: false
    Connections {
        target: root.Window.window
        enabled: root.holding
        // (the second frame: the first may have been on its way already)
        function onFrameSwapped() { if (++frameWait.frames >= 2) frameWait.go() }
    }
    // (or a moment at most, if no frame is told)
    Timer {
        id: frameWait
        property int page: 0
        property int frames: 0
        interval: 150
        function go() {
            if (!root.holding)
                return
            stop()
            root.holding = false
            root.goTo(page)
            turnAnim.restart()
        }
        onTriggered: go()
    }
    NumberAnimation {
        id: turnAnim
        target: root
        property: "turn"
        from: 0
        to: 1
        duration: 820
        easing.type: Easing.InOutSine
        onFinished: root.turning = false
    }

    // ---- a word over the pages, a moment ----
    property string noticeText: ""
    function notice(t) {
        if (!t)
            return
        noticeText = t
        noticeTimer.restart()
    }
    Timer { id: noticeTimer; interval: 2600 }
    // the side clicked or pressed: forward is to the left when it reads right to left
    // (right to left, the left goes on; in the strip, down the page, the right always does)
    function towardsLeft() { if (rtl && mode !== "strip") next(); else previous() }
    function towardsRight() { if (rtl && mode !== "strip") previous(); else next() }

    Timer { id: saveSoon; interval: 700; onTriggered: root.save() }
    function save() {
        if (pages.length > 0 && chapter.id) {
            // (the page left on, and the one beside it: the desk shows them)
            const p = Math.max(0, Math.min(pages.length - 1, page))
            const pictures = [pages[p]].concat(p + 1 < pages.length ? [pages[p + 1]] : [])
            Reader.setProgress(work, chapter, atEnd ? pages.length - 1 : seenTo, pages.length, pictures)
        }
    }
    onSeenToChanged: saveSoon.restart()
    onModeChanged: {
        if (mode !== "strip")
            autoStop()
        // (the same page in the new way)
        const p = page
        Qt.callLater(() => {
            if (mode === "strip")
                strip.positionViewAtIndex(p, ListView.Beginning)
            else
                goTo(mode === "strip" ? p : stripIndex || p)
        })
    }

    // ---- the bars: out of the way of the pages ----
    // (they come with the pointer near the top or the bottom, a tap in the
    // middle or a key of their own; turning a page sends them away)
    property bool chrome: true
    property bool settingsOpen: false
    property bool chaptersOpen: false
    property bool translateOpen: false
    // (which of its two languages the translate note is choosing: "from", "to", or neither)
    property string picking: ""
    onTranslateOpenChanged: picking = ""
    // (which button opened how it reads: the gear at the top, or its chip at the foot)
    property string settingsAt: "bottom"
    // (how the pages go)
    property bool layoutOpen: false
    readonly property bool noteOpen: settingsOpen || translateOpen || chaptersOpen || layoutOpen || bubble !== null
    // a tray at the foot and two tabs at the top, in place of the bars
    readonly property bool tray: !tv
    readonly property bool local: Reader.isLocal(workKey)
    readonly property bool barsHeld: tray ? trayBar.hovered || trayBar.pressed || trayTabs.hovered : slider.pressed || topBar.hovered || bottomBar.hovered
    // (let go of: they go away a moment later)
    onBarsHeldChanged: if (!barsHeld && chrome) hide.restart()
    onNoteOpenChanged: if (!noteOpen && chrome) hide.restart()
    readonly property real footTop: tray ? trayBar.y : bottomBar.y
    readonly property string whereText: pages.length === 0 ? ""
        : mode === "spread" && shownPages.length === 2 ? qsTr("%1–%2 of %3").arg(shownPages[0] + 1).arg(shownPages[1] + 1).arg(pages.length)
        : qsTr("%1 of %2").arg(seenTo + 1).arg(pages.length)
    // (the longest it gets in this chapter: its room is kept, so the ruler next to it stays put)
    readonly property string whereWidest: mode === "spread" ? qsTr("%1–%2 of %3").arg(pages.length).arg(pages.length).arg(pages.length)
                                                           : qsTr("%1 of %2").arg(pages.length).arg(pages.length)
    function openNote(which) {
        const was = which === "light" ? settingsOpen : which === "translate" ? translateOpen : which === "layout" ? layoutOpen : chaptersOpen
        putNotesAway()
        if (which === "light") { settingsAt = "bottom"; settingsOpen = !was }
        else if (which === "translate") translateOpen = !was
        else if (which === "layout") layoutOpen = !was
        else chaptersOpen = !was
        wake()
    }
    function jumpTo(p) {
        if (mode === "strip")
            strip.positionViewAtIndex(p, ListView.Beginning)
        else
            goTo(p)
    }
    // ---- a bubble put right by hand: chosen on the page (from the translate note, or
    // with the right button on it), its words changed in a small note beside it ----
    property bool correcting: false
    // { source, index, read, said, corrected, at (its place, here) }, or null
    property var bubble: null
    onTranslatingChanged: if (!translating) { correcting = false; bubble = null }
    onChapterChanged: { correcting = false; bubble = null }
    function askBubble(sheet, index, at) {
        const p = sheet.mapToItem(root, at.x, at.y), q = sheet.mapToItem(root, at.x + at.width, at.y + at.height)
        putNotesAway()
        bubble = { source: sheet.source, index: index, read: (sheet.lensPage.blocks[index] || {}).text || "",
                   said: (sheet.lensWords.texts || [])[index] || "", corrected: sheet.corrected.indexOf(index) >= 0,
                   at: Qt.rect(Math.min(p.x, q.x), Math.min(p.y, q.y), Math.abs(q.x - p.x), Math.abs(q.y - p.y)) }
        bubbleNote.show()
    }
    function endBubble(keep) {
        const b = bubble
        if (!b)
            return
        bubble = null
        const said = bubbleField.text.trim()
        if (keep && said !== b.said.trim())
            Lens.correct(b.source, tFrom, tTo, b.index, said)
        takeKeys()
    }

    // ---- a chapter translated before it is read ----
    readonly property string aheadHow: tFrom + ">" + tTo + "|" + tEngine + "|" + tNames
    function aheadKey(c) { return c ? workKey + "|" + c.id + "|" + aheadHow : "" }
    function aheadOf(c) { return Lens.ahead.find(a => a.key === aheadKey(c)) || null }
    // (the next one's pages have to be asked for first)
    property int aheadRequest: -1
    property var aheadChapter: null
    function translateChapter(c) {
        if (!c)
            return
        if (c.id === chapter.id) {
            Lens.translateAhead(aheadKey(c), chapterName(c), pages, tFrom, tTo, tEngine, tNames)
        } else {
            aheadChapter = c
            aheadRequest = Reader.open(work, c)
        }
        if (prefs.translate !== true)
            setPref("translate", true)
    }
    Connections {
        target: Reader
        function onOpened(request, result, error) {
            if (request !== root.aheadRequest)
                return
            root.aheadRequest = -1
            if (error || !(result.pages || []).length)
                root.notice(error || qsTr("Its pages did not come"))
            else
                Lens.translateAhead(root.aheadKey(root.aheadChapter), root.chapterName(root.aheadChapter), result.pages, root.tFrom, root.tTo, root.tEngine, root.tNames)
        }
    }
    Connections {
        target: Lens
        enabled: root.visible
        function onAheadFinished(key, title, error) {
            if (error)
                root.notice(qsTr("%1: the translation stopped").arg(title || qsTr("The chapter")))
            else
                root.notice(qsTr("%1 is translated").arg(title || qsTr("The chapter")))
        }
    }
    function putNotesAway() {
        endBubble(true)
        settingsOpen = false
        translateOpen = false
        chaptersOpen = false
        layoutOpen = false
    }
    function wake() {
        chrome = true
        hide.restart()
    }
    function rest() {
        if (noteOpen || barsHeld)
            return
        hide.stop()
        chrome = false
    }
    readonly property var pageKeys: [Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down, Qt.Key_Space,
                                     Qt.Key_PageUp, Qt.Key_PageDown, Qt.Key_Home, Qt.Key_End]
    Timer {
        id: hide
        interval: 2400
        onTriggered: if (!root.noteOpen && !root.barsHeld) root.chrome = false
    }

    // ---- the keys (before the window's own shortcuts: the player's) ----
    readonly property var ownKeys: [Qt.Key_Left, Qt.Key_Right, Qt.Key_Up, Qt.Key_Down, Qt.Key_Space, Qt.Key_PageUp, Qt.Key_PageDown,
                                    Qt.Key_Home, Qt.Key_End, Qt.Key_Escape, Qt.Key_Backspace, Qt.Key_F, Qt.Key_Plus, Qt.Key_Minus,
                                    Qt.Key_Equal, Qt.Key_0, Qt.Key_1, Qt.Key_2, Qt.Key_3, Qt.Key_M, Qt.Key_D, Qt.Key_N, Qt.Key_P, Qt.Key_L, Qt.Key_A]
    // (the reader's own focus, not a child's it kept from last time)
    function takeKeys() {
        forceActiveFocus()
        const f = root.Window.activeFocusItem
        if (f && f !== root) {      // (inside: the scope gave it to that child again)
            f.focus = false
            forceActiveFocus()
        }
    }
    readonly property bool ownFocus: root.Window.activeFocusItem === root
    Keys.onShortcutOverride: (event) => event.accepted = ownFocus && ownKeys.indexOf(event.key) >= 0
    Keys.onPressed: (event) => event.accepted = press(event.key)
    // (the pages' keys, also when a button or the slider has the focus:
    // pressed in the window, they turn the pages all the same)
    readonly property bool typing: {
        const f = root.Window.activeFocusItem
        return !!f && f.cursorPosition !== undefined
    }
    Repeater {
        model: [["Left", Qt.Key_Left], ["Right", Qt.Key_Right], ["Up", Qt.Key_Up], ["Down", Qt.Key_Down],
                ["Space", Qt.Key_Space], ["PgUp", Qt.Key_PageUp], ["PgDown", Qt.Key_PageDown],
                ["Home", Qt.Key_Home], ["End", Qt.Key_End]]
        delegate: Item {
            required property var modelData
            Shortcut {
                sequence: modelData[0]
                context: Qt.WindowShortcut
                enabled: root.visible && !root.ownFocus && !root.typing
                onActivated: root.press(modelData[1])
            }
        }
    }
    function press(key) {
        let used = true
        switch (key) {
        case Qt.Key_Escape:
            if (bubble) endBubble(false)
            else if (noteOpen) putNotesAway()
            else if (correcting) correcting = false
            else if (zoom.scale > 1) zoom.reset()
            else if (autoOn) autoStop()
            else close()
            break
        case Qt.Key_Backspace: close(); break
        case Qt.Key_Left: towardsLeft(); break
        case Qt.Key_Right: towardsRight(); break
        // (the strip: down a little; at its end, on to the next chapter)
        case Qt.Key_Down: if (mode === "strip") { if (stripAtEnd) onToNext(); else stripBy(0.35) } else next(); break
        case Qt.Key_Up: if (mode === "strip") { if (stripAtStart) previous(); else stripBy(-0.35) } else previous(); break
        case Qt.Key_Space:
            // (going by itself: it stops, and goes on)
            if (autoOn) autoToggle(); else next()
            break
        case Qt.Key_PageDown:
            next()
            break
        case Qt.Key_A: autoToggle(); return true
        case Qt.Key_PageUp:
            previous()
            break
        case Qt.Key_Home: if (mode === "strip") strip.positionViewAtBeginning(); else goTo(0); break
        case Qt.Key_End: if (mode === "strip") strip.positionViewAtEnd(); else goTo(pages.length - 1); break
        case Qt.Key_1: setPref("mode", "page"); break
        case Qt.Key_2: setPref("mode", "spread"); break
        case Qt.Key_3: setPref("mode", "strip"); break
        case Qt.Key_D: setPref("direction", rtl ? "ltr" : "rtl"); break
        case Qt.Key_L: settingsAt = "bottom"; settingsOpen = !settingsOpen; translateOpen = false; wake(); break
        case Qt.Key_N: if (nextChapter) load(nextChapter); break
        case Qt.Key_P: if (previousChapter) load(previousChapter); break
        case Qt.Key_F: fullScreen(); break
        case Qt.Key_Plus: case Qt.Key_Equal: if (mode === "strip") { if (autoOn) { autoFaster(1); return true } } else zoom.by(1.25); break
        case Qt.Key_Minus: if (mode === "strip") { if (autoOn) { autoFaster(-1); return true } } else zoom.by(0.8); break
        case Qt.Key_0: zoom.reset(); break
        default: used = false
        }
        if (used) {
            if (pageKeys.indexOf(key) >= 0)
                rest()
            else if (key !== Qt.Key_Escape)
                wake()
        }
        return used
    }
    // the controller (TV mode): the pad and the stick turn the pages, LB and
    // RB the chapters, ⧉ their list, the triggers zoom (the pad moves the page
    // then); Y the light, ≡ the way of reading, X the bars, B back
    property int chapterCursor: 0
    onChapterCursorChanged: chapterList.positionViewAtIndex(chapterCursor, ListView.Contain)
    function panBy(dx, dy) {
        const w = width * (zoom.scale - 1) / 2, h = height * (zoom.scale - 1) / 2
        zoom.panX = Math.max(-w, Math.min(w, zoom.panX + dx))
        zoom.panY = Math.max(-h, Math.min(h, zoom.panY + dy))
    }
    function handle(action) {
        // the list of chapters: up and down along it, LB and RB ten at a time
        if (chaptersOpen) {
            const n = chapters.length
            switch (action) {
            case "up": chapterCursor = Math.max(0, chapterCursor - 1); break
            case "down": chapterCursor = Math.min(n - 1, chapterCursor + 1); break
            case "prev": case "pageUp": chapterCursor = Math.max(0, chapterCursor - 10); break
            case "next": case "pageDown": chapterCursor = Math.min(n - 1, chapterCursor + 10); break
            case "accept": case "play":
                if (chapters[chapterCursor]) { chaptersOpen = false; load(chapters[chapterCursor]) }
                break
            case "back": case "sections": case "options": case "menu": chaptersOpen = false; break
            }
            wake()
            return true
        }
        if (["left", "prev", "right", "next", "down", "up", "accept"].indexOf(action) >= 0)
            rest()
        else if (action !== "play")
            wake()
        // (zoomed in: the pad moves the page)
        if (zoom.scale > 1 && ["left", "right", "up", "down"].indexOf(action) >= 0) {
            const step = Math.min(width, height) * 0.22
            panBy(action === "left" ? step : action === "right" ? -step : 0, action === "up" ? step : action === "down" ? -step : 0)
            return true
        }
        switch (action) {
        case "back":
            if (settingsOpen || translateOpen) { settingsOpen = false; translateOpen = false }
            else if (zoom.scale > 1) zoom.reset()
            else if (autoOn) autoStop()
            else close()
            return true
        case "sections":
            chapterCursor = Math.max(0, chapterIndex)
            settingsOpen = false
            chaptersOpen = true
            chapterList.positionViewAtIndex(chapterCursor, ListView.Center)
            wake()
            return true
        case "prev":
            if (previousChapter) { zoom.reset(); load(previousChapter) }
            else notice(qsTr("This is the first chapter"))
            return true
        case "next":
            if (nextChapter) { zoom.reset(); load(nextChapter) }
            else notice(qsTr("There are no more chapters for now"))
            return true
        // (the strip: a screen at a time; the pages: zoom)
        case "pageDown":
            if (mode === "strip") strip.contentY = Math.min(strip.contentHeight - strip.height + strip.originY, strip.contentY + strip.height * 0.9)
            else { zoom.by(1.25); wake() }
            return true
        case "pageUp":
            if (mode === "strip") strip.contentY = Math.max(strip.originY, strip.contentY - strip.height * 0.9)
            else { zoom.by(0.8); wake() }
            return true
        // (the strip by itself: slower, faster)
        case "left": if (autoOn) autoFaster(-1); else towardsLeft(); return true
        case "right": if (autoOn) autoFaster(1); else towardsRight(); return true
        case "down": if (mode === "strip") strip.contentY = Math.min(strip.contentHeight - strip.height + strip.originY, strip.contentY + strip.height * 0.6); else next(); return true
        case "up": if (mode === "strip") strip.contentY = Math.max(strip.originY, strip.contentY - strip.height * 0.6); else previous(); return true
        case "accept": if (atEnd || (mode === "strip" && stripAtEnd)) onToNext(); else next(); return true
        case "play": if (mode === "strip") autoToggle(); else chrome = !chrome; return true
        case "options": {
            const order = ["none", "flexo", "vela", "ventana", "persiana", "hojas", "luna", "lluvia"]
            setPref("ambience", order[(order.indexOf(ambience) + 1) % order.length])
            settingsAt = "bottom"
            settingsOpen = true
            settingsAutoClose.restart()
            return true
        }
        case "menu": {
            const order = ["page", "spread", "strip"]
            setPref("mode", order[(order.indexOf(mode) + 1) % order.length])
            return true
        }
        }
        return false
    }
    Timer { id: settingsAutoClose; interval: 2600; onTriggered: root.settingsOpen = false }
    function fullScreen() {
        const w = root.Window.window
        if (!w || tv)
            return
        if (w.visibility === Window.FullScreen)
            w.showNormal()
        else
            w.showFullScreen()
    }

    // ---- the room ----
    // (places to read in: a picture behind the pages)
    readonly property var places: ({ table: "image://valley/table", rain: "qrc:/reading/rain.jpg", tree: "qrc:/reading/tree.jpg", evening: "qrc:/reading/evening.jpg" })
    readonly property var roomNames: ({ table: qsTr("Table"), rain: qsTr("By the Rain"), tree: qsTr("Under the Tree"), evening: qsTr("Evening"),
                                        night: qsTr("Night"), cocoa: qsTr("Cocoa"), paper: qsTr("Paper"), black: qsTr("Black") })
    readonly property var rooms: ({ rain: "#4A5C6E", tree: "#6F9A6B", evening: "#262B54", night: "#1F1B24", cocoa: "#2A211C", paper: "#E9E2D6", black: "#000000", table: "#6E4630" })
    readonly property var glows: ({ none: "#F9C9B6", flexo: "#FFBE6E", vela: "#FF9646", ventana: "#D6E2FF", persiana: "#FFAA64",
                                    hojas: "#BEE1A0", luna: "#96AFFF", lluvia: "#AABED7" })
    readonly property color roomColor: ownRoom ? ownRoom.color : rooms[room] || rooms.night
    readonly property bool lightRoom: room === "paper" || ownRoom !== null && roomColor.hslLightness > 0.62
    // the room: its dark (or its paper), lit softly by the light chosen
    readonly property color glowColor: root.glows[root.ambience] || root.glows.none
    readonly property real glowAmount: root.room === "black" ? 0 : root.lightRoom ? 0.18 : 0.3 + (root.ambience !== "none" ? 0.35 * root.level : 0)
    ShaderEffect {
        anchors.fill: parent
        readonly property size size: Qt.size(width, height)
        readonly property color k: Qt.tint(root.roomColor, Qt.rgba(root.glowColor.r, root.glowColor.g, root.glowColor.b, root.glowAmount))
        readonly property vector4d ground: Qt.vector4d(root.roomColor.r, root.roomColor.g, root.roomColor.b, 1)
        readonly property vector4d c0: Qt.vector4d(k.r, k.g, k.b, 1)
        readonly property vector4d c1: Qt.vector4d(k.r, k.g, k.b, 1)
        readonly property vector4d c2: Qt.vector4d(k.r * 0.9, k.g * 0.9, k.b * 0.9, 1)
        readonly property real fromCover: 0
        readonly property Image source: Image { visible: false; source: "" }
        fragmentShader: "qrc:/qt/qml/VISIV/shaders/arisglow.frag.qsb"
    }

    // (a table of wood under the book, as lit as the room)
    Image {
        anchors.fill: parent
        visible: root.places[root.room] !== undefined || own
        // (an artist's: made for a page, or for two)
        readonly property bool own: root.ownRoom !== null
        source: !root.visible ? "" : own ? (root.mode === "spread" ? root.ownRoom.spread : root.ownRoom.page) : root.places[root.room] || ""
        sourceSize: own ? Qt.size(3840, 2160) : Qt.size(1920, 1080)
        retainWhileLoading: own
        fillMode: Image.PreserveAspectCrop
        asynchronous: true
        opacity: status === Image.Ready || own && status === Image.Loading ? (own ? 1 : Theme.dark ? 0.5 : 0.86) - (root.ambience === "vela" || root.ambience === "luna" ? 0.35 : 0) : 0
        Behavior on opacity { NumberAnimation { duration: 320 } }
        Accessible.ignored: true
    }

    // ---- the pages, under the light ----
    readonly property int ambienceMode: ({ none: 0, flexo: 1, vela: 2, ventana: 3, persiana: 4, hojas: 5, luna: 6, lluvia: 7 })[ambience] || 0
    readonly property bool lit: ambienceMode > 0 && level > 0.01
    property real clock: 0
    NumberAnimation on clock {
        running: root.visible && root.lit && root.motion && [2, 3, 5, 7].indexOf(root.ambienceMode) >= 0
        from: 0
        to: 36000
        duration: 36000 * 1000
        loops: Animation.Infinite
    }

    Item {
        id: stage
        anchors.fill: parent
        layer.enabled: root.lit
        layer.effect: ShaderEffect {
            readonly property real mode: root.ambienceMode
            readonly property real time: root.motion ? root.clock : 0
            readonly property real level: root.level
            readonly property size size: Qt.size(stage.width, stage.height)
            fragmentShader: "qrc:/qt/qml/VISIV/shaders/ambience.frag.qsb"
        }

        // one page, or two: fit in the window, the room around them
        Item {
            id: paged
            visible: root.mode !== "strip" && root.pages.length > 0 && !root.atEnd
            anchors.fill: parent
            anchors.topMargin: Theme.dp(root.tv ? 30 : 20)
            anchors.bottomMargin: Theme.dp(root.tv ? 30 : 20)
            anchors.leftMargin: Theme.dp(root.tv ? 60 : 70)
            anchors.rightMargin: Theme.dp(root.tv ? 60 : 70)

            Item {
                id: zoom
                property real scale: 1
                property real panX: 0
                property real panY: 0
                function reset() { scale = 1; panX = 0; panY = 0 }
                function by(f) { scale = Math.max(1, Math.min(4, scale * f)); if (scale === 1) { panX = 0; panY = 0 } }
                anchors.fill: parent
                transform: [
                    Scale { origin.x: zoom.width / 2; origin.y: zoom.height / 2; xScale: zoom.scale; yScale: zoom.scale },
                    Translate { x: zoom.panX; y: zoom.panY }
                ]
                Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }

                // (the fold of the book, over its two pages)
                Rectangle {
                    visible: root.tray && root.shownPages.length === 2
                    z: 1
                    anchors.horizontalCenter: spreadRow.horizontalCenter
                    anchors.verticalCenter: spreadRow.verticalCenter
                    width: Theme.dp(64)
                    height: spreadRow.height
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "#003C2814" }
                        GradientStop { position: 0.5; color: "#523C2814" }
                        GradientStop { position: 1; color: "#003C2814" }
                    }
                }
                Row {
                    id: spreadRow
                    anchors.centerIn: parent
                    layoutDirection: root.rtl ? Qt.RightToLeft : Qt.LeftToRight
                    spacing: 0
                    Repeater {
                        model: root.shownPages
                        delegate: PageImage {
                            required property int modelData
                            source: root.pages[modelData] || ""
                            index: modelData
                            lensOn: root.translating
                            lensFrom: root.tFrom
                            lensTo: root.tTo
                            lensEngine: root.tEngine
                            lensNames: root.tNames
                            correctable: !root.tv
                            correcting: root.correcting
                            onBubbleAsked: (i, at) => root.askBubble(this, i, at)
                            // the space each page has: half of it for two
                            readonly property real boxW: paged.width / root.shownPages.length
                            readonly property real boxH: paged.height
                            readonly property real ratio: implicitRatio > 0 ? implicitRatio : 0.7
                            width: root.fit === "width" && root.shownPages.length === 1 ? boxW : Math.min(boxW, boxH * ratio)
                            height: width / ratio
                            decodeWidth: Math.round(Math.min(boxW, boxH * 1.2) * Screen.devicePixelRatio)
                            onWideChanged: if (wide) { const w = Object.assign({}, root.wide); w[modelData] = true; root.wide = w }
                            // the fold between two pages
                            Rectangle {
                                visible: root.shownPages.length === 2
                                width: Theme.dp(26)
                                height: parent.height
                                x: (root.rtl ? index === root.shownPages[0] : index !== root.shownPages[0]) ? 0 : parent.width - width
                                gradient: Gradient {
                                    orientation: Gradient.Horizontal
                                    GradientStop { position: 0.0; color: (root.rtl ? index === root.shownPages[0] : index !== root.shownPages[0]) ? Qt.rgba(0, 0, 0, 0.18) : "transparent" }
                                    GradientStop { position: 1.0; color: (root.rtl ? index === root.shownPages[0] : index !== root.shownPages[0]) ? "transparent" : Qt.rgba(0, 0, 0, 0.18) }
                                }
                            }
                        }
                    }
                }
            }
            // the leaf turning (two pages): on its side the old page, behind
            // it the new one of the other side; the old page of the other
            // side stays until the leaf lands on it
            Item {
                id: turnLayer
                anchors.fill: parent
                visible: root.turning
                readonly property real half: width / 2
                // the spread before the turn, held (not live)
                ShaderEffectSource {
                    id: oldFrame
                    width: turnLayer.width
                    height: turnLayer.height
                    visible: false
                    sourceItem: zoom
                    live: false
                }
                Item {
                    x: root.leafOnRight ? 0 : turnLayer.half
                    width: turnLayer.half
                    height: turnLayer.height
                    clip: true
                    ShaderEffect {
                        x: root.leafOnRight ? 0 : -turnLayer.half
                        width: turnLayer.width
                        height: turnLayer.height
                        property variant source: oldFrame
                    }
                }
                Item {
                    id: leaf
                    x: root.leafOnRight ? turnLayer.half : 0
                    width: turnLayer.half
                    height: turnLayer.height
                    readonly property real angle: (root.leafOnRight ? -180 : 180) * root.turn
                    readonly property bool showsBack: Math.abs(angle) >= 90
                    // turned about the spine, with a gentle perspective (Rotation's
                    // own is fixed and too strong for a page this size: it leapt
                    // out of the window)
                    transform: Matrix4x4 {
                        matrix: {
                            const a = leaf.angle * Math.PI / 180
                            const c = Math.cos(a), s = Math.sin(a)
                            const ox = root.leafOnRight ? 0 : leaf.width, oy = leaf.height / 2
                            const d = Math.max(1, leaf.width) * 4.5
                            const toSpine = Qt.matrix4x4(1, 0, 0, -ox, 0, 1, 0, -oy, 0, 0, 1, 0, 0, 0, 0, 1)
                            const turnAbout = Qt.matrix4x4(c, 0, s, 0, 0, 1, 0, 0, -s, 0, c, 0, 0, 0, 0, 1)
                            // (projected, and flat again: no depth to clip against)
                            const seen = Qt.matrix4x4(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, -1 / d, 1)
                            const back = Qt.matrix4x4(1, 0, 0, ox, 0, 1, 0, oy, 0, 0, 1, 0, 0, 0, 0, 1)
                            return back.times(seen.times(turnAbout.times(toSpine)))
                        }
                    }
                    // its front: the old page on this side
                    Item {
                        anchors.fill: parent
                        visible: !leaf.showsBack
                        clip: true
                        ShaderEffect {
                            x: root.leafOnRight ? -turnLayer.half : 0
                            width: turnLayer.width
                            height: turnLayer.height
                            property variant source: oldFrame
                        }
                    }
                    // its back: the new page of the other side (drawn mirrored:
                    // turned over, it reads the right way round)
                    ShaderEffectSource {
                        anchors.fill: parent
                        visible: leaf.showsBack
                        sourceItem: turnLayer.visible ? zoom : null
                        sourceRect: Qt.rect(root.leafOnRight ? 0 : turnLayer.half, 0, turnLayer.half, turnLayer.height)
                        transform: Scale { origin.x: leaf.width / 2; xScale: -1 }
                    }
                    // (in shade as it stands up)
                    Rectangle {
                        anchors.fill: parent
                        color: "#000000"
                        opacity: 0.16 * Math.sin(root.turn * Math.PI)
                    }
                }
            }
            // a page too long for the window (fit to width): scrolled with the wheel
            // the wheel: zoom with Ctrl, pan when zoomed, else the page
            WheelHandler {
                acceptedModifiers: Qt.ControlModifier
                onWheel: (e) => zoom.by(e.angleDelta.y > 0 ? 1.15 : 0.87)
            }
            WheelHandler {
                acceptedModifiers: Qt.NoModifier
                property real acc: 0
                onWheel: (e) => {
                    if (zoom.scale > 1) {
                        zoom.panX += e.angleDelta.x / 2
                        zoom.panY += e.angleDelta.y / 2
                        return
                    }
                    acc += e.angleDelta.y
                    if (acc <= -120) { acc = 0; root.next() }
                    else if (acc >= 120) { acc = 0; root.previous() }
                    root.rest()
                }
            }
            DragHandler {
                enabled: zoom.scale > 1
                target: null
                property real sx: 0
                property real sy: 0
                onActiveChanged: { sx = zoom.panX; sy = zoom.panY }
                onTranslationChanged: { zoom.panX = sx + translation.x; zoom.panY = sy + translation.y }
            }
            TapHandler {
                // (a note open: the click puts it away, and that is all it does)
                enabled: !root.noteOpen && !root.correcting
                // (the sides turn the page; the middle brings the bars, or sends them)
                onTapped: (point) => {
                    const x = point.position.x
                    if (zoom.scale > 1 || (x >= paged.width * 0.38 && x <= paged.width * 0.62)) {
                        if (root.chrome) root.rest(); else root.wake()
                        return
                    }
                    root.rest()
                    if (x < paged.width * 0.38) root.towardsLeft()
                    else root.towardsRight()
                }
                onDoubleTapped: zoom.scale > 1 ? zoom.reset() : zoom.by(2)
            }
        }

        // the strip: the pages one under another
        ListView {
            id: strip
            visible: root.mode === "strip" && root.pages.length > 0
            anchors.top: parent.top
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            width: Math.min(parent.width, Math.max(Theme.dp(360), parent.width * root.stripWidth))
            model: root.pages
            cacheBuffer: height * 2
            boundsBehavior: Flickable.StopAtBounds
            flickDeceleration: 2600
            maximumFlickVelocity: 5200
            spacing: 0
            reuseItems: false
            delegate: PageImage {
                required property string modelData
                required property int index
                source: modelData
                lensOn: root.translating
                lensFrom: root.tFrom
                lensTo: root.tTo
                lensEngine: root.tEngine
                lensNames: root.tNames
                correctable: !root.tv
                correcting: root.correcting
                onBubbleAsked: (i, at) => root.askBubble(this, i, at)
                width: strip.width
                height: width / (implicitRatio > 0 ? implicitRatio : 0.7)
                decodeWidth: Math.round(strip.width * Screen.devicePixelRatio)
                flat: true
            }
            footer: Item {
                width: strip.width
                height: (root.tray ? endCards.height + Theme.dp(260) : endNote.height + Theme.dp(120))
                ChapterEnd {
                    id: endNote
                    visible: !root.tray
                    anchors.centerIn: parent
                }
                ReaderEnd {
                    id: endCards
                    reader: root
                    room: strip.width
                    visible: root.tray && root.mode === "strip"
                    anchors.centerIn: parent
                    transform: Translate { x: root.nudgeX }
                }
            }
            onContentYChanged: {
                const i = indexAt(width / 2, contentY + height * 0.6)
                if (i >= 0 && i !== root.stripIndex) {
                    root.stripIndex = i
                    Reader.prefetch(root.pages.slice(i + 1, i + 5))
                }
                // the end reached: the chapter is read
                if (contentY + height >= contentHeight + originY - Theme.dp(40) && root.pages.length > 0) {
                    root.stripIndex = root.pages.length - 1
                }
            }
            onMovementStarted: if (root.chrome) root.chrome = false
            // (going by itself: a click stops it, another sends it on)
            TapHandler { enabled: !root.noteOpen && !root.correcting; onTapped: root.autoOn ? root.autoToggle() : root.chrome ? (root.chrome = false) : root.wake() }
            WheelHandler {
                enabled: root.autoOn
                target: null
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: (e) => {
                    autoHeld.restart()
                    root.autoLeft = -1
                    strip.contentY = Math.max(strip.originY, Math.min(strip.contentHeight - strip.height + strip.originY,
                                              strip.contentY - (e.pixelDelta.y || e.angleDelta.y)))
                }
            }
        }
    }

    // the chapter's end (one page at a time, two pages)
    ChapterEnd {
        visible: root.atEnd && root.mode !== "strip" && !root.tray
        anchors.centerIn: parent
    }
    ReaderEnd {
        reader: root
        room: root.width - Theme.dp(80)
        visible: root.atEnd && root.mode !== "strip" && root.tray
        anchors.centerIn: parent
        transform: Translate { x: root.nudgeX }
    }
    component ChapterEnd: Item {
        width: Theme.dp(root.tv ? 520 : 400)
        height: endColumn.implicitHeight + Theme.dp(52)
        rotation: Theme.tilt(-1.4)
        transform: Translate { x: root.nudgeX }
        SoftRect {
            anchors.fill: parent
            radius: Theme.dp(24)
            color: "#FBF8F3"
            antialiasing: true
        }
        Rectangle {
            visible: !Theme.sober
            x: (parent.width - width) / 2
            y: -Theme.dp(10)
            width: Theme.dp(64)
            height: Theme.dp(20)
            radius: Theme.dp(3)
            rotation: 3
            antialiasing: true
            color: Qt.rgba(252 / 255, 226 / 255, 166 / 255, 0.92)
        }
        ColumnLayout {
            id: endColumn
            x: Theme.dp(26)
            y: Theme.dp(26)
            width: parent.width - Theme.dp(52)
            spacing: Theme.dp(8)
            Label {
                text: (root.chapter.number > 0 ? qsTr("End of chapter %1").arg(root.chapter.number) : qsTr("End of the chapter")).toUpperCase()
                font.pixelSize: Theme.dp(root.tv ? 15 : 11.5)
                font.weight: Font.ExtraBold
                font.letterSpacing: Theme.dp(1.4)
                color: "#7A321C"
            }
            Label {
                Layout.fillWidth: true
                text: root.nextChapter ? qsTr("Next: %1").arg(root.nextChapter.title || (root.nextChapter.number > 0 ? qsTr("Chapter %1").arg(root.nextChapter.number) : qsTr("the next chapter")))
                                       : qsTr("You are up to date")
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(root.tv ? 28 : 20)
                font.weight: Font.ExtraBold
                color: "#1F1B24"
            }
            Label {
                Layout.fillWidth: true
                visible: text.length > 0
                text: !root.nextChapter ? qsTr("There are no more chapters for now. New ones show up on your shelf.")
                      : Reader.downloaded(root.workKey, root.nextChapter.id) ? qsTr("Downloaded: it reads offline") : ""
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(root.tv ? 18 : 13)
                color: "#5C5561"
            }
            RowLayout {
                Layout.topMargin: Theme.dp(10)
                spacing: Theme.dp(14)
                T.AbstractButton {
                    id: goOnButton
                    implicitHeight: Theme.dp(root.tv ? 64 : 44)
                    implicitWidth: goOnLabel.implicitWidth + Theme.dp(40)
                    focusPolicy: Qt.TabFocus
                    Accessible.name: goOnLabel.text
                    onClicked: root.nextChapter ? root.load(root.nextChapter) : root.close()
                    background: SoftRect {
                        radius: Theme.pill(height)
                        color: goOnButton.hovered ? "#3A3340" : "#1F1B24"
                    }
                    contentItem: Label {
                        id: goOnLabel
                        text: root.nextChapter ? qsTr("Keep Reading") : qsTr("Close")
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        font.pixelSize: Theme.dp(root.tv ? 22 : 14)
                        font.weight: Font.ExtraBold
                        color: "#FBF8F3"
                    }
                }
                T.AbstractButton {
                    visible: root.nextChapter !== null
                    implicitHeight: Theme.dp(root.tv ? 64 : 44)
                    implicitWidth: backLabel.implicitWidth + Theme.dp(10)
                    onClicked: root.close()
                    contentItem: Label {
                        id: backLabel
                        text: qsTr("Back to the Shelf")
                        verticalAlignment: Text.AlignVCenter
                        font.pixelSize: Theme.dp(root.tv ? 20 : 13.5)
                        font.weight: Font.Bold
                        font.underline: parent.hovered
                        color: "#7A321C"
                    }
                }
            }
        }
    }

    // ---- a word over the pages: the chapter opened, the last page (and
    // what the arrow does then) ----
    readonly property bool onLastPage: pages.length > 0 && !atEnd && !loading
                                       && (mode === "strip" ? stripIndex >= pages.length - 1
                                                            : (mode === "spread" ? spreadIndex >= spreads.length - 1 : page >= pages.length - 1))
    readonly property string arrowOn: mode === "strip" ? "↓" : (rtl ? "←" : "→")
    readonly property string lastLine: !onLastPage ? ""
        : nextChapter ? qsTr("Last page · %1 next: %2").arg(arrowOn).arg(chapterName(nextChapter) || qsTr("the next chapter"))
                      : qsTr("Last page of the last chapter")
    SoftRect {
        id: noticePill
        readonly property string text: noticeTimer.running ? root.noticeText : root.lastLine
        anchors.horizontalCenter: parent.horizontalCenter
        y: parent.height - height - (root.chrome ? root.height - root.footTop + Theme.dp(root.tv ? 30 : 14) : Theme.dp(34))
        Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
        width: noticeLabel.implicitWidth + Theme.dp(36)
        height: Theme.dp(root.tv ? 54 : 40)
        radius: Theme.pill(height)
        color: Qt.rgba(0.11, 0.09, 0.13, 0.82)
        border.width: 1
        border.color: Qt.rgba(1, 1, 1, 0.12)
        opacity: text.length > 0 && !root.settingsOpen && !root.chaptersOpen && !root.autoOn ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 240 } }
        Label {
            id: noticeLabel
            anchors.centerIn: parent
            text: noticePill.text
            font.pixelSize: Theme.dp(root.tv ? 20 : 14)
            font.weight: Font.Bold
            color: "#FBF8F3"
        }
    }

    // ---- the strip by itself: its control ----
    AutoScrollBar {
        reader: root
        anchors.horizontalCenter: parent.horizontalCenter
        readonly property bool wanted: root.autoOn && (!root.autoGoing || autoShow.running || hovered || root.chrome || root.autoLeft >= 0) && !root.noteOpen
        y: root.chrome ? root.footTop - height - Theme.dp(14) : parent.height - height - Theme.dp(26)
        Behavior on y { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
        opacity: wanted ? 1 : 0
        visible: opacity > 0.01
        Behavior on opacity { NumberAnimation { duration: 220 } }
    }

    // ---- loading, or why not ----
    Column {
        anchors.centerIn: parent
        spacing: Theme.dp(16)
        visible: root.loading || root.error.length > 0
        LoadingDots {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: root.loading
            color: root.lightRoom ? "#5C5561" : "#E4DCEA"
        }
        Label {
            visible: root.error.length > 0
            width: Math.min(root.width - Theme.dp(80), Theme.dp(520))
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: root.error
            font.pixelSize: Theme.dp(root.tv ? 24 : 16)
            color: root.lightRoom ? "#1F1B24" : "#FBF8F3"
        }
        Row {
            visible: root.error.length > 0
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: Theme.dp(10)
            GlassChip { text: qsTr("Try Again"); onClicked: root.load(root.chapter) }
            GlassChip { text: qsTr("Close"); onClicked: root.close() }
        }
    }

    // a pill on the glass bars
    component GlassChip: T.AbstractButton {
        id: chip
        property string iconText: ""
        property bool on: false
        implicitHeight: Theme.dp(root.tv ? 52 : 36)
        implicitWidth: chipRow.implicitWidth + Theme.dp(26)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: text
        background: SoftRect {
            radius: Theme.pill(height)
            color: chip.on ? Qt.rgba(244 / 255, 207 / 255, 152 / 255, 0.22) : chip.hovered ? Qt.rgba(1, 1, 1, 0.1) : "transparent"
            border.width: Math.max(1, Theme.dp(1))
            border.color: chip.on ? Qt.rgba(244 / 255, 207 / 255, 152 / 255, 0.6) : Qt.rgba(251 / 255, 248 / 255, 243 / 255, 0.3)
        }
        contentItem: Item {
            Row {
                id: chipRow
                anchors.centerIn: parent
                spacing: Theme.dp(7)
                IconLabel {
                    visible: chip.iconText.length > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: chip.iconText
                    font.pixelSize: Theme.dp(root.tv ? 20 : 14)
                    color: "#FBF8F3"
                }
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: chip.text
                    font.pixelSize: Theme.dp(root.tv ? 19 : 12.5)
                    font.weight: Font.DemiBold
                    color: "#FBF8F3"
                }
            }
        }
    }
    component Segment: T.AbstractButton {
        id: seg
        property bool on: false
        implicitHeight: Theme.dp(root.tv ? 50 : 36)
        implicitWidth: segLabel.implicitWidth + Theme.dp(28)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: text
        background: SoftRect {
            radius: Theme.pill(height)
            color: seg.on ? "#FBF8F3" : seg.hovered ? Qt.rgba(1, 1, 1, 0.1) : "transparent"
        }
        contentItem: Label {
            id: segLabel
            text: seg.text
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            font.pixelSize: Theme.dp(root.tv ? 19 : 13)
            font.weight: seg.on ? Font.ExtraBold : Font.DemiBold
            color: seg.on ? "#1F1B24" : "#E4DCEA"
        }
    }
    component Glass: Rectangle {
        color: Qt.rgba(31 / 255, 27 / 255, 36 / 255, root.lightRoom ? 0.86 : 0.62)
        border.width: Math.max(1, Theme.dp(1))
        border.color: Qt.rgba(251 / 255, 248 / 255, 243 / 255, 0.16)
    }

    // ---- a note open (how it reads, translating, the chapters): a click
    // anywhere else puts it away, as it does any menu; the page is not turned ----
    MouseArea {
        anchors.fill: parent
        visible: root.noteOpen
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        // (when the button is let go: the pages' own taps, which see the press
        // through this, are off while a note is open and stay out of this click)
        onClicked: root.putNotesAway()
    }

    // ---- the top bar ----
    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.NoButton
        // (nothing over the story while it goes by itself)
        cursorShape: root.autoMoving && !autoShow.running && !root.chrome ? Qt.BlankCursor : Qt.ArrowCursor
        // (only near the edges where they are: moving over the pages leaves them be)
        readonly property real reach: Theme.dp(root.tv ? 130 : 110)
        onPositionChanged: (mouse) => {
            if (root.autoOn)
                autoShow.restart()
            if (mouse.y < reach || mouse.y > height - reach)
                root.wake()
        }
    }
    ReaderTabs {
        id: trayTabs
        reader: root
        visible: root.tray && y > -height
        width: parent.width
        y: root.chrome ? 0 : -height - Theme.dp(20)
        Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
    }
    ReaderTray {
        id: trayBar
        reader: root
        visible: root.tray && y < parent.height
        width: Math.min(parent.width - Theme.dp(36), Theme.dp(1040))
        x: (parent.width - width) / 2
        y: root.chrome ? parent.height - height - Theme.dp(16) : parent.height + Theme.dp(20)
        Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
    }
    Glass {
        id: topBar
        visible: !root.tray
        property bool hovered: topHover.hovered
        HoverHandler { id: topHover }
        // (on the Mac, after the window's own buttons)
        x: Platform.mac && !root.tv ? Theme.dp(84) : Theme.dp(18)
        y: root.chrome ? Theme.dp(16) : -height - Theme.dp(20)
        Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        width: parent.width - x - Theme.dp(18)
        height: Theme.dp(root.tv ? 76 : 56)
        radius: root.tv ? height / 2 : Theme.pill(height)
        // the bar moves the window, as a title bar would
        DragArea { anchors.fill: parent; window: root.Window.window; visible: !root.tv }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.dp(8)
            anchors.rightMargin: Theme.dp(10)
            spacing: Theme.dp(10)
            ToolButton {
                size: Theme.dp(root.tv ? 56 : 42)
                radius: size / 2
                iconText: Icons.ic_fluent_chevron_left_24
                iconSize: Theme.dp(18)
                iconColor: "#FBF8F3"
                hoverColor: Qt.rgba(1, 1, 1, 0.1)
                description: qsTr("Close the Reader")
                onClicked: root.close()
            }
            Column {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                Label {
                    width: parent.width
                    text: root.work.name || ""
                    elide: Text.ElideRight
                    font.pixelSize: Theme.dp(root.tv ? 22 : 15)
                    font.weight: Font.ExtraBold
                    color: "#FBF8F3"
                }
                Label {
                    width: parent.width
                    text: (root.chapter.number > 0 ? qsTr("Ch. %1").arg(root.chapter.number) + (root.chapter.title ? " · " : "") : "")
                          + (root.chapter.title || "") + (root.offline && !Reader.isLocal(root.workKey) ? " · " + qsTr("offline") : "")
                    elide: Text.ElideRight
                    font.pixelSize: Theme.dp(root.tv ? 17 : 12.5)
                    color: "#D8CFDF"
                }
            }
            SoftRect {
                Layout.preferredHeight: modes.implicitHeight + Theme.dp(6)
                Layout.preferredWidth: modes.implicitWidth + Theme.dp(6)
                radius: Theme.pill(height)
                color: Qt.rgba(31 / 255, 27 / 255, 36 / 255, 0.5)
                Row {
                    id: modes
                    anchors.centerIn: parent
                    Segment { text: qsTr("Page"); on: root.mode === "page"; onClicked: root.setPref("mode", "page") }
                    Segment { text: qsTr("Two Pages"); on: root.mode === "spread"; onClicked: root.setPref("mode", "spread") }
                    Segment { text: qsTr("Strip"); on: root.mode === "strip"; onClicked: root.setPref("mode", "strip") }
                }
            }
            Row {
                Layout.fillWidth: true
                Layout.preferredWidth: 1
                layoutDirection: Qt.RightToLeft
                spacing: Theme.dp(4)
                WindowButtons {
                    anchors.verticalCenter: parent.verticalCenter
                    window: root.Window.window
                    color: Qt.rgba(251 / 255, 248 / 255, 243 / 255, 0.8)
                    hoverColor: Qt.rgba(1, 1, 1, 0.1)
                    visible: !Platform.mac && !root.tv && window !== null && window.visibility !== Window.FullScreen
                }
                Item { visible: !Platform.mac && !root.tv; width: Theme.dp(6); height: 1 }
                ToolButton {
                    visible: !root.tv
                    size: Theme.dp(42)
                    radius: size / 2
                    iconText: Icons.fullscreen
                    iconSize: Theme.dp(17)
                    iconColor: "#FBF8F3"
                    hoverColor: Qt.rgba(1, 1, 1, 0.1)
                    description: qsTr("Full Screen")
                    onClicked: root.fullScreen()
                }
                ToolButton {
                    size: Theme.dp(root.tv ? 56 : 42)
                    radius: size / 2
                    iconText: Icons.settings
                    iconSize: Theme.dp(17)
                    iconColor: "#FBF8F3"
                    hoverColor: Qt.rgba(1, 1, 1, 0.1)
                    checkable: true
                    checked: root.settingsOpen
                    checkedColor: Qt.rgba(1, 1, 1, 0.16)
                    description: qsTr("How It Reads")
                    onClicked: { root.settingsAt = "top"; root.settingsOpen = !root.settingsOpen; root.chaptersOpen = false; root.translateOpen = false; root.wake() }
                }
                ToolButton {
                    visible: !Reader.isLocal(root.workKey) && root.chapter.id !== undefined
                    size: Theme.dp(42)
                    radius: size / 2
                    iconText: root.offline ? Icons.ok : Icons.ic_fluent_arrow_download_24_regular
                    iconSize: Theme.dp(17)
                    iconColor: "#FBF8F3"
                    hoverColor: Qt.rgba(1, 1, 1, 0.1)
                    description: root.offline ? qsTr("Downloaded") : qsTr("Download This Chapter")
                    onClicked: if (!root.offline) Reader.download(root.work, [root.chapter])
                }
                ToolButton {
                    visible: root.chapters.length > 1
                    size: Theme.dp(root.tv ? 56 : 42)
                    radius: size / 2
                    iconText: Icons.list
                    iconSize: Theme.dp(17)
                    iconColor: "#FBF8F3"
                    hoverColor: Qt.rgba(1, 1, 1, 0.1)
                    checkable: true
                    checked: root.chaptersOpen
                    checkedColor: Qt.rgba(1, 1, 1, 0.16)
                    description: qsTr("Chapters")
                    onClicked: { root.chaptersOpen = !root.chaptersOpen; root.settingsOpen = false; root.translateOpen = false; root.wake() }
                }
            }
        }
    }

    // ---- the bottom bar: where you are ----
    Glass {
        id: bottomBar
        visible: !root.tray && (root.mode !== "strip" || root.pages.length > 0)
        property bool hovered: bottomHover.hovered
        HoverHandler { id: bottomHover }
        x: Theme.dp(18)
        y: root.chrome ? parent.height - height - Theme.dp(16) : parent.height + Theme.dp(20)
        Behavior on y { NumberAnimation { duration: 260; easing.type: Easing.OutCubic } }
        width: parent.width - Theme.dp(36)
        height: bottomColumn.implicitHeight + Theme.dp(22)
        radius: Theme.dp(26)
        ColumnLayout {
            id: bottomColumn
            x: Theme.dp(22)
            y: Theme.dp(12)
            width: parent.width - Theme.dp(44)
            spacing: Theme.dp(8)
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(14)
                Label {
                    text: root.rtl ? String(root.pages.length) : "1"
                    font.pixelSize: Theme.dp(12.5)
                    font.weight: Font.Bold
                    color: "#D8CFDF"
                }
                // the pages, in the way they are read (right to left: from the right)
                T.Slider {
                    id: slider
                    Layout.fillWidth: true
                    // (with the mouse only: the arrows are the pages', never the slider's)
                    focusPolicy: Qt.NoFocus
                    implicitHeight: Theme.dp(root.tv ? 36 : 24)
                    from: 0
                    to: Math.max(1, root.pages.length - 1)
                    stepSize: 1
                    snapMode: T.Slider.SnapAlways
                    value: root.mode === "strip" ? root.stripIndex : root.page
                    LayoutMirroring.enabled: root.rtl
                    Accessible.name: qsTr("Page")
                    onMoved: {
                        if (root.mode === "strip")
                            strip.positionViewAtIndex(Math.round(value), ListView.Beginning)
                        else
                            root.goTo(Math.round(value))
                    }
                    background: SoftRect {
                        x: slider.leftPadding
                        y: slider.topPadding + slider.availableHeight / 2 - height / 2
                        width: slider.availableWidth
                        height: Theme.dp(5)
                        radius: Theme.pill(height)
                        color: Qt.rgba(251 / 255, 248 / 255, 243 / 255, 0.2)
                        Rectangle {
                            x: root.rtl ? parent.width - width : 0
                            width: slider.visualPosition * parent.width * (root.rtl ? -1 : 1) + (root.rtl ? parent.width : 0)
                            height: parent.height
                            radius: height / 2
                            color: "#F9C9B6"
                        }
                    }
                    // (a ribbon between the pages)
                    readonly property bool ribbon: !Theme.sober && !root.tv
                    handle: Rectangle {
                        x: slider.leftPadding + slider.visualPosition * (slider.availableWidth - width)
                        y: slider.topPadding + slider.availableHeight / 2 - height / 2
                        width: Theme.dp(root.tv ? 22 : slider.ribbon ? 11 : 16)
                        height: slider.ribbon ? Theme.dp(22) : width
                        radius: slider.ribbon ? Theme.dp(3) : width / 2
                        color: slider.ribbon ? "#E4573D" : "#F9C9B6"
                        border.width: slider.ribbon ? 0 : Theme.dp(3)
                        border.color: "#FBF8F3"
                    }
                }
                Label {
                    text: root.rtl ? "1" : String(root.pages.length)
                    font.pixelSize: Theme.dp(12.5)
                    font.weight: Font.Bold
                    color: "#D8CFDF"
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                Label {
                    Layout.fillWidth: true
                    text: root.pages.length === 0 ? ""
                          : (root.mode === "spread" && root.shownPages.length === 2
                             ? qsTr("Pages %1–%2 of %3").arg(root.shownPages[0] + 1).arg(root.shownPages[1] + 1).arg(root.pages.length)
                             : qsTr("Page %1 of %2").arg(root.seenTo + 1).arg(root.pages.length))
                    elide: Text.ElideRight
                    font.pixelSize: Theme.dp(root.tv ? 19 : 13.5)
                    font.weight: Font.ExtraBold
                    color: "#FBF8F3"
                }
                GlassChip {
                    visible: root.mode !== "strip"
                    iconText: root.rtl ? Icons.ic_fluent_chevron_left_24 : Icons.ic_fluent_chevron_right_24
                    text: root.rtl ? qsTr("Right to Left") : qsTr("Left to Right")
                    onClicked: root.setPref("direction", root.rtl ? "ltr" : "rtl")
                }
                GlassChip {
                    visible: root.mode === "page"
                    text: root.fit === "width" ? qsTr("Fit Width") : qsTr("Fit Height")
                    onClicked: root.setPref("fit", root.fit === "width" ? "height" : "width")
                }
                GlassChip {
                    visible: root.mode === "strip"
                    on: root.autoOn
                    iconText: root.autoOn && root.autoGoing ? Icons.pause_filled : Icons.play_filled
                    text: qsTr("Auto-scroll")
                    onClicked: root.autoOn ? root.autoStop() : root.autoToggle()
                }
                GlassChip {
                    visible: Lens.supported && Lens.enabled
                    on: root.translating
                    text: root.translating ? qsTr("Translated · %1").arg(root.languageNames[root.tTo] || root.tTo) : qsTr("Translate")
                    onClicked: { root.translateOpen = !root.translateOpen; root.settingsOpen = false; root.chaptersOpen = false; root.wake() }
                }
                GlassChip {
                    on: root.lit
                    text: qsTr("Light · %1").arg(ambienceNames[root.ambience] || ambienceNames.none)
                    onClicked: { root.settingsAt = "bottom"; root.settingsOpen = !root.settingsOpen; root.chaptersOpen = false; root.translateOpen = false; root.wake() }
                }
            }
        }
    }
    readonly property var ambienceNames: ({
        none: qsTr("None"), flexo: qsTr("Desk Lamp"), vela: qsTr("Candle"), ventana: qsTr("Window"), persiana: qsTr("Blinds"),
        hojas: qsTr("Leaves"), luna: qsTr("Moon"), lluvia: qsTr("Rain")
    })
    readonly property var ambienceLines: ({
        none: qsTr("The page as it is, no light on it."),
        flexo: qsTr("A lamp on the desk to your left: warm paper, the corners in the dusk."),
        vela: qsTr("A flame low on the right, flickering a little. For reading at night."),
        ventana: qsTr("Morning light, with the window bars' shadow across the page."),
        persiana: qsTr("Sunset in stripes: orange sun between the slats."),
        hojas: qsTr("Patches of sun moving slowly, like reading in a park."),
        luna: qsTr("Cold light from the top right. The room almost dark."),
        lluvia: qsTr("A grey day, with raindrops running down the glass.")
    })

    function sizeText(bytes) {
        return bytes > 1e9 ? (bytes / 1e9).toFixed(1) + " GB" : Math.max(1, Math.round(bytes / 1e6)) + " MB"
    }
    readonly property var languageNames: ({
        ja: qsTr("Japanese"), zh: qsTr("Chinese"), ko: qsTr("Korean"), en: qsTr("English"), es: qsTr("Spanish"),
        fr: qsTr("French"), de: qsTr("German"), it: qsTr("Italian"), pt: qsTr("Portuguese"), ro: qsTr("Romanian")
    })

    // ---- translate: the note ----
    Item {
        id: translateNote
        visible: opacity > 0
        opacity: root.translateOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        readonly property bool hasLens: Lens.kits.indexOf("lens") >= 0
        readonly property bool busy: Lens.state === "installing"
        // (nothing to translate with yet: what it is and what to get; after that, only its few choices)
        readonly property bool offering: !hasLens || Lens.kits.length === 1 && !Lens.serverUrl
        width: Theme.dp(root.tv ? 520 : offering ? 372 : 300)
        height: tColumn.implicitHeight + Theme.dp(32)
        // (by its button, at the foot)
        x: root.tray ? trayBar.x + Theme.dp(40) : parent.width - width - Theme.dp(30)
        y: root.tray ? trayBar.y - height - Theme.dp(18) : Math.max(topBar.y + topBar.height + Theme.dp(18), bottomBar.y - height - Theme.dp(16))
        Shade { target: translateFace; cornerRadius: Theme.corner(Theme.dp(20)); color: "#0B0910"; strength: 0.36; spread: Theme.dp(20); offsetY: Theme.dp(8) }
        SoftRect { id: translateFace; anchors.fill: parent; radius: Theme.dp(20); color: "#FBF8F3"; antialiasing: true }
        // its tape
        Rectangle {
            x: (parent.width - width) / 2
            y: -Theme.dp(10)
            width: Theme.dp(64)
            height: Theme.dp(20)
            radius: Theme.dp(3)
            rotation: 3
            antialiasing: true
            color: Qt.rgba(244 / 255, 207 / 255, 152 / 255, 0.95)
        }
        // (the note's own: a click on it is not a click elsewhere)
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => w.accepted = true }
        ColumnLayout {
            id: tColumn
            x: Theme.dp(16)
            y: Theme.dp(16)
            width: parent.width - Theme.dp(32)
            spacing: Theme.dp(10)
            Label {
                visible: translateNote.offering
                text: qsTr("Translate")
                font.pixelSize: Theme.dp(root.tv ? 28 : 18)
                font.weight: Font.ExtraBold
                color: "#1F1B24"
            }
            Label {
                visible: translateNote.offering
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: qsTr("%1 reads the bubbles, wipes them and letters them again in your language. All of it on this computer: no page leaves it.").arg(Theme.appName)
                font.pixelSize: Theme.dp(root.tv ? 17 : 12.5)
                color: "#5C5561"
            }
            // nothing yet: what to get
            ColumnLayout {
                visible: translateNote.offering
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                TranslatorOffer {
                    kit: "fast"
                    title: qsTr("Fast")
                    line: qsTr("Hy-MT2, a small translator: quick, 33 languages (not Romanian).")
                }
                TranslatorOffer {
                    kit: "careful"
                    title: qsTr("Careful")
                    line: qsTr("Qwen3.5: slower and more careful, with Romanian too.")
                }
                Label {
                    Layout.fillWidth: true
                    visible: translateNote.busy
                    text: qsTr("Getting it… %1%").arg(Math.round(Lens.progress * 100))
                    font.pixelSize: Theme.dp(13)
                    font.weight: Font.Bold
                    color: "#1F1B24"
                }
                Rectangle {
                    visible: translateNote.busy
                    Layout.fillWidth: true
                    height: Theme.dp(6)
                    radius: height / 2
                    color: "#E6DED3"
                    Rectangle {
                        width: parent.width * Lens.progress
                        height: parent.height
                        radius: height / 2
                        color: "#7A321C"
                    }
                }
                Label {
                    Layout.fillWidth: true
                    visible: Lens.state === "failed" && !!Lens.error
                    wrapMode: Text.Wrap
                    text: Lens.error
                    font.pixelSize: Theme.dp(12.5)
                    color: "#9C2F1E"
                }
            }
            // ready: on or off, from what into what (each opens its list here), and by which translator
            ColumnLayout {
                visible: !translateNote.offering
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                NoteCheck {
                    implicitHeight: Theme.dp(root.tv ? 40 : 28)
                    text: qsTr("Show It Translated")
                    checked: root.prefs.translate === true
                    onClicked: root.setPref("translate", checked)
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.dp(6)
                    NoteChoice {
                        chevron: true
                        text: root.languageNames[root.tFrom] || root.tFrom
                        on: root.picking === "from"
                        Accessible.name: qsTr("From") + ": " + text
                        onClicked: root.picking = root.picking === "from" ? "" : "from"
                    }
                    IconLabel {
                        text: Icons.ic_fluent_chevron_right_24
                        font.pixelSize: Theme.dp(root.tv ? 18 : 13)
                        color: "#5C5561"
                    }
                    NoteChoice {
                        chevron: true
                        text: root.languageNames[root.tTo] || root.tTo
                        on: root.picking === "to"
                        Accessible.name: qsTr("Into") + ": " + text
                        onClicked: root.picking = root.picking === "to" ? "" : "to"
                    }
                    Item { Layout.fillWidth: true }
                }
                Flow {
                    visible: root.picking !== ""
                    Layout.fillWidth: true
                    spacing: Theme.dp(6)
                    Repeater {
                        model: root.picking === "to" ? ["es", "en", "de", "fr", "it", "pt", "ro"]
                                                     : ["ja", "zh", "ko", "en", "es", "fr", "de", "it", "pt"]
                        delegate: NoteChoice {
                            required property string modelData
                            text: root.languageNames[modelData]
                            on: (root.picking === "to" ? root.tTo : root.tFrom) === modelData
                            enabled: root.picking !== "to" || modelData !== root.tFrom
                            onClicked: {
                                root.setPref(root.picking === "to" ? "tTo" : "tFrom", modelData)
                                root.picking = ""
                            }
                        }
                    }
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: Theme.dp(6)
                    NoteChoice {
                        visible: Lens.kits.indexOf("fast") >= 0
                        text: qsTr("Fast")
                        on: root.tEngine === "fast"
                        onClicked: root.setPref("tEngine", "fast")
                    }
                    NoteChoice {
                        visible: Lens.kits.indexOf("careful") >= 0
                        text: qsTr("Careful")
                        on: root.tEngine === "careful"
                        onClicked: root.setPref("tEngine", "careful")
                    }
                    NoteChoice {
                        visible: Lens.kits.indexOf("fast") < 0 && !translateNote.busy
                        text: qsTr("Get Fast · %1").arg(root.sizeText(Lens.megabytes(["fast"]) * 1048576))
                        onClicked: Lens.install(["fast"])
                    }
                    NoteChoice {
                        visible: Lens.kits.indexOf("careful") < 0 && !translateNote.busy
                        text: qsTr("Get Careful · %1").arg(root.sizeText(Lens.megabytes(["careful"]) * 1048576))
                        onClicked: Lens.install(["careful"])
                    }
                    NoteChoice {
                        visible: !!Lens.serverUrl
                        text: Lens.serverModel || qsTr("Yours")
                        on: root.tEngine === "server"
                        onClicked: root.setPref("tEngine", "server")
                    }
                }
                // names not to translate, this work's: typed, or picked from those seen in its pages
                T.TextField {
                    id: namesField
                    Layout.fillWidth: true
                    implicitHeight: Theme.dp(root.tv ? 44 : 32)
                    leftPadding: Theme.dp(11)
                    rightPadding: Theme.dp(11)
                    verticalAlignment: TextInput.AlignVCenter
                    text: root.tNames
                    color: "#1F1B24"
                    selectionColor: "#E9C98F"
                    selectedTextColor: "#1F1B24"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.dp(root.tv ? 17 : 12.5)
                    selectByMouse: true
                    Accessible.name: qsTr("Names to leave as they are")
                    background: SoftRect {
                        radius: Theme.dp(10)
                        color: "#F3ECE2"
                        border.width: Math.max(1, Theme.dp(1.5))
                        border.color: namesField.activeFocus ? "#7A321C" : "#CFC4B6"
                        Label {
                            visible: namesField.text === ""
                            anchors.fill: parent
                            anchors.leftMargin: Theme.dp(11)
                            anchors.rightMargin: Theme.dp(11)
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                            text: qsTr("Names to leave as they are")
                            font.pixelSize: namesField.font.pixelSize
                            color: "#5C5561"
                        }
                    }
                    onEditingFinished: if (text.trim() !== root.tNames) root.setPref("tNames", text.trim())
                    Keys.onReturnPressed: { editingFinished(); root.takeKeys() }
                    Keys.onEnterPressed: { editingFinished(); root.takeKeys() }
                    Connections {
                        target: root
                        function onTNamesChanged() { namesField.text = root.tNames }
                        function onTranslateOpenChanged() { if (!root.translateOpen && namesField.activeFocus) root.takeKeys() }
                    }
                }
                Flow {
                    id: namesOffered
                    property var found: []
                    readonly property var others: {
                        const have = root.tNames.toLowerCase().split(/[,;=]/).map((n) => n.trim())
                        return found.filter((n) => have.indexOf(n.toLowerCase()) < 0)
                    }
                    function look() { found = root.translateOpen ? Lens.namesSeen(root.pages, root.tFrom) : [] }
                    visible: others.length > 0
                    Layout.fillWidth: true
                    spacing: Theme.dp(6)
                    Repeater {
                        model: namesOffered.others
                        delegate: NoteChoice {
                            required property string modelData
                            text: "+ " + modelData
                            Accessible.name: qsTr("Leave “%1” as it is").arg(modelData)
                            onClicked: root.setPref("tNames", root.tNames ? root.tNames + ", " + modelData : modelData)
                        }
                    }
                    Connections {
                        target: root
                        function onTranslateOpenChanged() { namesOffered.look() }
                        function onTFromChanged() { namesOffered.look() }
                    }
                    Connections {
                        target: Lens
                        enabled: root.translateOpen
                        function onPageReady() { namesOffered.look() }
                    }
                }
                Rectangle { Layout.fillWidth: true; Layout.topMargin: Theme.dp(2); implicitHeight: Math.max(1, Theme.dp(1)); color: "#E3D9CC" }
                // whole chapters, before they are read
                AheadRow { chapter: root.chapter; what: qsTr("This Chapter") }
                AheadRow { visible: !!root.nextChapter; chapter: root.nextChapter; what: qsTr("The Next One") }
                NoteChoice {
                    visible: root.translating && !root.tv
                    text: qsTr("Correct a Bubble…")
                    onClicked: { root.putNotesAway(); root.correcting = true; root.rest() }
                }
                Label {
                    Layout.fillWidth: true
                    visible: translateNote.busy
                    text: qsTr("Getting it… %1%").arg(Math.round(Lens.progress * 100))
                    font.pixelSize: Theme.dp(12.5)
                    font.weight: Font.Bold
                    color: "#1F1B24"
                }
                Label {
                    Layout.fillWidth: true
                    visible: root.tEngine === "fast" && root.tTo === "ro"
                    wrapMode: Text.Wrap
                    text: qsTr("The fast translator has no Romanian: the careful one does.")
                    font.pixelSize: Theme.dp(12.5)
                    color: "#9C2F1E"
                }
                Label {
                    Layout.fillWidth: true
                    visible: !!Lens.device
                    text: qsTr("Working on: %1").arg(Lens.device === "CPU" ? qsTr("the processor") : Lens.device)
                    font.pixelSize: Theme.dp(root.tv ? 15 : 11.5)
                    color: "#5C5561"
                }
            }
        }
    }
    component NoteChoice: T.AbstractButton {
        id: choice
        property bool on: false
        // (it opens a list of others)
        property bool chevron: false
        implicitHeight: Theme.dp(root.tv ? 44 : 30)
        implicitWidth: choiceRow.implicitWidth + Theme.dp(22)
        hoverEnabled: true
        focusPolicy: Qt.TabFocus
        Accessible.name: text
        opacity: enabled ? 1 : 0.4
        background: SoftRect {
            radius: Theme.pill(height)
            color: choice.on ? "#1F1B24" : choice.hovered ? "#EFE7DC" : "transparent"
            border.width: Math.max(1, Theme.dp(1.5))
            border.color: choice.on ? "#1F1B24" : "#CFC4B6"
        }
        contentItem: Item {
            Row {
                id: choiceRow
                anchors.centerIn: parent
                spacing: Theme.dp(5)
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    text: choice.text
                    font.pixelSize: Theme.dp(root.tv ? 17 : 12.5)
                    font.weight: Font.Bold
                    color: choice.on ? "#FBF8F3" : "#1F1B24"
                }
                IconLabel {
                    visible: choice.chevron
                    anchors.verticalCenter: parent.verticalCenter
                    text: Icons.chevron_down
                    font.pixelSize: Theme.dp(root.tv ? 14 : 10)
                    color: choice.on ? "#FBF8F3" : "#5C5561"
                }
            }
        }
    }
    // a chapter, and its translation ahead: to start, on its way (and to stop), done
    component AheadRow: RowLayout {
        id: aheadRow
        property var chapter: null
        property string what
        readonly property var it: root.aheadOf(chapter)
        readonly property string state: it ? it.state : ""
        readonly property bool going: state === "waiting" || state === "working"
        Layout.fillWidth: true
        spacing: Theme.dp(8)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(4)
            Label {
                Layout.fillWidth: true
                text: aheadRow.what
                font.pixelSize: Theme.dp(root.tv ? 17 : 12.5)
                font.weight: Font.Bold
                color: "#1F1B24"
            }
            Label {
                Layout.fillWidth: true
                visible: text.length > 0
                text: aheadRow.state === "waiting" ? qsTr("Waiting its turn") : aheadRow.going ? qsTr("%1 of %2").arg(aheadRow.it.done + aheadRow.it.failed).arg(aheadRow.it.total)
                      : aheadRow.state === "failed" ? qsTr("It stopped") : aheadRow.state === "done" && aheadRow.it.failed > 0 ? qsTr("All but %1").arg(aheadRow.it.failed) : ""
                font.pixelSize: Theme.dp(root.tv ? 15 : 11.5)
                color: aheadRow.state === "failed" ? "#9C2F1E" : "#5C5561"
            }
            Rectangle {
                visible: aheadRow.going
                Layout.fillWidth: true
                implicitHeight: Theme.dp(5)
                radius: height / 2
                color: "#E6DED3"
                Rectangle {
                    width: aheadRow.going ? parent.width * (aheadRow.it.done + aheadRow.it.failed) / Math.max(1, aheadRow.it.total) : 0
                    height: parent.height
                    radius: height / 2
                    color: "#7A321C"
                }
            }
        }
        Label {
            visible: aheadRow.state === "done"
            text: qsTr("Translated")
            font.pixelSize: Theme.dp(root.tv ? 17 : 12.5)
            font.weight: Font.Bold
            color: "#2E4C17"
        }
        NoteChoice {
            visible: aheadRow.state !== "done"
            enabled: root.tEngine !== "" && (aheadRow.going || root.aheadRequest < 0)
            text: aheadRow.going ? qsTr("Stop") : aheadRow.state === "failed" ? qsTr("Try Again") : qsTr("Translate Whole")
            Accessible.name: text + ": " + aheadRow.what
            onClicked: aheadRow.going ? Lens.stopAhead(aheadRow.it.key) : root.translateChapter(aheadRow.chapter)
        }
    }
    component TranslatorOffer: RowLayout {
        id: offer
        property string kit
        property string title
        property string line
        readonly property bool have: Lens.kits.indexOf(kit) >= 0 && translateNote.hasLens
        Layout.fillWidth: true
        spacing: Theme.dp(12)
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.dp(2)
            Label {
                text: offer.title
                font.pixelSize: Theme.dp(14.5)
                font.weight: Font.ExtraBold
                color: "#1F1B24"
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: offer.line
                font.pixelSize: Theme.dp(12)
                color: "#5C5561"
            }
        }
        NoteChoice {
            visible: !offer.have
            enabled: !translateNote.busy
            on: true
            text: qsTr("Get It · %1").arg(root.sizeText(Lens.megabytes([offer.kit, "lens"]) * 1048576))
            onClicked: Lens.install([offer.kit])
        }
        Label {
            visible: offer.have
            text: qsTr("Ready")
            font.pixelSize: Theme.dp(13)
            font.weight: Font.Bold
            color: "#2E4C17"
        }
    }

    // ---- choosing a bubble: what to do, said at the top ----
    Item {
        visible: opacity > 0
        opacity: root.correcting && !root.bubble ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 160 } }
        width: hintRow.implicitWidth + Theme.dp(26)
        height: Theme.dp(48)
        // (in the corner: at the middle it would sit on a page's first bubbles)
        x: Theme.dp(22)
        y: Theme.dp(22)
        Shade { target: hintFace; cornerRadius: hintFace.radius; color: "#0B0910"; strength: 0.36; spread: Theme.dp(18); offsetY: Theme.dp(6) }
        SoftRect { id: hintFace; anchors.fill: parent; radius: Theme.dp(16); color: "#FBF8F3" }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
        Row {
            id: hintRow
            anchors.centerIn: parent
            spacing: Theme.dp(14)
            Label { anchors.verticalCenter: parent.verticalCenter; text: qsTr("Click the bubble to correct"); font.pixelSize: Theme.dp(14); font.weight: Font.Bold; color: "#1F1B24" }
            NoteChoice { anchors.verticalCenter: parent.verticalCenter; on: true; text: qsTr("Done"); onClicked: { root.correcting = false; root.takeKeys() } }
        }
    }
    // ---- and its words, beside it ----
    Item {
        id: bubbleNote
        visible: root.bubble !== null
        readonly property rect at: root.bubble ? root.bubble.at : Qt.rect(0, 0, 0, 0)
        readonly property real side: Theme.dp(14)
        readonly property bool rightOf: at.x + at.width + side + width <= root.width - side
        readonly property bool leftOf: at.x - side - width >= side
        width: Theme.dp(330)
        height: bubbleRows.implicitHeight + Theme.dp(30)
        // (at the side with room for it; else under it, or over)
        x: rightOf ? at.x + at.width + side : leftOf ? at.x - side - width : Math.max(side, Math.min(root.width - width - side, at.x + (at.width - width) / 2))
        y: Math.max(side, Math.min(root.height - height - side,
              rightOf || leftOf ? at.y + (at.height - height) / 2 : at.y + at.height + side + height <= root.height - side ? at.y + at.height + side : at.y - height - side))
        function show() {
            bubbleField.text = root.bubble.said
            bubbleField.forceActiveFocus()
            bubbleField.selectAll()
        }
        Shade { target: bubbleFace; cornerRadius: bubbleFace.radius; color: "#0B0910"; strength: 0.4; spread: Theme.dp(20); offsetY: Theme.dp(8) }
        SoftRect { id: bubbleFace; anchors.fill: parent; radius: Theme.dp(20); color: "#FBF8F3" }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => w.accepted = true }
        ColumnLayout {
            id: bubbleRows
            x: Theme.dp(15)
            y: Theme.dp(15)
            width: parent.width - Theme.dp(30)
            spacing: Theme.dp(10)
            // what it said
            Label {
                Layout.fillWidth: true
                visible: text.length > 0
                text: root.bubble ? root.bubble.read : ""
                wrapMode: Text.Wrap
                maximumLineCount: 4
                elide: Text.ElideRight
                font.pixelSize: Theme.dp(13)
                color: "#5C5561"
            }
            T.TextArea {
                id: bubbleField
                Layout.fillWidth: true
                implicitHeight: Math.max(Theme.dp(74), Math.min(Theme.dp(170), contentHeight + Theme.dp(20)))
                clip: true
                padding: Theme.dp(10)
                wrapMode: TextEdit.Wrap
                color: "#1F1B24"
                selectionColor: "#E9C98F"
                selectedTextColor: "#1F1B24"
                font.family: Theme.fontFamily
                font.pixelSize: Theme.dp(15)
                selectByMouse: true
                Accessible.name: qsTr("What the bubble says")
                background: SoftRect {
                    radius: Theme.dp(12)
                    color: "#F3ECE2"
                    border.width: Math.max(1, Theme.dp(1.5))
                    border.color: bubbleField.activeFocus ? "#7A321C" : "#CFC4B6"
                }
                Keys.onPressed: (e) => {
                    if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !(e.modifiers & Qt.ShiftModifier)) { root.endBubble(true); e.accepted = true }
                    else if (e.key === Qt.Key_Escape) { root.endBubble(false); e.accepted = true }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                NoteChoice {
                    visible: !!root.bubble && root.bubble.corrected
                    text: qsTr("As It Was")
                    onClicked: {
                        const b = root.bubble
                        root.endBubble(false)
                        Lens.uncorrect(b.source, root.tFrom, root.tTo, b.index)
                    }
                }
                Item { Layout.fillWidth: true }
                NoteChoice { on: true; text: qsTr("Save"); onClicked: root.endBubble(true) }
            }
        }
    }

    // ---- how it reads: the note (small, by the button that opened it) ----
    Item {
        id: settingsNote
        visible: opacity > 0
        opacity: root.settingsOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        width: Theme.dp(root.tv ? 520 : 332)
        height: noteColumn.implicitHeight + Theme.dp(32)
        x: root.tray ? trayBar.x : parent.width - width - Theme.dp(30)
        y: root.tray ? trayBar.y - height - Theme.dp(18) : root.settingsAt === "top" ? topBar.y + topBar.height + Theme.dp(18)
                                     : Math.max(topBar.y + topBar.height + Theme.dp(18), bottomBar.y - height - Theme.dp(16))
        rotation: Theme.tilt(1)
        // (the light under the pointer: named below instead of the one on)
        property string pointed: ""
        // (a background being put in: where it comes from)
        property bool adding: false
        readonly property string named: pointed !== "" ? pointed : root.ambience
        Shade { target: settingsFace; cornerRadius: Theme.corner(Theme.dp(20)); color: "#0B0910"; strength: 0.36; spread: Theme.dp(20); offsetY: Theme.dp(8) }
        SoftRect {
            id: settingsFace
            anchors.fill: parent
            radius: Theme.dp(20)
            color: "#FBF8F3"
            antialiasing: true
        }
        Rectangle {
            visible: !Theme.sober
            x: (parent.width - width) / 2
            y: -Theme.dp(10)
            width: Theme.dp(64)
            height: Theme.dp(20)
            radius: Theme.dp(3)
            rotation: -3
            antialiasing: true
            color: Qt.rgba(211 / 255, 230 / 255, 191 / 255, 0.95)
        }
        // (the note's own: a click on it is not a click elsewhere)
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => w.accepted = true }
        ColumnLayout {
            id: noteColumn
            x: Theme.dp(16)
            y: Theme.dp(16)
            width: parent.width - Theme.dp(32)
            spacing: Theme.dp(8)
            // the lights, in a row: the one on wears a ring
            RowLayout {
                Layout.fillWidth: true
                spacing: 0
                Repeater {
                    model: ["none", "flexo", "vela", "ventana", "persiana", "hojas", "luna", "lluvia"]
                    delegate: T.AbstractButton {
                        id: lightButton
                        required property string modelData
                        readonly property bool on: root.ambience === modelData
                        Layout.fillWidth: true
                        implicitHeight: Theme.dp(root.tv ? 68 : 42)
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        Accessible.name: root.ambienceNames[modelData]
                        onClicked: root.setPref("ambience", modelData)
                        onHoveredChanged: {
                            if (hovered)
                                settingsNote.pointed = modelData
                            else if (settingsNote.pointed === modelData)
                                settingsNote.pointed = ""
                        }
                        contentItem: Item {
                            AmbienceSwatch {
                                anchors.centerIn: parent
                                kind: lightButton.modelData
                                size: Theme.dp(root.tv ? 46 : 27)
                                ring: lightButton.on
                            }
                        }
                    }
                }
            }
            // its name, and what it is like
            Label {
                Layout.fillWidth: true
                text: (root.ambienceNames[settingsNote.named] || "") + " · " + (root.ambienceLines[settingsNote.named] || "")
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
                // (two lines' room always: the note does not jump as the pointer goes along the lights)
                Layout.preferredHeight: Math.ceil(font.pixelSize * 2.6)
                font.pixelSize: Theme.dp(root.tv ? 17 : 12)
                color: "#5C5561"
            }
            RowLayout {
                visible: root.ambience !== "none"
                Layout.fillWidth: true
                spacing: Theme.dp(10)
                Label {
                    text: qsTr("Strength")
                    font.pixelSize: Theme.dp(root.tv ? 17 : 12.5)
                    font.weight: Font.Bold
                    color: "#1F1B24"
                }
                NoteSlider {
                    Layout.fillWidth: true
                    from: 0.25
                    to: 1
                    value: root.level
                    onMoved: root.setPref("level", value)
                }
                Label {
                    text: Math.round(root.level * 100) + " %"
                    font.pixelSize: Theme.dp(root.tv ? 16 : 12)
                    color: "#5C5561"
                }
            }
            NoteCheck {
                visible: root.ambience === "vela" || root.ambience === "ventana" || root.ambience === "hojas" || root.ambience === "lluvia"
                implicitHeight: Theme.dp(root.tv ? 40 : 28)
                text: qsTr("With movement")
                checked: root.motion
                onToggled: root.setPref("motion", checked)
            }
            // (the places, as small views of them)
            RowLayout {
                visible: root.hasTable
                Layout.fillWidth: true
                Label { Layout.fillWidth: true; text: qsTr("Where You Read"); font.pixelSize: Theme.dp(12.5); font.weight: Font.Bold; color: "#1F1B24" }
                Label { text: root.roomNames[root.room] || ""; font.pixelSize: Theme.dp(12); color: "#5C5561" }
            }
            Grid {
                visible: root.hasTable
                Layout.fillWidth: true
                columns: 4
                columnSpacing: Theme.dp(8)
                rowSpacing: Theme.dp(8)
                Repeater {
                    model: root.hasTable ? ["table", "rain", "tree", "evening", "night", "cocoa", "paper", "black"] : []
                    delegate: T.AbstractButton {
                        id: placeButton
                        required property string modelData
                        readonly property bool on: root.room === modelData
                        width: (settingsNote.width - Theme.dp(32) - 3 * Theme.dp(8)) / 4
                        height: Theme.dp(root.places[modelData] ? 46 : 28)
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        Accessible.name: root.roomNames[modelData]
                        onClicked: root.setPref("room", modelData)
                        contentItem: Item {
                            SoftRect {
                                anchors.fill: parent
                                radius: Theme.dp(12)
                                color: root.rooms[placeButton.modelData]
                                border.width: placeButton.modelData === "paper" ? 1 : 0
                                border.color: "#C9BFB1"
                            }
                            RoundedImage {
                                anchors.fill: parent
                                visible: source.toString() !== ""
                                source: root.settingsOpen && root.places[placeButton.modelData] || ""
                                fillMode: Image.PreserveAspectCrop
                                decodeSize: Qt.size(320, 180)
                                radius: Theme.dp(12)
                            }
                            SoftRect {
                                anchors.fill: parent
                                anchors.margins: -Theme.dp(3)
                                visible: placeButton.on || placeButton.visualFocus || placeButton.hovered
                                radius: Theme.dp(14)
                                color: "transparent"
                                border.width: Theme.dp(2.5)
                                border.color: placeButton.on ? "#33291F" : Theme.alpha("#33291F", 0.3)
                            }
                        }
                    }
                }
            }
            // the room: its four, and the name of the one on
            RowLayout {
                visible: !root.hasTable
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                Label {
                    text: qsTr("The Room")
                    font.pixelSize: Theme.dp(root.tv ? 17 : 12.5)
                    font.weight: Font.Bold
                    color: "#1F1B24"
                }
                Item { Layout.fillWidth: true }
                Repeater {
                    model: ([]).concat([{ key: "night", title: qsTr("Night") }, { key: "cocoa", title: qsTr("Cocoa") },
                            { key: "paper", title: qsTr("Paper") }, { key: "black", title: qsTr("Black") }])
                    delegate: T.AbstractButton {
                        id: roomButton
                        required property var modelData
                        readonly property bool on: root.room === modelData.key
                        implicitWidth: Theme.dp(root.tv ? 44 : 30)
                        implicitHeight: implicitWidth
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        Accessible.name: modelData.title
                        onClicked: root.setPref("room", modelData.key)
                        contentItem: Item {
                            SoftRect {
                                anchors.centerIn: parent
                                width: parent.width - Theme.dp(6)
                                height: width
                                radius: Theme.disc(width)
                                color: root.rooms[roomButton.modelData.key]
                                border.width: roomButton.on ? Theme.dp(3) : Math.max(1, Theme.dp(1))
                                border.color: roomButton.on ? "#7A321C" : "#C9BFB1"
                            }
                        }
                    }
                }
                Label {
                    // (as wide as the longest of their names: the dots stay where they are)
                    Layout.preferredWidth: Theme.dp(root.tv ? 76 : 50)
                    text: ({ table: qsTr("Table"), night: qsTr("Night"), cocoa: qsTr("Cocoa"), paper: qsTr("Paper"), black: qsTr("Black") })[root.room] || ""
                    elide: Text.ElideRight
                    font.pixelSize: Theme.dp(root.tv ? 16 : 12)
                    color: "#5C5561"
                }
            }
            // backgrounds put in: an artist's, or one's own picture
            RowLayout {
                visible: !root.tv
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                Label { Layout.fillWidth: true; text: qsTr("Yours and from Artists"); font.pixelSize: Theme.dp(12.5); font.weight: Font.Bold; color: "#1F1B24" }
                Label { visible: root.ownRoom !== null; Layout.maximumWidth: Theme.dp(150); elide: Text.ElideRight; text: root.ownRoom ? root.ownRoom.name : ""; font.pixelSize: Theme.dp(12); color: "#5C5561" }
            }
            Flickable {
                id: ownShelf
                visible: !root.tv
                Layout.fillWidth: true
                // (two rows of them in sight; the rest, further down)
                implicitHeight: Math.min(contentHeight, 2 * Theme.dp(46) + Theme.dp(20))
                contentHeight: ownGrid.implicitHeight + Theme.dp(6)
                clip: contentHeight > height
                boundsBehavior: Flickable.StopAtBounds
                Grid {
                    id: ownGrid
                    y: Theme.dp(3)
                    columns: 4
                    columnSpacing: Theme.dp(8)
                    rowSpacing: Theme.dp(8)
                    Repeater {
                        model: root.settingsOpen && !root.tv ? Rooms.list : []
                        delegate: T.AbstractButton {
                            id: ownButton
                            required property var modelData
                            readonly property bool on: root.room === modelData.key
                            width: (settingsNote.width - Theme.dp(32) - 3 * Theme.dp(8)) / 4
                            height: Theme.dp(46)
                            hoverEnabled: true
                            focusPolicy: Qt.TabFocus
                            Accessible.name: modelData.artist ? qsTr("%1, by %2").arg(modelData.name).arg(modelData.artist) : modelData.name
                            onClicked: root.setPref("room", modelData.key)
                            contentItem: Item {
                                RoundedImage {
                                    anchors.fill: parent
                                    source: ownButton.modelData.page
                                    fillMode: Image.PreserveAspectCrop
                                    decodeSize: Qt.size(320, 180)
                                    radius: Theme.dp(12)
                                }
                                SoftRect {
                                    anchors.fill: parent
                                    visible: ownButton.on || ownButton.visualFocus || ownButton.hovered
                                    radius: Theme.dp(12)
                                    color: "transparent"
                                    border.width: Theme.dp(2.5)
                                    border.color: ownButton.on ? "#33291F" : Theme.alpha("#33291F", 0.3)
                                }
                            }
                        }
                    }
                    // the way in for another
                    T.AbstractButton {
                        id: addRoom
                        width: (settingsNote.width - Theme.dp(32) - 3 * Theme.dp(8)) / 4
                        height: Theme.dp(46)
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        enabled: !Rooms.busy
                        Accessible.name: qsTr("Add a Background")
                        onClicked: settingsNote.adding = !settingsNote.adding
                        background: SoftRect {
                            radius: Theme.dp(12)
                            color: addRoom.hovered || settingsNote.adding ? "#EFE7DC" : "#F5EEE4"
                            border.width: Math.max(1, Theme.dp(1.5))
                            border.color: addRoom.visualFocus ? "#33291F" : "#CFC4B6"
                        }
                        contentItem: IconLabel {
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: Icons.add
                            font.pixelSize: Theme.dp(16)
                            color: "#5C5561"
                        }
                    }
                }
            }
            // whose it is, and out with it
            RowLayout {
                visible: root.ownRoom !== null && !settingsNote.adding
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                Label {
                    id: byline
                    readonly property string link: root.ownRoom && root.ownRoom.link || ""
                    Layout.fillWidth: true
                    elide: Text.ElideRight
                    text: !root.ownRoom ? "" : root.ownRoom.artist ? qsTr("By %1").arg(root.ownRoom.artist) + (root.ownRoom.license ? " · " + root.ownRoom.license : "") : qsTr("A picture of yours")
                    font.pixelSize: Theme.dp(12)
                    font.weight: link ? Font.Bold : Font.Normal
                    font.underline: link !== "" && bylineArea.containsMouse
                    color: link ? "#7A321C" : "#5C5561"
                    Accessible.role: link ? Accessible.Link : Accessible.StaticText
                    MouseArea {
                        id: bylineArea
                        enabled: byline.link !== ""
                        width: Math.min(parent.width, parent.contentWidth)
                        height: parent.height
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Qt.openUrlExternally(byline.link)
                    }
                    Tip { visible: bylineArea.containsMouse; text: byline.link }
                }
                NoteChoice {
                    text: qsTr("Remove")
                    onClicked: { const key = root.ownRoom.key; root.setPref("room", root.hasTable ? "table" : "night"); Rooms.remove(key) }
                }
            }
            // from a file, or from its link
            RowLayout {
                visible: settingsNote.adding && !root.tv
                Layout.fillWidth: true
                spacing: Theme.dp(6)
                NoteChoice { text: qsTr("From a File…"); enabled: !Rooms.busy; onClicked: Rooms.choose() }
                T.TextField {
                    id: roomLink
                    Layout.fillWidth: true
                    implicitHeight: Theme.dp(30)
                    leftPadding: Theme.dp(10)
                    rightPadding: Theme.dp(10)
                    verticalAlignment: TextInput.AlignVCenter
                    enabled: !Rooms.busy
                    color: "#1F1B24"
                    selectionColor: "#E9C98F"
                    selectedTextColor: "#1F1B24"
                    font.family: Theme.fontFamily
                    font.pixelSize: Theme.dp(12.5)
                    selectByMouse: true
                    Accessible.name: qsTr("Or its link")
                    background: SoftRect {
                        radius: Theme.dp(10)
                        color: "#F3ECE2"
                        border.width: Math.max(1, Theme.dp(1.5))
                        border.color: roomLink.activeFocus ? "#7A321C" : "#CFC4B6"
                        Label {
                            visible: roomLink.text === ""
                            anchors.fill: parent
                            anchors.leftMargin: Theme.dp(10)
                            verticalAlignment: Text.AlignVCenter
                            elide: Text.ElideRight
                            text: Rooms.busy ? qsTr("Getting it…") : qsTr("Or its link")
                            font.pixelSize: roomLink.font.pixelSize
                            color: "#5C5561"
                        }
                    }
                    function send() {
                        const link = text.trim()
                        if (link === "")
                            return
                        text = ""
                        root.takeKeys()
                        Rooms.install(link)
                    }
                    Keys.onReturnPressed: send()
                    Keys.onEnterPressed: send()
                    Connections {
                        target: root
                        function onSettingsOpenChanged() { if (!root.settingsOpen) { settingsNote.adding = false; if (roomLink.activeFocus) root.takeKeys() } }
                    }
                }
            }
            Label {
                id: roomError
                visible: text !== "" && !root.tv
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                font.pixelSize: Theme.dp(12)
                color: "#9C2F1E"
                Connections {
                    target: Rooms
                    enabled: root.visible
                    function onInstalled(key, name) { roomError.text = ""; settingsNote.adding = false; root.setPref("room", key) }
                    function onFailed(why) { roomError.text = why }
                }
                Connections {
                    target: settingsNote
                    function onAddingChanged() { roomError.text = "" }
                }
            }
            RowLayout {
                visible: root.mode === "strip" && !root.tray
                Layout.fillWidth: true
                spacing: Theme.dp(10)
                Label {
                    text: qsTr("Strip width")
                    font.pixelSize: Theme.dp(root.tv ? 17 : 12.5)
                    font.weight: Font.Bold
                    color: "#1F1B24"
                }
                NoteSlider {
                    Layout.fillWidth: true
                    from: 0.4
                    to: 1
                    value: root.stripWidth
                    onMoved: root.setPref("stripWidth", value)
                }
            }
        }
    }
    component NoteSlider: T.Slider {
        focusPolicy: Qt.NoFocus
        id: ns
        implicitHeight: Theme.dp(26)
        implicitWidth: Theme.dp(160)
        background: SoftRect {
            x: ns.leftPadding
            y: ns.topPadding + ns.availableHeight / 2 - height / 2
            width: ns.availableWidth
            height: Theme.dp(5)
            radius: Theme.pill(height)
            color: "#E6DCD0"
            Rectangle { width: ns.visualPosition * parent.width; height: parent.height; radius: height / 2; color: "#7A321C" }
        }
        handle: Rectangle {
            x: ns.leftPadding + ns.visualPosition * (ns.availableWidth - width)
            y: ns.topPadding + ns.availableHeight / 2 - height / 2
            width: Theme.dp(16)
            height: width
            radius: width / 2
            color: "#7A321C"
            border.width: Theme.dp(3)
            border.color: "#FBF8F3"
        }
    }
    component NoteCheck: T.AbstractButton {
        id: nc
        checkable: true
        implicitHeight: Theme.dp(36)
        implicitWidth: ncRow.implicitWidth
        Accessible.name: text
        contentItem: Row {
            id: ncRow
            spacing: Theme.dp(10)
            SoftRect {
                anchors.verticalCenter: parent.verticalCenter
                width: Theme.dp(20)
                height: width
                radius: Theme.dp(6)
                color: nc.checked ? "#7A321C" : "transparent"
                border.width: Theme.dp(2)
                border.color: "#7A321C"
                IconLabel {
                    anchors.centerIn: parent
                    visible: nc.checked
                    text: Icons.check
                    font.pixelSize: Theme.dp(12)
                    color: "#FBF8F3"
                }
            }
            Label {
                anchors.verticalCenter: parent.verticalCenter
                text: nc.text
                font.pixelSize: Theme.dp(13.5)
                font.weight: Font.Bold
                color: "#1F1B24"
            }
        }
    }

    // ---- how the pages go: the note ----
    Item {
        id: layoutNote
        visible: opacity > 0
        opacity: root.layoutOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        width: Theme.dp(316)
        height: layoutColumn.implicitHeight + Theme.dp(34)
        x: trayBar.x + Theme.dp(120)
        y: trayBar.y - height - Theme.dp(18)
        rotation: Theme.tilt(-0.8)
        Shade { target: layoutFace; cornerRadius: Theme.corner(Theme.dp(20)); color: "#0B0910"; strength: 0.36; spread: Theme.dp(20); offsetY: Theme.dp(8) }
        SoftRect { id: layoutFace; anchors.fill: parent; radius: Theme.dp(20); color: "#FBF8F3"; antialiasing: true }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: (w) => w.accepted = true }
        ColumnLayout {
            id: layoutColumn
            x: Theme.dp(16)
            y: Theme.dp(17)
            width: parent.width - Theme.dp(32)
            spacing: Theme.dp(12)
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.dp(8)
                Repeater {
                    model: [{ key: "page", title: qsTr("Page") }, { key: "spread", title: qsTr("Two Pages") }, { key: "strip", title: qsTr("Strip") }]
                    delegate: T.AbstractButton {
                        id: way
                        required property var modelData
                        readonly property bool on: root.mode === modelData.key
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: Theme.dp(88)
                        hoverEnabled: true
                        focusPolicy: Qt.TabFocus
                        Accessible.name: modelData.title
                        onClicked: root.setPref("mode", modelData.key)
                        background: SoftRect {
                            radius: Theme.dp(15)
                            color: way.on ? "#F0E3CB" : way.hovered ? "#F5EDDF" : "transparent"
                            border.width: way.on || way.visualFocus ? Theme.dp(2) : 0
                            border.color: "#33291F"
                        }
                        contentItem: Item {
                            Image {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: Theme.dp(6)
                                height: Theme.dp(50)
                                width: implicitHeight > 0 ? height * implicitWidth / implicitHeight : height
                                source: "qrc:/reading/pages-" + way.modelData.key + ".png"
                                mipmap: true
                            }
                            Label {
                                anchors.horizontalCenter: parent.horizontalCenter
                                y: parent.height - height - Theme.dp(4)
                                text: way.modelData.title
                                font.pixelSize: Theme.dp(12.5)
                                font.weight: Font.Bold
                                color: "#1F1B24"
                            }
                        }
                    }
                }
            }
            Flow {
                visible: root.mode !== "strip"
                Layout.fillWidth: true
                spacing: Theme.dp(6)
                NoteChoice { text: qsTr("Left to Right"); on: !root.rtl; onClicked: root.setPref("direction", "ltr") }
                NoteChoice { text: qsTr("Right to Left"); on: root.rtl; onClicked: root.setPref("direction", "rtl") }
            }
            Flow {
                visible: root.mode === "page"
                Layout.fillWidth: true
                spacing: Theme.dp(6)
                NoteChoice { text: qsTr("Fit Height"); on: root.fit !== "width"; onClicked: root.setPref("fit", "height") }
                NoteChoice { text: qsTr("Fit Width"); on: root.fit === "width"; onClicked: root.setPref("fit", "width") }
            }
            RowLayout {
                visible: root.mode === "strip"
                Layout.fillWidth: true
                spacing: Theme.dp(10)
                Label { text: qsTr("Strip width"); font.pixelSize: Theme.dp(12.5); font.weight: Font.Bold; color: "#1F1B24" }
                NoteSlider { Layout.fillWidth: true; from: 0.4; to: 1; value: root.stripWidth; onMoved: root.setPref("stripWidth", value) }
            }
        }
    }

    // ---- the chapters: a list to jump to ----
    Item {
        id: chapterNote
        visible: opacity > 0
        opacity: root.chaptersOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 180 } }
        width: Theme.dp(root.tv ? 520 : 360)
        height: Math.min(parent.height - (root.tray ? trayBar.height + Theme.dp(130) : topBar.height + Theme.dp(120)), chapterList.contentHeight + Theme.dp(78))
        x: root.tray ? trayBar.x + trayBar.width - width : parent.width - width - Theme.dp(30)
        y: root.tray ? trayBar.y - height - Theme.dp(18) : topBar.y + topBar.height + Theme.dp(22)
        rotation: Theme.tilt(-0.8)
        Shade { target: chapterFace; cornerRadius: Theme.corner(Theme.dp(24)); color: "#0B0910"; strength: 0.36; spread: Theme.dp(20); offsetY: Theme.dp(8) }
        SoftRect {
            id: chapterFace
            anchors.fill: parent
            radius: Theme.dp(24)
            color: "#FBF8F3"
            antialiasing: true
        }
        // (the note's own: a click on it is not a click elsewhere)
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }
        Label {
            x: Theme.dp(20)
            y: Theme.dp(18)
            text: qsTr("Chapters")
            font.pixelSize: Theme.dp(root.tv ? 26 : 19)
            font.weight: Font.ExtraBold
            color: "#1F1B24"
        }
        ListView {
            id: chapterList
            x: Theme.dp(10)
            y: Theme.dp(58)
            width: parent.width - Theme.dp(20)
            height: parent.height - y - Theme.dp(12)
            clip: true
            model: root.chaptersOpen ? root.chapters : []
            currentIndex: root.chapterIndex
            onVisibleChanged: if (visible) positionViewAtIndex(Math.max(0, root.chapterIndex), ListView.Center)
            boundsBehavior: Flickable.StopAtBounds
            readonly property var readMap: root.chaptersOpen ? Reader.readMap(root.workKey) : ({})
            delegate: T.AbstractButton {
                required property var modelData
                required property int index
                width: chapterList.width
                implicitHeight: Theme.dp(root.tv ? 56 : 40)
                hoverEnabled: true
                onClicked: { root.chaptersOpen = false; root.load(modelData) }
                background: SoftRect {
                    radius: Theme.dp(10)
                    color: index === root.chapterIndex ? "#F3E2D6" : parent.hovered ? "#F1EBE1" : "transparent"
                    // (the controller's, in TV mode)
                    border.width: root.tv && index === root.chapterCursor ? Theme.dp(3) : 0
                    border.color: "#1F1B24"
                }
                contentItem: RowLayout {
                    spacing: Theme.dp(10)
                    Label {
                        Layout.leftMargin: Theme.dp(10)
                        Layout.preferredWidth: Theme.dp(44)
                        text: modelData.number > 0 ? String(modelData.number) : String(index + 1)
                        font.pixelSize: Theme.dp(root.tv ? 19 : 14)
                        font.weight: Font.ExtraBold
                        color: "#7A321C"
                    }
                    Label {
                        Layout.fillWidth: true
                        text: modelData.title || qsTr("Chapter %1").arg(modelData.number || index + 1)
                        elide: Text.ElideRight
                        font.pixelSize: Theme.dp(root.tv ? 19 : 13.5)
                        font.weight: Font.DemiBold
                        color: chapterList.readMap[modelData.id] ? "#8A8090" : "#1F1B24"
                    }
                    Label {
                        Layout.rightMargin: Theme.dp(10)
                        visible: chapterList.readMap[modelData.id] === true
                        text: "✓"
                        font.pixelSize: Theme.dp(13)
                        font.weight: Font.Bold
                        color: "#2E4C17"
                    }
                }
            }
        }
    }

    // ---- TV mode: what the controller's buttons do here ----
    Rectangle {
        id: tvHints
        visible: root.tv && opacity > 0
        opacity: root.chrome || root.chaptersOpen ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200 } }
        anchors.horizontalCenter: parent.horizontalCenter
        y: root.chrome ? bottomBar.y - height - TvStyle.px(18) : parent.height - height - TvStyle.px(40)
        z: 20
        height: TvStyle.px(58)
        width: tvHintRow.implicitWidth + TvStyle.px(48)
        radius: height / 2
        color: Qt.rgba(0.08, 0.06, 0.11, 0.86)
        Row {
            id: tvHintRow
            anchors.centerIn: parent
            spacing: TvStyle.px(26)
            Repeater {
                model: root.chaptersOpen
                       ? [{ a: "accept", t: qsTr("Read") }, { a: "prev", b: "next", t: qsTr("Ten at a time") },
                          { a: "back", t: qsTr("Close") }]
                       : zoom.scale > 1
                       ? [{ a: "up", t: qsTr("Move") }, { a: "pageUp", b: "pageDown", t: qsTr("Zoom") },
                          { a: "back", t: qsTr("Whole page") }]
                       : [{ a: "left", b: "right", t: qsTr("Page") }, { a: "prev", b: "next", t: qsTr("Chapter") },
                          { a: "sections", t: qsTr("Chapters") }, { a: "pageUp", b: "pageDown", t: root.mode === "strip" ? qsTr("Scroll") : qsTr("Zoom") },
                          { a: "play", t: root.mode === "strip" ? qsTr("Auto-scroll") : qsTr("Hide") }, { a: "options", t: qsTr("Lighting") }, { a: "menu", t: qsTr("Layout") },
                          { a: "back", t: qsTr("Back") }]
                delegate: Row {
                    required property var modelData
                    spacing: TvStyle.px(9)
                    TvGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        action: modelData.a
                        size: TvStyle.px(30)
                        ink: "#FBF8F3"
                        inkOn: "#1F1B24"
                    }
                    TvGlyph {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !!modelData.b
                        action: modelData.b || "accept"
                        size: TvStyle.px(30)
                        ink: "#FBF8F3"
                        inkOn: "#1F1B24"
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: modelData.t
                        color: "#E9E2F0"
                        font.family: TvStyle.font
                        font.pixelSize: TvStyle.px(20)
                        font.weight: Font.DemiBold
                    }
                }
            }
        }
    }
}
