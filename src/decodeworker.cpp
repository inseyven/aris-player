// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "decodeworker.h"
#include "thumbnailer.h"

#include <QCoreApplication>
#include <QElapsedTimer>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QProcess>
#include <QSet>
#include <QThread>
#include <QUrl>
#include <QWaitCondition>

#include <algorithm>
#include <cstdio>
#include <functional>
#include <thread>
#include <cstring>
#include <string>

#ifdef Q_OS_WIN
#include <fcntl.h>
#include <io.h>
#endif

namespace DecodeWorker {

// ---- the helper --------------------------------------------------------------

static bool readLine(std::string &line)
{
    line.clear();
    int c;
    while ((c = fgetc(stdin)) != EOF) {
        if (c == '\n')
            return true;
        line.push_back(char(c));
    }
    return !line.empty();
}

static void reply(const QByteArray &header, const char *data = nullptr, qsizetype size = 0)
{
    fwrite(header.constData(), 1, size_t(header.size()), stdout);
    if (data && size > 0)
        fwrite(data, 1, size_t(size), stdout);
    fflush(stdout);
}

bool runIfAsked(int argc, char **argv, int *exitCode)
{
    if (argc < 2 || strcmp(argv[1], "--decode-worker") != 0)
        return false;
#ifdef Q_OS_WIN
    _setmode(_fileno(stdin), _O_BINARY);
    _setmode(_fileno(stdout), _O_BINARY);
#endif
    // (the app's names: its folders, for a cover chosen by the user)
    QCoreApplication app(argc, argv);
    if (argc >= 4) {
        QCoreApplication::setApplicationName(QString::fromUtf8(argv[2]));
        QCoreApplication::setOrganizationName(QString::fromUtf8(argv[3]));
    }
    // requests, a line each: "F <seconds> <fraction> <width> <path>" or
    // "P <path>", the path percent-encoded
    std::string line;
    while (readLine(line)) {
        const QList<QByteArray> parts = QByteArray::fromStdString(line).split(' ');
        if (parts.size() == 5 && parts[0] == "F") {
            const QString path = QUrl::fromPercentEncoding(parts[4]);
            // (for testing: VISIV_DECODE_CRASH_TEST=<part of a name> breaks on it)
            const QByteArray breakOn = qgetenv("VISIV_DECODE_CRASH_TEST");
            if (!breakOn.isEmpty() && path.contains(QString::fromUtf8(breakOn)))
                abort();
            const QImage image = Thumbnailer::frameAtHere(path, parts[1].toDouble(), parts[2].toDouble(), parts[3].toInt());
            if (image.isNull()) {
                reply("N\n");
                continue;
            }
            const qsizetype size = image.sizeInBytes();
            reply(QByteArray("I ") + QByteArray::number(image.width()) + ' ' + QByteArray::number(image.height()) + ' '
                      + QByteArray::number(int(image.format())) + ' ' + QByteArray::number(image.bytesPerLine()) + ' '
                      + QByteArray::number(size) + '\n',
                  reinterpret_cast<const char *>(image.constBits()), size);
        } else if (parts.size() == 2 && parts[0] == "P") {
            const QByteArray json = QJsonDocument(QJsonObject::fromVariantMap(probeHere(QUrl::fromPercentEncoding(parts[1]))))
                                        .toJson(QJsonDocument::Compact);
            reply(QByteArray("J ") + QByteArray::number(json.size()) + '\n', json.constData(), json.size());
        } else {
            reply("N\n");
        }
    }
    *exitCode = 0;
    return true;
}

// ---- asking it ---------------------------------------------------------------

namespace {

QMutex s_badLock;
QSet<QString> s_bad;   // files that ended a helper: not tried again

bool isBad(const QString &path)
{
    QMutexLocker lock(&s_badLock);
    return s_bad.contains(path);
}

void markBad(const QString &path)
{
    {
        QMutexLocker lock(&s_badLock);
        s_bad.insert(path);
    }
    qWarning("the decoder broke on %s: it gets no picture or details this session", qPrintable(path));
}

// one helper per decoding thread. Those threads are ARIS's own and last as
// long as it does: a helper ended as a thread ends would be ended under the
// system's loader lock (thread-local things go then), and waiting for it
// there held up every thread starting or ending — the graphics driver's
// too, and with it the window (it stayed empty). At the end the helper ends
// by itself, at the end of its input.
struct Holder
{
    QProcess *process = nullptr;
};
thread_local Holder t_helper;

// the decoding threads: what is asked, done on one of them, waited for
struct Job
{
    std::function<void()> run;
    bool done = false;
};
QMutex s_jobsLock;
QWaitCondition s_jobsReady, s_jobsDone;
QList<Job *> s_jobs;
int s_workers = 0, s_idle = 0;

void onWorker(const std::function<void()> &run)
{
    Job job{run};
    QMutexLocker lock(&s_jobsLock);
    s_jobs.append(&job);
    // (a thread more while all are busy, up to a few: they ask at once)
    const int most = std::clamp(QThread::idealThreadCount() / 2, 2, 4);
    if (s_idle == 0 && s_workers < most) {
        ++s_workers;
        std::thread([] {
            QMutexLocker lock(&s_jobsLock);
            for (;;) {
                while (s_jobs.isEmpty()) {
                    ++s_idle;
                    s_jobsReady.wait(&s_jobsLock);
                    --s_idle;
                }
                Job *next = s_jobs.takeFirst();
                lock.unlock();
                next->run();
                lock.relock();
                next->done = true;
                s_jobsDone.wakeAll();
            }
        }).detach();
    } else {
        s_jobsReady.wakeOne();
    }
    while (!job.done)
        s_jobsDone.wait(&s_jobsLock);
}

QProcess *helper()
{
    QProcess *&p = t_helper.process;
    if (p && p->state() == QProcess::Running)
        return p;
    delete p;
    p = new QProcess;
    p->setProgram(QCoreApplication::applicationFilePath());
    p->setArguments({QStringLiteral("--decode-worker"), QCoreApplication::applicationName(),
                     QCoreApplication::organizationName()});
    // (its messages are not read: a full pipe would stop it)
    p->setStandardErrorFile(QProcess::nullDevice());
    p->start(QIODevice::ReadWrite);
    if (!p->waitForStarted(10000)) {
        qWarning("the decoding helper did not start: %s", qPrintable(p->errorString()));
        delete p;
        p = nullptr;
    }
    return p;
}

void dropHelper()
{
    QProcess *&p = t_helper.process;
    if (!p)
        return;
    p->kill();
    p->waitForFinished(1000);
    delete p;
    p = nullptr;
}

enum class Outcome { Done, Broke, Failed };

// one request: its header line and what follows it
Outcome ask(const QByteArray &request, QByteArray *header, QByteArray *payload, const std::atomic<bool> *cancel)
{
    QProcess *p = helper();
    if (!p)
        return Outcome::Failed;
    p->write(request);
    QByteArray buffer;
    qsizetype want = -1;     // the payload's size, once the header is in
    qsizetype headerEnd = -1;
    QElapsedTimer quiet;     // since anything came
    quiet.start();
    QElapsedTimer sinceCancel;
    for (;;) {
        if (p->waitForReadyRead(100)) {
            buffer += p->readAll();
            quiet.restart();
        } else if (p->state() != QProcess::Running) {
            return Outcome::Broke;
        }
        if (headerEnd < 0) {
            headerEnd = buffer.indexOf('\n');
            if (headerEnd >= 0) {
                *header = buffer.left(headerEnd);
                const QList<QByteArray> parts = header->split(' ');
                want = parts.isEmpty() || parts.first() == "N" ? 0 : parts.last().toLongLong();
                if (want < 0 || want > 512 * 1024 * 1024) {
                    dropHelper();
                    return Outcome::Failed;
                }
            }
        }
        if (headerEnd >= 0 && buffer.size() - headerEnd - 1 >= want) {
            *payload = buffer.mid(headerEnd + 1, want);
            return Outcome::Done;
        }
        // given up on: the answer is let through a little longer (the helper
        // stays), then the helper goes
        if (cancel && cancel->load()) {
            if (!sinceCancel.isValid())
                sinceCancel.start();
            else if (sinceCancel.elapsed() > 3000) {
                dropHelper();
                return Outcome::Failed;
            }
        }
        // (a file that hangs the decoder)
        if (quiet.elapsed() > 30000) {
            dropHelper();
            return Outcome::Broke;
        }
    }
}

} // namespace

static QImage frameHere(const QString &path, double seconds, double fraction, int maxWidth, const std::atomic<bool> *cancel)
{
    if (isBad(path) || (cancel && cancel->load()))
        return {};
    const QByteArray request = "F " + QByteArray::number(seconds, 'f', 3) + ' ' + QByteArray::number(fraction, 'f', 4) + ' '
                               + QByteArray::number(maxWidth) + ' ' + QUrl::toPercentEncoding(path) + '\n';
    QByteArray header, payload;
    const Outcome outcome = ask(request, &header, &payload, cancel);
    if (outcome == Outcome::Broke) {
        markBad(path);
        dropHelper();
        return {};
    }
    if (outcome != Outcome::Done || !header.startsWith("I ") || (cancel && cancel->load()))
        return {};
    const QList<QByteArray> parts = header.split(' ');
    if (parts.size() != 6)
        return {};
    const int width = parts[1].toInt(), height = parts[2].toInt(), stride = parts[4].toInt();
    const auto format = QImage::Format(parts[3].toInt());
    if (width <= 0 || height <= 0 || format <= QImage::Format_Invalid || format >= QImage::NImageFormats
        || qsizetype(stride) * height != payload.size())
        return {};
    QImage image(width, height, format);
    if (image.isNull() || image.bytesPerLine() < qsizetype(width) * image.depth() / 8)
        return {};
    const qsizetype row = std::min<qsizetype>(image.bytesPerLine(), stride);
    for (int y = 0; y < height; ++y)
        memcpy(image.scanLine(y), payload.constData() + qsizetype(y) * stride, size_t(row));
    return image;
}

QImage frameAt(const QString &path, double seconds, double fraction, int maxWidth, const std::atomic<bool> *cancel)
{
    if (isBad(path) || (cancel && cancel->load()))
        return {};
    QImage out;
    onWorker([&] { out = frameHere(path, seconds, fraction, maxWidth, cancel); });
    return out;
}

static QVariantMap probeOnWorker(const QString &path);
QVariantMap probe(const QString &path)
{
    if (isBad(path))
        return {};
    QVariantMap out;
    onWorker([&] { out = probeOnWorker(path); });
    return out;
}

static QVariantMap probeOnWorker(const QString &path)
{
    if (isBad(path))
        return {};
    QByteArray header, payload;
    const Outcome outcome = ask("P " + QUrl::toPercentEncoding(path) + '\n', &header, &payload, nullptr);
    if (outcome == Outcome::Broke) {
        markBad(path);
        dropHelper();
        return {};
    }
    if (outcome != Outcome::Done || !header.startsWith("J "))
        return {};
    return QJsonDocument::fromJson(payload).object().toVariantMap();
}

} // namespace DecodeWorker
