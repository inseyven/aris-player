// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// The author's signature on a release (tools/sign_release.py signs; only the
// public key is here). Two checks:
//  - this program's own file: an official build carries the signature at its
//    end; a modified or rebuilt copy does not (it says so in Settings ›
//    Advanced and in messages.txt, and it does not update itself from the
//    official downloads)
//  - the downloads' latest.json: no update is taken unless it is signed
#pragma once

#include <QByteArray>
#include <QObject>

class ReleaseSignature : public QObject
{
    Q_OBJECT
    // "checking", "official", "unofficial" (modified, or no signature),
    // "unsupported" (where builds are not signed: Linux)
    Q_PROPERTY(QString build READ build NOTIFY buildChanged)
    Q_PROPERTY(bool official READ official NOTIFY buildChanged)
    Q_PROPERTY(QString author READ author CONSTANT)

public:
    explicit ReleaseSignature(QObject *parent = nullptr);

    QString build() const { return m_build; }
    bool official() const { return m_build == QLatin1String("official"); }
    QString author() const { return QStringLiteral("Seyven"); }

    // starts the check of this program's file (in the background)
    void checkSelf();

    // the terms of use, and the notices of the parts by others (opened as
    // text files)
    Q_INVOKABLE void openTerms() const;
    // where those who want to can give something to the project (the browser)
    Q_INVOKABLE void openSupport() const;
    Q_INVOKABLE void openNotices() const;

    // `signature`: the 64 raw bytes, or their base64
    static bool verify(const QByteArray &data, const QByteArray &signature);
    // a signed file's contents without the signature, and the signature
    // (empty when it carries none)
    static QByteArray splitSigned(const QByteArray &file, QByteArray *signature);

    // the singleton (for the updater, which has no pointer to it)
    static ReleaseSignature *instance();

signals:
    void buildChanged();

private:
    QString m_build = QStringLiteral("checking");
};
