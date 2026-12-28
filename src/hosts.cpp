// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "hosts.h"
#include "folders.h"
#include "http.h"

#include <QClipboard>
#include <QCollator>
#include <QGuiApplication>
#include <QLocale>
#include <QMimeData>
#include <QTextDocumentFragment>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QUrlQuery>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QPointer>
#include <QProcess>
#include <QSet>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTimer>
#include <QUrl>

#include <algorithm>
#include <condition_variable>
#include <cstring>
#include <mutex>
#include <thread>

#ifdef ARIS_MEGA
#include <nettle/aes.h>
#include <nettle/cbc.h>
#include <nettle/ctr.h>
#endif

Q_LOGGING_CATEGORY(lcHosts, "visiv.hosts")

namespace {

Hosts *g_instance = nullptr;

// ---- the helper (yt-dlp, and Deno for YouTube) -------------------------------

#if defined(Q_OS_WIN)
constexpr auto kYtdlAsset = "yt-dlp.exe";
constexpr auto kYtdlName = "yt-dlp.exe";
constexpr auto kDenoAsset = "deno-x86_64-pc-windows-msvc.zip";
constexpr auto kDenoName = "deno.exe";
constexpr int kHelperMegabytes = 68;
#elif defined(Q_OS_MACOS)
constexpr auto kYtdlAsset = "yt-dlp_macos";
constexpr auto kYtdlName = "yt-dlp";
#if defined(Q_PROCESSOR_ARM)
constexpr auto kDenoAsset = "deno-aarch64-apple-darwin.zip";
#else
constexpr auto kDenoAsset = "deno-x86_64-apple-darwin.zip";
#endif
constexpr auto kDenoName = "deno";
constexpr int kHelperMegabytes = 80;
#else
constexpr auto kYtdlAsset = "yt-dlp_linux";
constexpr auto kYtdlName = "yt-dlp";
constexpr auto kDenoAsset = "deno-x86_64-unknown-linux-gnu.zip";
constexpr auto kDenoName = "deno";
constexpr int kHelperMegabytes = 84;
#endif

QString ytdlUrl(const QString &asset)
{
    return QStringLiteral("https://github.com/yt-dlp/yt-dlp/releases/latest/download/") + asset;
}

QString denoUrl(const QString &asset)
{
    return QStringLiteral("https://github.com/denoland/deno/releases/latest/download/") + asset;
}

// a small text file of the release's (its checksums)
QByteArray fetchText(const QString &url, QString *error)
{
    QByteArray text;
    const int status = Http::fetch(url, {}, [&](const char *data, qint64 n, qint64) {
        text.append(data, n);
        return text.size() < 256 * 1024;
    }, error, 30000);
    if (status != 200) {
        if (error && error->isEmpty())
            *error = QStringLiteral("HTTP %1").arg(status);
        return {};
    }
    return text;
}

// the SHA-256 written for `name` in a list of them ("<hex>  <name>"), or the
// only one in a file of its own
QByteArray checksumFor(const QByteArray &text, const QString &name)
{
    static const QRegularExpression hex(QStringLiteral("\\b([0-9A-Fa-f]{64})\\b"));
    const QStringList lines = QString::fromUtf8(text).split(QLatin1Char('\n'));
    QString only;
    int found = 0;
    for (const QString &line : lines) {
        const auto m = hex.match(line);
        if (!m.hasMatch())
            continue;
        ++found;
        only = m.captured(1);
        const QString rest = line.mid(m.capturedEnd(1)).trimmed().remove(QLatin1Char('*'));
        if (!name.isEmpty() && rest == name)
            return m.captured(1).toLower().toLatin1();
    }
    return name.isEmpty() || found == 1 ? only.toLower().toLatin1() : QByteArray();
}

// downloaded into `path`, checked against `sha256`
bool download(const QString &url, const QString &path, const QByteArray &sha256, const std::shared_ptr<std::atomic<bool>> &cancel,
              const std::function<void(qint64)> &progress, QString *error)
{
    QFile out(path + QStringLiteral(".part"));
    if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        *error = Hosts::tr("Could not write to %1").arg(QDir::toNativeSeparators(QFileInfo(path).absolutePath()));
        return false;
    }
    QCryptographicHash sha(QCryptographicHash::Sha256);
    qint64 received = 0;
    QString fetchError;
    const int status = Http::fetch(url, {}, [&](const char *data, qint64 n, qint64) {
        if (out.write(data, n) != n)
            return false;
        sha.addData(QByteArrayView(data, n));
        received += n;
        progress(received);
        return !(cancel && cancel->load());
    }, &fetchError, 60000);
    out.close();
    if (cancel && cancel->load()) {
        out.remove();
        return false;
    }
    if (status != 200) {
        out.remove();
        *error = status ? Hosts::tr("Its server answered %1").arg(status) : Hosts::tr("No connection");
        return false;
    }
    if (sha.result().toHex() != sha256) {
        out.remove();
        *error = Hosts::tr("A file did not match its checksum");
        return false;
    }
    QFile::remove(path);
    if (!out.rename(path)) {
        out.remove();
        *error = Hosts::tr("Could not write to %1").arg(QDir::toNativeSeparators(QFileInfo(path).absolutePath()));
        return false;
    }
#ifndef Q_OS_WIN
    QFile::setPermissions(path, QFile::permissions(path) | QFileDevice::ExeOwner | QFileDevice::ExeGroup | QFileDevice::ExeOther);
#endif
    return true;
}

// a zip's files into `folder`
bool unzip(const QString &zip, const QString &folder)
{
    QDir().mkpath(folder);
    QProcess process;
#if defined(Q_OS_WIN)
    // Windows' own tar (bsdtar, which opens zip files too), without a console
    process.start(qEnvironmentVariable("SystemRoot", QStringLiteral("C:\\Windows")) + QStringLiteral("\\System32\\tar.exe"),
                  {QStringLiteral("-xf"), zip, QStringLiteral("-C"), folder});
#elif defined(Q_OS_MACOS)
    process.start(QStringLiteral("/usr/bin/ditto"), {QStringLiteral("-x"), QStringLiteral("-k"), zip, folder});
#else
    process.start(QStringLiteral("unzip"), {QStringLiteral("-o"), QStringLiteral("-q"), zip, QStringLiteral("-d"), folder});
#endif
    return process.waitForFinished(180000) && process.exitStatus() == QProcess::NormalExit && process.exitCode() == 0;
}

// yt-dlp's version (it takes a moment: run on a thread of its own)
QString versionOf(const QString &ytdl)
{
    QProcess process;
    process.start(ytdl, {QStringLiteral("--version")});
    if (!process.waitForFinished(30000))
        return {};
    return QString::fromUtf8(process.readAllStandardOutput()).trimmed().section(QLatin1Char('\n'), 0, 0);
}

QJsonObject readInfo(const QString &root)
{
    QFile f(root + QStringLiteral("/info.json"));
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(f.readAll()).object();
}

void writeInfo(const QString &root, const QJsonObject &info)
{
    QFile f(root + QStringLiteral("/info.json"));
    if (f.open(QIODevice::WriteOnly | QIODevice::Truncate))
        f.write(QJsonDocument(info).toJson());
}

