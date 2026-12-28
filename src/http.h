// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Plain HTTP GETs for the parts that talk to the web (updates, add-ons):
// WinHTTP on Windows (the Qt there has no network module), Qt Network
// elsewhere. Answers come back on the GUI thread.
#pragma once

#include <QByteArray>
#include <QObject>
#include <QString>
#include <QStringList>
#include <functional>

namespace Http {

// status 0: no answer (`error` says why)
using Done = std::function<void(int status, const QByteArray &body, const QString &error)>;

// pictures (posters, backdrops) go their own way: a page of them never
// keeps an add-on's answer (a catalog, the sources, adding one) waiting
enum class Lane { Normal, Pictures };

// GET `url` with `headers` ("Name: value"); `done` runs on the GUI thread,
// unless `context` is gone by then. At most `limit` bytes are read.
void get(const QString &url, const QStringList &headers, QObject *context, Done done,
         qint64 limit = 16 * 1024 * 1024, int timeoutMs = 20000, Lane lane = Lane::Normal);
// another method ("POST", "DELETE"…) with a body (its type in `headers`)
void send(const QByteArray &method, const QString &url, const QStringList &headers, const QByteArray &body,
          QObject *context, Done done, qint64 limit = 16 * 1024 * 1024, int timeoutMs = 20000,
          Lane lane = Lane::Normal);

// answers given inside the app, without the network (the sample add-on):
// the handler says whether `url` is its own, and then the status and body
using LocalHandler = std::function<bool(const QString &url, int *status, QByteArray *body)>;
void setLocalHandler(LocalHandler handler);
// the same, answered later (from any thread): ARIS's own add-ons, whose
// scripts take their time
using Reply = std::function<void(int status, const QByteArray &body)>;
using AsyncLocalHandler = std::function<bool(const QString &url, const Reply &reply)>;
void setAsyncLocalHandler(AsyncLocalHandler handler);

// in `headers`: a redirect is not followed but answered (its status, and
// "location:<address>" as the error), for whoever asked to say whether it
// may go there (ARIS's add-ons: only to the addresses they may reach)
inline const QString ManualRedirects = QStringLiteral(":manual-redirects");
// what an add-on inside ARIS that did not answer gives as its error
inline const QString LocalAddonError = QStringLiteral("add-on");

// the same, blocking, piece by piece into `sink` (false stops it): for
// downloads on a thread of their own. The HTTP status, or 0 with `error`.
// (Linux: GET only, through Qt Network on the calling thread)
int fetch(const QString &url, const QStringList &headers,
          const std::function<bool(const char *, qint64, qint64)> &sink, QString *error, int timeoutMs = 30000,
          const QByteArray &method = QByteArrayLiteral("GET"), const QByteArray &body = QByteArray(),
          const std::function<bool(int status, const QByteArray &headers)> &head = {});
// (`head`: the answer's status and headers, "Name: value" lines, before its
// body; false stops it)

} // namespace Http
