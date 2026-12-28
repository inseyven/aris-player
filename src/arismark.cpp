// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "arismark.h"

#include <QFile>
#include <QPainter>
#include <QPainterPath>
#include <QtMath>
#include <QSvgRenderer>
#include <QHash>

namespace {
QByteArray readFile(const QString &path)
{
    QFile f(path);
    return f.open(QIODevice::ReadOnly) ? f.readAll() : QByteArray();
}
QByteArray readTemplate(bool small)
{
    return readFile(small ? QStringLiteral(":/icons/arismark-s.svg") : QStringLiteral(":/icons/arismark.svg"));
}
// "RRGGBB" (or QML's "AARRGGBB", its alpha dropped: SVG does not read it), or the fallback
QByteArray inkOf(QString hex, const char *fallback)
{
    bool ok = false;
    hex.toUInt(&ok, 16);
    if (!ok || (hex.size() != 6 && hex.size() != 8))
        return QByteArray("#") + fallback;
    return QByteArray("#") + (hex.size() == 8 ? hex.mid(2) : hex).toLatin1();
}
QImage drawn(const QByteArray &svg, QSize *size, const QSize &requestedSize)
{
    const int w = requestedSize.width() > 0 ? requestedSize.width() : 128;
    const int h = requestedSize.height() > 0 ? requestedSize.height() : w;
    QImage img(w, h, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    QSvgRenderer renderer(svg);
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    renderer.render(&p, QRectF(0, 0, w, h));
    p.end();
    if (size)
        *size = img.size();
    return img;
}
} // namespace

ArisMarkProvider::ArisMarkProvider()
    : QQuickImageProvider(QQuickImageProvider::Image)
{
}

QImage ArisMarkProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    QStringList parts = id.section(QLatin1Char('?'), 0, 0).split(QLatin1Char('-'), Qt::SkipEmptyParts);
    // the logo, the A with its ears: "logo[-<ears>]" in its own colors (the
    // ears in the ink asked for: cream reads on a dark ground only), and
    // "mono-<ink>" all in one ink
    if (parts.value(0) == u"logo") {
        static const QByteArray logo = readFile(QStringLiteral(":/icons/arislogo.svg"));
        QByteArray svg = logo;
        svg.replace("{ears}", inkOf(parts.value(1), "FFEBC9"));
        return drawn(svg, size, requestedSize);
    }
    if (parts.value(0) == u"mono") {
        static const QByteArray mono = readFile(QStringLiteral(":/icons/arislogo-mono.svg"));
        QByteArray svg = mono;
        svg.replace("{ink}", inkOf(parts.value(1), "FFEBC9"));
        return drawn(svg, size, requestedSize);
    }
    const bool small = !parts.isEmpty() && parts.last() == u"s";
    if (small)
        parts.removeLast();
    static const QByteArray full = readTemplate(false), bold = readTemplate(true);
    QByteArray svg = small ? bold : full;
    static const char *keys[] = {"{paper}", "{print}", "{tape}", "{sky}", "{halo}", "{sun}", "{ground}"};
    static const char *fallback[] = {"FFF6EC", "C9604A", "F3D27E", "FFB592", "FFD9C2", "FFFBF2", "E06D57"};
    for (int i = 0; i < 7; ++i)
        svg.replace(keys[i], inkOf(parts.value(i), fallback[i]));
    return drawn(svg, size, requestedSize);
}

GlyphProvider::GlyphProvider()
    : QQuickImageProvider(QQuickImageProvider::Image)
{
}

QImage GlyphProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    static const QHash<QString, QByteArray> paths = {
        // the add-ons: a piece of a puzzle
        {QStringLiteral("addons"), QByteArrayLiteral("M9 4h4v3a2 2 0 1 0 4 0V4h3v6h-3a2 2 0 1 0 0 4h3v6h-6v-3a2 2 0 1 0-4 0v3H4V4h5z")},
        // Discover: a compass
        {QStringLiteral("compass"), QByteArrayLiteral("M20 12a8 8 0 1 1-16 0a8 8 0 1 1 16 0zM15.5 8.5l-2 5-5 2 2-5z")},
        // the player's side: play, in a ring
        {QStringLiteral("player"), QByteArrayLiteral("M20.5 12a8.5 8.5 0 1 1-17 0a8.5 8.5 0 1 1 17 0zM10 8.5l5 3.5-5 3.5z")},
        // the online side: a globe
        {QStringLiteral("online"), QByteArrayLiteral("M20 12a8 8 0 1 1-16 0a8 8 0 1 1 16 0zM4 12h16M12 4c3 3 3 13 0 16M12 4c-3 3-3 13 0 16")},
    };
    const QStringList parts = id.section(QLatin1Char('?'), 0, 0).split(QLatin1Char('-'), Qt::SkipEmptyParts);
    const QByteArray d = paths.value(parts.value(0));
    QString hex = parts.value(1);
    bool ok = false;
    hex.toUInt(&ok, 16);
    if (!ok || (hex.size() != 6 && hex.size() != 8))
        hex = QStringLiteral("000000");
    if (hex.size() == 8)
        hex = hex.mid(2);
    const double stroke = parts.size() > 2 ? qBound(0.5, parts.at(2).toDouble() / 10.0, 4.0) : 2.0;
    const QByteArray svg = "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><path d='" + d
            + "' fill='none' stroke='#" + hex.toLatin1() + "' stroke-width='" + QByteArray::number(stroke)
            + "' stroke-linecap='round' stroke-linejoin='round'/></svg>";
    const int w = requestedSize.width() > 0 ? requestedSize.width() : 48;
    const int h = requestedSize.height() > 0 ? requestedSize.height() : w;
    QImage img(w, h, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    if (!d.isEmpty()) {
        QSvgRenderer renderer(svg);
        QPainter p(&img);
        p.setRenderHint(QPainter::Antialiasing);
        renderer.render(&p, QRectF(0, 0, w, h));
    }
    if (size)
        *size = img.size();
    return img;
}