// one on the computer: on PATH, or where Homebrew and the like put it (an
// app started from the Dock does not get the shell's PATH)
QString onComputer(const QString &name)
{
    QString found = QStandardPaths::findExecutable(name);
#ifndef Q_OS_WIN
    if (found.isEmpty())
        found = QStandardPaths::findExecutable(name, {QStringLiteral("/opt/homebrew/bin"), QStringLiteral("/usr/local/bin"),
                                                      QDir::homePath() + QStringLiteral("/.local/bin"),
                                                      QDir::homePath() + QStringLiteral("/.deno/bin")});
#endif
    return found;
}

// ---- MEGA -----------------------------------------------------------------------

struct MegaLink
{
    QString handle; // a file's
    QByteArray key; // its 32 bytes
    QString folder; // a folder's
    QByteArray folderKey; // its 16 bytes
    QString node; // the one file in the folder the link points at
};

QByteArray unbase64(const QString &text)
{
    return QByteArray::fromBase64(text.toLatin1(), QByteArray::Base64UrlEncoding | QByteArray::OmitTrailingEquals);
}

MegaLink parseMega(const QString &url)
{
    static const QRegularExpression patterns[] = {
        QRegularExpression(QStringLiteral("^https?://(?:www\\.)?mega(?:\\.co)?\\.nz/(?:file|embed)/([\\w-]{8})#([\\w-]{43})")),
        QRegularExpression(QStringLiteral("^https?://(?:www\\.)?mega(?:\\.co)?\\.nz/(?:embed)?#!([\\w-]{8})!([\\w-]{43})")),
        QRegularExpression(QStringLiteral("^https?://(?:www\\.)?mega(?:\\.co)?\\.nz/folder/([\\w-]{8})#([\\w-]{22})(?:/file/([\\w-]{8}))?")),
        QRegularExpression(QStringLiteral("^https?://(?:www\\.)?mega(?:\\.co)?\\.nz/#F!([\\w-]{8})!([\\w-]{22})(?:!([\\w-]{8}))?")),
    };
    MegaLink link;
    const QString u = url.trimmed();
    for (int i = 0; i < 4; ++i) {
        const auto m = patterns[i].match(u);
        if (!m.hasMatch())
            continue;
        if (i < 2) {
            link.handle = m.captured(1);
            link.key = unbase64(m.captured(2));
            if (link.key.size() != 32)
                return {};
        } else {
            link.folder = m.captured(1);
            link.folderKey = unbase64(m.captured(2));
            link.node = m.captured(3);
            if (link.folderKey.size() != 16)
                return {};
        }
        return link;
    }
    return {};
}

// what one of its files is: its name, size, keys, and where it is read from
// (its address there, once asked: it lasts some hours)
struct MegaFile
{
    QString name;
    qint64 size = 0;
    QByteArray key; // AES-128
    QByteArray nonce; // the counter's first 8 bytes
    QString handle; // a file link's
    QString node; // or a file in a folder
    QString folder;
    QString url;
};

std::mutex g_megaMutex;
QHash<QString, MegaFile> g_mega;

QString megaError(int code)
{
    switch (code) {
    case -9: return Hosts::tr("MEGA says the file is not there any more");
    case -11: return Hosts::tr("MEGA does not let it be read");
    case -16: return Hosts::tr("MEGA has taken the file down");
    case -17: return Hosts::tr("MEGA’s transfer quota is used up: try again later");
    case -18: return Hosts::tr("MEGA is busy for now: try again in a moment");
    case -1000: return Hosts::tr("no answer from MEGA");
    case -1001: return Hosts::tr("the key in the link does not fit");
    default: return Hosts::tr("MEGA answered %1").arg(code);
    }
}

std::atomic<int> g_sequence{int(QDateTime::currentSecsSinceEpoch() % 100000) * 10};

// one request to MEGA's API, blocking (a thread of its own); its error
// codes are negative numbers, -1000 for no answer
QJsonValue megaApi(const QJsonObject &request, const QString &folder, int *error)
{
    *error = 0;
    QString url = QStringLiteral("https://g.api.mega.co.nz/cs?id=%1").arg(g_sequence++);
    if (!folder.isEmpty())
        url += QStringLiteral("&n=") + folder;
    const QByteArray body = QJsonDocument(QJsonArray{request}).toJson(QJsonDocument::Compact);
    for (int attempt = 0; attempt < 5; ++attempt) {
        if (attempt)
            std::this_thread::sleep_for(std::chrono::milliseconds(400 << attempt));
        QByteArray answer;
        QString netError;
        const int status = Http::fetch(url, {QStringLiteral("Content-Type: application/json")}, [&](const char *d, qint64 n, qint64) {
            answer.append(d, n);
            return answer.size() < 64 * 1024 * 1024;
        }, &netError, 30000, QByteArrayLiteral("POST"), body);
        if (status != 200) {
            *error = status == 509 ? -17 : -1000;
            if (status == 0 || status >= 500)
                continue;
            return {};
        }
        const QJsonDocument doc = QJsonDocument::fromJson(answer);
        QJsonValue first;
        if (doc.isArray())
            first = doc.array().isEmpty() ? QJsonValue() : doc.array().first();
        else
            first = QJsonValue(answer.trimmed().toInt());
        if (first.isDouble()) {
            *error = first.toInt();
            if (*error == -3 || *error == -4) // again, or too fast
                continue;
            return {};
        }
        if (first.isObject() && first.toObject().value(QStringLiteral("e")).isDouble()) {
            *error = first.toObject().value(QStringLiteral("e")).toInt();
            return {};
        }
        *error = 0;
        return first;
    }
    return {};
}

#ifdef ARIS_MEGA
void ecbDecrypt(const QByteArray &key, QByteArray &data)
{
    aes128_ctx ctx;
    aes128_set_decrypt_key(&ctx, reinterpret_cast<const uint8_t *>(key.constData()));
    aes128_decrypt(&ctx, size_t(data.size() & ~15), reinterpret_cast<uint8_t *>(data.data()),
                   reinterpret_cast<const uint8_t *>(data.constData()));
}

// a node's attributes ("MEGA{…}", AES-CBC with no IV): its name
QString attributeName(const QString &at, const QByteArray &key)
{
    QByteArray data = unbase64(at);
    if (data.isEmpty() || data.size() % 16)
        return {};
    aes128_ctx ctx;
    aes128_set_decrypt_key(&ctx, reinterpret_cast<const uint8_t *>(key.constData()));
    uint8_t iv[16] = {};
    cbc_decrypt(&ctx, reinterpret_cast<nettle_cipher_func *>(aes128_decrypt), 16, iv, size_t(data.size()),
                reinterpret_cast<uint8_t *>(data.data()), reinterpret_cast<const uint8_t *>(data.constData()));
    if (!data.startsWith("MEGA{"))
        return {};
    data = data.mid(4);
    while (data.endsWith('\0'))
        data.chop(1);
    return QJsonDocument::fromJson(data).object().value(QStringLiteral("n")).toString();
}
#endif

// a file's 32 bytes: its AES key (the halves together) and the counter's start
void splitKey(const QByteArray &k32, QByteArray *key, QByteArray *nonce)
{
    key->resize(16);
    for (int i = 0; i < 16; ++i)
        (*key)[i] = char(k32[i] ^ k32[i + 16]);
    *nonce = k32.mid(16, 8);
}

bool playable(const QString &name)
{
    const QString kind = Folders::kindOf(QFileInfo(name).suffix().toLower());
    return kind == u"video" || kind == u"audio";
}

