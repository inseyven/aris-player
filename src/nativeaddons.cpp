// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "nativeaddons.h"
#include "addons.h"

#include "http.h"
#include "pagerenderer.h"
#include "interfacelanguage.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileDialog>
#include <QFileInfo>
#include <QJSEngine>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLoggingCategory>
#include <QPointer>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QSet>
#include <QStringDecoder>
#include <QThread>

#include <map>
#include <mutex>
#include <string>
#include <QTimeZone>
#include <QUrl>
#include <QUrlQuery>
#include <QXmlStreamReader>

#include <zlib.h>

#ifdef Q_OS_WIN
#include <winsock2.h>
#include <ws2tcpip.h>
#else
#include <netdb.h>
#include <sys/socket.h>
#endif

Q_LOGGING_CATEGORY(lcNative, "visiv.addons.native")

namespace {

const QString kSuffix = QStringLiteral(".addon.aris.invalid");
// what a script may keep, and how long one answer may take
constexpr qint64 kStorageLimit = 2 * 1024 * 1024;
// a file the user gives it (as much as the web gives it at once)
constexpr qint64 kFileLimit = 8 * 1024 * 1024;
constexpr int kAnswerMs = 30000;
// a script that does not give its thread back for this long is stopped
constexpr qint64 kRunMs = 4000;

QString appData(const QString &name)
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(dir);
    return dir + QLatin1Char('/') + name;
}

// ---- an add-on's file (.arise: a zip of its folder) ----------------------------

constexpr qint64 kPackageMax = 64ll << 20;     // the file
constexpr qint64 kUnpackedMax = 256ll << 20;   // all it holds, opened
constexpr int kEntriesMax = 4000;

quint16 le16(const char *p) { return quint16(uchar(p[0]) | uchar(p[1]) << 8); }
quint32 le32(const char *p) { return quint32(le16(p)) | quint32(le16(p + 2)) << 16; }

// its files into `into` (which must not exist yet): "" or what is wrong with it.
// Nothing written outside `into`: no absolute paths, no "..", no links; no
// encryption, no zip64; sizes checked as they are opened
QString unpackAddon(const QString &file, const QString &into)
{
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly))
        return NativeAddons::tr("It cannot be opened.");
    if (f.size() > kPackageMax)
        return NativeAddons::tr("It is too big for an add-on (over %1 MB).").arg(kPackageMax >> 20);
    const QByteArray zip = f.readAll();
    const char *d = zip.constData();
    const qint64 n = zip.size();
    // the end of its directory
    qint64 end = -1;
    for (qint64 i = n - 22; i >= 0 && i >= n - 22 - 65535; --i)
        if (le32(d + i) == 0x06054b50) {
            end = i;
            break;
        }
    const QString broken = NativeAddons::tr("It is not an add-on's file (not a zip, or damaged).");
    if (end < 0)
        return broken;
    const int entries = le16(d + end + 10);
    const qint64 dirSize = le32(d + end + 12), dirAt = le32(d + end + 16);
    if (entries == 0xffff || dirAt == 0xffffffff)
        return broken; // (zip64)
    if (entries > kEntriesMax)
        return NativeAddons::tr("It holds too many files for an add-on.");
    if (dirAt + dirSize > end)
        return broken;
    if (!QDir().mkpath(into))
        return NativeAddons::tr("Aris cannot write its folder.");
    const QString base = QDir(into).absolutePath();
    qint64 at = dirAt, unpacked = 0;
    for (int e = 0; e < entries; ++e) {
        if (at + 46 > end || le32(d + at) != 0x02014b50)
            return broken;
        const quint16 flags = le16(d + at + 8), method = le16(d + at + 10);
        const quint32 crc = le32(d + at + 16);
        const qint64 packed = le32(d + at + 20), size = le32(d + at + 24);
        const int nameLength = le16(d + at + 28), extraLength = le16(d + at + 30), commentLength = le16(d + at + 32);
        const quint32 attributes = le32(d + at + 38);
        const qint64 local = le32(d + at + 42);
        if (at + 46 + nameLength > end)
            return broken;
        QString name = (flags & 0x800) ? QString::fromUtf8(d + at + 46, nameLength) : QString::fromLatin1(d + at + 46, nameLength);
        at += 46 + nameLength + extraLength + commentLength;
        name.replace(QLatin1Char('\\'), QLatin1Char('/'));
        if (flags & 1)
            return NativeAddons::tr("It is locked with a password.");
        if (((attributes >> 16) & 0170000) == 0120000)
            return NativeAddons::tr("It holds links to other places, which an add-on may not.");
        const bool folder = name.endsWith(QLatin1Char('/'));
        const QString clean = QDir::cleanPath(name);
        if (name.startsWith(QLatin1Char('/')) || (name.size() > 1 && name.at(1) == QLatin1Char(':')) || clean == u".."
            || clean.startsWith(QLatin1String("../")) || name.split(QLatin1Char('/')).contains(QStringLiteral("..")))
            return NativeAddons::tr("It tries to put files outside its own folder.");
        // (what Finder and Explorer add on their own: left out)
        if (clean.startsWith(QLatin1String("__MACOSX")) || clean.endsWith(QLatin1String(".DS_Store")) || clean.endsWith(QLatin1String("Thumbs.db")))
            continue;
        const QString target = QDir::cleanPath(base + QLatin1Char('/') + clean);
        if (!target.startsWith(base + QLatin1Char('/')))
            return NativeAddons::tr("It tries to put files outside its own folder.");
        if (folder) {
            QDir().mkpath(target);
            continue;
        }
        if (size > kUnpackedMax || (unpacked += size) > kUnpackedMax)
            return NativeAddons::tr("It is too big for an add-on (over %1 MB).").arg(kUnpackedMax >> 20);
        if (local + 30 > n || le32(d + local) != 0x04034b50)
            return broken;
        const qint64 dataAt = local + 30 + le16(d + local + 26) + le16(d + local + 28);
        if (dataAt + packed > n)
            return broken;
        QByteArray out;
        if (method == 0) {
            if (packed != size)
                return broken;
            out = QByteArray(d + dataAt, size);
        } else if (method == 8) {
            out.resize(size);
            z_stream z{};
            if (inflateInit2(&z, -MAX_WBITS) != Z_OK)
                return broken;
            z.next_in = reinterpret_cast<Bytef *>(const_cast<char *>(d + dataAt));
            z.avail_in = uInt(packed);
            z.next_out = reinterpret_cast<Bytef *>(out.data());
            z.avail_out = uInt(size);
            const int r = inflate(&z, Z_FINISH);
            const qint64 got = qint64(size) - z.avail_out;
            inflateEnd(&z);
            // (exactly what it said it holds: no more, no less)
            if (r != Z_STREAM_END || got != size)
                return broken;
        } else {
            return NativeAddons::tr("It is packed in a way Aris does not open (only plain zip).");
        }
        if (crc32(0, reinterpret_cast<const Bytef *>(out.constData()), uInt(out.size())) != crc)
            return broken;
        QDir().mkpath(QFileInfo(target).absolutePath());
        QFile w(target);
        if (!w.open(QIODevice::WriteOnly) || w.write(out) != out.size())
            return NativeAddons::tr("Aris cannot write its folder.");
    }
    return {};
}

// where an unpacked add-on's manifest.json is: its top, or the one folder in it
QString addonRootIn(const QString &dir)
{
    if (QFileInfo::exists(dir + QStringLiteral("/manifest.json")))
        return dir;
    const QStringList inside = QDir(dir).entryList(QDir::Dirs | QDir::NoDotAndDotDot);
    if (inside.size() == 1 && QFileInfo::exists(dir + QLatin1Char('/') + inside.first() + QStringLiteral("/manifest.json")))
        return dir + QLatin1Char('/') + inside.first();
    return {};
}

// "1.10.0" after "1.9.2"
int compareVersions(const QString &a, const QString &b)
{
    const QStringList x = a.split(QLatin1Char('.')), y = b.split(QLatin1Char('.'));
    for (int i = 0; i < std::max(x.size(), y.size()); ++i) {
        const int p = i < x.size() ? x.at(i).toInt() : 0, q = i < y.size() ? y.at(i).toInt() : 0;
        if (p != q)
            return p < q ? -1 : 1;
    }
    return 0;
}

QByteArray json(const QJsonValue &v)
{
    if (v.isObject())
        return QJsonDocument(v.toObject()).toJson(QJsonDocument::Compact);
    if (v.isArray())
        return QJsonDocument(v.toArray()).toJson(QJsonDocument::Compact);
    return QByteArrayLiteral("null");
}

QByteArray errorBody(const QString &error)
{
    return json(QJsonObject{{QStringLiteral("error"), error}});
}

// this computer and the home network's (as a host's name or address)
bool isPrivate(const QString &host)
{
    QString h = host.toLower();
    if (h.startsWith(QLatin1Char('[')) && h.endsWith(QLatin1Char(']')))
        h = h.mid(1, h.size() - 2);
    if (h.endsWith(QLatin1Char('.')))
        h.chop(1);
    // an IPv4 address written as IPv6 (::ffff:127.0.0.1): as the IPv4 one
    if (h.startsWith(QLatin1String("::ffff:"))) {
        h = h.mid(7);
        if (!h.contains(QLatin1Char('.')))
            return true; // (::ffff:7f00:1: never needed, not risked)
    }
    // IPv6: this computer, the home network's (fc00::/7), the link's (fe80::/10)
    if (h.contains(QLatin1Char(':'))) {
        static const QRegularExpression v6(QStringLiteral("^(::1?|f[cd][0-9a-f]{0,2}:.*|fe[89ab][0-9a-f]?:.*)$"));
        return v6.match(h).hasMatch();
    }
    // IPv4: this computer, the home network's, the link's, the carrier's (and
    // one written oddly, 127.1, 0x7f000001 or 0177.0.0.1: never needed, not risked)
    static const QRegularExpression numeric(QStringLiteral("^([0-9.]+|0x.*)$"));
    static const QRegularExpression v4(QStringLiteral("^(0|[1-9]\\d{0,2})\\.(0|[1-9]\\d{0,2})\\.(0|[1-9]\\d{0,2})\\.(0|[1-9]\\d{0,2})$"));
    if (numeric.match(h).hasMatch()) {
        if (!v4.match(h).hasMatch())
            return true;
        static const QRegularExpression home(QStringLiteral(
            "^(0|127|10)\\.|^192\\.168\\.|^169\\.254\\.|^172\\.(1[6-9]|2\\d|3[01])\\.|^100\\.(6[4-9]|[7-9]\\d|1[01]\\d|12[0-7])\\."));
        return home.match(h).hasMatch();
    }
    // a name: this computer's, the home network's (one word, .local, .lan…)
    static const QRegularExpression name(QStringLiteral("^(localhost|[^.]+|.+\\.(local|localhost|lan|home|internal|intranet|corp|home\\.arpa))$"));
    return name.match(h).hasMatch();
}

// a name on the web that leads to this computer or the home network all the
// same (127.0.0.1.example.com, or one that answers with a home address)
bool leadsHome(const QString &host)
{
#ifdef Q_OS_WIN
    static const bool ready = [] {
        WSADATA data;
        return WSAStartup(MAKEWORD(2, 2), &data) == 0;
    }();
    if (!ready)
        return false;
#endif
    addrinfo hints{};
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    addrinfo *found = nullptr;
    if (getaddrinfo(host.toUtf8().constData(), nullptr, &hints, &found) != 0)
        return false; // (not found: the request fails by itself)
    bool home = false;
    for (addrinfo *a = found; a && !home; a = a->ai_next) {
        char address[64] = {};
        if (getnameinfo(a->ai_addr, int(a->ai_addrlen), address, sizeof address, nullptr, 0, NI_NUMERICHOST) == 0)
            home = isPrivate(QString::fromLatin1(address));
    }
    freeaddrinfo(found);
    return home;
}

// ---- a page's script (aris.browser.render) ------------------------------------------

// `script: function () { … }`: the engine keeps no function's text, and the
// page needs it, so each one written in place is made its own text before the
// add-on runs (its lines kept, for its errors). The page's browser reads it:
// async functions and arrows too, which the engine does not know
QString scriptsAsText(const QString &code)
{
    const qsizetype n = code.size();
    // past what begins at `i` when it is a comment, a string or a regular
    // expression (`before`: the last thing that counts before it); else `i`
    std::function<qsizetype(qsizetype, QChar)> skip = [&](qsizetype i, QChar before) -> qsizetype {
        const QChar c = code.at(i), d = i + 1 < n ? code.at(i + 1) : QChar();
        if (c == u'/' && d == u'/') {
            const qsizetype e = code.indexOf(QLatin1Char('\n'), i);
            return e < 0 ? n : e;
        }
        if (c == u'/' && d == u'*') {
            const qsizetype e = code.indexOf(QLatin1String("*/"), i + 2);
            return e < 0 ? n : e + 2;
        }
        if (c == u'"' || c == u'\'') {
            for (qsizetype k = i + 1; k < n; ++k) {
                if (code.at(k) == u'\\')
                    ++k;
                else if (code.at(k) == c || code.at(k) == u'\n')
                    return k + 1;
            }
            return n;
        }
        if (c == u'`') {
            for (qsizetype k = i + 1; k < n; ++k) {
                if (code.at(k) == u'\\') {
                    ++k;
                } else if (code.at(k) == u'`') {
                    return k + 1;
                } else if (code.at(k) == u'$' && k + 1 < n && code.at(k + 1) == u'{') {
                    int deep = 0;
                    QChar last;
                    for (++k; k < n; ++k) {
                        const qsizetype to = skip(k, last);
                        if (to > k) {
                            k = to - 1;
                            last = u'x';
                            continue;
                        }
                        if (code.at(k) == u'{')
                            ++deep;
                        else if (code.at(k) == u'}' && --deep == 0)
                            break;
                        if (!code.at(k).isSpace())
                            last = code.at(k);
                    }
                }
            }
            return n;
        }
        // (a division comes after a value; anything else begins an expression)
        if (c == u'/' && (before.isNull() || QStringLiteral("(,=:[!&|?{};+-*%~^<>").contains(before))) {
            bool set = false;
            for (qsizetype k = i + 1; k < n && code.at(k) != u'\n'; ++k) {
                if (code.at(k) == u'\\')
                    ++k;
                else if (code.at(k) == u'[')
                    set = true;
                else if (code.at(k) == u']')
                    set = false;
                else if (code.at(k) == u'/' && !set)
                    return k + 1;
            }
        }
        return i;
    };
    static const QRegularExpression named(QStringLiteral("\\G(?:script|\"script\"|'script')\\s*:\\s*(?=async\\b|function\\b|\\()"));
    QString out;
    qsizetype from = 0;
    QChar last;
    for (qsizetype i = 0; i < n;) {
        const QRegularExpressionMatch m = last == u'{' || last == u',' ? named.match(code, i) : QRegularExpressionMatch();
        if (m.hasMatch()) {
            // its function: to the brace that closes its body
            const qsizetype start = m.capturedEnd();
            int round = 0, curly = 0;
            QChar inside;
            qsizetype end = -1;
            for (qsizetype k = start; k < n;) {
                const qsizetype to = skip(k, inside);
                if (to > k) {
                    k = to;
                    continue;
                }
                const QChar c = code.at(k);
                if (c == u'(')
                    ++round;
                else if (c == u')')
                    --round;
                else if (c == u'{' && round == 0)
                    ++curly;
                else if (c == u'}' && round == 0 && --curly == 0) {
                    end = k + 1;
                    break;
                }
                if (round < 0 || (c == u',' && round == 0 && curly == 0))
                    break; // (no body in braces: left as it is)
                if (!c.isSpace())
                    inside = c;
                ++k;
            }
            const QString body = end > 0 ? code.mid(start, end - start) : QString();
            if (end > 0 && (body.startsWith(QLatin1String("function")) || body.startsWith(QLatin1String("async")) || body.contains(QLatin1String("=>")))) {
                const QString text = QString::fromUtf8(QJsonDocument(QJsonArray{body}).toJson(QJsonDocument::Compact)).mid(1).chopped(1);
                out += code.mid(from, start - from) + text + QString(body.count(QLatin1Char('\n')), QLatin1Char('\n'));
                from = i = end;
                last = u'"';
                continue;
            }
        }
        const qsizetype to = skip(i, last);
        if (to > i) {
            // (a comment counts for nothing)
            if (!(code.at(i) == u'/' && i + 1 < n && (code.at(i + 1) == u'/' || code.at(i + 1) == u'*')))
                last = u'"';
            i = to;
            continue;
        }
        if (!code.at(i).isSpace())
            last = code.at(i);
        ++i;
    }
    return from == 0 ? code : out + code.mid(from);
}

