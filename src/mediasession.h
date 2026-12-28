// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - the system's media controls: the keyboard's media keys, the media
// panel of Windows (volume flyout, lock screen) and MPRIS on Linux (Plasma's
// and GNOME's media widgets)
#pragma once

#include <QImage>
#include <QObject>
#include <QTimer>

#include <memory>

class MpvPlayer;
class QWindow;

class MediaSession : public QObject
{
    Q_OBJECT

public:
    explicit MediaSession(MpvPlayer *player, QObject *parent = nullptr);
    ~MediaSession() override;

    // Windows: the controls belong to the main window
    void attach(QWindow *window);

    struct Backend;

private:
    void scheduleMetadata();
    void updateMetadata();
    void updateStatus();
    void updateTimeline();
    void setArtwork(const QImage &image);

    MpvPlayer *m_player;
    std::unique_ptr<Backend> d;
    QTimer m_metadataTimer;
    QTimer m_timelineTimer;
    int m_artworkRequest = 0;
    QString m_artworkFor;
};