QString megaToken(const MegaFile &f)
{
    return QString::fromLatin1(QCryptographicHash::hash((f.handle + f.folder + f.node).toUtf8() + f.key,
                                                        QCryptographicHash::Sha1).toHex().left(16));
}

QString registerFile(const MegaFile &f)
{
    const QString token = megaToken(f);
    {
        std::lock_guard<std::mutex> lock(g_megaMutex);
        g_mega.insert(token, f);
    }
    QString name = f.name;
    name.replace(QRegularExpression(QStringLiteral("[/\\\\?#%]")), QStringLiteral("_"));
    return QStringLiteral("%1://%2/%3").arg(QLatin1String(Hosts::kMegaProtocol), token,
                                            QString::fromUtf8(QUrl::toPercentEncoding(name, " ()[]-_.,'!&+")));
}

// (a thread of its own) the link's videos, or why not
QList<MegaFile> resolveLink(const MegaLink &link, QString *why)
{
    QList<MegaFile> out;
#ifdef ARIS_MEGA
    int error = 0;
    if (!link.handle.isEmpty()) {
        const QJsonObject o = megaApi({{QStringLiteral("a"), QStringLiteral("g")}, {QStringLiteral("p"), link.handle}}, {}, &error).toObject();
        if (error) {
            *why = megaError(error);
            return {};
        }
        MegaFile f;
        f.handle = link.handle;
        splitKey(link.key, &f.key, &f.nonce);
        f.size = qint64(o.value(QStringLiteral("s")).toDouble());
        f.name = attributeName(o.value(QStringLiteral("at")).toString(), f.key);
        if (f.name.isEmpty()) {
            *why = megaError(-1001);
            return {};
        }
        out << f;
        return out;
    }
    const QJsonObject o = megaApi({{QStringLiteral("a"), QStringLiteral("f")}, {QStringLiteral("c"), 1}, {QStringLiteral("r"), 1},
                                   {QStringLiteral("ca"), 1}},
                                  link.folder, &error).toObject();
    if (error) {
        *why = megaError(error);
        return {};
    }
    bool anyKey = false;
    for (const QJsonValue &v : o.value(QStringLiteral("f")).toArray()) {
        const QJsonObject n = v.toObject();
        if (n.value(QStringLiteral("t")).toInt() != 0)
            continue; // a folder
        const QString handle = n.value(QStringLiteral("h")).toString();
        if (!link.node.isEmpty() && handle != link.node)
            continue;
        // "<owner>:<key>[/<owner>:<key>…]": the one the folder's key opens
        for (const QString &part : n.value(QStringLiteral("k")).toString().split(QLatin1Char('/'))) {
            QByteArray k = unbase64(part.section(QLatin1Char(':'), 1));
            if (k.size() != 32)
                continue;
            ecbDecrypt(link.folderKey, k);
            MegaFile f;
            splitKey(k, &f.key, &f.nonce);
            f.name = attributeName(n.value(QStringLiteral("a")).toString(), f.key);
            if (f.name.isEmpty())
                continue;
            anyKey = true;
            f.size = qint64(n.value(QStringLiteral("s")).toDouble());
            f.node = handle;
            f.folder = link.folder;
            if (playable(f.name))
                out << f;
            break;
        }
    }
    if (out.isEmpty())
        *why = anyKey ? Hosts::tr("there are no videos in it") : megaError(link.node.isEmpty() ? -1001 : -9);
    // in their names' order, numbers as numbers ("2" before "10")
    QCollator collator;
    collator.setNumericMode(true);
    collator.setCaseSensitivity(Qt::CaseInsensitive);
    std::sort(out.begin(), out.end(), [&](const MegaFile &a, const MegaFile &b) { return collator.compare(a.name, b.name) < 0; });
#else
    Q_UNUSED(link);
    *why = Hosts::tr("MEGA links do not play in this build");
#endif
    return out;
}

// (a stream's thread) where its file is read from, asked again when it is old
QString megaUrl(const QString &token, bool fresh, int *error)
{
    MegaFile f;
    {
        std::lock_guard<std::mutex> lock(g_megaMutex);
        f = g_mega.value(token);
        if (!fresh && !f.url.isEmpty())
            return f.url;
    }
    QJsonObject request{{QStringLiteral("a"), QStringLiteral("g")}, {QStringLiteral("g"), 1}, {QStringLiteral("ssl"), 2}};
    if (!f.handle.isEmpty())
        request.insert(QStringLiteral("p"), f.handle);
    else
        request.insert(QStringLiteral("n"), f.node);
    const QJsonObject o = megaApi(request, f.folder, error).toObject();
    const QString url = o.value(QStringLiteral("g")).toString();
    if (*error)
        return {};
    if (url.isEmpty()) {
        *error = -11;
        return {};
    }
    std::lock_guard<std::mutex> lock(g_megaMutex);
    g_mega[token].url = url;
    return url;
}

} // namespace

// ---- a MEGA file as mpv reads it ------------------------------------------------
// One download at a time runs ahead of where mpv reads (up to 32 MB), its
// parts decrypted as they come; a jump far from it starts another there.

struct Hosts::Stream
{
    QString token;
    MegaFile file;
    std::mutex mutex;
    std::condition_variable wake;
    QByteArray ready; // decrypted, from readyStart
    qint64 readyStart = 0;
    qint64 pos = 0; // where mpv reads
    qint64 wpos = 0; // where the download is (16-byte aligned until the end)
    quint64 generation = 0;
    bool running = false;
    bool closed = false;
    bool cancelled = false;
    bool failed = false;
    std::weak_ptr<Stream> self;
};

