// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "rooms.h"
#include "cbz.h"
#include "http.h"

#include <QBuffer>
#include <QColor>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileDialog>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QTemporaryFile>
#include <QUrl>
#include <QUuid>

namespace {

constexpr qint64 kPicture = 24 * 1024 * 1024;
constexpr qint64 kFile = 60 * 1024 * 1024;

QString folder()
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/reader-rooms");
}

// one line of text, cut to size
QString line(const QJsonValue &v, int most)
{
    return v.toString().simplified().left(most);
}

// what a picture is ("jpg", "png"; empty: not one to show), and its size
QString kindOf(const QByteArray &data, QSize *size)
{
    QBuffer buffer;
    buffer.setData(data);
    buffer.open(QIODevice::ReadOnly);
    QImageReader reader(&buffer);
    reader.setDecideFormatFromContent(true);
    const QByteArray format = reader.format();
    *size = reader.size();
    if (!size->isValid() || size->width() < 640 || size->height() < 360 || size->width() > 8192 || size->height() > 8192)
        return {};
    return format == "jpeg" ? QStringLiteral("jpg") : format == "png" ? QStringLiteral("png") : QString();
}

// the room's color when none is said: its picture's, dimmed
QString colorOf(const QByteArray &data)
{
    const QImage tiny = QImage::fromData(data).scaled(1, 1, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    return tiny.isNull() ? QStringLiteral("#2A211C") : tiny.pixelColor(0, 0).darker(135).name();
}

bool write(const QString &path, const QByteArray &data)
{
    QSaveFile f(path);
    return f.open(QIODevice::WriteOnly) && f.write(data) == data.size() && f.commit();
}

} // namespace

Rooms::Rooms(QObject *parent) : QObject(parent)
{
    load();
}

bool Rooms::isRoomFile(const QString &path)
{
    return path.endsWith(QLatin1String(".arisroom"), Qt::CaseInsensitive);
}

void Rooms::load()
{
    m_list.clear();
    const QFileInfoList dirs = QDir(folder()).entryInfoList(QDir::Dirs | QDir::NoDotAndDotDot);
    QList<QPair<double, QVariantMap>> found;
    for (const QFileInfo &d : dirs) {
        QFile f(d.absoluteFilePath() + QStringLiteral("/room.json"));
        if (!f.open(QIODevice::ReadOnly))
            continue;
        const QJsonObject o = QJsonDocument::fromJson(f.read(64 * 1024)).object();
        const auto picture = [&](const char *name) {
            const QString file = o.value(QLatin1String(name)).toString();
            const QString path = d.absoluteFilePath() + QLatin1Char('/') + file;
            return !file.isEmpty() && !file.contains(QLatin1Char('/')) && QFile::exists(path) ? QUrl::fromLocalFile(path).toString() : QString();
        };
        const QString page = picture("page"), spread = picture("spread");
        if (page.isEmpty())
            continue;
        found.append({o.value(QStringLiteral("added")).toDouble(), {
            {QStringLiteral("key"), QStringLiteral("own:") + d.fileName()},
            {QStringLiteral("name"), o.value(QStringLiteral("name")).toString()},
            {QStringLiteral("artist"), o.value(QStringLiteral("artist")).toString()},
            {QStringLiteral("link"), o.value(QStringLiteral("link")).toString()},
            {QStringLiteral("license"), o.value(QStringLiteral("license")).toString()},
            {QStringLiteral("color"), o.value(QStringLiteral("color")).toString()},
            {QStringLiteral("page"), page},
            {QStringLiteral("spread"), spread.isEmpty() ? page : spread}}});
    }
    std::sort(found.begin(), found.end(), [](const auto &a, const auto &b) { return a.first > b.first; });
    for (const auto &f : std::as_const(found))
        m_list.append(f.second);
    emit changed();
}

void Rooms::choose()
{
    const QString path = QFileDialog::getOpenFileName(nullptr, tr("Add a Background"),
                                                      QStandardPaths::writableLocation(QStandardPaths::DownloadLocation),
                                                      tr("Backgrounds and pictures") + QStringLiteral(" (*.arisroom *.jpg *.jpeg *.png)"));
    if (!path.isEmpty())
        install(path);
}

void Rooms::install(const QString &pathOrLink)
{
    const QString what = pathOrLink.trimmed();
    if (what.startsWith(QLatin1String("file:")) || !what.contains(QLatin1String("://"))) {
        const QString path = what.startsWith(QLatin1String("file:")) ? QUrl(what).toLocalFile() : what;
        installFile(path, QFileInfo(path).completeBaseName());
        return;
    }
    const QUrl url(what);
    if (url.scheme() != u"https" || url.host().isEmpty()) {
        emit failed(tr("A background's link begins with https://"));
        return;
    }
    if (m_busy)
        return;
    m_busy = true;
    emit busyChanged();
    Http::get(what, {}, this, [this, url](int status, const QByteArray &body, const QString &) {
        m_busy = false;
        emit busyChanged();
        if (status != 200 || body.isEmpty()) {
            emit failed(tr("The background could not be downloaded."));
            return;
        }
        QTemporaryFile file;
        if (!file.open() || file.write(body) != body.size() || !file.flush()) {
            emit failed(tr("The background could not be saved."));
            return;
        }
        installFile(file.fileName(), QFileInfo(url.path()).completeBaseName());
    }, kFile, 120000);
}

