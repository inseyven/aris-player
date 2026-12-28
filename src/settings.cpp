// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "settings.h"

Settings::Settings(QObject *parent)
    : QObject(parent)
    , m_store(QSettings::IniFormat, QSettings::UserScope, QStringLiteral("ARIS"), QStringLiteral("ARIS"))
{
    // the introduction seen in 0.14 / 0.5 was kept where it could not be read
    // back (a group called "general" is the file's own): moved
    if (!m_store.contains(QStringLiteral("intro/seen")) && m_store.value(QStringLiteral("General/introSeen")).toBool()) {
        m_store.setValue(QStringLiteral("intro/seen"), true);
        m_store.remove(QStringLiteral("General/introSeen"));
    }
}

void Settings::addRecent(const QString &url)
{
    // (VS mode's test pictures are not something played)
    if (url.contains(QLatin1String("/aris-patterns/")) && url.endsWith(QLatin1String(".mkv")))
        return;
    QStringList list = recentFiles();
    list.removeAll(url);
    list.prepend(url);
    while (list.size() > 24)
        list.removeLast();
    setRecentFiles(list);
}

void Settings::clearRecent()
{
    setRecentFiles({});
}

void Settings::removeRecent(const QString &url)
{
    QStringList list = recentFiles();
    list.removeAll(url);
    setRecentFiles(list);
}

void Settings::addFolder(const QString &path)
{
    if (path.isEmpty())
        return;
    QStringList list = folders();
    if (list.contains(path))
        return;
    list.append(path);
    setFolders(list);
}

void Settings::removeFolder(const QString &path)
{
    QStringList list = folders();
    list.removeAll(path);
    setFolders(list);
}