namespace {
constexpr qint64 kAhead = 32 * 1024 * 1024;
constexpr qint64 kNear = 2 * 1024 * 1024;

#ifdef ARIS_MEGA
void produce(const std::shared_ptr<Hosts::Stream> &s)
{
    int retries = 0;
    bool fresh = false;
    for (;;) {
        quint64 generation;
        qint64 from;
        {
            std::unique_lock<std::mutex> lock(s->mutex);
            // nothing more to fetch (the end, or it failed): until a jump elsewhere
            while (!s->closed && (s->wpos >= s->file.size || s->failed)) {
                const quint64 g = s->generation;
                s->wake.wait(lock, [&] { return s->closed || s->generation != g; });
            }
            if (s->closed) {
                s->running = false;
                return;
            }
            generation = s->generation;
            from = s->wpos;
        }
        int error = 0;
        const QString url = megaUrl(s->token, fresh, &error);
        fresh = false;
        if (url.isEmpty()) {
            qCWarning(lcHosts) << "MEGA:" << megaError(error);
            std::lock_guard<std::mutex> lock(s->mutex);
            if (generation == s->generation)
                s->failed = true;
            s->wake.notify_all();
            continue;
        }
        aes128_ctx ctx;
        aes128_set_encrypt_key(&ctx, reinterpret_cast<const uint8_t *>(s->file.key.constData()));
        uint8_t counter[16];
        std::memcpy(counter, s->file.nonce.constData(), 8);
        const quint64 block = quint64(from / 16);
        for (int i = 0; i < 8; ++i)
            counter[8 + i] = uint8_t(block >> (56 - 8 * i));
        QByteArray pending;
        QByteArray plain;
        bool stale = false;
        const auto deliver = [&](qint64 n) {
            // (its lock held)
            const qint64 at = s->wpos;
            const qint64 end = at + n;
            if (end > s->pos) {
                const qint64 skip = std::max<qint64>(0, s->pos - at);
                if (s->ready.isEmpty())
                    s->readyStart = at + skip;
                s->ready.append(plain.constData() + skip, n - skip);
            }
            s->wpos = end;
            s->wake.notify_all();
        };
        QString netError;
        const int status = Http::fetch(QStringLiteral("%1/%2-%3").arg(url).arg(from).arg(s->file.size - 1), {},
                                       [&](const char *data, qint64 n, qint64) {
            pending.append(data, n);
            const qint64 whole = pending.size() & ~qint64(15);
            if (whole == 0)
                return true;
            plain.resize(whole);
            ctr_crypt(&ctx, reinterpret_cast<nettle_cipher_func *>(aes128_encrypt), 16, counter, size_t(whole),
                      reinterpret_cast<uint8_t *>(plain.data()), reinterpret_cast<const uint8_t *>(pending.constData()));
            pending.remove(0, whole);
            std::unique_lock<std::mutex> lock(s->mutex);
            if (s->closed || s->generation != generation) {
                stale = true;
                return false;
            }
            deliver(whole);
            // far enough ahead: until mpv reads on (or jumps)
            s->wake.wait(lock, [&] {
                return s->closed || s->generation != generation || qint64(s->ready.size()) < kAhead;
            });
            stale = s->closed || s->generation != generation;
            return !stale;
        }, &netError, 30000);
        std::unique_lock<std::mutex> lock(s->mutex);
        if (s->closed || stale || s->generation != generation)
            continue;
        // the last bytes (not a whole block)
        if (!pending.isEmpty() && s->wpos + pending.size() >= s->file.size) {
            plain.resize(pending.size());
            ctr_crypt(&ctx, reinterpret_cast<nettle_cipher_func *>(aes128_encrypt), 16, counter, size_t(pending.size()),
                      reinterpret_cast<uint8_t *>(plain.data()), reinterpret_cast<const uint8_t *>(pending.constData()));
            deliver(pending.size());
        }
        if (s->wpos >= s->file.size) {
            retries = 0;
            continue;
        }
        // not all of it: again from where it got (its address asked again if
        // that is what failed), a few times
        qCWarning(lcHosts) << "MEGA: the download stopped at" << s->wpos << "of" << s->file.size << status << netError;
        if (status == 509 || ++retries > 4) {
            s->failed = true;
            s->wake.notify_all();
            continue;
        }
        fresh = status == 403 || status == 404 || status == 410;
        lock.unlock();
        std::this_thread::sleep_for(std::chrono::milliseconds(300 * retries));
    }
}
#endif
} // namespace

std::shared_ptr<Hosts::Stream> Hosts::openStream(const QString &uri)
{
    const QString token = QUrl(uri).host();
    auto s = std::make_shared<Stream>();
    {
        std::lock_guard<std::mutex> lock(g_megaMutex);
        if (!g_mega.contains(token))
            return {};
        s->file = g_mega.value(token);
    }
    s->token = token;
    s->self = s;
#ifndef ARIS_MEGA
    return {};
#else
    return s;
#endif
}

int64_t Hosts::read(Stream *s, char *buffer, uint64_t bytes)
{
#ifdef ARIS_MEGA
    std::unique_lock<std::mutex> lock(s->mutex);
    for (;;) {
        if (s->cancelled || s->closed)
            return -1;
        if (s->pos >= s->file.size)
            return 0;
        const qint64 end = s->readyStart + s->ready.size();
        if (!s->ready.isEmpty() && s->pos >= s->readyStart && s->pos < end) {
            const qint64 n = std::min<qint64>(qint64(bytes), end - s->pos);
            std::memcpy(buffer, s->ready.constData() + (s->pos - s->readyStart), size_t(n));
            s->pos += n;
            s->ready.remove(0, s->pos - s->readyStart);
            s->readyStart = s->pos;
            s->wake.notify_all();
            return n;
        }
        if (!s->running || s->pos < s->wpos || s->pos > s->wpos + kNear) {
            // the download heads elsewhere: from here instead
            ++s->generation;
            s->failed = false;
            s->ready.clear();
            s->wpos = s->pos & ~qint64(15);
            s->readyStart = s->wpos;
            if (!s->running) {
                s->running = true;
                // (the thread keeps the stream for as long as it runs)
                std::thread([self = s->self.lock()] { produce(self); }).detach();
            }
            s->wake.notify_all();
        } else {
            // just ahead of the download: it comes (what came before is not wanted)
            if (s->failed)
                return -1;
            if (!s->ready.isEmpty()) {
                s->ready.clear();
                s->readyStart = s->wpos;
                s->wake.notify_all();
            }
        }
        s->wake.wait_for(lock, std::chrono::milliseconds(250));
    }
#else
    Q_UNUSED(s);
    Q_UNUSED(buffer);
    Q_UNUSED(bytes);
    return -1;
#endif
}

int64_t Hosts::seek(Stream *s, int64_t offset)
{
    std::lock_guard<std::mutex> lock(s->mutex);
    if (offset < 0 || offset > s->file.size)
        return -1;
    s->pos = offset;
    // (what is before it is not wanted again; read() sees to the rest)
    if (offset >= s->readyStart && offset <= s->readyStart + s->ready.size()) {
        s->ready.remove(0, offset - s->readyStart);
        s->readyStart = offset;
    }
    s->wake.notify_all();
    return offset;
}

int64_t Hosts::size(Stream *s)
{
    return s->file.size;
}

void Hosts::cancel(Stream *s)
{
    std::lock_guard<std::mutex> lock(s->mutex);
    s->cancelled = true;
    s->wake.notify_all();
}

void Hosts::close(Stream *s)
{
    std::lock_guard<std::mutex> lock(s->mutex);
    s->closed = true;
    s->wake.notify_all();
}

// ---- Hosts -----------------------------------------------------------------------

Hosts::Hosts(QObject *parent)
    : QObject(parent)
{
    g_instance = this;
    findHelper();
    checkForUpdate();
}

Hosts::~Hosts()
{
    if (m_cancel)
        m_cancel->store(true);
    if (g_instance == this)
        g_instance = nullptr;
}

Hosts *Hosts::instance()
{
    return g_instance;
}

int Hosts::helperMegabytes() const
{
    return kHelperMegabytes;
}

bool Hosts::megaSupported() const
{
#ifdef ARIS_MEGA
    return true;
#else
    return false;
#endif
}

QString Hosts::root() const
{
    return QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + QStringLiteral("/hosts");
}

// ARIS's own copy, else one on the computer
void Hosts::findHelper()
{
    const QString base = root();
    const QJsonObject info = readInfo(base);
    m_ytdl.clear();
    m_deno.clear();
    m_version.clear();
    if (QFile::exists(base + QStringLiteral("/ready")) && QFile::exists(base + QLatin1Char('/') + QLatin1String(kYtdlName))) {
        m_ytdl = base + QLatin1Char('/') + QLatin1String(kYtdlName);
        m_version = info.value(QStringLiteral("version")).toString();
        const QString deno = base + QStringLiteral("/deno/") + QLatin1String(kDenoName);
        m_deno = QFile::exists(deno) ? deno : onComputer(QStringLiteral("deno"));
        m_state = QStringLiteral("ready");
        return;
    }
    const QString found = onComputer(QStringLiteral("yt-dlp"));
    if (!found.isEmpty()) {
        m_ytdl = found;
        m_deno = onComputer(QStringLiteral("deno"));
        m_state = QStringLiteral("system");
        return;
    }
    m_state = QStringLiteral("absent");
}