// ---- a TV guide (XMLTV) ----------------------------------------------------------

// a gzipped file, opened (as much as `limit`); not gzip: as it is
QByteArray gunzip(const QByteArray &data, qint64 limit, QString *error)
{
    if (data.size() < 2 || uchar(data.at(0)) != 0x1f || uchar(data.at(1)) != 0x8b)
        return data;
    z_stream z{};
    if (inflateInit2(&z, 16 + MAX_WBITS) != Z_OK) {
        *error = QStringLiteral("could not open the gzip");
        return {};
    }
    QByteArray out;
    char chunk[1 << 16];
    z.next_in = reinterpret_cast<Bytef *>(const_cast<char *>(data.constData()));
    z.avail_in = uInt(data.size());
    int r = Z_OK;
    while (r != Z_STREAM_END) {
        z.next_out = reinterpret_cast<Bytef *>(chunk);
        z.avail_out = sizeof chunk;
        r = inflate(&z, Z_NO_FLUSH);
        if (r != Z_OK && r != Z_STREAM_END) {
            inflateEnd(&z);
            *error = QStringLiteral("the gzip is damaged");
            return {};
        }
        out.append(chunk, int(sizeof chunk - z.avail_out));
        if (out.size() > limit) {
            inflateEnd(&z);
            *error = QStringLiteral("the guide is too big (over %1 MB)").arg(limit >> 20);
            return {};
        }
        if (z.avail_in == 0 && r != Z_STREAM_END)
            break; // (cut short: what came)
    }
    inflateEnd(&z);
    return out;
}

// "20261205193000 +0100" (seconds and the offset may be missing: UTC)
qint64 xmltvTime(QStringView s)
{
    s = s.trimmed();
    if (s.size() < 12)
        return 0;
    const QString digits = s.left(14).toString();
    QDateTime t = QDateTime::fromString(digits.left(12), QStringLiteral("yyyyMMddHHmm"));
    if (!t.isValid())
        return 0;
    if (digits.size() >= 14)
        t = t.addSecs(digits.mid(12, 2).toInt());
    t.setTimeZone(QTimeZone::UTC);
    qint64 ms = t.toMSecsSinceEpoch();
    const int space = s.indexOf(QLatin1Char(' '));
    if (space > 0) {
        const QStringView z = s.mid(space + 1).trimmed();
        if (z.size() >= 5 && (z.at(0) == u'+' || z.at(0) == u'-')) {
            const int minutes = z.mid(1, 2).toInt() * 60 + z.mid(3, 2).toInt();
            ms -= (z.at(0) == u'+' ? 1 : -1) * qint64(minutes) * 60000;
        }
    }
    return ms;
}

// the channels and what is on them from `from` to `to`. `wanted`: the
// channels asked for, by their id or their name (lowercase); none, all of
// them. The guide names its channels before what is on them, as XMLTV does.
QJsonObject readXmltv(const QByteArray &xml, const QSet<QString> &wanted, qint64 from, qint64 to, QString *error)
{
    QXmlStreamReader r(xml);
    QJsonObject channels;
    QJsonObject matched; // what was asked → the guide's id
    QSet<QString> accepted;
    QHash<QString, QJsonArray> programmes;
    int count = 0;
    const auto text = [&r] { return r.readElementText(QXmlStreamReader::IncludeChildElements).trimmed(); };
    while (!r.atEnd()) {
        if (r.readNext() != QXmlStreamReader::StartElement)
            continue;
        if (r.name() == u"channel") {
            const QString id = r.attributes().value(QStringLiteral("id")).toString();
            QJsonObject c;
            QStringList names;
            while (r.readNextStartElement()) {
                if (r.name() == u"display-name") {
                    const QString n = text().left(120);
                    names << n;
                    if (!c.contains(QStringLiteral("name")))
                        c.insert(QStringLiteral("name"), n);
                } else if (r.name() == u"icon" && !c.contains(QStringLiteral("icon"))) {
                    c.insert(QStringLiteral("icon"), r.attributes().value(QStringLiteral("src")).toString().left(500));
                    r.skipCurrentElement();
                } else {
                    r.skipCurrentElement();
                }
            }
            if (id.isEmpty())
                continue;
            bool take = wanted.isEmpty();
            for (const QString &asked : QStringList{id} + names) {
                if (wanted.contains(asked.toLower())) {
                    take = true;
                    if (!matched.contains(asked.toLower()))
                        matched.insert(asked.toLower(), id);
                }
            }
            if (take && channels.size() < 5000) {
                channels.insert(id, c);
                accepted.insert(id);
            }
        } else if (r.name() == u"programme") {
            const QXmlStreamAttributes a = r.attributes();
            const QString channel = a.value(QStringLiteral("channel")).toString();
            const qint64 start = xmltvTime(a.value(QStringLiteral("start")));
            const qint64 end = xmltvTime(a.value(QStringLiteral("stop")));
            const bool asked = wanted.isEmpty() || accepted.contains(channel) || wanted.contains(channel.toLower());
            if (!asked || start <= 0 || start >= to || (end > 0 && end <= from)
                || programmes.value(channel).size() >= 200 || count >= 60000) {
                r.skipCurrentElement();
                continue;
            }
            QJsonObject p{{QStringLiteral("start"), double(start)}, {QStringLiteral("end"), double(end > start ? end : start + 1800000)}};
            while (r.readNextStartElement()) {
                const QStringView n = r.name();
                if (n == u"title" && !p.contains(QStringLiteral("title")))
                    p.insert(QStringLiteral("title"), text().left(160));
                else if (n == u"sub-title" && !p.contains(QStringLiteral("subtitle")))
                    p.insert(QStringLiteral("subtitle"), text().left(160));
                else if (n == u"desc" && !p.contains(QStringLiteral("description")))
                    p.insert(QStringLiteral("description"), text().left(1000));
                else if (n == u"category" && !p.contains(QStringLiteral("category")))
                    p.insert(QStringLiteral("category"), text().left(60));
                else if (n == u"icon" && !p.contains(QStringLiteral("image"))) {
                    p.insert(QStringLiteral("image"), r.attributes().value(QStringLiteral("src")).toString().left(500));
                    r.skipCurrentElement();
                } else {
                    r.skipCurrentElement();
                }
            }
            programmes[channel].append(p);
            ++count;
        }
    }
    if (r.hasError() && r.error() != QXmlStreamReader::PrematureEndOfDocumentError && channels.isEmpty() && programmes.isEmpty()) {
        *error = QStringLiteral("not a guide (XMLTV): %1").arg(r.errorString());
        return {};
    }
    QJsonObject byChannel;
    for (auto it = programmes.begin(); it != programmes.end(); ++it) {
        QList<QJsonValue> sorted(it.value().begin(), it.value().end());
        std::sort(sorted.begin(), sorted.end(), [](const QJsonValue &a, const QJsonValue &b) {
            return a.toObject().value(QStringLiteral("start")).toDouble() < b.toObject().value(QStringLiteral("start")).toDouble();
        });
        QJsonArray out;
        for (const QJsonValue &v : sorted)
            out.append(v);
        byChannel.insert(it.key(), out);
    }
    return {{QStringLiteral("channels"), channels}, {QStringLiteral("matched"), matched},
            {QStringLiteral("programmes"), byChannel}};
}

// the script's surroundings: what it may call (`aris`), and how ARIS calls
// it. Only this closure holds the bridge to ARIS: the script itself has
// `aris` and `console`, frozen.
const char *const kPrelude = R"JS(
(function (native) {
    "use strict";
    var handlers = {};
    function json(v) { return JSON.stringify(v === undefined ? null : v) }
    function message(e) { return String(e && e.message !== undefined ? e.message : e) }
    function words(args) {
        return Array.prototype.map.call(args, function (a) { return typeof a === "string" ? a : json(a) }).join(" ")
    }
    function request(method, url, options) {
        options = options || {};
        var body = options.body === undefined ? "" : (typeof options.body === "string" ? options.body : json(options.body));
        return new Promise(function (ok, fail) {
            native.http(String(method).toUpperCase(), String(url), json(options.headers || {}), body,
                function (status, text) {
                    ok({ status: status, ok: status >= 200 && status < 300, text: text,
                         json: function () { return JSON.parse(text) } })
                },
                function (error) { fail(new Error(error)) })
        })
    }
    // async/await's way with a generator: yield a promise, get its value
    function task(generator) {
        return new Promise(function (ok, fail) {
            var it = generator();
            function step(how, value) {
                var r;
                try { r = it[how](value) } catch (e) { fail(e); return }
                if (r.done) ok(r.value);
                else Promise.resolve(r.value).then(function (v) { step("next", v) }, function (e) { step("throw", e) })
            }
            step("next")
        })
    }
    var info = JSON.parse(native.info());
    var http = Object.freeze({
        get: function (url, options) { return request("GET", url, options) },
        post: function (url, body, options) {
            var o = Object.assign({}, options || {}); o.body = body; return request("POST", url, o)
        },
        request: request
    });
    var storage = Object.freeze({
        get: function (key) { var v = native.storageGet(String(key)); return v === "" ? undefined : JSON.parse(v) },
        set: function (key, value) { if (!native.storageSet(String(key), json(value))) throw new Error("storage full") },
        remove: function (key) { native.storageRemove(String(key)) }
    });
    // the file the user gave it in that setting, as text (null: none yet)
    function file(key) {
        return new Promise(function (ok, fail) {
            native.file(String(key), function (status, text) { ok(status === 200 ? text : null) },
                        function (error) { fail(new Error(error)) })
        })
    }
    // a TV guide (XMLTV, gzipped or not) read by ARIS: what is on, by channel
    function xmltv(url, options) {
        return new Promise(function (ok, fail) {
            native.xmltv(String(url), json(options || {}), function (status, text) { ok(JSON.parse(text)) },
                         function (error) { fail(new Error(error)) })
        })
    }
    // a page loaded out of sight, its scripts run: only data back
    var browser = Object.freeze({
        render: function (url, options) {
            var o = Object.assign({}, options || {});
            // (one written in place came as its text: scriptsAsText)
            if (typeof o.script === "function")
                return Promise.reject(new Error("write the script in its place, as script: function () { … }, or as text"));
            return new Promise(function (ok, fail) {
                native.render(String(url), json(o), function (status, text) { ok(JSON.parse(text)) },
                              function (error) { fail(new Error(error)) })
            })
        }
    });
    var aris = Object.freeze({
        id: info.id, version: info.version, arisVersion: info.arisVersion, language: info.language, system: info.system,
        catalog: function (f) { handlers.catalog = f },
        meta: function (f) { handlers.meta = f },
        stream: function (f) { handlers.stream = f },
        subtitles: function (f) { handlers.subtitles = f },
        // a chapter's pages, to read ({ type, id }: the chapter's)
        pages: function (f) { handlers.pages = f },
        // a page of a website, pasted: what of its own it is
        link: function (f) { handlers.link = f },
        manifest: function (f) { handlers.manifest = f },
        // its own tab: the page asked for ({ path, args }), and what its
        // buttons do ({ name, args })
        page: function (f) { handlers.page = f },
        action: function (f) { handlers.action = f },
        xmltv: xmltv,
        file: file,
        http: http,
        browser: browser,
        storage: storage,
        settings: function () { return JSON.parse(native.settings()) },
        delay: function (ms) { return new Promise(function (ok) { native.delay(Number(ms) || 0, ok) }) },
        task: task,
        log: function () { native.log(words(arguments), false) }
    });
    var console = Object.freeze({
        log: aris.log, info: aris.log, debug: aris.log,
        warn: function () { native.log(words(arguments), true) },
        error: function () { native.log(words(arguments), true) }
    });
    // (what went wrong, said in its log too: where, when it is known)
    function failed(serial, name, e) {
        var where = e && e.lineNumber ? " (line " + e.lineNumber + ")" : "";
        native.log(name + ": " + message(e) + where, true);
        native.done(serial, 500, json({ error: message(e) }))
    }
    function call(serial, name, args) {
        var h = handlers[name];
        if (typeof h !== "function") {
            // (its own manifest is always asked for: it need not change it)
            if (name !== "manifest") native.log(name + ": the script has no aris." + name + "(...)", true);
            native.done(serial, 404, "null"); return
        }
        var result;
        try { result = h(JSON.parse(args)) } catch (e) { failed(serial, name, e); return }
        Promise.resolve(result).then(function (r) { native.done(serial, 200, json(r)) },
                                     function (e) { failed(serial, name, e) })
    }
    return { aris: aris, console: console, call: call };
})
)JS";

} // namespace

// ---- its tab's pages, as only they may be ---------------------------------------
// What a script answers for its tab is drawn by ARIS: only what ARIS knows
// how to draw is kept (its sections, their items, their buttons), cut to
// size; pictures from the web or its own folder; links to the web over https.

namespace {

struct Cleaner
{
    QString id;
    // (a picture at home: only where it may reach)
    std::function<bool(const QString &host)> homeOk;

