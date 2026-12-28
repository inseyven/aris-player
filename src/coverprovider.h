// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <QQuickImageProvider>

class MpvPlayer;

// image://visivcover/<serial> -> artwork of the current media
class CoverProvider : public QQuickImageProvider
{
public:
    explicit CoverProvider(MpvPlayer *player)
        : QQuickImageProvider(QQuickImageProvider::Image)
        , m_player(player)
    {}

    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;

private:
    MpvPlayer *m_player;
};
