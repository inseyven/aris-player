// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS: Leer — a page's words, found on the user's own computer: where the
// text is (comic-text-detector), what it says (manga-ocr for Japanese,
// PP-OCRv5 for the others) and the page without it (a flat fill, or LaMa),
// so ARIS can letter it again in another language. Nothing leaves the
// computer.
//
// The work is done by ARIS itself in a process of its own ("--lens-worker"),
// so a graphics driver that falls over takes only that one down. Its engine
// (ONNX Runtime; DirectML on Windows, the processor on macOS) and its models are a download of their
// own, like smooth motion's.
#pragma once

#include <QTimer>
#include <QHash>
#include <QJsonObject>
#include <QObject>
#include <QSet>
#include <QStringList>
#include <QVariantMap>

#include <atomic>
#include <functional>
#include <memory>

class QProcess;

class Lens : public QObject
{
    Q_OBJECT
    // (Windows and macOS: its engine and the translators are builds for them)
    Q_PROPERTY(bool supported READ supported CONSTANT FINAL)
    // absent, installing, ready, failed
    Q_PROPERTY(QString state READ state NOTIFY changed FINAL)
    Q_PROPERTY(double progress READ progress NOTIFY progressChanged FINAL)
    Q_PROPERTY(QString error READ error NOTIFY changed FINAL)
    // the download, in MB (for the button that starts it)
    Q_PROPERTY(int downloadMegabytes READ downloadMegabytes CONSTANT FINAL)
    // where the work is done: "DirectML", "CPU" (empty before the first page)
    Q_PROPERTY(QString device READ device NOTIFY changed FINAL)
    // what is installed of it: "lens" (reading pages), "fast" and "careful"
    // (the two translators) — and what is being installed now
    Q_PROPERTY(QStringList kits READ kits NOTIFY changed FINAL)
    Q_PROPERTY(QStringList installing READ installingKits NOTIFY changed FINAL)
    // the user's own translator: an OpenAI-style address on their computer or
    // network (Ollama, LM Studio…) and its model
    // on (the default) or off: off, no Translate in Read and nothing of it running
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY changed FINAL)
    // the words over drawings and shading: covered by a plain patch of the color around
    // them (the default, quick), or wiped by the cleaner, the drawing put back (slower)
    Q_PROPERTY(bool fineCleaning READ fineCleaning WRITE setFineCleaning NOTIFY changed FINAL)
    Q_PROPERTY(QString serverUrl READ serverUrl WRITE setServerUrl NOTIFY serverChanged FINAL)
    Q_PROPERTY(QString serverModel READ serverModel WRITE setServerModel NOTIFY serverChanged FINAL)
    // the chapters being translated ahead, in their order, and the last ones done:
    // [{key, title, total, done, failed, state ("waiting" | "working" | "done" | "failed"), error}]
    Q_PROPERTY(QVariantList ahead READ ahead NOTIFY aheadChanged FINAL)

public:
    explicit Lens(QObject *parent = nullptr);
    ~Lens() override;

    // (run as the worker: true when this process is it)
    static bool runIfAsked(int argc, char **argv, int *exitCode);

    bool supported() const
    {
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
        return true;
#else
        return false;
#endif
    }
    QString state() const { return m_state; }
    double progress() const { return m_progress; }
    QString error() const { return m_error; }
    QString device() const { return m_device; }
    int downloadMegabytes() const;
    bool ready() const { return m_state == QLatin1String("ready"); }

    QStringList kits() const;
    QStringList installingKits() const { return m_installing; }
    QString serverUrl() const;
    void setServerUrl(const QString &url);
    QString serverModel() const;
    void setServerModel(const QString &model);

    // the download of these kits (MB), and getting them
    Q_INVOKABLE int megabytes(const QStringList &kits) const;
    Q_INVOKABLE void install(const QStringList &kits = {QStringLiteral("lens")});
    Q_INVOKABLE void cancel();
    // a kit away ("" for all of it)
    Q_INVOKABLE void remove(const QString &kit = QString());
    // what is on disk, in bytes: a kit's files ("" for all of them), and the
    // pages read and translated (kept so a page is read once)
    Q_INVOKABLE double diskBytes(const QString &kit = QString()) const;
    Q_INVOKABLE double cacheBytes() const;
    Q_INVOKABLE void clearCache();
    bool enabled() const;
    bool fineCleaning() const;
    void setFineCleaning(bool on);
    void setEnabled(bool on);

    // a page ("image://arispage/…") read in `language` (ja, zh, ko, or a
    // language written in Latin letters: en, es, fr…): {state: "done", clean
    // (the page without its text, a file URL), width, height, blocks: [{x, y,
    // w, h, text, vertical, fg, bg, lineHeight}]}, or {state: "working"} (its
    // pageReady comes) or {state: "failed", error}
    Q_INVOKABLE QVariantMap page(const QString &source, const QString &language);
    // forgets what is waiting (another chapter opened)
    Q_INVOKABLE void clearQueue();
    // its words in `to` (a language code), by `engine` ("fast", "careful",
    // "server"): {state: "done", texts: [one per block of page()]}, or
    // "working" (translationReady comes), or "failed" with its error. `names`:
    // those not to translate ("Carrot, キャロット = Carrot")
    Q_INVOKABLE QVariantMap translation(const QString &source, const QString &from, const QString &to,
                                        const QString &engine, const QString &names = QString());
    // a whole chapter translated before it is read, a page at a time and always
    // behind the pages in sight. `key`: the caller's own name for it
    Q_INVOKABLE void translateAhead(const QString &key, const QString &title, const QStringList &sources, const QString &from,
                                    const QString &to, const QString &engine, const QString &names = QString());
    Q_INVOKABLE void stopAhead(const QString &key);
    QVariantList ahead() const;
    // a bubble's words put right by hand: they stay with the page (its bytes) and
    // the language, whoever translates it, also when the pages read are cleared
    Q_INVOKABLE void correct(const QString &source, const QString &from, const QString &to, int index, const QString &said);
    // (as the translator had it)
    Q_INVOKABLE void uncorrect(const QString &source, const QString &from, const QString &to, int index);
    // names in the pages read by now: offered to be left as they are
    Q_INVOKABLE QStringList namesSeen(const QStringList &sources, const QString &language) const;

