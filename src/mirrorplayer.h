// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// VS mode (Settings › Advanced, a lab): what plays, also on another monitor.
// Not the system's duplicate display: a second, quiet mpv in a full-screen
// window of its own on the other monitor, so each picture is made for its
// own display (its HDR, its peak, its size). It follows the main player:
// the same file (torrents and links with their headers too), the same
// subtitles and filters, pause, seeks, speed, and its time kept to the main
// one's (nudged by speed while close, a seek when far).
#pragma once

#include <QObject>
#include <QPointer>
#include <QTimer>
#include <QUrl>
#include <QVariantList>
#include <QWindow>

struct mpv_handle;
class MpvPlayer;
class Settings;
class MirrorVideo;

class MirrorPlayer : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool active READ active NOTIFY activeChanged FINAL)
    // another monitor to play on
    Q_PROPERTY(bool available READ available NOTIFY availableChanged FINAL)
    Q_PROPERTY(QString screenName READ screenName NOTIFY activeChanged FINAL)
    // how far behind (+) or ahead (−) of the main picture, in ms (for the button's tip)
    Q_PROPERTY(int drift READ drift NOTIFY driftChanged FINAL)

public:
    MirrorPlayer(MpvPlayer *player, Settings *settings, QObject *parent = nullptr);
    ~MirrorPlayer() override;

    bool active() const { return m_mpv != nullptr; }
    bool available() const;
    QString screenName() const;
    int drift() const { return m_drift; }

    // the two monitors, this one first: {name, width, height, rate, hdr, peak,
    // black, white, bits}, as the system tells them (peak, black and white in
    // cd/m², 0: not known). Read as it is asked for
    Q_INVOKABLE QVariantList monitors(QWindow *mainWindow) const;
    // with three monitors or more: how many others there are, and the next of them
    Q_INVOKABLE int others() const;
    Q_INVOKABLE void chooseNext(QWindow *mainWindow);
    // a test picture (tools/patterns.py): "blacks", "peaks", "ramps",
    // "motion" or "sdr", as a file mpv can open; empty if it could not be written
    Q_INVOKABLE QUrl pattern(const QString &name) const;

    // on the monitor the main window is not on
    Q_INVOKABLE void start(QWindow *mainWindow);
    Q_INVOKABLE void stop();
    Q_INVOKABLE void toggle(QWindow *mainWindow);

signals:
    void activeChanged();
    void availableChanged();
    void driftChanged();

private:
    void follow();
    void keepKeyboard();
    void place(QWindow *surface, class QScreen *screen);
    void load(const QString &path);
    void drainEvents();
    void copyString(const char *name);
    bool setString(const char *name, const QByteArray &value);

    MpvPlayer *m_player;
    Settings *m_settings;
    mpv_handle *m_mpv = nullptr;
    QPointer<QWindow> m_surface;
    QString m_wanted;             // the other monitor chosen (its name)
    MirrorVideo *m_video = nullptr; // (macOS: what draws it)
    QPointer<QWindow> m_main;     // where the keyboard goes back to
    QTimer m_tick;
    QString m_loaded;
    bool m_ready = false;
    bool m_paused = true;
    double m_speed = 1;
    int m_drift = 0;
    int m_ticks = 0;
};
