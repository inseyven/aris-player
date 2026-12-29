// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: protected video: PlayReady and Widevine on Windows, FairPlay on macOS
// (drmplayback_mac.mm, the system's own player). On Windows mpv cannot play it: the
// keys stay inside Windows' own content protection, which a page of Microsoft
// Edge's WebView2 (part of Windows) reaches through Encrypted Media
// Extensions. ARIS hosts that page — its own player, Shaka Player, nothing
// else — in the video's window, and drives it: what to play and the licence
// server's address (an add-on's), play, pause, seek, the volume. It says back
// where it is and what went wrong. The page sees nothing of ARIS but this.
#pragma once

#include <QObject>
#include <QSize>
#include <QVariantMap>

class DrmPlayback : public QObject
{
    Q_OBJECT
public:
    explicit DrmPlayback(QObject *parent = nullptr);
    ~DrmPlayback() override;

    // why it cannot play here ("" when it can)
    static QString unavailable();

    // `host`: the native window the video lies in (its HWND); `stream`:
    // {url, title, start, volume (0-1), muted, drm: {licenseUrl, headers,
    // robustness ("" any, "2000" software, "3000" hardware)}}; on macOS (FairPlay)
    // drm also has certificateUrl, request ("", "form", "json") and contentId
    void open(quintptr host, const QVariantMap &stream);
    void close();
    bool isOpen() const { return m_open; }
    void setPaused(bool paused);
    void seek(double seconds);
    void setVolume(double volume, bool muted);
    // its audio and subtitles, by the ids `tracks` gives (subtitles: 0 none)
    void selectAudio(int id);
    void selectText(int id);

signals:
    // where it is (seconds; duration 0: live or not known yet)
    void state(double time, double duration, bool paused, bool buffering, bool seekable);
    // the first picture
    void started(int width, int height);
    void ended();
    void failed(const QString &why);
    // its audio and subtitles: [{id, language, label, channels, selected}],
    // [{id, language, label, forced, selected}]
    void tracks(const QVariantList &audio, const QVariantList &text);

#ifdef Q_OS_MACOS
public:
    // its picture: an AVPlayerLayer (nullptr: none)
    void *layer() const;
#endif

private:
#ifdef Q_OS_MACOS
    void look();
    void sayTracks();
#endif
    void post(const QVariantMap &message);
    void received(const QString &json);
    bool m_open = false;
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
    struct Web;
    Web *m_web = nullptr;
    friend struct Web;
#endif
    QVariantMap m_pending; // what to load once the page is ready
    bool m_ready = false;
};
