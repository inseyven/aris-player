// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "addons.h"
#include "languages.h"
#include <QFileDialog>
#include <memory>
#include <mutex>
#include "nativeaddons.h"
#include "sampleaddon.h"
#include "http.h"
#include "hosts.h"
#include "mpvplayer.h"
#include "settings.h"
#include "torrents.h"

#include <QBuffer>
#include <QCoreApplication>
#include <QElapsedTimer>
#include <QCryptographicHash>
#include <QDate>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QImageReader>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLoggingCategory>
#include <QPointer>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStandardPaths>
#include <QTimeZone>
#include <QThreadPool>
#include <QUrl>
#include <QUrlQuery>
#include <algorithm>

#ifdef HAVE_WEBP
#include <webp/decode.h>
#endif
#include <cmath>

Q_LOGGING_CATEGORY(lcAddons, "visiv.addons")

namespace {
// (measuring, with --trace: what takes the interface's time)
struct Spent
{
    explicit Spent(const char *w) : what(w) { if (on()) clock.start(); }
    ~Spent() { if (on() && clock.nsecsElapsed() > 1500000) qWarning("trace %s %.1f ms", what, clock.nsecsElapsed() / 1e6); }
    static bool on() { static const bool yes = qEnvironmentVariableIsSet("VISIV_TRACE") || QCoreApplication::arguments().contains(QStringLiteral("--trace")); return yes; }
    const char *what;
    QElapsedTimer clock;
};


QString dataFile(const QString &name)
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(dir);
    return dir + QLatin1Char('/') + name;
}

QStringList strings(const QJsonValue &v)
{
    QStringList out;
    if (v.isArray()) {
        for (const QJsonValue &x : v.toArray())
            if (x.isString())
                out << x.toString();
    } else if (v.isString() && !v.toString().isEmpty()) {
        out << v.toString();
    }
    return out;
}

// as the add-ons' own clients encode an id or a value in a path
QString encode(const QString &text)
{
    return QString::fromLatin1(QUrl::toPercentEncoding(text, "-_.!~*'()"));
}

QJsonObject parse(const QByteArray &body, QString *error)
{
    QJsonParseError e{};
    const QJsonDocument doc = QJsonDocument::fromJson(body, &e);
    if (e.error != QJsonParseError::NoError || !doc.isObject()) {
        *error = QCoreApplication::translate("Addons", "The answer is not what an add-on sends.");
        return {};
    }
    return doc.object();
}

// an add-on's address for the log: its server and what was asked, not its
// setup (add-ons set up with a key carry it in their path)
QString redact(const QString &url)
{
    const QUrl u(url);
    const QStringList parts = u.path().split(QLatin1Char('/'), Qt::SkipEmptyParts);
    return u.scheme() + QStringLiteral("://") + u.host() + QStringLiteral("/…/") + parts.mid(qMax(0, int(parts.size()) - 3)).join(QLatin1Char('/'));
}

// the add-ons' words without their pictographs (emoji): the app's fonts have
// none (and a missing one makes the system look for another, which is slow and,
// in some setups, fails), and what they stand for is shown in its own way (the
// size, the seeds…). Flags become their country's letters.
QString plain(const QString &text);
// the same for prose, its paragraphs kept
QString plainText(const QString &text)
{
    QStringList paragraphs;
    for (const QString &p : text.split(QLatin1Char('\n')))
        paragraphs << plain(p);
    return paragraphs.join(QLatin1Char('\n')).trimmed();
}

QString plain(const QString &text)
{
    QString s = text;
    static const QRegularExpression counted(QStringLiteral("(\\x{1F464}|\\x{1F465})\\s*\\d+|\\x{1F4BE}\\s*[\\d.,]+\\s*[KMGT]i?B"),
                                            QRegularExpression::CaseInsensitiveOption);
    s.remove(counted); // "👤 120", "💾 2.1 GB": in the facts already
    QString out;
    out.reserve(s.size());
    const QList<uint> cps = s.toUcs4();
    for (qsizetype i = 0; i < cps.size(); ++i) {
        const uint c = cps.at(i);
        if (c >= 0x1F1E6 && c <= 0x1F1FF) {
            out += QChar(char16_t(u'A' + (c - 0x1F1E6)));
            if (i + 1 < cps.size() && cps.at(i + 1) >= 0x1F1E6 && cps.at(i + 1) <= 0x1F1FF) {
                out += QChar(char16_t(u'A' + (cps.at(i + 1) - 0x1F1E6)));
                ++i;
            }
            out += QLatin1Char(' ');
            continue;
        }
        const bool pictograph = (c >= 0x1F000 && c <= 0x1FAFF) || (c >= 0x2600 && c <= 0x27BF && c != 0x2605 && c != 0x2606)
                                || (c >= 0x2B00 && c <= 0x2BFF) || (c >= 0x2300 && c <= 0x23FF) || (c >= 0xE0000 && c <= 0xE007F)
                                || c == 0xFE0F || c == 0xFE0E || c == 0x200D || c == 0x20E3;
        if (pictograph) {
            out += QLatin1Char(' ');
            continue;
        }
        const char32_t ch = c;
        out += QString::fromUcs4(&ch, 1);
    }
    // what is left of "[TORRENT🧲]", "( )" or "| |"
    static const QRegularExpression inner(QStringLiteral("([\\[(])\\s+|\\s+([\\])])"));
    out.replace(inner, QStringLiteral("\\1\\2"));
    static const QRegularExpression empty(QStringLiteral("\\[\\]|\\(\\)|^\\s*[|·•-]+\\s*|\\s*[|·•-]+\\s*$"));
    out.remove(empty);
    return out.simplified();
}

QString httpError(int status, const QString &error)
{
    if (status == 0)
        return QCoreApplication::translate("Addons", "No answer: %1.").arg(error);
    // (one of ARIS's own: no website said it, its script has nothing for what was asked)
    if (status == 404 && error == Http::LocalAddonError)
        return QCoreApplication::translate("Addons", "The add-on does not answer this request.");
    if (status == 404)
        return QCoreApplication::translate("Addons", "Not found there (404).");
    // one of ARIS's own (its log says more)
    if (error == Http::LocalAddonError)
        return status == 504 ? QCoreApplication::translate("Addons", "The add-on took too long to answer.")
                             : QCoreApplication::translate("Addons", "The add-on ran into a problem.");
    return QCoreApplication::translate("Addons", "The server answered %1.").arg(status);
}

// the extra arguments a catalog takes: [{name, isRequired, options}]
QJsonArray extrasOf(const QJsonObject &catalog)
{
    QJsonArray extra = catalog.value(QStringLiteral("extra")).toArray();
    if (extra.isEmpty()) { // the older way
        const QStringList supported = strings(catalog.value(QStringLiteral("extraSupported")));
        const QStringList required = strings(catalog.value(QStringLiteral("extraRequired")));
        for (const QString &name : supported) {
            QJsonObject e{{QStringLiteral("name"), name}, {QStringLiteral("isRequired"), required.contains(name)}};
            if (name == u"genre")
                e.insert(QStringLiteral("options"), catalog.value(QStringLiteral("genres")));
            extra.append(e);
        }
    }
    return extra;
}

// words an add-on gives: a string, or one for each language ({en, es…})
QString said(const QJsonValue &v)
{
    if (!v.isObject())
        return v.isDouble() ? QString::number(v.toDouble()) : v.toString();
    const QJsonObject o = v.toObject();
    const QString name = QLocale().name();
    for (const QString &key : {name, name.section(QLatin1Char('_'), 0, 0), QStringLiteral("en")})
        if (o.contains(key))
            return o.value(key).toString();
    return o.isEmpty() ? QString() : o.begin().value().toString();
}

// the choices of one of those arguments, as values or {value, title}
QVariantList choicesOf(const QJsonObject &extra, int most)
{
    QVariantList out;
    for (const QJsonValue &v : extra.value(QStringLiteral("options")).toArray()) {
        const QString value = v.isObject() ? said(v.toObject().value(QStringLiteral("value"))) : said(v);
        const QString title = v.isObject() ? plain(said(v.toObject().value(QStringLiteral("title")))).left(60) : QString();
        if (value.isEmpty() || value.size() > 120)
            continue;
        out.append(QVariantMap{{QStringLiteral("value"), value}, {QStringLiteral("title"), title.isEmpty() ? plain(value).left(60) : title}});
        if (out.size() >= most)
            break;
    }
    return out;
}

// "4K HDR10 x265 12.3 GB 👤 340" → what it says, in our words
struct Traits
{
    QString quality;
    double rank = 0; // 0 unknown
    QString hdr, audio, codec;
    double size = 0;
    int seeders = -1;
    bool cached = false;
    bool poor = false; // a camera in a cinema
};

