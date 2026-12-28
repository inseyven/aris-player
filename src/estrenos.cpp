// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "estrenos.h"

#include "addons.h"
#include "http.h"
#include "interfacelanguage.h"
#include "mpvplayer.h"
#include "secretstore.h"

#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLocale>
#include <QRandomGenerator>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrlQuery>

namespace {

const QString kSecretPrefix = QStringLiteral("ARIS/estrenos/");

QString randomId(int length)
{
    static const char alphabet[] = "abcdefghijkmnopqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";
    QString s;
    for (int i = 0; i < length; ++i)
        s += QLatin1Char(alphabet[QRandomGenerator::system()->bounded(int(sizeof(alphabet) - 1))]);
    return s;
}

QString filePath()
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(dir);
    return dir + QStringLiteral("/estrenos.json");
}

// an add-on's address ARIS may talk to: the web, or this computer (trying one)
bool reachable(const QUrl &u)
{
    if (u.scheme() == u"https" && !u.host().isEmpty())
        return true;
    return u.scheme() == u"http" && (u.host() == u"localhost" || u.host() == u"127.0.0.1");
}

QString normalizedCode(const QString &code)
{
    QString s;
    for (const QChar c : code.toUpper())
        if (c.isLetterOrNumber() && c.unicode() < 128)
            s += c;
    if (s.size() != 12)
        return {};
    return s.left(4) + QLatin1Char('-') + s.mid(4, 4) + QLatin1Char('-') + s.mid(8);
}

} // namespace

Estrenos::Estrenos(Addons *addons, MpvPlayer *player, InterfaceLanguage *language, QObject *parent)
    : QObject(parent)
    , m_addons(addons)
    , m_player(player)
    , m_language(language)
{
    load();
    m_poll.setInterval(3000);
    connect(&m_poll, &QTimer::timeout, this, &Estrenos::claim);
    // the time passes: rentals end, premieres begin
    m_tick.setInterval(60 * 1000);
    connect(&m_tick, &QTimer::timeout, this, &Estrenos::bump);
    m_tick.start();
    // a film of a box office playing: how far, every two minutes and at its end
    m_viewingTimer.setInterval(2 * 60 * 1000);
    connect(&m_viewingTimer, &QTimer::timeout, this, [this] { sendViewing(false); });
    connect(m_addons, &Addons::currentChanged, this, [this] {
        if (m_playingFilm.isEmpty())
            return;
        const bool same = m_addons->current().value(QStringLiteral("videoId")).toString() == m_playingFilm;
        if (!same) {
            sendViewing(false);
            m_playingFilm.clear();
            m_viewingTimer.stop();
        }
    });
    connect(m_player, &MpvPlayer::endOfFile, this, [this] {
        if (!m_playingFilm.isEmpty() && m_addons->itemPlaying())
            sendViewing(true);
    });
    connect(m_addons, &Addons::moved, this, [this](const QString &, const QString &) { bump(); });
}

// ---- what is kept ----

void Estrenos::load()
{
    QFile f(filePath());
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    m_sharesViewing = o.value(QStringLiteral("sharesViewing")).toBool(true);
    const QJsonObject viewers = o.value(QStringLiteral("viewers")).toObject();
    for (auto it = viewers.begin(); it != viewers.end(); ++it)
        m_viewers.insert(it.key(), it.value().toString());
    for (const QJsonValue &v : o.value(QStringLiteral("purchases")).toArray()) {
        const QJsonObject p = v.toObject();
        Purchase x;
        x.addonId = p.value(QStringLiteral("addonId")).toString();
        x.film = p.value(QStringLiteral("film")).toString();
        x.title = p.value(QStringLiteral("title")).toString();
        x.offer = p.value(QStringLiteral("offer")).toString();
        x.ref = p.value(QStringLiteral("ref")).toString();
        x.label = p.value(QStringLiteral("label")).toString();
        x.validFrom = p.value(QStringLiteral("validFrom")).toDouble();
        x.validUntil = p.value(QStringLiteral("validUntil")).toDouble();
        x.hours = p.value(QStringLiteral("hours")).toInt();
        x.started = p.value(QStringLiteral("started")).toBool();
        if (!x.addonId.isEmpty() && !x.film.isEmpty() && !x.ref.isEmpty())
            m_purchases.append(x);
    }
}

