// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Studio's example studio: figures made up here, to look around before
// setting up an add-on (Studio says they are examples). Nothing is asked of
// any add-on, and nothing of it is kept.
#include "studio.h"

#include <QDateTime>
#include <QRegularExpression>
#include <QtMath>

namespace {

struct Film
{
    const char *id, *title, *genre;
    int runtime;
    const char *status;
    int viewers, earnings, finished;
};

// (earnings in cents, finished in %)
const Film kFilms[] = {
    {"valdeluz-fog", "Valdeluz Fog", QT_TRANSLATE_NOOP("Studio", "Thriller"), 112, "premiere", 0, 35235, -1},
    {"the-salt-clock", "The Salt Clock", QT_TRANSLATE_NOOP("Studio", "Drama"), 98, "on_sale", 287, 61240, 71},
    {"eight-summers", "Eight Summers", QT_TRANSLATE_NOOP("Studio", "Documentary"), 58, "free", 702, 12890, 74},
    {"night-swimmers", "Night Swimmers", QT_TRANSLATE_NOOP("Studio", "Short film"), 19, "processing", 0, 0, -1},
};

qint64 now() { return QDateTime::currentMSecsSinceEpoch(); }

qint64 showtime()
{
    QDateTime t = QDateTime::currentDateTime().addDays(13);
    t.setTime(QTime(21, 0));
    return t.toMSecsSinceEpoch();
}

QVariantMap defaultSales(const QString &id)
{
    const qint64 show = showtime();
    const qint64 later = show + 3 * 86400000LL;
    const QVariantMap tips{{QStringLiteral("enabled"), true}, {QStringLiteral("minimum"), 200},
                           {QStringLiteral("suggested"), QVariantList{200, 500, 1000}}};
    if (id == u"valdeluz-fog")
        return {{QStringLiteral("premiere"), QVariantMap{{QStringLiteral("enabled"), true}, {QStringLiteral("amount"), 600},
                                                         {QStringLiteral("showtime"), show}, {QStringLiteral("until"), show + 2 * 86400000LL + 3 * 3600000LL},
                                                         {QStringLiteral("together"), true}}},
                {QStringLiteral("rental"), QVariantMap{{QStringLiteral("enabled"), true}, {QStringLiteral("amount"), 399},
                                                       {QStringLiteral("hours"), 48}, {QStringLiteral("from"), later}}},
                {QStringLiteral("purchase"), QVariantMap{{QStringLiteral("enabled"), true}, {QStringLiteral("amount"), 999},
                                                         {QStringLiteral("from"), later}}},
                {QStringLiteral("tips"), tips}, {QStringLiteral("free"), false}, {QStringLiteral("exclude"), QVariantList{}}};
    if (id == u"the-salt-clock")
        return {{QStringLiteral("rental"), QVariantMap{{QStringLiteral("enabled"), true}, {QStringLiteral("amount"), 299},
                                                       {QStringLiteral("hours"), 48}}},
                {QStringLiteral("purchase"), QVariantMap{{QStringLiteral("enabled"), true}, {QStringLiteral("amount"), 799}}},
                {QStringLiteral("tips"), tips}, {QStringLiteral("free"), false}, {QStringLiteral("exclude"), QVariantList{QStringLiteral("FR")}}};
    if (id == u"eight-summers")
        return {{QStringLiteral("tips"), tips}, {QStringLiteral("free"), true}, {QStringLiteral("exclude"), QVariantList{}}};
    return {{QStringLiteral("free"), false}, {QStringLiteral("exclude"), QVariantList{}}};
}

const Film *filmOf(const QString &id)
{
    for (const Film &f : kFilms)
        if (id == QLatin1String(f.id))
            return &f;
    return nullptr;
}

QVariantList offersOf(const QVariantMap &sales)
{
    QVariantList out;
    if (sales.value(QStringLiteral("free")).toBool())
        out.append(QVariantMap{{QStringLiteral("kind"), QStringLiteral("free")}});
    for (const char *k : {"premiere", "rental", "purchase"}) {
        const QVariantMap o = sales.value(QLatin1String(k)).toMap();
        if (o.value(QStringLiteral("enabled")).toBool())
            out.append(QVariantMap{{QStringLiteral("kind"), QLatin1String(k)}, {QStringLiteral("amount"), o.value(QStringLiteral("amount"))}});
    }
    if (sales.value(QStringLiteral("tips")).toMap().value(QStringLiteral("enabled")).toBool())
        out.append(QVariantMap{{QStringLiteral("kind"), QStringLiteral("tip")}});
    return out;
}

} // namespace

