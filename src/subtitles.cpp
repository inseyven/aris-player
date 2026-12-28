// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "subtitles.h"
#include "languages.h"

#include "addons.h"
#include "details.h"
#include "http.h"
#include "library.h"
#include "mpvplayer.h"
#include "settings.h"

#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QLoggingCategory>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrl>
#include <QUrlQuery>

#include <algorithm>

Q_LOGGING_CATEGORY(lcSubs, "visiv.subtitles")

namespace {

QString userAgent()
{
    return QCoreApplication::applicationName() + QStringLiteral(" v") + QCoreApplication::applicationVersion();
}

// "eng", "en", "pt-br", "pob"… as a QLocale language (AnyLanguage: not known)
int languageOf(const QString &codeIn)
{
    const QString code = codeIn.trimmed().toLower();
    if (code.isEmpty())
        return QLocale::AnyLanguage;
    if (code == u"pob" || code == u"pt-br" || code == u"ptbr")
        return QLocale::Portuguese;
    if (code == u"ze" || code == u"zht" || code == u"zhs" || code.startsWith(QLatin1String("zh")))
        return QLocale::Chinese;
    const QString base = code.section(QLatin1Char('-'), 0, 0).section(QLatin1Char('_'), 0, 0);
    if (base.size() == 2 || base.size() == 3) {
        const QLocale::Language l = QLocale::codeToLanguage(base, QLocale::AnyLanguageCode);
        if (l != QLocale::AnyLanguage && l != QLocale::C)
            return l;
    }
    // a name ("English", "Spanish")
    for (int l = QLocale::Abkhazian; l <= QLocale::LastLanguage; ++l)
        if (QLocale::languageToString(QLocale::Language(l)).compare(codeIn.trimmed(), Qt::CaseInsensitive) == 0)
            return l;
    return QLocale::AnyLanguage;
}

QString languageName(int language, const QString &code)
{
    if (code.compare(QLatin1String("pob"), Qt::CaseInsensitive) == 0 || code.compare(QLatin1String("pt-br"), Qt::CaseInsensitive) == 0)
        return QCoreApplication::translate("Subtitles", "Portuguese (Brazil)");
    if (language == QLocale::AnyLanguage)
        return code.isEmpty() ? QCoreApplication::translate("Subtitles", "Unknown language") : code;
    return QLocale::languageToString(QLocale::Language(language));
}

QString threeLetter(int language)
{
    const QString c = QLocale::languageToCode(QLocale::Language(language), QLocale::ISO639Part2);
    return c.isEmpty() ? QStringLiteral("und") : c;
}

QString twoLetter(int language)
{
    return QLocale::languageToCode(QLocale::Language(language), QLocale::ISO639Part1);
}

QString clean(const QString &name)
{
    static const QRegularExpression bad(QStringLiteral("[\\\\/:*?\"<>|\\x00-\\x1f]"));
    QString n = name;
    n.replace(bad, QStringLiteral(" "));
    return n.simplified().left(120);
}

} // namespace

Subtitles::Subtitles(Settings *settings, MpvPlayer *player, Addons *addons, Library *library, Details *details,
                     QObject *parent)
    : QObject(parent), m_settings(settings), m_player(player), m_addons(addons), m_library(library), m_details(details)
{
    connect(m_addons, &Addons::subtitlesReady, this, [this](int request, const QVariantList &list, bool done) {
        if (request != m_addonRequest)
            return;
        QVariantList out;
        for (const QVariant &v : list) {
            const QVariantMap s = v.toMap();
            const QString code = s.value(QStringLiteral("lang")).toString();
            out.append(QVariantMap{
                {QStringLiteral("source"), QStringLiteral("addon")},
                {QStringLiteral("provider"), s.value(QStringLiteral("addon"))},
                {QStringLiteral("code"), code},
                {QStringLiteral("url"), s.value(QStringLiteral("url"))},
                {QStringLiteral("name"), QString()},
                {QStringLiteral("downloads"), 0},
                {QStringLiteral("hashMatch"), false},
            });
        }
        // (each answer brings all that came so far)
        const int serial = m_serial;
        QVariantList kept;
        for (const QVariant &r : std::as_const(m_results))
            if (r.toMap().value(QStringLiteral("source")).toString() != u"addon")
                kept << r;
        m_results = kept;
        addResults(out, serial);
        if (done) {
            m_addonRequest = -1;
            finishSource(serial);
        }
    });
    connect(m_settings, &Settings::openSubtitlesKeyChanged, this, &Subtitles::accountChanged);
    connect(m_settings, &Settings::openSubtitlesUserChanged, this, &Subtitles::accountChanged);
    // another video: what was found is for the last one
    connect(m_player, &MpvPlayer::fileLoaded, this, [this] {
        ++m_serial;
        m_results.clear();
        m_status.clear();
        m_lookedFor.clear();
        m_pending = 0;
        m_downloading = -1;
        emit changed();
    });
}