    static QString words(const QJsonValue &v, int most)
    {
        QString s = v.isDouble() ? QString::number(v.toDouble()) : v.toString();
        s.replace(QLatin1Char('\r'), QLatin1Char(' '));
        return s.trimmed().left(most);
    }
    QString picture(const QJsonValue &v) const
    {
        static const QRegularExpression web(QStringLiteral("^https?://"), QRegularExpression::CaseInsensitiveOption);
        const QString s = v.toString().trimmed();
        if (s.isEmpty() || s.size() > 2000)
            return {};
        QString url;
        if (web.match(s).hasMatch()) {
            const QString host = QUrl(s).host();
            if (isPrivate(host) && !(homeOk && homeOk(host)))
                return {};
            url = s;
        } else if (!s.contains(QLatin1Char(':')) && !s.startsWith(QLatin1Char('/')) && !s.contains(QLatin1String("..")))
            url = NativeAddons::urlOf(id).chopped(14) + QStringLiteral("/assets/") + s;
        else
            return {};
        return QStringLiteral("image://addonimg/") + QString::fromLatin1(QUrl::toPercentEncoding(url));
    }
    // a time: milliseconds since 1970, or an ISO date
    static double time(const QJsonValue &v)
    {
        if (v.isDouble())
            return v.toDouble() > 0 ? v.toDouble() : 0;
        const QDateTime t = QDateTime::fromString(v.toString(), Qt::ISODateWithMs);
        return t.isValid() ? double(t.toMSecsSinceEpoch()) : 0;
    }
    // {type, id} of a thing of its (its films, series, channels)
    static bool thing(const QJsonObject &o, QJsonObject *out)
    {
        const QString type = words(o.value(QStringLiteral("type")), 40);
        const QString id = words(o.value(QStringLiteral("id")), 300);
        if (type.isEmpty() || id.isEmpty() || type.contains(QLatin1Char('|')) || id.contains(QLatin1Char('|')))
            return false;
        out->insert(QStringLiteral("type"), type);
        out->insert(QStringLiteral("id"), id);
        const QString title = words(o.value(QStringLiteral("title")).isUndefined() ? o.value(QStringLiteral("name"))
                                                                                   : o.value(QStringLiteral("title")), 160);
        if (!title.isEmpty())
            out->insert(QStringLiteral("title"), title);
        return true;
    }
    // what a press does: open or play a thing (its own, "open" / "play"), go
    // to another page of the tab, open a web page, ask its script, its settings
    QJsonObject action(const QJsonValue &v, const QJsonObject &self = {}) const
    {
        QJsonObject out;
        if (v.isString()) {
            const QString k = v.toString();
            if ((k == u"open" || k == u"play") && thing(self, &out)) {
                out.insert(QStringLiteral("kind"), k);
                return out;
            }
            return {};
        }
        const QJsonObject o = v.toObject();
        for (const QString k : {QStringLiteral("open"), QStringLiteral("play")}) {
            if (!o.contains(k))
                continue;
            const QJsonValue t = o.value(k);
            if (t.isObject() ? thing(t.toObject(), &out) : (t.toBool() && thing(self, &out))) {
                out.insert(QStringLiteral("kind"), k);
                return out;
            }
            return {};
        }
        if (o.contains(QStringLiteral("page"))) {
            QString path = words(o.value(QStringLiteral("page")), 300);
            path.replace(QLatin1Char('|'), QLatin1Char('/'));
            QString title = words(o.value(QStringLiteral("title")), 100);
            title.replace(QLatin1Char('|'), QLatin1Char('/'));
            return {{QStringLiteral("kind"), QStringLiteral("page")}, {QStringLiteral("path"), path},
                    {QStringLiteral("title"), title}, {QStringLiteral("replace"), o.value(QStringLiteral("replace")).toBool()}};
        }
        if (o.contains(QStringLiteral("link"))) {
            const QString url = o.value(QStringLiteral("link")).toString().trimmed();
            if (url.startsWith(QLatin1String("https://"), Qt::CaseInsensitive) && url.size() <= 2000 && QUrl(url).isValid())
                return {{QStringLiteral("kind"), QStringLiteral("link")}, {QStringLiteral("url"), url}};
            return {};
        }
        if (o.contains(QStringLiteral("call"))) {
            const QString name = words(o.value(QStringLiteral("call")), 60);
            const QJsonObject args = o.value(QStringLiteral("args")).toObject();
            if (name.isEmpty() || QJsonDocument(args).toJson(QJsonDocument::Compact).size() > 8192)
                return {};
            return {{QStringLiteral("kind"), QStringLiteral("call")}, {QStringLiteral("name"), name}, {QStringLiteral("args"), args}};
        }
        if (o.value(QStringLiteral("settings")).toBool()) {
            // (with words filled in for the user to keep, or not: never kept by it)
            static const QRegularExpression keyPattern(QStringLiteral("^[A-Za-z0-9_-]{1,40}$"));
            QJsonObject fill;
            const QJsonObject asked = o.value(QStringLiteral("fill")).toObject();
            for (auto it = asked.constBegin(); it != asked.constEnd() && fill.size() < 5; ++it)
                if (keyPattern.match(it.key()).hasMatch() && it.value().isString() && it.value().toString().size() <= 2000)
                    fill.insert(it.key(), it.value().toString().trimmed());
            return {{QStringLiteral("kind"), QStringLiteral("settings")}, {QStringLiteral("fill"), fill}};
        }
        return {};
    }
    QJsonObject item(const QJsonObject &o)
    {
        QJsonObject out;
        const bool isThing = thing(o, &out);
        if (!isThing) {
            const QString title = words(o.value(QStringLiteral("title")).isUndefined() ? o.value(QStringLiteral("name"))
                                                                                       : o.value(QStringLiteral("title")), 160);
            if (title.isEmpty())
                return {};
            out.insert(QStringLiteral("title"), title);
        }
        out.insert(QStringLiteral("subtitle"), words(o.value(QStringLiteral("subtitle")), 200));
        out.insert(QStringLiteral("description"), words(o.value(QStringLiteral("description")), 1000));
        const QJsonValue image = o.contains(QStringLiteral("image")) ? o.value(QStringLiteral("image"))
                                                                     : o.contains(QStringLiteral("poster")) ? o.value(QStringLiteral("poster"))
                                                                                                            : o.value(QStringLiteral("logo"));
        out.insert(QStringLiteral("image"), picture(image));
        out.insert(QStringLiteral("background"), picture(o.value(QStringLiteral("background"))));
        out.insert(QStringLiteral("badge"), words(o.value(QStringLiteral("badge")), 18));
        const double progress = o.value(QStringLiteral("progress")).toDouble(-1);
        out.insert(QStringLiteral("progress"), progress >= 0 ? qMin(progress, 1.0) : -1);
        out.insert(QStringLiteral("start"), time(o.value(QStringLiteral("start"))));
        out.insert(QStringLiteral("end"), time(o.value(QStringLiteral("end"))));
        // for cinema's sections: a film's line and billing block (its poster
        // set in type), the words over its name, short strips of words
        // (times, versions), a ticket's date or the word on its stub, and up
        // to two buttons of its own
        out.insert(QStringLiteral("tagline"), words(o.value(QStringLiteral("tagline")), 200));
        out.insert(QStringLiteral("credits"), words(o.value(QStringLiteral("credits")), 400));
        out.insert(QStringLiteral("kicker"), words(o.value(QStringLiteral("kicker")), 60));
        out.insert(QStringLiteral("stub"), words(o.value(QStringLiteral("stub")), 12));
        out.insert(QStringLiteral("date"), time(o.value(QStringLiteral("date"))));
        QJsonArray tags;
        for (const QJsonValue &t : o.value(QStringLiteral("tags")).toArray()) {
            const QString tag = words(t, 32);
            if (!tag.isEmpty() && tags.size() < 4)
                tags.append(tag);
        }
        out.insert(QStringLiteral("tags"), tags);
        QJsonArray buttons;
        for (const QJsonValue &x : o.value(QStringLiteral("buttons")).toArray()) {
            const QJsonObject b = x.toObject();
            const QString title = words(b.value(QStringLiteral("title")), 40);
            const QJsonObject press = action(b.value(QStringLiteral("action")), o);
            if (!title.isEmpty() && !press.isEmpty() && buttons.size() < 2)
                buttons.append(QJsonObject{{QStringLiteral("title"), title}, {QStringLiteral("action"), press}});
        }
        out.insert(QStringLiteral("buttons"), buttons);
        // (a thing without its own: opened)
        QJsonObject press = action(o.value(QStringLiteral("action")), o);
        if (press.isEmpty() && isThing)
            press = action(QStringLiteral("open"), o);
        out.insert(QStringLiteral("action"), press);
        return out;
    }
    QJsonArray items(const QJsonValue &v, int most)
    {
        QJsonArray out;
        for (const QJsonValue &x : v.toArray()) {
            if (out.size() >= most || items_ >= 4000)
                break;
            const QJsonObject i = item(x.toObject());
            if (!i.isEmpty()) {
                out.append(i);
                ++items_;
            }
        }
        return out;
    }
    int items_ = 0; // (all of the page's, against a page that never ends)
    static QString shape(const QJsonValue &v)
    {
        const QString s = v.toString();
        return s == u"square" || s == u"landscape" ? s : QStringLiteral("poster");
    }
    QJsonObject section(const QJsonObject &o)
    {
        const QString type = o.value(QStringLiteral("type")).toString();
        QJsonObject out{{QStringLiteral("type"), type},
                        {QStringLiteral("title"), words(o.value(QStringLiteral("title")), 120)},
                        {QStringLiteral("subtitle"), words(o.value(QStringLiteral("subtitle")), 240)}};
        if (type == u"hero") {
            out.insert(QStringLiteral("items"), items(o.value(QStringLiteral("items")), 12));
        } else if (type == u"row" || type == u"grid") {
            out.insert(QStringLiteral("shape"), shape(o.value(QStringLiteral("shape"))));
            out.insert(QStringLiteral("items"), items(o.value(QStringLiteral("items")), type == u"row" ? 100 : 600));
            // (or one of its catalogs, asked by ARIS)
            const QJsonObject c = o.value(QStringLiteral("catalog")).toObject();
            const QString catalog = words(c.value(QStringLiteral("id")), 120);
            if (!catalog.isEmpty())
                out.insert(QStringLiteral("catalog"), QJsonObject{{QStringLiteral("id"), catalog},
                                                                  {QStringLiteral("type"), words(c.value(QStringLiteral("type")), 40)},
                                                                  {QStringLiteral("genre"), words(c.value(QStringLiteral("genre")), 120)}});
            out.insert(QStringLiteral("more"), action(o.value(QStringLiteral("more"))));
        } else if (type == u"marquee" || type == u"poster" || type == u"tickets" || type == u"filmstrip") {
            // cinema's: a marquee (what it features, one at a time), whole
            // posters, tickets, frames of a strip of film
            const int most = type == u"marquee" ? 8 : type == u"tickets" ? 30 : type == u"filmstrip" ? 40 : 60;
            out.insert(QStringLiteral("items"), items(o.value(QStringLiteral("items")), most));
            if (type == u"poster")
                out.insert(QStringLiteral("more"), action(o.value(QStringLiteral("more"))));
            if (out.value(QStringLiteral("items")).toArray().isEmpty())
                return {};
        } else if (type == u"slate") {
            // a film's facts on a clapperboard
            QJsonArray fields;
            for (const QJsonValue &x : o.value(QStringLiteral("fields")).toArray()) {
                const QJsonObject f = x.toObject();
                const QString label = words(f.value(QStringLiteral("label")), 24), value = words(f.value(QStringLiteral("value")), 60);
                if (!label.isEmpty() && !value.isEmpty() && fields.size() < 9)
                    fields.append(QJsonObject{{QStringLiteral("label"), label}, {QStringLiteral("value"), value}});
            }
            out.insert(QStringLiteral("production"), words(o.value(QStringLiteral("production")), 80));
            out.insert(QStringLiteral("fields"), fields);
            if (fields.isEmpty())
                return {};
        } else if (type == u"credits") {
            // the cast and crew as end titles
            QJsonArray lines;
            for (const QJsonValue &x : o.value(QStringLiteral("lines")).toArray()) {
                const QJsonObject l = x.toObject();
                const QString name = words(l.value(QStringLiteral("name")), 80);
                if (!name.isEmpty() && lines.size() < 80)
                    lines.append(QJsonObject{{QStringLiteral("role"), words(l.value(QStringLiteral("role")), 40)}, {QStringLiteral("name"), name}});
            }
            out.insert(QStringLiteral("lines"), lines);
            if (lines.isEmpty())
                return {};
        } else if (type == u"chips") {
            QJsonArray chips;
            for (const QJsonValue &x : o.value(QStringLiteral("items")).toArray()) {
                const QJsonObject c = x.toObject();
                const QString title = words(c.value(QStringLiteral("title")), 48);
                const QJsonObject press = action(c.value(QStringLiteral("action")));
                if (title.isEmpty() || press.isEmpty() || chips.size() >= 80)
                    continue;
                chips.append(QJsonObject{{QStringLiteral("title"), title}, {QStringLiteral("action"), press},
                                         {QStringLiteral("selected"), c.value(QStringLiteral("selected")).toBool()}});
            }
            out.insert(QStringLiteral("items"), chips);
        } else if (type == u"guide") {
            QJsonArray channels;
            for (const QJsonValue &x : o.value(QStringLiteral("channels")).toArray()) {
                if (channels.size() >= 400)
                    break;
                const QJsonObject c = x.toObject();
                QJsonObject ch = item(c);
                if (ch.isEmpty())
                    continue;
                QJsonArray shows;
                for (const QJsonValue &y : c.value(QStringLiteral("programmes")).toArray()) {
                    const QJsonObject p = y.toObject();
                    const double start = time(p.value(QStringLiteral("start"))), end = time(p.value(QStringLiteral("end")));
                    const QString title = words(p.value(QStringLiteral("title")), 160);
                    if (start <= 0 || end <= start || title.isEmpty() || shows.size() >= 150 || items_ >= 12000)
                        continue;
                    QJsonObject show{{QStringLiteral("start"), start}, {QStringLiteral("end"), end}, {QStringLiteral("title"), title},
                                     {QStringLiteral("subtitle"), words(p.value(QStringLiteral("subtitle")), 160)},
                                     {QStringLiteral("description"), words(p.value(QStringLiteral("description")), 1000)},
                                     {QStringLiteral("category"), words(p.value(QStringLiteral("category")), 60)},
                                     {QStringLiteral("image"), picture(p.value(QStringLiteral("image")))}};
                    const QJsonObject press = action(p.value(QStringLiteral("action")));
                    if (!press.isEmpty())
                        show.insert(QStringLiteral("action"), press);
                    shows.append(show);
                    ++items_;
                }
                ch.insert(QStringLiteral("programmes"), shows);
                channels.append(ch);
            }
            out.insert(QStringLiteral("channels"), channels);
        } else if (type == u"text") {
            out.insert(QStringLiteral("text"), words(o.value(QStringLiteral("text")), 3000));
            QJsonArray buttons;
            for (const QJsonValue &x : o.value(QStringLiteral("actions")).toArray()) {
                const QJsonObject b = x.toObject();
                const QString title = words(b.value(QStringLiteral("title")), 48);
                const QJsonObject press = action(b.value(QStringLiteral("action")));
                if (!title.isEmpty() && !press.isEmpty() && buttons.size() < 4)
                    buttons.append(QJsonObject{{QStringLiteral("title"), title}, {QStringLiteral("action"), press}});
            }
            out.insert(QStringLiteral("actions"), buttons);
        } else {
            return {};
        }
        return out;
    }
    QJsonObject page(const QJsonObject &o)
    {
        QJsonArray sections;
        for (const QJsonValue &v : o.value(QStringLiteral("sections")).toArray()) {
            if (sections.size() >= 40)
                break;
            const QJsonObject s = section(v.toObject());
            if (!s.isEmpty())
                sections.append(s);
        }
        return {{QStringLiteral("title"), words(o.value(QStringLiteral("title")), 100)},
                {QStringLiteral("subtitle"), words(o.value(QStringLiteral("subtitle")), 240)},
                {QStringLiteral("sections"), sections}};
    }
    // what a button of its did: another page, a thing to open or play, words
    // to show, the page asked again
    QJsonObject result(const QJsonValue &v) const
    {
        const QJsonObject o = v.toObject();
        return {{QStringLiteral("action"), action(o.value(QStringLiteral("action")))},
                {QStringLiteral("message"), words(o.value(QStringLiteral("message")), 300)},
                {QStringLiteral("refresh"), o.value(QStringLiteral("refresh")).toBool()}};
    }
};

} // namespace

