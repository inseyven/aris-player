// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "studio.h"

#include "addons.h"
#include "http.h"
#include "secretstore.h"

#include <QClipboard>
#include <QDesktopServices>
#include <QGuiApplication>
#include <QDir>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QSaveFile>
#include <QStandardPaths>
#include <QUrlQuery>

namespace {

QString filePath()
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(dir);
    return dir + QStringLiteral("/studio.json");
}

bool reachable(const QUrl &u)
{
    if (u.scheme() == u"https" && !u.host().isEmpty())
        return true;
    return u.scheme() == u"http" && (u.host() == u"localhost" || u.host() == u"127.0.0.1");
}

QString baseOf(const QString &manifest)
{
    return manifest.endsWith(QLatin1String("/manifest.json")) ? manifest.chopped(14) : manifest;
}

} // namespace

Studio::Studio(Addons *addons, QObject *parent)
    : QObject(parent)
    , m_addons(addons)
{
    load();
    // (whether Studio has a place in the rail follows the links too)
    connect(this, &Studio::linkedChanged, this, &Studio::shownChanged);
    // the add-on moved: its new address
    connect(m_addons, &Addons::moved, this, [this](const QString &from, const QString &to) {
        for (Linked &s : m_studios)
            if (s.addonUrl == from)
                s.addonUrl = to;
        save();
        emit linkedChanged();
    });
}

void Studio::load()
{
    QFile f(filePath());
    if (!f.open(QIODevice::ReadOnly))
        return;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    for (const QJsonValue &v : o.value(QStringLiteral("studios")).toArray()) {
        const QJsonObject s = v.toObject();
        Linked l{s.value(QStringLiteral("addonId")).toString(), s.value(QStringLiteral("addonUrl")).toString(),
                 s.value(QStringLiteral("name")).toString(), s.value(QStringLiteral("device")).toString()};
        // (its key must still be there: a link without one is no link)
        if (!l.addonId.isEmpty() && !SecretStore::get(keyName(l.addonId)).isEmpty())
            m_studios.append(l);
    }
    m_current = o.value(QStringLiteral("current")).toString();
    m_shown = o.value(QStringLiteral("shown")).toBool();
}

void Studio::save() const
{
    QJsonArray list;
    for (const Linked &s : m_studios)
        list.append(QJsonObject{{QStringLiteral("addonId"), s.addonId}, {QStringLiteral("addonUrl"), s.addonUrl},
                                {QStringLiteral("name"), s.name}, {QStringLiteral("device"), s.device}});
    QSaveFile f(filePath());
    if (!f.open(QIODevice::WriteOnly))
        return;
    f.write(QJsonDocument(QJsonObject{{QStringLiteral("studios"), list}, {QStringLiteral("current"), m_current},
                                      {QStringLiteral("shown"), m_shown}})
                .toJson(QJsonDocument::Indented));
    f.commit();
}

QVariantList Studio::studios() const
{
    QVariantList out;
    for (const Linked &s : m_studios)
        out.append(QVariantMap{{QStringLiteral("addonId"), s.addonId}, {QStringLiteral("addonUrl"), s.addonUrl},
                               {QStringLiteral("name"), s.name}, {QStringLiteral("device"), s.device}});
    return out;
}

QVariantMap Studio::current() const
{
    if (m_demo)
        return {{QStringLiteral("addonId"), QStringLiteral("demo")}, {QStringLiteral("name"), QStringLiteral("Aurora Films")},
                {QStringLiteral("host"), QString()}, {QStringLiteral("demo"), true}};
    for (const Linked &s : m_studios)
        if (s.addonId == m_current)
            return {{QStringLiteral("addonId"), s.addonId}, {QStringLiteral("addonUrl"), s.addonUrl},
                    {QStringLiteral("name"), s.name}, {QStringLiteral("device"), s.device},
                    {QStringLiteral("host"), QUrl(s.addonUrl).host()}};
    if (!m_studios.isEmpty()) {
        const Linked &s = m_studios.first();
        return {{QStringLiteral("addonId"), s.addonId}, {QStringLiteral("addonUrl"), s.addonUrl},
                {QStringLiteral("name"), s.name}, {QStringLiteral("device"), s.device},
                {QStringLiteral("host"), QUrl(s.addonUrl).host()}};
    }
    return {};
}

void Studio::select(const QString &addonId)
{
    m_current = addonId;
    save();
    emit linkedChanged();
}

