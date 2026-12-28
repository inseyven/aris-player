// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "http.h"

#include <QCoreApplication>
#include <QDebug>
#include <QElapsedTimer>
#include <QUrl>
#include <QPointer>
#include <QThreadPool>

#ifdef Q_OS_WIN
#include <windows.h>
#include <winhttp.h>
#include <algorithm>
#include <vector>
#else
#include <QEventLoop>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#endif

namespace Http {

namespace {
LocalHandler &localHandler()
{
    static LocalHandler handler;
    return handler;
}
AsyncLocalHandler &asyncLocalHandler()
{
    static AsyncLocalHandler handler;
    return handler;
}
// the handler's answer, a moment later on the GUI thread (as from the network)
bool answerLocally(const QString &url, QObject *context, const Done &done)
{
    if (const AsyncLocalHandler &later = asyncLocalHandler()) {
        QPointer<QObject> guard(context);
        const bool mine = later(url, [guard, done](int status, const QByteArray &body) {
            QMetaObject::invokeMethod(QCoreApplication::instance(), [guard, done, status, body] {
                if (guard)
                    done(status, body, status == 200 ? QString() : QString(LocalAddonError));
            }, Qt::QueuedConnection);
        });
        if (mine)
            return true;
    }
    const LocalHandler &handler = localHandler();
    int status = 0;
    QByteArray body;
    if (!handler || !handler(url, &status, &body))
        return false;
    QPointer<QObject> guard(context);
    QMetaObject::invokeMethod(QCoreApplication::instance(), [guard, done, status, body] {
        if (guard)
            done(status, body, status == 200 ? QString() : QStringLiteral("not found"));
    }, Qt::QueuedConnection);
    return true;
}
} // namespace

void setLocalHandler(LocalHandler handler)
{
    localHandler() = std::move(handler);
}

void setAsyncLocalHandler(AsyncLocalHandler handler)
{
    asyncLocalHandler() = std::move(handler);
}

// the headers without the asking-for-manual-redirects mark (and whether it was there)
static QStringList withoutMark(const QStringList &headers, bool *manual)
{
    *manual = headers.contains(ManualRedirects);
    if (!*manual)
        return headers;
    QStringList out = headers;
    out.removeAll(ManualRedirects);
    return out;
}

#ifdef Q_OS_WIN
namespace {
struct Handle
{
    HINTERNET h = nullptr;
    ~Handle() { if (h) WinHttpCloseHandle(h); }
};

QThreadPool *pool(Lane lane)
{
    // a few at once: add-ons answer in parallel, slow ones do not hold the
    // rest; pictures in a pool of their own
    static QThreadPool *normal = [] {
        auto *tp = new QThreadPool(QCoreApplication::instance());
        tp->setMaxThreadCount(8);
        tp->setExpiryTimeout(30000);
        return tp;
    }();
    static QThreadPool *pictures = [] {
        auto *tp = new QThreadPool(QCoreApplication::instance());
        tp->setMaxThreadCount(6);
        tp->setExpiryTimeout(30000);
        return tp;
    }();
    return lane == Lane::Pictures ? pictures : normal;
}

// One session for every request, so that WinHTTP keeps the connections to
// a server (an add-on's catalogs, its posters: one handshake, not one each)
// and works out the proxy once. A new session per request paid, on some
// networks, seconds each time: the proxy's discovery (WPAD) and a fresh
// TLS handshake.
HINTERNET session()
{
    static HINTERNET s = [] {
        const std::wstring agent = (QCoreApplication::applicationName() + QLatin1Char('/')
                                    + QCoreApplication::applicationVersion()).toStdWString();
        // the proxy as the user set it: one written in (named), or a script
        // (automatic); "Automatically detect settings" alone (Windows' own
        // default) is not followed, its search is what took so long
        WINHTTP_CURRENT_USER_IE_PROXY_CONFIG ie{};
        std::wstring proxy, bypass;
        bool script = false;
        if (WinHttpGetIEProxyConfigForCurrentUser(&ie)) {
            if (ie.lpszProxy)
                proxy = ie.lpszProxy;
            if (ie.lpszProxyBypass)
                bypass = ie.lpszProxyBypass;
            script = ie.lpszAutoConfigUrl && *ie.lpszAutoConfigUrl;
            if (ie.lpszProxy) GlobalFree(ie.lpszProxy);
            if (ie.lpszProxyBypass) GlobalFree(ie.lpszProxyBypass);
            if (ie.lpszAutoConfigUrl) GlobalFree(ie.lpszAutoConfigUrl);
        }
        HINTERNET h = nullptr;
        if (!proxy.empty())
            h = WinHttpOpen(agent.c_str(), WINHTTP_ACCESS_TYPE_NAMED_PROXY, proxy.c_str(),
                            bypass.empty() ? WINHTTP_NO_PROXY_BYPASS : bypass.c_str(), 0);
        else if (script)
            h = WinHttpOpen(agent.c_str(), WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
        if (!h)
            h = WinHttpOpen(agent.c_str(), WINHTTP_ACCESS_TYPE_NO_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
        if (!h)
            return h;
        DWORD protocols = WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2;
#ifdef WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_3
        protocols |= WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_3;
#endif
        WinHttpSetOption(h, WINHTTP_OPTION_SECURE_PROTOCOLS, &protocols, sizeof(protocols));
        // (each one where Windows has it; older ones just say no)
        // gzip answers: an add-on's catalog is a tenth of its size
        DWORD decompress = 0x1 | 0x2; // WINHTTP_DECOMPRESSION_FLAG_GZIP | _DEFLATE
        WinHttpSetOption(h, 118 /* WINHTTP_OPTION_DECOMPRESSION */, &decompress, sizeof(decompress));
        // HTTP/2: many requests to one server over one connection
        DWORD http2 = 0x1; // WINHTTP_PROTOCOL_FLAG_HTTP2
        WinHttpSetOption(h, 133 /* WINHTTP_OPTION_ENABLE_HTTP_PROTOCOL */, &http2, sizeof(http2));
        // a network whose IPv6 goes nowhere: IPv4 straight away, not after
        // the IPv6 connection gives up (Windows 11)
        DWORD fallback = TRUE;
        WinHttpSetOption(h, 140 /* WINHTTP_OPTION_IPV6_FAST_FALLBACK */, &fallback, sizeof(fallback));
        DWORD perServer = 8;
        WinHttpSetOption(h, WINHTTP_OPTION_MAX_CONNS_PER_SERVER, &perServer, sizeof(perServer));
        return h;
    }();
    return s;
}
} // namespace

int fetch(const QString &url, const QStringList &asked,
          const std::function<bool(const char *, qint64, qint64)> &sink, QString *error, int timeoutMs,
          const QByteArray &method, const QByteArray &body,
          const std::function<bool(int status, const QByteArray &headers)> &head)
{
    bool manual = false;
    const QStringList headers = withoutMark(asked, &manual);
    HINTERNET shared = session();
    if (!shared) {
        *error = QStringLiteral("WinHttpOpen %1").arg(GetLastError());
        return 0;
    }

    const std::wstring wurl = url.toStdWString();
    wchar_t host[256] = {}, path[8192] = {}, extra[8192] = {};
    URL_COMPONENTS uc{};
    uc.dwStructSize = sizeof(uc);
    uc.lpszHostName = host;
    uc.dwHostNameLength = DWORD(std::size(host));
    uc.lpszUrlPath = path;
    uc.dwUrlPathLength = DWORD(std::size(path));
    uc.lpszExtraInfo = extra;
    uc.dwExtraInfoLength = DWORD(std::size(extra));
    if (!WinHttpCrackUrl(wurl.c_str(), 0, 0, &uc)) {
        *error = QStringLiteral("bad address");
        return 0;
    }
    const std::wstring object = std::wstring(path) + extra;

    Handle connection;
    connection.h = WinHttpConnect(shared, host, uc.nPort, 0);
    Handle request;
    if (connection.h)
        request.h = WinHttpOpenRequest(connection.h, QString::fromLatin1(method).toStdWString().c_str(), object.c_str(), nullptr, WINHTTP_NO_REFERER,
                                       WINHTTP_DEFAULT_ACCEPT_TYPES, uc.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0);
    if (!request.h) {
        *error = QStringLiteral("connection %1").arg(GetLastError());
        return 0;
    }
    // (an address that does not answer gives way to the next one soon: a
    // dead IPv6 route does not hold the request for the whole timeout)
    WinHttpSetTimeouts(request.h, timeoutMs, std::min(timeoutMs, 6000), timeoutMs, timeoutMs);
    if (manual) {
        DWORD never = WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
        WinHttpSetOption(request.h, WINHTTP_OPTION_REDIRECT_POLICY, &never, sizeof(never));
    }
    if (!headers.isEmpty()) {
        const std::wstring all = (headers.join(QStringLiteral("\r\n")) + QStringLiteral("\r\n")).toStdWString();
        WinHttpAddRequestHeaders(request.h, all.c_str(), DWORD(-1), WINHTTP_ADDREQ_FLAG_ADD | WINHTTP_ADDREQ_FLAG_REPLACE);
    }
    if (!WinHttpSendRequest(request.h, WINHTTP_NO_ADDITIONAL_HEADERS, 0,
                            body.isEmpty() ? WINHTTP_NO_REQUEST_DATA : const_cast<char *>(body.constData()),
                            DWORD(body.size()), DWORD(body.size()), 0)
        || !WinHttpReceiveResponse(request.h, nullptr)) {
        const DWORD e = GetLastError();
        *error = e == ERROR_WINHTTP_TIMEOUT ? QStringLiteral("no answer in time")
               : e == ERROR_WINHTTP_NAME_NOT_RESOLVED ? QStringLiteral("unknown server")
               : e == ERROR_WINHTTP_CANNOT_CONNECT ? QStringLiteral("cannot connect")
               : QStringLiteral("no answer (%1)").arg(e);
        return 0;
    }
    DWORD status = 0, size = sizeof(status);
    WinHttpQueryHeaders(request.h, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX,
                        &status, &size, WINHTTP_NO_HEADER_INDEX);
    if (manual && status >= 300 && status < 400) {
        wchar_t location[4096] = {};
        DWORD locationSize = sizeof(location);
        if (WinHttpQueryHeaders(request.h, WINHTTP_QUERY_LOCATION, WINHTTP_HEADER_NAME_BY_INDEX, location, &locationSize,
                                WINHTTP_NO_HEADER_INDEX))
            *error = QStringLiteral("location:") + QUrl(url).resolved(QUrl(QString::fromWCharArray(location))).toString();
        return int(status);
    }
    if (head) {
        DWORD rawSize = 0;
        WinHttpQueryHeaders(request.h, WINHTTP_QUERY_RAW_HEADERS_CRLF, WINHTTP_HEADER_NAME_BY_INDEX, WINHTTP_NO_OUTPUT_BUFFER,
                            &rawSize, WINHTTP_NO_HEADER_INDEX);
        std::wstring raw(rawSize / sizeof(wchar_t) + 1, L'\0');
        if (rawSize > 0)
            WinHttpQueryHeaders(request.h, WINHTTP_QUERY_RAW_HEADERS_CRLF, WINHTTP_HEADER_NAME_BY_INDEX, raw.data(), &rawSize,
                                WINHTTP_NO_HEADER_INDEX);
        if (!head(int(status), QString::fromWCharArray(raw.c_str()).toUtf8())) {
            *error = QStringLiteral("cancelled");
            return 0;
        }
    }
    qint64 total = -1;
    wchar_t length[32] = {};
    DWORD lengthSize = sizeof(length);
    if (WinHttpQueryHeaders(request.h, WINHTTP_QUERY_CONTENT_LENGTH, WINHTTP_HEADER_NAME_BY_INDEX, length, &lengthSize,
                            WINHTTP_NO_HEADER_INDEX))
        total = QString::fromWCharArray(length).toLongLong();

    std::vector<char> buffer(256 * 1024);
    for (;;) {
        DWORD available = 0;
        if (!WinHttpQueryDataAvailable(request.h, &available)) {
            *error = QStringLiteral("interrupted (%1)").arg(GetLastError());
            return 0;
        }
        if (available == 0)
            break;
        while (available > 0) {
            DWORD read = 0;
            const DWORD want = std::min<DWORD>(available, DWORD(buffer.size()));
            if (!WinHttpReadData(request.h, buffer.data(), want, &read) || read == 0) {
                *error = QStringLiteral("interrupted (%1)").arg(GetLastError());
                return 0;
            }
            if (!sink(buffer.data(), read, total)) {
                *error = QStringLiteral("cancelled");
                return 0;
            }
            available -= read;
        }
    }
    return int(status);
}

void get(const QString &url, const QStringList &headers, QObject *context, Done done, qint64 limit, int timeoutMs, Lane lane)
{
    send(QByteArrayLiteral("GET"), url, headers, QByteArray(), context, std::move(done), limit, timeoutMs, lane);
}

void send(const QByteArray &method, const QString &url, const QStringList &headers, const QByteArray &requestBody,
          QObject *context, Done done, qint64 limit, int timeoutMs, Lane lane)
{
    if (answerLocally(url, context, done))
        return;
    QPointer<QObject> guard(context);
    pool(lane)->start([method, url, headers, requestBody, guard, done = std::move(done), limit, timeoutMs] {
        QByteArray body;
        QString error;
        bool tooBig = false;
        QElapsedTimer took;
        took.start();
        int status = fetch(url, headers, [&](const char *data, qint64 n, qint64) {
            if (body.size() + n > limit) {
                tooBig = true;
                return false;
            }
            body.append(data, n);
            return true;
        }, &error, timeoutMs, method, requestBody);
        if (tooBig) {
            status = 0;
            error = QStringLiteral("answer too large");
        }
        // (a slow network shows in the log: which server, how long)
        if (took.elapsed() > 4000)
            qInfo().noquote() << "http: slow" << QUrl(url).host() << took.elapsed() << "ms" << status << error;
        QObject *target = guard ? guard.data() : nullptr;
        if (!target)
            return;
        QMetaObject::invokeMethod(target, [done, status, body, error] { done(status, body, error); }, Qt::QueuedConnection);
    });
}

#else

namespace {
QNetworkAccessManager *manager()
{
    static QNetworkAccessManager *m = [] {
        auto *nam = new QNetworkAccessManager(QCoreApplication::instance());
        nam->setRedirectPolicy(QNetworkRequest::NoLessSafeRedirectPolicy);
        return nam;
    }();
    return m;
}
} // namespace

void get(const QString &url, const QStringList &headers, QObject *context, Done done, qint64 limit, int timeoutMs, Lane lane)
{
    send(QByteArrayLiteral("GET"), url, headers, QByteArray(), context, std::move(done), limit, timeoutMs, lane);
}

namespace {
void sendHop(const QByteArray &method, const QString &url, const QStringList &asked, const QByteArray &body,
             QObject *context, Done done, qint64 limit, int timeoutMs, int hops);
}

void send(const QByteArray &method, const QString &url, const QStringList &asked, const QByteArray &body,
          QObject *context, Done done, qint64 limit, int timeoutMs, Lane)
{
    sendHop(method, url, asked, body, context, std::move(done), limit, timeoutMs, 0);
}

namespace {
// (redirects followed here, not by Qt: some of its builds hand a 307 back as
// the answer; never from https down to http, five at most)
void sendHop(const QByteArray &method, const QString &url, const QStringList &asked, const QByteArray &body,
             QObject *context, Done done, qint64 limit, int timeoutMs, int hops)
{
    if (answerLocally(url, context, done))
        return;
    bool manual = false;
    const QStringList headers = withoutMark(asked, &manual);
    QNetworkRequest request{QUrl(url)};
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    request.setHeader(QNetworkRequest::UserAgentHeader,
                      QCoreApplication::applicationName() + QLatin1Char('/') + QCoreApplication::applicationVersion());
    request.setTransferTimeout(timeoutMs);
    for (const QString &h : headers) {
        const int colon = h.indexOf(QLatin1Char(':'));
        if (colon > 0)
            request.setRawHeader(h.left(colon).trimmed().toUtf8(), h.mid(colon + 1).trimmed().toUtf8());
    }
    QNetworkReply *reply = method == "GET" ? manager()->get(request) : manager()->sendCustomRequest(request, method, body);
    QPointer<QObject> guard(context);
    QObject::connect(reply, &QNetworkReply::downloadProgress, reply, [reply, limit](qint64 received, qint64) {
        if (received > limit)
            reply->abort();
    });
    QObject::connect(reply, &QNetworkReply::finished, reply,
                     [reply, guard, done, limit, manual, method, asked, sent = body, timeoutMs, hops] {
        reply->deleteLater();
        if (!guard)
            return;
        const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        const QByteArray body = reply->readAll();
        if (body.size() > limit) {
            done(0, {}, QStringLiteral("answer too large"));
            return;
        }
        if (status == 0) {
            done(0, {}, reply->errorString());
            return;
        }
        QUrl target = reply->attribute(QNetworkRequest::RedirectionTargetAttribute).toUrl();
        if (!target.isValid() && reply->hasRawHeader("Location"))
            target = QUrl(QString::fromUtf8(reply->rawHeader("Location")));
        if (status >= 300 && status < 400 && target.isValid()) {
            const QUrl to = reply->url().resolved(target);
            const bool safe = (to.scheme() == u"https" || (to.scheme() == u"http" && reply->url().scheme() == u"http"));
            if (!manual && safe && hops < 5 && status != 304) {
                // (303, and 301/302 after a POST: then a GET, as browsers do)
                const bool keep = status == 307 || status == 308 || method == "GET" || method == "HEAD";
                sendHop(keep ? method : QByteArrayLiteral("GET"), to.toString(), asked, keep ? sent : QByteArray(),
                        guard.data(), done, limit, timeoutMs, hops + 1);
                return;
            }
            done(status, body, QStringLiteral("location:") + to.toString());
            return;
        }
        done(status, body, QString());
    });
}
} // namespace

int fetch(const QString &url, const QStringList &asked,
          const std::function<bool(const char *, qint64, qint64)> &sink, QString *error, int timeoutMs,
          const QByteArray &method, const QByteArray &body,
          const std::function<bool(int status, const QByteArray &headers)> &head)
{
    bool manual = false;
    const QStringList headers = withoutMark(asked, &manual);
    // (a manager and a loop of this thread's own: it is not the GUI thread)
    QNetworkAccessManager nam;
    // (redirects followed below, not by Qt: see sendHop)
    QNetworkRequest request{QUrl(url)};
    request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
    request.setHeader(QNetworkRequest::UserAgentHeader,
                      QCoreApplication::applicationName() + QLatin1Char('/') + QCoreApplication::applicationVersion());
    // (no data for this long: given up; a long download goes on while it flows)
    request.setTransferTimeout(timeoutMs);
    for (const QString &h : headers) {
        const int colon = h.indexOf(QLatin1Char(':'));
        if (colon > 0)
            request.setRawHeader(h.left(colon).trimmed().toUtf8(), h.mid(colon + 1).trimmed().toUtf8());
    }
    QNetworkReply *reply = method == "GET" ? nam.get(request) : nam.sendCustomRequest(request, method, body);
    QEventLoop loop;
    bool stopped = false;
    bool headed = false;
    auto drain = [&] {
        if (stopped)
            return;
        // (only the final answer's body: not that of a redirect)
        if (reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt() / 100 == 3)
            return;
        if (head && !headed && reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).isValid()) {
            headed = true;
            QByteArray raw;
            for (const auto &pair : reply->rawHeaderPairs())
                raw += pair.first + ": " + pair.second + "\r\n";
            if (!head(reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt(), raw)) {
                stopped = true;
                reply->abort();
                return;
            }
        }
        const qint64 total = reply->header(QNetworkRequest::ContentLengthHeader).toLongLong();
        const QByteArray chunk = reply->readAll();
        if (!chunk.isEmpty() && !sink(chunk.constData(), chunk.size(), total)) {
            stopped = true;
            reply->abort();
        }
    };
    QObject::connect(reply, &QNetworkReply::readyRead, &loop, drain);
    QObject::connect(reply, &QNetworkReply::finished, &loop, &QEventLoop::quit);
    if (!reply->isFinished())
        loop.exec();
    drain();
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (status == 0 && error)
        *error = stopped ? QStringLiteral("stopped") : reply->errorString();
    QUrl target = reply->attribute(QNetworkRequest::RedirectionTargetAttribute).toUrl();
    if (!target.isValid() && reply->hasRawHeader("Location"))
        target = QUrl(QString::fromUtf8(reply->rawHeader("Location")));
    const QUrl from = reply->url();
    delete reply;
    if (!stopped && status / 100 == 3 && status != 304 && target.isValid()) {
        const QUrl to = from.resolved(target);
        static thread_local int hops = 0;
        const bool safe = to.scheme() == u"https" || (to.scheme() == u"http" && from.scheme() == u"http");
        if (!manual && safe && hops < 5) {
            ++hops;
            const bool keep = status == 307 || status == 308 || method == "GET" || method == "HEAD";
            const int out = fetch(to.toString(), asked, sink, error, timeoutMs, keep ? method : QByteArrayLiteral("GET"),
                                  keep ? body : QByteArray(), head);
            --hops;
            return out;
        }
        if (error)
            *error = QStringLiteral("location:") + to.toString();
    }
    return stopped ? 0 : status;
}

#endif

} // namespace Http