bool Subtitles::openSubtitles() const
{
    return !m_settings->openSubtitlesKey().trimmed().isEmpty();
}

QString Subtitles::account() const
{
    return m_settings->openSubtitlesToken().isEmpty() ? QString() : m_settings->openSubtitlesUser();
}

QString Subtitles::apiBase() const
{
    const QString test = qEnvironmentVariable("VISIV_OPENSUBTITLES_API");
    return test.isEmpty() ? QStringLiteral("https://api.opensubtitles.com/api/v1") : test;
}

QStringList Subtitles::apiHeaders(bool json) const
{
    QStringList h{QStringLiteral("Api-Key: ") + m_settings->openSubtitlesKey().trimmed(),
                  QStringLiteral("User-Agent: ") + userAgent(), QStringLiteral("Accept: application/json")};
    if (json)
        h << QStringLiteral("Content-Type: application/json");
    if (!m_settings->openSubtitlesToken().isEmpty())
        h << QStringLiteral("Authorization: Bearer ") + m_settings->openSubtitlesToken();
    return h;
}

QList<int> Subtitles::wantedLanguages() const
{
    QList<int> out;
    for (const Languages::Wanted &w : Languages::parse(m_settings->subtitleLanguage()))
        if (!out.contains(w.language))
            out << w.language;
    if (out.isEmpty()) {
        const int system = QLocale::system().language();
        if (system != QLocale::C && system != QLocale::AnyLanguage)
            out << system;
        if (!out.contains(QLocale::English))
            out << QLocale::English;
    }
    return out;
}

int Subtitles::languageRank(int language) const
{
    const qsizetype i = wantedLanguages().indexOf(language);
    return i < 0 ? 1000 : int(i);
}

QString Subtitles::fileHash(const QString &path, qint64 *sizeOut)
{
    QFile f(path);
    if (!f.open(QIODevice::ReadOnly))
        return {};
    const qint64 size = f.size();
    if (sizeOut)
        *sizeOut = size;
    if (size < 8)
        return {};
    quint64 hash = quint64(size);
    const qint64 chunk = std::min<qint64>(65536, size);
    const auto add = [&hash](const QByteArray &data) {
        for (qsizetype i = 0; i + 8 <= data.size(); i += 8) {
            quint64 v = 0;
            for (int b = 7; b >= 0; --b)
                v = (v << 8) | quint8(data.at(i + b));
            hash += v;
        }
    };
    add(f.read(chunk));
    f.seek(std::max<qint64>(0, size - chunk));
    add(f.read(chunk));
    return QStringLiteral("%1").arg(hash, 16, 16, QLatin1Char('0'));
}

