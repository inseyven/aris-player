// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "sampleaddon.h"

#include <QCoreApplication>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QUrl>

namespace SampleAddon {

namespace {
const char *const kHost = "classics.visiv.invalid";

QString base() { return QStringLiteral("https://") + QLatin1String(kHost); }

// the films, as resources/sample/catalog.json lists them
const QJsonArray &films()
{
    static const QJsonArray all = [] {
        QFile f(QStringLiteral(":/sample/catalog.json"));
        if (!f.open(QIODevice::ReadOnly))
            return QJsonArray();
        return QJsonDocument::fromJson(f.readAll()).object().value(QStringLiteral("films")).toArray();
    }();
    return all;
}

QString image(const QString &file) { return base() + QStringLiteral("/img/") + file; }

QJsonObject preview(const QJsonObject &f)
{
    return {
        {QStringLiteral("id"), f.value(QStringLiteral("id"))},
        {QStringLiteral("type"), QStringLiteral("movie")},
        {QStringLiteral("name"), f.value(QStringLiteral("name"))},
        {QStringLiteral("poster"), image(QStringLiteral("poster-") + f.value(QStringLiteral("slug")).toString() + QStringLiteral(".jpg"))},
        {QStringLiteral("posterShape"), QStringLiteral("poster")},
        {QStringLiteral("releaseInfo"), QString::number(f.value(QStringLiteral("year")).toInt())},
        {QStringLiteral("description"), f.value(QStringLiteral("description"))},
        {QStringLiteral("genres"), f.value(QStringLiteral("genres"))},
    };
}

QJsonObject meta(const QJsonObject &f)
{
    QJsonObject m = preview(f);
    m.insert(QStringLiteral("background"), image(QStringLiteral("backdrop-") + f.value(QStringLiteral("slug")).toString() + QStringLiteral(".jpg")));
    m.insert(QStringLiteral("runtime"), QStringLiteral("%1 min").arg(f.value(QStringLiteral("runtime")).toInt()));
    m.insert(QStringLiteral("director"), QJsonArray{f.value(QStringLiteral("director"))});
    m.insert(QStringLiteral("year"), f.value(QStringLiteral("year")));
    // what it is free under, and where it comes from
    m.insert(QStringLiteral("description"), f.value(QStringLiteral("description")).toString() + QStringLiteral("\n\n")
                                                + f.value(QStringLiteral("credit")).toString());
    return m;
}

QByteArray json(const QJsonObject &o) { return QJsonDocument(o).toJson(QJsonDocument::Compact); }

QByteArray manifest()
{
    const auto catalog = [](const char *id, const QString &name) {
        return QJsonObject{
            {QStringLiteral("type"), QStringLiteral("movie")},
            {QStringLiteral("id"), QLatin1String(id)},
            {QStringLiteral("name"), name},
            {QStringLiteral("extra"), QJsonArray{QJsonObject{{QStringLiteral("name"), QStringLiteral("search")}},
                                                 QJsonObject{{QStringLiteral("name"), QStringLiteral("skip")}}}},
        };
    };
    return json({
        {QStringLiteral("id"), QStringLiteral("app.visiv.freeclassics")},
        {QStringLiteral("version"), QStringLiteral("1.0.0")},
        {QStringLiteral("name"), QCoreApplication::translate("SampleAddon", "Free Classics")},
        {QStringLiteral("description"), QCoreApplication::translate("SampleAddon",
            "Films in the public domain from the Internet Archive, and Blender Studio’s open movies. "
            "Free to watch: a sample of what add-ons do.")},
        {QStringLiteral("logo"), image(QStringLiteral("logo.png"))},
        {QStringLiteral("resources"), QJsonArray{QStringLiteral("catalog"), QStringLiteral("meta"), QStringLiteral("stream")}},
        {QStringLiteral("types"), QJsonArray{QStringLiteral("movie")}},
        {QStringLiteral("idPrefixes"), QJsonArray{QStringLiteral("freeclassics:")}},
        {QStringLiteral("catalogs"), QJsonArray{
            catalog("spooky", QCoreApplication::translate("SampleAddon", "Spooky Classics")),
            catalog("classics", QCoreApplication::translate("SampleAddon", "Classic Cinema")),
            catalog("blender", QCoreApplication::translate("SampleAddon", "Blender Open Movies")),
        }},
    });
}

QJsonObject find(const QString &id)
{
    for (const QJsonValue &v : films())
        if (v.toObject().value(QStringLiteral("id")).toString() == id)
            return v.toObject();
    return {};
}
} // namespace

QString manifestUrl() { return base() + QStringLiteral("/manifest.json"); }

bool answer(const QString &address, int *status, QByteArray *body)
{
    const QUrl url(address);
    if (url.host().compare(QLatin1String(kHost), Qt::CaseInsensitive) != 0)
        return false;
    *status = 404;
    body->clear();
    const QStringList parts = url.path(QUrl::FullyDecoded).split(QLatin1Char('/'), Qt::SkipEmptyParts);
    if (parts.isEmpty())
        return true;
    if (parts.size() == 1 && parts[0] == u"manifest.json") {
        *body = manifest();
        *status = 200;
        return true;
    }
    if (parts.size() == 2 && parts[0] == u"img") {
        QFile f(QStringLiteral(":/sample/") + parts[1]);
        if (f.open(QIODevice::ReadOnly)) {
            *body = f.readAll();
            *status = 200;
        }
        return true;
    }
    if (parts.size() < 3)
        return true;
    const QString resource = parts[0];
    QString id = parts[2];
    QString extra = parts.size() > 3 ? parts[3] : QString();
    if (extra.isEmpty() && id.endsWith(QLatin1String(".json")))
        id.chop(5);
    if (extra.endsWith(QLatin1String(".json")))
        extra.chop(5);
    if (resource == u"catalog") {
        QString search;
        int skip = 0;
        for (const QString &pair : extra.split(QLatin1Char('&'), Qt::SkipEmptyParts)) {
            const QString key = pair.section(QLatin1Char('='), 0, 0), value = pair.section(QLatin1Char('='), 1);
            if (key == u"search")
                search = value.trimmed();
            else if (key == u"skip")
                skip = value.toInt();
        }
        QJsonArray metas;
        if (skip == 0) {
            for (const QJsonValue &v : films()) {
                const QJsonObject f = v.toObject();
                const bool in = search.isEmpty() ? f.value(QStringLiteral("catalog")).toString() == id
                                                 : (f.value(QStringLiteral("name")).toString() + QLatin1Char(' ')
                                                    + f.value(QStringLiteral("director")).toString()).contains(search, Qt::CaseInsensitive);
                // (a search answers once, in the first catalog)
                if (in && (search.isEmpty() || id == u"spooky"))
                    metas.append(preview(f));
            }
        }
        *body = json({{QStringLiteral("metas"), metas}});
        *status = 200;
        return true;
    }
    if (resource == u"meta" || resource == u"stream") {
        const QJsonObject film = find(id);
        if (film.isEmpty())
            return true;
        const QJsonObject *f = &film;
        if (resource == u"meta") {
            *body = json({{QStringLiteral("meta"), meta(film)}});
        } else {
            const QJsonObject stream{
                {QStringLiteral("url"), f->value(QStringLiteral("stream"))},
                {QStringLiteral("name"), f->value(QStringLiteral("host"))},
                {QStringLiteral("title"), f->value(QStringLiteral("quality")).toString() + QLatin1Char('\n') + f->value(QStringLiteral("license")).toString()},
            };
            *body = json({{QStringLiteral("streams"), QJsonArray{stream}}});
        }
        *status = 200;
        return true;
    }
    return true;
}

} // namespace SampleAddon