// ---- what a script may call --------------------------------------------------

class NativeApi : public QObject
{
    Q_OBJECT
public:
    explicit NativeApi(NativeHost *host) : QObject(host), m_host(host) {}

    Q_INVOKABLE void done(int serial, int status, const QString &body)
    {
        m_host->finish(serial, status, body.toUtf8());
    }

    Q_INVOKABLE QString info() const
    {
        return QString::fromUtf8(json(QJsonObject{{QStringLiteral("id"), m_host->m.id},
                                                  {QStringLiteral("version"), m_host->m.version},
                                                  {QStringLiteral("arisVersion"), m_host->m.appVersion},
                                                  {QStringLiteral("language"), m_host->m.language},
#if defined(Q_OS_WIN)
                                                  {QStringLiteral("system"), QStringLiteral("windows")}
#elif defined(Q_OS_MACOS)
                                                  {QStringLiteral("system"), QStringLiteral("macos")}
#else
                                                  {QStringLiteral("system"), QStringLiteral("linux")}
#endif
                                                 }));
    }

    Q_INVOKABLE QString settings() const
    {
        return QString::fromUtf8(json(QJsonObject::fromVariantMap(m_host->m.settings)));
    }

    Q_INVOKABLE void log(const QString &line, bool error)
    {
        emit m_host->logged(line.left(2000), error);
    }

    Q_INVOKABLE void delay(int ms, const QJSValue &then)
    {
        const int id = ++m_next;
        m_callbacks.insert(id, {then, QJSValue()});
        QTimer::singleShot(qBound(0, ms, 600000), this, [this, id] {
            const Callbacks c = m_callbacks.take(id);
            if (c.ok.isCallable())
                m_host->callBack(c.ok, {});
        });
    }

    // the web, only where it may go (a redirect: there too, or not at all)
    Q_INVOKABLE void http(const QString &method, const QString &url, const QString &headersJson, const QString &body,
                          const QJSValue &ok, const QJSValue &fail)
    {
        const int id = ++m_next;
        m_callbacks.insert(id, {ok, fail});
        static const QStringList methods{QStringLiteral("GET"), QStringLiteral("POST"), QStringLiteral("PUT"),
                                         QStringLiteral("PATCH"), QStringLiteral("DELETE"), QStringLiteral("HEAD")};
        if (!methods.contains(method)) {
            settle(id, false, 0, QStringLiteral("not a method: %1").arg(method));
            return;
        }
        QStringList headers;
        const QJsonObject h = QJsonDocument::fromJson(headersJson.toUtf8()).object();
        for (auto it = h.constBegin(); it != h.constEnd(); ++it) {
            QString name = it.key(), value = it.value().toString();
            name.remove(QLatin1Char('\r')).remove(QLatin1Char('\n')).remove(QLatin1Char(':'));
            value.remove(QLatin1Char('\r')).remove(QLatin1Char('\n'));
            if (name.isEmpty() || name.compare(QLatin1String("Host"), Qt::CaseInsensitive) == 0
                || name.compare(QLatin1String("Content-Length"), Qt::CaseInsensitive) == 0)
                continue;
            headers << name + QStringLiteral(": ") + value;
        }
        headers << Http::ManualRedirects;
        // (after the script has given its thread back: where a name leads is
        // asked of the network, which is not the script's time)
        QTimer::singleShot(0, this, [this, id, method, url, headers, body] {
            fetch(method.toUtf8(), QUrl(url), headers, body.toUtf8(), 8 * 1024 * 1024, 20000,
                  [this, id](bool ok, int status, const QByteArray &answer, const QString &error) {
                      settle(id, ok, status, ok ? QString::fromUtf8(answer) : error);
                  });
        });
    }

    // the file the user gave it in one of its settings (a copy, in its own
    // folder): as text, UTF-8 or else Latin-1; 204, none
    Q_INVOKABLE void file(const QString &key, const QJSValue &ok, const QJSValue &fail)
    {
        const int id = ++m_next;
        m_callbacks.insert(id, {ok, fail});
        QTimer::singleShot(0, this, [this, id, key] {
            if (!m_host->m.fileKeys.contains(key)) {
                settle(id, false, 0, QStringLiteral("no file setting \"%1\" in its manifest").arg(key.left(60)));
                return;
            }
            QFile f(m_host->m.dataDir + QStringLiteral("/files/") + key);
            if (m_host->m.settings.value(key).toMap().isEmpty() || !f.open(QIODevice::ReadOnly)) {
                settle(id, true, 204, QString());
                return;
            }
            if (f.size() > kFileLimit) {
                settle(id, false, 0, QStringLiteral("the file is larger than 8 MB"));
                return;
            }
            QByteArray bytes = f.readAll();
            if (bytes.startsWith("\xEF\xBB\xBF"))
                bytes.remove(0, 3);
            QStringDecoder utf8(QStringDecoder::Utf8);
            QString text = utf8.decode(bytes);
            if (utf8.hasError())
                text = QString::fromLatin1(bytes);
            settle(id, true, 200, text);
        });
    }

    // a TV guide, read here (it can be tens of megabytes: the script gets only
    // the channels and the hours it asks for)
    Q_INVOKABLE void xmltv(const QString &url, const QString &optionsJson, const QJSValue &ok, const QJSValue &fail)
    {
        const int id = ++m_next;
        m_callbacks.insert(id, {ok, fail});
        const QJsonObject o = QJsonDocument::fromJson(optionsJson.toUtf8()).object();
        QSet<QString> wanted;
        for (const QJsonValue &v : o.value(QStringLiteral("channels")).toArray())
            if (wanted.size() < 5000 && !v.toString().isEmpty())
                wanted.insert(v.toString().toLower());
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        const qint64 from = now - qint64(qBound(0.0, o.value(QStringLiteral("past")).toDouble(2), 48.0) * 3600000);
        const qint64 to = now + qint64(qBound(1.0, o.value(QStringLiteral("hours")).toDouble(12), 96.0) * 3600000);
        QTimer::singleShot(0, this, [this, id, url, wanted, from, to] {
            fetch("GET", QUrl(url), {Http::ManualRedirects, QStringLiteral("Accept-Encoding: identity")}, {}, 64 * 1024 * 1024, 90000,
                  [this, id, wanted, from, to](bool ok, int status, const QByteArray &answer, const QString &error) {
                      if (!ok || status < 200 || status >= 300) {
                          settle(id, false, 0, ok ? QStringLiteral("the guide answered %1").arg(status) : error);
                          return;
                      }
                      QString why;
                      const QByteArray xml = gunzip(answer, 512 * 1024 * 1024, &why);
                      const QJsonObject guide = why.isEmpty() ? readXmltv(xml, wanted, from, to, &why) : QJsonObject();
                      if (!why.isEmpty()) {
                          settle(id, false, 0, why);
                          return;
                      }
                      settle(id, true, 200, QString::fromUtf8(json(guide)));
                  });
        });
    }

    // a page of the web, loaded by ARIS out of sight (WebView2): its HTML,
    // what the add-on's script in it gives back, the videos it asks for
    Q_INVOKABLE void render(const QString &url, const QString &optionsJson, const QJSValue &ok, const QJSValue &fail)
    {
        const int id = ++m_next;
        m_callbacks.insert(id, {ok, fail});
        const NativeHost::Setup setup = m_host->m;
        const QUrl address(url);
        QTimer::singleShot(0, this, [this, id, setup, address, optionsJson] {
            if (!setup.browser) {
                settle(id, false, 0, QStringLiteral("no \"browser\" permission in its manifest"));
                return;
            }
            QString why;
            if (!NativeHost::allowedBy(setup, address, &why)) {
                settle(id, false, 0, why);
                return;
            }
            const QJsonObject o = QJsonDocument::fromJson(optionsJson.toUtf8()).object();
            PageRenderer::Request r;
            r.addon = setup.id;
            r.addonName = setup.name;
            r.url = address;
            r.waitFor = o.value(QStringLiteral("waitFor")).toString().left(500);
            r.script = o.value(QStringLiteral("script")).toString().left(64 * 1024);
            r.challenge = o.value(QStringLiteral("challenge")).toString().left(500);
            r.captureMedia = o.value(QStringLiteral("capture")).toString() == u"media";
            r.timeoutMs = o.value(QStringLiteral("timeout")).toInt(20000);
            r.localNetwork = setup.localNetwork;
            r.mayGo = [setup](const QUrl &u, QString *why) { return NativeHost::allowedBy(setup, u, why); };
            r.isHome = [](const QString &host) { return isPrivate(host); };
            QPointer<NativeApi> self(this);
            r.waiting = [self](bool waiting) {
                QMetaObject::invokeMethod(self, [self, waiting] {
                    if (self)
                        self->m_host->holdDeadlines(waiting);
                }, Qt::QueuedConnection);
            };
            // (WebView2 lives on the GUI thread; the answer comes back here)
            QMetaObject::invokeMethod(QCoreApplication::instance(), [self, id, r] {
                PageRenderer *pages = PageRenderer::instance();
                const auto back = [self, id](const QJsonObject &result, const QString &error) {
                    QMetaObject::invokeMethod(self, [self, id, result, error] {
                        if (self)
                            self->settle(id, error.isEmpty(), 200, error.isEmpty() ? QString::fromUtf8(json(result)) : error);
                    }, Qt::QueuedConnection);
                };
                if (!pages)
                    back({}, QStringLiteral("pages cannot be rendered here"));
                else
                    pages->render(r, back);
            }, Qt::QueuedConnection);
        });
    }

    Q_INVOKABLE QString storageGet(const QString &key)
    {
        load();
        return m_storage.contains(key) ? QString::fromUtf8(QJsonDocument(QJsonArray{m_storage.value(key)}).toJson(QJsonDocument::Compact)).mid(1).chopped(1)
                                       : QString();
    }
    Q_INVOKABLE bool storageSet(const QString &key, const QString &value)
    {
        load();
        const QJsonDocument doc = QJsonDocument::fromJson("[" + value.toUtf8() + "]");
        if (!doc.isArray())
            return false;
        QJsonObject next = m_storage;
        next.insert(key, doc.array().at(0));
        const QByteArray bytes = QJsonDocument(next).toJson(QJsonDocument::Compact);
        if (bytes.size() > kStorageLimit)
            return false;
        m_storage = next;
        save(bytes);
        return true;
    }
    Q_INVOKABLE void storageRemove(const QString &key)
    {
        load();
        m_storage.remove(key);
        save(QJsonDocument(m_storage).toJson(QJsonDocument::Compact));
    }

private:
    struct Callbacks
    {
        QJSValue ok;
        QJSValue fail;
    };

    using Done = std::function<void(bool ok, int status, const QByteArray &answer, const QString &error)>;
    // (`byUser`: the address was the user's own, given in its settings: where
    // it sends on to is theirs too)
    void fetch(const QByteArray &method, const QUrl &url, const QStringList &headers, const QByteArray &body, qint64 limit,
               int timeout, const Done &done, int hops = 0, bool byUser = false)
    {
        QString why;
        bool given = false;
        const QString scheme = url.scheme().toLower();
        const bool web = scheme == u"https" || scheme == u"http";
        if (!m_host->allowed(url, &why, &given) && !(byUser && web && !isPrivate(url.host()))) {
            done(false, 0, {}, why);
            return;
        }
        // (an address the user gave it may be their own, at home)
        if (!given && !m_host->m.localNetwork && !isPrivate(url.host()) && leadsHome(url.host())) {
            done(false, 0, {}, QStringLiteral("may not reach the home network (%1 leads there)").arg(url.host()));
            return;
        }
        byUser = byUser || given;
        QPointer<NativeApi> self(this);
        const QString address = url.toString(QUrl::FullyEncoded);
        // (asked from the GUI thread, where the web's access lives; answered here)
        QMetaObject::invokeMethod(QCoreApplication::instance(), [=] {
            Http::send(method, address, headers, body, QCoreApplication::instance(),
                       [=](int status, const QByteArray &answer, const QString &error) {
                QMetaObject::invokeMethod(self, [=] {
                    if (!self)
                        return;
                    if (status >= 300 && status < 400 && error.startsWith(QLatin1String("location:"))) {
                        if (hops >= 5) {
                            done(false, 0, {}, QStringLiteral("too many redirects"));
                            return;
                        }
                        // (a POST sent elsewhere is a GET there, as browsers do)
                        const bool get = status == 303 || ((status == 301 || status == 302) && method != "GET");
                        self->fetch(get ? QByteArrayLiteral("GET") : method, url.resolved(QUrl(error.mid(9))), headers,
                                    get ? QByteArray() : body, limit, timeout, done, hops + 1, byUser);
                        return;
                    }
                    if (status == 0) {
                        done(false, 0, {}, error.isEmpty() ? QStringLiteral("no answer") : error);
                        return;
                    }
                    done(true, status, answer, {});
                }, Qt::QueuedConnection);
            }, limit, timeout);
        }, Qt::QueuedConnection);
    }

    void settle(int id, bool ok, int status, const QString &text)
    {
        const Callbacks c = m_callbacks.take(id);
        if (ok && c.ok.isCallable())
            m_host->callBack(c.ok, {QJSValue(status), QJSValue(text)});
        else if (!ok && c.fail.isCallable())
            m_host->callBack(c.fail, {QJSValue(text)});
    }

    void load()
    {
        if (m_loaded)
            return;
        m_loaded = true;
        QFile f(m_host->m.dataDir + QStringLiteral("/storage.json"));
        if (f.open(QIODevice::ReadOnly))
            m_storage = QJsonDocument::fromJson(f.readAll()).object();
    }
    void save(const QByteArray &bytes)
    {
        QDir().mkpath(m_host->m.dataDir);
        QSaveFile f(m_host->m.dataDir + QStringLiteral("/storage.json"));
        if (f.open(QIODevice::WriteOnly)) {
            f.write(bytes);
            f.commit();
        }
    }