Subtitles::Context Subtitles::context(const QString &query) const
{
    Context c;
    c.query = query.trimmed();
    const QUrl url = m_player->url();
    if (url.isLocalFile()) {
        c.localPath = url.toLocalFile();
        c.filename = QFileInfo(c.localPath).fileName();
        c.hash = fileHash(c.localPath, &c.size);
        const QVariantMap info = m_library->info(url.toString());
        if (info.value(QStringLiteral("kind")).toString() == u"episode") {
            c.type = QStringLiteral("series");
            c.title = info.value(QStringLiteral("show")).toString();
            c.season = info.value(QStringLiteral("season")).toInt();
            c.episode = info.value(QStringLiteral("episode")).toInt();
        } else if (!info.isEmpty()) {
            c.type = QStringLiteral("movie");
            c.title = info.value(QStringLiteral("title")).toString();
        }
        c.year = info.value(QStringLiteral("year")).toInt();
        if (!c.type.isEmpty()) {
            const QVariantMap d = m_details->of(c.type, c.title, c.year);
            c.imdb = d.value(QStringLiteral("imdb")).toString();
            c.tmdbId = d.value(QStringLiteral("tmdbId")).toInt();
        }
    } else {
        const QVariantMap item = m_addons->current();
        if (!item.isEmpty()) {
            c.type = item.value(QStringLiteral("type")).toString();
            c.title = item.value(QStringLiteral("name")).toString();
            const QString videoId = item.value(QStringLiteral("videoId")).toString();
            if (videoId.startsWith(QLatin1String("tt")))
                c.imdb = videoId.section(QLatin1Char(':'), 0, 0);
            c.season = item.value(QStringLiteral("season")).toInt();
            c.episode = item.value(QStringLiteral("episode")).toInt();
            c.filename = m_addons->currentStream().value(QStringLiteral("filename")).toString();
        }
    }
    if (c.title.isEmpty())
        c.title = m_player->title();
    return c;
}

void Subtitles::search(const QString &query)
{
    const int serial = ++m_serial;
    m_results.clear();
    m_status.clear();
    m_pending = 0;
    m_downloading = -1;
    m_context = context(query);
    const Context &c = m_context;
    m_lookedFor = !c.query.isEmpty() ? c.query
                  : c.type == u"series" && c.season > 0 ? QStringLiteral("%1 · S%2 · E%3").arg(c.title).arg(c.season).arg(c.episode)
                  : c.year > 0 ? QStringLiteral("%1 (%2)").arg(c.title).arg(c.year) : c.title;

    // the add-ons: by IMDb id (an episode: "tt…:season:episode")
    if (c.query.isEmpty() && !c.imdb.isEmpty() && !c.type.isEmpty()) {
        const QString id = c.type == u"series" && c.season > 0
                               ? QStringLiteral("%1:%2:%3").arg(c.imdb).arg(c.season).arg(c.episode) : c.imdb;
        if (m_addons->canFindSubtitles(c.type, id)) {
            QVariantMap extra;
            if (!c.hash.isEmpty()) {
                extra.insert(QStringLiteral("videoHash"), c.hash);
                extra.insert(QStringLiteral("videoSize"), QString::number(c.size));
            }
            if (!c.filename.isEmpty())
                extra.insert(QStringLiteral("filename"), c.filename);
            ++m_pending;
            m_addonRequest = m_addons->subtitles(c.type, id, extra);
        }
    }
    if (openSubtitles()) {
        ++m_pending;
        searchOpenSubtitles(c, serial);
    }
    if (m_pending == 0) {
        m_status = !openSubtitles()
                       ? tr("Add an OpenSubtitles key in Settings › Subtitles, or an add-on that offers subtitles.")
                       : tr("Nothing to look for: this video has no name.");
    }
    qCInfo(lcSubs) << "looking for" << m_lookedFor << c.imdb << c.hash << "sources:" << m_pending;
    emit changed();
}

