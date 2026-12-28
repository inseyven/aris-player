// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// The interface's language (Settings › General › Language): English is the
// source; every other language is a Qt Linguist file, i18n/<app>_<code>.qm in
// the resources, so a new language is only a new file. The system's
// language is followed unless one is chosen; a change applies at once.
#pragma once

#include <QObject>
#include <QTranslator>
#include <QVariantList>

class QQmlEngine;
class Settings;

class InterfaceLanguage : public QObject
{
    Q_OBJECT
    // [{ code, name }]: "" the system's, "en", and each translation there is
    Q_PROPERTY(QVariantList available READ available CONSTANT FINAL)
    // the one in use ("en" when none applies)
    Q_PROPERTY(QString current READ current NOTIFY currentChanged FINAL)

public:
    InterfaceLanguage(Settings *settings, QObject *parent = nullptr);
    // before the interface loads; later changes retranslate it
    void attach(QQmlEngine *engine);

    QVariantList available() const;
    QString current() const { return m_current; }

signals:
    void currentChanged();

private:
    void apply();
    QString fileFor(const QString &code) const;

    Settings *m_settings;
    QQmlEngine *m_engine = nullptr;
    QTranslator m_translator;
    bool m_installed = false;
    QString m_current = QStringLiteral("en");
};
