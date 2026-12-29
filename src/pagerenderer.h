// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - aris.browser.render() for ARIS's own add-ons: a page of the web
// loaded out of sight (in Microsoft Edge's WebView2 on Windows, in WebKit on
// macOS), its scripts run,
// and only data given back to the add-on (its HTML, what the add-on's script
// in it returns, the addresses of the videos it asks for). Nothing of it is
// ever shown as ARIS's interface: what the add-on answers ARIS still draws.
//
// Each add-on has a browser profile of its own (its cookies are its own,
// none of the user's browser). Only the addresses its manifest lets it reach
// may be opened; nothing at home unless it may reach the home network; no
// downloads, no windows, no camera or the like, no protected video.
//
// A page that asks to check that a person is there is never answered by
// ARIS: it is shown for a moment in a sheet of ARIS's own, for the person to
// do it, and the sheet closes by itself once it is done.
#pragma once

#include <QJsonObject>
#include <QObject>
#include <QRect>
#include <QString>
#include <QUrl>

#include <functional>
#include <memory>
#include <vector>

class QWindow;

class PageRenderer : public QObject
{
    Q_OBJECT
    // a page waiting for the person (its site), for the sheet
    Q_PROPERTY(bool checking READ checking NOTIFY checkingChanged FINAL)
    Q_PROPERTY(QString checkingSite READ checkingSite NOTIFY checkingChanged FINAL)
    Q_PROPERTY(QString checkingAddon READ checkingAddon NOTIFY checkingChanged FINAL)

public:
    struct Request
    {
        QString addon;      // its id (its profile)
        QString addonName;  // for the sheet
        QUrl url;
        QString waitFor;    // a CSS selector, "load" or "idle"
        QString script;     // a function's source, run in the page once it is ready
        QString challenge;  // (optional) a selector that means "the check is showing"
        bool captureMedia = false;
        int timeoutMs = 20000; // (at most 25 s)
        bool localNetwork = false;
        // where its page may go (the add-on's own rules); what is at home
        std::function<bool(const QUrl &, QString *why)> mayGo;
        std::function<bool(const QString &host)> isHome;
        // the check shown to the person, or put away (to hold its deadlines)
        std::function<void(bool waiting)> waiting;
    };
    // the result ({url, status, html, result, media: [{url, type, mime, headers}]}), or why not
    using Done = std::function<void(const QJsonObject &result, const QString &error)>;

    explicit PageRenderer(QObject *parent = nullptr);
    ~PageRenderer() override;
    static PageRenderer *instance();

    // why it cannot render here ("" when it can)
    static QString unavailable();

    // (GUI thread)
    void render(const Request &request, const Done &done);

    bool checking() const;
    QString checkingSite() const;
    QString checkingAddon() const;
    // where the sheet leaves room for the page (in the window's coordinates)
    Q_INVOKABLE void placeCheck(QWindow *window, qreal x, qreal y, qreal width, qreal height);
    // the person gave up
    Q_INVOKABLE void cancelCheck();

signals:
    void checkingChanged();

private:
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
    struct Job;
    struct Engine;
    friend struct Job;
    void start(Job *job);
    void next();
    void finish(Job *job, const QJsonObject &result, const QString &error);
    void tick(Job *job);
    void collect(Job *job);
    void showCheck(Job *job);
    void hideCheck(Job *job);
    Engine *m_engine = nullptr;
    std::vector<std::shared_ptr<Job>> m_queue;
    std::vector<std::shared_ptr<Job>> m_running;
    Job *m_check = nullptr;
#endif
};