void Estrenos::save() const
{
    QJsonArray list;
    for (const Purchase &p : m_purchases)
        list.append(QJsonObject{{QStringLiteral("addonId"), p.addonId}, {QStringLiteral("film"), p.film},
                                {QStringLiteral("title"), p.title}, {QStringLiteral("offer"), p.offer},
                                {QStringLiteral("ref"), p.ref}, {QStringLiteral("label"), p.label},
                                {QStringLiteral("validFrom"), p.validFrom}, {QStringLiteral("validUntil"), p.validUntil},
                                {QStringLiteral("hours"), p.hours}, {QStringLiteral("started"), p.started}});
    QJsonObject viewers;
    for (auto it = m_viewers.cbegin(); it != m_viewers.cend(); ++it)
        viewers.insert(it.key(), it.value());
    QSaveFile f(filePath());
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QJsonDocument(QJsonObject{{QStringLiteral("purchases"), list}, {QStringLiteral("viewers"), viewers},
                                      {QStringLiteral("sharesViewing"), m_sharesViewing}})
                .toJson(QJsonDocument::Indented));
    f.commit();
}

void Estrenos::bump()
{
    ++m_revision;
    emit purchasesChanged();
}

void Estrenos::setSharesViewing(bool on)
{
    if (m_sharesViewing == on)
        return;
    m_sharesViewing = on;
    save();
    emit sharesViewingChanged();
}

QString Estrenos::addonIdOf(const QString &addonUrl) const
{
    return m_addons->manifestOf(addonUrl).value(QStringLiteral("id")).toString();
}

QString Estrenos::baseOf(const QString &addonUrl) const
{
    return m_addons->baseOf(addonUrl);
}

QString Estrenos::viewerFor(const QString &addonId)
{
    QString v = m_viewers.value(addonId);
    if (v.isEmpty()) {
        v = QStringLiteral("v_") + randomId(22);
        m_viewers.insert(addonId, v);
        save();
    }
    return v;
}

void Estrenos::keep(const QString &addonId, const QJsonObject &info)
{
    const QString code = normalizedCode(info.value(QStringLiteral("code")).toString());
    const QString film = info.value(QStringLiteral("film")).toString();
    if (code.isEmpty() || film.isEmpty() || addonId.isEmpty())
        return;
    // the same code again: its line updated
    Purchase *existing = nullptr;
    for (Purchase &p : m_purchases)
        if (p.addonId == addonId && SecretStore::get(kSecretPrefix + p.ref) == code.toUtf8())
            existing = &p;
    Purchase fresh;
    Purchase &p = existing ? *existing : fresh;
    if (!existing) {
        p.ref = randomId(16);
        if (!SecretStore::set(kSecretPrefix + p.ref, code.toUtf8()))
            return;
    }
    p.addonId = addonId;
    p.film = film;
    p.title = info.value(QStringLiteral("title")).toString().left(200);
    p.offer = info.value(QStringLiteral("offer")).toString().left(20);
    p.label = info.value(QStringLiteral("label")).toString().left(60);
    p.validFrom = info.value(QStringLiteral("validFrom")).toDouble();
    p.validUntil = info.value(QStringLiteral("validUntil")).toDouble();
    p.hours = info.value(QStringLiteral("hours")).toInt();
    p.started = info.value(QStringLiteral("started")).toBool();
    if (!existing)
        m_purchases.append(p);
    save();
    bump();
}

QVariantList Estrenos::purchases() const
{
    QVariantList out;
    for (const Purchase &p : m_purchases)
        out.append(QVariantMap{{QStringLiteral("addonUrl"), m_addons->urlOfId(p.addonId)},
                               {QStringLiteral("addonId"), p.addonId}, {QStringLiteral("film"), p.film},
                               {QStringLiteral("title"), p.title}, {QStringLiteral("offer"), p.offer},
                               {QStringLiteral("validFrom"), p.validFrom}, {QStringLiteral("validUntil"), p.validUntil},
                               {QStringLiteral("hours"), p.hours}, {QStringLiteral("started"), p.started},
                               {QStringLiteral("label"), p.label}});
    return out;
}

