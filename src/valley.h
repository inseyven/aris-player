// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// The valley, the cut paper landscape over the top of each page,
// each section a place in it. Drawn at the size asked for, wider the further
// it goes (its things keep their size).
//   image://valley/scene-<place>-<holiday|none>-<night 0|1>-<px per dp ×100>-<sky's hex>
//   image://valley/hill-<back|front>-<hex>-<corner px>-<px per dp ×100>  the foot of the page: what plays (its
//                                                       front one with the sheet's lower corners)
//   image://valley/foot-<holiday|none>-<leaves' hex>-<cat's hex>       what stands on it
//   image://valley/relief-<hex near>-<hex far>          the sober style's, two quiet hills
//   image://valley/stitch-<hex>-<radius px>-<stroke ×10> a row of stitches, open at the right
#pragma once

#include <QQuickImageProvider>

class ValleyProvider : public QQuickImageProvider
{
public:
    ValleyProvider();
    QImage requestImage(const QString &id, QSize *size, const QSize &requestedSize) override;
};
