// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "valley.h"

#include <QFile>
#include <QHash>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPainter>
#include <QPainterPath>
#include <QRandomGenerator>
#include <QSvgRenderer>
#include <QtMath>
#include <functional>

namespace {
// the drawings are made for a card 1100 × 170, its ground at the bottom and
// its things at the right
constexpr double RefW = 1100, RefH = 170;

const QJsonObject &drawings()
{
    static const QJsonObject all = [] {
        QFile f(QStringLiteral(":/valley/valley.json"));
        return f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.readAll()).object() : QJsonObject();
    }();
    return all;
}

using Inks = QHash<QByteArray, QColor>;
// {sky} {sun} {ray} {h0..2} the hills, {l0..2} the leaves, {tk} the trunks,
// and the house's {wall} {roof} {win} {door}; {cat} the cat
Inks inksOf(const QString &place, const QString &holiday, bool night)
{
    struct P { const char *sky, *sun, *ray, *h[3], *l[3], *tk; };
    static const QHash<QString, P> days = {
        {QStringLiteral("home"), {"#FBE0A0", "#FFF7DF", "#F6C763", {"#F3C776", "#E7A45C", "#B9774A"}, {"#7FA36F", "#5E8A5F", "#A5BE82"}, "#6B4730"}},
        {QStringLiteral("video"), {"#F9C9B6", "#FFEBD8", "#F2A98C", {"#F0A88D", "#D67C64", "#9C4B3C"}, {"#7F9C84", "#587F70", "#A9B98F"}, "#5A2C22"}},
        {QStringLiteral("music"), {"#DDD0FA", "#FFF6E0", "#F1D59A", {"#C6B3F0", "#9D86D8", "#6C55A8"}, {"#7FA38F", "#5A8577", "#A6C0A2"}, "#553C5A"}},
        {QStringLiteral("lists"), {"#F9D3E4", "#FFF6E6", "#F6CF9A", {"#EFB3CF", "#D585AE", "#9C4E7C"}, {"#86A681", "#5F8A6B", "#AEC397"}, "#6A3C4A"}},
        {QStringLiteral("explore"), {"#CBEBDD", "#FFF9E2", "#F3DA9A", {"#A6D8C0", "#6FB394", "#3F7F68"}, {"#6BA187", "#46806A", "#93BE9C"}, "#5E4632"}},
        {QStringLiteral("settings"), {"#D3DFF3", "#FFF9E6", "#F3DCA4", {"#B4C8E8", "#86A2CF", "#54719F"}, {"#7D9F95", "#587F78", "#A3BCA4"}, "#544A4A"}},
        {QStringLiteral("studio"), {"#C6DDF5", "#FFF6E0", "#F4D79C", {"#A4C5E8", "#7399C8", "#466A98"}, {"#6F9A90", "#4C7A74", "#9BBBA2"}, "#544A46"}},
        {QStringLiteral("read"), {"#DDEBCB", "#FFFBE8", "#BFD8A2", {"#B7D59D", "#8AB57C", "#5B8C5E"}, {"#5E9462", "#43774F", "#86B06F"}, "#5E4632"}},
        {QStringLiteral("discover"), {"#BFD9F2", "#FFF9E2", "#F6DC9A", {"#A9C9E8", "#7FB0A8", "#4F8A7C"}, {"#5E9A8C", "#437A70", "#8AB9A4"}, "#5E4632"}},
        {QStringLiteral("calendar"), {"#BFE4E6", "#FFF6DC", "#F3D79A", {"#9FD2D0", "#6FB0AE", "#3F7E80"}, {"#4F9488", "#37736C", "#7FB6A2"}, "#5A4034"}},
        {QStringLiteral("addons"), {"#F2E2B8", "#FFF9E6", "#E9C878", {"#E2C98C", "#C9A662", "#94703A"}, {"#7F9C5E", "#5F7F4A", "#A9B97A"}, "#5E4632"}},
        {QStringLiteral("christmas"), {"#D3E2F4", "#FFF9E6", "#F6E2AE", {"#C3D5EC", "#E1EBF6", "#FBFDFF"}, {"#2F6B57", "#3F8068", "#245546"}, "#5A4034"}},
        {QStringLiteral("halloween"), {"#F0A04B", "#FCE9B8", "#F6BC74", {"#8E5A8C", "#6B3F70", "#472A54"}, {"#C4552F", "#E07B39", "#A33F2C"}, "#2E1B36"}},
        {QStringLiteral("easter"), {"#CFE8F2", "#FFF8DC", "#F4DE8E", {"#C4E0A4", "#9FCB86", "#74AF6C"}, {"#F3BFD8", "#F7D3E4", "#E79DBD"}, "#7A5540"}},
    };
    const P p = days.value(days.contains(holiday) ? holiday : place, days.value(QStringLiteral("home")));
    const auto mix = [](const QColor &a, const QColor &b, double t) {
        return QColor::fromRgbF(float(a.redF() + (b.redF() - a.redF()) * t), float(a.greenF() + (b.greenF() - a.greenF()) * t),
                                float(a.blueF() + (b.blueF() - a.blueF()) * t));
    };
    // by night: the same place under a dark blue, the windows lit
    const auto at = [&](const char *c, double dark) { return night ? mix(QColor(QLatin1String(c)), QColor(0x1F, 0x24, 0x4C), dark) : QColor(QLatin1String(c)); };
    const bool lit = night || holiday == u"halloween";
    const bool snow = night && holiday == u"christmas";
    Inks k;
    k.insert("{sky}", at(p.sky, 0.82));
    k.insert("{sun}", night ? QColor(0xF7, 0xE9, 0xBE) : QColor(QLatin1String(p.sun)));
    k.insert("{ray}", QColor(QLatin1String(p.ray)));
    static const double hillDark[3] = {0.66, 0.70, 0.76};
    for (int i = 0; i < 3; ++i) {
        k.insert("{h" + QByteArray::number(i) + "}", at(p.h[i], snow ? 0.42 - 0.1 * i : hillDark[i]));
        k.insert("{l" + QByteArray::number(i) + "}", at(p.l[i], 0.55));
    }
    k.insert("{tk}", at(p.tk, 0.5));
    k.insert("{wall}", lit ? QColor(0x4A, 0x4F, 0x86) : QColor(0xFF, 0xF4, 0xDE));
    k.insert("{roof}", lit ? QColor(0x7A, 0x4A, 0x78) : QColor(0xC7, 0x5B, 0x45));
    k.insert("{win}", lit ? QColor(0xFC, 0xD9, 0x8A) : QColor(0xA9, 0xD3, 0xE8));
    k.insert("{door}", lit ? QColor(0x2F, 0x4F, 0x60) : QColor(0x5E, 0x8A, 0x5F));
    k.insert("{cat}", night ? QColor(0x12, 0x14, 0x2B) : QColor(0x33, 0x29, 0x1F));
    return k;
}