TicketProvider::TicketProvider()
    : QQuickImageProvider(QQuickImageProvider::Image)
{
}

QImage TicketProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    const QStringList parts = id.section(QLatin1Char('?'), 0, 0).split(QLatin1Char('-'), Qt::SkipEmptyParts);
    const bool video = parts.value(0) == u"video";
    const QColor stub = QColor(QString::fromLatin1(inkOf(parts.value(1), "E79DBD")));
    const double print = qBound(0.0, parts.value(2).toDouble() / 100.0, 1.3);

    // (its own measures; drawn at the size asked for)
    const double W = video ? 322 : 296, H = video ? 92 : 76, S = video ? 258 : 232, n = 6.5, r = 12;
    const int w = requestedSize.width() > 0 ? requestedSize.width() : int(W);
    const int h = requestedSize.height() > 0 ? requestedSize.height() : int(H);
    QImage img(w, h, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    if (size)
        *size = img.size();

    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    p.scale(w / W, h / H);

    // the two halves, less the bites at the ends of the line it tears along
    QPainterPath whole, bites, left, right;
    whole.addRoundedRect(QRectF(0, 0, W, H), r, r);
    bites.addEllipse(QPointF(S, 0), n, n);
    bites.addEllipse(QPointF(S, H), n, n);
    whole = whole.subtracted(bites);
    left.addRect(QRectF(0, 0, S, H));
    right.addRect(QRectF(S, 0, W - S, H));
    const QPainterPath sheet = whole.intersected(left), tail = whole.intersected(right);

    p.fillPath(sheet, QColor(0xF6, 0xEF, 0xDC));
    p.fillPath(tail, stub);
    if (print <= 0)
        return img;
    const double full = qMin(1.0, print);

    // the engraving: waves over one another
    {
        const double x0 = video ? 126 : 0, span = S - x0;
        p.save();
        p.setClipPath(sheet);
        p.setOpacity((video ? 0.3 : 0.42) * print);
        p.setPen(QPen(QColor(0xD9, 0xA2, 0x4E), 1));
        for (int j = 0; j < 9; ++j) {
            const double phase = j * M_PI / 9;
            QPolygonF wave;
            for (double x = 0; x <= span; x += 3)
                wave << QPointF(x0 + x, H / 2 + H * 0.36 * std::sin(x / span * M_PI * 5 + phase) * std::cos(phase));
            p.drawPolyline(wave);
        }
        p.restore();
    }
    if (video) {
        const auto star = [&p](double x, double y, double s) {
            QPolygonF points;
            for (int i = 0; i < 10; ++i) {
                const double q = i % 2 ? s * 0.42 : s, a = i * M_PI / 5;
                points << QPointF(x + q * std::sin(a), y - q * std::cos(a));
            }
            p.drawPolygon(points);
        };
        p.setOpacity(full);
        p.setPen(Qt::NoPen);
        p.setBrush(QColor(0xF2, 0xCF, 0x73));
        star(S + 11, 16, 3.5);
        star(S + 55, 11, 3);
        star(S + 56, 79, 3.5);
        star(S + 9, 75, 3);
        star(S + 58, 44, 2.5);
        // (a rule under the words, a star in its middle)
        p.setBrush(QColor(0xB9, 0x80, 0x3A));
        const double middle = (136 + S - 9) / 2, y = 61;
        p.drawRect(QRectF(136, y - 0.5, middle - 7 - 136, 1));
        p.drawRect(QRectF(middle + 7, y - 0.5, S - 9 - middle - 7, 1));
        star(middle, y + 0.2, 3.6);
        return img;
    }
    // a printed frame, and the stub's rays
    p.setOpacity(full);
    p.setPen(QPen(QColor(0xB9, 0x80, 0x3A), 1.2));
    p.setBrush(Qt::NoBrush);
    p.drawRoundedRect(QRectF(5, 5, S - 11.5, H - 10), 8, 8);
    p.setClipPath(tail);
    p.setOpacity(0.5 * full);
    p.setPen(Qt::NoPen);
    p.setBrush(QColor(0xF6, 0xCF, 0xE2));
    const QPointF c((S + W) / 2, 28);
    for (int i = 0; i < 18; ++i) {
        const double a = 2 * M_PI * i / 18, d = M_PI / 36;
        p.drawPolygon(QPolygonF{c, c + W * QPointF(std::cos(a - d), std::sin(a - d)), c + W * QPointF(std::cos(a + d), std::sin(a + d))});
    }
    return img;
}
