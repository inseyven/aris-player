// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// A mouse wheel that glides: each notch over a page (any Flickable that
// scrolls up and down) eases its contentY to where the notches add up to,
// instead of the jump-and-flick Qt gives a wheel. Touchpads (which send
// pixels) and anything under the pointer that takes the wheel itself (a
// slider, the volume) are left as they are.
#pragma once

#include <QHash>
#include <QObject>
#include <QPointer>

class QPropertyAnimation;

class SmoothWheel : public QObject
{
    Q_OBJECT
public:
    explicit SmoothWheel(QObject *parent = nullptr);

protected:
    bool eventFilter(QObject *watched, QEvent *event) override;

private:
    struct Glide {
        QPointer<QPropertyAnimation> animation;
        double target = 0;
    };
    QHash<QObject *, Glide> m_glides;
};
