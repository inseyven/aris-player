// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "languages.h"

#include <QSet>

#include <QHash>
#include <QLocale>
#include <QRegularExpression>

namespace Languages {

namespace {

// lower case, no accents: "Español" → "espanol"
QString folded(const QString &s)
{
    QString d = s.trimmed().toLower().normalized(QString::NormalizationForm_D);
    QString out;
    out.reserve(d.size());
    for (const QChar c : std::as_const(d))
        if (c.category() != QChar::Mark_NonSpacing)
            out += c;
    return out;
}

struct Named {
    QLocale::Language language;
    const char *region;
};

// names that QLocale does not know: Spanish ones, and a few usual words
const QHash<QString, Named> &extraNames()
{
    static const QHash<QString, Named> names = {
        {QStringLiteral("espanol"), {QLocale::Spanish, ""}},
        {QStringLiteral("castellano"), {QLocale::Spanish, "ES"}},
        {QStringLiteral("castilian"), {QLocale::Spanish, "ES"}},
        {QStringLiteral("latino"), {QLocale::Spanish, "419"}},
        {QStringLiteral("latin american"), {QLocale::Spanish, "419"}},
        {QStringLiteral("latinoamericano"), {QLocale::Spanish, "419"}},
        {QStringLiteral("espanol latino"), {QLocale::Spanish, "419"}},
        {QStringLiteral("ingles"), {QLocale::English, ""}},
        {QStringLiteral("frances"), {QLocale::French, ""}},
        {QStringLiteral("aleman"), {QLocale::German, ""}},
        {QStringLiteral("italiano"), {QLocale::Italian, ""}},
        {QStringLiteral("portugues"), {QLocale::Portuguese, ""}},
        {QStringLiteral("brasileno"), {QLocale::Portuguese, "BR"}},
        {QStringLiteral("portugues brasileno"), {QLocale::Portuguese, "BR"}},
        {QStringLiteral("brazilian"), {QLocale::Portuguese, "BR"}},
        {QStringLiteral("brazilian portuguese"), {QLocale::Portuguese, "BR"}},
        {QStringLiteral("japones"), {QLocale::Japanese, ""}},
        {QStringLiteral("chino"), {QLocale::Chinese, ""}},
        {QStringLiteral("coreano"), {QLocale::Korean, ""}},
        {QStringLiteral("ruso"), {QLocale::Russian, ""}},
        {QStringLiteral("catalan"), {QLocale::Catalan, ""}},
        {QStringLiteral("valenciano"), {QLocale::Catalan, ""}},
        {QStringLiteral("euskera"), {QLocale::Basque, ""}},
        {QStringLiteral("vasco"), {QLocale::Basque, ""}},
        {QStringLiteral("gallego"), {QLocale::Galician, ""}},
        {QStringLiteral("arabe"), {QLocale::Arabic, ""}},
        {QStringLiteral("neerlandes"), {QLocale::Dutch, ""}},
        {QStringLiteral("holandes"), {QLocale::Dutch, ""}},
        {QStringLiteral("flemish"), {QLocale::Dutch, ""}},
        {QStringLiteral("sueco"), {QLocale::Swedish, ""}},
        {QStringLiteral("noruego"), {QLocale::NorwegianBokmal, ""}},
        {QStringLiteral("norwegian"), {QLocale::NorwegianBokmal, ""}},
        {QStringLiteral("danes"), {QLocale::Danish, ""}},
        {QStringLiteral("finlandes"), {QLocale::Finnish, ""}},
        {QStringLiteral("polaco"), {QLocale::Polish, ""}},
        {QStringLiteral("turco"), {QLocale::Turkish, ""}},
        {QStringLiteral("griego"), {QLocale::Greek, ""}},
        {QStringLiteral("hebreo"), {QLocale::Hebrew, ""}},
        {QStringLiteral("hindi"), {QLocale::Hindi, ""}},
        {QStringLiteral("checo"), {QLocale::Czech, ""}},
        {QStringLiteral("hungaro"), {QLocale::Hungarian, ""}},
        {QStringLiteral("rumano"), {QLocale::Romanian, ""}},
        {QStringLiteral("ucraniano"), {QLocale::Ukrainian, ""}},
        {QStringLiteral("tailandes"), {QLocale::Thai, ""}},
        {QStringLiteral("vietnamita"), {QLocale::Vietnamese, ""}},
        {QStringLiteral("indonesio"), {QLocale::Indonesian, ""}},
        {QStringLiteral("croata"), {QLocale::Croatian, ""}},
        {QStringLiteral("eslovaco"), {QLocale::Slovak, ""}},
        {QStringLiteral("malayo"), {QLocale::Malay, ""}},
        {QStringLiteral("persa"), {QLocale::Persian, ""}},
        {QStringLiteral("farsi"), {QLocale::Persian, ""}},
    };
    return names;
}

// every language's name, in English and in itself, folded
const QHash<QString, int> &localeNames()
{
    static const QHash<QString, int> names = [] {
        QHash<QString, int> h;
        for (int l = QLocale::Abkhazian; l <= QLocale::LastLanguage; ++l) {
            const auto lang = QLocale::Language(l);
            const QString english = folded(QLocale::languageToString(lang));
            if (!english.isEmpty() && !h.contains(english))
                h.insert(english, l);
        }
        for (int l = QLocale::Abkhazian; l <= QLocale::LastLanguage; ++l) {
            const QLocale locale{QLocale::Language(l)};
            if (locale.language() != QLocale::Language(l))
                continue;
            const QString native = folded(locale.nativeLanguageName());
            if (!native.isEmpty() && !h.contains(native))
                h.insert(native, l);
        }
        return h;
    }();
    return names;
}

int byCode(const QString &code)
{
    const QString c = code.toLower();
    // (OpenSubtitles' and some rips' own)
    if (c == u"pob")
        return QLocale::Portuguese;
    if (c == u"ze" || c == u"zht" || c == u"zhs" || c == u"chi" || c == u"zho")
        return QLocale::Chinese;
    if (c == u"nor" || c == u"no")
        return QLocale::NorwegianBokmal;
    if (c == u"und" || c == u"mul" || c == u"zxx" || c == u"mis")
        return QLocale::AnyLanguage;
    // (rips tag Latin American Spanish "lat": no film is dubbed into Latin)
    if (c == u"lat" || c == u"la")
        return QLocale::Spanish;
    if (c.size() != 2 && c.size() != 3)
        return QLocale::AnyLanguage;
    const QLocale::Language l = QLocale::codeToLanguage(c, QLocale::AnyLanguageCode);
    return l == QLocale::C ? int(QLocale::AnyLanguage) : int(l);
}

// "es-419", "pt_BR", "zh-Hant-HK": the region (a script is skipped)
QString regionOfTag(const QString &tag)
{
    const QStringList parts = tag.split(QRegularExpression(QStringLiteral("[-_]")), Qt::SkipEmptyParts);
    for (int i = 1; i < parts.size(); ++i) {
        const QString p = parts.at(i);
        if (p.size() == 2 || (p.size() == 3 && p.at(0).isDigit()))
            return p.toUpper();
    }
    if (tag.compare(QLatin1String("pob"), Qt::CaseInsensitive) == 0)
        return QStringLiteral("BR");
    if (tag.compare(QLatin1String("lat"), Qt::CaseInsensitive) == 0 || tag.compare(QLatin1String("la"), Qt::CaseInsensitive) == 0)
        return QStringLiteral("419");
    return {};
}

// the region a title speaks of ("Latin American", "Brazilian", "European"…)
QString regionOfTitle(const QString &title, int language)
{
    const QString t = folded(title);
    if (t.contains(QLatin1String("latin")) || t.contains(QLatin1String("latam")) || t.contains(QLatin1String("mexic")))
        return QStringLiteral("419");
    if (t.contains(QLatin1String("brazil")) || t.contains(QLatin1String("brasil")))
        return QStringLiteral("BR");
    if (t.contains(QLatin1String("canad")) || t.contains(QLatin1String("quebec")))
        return QStringLiteral("CA");
    if (t.contains(QLatin1String("castil")) || t.contains(QLatin1String("castellano")) || t.contains(QLatin1String("spain"))
        || t.contains(QLatin1String("espana")))
        return QStringLiteral("ES");
    if (t.contains(QLatin1String("europe")) || t.contains(QLatin1String("iberian"))) {
        if (language == QLocale::Spanish)
            return QStringLiteral("ES");
        if (language == QLocale::Portuguese)
            return QStringLiteral("PT");
        if (language == QLocale::French)
            return QStringLiteral("FR");
    }
    if (t.contains(QLatin1String("hong kong")) || t.contains(QLatin1String("cantonese")))
        return QStringLiteral("HK");
    if (t.contains(QLatin1String("taiwan")))
        return QStringLiteral("TW");
    return {};
}

} // namespace

int languageOf(const QString &input, QString *region)
{
    const QString raw = input.trimmed();
    if (raw.isEmpty())
        return QLocale::AnyLanguage;
    // a code, perhaps with its region
    const QString base = raw.section(QRegularExpression(QStringLiteral("[-_]")), 0, 0);
    if (base.size() <= 3 && !base.contains(QLatin1Char(' '))) {
        const int l = byCode(base);
        if (l != QLocale::AnyLanguage) {
            if (region)
                *region = regionOfTag(raw);
            return l;
        }
    }
    // a name
    const QString name = folded(raw).replace(QRegularExpression(QStringLiteral("[()]")), QString()).simplified();
    const auto extra = extraNames().constFind(name);
    if (extra != extraNames().constEnd()) {
        if (region)
            *region = QString::fromLatin1(extra->region);
        return extra->language;
    }
    const auto known = localeNames().constFind(name);
    if (known != localeNames().constEnd()) {
        if (region)
            region->clear();
        return *known;
    }
    // "Spanish (Spain)", "español de España", "Portuguese - Brazil"…: the
    // first word that is a language, and what the rest says of the region
    const QStringList words = name.split(QRegularExpression(QStringLiteral("[\\s,/·\\-]+")), Qt::SkipEmptyParts);
    for (const QString &w : words) {
        int l = QLocale::AnyLanguage;
        QString r;
        const auto e = extraNames().constFind(w);
        if (e != extraNames().constEnd()) {
            l = e->language;
            r = QString::fromLatin1(e->region);
        } else if (w.size() > 3) {
            l = localeNames().value(w, QLocale::AnyLanguage);
        }
        if (l != QLocale::AnyLanguage) {
            if (region)
                *region = r.isEmpty() ? regionOfTitle(name, l) : r;
            return l;
        }
    }
    return QLocale::AnyLanguage;
}

QList<Wanted> parse(const QString &text)
{
    QList<Wanted> out;
    for (const QString &part : text.split(QRegularExpression(QStringLiteral("[,;>\\n]+|\\s{2,}")), Qt::SkipEmptyParts)) {
        // "spa eng" (spaces only) is two; "Latin American" one
        QStringList pieces{part.trimmed()};
        int whole = languageOf(part);
        if (whole == QLocale::AnyLanguage)
            pieces = part.split(QLatin1Char(' '), Qt::SkipEmptyParts);
        for (const QString &piece : std::as_const(pieces)) {
            Wanted w;
            w.language = languageOf(piece, &w.region);
            if (w.language == QLocale::AnyLanguage)
                continue;
            bool dup = false;
            for (const Wanted &o : std::as_const(out))
                dup = dup || (o.language == w.language && (o.region.isEmpty() || o.region == w.region));
            if (!dup)
                out << w;
        }
    }
    return out;
}

QString mpvList(const QList<Wanted> &wanted)
{
    QStringList codes;
    for (const Wanted &w : wanted) {
        const auto l = QLocale::Language(w.language);
        const QString two = QLocale::languageToCode(l, QLocale::ISO639Part1);
        const QString three = QLocale::languageToCode(l, QLocale::ISO639Part2T);
        const QString bib = QLocale::languageToCode(l, QLocale::ISO639Part2B);
        for (const QString &c : {two.isEmpty() || w.region.isEmpty() ? QString() : two + QLatin1Char('-') + w.region, two, three, bib})
            if (!c.isEmpty() && !codes.contains(c))
                codes << c;
    }
    return codes.join(QLatin1Char(','));
}

QString describe(const QString &text)
{
    // (each in its own words: "Español (Latinoamérica)", "English", "Deutsch")
    static const QHash<int, QString> own = {
        {QLocale::Spanish, QStringLiteral("Español")}, {QLocale::English, QStringLiteral("English")},
        {QLocale::French, QStringLiteral("Français")}, {QLocale::German, QStringLiteral("Deutsch")},
        {QLocale::Italian, QStringLiteral("Italiano")}, {QLocale::Portuguese, QStringLiteral("Português")},
        {QLocale::Romanian, QStringLiteral("Română")}, {QLocale::Catalan, QStringLiteral("Català")},
        {QLocale::Japanese, QStringLiteral("日本語")}, {QLocale::Korean, QStringLiteral("한국어")},
        {QLocale::Chinese, QStringLiteral("中文")}, {QLocale::Russian, QStringLiteral("Русский")},
        {QLocale::Polish, QStringLiteral("Polski")}, {QLocale::Dutch, QStringLiteral("Nederlands")},
        {QLocale::Turkish, QStringLiteral("Türkçe")}, {QLocale::Arabic, QStringLiteral("العربية")},
        {QLocale::Hindi, QStringLiteral("हिन्दी")}, {QLocale::Galician, QStringLiteral("Galego")},
        {QLocale::Basque, QStringLiteral("Euskara")}};
    QStringList names;
    for (const Wanted &w : parse(text)) {
        QString name = own.value(w.language, QLocale::languageToString(QLocale::Language(w.language)));
        if (w.region == u"419")
            name += w.language == QLocale::Spanish ? QStringLiteral(" (Latinoamérica)") : QStringLiteral(" (Latin America)");
        else if (!w.region.isEmpty()) {
            const QLocale::Territory t = QLocale::codeToTerritory(w.region);
            const QLocale there(QLocale::Language(w.language), t);
            QString place = there.territory() == t ? there.nativeTerritoryName() : QString();
            if (place.isEmpty())
                place = t != QLocale::AnyTerritory ? QLocale::territoryToString(t) : w.region;
            name += QStringLiteral(" (%1)").arg(place);
        }
        names << name;
    }
    return names.join(QStringLiteral(" → "));
}

int rank(const QVariantMap &track, const QList<Wanted> &wanted)
{
    if (wanted.isEmpty())
        return -1;
    const QString tag = track.value(QStringLiteral("lang")).toString();
    const QString title = track.value(QStringLiteral("title")).toString();
    QString region;
    int language = languageOf(tag, &region);
    if (language == QLocale::AnyLanguage)
        language = languageOf(title, &region);   // only a title ("Spanish", "Español latino")
    if (language == QLocale::AnyLanguage)
        return -1;
    if (region.isEmpty())
        region = regionOfTitle(title, language);
    for (int i = 0; i < wanted.size(); ++i) {
        const Wanted &w = wanted.at(i);
        if (w.language != language)
            continue;
        // a region asked for: that one, or one that says none
        if (!w.region.isEmpty() && !region.isEmpty() && w.region != region)
            continue;
        return i;
    }
    return -1;
}

// the variety of a language taken as one's own: this computer's region's
// when it speaks it there; else, for Spanish, Castilian (Spain) — Latin
// American Spanish still counts as Spanish, after it — and for the others
// the language's home
static QString homeRegion(int language)
{
    const QLocale::Territory t = QLocale::system().territory();
    const QString here = QLocale::territoryToCode(t);
    if (language == QLocale::Spanish) {
        static const QSet<QString> latin = {QStringLiteral("MX"), QStringLiteral("AR"), QStringLiteral("CO"), QStringLiteral("CL"),
                                            QStringLiteral("PE"), QStringLiteral("VE"), QStringLiteral("EC"), QStringLiteral("GT"),
                                            QStringLiteral("CU"), QStringLiteral("BO"), QStringLiteral("DO"), QStringLiteral("HN"),
                                            QStringLiteral("PY"), QStringLiteral("SV"), QStringLiteral("NI"), QStringLiteral("CR"),
                                            QStringLiteral("PA"), QStringLiteral("UY"), QStringLiteral("PR")};
        return latin.contains(here) ? QStringLiteral("419") : QStringLiteral("ES");
    }
    const QList<QLocale> spoken = QLocale::matchingLocales(QLocale::Language(language), QLocale::AnyScript, t);
    if (!spoken.isEmpty())
        return here;
    switch (language) {
    case QLocale::Portuguese: return QStringLiteral("PT");
    case QLocale::French: return QStringLiteral("FR");
    default: return QString();
    }
}

// a region against the home one ("419" for any Latin American country)
static bool isHome(const QString &region, int language)
{
    const QString home = homeRegion(language);
    if (home.isEmpty() || region.isEmpty())
        return false;
    if (region == home)
        return true;
    return home == u"419" && language == QLocale::Spanish && region != u"ES";
}

int regionFit(const QVariantMap &track)
{
    QString region;
    const QString tag = track.value(QStringLiteral("lang")).toString();
    const int language = languageOf(tag, &region);
    if (region.isEmpty())
        region = regionOfTitle(track.value(QStringLiteral("title")).toString(), language);
    if (region.isEmpty())
        return 1;
    return isHome(region, language) ? 2 : 0;
}

namespace {

struct Tag { const char *word; int language; const char *region; };

// the words releases use (folded: lower case, no accents)
const QHash<QString, QPair<int, QString>> &releaseTags()
{
    static const QHash<QString, QPair<int, QString>> tags = [] {
        QHash<QString, QPair<int, QString>> t;
        const Tag list[] = {
            {"castellano", QLocale::Spanish, "ES"}, {"cast", QLocale::Spanish, "ES"}, {"espana", QLocale::Spanish, "ES"},
            {"spanish", QLocale::Spanish, ""}, {"espanol", QLocale::Spanish, ""}, {"esp", QLocale::Spanish, ""},
            {"spa", QLocale::Spanish, ""},
            {"latino", QLocale::Spanish, "419"}, {"lat", QLocale::Spanish, "419"}, {"latam", QLocale::Spanish, "419"},
            {"latinoamericano", QLocale::Spanish, "419"},
            {"english", QLocale::English, ""}, {"eng", QLocale::English, ""}, {"ingles", QLocale::English, ""},
            {"french", QLocale::French, ""}, {"francais", QLocale::French, ""}, {"fre", QLocale::French, ""},
            {"fra", QLocale::French, ""}, {"vff", QLocale::French, "FR"}, {"vf", QLocale::French, ""},
            {"vf2", QLocale::French, ""}, {"truefrench", QLocale::French, "FR"}, {"vfq", QLocale::French, "CA"},
            {"italian", QLocale::Italian, ""}, {"italiano", QLocale::Italian, ""}, {"ita", QLocale::Italian, ""},
            {"german", QLocale::German, ""}, {"deutsch", QLocale::German, ""}, {"ger", QLocale::German, ""},
            {"deu", QLocale::German, ""},
            {"portuguese", QLocale::Portuguese, ""}, {"portugues", QLocale::Portuguese, ""},
            {"dublado", QLocale::Portuguese, "BR"}, {"ptbr", QLocale::Portuguese, "BR"},
            {"russian", QLocale::Russian, ""}, {"rus", QLocale::Russian, ""},
            {"japanese", QLocale::Japanese, ""}, {"jap", QLocale::Japanese, ""}, {"jpn", QLocale::Japanese, ""},
            {"korean", QLocale::Korean, ""}, {"kor", QLocale::Korean, ""},
            {"chinese", QLocale::Chinese, ""}, {"mandarin", QLocale::Chinese, ""}, {"chi", QLocale::Chinese, ""},
            {"hindi", QLocale::Hindi, ""}, {"hin", QLocale::Hindi, ""},
            {"polish", QLocale::Polish, ""}, {"dutch", QLocale::Dutch, ""}, {"nld", QLocale::Dutch, ""},
            {"turkish", QLocale::Turkish, ""}, {"tur", QLocale::Turkish, ""}, {"arabic", QLocale::Arabic, ""},
            {"romanian", QLocale::Romanian, ""}, {"romana", QLocale::Romanian, ""}, {"rum", QLocale::Romanian, ""},
            {"ukrainian", QLocale::Ukrainian, ""}, {"ukr", QLocale::Ukrainian, ""},
            {"catala", QLocale::Catalan, ""}, {"catalan", QLocale::Catalan, ""},
        };
        for (const Tag &x : list)
            t.insert(QString::fromLatin1(x.word), {x.language, QString::fromLatin1(x.region)});
        return t;
    }();
    return tags;
}

// a flag's country: the language spoken there (the usual one for films)
QPair<int, QString> flagLanguage(const QString &country)
{
    static const QHash<QString, QPair<int, QString>> flags = {
        {QStringLiteral("ES"), {QLocale::Spanish, QStringLiteral("ES")}},
        {QStringLiteral("MX"), {QLocale::Spanish, QStringLiteral("419")}},
        {QStringLiteral("AR"), {QLocale::Spanish, QStringLiteral("419")}},
        {QStringLiteral("CO"), {QLocale::Spanish, QStringLiteral("419")}},
        {QStringLiteral("CL"), {QLocale::Spanish, QStringLiteral("419")}},
        {QStringLiteral("GB"), {QLocale::English, QString()}}, {QStringLiteral("US"), {QLocale::English, QString()}},
        {QStringLiteral("FR"), {QLocale::French, QStringLiteral("FR")}}, {QStringLiteral("IT"), {QLocale::Italian, QString()}},
        {QStringLiteral("DE"), {QLocale::German, QString()}}, {QStringLiteral("PT"), {QLocale::Portuguese, QStringLiteral("PT")}},
        {QStringLiteral("BR"), {QLocale::Portuguese, QStringLiteral("BR")}}, {QStringLiteral("RU"), {QLocale::Russian, QString()}},
        {QStringLiteral("JP"), {QLocale::Japanese, QString()}}, {QStringLiteral("KR"), {QLocale::Korean, QString()}},
        {QStringLiteral("CN"), {QLocale::Chinese, QString()}}, {QStringLiteral("IN"), {QLocale::Hindi, QString()}},
        {QStringLiteral("PL"), {QLocale::Polish, QString()}}, {QStringLiteral("NL"), {QLocale::Dutch, QString()}},
        {QStringLiteral("TR"), {QLocale::Turkish, QString()}}, {QStringLiteral("RO"), {QLocale::Romanian, QString()}},
        {QStringLiteral("UA"), {QLocale::Ukrainian, QString()}},
    };
    return flags.value(country, {QLocale::AnyLanguage, QString()});
}

QString foldWord(const QString &w)
{
    QString d = w.normalized(QString::NormalizationForm_D);
    QString out;
    for (const QChar c : d)
        if (c.category() != QChar::Mark_NonSpacing)
            out += c.toLower();
    return out;
}

} // namespace

namespace {

// a word that says "subtitles" (in the languages releases are named in)
bool subtitleWord(const QString &w)
{
    static const QSet<QString> words{
        QStringLiteral("sub"), QStringLiteral("subs"), QStringLiteral("subtitle"), QStringLiteral("subtitles"),
        QStringLiteral("subtitulo"), QStringLiteral("subtitulos"), QStringLiteral("subtitulado"), QStringLiteral("subtitulada"),
        QStringLiteral("subtitulados"), QStringLiteral("subbed"), QStringLiteral("softsub"), QStringLiteral("softsubs"),
        QStringLiteral("hardsub"), QStringLiteral("hardsubs"), QStringLiteral("legenda"), QStringLiteral("legendas"),
        QStringLiteral("legendado"), QStringLiteral("untertitel"), QStringLiteral("untertitelt"), QStringLiteral("sottotitoli"),
        QStringLiteral("sottotitolato"), QStringLiteral("ondertiteld"), QStringLiteral("napisy"), QStringLiteral("subtitrat"),
        QStringLiteral("subtitrare"), QStringLiteral("cc"), QStringLiteral("sdh"),
    };
    return words.contains(w);
}

// a word that holds a language and "subtitles" together ("esub", "engsub",
// "subesp", "spasubs", "msubs", "multisub"): the language (AnyLanguage for
// several), and whether it is one
bool subtitleCompound(const QString &w, QPair<int, QString> *language)
{
    static const QStringList ends{QStringLiteral("subs"), QStringLiteral("sub")};
    for (const QString &end : ends) {
        if (w.size() > end.size() && w.endsWith(end)) {
            const QString head = w.left(w.size() - end.size());
            if (head == u"e") {
                *language = {QLocale::English, QString()};
                return true;
            }
            if (head == u"m" || head == u"multi") {
                *language = {QLocale::AnyLanguage, QString()};
                return true;
            }
            const auto it = releaseTags().constFind(head);
            if (it != releaseTags().constEnd()) {
                *language = *it;
                return true;
            }
        }
    }
    for (const QString &start : ends) {
        if (w.size() > start.size() && w.startsWith(start)) {
            const auto it = releaseTags().constFind(w.mid(start.size()));
            if (it != releaseTags().constEnd()) {
                *language = *it;
                return true;
            }
        }
    }
    return false;
}

} // namespace

QList<Wanted> spokenIn(const QString &text, bool *multi, QList<Wanted> *subtitles)
{
    QList<Wanted> out, subs;
    if (multi)
        *multi = false;
    const auto add = [](QList<Wanted> &list, int language, const QString &region) {
        if (language == QLocale::AnyLanguage)
            return;
        // (Castilian and Latin American both: two)
        for (Wanted &o : list)
            if (o.language == language && (o.region == region || o.region.isEmpty() || region.isEmpty())) {
                if (o.region.isEmpty())
                    o.region = region;
                return;
            }
        list << Wanted{language, region};
    };

    // the text in order: words and flags (two regional indicator letters),
    // line by line. A language right after a word for subtitles ("SUB ITA",
    // "Subs: 🇪🇸 🇬🇧"), or right before one ("SPA SUB", "English subtitles"),
    // or in one word with it ("ESub", "SubESP") is the subtitles'; the rest
    // is what is heard.
    struct Item { QString word; QPair<int, QString> flag{QLocale::AnyLanguage, QString()}; bool isFlag = false; bool newline = false; };
    QList<Item> items;
    const QList<uint> code = text.toUcs4();
    QString word;
    const auto flush = [&] {
        if (!word.isEmpty())
            items << Item{foldWord(word)};
        word.clear();
    };
    for (int i = 0; i < code.size(); ++i) {
        const uint c = code.at(i);
        if (c >= 0x1F1E6 && c <= 0x1F1FF && i + 1 < code.size() && code.at(i + 1) >= 0x1F1E6 && code.at(i + 1) <= 0x1F1FF) {
            flush();
            const QString country = QString(QChar(char16_t('A' + (c - 0x1F1E6)))) + QChar(char16_t('A' + (code.at(i + 1) - 0x1F1E6)));
            Item f;
            f.isFlag = true;
            f.flag = flagLanguage(country);
            items << f;
            ++i;
            continue;
        }
        const QString ch = QString::fromUcs4(reinterpret_cast<const char32_t *>(&c), 1);
        if (ch.size() == 1 && (ch.at(0).isLetterOrNumber())) {
            word += ch;
            continue;
        }
        if (ch.size() == 2 && QChar::isLetterOrNumber(c)) {
            word += ch;
            continue;
        }
        flush();
        if (c == '\n')
            items << Item{QString(), {QLocale::AnyLanguage, QString()}, false, true};
    }
    flush();

    const auto languageOf = [](const Item &it, QPair<int, QString> *l) {
        if (it.isFlag) {
            *l = it.flag;
            return l->first != QLocale::AnyLanguage;
        }
        const auto found = releaseTags().constFind(it.word);
        if (found == releaseTags().constEnd())
            return false;
        *l = *found;
        return true;
    };
    bool inSubtitles = false;
    for (int i = 0; i < items.size(); ++i) {
        const Item &it = items.at(i);
        if (it.newline) {
            inSubtitles = false;
            continue;
        }
        if (!it.isFlag) {
            const QString &w = it.word;
            if (subtitleWord(w)) {
                inSubtitles = true;
                continue;
            }
            QPair<int, QString> compound;
            if (subtitleCompound(w, &compound)) {
                add(subs, compound.first, compound.second);
                inSubtitles = true;
                continue;
            }
            if (w.startsWith(QLatin1String("vost")) || w == u"vose" || w == u"vosi") {
                inSubtitles = false;
                continue;   // original sound, subtitles in that language
            }
            if (w == u"multi" || w == u"dual" || w == u"multiaudio" || w == u"dualaudio" || w == u"multilang") {
                // ("MULTi-SUBS": several subtitles, not several audios)
                const bool forSubtitles = i + 1 < items.size() && !items.at(i + 1).isFlag && subtitleWord(items.at(i + 1).word);
                if (multi && !forSubtitles)
                    *multi = true;
                inSubtitles = false;
                continue;
            }
        }
        QPair<int, QString> language;
        if (!languageOf(it, &language)) {
            // (words between: "Subs: Spanish, English" goes on through the
            // list; anything else ends it)
            if (!it.isFlag && it.word != u"and" && it.word != u"y" && it.word != u"e")
                inSubtitles = false;
            continue;
        }
        // the language right before a word for subtitles is theirs ("SPA ENG
        // SUBS": Spanish heard, English subtitles)
        const bool beforeSubtitles = i + 1 < items.size() && !items.at(i + 1).isFlag && !items.at(i + 1).newline
                                     && subtitleWord(items.at(i + 1).word);
        if (inSubtitles || beforeSubtitles)
            add(subs, language.first, language.second);
        else
            add(out, language.first, language.second);
    }
    if (subtitles)
        *subtitles = subs;
    return out;
}

int bestRank(const QList<Wanted> &found, const QList<Wanted> &wanted, int *fit)
{
    int best = -1, bestFit = 1;
    for (const Wanted &f : found) {
        for (int i = 0; i < wanted.size(); ++i) {
            const Wanted &w = wanted.at(i);
            if (w.language != f.language)
                continue;
            if (!w.region.isEmpty() && !f.region.isEmpty() && w.region != f.region)
                continue;
            const int regionFit = f.region.isEmpty() ? 1 : (isHome(f.region, f.language) || (!w.region.isEmpty() && w.region == f.region)) ? 2 : 0;
            if (best < 0 || i < best || (i == best && regionFit > bestFit)) {
                best = i;
                bestFit = regionFit;
            }
            break;
        }
    }
    if (fit)
        *fit = bestFit;
    return best;
}

QString shortName(const Wanted &language)
{
    if (language.language == QLocale::Spanish && language.region == u"419")
        return QStringLiteral("LAT");
    if (language.language == QLocale::Portuguese && language.region == u"BR")
        return QStringLiteral("PT-BR");
    const QString two = QLocale::languageToCode(QLocale::Language(language.language), QLocale::ISO639Part1);
    return two.toUpper();
}

} // namespace Languages
