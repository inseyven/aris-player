// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - one running instance: files opened while ARIS runs go to its window
#pragma once

#include <QObject>
#include <QStringList>

class SingleInstance : public QObject
{
    Q_OBJECT

public:
    explicit SingleInstance(QObject *parent = nullptr);
    ~SingleInstance() override;

    // true when another instance took `args` (this process should exit)
    bool forwardToRunning(const QStringList &args);
    // become the instance that receives the others' files
    void listen();

signals:
    void filesReceived(const QStringList &args);

private:
    void *m_handle = nullptr; // HWND (Windows) or QLocalServer*
};