void Hosts::setState(const QString &state, const QString &error)
{
    m_state = state;
    m_error = error;
    emit helperChanged();
}

void Hosts::installHelper()
{
    if (m_state == QLatin1String("installing") || m_state == QLatin1String("ready"))
        return;
    const QString base = root();
    m_cancel = std::make_shared<std::atomic<bool>>(false);
    m_progress = 0;
    emit helperProgressChanged();
    setState(QStringLiteral("installing"));
    qCInfo(lcHosts) << "yt-dlp: downloading into" << base;
    QPointer<Hosts> self(this);
    auto cancel = m_cancel;
    const auto report = [self](double progress) {
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, progress] {
            if (self && self->m_state == QLatin1String("installing")) {
                self->m_progress = progress;
                emit self->helperProgressChanged();
            }
        }, Qt::QueuedConnection);
    };
    std::thread([self, cancel, base, report] {
        QString error;
        QJsonObject info;
        const double total = kHelperMegabytes * 1024.0 * 1024.0;
        const bool ok = [&] {
            QDir(base).removeRecursively();
            if (!QDir().mkpath(base)) {
                error = tr("Could not write to %1").arg(QDir::toNativeSeparators(base));
                return false;
            }
            // yt-dlp, checked against its release's checksums
            const QByteArray sums = fetchText(ytdlUrl(QStringLiteral("SHA2-256SUMS")), &error);
            const QByteArray sha = checksumFor(sums, QLatin1String(kYtdlAsset));
            if (sha.isEmpty()) {
                if (error.isEmpty())
                    error = tr("Its checksums could not be read");
                return false;
            }
            const QString ytdl = base + QLatin1Char('/') + QLatin1String(kYtdlName);
            qint64 done = 0;
            if (!download(ytdlUrl(QLatin1String(kYtdlAsset)), ytdl, sha, cancel,
                          [&](qint64 n) { report(std::min(0.97, (done + n) / total)); }, &error))
                return false;
            done = QFileInfo(ytdl).size();
            info.insert(QStringLiteral("sha256"), QString::fromLatin1(sha));
            // Deno (YouTube), unless the computer has it: without it, the rest still plays
            if (onComputer(QStringLiteral("deno")).isEmpty()) {
                QString denoError;
                const QByteArray denoSha = checksumFor(fetchText(denoUrl(QLatin1String(kDenoAsset) + QStringLiteral(".sha256sum")), &denoError), {});
                const QString zip = base + QStringLiteral("/deno.zip");
                if (!denoSha.isEmpty()
                    && download(denoUrl(QLatin1String(kDenoAsset)), zip, denoSha, cancel,
                                [&](qint64 n) { report(std::min(0.98, (done + n) / total)); }, &denoError)
                    && unzip(zip, base + QStringLiteral("/deno"))) {
#ifndef Q_OS_WIN
                    const QString deno = base + QStringLiteral("/deno/") + QLatin1String(kDenoName);
                    QFile::setPermissions(deno, QFile::permissions(deno) | QFileDevice::ExeOwner | QFileDevice::ExeGroup | QFileDevice::ExeOther);
#endif
                } else if (!cancel->load()) {
                    qCWarning(lcHosts) << "Deno:" << (denoError.isEmpty() ? QStringLiteral("could not be unpacked") : denoError);
                }
                QFile::remove(zip);
            }
            if (cancel->load())
                return false;
            info.insert(QStringLiteral("version"), versionOf(ytdl));
            info.insert(QStringLiteral("checked"), QDateTime::currentDateTimeUtc().toString(Qt::ISODate));
            writeInfo(base, info);
            QFile ready(base + QStringLiteral("/ready"));
            return ready.open(QIODevice::WriteOnly);
        }();
        if (!ok)
            QDir(base).removeRecursively();
        if (cancel->load())
            return;
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, ok, error] {
            if (!self)
                return;
            if (ok) {
                self->m_progress = 1;
                emit self->helperProgressChanged();
                self->findHelper();
                qCInfo(lcHosts) << "yt-dlp: ready" << self->m_version << (self->m_deno.isEmpty() ? "without Deno" : "with Deno");
                self->setState(QStringLiteral("ready"));
            } else {
                qCWarning(lcHosts) << "yt-dlp:" << error;
                self->findHelper(); // (one on the computer, if any)
                if (self->m_state == QLatin1String("absent"))
                    self->setState(QStringLiteral("failed"), error);
                else
                    emit self->helperChanged();
            }
        }, Qt::QueuedConnection);
    }).detach();
}

void Hosts::cancelHelper()
{
    if (m_state != QLatin1String("installing"))
        return;
    if (m_cancel)
        m_cancel->store(true);
    findHelper();
    emit helperChanged();
}

void Hosts::removeHelper()
{
    cancelHelper();
    QDir(root()).removeRecursively();
    findHelper();
    emit helperChanged();
}

// sites change, and yt-dlp with them: its newest release, every few days,
// in the background (the one in use stays until the new one is checked)
void Hosts::checkForUpdate()
{
    if (m_state != QLatin1String("ready"))
        return;
    const QString base = root();
    const QJsonObject info = readInfo(base);
    const QDateTime checked = QDateTime::fromString(info.value(QStringLiteral("checked")).toString(), Qt::ISODate);
    if (checked.isValid() && checked.secsTo(QDateTime::currentDateTimeUtc()) < 3 * 24 * 3600)
        return;
    QPointer<Hosts> self(this);
    std::thread([self, base, info] {
        QJsonObject updated = info;
        QString error;
        const QByteArray sha = checksumFor(fetchText(ytdlUrl(QStringLiteral("SHA2-256SUMS")), &error), QLatin1String(kYtdlAsset));
        if (sha.isEmpty())
            return; // (offline: another day)
        const QString ytdl = base + QLatin1Char('/') + QLatin1String(kYtdlName);
        if (sha != info.value(QStringLiteral("sha256")).toString().toLatin1()) {
            const QString next = base + QStringLiteral("/next-") + QLatin1String(kYtdlName);
            if (!download(ytdlUrl(QLatin1String(kYtdlAsset)), next, sha, {}, [](qint64) {}, &error)) {
                qCWarning(lcHosts) << "yt-dlp: no update:" << error;
                return;
            }
            // (in use right now, it may not be replaced: then next time)
            QFile::remove(ytdl + QStringLiteral(".old"));
            if (!QFile::rename(ytdl, ytdl + QStringLiteral(".old")) || !QFile::rename(next, ytdl)) {
                QFile::rename(ytdl + QStringLiteral(".old"), ytdl);
                QFile::remove(next);
                return;
            }
            QFile::remove(ytdl + QStringLiteral(".old"));
            updated.insert(QStringLiteral("sha256"), QString::fromLatin1(sha));
            updated.insert(QStringLiteral("version"), versionOf(ytdl));
            qCInfo(lcHosts) << "yt-dlp: updated to" << updated.value(QStringLiteral("version")).toString();
        }
        updated.insert(QStringLiteral("checked"), QDateTime::currentDateTimeUtc().toString(Qt::ISODate));
        writeInfo(base, updated);
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self] {
            if (self && self->m_state == QLatin1String("ready")) {
                self->findHelper();
                emit self->helperChanged();
            }
        }, Qt::QueuedConnection);
    }).detach();
}

