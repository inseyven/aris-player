// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "safemode.h"

#include <QFile>
#include <QGuiApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSaveFile>

#include <string>

#ifdef Q_OS_WIN
#include <windows.h>
#endif

// beside messages.txt: boot.json (how many starts in a row went wrong, and
// what was busy), boot-ok (this start went well), hang-mark.txt (the window
// stopped answering: what was busy)
static std::wstring s_ok, s_mark;
static QString s_okPath, s_markPath;

SafeMode::SafeMode(const QString &dir, const QStringList &args, QObject *parent) : QObject(parent)
{
    const QString bootPath = dir + QStringLiteral("/boot.json");
    s_okPath = dir + QStringLiteral("/boot-ok");
    s_markPath = dir + QStringLiteral("/hang-mark.txt");
    s_ok = s_okPath.toStdWString();
    s_mark = s_markPath.toStdWString();

    QJsonObject boot;
    QFile f(bootPath);
    const bool known = f.open(QIODevice::ReadOnly);
    if (known)
        boot = QJsonDocument::fromJson(f.readAll()).object();
    f.close();
    int bad = boot.value(QStringLiteral("bad")).toInt();
    for (const QJsonValue &v : boot.value(QStringLiteral("suspects")).toArray())
        m_suspects << v.toString();

    QStringList busy;
    bool hungLast = false;
    QFile mark(s_markPath);
    if (mark.open(QIODevice::ReadOnly)) {
        hungLast = true;
        for (const QByteArray &line : mark.readAll().split('\n'))
            if (!line.trimmed().isEmpty())
                busy << QString::fromUtf8(line.trimmed());
    }
    mark.close();
    const bool wentWell = QFile::exists(s_okPath);
    // (the first start of all: nothing to go by)
    if (known) {
        if (hungLast || !wentWell)
            ++bad;
        else
            bad = 0;
    }
    if (hungLast)
        m_suspects = busy;
    else if (bad == 0)
        m_suspects.clear();
    QFile::remove(s_okPath);
    QFile::remove(s_markPath);

    if (args.contains(QStringLiteral("--safe")))
        m_reason = QStringLiteral("asked");
    else if (QGuiApplication::queryKeyboardModifiers() & Qt::ShiftModifier)
        m_reason = QStringLiteral("shift");
#ifdef Q_OS_WIN
    else if (GetAsyncKeyState(VK_SHIFT) & 0x8000)
        m_reason = QStringLiteral("shift");
#endif
    // (the window stopped answering last time and was never let be again)
    else if (hungLast)
        m_reason = QStringLiteral("hung");
    else if (bad >= 2)
        m_reason = QStringLiteral("hangs");

    QJsonArray suspects;
    for (const QString &s : std::as_const(m_suspects))
        suspects.append(s);
    QSaveFile out(bootPath);
    if (out.open(QIODevice::WriteOnly)) {
        out.write(QJsonDocument(QJsonObject{{QStringLiteral("bad"), bad}, {QStringLiteral("suspects"), suspects}}).toJson());
        out.commit();
    }
}

void SafeMode::wentWell()
{
    if (s_okPath.isEmpty())
        return;
    QFile f(s_okPath);
    if (f.open(QIODevice::WriteOnly))
        f.write("ok\n");
}

// (from the hang watch: the interface's thread may hold anything of Qt's,
// so only the system's calls)
void SafeMode::hung(const QByteArrayList &busy)
{
#ifdef Q_OS_WIN
    if (s_mark.empty())
        return;
    const HANDLE f = CreateFileW(s_mark.c_str(), GENERIC_WRITE, FILE_SHARE_READ, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f == INVALID_HANDLE_VALUE)
        return;
    DWORD written = 0;
    for (const QByteArray &id : busy) {
        WriteFile(f, id.constData(), DWORD(id.size()), &written, nullptr);
        WriteFile(f, "\n", 1, &written, nullptr);
    }
    if (busy.isEmpty())
        WriteFile(f, "\n", 1, &written, nullptr);
    CloseHandle(f);
#else
    Q_UNUSED(busy);
#endif
}

void SafeMode::answeredAgain()
{
#ifdef Q_OS_WIN
    if (!s_mark.empty())
        DeleteFileW(s_mark.c_str());
#endif
}
