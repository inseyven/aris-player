// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - videos kept on other websites, played inside ARIS instead of in
// the browser:
//  · MEGA links (a file, or a folder and its videos): read here part by
//    part as mpv asks for it, and decrypted with the key the link carries
//    (nothing goes anywhere but to MEGA)
//  · the pages yt-dlp knows (video sites, YouTube): a helper that is not
//    part of ARIS, downloaded once from its official releases when wanted
//    and kept up to date, each file checked against the release's own
//    SHA-256; with Deno, which yt-dlp needs for YouTube. One already on the
//    computer is used as it is.
#pragma once

#include <QHash>
#include <QObject>
#include <QVariantMap>
#include <QString>
#include <QStringList>

#include <atomic>
#include <cstdint>
#include <functional>
#include <memory>

class Hosts : public QObject
{
    Q_OBJECT
    // absent, installing, ready (ARIS's own), system (one found on the computer), failed
    Q_PROPERTY(QString helperState READ helperState NOTIFY helperChanged FINAL)
    Q_PROPERTY(bool helperReady READ helperReady NOTIFY helperChanged FINAL)
    Q_PROPERTY(double helperProgress READ helperProgress NOTIFY helperProgressChanged FINAL)
    Q_PROPERTY(QString helperError READ helperError NOTIFY helperChanged FINAL)
    // yt-dlp's version (the date of its release), once known
    Q_PROPERTY(QString helperVersion READ helperVersion NOTIFY helperChanged FINAL)
    // with Deno (YouTube's videos)
    Q_PROPERTY(bool helperYouTube READ helperYouTube NOTIFY helperChanged FINAL)
    // the download, in MB (for the button that starts it)
    Q_PROPERTY(int helperMegabytes READ helperMegabytes CONSTANT FINAL)
    Q_PROPERTY(bool megaSupported READ megaSupported CONSTANT FINAL)

public:
    // what mpv is given for a MEGA file: aris-mega://<id>/<name>
    static constexpr const char *kMegaProtocol = "aris-mega";

    explicit Hosts(QObject *parent = nullptr);
    ~Hosts() override;

    static Hosts *instance();

    QString helperState() const { return m_state; }
    bool helperReady() const { return m_state == QLatin1String("ready") || m_state == QLatin1String("system"); }
    double helperProgress() const { return m_progress; }
    QString helperError() const { return m_error; }
    QString helperVersion() const { return m_version; }
    bool helperYouTube() const { return helperReady() && !m_deno.isEmpty(); }
    int helperMegabytes() const;
    bool megaSupported() const;

    // (ready) where they are, for mpv (empty: not there)
    QString ytdlPath() const { return helperReady() ? m_ytdl : QString(); }
    QString denoPath() const { return helperReady() ? m_deno : QString(); }

    Q_INVOKABLE void installHelper();
    Q_INVOKABLE void cancelHelper();
    // removes ARIS's own copy (Settings: the space back)
    Q_INVOKABLE void removeHelper();

    // a link to a file or a folder on MEGA
    Q_INVOKABLE static bool isMega(const QString &url);
    // a web page (not a video file, a playlist or a stream): what yt-dlp is for
    Q_INVOKABLE static bool isWebPage(const QString &url);
    // a shop's or a streaming service's page (protected, or only theirs to
    // play): never tried here
    Q_INVOKABLE static bool isStorefront(const QString &url);
    // a link to play that may be a website's page (a trailer, one pasted):
    // played, or yt-dlp offered for it first (the window answers pageWanted)
    Q_INVOKABLE void openPage(const QString &url) { emit pageWanted(url); }

    // a list of videos on YouTube (not one only its account sees; a mix, as
    // it is when it is read): its address, "" when not
    Q_INVOKABLE static QString listAddress(const QString &url);
    // a list to be kept as one of ARIS's (the window answers listWanted)
    Q_INVOKABLE void openList(const QString &url) { emit listWanted(url); }
    // what it holds, by yt-dlp: the names and the addresses, no video.
    // listRead with { title, by, source, items: [{ url, title, by, duration, art }] }, or why not
    Q_INVOKABLE int readList(const QString &url);
    // a mix is made for each person: read without their account, it is
    // another one. Theirs, from its page copied in their browser (all of it:
    // Ctrl+A, Ctrl+C): how many videos of it the clipboard has, and its
    // reading (their names asked of YouTube; listRead, as above)
    Q_INVOKABLE static bool isMix(const QString &url);
    Q_INVOKABLE static int copiedCount(const QString &url);
    Q_INVOKABLE int readCopied(const QString &url);

    // a web page's video, by yt-dlp: its answer (JSON), or why not, in words.
    // "all": the next one would fare the same (no connection, the site turns
    // ARIS down). Kept for a while: asked before it is needed, it is there
    using PageRead = std::function<void(const QByteArray &json, const QString &why, bool all)>;
    void readPage(const QString &url, const QString &format, const QString &who, PageRead done);
    // (who asked does not wait any more)
    void leavePage(const QString &who);
    // (its addresses did not work: asked afresh the next time)
    void forgetPage(const QString &url);
    // text without the addresses in it (a site's own carry the user's IP)
    static QString withoutAddresses(const QString &text);

    // MEGA: what is in the link, asked of MEGA. The videos (and music) in
    // it as what mpv opens, with their names; or why not, in words.
    using Resolved = std::function<void(const QStringList &urls, const QStringList &names, const QString &error)>;
    void resolveMega(const QString &link, QObject *context, Resolved done);

    // mpv's side (its stream callbacks, on its threads)
    struct Stream;
    static std::shared_ptr<Stream> openStream(const QString &uri);
    static int64_t read(Stream *stream, char *buffer, uint64_t bytes);
    static int64_t seek(Stream *stream, int64_t offset);
    static int64_t size(Stream *stream);
    static void cancel(Stream *stream);
    static void close(Stream *stream);

signals:
    void helperChanged();
    void helperProgressChanged();
    void pageWanted(const QString &url);
    void listWanted(const QString &url);
    void listRead(int request, const QVariantMap &list, const QString &error);

private:
    QString root() const;
    void findHelper();
    void setState(const QString &state, const QString &error = QString());
    void checkForUpdate();

    std::shared_ptr<std::atomic<bool>> m_cancel;
    QString m_state;
    QString m_error;
    QString m_version;
    QString m_ytdl;
    QString m_deno;
    struct Page;
    void startPage(const std::shared_ptr<Page> &page);
    void pageDone(const std::shared_ptr<Page> &page, const QByteArray &json, const QString &why, bool all);
    QHash<QString, std::shared_ptr<Page>> m_pages; // by address and format
    double m_progress = 0;
    int m_listRequest = 0;
};