// ---- links ------------------------------------------------------------------------

bool Hosts::isMega(const QString &url)
{
    const MegaLink link = parseMega(url);
    return !link.handle.isEmpty() || !link.folder.isEmpty();
}

bool Hosts::isWebPage(const QString &url)
{
    const QUrl u(url.trimmed());
    if (u.scheme() != u"http" && u.scheme() != u"https")
        return false;
    const QString host = u.host().toLower();
    if (host.isEmpty() || host == u"localhost" || host.startsWith(QLatin1String("127.")) || isMega(url))
        return false;
    // a file, a playlist or a stream itself (not a page about it)
    static const QStringList media{
        QStringLiteral("mp4"), QStringLiteral("m4v"), QStringLiteral("mkv"), QStringLiteral("webm"), QStringLiteral("mov"),
        QStringLiteral("avi"), QStringLiteral("ts"), QStringLiteral("m2ts"), QStringLiteral("mpg"), QStringLiteral("mpeg"),
        QStringLiteral("wmv"), QStringLiteral("flv"), QStringLiteral("3gp"), QStringLiteral("ogv"), QStringLiteral("m3u8"),
        QStringLiteral("m3u"), QStringLiteral("mpd"), QStringLiteral("pls"), QStringLiteral("mp3"), QStringLiteral("aac"),
        QStringLiteral("m4a"), QStringLiteral("flac"), QStringLiteral("ogg"), QStringLiteral("opus"), QStringLiteral("wav"),
        QStringLiteral("srt"), QStringLiteral("vtt"), QStringLiteral("ass")};
    const QString suffix = QFileInfo(u.path()).suffix().toLower();
    return !media.contains(suffix);
}

bool Hosts::isStorefront(const QString &url)
{
    const QString host = QUrl(url.trimmed()).host().toLower();
    static const QStringList shops{
        QStringLiteral("netflix.com"), QStringLiteral("disneyplus.com"), QStringLiteral("primevideo.com"),
        QStringLiteral("hbomax.com"), QStringLiteral("max.com"), QStringLiteral("tv.apple.com"), QStringLiteral("apple.com"),
        QStringLiteral("hulu.com"), QStringLiteral("paramountplus.com"), QStringLiteral("peacocktv.com"),
        QStringLiteral("crunchyroll.com"), QStringLiteral("skyshowtime.com"), QStringLiteral("rakuten.tv"),
        QStringLiteral("mubi.com"), QStringLiteral("filmin.es"), QStringLiteral("movistarplus.es"), QStringLiteral("atresplayer.com"),
        QStringLiteral("spotify.com"), QStringLiteral("imdb.com"), QStringLiteral("themoviedb.org"), QStringLiteral("trakt.tv"),
        QStringLiteral("letterboxd.com"), QStringLiteral("rottentomatoes.com"), QStringLiteral("justwatch.com"),
        QStringLiteral("wikipedia.org")};
    if (host.contains(QLatin1String("amazon.")))
        return true;
    for (const QString &shop : shops)
        if (host == shop || host.endsWith(QLatin1Char('.') + shop))
            return true;
    return false;
}

QString Hosts::listAddress(const QString &url)
{
    const QUrl u(url.trimmed());
    if (u.scheme() != u"http" && u.scheme() != u"https")
        return {};
    const QString host = u.host().toLower();
    if (host != u"youtu.be" && host != u"youtube.com" && !host.endsWith(QLatin1String(".youtube.com")))
        return {};
    const QUrlQuery query(u);
    const QString id = query.queryItemValue(QStringLiteral("list"));
    // a mix, made up from a video: YouTube shows it only beside that video.
    // Kept as it is when it is read
    static const QRegularExpression mixed(QStringLiteral("^RD(?!CLAK)[A-Za-z0-9_-]{11,80}$"));
    if (mixed.match(id).hasMatch()) {
        static const QRegularExpression seeded(QStringLiteral("^RD(?:AMVM|MM)?([A-Za-z0-9_-]{11})$"));
        static const QRegularExpression video(QStringLiteral("^[A-Za-z0-9_-]{11}$"));
        QString from = query.queryItemValue(QStringLiteral("v"));
        if (from.isEmpty() && host == u"youtu.be")
            from = u.path().mid(1);
        if (!video.match(from).hasMatch())
            from = seeded.match(id).captured(1);
        return from.isEmpty() ? QString() : QStringLiteral("https://www.youtube.com/watch?v=%1&list=%2").arg(from, id);
    }
    static const QRegularExpression kept(QStringLiteral("^(PL|UU|FL|OLAK5uy_|RDCLAK)[A-Za-z0-9_-]{8,80}$"));
    return kept.match(id).hasMatch() ? QStringLiteral("https://www.youtube.com/playlist?list=") + id : QString();
}

bool Hosts::isMix(const QString &url)
{
    return listAddress(url).contains(QLatin1String("&list=RD"));
}

// what a copied page of YouTube has of a list: { id, seconds, words }
struct Copied { QString id; int seconds = 0; QString words; };
static QList<Copied> copiedOf(const QString &url)
{
    const QClipboard *clipboard = QGuiApplication::clipboard();
    const QMimeData *data = clipboard ? clipboard->mimeData() : nullptr;
    const QString list = QUrlQuery(QUrl(url.trimmed())).queryItemValue(QStringLiteral("list"));
    if (!data || !data->hasHtml() || list.isEmpty())
        return {};
    const QString html = data->html();
    if (html.size() > 40 * 1024 * 1024)
        return {};
    static const QRegularExpression link(QStringLiteral("<a\\s[^>]*?href=\"([^\"]+)\"[^>]*>(.*?)</a>"), QRegularExpression::DotMatchesEverythingOption);
    static const QRegularExpression tag(QStringLiteral("<[^>]*>"));
    static const QRegularExpression video(QStringLiteral("^[A-Za-z0-9_-]{11}$"));
    static const QRegularExpression time(QStringLiteral("(?:^|\\s)(?:(\\d+):)?(\\d{1,2}):(\\d{2})(?=\\s|$)"));
    QList<Copied> out;
    QHash<QString, qsizetype> at;
    for (auto it = link.globalMatch(html); it.hasNext();) {
        const QRegularExpressionMatch m = it.next();
        const QUrl u(m.captured(1).replace(QLatin1String("&amp;"), QLatin1String("&")));
        const QUrlQuery q(u);
        const QString id = q.queryItemValue(QStringLiteral("v"));
        // (its own videos, not what the page recommends beside them)
        if (q.queryItemValue(QStringLiteral("list")) != list || !video.match(id).hasMatch() || !u.host().endsWith(QLatin1String("youtube.com")))
            continue;
        if (!at.contains(id)) {
            at.insert(id, out.size());
            out.append({id});
        }
        Copied &c = out[at.value(id)];
        const QString words = QTextDocumentFragment::fromHtml(m.captured(2).replace(tag, QStringLiteral(" "))).toPlainText().simplified();
        const QRegularExpressionMatch t = time.match(words);
        if (t.hasMatch() && c.seconds == 0)
            c.seconds = t.captured(1).toInt() * 3600 + t.captured(2).toInt() * 60 + t.captured(3).toInt();
        const QString name = QString(words).remove(time).simplified();
        if (name.size() > c.words.size())
            c.words = name.left(200);
        if (out.size() >= 500)
            break;
    }
    return out;
}

