// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Leer: the backgrounds an artist makes for the reader (an .arisroom file: a
// zip with room.json and its pictures, one for a page or a strip and one for
// two pages), or a picture of the user's own. Put in from a file or a link,
// kept in the app's folder. ARIS sells none and lists none.
// (docs/reader-backgrounds.md says how one is made)
#pragma once

#include <QObject>
#include <QVariantList>

class Rooms : public QObject
{
    Q_OBJECT
    // [{key ("own:<id>"), name, artist, link, license, color, page, spread}]
    // (page, spread: file URLs; the last put in first)
    Q_PROPERTY(QVariantList list READ list NOTIFY changed FINAL)
    Q_PROPERTY(bool busy READ busy NOTIFY busyChanged FINAL)

public:
    explicit Rooms(QObject *parent = nullptr);

    QVariantList list() const { return m_list; }
    bool busy() const { return m_busy; }

    static bool isRoomFile(const QString &path);
    // a file (.arisroom, or a picture), or the https address of one.
    // installed() or failed() follows
    Q_INVOKABLE void install(const QString &pathOrLink);
    // asks for the file
    Q_INVOKABLE void choose();
    Q_INVOKABLE void remove(const QString &key);

signals:
    void changed();
    void busyChanged();
    void installed(const QString &key, const QString &name);
    void failed(const QString &why);

private:
    void load();
    void installFile(const QString &path, const QString &name);

    QVariantList m_list;
    bool m_busy = false;
};