    NativeHost *m_host;
    QHash<int, Callbacks> m_callbacks;
    int m_next = 0;
    bool m_loaded = false;
    QJsonObject m_storage;
};

// ---- one add-on's script --------------------------------------------------------

NativeHost::NativeHost(const Setup &setup) : m(setup) {}

NativeHost::~NativeHost()
{
    // (its callbacks before its engine)
    delete m_api;
    m_api = nullptr;
    m_call = QJSValue();
    delete m_engine;
}

void NativeHost::interrupt()
{
    if (m_engine)
        m_engine->setInterrupted(true);
}

// the add-ons in their script now (for the hang watch: which one it was)
static std::mutex s_busyMutex;
static std::map<std::string, int> s_busy;
static void markBusy(const QString &id, int delta)
{
    const std::lock_guard<std::mutex> lock(s_busyMutex);
    int &n = s_busy[id.toStdString()];
    n += delta;
    if (n <= 0)
        s_busy.erase(id.toStdString());
}
QByteArrayList NativeAddons::busyNow()
{
    QByteArrayList out;
    std::unique_lock<std::mutex> lock(s_busyMutex, std::defer_lock);
    for (int i = 0; i < 20 && !lock.try_lock(); ++i)
        QThread::msleep(25);
    if (!lock.owns_lock())
        return out;
    for (const auto &b : s_busy)
        out << QByteArray::fromStdString(b.first);
    return out;
}

void NativeHost::enter()
{
    if (m_depth++ == 0) {
        m_busySince = QDateTime::currentMSecsSinceEpoch();
        markBusy(m.id, 1);
    }
}

bool NativeHost::leave()
{
    if (--m_depth > 0)
        return true;
    m_busySince = 0;
    markBusy(m.id, -1);
    if (!m_engine || !m_engine->isInterrupted())
        return true;
    m_engine->setInterrupted(false);
    const QString why = QStringLiteral("stopped: its script ran for more than %1 s without a break").arg(kRunMs / 1000);
    emit logged(why, true);
    // (what it was asked is not coming now: said at once, not in 30 s)
    const QList<int> owed = m_deadlines.keys();
    for (const int serial : owed)
        finish(serial, 500, errorBody(why));
    return false;
}

void NativeHost::callBack(const QJSValue &function, const QJSValueList &args)
{
    if (!m_engine)
        return;
    enter();
    const QJSValue r = QJSValue(function).call(args);
    if (leave() && r.isError())
        emit logged(r.toString() + QStringLiteral(" (line %1)").arg(r.property(QStringLiteral("lineNumber")).toInt()), true);
}

void NativeHost::start()
{
    m_engine = new QJSEngine;
    m_api = new NativeApi(this);
    // (ARIS's, never the script's to collect)
    QJSEngine::setObjectOwnership(m_api, QJSEngine::CppOwnership);
    enter();
    const QJSValue prelude = m_engine->evaluate(QString::fromUtf8(kPrelude), QStringLiteral("aris:prelude"));
    const QJSValue parts = prelude.isCallable() ? prelude.call({m_engine->newQObject(m_api)}) : prelude;
    leave();
    if (parts.isError() || !parts.isObject()) {
        m_broken = QStringLiteral("ARIS could not start it: ") + parts.toString();
        emit logged(m_broken, true);
        return;
    }
    m_engine->globalObject().setProperty(QStringLiteral("aris"), parts.property(QStringLiteral("aris")));
    m_engine->globalObject().setProperty(QStringLiteral("console"), parts.property(QStringLiteral("console")));
    m_call = parts.property(QStringLiteral("call"));
    enter();
    const QJSValue r = m_engine->evaluate(m.browser ? scriptsAsText(m.script) : m.script, m.scriptName);
    if (!leave()) {
        m_broken = QStringLiteral("its script did not finish starting in %1 s").arg(kRunMs / 1000);
        return;
    }
    if (r.isError()) {
        m_broken = QStringLiteral("%1 (%2, line %3)").arg(r.toString(), m.scriptName)
                       .arg(r.property(QStringLiteral("lineNumber")).toInt());
        emit logged(m_broken, true);
    }
}

void NativeHost::call(int serial, const QString &resource, const QString &args)
{
    if (!m_broken.isEmpty() || !m_call.isCallable()) {
        emit answered(serial, 500, errorBody(m_broken.isEmpty() ? QStringLiteral("not started") : m_broken));
        return;
    }
    // (an answer that never comes: given up on)
    auto *deadline = new QTimer(this);
    deadline->setSingleShot(true);
    connect(deadline, &QTimer::timeout, this, [this, serial] {
        finish(serial, 504, errorBody(QStringLiteral("no answer in %1 s").arg(kAnswerMs / 1000)));
    });
    m_deadlines.insert(serial, deadline);
    // (a page of its tab may read a TV guide first: longer)
    deadline->start(resource == u"page" ? 100000 : kAnswerMs);
    callBack(m_call, {QJSValue(serial), QJSValue(resource), QJSValue(args)});
}

void NativeHost::finish(int serial, int status, const QByteArray &body)
{
    QTimer *deadline = m_deadlines.take(serial);
    if (!deadline)
        return; // (answered already: too late)
    deadline->deleteLater();
    emit answered(serial, status, body);
}

void NativeHost::holdDeadlines(bool hold)
{
    m_holds = std::max(0, m_holds + (hold ? 1 : -1));
    for (QTimer *t : std::as_const(m_deadlines)) {
        if (m_holds > 0)
            t->stop();
        else
            t->start(kAnswerMs);
    }
}

void NativeHost::setSettings(const QVariantMap &settings)
{
    m.settings = settings;
}

bool NativeHost::allowedBy(const Setup &m, const QUrl &url, QString *why, bool *byUser)
{
    if (byUser)
        *byUser = false;
    const QString scheme = url.scheme().toLower();
    const QString host = url.host().toLower();
    if (host.isEmpty() || (scheme != u"https" && scheme != u"http")) {
        *why = QStringLiteral("not a web address: %1").arg(url.toString());
        return false;
    }
    // (never another add-on inside ARIS, nor itself: each on its own)
    if (host.endsWith(QLatin1String(".invalid")) || host == u"invalid") {
        *why = QStringLiteral("may not reach other add-ons (%1)").arg(host);
        return false;
    }
    // the addresses the user gave it (their own server, a playlist)
    for (const QString &key : m.settingHosts) {
        if (QUrl(m.settings.value(key).toString().trimmed()).host().toLower() == host) {
            if (byUser)
                *byUser = true;
            return true;
        }
    }
    if (isPrivate(host)) {
        if (m.localNetwork)
            return true;
        *why = QStringLiteral("may not reach the home network (%1)").arg(host);
        return false;
    }
    if (scheme != u"https") {
        *why = QStringLiteral("only https: %1").arg(host);
        return false;
    }
    if (m.anyHost)
        return true;
    for (const QString &pattern : m.hosts) {
        if (pattern.startsWith(QLatin1String("*."))) {
            if (host.endsWith(pattern.mid(1)) || host == pattern.mid(2))
                return true;
        } else if (host == pattern) {
            return true;
        }
    }
    *why = QStringLiteral("may not reach %1 (not in its manifest)").arg(host);
    return false;
}

// ---- the add-ons ------------------------------------------------------------------

NativeAddons::NativeAddons(InterfaceLanguage *language, QObject *parent)
    : QObject(parent), m_language(language)
{
    // (first of all: whoever asks again on `changed` gets the new list)
    connect(this, &NativeAddons::changed, this, [this] { m_listed = false; });
    // its own, in the program
    for (const QString &dir : QDir(QStringLiteral(":/addons")).entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        QString error;
        Package p = read(QStringLiteral(":/addons/") + dir, &error);
        if (!p.id.isEmpty()) {
            p.builtIn = true;
            m_packages.insert(p.id, p);
        } else {
            qCWarning(lcNative) << "built-in add-on" << dir << error;
        }
    }
    // the ones installed from their files (.arise), unpacked here
    for (const QString &dir : QDir(installedDir()).entryList(QDir::Dirs | QDir::NoDotAndDotDot)) {
        if (dir.startsWith(QLatin1Char('.')))
            continue; // (one being unpacked, left by a session cut short)
        QString error;
        Package p = read(installedDir() + QLatin1Char('/') + dir, &error);
        if (p.id.isEmpty() || p.id != dir || m_packages.value(p.id).builtIn) {
            qCWarning(lcNative) << "installed add-on" << dir << (error.isEmpty() ? QStringLiteral("not its id") : error);
            continue;
        }
        p.installed = true;
        m_packages.insert(p.id, p);
    }
    // the developer's, read from their folders
    QFile f(appData(QStringLiteral("native-addons.json")));
    if (f.open(QIODevice::ReadOnly)) {
        const QJsonObject saved = QJsonDocument::fromJson(f.readAll()).object();
        for (const QJsonValue &v : saved.value(QStringLiteral("paused")).toArray())
            m_paused.insert(v.toString());
        for (const QJsonValue &v : saved.value(QStringLiteral("folders")).toArray()) {
            QString error;
            Package p = read(v.toString(), &error);
            if (p.id.isEmpty()) {
                qCWarning(lcNative) << "add-on folder" << v.toString() << error;
                continue;
            }
            p.folder = true;
            m_packages.insert(p.id, p);
        }
    }
    Http::setAsyncLocalHandler([this](const QString &url, const Http::Reply &reply) { return answer(url, reply); });
    m_watchdog.setInterval(500);
    connect(&m_watchdog, &QTimer::timeout, this, &NativeAddons::watch);
    m_watchdog.start();
    if (language)
        connect(language, &InterfaceLanguage::currentChanged, this, [this] {
            // (their names and texts in the other language)
            for (const Package &p : std::as_const(m_packages)) {
                stopHost(p.id);
                emit refreshed(urlOf(p.id));
            }
            emit changed();
        });
}

NativeAddons::~NativeAddons()
{
    Http::setAsyncLocalHandler({});
    for (const QString &id : m_hosts.keys())
        stopHost(id);
}

QString NativeAddons::urlOf(const QString &id)
{
    return QStringLiteral("https://") + id + kSuffix + QStringLiteral("/manifest.json");
}

bool NativeAddons::isNative(const QString &url)
{
    return QUrl(url).host().endsWith(kSuffix);
}

QString NativeAddons::idOf(const QString &url) const
{
    const QString host = QUrl(url).host();
    return host.endsWith(kSuffix) ? host.chopped(kSuffix.size()) : QString();
}

QString NativeAddons::text(const QJsonValue &v) const
{
    if (!v.isObject())
        return v.toString();
    const QJsonObject o = v.toObject();
    const QString lang = m_language ? m_language->current() : QStringLiteral("en");
    if (o.contains(lang))
        return o.value(lang).toString();
    if (o.contains(lang.section(QLatin1Char('_'), 0, 0)))
        return o.value(lang.section(QLatin1Char('_'), 0, 0)).toString();
    if (o.contains(QStringLiteral("en")))
        return o.value(QStringLiteral("en")).toString();
    return o.isEmpty() ? QString() : o.begin().value().toString();
}

QString NativeAddons::validate(const QJsonObject &m)
{
    static const QRegularExpression idPattern(QStringLiteral("^[a-z0-9]+([.-][a-z0-9]+)*$"));
    if (m.value(QStringLiteral("aris")).toInt() != 1)
        return QStringLiteral("not an ARIS add-on (\"aris\": 1 is missing)");
    const QString id = m.value(QStringLiteral("id")).toString();
    if (id.size() > 64 || !idPattern.match(id).hasMatch())
        return QStringLiteral("its id must be lowercase letters, digits, dots and dashes (\"%1\")").arg(id);
    if (m.value(QStringLiteral("name")).toVariant().toString().isEmpty() && !m.value(QStringLiteral("name")).isObject())
        return QStringLiteral("it has no name");
    static const QStringList known{QStringLiteral("catalog"), QStringLiteral("meta"), QStringLiteral("stream"),
                                   QStringLiteral("subtitles"), QStringLiteral("pages"), QStringLiteral("link")};
    const QJsonArray links = m.value(QStringLiteral("links")).toArray();
    if (m.contains(QStringLiteral("links")) && (links.isEmpty() || links.size() > 20))
        return QStringLiteral("\"links\" lists up to 20 addresses it opens, like \"https://example.org/title/*\"");
    for (const QJsonValue &l : links)
        if (!Addons::linkPattern(l.toString()).isValid())
            return QStringLiteral("a link is http(s), its host whole or \"*.\" and one, \"*\" in what follows (\"%1\")").arg(l.toString());
    const QJsonArray resources = m.value(QStringLiteral("resources")).toArray();
    if (resources.isEmpty())
        return QStringLiteral("it offers nothing (\"resources\")");
    for (const QJsonValue &r : resources)
        if (!known.contains(r.isObject() ? r.toObject().value(QStringLiteral("name")).toString() : r.toString()))
            return QStringLiteral("unknown resource \"%1\"").arg(r.toString());
    static const QRegularExpression extraName(QStringLiteral("^[A-Za-z][A-Za-z0-9_-]{0,39}$"));
    for (const QJsonValue &c : m.value(QStringLiteral("catalogs")).toArray()) {
        for (const QJsonValue &e : c.toObject().value(QStringLiteral("extra")).toArray()) {
            const QJsonObject x = e.toObject();
            const QString name = x.value(QStringLiteral("name")).toString();
            if (!extraName.match(name).hasMatch())
                return QStringLiteral("a catalog's extra has a name of letters, digits, \"_\" and \"-\" (\"%1\")").arg(name);
            if (name == u"sort" && x.value(QStringLiteral("options")).toArray().isEmpty())
                return QStringLiteral("\"sort\" lists its orders in \"options\": [{ \"value\": \"new\", \"title\": \"Newest\" }]");
        }
    }
    if (m.contains(QStringLiteral("tab"))) {
        static const QRegularExpression color(QStringLiteral("^#[0-9a-fA-F]{6}$"));
        const QJsonObject tab = m.value(QStringLiteral("tab")).toObject();
        if (!m.value(QStringLiteral("tab")).isObject())
            return QStringLiteral("\"tab\" is an object: { \"accent\": \"#RRGGBB\", \"logo\": \"logo.png\" }");
        if (tab.contains(QStringLiteral("accent")) && !color.match(tab.value(QStringLiteral("accent")).toString()).hasMatch())
            return QStringLiteral("the tab's accent is a color like \"#2F6FDB\"");
        const QString logo = tab.value(QStringLiteral("logo")).toString();
        if (logo.contains(QLatin1String("..")) || logo.contains(QLatin1Char(':')) || logo.startsWith(QLatin1Char('/')))
            return QStringLiteral("the tab's logo is a picture in its folder");
    }
    static const QRegularExpression keyPattern(QStringLiteral("^[A-Za-z0-9_-]{1,40}$"));
    static const QRegularExpression extension(QStringLiteral("^[a-z0-9]{1,8}$"));
    for (const QJsonValue &v : m.value(QStringLiteral("settings")).toArray()) {
        const QJsonObject s = v.toObject();
        if (s.value(QStringLiteral("type")).toString() != u"file")
            continue;
        if (!keyPattern.match(s.value(QStringLiteral("key")).toString()).hasMatch())
            return QStringLiteral("a file setting's key is letters, digits, \"_\" and \"-\" (\"%1\")").arg(s.value(QStringLiteral("key")).toString());
        for (const QJsonValue &e : s.value(QStringLiteral("accept")).toArray())
            if (!extension.match(e.toString()).hasMatch())
                return QStringLiteral("\"accept\" lists extensions without the dot, in lowercase (\"%1\")").arg(e.toString());
    }
    if (m.value(QStringLiteral("permissions")).toObject().contains(QStringLiteral("browser"))
        && !m.value(QStringLiteral("permissions")).toObject().value(QStringLiteral("browser")).isBool())
        return QStringLiteral("the \"browser\" permission is true or false");
    for (const QJsonValue &h : m.value(QStringLiteral("permissions")).toObject().value(QStringLiteral("network")).toArray()) {
        const QString s = h.toString();
        if (s.isEmpty() || s.contains(QLatin1Char('/')) || (s.contains(QLatin1Char(':')) && !s.startsWith(QLatin1String("setting:"))))
            return QStringLiteral("a network permission is a host's name, \"*.\" and one, \"*\" or \"setting:<key>\" (\"%1\")").arg(s);
    }
    return {};
}