int Studio::request(const Linked &s, const QByteArray &method, const QString &path, const QByteArray &body)
{
    const int id = m_next++;
    const QByteArray key = SecretStore::get(keyName(s.addonId));
    const QString base = baseOf(s.addonUrl);
    if (key.isEmpty() || !reachable(QUrl(base))) {
        QMetaObject::invokeMethod(this, [this, id] { emit answered(id, QVariant(), tr("This device is no longer linked.")); }, Qt::QueuedConnection);
        return id;
    }
    QStringList headers{QStringLiteral("Authorization: Bearer ") + QString::fromUtf8(key)};
    if (!body.isEmpty())
        headers << QStringLiteral("Content-Type: application/json");
    const Http::Done done = [this, id](int status, const QByteArray &answer, const QString &error) {
        const QJsonDocument doc = QJsonDocument::fromJson(answer);
        if (status == 401) {
            emit answered(id, QVariant(), tr("The add-on took this device’s key away. Link it again from its admin page."));
            return;
        }
        if (status < 200 || status >= 300) {
            const QString why = doc.object().value(QStringLiteral("error")).toString();
            emit answered(id, QVariant(), status == 0 ? tr("The add-on did not answer: %1").arg(error.left(120))
                                                      : tr("The add-on answered %1 (%2).").arg(status).arg(why.left(80)));
            return;
        }
        emit answered(id, doc.object().toVariantMap(), QString());
    };
    const QString url = base + path;
    if (method == "GET")
        Http::get(url, headers, this, done, 4 * 1024 * 1024, 20000);
    else
        Http::send(method, url, headers, body, this, done, 4 * 1024 * 1024, 20000);
    return id;
}

int Studio::get(const QString &path)
{
    if (m_demo)
        return send(QStringLiteral("GET"), path);
    const QVariantMap c = current();
    for (const Linked &s : std::as_const(m_studios))
        if (s.addonId == c.value(QStringLiteral("addonId")).toString())
            return request(s, "GET", path, {});
    return request(Linked{}, "GET", path, {});
}

int Studio::send(const QString &method, const QString &path, const QVariantMap &body)
{
    if (m_demo) {
        const int id = m_next++;
        QString error;
        const QVariant answer = demoAnswer(method.toUpper().toLatin1(), path, body, &error);
        QMetaObject::invokeMethod(this, [this, id, answer, error] { emit answered(id, answer, error); }, Qt::QueuedConnection);
        return id;
    }
    const QVariantMap c = current();
    const QByteArray data = body.isEmpty() && method == u"DELETE" ? QByteArray()
                                                                  : QJsonDocument(QJsonObject::fromVariantMap(body)).toJson(QJsonDocument::Compact);
    for (const Linked &s : std::as_const(m_studios))
        if (s.addonId == c.value(QStringLiteral("addonId")).toString())
            return request(s, method.toUpper().toLatin1(), path, data);
    return request(Linked{}, method.toUpper().toLatin1(), path, data);
}

void Studio::openAdmin()
{
    if (m_demo)
        return;
    const QString base = baseOf(current().value(QStringLiteral("addonUrl")).toString());
    if (reachable(QUrl(base)))
        QDesktopServices::openUrl(QUrl(base + QStringLiteral("/admin")));
}

void Studio::unlink()
{
    if (m_demo) {
        stopDemo();
        return;
    }
    const QVariantMap c = current();
    const QString addonId = c.value(QStringLiteral("addonId")).toString();
    if (addonId.isEmpty())
        return;
    // (the add-on forgets this device's key, if it answers; ARIS forgets it anyway)
    for (const Linked &s : std::as_const(m_studios))
        if (s.addonId == addonId && !s.device.isEmpty())
            request(s, "DELETE", QStringLiteral("/studio/devices/") + QString::fromLatin1(QUrl::toPercentEncoding(s.device)), {});
    QMetaObject::invokeMethod(this, [this, addonId] {
        SecretStore::remove(keyName(addonId));
        m_studios.erase(std::remove_if(m_studios.begin(), m_studios.end(), [&](const Linked &s) { return s.addonId == addonId; }),
                        m_studios.end());
        if (m_current == addonId)
            m_current.clear();
        save();
        emit linkedChanged();
    }, Qt::QueuedConnection);
}

