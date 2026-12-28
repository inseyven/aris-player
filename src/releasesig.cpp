// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "releasesig.h"
#ifdef Q_OS_MACOS
#include "codesign_mac.h"
#endif

#include <QCoreApplication>
#include <QDesktopServices>
#include <QDir>
#include <QStandardPaths>
#include <QUrl>
#include <QFile>
#include <QLoggingCategory>
#include <QPointer>

#include <thread>

extern "C" {
#include "monocypher-ed25519.h"
}

Q_LOGGING_CATEGORY(lcRelease, "visiv.release")

namespace {

// Seyven's release key (public half; the private one never leaves the
// author's hands)
const unsigned char kPublicKey[32] = {
    0xbc, 0x53, 0x60, 0x74, 0x58, 0x97, 0x6d, 0xeb, 0x61, 0xc2, 0xf7, 0xf9, 0x25, 0x4e, 0x4a, 0x38,
    0x60, 0xf2, 0x3f, 0xa1, 0x1d, 0x05, 0x0f, 0x99, 0xa8, 0x93, 0x2d, 0x3b, 0x99, 0x8b, 0xe6, 0x28,
};

// what follows the signature at the end of a signed program
const QByteArray kMark = QByteArrayLiteral("SEYVEN-SIGNED-01");

ReleaseSignature *s_instance = nullptr;

// a text of the program's (:/legal/...), as a file the system opens
void openText(const QString &resource, const QString &name)
{
    QFile in(resource);
    if (!in.open(QIODevice::ReadOnly))
        return;
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/legal");
    QDir().mkpath(dir);
    const QString path = dir + QLatin1Char('/') + name;
    QFile out(path);
    if (out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
        QByteArray text = in.readAll();
#ifdef Q_OS_WIN
        text.replace("\r\n", "\n");
        text.replace("\n", "\r\n");
        // (UTF-8 with its mark: Notepad then reads the accents right)
        out.write("\xEF\xBB\xBF");
#endif
        out.write(text);
        out.close();
        QDesktopServices::openUrl(QUrl::fromLocalFile(path));
    }
}

} // namespace

ReleaseSignature::ReleaseSignature(QObject *parent) : QObject(parent)
{
    s_instance = this;
}

ReleaseSignature *ReleaseSignature::instance()
{
    return s_instance;
}

bool ReleaseSignature::verify(const QByteArray &data, const QByteArray &signature)
{
    // (64 bytes as they are: the program's own, raw, may begin or end with
    // bytes that look like spaces; else in base64, a latest.sig's text)
    QByteArray sig = signature;
    if (sig.size() != 64)
        sig = QByteArray::fromBase64(signature.trimmed());
    if (sig.size() != 64)
        return false;
    return crypto_ed25519_check(reinterpret_cast<const uint8_t *>(sig.constData()), kPublicKey,
                                reinterpret_cast<const uint8_t *>(data.constData()), size_t(data.size())) == 0;
}

QByteArray ReleaseSignature::splitSigned(const QByteArray &file, QByteArray *signature)
{
    // (the mark at the very end; or, once the program also carries an
    // Authenticode signature after it, the last mark in the file)
    qsizetype at = file.endsWith(kMark) ? file.size() - kMark.size() : file.lastIndexOf(kMark);
    if (at < 64) {
        signature->clear();
        return file;
    }
    *signature = file.mid(at - 64, 64);
    return file.left(at - 64);
}

void ReleaseSignature::openSupport() const
{
    QDesktopServices::openUrl(QUrl(QStringLiteral("https://ko-fi.com/G2G21TWPA")));
}

void ReleaseSignature::openTerms() const
{
    openText(QStringLiteral(":/legal/LICENSE.txt"), QCoreApplication::applicationName() + QStringLiteral(" - license.txt"));
}

void ReleaseSignature::openNotices() const
{
    openText(QStringLiteral(":/legal/THIRD-PARTY-NOTICES.txt"), QCoreApplication::applicationName() + QStringLiteral(" - third-party notices.txt"));
}

void ReleaseSignature::checkSelf()
{
#ifdef Q_OS_WIN
    QPointer<ReleaseSignature> self(this);
    const QString path = QCoreApplication::applicationFilePath();
    std::thread([self, path] {
        QString result = QStringLiteral("unofficial");
        QFile f(path);
        if (f.open(QIODevice::ReadOnly)) {
            const QByteArray file = f.readAll();
            QByteArray sig;
            const QByteArray body = splitSigned(file, &sig);
            if (!sig.isEmpty() && verify(body, sig))
                result = QStringLiteral("official");
        }
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, result] {
            if (!self)
                return;
            self->m_build = result;
            if (result == QLatin1String("official"))
                qCInfo(lcRelease) << "official build, signed by Seyven";
            else
                qCWarning(lcRelease) << "UNOFFICIAL BUILD: this program is not the one signed by Seyven (modified, or built elsewhere)";
            emit self->buildChanged();
        }, Qt::QueuedConnection);
    }).detach();
#elif defined(Q_OS_MACOS)
    // the app's code signature, by Seyven's certificate (it covers every file)
    QPointer<ReleaseSignature> self(this);
    std::thread([self] {
        const QString result = MacCodeSign::signedBySeyven() ? QStringLiteral("official") : QStringLiteral("unofficial");
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, result] {
            if (!self)
                return;
            self->m_build = result;
            if (result == QLatin1String("official"))
                qCInfo(lcRelease) << "official build, signed by Seyven";
            else
                qCWarning(lcRelease) << "UNOFFICIAL BUILD: this app is not the one signed by Seyven (modified, or built elsewhere)";
            emit self->buildChanged();
        }, Qt::QueuedConnection);
    }).detach();
#else
    m_build = QStringLiteral("unsupported");
    emit buildChanged();
#endif
}