QVariant Studio::demoAnswer(const QByteArray &method, const QString &pathIn, const QVariantMap &body, QString *error)
{
    const QString path = pathIn.section(QLatin1Char('?'), 0, 0);
    const int asked = QRegularExpression(QStringLiteral("days=(\\d+)")).match(pathIn).captured(1).toInt();
    const int span = asked > 0 ? qMin(asked, 3650) : 30;
    // (a longer period: more of the same, a shorter one: less)
    const double scale = span <= 30 ? span / 30.0 : span <= 365 ? span / 30.0 * 0.85 : 365 / 30.0 * 1.1;
    const auto salesOf = [this](const QString &id) {
        return m_demoSales.contains(id) ? m_demoSales.value(id).toMap() : defaultSales(id);
    };

    if (path == u"/studio/whoami")
        return QVariantMap{{QStringLiteral("studio"), QStringLiteral("Aurora Films")}};

    if (path == u"/studio/devices")
        return QVariantMap{{QStringLiteral("devices"), QVariantList{QVariantMap{
            {QStringLiteral("id"), QStringLiteral("this")}, {QStringLiteral("name"), tr("This computer")},
            {QStringLiteral("created"), now() - 40 * 86400000LL}, {QStringLiteral("seen"), now()}, {QStringLiteral("current"), true}}}}};

    if (path == u"/studio/overview") {
        // day by day: the totals of each kind spread over the period
        const QVariantMap totals{{QStringLiteral("premiere"), qRound(35235 * scale)}, {QStringLiteral("rental"), qRound(40120 * scale)},
                                 {QStringLiteral("purchase"), qRound(21120 * scale)}, {QStringLiteral("tip"), qRound(12890 * scale)}};
        const int n = qMin(span, 400);
        QVector<double> weight(n);
        double sum = 0;
        for (int i = 0; i < n; ++i) {
            weight[i] = 1.0 + 0.55 * qSin(i * 0.9) + 0.35 * qCos(i * 2.3) + 1.2 * i / n + (i % 7 == 5 ? 0.8 : 0);
            sum += weight[i];
        }
        QVariantList daily;
        for (int i = 0; i < n; ++i) {
            QVariantMap d{{QStringLiteral("day"), QDate::currentDate().addDays(i - n + 1).toString(Qt::ISODate)}};
            for (const char *k : {"premiere", "rental", "purchase", "tip"}) {
                // (premiere tickets sell in the last weeks before it)
                const double w = qstrcmp(k, "premiere") == 0 ? (i > n * 0.55 ? weight[i] * 2.2 : 0.0) : weight[i];
                d.insert(QLatin1String(k), w);
            }
            daily.append(d);
        }
        for (const char *k : {"premiere", "rental", "purchase", "tip"}) {
            double ks = 0;
            for (const QVariant &v : std::as_const(daily))
                ks += v.toMap().value(QLatin1String(k)).toDouble();
            for (QVariant &v : daily) {
                QVariantMap d = v.toMap();
                d.insert(QLatin1String(k), ks > 0 ? qRound(d.value(QLatin1String(k)).toDouble() / ks * totals.value(QLatin1String(k)).toInt()) : 0);
                v = d;
            }
        }
        QVariantList films;
        for (const Film &f : kFilms) {
            const QVariantMap sales = salesOf(QLatin1String(f.id));
            QString status = QLatin1String(f.status);
            if (sales.value(QStringLiteral("stopped")).toBool())
                status = QStringLiteral("stopped");
            films.append(QVariantMap{{QStringLiteral("id"), QLatin1String(f.id)}, {QStringLiteral("external"), QString()},
                                     {QStringLiteral("title"), QLatin1String(f.title)}, {QStringLiteral("poster"), QString()},
                                     {QStringLiteral("genre"), tr(f.genre)}, {QStringLiteral("runtime"), f.runtime},
                                     {QStringLiteral("status"), status}, {QStringLiteral("statusAt"), status == u"premiere" ? QVariant(showtime()) : QVariant()},
                                     {QStringLiteral("offers"), offersOf(sales)},
                                     {QStringLiteral("viewers"), qRound(f.viewers * scale)}, {QStringLiteral("earnings"), qRound(f.earnings * scale)},
                                     {QStringLiteral("finished"), f.finished < 0 ? QVariant() : QVariant(f.finished)}});
        }
        const int earnings = qRound(109365 * scale);
        return QVariantMap{
            {QStringLiteral("studio"), QStringLiteral("Aurora Films")}, {QStringLiteral("currency"), QStringLiteral("EUR")},
            {QStringLiteral("days"), span},
            {QStringLiteral("kpis"), QVariantMap{{QStringLiteral("earnings"), earnings}, {QStringLiteral("earningsBefore"), qRound(earnings / 1.18)},
                                                 {QStringLiteral("viewers"), qRound(989 * scale)}, {QStringLiteral("viewersBefore"), qRound(838 * scale)},
                                                 {QStringLiteral("hours"), qRound(818 * scale)}, {QStringLiteral("hoursBefore"), qRound(690 * scale)},
                                                 {QStringLiteral("finished"), 72}, {QStringLiteral("finishedBefore"), 69}}},
            {QStringLiteral("daily"), daily}, {QStringLiteral("byKind"), totals}, {QStringLiteral("films"), films},
            {QStringLiteral("next"), QVariantMap{{QStringLiteral("id"), QStringLiteral("valdeluz-fog")}, {QStringLiteral("external"), QString()},
                                                 {QStringLiteral("title"), QStringLiteral("Valdeluz Fog")}, {QStringLiteral("poster"), QString()},
                                                 {QStringLiteral("showtime"), showtime()}, {QStringLiteral("sold"), 87}}},
            {QStringLiteral("parts"), QVariantMap{
                {QStringLiteral("addon"), QVariantMap{{QStringLiteral("state"), QStringLiteral("online")}, {QStringLiteral("host"), QStringLiteral("films.aurora.example")}}},
                {QStringLiteral("payments"), QVariantMap{{QStringLiteral("platform"), QStringLiteral("Paddle")}, {QStringLiteral("state"), QStringLiteral("connected")}}},
                {QStringLiteral("video"), QVariantMap{{QStringLiteral("platform"), QStringLiteral("Mux")}, {QStringLiteral("state"), QStringLiteral("connected")},
                                                      {QStringLiteral("films"), 4}}}}},
        };
    }

    const QRegularExpressionMatch m = QRegularExpression(QStringLiteral("^/studio/films/([^/]+)(/.*)?$")).match(path);
    const Film *f = m.hasMatch() ? filmOf(m.captured(1)) : nullptr;
    if (!f) {
        *error = tr("The add-on answered %1 (%2).").arg(404).arg(QStringLiteral("not_found"));
        return {};
    }
    const QString id = QLatin1String(f->id), rest = m.captured(2);
    const QVariantMap common{{QStringLiteral("id"), id}, {QStringLiteral("external"), QString()}, {QStringLiteral("title"), QLatin1String(f->title)},
                             {QStringLiteral("genre"), tr(f->genre)}, {QStringLiteral("runtime"), f->runtime},
                             {QStringLiteral("poster"), QString()}, {QStringLiteral("currency"), QStringLiteral("EUR")},
                             {QStringLiteral("status"), QLatin1String(f->status)}};

    if (rest == u"/stats") {
        // who stays, minute by minute: a slow slope, and a drop where people leave
        QVariantList retention;
        const int dropAt = f->runtime * 2 / 5;
        for (int i = 0; i <= f->runtime; ++i) {
            double share = qExp(-0.32 * i / qMax(1, f->runtime));
            if (i >= dropAt)
                share -= qMin(0.09, 0.018 * (i - dropAt));
            if (i > f->runtime - 6)
                share -= 0.02 * (i - (f->runtime - 6));
            retention.append(QVariantMap{{QStringLiteral("minute"), i}, {QStringLiteral("share"), f->viewers > 0 ? qMax(0.0, share) : 0.0}});
        }
        const int viewers = qRound(f->viewers * scale);
        QVariantList money;
        if (id == u"the-salt-clock")
            money = {QVariantMap{{QStringLiteral("kind"), QStringLiteral("rental")}, {QStringLiteral("count"), qRound(168 * scale)}, {QStringLiteral("earnings"), qRound(36120 * scale)}},
                     QVariantMap{{QStringLiteral("kind"), QStringLiteral("purchase")}, {QStringLiteral("count"), qRound(33 * scale)}, {QStringLiteral("earnings"), qRound(19470 * scale)}},
                     QVariantMap{{QStringLiteral("kind"), QStringLiteral("tip")}, {QStringLiteral("count"), qRound(21 * scale)}, {QStringLiteral("earnings"), qRound(5650 * scale)}}};
        else if (id == u"valdeluz-fog")
            money = {QVariantMap{{QStringLiteral("kind"), QStringLiteral("premiere")}, {QStringLiteral("count"), 87}, {QStringLiteral("earnings"), 35235}}};
        else if (id == u"eight-summers")
            money = {QVariantMap{{QStringLiteral("kind"), QStringLiteral("tip")}, {QStringLiteral("count"), qRound(41 * scale)}, {QStringLiteral("earnings"), qRound(12890 * scale)}}};
        QVariantList countries;
        if (!money.isEmpty())
            for (const auto &[c, share] : {std::pair{"ES", 0.38}, {"MX", 0.17}, {"AR", 0.11}, {"DE", 0.09}, {"CO", 0.08}, {"US", 0.06}})
                countries.append(QVariantMap{{QStringLiteral("country"), QLatin1String(c)}, {QStringLiteral("share"), share},
                                             {QStringLiteral("sales"), qRound(share * 200 * scale)}});
        int sales = 0, earned = 0;
        for (const QVariant &v : std::as_const(money)) {
            const QVariantMap x = v.toMap();
            earned += x.value(QStringLiteral("earnings")).toInt();
            if (x.value(QStringLiteral("kind")).toString() != u"tip")
                sales += x.value(QStringLiteral("count")).toInt();
        }
        QVariantMap out = common;
        out.insert(QStringLiteral("days"), span);
        out.insert(QStringLiteral("kpis"), QVariantMap{{QStringLiteral("viewers"), viewers}, {QStringLiteral("hours"), qRound(viewers * f->runtime * 0.78 / 60)},
                                                       {QStringLiteral("finished"), f->finished < 0 ? QVariant() : QVariant(f->finished)},
                                                       {QStringLiteral("earnings"), earned}, {QStringLiteral("sales"), sales}});
        out.insert(QStringLiteral("retention"), retention);
        out.insert(QStringLiteral("drop"), f->viewers > 0 ? QVariant(QVariantMap{{QStringLiteral("minute"), dropAt}, {QStringLiteral("points"), 0.09}}) : QVariant());
        out.insert(QStringLiteral("money"), money);
        out.insert(QStringLiteral("funnel"), QVariantMap{{QStringLiteral("started"), viewers}, {QStringLiteral("half"), qRound(viewers * 0.84)},
                                                         {QStringLiteral("finished"), f->finished < 0 ? 0 : qRound(viewers * f->finished / 100.0)}});
        out.insert(QStringLiteral("countries"), countries);
        return out;
    }
    if (rest == u"/sales" && method == "GET") {
        QVariantMap out = common;
        out.insert(QStringLiteral("sales"), salesOf(id));
        out.insert(QStringLiteral("screeners"), QVariantList{});
        return out;
    }
    if (rest == u"/sales" && method == "PUT") {
        QVariantMap merged = salesOf(id);
        const QVariantMap changed = body.value(QStringLiteral("sales")).toMap();
        for (auto it = changed.begin(); it != changed.end(); ++it)
            merged.insert(it.key(), it.value());
        m_demoSales.insert(id, merged);
        return QVariantMap{{QStringLiteral("ok"), true}, {QStringLiteral("sales"), merged}};
    }
    if (rest.startsWith(QLatin1String("/screeners")))
        return QVariantMap{{QStringLiteral("ok"), true}};
    *error = tr("The add-on answered %1 (%2).").arg(404).arg(QStringLiteral("not_found"));
    return {};
}
