// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "padsymbol.h"

#include <QLineF>
#include <QPainter>
#include <QPen>
#include <QPainterPath>
#include <QPolygonF>

#include <cmath>

namespace {
// a closed path through `points`, each corner rounded by `radius` (on the
// stroke's centre line)
QPainterPath rounded(const QPolygonF &points, qreal radius)
{
    QPainterPath path;
    const int n = points.size();
    for (int i = 0; i < n; ++i) {
        const QPointF prev = points[(i + n - 1) % n];
        const QPointF at = points[i];
        const QPointF next = points[(i + 1) % n];
        const QLineF in(at, prev);
        const QLineF out(at, next);
        // where the rounding meets each side: radius / tan(half the angle)
        const qreal angle = qDegreesToRadians(in.angleTo(out));
        const qreal half = std::abs(std::remainder(angle, 2 * M_PI)) / 2;
        const qreal reach = std::min({radius / std::tan(half), in.length() / 2, out.length() / 2});
        const QPointF from = at + (prev - at) * (reach / in.length());
        const QPointF to = at + (next - at) * (reach / out.length());
        if (i == 0)
            path.moveTo(from);
        else
            path.lineTo(from);
        path.quadTo(at, to);
    }
    path.closeSubpath();
    return path;
}
}

PadSymbol::PadSymbol(QQuickItem *parent)
    : QQuickPaintedItem(parent)
{
    setAntialiasing(true);
    setImplicitSize(44, 44);
}

void PadSymbol::setShape(const QString &shape)
{
    if (shape == m_shape)
        return;
    m_shape = shape;
    emit shapeChanged();
    update();
}

void PadSymbol::setColor(const QColor &color)
{
    if (color == m_color)
        return;
    m_color = color;
    emit colorChanged();
    update();
}

void PadSymbol::paint(QPainter *p)
{
    const qreal s = qMin(width(), height());
    if (s <= 0)
        return;
    const QPointF c(width() / 2, height() / 2);
    const qreal w = std::max(1.5, s * 0.085);
    p->setRenderHint(QPainter::Antialiasing);
    // (one path, stroked at once: a see-through ink stays even where the
    // strokes cross or meet)
    QPainterPath path;
    if (m_shape == u"cross") {
        // its arms' ends on a square 0.36 of the button
        const qreal h = s * 0.18;
        path.moveTo(c + QPointF(-h, -h));
        path.lineTo(c + QPointF(h, h));
        path.moveTo(c + QPointF(-h, h));
        path.lineTo(c + QPointF(h, -h));
    } else if (m_shape == u"circle") {
        const qreal r = s * 0.24 - w / 2;
        path.addEllipse(c, r, r);
    } else if (m_shape == u"square") {
        const qreal h = s * 0.21 - w / 2;
        path = rounded(QPolygonF({c + QPointF(-h, -h), c + QPointF(h, -h), c + QPointF(h, h), c + QPointF(-h, h)}), w * 0.35);
    } else if (m_shape == u"triangle") {
        // set a little below its box's middle: its weight is low, and
        // centred by its box it looks high
        const qreal side = s * 0.46;
        const qreal tall = side * std::sqrt(3.0) / 2;
        const qreal apex = c.y() - tall * 0.58;
        path = rounded(QPolygonF({QPointF(c.x(), apex), QPointF(c.x() + side / 2, apex + tall),
                                  QPointF(c.x() - side / 2, apex + tall)}),
                       w * 0.45);
    } else {
        return;
    }
    // (its outline filled, its curves followed closely: stroked, a ring of
    // this size came out with flat sides)
    QPainterPathStroker stroker;
    stroker.setWidth(w);
    stroker.setCapStyle(Qt::RoundCap);
    stroker.setJoinStyle(Qt::RoundJoin);
    stroker.setCurveThreshold(0.01);
    QPainterPath outline = stroker.createStroke(path);
    outline.setFillRule(Qt::WindingFill);
    p->fillPath(outline, m_color);
}