double rnd(quint32 seed, double a, double b)
{
    QRandomGenerator g(seed * 7919u + 13u);
    return a + (b - a) * g.generateDouble();
}

QPainterPath smooth(const QList<QPointF> &p, bool closed)
{
    const qsizetype n = p.size();
    const auto at = [&](qsizetype i) { return closed ? p.at((i % n + n) % n) : p.at(qBound<qsizetype>(0, i, n - 1)); };
    QPainterPath o(p.first());
    for (qsizetype i = 0; i < (closed ? n : n - 1); ++i) {
        const QPointF a = at(i - 1), b = at(i), c = at(i + 1), d = at(i + 2);
        o.cubicTo(b + (c - a) / 6.0, c - (d - b) / 6.0, c);
    }
    if (closed)
        o.closeSubpath();
    return o;
}
QPainterPath blob(double cx, double cy, double rx, double ry, quint32 seed, int n, double j)
{
    QList<QPointF> p;
    for (int i = 0; i < n; ++i) {
        const double a = 2 * M_PI * i / n;
        p << QPointF(cx + rx * (1 + rnd(seed + i, -j, j)) * qCos(a), cy + ry * (1 + rnd(seed + i + 50, -j, j)) * qSin(a));
    }
    return smooth(p, true);
}
// a hill across the width, by its measures: the same at every width
QPainterPath hill(double w, double h, double y, double amp, quint32 seed)
{
    QList<QPointF> p;
    int i = 0;
    for (double x = -90; x < w + 200; x += 90, ++i)
        p << QPointF(x, y + amp * qSin((w - x) / 220.0 + seed) + rnd(seed * 31 + i, -amp * 0.35, amp * 0.35));
    QPainterPath o = smooth(p, false);
    o.lineTo(w + 200, h + 40);
    o.lineTo(-90, h + 40);
    o.closeSubpath();
    return o;
}

