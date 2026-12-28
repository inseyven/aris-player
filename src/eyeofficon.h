// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// "hide": an eye, struck through, drawn in any ink and size (QML's Canvas
// is not in the static Qt the Windows builds use)
#pragma once

#include <QColor>
#include <QQuickPaintedItem>

class EyeOffIcon : public QQuickPaintedItem
{
    Q_OBJECT
    Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY colorChanged FINAL)
    Q_PROPERTY(qreal stroke READ stroke WRITE setStroke NOTIFY strokeChanged FINAL)
public:
    explicit EyeOffIcon(QQuickItem *parent = nullptr);
    void paint(QPainter *painter) override;

    QColor color() const { return m_color; }
    void setColor(const QColor &c);
    qreal stroke() const { return m_stroke; }
    void setStroke(qreal s);

signals:
    void colorChanged();
    void strokeChanged();

private:
    QColor m_color = Qt::black;
    qreal m_stroke = 1.6;
};