NativeAddons::Package NativeAddons::read(const QString &root, QString *error)
{
    Package p;
    QFile f(root + QStringLiteral("/manifest.json"));
    if (!f.open(QIODevice::ReadOnly)) {
        *error = QStringLiteral("no manifest.json in %1").arg(root);
        return {};
    }
    QJsonParseError parse;
    const QJsonDocument doc = QJsonDocument::fromJson(f.readAll(), &parse);
    if (!doc.isObject()) {
        *error = QStringLiteral("manifest.json: %1").arg(parse.errorString());
        return {};
    }
    const QJsonObject m = doc.object();
    *error = validate(m);
    if (!error->isEmpty())
        return {};
    p.scriptName = m.value(QStringLiteral("main")).toString(QStringLiteral("main.js"));
    if (p.scriptName.contains(QLatin1String("..")) || p.scriptName.startsWith(QLatin1Char('/'))) {
        *error = QStringLiteral("its script must be in its folder");
        return {};
    }
    QFile s(root + QLatin1Char('/') + p.scriptName);
    if (!s.open(QIODevice::ReadOnly)) {
        *error = QStringLiteral("no %1 in %2").arg(p.scriptName, root);
        return {};
    }
    p.script = QString::fromUtf8(s.readAll());
    p.id = m.value(QStringLiteral("id")).toString();
    p.root = root;
    p.manifest = m;
    return p;
}

QJsonObject NativeAddons::manifestFor(const Package &p) const
{
    const QJsonObject &m = p.manifest;
    const QString base = urlOf(p.id).chopped(14);
    QJsonArray catalogs;
    for (const QJsonValue &v : m.value(QStringLiteral("catalogs")).toArray()) {
        QJsonObject c = v.toObject();
        c.insert(QStringLiteral("name"), text(c.value(QStringLiteral("name"))));
        catalogs.append(c);
    }
    QJsonObject out{
        // (not to be taken for an add-on of the web with the same id)
        {QStringLiteral("id"), QStringLiteral("aris:") + p.id},
        {QStringLiteral("version"), m.value(QStringLiteral("version")).toString(QStringLiteral("1.0.0"))},
        {QStringLiteral("name"), text(m.value(QStringLiteral("name")))},
        {QStringLiteral("description"), text(m.value(QStringLiteral("description")))},
        {QStringLiteral("resources"), m.value(QStringLiteral("resources"))},
        {QStringLiteral("types"), m.value(QStringLiteral("types"))},
        {QStringLiteral("catalogs"), catalogs},
        {QStringLiteral("behaviorHints"),
         QJsonObject{{QStringLiteral("configurable"), !m.value(QStringLiteral("settings")).toArray().isEmpty()}}},
    };
    if (m.contains(QStringLiteral("idPrefixes")))
        out.insert(QStringLiteral("idPrefixes"), m.value(QStringLiteral("idPrefixes")));
    if (m.contains(QStringLiteral("links")))
        out.insert(QStringLiteral("links"), m.value(QStringLiteral("links")));
    const QString icon = m.value(QStringLiteral("icon")).toString();
    if (!icon.isEmpty())
        out.insert(QStringLiteral("logo"), base + QStringLiteral("/assets/") + icon);
    return out;
}

QStringList NativeAddons::permissionsOf(const Package &p) const
{
    const QJsonObject perms = p.manifest.value(QStringLiteral("permissions")).toObject();
    QStringList out;
    const QJsonArray settings = p.manifest.value(QStringLiteral("settings")).toArray();
    for (const QJsonValue &v : perms.value(QStringLiteral("network")).toArray()) {
        const QString h = v.toString();
        if (h == u"*") {
            out << tr("Connect to any website");
        } else if (h.startsWith(QLatin1String("setting:"))) {
            QString title = h.mid(8);
            for (const QJsonValue &s : settings)
                if (s.toObject().value(QStringLiteral("key")).toString() == title)
                    title = text(s.toObject().value(QStringLiteral("title")));
            out << tr("Connect to the address you give it (%1)").arg(title);
        } else {
            out << tr("Connect to %1").arg(h.startsWith(QLatin1String("*.")) ? h.mid(2) : h);
        }
    }
    if (perms.value(QStringLiteral("localNetwork")).toBool())
        out << tr("Connect to devices on your home network");
    if (perms.value(QStringLiteral("browser")).toBool())
        out << tr("Open those websites out of sight, to read them (a website that asks you to check that you are a person shows it to you)");
    for (const QJsonValue &v : settings)
        if (v.toObject().value(QStringLiteral("type")).toString() == u"file")
            out << tr("Read the file you give it (%1)").arg(text(v.toObject().value(QStringLiteral("title"))));
    if (out.isEmpty())
        out << tr("Work on its own, without connecting to anything");
    return out;
}

QString NativeAddons::dataDir(const QString &id) const
{
    return appData(QStringLiteral("addon-data/") + id);
}

QVariantMap NativeAddons::settingsOf(const QString &id) const
{
    QFile f(dataDir(id) + QStringLiteral("/settings.json"));
    QVariantMap values;
    if (f.open(QIODevice::ReadOnly))
        values = QJsonDocument::fromJson(f.readAll()).object().toVariantMap();
    // (what is not set yet: its default)
    const Package p = m_packages.value(id);
    for (const QJsonValue &v : p.manifest.value(QStringLiteral("settings")).toArray()) {
        const QJsonObject s = v.toObject();
        const QString key = s.value(QStringLiteral("key")).toString();
        if (!values.contains(key) && s.contains(QStringLiteral("default")))
            values.insert(key, s.value(QStringLiteral("default")).toVariant());
        // (the user's TMDB key: only for Aris's own)
        if (s.value(QStringLiteral("type")).toString() == u"tmdb")
            values.insert(key, p.builtIn ? m_tmdbKey : QString());
    }
    return values;
}

void NativeAddons::saveSettings(const QString &id, const QVariantMap &values) const
{
    QVariantMap own = values;
    for (const QJsonValue &v : m_packages.value(id).manifest.value(QStringLiteral("settings")).toArray())
        if (v.toObject().value(QStringLiteral("type")).toString() == u"tmdb")
            own.remove(v.toObject().value(QStringLiteral("key")).toString());
    QDir().mkpath(dataDir(id));
    QSaveFile f(dataDir(id) + QStringLiteral("/settings.json"));
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(QJsonObject::fromVariantMap(own)).toJson(QJsonDocument::Compact));
        f.commit();
    }
}

// (asked for by many things at once: made again only when it changed)
QVariantList NativeAddons::packages() const
{
    const QString language = m_language ? m_language->current() : QString();
    if (m_listed && m_listedIn == language)
        return m_list;
    QVariantList out;
    for (const Package &p : m_packages) {
        const QVariantMap values = settingsOf(p.id);
        QVariantList fields;
        for (const QJsonValue &v : p.manifest.value(QStringLiteral("settings")).toArray()) {
            const QJsonObject s = v.toObject();
            QVariantList options;
            for (const QJsonValue &o : s.value(QStringLiteral("options")).toArray())
                options << QVariantMap{{QStringLiteral("value"), o.toObject().value(QStringLiteral("value")).toVariant()},
                                       {QStringLiteral("title"), text(o.toObject().value(QStringLiteral("title")))}};
            const QString key = s.value(QStringLiteral("key")).toString();
            fields << QVariantMap{{QStringLiteral("key"), key},
                                  {QStringLiteral("type"), s.value(QStringLiteral("type")).toString(QStringLiteral("text"))},
                                  {QStringLiteral("title"), text(s.value(QStringLiteral("title")))},
                                  {QStringLiteral("description"), text(s.value(QStringLiteral("description")))},
                                  {QStringLiteral("placeholder"), text(s.value(QStringLiteral("placeholder")))},
                                  {QStringLiteral("options"), options},
                                  {QStringLiteral("value"), values.value(key)}};
        }
        const QString icon = p.manifest.value(QStringLiteral("icon")).toString();
        out << QVariantMap{
            {QStringLiteral("id"), p.id},
            {QStringLiteral("name"), text(p.manifest.value(QStringLiteral("name")))},
            {QStringLiteral("resources"), p.manifest.value(QStringLiteral("resources")).toArray().toVariantList()},
            {QStringLiteral("description"), text(p.manifest.value(QStringLiteral("description")))},
            {QStringLiteral("author"), text(p.manifest.value(QStringLiteral("author")))},
            {QStringLiteral("version"), p.manifest.value(QStringLiteral("version")).toString()},
            {QStringLiteral("url"), urlOf(p.id)},
            {QStringLiteral("icon"), icon.isEmpty() ? QString() : QStringLiteral("image://addonimg/")
                                     + QString::fromLatin1(QUrl::toPercentEncoding(urlOf(p.id).chopped(14) + QStringLiteral("/assets/") + icon))},
            {QStringLiteral("permissions"), permissionsOf(p)},
            {QStringLiteral("settings"), fields},
            {QStringLiteral("builtIn"), p.builtIn},
            {QStringLiteral("folder"), p.folder ? p.root : QString()},
            {QStringLiteral("installed"), p.installed},
            {QStringLiteral("paused"), m_paused.contains(p.id)},
            {QStringLiteral("tab"), m_paused.contains(p.id) ? QVariant() : tabOf(p)},
        };
    }
    std::sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("name")).toString().localeAwareCompare(b.toMap().value(QStringLiteral("name")).toString()) < 0;
    });
    m_list = out;
    m_listed = true;
    m_listedIn = language;
    return out;
}

// its own tab: its color and its logo (nothing: it has none)
QVariant NativeAddons::tabOf(const Package &p) const
{
    if (!p.manifest.value(QStringLiteral("tab")).isObject())
        return {};
    const QJsonObject tab = p.manifest.value(QStringLiteral("tab")).toObject();
    const QString logo = tab.value(QStringLiteral("logo")).toString();
    return QVariantMap{{QStringLiteral("accent"), tab.value(QStringLiteral("accent")).toString()},
                       {QStringLiteral("logo"), logo.isEmpty() ? QString() : asset(p.id, logo)}};
}

QString NativeAddons::asset(const QString &id, const QString &file)
{
    return QStringLiteral("image://addonimg/")
           + QString::fromLatin1(QUrl::toPercentEncoding(urlOf(id).chopped(14) + QStringLiteral("/assets/") + file));
}

QVariantMap NativeAddons::inspectFolder(const QString &path) const
{
    QString error;
    Package p = read(QDir::cleanPath(path), &error);
    if (p.id.isEmpty())
        return {{QStringLiteral("error"), error}};
    return {{QStringLiteral("id"), p.id},
            {QStringLiteral("name"), text(p.manifest.value(QStringLiteral("name")))},
            {QStringLiteral("version"), p.manifest.value(QStringLiteral("version")).toString()},
            {QStringLiteral("url"), urlOf(p.id)},
            {QStringLiteral("permissions"), permissionsOf(p)}};
}

QString NativeAddons::addFolder(const QString &path)
{
    QString error;
    Package p = read(QDir::cleanPath(path), &error);
    if (p.id.isEmpty())
        return error;
    // (never in place of one of ARIS's own)
    if (m_packages.value(p.id).builtIn)
        return tr("Aris has an add-on of its own called “%1”: give yours another id.").arg(p.id);
    p.folder = true;
    stopHost(p.id);
    m_packages.insert(p.id, p);
    saveFolders();
    emit changed();
    emit refreshed(urlOf(p.id));
    return {};
}

void NativeAddons::forgetFolder(const QString &id)
{
    const auto it = m_packages.constFind(id);
    if (it == m_packages.constEnd() || !it->folder)
        return;
    stopHost(id);
    m_packages.remove(id);
    saveFolders();
    emit changed();
}

QString NativeAddons::installedDir()
{
    return appData(QStringLiteral("addon-packages"));
}

void NativeAddons::openPackage(const QString &path)
{
    m_pendingPackage = path;
    emit packageOpened();
}

QString NativeAddons::takePendingPackage()
{
    const QString path = m_pendingPackage;
    m_pendingPackage.clear();
    return path;
}