int Hosts::copiedCount(const QString &url)
{
    return int(copiedOf(url).size());
}

int Hosts::readCopied(const QString &url)
{
    const int request = ++m_listRequest;
    struct Work { QList<Copied> videos; QStringList names, by; int next = 0, left = 0; };
    auto work = std::make_shared<Work>();
    work->videos = copiedOf(url);
    work->left = int(work->videos.size());
    work->names.resize(work->left);
    work->by.resize(work->left);
    if (work->left == 0) {
        QMetaObject::invokeMethod(this, [this, request] { emit listRead(request, {}, tr("What is copied has no videos of this mix")); }, Qt::QueuedConnection);
        return request;
    }
    // each one's name and channel, as YouTube gives them to who embeds it
    auto step = std::make_shared<std::function<void()>>();
    *step = [this, request, work, step] {
        if (work->next >= work->videos.size())
            return;
        const int i = work->next++;
        const QString page = QStringLiteral("https://www.youtube.com/watch?v=") + work->videos.at(i).id;
        Http::get(QStringLiteral("https://www.youtube.com/oembed?format=json&url=") + QString::fromLatin1(QUrl::toPercentEncoding(page)), {}, this,
                  [this, request, work, step, i](int status, const QByteArray &body, const QString &) {
            const QJsonObject o = status == 200 ? QJsonDocument::fromJson(body).object() : QJsonObject();
            work->names[i] = o.value(QStringLiteral("title")).toString().simplified();
            work->by[i] = o.value(QStringLiteral("author_name")).toString().simplified();
            if (--work->left > 0) {
                (*step)();
                return;
            }
            QVariantList items;
            for (qsizetype k = 0; k < work->videos.size(); ++k) {
                const Copied &c = work->videos.at(k);
                const QString name = work->names.at(k).isEmpty() ? c.words : work->names.at(k);
                items << QVariantMap{{QStringLiteral("url"), QStringLiteral("https://www.youtube.com/watch?v=") + c.id},
                                     {QStringLiteral("title"), name.isEmpty() ? c.id : name}, {QStringLiteral("by"), work->by.at(k)},
                                     {QStringLiteral("duration"), c.seconds},
                                     {QStringLiteral("art"), QStringLiteral("https://i.ytimg.com/vi/") + c.id + QStringLiteral("/mqdefault.jpg")}};
            }
            // (no source: read again, it would bring the other one's)
            const QVariantMap list{{QStringLiteral("title"), QStringLiteral("Mix - ") + items.first().toMap().value(QStringLiteral("title")).toString()},
                                   {QStringLiteral("by"), QString()}, {QStringLiteral("source"), QString()}, {QStringLiteral("items"), items},
                                   {QStringLiteral("unseen"), 0}, {QStringLiteral("own"), true}};
            *step = nullptr;
            emit listRead(request, list, QString());
        });
    };
    const auto go = *step;
    for (int i = 0; i < 6; ++i)
        go();
    return request;
}

int Hosts::readList(const QString &url)
{
    const int request = ++m_listRequest;
    const QString address = listAddress(url), ytdl = ytdlPath(), deno = denoPath();
    QPointer<Hosts> self(this);
    const QString language = QLocale::system().name().section(QLatin1Char('_'), 0, 0);
    std::thread([self, request, address, ytdl, deno, language] {
        QVariantMap list;
        QString error;
        if (address.isEmpty() || ytdl.isEmpty()) {
            error = tr("That is not a link to a YouTube playlist");
        } else {
            QStringList args{QStringLiteral("--ignore-config"), QStringLiteral("--flat-playlist"), QStringLiteral("--no-warnings"), QStringLiteral("--yes-playlist"),
                             // (a mix goes on and on)
                             QStringLiteral("--playlist-end"), address.contains(QLatin1String("/watch?")) ? QStringLiteral("100") : QStringLiteral("2000"), QStringLiteral("-J")};
            if (!deno.isEmpty())
                args << QStringLiteral("--js-runtimes") << QStringLiteral("deno:") + QDir::toNativeSeparators(deno);
            // (in the user's language: YouTube gives the names in English
            // otherwise, translated from their own)
            args << QStringLiteral("--extractor-args") << QStringLiteral("youtube:lang=") + language
                 << QStringLiteral("--extractor-args") << QStringLiteral("youtubetab:lang=") + language;
            args << QStringLiteral("--") << address;
            QProcess process;
            process.start(ytdl, args);
            const bool ended = process.waitForStarted(20000) && process.waitForFinished(150000);
            if (!ended)
                process.kill();
            const QJsonObject o = ended ? QJsonDocument::fromJson(process.readAllStandardOutput()).object() : QJsonObject();
            QVariantList items;
            int unseen = 0;
            const bool mix = address.contains(QLatin1String("/watch?"));
            QSet<QString> seen;
            static const QRegularExpression video(QStringLiteral("^[A-Za-z0-9_-]{11}$"));
            for (const QJsonValue &v : o.value(QStringLiteral("entries")).toArray()) {
                const QJsonObject e = v.toObject();
                const QString id = e.value(QStringLiteral("id")).toString(), title = e.value(QStringLiteral("title")).toString().simplified();
                if (!video.match(id).hasMatch())
                    continue;
                // (a mix comes round to the same ones)
                if (mix && seen.contains(id))
                    continue;
                seen.insert(id);
                // (gone, or only its owner's)
                if (title.isEmpty() || title == u"[Private video]" || title == u"[Deleted video]") {
                    ++unseen;
                    continue;
                }
                QString by = e.value(QStringLiteral("channel")).toString();
                if (by.isEmpty())
                    by = e.value(QStringLiteral("uploader")).toString();
                items << QVariantMap{{QStringLiteral("url"), QStringLiteral("https://www.youtube.com/watch?v=") + id},
                                     {QStringLiteral("title"), title}, {QStringLiteral("by"), by.simplified()},
                                     {QStringLiteral("duration"), e.value(QStringLiteral("duration")).toDouble()},
                                     {QStringLiteral("art"), QStringLiteral("https://i.ytimg.com/vi/") + id + QStringLiteral("/mqdefault.jpg")}};
            }
            QString by = o.value(QStringLiteral("channel")).toString();
            if (by.isEmpty())
                by = o.value(QStringLiteral("uploader")).toString();
            list = {{QStringLiteral("title"), o.value(QStringLiteral("title")).toString().simplified()}, {QStringLiteral("by"), by.simplified()},
                    {QStringLiteral("source"), address}, {QStringLiteral("items"), items}, {QStringLiteral("unseen"), unseen}};
            if (items.isEmpty()) {
                qCWarning(lcHosts) << "a list:" << (ended ? QString::fromUtf8(process.readAllStandardError()).trimmed().right(400) : process.errorString());
                error = tr("The playlist could not be read. It may be private, or empty, or YouTube did not answer");
            }
        }
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, request, list, error] {
            if (self)
                emit self->listRead(request, list, error);
        }, Qt::QueuedConnection);
    }).detach();
    return request;
}

