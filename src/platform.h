// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - platform integration (HDR display, GPU vendor, window materials)
#pragma once

#include <QObject>
#include <QRectF>
#include <QStringList>
#include <QUrl>
#include <QWindow>

class Platform : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool hdrDisplay READ hdrDisplay NOTIFY hdrDisplayChanged FINAL)
    // the app's own pictures (tools/showcase): what lies behind the glass,
    // already blurred, where there is no desktop to show through it
    // (ARIS_SHOWCASE=<picture>); empty always but then
    Q_PROPERTY(QUrl showcase READ showcase CONSTANT FINAL)
    Q_PROPERTY(bool backdropAvailable READ backdropAvailable CONSTANT FINAL)
    Q_PROPERTY(bool systemBackdrop READ systemBackdrop CONSTANT FINAL)
    Q_PROPERTY(QString gpuName READ gpuName CONSTANT FINAL)
    // NVIDIA or Intel: the GPU has video super resolution (and RTX Video HDR)
    Q_PROPERTY(bool enhancementsSupported READ enhancementsSupported CONSTANT FINAL)
    Q_PROPERTY(bool windows READ windows CONSTANT FINAL)
    // macOS: the system's window (traffic lights, corners), Metal, MetalFX
    Q_PROPERTY(bool mac READ mac CONSTANT FINAL)
    Q_PROPERTY(QString version READ version CONSTANT FINAL)
    Q_PROPERTY(bool darkSystemTheme READ darkSystemTheme NOTIFY darkSystemThemeChanged FINAL)
    // keep the app's windows above the others
    Q_PROPERTY(bool onTop READ onTop WRITE setOnTop NOTIFY onTopChanged FINAL)
    // what is on the clipboard (text), to offer an add-on address found there
    Q_PROPERTY(QString clipboardText READ clipboardText NOTIFY clipboardChanged FINAL)

public:
    explicit Platform(QObject *parent = nullptr);

    bool hdrDisplay() const { return m_hdrDisplay; }
    QUrl showcase() const { const QString p = qEnvironmentVariable("ARIS_SHOWCASE"); return p.isEmpty() ? QUrl() : QUrl::fromLocalFile(p); }
    bool backdropAvailable() const { return m_backdropAvailable; }
    bool systemBackdrop() const { return m_systemBackdrop; }
    QString gpuName() const { return m_gpuName; }
    uint gpuVendor() const { return m_gpuVendor; }
    // (macOS: MetalFX's upscaling)
    bool enhancementsSupported() const { return m_metalFx || m_gpuVendor == 0x10DE || m_gpuVendor == 0x8086; }
    bool darkSystemTheme() const;
    QString version() const { return QStringLiteral(VISIV_VERSION); }
    // the builds page (dist branch: ARIS-Setup-<version>.exe). The repository
    // is still called VLQD; GitHub redirects this address after a rename
    Q_INVOKABLE void openReleases() const;
    QString clipboardText() const;
    bool onTop() const { return m_onTop; }
    void setOnTop(bool onTop);
#ifdef Q_OS_WIN
    bool windows() const { return true; }
#else
    bool windows() const { return false; }
#endif
#ifdef Q_OS_MACOS
    bool mac() const { return true; }
#else
    bool mac() const { return false; }