signals:
    void changed();
    void progressChanged();
    void pageReady(const QString &source, const QString &language);
    void translationReady(const QString &source, const QString &to);
    void serverChanged();
    void aheadChanged();
    // (`error`: why it stopped, or "")
    void aheadFinished(const QString &key, const QString &title, const QString &error);

private:
    struct Job
    {
        QString source, language, hash, input, cleanPath, jsonPath;
        bool again = false;   // (its reader said nothing once: another one has it)
        bool ahead = false;   // (nobody is looking at it: after those in sight)
    };
    QVariantMap readPage(const QString &source, const QString &language, bool ahead);
    QVariantMap wordsOf(const QString &source, const QString &from, const QString &to, const QString &engine,
                        const QString &names, bool ahead);
    // what was put right by hand, over what the translator said
    QVariantMap corrected(const QVariantMap &words, const QString &source, const QString &from, const QString &to);
    QString fixesKey(const QString &source, const QString &from, const QString &to) const;
    QJsonObject &fixes(const QString &key);
    void saveFixes(const QString &key, const QString &source, const QString &to);
    QHash<QString, QJsonObject> m_fixes;
    // the chapters translated ahead
    struct Ahead
    {
        QString key, title, from, to, engine, names, state = QStringLiteral("waiting"), error;
        QStringList sources;
        int next = 0, done = 0, failed = 0, inRow = 0;
        QSet<QString> flying, coming;   // being read or translated; still coming from the web
    };
    void aheadSoon();
    void aheadStep();
    bool aheadGoing() const;
    void aheadOver(Ahead &a, const QString &error);
    void dropAhead();
    QList<Ahead> m_ahead;
    bool m_aheadAsked = false;
    QString root() const;
    QString cacheDir() const;
    void setState(const QString &state, const QString &error = QString());
    static bool installInto(const QString &base, int mask, const std::shared_ptr<std::atomic<bool>> &cancel,
                            QString *error, const std::function<void(double)> &progress);
    void pump();
    void startWorker();
    void onOutput();
    void finish(const QVariantMap &result);

    std::shared_ptr<std::atomic<bool>> m_cancel;
    QString m_state;
    QString m_error;
    QString m_device;
    double m_progress = 0;

    QProcess *m_worker = nullptr;
    QByteArray m_buffer;
    QList<Job> m_queue;
    bool m_busy = false;
    Job m_current;
    QHash<QString, QVariantMap> m_done;   // source|language → result
    QSet<QString> m_reading;              // source|language being read from disk
    QStringList m_installing;

    // translating
    struct Words
    {
        QString source, from, to, engine, names, key, file;
        QStringList texts;
        bool ahead = false;
    };
    void translatePump();
    void ensureServer(const QString &engine, const std::function<void(const QString &base, const QString &error)> &then);
    void translateNext();
    void finishWords(const QString &error);
    QList<Words> m_wordsQueue;
    bool m_translating = false;
    int m_wordsSerial = 0;
    Words m_words;
    QStringList m_out;
    QHash<QString, QVariantMap> m_translated;   // source|from|to|engine → result
    QProcess *m_llm = nullptr;
    // neither the reader nor the translator is kept waiting for nothing: a
    // moment without work and they go, with the memory they hold
    void restIdle();
    void stopIdle();
    QTimer m_silent;      // (a page that never comes: its reader is started again)
    QTimer m_rest;
    QString m_llmEngine;
    QString m_llmBase;
    QString m_llmKey;   // http://127.0.0.1:<port>
};