QVariantMap NativeAddons::installPackage(const QString &path)
{
    const auto failed = [](const QString &why) { return QVariantMap{{QStringLiteral("error"), why}}; };
    // unpacked beside the others, under a name of its own until it is read
    const QString staging = installedDir() + QStringLiteral("/.unpacking-") + QString::number(QDateTime::currentMSecsSinceEpoch());
    QDir(staging).removeRecursively();
    const QString why = unpackAddon(path, staging);
    if (!why.isEmpty()) {
        QDir(staging).removeRecursively();
        return failed(why);
    }
    const QString root = addonRootIn(staging);
    if (root.isEmpty()) {
        QDir(staging).removeRecursively();
        return failed(tr("It holds no Aris add-on (no manifest.json at its top, or in its one folder)."));
    }
    QString error;
    Package p = read(root, &error);
    if (p.id.isEmpty()) {
        QDir(staging).removeRecursively();
        return failed(tr("It holds no Aris add-on: %1").arg(error));
    }
    const Package before = m_packages.value(p.id);
    if (before.builtIn) {
        QDir(staging).removeRecursively();
        return failed(tr("Aris has an add-on of its own called “%1”: give yours another id.").arg(p.id));
    }
    if (before.folder) {
        QDir(staging).removeRecursively();
        return failed(tr("“%1” is being read from its folder (in development): forget that folder first.")
                          .arg(text(before.manifest.value(QStringLiteral("name")))));
    }
    // in its place (the one before, if any, put aside until this one is there)
    const QString target = installedDir() + QLatin1Char('/') + p.id;
    const QString aside = installedDir() + QStringLiteral("/.replaced-") + p.id;
    QDir(aside).removeRecursively();
    stopHost(p.id);
    if (QFileInfo::exists(target) && !QDir().rename(target, aside)) {
        QDir(staging).removeRecursively();
        return failed(tr("Aris cannot write its folder."));
    }
    if (!QDir().rename(root, target)) {
        if (QFileInfo::exists(aside))
            QDir().rename(aside, target);
        QDir(staging).removeRecursively();
        return failed(tr("Aris cannot write its folder."));
    }
    QDir(aside).removeRecursively();
    QDir(staging).removeRecursively();
    Package installed = read(target, &error);
    if (installed.id != p.id)
        return failed(error);
    installed.installed = true;
    m_packages.insert(installed.id, installed);
    emit changed();
    emit refreshed(urlOf(installed.id));
    const QString version = installed.manifest.value(QStringLiteral("version")).toString();
    const QString previous = before.installed ? before.manifest.value(QStringLiteral("version")).toString() : QString();
    return {{QStringLiteral("id"), installed.id},
            {QStringLiteral("name"), text(installed.manifest.value(QStringLiteral("name")))},
            {QStringLiteral("version"), version},
            {QStringLiteral("url"), urlOf(installed.id)},
            {QStringLiteral("isNew"), !before.installed},
            {QStringLiteral("previous"), previous},
            {QStringLiteral("older"), !previous.isEmpty() && compareVersions(version, previous) < 0}};
}

void NativeAddons::removePackage(const QString &id)
{
    const auto it = m_packages.constFind(id);
    if (it == m_packages.constEnd() || !it->installed)
        return;
    stopHost(id);
    const QString root = it->root;
    m_packages.remove(id);
    // (its files; its settings and what it kept stay, for if it comes back)
    if (QFileInfo(root).absolutePath() == QFileInfo(installedDir()).absoluteFilePath())
        QDir(root).removeRecursively();
    emit changed();
}

void NativeAddons::saveFolders() const
{
    QJsonArray folders;
    for (const Package &p : m_packages)
        if (p.folder)
            folders.append(p.root);
    QSaveFile f(appData(QStringLiteral("native-addons.json")));
    if (f.open(QIODevice::WriteOnly)) {
        QJsonArray paused;
        for (const QString &id : m_paused)
            paused.append(id);
        f.write(QJsonDocument(QJsonObject{{QStringLiteral("folders"), folders}, {QStringLiteral("paused"), paused}}).toJson());
        f.commit();
    }
}

QStringList NativeAddons::paused() const
{
    QStringList out;
    for (const QString &id : m_paused)
        if (m_packages.contains(id))
            out << id;
    out.sort();
    return out;
}

void NativeAddons::pauseAll()
{
    for (const Package &p : std::as_const(m_packages)) {
        m_paused.insert(p.id);
        stopHost(p.id);
    }
    saveFolders();
    emit changed();
}

void NativeAddons::pause(const QString &id)
{
    if (!m_packages.contains(id) || m_paused.contains(id))
        return;
    m_paused.insert(id);
    stopHost(id);
    saveFolders();
    emit changed();
    emit refreshed(urlOf(id));
}

void NativeAddons::resume(const QString &id)
{
    const QStringList ids = id.isEmpty() ? QStringList(m_paused.begin(), m_paused.end()) : QStringList{id};
    bool any = false;
    for (const QString &one : ids)
        any |= m_paused.remove(one);
    if (!any)
        return;
    saveFolders();
    emit changed();
    // (what they offer, asked for again)
    for (const QString &one : ids)
        if (m_packages.contains(one))
            emit refreshed(urlOf(one));
}

void NativeAddons::reload(const QString &id)
{
    const auto it = m_packages.constFind(id);
    if (it == m_packages.constEnd())
        return;
    if (it->folder) {
        QString error;
        Package p = read(it->root, &error);
        if (p.id != id) {
            emit logged();
            m_log.append(QVariantMap{{QStringLiteral("id"), id}, {QStringLiteral("line"), error.isEmpty() ? QStringLiteral("its id changed") : error},
                                     {QStringLiteral("error"), true}, {QStringLiteral("time"), QDateTime::currentDateTime()}});
            return;
        }
        p.folder = true;
        m_packages.insert(id, p);
    }
    stopHost(id);
    emit changed();
    emit refreshed(urlOf(id));
}

void NativeAddons::setTmdbKey(const QString &key)
{
    if (m_tmdbKey == key.trimmed())
        return;
    m_tmdbKey = key.trimmed();
    QStringList asked;
    for (const Package &p : std::as_const(m_packages))
        for (const QJsonValue &v : p.manifest.value(QStringLiteral("settings")).toArray())
            if (p.builtIn && v.toObject().value(QStringLiteral("type")).toString() == u"tmdb" && !asked.contains(p.id))
                asked << p.id;
    for (const QString &id : std::as_const(asked))
        if (NativeHost *host = m_hosts.value(id).host) {
            const QVariantMap values = settingsOf(id);
            QMetaObject::invokeMethod(host, [host, values] { host->setSettings(values); }, Qt::QueuedConnection);
        }
    emit changed();
    for (const QString &id : std::as_const(asked))
        emit refreshed(urlOf(id));
}

void NativeAddons::setSetting(const QString &id, const QString &key, const QVariant &value)
{
    if (!m_packages.contains(id))
        return;
    QVariantMap values = settingsOf(id);
    if (values.value(key) == value)
        return;
    values.insert(key, value);
    saveSettings(id, values);
    if (NativeHost *host = m_hosts.value(id).host)
        QMetaObject::invokeMethod(host, [host, values] { host->setSettings(values); }, Qt::QueuedConnection);
    emit changed();
    emit refreshed(urlOf(id));
}

QJsonObject NativeAddons::fileSetting(const QString &id, const QString &key) const
{
    for (const QJsonValue &v : m_packages.value(id).manifest.value(QStringLiteral("settings")).toArray())
        if (v.toObject().value(QStringLiteral("key")).toString() == key && v.toObject().value(QStringLiteral("type")).toString() == u"file")
            return v.toObject();
    return {};
}

QString NativeAddons::chooseFile(const QString &id, const QString &key)
{
    const QJsonObject s = fileSetting(id, key);
    if (s.isEmpty())
        return {};
    QStringList patterns;
    for (const QJsonValue &e : s.value(QStringLiteral("accept")).toArray())
        patterns << QStringLiteral("*.") + e.toString();
    QString filter = tr("All files (*)");
    if (!patterns.isEmpty())
        filter = QStringLiteral("%1 (%2);;").arg(text(s.value(QStringLiteral("title"))), patterns.join(QLatin1Char(' '))) + filter;
    const QString path = QFileDialog::getOpenFileName(nullptr, text(s.value(QStringLiteral("title"))),
        QStandardPaths::writableLocation(QStandardPaths::DownloadLocation), filter);
    if (path.isEmpty())
        return {};
    // (a copy of it, in its own folder: the add-on never learns where it was)
    QFile in(path);
    if (!in.open(QIODevice::ReadOnly))
        return tr("This file could not be read.");
    if (in.size() > kFileLimit)
        return tr("This file is larger than %1 MB.").arg(kFileLimit / (1024 * 1024));
    QDir().mkpath(dataDir(id) + QStringLiteral("/files"));
    QSaveFile out(dataDir(id) + QStringLiteral("/files/") + key);
    if (!out.open(QIODevice::WriteOnly) || out.write(in.readAll()) < 0 || !out.commit())
        return tr("This file could not be kept.");
    setSetting(id, key, QVariantMap{{QStringLiteral("name"), QFileInfo(path).fileName().left(200)},
                                    {QStringLiteral("size"), in.size()},
                                    {QStringLiteral("at"), QDateTime::currentMSecsSinceEpoch()}});
    return {};
}

void NativeAddons::removeFile(const QString &id, const QString &key)
{
    if (fileSetting(id, key).isEmpty())
        return;
    QFile::remove(dataDir(id) + QStringLiteral("/files/") + key);
    QVariantMap values = settingsOf(id);
    if (!values.contains(key))
        return;
    values.remove(key);
    saveSettings(id, values);
    if (NativeHost *host = m_hosts.value(id).host)
        QMetaObject::invokeMethod(host, [host, values] { host->setSettings(values); }, Qt::QueuedConnection);
    emit changed();
    emit refreshed(urlOf(id));
}

void NativeAddons::forget(const QString &url)
{
    if (!isNative(url))
        return;
    // (only a package's: its id was checked when it was read)
    const QString id = idOf(url);
    if (id.isEmpty() || !m_packages.contains(id))
        return;
    stopHost(id);
    QDir(dataDir(id)).removeRecursively();
    emit changed();
}

NativeHost *NativeAddons::hostFor(const QString &id)
{
    if (NativeHost *host = m_hosts.value(id).host)
        return host;
    const Package &p = m_packages[id];
    NativeHost::Setup s;
    s.id = id;
    s.script = p.script;
    s.scriptName = p.scriptName;
    s.dataDir = dataDir(id);
    s.language = m_language ? m_language->current() : QStringLiteral("en");
    s.version = p.manifest.value(QStringLiteral("version")).toString();
    s.appVersion = QCoreApplication::applicationVersion();
    s.settings = settingsOf(id);
    const QJsonObject perms = p.manifest.value(QStringLiteral("permissions")).toObject();
    for (const QJsonValue &v : perms.value(QStringLiteral("network")).toArray()) {
        const QString h = v.toString().toLower();
        if (h == u"*")
            s.anyHost = true;
        else if (h.startsWith(QLatin1String("setting:")))
            s.settingHosts << v.toString().mid(8);
        else
            s.hosts << h;
    }
    s.localNetwork = perms.value(QStringLiteral("localNetwork")).toBool();
    s.browser = perms.value(QStringLiteral("browser")).toBool();
    s.name = text(p.manifest.value(QStringLiteral("name")));
    for (const QJsonValue &v : p.manifest.value(QStringLiteral("settings")).toArray())
        if (v.toObject().value(QStringLiteral("type")).toString() == u"file")
            s.fileKeys << v.toObject().value(QStringLiteral("key")).toString();

    Running r;
    r.thread = new QThread(this);
    r.thread->setObjectName(QStringLiteral("addon ") + id);
    r.host = new NativeHost(s);
    r.host->moveToThread(r.thread);
    connect(r.thread, &QThread::finished, r.host, &QObject::deleteLater);
    connect(r.thread, &QThread::finished, r.thread, &QObject::deleteLater);
    connect(r.host, &NativeHost::answered, this, &NativeAddons::answered);
    connect(r.host, &NativeHost::logged, this, [this, id](const QString &line, bool error) {
        if (error)
            qCWarning(lcNative).noquote() << id << line;
        else
            qCInfo(lcNative).noquote() << id << line;
        m_log.append(QVariantMap{{QStringLiteral("id"), id}, {QStringLiteral("line"), line}, {QStringLiteral("error"), error},
                                 {QStringLiteral("time"), QDateTime::currentDateTime()}});
        while (m_log.size() > 300)
            m_log.removeFirst();
        emit logged();
    });
    r.thread->start(QThread::LowPriority);
    QMetaObject::invokeMethod(r.host, &NativeHost::start, Qt::QueuedConnection);
    m_hosts.insert(id, r);
    return r.host;
}

void NativeAddons::stopHost(const QString &id)
{
    const Running r = m_hosts.take(id);
    if (!r.thread)
        return;
    // (a script running away: stopped first, or the thread never ends)
    r.host->interrupt();
    r.thread->quit();
    // the answers it still owed
    for (auto it = m_replies.begin(); it != m_replies.end();) {
        if (m_resources.value(it.key()).section(QLatin1Char('|'), 0, 0) == id) {
            it.value()(503, errorBody(QStringLiteral("stopped")));
            m_resources.remove(it.key());
            m_manifests.remove(it.key());
            it = m_replies.erase(it);
        } else {
            ++it;
        }
    }
}

void NativeAddons::watch()
{
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    for (const Running &r : std::as_const(m_hosts)) {
        const qint64 since = r.host->busySince();
        if (since > 0 && now - since > kRunMs)
            r.host->interrupt();
    }
}

bool NativeAddons::answer(const QString &url, const std::function<void(int, const QByteArray &)> &reply)
{
    const QUrl u(url);
    const QString host = u.host();
    if (!host.endsWith(kSuffix))
        return false;
    const QString id = host.chopped(kSuffix.size());
    // (the packages are the GUI thread's)
    if (QThread::currentThread() != thread())
        QMetaObject::invokeMethod(this, [this, id, u, reply] { dispatch(id, u, reply); }, Qt::QueuedConnection);
    else
        dispatch(id, u, reply);
    return true;
}

void NativeAddons::dispatch(const QString &id, const QUrl &url, const std::function<void(int, const QByteArray &)> &reply)
{
    const auto it = m_packages.constFind(id);
    if (it == m_packages.constEnd()) {
        reply(404, errorBody(QStringLiteral("no such add-on")));
        return;
    }
    const Package &p = *it;
    const QString path = url.path(QUrl::FullyDecoded);
    // its pictures, from its own folder
    if (path.startsWith(QLatin1String("/assets/"))) {
        const QString file = QDir::cleanPath(path.mid(8));
        if (file.startsWith(QLatin1String("..")) || file.startsWith(QLatin1Char('/'))) {
            reply(404, {});
            return;
        }
        QFile f(p.root + QLatin1Char('/') + file);
        if (!f.open(QIODevice::ReadOnly) || f.size() > 4 * 1024 * 1024) {
            reply(404, {});
            return;
        }
        reply(200, f.readAll());
        return;
    }
    // paused: what it is, without anything to offer; its script not started
    if (m_paused.contains(id)) {
        if (path == u"/manifest.json") {
            QJsonObject m = manifestFor(p);
            m.insert(QStringLiteral("catalogs"), QJsonArray());
            m.insert(QStringLiteral("resources"), QJsonArray());
            reply(200, json(m));
        } else {
            reply(503, errorBody(QStringLiteral("paused (safe mode)")));
        }
        return;
    }
    const int serial = ++m_serial;
    QString resource;
    QJsonObject args;
    if (path == u"/manifest.json") {
        resource = QStringLiteral("manifest");
        const QJsonObject m = manifestFor(p);
        m_manifests.insert(serial, m);
        args = m;
    } else {
        // /<resource>/<type>/<id>[/<extra>].json
        // (still encoded: a "/" or an "&" can be in a value)
        QString rest = url.path(QUrl::FullyEncoded).mid(1);
        if (!rest.endsWith(QLatin1String(".json"))) {
            reply(404, {});
            return;
        }
        rest.chop(5);
        const QStringList parts = rest.split(QLatin1Char('/'));
        // (/link/<address>.json: only that, slashes and all)
        const bool link = parts.at(0) == u"link";
        if (link ? parts.size() < 2 : parts.size() < 3 || parts.size() > 4) {
            reply(404, {});
            return;
        }
        resource = parts.at(0);
        bool offered = false;
        for (const QJsonValue &r : p.manifest.value(QStringLiteral("resources")).toArray())
            offered |= (r.isObject() ? r.toObject().value(QStringLiteral("name")).toString() : r.toString()) == resource;
        if (!offered) {
            reply(404, {});
            return;
        }
        const auto decoded = [](const QString &s) { return QUrl::fromPercentEncoding(s.toUtf8()); };
        if (link) {
            const QString raw = url.path(QUrl::FullyEncoded).mid(6).chopped(5);
            args.insert(QStringLiteral("url"), decoded(raw));
        } else {
            args.insert(QStringLiteral("type"), decoded(parts.at(1)));
            args.insert(QStringLiteral("id"), decoded(parts.at(2)));
        }
        QJsonObject extra;
        if (parts.size() == 4) {
            for (const QString &pair : parts.at(3).split(QLatin1Char('&'), Qt::SkipEmptyParts)) {
                const QString key = decoded(pair.section(QLatin1Char('='), 0, 0));
                const QString value = decoded(pair.section(QLatin1Char('='), 1));
                if (key == u"skip") {
                    extra.insert(key, value.toInt());
                } else if (extra.contains(key)) {
                    // (a key again: several values, as a list)
                    QJsonArray list = extra.value(key).isArray() ? extra.value(key).toArray() : QJsonArray{extra.value(key)};
                    list.append(value);
                    extra.insert(key, list);
                } else {
                    extra.insert(key, value);
                }
            }
        }
        if (!link)
            args.insert(QStringLiteral("extra"), extra);
    }
    m_replies.insert(serial, reply);
    m_resources.insert(serial, id + QLatin1Char('|') + resource);
    NativeHost *host = hostFor(id);
    const QString argsJson = QString::fromUtf8(json(args));
    QMetaObject::invokeMethod(host, [host, serial, resource, argsJson] { host->call(serial, resource, argsJson); },
                              Qt::QueuedConnection);
}