void Rooms::installFile(const QString &path, const QString &name)
{
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly) || file.size() > kFile) {
        emit failed(tr("That file could not be opened."));
        return;
    }
    QJsonObject out;
    QByteArray page, spread;
    QSize pageSize, spreadSize;
    if (file.peek(2) == "PK") {
        // an artist's: room.json and the pictures it names
        const QList<Cbz::Entry> entries = Cbz::entries(path);
        const auto entry = [&](const QString &wanted, qint64 limit) {
            for (const Cbz::Entry &e : entries)
                if (e.name == wanted)
                    return Cbz::read(path, e, nullptr, limit);
            return QByteArray();
        };
        const QJsonObject in = QJsonDocument::fromJson(entry(QStringLiteral("room.json"), 64 * 1024)).object();
        if (in.value(QStringLiteral("room")).toInt() != 1 || line(in.value(QStringLiteral("name")), 60).isEmpty()) {
            emit failed(tr("That file is not a background for the reader."));
            return;
        }
        page = entry(in.value(QStringLiteral("page")).toString(), kPicture);
        spread = entry(in.value(QStringLiteral("spread")).toString(), kPicture);
        out.insert(QStringLiteral("name"), line(in.value(QStringLiteral("name")), 60));
        out.insert(QStringLiteral("artist"), line(in.value(QStringLiteral("artist")), 60));
        out.insert(QStringLiteral("license"), line(in.value(QStringLiteral("license")), 200));
        const QUrl link(in.value(QStringLiteral("link")).toString().trimmed());
        if (link.scheme() == u"https" && !link.host().isEmpty())
            out.insert(QStringLiteral("link"), link.toString(QUrl::FullyEncoded).left(500));
        static const QRegularExpression color(QStringLiteral("^#[0-9a-fA-F]{6}$"));
        if (color.match(in.value(QStringLiteral("color")).toString()).hasMatch())
            out.insert(QStringLiteral("color"), in.value(QStringLiteral("color")));
    } else {
        // a picture of one's own
        page = file.read(kPicture + 1);
        if (page.size() > kPicture)
            page.clear();
        out.insert(QStringLiteral("name"), name.simplified().left(60));
    }
    const QString pageKind = kindOf(page, &pageSize);
    if (pageKind.isEmpty()) {
        emit failed(tr("Its picture cannot be shown: a JPEG or a PNG, from 640 × 360 to 8192 pixels across."));
        return;
    }
    if (!out.contains(QStringLiteral("color")))
        out.insert(QStringLiteral("color"), colorOf(page));
    // (the same again, by the same artist: in place of the one there was)
    QString id;
    for (const QVariant &v : std::as_const(m_list)) {
        const QVariantMap r = v.toMap();
        if (!out.value(QStringLiteral("artist")).toString().isEmpty() && r.value(QStringLiteral("name")) == out.value(QStringLiteral("name")).toString()
            && r.value(QStringLiteral("artist")) == out.value(QStringLiteral("artist")).toString())
            id = r.value(QStringLiteral("key")).toString().mid(4);
    }
    const bool again = !id.isEmpty();
    if (!again)
        id = QUuid::createUuid().toString(QUuid::Id128).left(12);
    const QString dir = folder() + QLatin1Char('/') + id;
    // (new names: what is on the screen now is not written over)
    const QString stamp = QString::number(QDateTime::currentSecsSinceEpoch(), 36);
    const QStringList old = again ? QDir(dir).entryList(QDir::Files) : QStringList();
    bool ok = QDir().mkpath(dir);
    out.insert(QStringLiteral("page"), QStringLiteral("page-") + stamp + QLatin1Char('.') + pageKind);
    ok = ok && write(dir + QLatin1Char('/') + out.value(QStringLiteral("page")).toString(), page);
    if (const QString kind = spread.isEmpty() ? QString() : kindOf(spread, &spreadSize); !kind.isEmpty()) {
        out.insert(QStringLiteral("spread"), QStringLiteral("spread-") + stamp + QLatin1Char('.') + kind);
        ok = ok && write(dir + QLatin1Char('/') + out.value(QStringLiteral("spread")).toString(), spread);
    }
    out.insert(QStringLiteral("added"), double(QDateTime::currentMSecsSinceEpoch()));
    ok = ok && write(dir + QStringLiteral("/room.json"), QJsonDocument(out).toJson());
    if (!ok) {
        emit failed(tr("The background could not be saved."));
        return;
    }
    for (const QString &f : old)
        if (f != u"room.json" && f != out.value(QStringLiteral("page")).toString() && f != out.value(QStringLiteral("spread")).toString())
            QFile::remove(dir + QLatin1Char('/') + f);
    load();
    emit installed(QStringLiteral("own:") + id, out.value(QStringLiteral("name")).toString());
}

void Rooms::remove(const QString &key)
{
    static const QRegularExpression id(QStringLiteral("^own:([0-9a-f]{12})$"));
    const QRegularExpressionMatch m = id.match(key);
    if (!m.hasMatch())
        return;
    QDir(folder() + QLatin1Char('/') + m.captured(1)).removeRecursively();
    load();
}