void Subtitles::searchOpenSubtitles(const Context &c, int serial)
{
    // (its parameters in order, lower case: otherwise it redirects)
    QStringList langs;
    for (int l : wantedLanguages()) {
        const QString two = twoLetter(l);
        if (!two.isEmpty())
            langs << two;
    }
    std::sort(langs.begin(), langs.end());
    QList<QPair<QString, QString>> q;
    if (c.query.isEmpty() && c.type == u"series" && c.season > 0)
        q << qMakePair(QStringLiteral("episode_number"), QString::number(c.episode));
    if (c.query.isEmpty() && c.imdb.mid(2).toLongLong() > 0)
        q << qMakePair(c.type == u"series" ? QStringLiteral("parent_imdb_id") : QStringLiteral("imdb_id"),
                       QString::number(c.imdb.mid(2).toLongLong()));
    if (!langs.isEmpty())
        q << qMakePair(QStringLiteral("languages"), langs.join(QLatin1Char(',')));
    if (c.query.isEmpty() && !c.hash.isEmpty())
        q << qMakePair(QStringLiteral("moviehash"), c.hash);
    if (!c.query.isEmpty() || c.imdb.mid(2).toLongLong() <= 0)
        q << qMakePair(QStringLiteral("query"), (c.query.isEmpty() ? c.title : c.query).toLower());
    if (c.query.isEmpty() && c.type == u"series" && c.season > 0)
        q << qMakePair(QStringLiteral("season_number"), QString::number(c.season));
    if (c.query.isEmpty() && !c.type.isEmpty())
        q << qMakePair(QStringLiteral("type"), c.type == u"series" ? QStringLiteral("episode") : QStringLiteral("movie"));
    std::sort(q.begin(), q.end());
    QStringList parts;
    for (const auto &p : std::as_const(q))
        parts << p.first + QLatin1Char('=') + QString::fromLatin1(QUrl::toPercentEncoding(p.second, QByteArrayLiteral(",")));
    const QString url = apiBase() + QStringLiteral("/subtitles?") + parts.join(QLatin1Char('&'));
    Http::get(url, apiHeaders(false), this, [this, serial](int status, const QByteArray &body, const QString &error) {
        if (serial != m_serial)
            return;
        if (status != 200) {
            qCWarning(lcSubs) << "OpenSubtitles:" << status << error << body.left(200);
            if (m_results.isEmpty())
                m_status = status == 401 || status == 403 ? tr("OpenSubtitles did not accept the API key.")
                         : status == 429 ? tr("OpenSubtitles asks to wait a moment before looking again.")
                         : tr("OpenSubtitles did not answer.");
            finishSource(serial);
            return;
        }
        QVariantList out;
        for (const QJsonValue &v : QJsonDocument::fromJson(body).object().value(QStringLiteral("data")).toArray()) {
            const QJsonObject a = v.toObject().value(QStringLiteral("attributes")).toObject();
            const QJsonArray files = a.value(QStringLiteral("files")).toArray();
            if (files.isEmpty())
                continue;
            const QJsonObject file = files.first().toObject();
            QString name = a.value(QStringLiteral("release")).toString();
            if (name.isEmpty())
                name = file.value(QStringLiteral("file_name")).toString();
            out.append(QVariantMap{
                {QStringLiteral("source"), QStringLiteral("opensubtitles")},
                {QStringLiteral("provider"), QStringLiteral("OpenSubtitles")},
                {QStringLiteral("code"), a.value(QStringLiteral("language")).toString()},
                {QStringLiteral("fileId"), file.value(QStringLiteral("file_id")).toVariant().toLongLong()},
                {QStringLiteral("name"), name},
                {QStringLiteral("downloads"), a.value(QStringLiteral("download_count")).toInt()},
                {QStringLiteral("hashMatch"), a.value(QStringLiteral("moviehash_match")).toBool()},
                {QStringLiteral("hearingImpaired"), a.value(QStringLiteral("hearing_impaired")).toBool()},
                {QStringLiteral("machine"), a.value(QStringLiteral("machine_translated")).toBool()
                                                || a.value(QStringLiteral("ai_translated")).toBool()},
            });
        }
        addResults(out, serial);
        finishSource(serial);
    });
}

void Subtitles::addResults(const QVariantList &list, int serial)
{
    if (serial != m_serial)
        return;
    for (const QVariant &v : list) {
        QVariantMap r = v.toMap();
        const int l = languageOf(r.value(QStringLiteral("code")).toString());
        r.insert(QStringLiteral("languageId"), l);
        r.insert(QStringLiteral("language"), languageName(l, r.value(QStringLiteral("code")).toString()));
        r.insert(QStringLiteral("rank"), languageRank(l));
        m_results.append(r);
    }
    std::stable_sort(m_results.begin(), m_results.end(), [](const QVariant &a, const QVariant &b) {
        const QVariantMap x = a.toMap(), y = b.toMap();
        const int rx = x.value(QStringLiteral("rank")).toInt(), ry = y.value(QStringLiteral("rank")).toInt();
        if (rx != ry)
            return rx < ry;
        if (rx == 1000) {
            const QString lx = x.value(QStringLiteral("language")).toString(), ly = y.value(QStringLiteral("language")).toString();
            if (lx != ly)
                return lx < ly;
        }
        const bool hx = x.value(QStringLiteral("hashMatch")).toBool(), hy = y.value(QStringLiteral("hashMatch")).toBool();
        if (hx != hy)
            return hx;
        const bool mx = x.value(QStringLiteral("machine")).toBool(), my = y.value(QStringLiteral("machine")).toBool();
        if (mx != my)
            return !mx;
        return x.value(QStringLiteral("downloads")).toInt() > y.value(QStringLiteral("downloads")).toInt();
    });
    emit changed();
}