int NativeAddons::ask(const QString &url, const QString &resource, const QJsonObject &args)
{
    const int serial = ++m_serial;
    const QString id = idOf(url);
    const auto it = m_packages.constFind(id);
    const bool page = resource == u"page";
    // (said after the caller has its number)
    const auto fail = [this, serial, page](const QString &error) {
        QMetaObject::invokeMethod(this, [this, serial, page, error] {
            if (page)
                emit pageReady(serial, {}, error);
            else
                emit actionDone(serial, {}, error);
        }, Qt::QueuedConnection);
    };
    if (id.isEmpty() || it == m_packages.constEnd() || !it->manifest.value(QStringLiteral("tab")).isObject()) {
        fail(tr("This add-on has no tab of its own."));
        return serial;
    }
    if (m_paused.contains(id)) {
        fail(tr("This add-on is paused. Turn it back on in Add-ons."));
        return serial;
    }
    m_replies.insert(serial, [this, serial, page, id](int status, const QByteArray &body) {
        Cleaner clean{id, [this, id](const QString &host) { return mayReachHome(id, host); }};
        const QJsonDocument doc = QJsonDocument::fromJson(body);
        if (status != 200 || !doc.isObject()) {
            const QString error = status == 504 ? QCoreApplication::translate("Addons", "The add-on took too long to answer.")
                                                : QCoreApplication::translate("Addons", "The add-on ran into a problem.");
            if (page)
                emit pageReady(serial, {}, error);
            else
                emit actionDone(serial, {}, error);
            return;
        }
        if (page)
            emit pageReady(serial, clean.page(doc.object()).toVariantMap(), {});
        else
            emit actionDone(serial, clean.result(doc.object()).toVariantMap(), {});
    });
    m_resources.insert(serial, id + QLatin1Char('|') + resource);
    NativeHost *host = hostFor(id);
    QJsonObject a = args;
    a.insert(QStringLiteral("language"), m_language ? m_language->current() : QStringLiteral("en"));
    const QString argsJson = QString::fromUtf8(json(a));
    QMetaObject::invokeMethod(host, [host, serial, resource, argsJson] { host->call(serial, resource, argsJson); },
                              Qt::QueuedConnection);
    return serial;
}

int NativeAddons::page(const QString &url, const QString &path, const QVariantMap &args)
{
    return ask(url, QStringLiteral("page"), {{QStringLiteral("path"), path.left(300)},
                                             {QStringLiteral("args"), QJsonObject::fromVariantMap(args)}});
}

int NativeAddons::action(const QString &url, const QString &name, const QVariantMap &args)
{
    return ask(url, QStringLiteral("action"), {{QStringLiteral("name"), name.left(60)},
                                               {QStringLiteral("args"), QJsonObject::fromVariantMap(args)}});
}

void NativeAddons::answered(int serial, int status, const QByteArray &body)
{
    const auto reply = m_replies.take(serial);
    const QString asked = m_resources.take(serial);
    const QString id = asked.section(QLatin1Char('|'), 0, 0);
    const QString resource = asked.section(QLatin1Char('|'), 1);
    const QJsonObject manifest = m_manifests.take(serial);
    if (!reply)
        return;
    // (its tab's: made safe as they are read)
    if (resource == u"page" || resource == u"action") {
        reply(status, body);
        return;
    }
    if (resource == u"manifest") {
        // its own words for its manifest, if it has them: only its catalogs
        QJsonObject m = manifest;
        if (status == 200) {
            const QJsonObject own = QJsonDocument::fromJson(body).object();
            if (own.value(QStringLiteral("catalogs")).isArray())
                m.insert(QStringLiteral("catalogs"), own.value(QStringLiteral("catalogs")));
        }
        reply(200, json(m));
        return;
    }
    if (status != 200) {
        reply(status, body);
        return;
    }
    reply(200, safe(resource, body, [this, id](const QString &host) { return mayReachHome(id, host); }));
}

// an address at home it may have ARIS reach for it (a picture, a link): it
// asked for the home network, or the user gave it that address
bool NativeAddons::mayReachHome(const QString &id, const QString &host) const
{
    const auto it = m_packages.constFind(id);
    if (it == m_packages.constEnd())
        return false;
    const QJsonObject perms = it->manifest.value(QStringLiteral("permissions")).toObject();
    if (perms.value(QStringLiteral("localNetwork")).toBool())
        return true;
    const QVariantMap values = settingsOf(id);
    for (const QJsonValue &v : perms.value(QStringLiteral("network")).toArray()) {
        const QString h = v.toString();
        if (h.startsWith(QLatin1String("setting:"))
            && QUrl(values.value(h.mid(8)).toString().trimmed()).host().compare(host, Qt::CaseInsensitive) == 0)
            return true;
    }
    return false;
}

// what it answers, with only what may come from it: links to the web (or a
// torrent's hash), pages opened in the browser over https, headers without
// line breaks
QByteArray NativeAddons::safe(const QString &resource, const QByteArray &body, const std::function<bool(const QString &)> &homeOk)
{
    QJsonObject o = QJsonDocument::fromJson(body).object();
    static const QRegularExpression web(QStringLiteral("^https?://"), QRegularExpression::CaseInsensitiveOption);
    // (an address at home only where it may: no picture or link of its makes
    // ARIS knock at the router)
    const auto reachable = [&homeOk](const QString &url) {
        const QString host = QUrl(url).host();
        return !isPrivate(host) || (homeOk && homeOk(host));
    };
    const auto pictures = [&reachable](QJsonObject m) {
        for (const QString k : {QStringLiteral("poster"), QStringLiteral("background"), QStringLiteral("logo")})
            if (m.contains(k) && !reachable(m.value(k).toString()))
                m.remove(k);
        return m;
    };
    if (resource == u"catalog") {
        QJsonArray kept;
        for (const QJsonValue &v : o.value(QStringLiteral("metas")).toArray())
            kept.append(pictures(v.toObject()));
        o.insert(QStringLiteral("metas"), kept);
    } else if (resource == u"meta" && o.value(QStringLiteral("meta")).isObject()) {
        o.insert(QStringLiteral("meta"), pictures(o.value(QStringLiteral("meta")).toObject()));
    }
    static const QRegularExpression hash(QStringLiteral("^[0-9a-fA-F]{40}$"));
    static const QRegularExpression youtube(QStringLiteral("^[A-Za-z0-9_-]{11}$"));
    if (resource == u"stream") {
        QJsonArray kept;
        for (const QJsonValue &v : o.value(QStringLiteral("streams")).toArray()) {
            QJsonObject s = v.toObject();
            const QString url = s.value(QStringLiteral("url")).toString();
            const bool ok = (!url.isEmpty() && web.match(url).hasMatch() && reachable(url))
                            || hash.match(s.value(QStringLiteral("infoHash")).toString()).hasMatch()
                            || youtube.match(s.value(QStringLiteral("ytId")).toString()).hasMatch()
                            || s.value(QStringLiteral("externalUrl")).toString().startsWith(QLatin1String("https://"));
            if (!ok)
                continue;
            if (!url.isEmpty() && (!web.match(url).hasMatch() || !reachable(url)))
                s.remove(QStringLiteral("url"));
            if (!s.value(QStringLiteral("externalUrl")).toString().startsWith(QLatin1String("https://")))
                s.remove(QStringLiteral("externalUrl"));
            // protected video: its system, its licence server (https, never
            // at home unless it may), the headers for it, how it is decoded
            if (s.contains(QStringLiteral("drm"))) {
                const QJsonObject d = s.value(QStringLiteral("drm")).toObject();
                const QString system = d.value(QStringLiteral("system")).toString(QStringLiteral("playready")).toLower();
                const QString licence = d.value(QStringLiteral("licenseUrl")).toString();
                static const QStringList robust{QString(), QStringLiteral("2000"), QStringLiteral("3000"), QStringLiteral("SW_SECURE_CRYPTO"),
                                                QStringLiteral("SW_SECURE_DECODE"), QStringLiteral("HW_SECURE_CRYPTO"),
                                                QStringLiteral("HW_SECURE_DECODE"), QStringLiteral("HW_SECURE_ALL")};
                const QString robustness = d.value(QStringLiteral("robustness")).toString();
                // (FairPlay: its service's certificate, how its request is sent)
                const bool fairplay = system == u"fairplay";
                const QString certificate = d.value(QStringLiteral("certificateUrl")).toString();
                const QString shape = d.value(QStringLiteral("request")).toString();
                if (fairplay && (!certificate.startsWith(QLatin1String("https://"), Qt::CaseInsensitive) || !reachable(certificate)
                                 || (!shape.isEmpty() && shape != u"form" && shape != u"json")))
                    continue;
                if ((system != u"playready" && system != u"widevine" && !fairplay) || !licence.startsWith(QLatin1String("https://"), Qt::CaseInsensitive)
                    || !reachable(licence) || s.value(QStringLiteral("url")).toString().isEmpty() || !robust.contains(robustness))
                    continue; // (it would not play)
                QJsonObject headers;
                const QJsonObject asked = d.value(QStringLiteral("headers")).toObject();
                for (auto it = asked.constBegin(); it != asked.constEnd() && headers.size() < 16; ++it) {
                    QString value = it.value().toString();
                    if (it.key().isEmpty() || it.key().size() > 64 || it.key().contains(QLatin1Char('\n')) || it.key().contains(QLatin1Char('\r'))
                        || it.key().contains(QLatin1Char(':')) || value.size() > 8192)
                        continue;
                    value.remove(QLatin1Char('\r')).remove(QLatin1Char('\n'));
                    headers.insert(it.key(), value);
                }
                QJsonObject drm{{QStringLiteral("system"), system}, {QStringLiteral("licenseUrl"), licence},
                                {QStringLiteral("headers"), headers}, {QStringLiteral("robustness"), robustness}};
                if (fairplay) {
                    drm.insert(QStringLiteral("certificateUrl"), certificate);
                    drm.insert(QStringLiteral("request"), shape);
                    drm.insert(QStringLiteral("contentId"), d.value(QStringLiteral("contentId")).toString().left(1024));
                }
                s.insert(QStringLiteral("drm"), drm);
            }
            QJsonObject hints = s.value(QStringLiteral("behaviorHints")).toObject();
            QJsonObject proxy = hints.value(QStringLiteral("proxyHeaders")).toObject();
            QJsonObject request;
            const QJsonObject asked = proxy.value(QStringLiteral("request")).toObject();
            for (auto it = asked.constBegin(); it != asked.constEnd(); ++it) {
                QString value = it.value().toString();
                if (it.key().contains(QLatin1Char('\n')) || it.key().contains(QLatin1Char('\r')) || it.key().contains(QLatin1Char(':')))
                    continue;
                value.remove(QLatin1Char('\r')).remove(QLatin1Char('\n'));
                request.insert(it.key(), value);
            }
            if (!request.isEmpty()) {
                proxy = QJsonObject{{QStringLiteral("request"), request}};
                hints.insert(QStringLiteral("proxyHeaders"), proxy);
            } else {
                hints.remove(QStringLiteral("proxyHeaders"));
            }
            s.insert(QStringLiteral("behaviorHints"), hints);
            kept.append(s);
        }
        o.insert(QStringLiteral("streams"), kept);
    } else if (resource == u"pages") {
        // a chapter's pages: pictures on the web (at home only where it may),
        // with a few headers of its own (the site's Referer…), no line breaks
        static const QRegularExpression headerName(QStringLiteral("^[A-Za-z0-9-]{1,40}$"));
        QJsonArray kept;
        for (const QJsonValue &v : o.value(QStringLiteral("pages")).toArray()) {
            if (kept.size() >= 2000)
                break;
            QJsonObject page = v.isString() ? QJsonObject{{QStringLiteral("url"), v.toString()}} : v.toObject();
            const QString url = page.value(QStringLiteral("url")).toString();
            if (url.size() > 4000 || !web.match(url).hasMatch() || !reachable(url))
                continue;
            QJsonObject headers;
            const QJsonObject h = page.value(QStringLiteral("headers")).toObject();
            for (auto it = h.constBegin(); it != h.constEnd() && headers.size() < 8; ++it) {
                const QString value = it.value().toString();
                if (headerName.match(it.key()).hasMatch() && value.size() <= 1000 && !value.contains(QLatin1Char('\r'))
                    && !value.contains(QLatin1Char('\n')))
                    headers.insert(it.key(), value);
            }
            kept.append(QJsonObject{{QStringLiteral("url"), url}, {QStringLiteral("headers"), headers}});
        }
        o.insert(QStringLiteral("pages"), kept);
    } else if (resource == u"subtitles") {
        QJsonArray kept;
        for (const QJsonValue &v : o.value(QStringLiteral("subtitles")).toArray())
            if (web.match(v.toObject().value(QStringLiteral("url")).toString()).hasMatch()
                && reachable(v.toObject().value(QStringLiteral("url")).toString()))
                kept.append(v);
        o.insert(QStringLiteral("subtitles"), kept);
    }
    return json(o);
}

#include "nativeaddons.moc"
