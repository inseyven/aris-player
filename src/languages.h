// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// The languages the user wants first (Settings › Playback and Subtitles),
// read the way they are written: codes ("spa", "es", "es-419", "pt-BR"),
// names in English or in the language itself ("Spanish", "Español"), and the
// usual Spanish names ("inglés", "castellano", "latino"). And how a track
// (its language tag, or only its title) matches them.
#pragma once

#include <QList>
#include <QString>
#include <QStringList>
#include <QVariantMap>

namespace Languages {

struct Wanted {
    int language = 0;   // QLocale::Language
    QString region;     // "" any; "419", "ES", "BR"…
};

// AnyLanguage (0) when it is not a language
int languageOf(const QString &codeOrName, QString *region = nullptr);
// the list in its order, without repeats
QList<Wanted> parse(const QString &text);
// for mpv's alang/slang: each one's codes ("es,spa,en,eng")
QString mpvList(const QList<Wanted> &wanted);
// "Spanish, English": what was understood ("" when nothing was)
QString describe(const QString &text);
// where the track stands in the list (0 the first), -1 not in it
int rank(const QVariantMap &track, const QList<Wanted> &wanted);
// among a language's tracks: 2 this computer's region (Spain: Castilian),
// 1 none said, 0 another (Latin American)
int regionFit(const QVariantMap &track);

// the spoken languages a release says it has, in its name or an add-on's
// description: names ("Castellano", "Latino", "English"), the usual tags
// (ESP, SPA, LAT, ENG, ITA, VFF, TRUEFRENCH, DUBLADO…) and flags (🇪🇸 🇬🇧);
// `multi`: it says MULTI or DUAL (more than one, maybe unnamed). Subtitles
// ("VOSTFR", "Sub ITA") do not count.
// the languages a source's name says are heard; `subtitles`: the ones it
// says are its subtitles' (not counted as heard)
QList<Wanted> spokenIn(const QString &text, bool *multi = nullptr, QList<Wanted> *subtitles = nullptr);
// where the best of them stands in the wanted list (0 the first), -1 none;
// `regionFit` as above for that one (2 this computer's region, 1 none said, 0 another)
int bestRank(const QList<Wanted> &found, const QList<Wanted> &wanted, int *regionFit = nullptr);
// "ES", "LAT", "EN"… for a chip
QString shortName(const Wanted &language);

} // namespace Languages