void Subtitles::finishSource(int serial)
{
    if (serial != m_serial || m_pending <= 0)
        return;
    if (--m_pending == 0 && m_results.isEmpty() && m_status.isEmpty())
        m_status = tr("No subtitles found for “%1”.").arg(m_lookedFor);
    emit changed();
}

QVariantList Subtitles::results() const
{
    QVariantList out;
    int i = 0;
    for (const QVariant &v : m_results) {
        const QVariantMap r = v.toMap();
        out.append(QVariantMap{
            {QStringLiteral("index"), i++},
            {QStringLiteral("language"), r.value(QStringLiteral("language"))},
            {QStringLiteral("lang"), r.value(QStringLiteral("code"))},
            {QStringLiteral("name"), r.value(QStringLiteral("name"))},
            {QStringLiteral("provider"), r.value(QStringLiteral("provider"))},
            {QStringLiteral("downloads"), r.value(QStringLiteral("downloads"))},
            {QStringLiteral("hashMatch"), r.value(QStringLiteral("hashMatch"))},
            {QStringLiteral("hearingImpaired"), r.value(QStringLiteral("hearingImpaired"))},
            {QStringLiteral("machine"), r.value(QStringLiteral("machine"))},
            {QStringLiteral("preferred"), r.value(QStringLiteral("rank")).toInt() < 1000},
        });
    }
    return out;
}

void Subtitles::choose(int index)
{
    if (index < 0 || index >= m_results.size() || m_downloading >= 0)
        return;
    const QVariantMap r = m_results.at(index).toMap();
    const int serial = m_serial;
    m_downloading = index;
    emit changed();
    const auto fetchFile = [this, r, serial](const QString &link) {
        Http::get(link, {QStringLiteral("User-Agent: ") + userAgent()}, this, [this, r, serial](int status, const QByteArray &body, const QString &error) {
            if (serial != m_serial)
                return;
            m_downloading = -1;
            emit changed();
            if (status != 200 || body.isEmpty()) {
                qCWarning(lcSubs) << "subtitle download:" << status << error;
                emit failed(tr("The subtitles did not download."));
                return;
            }
            save(r, body);
        }, 8 * 1024 * 1024);
    };
    if (r.value(QStringLiteral("source")).toString() == u"addon") {
        fetchFile(r.value(QStringLiteral("url")).toString());
        return;
    }
    // OpenSubtitles: a link for it first (it counts against the day's downloads)
    const QByteArray body = QJsonDocument(QJsonObject{{QStringLiteral("file_id"), r.value(QStringLiteral("fileId")).toLongLong()}})
                                .toJson(QJsonDocument::Compact);
    Http::send(QByteArrayLiteral("POST"), apiBase() + QStringLiteral("/download"), apiHeaders(true), body, this,
               [this, serial, fetchFile](int status, const QByteArray &answer, const QString &error) {
        if (serial != m_serial)
            return;
        const QJsonObject o = QJsonDocument::fromJson(answer).object();
        const QString link = o.value(QStringLiteral("link")).toString();
        if (status != 200 || link.isEmpty()) {
            qCWarning(lcSubs) << "OpenSubtitles download:" << status << error << answer.left(200);
            m_downloading = -1;
            emit changed();
            if (status == 401)
                m_settings->setOpenSubtitlesToken(QString());
            emit failed(status == 406 || o.value(QStringLiteral("remaining")).toInt(1) <= 0
                            ? (account().isEmpty() ? tr("Today’s OpenSubtitles downloads are used up: sign in to OpenSubtitles in Settings › Subtitles for more.")
                                                   : tr("Today’s OpenSubtitles downloads are used up."))
                        : status == 401 ? tr("OpenSubtitles asks to sign in again (Settings › Subtitles).")
                                        : tr("OpenSubtitles did not give the subtitles."));
            return;
        }
        fetchFile(link);
    });
}

