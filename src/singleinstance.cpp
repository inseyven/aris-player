// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "singleinstance.h"

#include <QJsonArray>
#include <QJsonDocument>

#ifdef Q_OS_WIN
#include <windows.h>

// a message-only window with a unique class receives WM_COPYDATA from new
// instances (QtNetwork is not part of the static Windows build)
static const wchar_t kClassName[] = L"ARIS.SingleInstance.1";
static SingleInstance *s_instance = nullptr;

static LRESULT CALLBACK instanceProc(HWND hwnd, UINT msg, WPARAM wParam, LPARAM lParam)
{
    if (msg == WM_COPYDATA && s_instance) {
        const auto *cds = reinterpret_cast<const COPYDATASTRUCT *>(lParam);
        if (cds->dwData == 0x56495356 /* "VISV" */) {
            const QByteArray json(static_cast<const char *>(cds->lpData), int(cds->cbData));
            QStringList args;
            for (const QJsonValue &v : QJsonDocument::fromJson(json).array())
                args << v.toString();
            QMetaObject::invokeMethod(s_instance, [args] { emit s_instance->filesReceived(args); }, Qt::QueuedConnection);
            return TRUE;
        }
    }
    return DefWindowProcW(hwnd, msg, wParam, lParam);
}
#else
#include <QLocalServer>
#include <QLocalSocket>
#include <QStandardPaths>

static QString serverName()
{
    return QStringLiteral("aris-") + QString::fromLocal8Bit(qgetenv("USER"));
}
#endif

SingleInstance::SingleInstance(QObject *parent)
    : QObject(parent)
{
}

SingleInstance::~SingleInstance()
{
#ifdef Q_OS_WIN
    if (m_handle)
        DestroyWindow(static_cast<HWND>(m_handle));
    s_instance = nullptr;
#endif
}

bool SingleInstance::forwardToRunning(const QStringList &args)
{
    const QByteArray json = QJsonDocument(QJsonArray::fromStringList(args)).toJson(QJsonDocument::Compact);
#ifdef Q_OS_WIN
    HWND target = FindWindowExW(HWND_MESSAGE, nullptr, kClassName, nullptr);
    if (!target)
        return false;
    // let the running instance bring its window to the front
    DWORD pid = 0;
    GetWindowThreadProcessId(target, &pid);
    AllowSetForegroundWindow(pid);
    COPYDATASTRUCT cds{0x56495356, DWORD(json.size()), const_cast<char *>(json.constData())};
    DWORD_PTR result = 0;
    return SendMessageTimeoutW(target, WM_COPYDATA, 0, reinterpret_cast<LPARAM>(&cds),
                               SMTO_ABORTIFHUNG, 3000, &result) && result;
#else
    QLocalSocket socket;
    socket.connectToServer(serverName());
    if (!socket.waitForConnected(500))
        return false;
    socket.write(json);
    socket.flush();
    socket.waitForBytesWritten(1000);
    socket.disconnectFromServer();
    return true;
#endif
}

void SingleInstance::listen()
{
#ifdef Q_OS_WIN
    s_instance = this;
    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = instanceProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = kClassName;
    RegisterClassExW(&wc);
    m_handle = CreateWindowExW(0, kClassName, L"ARIS", 0, 0, 0, 0, 0, HWND_MESSAGE, nullptr, wc.hInstance, nullptr);
#else
    auto *server = new QLocalServer(this);
    QLocalServer::removeServer(serverName()); // stale socket of a crashed instance
    server->setSocketOptions(QLocalServer::UserAccessOption);
    if (!server->listen(serverName()))
        return;
    connect(server, &QLocalServer::newConnection, this, [this, server] {
        while (QLocalSocket *socket = server->nextPendingConnection()) {
            connect(socket, &QLocalSocket::disconnected, socket, &QObject::deleteLater);
            connect(socket, &QLocalSocket::readChannelFinished, this, [this, socket] {
                QStringList args;
                for (const QJsonValue &v : QJsonDocument::fromJson(socket->readAll()).array())
                    args << v.toString();
                emit filesReceived(args);
            });
        }
    });
    m_handle = server;
#endif
}
