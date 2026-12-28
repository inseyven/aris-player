// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Safe mode: ARIS opened with its add-ons paused and the simplest drawing.
// It comes by itself after a start whose window stopped answering, or two
// in a row that went wrong (ARIS ended before it had been open a little
// while), or when asked: Shift held while it opens, or --safe. What the
// hang watch saw busy at the time (an add-on's script) is said.
#pragma once

#include <QByteArrayList>
#include <QObject>
#include <QStringList>

class SafeMode : public QObject
{
    Q_OBJECT
    // this session started in safe mode
    Q_PROPERTY(bool active READ active CONSTANT FINAL)
    // why: "hung" (the window stopped answering last time), "hangs" (two
    // starts in a row that went wrong), "shift", "asked" (--safe)
    Q_PROPERTY(QString reason READ reason CONSTANT FINAL)
    // the add-ons (their ids) running their script when ARIS last hung
    Q_PROPERTY(QStringList suspects READ suspects CONSTANT FINAL)

public:
    // (decided before the window is made: the drawing it uses depends on it)
    SafeMode(const QString &dir, const QStringList &args, QObject *parent = nullptr);

    bool active() const { return !m_reason.isEmpty(); }
    QString reason() const { return m_reason; }
    QStringList suspects() const { return m_suspects; }

    // the interface has answered for a while: this start went well
    static void wentWell();
    // (the hang watch's thread) the window stopped answering, with these
    // add-ons in their script; and, if it answers again, taken back
    static void hung(const QByteArrayList &busy);
    static void answeredAgain();

private:
    QString m_reason;
    QStringList m_suspects;
};