Traits traitsOf(const QString &text)
{
    Traits t;
    static const QRegularExpression k4(QStringLiteral("\\b(2160p|4k|uhd)\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression k1440(QStringLiteral("\\b1440p\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression k1080(QStringLiteral("\\b(1080p|fhd|full ?hd)\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression k720(QStringLiteral("\\b(720p|hd ?rip)\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kSd(QStringLiteral("\\b(480p|576p|360p|sd|dvd ?rip|xvid)\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kDv(QStringLiteral("\\b(dolby ?vision|dovi|dv)\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kHdr10p(QStringLiteral("hdr10(\\+|plus)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kHdr(QStringLiteral("\\bhdr(10)?\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kAtmos(QStringLiteral("\\batmos\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kTrueHd(QStringLiteral("\\btrue ?hd\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kDtsX(QStringLiteral("\\bdts[- :]?x\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kDtsHd(QStringLiteral("\\bdts[- ]?(hd|ma)\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kCh(QStringLiteral("\\b([257])[ .]1\\b(?!\\s*(gb|gib|mb|mib))"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kHevc(QStringLiteral("\\b(hevc|x265|h\\.?265)\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kAv1(QStringLiteral("\\bav1\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kAvc(QStringLiteral("\\b(avc|x264|h\\.?264)\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kSize(QStringLiteral("(\\d+(?:[.,]\\d+)?)\\s*(gb|gib|mb|mib)\\b"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kSeeds(QStringLiteral("(?:👤|seeders?:?|seeds?:?|\\bs:)\\s*(\\d+)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kCached(QStringLiteral("(\\[(rd|ad|pm|tb|dl|ed|oc|pk)\\+\\]|⚡|\\binstant\\b|\\bcached\\b)"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression kPoor(QStringLiteral("\\b(cam|camrip|hdcam|ts|telesync|hdts|tc|telecine|scr|screener)\\b"), QRegularExpression::CaseInsensitiveOption);

    if (k4.match(text).hasMatch()) { t.quality = QStringLiteral("4K"); t.rank = 4; }
    else if (k1440.match(text).hasMatch()) { t.quality = QStringLiteral("1440p"); t.rank = 3.5; }
    else if (k1080.match(text).hasMatch()) { t.quality = QStringLiteral("1080p"); t.rank = 3; }
    else if (k720.match(text).hasMatch()) { t.quality = QStringLiteral("720p"); t.rank = 2; }
    else if (kSd.match(text).hasMatch()) { t.quality = QStringLiteral("SD"); t.rank = 1; }
    if (kDv.match(text).hasMatch()) t.hdr = QStringLiteral("Dolby Vision");
    else if (kHdr10p.match(text).hasMatch()) t.hdr = QStringLiteral("HDR10+");
    else if (kHdr.match(text).hasMatch()) t.hdr = QStringLiteral("HDR");
    if (kAtmos.match(text).hasMatch()) t.audio = QStringLiteral("Atmos");
    else if (kDtsX.match(text).hasMatch()) t.audio = QStringLiteral("DTS:X");
    else if (kTrueHd.match(text).hasMatch()) t.audio = QStringLiteral("TrueHD");
    else if (kDtsHd.match(text).hasMatch()) t.audio = QStringLiteral("DTS-HD");
    else if (const auto m = kCh.match(text); m.hasMatch()) t.audio = m.captured(1) + QStringLiteral(".1");
    if (kAv1.match(text).hasMatch()) t.codec = QStringLiteral("AV1");
    else if (kHevc.match(text).hasMatch()) t.codec = QStringLiteral("HEVC");
    else if (kAvc.match(text).hasMatch()) t.codec = QStringLiteral("H.264");
    if (const auto m = kSize.match(text); m.hasMatch()) {
        const double n = m.captured(1).replace(QLatin1Char(','), QLatin1Char('.')).toDouble();
        const QString unit = m.captured(2).toLower();
        t.size = unit.startsWith(u'g') ? n * 1024 * 1024 * 1024 : n * 1024 * 1024;
    }
    if (const auto m = kSeeds.match(text); m.hasMatch())
        t.seeders = m.captured(1).toInt();
    t.cached = kCached.match(text).hasMatch();
    t.poor = kPoor.match(text).hasMatch();
    return t;
}

QString sizeText(double bytes)
{
    if (bytes >= 1024.0 * 1024 * 1024)
        return QStringLiteral("%1 GB").arg(bytes / (1024.0 * 1024 * 1024), 0, 'f', bytes >= 10.0 * 1024 * 1024 * 1024 ? 0 : 1);
    return QStringLiteral("%1 MB").arg(std::round(bytes / (1024.0 * 1024)));
}

} // namespace

// ---- the add-ons --------------------------------------------------------------

Addons::Addons(Settings *settings, MpvPlayer *player, TorrentEngine *torrents, QObject *parent)
    : QObject(parent), m_settings(settings), m_player(player), m_torrents(torrents)
{
    // (which add-ons are NSFW follows the add-ons themselves)
    connect(this, &Addons::changed, this, &Addons::nsfwChanged);
    load();
    loadProgress();
    loadSeries();
    groupSeries();
    // (the lists worked out: forgotten before anyone hears of a change)
    for (const auto change : {&Addons::progressChanged, &Addons::seriesChanged, &Addons::calendarChanged, &Addons::changed})
        connect(this, change, this, [this] { m_lists.clear(); });
    m_saveTimer.setSingleShot(true);
    m_saveTimer.setInterval(4000);
    connect(&m_saveTimer, &QTimer::timeout, this, [this] { saveProgress(); });
    // the series followed: asked again a little after starting when it has
    // been a while, then every six hours; worked out again as things are seen
    m_seriesLater.setSingleShot(true);
    m_seriesLater.setInterval(2000);
    connect(&m_seriesLater, &QTimer::timeout, this, &Addons::computeSeries);
    connect(this, &Addons::progressChanged, &m_seriesLater, qOverload<>(&QTimer::start));
    // (the calendar: what was seen, a moment later; the series followed)
    m_calendarLater.setSingleShot(true);
    m_calendarLater.setInterval(1500);
    connect(&m_calendarLater, &QTimer::timeout, this, &Addons::calendarChanged);
    connect(this, &Addons::progressChanged, &m_calendarLater, qOverload<>(&QTimer::start));
    connect(this, &Addons::seriesChanged, this, &Addons::calendarChanged);
    m_seriesTimer.setInterval(6 * 3600 * 1000);
    connect(&m_seriesTimer, &QTimer::timeout, this, &Addons::checkSeries);
    m_seriesTimer.start();
    {
        const qint64 since = QDateTime::currentMSecsSinceEpoch() - m_seriesChecked;
        // (or the calendar not made yet: this version's first start)
        if (since > 3 * 3600 * 1000 || m_calendar.isEmpty())
            QTimer::singleShot(12000, this, &Addons::checkSeries);
    }
    connect(m_player, &MpvPlayer::metadataChanged, this, &Addons::checkCurrent);
    connect(this, &Addons::streamsReady, this, &Addons::streamsForBest);
    connect(m_player, &MpvPlayer::timeChanged, this, &Addons::noteTime);
    connect(m_player, &MpvPlayer::durationChanged, this, [this] {
        // a torrent comes back where it was left
        if (m_active && m_pendingStart > 1 && m_player->duration() > m_pendingStart) {
            m_player->seekToPosition(m_pendingStart / m_player->duration(), true);
            m_pendingStart = 0;
        }
    });
    connect(m_player, &MpvPlayer::loadFailed, this, &Addons::linkFailed);
    // protected video that did not play: the next link, or why
    connect(m_player, &MpvPlayer::protectedFailed, this, [this](const QString &url, const QString &why) {
        if (m_current.isEmpty() || url != m_expectUrl)
            return;
        const QVariantMap item = m_current;
        if (!m_fallbacks.isEmpty()) {
            qWarning().noquote() << "add-on protected link did not play:" << redact(url) << why;
            emit retrying();
            start(m_fallbacks.takeFirst().toMap(), item);
            return;
        }
        const QString provider = m_playing.value(QStringLiteral("provider")).toString();
        m_current.clear();
        emit currentChanged();
        emit playFailed(provider.isEmpty() ? tr("The protected video did not play. %1").arg(why)
                                           : tr("%1’s protected video did not play. %2").arg(provider, why));
    });
    // a series' episode played to its end, nothing after it in the queue:
    // the next one, on its own (unless the countdown was dismissed)
    connect(m_player, &MpvPlayer::finished, this, [this] {
        const QVariantMap next = nextEpisode();
        const int pos = m_player->queuePosition();
        const bool more = pos >= 0 && pos < m_player->queue().size() - 1;
        if (next.isEmpty() || more || !m_settings->autoNextEpisode()
            || m_heldFor == m_current.value(QStringLiteral("videoId")).toString())
            return;
        playNextEpisode();
    });
    connect(m_player, &MpvPlayer::fileLoaded, this, [this] { setContinuing(false); });
    connect(this, &Addons::playFailed, this, [this] { setContinuing(false); });
    m_player->setQueueInfoProvider([this](const QString &filename) { return queueInfo(filename); });
    connect(m_player, &MpvPlayer::idleChanged, this, [this] {
        if (m_player->idle() && m_active) {
            m_active = false;
            saveProgress();
        }
    });
    // what the add-ons offer may have changed since they were added
    QTimer::singleShot(4000, this, &Addons::refreshManifests);
}

Addons::~Addons()
{
    m_player->setQueueInfoProvider({});
    saveProgress();
}

QString Addons::imageUrl(const QString &url)
{
    if (url.isEmpty())
        return {};
    return QStringLiteral("image://addonimg/") + QString::fromLatin1(QUrl::toPercentEncoding(url));
}

void Addons::load()
{
    QFile f(dataFile(QStringLiteral("addons.json")));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonArray list = QJsonDocument::fromJson(f.readAll()).object().value(QStringLiteral("addons")).toArray();
    for (const QJsonValue &v : list) {
        const QJsonObject o = v.toObject();
        Addon a;
        a.url = o.value(QStringLiteral("url")).toString();
        a.base = a.url.chopped(qMin(a.url.size(), qsizetype(14))); // "/manifest.json"
        a.manifest = o.value(QStringLiteral("manifest")).toObject();
        a.enabled = o.value(QStringLiteral("enabled")).toBool(true);
        a.tab = o.value(QStringLiteral("tab")).toBool();
        a.tabColor = o.value(QStringLiteral("tabColor")).toInt(-1);
        a.stall = o.value(QStringLiteral("stall")).toString();
        a.shelves = strings(o.value(QStringLiteral("shelves")));
        if (!a.url.isEmpty() && validate(a.manifest).isEmpty())
            m_addons.append(a);
    }
}

void Addons::save() const
{
    QJsonArray list;
    for (const Addon &a : m_addons) {
        QJsonObject o{{QStringLiteral("url"), a.url}, {QStringLiteral("enabled"), a.enabled},
                      {QStringLiteral("manifest"), a.manifest}};
        if (a.tab) {
            o.insert(QStringLiteral("tab"), true);
            o.insert(QStringLiteral("tabColor"), a.tabColor);
        }
        if (!a.stall.isEmpty())
            o.insert(QStringLiteral("stall"), a.stall);
        if (!a.shelves.isEmpty())
            o.insert(QStringLiteral("shelves"), QJsonArray::fromStringList(a.shelves));
        list.append(o);
    }
    QSaveFile f(dataFile(QStringLiteral("addons.json")));
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(QJsonObject{{QStringLiteral("addons"), list}}).toJson(QJsonDocument::Indented));
        f.commit();
    }
}

void Addons::refreshManifests()
{
    for (const Addon &a : std::as_const(m_addons)) {
        const QString url = a.url;
        Http::get(url, {}, this, [this, url](int status, const QByteArray &body, const QString &) {
            if (status != 200)
                return;
            QString error;
            const QJsonObject m = parse(body, &error);
            if (!error.isEmpty() || !validate(m).isEmpty())
                return;
            // it moved: its new address, once it answers there as the same add-on
            const QString movedTo = m.value(QStringLiteral("movedTo")).toString();
            if (!movedTo.isEmpty() && movedTo.startsWith(QLatin1String("https://")) && movedTo.endsWith(QLatin1String("/manifest.json"))
                && normalize(movedTo) != url) {
                const QString to = normalize(movedTo), id = m.value(QStringLiteral("id")).toString();
                Http::get(to, {}, this, [this, url, to, id](int status, const QByteArray &body, const QString &) {
                    QString error;
                    const QJsonObject n = parse(body, &error);
                    if (status != 200 || !error.isEmpty() || n.value(QStringLiteral("id")).toString() != id || addonByUrl(to))
                        return;
                    for (Addon &x : m_addons)
                        if (x.url == url) {
                            x.url = to;
                            x.base = to.chopped(int(qstrlen("/manifest.json")));
                            x.manifest = n;
                        }
                    save();
                    changedNow();
                    emit moved(url, to);
                });
                return;
            }
            for (Addon &x : m_addons) {
                if (x.url == url && x.manifest != m) {
                    x.manifest = m;
                    save();
                    changedNow();
                }
            }
        });
    }
}

void Addons::refresh(const QString &url)
{
    const Addon *a = addonByUrl(url);
    if (!a)
        return;
    const QString base = a->base;
    for (auto it = m_catalogCache.begin(); it != m_catalogCache.end();) {
        if (it.key().startsWith(base))
            it = m_catalogCache.erase(it);
        else
            ++it;
    }
    Http::get(url, {}, this, [this, url](int status, const QByteArray &body, const QString &) {
        if (status != 200)
            return;
        QString error;
        const QJsonObject m = parse(body, &error);
        if (!error.isEmpty() || !validate(m).isEmpty())
            return;
        for (Addon &x : m_addons) {
            if (x.url == url) {
                x.manifest = m;
                save();
                changedNow();
            }
        }
    });
}

// accepts the manifest's address, the add-on's base address, or its app link
QString Addons::normalize(const QString &address)
{
    QString a = address.trimmed();
    if (a.isEmpty())
        return {};
    const qsizetype colon = a.indexOf(QStringLiteral("://"));
    if (colon < 0) {
        // no scheme: the web, unless it is this computer or the home network
        static const QRegularExpression local(QStringLiteral(
            "^(localhost|127\\.|10\\.|192\\.168\\.|172\\.(1[6-9]|2\\d|3[01])\\.|[^/:]+\\.local\\b)"));
        a.prepend(local.match(a).hasMatch() ? QStringLiteral("http://") : QStringLiteral("https://"));
    }
    else if (!a.startsWith(QLatin1String("http://"), Qt::CaseInsensitive) && !a.startsWith(QLatin1String("https://"), Qt::CaseInsensitive))
        a = QStringLiteral("https") + a.mid(colon); // an app link: the same address over the web
    QUrl url(a);
    if (!url.isValid() || url.host().isEmpty())
        return {};
    QString path = url.path();
    if (path.endsWith(QLatin1String("/configure")))
        path.chop(10);
    if (!path.endsWith(QLatin1String("/manifest.json"))) {
        while (path.endsWith(QLatin1Char('/')))
            path.chop(1);
        path += QStringLiteral("/manifest.json");
    }
    url.setPath(path, QUrl::DecodedMode);
    url.setQuery(QString());
    url.setFragment(QString());
    return url.toString(QUrl::FullyEncoded);
}

// empty: a manifest one can use
QString Addons::validate(const QJsonObject &m)
{
    if (m.value(QStringLiteral("id")).toString().isEmpty() || m.value(QStringLiteral("name")).toString().isEmpty())
        return tr("This is not an add-on (its description has no name).");
    if (m.value(QStringLiteral("resources")).toArray().isEmpty())
        return tr("This add-on offers nothing.");
    return {};
}

bool Addons::supports(const QJsonObject &m, const QString &resource, const QString &type, const QString &id)
{
    for (const QJsonValue &r : m.value(QStringLiteral("resources")).toArray()) {
        QStringList types, prefixes;
        bool named = false;
        if (r.isString()) {
            named = r.toString() == resource;
            types = strings(m.value(QStringLiteral("types")));
            prefixes = strings(m.value(QStringLiteral("idPrefixes")));
        } else if (r.isObject()) {
            const QJsonObject o = r.toObject();
            named = o.value(QStringLiteral("name")).toString() == resource;
            types = o.contains(QStringLiteral("types")) ? strings(o.value(QStringLiteral("types"))) : strings(m.value(QStringLiteral("types")));
            prefixes = o.contains(QStringLiteral("idPrefixes")) ? strings(o.value(QStringLiteral("idPrefixes")))
                                                                 : strings(m.value(QStringLiteral("idPrefixes")));
        }
        if (!named)
            continue;
        if (!type.isEmpty() && !types.isEmpty() && !types.contains(type))
            continue;
        if (!id.isEmpty() && !prefixes.isEmpty()
            && std::none_of(prefixes.cbegin(), prefixes.cend(), [&](const QString &p) { return id.startsWith(p); }))
            continue;
        return true;
    }
    return false;
}

QString Addons::resourceUrl(const Addon &addon, const QString &resource, const QString &type, const QString &id,
                            const QVariantMap &extra) const
{
    QString url = addon.base + QLatin1Char('/') + resource + QLatin1Char('/') + encode(type) + QLatin1Char('/') + encode(id);
    if (!extra.isEmpty()) {
        QStringList parts;
        for (const char *name : {"search", "genre", "skip"}) {
            const QString key = QString::fromLatin1(name);
            // (several genres, for a catalog that takes them: the key once for each)
            if (extra.value(key).typeId() == QMetaType::QStringList || extra.value(key).typeId() == QMetaType::QVariantList) {
                for (const QString &v : extra.value(key).toStringList())
                    if (!v.isEmpty())
                        parts << key + QLatin1Char('=') + encode(v);
                continue;
            }
            if (extra.contains(key) && !extra.value(key).toString().isEmpty())
                parts << key + QLatin1Char('=') + encode(extra.value(key).toString());
        }
        for (auto it = extra.cbegin(); it != extra.cend(); ++it) {
            if (it.key() == u"search" || it.key() == u"genre" || it.key() == u"skip")
                continue;
            const bool several = it.value().typeId() == QMetaType::QStringList || it.value().typeId() == QMetaType::QVariantList;
            const QStringList values = several ? it.value().toStringList() : QStringList{it.value().toString()};
            for (const QString &v : values)
                if (!v.isEmpty())
                    parts << encode(it.key()) + QLatin1Char('=') + encode(v);
        }
        if (!parts.isEmpty())
            url += QLatin1Char('/') + parts.join(QLatin1Char('&'));
    }
    return url + QStringLiteral(".json");
}

QString Addons::baseOf(const QString &url) const
{
    const Addon *a = addonByUrl(url);
    return a ? a->base : QString();
}

QJsonObject Addons::manifestOf(const QString &url) const
{
    const Addon *a = addonByUrl(url);
    return a ? a->manifest : QJsonObject();
}

QString Addons::urlOfId(const QString &id) const
{
    for (const Addon &a : m_addons)
        if (a.manifest.value(QStringLiteral("id")).toString() == id)
            return a.url;
    return {};
}

const Addons::Addon *Addons::addonByUrl(const QString &url) const
{
    for (const Addon &a : m_addons)
        if (a.url == url)
            return &a;
    return nullptr;
}

QVariantList Addons::installed() const
{
    QVariantList out;
    for (const Addon &a : m_addons) {
        const QJsonObject &m = a.manifest;
        const QJsonObject hints = m.value(QStringLiteral("behaviorHints")).toObject();
        QStringList resources;
        // (one array, kept: begin and end of two temporary copies were two
        // different arrays, which crashed as soon as one had catalogs)
        const QJsonArray catalogList = m.value(QStringLiteral("catalogs")).toArray();
        const bool hasCatalogs = std::any_of(catalogList.cbegin(), catalogList.cend(), [](const QJsonValue &c) {
            return !c.toObject().value(QStringLiteral("id")).toString().isEmpty();
        });
        for (const QJsonValue &r : m.value(QStringLiteral("resources")).toArray())
            resources << (r.isString() ? r.toString() : r.toObject().value(QStringLiteral("name")).toString());
        out.append(QVariantMap{
            {QStringLiteral("url"), a.url},
            {QStringLiteral("id"), m.value(QStringLiteral("id")).toString()},
            {QStringLiteral("name"), plain(m.value(QStringLiteral("name")).toString())},
            {QStringLiteral("description"), plain(m.value(QStringLiteral("description")).toString())},
            {QStringLiteral("logo"), imageUrl(m.value(QStringLiteral("logo")).toString())},
            {QStringLiteral("version"), m.value(QStringLiteral("version")).toString()},
            {QStringLiteral("types"), strings(m.value(QStringLiteral("types")))},
            {QStringLiteral("resources"), resources},
            {QStringLiteral("enabled"), a.enabled},
            {QStringLiteral("adult"), hints.value(QStringLiteral("adult")).toBool() || m.value(QStringLiteral("adult")).toBool()},
            {QStringLiteral("nsfw"), isNsfw(a.url)},
            {QStringLiteral("configurable"), hints.value(QStringLiteral("configurable")).toBool()},
            // ARIS's own (its settings here, not on a page of the web)
            {QStringLiteral("native"), NativeAddons::isNative(a.url)},
            // only links: it plays what another add-on lists
            {QStringLiteral("linksOnly"), !resources.contains(QStringLiteral("catalog")) && !resources.contains(QStringLiteral("meta"))},
            // films and series to browse (it can be a tab of Video)
            {QStringLiteral("hasCatalogs"), hasCatalogs},
            {QStringLiteral("tab"), a.tab},
            {QStringLiteral("tabColor"), a.tabColor},
            {QStringLiteral("stall"), a.stall},
        });
    }
    return out;
}

void Addons::changedNow()
{
    // (before it is said: QML reads again as soon as it hears, before any
    // other listener has run)
    m_catalogsValid = false;
    emit changed();
}

QVariantList Addons::catalogs() const
{
    const Spent spent("catalogs");
    // (read by every page at every change: made once per change)
    if (m_catalogsValid)
        return m_catalogsCache;
    QVariantList &out = m_catalogsCache;
    out.clear();
    m_catalogsValid = true;
    for (const Addon &a : m_addons) {
        if (!a.enabled)
            continue;
        const QString addonName = plain(a.manifest.value(QStringLiteral("name")).toString());
        QList<QJsonValue> own;
        for (const QJsonValue &v : a.manifest.value(QStringLiteral("catalogs")).toArray())
            own << v;
        if (!a.shelves.isEmpty()) {
            const auto rank = [&a](const QJsonValue &v) {
                const QJsonObject c = v.toObject();
                const qsizetype at = a.shelves.indexOf(c.value(QStringLiteral("type")).toString() + QLatin1Char('|')
                                                       + c.value(QStringLiteral("id")).toString());
                return at < 0 ? a.shelves.size() : at;
            };
            std::stable_sort(own.begin(), own.end(), [&rank](const QJsonValue &x, const QJsonValue &y) { return rank(x) < rank(y); });
        }
        for (const QJsonValue &v : std::as_const(own)) {
            const QJsonObject c = v.toObject();
            const QString type = c.value(QStringLiteral("type")).toString();
            const QString id = c.value(QStringLiteral("id")).toString();
            if (type.isEmpty() || id.isEmpty())
                continue;
            bool browsable = true, searchable = false, pageable = false;
            int genreLimit = 1;     // how many genres it takes at once
            QStringList genres;
            QString requiredGenre;
            bool genreCustom = false;   // one can write one that is not among them
            QVariantList sorts, filters;
            bool years = false;         // it can be asked for a year, or some
            QString sortDefault;
            for (const QJsonValue &e : extrasOf(c)) {
                const QJsonObject x = e.toObject();
                const QString name = x.value(QStringLiteral("name")).toString();
                const bool required = x.value(QStringLiteral("isRequired")).toBool();
                if (name == u"search")
                    searchable = true;
                if (name == u"skip")
                    pageable = true;
                if (name == u"genre") {
                    genres = strings(x.value(QStringLiteral("options")));
                    genreLimit = qMax(1, x.value(QStringLiteral("optionsLimit")).toInt(1));
                    genreCustom = x.value(QStringLiteral("custom")).toBool();
                }
                static const QRegularExpression word(QStringLiteral("^[A-Za-z][A-Za-z0-9_-]{0,39}$"));
                if (name == u"sort") {
                    // (never required: unasked, it is in the first)
                    sorts = choicesOf(x, 20);
                    sortDefault = said(x.value(QStringLiteral("default")));
                    if (std::none_of(sorts.cbegin(), sorts.cend(), [&](const QVariant &s) { return s.toMap().value(QStringLiteral("value")) == sortDefault; }))
                        sortDefault = sorts.isEmpty() ? QString() : sorts.first().toMap().value(QStringLiteral("value")).toString();
                    continue;
                }
                if (name != u"search" && name != u"skip" && name != u"genre" && word.match(name).hasMatch() && filters.size() < 6) {
                    // a filter of its own: with choices, or to write in, or both
                    const QVariantList choices = choicesOf(x, 500);
                    const bool custom = x.value(QStringLiteral("custom")).toBool();
                    if (name == u"year" && choices.isEmpty() && !custom)
                        years = true;
                    const QString title = plain(said(x.value(QStringLiteral("title")))).left(40);
                    if (custom || (!choices.isEmpty() && !title.isEmpty()))
                        filters.append(QVariantMap{{QStringLiteral("name"), name}, {QStringLiteral("title"), title.isEmpty() ? name : title},
                                                   {QStringLiteral("options"), choices}, {QStringLiteral("custom"), custom},
                                                   {QStringLiteral("limit"), std::clamp(x.value(QStringLiteral("optionsLimit")).toInt(1), 1, 20)}});
                }
                if (required) {
                    if (name == u"genre" && !genres.isEmpty())
                        requiredGenre = genres.first();
                    else
                        browsable = false; // only for searching
                }
            }
            out.append(QVariantMap{
                {QStringLiteral("key"), a.url + QLatin1Char('|') + type + QLatin1Char('|') + id},
                {QStringLiteral("addon"), addonName},
                {QStringLiteral("addonUrl"), a.url},
                {QStringLiteral("type"), type},
                {QStringLiteral("id"), id},
                {QStringLiteral("name"), plain(c.value(QStringLiteral("name")).toString(id))},
                {QStringLiteral("genres"), genres},
                {QStringLiteral("genreLimit"), genreLimit},
                {QStringLiteral("requiredGenre"), requiredGenre},
                {QStringLiteral("genreCustom"), genreCustom},
                {QStringLiteral("sorts"), sorts},
                {QStringLiteral("sortDefault"), sortDefault},
                {QStringLiteral("filters"), filters},
                {QStringLiteral("years"), years},
                {QStringLiteral("browsable"), browsable},
                {QStringLiteral("searchable"), searchable},
                {QStringLiteral("pageable"), pageable},
                {QStringLiteral("reading"), isReadingType(type)},
            });
        }
    }
    return out;
}

bool Addons::canSearch() const
{
    const QVariantList all = catalogs();
    return std::any_of(all.cbegin(), all.cend(), [](const QVariant &c) { return c.toMap().value(QStringLiteral("searchable")).toBool(); });
}

void Addons::install(const QString &address)
{
    const QString url = normalize(address);
    if (url.isEmpty()) {
        emit installFailed(tr("That is not an add-on's address."), QString());
        return;
    }
    ++m_installing;
    emit installingChanged();
    Http::get(url, {}, this, [this, url](int status, const QByteArray &body, const QString &error) {
        --m_installing;
        emit installingChanged();
        if (status != 200) {
            emit installFailed(httpError(status, error), QString());
            return;
        }
        QString why;
        const QJsonObject m = parse(body, &why);
        if (why.isEmpty())
            why = validate(m);
        if (!why.isEmpty()) {
            emit installFailed(why, QString());
            return;
        }
        const QJsonObject hints = m.value(QStringLiteral("behaviorHints")).toObject();
        const QString base = url.chopped(14);
        if (hints.value(QStringLiteral("configurationRequired")).toBool()) {
            emit installFailed(tr("“%1” has to be set up on its page first; then add the address it gives you.")
                                   .arg(m.value(QStringLiteral("name")).toString()),
                               base + QStringLiteral("/configure"));
            return;
        }
        Addon a{url, base, m, true};
        bool replaced = false;
        for (Addon &x : m_addons) {
            // the same add-on again (another setup of it, or a newer address):
            // it stays where it was (a tab, its color)
            if (x.url == url || x.manifest.value(QStringLiteral("id")) == m.value(QStringLiteral("id"))) {
                a.tab = x.tab;
                a.tabColor = x.tabColor;
                x = a;
                replaced = true;
                break;
            }
        }
        if (!replaced)
            m_addons.append(a);
        save();
        changedNow();
        emit installed(m.value(QStringLiteral("name")).toString());
    });
}

QString Addons::exportSet(bool onlyEnabled)
{
    if (m_addons.isEmpty())
        return tr("There are no add-ons to export yet.");
    int count = 0;
    for (const Addon &a : m_addons)
        count += !onlyEnabled || a.enabled ? 1 : 0;
    if (count == 0)
        return tr("None of your add-ons is turned on.");
    const QString suggested = QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation) + QLatin1Char('/')
        + tr("%1 add-ons %2").arg(QCoreApplication::applicationName(), QDate::currentDate().toString(Qt::ISODate))
        + QStringLiteral(".json");
    const QString path = QFileDialog::getSaveFileName(nullptr, tr("Export Add-ons"), suggested, tr("Add-ons (*.json)"));
    if (path.isEmpty())
        return QString();
    QJsonArray list;
    for (const Addon &a : m_addons) {
        if (onlyEnabled && !a.enabled)
            continue;
        QJsonObject o{{QStringLiteral("url"), a.url},
                      {QStringLiteral("name"), a.manifest.value(QStringLiteral("name")).toString()},
                      {QStringLiteral("enabled"), a.enabled},
                      {QStringLiteral("manifest"), a.manifest}};
        if (a.tab) {
            o.insert(QStringLiteral("tab"), true);
            o.insert(QStringLiteral("tabColor"), a.tabColor);
        }
        if (!a.stall.isEmpty())
            o.insert(QStringLiteral("stall"), a.stall);
        if (!a.shelves.isEmpty())
            o.insert(QStringLiteral("shelves"), QJsonArray::fromStringList(a.shelves));
        list.append(o);
    }
    const QJsonObject doc{{QStringLiteral("format"), QStringLiteral("visiv-addons")},
                          {QStringLiteral("version"), 1},
                          {QStringLiteral("app"), QCoreApplication::applicationName() + QLatin1Char(' ') + QCoreApplication::applicationVersion()},
                          {QStringLiteral("exported"), QDateTime::currentDateTime().toString(Qt::ISODate)},
                          {QStringLiteral("addons"), list}};
    QSaveFile f(path);
    if (!f.open(QIODevice::WriteOnly) || f.write(QJsonDocument(doc).toJson(QJsonDocument::Indented)) < 0 || !f.commit())
        return tr("The file could not be written: %1").arg(f.errorString());
    return tr("%n add-on(s) exported to %1. The file holds their addresses with any keys in them: keep it to yourself.", nullptr,
              count).arg(QFileInfo(path).fileName());
}

QString Addons::importSet()
{
    const QString path = QFileDialog::getOpenFileName(nullptr, tr("Import Add-ons"),
        QStandardPaths::writableLocation(QStandardPaths::DocumentsLocation), tr("Add-ons (*.json *.txt);;All files (*)"));
    if (path.isEmpty())
        return QString();
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return tr("The file could not be read: %1").arg(f.errorString());
    const QByteArray data = f.readAll().left(16 * 1024 * 1024);

    struct Entry { QString url; QJsonObject manifest; bool enabled = true; bool tab = false; int tabColor = -1; QString stall; QStringList shelves; };
    QList<Entry> entries;
    QJsonParseError error{};
    const QJsonDocument doc = QJsonDocument::fromJson(data, &error);
    if (error.error == QJsonParseError::NoError && (doc.isObject() || doc.isArray())) {
        // ours ({"addons": [...]}), Stremio's collection ({"addons": [{transportUrl, manifest}]}
        // or the array alone)
        const QJsonArray list = doc.isArray() ? doc.array() : doc.object().value(QStringLiteral("addons")).toArray();
        for (const QJsonValue &v : list) {
            Entry e;
            if (v.isString()) {
                e.url = v.toString();
            } else {
                const QJsonObject o = v.toObject();
                e.url = o.value(QStringLiteral("url")).toString();
                if (e.url.isEmpty())
                    e.url = o.value(QStringLiteral("transportUrl")).toString();
                e.manifest = o.value(QStringLiteral("manifest")).toObject();
                e.enabled = o.value(QStringLiteral("enabled")).toBool(true);
                e.tab = o.value(QStringLiteral("tab")).toBool();
                e.tabColor = o.value(QStringLiteral("tabColor")).toInt(-1);
                e.stall = o.value(QStringLiteral("stall")).toString();
                e.shelves = strings(o.value(QStringLiteral("shelves")));
            }
            entries << e;
        }
    } else {
        // a list of addresses
        static const QRegularExpression address(QStringLiteral("[a-z][a-z0-9+.-]*://\\S+/manifest\\.json(\\?\\S*)?"),
                                                QRegularExpression::CaseInsensitiveOption);
        auto it = address.globalMatch(QString::fromUtf8(data));
        while (it.hasNext())
            entries << Entry{it.next().captured(0)};
    }
    if (entries.isEmpty())
        return tr("There are no add-ons in that file.");

    int added = 0, already = 0, fetching = 0, skipped = 0;
    for (const Entry &e : std::as_const(entries)) {
        const QString url = normalize(e.url);
        // (Stremio's own, on its computer only)
        if (url.isEmpty() || url.contains(QLatin1String("127.0.0.1:11470")) || url.contains(QLatin1String("localhost:11470"))) {
            ++skipped;
            continue;
        }
        const QJsonValue id = e.manifest.value(QStringLiteral("id"));
        bool here = false;
        for (const Addon &x : std::as_const(m_addons))
            here = here || x.url == url || (!id.isUndefined() && x.manifest.value(QStringLiteral("id")) == id);
        if (here) {
            ++already;
            continue;
        }
        const bool setUp = !e.manifest.value(QStringLiteral("behaviorHints")).toObject().value(QStringLiteral("configurationRequired")).toBool();
        if (!e.manifest.isEmpty() && validate(e.manifest).isEmpty() && setUp) {
            Addon a{url, url.chopped(qMin(url.size(), qsizetype(14))), e.manifest, e.enabled};
            a.tab = e.tab;
            a.tabColor = e.tabColor;
            a.stall = e.stall;
            a.shelves = e.shelves;
            m_addons.append(a);
            ++added;
        } else {
            // (only its address: asked for its manifest, as when added by hand)
            install(url);
            ++fetching;
        }
    }
    if (added > 0) {
        save();
        changedNow();
    }
    QStringList said;
    if (added > 0)
        said << tr("%n added", nullptr, added);
    if (fetching > 0)
        said << tr("%n being added", nullptr, fetching);
    if (already > 0)
        said << tr("%n already here", nullptr, already);
    if (skipped > 0)
        said << tr("%n left out", nullptr, skipped);
    return said.join(QStringLiteral(" · "));
}

void Addons::remove(const QString &url)
{
    for (int i = 0; i < m_addons.size(); ++i) {
        if (m_addons.at(i).url == url) {
            m_addons.removeAt(i);
            const QFileInfo any(keptFile(url, QString()));
            for (const QFileInfo &f : any.dir().entryInfoList({any.fileName().section(QLatin1Char('-'), 0, 0) + QStringLiteral("-*")}, QDir::Files))
                QFile::remove(f.absoluteFilePath());
            save();
            changedNow();
            emit removed(url);
            return;
        }
    }
}

QVariantList Addons::tabs() const
{
    QVariantList out;
    for (const QVariant &v : installed()) {
        const QVariantMap a = v.toMap();
        if (a.value(QStringLiteral("tab")).toBool() && a.value(QStringLiteral("enabled")).toBool())
            out << a;
    }
    return out;
}

void Addons::setTab(const QString &url, bool on)
{
    Addon *target = nullptr;
    QList<int> used;
    for (Addon &a : m_addons) {
        if (a.url == url)
            target = &a;
        else if (a.tab)
            used << a.tabColor;
    }
    if (!target || target->tab == on)
        return;
    target->tab = on;
    if (on && (target->tabColor < 0 || used.contains(target->tabColor))) {
        // a color no other tab has (the palette has six; then they repeat)
        int color = 0;
        while (used.contains(color) && color < 6)
            ++color;
        target->tabColor = color % 6;
    }
    save();
    changedNow();
}

void Addons::setEnabled(const QString &url, bool enabled)
{
    for (Addon &a : m_addons) {
        if (a.url == url && a.enabled != enabled) {
            a.enabled = enabled;
            save();
            changedNow();
        }
    }
}

void Addons::move(int from, int to)
{
    if (from < 0 || from >= m_addons.size() || to < 0 || to >= m_addons.size() || from == to)
        return;
    m_addons.move(from, to);
    save();
    changedNow();
}

void Addons::arrange(const QVariantList &places)
{
    // (one not told of keeps its place, after the ones that were)
    QList<Addon> sorted;
    for (const QVariant &v : places) {
        const QVariantMap p = v.toMap();
        const QString url = p.value(QStringLiteral("url")).toString();
        for (qsizetype i = 0; i < m_addons.size(); ++i) {
            if (m_addons.at(i).url != url)
                continue;
            Addon a = m_addons.takeAt(i);
            a.stall = p.value(QStringLiteral("stall")).toString();
            sorted << a;
            break;
        }
    }
    m_addons = sorted + m_addons;
    save();
    changedNow();
}

void Addons::setShelfOrder(const QString &url, const QStringList &keys)
{
    for (Addon &a : m_addons) {
        if (a.url != url)
            continue;
        QStringList order;
        for (const QString &k : keys)
            order << (k.startsWith(url) ? k.mid(url.size() + 1) : k);
        if (a.shelves == order)
            return;
        a.shelves = order;
        save();
        changedNow();
        return;
    }
}

QString Addons::configureUrl(const QString &url) const
{
    const Addon *a = addonByUrl(url);
    return a ? a->base + QStringLiteral("/configure") : QString();
}

// ---- what they answer ---------------------------------------------------------

QVariantMap Addons::preview(const QJsonObject &m, const QString &addonUrl)
{
    QString year = m.value(QStringLiteral("releaseInfo")).toString();
    if (year.isEmpty() && m.value(QStringLiteral("releaseInfo")).isDouble())
        year = QString::number(m.value(QStringLiteral("releaseInfo")).toInt());
    if (year.isEmpty())
        year = m.value(QStringLiteral("year")).toVariant().toString();
    if (year.isEmpty()) {
        const QString released = m.value(QStringLiteral("released")).toString();
        if (released.size() >= 4)
            year = released.left(4);
    }
    QStringList genres = strings(m.value(QStringLiteral("genres")));
    if (genres.isEmpty())
        genres = strings(m.value(QStringLiteral("genre")));
    QString rating = m.value(QStringLiteral("imdbRating")).toVariant().toString();
    return QVariantMap{
        {QStringLiteral("id"), m.value(QStringLiteral("id")).toString()},
        {QStringLiteral("type"), m.value(QStringLiteral("type")).toString()},
        {QStringLiteral("name"), plain(m.value(QStringLiteral("name")).toString())},
        {QStringLiteral("poster"), imageUrl(m.value(QStringLiteral("poster")).toString())},
        {QStringLiteral("posterShape"), m.value(QStringLiteral("posterShape")).toString(QStringLiteral("poster"))},
        {QStringLiteral("background"), imageUrl(m.value(QStringLiteral("background")).toString())},
        {QStringLiteral("logo"), imageUrl(m.value(QStringLiteral("logo")).toString())},
        {QStringLiteral("description"), plainText(m.value(QStringLiteral("description")).toString())},
        {QStringLiteral("year"), year},
        {QStringLiteral("released"), m.value(QStringLiteral("released")).toString()},
        {QStringLiteral("rating"), rating},
        {QStringLiteral("genres"), genres},
        {QStringLiteral("addonUrl"), addonUrl},
        // a channel's: what is on now, and after ({title, start, end}, in ms)
        {QStringLiteral("now"), m.value(QStringLiteral("now")).toObject().toVariantMap()},
        {QStringLiteral("next"), m.value(QStringLiteral("next")).toObject().toVariantMap()},
    };
}

QVariantMap Addons::detail(const QJsonObject &m, const QString &addonUrl)
{
    QVariantMap out = preview(m, addonUrl);
    out.insert(QStringLiteral("runtime"), m.value(QStringLiteral("runtime")).toVariant().toString());
    out.insert(QStringLiteral("cast"), strings(m.value(QStringLiteral("cast"))));
    out.insert(QStringLiteral("director"), strings(m.value(QStringLiteral("director"))));
    // for a film's page: its line, who wrote it, where from, in what, for whom
    out.insert(QStringLiteral("writer"), strings(m.value(QStringLiteral("writer"))));
    out.insert(QStringLiteral("tagline"), plain(m.value(QStringLiteral("tagline")).toString()).left(200));
    out.insert(QStringLiteral("country"), strings(m.value(QStringLiteral("country"))).join(QStringLiteral(", ")).left(80));
    out.insert(QStringLiteral("language"), strings(m.value(QStringLiteral("language"))).join(QStringLiteral(", ")).left(80));
    const QJsonValue age = m.contains(QStringLiteral("ageRating")) ? m.value(QStringLiteral("ageRating")) : m.value(QStringLiteral("certification"));
    out.insert(QStringLiteral("ageRating"), plain(age.toVariant().toString()).left(12));
    // its credits by role (an add-on may name them: [{role, name}])
    QVariantList credits;
    for (const QJsonValue &v : m.value(QStringLiteral("credits")).toArray()) {
        const QJsonObject c = v.toObject();
        const QString name = plain(c.value(QStringLiteral("name")).toString()).left(80);
        if (!name.isEmpty() && credits.size() < 60)
            credits.append(QVariantMap{{QStringLiteral("role"), plain(c.value(QStringLiteral("role")).toString()).left(40)},
                                       {QStringLiteral("name"), name}});
    }
    out.insert(QStringLiteral("credits"), credits);
    // its trailers (YouTube): [{title, ytId}] or [{source, type}]
    static const QRegularExpression ytId(QStringLiteral("^[A-Za-z0-9_-]{11}$"));
    QVariantList trailers;
    QStringList seen;
    const auto trailer = [&](const QString &id, const QString &title) {
        if (!ytId.match(id).hasMatch() || seen.contains(id) || trailers.size() >= 6)
            return;
        seen << id;
        trailers.append(QVariantMap{{QStringLiteral("ytId"), id}, {QStringLiteral("title"), plain(title).left(80)},
                                    {QStringLiteral("image"), imageUrl(QStringLiteral("https://i.ytimg.com/vi/%1/hqdefault.jpg").arg(id))}});
    };
    for (const QJsonValue &v : m.value(QStringLiteral("trailerStreams")).toArray())
        trailer(v.toObject().value(QStringLiteral("ytId")).toString(), v.toObject().value(QStringLiteral("title")).toString());
    for (const QJsonValue &v : m.value(QStringLiteral("trailers")).toArray())
        trailer(v.toObject().value(QStringLiteral("source")).toString(), v.toObject().value(QStringLiteral("type")).toString());
    out.insert(QStringLiteral("trailers"), trailers);
    // its box office (ARIS Estrenos): how it is sold, kept as plain values
    const QJsonObject box = m.value(QStringLiteral("boxOffice")).toObject();
    if (!box.isEmpty()) {
        QVariantList offers;
        for (const QJsonValue &v : box.value(QStringLiteral("offers")).toArray()) {
            const QJsonObject o = v.toObject();
            const QString kind = o.value(QStringLiteral("kind")).toString();
            if (!QStringList{QStringLiteral("premiere"), QStringLiteral("rental"), QStringLiteral("purchase"), QStringLiteral("free")}.contains(kind)
                || offers.size() >= 6)
                continue;
            offers.append(QVariantMap{
                {QStringLiteral("id"), plain(o.value(QStringLiteral("id")).toString()).left(40)},
                {QStringLiteral("kind"), kind},
                {QStringLiteral("amount"), qMax(0, o.value(QStringLiteral("amount")).toInt())},
                {QStringLiteral("showtime"), o.value(QStringLiteral("showtime")).toDouble()},
                {QStringLiteral("until"), o.value(QStringLiteral("until")).toDouble()},
                {QStringLiteral("from"), o.value(QStringLiteral("from")).toDouble()},
                {QStringLiteral("hours"), o.value(QStringLiteral("hours")).toInt()},
                {QStringLiteral("together"), o.value(QStringLiteral("together")).toBool()},
                {QStringLiteral("onSale"), o.value(QStringLiteral("onSale")).toBool(true)},
            });
        }
        QVariantList suggested;
        const QJsonObject tips = box.value(QStringLiteral("tips")).toObject();
        for (const QJsonValue &v : tips.value(QStringLiteral("suggested")).toArray())
            if (v.toInt() > 0 && suggested.size() < 4)
                suggested.append(v.toInt());
        const QString terms = box.value(QStringLiteral("terms")).toString();
        out.insert(QStringLiteral("boxOffice"), QVariantMap{
            {QStringLiteral("seller"), plain(box.value(QStringLiteral("seller")).toString()).left(80)},
            {QStringLiteral("platform"), plain(box.value(QStringLiteral("platform")).toString()).left(30)},
            {QStringLiteral("test"), box.value(QStringLiteral("test")).toBool()},
            {QStringLiteral("currency"), plain(box.value(QStringLiteral("currency")).toString()).left(3).toUpper()},
            {QStringLiteral("free"), box.value(QStringLiteral("free")).toBool()},
            {QStringLiteral("offers"), offers},
            {QStringLiteral("tips"), tips.isEmpty() ? QVariant() : QVariant(QVariantMap{
                {QStringLiteral("minimum"), qMax(0, tips.value(QStringLiteral("minimum")).toInt())},
                {QStringLiteral("suggested"), suggested}})},
            {QStringLiteral("terms"), terms.startsWith(QLatin1String("https://")) ? terms.left(500) : QString()},
        });
    }
    QVariantList videos;
    QList<int> seasons;
    for (const QJsonValue &v : m.value(QStringLiteral("videos")).toArray()) {
        const QJsonObject o = v.toObject();
        const QString id = o.value(QStringLiteral("id")).toString();
        if (id.isEmpty())
            continue;
        const int season = o.value(QStringLiteral("season")).toInt(0);
        const int episode = o.contains(QStringLiteral("episode")) ? o.value(QStringLiteral("episode")).toInt()
                                                                  : o.value(QStringLiteral("number")).toInt();
        QString title = o.value(QStringLiteral("title")).toString();
        if (title.isEmpty())
            title = o.value(QStringLiteral("name")).toString();
        title = plain(title);
        QString overview = o.value(QStringLiteral("overview")).toString();
        if (overview.isEmpty())
            overview = o.value(QStringLiteral("description")).toString();
        overview = plainText(overview);
        videos.append(QVariantMap{
            {QStringLiteral("id"), id},
            {QStringLiteral("title"), title},
            {QStringLiteral("season"), season},
            {QStringLiteral("episode"), episode},
            {QStringLiteral("released"), o.value(QStringLiteral("released")).toString().left(10)},
            {QStringLiteral("thumbnail"), imageUrl(o.value(QStringLiteral("thumbnail")).toString())},
            {QStringLiteral("overview"), overview},
        });
        if (!seasons.contains(season))
            seasons.append(season);
    }
    std::stable_sort(videos.begin(), videos.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap x = a.toMap(), y = b.toMap();
        const int sx = x.value(QStringLiteral("season")).toInt(), sy = y.value(QStringLiteral("season")).toInt();
        if (sx != sy)
            return (sx == 0 ? 1000 : sx) < (sy == 0 ? 1000 : sy); // specials last
        return x.value(QStringLiteral("episode")).toInt() < y.value(QStringLiteral("episode")).toInt();
    });
    std::sort(seasons.begin(), seasons.end(), [](int a, int b) { return (a == 0 ? 1000 : a) < (b == 0 ? 1000 : b); });
    QVariantList seasonList;
    for (int s : seasons)
        seasonList.append(s);
    out.insert(QStringLiteral("videos"), videos);
    out.insert(QStringLiteral("seasons"), seasonList);
    // a work to read (manga, comic): its chapters, in reading order
    QVariantList chapters;
    QSet<QString> chapterIds;
    for (const QJsonValue &v : m.value(QStringLiteral("chapters")).toArray()) {
        const QJsonObject o = v.toObject();
        const QString id = o.value(QStringLiteral("id")).toString().left(300);
        if (id.isEmpty() || chapterIds.contains(id) || chapters.size() >= 5000)
            continue;
        chapterIds.insert(id);
        const QJsonValue n = o.value(QStringLiteral("number"));
        chapters.append(QVariantMap{
            {QStringLiteral("id"), id},
            {QStringLiteral("title"), plain(o.value(QStringLiteral("title")).toString()).left(200)},
            {QStringLiteral("number"), n.isDouble() ? n.toDouble() : n.toString().toDouble()},
            {QStringLiteral("volume"), o.value(QStringLiteral("volume")).toVariant().toString().left(20)},
            {QStringLiteral("released"), o.value(QStringLiteral("released")).toString().left(10)},
            {QStringLiteral("language"), o.value(QStringLiteral("language")).toString().left(12)},
            {QStringLiteral("group"), plain(o.value(QStringLiteral("group")).toString()).left(80)},
            {QStringLiteral("pages"), qMax(0, o.value(QStringLiteral("pages")).toInt())},
        });
    }
    // (numbered: by number; else as the add-on gave them)
    if (std::all_of(chapters.cbegin(), chapters.cend(), [](const QVariant &c) { return c.toMap().value(QStringLiteral("number")).toDouble() > 0; }))
        std::stable_sort(chapters.begin(), chapters.end(), [](const QVariant &a, const QVariant &b) {
            return a.toMap().value(QStringLiteral("number")).toDouble() < b.toMap().value(QStringLiteral("number")).toDouble();
        });
    out.insert(QStringLiteral("chapters"), chapters);
    out.insert(QStringLiteral("readingDirection"), m.value(QStringLiteral("readingDirection")).toString() == u"rtl" ? QStringLiteral("rtl")
                                                   : m.value(QStringLiteral("readingDirection")).toString() == u"ltr" ? QStringLiteral("ltr") : QString());
    out.insert(QStringLiteral("author"), strings(m.value(QStringLiteral("author"))).join(QStringLiteral(", ")).left(120));
    out.insert(QStringLiteral("status"), plain(m.value(QStringLiteral("status")).toString()).left(40));
    return out;
}

int Addons::catalog(const QString &key, const QVariantMap &extra)
{
    const int request = m_next++;
    const QStringList parts = key.split(QLatin1Char('|'));
    const Addon *a = parts.size() == 3 ? addonByUrl(parts.at(0)) : nullptr;
    if (!a) {
        QMetaObject::invokeMethod(this, [this, request] { emit catalogReady(request, {}, tr("This add-on is not installed any more.")); },
                                  Qt::QueuedConnection);
        return request;
    }
    const QString addonUrl = a->url;
    const QString url = resourceUrl(*a, QStringLiteral("catalog"), parts.at(1), parts.at(2), extra);
    // (as it opens, or one of its genres: not every order and word written)
    const bool first = extra.isEmpty() || (extra.size() == 1 && extra.contains(QStringLiteral("genre")));
    catalogGet(url, [this, request, addonUrl, url, first](int status, const QByteArray &body, const QString &error) {
        if (status != 200) {
            qWarning().noquote() << "add-on catalog:" << redact(url) << status << error;
            emit catalogReady(request, {}, httpError(status, error));
            return;
        }
        QString why;
        const QVariantList items = catalogItems(body, addonUrl, &why);
        // (its first page, for the next time ARIS opens; never an NSFW one's)
        if (first && !items.isEmpty() && !isNsfw(addonUrl)) {
            const QString file = keptFile(addonUrl, url);
            QThreadPool::globalInstance()->start([file, body] {
                QDir().mkpath(QFileInfo(file).absolutePath());
                QSaveFile f(file);
                if (f.open(QIODevice::WriteOnly)) {
                    f.write(qCompress(body, 3));
                    f.commit();
                }
            });
        }
        emit catalogReady(request, items, why);
    });
    return request;
}

QVariantList Addons::catalogItems(const QByteArray &body, const QString &addonUrl, QString *why) const
{
    const QJsonObject o = parse(body, why);
    QVariantList items;
    for (const QJsonValue &v : o.value(QStringLiteral("metas")).toArray()) {
        const QVariantMap p = preview(v.toObject(), addonUrl);
        if (!p.value(QStringLiteral("id")).toString().isEmpty() && !p.value(QStringLiteral("name")).toString().isEmpty())
            items.append(p);
    }
    return items;
}

// (by digests: an add-on's address can carry a key)
QString Addons::keptFile(const QString &addonUrl, const QString &url)
{
    const auto digest = [](const QString &s, int n) {
        return QString::fromLatin1(QCryptographicHash::hash(s.toUtf8(), QCryptographicHash::Sha1).toHex().left(n));
    };
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/catalogs/") + digest(addonUrl, 12)
           + QLatin1Char('-') + digest(url, 40);
}

QVariantList Addons::kept(const QString &key, const QVariantMap &extra) const
{
    const QStringList parts = key.split(QLatin1Char('|'));
    const Addon *a = parts.size() == 3 ? addonByUrl(parts.at(0)) : nullptr;
    if (!a || isNsfw(a->url))
        return {};
    QFile f(keptFile(a->url, resourceUrl(*a, QStringLiteral("catalog"), parts.at(1), parts.at(2), extra)));
    if (!f.open(QIODevice::ReadOnly))
        return {};
    QString why;
    return catalogItems(qUncompress(f.readAll()), a->url, &why);
}

// when it came out (ms since the epoch; 0 not known): its date, or else the
// start of its year ("2015–" for a series still running is 2015)
static qint64 releasedAt(const QVariantMap &m)
{
    const QString released = m.value(QStringLiteral("released")).toString();
    if (released.size() >= 10) {
        const QDate d = QDate::fromString(released.left(10), Qt::ISODate);
        if (d.isValid())
            return QDateTime(d, QTime(0, 0), QTimeZone::utc()).toMSecsSinceEpoch();
    }
    static const QRegularExpression yearRe(QStringLiteral("\\b(\\d{4})\\b"));
    const QRegularExpressionMatch y = yearRe.match(m.value(QStringLiteral("year")).toString());
    if (y.hasMatch())
        return QDateTime(QDate(y.captured(1).toInt(), 1, 1), QTime(0, 0), QTimeZone::utc()).toMSecsSinceEpoch();
    return 0;
}

int Addons::latest(const QString &addonUrl, bool progress)
{
    const int request = m_next++;
    LatestQuery &query = m_latest[request];
    query.progress = progress;
    int shelf = 0;
    const QVariantList all = catalogs();
    // (many catalogs: only the first page of each)
    int browsable = 0;
    for (const QVariant &v : all)
        browsable += v.toMap().value(QStringLiteral("browsable")).toBool() && !v.toMap().value(QStringLiteral("reading")).toBool() ? 1 : 0;
    query.pages = browsable > 16 ? 1 : 3;
    for (const QVariant &v : all) {
        const QVariantMap c = v.toMap();
        if (!c.value(QStringLiteral("browsable")).toBool() || c.value(QStringLiteral("reading")).toBool())
            continue;
        if (!addonUrl.isEmpty() && c.value(QStringLiteral("addonUrl")).toString() != addonUrl)
            continue;
        if (!addonByUrl(c.value(QStringLiteral("addonUrl")).toString()))
            continue;
        latestPage(request, c, shelf++, 0, 0);
    }
    if (m_latest.value(request).pending == 0) {
        m_latest.remove(request);
        QMetaObject::invokeMethod(this, [this, request, progress] {
            if (progress)
                emit catalogReady(request, {}, QString());
            emit latestFinished(request, {});
        }, Qt::QueuedConnection);
    }
    return request;
}

// a page of a catalog for "Newest" (those that page: up to kLatestPages each)
void Addons::latestPage(int request, const QVariantMap &c, int order, int skip, int page)
{
    const Addon *a = addonByUrl(c.value(QStringLiteral("addonUrl")).toString());
    auto qit = m_latest.find(request);
    if (!a || qit == m_latest.end())
        return;
    QVariantMap extra;
    const QString genre = c.value(QStringLiteral("requiredGenre")).toString();
    if (!genre.isEmpty())
        extra.insert(QStringLiteral("genre"), genre);
    if (skip > 0)
        extra.insert(QStringLiteral("skip"), skip);
    const QString url = resourceUrl(*a, QStringLiteral("catalog"), c.value(QStringLiteral("type")).toString(),
                                    c.value(QStringLiteral("id")).toString(), extra);
    const QString aUrl = a->url;
    const QString name = c.value(QStringLiteral("addon")).toString();
    ++qit->pending;
    catalogGet(url, [this, request, c, order, skip, page, aUrl, name, url](int status, const QByteArray &body, const QString &error) {
        auto it = m_latest.find(request);
        if (it == m_latest.end())
            return;
        LatestQuery &q = it.value();
        --q.pending;
        int count = 0;
        if (status != 200) {
            qWarning().noquote() << "add-on catalog:" << redact(url) << status << error;
            const QString why = name + QStringLiteral(": ") + httpError(status, error);
            if (page == 0 && !q.errors.contains(why))
                q.errors << why;
        } else {
            QString why;
            const QJsonObject o = parse(body, &why);
            // (what has not come out yet is not new: it cannot be watched)
            const qint64 soon = QDateTime::currentMSecsSinceEpoch() + 36LL * 3600 * 1000;
            int rank = skip;
            const QJsonArray metas = o.value(QStringLiteral("metas")).toArray();
            count = int(metas.size());
            for (const QJsonValue &v : metas) {
                const QVariantMap p = preview(v.toObject(), aUrl);
                const QString id = p.value(QStringLiteral("id")).toString();
                if (id.isEmpty() || p.value(QStringLiteral("name")).toString().isEmpty())
                    continue;
                const qint64 when = releasedAt(p);
                if (when > soon)
                    continue;
                const QString key = p.value(QStringLiteral("type")).toString() + QLatin1Char('|') + id;
                const auto seen = q.seen.constFind(key);
                if (seen != q.seen.cend()) {
                    // in two catalogs: the first one's, with what it lacks
                    LatestQuery::Entry &e = q.entries[*seen];
                    for (const char *k : {"poster", "background", "released", "year", "rating", "description"})
                        if (e.item.value(QLatin1String(k)).toString().isEmpty())
                            e.item.insert(QLatin1String(k), p.value(QLatin1String(k)));
                    e.when = std::max(e.when, when);
                    e.rank = std::min(e.rank, rank++);
                    continue;
                }
                q.seen.insert(key, int(q.entries.size()));
                q.entries.append({p, when, rank++, order});
            }
        }
        // the next page, while there are more
        if (count > 0 && page + 1 < q.pages && c.value(QStringLiteral("pageable")).toBool())
            latestPage(request, c, order, skip + count, page + 1);
        // (what has come so far, now and then, not at each answer: each is
        // the whole list again for every page listening)
        const bool done = q.pending == 0;
        const qint64 now = QDateTime::currentMSecsSinceEpoch();
        if (!done && (!q.progress || now - q.lastEmit < 700))
            return;
        q.lastEmit = now;
        // newest first; as new, the higher in its catalog
        QList<LatestQuery::Entry> sorted = q.entries;
        std::stable_sort(sorted.begin(), sorted.end(), [](const auto &a, const auto &b) {
            if (a.when != b.when)
                return a.when > b.when;
            if (a.rank != b.rank)
                return a.rank < b.rank;
            return a.shelf < b.shelf;
        });
        QVariantList items;
        for (const auto &e : std::as_const(sorted)) {
            items.append(e.item);
            if (items.size() >= 600)
                break;
        }
        // (nothing yet, and more to come: no answer yet either)
        if (items.isEmpty() && !done)
            return;
        const QString why = done && items.isEmpty() ? q.errors.join(QLatin1Char('\n')) : QString();
        const bool progress = q.progress;
        if (done)
            m_latest.erase(it);
        if (progress)
            emit catalogReady(request, items, why);
        if (done)
            emit latestFinished(request, items);
    });
}

// a catalog's page: asked again only after a while (Home, Discover and the
// look for what is new ask for the same pages)
void Addons::catalogGet(const QString &url, const Http::Done &done)
{
    constexpr qint64 kFresh = 20 * 60 * 1000;
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    const auto hit = m_catalogCache.constFind(url);
    if (hit != m_catalogCache.cend() && now - hit->at < kFresh) {
        const QByteArray body = hit->body;
        QMetaObject::invokeMethod(this, [done, body] { done(200, body, QString()); }, Qt::QueuedConnection);
        return;
    }
    // (asked already and still coming: this one waits for the same answer)
    for (CatalogAsk &w : m_catalogQueue)
        if (w.url == url) {
            const Http::Done first = w.done;
            w.done = [first, done](int status, const QByteArray &body, const QString &error) {
                first(status, body, error);
                done(status, body, error);
            };
            return;
        }
    m_catalogQueue.append({url, done});
    pumpCatalogs();
}

void Addons::pumpCatalogs()
{
    constexpr int kAtOnce = 6;
    while (m_catalogInFlight < kAtOnce && !m_catalogQueue.isEmpty()) {
        const CatalogAsk ask = m_catalogQueue.takeFirst();
        ++m_catalogInFlight;
        const QString url = ask.url;
        const Http::Done done = ask.done;
        Http::get(url, {}, this, [this, url, done](int status, const QByteArray &body, const QString &error) {
            --m_catalogInFlight;
            if (status == 200) {
                if (m_catalogCache.size() > 400)
                    m_catalogCache.clear();
                m_catalogCache.insert(url, {QDateTime::currentMSecsSinceEpoch(), body});
            }
            done(status, body, error);
            pumpCatalogs();
        });
    }
}

int Addons::search(const QString &query, const QString &which)
{
    const int request = m_next++;
    SearchQuery &q = m_searches[request];
    const QString text = query.trimmed();
    for (const QVariant &v : catalogs()) {
        const QVariantMap c = v.toMap();
        if (!c.value(QStringLiteral("searchable")).toBool() || text.isEmpty())
            continue;
        const bool reading = c.value(QStringLiteral("reading")).toBool();
        if ((which == u"reading" && !reading) || (which == u"watching" && reading))
            continue;
        const Addon *a = addonByUrl(c.value(QStringLiteral("addonUrl")).toString());
        // (an NSFW one: only while they are shown)
        if (!a || (!m_showNsfw && isNsfw(a->url)))
            continue;
        ++q.pending;
        const QString addonUrl = a->url;
        Http::get(resourceUrl(*a, QStringLiteral("catalog"), c.value(QStringLiteral("type")).toString(),
                              c.value(QStringLiteral("id")).toString(), {{QStringLiteral("search"), text}}),
                  {}, this, [this, request, c, addonUrl](int status, const QByteArray &body, const QString &) {
            auto it = m_searches.find(request);
            if (it == m_searches.end())
                return;
            --it->pending;
            if (status == 200) {
                QString why;
                const QJsonObject o = parse(body, &why);
                QVariantList items;
                for (const QJsonValue &v : o.value(QStringLiteral("metas")).toArray()) {
                    const QVariantMap p = preview(v.toObject(), addonUrl);
                    if (!p.value(QStringLiteral("id")).toString().isEmpty() && !p.value(QStringLiteral("name")).toString().isEmpty())
                        items.append(p);
                }
                if (!items.isEmpty()) {
                    QVariantMap group = c;
                    group.insert(QStringLiteral("items"), items);
                    it->groups.append(group);
                }
            }
            const bool done = it->pending == 0;
            const QVariantList groups = it->groups;
            if (done)
                m_searches.erase(it);
            emit searchReady(request, groups, done);
        });
    }
    if (q.pending == 0) {
        m_searches.remove(request);
        QMetaObject::invokeMethod(this, [this, request] { emit searchReady(request, {}, true); }, Qt::QueuedConnection);
    }
    return request;
}

bool Addons::isNsfw(const QString &url) const
{
    const Addon *a = addonByUrl(url);
    if (!a)
        return false;
    const QJsonObject &m = a->manifest;
    return m.value(QStringLiteral("behaviorHints")).toObject().value(QStringLiteral("adult")).toBool()
           || m.value(QStringLiteral("adult")).toBool() || m_settings->nsfwAddons().contains(url);
}

bool Addons::hasNsfw() const
{
    for (const Addon &a : m_addons)
        if (a.enabled && isNsfw(a.url))
            return true;
    return false;
}

QStringList Addons::nsfwHidden() const
{
    QStringList out;
    if (m_showNsfw)
        return out;
    for (const Addon &a : m_addons)
        if (isNsfw(a.url))
            out << a.url;
    return out;
}

void Addons::setShowNsfw(bool on)
{
    if (on == m_showNsfw)
        return;
    m_showNsfw = on;
    emit nsfwChanged();
}

void Addons::setNsfw(const QString &url, bool on)
{
    QStringList list = m_settings->nsfwAddons();
    list.removeAll(url);
    if (on)
        list << url;
    m_settings->setNsfwAddons(list);
    emit changed();
}

bool Addons::knowsMeta(const QString &type, const QString &id) const
{
    for (const Addon &a : m_addons)
        if (a.enabled && supports(a.manifest, QStringLiteral("meta"), type, id))
            return true;
    return false;
}

int Addons::meta(const QString &type, const QString &id, const QString &addonUrl)
{
    const int request = m_next++;
    // the add-on the item came from first, then the others that know such ids
    QStringList order;
    if (const Addon *a = addonByUrl(addonUrl); a && a->enabled && supports(a->manifest, QStringLiteral("meta"), type, id))
        order << a->url;
    for (const Addon &a : m_addons)
        if (a.enabled && a.url != addonUrl && supports(a.manifest, QStringLiteral("meta"), type, id))
            order << a.url;
    if (order.isEmpty()) {
        QMetaObject::invokeMethod(this, [this, request] { emit metaReady(request, {}, tr("No add-on has details for it.")); },
                                  Qt::QueuedConnection);
        return request;
    }
    // one after another until one knows it
    // (each answer holds on to what tries the next one; nothing holds on to itself)
    using Step = std::function<void(int, QString)>;
    auto next = std::make_shared<Step>();
    std::weak_ptr<Step> weak = next;
    *next = [this, request, type, id, order, weak](int i, QString lastError) {
        const auto self = weak.lock();
        if (!self)
            return;
        if (i >= order.size()) {
            emit metaReady(request, {}, lastError.isEmpty() ? tr("No add-on has details for it.") : lastError);
            return;
        }
        const Addon *a = addonByUrl(order.at(i));
        if (!a) {
            (*self)(i + 1, lastError);
            return;
        }
        const QString url = a->url;
        Http::get(resourceUrl(*a, QStringLiteral("meta"), type, id), {}, this,
                  [this, request, i, url, id, self](int status, const QByteArray &body, const QString &error) {
            if (status == 200) {
                QString why;
                const QJsonObject m = parse(body, &why).value(QStringLiteral("meta")).toObject();
                if (!m.value(QStringLiteral("id")).toString().isEmpty() || !m.value(QStringLiteral("name")).toString().isEmpty()) {
                    const QVariantMap d = detail(m, url);
                    m_metaCache.insert(id, d);
                    // the queue of its torrent learns its episodes' names and stills
                    if (m_current.value(QStringLiteral("id")).toString() == id) {
                        m_player->refreshQueueInfo();
                        emit currentChanged(); // (its next episode is known now)
                    }
                    emit metaReady(request, d, QString());
                    return;
                }
                (*self)(i + 1, why);
                return;
            }
            qWarning().noquote() << "add-on details:" << redact(url) << status << error;
            (*self)(i + 1, httpError(status, error));
        });
    };
    (*next)(0, QString());
    return request;
}

bool Addons::isReadingType(const QString &type)
{
    return type == u"manga" || type == u"comic";
}

QVariantList Addons::readingSources() const
{
    QVariantList out;
    for (const Addon &a : m_addons)
        if (a.enabled && supports(a.manifest, QStringLiteral("pages"), {}, {}))
            out.append(QVariantMap{
                {QStringLiteral("url"), a.url},
                {QStringLiteral("name"), plain(a.manifest.value(QStringLiteral("name")).toString())},
                {QStringLiteral("logo"), imageUrl(a.manifest.value(QStringLiteral("logo")).toString())},
                {QStringLiteral("description"), plainText(a.manifest.value(QStringLiteral("description")).toString())},
            });
    return out;
}

QRegularExpression Addons::linkPattern(const QString &pattern)
{
    static const QRegularExpression good(QStringLiteral("^(https?)://((?:\\*\\.)?[a-z0-9-]+(?:\\.[a-z0-9-]+)+(?::\\d{1,5})?)(/\\S*)$"),
                                         QRegularExpression::CaseInsensitiveOption);
    const QRegularExpressionMatch m = good.match(pattern);
    // (never valid)
    static const QRegularExpression none(QStringLiteral("("));
    if (pattern.size() > 300 || !m.hasMatch())
        return none;
    QString host = m.captured(2), path = m.captured(3);
    const bool below = host.startsWith(QLatin1String("*."));
    if (below)
        host.remove(0, 2);
    // (runs of "*" are one: no pattern that takes for ever)
    static const QRegularExpression stars(QStringLiteral("\\*+"));
    QStringList parts;
    for (const QString &part : path.split(stars))
        parts << QRegularExpression::escape(part);
    if (parts.size() > 6)
        return none;
    // (the host in any case, what follows as it is)
    return QRegularExpression(QStringLiteral("^(?i:%1://%2%3)%4$")
                                  .arg(m.captured(1).toLower() == u"http" ? QStringLiteral("https?") : QStringLiteral("https"),
                                       below ? QStringLiteral("(?:[a-z0-9-]+\\.)+") : QString(), QRegularExpression::escape(host),
                                       parts.join(QStringLiteral("[^\\s]*"))));
}

QVariantList Addons::linkAddons(const QString &link) const
{
    const QString url = link.trimmed();
    QVariantList out;
    if (url.size() > 2000 || !url.startsWith(QLatin1String("http"), Qt::CaseInsensitive))
        return out;
    for (const Addon &a : m_addons) {
        if (!a.enabled || !supports(a.manifest, QStringLiteral("link"), {}, {}))
            continue;
        const QStringList links = strings(a.manifest.value(QStringLiteral("links")));
        const bool opens = std::any_of(links.cbegin(), links.cbegin() + std::min<qsizetype>(links.size(), 20), [&](const QString &p) {
            const QRegularExpression e = linkPattern(p);
            return e.isValid() && e.match(url).hasMatch();
        });
        if (opens)
            out.append(QVariantMap{{QStringLiteral("url"), a.url},
                                   {QStringLiteral("name"), plain(a.manifest.value(QStringLiteral("name")).toString())}});
    }
    return out;
}

int Addons::openLink(const QString &link, const QString &addonUrl)
{
    const int request = m_next++;
    const QString address = link.trimmed();
    QStringList order;
    for (const QVariant &v : linkAddons(address)) {
        const QString url = v.toMap().value(QStringLiteral("url")).toString();
        if (addonUrl.isEmpty() || url == addonUrl)
            order << url;
    }
    using Step = std::function<void(int, QString)>;
    auto next = std::make_shared<Step>();
    std::weak_ptr<Step> weak = next;
    *next = [this, request, address, order, weak](int i, QString lastError) {
        const auto self = weak.lock();
        if (!self)
            return;
        const Addon *a = i < order.size() ? addonByUrl(order.at(i)) : nullptr;
        if (!a) {
            if (i < order.size())
                (*self)(i + 1, lastError);
            else
                emit linkReady(request, {}, lastError.isEmpty() ? tr("None of your add-ons opens this link.") : lastError);
            return;
        }
        const QString url = a->url;
        Http::get(a->base + QStringLiteral("/link/") + encode(address) + QStringLiteral(".json"), {}, this,
                  [this, request, i, url, self](int status, const QByteArray &body, const QString &error) {
            if (status != 200) {
                qWarning().noquote() << "add-on link:" << redact(url) << status;
                (*self)(i + 1, httpError(status, error));
                return;
            }
            QString why;
            const QJsonObject o = parse(body, &why);
            const QString type = o.value(QStringLiteral("type")).toString(), id = o.value(QStringLiteral("id")).toString();
            static const QRegularExpression word(QStringLiteral("^[A-Za-z0-9_-]{1,40}$"));
            // (its own ids only: "|" is what a page of ARIS is split by)
            if (!word.match(type).hasMatch() || id.isEmpty() || id.size() > 500 || id.contains(QLatin1Char('|'))) {
                (*self)(i + 1, {});
                return;
            }
            emit linkReady(request, {{QStringLiteral("type"), type}, {QStringLiteral("id"), id}, {QStringLiteral("addonUrl"), url},
                                     {QStringLiteral("chapter"), o.value(QStringLiteral("chapter")).toString().left(500)},
                                     {QStringLiteral("page"), std::clamp(o.value(QStringLiteral("page")).toInt(), 0, 2000)}}, {});
        });
    };
    // (said after the caller has its number)
    QMetaObject::invokeMethod(this, [next] { (*next)(0, QString()); }, Qt::QueuedConnection);
    return request;
}

int Addons::pages(const QString &type, const QString &chapterId, const QString &addonUrl)
{
    const int request = m_next++;
    // the add-on the work came from first, then any other that knows such ids
    QStringList order;
    if (const Addon *a = addonByUrl(addonUrl); a && a->enabled && supports(a->manifest, QStringLiteral("pages"), type, chapterId))
        order << a->url;
    for (const Addon &a : m_addons)
        if (a.enabled && a.url != addonUrl && supports(a.manifest, QStringLiteral("pages"), type, chapterId))
            order << a.url;
    if (order.isEmpty()) {
        QMetaObject::invokeMethod(this, [this, request] { emit pagesReady(request, {}, tr("No add-on has the pages of this chapter.")); },
                                  Qt::QueuedConnection);
        return request;
    }
    using Step = std::function<void(int, QString)>;
    auto next = std::make_shared<Step>();
    std::weak_ptr<Step> weak = next;
    *next = [this, request, type, chapterId, order, weak](int i, QString lastError) {
        const auto self = weak.lock();
        if (!self)
            return;
        if (i >= order.size()) {
            emit pagesReady(request, {}, lastError.isEmpty() ? tr("No add-on has the pages of this chapter.") : lastError);
            return;
        }
        const Addon *a = addonByUrl(order.at(i));
        if (!a) {
            (*self)(i + 1, lastError);
            return;
        }
        const QString url = a->url;
        Http::get(resourceUrl(*a, QStringLiteral("pages"), type, chapterId), {}, this,
                  [this, request, i, url, self](int status, const QByteArray &body, const QString &error) {
            if (status != 200) {
                qWarning().noquote() << "add-on pages:" << redact(url) << status << error;
                (*self)(i + 1, httpError(status, error));
                return;
            }
            QString why;
            const QJsonObject o = parse(body, &why);
            static const QRegularExpression web(QStringLiteral("^https?://[^\\s]+$"), QRegularExpression::CaseInsensitiveOption);
            static const QRegularExpression headerName(QStringLiteral("^[A-Za-z0-9-]{1,40}$"));
            QVariantList pages;
            for (const QJsonValue &v : o.value(QStringLiteral("pages")).toArray()) {
                if (pages.size() >= 2000)
                    break;
                // a page: its address, or { url, headers }
                const QJsonObject p = v.isString() ? QJsonObject{{QStringLiteral("url"), v.toString()}} : v.toObject();
                const QString address = p.value(QStringLiteral("url")).toString();
                if (address.size() > 4000 || !web.match(address).hasMatch())
                    continue;
                QStringList headers;
                const QJsonObject h = p.value(QStringLiteral("headers")).toObject();
                for (auto it = h.constBegin(); it != h.constEnd() && headers.size() < 8; ++it) {
                    const QString value = it.value().toString();
                    // (no header that would say who you are elsewhere, nor one that breaks the request)
                    const QString name = it.key().toLower();
                    if (!headerName.match(it.key()).hasMatch() || value.size() > 1000 || value.contains(QLatin1Char('\r'))
                        || value.contains(QLatin1Char('\n')) || name == u"host" || name == u"content-length"
                        || name == u"connection" || name == u"transfer-encoding")
                        continue;
                    headers << it.key() + QStringLiteral(": ") + value;
                }
                pages.append(QVariantMap{{QStringLiteral("url"), address}, {QStringLiteral("headers"), headers}});
            }
            if (pages.isEmpty()) {
                (*self)(i + 1, why.isEmpty() ? tr("The add-on gave no pages for this chapter.") : why);
                return;
            }
            const QString layout = o.value(QStringLiteral("layout")).toString();
            const QString direction = o.value(QStringLiteral("direction")).toString();
            emit pagesReady(request, QVariantMap{
                {QStringLiteral("pages"), pages},
                {QStringLiteral("layout"), layout == u"strip" || layout == u"paged" ? layout : QString()},
                {QStringLiteral("direction"), direction == u"rtl" || direction == u"ltr" ? direction : QString()},
                {QStringLiteral("addonUrl"), url},
            }, QString());
        });
    };
    (*next)(0, QString());
    return request;
}

QVariantMap Addons::stream(const QJsonObject &s, const Addon &addon, int order) const
{
    const QString name = s.value(QStringLiteral("name")).toString();
    QString description = s.value(QStringLiteral("description")).toString();
    if (description.isEmpty())
        description = s.value(QStringLiteral("title")).toString();
    const QJsonObject hints = s.value(QStringLiteral("behaviorHints")).toObject();
    const QString filename = hints.value(QStringLiteral("filename")).toString();
    const QString text = name + QLatin1Char('\n') + description + QLatin1Char('\n') + filename;
    Traits t = traitsOf(text);
    if (t.size <= 0)
        t.size = hints.value(QStringLiteral("videoSize")).toDouble();

    QString url = s.value(QStringLiteral("url")).toString();
    QString infoHash = s.value(QStringLiteral("infoHash")).toString().toLower();
    QString kind;
    if (!infoHash.isEmpty()) {
        kind = QStringLiteral("torrent");
    } else if (url.startsWith(QLatin1String("magnet:"), Qt::CaseInsensitive)) {
        kind = QStringLiteral("torrent");
        static const QRegularExpression btih(QStringLiteral("xt=urn:btih:([0-9a-fA-F]{40})"));
        if (const auto m = btih.match(url); m.hasMatch())
            infoHash = m.captured(1).toLower();
    } else if (!url.isEmpty()) {
        kind = Hosts::isMega(url) ? QStringLiteral("mega") : QStringLiteral("direct");
    } else if (!s.value(QStringLiteral("ytId")).toString().isEmpty()) {
        kind = QStringLiteral("youtube");
    } else if (const QString page = s.value(QStringLiteral("externalUrl")).toString(); !page.isEmpty()) {
        // MEGA's, read here; a website's video, through yt-dlp; the rest
        // (a shop's, a service's, the add-on's own pages) in the browser
        if (Hosts::isMega(page)) {
            kind = QStringLiteral("mega");
            url = page;
        } else if (Hosts::isWebPage(page) && !Hosts::isStorefront(page)
                   && QUrl(page).host().toLower() != QUrl(addon.url).host().toLower()) {
            kind = QStringLiteral("web");
        } else {
            kind = QStringLiteral("external");
        }
    } else {
        return {};
    }

    // the add-on's lines: the first is who provides it, the rest describes it
    const QString provider = plain(name.section(QLatin1Char('\n'), 0, 0));
    QStringList lines;
    for (const QString &l : (description.isEmpty() ? name.section(QLatin1Char('\n'), 1) : description).split(QLatin1Char('\n')))
        if (const QString p = plain(l); !p.isEmpty())
            lines << p;
    const QString line = lines.isEmpty() ? (filename.isEmpty() ? provider : plain(filename)) : lines.first();

    // the languages it says it speaks, against the ones wanted (Settings ›
    // Playback): what is not said is taken for English, the usual original
    bool multi = false;
    QList<Languages::Wanted> subtitleLanguages;
    const QList<Languages::Wanted> spoken = Languages::spokenIn(text, &multi, &subtitleLanguages);
    const QList<Languages::Wanted> wanted = Languages::parse(m_settings->audioLanguage());
    int langFit = 1;
    int langRank = Languages::bestRank(spoken, wanted, &langFit);
    bool langAssumed = false;
    if (langRank < 0 && spoken.isEmpty() && !wanted.isEmpty()) {
        langRank = Languages::bestRank({Languages::Wanted{QLocale::English, QString()}}, wanted, &langFit);
        langAssumed = langRank >= 0;
    }
    QStringList spokenNames;
    for (const Languages::Wanted &l : spoken)
        if (spokenNames.size() < 3 && !spokenNames.contains(Languages::shortName(l)))
            spokenNames << Languages::shortName(l);
    if (multi && spoken.size() < 2)
        spokenNames << QStringLiteral("MULTI");

    // (its subtitles, said apart: "SUB ES/EN")
    QStringList subtitleNames;
    for (const Languages::Wanted &l : subtitleLanguages)
        if (subtitleNames.size() < 3 && !subtitleNames.contains(Languages::shortName(l)))
            subtitleNames << Languages::shortName(l);
    QStringList chips;
    if (!spokenNames.isEmpty()) chips << spokenNames.join(QLatin1Char('/'));
    if (!subtitleNames.isEmpty()) chips << QStringLiteral("SUB ") + subtitleNames.join(QLatin1Char('/'));
    if (!t.quality.isEmpty()) chips << t.quality;
    if (!t.hdr.isEmpty()) chips << t.hdr;
    if (!t.audio.isEmpty()) chips << t.audio;
    if (!t.codec.isEmpty()) chips << t.codec;
    // protected (PlayReady, Widevine, FairPlay): only an add-on of ARIS's own may ask
    // for it, its licence server checked as it came (NativeAddons::safe)
    QVariantMap drm;
    if (kind == u"direct" && NativeAddons::isNative(addon.url) && s.value(QStringLiteral("drm")).isObject()) {
        const QJsonObject d = s.value(QStringLiteral("drm")).toObject();
        QVariantMap licenceHeaders;
        const QJsonObject h = d.value(QStringLiteral("headers")).toObject();
        for (auto it = h.constBegin(); it != h.constEnd(); ++it)
            licenceHeaders.insert(it.key(), it.value().toString());
        drm = {{QStringLiteral("system"), d.value(QStringLiteral("system")).toString()},
               {QStringLiteral("licenseUrl"), d.value(QStringLiteral("licenseUrl")).toString()},
               {QStringLiteral("headers"), licenceHeaders},
               {QStringLiteral("robustness"), d.value(QStringLiteral("robustness")).toString()},
               {QStringLiteral("certificateUrl"), d.value(QStringLiteral("certificateUrl")).toString()},
               {QStringLiteral("request"), d.value(QStringLiteral("request")).toString()},
               {QStringLiteral("contentId"), d.value(QStringLiteral("contentId")).toString()}};
        chips << QStringLiteral("DRM");
    }
    QStringList facts;
    if (t.size > 0) facts << sizeText(t.size);
    if (kind == u"torrent" && t.seeders >= 0) facts << tr("%n seeds", nullptr, t.seeders);
    if (t.cached) facts << tr("Instant");
    facts << (kind == u"torrent" ? tr("Torrent") : kind == u"direct" ? tr("Direct")
              : kind == u"youtube" ? QStringLiteral("YouTube") : kind == u"mega" ? QStringLiteral("MEGA")
              : kind == u"web" ? tr("From a website") : tr("In the browser"));

    QVariantMap headers;
    const QJsonObject request = hints.value(QStringLiteral("proxyHeaders")).toObject().value(QStringLiteral("request")).toObject();
    for (auto it = request.constBegin(); it != request.constEnd(); ++it)
        headers.insert(it.key(), it.value().toString());
    QStringList trackers;
    for (const QString &src : strings(s.value(QStringLiteral("sources")))) {
        // "tracker:udp://…", or the tracker's address alone ("dht:…" is not one)
        const QString t = src.startsWith(QLatin1String("tracker:")) ? src.mid(8) : src;
        if (t.startsWith(QLatin1String("udp://")) || t.startsWith(QLatin1String("http://"))
            || t.startsWith(QLatin1String("https://")) || t.startsWith(QLatin1String("wss://")))
            trackers << t;
    }

    QVariantMap out{
        {QStringLiteral("addon"), plain(addon.manifest.value(QStringLiteral("name")).toString())},
        {QStringLiteral("provider"), provider.isEmpty() ? plain(addon.manifest.value(QStringLiteral("name")).toString()) : provider},
        {QStringLiteral("line"), line},
        {QStringLiteral("details"), lines.mid(1).join(QStringLiteral(" · "))},
        {QStringLiteral("kind"), kind},
        {QStringLiteral("url"), url},
        {QStringLiteral("infoHash"), infoHash},
        {QStringLiteral("fileIdx"), s.contains(QStringLiteral("fileIdx")) ? s.value(QStringLiteral("fileIdx")).toInt(-1) : -1},
        {QStringLiteral("ytId"), s.value(QStringLiteral("ytId")).toString()},
        {QStringLiteral("externalUrl"), s.value(QStringLiteral("externalUrl")).toString()},
        {QStringLiteral("filename"), filename},
        {QStringLiteral("bingeGroup"), hints.value(QStringLiteral("bingeGroup")).toString()},
        {QStringLiteral("headers"), headers},
        {QStringLiteral("trackers"), trackers},
        {QStringLiteral("quality"), t.quality},
        {QStringLiteral("chips"), chips},
        {QStringLiteral("facts"), facts},
        {QStringLiteral("size"), t.size},
        {QStringLiteral("seeders"), t.seeders},
        {QStringLiteral("cached"), t.cached},
        {QStringLiteral("order"), order},
    };
    if (!drm.isEmpty())
        out.insert(QStringLiteral("drm"), drm);
    // for the score
    out.insert(QStringLiteral("_rank"), t.rank);
    out.insert(QStringLiteral("_hdr"), t.hdr);
    out.insert(QStringLiteral("_atmos"), t.audio == u"Atmos");
    out.insert(QStringLiteral("_poor"), t.poor);
    out.insert(QStringLiteral("_langWanted"), !wanted.isEmpty());
    out.insert(QStringLiteral("_langRank"), langRank);
    out.insert(QStringLiteral("_langFit"), langFit);
    out.insert(QStringLiteral("_langAssumed"), langAssumed);
    out.insert(QStringLiteral("_langMulti"), multi);
    out.insert(QStringLiteral("_langOther"), !spoken.isEmpty() && langRank < 0);
    out.insert(QStringLiteral("score"), score(out));
    return out;
}

// Settings › what plays first: 0 the best picture, 1 lighter files, 2 what starts soonest
double Addons::score(const QVariantMap &s) const
{
    const QString kind = s.value(QStringLiteral("kind")).toString();
    if (kind == u"external")
        return -100000;
    const int prefer = m_settings->addonPreference();
    double rank = s.value(QStringLiteral("_rank")).toDouble();
    if (rank <= 0)
        rank = 2.5; // unknown: probably fine
    const QString hdr = s.value(QStringLiteral("_hdr")).toString();
    const double gb = s.value(QStringLiteral("size")).toDouble() / (1024.0 * 1024 * 1024);
    const int seeders = s.value(QStringLiteral("seeders")).toInt();
    const bool cached = s.value(QStringLiteral("cached")).toBool();
    const bool direct = kind == u"direct" || kind == u"youtube" || kind == u"mega";
    double v = 0;
    if (prefer == 3) {
        // all three at once: the picture, how many share it (a direct or
        // cached link counts as plenty), and the size
        const double peers = (direct || cached) ? 380 : seeders > 0 ? 60 * std::log2(1.0 + std::min(seeders, 500)) : 0;
        v = rank * 100 + peers - gb * 10 + (hdr.isEmpty() ? 0 : 6);
    } else if (prefer == 1) {
        v = (rank > 3 ? 2.5 : rank) * 100 - gb * 8;
    } else if (prefer == 2) {
        v = rank * 40 + (direct ? 300 : 0) + (cached ? 300 : 0);
    } else {
        v = rank * 100 + (hdr == u"Dolby Vision" ? 14 : hdr.isEmpty() ? 0 : 10)
            + (s.value(QStringLiteral("_atmos")).toBool() ? 4 : 0);
    }
    if (kind == u"torrent") {
        if (seeders == 0)
            v -= 400;
        else if (seeders > 0)
            v += std::min(seeders, 500) / 25.0;
    }
    if (direct || cached)
        v += 30;
    if (kind == u"youtube") // mostly trailers
        v -= 150;
    if (kind == u"web") // slower to start, and not always there
        v -= 120;
    if (kind == u"mega") // its free transfer runs out
        v -= 20;
    if (s.value(QStringLiteral("_poor")).toBool())
        v -= 500;
    // in the languages wanted, the first one most (Settings › Playback);
    // dubbed only into others, much less
    if (s.value(QStringLiteral("_langWanted")).toBool()) {
        const int r = s.value(QStringLiteral("_langRank")).toInt();
        const bool assumed = s.value(QStringLiteral("_langAssumed")).toBool();
        const bool multi = s.value(QStringLiteral("_langMulti")).toBool();
        if (r >= 0) {
            // (another variety of it — Latin American Spanish for someone
            // in Spain or Europe — still counts, well after one's own)
            const int fit = assumed ? 1 : s.value(QStringLiteral("_langFit")).toInt();
            v += (r == 0 ? 320 : r == 1 ? 160 : 80) * (assumed ? 0.6 : 1.0) * (fit == 0 ? 0.3 : 1.0);
            v += fit == 2 ? 40 : 0;
        } else if (s.value(QStringLiteral("_langOther")).toBool() && !multi) {
            v -= 250;
        } else if (multi) {
            v += 40;
        }
    }
    return v - s.value(QStringLiteral("order")).toInt() * 0.001; // the add-ons' own order breaks ties
}

bool Addons::autoPlayable(const QVariantMap &stream) const
{
    const QString kind = stream.value(QStringLiteral("kind")).toString();
    if (kind == u"external")
        return false;
    if (kind == u"web" || kind == u"youtube")
        return m_hosts && m_hosts->helperReady();
    if (kind == u"mega")
        return m_hosts && m_hosts->megaSupported();
    return true;
}

void Addons::megaFailed(const QString &error)
{
    const QString provider = m_playing.value(QStringLiteral("provider")).toString();
    qWarning().noquote() << "add-on MEGA link did not open:" << error;
    if (!m_fallbacks.isEmpty()) {
        emit retrying();
        start(m_fallbacks.takeFirst().toMap(), m_current);
        return;
    }
    m_current.clear();
    emit currentChanged();
    emit playFailed(provider.isEmpty() ? tr("The link did not open: %1.").arg(error) : tr("%1’s link did not open: %2.").arg(provider, error));
}

int Addons::streams(const QString &type, const QString &videoId)
{
    const int request = m_next++;
    // (links are being looked up: one may be a torrent, opened in a moment)
    if (m_torrents)
        m_torrents->warmUp();
    StreamQuery &q = m_streamQueries[request];
    int addonIndex = 0;
    for (const Addon &a : m_addons) {
        ++addonIndex;
        if (!a.enabled || !supports(a.manifest, QStringLiteral("stream"), type, videoId))
            continue;
        ++q.pending;
        const QString url = a.url;
        const int base = addonIndex * 1000;
        const QString link = resourceUrl(a, QStringLiteral("stream"), type, videoId);
        Http::get(link, {}, this, [this, request, url, link, base](int status, const QByteArray &body, const QString &error) {
            auto it = m_streamQueries.find(request);
            if (it == m_streamQueries.end())
                return;
            --it->pending;
            const Addon *a = addonByUrl(url);
            if (status == 200 && a) {
                QString why;
                const QJsonArray list = parse(body, &why).value(QStringLiteral("streams")).toArray();
                int i = 0;
                for (const QJsonValue &v : list) {
                    const QVariantMap s = stream(v.toObject(), *a, base + i++);
                    if (!s.isEmpty())
                        it->streams.append(s);
                }
                if (!why.isEmpty())
                    it->errors << plain(a->manifest.value(QStringLiteral("name")).toString()) + QStringLiteral(": ") + why;
            } else {
                const QString name = a ? plain(a->manifest.value(QStringLiteral("name")).toString()) : QUrl(url).host();
                it->errors << name + QStringLiteral(": ") + httpError(status, error);
                qWarning().noquote() << "add-on links:" << redact(link) << status << error;
            }
            std::stable_sort(it->streams.begin(), it->streams.end(), [](const QVariant &x, const QVariant &y) {
                return x.toMap().value(QStringLiteral("score")).toDouble() > y.toMap().value(QStringLiteral("score")).toDouble();
            });
            const bool done = it->pending == 0;
            const QVariantList streams = it->streams;
            const QStringList errors = it->errors;
            if (done)
                m_streamQueries.erase(it);
            emit streamsReady(request, streams, done);
            if (done && !errors.isEmpty())
                emit streamsFailed(request, errors);
        });
    }
    if (q.pending == 0) {
        m_streamQueries.remove(request);
        QMetaObject::invokeMethod(this, [this, request] { emit streamsReady(request, {}, true); }, Qt::QueuedConnection);
    }
    return request;
}

bool Addons::canFindSubtitles(const QString &type, const QString &videoId) const
{
    for (const Addon &a : m_addons)
        if (a.enabled && supports(a.manifest, QStringLiteral("subtitles"), type, videoId))
            return true;
    return false;
}

int Addons::subtitles(const QString &type, const QString &videoId, const QVariantMap &extra)
{
    const int request = m_next++;
    auto pending = std::make_shared<int>(0);
    auto found = std::make_shared<QVariantList>();
    for (const Addon &a : m_addons) {
        if (!a.enabled || !supports(a.manifest, QStringLiteral("subtitles"), type, videoId))
            continue;
        ++*pending;
        const QString name = plain(a.manifest.value(QStringLiteral("name")).toString());
        const QString link = resourceUrl(a, QStringLiteral("subtitles"), type, videoId, extra);
        Http::get(link, {}, this, [this, request, pending, found, name, link](int status, const QByteArray &body, const QString &error) {
            --*pending;
            if (status == 200) {
                QString why;
                for (const QJsonValue &v : parse(body, &why).value(QStringLiteral("subtitles")).toArray()) {
                    const QJsonObject o = v.toObject();
                    const QString url = o.value(QStringLiteral("url")).toString();
                    if (url.isEmpty())
                        continue;
                    found->append(QVariantMap{
                        {QStringLiteral("url"), url},
                        {QStringLiteral("lang"), o.value(QStringLiteral("lang")).toString()},
                        {QStringLiteral("id"), o.value(QStringLiteral("id")).toVariant().toString()},
                        {QStringLiteral("addon"), name},
                    });
                }
            } else {
                qWarning().noquote() << "add-on subtitles:" << redact(link) << status << error;
            }
            emit subtitlesReady(request, *found, *pending == 0);
        });
    }
    if (*pending == 0)
        QMetaObject::invokeMethod(this, [this, request] { emit subtitlesReady(request, {}, true); }, Qt::QueuedConnection);
    return request;
}

// ---- playing ------------------------------------------------------------------

void Addons::play(const QVariantMap &stream, const QVariantMap &item)
{
    m_fallbacks.clear(); // the one chosen, and no other
    start(stream, item);
}

void Addons::start(const QVariantMap &stream, const QVariantMap &itemIn)
{
    QVariantMap item = itemIn;
    const QString kind = stream.value(QStringLiteral("kind")).toString();
    if (kind == u"external") {
        QDesktopServices::openUrl(QUrl(stream.value(QStringLiteral("externalUrl")).toString()));
        return;
    }
    // a website's video, and yt-dlp not here: offered first
    if ((kind == u"web" || kind == u"youtube") && !(m_hosts && m_hosts->helperReady())) {
        emit helperWanted(stream, itemIn);
        return;
    }
    QString title = item.value(QStringLiteral("title")).toString();
    if (title.isEmpty())
        title = item.value(QStringLiteral("name")).toString();
    const QString videoId = (item.value(QStringLiteral("videoId")).toString().isEmpty() ? item.value(QStringLiteral("id")).toString() : item.value(QStringLiteral("videoId")).toString());
    item.insert(QStringLiteral("videoId"), videoId);
    double start = item.value(QStringLiteral("start")).toDouble();
    if (start <= 0) {
        // where it was left, unless it was finished
        const QVariantMap p = m_progress.value(videoId);
        if (!p.value(QStringLiteral("watched")).toBool())
            start = p.value(QStringLiteral("position")).toDouble();
    }
    m_current = item;
    m_playing = stream;
    ++m_serial;
    emit currentChanged();
    // a series' episodes (names, stills) for the queue of its torrent
    const QString metaId = item.value(QStringLiteral("id")).toString();
    if (item.value(QStringLiteral("type")).toString() == u"series" && !metaId.isEmpty() && !m_metaCache.contains(metaId))
        meta(QStringLiteral("series"), metaId, item.value(QStringLiteral("addonUrl")).toString());
    m_expectUrl.clear();
    m_expectHash.clear();
    m_expectFile = -1;
    m_pendingStart = 0;
    m_active = false;

    if (kind == u"torrent") {
        const QString hash = stream.value(QStringLiteral("infoHash")).toString();
        QString magnet = stream.value(QStringLiteral("url")).toString();
        if (!magnet.startsWith(QLatin1String("magnet:"))) {
            magnet = QStringLiteral("magnet:?xt=urn:btih:") + hash;
            const QString dn = stream.value(QStringLiteral("filename")).toString();
            magnet += QStringLiteral("&dn=") + encode(dn.isEmpty() ? title : dn);
            for (const QVariant &tr : stream.value(QStringLiteral("trackers")).toList())
                magnet += QStringLiteral("&tr=") + encode(tr.toString());
        }
        m_expectHash = hash;
        m_expectFile = stream.contains(QStringLiteral("fileIdx")) ? stream.value(QStringLiteral("fileIdx")).toInt() : -1;
        m_torrentItem = item;
        m_torrentHash = hash;
        m_pendingStart = start;
        m_torrents->open(QUrl(magnet), m_expectFile);
        if (!m_torrents->lastOpened().isEmpty()) {
            m_expectHash = m_torrents->lastOpened();
            m_torrentHash = m_expectHash;
        }
    } else if (kind == u"mega") {
        // what the link holds first (a folder: its first video)
        m_torrentItem.clear();
        m_torrentHash.clear();
        m_expectUrl = stream.value(QStringLiteral("url")).toString();
        const int serial = m_serial;
        m_hosts->resolveMega(m_expectUrl, this, [this, serial, title, start](const QStringList &urls, const QStringList &, const QString &error) {
            if (serial != m_serial)
                return; // something else was played meanwhile
            if (urls.isEmpty()) {
                megaFailed(error);
                return;
            }
            m_expectUrl = urls.first();
            m_player->openStream(urls.first(), title, {}, start);
        });
    } else {
        m_torrentItem.clear();
        m_torrentHash.clear();
        const QString url = kind == u"youtube"
                                ? QStringLiteral("https://www.youtube.com/watch?v=") + stream.value(QStringLiteral("ytId")).toString()
                            : kind == u"web" ? QStringLiteral("ytdl://") + stream.value(QStringLiteral("externalUrl")).toString()
                                             : stream.value(QStringLiteral("url")).toString();
        m_expectUrl = url;
        if (stream.contains(QStringLiteral("drm")))
            m_player->openProtected({{QStringLiteral("url"), url},
                                     {QStringLiteral("title"), title},
                                     {QStringLiteral("start"), start},
                                     {QStringLiteral("drm"), stream.value(QStringLiteral("drm"))}});
        else
            m_player->openStream(url, title, stream.value(QStringLiteral("headers")).toMap(), start);
    }
}

QVariantMap Addons::offlineStream(const QString &videoId) const
{
    const QString file = m_offline && !videoId.isEmpty() ? m_offline(videoId) : QString();
    if (file.isEmpty())
        return {};
    return {{QStringLiteral("addon"), tr("On this computer")},
            {QStringLiteral("provider"), tr("On this computer")},
            {QStringLiteral("line"), QFileInfo(file).fileName()},
            {QStringLiteral("kind"), QStringLiteral("direct")},
            {QStringLiteral("url"), QUrl::fromLocalFile(file).toString()},
            {QStringLiteral("offline"), true}};
}

void Addons::playBest(const QVariantMap &item)
{
    const QString type = item.value(QStringLiteral("type")).toString();
    const QString videoId = (item.value(QStringLiteral("videoId")).toString().isEmpty() ? item.value(QStringLiteral("id")).toString() : item.value(QStringLiteral("videoId")).toString());
    // downloaded: its file, with no add-on asked (and no connection needed)
    if (const QVariantMap offline = offlineStream(videoId); !offline.isEmpty()) {
        m_fallbacks.clear();
        start(offline, item);
        return;
    }
    QString title = item.value(QStringLiteral("title")).toString();
    if (title.isEmpty())
        title = item.value(QStringLiteral("name")).toString();
    emit looking(title);
    const int request = streams(type, videoId);
    m_best.insert(request, Best{item, false});
}

// the first links in: a moment more for the others, then the best of them
void Addons::streamsForBest(int request, const QVariantList &list, bool done)
{
    auto it = m_best.find(request);
    if (it == m_best.end() || it->done)
        return;
    const bool playable = std::any_of(list.cbegin(), list.cend(), [this](const QVariant &s) {
        return autoPlayable(s.toMap());
    });
    const bool first = !it->item.contains(QStringLiteral("_streams")) || it->item.value(QStringLiteral("_streams")).toList().isEmpty();
    it->item.insert(QStringLiteral("_streams"), list);
    if (done)
        finishBest(request);
    else if (playable && first)
        QTimer::singleShot(2500, this, [this, request] { finishBest(request); });
}

void Addons::finishBest(int request)
{
    auto it = m_best.find(request);
    if (it == m_best.end() || it->done)
        return;
    it->done = true;
    const QVariantList list = it->item.value(QStringLiteral("_streams")).toList();
    QVariantMap item = it->item;
    item.remove(QStringLiteral("_streams"));
    m_best.erase(it);
    // the best, and the next ones in case it does not open
    QVariantList playable;
    QVariantMap website;
    for (const QVariant &v : list) {
        if (autoPlayable(v.toMap()))
            playable << v;
        else if (website.isEmpty() && v.toMap().value(QStringLiteral("kind")).toString() == u"web")
            website = v.toMap();
    }
    if (!playable.isEmpty()) {
        m_fallbacks = playable.mid(1, 3);
        start(playable.first().toMap(), item);
        return;
    }
    // only websites' videos: yt-dlp offered for them
    if (!website.isEmpty()) {
        emit helperWanted(website, item);
        return;
    }
    emit playFailed(list.isEmpty() ? tr("Your add-ons have no links for it.")
                                   : tr("Its links only open in the browser: choose one in Sources."));
}

// the link did not open: the next best one, or say why (its server's answer
// says more than the player's "loading failed")
void Addons::linkFailed(const QString &path, const QString &error)
{
    if (m_current.isEmpty() || m_expectUrl.isEmpty())
        return;
    // (a website's video: yt-dlp gives mpv its own addresses for it)
    const QString kind = m_playing.value(QStringLiteral("kind")).toString();
    const bool website = kind == u"web" || kind == u"youtube";
    if (!website && path != m_expectUrl && QUrl(path).toString() != QUrl(m_expectUrl).toString())
        return;
    const QString url = m_expectUrl;
    const QString provider = m_playing.value(QStringLiteral("provider")).toString();
    const QVariantMap item = m_current;
    if (!m_fallbacks.isEmpty()) {
        // no time lost: the next one at once
        qWarning().noquote() << "add-on link did not open:" << redact(url) << error;
        emit retrying();
        start(m_fallbacks.takeFirst().toMap(), item);
        return;
    }
    // read here, or through yt-dlp: nothing to ask a server
    if (website || kind == u"mega") {
        qWarning().noquote() << "add-on link did not open:" << redact(url) << error;
        m_current.clear();
        emit currentChanged();
        const QString why = website ? tr("the website’s video could not be read") : tr("the player could not read what it sends");
        emit playFailed(provider.isEmpty() ? tr("The link did not open: %1.").arg(why) : tr("%1’s link did not open: %2.").arg(provider, why));
        return;
    }
    const int serial = m_serial;
    QStringList headers{QStringLiteral("Range: bytes=0-0")};
    const QVariantMap h = m_playing.value(QStringLiteral("headers")).toMap();
    for (auto it = h.cbegin(); it != h.cend(); ++it)
        headers << it.key() + QStringLiteral(": ") + it.value().toString();
    Http::get(url, headers, this, [this, url, provider, serial, error](int status, const QByteArray &body, const QString &netError) {
        if (serial != m_serial)
            return; // something else was played meanwhile
        qWarning().noquote() << "add-on link did not open:" << redact(url) << status << netError << error;
        QString why;
        if (status >= 400) {
            why = tr("its server answered %1").arg(status);
            const QString text = QString::fromUtf8(body).simplified();
            if (!text.isEmpty() && text.size() <= 80 && !text.contains(QLatin1Char('<')) && !text.contains(QLatin1Char('{')))
                why += QStringLiteral(" (“") + text + QStringLiteral("”)");
        } else if (status == 0 && !netError.isEmpty() && netError != u"answer too large") {
            why = tr("no answer from its server");
        } else {
            why = tr("the player could not read what it sends");
        }
        m_current.clear();
        emit currentChanged();
        emit playFailed(provider.isEmpty() ? tr("The link did not open: %1.").arg(why)
                                           : tr("%1’s link did not open: %2.").arg(provider, why));
    }, 64 * 1024, 15000);
}

QVariantMap Addons::queueInfo(const QString &filename) const
{
    // a link put in the queue (queueBest)
    if (const auto q = m_queued.constFind(filename); q != m_queued.constEnd()) {
        const QVariantMap item = q->value(QStringLiteral("item")).toMap();
        QVariantMap out;
        const QString background = item.value(QStringLiteral("background")).toString();
        out.insert(QStringLiteral("image"), background.isEmpty() ? item.value(QStringLiteral("poster")).toString() : background);
        const int season = item.value(QStringLiteral("season")).toInt(), episode = item.value(QStringLiteral("episode")).toInt();
        if (episode > 0) {
            out.insert(QStringLiteral("title"), item.value(QStringLiteral("episodeTitle")).toString().isEmpty()
                                                    ? item.value(QStringLiteral("name")).toString() : item.value(QStringLiteral("episodeTitle")).toString());
            out.insert(QStringLiteral("detail"), item.value(QStringLiteral("name")).toString() + QStringLiteral(" · S%1 E%2").arg(season).arg(episode));
        } else {
            out.insert(QStringLiteral("title"), item.value(QStringLiteral("name")).toString());
        }
        return out;
    }
    if (m_torrentItem.isEmpty() || !filename.startsWith(QLatin1String(TorrentEngine::kProtocol))
        || QUrl(filename).host().toLower() != m_torrentHash)
        return {};
    QVariantMap out;
    const QString background = m_torrentItem.value(QStringLiteral("background")).toString();
    out.insert(QStringLiteral("image"), background.isEmpty() ? m_torrentItem.value(QStringLiteral("poster")).toString() : background);
    const QVariantMap found = episodeFor(filename);
    if (found.isEmpty())
        return out;
    const QString title = found.value(QStringLiteral("title")).toString();
    const int season = found.value(QStringLiteral("season")).toInt(), episode = found.value(QStringLiteral("episode")).toInt();
    if (!title.isEmpty())
        out.insert(QStringLiteral("title"), title);
    out.insert(QStringLiteral("detail"), QStringLiteral("S%1 E%2").arg(season).arg(episode));
    // what the player calls it while it plays (as the add-on's page does)
    out.insert(QStringLiteral("fullTitle"), QStringLiteral("%1 · S%2 · E%3").arg(m_torrentItem.value(QStringLiteral("name")).toString()).arg(season).arg(episode)
                                                + (title.isEmpty() ? QString() : QStringLiteral(" · ") + title));
    const QString still = found.value(QStringLiteral("thumbnail")).toString();
    if (!still.isEmpty())
        out.insert(QStringLiteral("image"), still);
    return out;
}

QVariantMap Addons::episodeFor(const QString &filename) const
{
    if (m_torrentItem.isEmpty() || QUrl(filename).host().toLower() != m_torrentHash)
        return {};
    const QVariantList videos = m_metaCache.value(m_torrentItem.value(QStringLiteral("id")).toString()).value(QStringLiteral("videos")).toList();
    if (videos.isEmpty())
        return {};
    // which episode the file is: S01E04, 1x04, E04 / Ep 4, "Show - 04", or its last number
    const QString name = m_torrents->titleFor(filename);
    int season = -1, episode = -1;
    static const QRegularExpression se(QStringLiteral("(?:^|[^a-z0-9])s(\\d{1,2})[ ._-]*e(\\d{1,4})(?![0-9])"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression x(QStringLiteral("(?:^|[^0-9])(\\d{1,2})x(\\d{1,3})(?![0-9])"));
    static const QRegularExpression ep(QStringLiteral("(?:^|[^a-z])(?:e|ep|episode|episodio|cap|capitulo|capítulo)[ ._-]*(\\d{1,4})(?![0-9])"),
                                       QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression dash(QStringLiteral("\\s-\\s(\\d{1,4})(?![0-9pi])"), QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression number(QStringLiteral("(?<![0-9a-z])(\\d{1,4})(?![0-9pi])"), QRegularExpression::CaseInsensitiveOption);
    if (auto m = se.match(name); m.hasMatch()) {
        season = m.captured(1).toInt();
        episode = m.captured(2).toInt();
    } else if (auto m2 = x.match(name); m2.hasMatch()) {
        season = m2.captured(1).toInt();
        episode = m2.captured(2).toInt();
    } else if (auto m3 = ep.match(name); m3.hasMatch()) {
        episode = m3.captured(1).toInt();
    } else if (auto m4 = dash.match(name); m4.hasMatch()) {
        episode = m4.captured(1).toInt();
    } else {
        auto it = number.globalMatch(name);
        while (it.hasNext()) {
            const int n = it.next().captured(1).toInt();
            if (n == 264 || n == 265 || n == 480 || n == 720 || n == 1080 || n == 2160 || (n >= 1900 && n <= 2100))
                continue;
            episode = n;
        }
    }
    if (episode < 0)
        return {};
    const int preferred = season >= 0 ? season : m_torrentItem.value(QStringLiteral("season")).toInt();
    QVariantMap found;
    for (const QVariant &v : videos) {
        const QVariantMap video = v.toMap();
        if (video.value(QStringLiteral("episode")).toInt() != episode)
            continue;
        const int s = video.value(QStringLiteral("season")).toInt();
        if (s == preferred)
            return video;
        if (season < 0 && (found.isEmpty() || s == 1))
            found = video;
    }
    return found;
}

// ---- where each one was left ------------------------------------------------------

void Addons::loadProgress()
{
    QFile f(dataFile(QStringLiteral("addon-progress.json")));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject all = QJsonDocument::fromJson(f.readAll()).object();
    for (auto it = all.constBegin(); it != all.constEnd(); ++it)
        m_progress.insert(it.key(), it.value().toObject().toVariantMap());
}

void Addons::saveProgress() const
{
    const Spent spent("saveProgress");
    QJsonObject all;
    for (auto it = m_progress.cbegin(); it != m_progress.cend(); ++it)
        all.insert(it.key(), QJsonObject::fromVariantMap(it.value()));
    QSaveFile f(dataFile(QStringLiteral("addon-progress.json")));
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(all).toJson(QJsonDocument::Compact));
        f.commit();
    }
}

// is what plays the item that was asked for?
void Addons::checkCurrent()
{
    const QUrl now = m_player->url();
    // a link that waited in the queue: its item plays now
    if (const auto q = m_queued.constFind(now.toString()); q != m_queued.constEnd()
        && now.toString() != QUrl(m_expectUrl).toString()) {
        if (m_active)
            saveProgress();
        m_current = q->value(QStringLiteral("item")).toMap();
        m_playing = q->value(QStringLiteral("stream")).toMap();
        m_expectUrl = now.toString();
        m_expectHash.clear();
        m_expectFile = -1;
        m_torrentItem.clear();
        m_torrentHash.clear();
        m_fallbacks.clear();
        m_pendingStart = 0;
        m_active = true;
        ++m_serial;
        emit currentChanged();
        return;
    }
    if (m_current.isEmpty() && m_torrentHash.isEmpty())
        return;
    bool match = false;
    if (!m_current.isEmpty() && !m_expectUrl.isEmpty()) {
        match = now.toString() == QUrl(m_expectUrl).toString() || now.toString(QUrl::FullyEncoded) == m_expectUrl;
    } else if (!m_torrentHash.isEmpty() && now.scheme() == QLatin1String(TorrentEngine::kProtocol)
               && now.host().toLower() == m_torrentHash) {
        const int file = now.path().section(QLatin1Char('/'), 1, 1).toInt();
        if (!m_current.isEmpty() && m_expectFile < 0)
            m_expectFile = file; // (the link did not say: the first file played is it)
        if (!m_current.isEmpty() && file == m_expectFile) {
            match = true;
        } else if (const QVariantMap v = episodeFor(now.toString()); !v.isEmpty()) {
            // another file of its torrent: the next episode, now the item
            if (m_active)
                saveProgress();
            m_current = m_torrentItem;
            m_current.insert(QStringLiteral("videoId"), v.value(QStringLiteral("id")));
            m_current.insert(QStringLiteral("season"), v.value(QStringLiteral("season")));
            m_current.insert(QStringLiteral("episode"), v.value(QStringLiteral("episode")));
            m_current.insert(QStringLiteral("episodeTitle"), v.value(QStringLiteral("title")));
            m_expectFile = file;
            m_pendingStart = 0;
            m_active = true;
            emit currentChanged();
            return;
        }
    }
    if (match == m_active)
        return;
    if (m_active)
        saveProgress();
    m_active = match;
    if (!match && !m_player->idle() && now.isValid() && !now.isEmpty()) {
        // something else plays now: the item is done with
        m_current.clear();
        m_pendingStart = 0;
        emit currentChanged();
    }
}

void Addons::noteTime()
{
    if (!m_active || m_current.isEmpty())
        return;
    const double position = m_player->time();
    const double duration = m_player->duration();
    // (a new file: its length can come in before the old position is gone)
    if (duration <= 0 || position < 0 || position > duration + 1)
        return;
    const QString videoId = m_current.value(QStringLiteral("videoId")).toString();
    QVariantMap p = m_progress.value(videoId);
    const bool watched = position / duration >= 0.93;
    p.insert(QStringLiteral("videoId"), videoId);
    p.insert(QStringLiteral("metaId"), m_current.value(QStringLiteral("id")).toString());
    p.insert(QStringLiteral("type"), m_current.value(QStringLiteral("type")).toString());
    for (const char *k : {"name", "poster", "background", "episodeTitle", "addonUrl"})
        p.insert(QString::fromLatin1(k), m_current.value(QString::fromLatin1(k)).toString());
    p.insert(QStringLiteral("season"), m_current.value(QStringLiteral("season")).toInt());
    p.insert(QStringLiteral("episode"), m_current.value(QStringLiteral("episode")).toInt());
    p.insert(QStringLiteral("position"), position);
    p.insert(QStringLiteral("duration"), duration);
    // (what plays it: the history's entry of the same, not shown twice)
    p.insert(QStringLiteral("url"), m_player->url().toString());
    // (seen to the end; started again, it stays seen until it is well under way)
    p.insert(QStringLiteral("watched"), watched || (p.value(QStringLiteral("watched")).toBool() && position < 60));
    p.insert(QStringLiteral("updated"), double(QDateTime::currentMSecsSinceEpoch()));
    const bool wasListed = m_progress.contains(videoId);
    m_progress.insert(videoId, p);
    if (!wasListed && m_unfollowed.remove(p.value(QStringLiteral("metaId")).toString()))
        saveSeries();
    if (!m_saveTimer.isActive())
        m_saveTimer.start();
    // the list changes when something starts, ends, or every minute or so
    static qint64 lastEmit = 0;
    const qint64 now = QDateTime::currentMSecsSinceEpoch();
    if (!wasListed || watched || now - lastEmit > 60000) {
        qCDebug(lcAddons) << "progress" << videoId << position << "/" << duration << (watched ? "seen" : "");
        lastEmit = now;
        if (m_held)
            m_heldNews = true;
        else
            emit progressChanged();
    }
}

QString Addons::artFor(const QString &url) const
{
    if (url.isEmpty())
        return QString();
    for (const QVariantMap &p : m_progress) {
        if (p.value(QStringLiteral("url")).toString() != url)
            continue;
        for (const char *key : {"background", "poster"}) {
            const QString art = p.value(QLatin1String(key)).toString();
            if (!art.isEmpty())
                return art;
        }
    }
    return QString();
}

QString Addons::playingArt() const
{
    // (a wide picture first: it fills the player while the video opens)
    for (const char *key : {"background", "poster"}) {
        const QString url = m_current.value(QLatin1String(key)).toString();
        if (!url.isEmpty())
            return url;
    }
    return QString();
}

// ---- the next episode ---------------------------------------------------------

QVariantMap Addons::nextEpisode() const
{
    if (m_current.value(QStringLiteral("type")).toString() != u"series")
        return {};
    const QString videoId = m_current.value(QStringLiteral("videoId")).toString();
    const QVariantList videos = m_metaCache.value(m_current.value(QStringLiteral("id")).toString()).value(QStringLiteral("videos")).toList();
    const QString today = QDate::currentDate().toString(Qt::ISODate);
    for (qsizetype i = 0; i + 1 < videos.size(); ++i) {
        if (videos.at(i).toMap().value(QStringLiteral("id")).toString() != videoId)
            continue;
        QVariantMap v = videos.at(i + 1).toMap();
        // (specials come last: not after the season finale)
        if (v.value(QStringLiteral("season")).toInt() == 0 && videos.at(i).toMap().value(QStringLiteral("season")).toInt() != 0)
            return {};
        const QString released = v.value(QStringLiteral("released")).toString();
        if (!released.isEmpty() && released > today)
            return {};
        v.insert(QStringLiteral("videoId"), v.value(QStringLiteral("id")));
        v.insert(QStringLiteral("name"), m_current.value(QStringLiteral("name")));
        return v;
    }
    return {};
}

void Addons::setContinuing(bool on)
{
    if (m_continuing == on)
        return;
    m_continuing = on;
    emit continuingChanged();
}

void Addons::prepareNextEpisode()
{
    const QVariantMap next = nextEpisode();
    const QString id = next.value(QStringLiteral("videoId")).toString();
    if (id.isEmpty() || id == m_nextFor)
        return;
    m_nextFor = id;
    m_nextStreams.clear();
    m_nextDone = false;
    m_nextWanted = false;
    // downloaded: its file, nothing to look for
    if (const QVariantMap offline = offlineStream(id); !offline.isEmpty()) {
        m_nextStreams = {offline};
        m_nextDone = true;
        return;
    }
    const int request = streams(QStringLiteral("series"), id);
    // (a connection of its own: these answers are not for playBest)
    auto conn = std::make_shared<QMetaObject::Connection>();
    *conn = connect(this, &Addons::streamsReady, this, [this, request, id, conn](int r, const QVariantList &list, bool done) {
        if (r != request)
            return;
        if (m_nextFor != id) {
            disconnect(*conn);
            return;
        }
        m_nextStreams = list;
        m_nextDone = done;
        if (done)
            disconnect(*conn);
        if (m_nextWanted && (done || !list.isEmpty())) {
            // (asked while they came: the first answers do, a moment more for the others)
            if (done) {
                m_nextWanted = false;
                playNextEpisode();
            } else {
                QTimer::singleShot(2500, this, [this, id] {
                    if (m_nextWanted && m_nextFor == id) {
                        m_nextWanted = false;
                        playNextEpisode();
                    }
                });
            }
        }
    });
}

void Addons::holdNextEpisode()
{
    m_heldFor = m_current.value(QStringLiteral("videoId")).toString();
}

void Addons::playNextEpisode()
{
    const QVariantMap next = nextEpisode();
    const QString id = next.value(QStringLiteral("videoId")).toString();
    if (id.isEmpty())
        return;
    setContinuing(true);
    if (m_nextFor != id)
        prepareNextEpisode();
    if (m_nextStreams.isEmpty() && !m_nextDone) {
        m_nextWanted = true; // when they come
        emit looking(next.value(QStringLiteral("name")).toString() + QStringLiteral(" · ") + tr("S%1 · E%2").arg(next.value(QStringLiteral("season")).toInt()).arg(next.value(QStringLiteral("episode")).toInt()));
        return;
    }
    QVariantMap item = m_current;
    item.insert(QStringLiteral("videoId"), id);
    item.insert(QStringLiteral("season"), next.value(QStringLiteral("season")));
    item.insert(QStringLiteral("episode"), next.value(QStringLiteral("episode")));
    item.insert(QStringLiteral("episodeTitle"), next.value(QStringLiteral("title")));
    item.insert(QStringLiteral("title"), QStringLiteral("%1 · S%2 · E%3").arg(item.value(QStringLiteral("name")).toString())
                                             .arg(next.value(QStringLiteral("season")).toInt()).arg(next.value(QStringLiteral("episode")).toInt())
                                             + (next.value(QStringLiteral("title")).toString().isEmpty() ? QString()
                                                : QStringLiteral(" · ") + next.value(QStringLiteral("title")).toString()));
    item.remove(QStringLiteral("start"));
    startNext(item, m_nextStreams);
}

// the link most like the one that played: the same binge group (the add-on
// says these follow each other), else the same add-on and picture, else the best
void Addons::startNext(const QVariantMap &item, const QVariantList &streams)
{
    QVariantList playable;
    for (const QVariant &v : streams)
        if (autoPlayable(v.toMap()))
            playable << v;
    if (playable.isEmpty()) {
        emit playFailed(tr("Your add-ons have no links for the next episode."));
        return;
    }
    const QString group = m_playing.value(QStringLiteral("bingeGroup")).toString();
    const QString addon = m_playing.value(QStringLiteral("addon")).toString();
    const QString quality = m_playing.value(QStringLiteral("quality")).toString();
    qsizetype chosen = -1;
    if (!group.isEmpty())
        for (qsizetype i = 0; i < playable.size() && chosen < 0; ++i)
            if (playable.at(i).toMap().value(QStringLiteral("bingeGroup")).toString() == group)
                chosen = i;
    for (qsizetype i = 0; i < playable.size() && chosen < 0; ++i) {
        const QVariantMap s = playable.at(i).toMap();
        if (s.value(QStringLiteral("addon")).toString() == addon && s.value(QStringLiteral("quality")).toString() == quality
            && s.value(QStringLiteral("kind")) == m_playing.value(QStringLiteral("kind")))
            chosen = i;
    }
    if (chosen < 0)
        chosen = 0;
    const QVariantMap stream = playable.takeAt(chosen).toMap();
    m_fallbacks = playable.mid(0, 3);
    m_nextFor.clear();
    m_nextStreams.clear();
    m_heldFor.clear();
    qCInfo(lcAddons) << "next episode:" << item.value(QStringLiteral("videoId")).toString()
                     << (stream.value(QStringLiteral("bingeGroup")).toString() == group && !group.isEmpty() ? "same binge group" : "");
    start(stream, item);
}

void Addons::queueBest(const QVariantMap &itemIn, bool next)
{
    QVariantMap item = itemIn;
    const QString type = item.value(QStringLiteral("type")).toString();
    const QString videoId = item.value(QStringLiteral("videoId")).toString().isEmpty() ? item.value(QStringLiteral("id")).toString()
                                                                                         : item.value(QStringLiteral("videoId")).toString();
    item.insert(QStringLiteral("videoId"), videoId);
    QString title = item.value(QStringLiteral("title")).toString();
    if (title.isEmpty())
        title = item.value(QStringLiteral("name")).toString();
    const int request = streams(type, videoId);
    auto conn = std::make_shared<QMetaObject::Connection>();
    auto decided = std::make_shared<bool>(false);
    auto latest = std::make_shared<QVariantList>();
    const auto decide = [this, item, title, next, decided, latest, conn] {
        if (*decided)
            return;
        *decided = true;
        disconnect(*conn);
        QVariantMap chosen;
        bool torrents = false;
        for (const QVariant &v : std::as_const(*latest)) {
            const QVariantMap s = v.toMap();
            const QString kind = s.value(QStringLiteral("kind")).toString();
            torrents = torrents || kind == u"torrent";
            if (kind == u"direct") {
                chosen = s;
                break;
            }
        }
        if (chosen.isEmpty()) {
            emit playFailed(torrents ? tr("“%1” only has torrent links: they open when played, not from Up Next.").arg(title)
                                     : tr("Your add-ons have no links for it."));
            return;
        }
        const QString url = chosen.value(QStringLiteral("url")).toString();
        m_queued.insert(url, {{QStringLiteral("item"), item}, {QStringLiteral("stream"), chosen}});
        qCInfo(lcAddons) << "queued" << title << (next ? "next" : "last");
        m_player->enqueueStream(url, title, chosen.value(QStringLiteral("headers")).toMap(), next);
        emit queued(title, next);
    };
    *conn = connect(this, &Addons::streamsReady, this, [request, latest, decide, decided](int r, const QVariantList &list, bool done) {
        if (r != request || *decided)
            return;
        const bool first = latest->isEmpty();
        *latest = list;
        if (done)
            decide();
        else if (first && !list.isEmpty())
            QTimer::singleShot(2500, decide);
    });
}

QVariantMap Addons::playedFrom(const QString &url) const
{
    QVariantMap best;
    if (url.isEmpty())
        return best;
    for (const QVariantMap &p : m_progress)
        if (p.value(QStringLiteral("url")).toString() == url && !p.value(QStringLiteral("metaId")).toString().isEmpty()
            && p.value(QStringLiteral("updated")).toDouble() >= best.value(QStringLiteral("updated")).toDouble())
            best = p;
    return best;
}

QVariantList Addons::once(int which, QVariantList (Addons::*work)() const) const
{
    if (const auto known = m_lists.constFind(which); known != m_lists.constEnd())
        return *known;
    // (until something changes, or this turn of the interface ends)
    if (m_lists.isEmpty())
        QMetaObject::invokeMethod(const_cast<Addons *>(this), [this] { m_lists.clear(); }, Qt::QueuedConnection);
    const QVariantList list = (this->*work)();
    m_lists.insert(which, list);
    return list;
}
void Addons::setHeld(bool on)
{
    if (m_held == on)
        return;
    m_held = on;
    emit heldChanged();
    if (!on && m_heldNews) {
        m_heldNews = false;
        // (the series worked out now as well, not two seconds into the page)
        computeSeries();
        emit progressChanged();
        m_seriesLater.stop();
    }
}
QVariantList Addons::continueWatching() const { return once(0, &Addons::continueWatchingNow); }
QVariantList Addons::continueWatchingNow() const
{
    const Spent spent("continueWatching");
    QList<QVariantMap> list;
    for (const QVariantMap &p : m_progress) {
        if (p.value(QStringLiteral("watched")).toBool() || p.value(QStringLiteral("position")).toDouble() < 30)
            continue;
        list.append(p);
    }
    std::sort(list.begin(), list.end(), [](const QVariantMap &a, const QVariantMap &b) {
        return a.value(QStringLiteral("updated")).toDouble() > b.value(QStringLiteral("updated")).toDouble();
    });
    QVariantList out;
    QStringList seen; // a series once: its latest episode
    for (QVariantMap p : list) {
        const QString metaId = p.value(QStringLiteral("metaId")).toString();
        const QString group = p.value(QStringLiteral("type")).toString() == u"series" ? seriesGroup(metaId, p.value(QStringLiteral("name")).toString()) : metaId;
        if (seen.contains(group))
            continue;
        seen << group;
        const double duration = p.value(QStringLiteral("duration")).toDouble();
        p.insert(QStringLiteral("progress"), duration > 0 ? p.value(QStringLiteral("position")).toDouble() / duration : 0.0);
        // (played before its pictures were known: what its page, or the
        // calendar, has told since)
        for (const QString &art : {QStringLiteral("poster"), QStringLiteral("background")}) {
            if (!p.value(art).toString().isEmpty())
                continue;
            QString found = m_metaCache.value(metaId).value(art).toString();
            for (const QVariantList *list : {&m_series, &m_calendar})
                for (auto it = list->cbegin(); found.isEmpty() && it != list->cend(); ++it)
                    if (const QVariantMap e = it->toMap(); e.value(QStringLiteral("metaId")).toString() == metaId)
                        found = e.value(art).toString();
            if (!found.isEmpty())
                p.insert(art, found);
        }
        out.append(p);
        if (out.size() >= 20)
            break;
    }
    return out;
}

// ---- the series being watched: new episodes, and when the next one comes ----

QList<QVariantMap> Addons::followedSeries() const
{
    const Spent spent("followedSeries");
    QHash<QString, QVariantMap> latest;
    const double yearAgo = double(QDateTime::currentMSecsSinceEpoch()) - 365.0 * 24 * 3600 * 1000;
    for (const QVariantMap &p : m_progress) {
        if (p.value(QStringLiteral("type")).toString() != u"series")
            continue;
        const QString metaId = p.value(QStringLiteral("metaId")).toString();
        if (metaId.isEmpty() || m_unfollowed.contains(metaId) || p.value(QStringLiteral("updated")).toDouble() < yearAgo)
            continue;
        const auto it = latest.constFind(metaId);
        if (it == latest.constEnd() || it->value(QStringLiteral("updated")).toDouble() < p.value(QStringLiteral("updated")).toDouble())
            latest.insert(metaId, p);
    }
    QList<QVariantMap> out = latest.values();
    std::sort(out.begin(), out.end(), [](const QVariantMap &a, const QVariantMap &b) {
        return a.value(QStringLiteral("updated")).toDouble() > b.value(QStringLiteral("updated")).toDouble();
    });
    return out.mid(0, 30);
}

void Addons::checkSeries()
{
    if (m_checkingSeries)
        return;
    const QList<QVariantMap> followed = followedSeries();
    if (followed.isEmpty())
        return;
    m_checkingSeries = true;
    // one after another (the add-ons are not hurried), then worked out
    auto queue = std::make_shared<QList<QVariantMap>>(followed);
    auto step = std::make_shared<std::function<void()>>();
    std::weak_ptr<std::function<void()>> weak = step;
    *step = [this, queue, weak] {
        const auto self = weak.lock();
        if (!self)
            return;
        if (queue->isEmpty()) {
            m_checkingSeries = false;
            m_seriesChecked = QDateTime::currentMSecsSinceEpoch();
            qCDebug(lcAddons) << "series checked";
            saveSeries();
            computeSeries();
            return;
        }
        const QVariantMap s = queue->takeFirst();
        const int request = meta(QStringLiteral("series"), s.value(QStringLiteral("metaId")).toString(),
                                 s.value(QStringLiteral("addonUrl")).toString());
        auto connection = std::make_shared<QMetaObject::Connection>();
        *connection = connect(this, &Addons::metaReady, this, [this, request, connection, self](int r, const QVariantMap &, const QString &) {
            if (r != request)
                return;
            disconnect(*connection);
            QTimer::singleShot(250, this, [self] { (*self)(); });
        });
    };
    (*step)();
}

void Addons::computeSeries()
{
    const Spent spent("computeSeries");
    const QString today = QDate::currentDate().toString(Qt::ISODate);
    const QString twoWeeksAgo = QDate::currentDate().addDays(-14).toString(Qt::ISODate);
    // (the calendar's: about three months either way)
    const QString from = QDate::currentDate().addDays(-100).toString(Qt::ISODate);
    const QString until = QDate::currentDate().addDays(100).toString(Qt::ISODate);
    QHash<QString, QVariantMap> before;
    for (const QVariant &v : std::as_const(m_series))
        before.insert(v.toMap().value(QStringLiteral("metaId")).toString(), v.toMap());
    QHash<QString, QVariantList> daysBefore;
    for (const QVariant &v : std::as_const(m_calendar))
        daysBefore[v.toMap().value(QStringLiteral("metaId")).toString()] << v;
    QVariantList fresh, coming, days;
    for (const QVariantMap &s : followedSeries()) {
        const QString metaId = s.value(QStringLiteral("metaId")).toString();
        const auto cached = m_metaCache.constFind(metaId);
        if (cached == m_metaCache.constEnd()) {
            // not asked yet this time: as it was
            if (before.contains(metaId)) {
                QVariantMap b = before.value(metaId);
                b.insert(QStringLiteral("watched"), s.value(QStringLiteral("updated")));
                (b.value(QStringLiteral("toWatch")).toInt() > 0 ? fresh : coming).append(b);
            }
            days << daysBefore.value(metaId);
            continue;
        }
        // its episodes on the calendar (no specials)
        for (const QVariant &v : cached->value(QStringLiteral("videos")).toList()) {
            const QVariantMap e = v.toMap();
            const QString released = e.value(QStringLiteral("released")).toString();
            if (e.value(QStringLiteral("season")).toInt() <= 0 || released.size() < 10 || released < from || released > until)
                continue;
            days << QVariantMap{
                {QStringLiteral("metaId"), metaId},
                {QStringLiteral("addonUrl"), s.value(QStringLiteral("addonUrl"))},
                {QStringLiteral("name"), cached->value(QStringLiteral("name"), s.value(QStringLiteral("name")))},
                {QStringLiteral("poster"), cached->value(QStringLiteral("poster"), s.value(QStringLiteral("poster")))},
                {QStringLiteral("background"), cached->value(QStringLiteral("background"), s.value(QStringLiteral("background")))},
                {QStringLiteral("videoId"), e.value(QStringLiteral("id"))},
                {QStringLiteral("season"), e.value(QStringLiteral("season"))},
                {QStringLiteral("episode"), e.value(QStringLiteral("episode"))},
                {QStringLiteral("title"), e.value(QStringLiteral("title"))},
                {QStringLiteral("released"), released.left(10)},
                {QStringLiteral("thumbnail"), e.value(QStringLiteral("thumbnail"))},
            };
        }
        // its episodes in order (no specials), and the furthest one started or seen
        QVariantList ordered;
        for (const QVariant &v : cached->value(QStringLiteral("videos")).toList())
            if (v.toMap().value(QStringLiteral("season")).toInt() > 0)
                ordered << v;
        // (seen, or well under way: one marked unwatched by hand is back at
        // its start, and does not count)
        // (only those: from its first episode)
        int furthest = -1;
        bool any = false;
        for (int i = 0; i < ordered.size(); ++i) {
            const auto p = m_progress.constFind(ordered.at(i).toMap().value(QStringLiteral("id")).toString());
            if (p == m_progress.constEnd())
                continue;
            any = true;
            if (p->value(QStringLiteral("watched")).toBool() || p->value(QStringLiteral("position")).toDouble() >= 30)
                furthest = i;
        }
        if (!any)
            continue;
        int toWatch = 0;
        QVariantMap next, upcoming;
        for (int i = furthest + 1; i < ordered.size(); ++i) {
            const QVariantMap v = ordered.at(i).toMap();
            const QString released = v.value(QStringLiteral("released")).toString();
            if (!released.isEmpty() && released > today) {
                upcoming = v;
                break;
            }
            if (m_progress.value(v.value(QStringLiteral("id")).toString()).value(QStringLiteral("watched")).toBool())
                continue;
            ++toWatch;
            if (next.isEmpty())
                next = v;
        }
        if (toWatch == 0 && upcoming.isEmpty())
            continue; // up to date, and nothing announced
        const auto episode = [](const QVariantMap &v) {
            return QVariantMap{
                {QStringLiteral("videoId"), v.value(QStringLiteral("id"))},
                {QStringLiteral("season"), v.value(QStringLiteral("season"))},
                {QStringLiteral("episode"), v.value(QStringLiteral("episode"))},
                {QStringLiteral("title"), v.value(QStringLiteral("title"))},
                {QStringLiteral("released"), v.value(QStringLiteral("released"))},
                {QStringLiteral("thumbnail"), v.value(QStringLiteral("thumbnail"))},
            };
        };
        QVariantMap e{
            {QStringLiteral("metaId"), metaId},
            {QStringLiteral("type"), QStringLiteral("series")},
            {QStringLiteral("addonUrl"), s.value(QStringLiteral("addonUrl"))},
            {QStringLiteral("name"), cached->value(QStringLiteral("name"), s.value(QStringLiteral("name")))},
            {QStringLiteral("poster"), cached->value(QStringLiteral("poster"), s.value(QStringLiteral("poster")))},
            {QStringLiteral("background"), cached->value(QStringLiteral("background"), s.value(QStringLiteral("background")))},
            {QStringLiteral("toWatch"), toWatch},
            // (when one of its episodes played last: Home's row goes by it)
            {QStringLiteral("watched"), s.value(QStringLiteral("updated"))},
        };
        if (!next.isEmpty()) {
            QVariantMap n = episode(next);
            n.insert(QStringLiteral("fresh"), next.value(QStringLiteral("released")).toString() >= twoWeeksAgo);
            e.insert(QStringLiteral("next"), n);
        }
        if (!upcoming.isEmpty())
            e.insert(QStringLiteral("upcoming"), episode(upcoming));
        (toWatch > 0 ? fresh : coming).append(e);
    }
    // the newest out first; then what comes soonest
    std::stable_sort(fresh.begin(), fresh.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("next")).toMap().value(QStringLiteral("released")).toString()
             > b.toMap().value(QStringLiteral("next")).toMap().value(QStringLiteral("released")).toString();
    });
    std::stable_sort(coming.begin(), coming.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("upcoming")).toMap().value(QStringLiteral("released")).toString()
             < b.toMap().value(QStringLiteral("upcoming")).toMap().value(QStringLiteral("released")).toString();
    });
    const QVariantList all = fresh + coming;
    // (the calendar by day, then by name)
    std::stable_sort(days.begin(), days.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap x = a.toMap(), y = b.toMap();
        const QString dx = x.value(QStringLiteral("released")).toString(), dy = y.value(QStringLiteral("released")).toString();
        if (dx != dy)
            return dx < dy;
        return x.value(QStringLiteral("name")).toString().localeAwareCompare(y.value(QStringLiteral("name")).toString()) < 0;
    });
    const bool seriesNew = all != m_series;
    const bool daysNew = days != m_calendar;
    if (!seriesNew && !daysNew)
        return;
    m_series = all;
    m_calendar = days;
    saveSeries();
    groupSeries();
    if (seriesNew)
        emit seriesChanged();
    else
        emit calendarChanged();
}

QVariantList Addons::calendar() const { return once(1, &Addons::calendarNow); }
QVariantList Addons::calendarNow() const
{
    const Spent spent("calendar");
    QVariantList out;
    out.reserve(m_calendar.size());
    for (const QVariant &v : m_calendar) {
        QVariantMap e = v.toMap();
        const QString metaId = e.value(QStringLiteral("metaId")).toString();
        if (m_unfollowed.contains(metaId))
            continue;
        const auto p = m_progress.constFind(e.value(QStringLiteral("videoId")).toString());
        const bool known = p != m_progress.constEnd();
        const double duration = known ? p->value(QStringLiteral("duration")).toDouble() : 0;
        e.insert(QStringLiteral("watched"), known && p->value(QStringLiteral("watched")).toBool());
        e.insert(QStringLiteral("progress"), duration > 0 ? p->value(QStringLiteral("position")).toDouble() / duration : 0.0);
        e.insert(QStringLiteral("quiet"), m_quiet.contains(metaId));
        out << e;
    }
    return oneOfEach(out);
}

// ---- the same series, from several add-ons ----

namespace {
// a name's letters and digits alone ("Shuiro no Kamen!" and "SHUIRO NO KAMEN")
QString nameKeyOf(const QString &name)
{
    QString key;
    for (const QChar c : name.toCaseFolded())
        if (c.isLetterOrNumber())
            key += c;
    return key;
}
// which season or part a name says it is ("2nd Season", "Part 2", "III"); "" none
QString seasonMark(const QString &name)
{
    static const QRegularExpression said(QStringLiteral("(\\d+)(?:st|nd|rd|th)\\s+season|(?:season|part|cour|temporada|parte|saison|staffel|stagione)\\s*(\\d+)"),
                                         QRegularExpression::CaseInsensitiveOption);
    static const QRegularExpression roman(QStringLiteral("\\s(II|III|IV|V|VI)$"));
    static const QRegularExpression digit(QStringLiteral("\\s([2-9])$"));
    if (const auto m = said.match(name); m.hasMatch())
        return m.captured(1).isEmpty() ? m.captured(2) : m.captured(1);
    if (const auto m = roman.match(name.trimmed()); m.hasMatch())
        return QString::number(QStringList{QStringLiteral("I"), QStringLiteral("II"), QStringLiteral("III"), QStringLiteral("IV"),
                                           QStringLiteral("V"), QStringLiteral("VI")}.indexOf(m.captured(1)) + 1);
    if (const auto m = digit.match(name.trimmed()); m.hasMatch())
        return m.captured(1);
    return QString();
}
} // namespace

QString Addons::seriesGroup(const QString &metaId, const QString &name) const
{
    const auto it = m_groups.constFind(metaId);
    if (it != m_groups.constEnd())
        return *it;
    const QString key = nameKeyOf(name);
    return key.isEmpty() || m_apart.contains(metaId) ? metaId : key;
}

QStringList Addons::groupMembers(const QString &metaId) const
{
    QStringList out{metaId};
    const QString group = m_groups.value(metaId);
    if (!group.isEmpty())
        for (auto it = m_groups.cbegin(); it != m_groups.cend(); ++it)
            if (*it == group && it.key() != metaId)
                out << it.key();
    return out;
}

QVariantList Addons::followedNames() const
{
    QVariantList out;
    for (const QVariantMap &s : followedSeries()) {
        const QString metaId = s.value(QStringLiteral("metaId")).toString();
        const QVariantMap known = m_metaCache.value(metaId);
        out << QVariantMap{
            {QStringLiteral("metaId"), metaId},
            {QStringLiteral("name"), known.value(QStringLiteral("name"), s.value(QStringLiteral("name")))},
            {QStringLiteral("year"), known.value(QStringLiteral("year")).toString().left(4).toInt()},
        };
    }
    return out;
}

// who is the same as who: by the name, by what the web says they are (one
// calling it in Japanese and the other in English) when they are the same
// season and out in the same weeks, or because you said so
void Addons::groupSeries()
{
    const Spent spent("groupSeries");
    struct One { QString metaId, name, mark, from, to; };
    QList<One> all;
    QHash<QString, QPair<QString, QString>> spans;
    for (const QVariant &v : std::as_const(m_calendar)) {
        const QVariantMap e = v.toMap();
        const QString day = e.value(QStringLiteral("released")).toString();
        auto &span = spans[e.value(QStringLiteral("metaId")).toString()];
        if (span.first.isEmpty() || day < span.first)
            span.first = day;
        if (day > span.second)
            span.second = day;
    }
    for (const QVariant &v : followedNames()) {
        const QVariantMap f = v.toMap();
        const QString metaId = f.value(QStringLiteral("metaId")).toString(), name = f.value(QStringLiteral("name")).toString();
        all << One{metaId, name, seasonMark(name), spans.value(metaId).first, spans.value(metaId).second};
    }
    QHash<QString, QString> up;
    const std::function<QString(const QString &)> top = [&](const QString &id) {
        const QString parent = up.value(id, id);
        return parent == id ? id : top(parent);
    };
    for (int i = 0; i < all.size(); ++i)
        for (int j = i + 1; j < all.size(); ++j) {
            const One &a = all.at(i), &b = all.at(j);
            bool same = !m_same.value(a.metaId).isEmpty() && m_same.value(a.metaId) == m_same.value(b.metaId);
            if (!same && !m_apart.contains(a.metaId) && !m_apart.contains(b.metaId)) {
                const QString key = nameKeyOf(a.name), web = m_webIds.value(a.metaId);
                same = (!key.isEmpty() && key == nameKeyOf(b.name))
                       || (!web.isEmpty() && web == m_webIds.value(b.metaId) && a.mark == b.mark
                           && !a.from.isEmpty() && !b.from.isEmpty() && a.from <= b.to && b.from <= a.to);
            }
            if (same)
                up.insert(top(b.metaId), top(a.metaId));
        }
    QHash<QString, QString> groups;
    for (const One &o : std::as_const(all)) {
        const QString lead = top(o.metaId);
        QString key;
        for (const One &l : std::as_const(all))
            if (l.metaId == lead)
                key = nameKeyOf(l.name);
        // (one kept apart is a group of its own, whatever its name)
        groups.insert(o.metaId, (m_apart.contains(o.metaId) && m_same.value(o.metaId).isEmpty()) || key.isEmpty() ? QStringLiteral("=") + o.metaId : key);
    }
    if (groups == m_groups)
        return;
    m_groups = groups;
    ++m_groupsRevision;
    emit groupsChanged();
    emit progressChanged();
    emit seriesChanged();
}

void Addons::setWebIds(const QVariantMap &ids)
{
    QHash<QString, QString> next;
    for (auto it = ids.cbegin(); it != ids.cend(); ++it)
        next.insert(it.key(), it.value().toString());
    if (next == m_webIds)
        return;
    m_webIds = next;
    groupSeries();
}

void Addons::sameSeries(const QString &one, const QString &other)
{
    if (one.isEmpty() || other.isEmpty() || one == other)
        return;
    const QStringList members = groupMembers(one) + groupMembers(other);
    for (const QString &m : members) {
        m_same.insert(m, one);
        m_apart.remove(m);
    }
    saveSeries();
    groupSeries();
}

void Addons::splitSeries(const QString &metaId)
{
    for (const QString &m : groupMembers(metaId)) {
        m_same.remove(m);
        m_apart.insert(m);
    }
    saveSeries();
    groupSeries();
}

// a series followed from two add-ons is one on the calendar: by its name, the
// one with pictures stands for it. An episode both have is said once; one only
// the other has is kept with the first's pictures, unless the first has that
// day already under another numbering. `group`: the series it stands with.
QVariantList Addons::oneOfEach(const QVariantList &days) const
{
    const auto nameOf = [this](const QVariantMap &e) {
        return seriesGroup(e.value(QStringLiteral("metaId")).toString(), e.value(QStringLiteral("name")).toString());
    };
    struct Source { int pictures = 0; int episodes = 0; QVariantMap any; };
    QHash<QString, QMap<QString, Source>> series;
    for (const QVariant &v : days) {
        const QVariantMap e = v.toMap();
        Source &s = series[nameOf(e)][e.value(QStringLiteral("metaId")).toString()];
        ++s.episodes;
        s.pictures += e.value(QStringLiteral("thumbnail")).toString().isEmpty() ? 0 : 1;
        if (s.any.isEmpty())
            s.any = e;
    }
    QHash<QString, QString> leads;
    const auto worth = [](const Source &s) {
        const bool wide = !s.any.value(QStringLiteral("background")).toString().isEmpty();
        const bool tall = !s.any.value(QStringLiteral("poster")).toString().isEmpty();
        return (wide ? 4.0 : 0.0) + (tall ? 2.0 : 0.0) + (s.episodes > 0 ? double(s.pictures) / s.episodes : 0.0);
    };
    for (auto it = series.cbegin(); it != series.cend(); ++it) {
        double best = -1;
        for (auto s = it->cbegin(); s != it->cend(); ++s)
            if (worth(*s) > best) {
                best = worth(*s);
                leads.insert(it.key(), s.key());
            }
    }
    const auto episodeOf = [](const QString &name, const QVariantMap &e) {
        return name + u'|' + e.value(QStringLiteral("season")).toString() + u'|' + e.value(QStringLiteral("episode")).toString();
    };
    QSet<QString> leadEpisodes, leadDays, seen;
    for (const QVariant &v : days) {
        const QVariantMap e = v.toMap();
        const QString name = nameOf(e);
        if (e.value(QStringLiteral("watched")).toBool())
            seen.insert(episodeOf(name, e));
        if (leads.value(name) != e.value(QStringLiteral("metaId")).toString())
            continue;
        leadEpisodes.insert(episodeOf(name, e));
        // (with its season: the same numbering is the same series going on)
        leadDays.insert(name + u'|' + e.value(QStringLiteral("released")).toString() + u'|' + e.value(QStringLiteral("season")).toString());
        leadDays.insert(name + u'|' + e.value(QStringLiteral("released")).toString());
    }
    QVariantList out;
    out.reserve(days.size());
    QSet<QString> told;
    for (const QVariant &v : days) {
        QVariantMap e = v.toMap();
        const QString name = nameOf(e), lead = leads.value(name), episode = episodeOf(name, e);
        if (lead != e.value(QStringLiteral("metaId")).toString()) {
            const QString day = name + u'|' + e.value(QStringLiteral("released")).toString();
            const bool otherNumbers = leadDays.contains(day) && !leadDays.contains(day + u'|' + e.value(QStringLiteral("season")).toString());
            if (leadEpisodes.contains(episode) || otherNumbers || told.contains(episode))
                continue;
            told.insert(episode);
            const QVariantMap first = series.value(name).value(lead).any;
            for (const QString &art : {QStringLiteral("poster"), QStringLiteral("background")})
                if (!first.value(art).toString().isEmpty())
                    e.insert(art, first.value(art));
        }
        if (seen.contains(episode))
            e.insert(QStringLiteral("watched"), true);
        e.insert(QStringLiteral("group"), lead);
        out << e;
    }
    return out;
}

QVariantList Addons::following() const { return once(2, &Addons::followingNow); }
QVariantList Addons::followingNow() const
{
    const Spent spent("following");
    const QString today = QDate::currentDate().toString(Qt::ISODate);
    QHash<QString, QString> next;
    for (const QVariant &v : m_calendar) {
        const QVariantMap e = v.toMap();
        const QString released = e.value(QStringLiteral("released")).toString();
        const QString metaId = e.value(QStringLiteral("metaId")).toString();
        if (released >= today && (!next.contains(metaId) || released < next.value(metaId)))
            next.insert(metaId, released);
    }
    QVariantList out;
    for (const QVariantMap &s : followedSeries()) {
        const QString metaId = s.value(QStringLiteral("metaId")).toString();
        const auto cached = m_metaCache.constFind(metaId);
        const bool has = cached != m_metaCache.constEnd();
        out << QVariantMap{
            {QStringLiteral("metaId"), metaId},
            {QStringLiteral("addonUrl"), s.value(QStringLiteral("addonUrl"))},
            {QStringLiteral("name"), has ? cached->value(QStringLiteral("name"), s.value(QStringLiteral("name"))) : s.value(QStringLiteral("name"))},
            {QStringLiteral("poster"), has ? cached->value(QStringLiteral("poster"), s.value(QStringLiteral("poster"))) : s.value(QStringLiteral("poster"))},
            {QStringLiteral("background"), has ? cached->value(QStringLiteral("background"), s.value(QStringLiteral("background"))) : s.value(QStringLiteral("background"))},
            {QStringLiteral("quiet"), m_quiet.contains(metaId)},
            {QStringLiteral("next"), next.value(metaId)},
        };
        // (its pictures not known yet: the calendar's)
        QVariantMap f = out.constLast().toMap();
        for (const QString &art : {QStringLiteral("poster"), QStringLiteral("background")})
            for (auto it = m_calendar.cbegin(); f.value(art).toString().isEmpty() && it != m_calendar.cend(); ++it)
                if (const QVariantMap e = it->toMap(); e.value(QStringLiteral("metaId")).toString() == metaId)
                    f.insert(art, e.value(art));
        out.last() = f;
    }
    // (the same one from several add-ons: once, the one with a picture)
    QHash<QString, int> at;
    QVariantList once;
    for (const QVariant &v : std::as_const(out)) {
        QVariantMap f = v.toMap();
        const QString group = seriesGroup(f.value(QStringLiteral("metaId")).toString(), f.value(QStringLiteral("name")).toString());
        const auto known = at.constFind(group);
        if (known == at.constEnd()) {
            f.insert(QStringLiteral("count"), 1);
            at.insert(group, int(once.size()));
            once << f;
            continue;
        }
        QVariantMap kept = once.at(*known).toMap();
        const auto pictured = [](const QVariantMap &m) { return !m.value(QStringLiteral("poster")).toString().isEmpty() || !m.value(QStringLiteral("background")).toString().isEmpty(); };
        const int count = kept.value(QStringLiteral("count")).toInt() + 1;
        const QString a = kept.value(QStringLiteral("next")).toString(), b = f.value(QStringLiteral("next")).toString();
        if (!pictured(kept) && pictured(f))
            kept = f;
        kept.insert(QStringLiteral("next"), a.isEmpty() ? b : b.isEmpty() ? a : qMin(a, b));
        kept.insert(QStringLiteral("count"), count);
        once[*known] = kept;
    }
    out = once;
    // (what comes soonest first; then the rest, by name)
    std::stable_sort(out.begin(), out.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap x = a.toMap(), y = b.toMap();
        const QString nx = x.value(QStringLiteral("next")).toString(), ny = y.value(QStringLiteral("next")).toString();
        if (nx.isEmpty() != ny.isEmpty())
            return !nx.isEmpty();
        if (nx != ny)
            return nx < ny;
        return x.value(QStringLiteral("name")).toString().localeAwareCompare(y.value(QStringLiteral("name")).toString()) < 0;
    });
    return out;
}

void Addons::setQuiet(const QString &metaId, bool quiet)
{
    if (metaId.isEmpty() || m_quiet.contains(metaId) == quiet)
        return;
    for (const QString &m : groupMembers(metaId)) {
        if (quiet)
            m_quiet.insert(m);
        else
            m_quiet.remove(m);
    }
    saveSeries();
    // (the notes about it come and go with it)
    emit seriesChanged();
}

void Addons::unfollow(const QString &metaId)
{
    // (with the same one from the other add-ons)
    const QStringList members = groupMembers(metaId);
    for (const QString &m : members)
        m_unfollowed.insert(m);
    QVariantList kept;
    for (const QVariant &v : std::as_const(m_series))
        if (!members.contains(v.toMap().value(QStringLiteral("metaId")).toString()))
            kept << v;
    m_series = kept;
    saveSeries();
    emit seriesChanged();
}

QJsonObject Addons::sameJson() const
{
    QJsonObject o;
    for (auto it = m_same.cbegin(); it != m_same.cend(); ++it)
        o.insert(it.key(), *it);
    return o;
}

void Addons::loadSeries()
{
    QFile f(dataFile(QStringLiteral("addon-series.json")));
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    m_series = o.value(QStringLiteral("updates")).toArray().toVariantList();
    m_calendar = o.value(QStringLiteral("calendar")).toArray().toVariantList();
    const QJsonObject same = o.value(QStringLiteral("same")).toObject();
    for (auto it = same.constBegin(); it != same.constEnd(); ++it)
        m_same.insert(it.key(), it.value().toString());
    for (const QJsonValue &v : o.value(QStringLiteral("apart")).toArray())
        m_apart.insert(v.toString());
    for (const QJsonValue &v : o.value(QStringLiteral("unfollowed")).toArray())
        m_unfollowed.insert(v.toString());
    for (const QJsonValue &v : o.value(QStringLiteral("quiet")).toArray())
        m_quiet.insert(v.toString());
    m_seriesChecked = qint64(o.value(QStringLiteral("checked")).toDouble());
}

void Addons::saveSeries() const
{
    const Spent spent("saveSeries");
    QJsonArray unfollowed, quiet;
    for (const QString &id : m_unfollowed)
        unfollowed.append(id);
    for (const QString &id : m_quiet)
        quiet.append(id);
    QSaveFile f(dataFile(QStringLiteral("addon-series.json")));
    if (f.open(QIODevice::WriteOnly)) {
        f.write(QJsonDocument(QJsonObject{{QStringLiteral("updates"), QJsonArray::fromVariantList(m_series)},
                                          {QStringLiteral("calendar"), QJsonArray::fromVariantList(m_calendar)},
                                          {QStringLiteral("same"), sameJson()},
                                          {QStringLiteral("apart"), QJsonArray::fromStringList(QStringList(m_apart.cbegin(), m_apart.cend()))},
                                          {QStringLiteral("quiet"), quiet},
                                          {QStringLiteral("unfollowed"), unfollowed},
                                          {QStringLiteral("checked"), double(m_seriesChecked)}})
                    .toJson(QJsonDocument::Compact));
        f.commit();
    }
}

QVariantMap Addons::progressOf(const QString &videoId) const
{
    QVariantMap p = m_progress.value(videoId);
    const double duration = p.value(QStringLiteral("duration")).toDouble();
    if (duration > 0)
        p.insert(QStringLiteral("progress"), p.value(QStringLiteral("position")).toDouble() / duration);
    return p;
}

void Addons::forget(const QString &videoId)
{
    if (m_progress.remove(videoId) > 0) {
        saveProgress();
        emit progressChanged();
    }
}

void Addons::forgetPlayed(const QString &url)
{
    if (url.isEmpty())
        return;
    // (each series' latest episode, before)
    QHash<QString, QString> latest;
    QHash<QString, double> latestAt;
    for (auto it = m_progress.cbegin(); it != m_progress.cend(); ++it) {
        const QString metaId = it->value(QStringLiteral("metaId")).toString();
        const double at = it->value(QStringLiteral("updated")).toDouble();
        if (!metaId.isEmpty() && (!latestAt.contains(metaId) || at > latestAt.value(metaId))) {
            latestAt.insert(metaId, at);
            latest.insert(metaId, it.key());
        }
    }
    QStringList gone;
    int erased = 0;
    for (auto it = m_progress.begin(); it != m_progress.end();) {
        if (it->value(QStringLiteral("url")).toString() == url) {
            ++erased;
            const QString metaId = it->value(QStringLiteral("metaId")).toString();
            if (it->value(QStringLiteral("type")).toString() == u"series" && latest.value(metaId) == it.key())
                gone << metaId;
            it = m_progress.erase(it);
        } else {
            ++it;
        }
    }
    if (erased == 0)
        return;
    for (const QString &metaId : std::as_const(gone))
        unfollow(metaId);
    saveProgress();
    emit progressChanged();
}

void Addons::setWatched(const QVariantMap &item, bool watched)
{
    if (!markWatched(item, watched))
        return;
    saveProgress();
    emit progressChanged();
}

// a whole season (or any episodes) at once: saved and said once
void Addons::setWatchedAll(const QVariantList &items, bool watched)
{
    bool changed = false;
    for (const QVariant &v : items)
        changed = markWatched(v.toMap(), watched) || changed;
    if (!changed)
        return;
    saveProgress();
    emit progressChanged();
}

bool Addons::markWatched(const QVariantMap &item, bool watched)
{
    const QString videoId = item.value(QStringLiteral("videoId")).toString();
    if (videoId.isEmpty())
        return false;
    const bool wasListed = m_progress.contains(videoId);
    if (!watched && !wasListed)
        return false;
    QVariantMap p = m_progress.value(videoId);
    const double duration = p.value(QStringLiteral("duration")).toDouble();
    if (watched) {
        p.insert(QStringLiteral("videoId"), videoId);
        p.insert(QStringLiteral("metaId"), item.value(QStringLiteral("id")).toString());
        p.insert(QStringLiteral("type"), item.value(QStringLiteral("type")).toString());
        for (const char *k : {"name", "poster", "background", "episodeTitle", "addonUrl"}) {
            const QString key = QString::fromLatin1(k);
            if (item.contains(key))
                p.insert(key, item.value(key).toString());
        }
        if (item.contains(QStringLiteral("season")))
            p.insert(QStringLiteral("season"), item.value(QStringLiteral("season")).toInt());
        if (item.contains(QStringLiteral("episode")))
            p.insert(QStringLiteral("episode"), item.value(QStringLiteral("episode")).toInt());
        p.insert(QStringLiteral("position"), duration > 0 ? duration : 0.0);
        p.insert(QStringLiteral("watched"), true);
        p.insert(QStringLiteral("updated"), double(QDateTime::currentMSecsSinceEpoch()));
        if (!wasListed && m_unfollowed.remove(p.value(QStringLiteral("metaId")).toString()))
            saveSeries();
    } else {
        // (when it was last watched stays: the series keeps its place)
        p.insert(QStringLiteral("position"), 0.0);
        p.insert(QStringLiteral("watched"), false);
    }
    m_progress.insert(videoId, p);
    return true;
}

// ---- their pictures -----------------------------------------------------------------

namespace {
// What the work and its response share: Qt deletes a response it cancels
// (deleteLater, right after cancel()) whether or not the work is done with
// it. The work only touches this, and tells the response it is done while
// the response is still there (see the thumbnails' ThumbState).
struct RemoteState
{
    std::mutex lock;
    QObject *response = nullptr;
    std::atomic<bool> cancelled{false};
};

class RemoteImageResponse : public QQuickImageResponse
{
public:
    QImage image;
    QString error;
    std::shared_ptr<RemoteState> state = std::make_shared<RemoteState>();
    RemoteImageResponse() { state->response = this; }
    ~RemoteImageResponse() override
    {
        std::lock_guard<std::mutex> g(state->lock);
        state->response = nullptr;
        state->cancelled = true;
    }
    QQuickTextureFactory *textureFactory() const override { return QQuickTextureFactory::textureFactoryForImage(image); }
    QString errorString() const override { return error; }
    void cancel() override { state->cancelled = true; }
};

void deliverRemote(const std::shared_ptr<RemoteState> &state, const QImage &image, const QString &error)
{
    std::lock_guard<std::mutex> g(state->lock);
    if (!state->response)
        return;
    QMetaObject::invokeMethod(state->response, [state, image, error] {
        RemoteImageResponse *r = nullptr;
        {
            std::lock_guard<std::mutex> g2(state->lock);
            r = static_cast<RemoteImageResponse *>(state->response);
        }
        if (!r)
            return;
        r->image = image;
        r->error = error;
        emit r->finished();
    }, Qt::QueuedConnection);
}

QImage decode(const QByteArray &data, const QSize &requested)
{
#ifdef HAVE_WEBP
    // WebP ("RIFF….WEBP", many posters are): Qt has no reader for it here
    if (data.size() > 12 && data.startsWith("RIFF") && data.mid(8, 4) == "WEBP") {
        int w = 0, h = 0;
#if Q_BYTE_ORDER == Q_LITTLE_ENDIAN
        uint8_t *pixels = WebPDecodeBGRA(reinterpret_cast<const uint8_t *>(data.constData()), size_t(data.size()), &w, &h);
#else
        uint8_t *pixels = WebPDecodeARGB(reinterpret_cast<const uint8_t *>(data.constData()), size_t(data.size()), &w, &h);
#endif
        if (!pixels || w <= 0 || h <= 0)
            return {};
        const QImage full(pixels, w, h, w * 4, QImage::Format_ARGB32, [](void *p) { WebPFree(p); }, pixels);
        if (requested.width() > 0 && w > requested.width()) {
            const int th = requested.height() > 0 && requested.width() * h / w < requested.height()
                               ? requested.height()
                               : requested.width() * h / w;
            return full.scaled(QSize(w * th / h, th), Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        }
        return full.copy(); // (its own pixels: the decoder's go with `full`)
    }
#endif
    QBuffer buffer;
    buffer.setData(data);
    buffer.open(QIODevice::ReadOnly);
    QImageReader reader(&buffer);
    reader.setAutoTransform(true);
    const QSize full = reader.size();
    if (full.isValid() && requested.width() > 0 && full.width() > requested.width()) {
        const int h = requested.height() > 0 && requested.width() * full.height() / full.width() < requested.height()
                          ? requested.height()
                          : requested.width() * full.height() / full.width();
        reader.setScaledSize(QSize(full.width() * h / full.height(), h));
    }
    return reader.read();
}

QString imageCacheFile(const QString &url)
{
    static const QString dir = [] {
        const QString d = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/addon-images");
        QDir().mkpath(d);
        return d;
    }();
    return dir + QLatin1Char('/') + QString::fromLatin1(QCryptographicHash::hash(url.toUtf8(), QCryptographicHash::Sha1).toHex());
}
} // namespace

// (the reader's pages are pictures too: decoded the same way, WebP included)
QImage decodeAddonImage(const QByteArray &data, const QSize &requested)
{
    return decode(data, requested);
}

AddonImageProvider::AddonImageProvider()
{
    m_pool.setMaxThreadCount(3);
}

QQuickImageResponse *AddonImageProvider::requestImageResponse(const QString &id, const QSize &requestedSize)
{
    auto *response = new RemoteImageResponse;
    const std::shared_ptr<RemoteState> state = response->state;
    const QString url = QUrl::fromPercentEncoding(id.toUtf8());
    const QString cache = imageCacheFile(url);
    QThreadPool *pool = &m_pool;
    // kept on disk: read there
    pool->start([state, url, cache, requestedSize, pool] {
        if (state->cancelled) {
            deliverRemote(state, {}, QStringLiteral("cancelled"));
            return;
        }
        QFile f(cache);
        if (f.open(QIODevice::ReadOnly)) {
            const QImage image = decode(f.readAll(), requestedSize);
            if (!image.isNull()) {
                deliverRemote(state, image, {});
                return;
            }
        }
        if (!url.startsWith(QLatin1String("http"))) {
            deliverRemote(state, {}, QStringLiteral("not a picture's address"));
            return;
        }
        // fetched (on the GUI thread, where the web access lives), decoded here
        QMetaObject::invokeMethod(QCoreApplication::instance(), [state, url, cache, requestedSize, pool] {
            if (state->cancelled) {
                deliverRemote(state, {}, QStringLiteral("cancelled"));
                return;
            }
            // (Wikimedia asks for a name that says who is asking)
            QStringList headers;
            if (url.contains(QLatin1String("wikimedia.org")) || url.contains(QLatin1String("wikipedia.org")))
                headers << QStringLiteral("User-Agent: ") + QCoreApplication::applicationName() + QLatin1Char('/')
                               + QCoreApplication::applicationVersion() + QStringLiteral(" (media player; https://github.com/inseyven)");
            Http::get(url, headers, QCoreApplication::instance(),
                      [state, url, cache, requestedSize, pool](int status, const QByteArray &body, const QString &error) {
                if (status != 200 || body.isEmpty()) {
                    // (with the host that said no, in the log: which add-on's pictures do not come)
                    deliverRemote(state, {}, status ? QStringLiteral("HTTP %1 from %2").arg(status).arg(QUrl(url).host()) : error);
                    return;
                }
                pool->start([state, body, cache, requestedSize] {
                    const QImage image = decode(body, requestedSize);
                    if (!image.isNull()) {
                        QSaveFile out(cache);
                        if (out.open(QIODevice::WriteOnly)) {
                            out.write(body);
                            out.commit();
                        }
                    }
                    deliverRemote(state, image, image.isNull() ? QStringLiteral("not a picture") : QString());
                });
            }, 8 * 1024 * 1024, 20000, Http::Lane::Pictures);
        }, Qt::QueuedConnection);
    });
    return response;
}

QString Addons::sampleUrl() const
{
    return SampleAddon::manifestUrl();
}

bool Addons::sampleInstalled() const
{
    const QString url = SampleAddon::manifestUrl();
    for (const Addon &a : m_addons)
        if (a.url == url)
            return true;
    return false;
}