bool Studio::handleLink(const QUrl &url)
{
    if (url.scheme() != u"aris" || url.host() != u"studio" || url.path() != u"/link")
        return false;
    emit raise();
    const QUrlQuery q(url);
    const QString manifest = Addons::manifestAddress(q.queryItemValue(QStringLiteral("addon"), QUrl::FullyDecoded));
    const QString key = q.queryItemValue(QStringLiteral("key"), QUrl::FullyDecoded);
    if (manifest.isEmpty() || key.size() < 20 || key.size() > 200 || !reachable(QUrl(manifest))) {
        m_pendingLink = {{QStringLiteral("error"), tr("This Studio link is not complete. Make a new one on your add-on’s admin page.")}};
        emit pendingLinkChanged();
        return true;
    }
    // who it is, asked with the key before anything is kept
    m_pendingLink = {{QStringLiteral("checking"), true}, {QStringLiteral("host"), QUrl(manifest).host()}};
    emit pendingLinkChanged();
    Http::get(baseOf(manifest) + QStringLiteral("/studio/whoami"), {QStringLiteral("Authorization: Bearer ") + key}, this,
              [this, manifest, key](int status, const QByteArray &answer, const QString &) {
                  const QJsonObject o = QJsonDocument::fromJson(answer).object();
                  const QString addonId = o.value(QStringLiteral("addon")).toObject().value(QStringLiteral("id")).toString();
                  if (status != 200 || addonId.isEmpty()) {
                      m_pendingLink = {{QStringLiteral("error"), status == 401 ? tr("This Studio link was taken away. Make a new one on your add-on’s admin page.")
                                                                                 : tr("Your add-on did not answer. Try the link again in a moment.")}};
                      emit pendingLinkChanged();
                      return;
                  }
                  m_pendingKey = key;
                  m_pendingLink = {{QStringLiteral("studio"), o.value(QStringLiteral("studio")).toString().left(80)},
                                   {QStringLiteral("host"), QUrl(manifest).host()},
                                   {QStringLiteral("addonId"), addonId},
                                   {QStringLiteral("addonUrl"), manifest},
                                   {QStringLiteral("device"), o.value(QStringLiteral("device")).toObject().value(QStringLiteral("id")).toString()},
                                   {QStringLiteral("deviceName"), o.value(QStringLiteral("device")).toObject().value(QStringLiteral("name")).toString().left(60)}};
                  emit pendingLinkChanged();
              }, 256 * 1024, 20000);
    return true;
}

void Studio::acceptLink()
{
    const QVariantMap p = m_pendingLink;
    const QString key = m_pendingKey;
    m_pendingLink.clear();
    m_pendingKey.clear();
    emit pendingLinkChanged();
    const QString addonId = p.value(QStringLiteral("addonId")).toString();
    if (addonId.isEmpty() || key.isEmpty() || !SecretStore::set(keyName(addonId), key.toUtf8()))
        return;
    m_studios.erase(std::remove_if(m_studios.begin(), m_studios.end(), [&](const Linked &s) { return s.addonId == addonId; }),
                    m_studios.end());
    m_studios.append(Linked{addonId, p.value(QStringLiteral("addonUrl")).toString(), p.value(QStringLiteral("studio")).toString(),
                            p.value(QStringLiteral("device")).toString()});
    m_current = addonId;
    m_demo = false;
    save();
    // its films in ARIS too (to see the box office as viewers do)
    if (m_addons->urlOfId(addonId).isEmpty())
        m_addons->install(p.value(QStringLiteral("addonUrl")).toString());
    emit linkedChanged();
    emit opened();
}

void Studio::declineLink()
{
    m_pendingLink.clear();
    m_pendingKey.clear();
    emit pendingLinkChanged();
}

void Studio::copy(const QString &text)
{
    if (auto *c = QGuiApplication::clipboard())
        c->setText(text);
}

void Studio::setShown(bool on)
{
    if (m_shown == on)
        return;
    m_shown = on;
    if (!on)
        m_demo = false;
    save();
    emit shownChanged();
    emit linkedChanged();
}

void Studio::linkFrom(const QString &text)
{
    const QUrl url(text.trimmed());
    if (url.scheme() != u"aris" || !handleLink(url)) {
        m_pendingLink = {{QStringLiteral("error"), tr("That is not a Studio link. Your add-on’s admin page makes one: “Link a device”.")}};
        emit pendingLinkChanged();
    }
}

void Studio::startDemo()
{
    m_demo = true;
    m_demoSales.clear();
    emit linkedChanged();
}

void Studio::stopDemo()
{
    if (!m_demo)
        return;
    m_demo = false;
    m_demoSales.clear();
    emit linkedChanged();
}
