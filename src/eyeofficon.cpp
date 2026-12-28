// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "eyeofficon.h"

#include <QPainter>
#include <QPainterPath>

EyeOffIcon::EyeOffIcon(QQuickItem *parent)
    : QQuickPaintedItem(parent)
{
    setAntialiasing(true);
    setImplicitSize(18, 18);
}

void EyeOffIcon::setColor(const QColor &c)
{
    if (c == m_color)
        return;
    m_color = c;
    emit colorChanged();
    update();
}

void EyeOffIcon::setStroke(qreal s)
{
    if (qFuzzyCompare(s, m_stroke))
        return;
    m_stroke = s;
    emit strokeChanged();
    update();
}

void EyeOffIcon::paint(QPainter *p)
{
    const qreal side = qMin(width(), height());
    if (side <= 0)
        return;
    const qreal s = side / 24.0;
    p->setRenderHint(QPainter::Antialiasing);
    p->translate((width() - side) / 2, (height() - side) / 2);
    p->scale(s, s);
    QPen pen(m_color, m_stroke / s, Qt::SolidLine, Qt::RoundCap, Qt::RoundJoin);
    p->setBrush(Qt::NoBrush);

    QPainterPath eye;
    eye.moveTo(2, 12);
    eye.cubicTo(5.2, 5.8, 8.8, 4.6, 12, 4.6);
    eye.cubicTo(15.2, 4.6, 18.8, 5.8, 22, 12);
    eye.cubicTo(18.8, 18.2, 15.2, 19.4, 12, 19.4);
    eye.cubicTo(8.8, 19.4, 5.2, 18.2, 2, 12);
    eye.closeSubpath();
    eye.addEllipse(QPointF(12, 12), 3.2, 3.2);

    // the eye on either side of the stroke, a gap along it
    const qreal g = 3.1 * M_SQRT2;
    const QPolygonF sides[2] = {QPolygonF({QPointF(g, 0), QPointF(24, 0), QPointF(24, 24 - g)}),
                                QPolygonF({QPointF(0, g), QPointF(0, 24), QPointF(24 - g, 24)})};
    for (const QPolygonF &poly : sides) {
        p->save();
        QPainterPath clip;
        clip.addPolygon(poly);
        p->setClipPath(clip);
        p->strokePath(eye, pen);
        p->restore();
    }
    p->setPen(pen);
    p->drawLine(QPointF(3.5, 3.5), QPointF(20.5, 20.5));
}
