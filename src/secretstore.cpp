// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "secretstore.h"

#ifdef Q_OS_WIN
#include <windows.h>
#include <wincred.h>

namespace SecretStore {

bool set(const QString &name, const QByteArray &secret)
{
    if (secret.size() > CRED_MAX_CREDENTIAL_BLOB_SIZE)
        return false;
    const std::wstring target = name.toStdWString();
    CREDENTIALW c = {};
    c.Type = CRED_TYPE_GENERIC;
    c.TargetName = const_cast<LPWSTR>(target.c_str());
    c.CredentialBlobSize = DWORD(secret.size());
    c.CredentialBlob = reinterpret_cast<LPBYTE>(const_cast<char *>(secret.constData()));
    c.Persist = CRED_PERSIST_LOCAL_MACHINE;
    static const std::wstring user = L"ARIS";
    c.UserName = const_cast<LPWSTR>(user.c_str());
    return CredWriteW(&c, 0);
}

QByteArray get(const QString &name)
{
    PCREDENTIALW c = nullptr;
    if (!CredReadW(reinterpret_cast<LPCWSTR>(name.utf16()), CRED_TYPE_GENERIC, 0, &c) || !c)
        return {};
    const QByteArray out(reinterpret_cast<const char *>(c->CredentialBlob), int(c->CredentialBlobSize));
    CredFree(c);
    return out;
}

void remove(const QString &name)
{
    CredDeleteW(reinterpret_cast<LPCWSTR>(name.utf16()), CRED_TYPE_GENERIC, 0);
}

QStringList list(const QString &prefix)
{
    QStringList out;
    DWORD count = 0;
    PCREDENTIALW *all = nullptr;
    const QString filter = prefix + QLatin1Char('*');
    if (!CredEnumerateW(reinterpret_cast<LPCWSTR>(filter.utf16()), 0, &count, &all) || !all)
        return out;
    for (DWORD i = 0; i < count; ++i)
        if (all[i]->Type == CRED_TYPE_GENERIC && all[i]->TargetName) {
            const QString n = QString::fromWCharArray(all[i]->TargetName);
            if (n.startsWith(prefix))
                out << n;
        }
    CredFree(all);
    return out;
}

} // namespace SecretStore

#elif !defined(Q_OS_MACOS)
// Linux: a JSON file of its own, readable by its user alone
#include <QDir>
#include <QFile>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>
#include <QStandardPaths>

namespace SecretStore {

static QString path()
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
    QDir().mkpath(dir);
    return dir + QStringLiteral("/secrets.json");
}

static QJsonObject load()
{
    QFile f(path());
    if (!f.open(QIODevice::ReadOnly))
        return {};
    return QJsonDocument::fromJson(f.readAll()).object();
}

static bool save(const QJsonObject &o)
{
    QSaveFile f(path());
    if (!f.open(QIODevice::WriteOnly))
        return false;
    f.setPermissions(QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    f.write(QJsonDocument(o).toJson(QJsonDocument::Compact));
    return f.commit();
}

bool set(const QString &name, const QByteArray &secret)
{
    QJsonObject o = load();
    o.insert(name, QString::fromLatin1(secret.toBase64()));
    return save(o);
}

QByteArray get(const QString &name)
{
    return QByteArray::fromBase64(load().value(name).toString().toLatin1());
}

void remove(const QString &name)
{
    QJsonObject o = load();
    if (o.contains(name)) {
        o.remove(name);
        save(o);
    }
}

QStringList list(const QString &prefix)
{
    QStringList out;
    const QJsonObject o = load();
    for (auto it = o.begin(); it != o.end(); ++it)
        if (it.key().startsWith(prefix))
            out << it.key();
    return out;
}

} // namespace SecretStore
#endif
