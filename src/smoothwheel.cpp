// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "smoothwheel.h"

#include <QApplication>
#include <QEasingCurve>
#include <QPropertyAnimation>
#include <QQuickItem>
#include <QWheelEvent>

#include <algorithm>
#include <cmath>

SmoothWheel::SmoothWheel(QObject *parent) : QObject(parent)
{
}

bool SmoothWheel::eventFilter(QObject *watched, QEvent *event)
{
    if (event->type() != QEvent::Wheel || !watched->inherits("QQuickFlickable"))
        return false;
    auto *wheel = static_cast<QWheelEvent *>(event);
    // (a touchpad's pixels, or a sideways wheel: Qt's own)
    if (!wheel->pixelDelta().isNull() || wheel->angleDelta().y() == 0 || wheel->modifiers() != Qt::NoModifier)
        return false;
    auto *view = qobject_cast<QQuickItem *>(watched);
    if (!view || !view->isVisible() || !view->property("interactive").toBool())
        return false;
    const int direction = view->property("flickableDirection").toInt();   // 1: sideways only
    if (direction == 1)
        return false;
    const double height = view->height();
    const double contentHeight = view->property("contentHeight").toDouble();
    const double originY = view->property("originY").toDouble();
    const double top = originY - view->property("topMargin").toDouble();
    const double bottom = std::max(top, originY + contentHeight + view->property("bottomMargin").toDouble() - height);
    if (bottom - top < 1)
        return false;

    Glide &glide = m_glides[view];
    const double now = view->property("contentY").toDouble();
    const bool gliding = glide.animation && glide.animation->state() == QAbstractAnimation::Running;
    const double from = gliding ? glide.target : now;
    // (three lines a notch, as the system says; a line about 36 px)
    const double step = std::max(1, QApplication::wheelScrollLines()) * 36.0;
    const double to = std::clamp(from - wheel->angleDelta().y() / 120.0 * step, top, bottom);
    // (at its end that way: the page around it takes the wheel)
    if (std::abs(to - now) < 0.5 && !gliding)
        return false;
    wheel->accept();
    if (!glide.animation) {
        glide.animation = new QPropertyAnimation(view, "contentY", view);
        glide.animation->setEasingCurve(QEasingCurve::OutCubic);
        connect(view, &QObject::destroyed, this, [this, view] { m_glides.remove(view); });
        // (held and dragged meanwhile: the hand wins)
        connect(view, SIGNAL(movementStarted()), glide.animation, SLOT(stop()));
    }
    glide.target = to;
    glide.animation->stop();
    glide.animation->setDuration(gliding ? 220 : 260);
    glide.animation->setStartValue(now);
    glide.animation->setEndValue(to);
    glide.animation->start();
    return true;
}
