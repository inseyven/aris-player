// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "interfacelanguage.h"
#include "settings.h"

#include <QCoreApplication>
#include <QDir>
#include <QFileInfo>
#include <QLocale>
#include <QQmlEngine>

InterfaceLanguage::InterfaceLanguage(Settings *settings, QObject *parent)
    : QObject(parent)
    , m_settings(settings)
{
    connect(settings, &Settings::languageChanged, this, &InterfaceLanguage::apply);
    apply();
}

void InterfaceLanguage::attach(QQmlEngine *engine)
{
    m_engine = engine;
}

QString InterfaceLanguage::fileFor(const QString &code) const
{
    return QStringLiteral(":/i18n/%1_%2.qm").arg(QCoreApplication::applicationName().toLower(), code);
}

QVariantList InterfaceLanguage::available() const
{
    QVariantList out;
    out.append(QVariantMap{{QStringLiteral("code"), QString()}, {QStringLiteral("name"), QString()}});
    out.append(QVariantMap{{QStringLiteral("code"), QStringLiteral("en")}, {QStringLiteral("name"), QStringLiteral("English")}});
    const QString prefix = QCoreApplication::applicationName().toLower() + QLatin1Char('_');
    const QStringList files = QDir(QStringLiteral(":/i18n")).entryList({prefix + QStringLiteral("*.qm")}, QDir::Files, QDir::Name);
    for (const QString &file : files) {
        const QString code = QFileInfo(file).completeBaseName().mid(prefix.size());
        QString name = QLocale(code).nativeLanguageName();
        if (!name.isEmpty())
            name[0] = name[0].toUpper();
        out.append(QVariantMap{{QStringLiteral("code"), code}, {QStringLiteral("name"), name.isEmpty() ? code : name}});
    }
    return out;
}

void InterfaceLanguage::apply()
{
    // the one chosen, or the system's first language that has a translation
    QString code = m_settings->language();
    if (code.isEmpty()) {
        code = QStringLiteral("en");
        for (const QString &ui : QLocale::system().uiLanguages()) {
            const QString lang = ui.section(QLatin1Char('-'), 0, 0).toLower();
            if (lang == u"en" || QFileInfo::exists(fileFor(lang))) {
                code = lang;
                break;
            }
        }
    }
    if (m_installed) {
        QCoreApplication::removeTranslator(&m_translator);
        m_installed = false;
    }
    if (code != u"en" && m_translator.load(fileFor(code)))
        m_installed = QCoreApplication::installTranslator(&m_translator);
    const QString now = m_installed ? code : QStringLiteral("en");
    // (dates and the days' names in it too, not in the system's)
    QLocale::setDefault(QLocale(QLocale(now).language(), QLocale::system().territory()));
    if (now != m_current) {
        m_current = now;
        emit currentChanged();
    }
    if (m_engine)
        m_engine->retranslate();
}