// the purchase that plays best now: one that plays, else one still to
// come, else the last that ended
const Estrenos::Purchase *Estrenos::bestFor(const QString &addonId, const QString &film) const
{
    const double now = double(QDateTime::currentMSecsSinceEpoch());
    const Purchase *best = nullptr;
    int bestRank = -1;
    for (const Purchase &p : m_purchases) {
        if (p.addonId != addonId || p.film != film)
            continue;
        const double until = p.validUntil > 0 ? p.validUntil : 0;
        int rank;
        if (p.validFrom > now)
            rank = 2;
        else if (until > 0 && until < now)
            rank = 1;
        else
            rank = p.offer == u"purchase" ? 5 : (p.hours > 0 && !p.started ? 3 : 4);
        if (rank > bestRank) {
            best = &p;
            bestRank = rank;
        }
    }
    return best;
}

QVariantMap Estrenos::ownership(const QString &addonUrl, const QString &film) const
{
    const Purchase *p = bestFor(addonIdOf(addonUrl), film);
    if (!p)
        return {{QStringLiteral("owned"), false}};
    const double now = double(QDateTime::currentMSecsSinceEpoch());
    const QString state = p->validFrom > now ? QStringLiteral("not_yet")
                          : (p->validUntil > 0 && p->validUntil < now) ? QStringLiteral("expired")
                                                                       : QStringLiteral("ready");
    return {{QStringLiteral("owned"), true}, {QStringLiteral("offer"), p->offer}, {QStringLiteral("state"), state},
            {QStringLiteral("validFrom"), p->validFrom}, {QStringLiteral("validUntil"), p->validUntil},
            {QStringLiteral("hours"), p->hours}, {QStringLiteral("started"), p->started}, {QStringLiteral("label"), p->label}};
}

QString Estrenos::codeOf(const QString &addonUrl, const QString &film) const
{
    const Purchase *p = bestFor(addonIdOf(addonUrl), film);
    return p ? QString::fromUtf8(SecretStore::get(kSecretPrefix + p->ref)) : QString();
}

QString Estrenos::money(int cents, const QString &currency, bool brief) const
{
    const QLocale locale(m_language ? m_language->current() : QStringLiteral("en"));
    const QString c = currency.toUpper();
    const QString symbol = c == u"EUR" ? QStringLiteral("€") : c == u"USD" ? QStringLiteral("$")
                           : c == u"GBP" ? QStringLiteral("£") : c;
    const double value = cents / 100.0;
    return locale.toCurrencyString(value, symbol, brief && cents % 100 == 0 ? 0 : 2);
}

// ---- talking to the add-on ----

void Estrenos::post(const QString &addonUrl, const QString &path, const QJsonObject &body,
                    const std::function<void(int, const QJsonObject &, const QString &)> &done)
{
    const QString base = baseOf(addonUrl);
    if (base.isEmpty() || !reachable(QUrl(base))) {
        done(0, {}, tr("This add-on is not here any more."));
        return;
    }
    Http::send("POST", base + path, {QStringLiteral("Content-Type: application/json")},
               QJsonDocument(body).toJson(QJsonDocument::Compact), this,
               [done](int status, const QByteArray &answer, const QString &error) {
                   done(status, QJsonDocument::fromJson(answer).object(), error);
               }, 1024 * 1024, 20000);
}

QString Estrenos::errorText(const QString &error, const QJsonObject &answer) const
{
    if (error == u"not_yet") {
        const double at = answer.value(QStringLiteral("showtime")).toDouble() > 0 ? answer.value(QStringLiteral("showtime")).toDouble()
                                                                                  : answer.value(QStringLiteral("from")).toDouble();
        if (at > 0) {
            const QLocale locale(m_language ? m_language->current() : QStringLiteral("en"));
            return tr("It starts on %1.").arg(locale.toString(QDateTime::fromMSecsSinceEpoch(qint64(at)), QLocale::ShortFormat));
        }
        return tr("It has not started yet.");
    }
    if (error == u"expired")
        return tr("Your ticket for it has ended.");
    if (error == u"invalid")
        return tr("This code does not play this film.");
    if (error == u"not_on_sale" || error == u"no_such_offer")
        return tr("It is not on sale now.");
    if (error == u"bad_tip")
        return tr("That tip is below the smallest one.");
    if (error == u"no_video")
        return tr("Its video is not ready yet.");
    if (error == u"not_found")
        return tr("Nothing was bought with that email and order number.");
    if (error == u"checkout_failed")
        return tr("The checkout did not open: %1").arg(answer.value(QStringLiteral("message")).toString().left(200));
    return error.isEmpty() ? tr("The add-on did not answer.") : error.left(200);
}