// ---- a page's video ----------------------------------------------------------

struct Hosts::Page {
    QString key, url, format;
    QByteArray json; // (read)
    qint64 at = 0;
    int attempt = 0;
    QPointer<QProcess> process;
    QList<std::pair<QString, PageRead>> waiting;
};

QString Hosts::withoutAddresses(const QString &text)
{
    static const QRegularExpression address(QStringLiteral("(https?://[^/\\s'\"]+)[^\\s'\"]*"));
    static const QRegularExpression ip(QStringLiteral("\\b\\d{1,3}(?:\\.\\d{1,3}){3}\\b"));
    return QString(text).replace(address, QStringLiteral("\\1/…")).replace(ip, QStringLiteral("…"));
}

void Hosts::readPage(const QString &url, const QString &format, const QString &who, PageRead done)
{
    const QString address = url.startsWith(QLatin1String("ytdl://")) ? url.mid(7) : url;
    const QString key = format + QLatin1Char('\n') + address;
    if (!helperReady()) {
        if (done)
            done({}, tr("yt-dlp is not there"), true);
        return;
    }
    // (a site's addresses last some hours)
    constexpr qint64 kept = 2 * 60 * 60 * 1000;
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    m_pages.removeIf([now](const auto &it) { return !(*it)->json.isEmpty() && now - (*it)->at > kept; });
    if (const auto page = m_pages.value(key)) {
        if (page->json.isEmpty())
            page->waiting.append({who, std::move(done)});
        else if (done)
            done(page->json, {}, false);
        return;
    }
    auto page = std::make_shared<Page>();
    page->key = key;
    page->url = address;
    page->format = format;
    page->waiting.append({who, std::move(done)});
    m_pages.insert(key, page);
    startPage(page);
}

void Hosts::startPage(const std::shared_ptr<Page> &page)
{
    QStringList args{QStringLiteral("--ignore-config"), QStringLiteral("--no-warnings"), QStringLiteral("-J"), QStringLiteral("--flat-playlist"),
                     QStringLiteral("--no-playlist"), QStringLiteral("--sub-format"), QStringLiteral("ass/srt/best"),
                     QStringLiteral("--sub-langs"), QStringLiteral("all"), QStringLiteral("--write-srt"),
                     QStringLiteral("--socket-timeout"), QStringLiteral("15"), QStringLiteral("--format"), page->format};
    if (!m_deno.isEmpty())
        args << QStringLiteral("--js-runtimes") << QStringLiteral("deno:") + QDir::toNativeSeparators(m_deno);
    // YouTube turned it down ("confirm you're not a bot"): as its embedded player
    if (page->attempt > 0)
        args << QStringLiteral("--extractor-args") << QStringLiteral("youtube:player_client=web_embedded,mweb");
    args << QStringLiteral("--") << page->url;
    auto *process = new QProcess(this);
    page->process = process;
    auto *limit = new QTimer(process);
    limit->setSingleShot(true);
    connect(limit, &QTimer::timeout, process, &QProcess::kill);
    limit->start(60000);
    const auto ended = [this, page, process](bool started) {
        if (page->process != process)
            return;
        page->process.clear();
        process->deleteLater();
        const QByteArray out = started ? process->readAllStandardOutput() : QByteArray();
        const QString said = started ? QString::fromUtf8(process->readAllStandardError()).trimmed() : process->errorString();
        if (started && process->exitStatus() == QProcess::NormalExit && process->exitCode() == 0 && out.trimmed().startsWith('{')) {
            pageDone(page, out, {}, false);
            return;
        }
        qCWarning(lcHosts).noquote() << "a page:" << QUrl(page->url).host() << "attempt" << page->attempt + 1 << "exit" << process->exitCode()
                                     << withoutAddresses(said).right(500);
        const auto says = [&said](const char *words) { return said.contains(QLatin1String(words), Qt::CaseInsensitive); };
        // this video's own reasons
        if (says("Private video") || says("been removed") || says("no longer available") || says("Video unavailable") || says("account associated")) {
            pageDone(page, {}, tr("it is no longer available"), false);
            return;
        }
        if (says("your country") || says("geo restrict") || says("geo-restrict")) {
            pageDone(page, {}, tr("it is not available in your country"), false);
            return;
        }
        if (says("members-only") || says("join this channel") || says("Premium members") || says("requires payment")) {
            pageDone(page, {}, tr("it is only for the channel’s members"), false);
            return;
        }
        const bool site = QUrl(page->url).host().contains(QLatin1String("youtu"));
        if (page->attempt == 0 && site && started) {
            ++page->attempt;
            startPage(page);
            return;
        }
        if (says("confirm your age") || says("age-restricted") || says("inappropriate for some users"))
            pageDone(page, {}, tr("YouTube asks for an account to confirm the age"), false);
        else if (says("not a bot") || says("429"))
            pageDone(page, {}, tr("YouTube asks this connection to confirm it is not a robot. It usually passes after a while, or without a VPN"), true);
        else if (says("getaddrinfo") || says("timed out") || says("Unable to download") || says("connection"))
            pageDone(page, {}, tr("the website did not answer"), true);
        else
            pageDone(page, {}, tr("yt-dlp could not read it"), true);
    };
    connect(process, &QProcess::finished, this, [ended] { ended(true); });
    connect(process, &QProcess::errorOccurred, this, [ended](QProcess::ProcessError error) {
        if (error == QProcess::FailedToStart)
            ended(false);
    });
    process->start(m_ytdl, args, QIODevice::ReadOnly);
}

void Hosts::pageDone(const std::shared_ptr<Page> &page, const QByteArray &json, const QString &why, bool all)
{
    page->json = json;
    page->at = QDateTime::currentMSecsSinceEpoch();
    if (json.isEmpty())
        m_pages.remove(page->key);
    const auto waiting = std::exchange(page->waiting, {});
    for (const auto &w : waiting)
        if (w.second)
            w.second(json, why, all);
}

void Hosts::leavePage(const QString &who)
{
    const auto pages = m_pages.values();
    for (const auto &page : pages) {
        const auto before = page->waiting.size();
        page->waiting.removeIf([&who](const auto &w) { return w.first == who; });
        if (page->waiting.isEmpty() && before > 0 && page->process) {
            QProcess *process = page->process;
            page->process.clear();
            m_pages.remove(page->key);
            connect(process, &QProcess::finished, process, &QObject::deleteLater);
            process->kill();
        }
    }
}

void Hosts::forgetPage(const QString &url)
{
    m_pages.removeIf([&url](const auto &it) { return (*it)->url == url && !(*it)->json.isEmpty(); });
}

void Hosts::resolveMega(const QString &link, QObject *context, Resolved done)
{
    const MegaLink parsed = parseMega(link);
    QPointer<QObject> ctx(context);
    std::thread([parsed, ctx, done] {
        QString why;
        const QList<MegaFile> files = resolveLink(parsed, &why);
        QStringList urls, names;
        for (const MegaFile &f : files) {
            urls << registerFile(f);
            names << f.name;
        }
        if (files.isEmpty())
            qCWarning(lcHosts) << "MEGA:" << why;
        QMetaObject::invokeMethod(QCoreApplication::instance(), [ctx, done, urls, names, why] {
            if (ctx)
                done(urls, names, urls.isEmpty() ? why : QString());
        }, Qt::QueuedConnection);
    }).detach();
}
