// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "icons.h"

#include <QFontDatabase>

Icons::Icons(QObject *parent)
    : QObject(parent)
{
    const int id = QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/VISIVIcons.ttf"));
    const QStringList families = QFontDatabase::applicationFontFamilies(id);
    fontFamily = families.isEmpty() ? QStringLiteral("VLCIcons") : families.first();
}