void Estrenos::setCheckout(const QVariantMap &c)
{
    m_checkout = c;
    emit checkoutChanged();
}

void Estrenos::buy(const QString &addonUrl, const QString &film, const QString &offer, int tip, const QVariantMap &item)
{
    const QString title = item.value(QStringLiteral("name")).toString();
    const QString addonId = addonIdOf(addonUrl);
    if (addonId.isEmpty())
        return;
    m_poll.stop();
    setCheckout({{QStringLiteral("state"), QStringLiteral("opening")}, {QStringLiteral("addonUrl"), addonUrl},
                 {QStringLiteral("film"), film}, {QStringLiteral("title"), title}, {QStringLiteral("offer"), offer},
                 {QStringLiteral("item"), item}});
    const QJsonObject body{{QStringLiteral("film"), film}, {QStringLiteral("offer"), offer}, {QStringLiteral("tip"), qMax(0, tip)},
                           {QStringLiteral("viewer"), viewerFor(addonId)}};
    post(addonUrl, QStringLiteral("/estrenos/checkout"), body, [this, addonUrl, film](int status, const QJsonObject &a, const QString &error) {
        if (m_checkout.value(QStringLiteral("film")).toString() != film || m_checkout.value(QStringLiteral("state")).toString() != u"opening")
            return; // cancelled meanwhile
        const QUrl url(a.value(QStringLiteral("url")).toString());
        if (status != 200 || !reachable(url)) {
            QVariantMap c = m_checkout;
            c.insert(QStringLiteral("state"), QStringLiteral("error"));
            c.insert(QStringLiteral("error"), errorText(a.value(QStringLiteral("error")).toString().isEmpty() ? error
                                                                                                    : a.value(QStringLiteral("error")).toString(), a));
            setCheckout(c);
            return;
        }
        QVariantMap c = m_checkout;
        c.insert(QStringLiteral("state"), QStringLiteral("waiting"));
        c.insert(QStringLiteral("session"), a.value(QStringLiteral("session")).toString());
        c.insert(QStringLiteral("url"), url.toString());
        c.insert(QStringLiteral("test"), a.value(QStringLiteral("test")).toBool());
        setCheckout(c);
        QDesktopServices::openUrl(url);
        // asked every few seconds while it is paid (20 minutes at most)
        m_pollUntil = QDateTime::currentMSecsSinceEpoch() + 20 * 60 * 1000;
        m_poll.start();
    });
}

void Estrenos::reopenCheckout()
{
    const QUrl url(m_checkout.value(QStringLiteral("url")).toString());
    if (m_checkout.value(QStringLiteral("state")).toString() == u"waiting" && reachable(url))
        QDesktopServices::openUrl(url);
}

void Estrenos::cancelCheckout()
{
    m_poll.stop();
    setCheckout({});
}

void Estrenos::claim()
{
    if (m_checkout.value(QStringLiteral("state")).toString() != u"waiting") {
        m_poll.stop();
        return;
    }
    if (QDateTime::currentMSecsSinceEpoch() > m_pollUntil) {
        m_poll.stop();
        QVariantMap c = m_checkout;
        c.insert(QStringLiteral("state"), QStringLiteral("error"));
        c.insert(QStringLiteral("error"), tr("The payment did not come back. If you paid, use “Recover my purchases”."));
        setCheckout(c);
        return;
    }
    const QString session = m_checkout.value(QStringLiteral("session")).toString();
    const QString addonUrl = m_checkout.value(QStringLiteral("addonUrl")).toString();
    post(addonUrl, QStringLiteral("/estrenos/claim"), {{QStringLiteral("session"), session}},
         [this, session, addonUrl](int status, const QJsonObject &a, const QString &) {
             if (m_checkout.value(QStringLiteral("session")).toString() != session || status != 200)
                 return;
             const QString st = a.value(QStringLiteral("status")).toString();
             if (st == u"pending")
                 return;
             m_poll.stop();
             QVariantMap c = m_checkout;
             if (st == u"paid" && a.contains(QStringLiteral("code"))) {
                 keep(addonIdOf(addonUrl), a);
                 c.insert(QStringLiteral("state"), QStringLiteral("paid"));
                 c.insert(QStringLiteral("validFrom"), a.value(QStringLiteral("validFrom")).toDouble());
                 c.insert(QStringLiteral("validUntil"), a.value(QStringLiteral("validUntil")).toDouble());
                 c.insert(QStringLiteral("hours"), a.value(QStringLiteral("hours")).toInt());
             } else if (st == u"paid") {
                 c.insert(QStringLiteral("state"), QStringLiteral("thanks"));
             } else {
                 c.insert(QStringLiteral("state"), st == u"refused" ? QStringLiteral("refused") : QStringLiteral("failed"));
             }
             setCheckout(c);
         });
}

