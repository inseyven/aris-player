// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS design tokens (Main.dc.html, Player.dc.html, Video.dc.html, Settings.dc.html)
pragma Singleton
import QtQuick
import VISIV.Core

QtObject {
    id: theme

    // when a menu or a panel last went away: the click outside that closed it
    // does nothing else (the video does not pause for it)
    property real popupClosedAt: 0

    // dialogs open (while one is, Escape closes it: the window's shortcut waits)
    property int openDialogs: 0
    // Leer's reader open: its keys are its own (the player's shortcuts wait)
    property bool readerOpen: false
    // grids with items picked (several at once): Escape lets them go
    property int pickingViews: 0
    signal clearPicksRequested()

    // ---- scale ----
    readonly property real scale: Settings.interfaceScale
    function dp(px) { return Math.round(px * scale) }
    // a shortcut as this system writes it ("Ctrl+Shift+O": "⇧⌘O" on a Mac)
    function keys(text) {
        return !Platform.mac ? text : String(text).replace(/(Ctrl|Strg)\+(Shift|Umschalt|Maj|Mayús|Maiusc)\+/g, "⇧⌘").replace(/(Ctrl|Strg)\+/g, "⌘").replace(/(Shift|Umschalt|Maj|Mayús|Maiusc)\+/g, "⇧")
    }

    // ---- appearance ----
    // ARIS: the mood (the paper the app is printed on) as chosen; a night
    // mood (Blueberry, Fig, Moss, Ink, Cocoa) when chosen, or at night (the
    // system in dark mode) with "… at night" (Settings.theme 0; 2 is the old Dark)
    // the sober style: neutral grounds (Stone, Graphite), the notes plain and
    // still, no stickers, print, grain, honey or holidays (the cozy choices
    // stay as they were, for when it is cozy again)
    // what the app calls itself inside; outside, its whole name (Qt.application.displayName)
    readonly property string appName: "Aris"
    readonly property bool sober: Settings.style === 1
    readonly property bool chosenDark: sober ? !!(moods[Settings.soberMood] && moods[Settings.soberMood].dark)
                                             : !!(moods[Settings.mood] && moods[Settings.mood].dark)
    // (TV mode: always the night, a TV is watched in a dim room)
    property bool forceNight: false
    readonly property bool dark: chosenDark || Settings.theme === 2 || forceNight
                                 || (Settings.theme === 0 && Platform.darkSystemTheme)

    // 0 (opaque) .. 1 (clear)
    readonly property real transparency: Settings.reduceTransparency ? 0 : Settings.transparency / 100
    // (the other app's surfaces, kept for the components it shares)
    readonly property real sidebarAlpha: 1
    readonly property real contentAlpha: 1
    readonly property real barAlpha: Settings.reduceTransparency ? 1 : 0.9 - 0.55 * transparency

    // ---- the window: paper, or a sheet of tinted glass over the desktop ----
    // (Reduce transparency: paper)
    readonly property int material: Settings.reduceTransparency ? 0 : Math.max(0, Math.min(2, Settings.windowMaterial))
    readonly property bool glass: material > 0
    // the desktop shows through the window (blurred, Windows 10 and 11);
    // elsewhere the glass is drawn opaque, its tint and its grid kept
    readonly property bool desktopBlur: glass && Platform.backdropAvailable
    readonly property real clarity: Math.max(0, Math.min(1, Settings.glassClarity / 100))
    // how much Windows blurs the desktop behind the glass (Settings.glassBlur:
    // 0 light, 1 frosted, 2 Windows 11 acrylic) as Platform.setWindowBackdrop's
    // style (0 light, 1 Windows 11 acrylic, 2 frosted)
    readonly property int blurStyle: Settings.glassBlur === 0 ? 0
                                     : Settings.glassBlur === 2 && Platform.systemBackdrop ? 1 : 2
    readonly property var glassTints: ({
        lavender: "#DCCBFA", mint: "#C9EBDD", peach: "#F9C9B6", butter: "#FCE2A6", sky: "#CFE0F7"
    })
    readonly property var glassTintOrder: ["lavender", "mint", "peach", "butter", "sky"]
    readonly property color glassTint: sober ? (dark ? "#9AA1AC" : "#D5D8DD") : (glassTints[Settings.glassTint] || glassTints.peach)
    // the glass: the mood's ground with the tint in it
    readonly property color glassBase: glass ? mix(ground, glassTint, dark ? 0.08 : 0.45) : ground
    readonly property real groundAlpha: !desktopBlur ? 1
                                        : material === 1 ? 0.9 - 0.45 * clarity : 0.62 - 0.42 * clarity
    // what the window is painted with (behind the rail and the sheet)
    readonly property color groundFill: alpha(glassBase, groundAlpha)
    // the settings' window: denser glass (it lies over the main window,
    // which should not show through it as much as the desktop does)
    readonly property real settingsGroundAlpha: groundAlpha + (1 - groundAlpha) * 0.6
    readonly property color settingsGroundFill: alpha(glassBase, settingsGroundAlpha)
    // the sheet the pages lie on: milky glass over the window's glass (on
    // Blueberry a deeper, denser night than the notes, so they stand out)
    readonly property color sheetBase: dark ? mix(mix(mood.sheet, glassTint, 0.04), honey, _warm * 0.85) : paper
    readonly property real sheetAlpha: !glass ? 1
                                       : desktopBlur ? (dark ? (material === 1 ? 0.9 - 0.16 * clarity : 0.82 - 0.22 * clarity)
                                                             : (material === 1 ? 0.62 - 0.2 * clarity : 0.5 - 0.22 * clarity))
                                       : (dark ? 0.82 : 0.55)
    readonly property color sheetFill: glass ? alpha(sheetBase, sheetAlpha) : paper
    // what lies under the sheet, as one color (for what has to paint over it)
    readonly property color sheetSeen: glass ? mix(glassBase, sheetBase, sheetAlpha) : paper
    // the grid on the glass: 0 none, 1 grid, 2 graph, 3 dots, 4 notebook,
    // 5 cross, 6 isometric dots, 7 honeycomb, 8 bias, 9 millimetre
    // 10.. the holidays' (a motif): cobwebs, pumpkins and candy, snowflakes,
    // ornaments and gifts, blossoms, eggs and bunnies
    // (while a holiday is on, its grid: the one of its two chosen, else its first)
    readonly property int chosenPattern: Math.max(0, Math.min(15, Settings.glassPattern))
    readonly property bool festiveGridOn: festiveOn && Settings.festiveGrid
    readonly property int pattern: !glass || sober ? 0
                                   : festiveGridOn && festiveSet.grids.indexOf(chosenPattern) < 0 ? festiveSet.grids[0] : chosenPattern
    readonly property var patternNames: [qsTr("None"), qsTr("Grid"), qsTr("Graph"), qsTr("Dots"), qsTr("Notebook"),
                                         qsTr("Cross"), qsTr("Isometric"), qsTr("Honeycomb"), qsTr("Bias"), qsTr("Millimetre"),
                                         qsTr("Cobwebs"), qsTr("Pumpkins & candy"), qsTr("Snowflakes"), qsTr("Gift wrap"),
                                         qsTr("Blossoms"), qsTr("Eggs & bunnies")]
    readonly property var patternMotifs: ({ 10: "motif-webs", 11: "motif-spooky", 12: "motif-snow", 13: "motif-ornaments",
                                            14: "motif-blossoms", 15: "motif-eggs" })
    // the night moods print their grid in their own pastel
    readonly property color patternColor: dark ? (mood.pattern || "#DCCBFA") : "#FFFFFF"
    readonly property color patternMargin: dark ? Qt.rgba(242 / 255, 176 / 255, 208 / 255, 0.6) : Qt.rgba(242 / 255, 160 / 255, 168 / 255, 0.85)
    readonly property real patternCell: dp(24)
    // how strong its lines are on the window, on the sheet, on a small glass note
    readonly property real groundPattern: dark ? 0.16 : (material === 2 ? 0.55 : 0.7)
    // (the sheet the pages lie on keeps clean, unless asked for the grid too)
    readonly property real sheetPattern: !Settings.sheetPattern ? 0 : dark ? 0.1 : 0.85
    readonly property real notePattern: dark ? 0.2 : 0.75
    readonly property color glassEdge: dark ? Qt.rgba(243 / 255, 237 / 255, 250 / 255, 0.1) : Qt.rgba(1, 1, 1, 0.7)

    // ---- the notes ----
    // the print: 0 off, 1 fine, 2 rich
    readonly property real printAmount: sober ? 0 : [0, 1, 1.8][Math.max(0, Math.min(2, Settings.notePrint))]
    // the paper: 0 smooth, 1 cotton, 2 washi
    readonly property int paperKind: sober ? 0 : Math.max(0, Math.min(2, Settings.paperTexture))
    readonly property real paperGrain: paperKind === 0 ? 0 : (dark ? 0.022 : 0.028) * (paperKind === 2 ? 1.4 : 1)
    // cozy touches: a little askew, stickers for what is new
    readonly property bool askew: Settings.askew && !sober
    function tilt(degrees) { return askew ? degrees : 0 }
    readonly property bool stickers: Settings.stickers && !sober
    // the sheet of stickers is out (StickerSheet): the ones on the pages can be moved
    property bool sticking: false
    // Holiday decorations: stickers around the app (on the cards, by the
    // name, floating in the rail, on the note), a decoration in the sheet's
    // corner, a grid and a night or spring mood of their own. Each in its
    // season (Settings.festive 2), or one of them always (1: festiveTheme).
    readonly property var festiveOrder: ["halloween", "christmas", "easter"]
    readonly property var festiveNames: ({ halloween: qsTr("Halloween"), christmas: qsTr("Christmas"), easter: qsTr("Easter") })
    // Easter Sunday of a year (the Gregorian computus)
    function easterSunday(y) {
        const a = y % 19, b = Math.floor(y / 100), c = y % 100, d = Math.floor(b / 4), e = b % 4
        const f = Math.floor((b + 8) / 25), g = Math.floor((b - f + 1) / 3), h = (19 * a + b - d - g + 15) % 30
        const i = Math.floor(c / 4), k = c % 4, l = (32 + 2 * e + 2 * i - h - k) % 7
        const m = Math.floor((a + 11 * h + 22 * l) / 451)
        const month = Math.floor((h + l - 7 * m + 114) / 31), day = ((h + l - 7 * m + 114) % 31) + 1
        return new Date(y, month - 1, day)
    }
    // the holiday of a day: Halloween from mid October to 2 November,
    // Christmas from 1 December to Epiphany, Easter from Palm Sunday to the
    // Monday after its octave
    function festiveOf(d) {
        const m = d.getMonth(), day = d.getDate()
        if ((m === 9 && day >= 15) || (m === 10 && day <= 2))
            return "halloween"
        if (m === 11 || (m === 0 && day <= 6))
            return "christmas"
        const e = easterSunday(d.getFullYear()), dayMs = 86400000
        const t = new Date(d.getFullYear(), m, day).getTime()
        if (t >= e.getTime() - 7 * dayMs && t <= e.getTime() + 8 * dayMs)
            return "easter"
        return ""
    }
    readonly property string festive: {
        if (sober)
            return ""
        if (Settings.festive === 1)
            return festiveOrder.indexOf(Settings.festiveTheme) >= 0 ? Settings.festiveTheme : "halloween"
        if (Settings.festive !== 2)
            return ""
        const now = festiveOf(new Date())
        return Settings.festiveOff.indexOf(now) >= 0 ? "" : now
    }
    readonly property bool festiveOn: festive !== ""
    // ---- the valley (ValleyProvider) ----
    // each section's place in it: its sky (the header's color, its bookmarks')
    readonly property var valleySkies: ({ home: "#FBE0A0", video: "#F9C9B6", music: "#DDD0FA", lists: "#F9D3E4", explore: "#CBEBDD", settings: "#D3DFF3",
                                          studio: "#C6DDF5", read: "#DDEBCB", discover: "#BFD9F2", calendar: "#BFE4E6", addons: "#F2E2B8" })
    function valleyPlace(section, page) {
        const kind = String(page || "").split("|")[0]
        return kind === "calendar" || kind === "discover" ? kind : valleySkies[section] ? section : "home"
    }
    function valleySky(place) {
        const day = festive === "christmas" ? "#D3E2F4" : festive === "halloween" ? "#F3B064" : festive === "easter" ? "#CFE8F2" : valleySkies[place] || valleySkies.home
        return dark ? mix(day, "#1F244C", 0.82) : day
    }
    // (`size`: how large its things are, in hundredths; 0 without them)
    function valleyScene(place, size) {
        return "image://valley/scene-" + place + "-" + (festive || "none") + "-" + (dark ? 1 : 0) + "-" + Math.round(dp(100))
               + "-" + String(valleySky(place)).slice(-6) + "-" + size
    }
    readonly property bool halloween: festive === "halloween"
    // its stickers: one for each section's card (`hang`: the one hanging from
    // the card's edge on a thread), by the name, floating in the rail, on the
    // note; its corner, its grids and its mood
    readonly property var festiveSets: ({
        halloween: { cards: { home: "pumpkin", music: "bat", video: "ghost", read: "moon", explore: "spider", lists: "candy", settings: "hat" },
                     hang: "spider", name: "bat", float: "ghost", note: "corn", corner: "cobweb", grids: [10, 11], mood: "pumpkin",
                     hero: "pumpkin" },
        christmas: { cards: { home: "tree", music: "bell", video: "gift", read: "star", explore: "bauble", lists: "candycane", settings: "stocking" },
                     hang: "bauble", name: "star", float: "snowman", note: "gingerbread", corner: "corner-snow", grids: [13, 12], mood: "evergreen",
                     hero: "tree" },
        easter:    { cards: { home: "basket", music: "chick", video: "tulip", read: "flower", explore: "egghang", lists: "carrot", settings: "butterfly" },
                     hang: "egghang", name: "flower", float: "bunny", note: "egg", corner: "corner-blossom", grids: [14, 15], mood: "blossom",
                     hero: "bunny" }
    })
    readonly property var festiveSet: festiveSets[festive] || festiveSets.halloween
    // (what was here before: the cards' stickers of Halloween)
    readonly property var halloweenStickers: festiveSet.cards

    // ---- warmer after sunset ----
    // 0 by day .. 1 in the evening and at night (the paper takes some honey),
    // from about the sunset of the month (central Europe, summer time) to the
    // sunrise, with an hour to come and go
    property real warmth: 0
    function updateWarmth() {
        if (!Settings.warmEvening) {
            warmth = 0
            return
        }
        const now = new Date()
        const m = now.getMonth()
        const h = now.getHours() + now.getMinutes() / 60
        const sunset = [16.7, 17.5, 18.3, 20.0, 20.7, 21.2, 21.1, 20.4, 19.4, 18.3, 16.6, 16.2][m]
        const sunrise = [8.0, 7.4, 6.5, 6.4, 5.5, 5.0, 5.2, 5.9, 6.7, 7.4, 7.2, 7.8][m]
        const ramp = (a, b, x) => { const t = Math.max(0, Math.min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
        warmth = h >= 12 ? ramp(sunset - 0.75, sunset + 0.75, h) : 1 - ramp(sunrise - 0.5, sunrise + 0.75, h)
    }
    property Timer _clock: Timer {
        interval: 60000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: theme.updateWarmth()
    }
    property Connections _warmSetting: Connections {
        target: Settings
        function onWarmEveningChanged() { theme.updateWarmth() }
    }

    // ---- colors ----
    // the accent (the song playing in a list, a switch that is on, a focus
    // ring…): the mood's own stamp, made legible where it is used below
    readonly property color accentSource: mood.stamp

    // WCAG contrast
    function luminance(c) {
        const f = (v) => v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4)
        return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b)
    }
    function contrast(a, b) {
        const la = luminance(a) + 0.05, lb = luminance(b) + 0.05
        return la > lb ? la / lb : lb / la
    }
    // `c` (a color or "#RRGGBB") with alpha `a`
    // ---- over the video, on an HDR display (Windows) ----
    // The controls are a clear window over the picture's, and with HDR on
    // Windows mixes the two in light, not in the values of the colors as it
    // does without it: a dark glass let far more of the picture through, and a
    // faint cream shone. The same look, told for that mix: what is dark a
    // little denser; what is light, the tone it would have had, nearly solid.
    // (only for what lies straight on the video: inside a pane nothing changes)
    readonly property bool lightMix: Platform.windows && Platform.hdrDisplay
    function denser(a) { return lightMix ? 1 - Math.pow(1 - a, 2.2) : a }
    function onVideo(c, a) {
        const k = Qt.lighter(c, 1.0), t = a === undefined ? k.a : a
        if (!lightMix || t <= 0 || t >= 1)
            return Qt.rgba(k.r, k.g, k.b, t)
        const l = 0.2126 * k.r + 0.7152 * k.g + 0.0722 * k.b
        if (l > 0.5)
            return Qt.rgba(0.12 + (k.r - 0.12) * t, 0.105 + (k.g - 0.105) * t, 0.10 + (k.b - 0.10) * t, 0.9)
        const d = Math.min(1, (1 - Math.pow(1 - t + l * t, 2.2)) / (1 - Math.pow(l, 2.2)))
        // (a panel to read on: not even the brightest of an HDR picture through it)
        return Qt.rgba(k.r, k.g, k.b, t >= 0.75 ? Math.max(d, 0.985) : d)
    }
    function alpha(c, a) { const k = Qt.lighter(c, 1.0); return Qt.rgba(k.r, k.g, k.b, a) }
    function mix(a, b, t) {
        const x = Qt.lighter(a, 1.0), y = Qt.lighter(b, 1.0)
        return Qt.rgba(x.r + (y.r - x.r) * t, x.g + (y.g - x.g) * t, x.b + (y.b - x.b) * t, 1)
    }
    // `c`, lightened or darkened just enough to stand out from `bg`
    function withContrast(c, bg, ratio) {
        if (contrast(c, bg) >= ratio)
            return Qt.rgba(c.r, c.g, c.b, 1)
        const toward = luminance(bg) < 0.25 ? Qt.rgba(1, 1, 1, 1) : Qt.rgba(0, 0, 0, 1)
        for (let t = 0.06; t < 1; t += 0.06) {
            const m = mix(c, toward, t)
            if (contrast(m, bg) >= ratio)
                return m
        }
        return toward
    }

    // on the page background, in the theme
    readonly property color accent: withContrast(accentSource, contentBase, 3.0)
    // (named ink…: a property called on… would be read as a signal handler)
    // text and icons on a colored fill: white on most colors, near-black on
    // the light ones (yellow, pale tones) where white fades
    function textOn(c) {
        return contrast(Qt.rgba(c.r, c.g, c.b, 1), Qt.rgba(1, 1, 1, 1)) >= 2.6 ? "#FFFFFF" : "#141416"
    }
    // fills (buttons, switches, badges): the color as chosen, only nudged when
    // it would vanish into the page (near-white on a light page, near-black on
    // a dark one). `accent` (text and icons on the page) is the one adjusted
    // to read; a fill carries its own text, so it keeps the chosen color
    readonly property color accentSurface: withContrast(accentSource, contentBase, 1.35)
    readonly property color inkOnAccentSurface: textOn(accentSurface)
    // fills over dark surfaces whatever the theme (the video, its menus)
    readonly property color accentSurfaceOnDark: withContrast(accentSource, Qt.rgba(0.11, 0.11, 0.12, 1), 1.35)
    readonly property color inkOnAccentSurfaceDark: textOn(accentSurfaceOnDark)
    readonly property color inkOnAccent: textOn(accent)
    // over dark surfaces whatever the theme (the video, its menus)
    readonly property color accentOnDark: withContrast(accentSource, Qt.rgba(0.11, 0.11, 0.12, 1), 3.0)
    // filled highlights carrying white text over dark surfaces
    readonly property color accentFill: {
        let c = Qt.rgba(accentSource.r, accentSource.g, accentSource.b, 1)
        for (let i = 0; i < 12 && contrast(c, Qt.rgba(1, 1, 1, 1)) < 3.4; ++i)
            c = mix(c, Qt.rgba(0, 0, 0, 1), 0.08)
        return c
    }

    // ---- ARIS: the moods: a ground, its paper, the ink ----
    // (and those the user made: Settings › Appearance)
    readonly property var moods: Object.assign(ownMoods.reduce((all, o) => { all[o.key] = madeMood(o); return all }, {}), _moods)
    readonly property var ownMoods: {
        let list = []
        try { list = JSON.parse(Settings.ownMoods || "[]") } catch (e) {}
        return Array.isArray(list) ? list.filter(o => o && /^own-[a-z0-9]+$/.test(o.key) && o.hue >= 0 && o.hue <= 1 && o.vivid >= 0 && o.vivid <= 1) : []
    }
    // a mood out of one color: its papers, its ink and its landscape
    function madeMood(o) {
        const h = Math.min(0.999, o.hue), v = o.vivid * (o.sober ? 0.3 : 1)
        const c = (s, l) => String(Qt.hsla(h, Math.max(0, Math.min(1, s * (0.25 + v))), l, 1))
        const m = o.dark ? { name: o.name || qsTr("Mine"), ground: c(0.31, 0.155), paper: c(0.27, 0.205), sheet: c(0.33, 0.125), note: c(0.28, 0.25), ink: c(0.5, 0.955),
                             inkSoft: c(0.22, 0.79), stamp: c(0.45, 0.63), pattern: c(0.75, 0.83), dark: true }
                         : { name: o.name || qsTr("Mine"), ground: c(0.6, 0.9), paper: c(0.6, 0.975), ink: c(0.17, 0.145), inkSoft: c(0.13, 0.365), stamp: c(0.75, 0.85) }
        if (o.sober) {
            m.sober = true
            m.stamp = "#7D93AE"
            m.relief = o.dark ? [c(0.2, 0.225), c(0.2, 0.29)] : [c(0.4, 0.85), c(0.35, 0.77)]
        } else {
            m.land = o.dark ? [o.land || "house", c(0.42, 0.29), "#F7E9BE", c(0.36, 0.41), c(0.38, 0.33), c(0.42, 0.23), String(Qt.hsla((h * 0.5 + 0.2) % 1, 0.22, 0.45, 1)), c(0.42, 0.13)]
                            : [o.land || "house", c(0.8, 0.86), "#FFF9EA", c(0.68, 0.75), c(0.54, 0.63), c(0.44, 0.45), "#7F9C78", c(0.38, 0.25)]
        }
        return m
    }
    function keepOwnMood(o) {
        const at = ownMoods.findIndex(x => x.key === o.key)
        Settings.ownMoods = JSON.stringify(at < 0 ? ownMoods.concat([o]) : ownMoods.map((x, i) => i === at ? o : x))
    }
    // one that came in a file ({name, hue, vivid, dark, sober, land}): kept, unless
    // the same one is there already. Its key
    function takeMood(o) {
        const same = ownMoods.find(x => ["name", "hue", "vivid", "dark", "sober", "land"].every(k => x[k] === o[k]))
        const key = same ? same.key : "own-" + Date.now().toString(36)
        if (!same)
            keepOwnMood(Object.assign({ key: key }, o, { name: o.name || qsTr("Mine") }))
        return key
    }
    function dropOwnMood(key) { Settings.ownMoods = JSON.stringify(ownMoods.filter(o => o.key !== key)) }
    // the mood chosen, in the style it is of
    function wear(key) {
        const m = moods[key]
        if (!m)
            return
        if (m.sober) {
            Settings.soberMood = key
            if (m.dark)
                Settings.soberNight = key
        } else {
            Settings.mood = key
            if (m.dark)
                Settings.nightMood = key
        }
        // (a light one after the old Dark, or while the system is dark: what
        // is picked is what is seen)
        if (!m.dark && dark)
            Settings.theme = 1
    }
    readonly property var _moods: ({
        oat:       { name: qsTr("Oat"), ground: "#F1EBE1", paper: "#FBF8F3", ink: "#1F1B24", inkSoft: "#5C5561", stamp: "#E8D5B5",
                     land: ["house", "#F0E2C6", "#FFFBEF", "#E3CB9C", "#CFAE78", "#A9854F", "#8E9A68", "#6B4F33"] },
        peach:     { name: qsTr("Peach"), ground: "#F7E6DA", paper: "#FFF8F1", ink: "#2A2130", inkSoft: "#6A5A66", stamp: "#F9C9B6",
                     land: ["tree", "#FBD3BE", "#FFF3E2", "#F4B295", "#E58F71", "#B9614C", "#7F9C84", "#5A2C22"] },
        lavender:  { name: qsTr("Lavender"), ground: "#ECE4F6", paper: "#FBF8FE", ink: "#251E33", inkSoft: "#5E5670", stamp: "#DCCBFA",
                     land: ["flowers", "#DCCBFA", "#FFF9EE", "#BDA6EA", "#9B83CF", "#6F58A3", "#7E9A86", "#43305E"] },
        mint:      { name: qsTr("Mint"), ground: "#E2F0E8", paper: "#F7FCF9", ink: "#1C2622", inkSoft: "#53625B", stamp: "#C9EBDD",
                     land: ["balloon", "#C9EBDD", "#FFFBE8", "#9FD6BE", "#74B89B", "#46866B", "#5E9462", "#4A3A2C"] },
        butter:    { name: qsTr("Butter"), ground: "#F6ECCF", paper: "#FFFBEF", ink: "#2A2414", inkSoft: "#6A6048", stamp: "#FCE2A6",
                     land: ["house", "#FCE2A6", "#FFFBEC", "#F6C763", "#E3A544", "#B47A2B", "#7FA36F", "#6B4730"] },
        blueberry: { name: qsTr("Blueberry"), ground: "#262034", paper: "#302A40", sheet: "#211B2E", note: "#3A3350", ink: "#F3EDFA", inkSoft: "#C9BEDD", stamp: "#8F7FC2", pattern: "#DCCBFA", dark: true,
                     land: ["house", "#2C3260", "#F7E9BE", "#434C86", "#343B6E", "#262B54", "#55808A", "#1D2145"] },
        fig:       { name: qsTr("Fig"), ground: "#2B1C27", paper: "#3A2833", sheet: "#23161F", note: "#45303D", ink: "#F8ECF2", inkSoft: "#D8BCCB", stamp: "#C27FA3", pattern: "#F2B0D0", dark: true,
                     land: ["tree", "#5A2E4C", "#F9D9C0", "#7A3F66", "#5E2F4E", "#3E1E34", "#A2607F", "#2A141F"] },
        moss:      { name: qsTr("Moss"), ground: "#1C2621", paper: "#2A3830", sheet: "#161F1A", note: "#33443A", ink: "#ECF5EF", inkSoft: "#B9CFC2", stamp: "#7FB89C", pattern: "#A2DEC5", dark: true,
                     land: ["firs", "#264538", "#F1EBC2", "#3F6B57", "#2F5444", "#1C352B", "#6FA085", "#14231C"] },
        ink:       { name: qsTr("Ink"), ground: "#192032", paper: "#263049", sheet: "#141A29", note: "#2F3A57", ink: "#EEF2FB", inkSoft: "#B8C4DD", stamp: "#7F9AD0", pattern: "#AACAF4", dark: true,
                     land: ["lighthouse", "#22345E", "#F4F0DC", "#38558C", "#2A4070", "#1A294C", "#5F86BD", "#121B33"] },
        cocoa:     { name: qsTr("Cocoa"), ground: "#2A211C", paper: "#3A2E27", sheet: "#221A16", note: "#46382F", ink: "#F8EFE6", inkSoft: "#D6C3B1", stamp: "#C49A6C", pattern: "#F4CF98", dark: true,
                     land: ["house", "#5B3B28", "#FBD9A0", "#8A5C3C", "#6B452D", "#452B1C", "#A9784C", "#2A1910"] },
        // Halloween's night: a deep plum, its grid in pumpkin
        pumpkin:   { name: qsTr("Pumpkin"), ground: "#231829", paper: "#33233D", sheet: "#1C1322", note: "#402B4B", ink: "#FFF3E6", inkSoft: "#DCC3D6", stamp: "#F7923A", pattern: "#F7A55A", dark: true,
                     land: ["pumpkins", "#F0A04B", "#FCE9B8", "#8E5A8C", "#6B3F70", "#472A54", "#E07B39", "#2E1B36"] },
        // Christmas' night: a deep pine, its grid in candlelight gold
        evergreen: { name: qsTr("Evergreen"), ground: "#16241E", paper: "#22362C", sheet: "#111C17", note: "#2A4236", ink: "#F4F1E6", inkSoft: "#C4D2C6", stamp: "#E2564A", pattern: "#F2CF73", dark: true,
                     land: ["snow", "#2F4A6E", "#FBF3D8", "#C9D8EC", "#E3ECF6", "#FBFDFF", "#2F6B57", "#3A2A20"] },
        // Easter's morning: cherry blossom pink, its stamp in spring green
        blossom:   { name: qsTr("Blossom"), ground: "#F7E4EC", paper: "#FFF7FA", ink: "#2C1E28", inkSoft: "#6E5866", stamp: "#B9E3C6",
                     land: ["tree", "#F9D3E2", "#FFF8F0", "#C4E0A4", "#9FCB86", "#74AF6C", "#EFA9C6", "#7A5540"] },
        // the sea, green tea, terracotta; and by night the northern lights and a storm
        sea:       { name: qsTr("Sea"), ground: "#DCEBF2", paper: "#F6FBFD", ink: "#182630", inkSoft: "#4F6470", stamp: "#BFE0EE",
                     land: ["lighthouse", "#BFE0EE", "#FFFBE8", "#7FB9D1", "#4F93B2", "#2F6A8A", "#5E9462", "#4A3A2C"] },
        matcha:    { name: qsTr("Green Tea"), ground: "#E4EBD2", paper: "#FAFCF1", ink: "#20281A", inkSoft: "#586248", stamp: "#D3E6BF",
                     land: ["house", "#DDEBCB", "#FFFBE8", "#B7D59D", "#8AB57C", "#5B8C5E", "#43774F", "#5E4632"] },
        clay:      { name: qsTr("Terracotta"), ground: "#F2DDD0", paper: "#FEF6F0", ink: "#2B1B16", inkSoft: "#6E5348", stamp: "#F2B99A",
                     land: ["house", "#F2B99A", "#FFF1D9", "#D9805C", "#B75F40", "#7E3B28", "#7F9C6B", "#4A2418"] },
        aurora:    { name: qsTr("Aurora"), ground: "#142530", paper: "#1F3542", sheet: "#101D26", note: "#28424F", ink: "#EAF7F4", inkSoft: "#B2CFCB", stamp: "#4FB8AC", pattern: "#8FE0CF", dark: true,
                     land: ["firs", "#173F52", "#CFF5DC", "#2F8C86", "#1F5F6E", "#123A4A", "#3FA58C", "#0C2028"] },
        storm:     { name: qsTr("Storm"), ground: "#1E232B", paper: "#2B323D", sheet: "#181C23", note: "#353D4A", ink: "#EDF1F6", inkSoft: "#B6C0CD", stamp: "#8398B5", pattern: "#B4C4DA", dark: true,
                     land: ["lighthouse", "#39465A", "#DCE3EC", "#536278", "#3D4A5E", "#262F3E", "#5C7A80", "#161B24"] },
        // the sober style's: a quiet stone grey by day, graphite at night, a slate blue for what acts
        stone:     { name: qsTr("Stone"), ground: "#EBEBE9", paper: "#FAFAF9", ink: "#18181B", inkSoft: "#5A5A61", stamp: "#7D93AE", sober: true, relief: ["#E1E3E6", "#CDD2D8"] },
        graphite:  { name: qsTr("Graphite"), ground: "#17181A", paper: "#222326", sheet: "#121315", note: "#2A2B2F", ink: "#ECECEE", inkSoft: "#A2A3A9", stamp: "#7D93AE", pattern: "#9AA1AC", dark: true, sober: true, relief: ["#2C2E32", "#3A3D43"] },
        sand:      { name: qsTr("Sand"), ground: "#ECE7DE", paper: "#FBF9F5", ink: "#1C1A16", inkSoft: "#5F5A50", stamp: "#7D93AE", sober: true, relief: ["#E2DACB", "#CFC4B0"] },
        mist:      { name: qsTr("Mist"), ground: "#E3E8EA", paper: "#F7FAFA", ink: "#161B1D", inkSoft: "#535E62", stamp: "#7D93AE", sober: true, relief: ["#D3DCDF", "#B9C7CC"] },
        sage:      { name: qsTr("Sage"), ground: "#E3E8E0", paper: "#F8FAF6", ink: "#181C17", inkSoft: "#555E52", stamp: "#7D93AE", sober: true, relief: ["#D4DDCF", "#BBC8B4"] },
        slate:     { name: qsTr("Slate"), ground: "#171C22", paper: "#212830", sheet: "#12161B", note: "#29313B", ink: "#E9EEF3", inkSoft: "#A3AEBA", stamp: "#7D93AE", pattern: "#9AA9BA", dark: true, sober: true, relief: ["#2C3640", "#3B4855"] },
        coal:      { name: qsTr("Coal"), ground: "#0E0E0F", paper: "#19191A", sheet: "#0A0A0B", note: "#222223", ink: "#EDEDED", inkSoft: "#A0A0A2", stamp: "#7D93AE", pattern: "#8C8C90", dark: true, sober: true, relief: ["#232324", "#303032"] },
        umber:     { name: qsTr("Umber"), ground: "#1C1917", paper: "#282421", sheet: "#161412", note: "#312C28", ink: "#F0ECE8", inkSoft: "#B0A79E", stamp: "#7D93AE", pattern: "#A89C90", dark: true, sober: true, relief: ["#35302B", "#463F38"] }
    })
    readonly property var soberOrder: ["stone", "sand", "mist", "sage", "graphite", "slate", "coal", "umber"].concat(ownMoods.filter(o => o.sober).map(o => o.key))
    readonly property var moodOrder: ["oat", "peach", "lavender", "mint", "butter", "blossom", "blueberry", "fig", "moss", "ink", "cocoa", "pumpkin", "evergreen",
                                                 "sea", "matcha", "clay", "aurora", "storm"].concat(ownMoods.filter(o => !o.sober).map(o => o.key))
    // the light mood chosen (shown by day when a night mood comes at night)
    readonly property string lightMood: (moods[Settings.mood] && !moods[Settings.mood].dark) ? Settings.mood : "peach"
    // the night mood: the one chosen, or the last one chosen (Blueberry at first)
    readonly property string nightMood: chosenDark && !sober ? Settings.mood
                                        : (moods[Settings.nightMood] && moods[Settings.nightMood].dark ? Settings.nightMood : "blueberry")
    // (the sober style's, the same way)
    readonly property string soberLight: moods[Settings.soberMood] && moods[Settings.soberMood].sober && !moods[Settings.soberMood].dark ? Settings.soberMood : "stone"
    readonly property string soberNight: [Settings.soberMood, Settings.soberNight].find(k => moods[k] && moods[k].sober && moods[k].dark) || "graphite"
    readonly property string moodKey: sober ? (dark ? soberNight : soberLight) : dark ? nightMood : lightMood
    readonly property var mood: moods[moodKey]

    // the honey the paper takes in the evening
    readonly property real _warm: sober ? 0 : warmth * (dark ? 0.2 : 0.13)
    readonly property color honey: dark ? "#43312B" : "#F4CF98"
    readonly property color ground: mix(mood.ground, honey, _warm)
    readonly property color paper: mix(mood.paper, honey, _warm * 0.85)
    readonly property color ink: mood.ink
    readonly property color inkSoft: mood.inkSoft
    // notes over the page (menus, dialogs): on the dark, a lighter one
    readonly property color notePaper: dark ? mix(mood.note, honey, _warm) : paper
    // always light / always dark, whatever the mood (the players are dark on
    // their own: their text and glass are cream)
    readonly property color cream: "#FBF8F3"
    readonly property color night: "#1F1B24"
    // the shadows: warm brown on the light moods, near black on Blueberry
    readonly property color shadowColor: dark ? "#0B0910" : sober ? "#1A1C21" : "#462D14"
    readonly property real shadowBoost: dark ? 1.7 : 1

    // every section is a note with its own color: `fill` (tabs, tiles),
    // `card` (its header card), `soft` (its small cards), `deep` (text and
    // print on the card and the small cards), `onFill` (text on the fill),
    // `candy` (the fill, stronger)
    readonly property var lightSections: ({
        home:     { fill: "#FCE2A6", candy: "#FFD36E", card: "#FCEBC0", soft: "#FDF0D3", deep: "#6B4E0E", onFill: "#5E4206", glyph: Icons.home, title: qsTr("Home") },
        music:    { fill: "#DCCBFA", candy: "#C3A9F7", card: "#E7DBFC", soft: "#ECE3FC", deep: "#45307E", onFill: "#45307E", glyph: Icons.topbar_music, title: qsTr("Music") },
        video:    { fill: "#F9C9B6", candy: "#F7AA8E", card: "#FCE3D7", soft: "#FDE9E0", deep: "#7A321C", onFill: "#7A321C", glyph: Icons.topbar_video, title: qsTr("Video") },
        explore:  { fill: "#C9EBDD", candy: "#A2DEC5", card: "#DDF2E9", soft: "#E6F6EF", deep: "#1E5A45", onFill: "#1E5A45", glyph: Icons.folder, title: qsTr("Explore") },
        lists:    { fill: "#F6CFE2", candy: "#F2B0D0", card: "#FBE2EE", soft: "#FCE9F2", deep: "#6E2450", onFill: "#6E2450", glyph: Icons.playlist, title: qsTr("Playlists") },
        settings: { fill: "#CFE0F7", candy: "#AACAF4", card: "#E2ECFA", soft: "#E9F0FB", deep: "#233F6E", onFill: "#233F6E", glyph: Icons.settings, title: qsTr("Settings") },
        studio:   { fill: "#C9DCF5", candy: "#A7C6F1", card: "#DFEAF9", soft: "#E8F0FB", deep: "#1F3F66", onFill: "#1F3F66", glyph: "", title: qsTr("Studio") },
        // Leer: matcha
        read:     { fill: "#D3E6BF", candy: "#B9D59C", card: "#E4EFD7", soft: "#EAF3E0", deep: "#2E4C17", onFill: "#2E4C17", glyph: Icons.bookmark, title: qsTr("Read") },
        // the online side: Discover a sky, the add-ons caramel, the calendar a lagoon
        discover: { fill: "#C9DAF5", candy: "#A9C4F0", card: "#DDE7F8", soft: "#E5EDFA", deep: "#1E3A70", onFill: "#1E3A70", glyph: Icons.topbar_discover, title: qsTr("Discover") },
        addons:   { fill: "#EDDDB9", candy: "#E3CB94", card: "#F4EAD3", soft: "#F7EFDE", deep: "#5A4316", onFill: "#4F3A10", glyph: "", title: qsTr("Add-ons") },
        calendar: { fill: "#BDE3E9", candy: "#93D2DC", card: "#D6EEF2", soft: "#E0F2F5", deep: "#134B55", onFill: "#134B55", glyph: Icons.calendar, title: qsTr("Calendar") }
    })
    // Blueberry: the pastels stay (a touch quieter) for the tabs and tiles —
    // the lighter things that stand out; the cards are the night with a
    // breath of their pastel, printed and written in it
    readonly property var darkSections: ({
        home:     { fill: "#F2DCA4", candy: "#F5CF77", card: "#3F3858", soft: "#3A3450", deep: "#DCCBFA", onFill: "#4A3608", glyph: Icons.home, title: qsTr("Home") },
        music:    { fill: "#CDBDF1", candy: "#B9A2EE", card: "#433B5E", soft: "#3D3656", deep: "#DCCBFA", onFill: "#35246A", glyph: Icons.topbar_music, title: qsTr("Music") },
        video:    { fill: "#EDB9A6", candy: "#EE9E85", card: "#4B3838", soft: "#453434", deep: "#F6C2AE", onFill: "#6A2A16", glyph: Icons.topbar_video, title: qsTr("Video") },
        explore:  { fill: "#B8DFCF", candy: "#96D3BB", card: "#36463F", soft: "#32413B", deep: "#BFE6D6", onFill: "#184C3A", glyph: Icons.folder, title: qsTr("Explore") },
        lists:    { fill: "#EBBDD5", candy: "#E9A0C5", card: "#4A3445", soft: "#443040", deep: "#F3C3DE", onFill: "#5E1E44", glyph: Icons.playlist, title: qsTr("Playlists") },
        settings: { fill: "#B9CCEA", candy: "#9DB8E6", card: "#323C52", soft: "#2F384D", deep: "#C2D6F5", onFill: "#233F6E", glyph: Icons.settings, title: qsTr("Settings") },
        studio:   { fill: "#A9C8F0", candy: "#8DB5EC", card: "#313B50", soft: "#2D364A", deep: "#C4D9F6", onFill: "#1F3F66", glyph: "", title: qsTr("Studio") },
        read:     { fill: "#AFCB92", candy: "#98BF72", card: "#363F38", soft: "#323A34", deep: "#CFE4BA", onFill: "#2E4C17", glyph: Icons.bookmark, title: qsTr("Read") },
        discover: { fill: "#B3C8EC", candy: "#94B2E6", card: "#353C54", soft: "#31384D", deep: "#C9DAF7", onFill: "#1E3A70", glyph: Icons.topbar_discover, title: qsTr("Discover") },
        addons:   { fill: "#DCC69E", candy: "#D4B57E", card: "#453D31", soft: "#40382D", deep: "#EADBB8", onFill: "#4A3716", glyph: "", title: qsTr("Add-ons") },
        calendar: { fill: "#9DD0D8", candy: "#7CC2CC", card: "#30444A", soft: "#2D3F44", deep: "#BDE6EC", onFill: "#134B55", glyph: Icons.calendar, title: qsTr("Calendar") }
    })
    // how much color the notes carry: Whisper (paler), Pastel, Candy
    function strengthOf(s) {
        const k = Settings.noteStrength
        if (k === 1 || !s)
            return s
        const o = Object.assign({}, s)
        const white = Qt.rgba(1, 1, 1, 1)
        if (!dark) {
            if (k === 0) {
                o.fill = mix(s.fill, white, 0.45)
                o.card = mix(s.card, white, 0.5)
                o.soft = mix(s.soft, white, 0.5)
            } else {
                o.fill = s.candy || s.fill
                o.card = mix(s.card, s.candy || s.fill, 0.4)
                o.soft = mix(s.soft, s.candy || s.fill, 0.3)
            }
        } else {
            if (k === 0) {
                o.fill = mix(s.fill, mood.paper, 0.25)
                o.card = mix(s.card, mood.ground, 0.45)
                o.soft = mix(s.soft, mood.ground, 0.45)
            } else {
                o.fill = s.candy || s.fill
                o.card = mix(s.card, s.fill, 0.13)
                o.soft = mix(s.soft, s.fill, 0.1)
            }
        }
        return o
    }
    // (on the other night moods the cards are that night with a breath of
    // their pastel, as on Blueberry)
    function nightOf(s) {
        if (!dark || moodKey === "blueberry")
            return s
        const o = Object.assign({}, s)
        o.card = mix(mood.paper, s.fill, 0.16)
        o.soft = mix(mood.paper, s.fill, 0.1)
        return o
    }
    // the sober style's notes: neutral, each section with only a breath of
    // its color, written in the ink
    function soberOf(s) {
        if (!s)
            return s
        const o = Object.assign({}, s)
        if (!dark) {
            o.fill = mix("#E2E2E0", s.fill, 0.14)
            o.candy = mix("#D3D3D0", s.candy || s.fill, 0.16)
            o.card = mix(mood.paper, s.fill, 0.07)
            o.soft = mix(mood.paper, s.fill, 0.05)
            o.deep = mix(mood.ink, s.deep, 0.3)
            o.onFill = mood.ink
        } else {
            o.fill = mix("#34363B", s.fill, 0.1)
            o.candy = mix("#3F4248", s.candy || s.fill, 0.12)
            o.card = mix(mood.paper, s.fill, 0.05)
            o.soft = mix(mood.paper, s.fill, 0.035)
            o.deep = mix(mood.ink, s.deep, 0.2)
            o.onFill = mood.ink
        }
        return o
    }
    readonly property var sections: {
        const base = dark ? darkSections : lightSections
        const out = {}
        for (const k in base)
            out[k] = sober ? soberOf(base[k]) : strengthOf(nightOf(base[k]))
        return out
    }
    // an add-on kept as a tab of Video is a note of its own color, none of
    // the sections' (given in this order, then again)
    readonly property var lightTabPalettes: [
        { fill: "#C6D8F4", candy: "#A9C4F0", card: "#DCE6F7", soft: "#E3EBF9", deep: "#1E3A70", onFill: "#1E3A70" },   // sky
        { fill: "#D3E6BF", candy: "#B9D59C", card: "#E4EFD7", soft: "#EAF3E0", deep: "#2E4C17", onFill: "#2E4C17" },   // sage
        { fill: "#F2CBE0", candy: "#EDB0D3", card: "#F6DDEB", soft: "#F9E4EF", deep: "#6A1D4C", onFill: "#6A1D4C" },   // rose
        { fill: "#BCE2E8", candy: "#93D2DC", card: "#D5EDF1", soft: "#DFF1F4", deep: "#134B55", onFill: "#134B55" },   // lagoon
        { fill: "#E8DFB3", candy: "#D9CC8E", card: "#EFE9CF", soft: "#F3EED8", deep: "#4F4510", onFill: "#4F4510" },   // olive
        { fill: "#D2D0F4", candy: "#B7B4EC", card: "#E2E1F7", soft: "#E8E7F9", deep: "#2D2A6E", onFill: "#2D2A6E" }    // periwinkle
    ]
    readonly property var darkTabPalettes: [
        { fill: "#A0BAE5", candy: "#86A6E0", card: "#323A50", soft: "#2F3649", deep: "#C2D4F5", onFill: "#1E3A70" },
        { fill: "#AFCB92", candy: "#98BF72", card: "#363F38", soft: "#323A34", deep: "#CFE4BA", onFill: "#2E4C17" },
        { fill: "#E2A6C8", candy: "#DD8BBA", card: "#473246", soft: "#412E40", deep: "#F3C3DE", onFill: "#6A1D4C" },
        { fill: "#8DC7D0", candy: "#6DBAC5", card: "#30434A", soft: "#2D3E44", deep: "#B4E3EA", onFill: "#134B55" },
        { fill: "#CDC186", candy: "#C4B465", card: "#443F31", soft: "#3F3A2E", deep: "#E7DCA6", onFill: "#4F4510" },
        { fill: "#ADAAE2", candy: "#9693DB", card: "#3A3858", soft: "#363451", deep: "#CFCDF6", onFill: "#2D2A6E" }
    ]
    function tabPalette(index) {
        const list = dark ? darkTabPalettes : lightTabPalettes
        const n = list.length
        const p = list[(((index || 0) % n) + n) % n]
        return Object.assign({ glyph: Icons.topbar_discover, title: "" }, sober ? soberOf(p) : strengthOf(nightOf(p)))
    }
    // an add-on's own tab in its brand's color, drawn as ARIS draws its notes:
    // the color's hue, softened (a grey for a black or white brand)
    function accentPalette(accent) {
        const c = Qt.color(accent)
        const grey = c.hslHue < 0 || c.hslSaturation < 0.08
        const h = grey ? 0.6 : c.hslHue
        const k = grey ? 0.06 : Math.min(1, Math.max(0.55, c.hslSaturation))
        const p = !dark
            ? { fill: Qt.hsla(h, 0.7 * k, 0.86, 1), candy: Qt.hsla(h, 0.72 * k, 0.79, 1), card: Qt.hsla(h, 0.66 * k, 0.91, 1),
                soft: Qt.hsla(h, 0.7 * k, 0.935, 1), deep: Qt.hsla(h, 0.58 * k, 0.27, 1), onFill: Qt.hsla(h, 0.58 * k, 0.27, 1) }
            : { fill: Qt.hsla(h, 0.58 * k, 0.76, 1), candy: Qt.hsla(h, 0.62 * k, 0.69, 1), card: Qt.hsla(h, 0.23 * k, 0.25, 1),
                soft: Qt.hsla(h, 0.21 * k, 0.23, 1), deep: Qt.hsla(h, 0.72 * k, 0.86, 1), onFill: Qt.hsla(h, 0.58 * k, 0.24, 1) }
        return Object.assign({ glyph: Icons.topbar_discover, title: "" }, sober ? soberOf(p) : strengthOf(nightOf(p)))
    }
    // an add-on kept as a tab: its own color when it has a tab of its own
    // (`index`: its place in turn, when it has no tab's color)
    function addonTint(addon, index) {
        const p = addon ? NativeAddons.packages.find(x => x.url === addon.url) : null
        return p && p.tab && p.tab.accent ? accentPalette(p.tab.accent)
                                          : tabPalette(addon && addon.tabColor >= 0 ? addon.tabColor : ownColor(addon ? addon.id || addon.url : "", index))
    }
    // (its own from its id: the same wherever it is, and after it is moved)
    function ownColor(id, index) {
        if (!id)
            return index || 0
        let n = 0
        for (let i = 0; i < id.length; ++i)
            n = (n * 31 + id.charCodeAt(i)) % 9973
        return n
    }
    // an add-on's file (.arise) held over the window: where, in the window
    // (null: none), and where it was let go
    property var fileOver: null
    property var fileDrop: null
    // the notes' colors in turn (for cards that are none of the sections':
    // Your series, Your films, stickers, tape)
    readonly property var noteCycle: ["music", "explore", "video", "settings", "lists", "home"]
    function cycleNote(i) { return sections[noteCycle[(((i || 0) % noteCycle.length) + noteCycle.length) % noteCycle.length]] }
    // (Studio, a creator's: once this device is linked to their add-on, or
    // shown from Settings to set one up)
    // The rail has two sides: the player (your music, videos, playlists,
    // folders) and online (Discover, Read, the add-ons, the calendar), Home
    // on both. sectionOrder is all of them, the player's first, then online's.
    readonly property var playerSections: ["home", "music", "video", "lists", "explore"]
    readonly property var onlineSections: ["home", "discover", "read", "calendar"]
    // (Studio, the add-ons and the settings are of neither side: at the rail's foot, on both)
    readonly property var footSections: Studio.visible ? ["studio", "addons", "settings"] : ["addons", "settings"]
    readonly property var sectionOrder: playerSections.concat(["read", "calendar"], footSections)
    function railSections(mode) { return mode === "online" ? onlineSections : playerSections }
    // the side a section is on ("" Home, on both)
    function modeOf(key) { return key === "home" || footSections.indexOf(key) >= 0 ? "" : onlineSections.indexOf(key) >= 0 ? "online" : "player" }
    function section(key) { return sections[key] || sections.home }
    // the section a page belongs to ("album|…" is music)
    function sectionOf(page) {
        const kind = (page || "home").split("|")[0]
        // (an add-on's tab, its films, its own pages: online, with Home —
        // Video is your files alone)
        if (kind === "movies" && (page || "").indexOf("|") > 0)
            return "home"
        const map = {
            home: "home", recents: "home", calendar: "calendar", search: "home", discover: "home", addon: "home", person: "home", addons: "addons", aset: "addons", settings: "settings",
            albums: "music", album: "music", artists: "music", artist: "music", songs: "music", genres: "music", genre: "music",
            movies: "video", show: "video", film: "video", clips: "video", downloads: "video", vaddon: "home", apage: "home",
            explore: "explore", network: "explore", folders: "explore", streams: "explore",
            playlists: "lists", playlist: "lists",
            studio: "studio", sfilm: "studio", ssetup: "studio",
            read: "read", rwork: "read", rsource: "read", rfiles: "read"
        }
        return map[kind] || "home"
    }

    readonly property color sidebarBase: ground
    readonly property color contentBase: sheetSeen
    readonly property color barBase: paper
    readonly property color popupBase: paper

    readonly property color text: ink
    readonly property color secondary: inkSoft
    readonly property color inverse: paper
    readonly property color separator: dark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.08)
    readonly property color edge: dark ? Qt.rgba(1, 1, 1, 0.10) : Qt.rgba(0, 0, 0, 0.08)
    readonly property color field: dark ? Qt.rgba(1, 1, 1, 0.08) : Qt.rgba(0, 0, 0, 0.05)
    readonly property color chip: dark ? Qt.rgba(1, 1, 1, 0.16) : "#FFFFFF"
    readonly property color selected: dark ? Qt.rgba(1, 1, 1, 0.12) : Qt.rgba(0, 0, 0, 0.07)
    readonly property color hover: dark ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(0, 0, 0, 0.04)
    readonly property color track: dark ? Qt.rgba(1, 1, 1, 0.18) : Qt.rgba(0, 0, 0, 0.12)
    readonly property color group: dark ? Qt.rgba(1, 1, 1, 0.05) : Qt.rgba(1, 1, 1, 0.6)
    readonly property color off: dark ? Qt.rgba(1, 1, 1, 0.22) : Qt.rgba(0, 0, 0, 0.18)
    readonly property color tile: Qt.tint(contentBase, Qt.rgba(text.r, text.g, text.b, 0.08))

    // ---- type ----
    readonly property string fontFamily: "Figtree"
    readonly property string displayFamily: "Bricolage Grotesque"
    // cinema's condensed capitals: a marquee's letters, a slate, a ticket's stub
    readonly property string cineFamily: "Oswald"
    // a translated comic page's letters
    readonly property string comicFont: "Comic Neue"
    readonly property int fontBody: dp(14)
    readonly property int fontSmall: dp(12)
    readonly property int fontLargeTitle: dp(34)
    readonly property int fontTitle2: dp(22)

    // ---- metrics ----
    readonly property int sidebarWidth: dp(264)
    readonly property int toolbarHeight: dp(60)
    readonly property int pageMargin: dp(40)
    // the room at the pages' foot for what is playing (its ticket, in the
    // corner; set by Main)
    property real playerRoom: 0
    readonly property int windowRadius: dp(14)
    // Windows: the main window's and the settings' corners (rounder than the
    // system's: drawn by the scene), and the main window's as it is now (0:
    // square or the system's), for what covers all of it (a dialog's shade)
    readonly property real windowCorner: dp(24)
    property real mainCorner: 0

    readonly property int durationShort: 150
    readonly property int durationLong: 250

    // ---- the pointer, for the glass light (Squircle.liquid) ----
    // each window's root reports it (scene coordinates of that window)
    property point pointer: Qt.point(-100000, -100000)
    property var pointerWindow: null
    function trackPointer(window, scenePoint) {
        pointer = scenePoint
        pointerWindow = window
    }
    function leavePointer(window) {
        if (pointerWindow === window)
            pointerWindow = null
    }

    // thumbnail of a local video (or embedded cover) for library tiles
    function thumbnail(url) {
        const u = url.toString()
        if (!u.startsWith("file:"))
            return ""
        // a new cover (Get Info) is a new image
        const r = Tags.revisions[u] || 0
        return "image://visivthumb/tile/-1/" + encodeURIComponent(u) + (r > 0 ? "|" + r : "")
    }
    // the picture of something played lately (an entry of Library.recents()):
    // what the add-on that played it showed; a film's or a series' from the
    // web, by the name its file gives; a frame of the file
    function recentArt(e) {
        Details.revision; Addons.continueWatching
        const u = String((e && e.url) || "")
        if (u.length === 0)
            return ""
        const fromAddon = Addons.artFor(u)
        if (fromAddon)
            return fromAddon
        const frame = thumbnail(u)
        // (a clip's name alone finds the wrong film: a year or a series, or nothing better)
        if (e.media === "video" && (e.show || (e.name && (e.year > 0 || !frame)))) {
            const d = e.show ? Details.of("series", e.show, e.year || 0) : Details.of("movie", e.name, e.year || 0)
            const web = d ? (d.background || d.poster || "") : ""
            if (web)
                return web
        }
        return frame
    }
    // frame at `seconds` for the seek bar preview
    function seekPreview(url, seconds) {
        const u = String(url || "")
        return u.startsWith("file:") || u.startsWith("http:") || u.startsWith("https:")
               ? "image://visivthumb/seek/" + seconds + "/" + encodeURIComponent(u) : ""
    }

    function formatTime(seconds) {
        if (!(seconds >= 0))
            return "0:00"
        const s = Math.floor(seconds % 60)
        const m = Math.floor(seconds / 60) % 60
        const h = Math.floor(seconds / 3600)
        const ss = (s < 10 ? "0" : "") + s
        if (h > 0)
            return h + ":" + (m < 10 ? "0" : "") + m + ":" + ss
        return m + ":" + ss
    }

    // "1 h 23 min", "45 min"
    // a squircle needs a larger corner than a circular arc to look as round:
    // the corner of the squircle for the rounded rectangle of radius `r`
    readonly property real squircleScale: 1.5
    function squircle(r) { return r * squircleScale }
    // the same of the shapes that take their radius and their smoothness
    // apart (Squircle, SquircleClip…)
    function corner(r) { return r * squircleScale }
    readonly property real cornerSmoothness: 4.6
    // a button's ends: a soft square's
    // (the buttons that are not the main one, of white paper)
    function keyPaper(hovered) {
        return dark ? Qt.rgba(1, 1, 1, hovered ? 0.18 : 0.11) : hovered ? "#FFFFFF" : Qt.rgba(1, 1, 0.99, 0.82)
    }
    function disc(w) { return w * 0.34 }
    function pill(h) { return h * 0.34 }

    // 3.4 MB, 1.2 GB
    function formatSize(bytes) {
        const units = ["B", "KB", "MB", "GB", "TB"]
        let v = bytes, i = 0
        while (v >= 1000 && i < units.length - 1) { v /= 1000; ++i }
        return (i === 0 ? v : v.toFixed(v < 10 ? 1 : 0)) + " " + units[i]
    }
    // text put into styled text, as it was written (no markup of its own)
    function plainMarkup(text) {
        return String(text || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;")
    }

    // ---- a film or an episode downloaded to watch offline (Downloads) ----
    // its state in a few words, the line under them, and its stub
    function offlineTitle(d) {
        if (!d || !d.state)
            return qsTr("Download")
        // (how much of it: on the stub)
        switch (d.state) {
        case "looking": return qsTr("Looking for a link…")
        case "queued": return qsTr("Waiting its turn")
        case "downloading": return qsTr("Downloading")
        case "paused": return qsTr("Paused")
        case "failed": return qsTr("Not downloaded")
        case "done": return qsTr("Ready offline")
        }
        return ""
    }
    function offlineLine(d) {
        if (!d || !d.state)
            return qsTr("To watch without a connection")
        const amount = d.size > 0 ? qsTr("%1 of %2").arg(formatSize(d.done)).arg(formatSize(d.size)) : ""
        switch (d.state) {
        case "looking": return qsTr("Asking your add-ons")
        case "queued": return amount || qsTr("Two at a time: it comes next")
        case "downloading": {
            if (d.error)
                return d.error
            // (how long first: when narrow, the amount goes)
            const parts = []
            if (d.rate > 0) {
                const left = (d.size - d.done) / d.rate
                if (d.size > d.done)
                    parts.push(left < 60 ? qsTr("Under a minute left") : qsTr("%1 left").arg(formatDuration(left)))
                parts.push(formatSize(d.rate) + "/s")
            }
            parts.push(amount)
            return parts.filter(s => s).join(" · ")
        }
        case "paused": return amount
        case "failed": return d.error || ""
        case "done": return d.size > 0 ? qsTr("On this computer · %1").arg(formatSize(d.size)) : qsTr("On this computer")
        }
        return ""
    }
    function offlineStub(d) {
        if (!d || !d.state)
            return ""
        if ((d.state === "downloading" || d.state === "paused") && d.size > 0)
            return Math.floor((d.progress || 0) * 100) + "%"
        return ""
    }

    function formatDuration(seconds) {
        const m = Math.round((seconds || 0) / 60)
        if (m < 60)
            return qsTr("%1 min").arg(m)
        return qsTr("%1 h %2 min").arg(Math.floor(m / 60)).arg(m % 60)
    }

    function shuffled(list) {
        const a = list.slice()
        for (let i = a.length - 1; i > 0; --i) {
            const j = Math.floor(Math.random() * (i + 1));
            [a[i], a[j]] = [a[j], a[i]]
        }
        return a
    }

    // ARIS: the image a page's card shows in its window, chosen with a tile's
    // button ("" when none: the card picks one itself)
    readonly property var featuredMap: {
        try { return JSON.parse(Settings.featured || "{}") } catch (e) { return ({}) }
    }
    function featured(page) { return (page && featuredMap[page]) || "" }
    // the same image again takes it away
    function toggleFeatured(page, url) {
        if (!page)
            return
        const m = Object.assign({}, featuredMap)
        if (!url || m[page] === url)
            delete m[page]
        else
            m[page] = url
        Settings.featured = JSON.stringify(m)
    }

    function songs(n) { return n === 1 ? qsTr("1 song") : qsTr("%1 songs").arg(n) }
    function items(n) { return n === 1 ? qsTr("1 item") : qsTr("%1 items").arg(n) }
}
