// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// A PlayStation face button's symbol (cross, circle, square, triangle), drawn
// as the controller has it: thin even strokes, the corners slightly rounded,
// each centred by its shape (the font's characters sat off centre and at
// sizes of their own; QML's Canvas is not in the static Qt of the Windows
// builds). Its size: the button's diameter.
#pragma once

#include <QColor>
#include <QQuickPaintedItem>
#include <QString>

class PadSymbol : public QQuickPaintedItem
{
    Q_OBJECT
    // cross, circle, square, triangle
    Q_PROPERTY(QString shape READ shape WRITE setShape NOTIFY shapeChanged FINAL)
    Q_PROPERTY(QColor color READ color WRITE setColor NOTIFY colorChanged FINAL)
public:
    explicit PadSymbol(QQuickItem *parent = nullptr);
    void paint(QPainter *painter) override;

    QString shape() const { return m_shape; }
    void setShape(const QString &shape);
    QColor color() const { return m_color; }
    void setColor(const QColor &color);

signals:
    void shapeChanged();
    void colorChanged();

private:
    QString m_shape = QStringLiteral("cross");
    QColor m_color = Qt::white;
};
