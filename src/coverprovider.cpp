// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "coverprovider.h"
#include "mpvplayer.h"

#include <QMetaObject>
#include <QThread>

QImage CoverProvider::requestImage(const QString &, QSize *size, const QSize &requestedSize)
{
    QImage image;
    // the player lives in the GUI thread
    if (QThread::currentThread() == m_player->thread())
        image = m_player->coverImage();
    else
        QMetaObject::invokeMethod(m_player, [&] { image = m_player->coverImage(); }, Qt::BlockingQueuedConnection);

    if (!image.isNull() && !requestedSize.isEmpty())
        image = image.scaled(requestedSize, Qt::KeepAspectRatioByExpanding, Qt::SmoothTransformation);
    if (size)
        *size = image.size();
    return image;
}