void Subtitles::save(const QVariantMap &r, const QByteArray &dataIn)
{
    QByteArray data = dataIn;
    // what kind of file it is: its address says, or its first line
    QString ext = QFileInfo(QUrl(r.value(QStringLiteral("url")).toString()).path()).suffix().toLower();
    const QByteArray head = data.left(64).trimmed();
    if (ext != u"srt" && ext != u"vtt" && ext != u"ass" && ext != u"ssa" && ext != u"sub")
        ext = head.startsWith("WEBVTT") ? QStringLiteral("vtt") : head.contains("[Script Info]") ? QStringLiteral("ass") : QStringLiteral("srt");
    const QString lang = threeLetter(r.value(QStringLiteral("languageId")).toInt());
    // beside the video, named like it (the player finds it there next time
    // too), or in the app's folder for a stream or a folder it cannot write
    QString dir, base;
    if (!m_context.localPath.isEmpty()) {
        const QFileInfo video(m_context.localPath);
        dir = video.absolutePath();
        base = video.completeBaseName();
        if (!QFileInfo(dir).isWritable())
            dir.clear();
    }
    if (dir.isEmpty()) {
        dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/subtitles");
        QDir().mkpath(dir);
        if (base.isEmpty())
            base = clean(m_lookedFor.isEmpty() ? QStringLiteral("subtitles") : m_lookedFor);
    }
    QString path = dir + QLatin1Char('/') + base + QLatin1Char('.') + lang + QLatin1Char('.') + ext;
    for (int n = 2; QFileInfo::exists(path); ++n) {
        QFile existing(path);
        if (existing.open(QIODevice::ReadOnly) && existing.readAll() == data)
            break; // the same one: added again
        path = dir + QLatin1Char('/') + base + QLatin1Char('.') + lang + QLatin1Char('.') + QString::number(n) + QLatin1Char('.') + ext;
    }
    if (!QFileInfo::exists(path)) {
        QSaveFile f(path);
        if (!f.open(QIODevice::WriteOnly) || f.write(data) != data.size() || !f.commit()) {
            emit failed(tr("The subtitles could not be saved."));
            return;
        }
    }
    qCInfo(lcSubs) << "saved" << path;
    m_player->addSubtitle(QUrl::fromLocalFile(path));
    emit added(r.value(QStringLiteral("language")).toString());
}

void Subtitles::signIn(const QString &user, const QString &password)
{
    if (!openSubtitles() || user.trimmed().isEmpty() || password.isEmpty())
        return;
    m_signingIn = true;
    emit accountChanged();
    const QByteArray body = QJsonDocument(QJsonObject{{QStringLiteral("username"), user.trimmed()},
                                                      {QStringLiteral("password"), password}}).toJson(QJsonDocument::Compact);
    QStringList headers = apiHeaders(true);
    headers.removeIf([](const QString &h) { return h.startsWith(QLatin1String("Authorization:")); });
    Http::send(QByteArrayLiteral("POST"), apiBase() + QStringLiteral("/login"), headers, body, this,
               [this, user](int status, const QByteArray &answer, const QString &) {
        m_signingIn = false;
        const QString token = QJsonDocument::fromJson(answer).object().value(QStringLiteral("token")).toString();
        if (status == 200 && !token.isEmpty()) {
            m_settings->setOpenSubtitlesUser(user.trimmed());
            m_settings->setOpenSubtitlesToken(token);
        } else {
            emit signInFailed(status == 401 ? tr("The name or the password is not right.")
                              : status == 403 ? tr("OpenSubtitles did not accept the API key.")
                                              : tr("OpenSubtitles did not answer."));
        }
        emit accountChanged();
    });
}

void Subtitles::signOut()
{
    if (!m_settings->openSubtitlesToken().isEmpty())
        Http::send(QByteArrayLiteral("DELETE"), apiBase() + QStringLiteral("/logout"), apiHeaders(false), QByteArray(), this,
                   [](int, const QByteArray &, const QString &) {});
    m_settings->setOpenSubtitlesToken(QString());
    emit accountChanged();
}