void Estrenos::redeem(const QString &addonUrl, const QString &code)
{
    const QString c = normalizedCode(code);
    if (c.isEmpty()) {
        emit redeemed(false, tr("A code has twelve letters and numbers."), addonUrl, QString());
        return;
    }
    post(addonUrl, QStringLiteral("/estrenos/redeem"), {{QStringLiteral("code"), c}},
         [this, addonUrl](int status, const QJsonObject &a, const QString &error) {
             if (status != 200) {
                 emit redeemed(false, status == 404 ? tr("This add-on does not know that code.") : errorText(error, a), addonUrl, QString());
                 return;
             }
             keep(addonIdOf(addonUrl), a);
             emit redeemed(true, a.value(QStringLiteral("title")).toString(), addonUrl, a.value(QStringLiteral("film")).toString());
         });
}

void Estrenos::recover(const QString &addonUrl, const QString &email, const QString &order)
{
    post(addonUrl, QStringLiteral("/estrenos/recover"),
         {{QStringLiteral("email"), email.trimmed()}, {QStringLiteral("order"), order.trimmed()}},
         [this, addonUrl](int status, const QJsonObject &a, const QString &error) {
             if (status != 200) {
                 emit recovered(0, errorText(a.value(QStringLiteral("error")).toString().isEmpty() ? error : a.value(QStringLiteral("error")).toString(), a));
                 return;
             }
             const QString id = addonIdOf(addonUrl);
             int n = 0;
             for (const QJsonValue &v : a.value(QStringLiteral("purchases")).toArray()) {
                 keep(id, v.toObject());
                 ++n;
             }
             emit recovered(n, QString());
         });
}

void Estrenos::play(const QString &addonUrl, const QString &film, const QVariantMap &itemIn)
{
    const QString addonId = addonIdOf(addonUrl);
    QVariantMap item = itemIn;
    emit opening(item.value(QStringLiteral("name")).toString());
    const QJsonObject body{{QStringLiteral("film"), film}, {QStringLiteral("code"), codeOf(addonUrl, film)},
                           {QStringLiteral("viewer"), viewerFor(addonId)}};
    post(addonUrl, QStringLiteral("/estrenos/play"), body, [this, addonUrl, addonId, film, item](int status, const QJsonObject &a, const QString &error) mutable {
        const QJsonArray streams = a.value(QStringLiteral("streams")).toArray();
        const QString url = streams.isEmpty() ? QString() : streams.first().toObject().value(QStringLiteral("url")).toString();
        if (status != 200 || url.isEmpty() || !QUrl(url).isValid() || !(url.startsWith(QLatin1String("https://")) || url.startsWith(QLatin1String("http://")))) {
            emit playFailed(errorText(a.value(QStringLiteral("error")).toString().isEmpty() ? error : a.value(QStringLiteral("error")).toString(), a));
            return;
        }
        // a rental starts now: its end known
        for (Purchase &p : m_purchases)
            if (p.addonId == addonId && p.film == film && p.hours > 0 && !p.started) {
                p.started = true;
                if (a.value(QStringLiteral("until")).toDouble() > 0)
                    p.validUntil = a.value(QStringLiteral("until")).toDouble();
                save();
                bump();
            }
        const double start = a.value(QStringLiteral("start")).toDouble();
        if (start > 0)
            item.insert(QStringLiteral("start"), start);
        item.insert(QStringLiteral("addonUrl"), addonUrl);
        m_playingAddon = addonUrl;
        m_playingFilm = item.value(QStringLiteral("videoId")).toString().isEmpty() ? film : item.value(QStringLiteral("videoId")).toString();
        m_lastMinute = -1;
        m_addons->play({{QStringLiteral("url"), url}, {QStringLiteral("title"), streams.first().toObject().value(QStringLiteral("title")).toString()},
                        {QStringLiteral("estrenos"), true}},
                       item);
        if (m_sharesViewing)
            m_viewingTimer.start();
    });
}

