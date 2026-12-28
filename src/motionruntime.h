// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - smooth motion at its best (Windows): RIFE, a neural network that
// makes a frame between each two, through mpv's VapourSynth filter. What it
// needs (Python's embeddable package, VapourSynth, Microsoft's C++ runtime,
// the RIFE plugin and its model, ~55 MB) is downloaded the first time it is
// turned on, each file checked against the SHA-256 written here, and kept in
// the app's data folder.
#pragma once

#include <QObject>
#include <QString>

#include <atomic>
#include <functional>
#include <memory>

class MotionRuntime : public QObject
{
    Q_OBJECT
    // Windows only
    Q_PROPERTY(bool supported READ supported CONSTANT FINAL)
    // absent, installing, ready, failed
    Q_PROPERTY(QString state READ state NOTIFY changed FINAL)
    Q_PROPERTY(double progress READ progress NOTIFY progressChanged FINAL)
    Q_PROPERTY(QString error READ error NOTIFY changed FINAL)
    // why the last video's frames were blended instead (empty while it works)
    Q_PROPERTY(QString note READ note NOTIFY noteChanged FINAL)
    // the download, in MB (for the button that starts it)
    Q_PROPERTY(int downloadMegabytes READ downloadMegabytes CONSTANT FINAL)

public:
    explicit MotionRuntime(QObject *parent = nullptr);
    ~MotionRuntime() override;

    bool supported() const;
    QString state() const { return m_state; }
    double progress() const { return m_progress; }
    QString error() const { return m_error; }
    QString note() const { return m_note; }
    void setNote(const QString &note);
    int downloadMegabytes() const;
    bool ready() const { return m_state == QLatin1String("ready"); }

    Q_INVOKABLE void install();
    Q_INVOKABLE void cancel();
    // removes it (Settings: the space back)
    Q_INVOKABLE void remove();

    // (ready) mpv's filter for it: "vapoursynth=…", with the picture's matrix
    // and range ("709", "limited"…), RIFE making num/den pictures for each
    // (above 1080p in its UHD mode); its environment set up first
    QString filter(const QString &matrix, const QString &range, int num, int den, bool uhd);

signals:
    void changed();
    void progressChanged();
    // (its own: the player listens to changed)
    void noteChanged();

private:
    QString root() const;
    void setState(const QString &state, const QString &error = QString());
    static bool installInto(const QString &base, const std::shared_ptr<std::atomic<bool>> &cancel, QString *error,
                            const std::function<void(double)> &progress);
    static bool unpack(const QString &base);

    std::shared_ptr<std::atomic<bool>> m_cancel;
    QString m_state;
    QString m_error;
    QString m_note;
    double m_progress = 0;
};