#endif

    // re-check the HDR state of the display showing `window`
    Q_INVOKABLE void updateDisplay(QWindow *window);
    // Windows: make a frameless window able to show per-pixel transparency and
    // the system backdrop. Qt makes frameless translucent windows WS_EX_LAYERED,
    // which disables both; `mainFrame` also gives the window a native (but
    // invisible) frame for the backdrop, Snap and the minimize/maximize animations.
    Q_INVOKABLE void prepareWindow(QWindow *window, bool mainFrame);
    // Windows: `follower` takes `leader`'s place as it moves and resizes, in
    // the same step (the video controls window over the main window)
    // `rect`: only that part of the leader (its coordinates); empty: all of it
    Q_INVOKABLE void followWindow(QWindow *follower, QWindow *leader, const QRectF &rect = QRectF());
    // Windows: the pointer passes through `window` to what is below
    Q_INVOKABLE void setClickThrough(QWindow *window);
    // a click anywhere outside the text field being typed in ends its typing
    // (its editingFinished: what was typed applies), as on a form
    Q_INVOKABLE void endTypingOnClickOutside(QWindow *window);
    // the pointer hidden over the window (or shown again), at once — a pointer
    // handler's cursor only changes with the next movement
    Q_INVOKABLE void setPointerHidden(QWindow *window, bool hidden);
    // Windows: `window` belongs to `owner` (always above it) and comes to
    // the front: the settings over the video controls' window, which would
    // otherwise cover them and take their clicks
    Q_INVOKABLE void setOwner(QWindow *window, QWindow *owner);
    // fit the window in the available area of its screen and center it
    Q_INVOKABLE void centerWindow(QWindow *window);
    // the size a window will have shown full screen (or maximized), given to it
    // before it is shown: its first picture is then the whole screen, not the
    // size it was made with, stretched while it starts
    Q_INVOKABLE void fitToScreen(QWindow *window, bool fullScreen);
    // Windows 11 rounded corners (off when maximized or full screen)
    // maximized or back to its size, by the system (Windows: Qt would only
    // move a frameless window over the work area and back, which the system
    // does not know of: snapping, dragging it off the top and leaving full
    // screen then went by other sizes than the window's)
    Q_INVOKABLE void setMaximized(QWindow *window, bool maximized);
    Q_INVOKABLE void setWindowRounded(QWindow *window, bool rounded);
    // rounded corners without the DWM border (the transparent controls window)
    Q_INVOKABLE void setWindowCorners(QWindow *window, bool rounded, bool border);
    // blur the desktop behind the window (Windows 11 acrylic), rounded corners, shadow
    // style: 0 light blur (always, also inactive), 1 Windows 11 acrylic (solid
    // while inactive), 2 acrylic through the accent (frosted, also inactive)
    // `cornerRadius` (logical px, 0: the system's): rounder corners drawn by the
    // scene, transparent outside them; the blur then comes from a window of
    // its own just below, cut to them
    // a double click on an empty part of the title bar (macOS: the system's
    // action; elsewhere maximize or back)
    Q_INVOKABLE void titleBarDoubleClicked(QWindow *window);
    // macOS: the main window's taller title bar (the traffic lights on the top row)
    Q_INVOKABLE void setTallTitleBar(QWindow *window);
    // macOS: where the traffic lights are (empty elsewhere, or full screen)
    Q_INVOKABLE QRectF trafficLights(QWindow *window) const;
    // macOS: the traffic lights shown or faded away (with the player's controls)
    Q_INVOKABLE void setWindowButtonsShown(QWindow *window, bool shown);
    Q_INVOKABLE void setWindowBackdrop(QWindow *window, bool blur, bool dark, int style = 0, qreal cornerRadius = 0);
    // diagnostics written to <AppData>/VISIV/diagnostics.txt
    Q_INVOKABLE void note(const QString &line);
    Q_INVOKABLE QString diagnosticsPath() const;

    // leave the application (main window closed, Ctrl+Q). See main.cpp.
    // (aboutToExit first: the window says how it was left before all goes)
    Q_INVOKABLE void requestExit() { emit aboutToExit(); emit exitRequested(); }

    // native file pickers
    Q_INVOKABLE QList<QUrl> pickMedia(const QString &title);
    Q_INVOKABLE QUrl pickSubtitle(const QString &title);
    Q_INVOKABLE QString pickFolder(const QString &title);
    // an ARIS add-on's file (.arise, or a .zip of its folder): "" if none
    Q_INVOKABLE QString pickAddonFile(const QString &title);
    // a mood of one's own as a file (.arismood), to give to others: where to, asked
    // for. {path} where it is, {error} why not, {} not wanted after all
    Q_INVOKABLE QVariantMap saveMood(const QVariantMap &mood);
    // one of them, chosen or given: {name, hue, vivid, dark, sober, land}, or {error}; {} none chosen
    Q_INVOKABLE QVariantMap pickMood();
    Q_INVOKABLE QVariantMap readMood(const QString &path) const;
    static bool isMoodFile(const QString &path) { return path.endsWith(QLatin1String(".arismood"), Qt::CaseInsensitive); }
    // the system's Videos and Music folders (those that exist)
    Q_INVOKABLE QVariantList standardFolders() const;
    // the keys held right now (Ctrl, Shift…): Qt.ControlModifier | …
    Q_INVOKABLE int keyboardModifiers() const;

signals:
    // (a double click on it, or it given to ARIS)
    void moodOpened(const QString &path);
    void aboutToExit();
    void exitRequested();
    void clipboardChanged();
    void onTopChanged();
    void hdrDisplayChanged();
    void darkSystemThemeChanged();

private:
    bool m_hdrDisplay = false;
    bool m_backdropAvailable = false; // some kind of desktop blur
    bool m_systemBackdrop = false;    // Windows 11 22H2 DWMWA_SYSTEMBACKDROP_TYPE
    QStringList m_log;
    bool m_onTop = false;
    QString m_gpuName;
    uint m_gpuVendor = 0;
    bool m_metalFx = false;
};