// one sheet of paper over the others: what `draw` draws, with its soft shadow
void sheet(QPainter &on, const QTransform &t, double s, double shadow, const std::function<void(QPainter &)> &draw)
{
    const QSize size = on.device() ? QSize(on.device()->width(), on.device()->height()) : QSize();
    QImage paper(size, QImage::Format_ARGB32_Premultiplied);
    paper.fill(Qt::transparent);
    {
        QPainter p(&paper);
        p.setRenderHint(QPainter::Antialiasing);
        p.setTransform(t);
        p.setPen(Qt::NoPen);
        draw(p);
    }
    // the shadow: its shape in one ink, small and back (soft)
    const int k = qMax(2, int(qRound(2.6 * s)));
    QImage dim = paper.scaled(qMax(1, size.width() / k), qMax(1, size.height() / k), Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    {
        QPainter p(&dim);
        p.setCompositionMode(QPainter::CompositionMode_SourceIn);
        p.fillRect(dim.rect(), QColor(0x2A, 0x1A, 0x10));
    }
    on.save();
    on.resetTransform();
    on.setRenderHint(QPainter::SmoothPixmapTransform);
    on.setOpacity(shadow);
    on.drawImage(QRectF(0, 2.5 * s, size.width(), size.height()), dim);
    on.setOpacity(1);
    on.drawImage(0, 0, paper);
    on.restore();
}

void svg(QPainter &p, const QString &body, const Inks &inks)
{
    if (body.isEmpty())
        return;
    QByteArray d = body.toUtf8();
    for (auto it = inks.cbegin(); it != inks.cend(); ++it)
        d.replace(it.key(), it.value().name().toLatin1());
    // (its own window wide enough for what reaches past the card)
    QSvgRenderer r("<svg xmlns='http://www.w3.org/2000/svg' viewBox='-400 -200 3400 600'>" + d + "</svg>");
    r.render(&p, QRectF(-400, -200, 3400, 600));
}

QImage scene(const QStringList &parts, QSize size)
{
    const QString place = parts.value(1), holiday = parts.value(2) == u"none" ? QString() : parts.value(2);
    const bool night = parts.value(3) == u"1";
    const double dp = qMax(0.5, parts.value(4).toDouble() / 100.0);
    const QJsonObject all = drawings();
    QJsonObject here = all.value(u"places").toObject().value(place).toObject();
    if (here.isEmpty())
        here = all.value(u"places").toObject().value(u"home").toObject();
    Inks inks = inksOf(place, holiday, night);
    if (const QColor sky(u'#' + parts.value(5)); parts.value(5).size() == 6 && sky.isValid())
        inks.insert("{sky}", sky);
    const QHash<QString, QString> names = {{QStringLiteral("christmas"), QStringLiteral("navidad")}, {QStringLiteral("halloween"), QStringLiteral("halloween")},
                                           {QStringLiteral("easter"), QStringLiteral("pascua")}};
    const QJsonObject party = all.value(u"fest").toObject().value(names.value(holiday)).toObject();

    // its measures: as tall as the card, up to a point (a tall card, more sky)
    const double s = qMin(size.height() / RefH, 1.35 * dp);
    const double W = size.width() / s, H = size.height() / s;
    QImage img(size, QImage::Format_ARGB32_Premultiplied);
    // (`land`: the foot of a page, the valley alone with nothing behind it)
    const bool land = parts.value(0) == u"land";
    img.fill(land ? QColor(Qt::transparent) : inks.value("{sky}"));
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    const QTransform base = QTransform::fromScale(s, s);
    const double down = H - RefH;                                            // the drawings stand on the card's foot
    // how large its things are beside the words (less in a narrow window; 0: no
    // room for them, the hills alone)
    const double k = parts.size() > 6 ? qBound(0, parts.value(6).toInt(), 100) / 100.0 : 1;
    const bool things = k > 0;
    const QTransform right = QTransform::fromScale(things ? k : 0.7, things ? k : 0.7)
                             * QTransform::fromTranslate(W - RefW * (things ? k : 0.7), H - RefH * (things ? k : 0.7)) * base;
    const QTransform middle = QTransform::fromTranslate(W * 0.46 - 2372 * 0.46, down) * base;
    const bool starry = night;

    p.setTransform(base);
    p.setPen(Qt::NoPen);
    if (starry && !land) {
        p.setBrush(QColor(0xF7, 0xE9, 0xBE));
        for (int i = 0; i < int(W / 42); ++i)
            p.drawEllipse(QPointF(rnd(i + 11, W * 0.42, W - 12), rnd(i + 311, 8, H * 0.5)), rnd(i + 611, 0.7, 1.5), rnd(i + 611, 0.7, 1.5));
    }
    const double sunX = W - RefW * 0.40 * k, sunY = H - RefH * (1 - 0.40) * k, sunR = RefH * 0.2 * k;
    if (things && !land)
        sheet(p, base, s, 0.24, [&](QPainter &q) {
        if (!starry) {
            q.save();
            q.translate(sunX, sunY);
            q.setBrush(inks.value("{ray}"));
            for (int i = 0; i < 15; ++i) {
                q.save();
                q.rotate(24 * i);
                q.drawPolygon(QPolygonF({{-sunR * 0.09, -sunR * 1.22}, {sunR * 0.09, -sunR * 1.24}, {sunR * 0.03, -sunR * (i % 2 ? 1.62 : 1.48)}}));
                q.restore();
            }
            q.restore();
        }
        q.setBrush(inks.value("{sun}"));
        q.drawPath(blob(sunX, sunY, sunR, sunR, 7, 11, 0.03));
    });
    if (!land)
        sheet(p, base, s, 0.2, [&](QPainter &q) {
        const QColor sky = inks.value("{sky}");
        q.setBrush(holiday == u"halloween" ? (night ? sky.lighter(150) : QColor(0xD9, 0x82, 0x3A)) : starry ? sky.lighter(145) : QColor(0xFF, 0xFD, 0xF6));
        if (W > 1330)                                                         // (none behind the words)
            q.drawPath(blob(W - 583, down + 44, 54, 11, 5, 10, 0.16));
        q.drawPath(blob(W - 110, down + 31, 64, 12, 15, 10, 0.16));
        if (W > 1900)
            q.drawPath(blob(W * 0.36, down + 36, 60, 11, 25, 10, 0.16));
    });
    const auto hillAt = [&](double y, double amp, quint32 seed, const char *ink) {
        sheet(p, base, s, 0.26, [&](QPainter &q) { q.setBrush(inks.value(ink)); q.drawPath(hill(W, H, down + RefH * y, RefH * amp, seed)); });
    };
    const auto put = [&](const QTransform &t, const QString &body) {
        if (!body.isEmpty())
            sheet(p, t, s, 0.28, [&](QPainter &q) { svg(q, body, inks); });
    };
    hillAt(0.66, 0.09, 2, "{h0}");
    const bool wide = W > 1500, wider = W > 1950;
    if (things && here.value(u"trees").toInt())
        put(right, all.value(u"trees").toString());
    if (wide)
        put(middle, all.value(u"mid").toString());
    hillAt(0.80, 0.06, 3, "{h1}");
    if (wider) {
        put(middle, all.value(u"far").toString());
        if (holiday.isEmpty())
            put(middle, all.value(u"air").toString());
    }
    if (wide)
        put(middle, party.value(u"wide").toString());
    if (things && (place == u"home" || place == u"read" || place == u"discover"))
        put(right, party.value(u"right").toString());
    for (const QJsonValue &layer : things ? here.value(u"layers").toArray() : QJsonArray())
        put(right, layer.toString());
    if (things && place == u"home")
        put(right, party.value(u"roof").toString());
    hillAt(0.985, 0.025, 4, "{h2}");
    if (!things || (place != u"calendar" && place != u"explore"))
        put(right, all.value(u"branch").toString());
    if (holiday == u"christmas" && !land) {
        p.setTransform(base);
        p.setBrush(Qt::white);
        for (int i = 0; i < int(W / 11); ++i) {
            const double x = rnd(i + 1300, 6, W - 6), y = rnd(i + 1700, 4, H - 6), r = rnd(i + 2100, 0.8, 1.7);
            if (x > W * 0.55 || y > H * 0.74)      // (none over the words)
                p.drawEllipse(QPointF(x, y), r, r);
        }
    }
    const QString row = party.value(u"top").toString();
    if (!row.isEmpty() && !land)
        sheet(p, base, s, 0.26, [&](QPainter &q) {
            for (double x = 0; x < W; x += 150) {
                q.save();
                q.translate(x, 0);
                svg(q, row, inks);
                q.restore();
            }
        });
    p.end();

    // the paper's grain
    for (int y = 0; y < size.height(); ++y) {
        QRgb *line = reinterpret_cast<QRgb *>(img.scanLine(y));
        quint32 h = quint32(y) * 2654435761u + 97u;
        for (int x = 0; x < size.width(); ++x) {
            h ^= h << 13; h ^= h >> 17; h ^= h << 5;
            const int n = int(h & 15) - 9;                                   // -9 .. 6
            const QRgb c = line[x];
            if (qAlpha(c) < 255)
                continue;
            line[x] = qRgb(qBound(0, qRed(c) + n, 255), qBound(0, qGreen(c) + n, 255), qBound(0, qBlue(c) + n, 255));
        }
    }
    return img;
}

QImage relief(const QStringList &parts, QSize size)
{
    QImage img(size, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    p.setPen(Qt::NoPen);
    const double s = size.height() / RefH, W = size.width() / s, span = qMin(W * 0.62, 1100.0), x0 = W - span;
    p.scale(s, s);
    const auto rise = [&](double y, double a, double ph) {
        QPainterPath o(QPointF(x0, RefH));
        for (double x = x0; x < W + 8; x += 8) {
            const double u = qBound(0.0, (x - x0) / (span * 0.8), 1.0), e = u * u * (3 - 2 * u);
            o.lineTo(x, RefH - (RefH - y + a * qSin(x / 180 + ph)) * e);
        }
        o.lineTo(W + 8, RefH);
        o.closeSubpath();
        return o;
    };
    p.setBrush(QColor(u'#' + parts.value(1)));
    p.drawPath(rise(62, 18, 0.4));
    p.setBrush(QColor(u'#' + parts.value(2)));
    p.drawPath(rise(112, 12, 2.6));
    return img;
}

// the foot of the page (PlayerFoot.qml draws the sun on the same line)
QImage footHill(const QStringList &parts, QSize size)
{
    QImage img(size, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    const bool front = parts.value(1) == u"front";
    const double s = qMax(0.5, parts.value(4).toDouble() / 100.0), W = size.width() / s, H = size.height() / s;
    const double r = qMin(parts.value(3).toDouble() / s, H * 0.8);
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    p.setPen(Qt::NoPen);
    p.scale(s, s);
    const auto top = [&](double x) {
        return front ? 52 + 5 * qSin(x / 1180 * 5 + 2.4) : 30 + 6 * qSin(x / 1180 * 7 + 0.6);
    };
    // its lower corners, the sheet's own (continuous)
    QPainterPath o(QPointF(0, top(0)));
    for (double x = 4; x < W; x += 4)
        o.lineTo(x, top(x));
    o.lineTo(W, top(W));
    o.lineTo(W, H - r);
    for (int i = 1; i <= 24; ++i) {
        const double a = M_PI / 2 * i / 24.0;
        o.lineTo(W - r + r * qPow(qCos(a), 2 / 4.6), H - r + r * qPow(qSin(a), 2 / 4.6));
    }
    for (int i = 24; i >= 0; --i) {
        const double a = M_PI / 2 * i / 24.0;
        o.lineTo(r - r * qPow(qCos(a), 2 / 4.6), H - r + r * qPow(qSin(a), 2 / 4.6));
    }
    o.closeSubpath();
    // (a breath of shadow along its crest)
    for (int i = 4; i > 0; --i) {
        p.save();
        p.setClipRect(QRectF(0, 0, W, H - r));
        p.translate(0, -0.7 * i);
        p.setBrush(QColor(0x32, 0x28, 0x19, 9));
        p.drawPath(o);
        p.restore();
    }
    p.setBrush(QColor(u'#' + parts.value(2).right(6)));
    p.drawPath(o);
    return img;
}
// ridge-<behind>-<front>-<seed>: two hills of cut paper across, what a picture
// that fills the screen stands on in TV mode (their foot is the page's own)
QImage ridge(const QStringList &parts, QSize size)
{
    QImage img(size, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    p.setPen(Qt::NoPen);
    const double unit = size.height() / 150.0, W = size.width() / unit, H = 150;
    p.scale(unit, unit);
    const quint32 seed = parts.value(3).toUInt();
    for (int k = 0; k < 2; ++k) {
        const QPainterPath o = hill(W, H * 1.4, H * (k ? 0.62 : 0.3), H * 0.13, seed + k * 2);
        for (int i = 5; i > 0; --i) {
            p.save();
            p.translate(0, -H * 0.012 * i);
            p.setBrush(QColor(8, 5, 16, 16));
            p.drawPath(o);
            p.restore();
        }
        p.setBrush(QColor(u'#' + parts.value(1 + k).right(6)));
        p.drawPath(o);
    }
    return img;
}
// lights-<holiday>: what hangs along the top of the screen in its season
QImage lights(const QStringList &parts, QSize size)
{
    QImage img(size, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    const double k = size.height() / 60.0, W = size.width() / k;
    p.scale(k, k);
    const bool flags = parts.value(1) != u"christmas";
    const QList<QColor> inks = parts.value(1) == u"christmas" ? QList<QColor>{0xF2CF73, 0xE2564A, 0x9FD0B8, 0xF7B79F}
                             : parts.value(1) == u"halloween" ? QList<QColor>{0xF2994A, 0xF6D58B, 0x8E5A8C} : QList<QColor>{0xF3A9C4, 0x9FD3B4, 0xF6D58B};
    const int n = qMax(3, qRound(W / 150));
    const double d = W / n;
    for (int i = 0; i < n; ++i) {
        QPainterPath line(QPointF(i * d, -2));
        line.quadTo(i * d + d / 2, 32, i * d + d, -2);
        p.setBrush(Qt::NoBrush);
        p.setPen(QPen(flags ? QColor(0x4A, 0x3A, 0x5C) : QColor(0x23, 0x48, 0x3C), 3));
        p.drawPath(line);
        p.setPen(Qt::NoPen);
        for (int j = 1; j < 6; ++j) {
            const double t = j / 6.0, x = i * d + t * d, y = -2 + 68 * t * (1 - t);
            p.setBrush(inks.at((i * 5 + j) % inks.size()));
            if (flags)
                p.drawPolygon(QPolygonF({{x - 9, y}, {x + 9, y}, {x, y + 17}}));
            else
                p.drawEllipse(QPointF(x, y + 7), 4.6, 6.2);
        }
    }
    return img;
}
QImage footThings(const QStringList &parts, QSize size)
{
    QImage img(size, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    QString body = drawings().value(u"foot").toObject().value(parts.value(1)).toString();
    body.replace(QStringLiteral("{lf}"), u'#' + parts.value(2).right(6)).replace(QStringLiteral("{cat}"), u'#' + parts.value(3).right(6));
    QSvgRenderer r(QByteArray("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 160 40'>") + body.toUtf8() + "</svg>");
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    r.render(&p);
    return img;
}

// a line drawing of 24 × 24, in a color
QImage glyph(const QStringList &parts, QSize size)
{
    QImage img(size, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    const QString ink = u'#' + parts.value(2).right(6);
    QString body = drawings().value(u"glyphs").toObject().value(parts.value(1)).toString();
    body.replace(QStringLiteral("{c}"), ink);
    QSvgRenderer r(QByteArray("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 24 24'><g fill='none' stroke-width='1.9' stroke-linecap='round' stroke-linejoin='round' stroke='")
                   + ink.toLatin1() + "'>" + body.toUtf8() + "</g></svg>");
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    r.render(&p);
    return img;
}

// what a holiday leaves on a section's tile (FestiveCap.qml)
QImage cap(const QStringList &parts, QSize size)
{
    QImage img(size, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    const bool night = parts.value(2) == u"1";
    const QJsonObject o = drawings().value(u"caps").toObject().value(parts.value(1)).toObject();
    QString body = o.value(u"svg").toString();
    body.replace(QStringLiteral("{snow}"), night ? QStringLiteral("#E3ECF6") : QStringLiteral("#FFFFFF"))
        .replace(QStringLiteral("{fur}"), night ? QStringLiteral("#D9D2E6") : QStringLiteral("#FFFDF6"))
        .replace(QStringLiteral("{line}"), night ? QStringLiteral("#8C83A8") : QStringLiteral("#D9C3C9"))
        .replace(QStringLiteral("{in}"), night ? QStringLiteral("#C99BB4") : QStringLiteral("#F6C3D6"));
    QSvgRenderer r(QByteArray("<svg xmlns='http://www.w3.org/2000/svg' viewBox='") + o.value(u"vb").toString().toLatin1() + "'>" + body.toUtf8() + "</svg>");
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    r.render(&p);
    return img;
}

QImage stitches(const QStringList &parts, QSize size)
{
    QImage img(size, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    const double r = parts.value(2).toDouble(), w = parts.value(3).toDouble() / 10.0, k = 0.04 * r, o = w / 2 + 0.5;
    const double W = size.width() + 2 * w, H = size.height();
    QPainterPath t(QPointF(W, o));
    t.lineTo(r, o);
    t.cubicTo(k, o, o, k, o, r);
    t.lineTo(o, H - r);
    t.cubicTo(o, H - k, k, H - o, r, H - o);
    t.lineTo(W, H - o);
    QPen pen(QColor(u'#' + parts.value(1).right(6)), w, Qt::CustomDashLine, Qt::RoundCap);
    pen.setDashPattern({2.9, 2.6});
    p.setPen(pen);
    p.drawPath(t);
    return img;
}

// ---- the moods, for Settings › Appearance ----
// the shape of a card, its corners continuous
QPainterPath card(double w, double h, double r)
{
    r = qMin(r, qMin(w, h) / 2);
    QPainterPath o;
    const auto corner = [&](double cx, double cy, double from) {
        for (int i = 0; i <= 20; ++i) {
            const double a = from + M_PI / 2 * i / 20.0, c = qCos(a), n = qSin(a);
            const QPointF q(cx + (c < 0 ? -r : r) * qPow(qAbs(c), 2 / 4.6), cy + (n < 0 ? -r : r) * qPow(qAbs(n), 2 / 4.6));
            if (o.elementCount() == 0)
                o.moveTo(q);
            else
                o.lineTo(q);
        }
    };
    corner(w - r, h - r, 0);
    corner(r, h - r, M_PI / 2);
    corner(r, r, M_PI);
    corner(w - r, r, 3 * M_PI / 2);
    o.closeSubpath();
    return o;
}
// `mood-<place>-<night>-<sky>-<sun>-<hills ×3>-<leaf>-<trunk>-<corner>`: its landscape;
// `strip-<four colors>-<paper>-<corner>`: its colors, as a paint card;
// `sober-<paper>-<two reliefs>-<corner>`: a sober ground
QImage mood(const QStringList &parts, QSize size)
{
    QImage art(size, QImage::Format_ARGB32_Premultiplied);
    const auto tone = [&](int i) { return QColor(u'#' + parts.value(i).right(6)); };
    const auto mix = [](const QColor &a, const QColor &b, double t) {
        return QColor(int(a.red() + (b.red() - a.red()) * t), int(a.green() + (b.green() - a.green()) * t), int(a.blue() + (b.blue() - a.blue()) * t));
    };
    const double W = size.width(), H = size.height();
    if (parts.value(0) == u"strip") {
        art.fill(tone(5));
        QPainter p(&art);
        static const double share[4] = {0.265, 0.194, 0.194, 0.173};
        double y = 0;
        for (int i = 0; i < 4; ++i) {
            p.fillRect(QRectF(0, qRound(y), W, qRound(y + share[i] * H) - qRound(y)), tone(i + 1));
            y += share[i] * H;
        }
    } else if (parts.value(0) == u"sober") {
        art.fill(tone(1));
        QPainter p(&art);
        p.setRenderHint(QPainter::Antialiasing);
        p.setPen(Qt::NoPen);
        const auto rise = [&](double y, double a, double ph) {
            QPainterPath o(QPointF(0, H));
            for (double x = 0; x < W + 4; x += 4)
                o.lineTo(x, H - (H - y * H + a * H * qSin(x / W * 4 + ph)) * (0.25 + 0.75 * x / W));
            o.lineTo(W + 4, H);
            o.closeSubpath();
            return o;
        };
        p.setBrush(tone(2));
        p.drawPath(rise(0.46, 0.09, 0.4));
        p.setBrush(tone(3));
        p.drawPath(rise(0.72, 0.06, 2.4));
    } else {
        const bool night = parts.value(2) == u"1";
        const QColor sky = tone(3), sun = tone(4), leaf = tone(8);
        const QHash<QString, QString> inks = {
            {QStringLiteral("{sun}"), sun.name()}, {QStringLiteral("{h0}"), tone(5).name()}, {QStringLiteral("{h1}"), tone(6).name()}, {QStringLiteral("{h2}"), tone(7).name()},
            {QStringLiteral("{l0}"), leaf.name()}, {QStringLiteral("{l1}"), mix(leaf, Qt::black, 0.14).name()}, {QStringLiteral("{l2}"), mix(leaf, Qt::white, 0.16).name()},
            {QStringLiteral("{tk}"), tone(9).name()}, {QStringLiteral("{wall}"), mix(sun, sky, night ? 0.45 : 0.14).name()},
            {QStringLiteral("{roof}"), mix(tone(7), QColor(0xD8, 0x60, 0x4F), 0.45).name()}, {QStringLiteral("{win}"), night ? QStringLiteral("#FCD98A") : QStringLiteral("#A9D3E8")},
            {QStringLiteral("{cloud}"), night ? tone(5).name() : QStringLiteral("#FFFDF6")}, {QStringLiteral("{stars}"), night ? QStringLiteral("0.8") : QStringLiteral("0")},
            {QStringLiteral("{beam}"), night ? QStringLiteral("0.28") : QStringLiteral("0")}};
        art.fill(sky);
        QPainter p(&art);
        const double s = qMax(W / 340.0, H / 246.0);
        const QTransform t = QTransform::fromTranslate((W / s - 340) / 2, H / s - 246) * QTransform::fromScale(s, s);
        const QJsonArray layers = drawings().value(u"moods").toObject().value(parts.value(1)).toArray();
        for (const QJsonValue &layer : layers) {
            QString body = layer.toString();
            for (auto it = inks.cbegin(); it != inks.cend(); ++it)
                body.replace(it.key(), it.value());
            sheet(p, t, s, 0.16, [&](QPainter &q) { svg(q, body, {}); });
        }
    }
    QImage img(size, QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    p.setPen(Qt::NoPen);
    p.setBrush(QBrush(art));
    p.drawPath(card(W, H, parts.last().toDouble()));
    return img;
}
} // namespace

ValleyProvider::ValleyProvider()
    : QQuickImageProvider(QQuickImageProvider::Image)
{
}

// a table of wood, seen from above: planks side by side, their grain in long
// soft waves (the reader's)
static QImage table(QSize size)
{
    QImage img(size, QImage::Format_ARGB32_Premultiplied);
    img.fill(QColor(0x9A, 0x66, 0x45));
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    const double W = size.width(), H = size.height();
    const int planks = 5;
    const double tall = H / planks;
    for (int n = 0; n < planks; ++n) {
        const double top = n * tall;
        const int turn = int(rnd(n + 40, -9, 9));
        p.setClipRect(QRectF(0, top, W, tall));
        p.fillRect(QRectF(0, top, W, tall), QColor(0x9A + turn, 0x66 + turn, 0x45 + turn));
        p.setBrush(Qt::NoBrush);
        for (int i = 0; i < 9; ++i) {
            const double y = top + tall * (i + rnd(n * 31 + i, 0.1, 0.9)) / 9, a = tall * rnd(n * 17 + i + 5, 0.02, 0.09);
            QPainterPath line(QPointF(-10, y));
            const double step = W / 5, ph = rnd(n * 13 + i, 0, 6.28);
            for (int k = 0; k < 6; ++k) {
                const double x = k * step - 10;
                line.cubicTo(x + step * 0.35, y + a * qSin(ph + k), x + step * 0.65, y + a * qSin(ph + k + 0.8), x + step, y + a * qSin(ph + k + 1) * 0.6);
            }
            p.setPen(QPen(QColor(i % 3 ? 0x7E : 0xB2, i % 3 ? 0x50 : 0x7C, i % 3 ? 0x34 : 0x56, 70), rnd(n * 7 + i, 1.0, 3.2) * H / 1000.0));
            p.drawPath(line);
        }
        p.fillRect(QRectF(0, top + tall - H / 420.0, W, H / 420.0), QColor(0x5E, 0x3A, 0x26, 120));
    }
    p.end();
    return img;
}

QImage ValleyProvider::requestImage(const QString &id, QSize *size, const QSize &requestedSize)
{
    const QStringList parts = id.section(u'?', 0, 0).split(u'-');
    const QSize want(qBound(1, requestedSize.width() > 0 ? requestedSize.width() : 1100, 8192),
                     qBound(1, requestedSize.height() > 0 ? requestedSize.height() : 170, 2048));
    const QString what = parts.value(0);
    if (what == u"table") {
        const QImage wood = table(want);
        if (size)
            *size = wood.size();
        return wood;
    }
    if (what == u"mood" || what == u"strip" || what == u"sober") {
        const QImage made = mood(parts, want);
        if (size)
            *size = made.size();
        return made;
    }
    const QImage img = what == u"relief" ? relief(parts, want) : what == u"stitch" ? stitches(parts, want)
            : what == u"glyph" ? glyph(parts, want) : what == u"ridge" ? ridge(parts, want) : what == u"lights" ? lights(parts, want) : what == u"cap" ? cap(parts, want) : what == u"hill" ? footHill(parts, want) : what == u"foot" ? footThings(parts, want) : scene(parts, want);
    if (size)
        *size = img.size();
    return img;
}