void Estrenos::sendViewing(bool finished)
{
    if (!m_sharesViewing || m_playingFilm.isEmpty() || m_player->duration() <= 0)
        return;
    const int minute = int(m_player->time() / 60);
    if (!finished && minute == m_lastMinute)
        return;
    m_lastMinute = minute;
    const QString addonId = addonIdOf(m_playingAddon);
    post(m_playingAddon, QStringLiteral("/estrenos/events"),
         {{QStringLiteral("viewer"), viewerFor(addonId)}, {QStringLiteral("film"), m_playingFilm},
          {QStringLiteral("minute"), minute}, {QStringLiteral("finished"), finished || m_player->time() >= 0.93 * m_player->duration()}},
         [](int, const QJsonObject &, const QString &) {});
}

// ---- links ----

bool Estrenos::handleLink(const QUrl &url)
{
    if (url.scheme() != u"aris" || url.host() != u"estrenos")
        return false;
    const QUrlQuery q(url);
    if (url.path() == u"/return") {
        const QString session = q.queryItemValue(QStringLiteral("session"), QUrl::FullyDecoded);
        const QString addonUrl = m_addons->urlOfId(q.queryItemValue(QStringLiteral("addon"), QUrl::FullyDecoded));
        emit raise();
        if (addonUrl.isEmpty() || session.isEmpty())
            return true;
        // ARIS was closed meanwhile: the checkout taken up again
        if (m_checkout.value(QStringLiteral("session")).toString() != session)
            setCheckout({{QStringLiteral("state"), QStringLiteral("waiting")}, {QStringLiteral("addonUrl"), addonUrl},
                         {QStringLiteral("session"), session}});
        m_pollUntil = QDateTime::currentMSecsSinceEpoch() + 5 * 60 * 1000;
        m_poll.start();
        claim();
        return true;
    }
    if (url.path() == u"/redeem") {
        const QString addon = Addons::manifestAddress(q.queryItemValue(QStringLiteral("addon"), QUrl::FullyDecoded));
        const QString code = normalizedCode(q.queryItemValue(QStringLiteral("code"), QUrl::FullyDecoded));
        emit raise();
        if (addon.isEmpty() || code.isEmpty() || !reachable(QUrl(addon)))
            return true;
        m_pendingLink = {{QStringLiteral("kind"), QStringLiteral("redeem")}, {QStringLiteral("addonUrl"), addon},
                         {QStringLiteral("host"), QUrl(addon).host()}, {QStringLiteral("code"), code},
                         {QStringLiteral("installed"), !m_addons->baseOf(addon).isEmpty()}};
        emit pendingLinkChanged();
        return true;
    }
    return true;
}

void Estrenos::acceptLink()
{
    const QVariantMap link = m_pendingLink;
    m_pendingLink.clear();
    emit pendingLinkChanged();
    if (link.value(QStringLiteral("kind")).toString() != u"redeem")
        return;
    const QString addon = link.value(QStringLiteral("addonUrl")).toString();
    const QString code = link.value(QStringLiteral("code")).toString();
    if (!m_addons->baseOf(addon).isEmpty()) {
        redeem(addon, code);
        return;
    }
    // added first, then the code
    auto *once = new QMetaObject::Connection;
    *once = connect(m_addons, &Addons::changed, this, [this, addon, code, once] {
        if (m_addons->baseOf(addon).isEmpty())
            return;
        disconnect(*once);
        delete once;
        redeem(addon, code);
    });
    m_addons->install(addon);
}

void Estrenos::declineLink()
{
    m_pendingLink.clear();
    emit pendingLinkChanged();
}
