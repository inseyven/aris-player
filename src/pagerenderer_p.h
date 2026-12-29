// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: aris.browser.render(), what its two engines share (WebView2 on
// Windows, WebKit on macOS)
#pragma once

#include <QJsonArray>
#include <QJsonDocument>
#include <QString>
#include <QStringList>
#include <QUrl>

class PageRenderer;

namespace pages {

void setInstance(PageRenderer *renderer);

constexpr int kAtOnce = 2;              // pages loading at the same time
constexpr qint64 kHtmlLimit = 4 * 1024 * 1024;
constexpr int kMediaLimit = 40;
constexpr qint64 kCheckMs = 3 * 60 * 1000; // the person's time for a check
constexpr qint64 kCheckAfterMs = 5000;   // a check that may pass by itself first

// a JS string literal of `s`
inline QString literal(const QString &s)
{
    return QString::fromUtf8(QJsonDocument(QJsonArray{s}).toJson(QJsonDocument::Compact)).mid(1).chopped(1);
}

// what a response is, as a video's or a song's ("" when it is not one: a
// piece of one, a page, a picture)
inline QString mediaType(const QString &url, const QString &mime)
{
    const QString path = QUrl(url).path().toLower();
    const QString m = mime.section(QLatin1Char(';'), 0, 0).trimmed().toLower();
    if (m == u"application/vnd.apple.mpegurl" || m == u"application/x-mpegurl" || m == u"audio/mpegurl" || path.endsWith(QLatin1String(".m3u8")))
        return QStringLiteral("hls");
    if (m == u"application/dash+xml" || path.endsWith(QLatin1String(".mpd")))
        return QStringLiteral("dash");
    // (a piece of a stream: not the stream)
    if (m == u"video/mp2t" || m == u"video/iso.segment" || path.endsWith(QLatin1String(".ts")) || path.endsWith(QLatin1String(".m4s")))
        return {};
    static const QStringList files{QStringLiteral(".mp4"), QStringLiteral(".m4v"), QStringLiteral(".webm"), QStringLiteral(".mkv"),
                                   QStringLiteral(".mov"), QStringLiteral(".mp3"), QStringLiteral(".m4a"), QStringLiteral(".aac"),
                                   QStringLiteral(".ogg"), QStringLiteral(".opus"), QStringLiteral(".flac")};
    for (const QString &f : files)
        if (path.endsWith(f))
            return QStringLiteral("file");
    if (m.startsWith(QLatin1String("video/")) || m.startsWith(QLatin1String("audio/")))
        return QStringLiteral("file");
    return {};
}

// asked of the page every quarter of a second: {ready, check} (or {bad})
inline QString lookScript(const QString &waitFor, const QString &challenge)
{
    // (what a check of the usual kinds shows, and the add-on's own idea of one)
    return QStringLiteral(
        "(function(){var sel=%1,own=%2,check=false,ready=false;"
        "var known=['#challenge-form','#challenge-running','#cf-challenge-running','.cf-turnstile',"
        "'iframe[src*=\"challenges.cloudflare.com\"]','iframe[src*=\"hcaptcha.com\"]','iframe[src*=\"/recaptcha/\"]',"
        "'.g-recaptcha','.h-captcha','#ddg-captcha'];if(own)known.push(own);"
        "for(var i=0;i<known.length&&!check;i++){try{check=!!document.querySelector(known[i])}catch(e){}}"
        "if(!check)check=/^(just a moment|un momento|attention required|checking your browser|ddos-guard|verify you are human|one more step)/i.test(document.title||'');"
        "if(sel==='load'||sel==='idle')ready=document.readyState==='complete';"
        "else{try{ready=document.readyState!=='loading'&&!!document.querySelector(sel)}catch(e){return{bad:true}}}"
        "return{ready:ready,check:check};})()")
                               .arg(literal(waitFor), literal(challenge));
}

} // namespace pages
