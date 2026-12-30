// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - mpv based player engine
#include "crashnote.h"
#include "drmplayback.h"
#include "mpvplayer.h"
#include "streamcheck.h"
#include "motionruntime.h"
#include "thumbnailer.h"

#include <QPointer>
#include <QTimer>
#include <QThreadPool>
#include "settings.h"
#include "folders.h"
#include "torrents.h"
#include "hosts.h"

#include <mpv/stream_cb.h>

#include <QColor>
#include <QCoreApplication>
#include <QDir>
#include <QRegularExpression>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QLoggingCategory>
#include <QStandardPaths>
#include <QUrl>

#include <algorithm>
#include <array>
#include <deque>
#include <vector>
#include <atomic>
#include <thread>
#include <cmath>
#include <QLocale>
#include <QSettings>
#include <QCryptographicHash>
#ifdef Q_OS_WIN
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>
#endif

Q_LOGGING_CATEGORY(lcPlayer, "visiv.player")

namespace {

constexpr uint kVendorNvidia = 0x10DE;
constexpr uint kVendorIntel = 0x8086;

// ---- mpv_node <-> QVariant ----------------------------------------------

QVariant nodeToVariant(const mpv_node *node)
{
    switch (node->format) {
    case MPV_FORMAT_STRING:
        return QString::fromUtf8(node->u.string);
    case MPV_FORMAT_FLAG:
        return bool(node->u.flag);
    case MPV_FORMAT_INT64:
        return qlonglong(node->u.int64);
    case MPV_FORMAT_DOUBLE:
        return node->u.double_;
    case MPV_FORMAT_NODE_ARRAY: {
        QVariantList list;
        for (int i = 0; i < node->u.list->num; ++i)
            list.append(nodeToVariant(&node->u.list->values[i]));
        return list;
    }
    case MPV_FORMAT_NODE_MAP: {
        QVariantMap map;
        for (int i = 0; i < node->u.list->num; ++i)
            map.insert(QString::fromUtf8(node->u.list->keys[i]), nodeToVariant(&node->u.list->values[i]));
        return map;
    }
    case MPV_FORMAT_BYTE_ARRAY:
        return QByteArray(static_cast<const char *>(node->u.ba->data), int(node->u.ba->size));
    default:
        return {};
    }
}

// Keeps the strings alive while mpv reads the node.
// QVariant → mpv_node; everything it points to lives in here (deques: what
// was stored stays where it is when more is added)
struct NodeBuilder
{
    std::deque<QByteArray> strings;
    std::deque<std::vector<mpv_node>> arrays;
    std::deque<std::vector<char *>> keys;
    std::deque<mpv_node_list> lists;

    char *store(const QString &text)
    {
        strings.push_back(text.toUtf8());
        return strings.back().data();
    }

    mpv_node build(const QVariant &v)
    {
        mpv_node node{};
        switch (v.typeId()) {
        case QMetaType::Bool:
            node.format = MPV_FORMAT_FLAG;
            node.u.flag = v.toBool();
            break;
        case QMetaType::Int:
        case QMetaType::LongLong:
        case QMetaType::UInt:
        case QMetaType::ULongLong:
            node.format = MPV_FORMAT_INT64;
            node.u.int64 = v.toLongLong();
            break;
        case QMetaType::Double:
        case QMetaType::Float: {
            // a whole number goes as one: mpv's integer and choice options
            // take no doubles (QML hands 180 as a double once it was computed
            // from a property, and video-rotate refused it), its number
            // options take integers too
            const double d = v.toDouble();
            if (std::isfinite(d) && d == std::trunc(d) && std::fabs(d) < 9.0e15) {
                node.format = MPV_FORMAT_INT64;
                node.u.int64 = qint64(d);
            } else {
                node.format = MPV_FORMAT_DOUBLE;
                node.u.double_ = d;
            }
            break;
        }
        case QMetaType::QVariantList:
        case QMetaType::QStringList: {
            const QVariantList list = v.toList();
            std::vector<mpv_node> values;
            values.reserve(list.size());
            for (const QVariant &item : list)
                values.push_back(build(item));
            arrays.push_back(std::move(values));
            lists.push_back(mpv_node_list{int(arrays.back().size()), arrays.back().data(), nullptr});
            node.format = MPV_FORMAT_NODE_ARRAY;
            node.u.list = &lists.back();
            break;
        }
        case QMetaType::QVariantMap: {
            const QVariantMap map = v.toMap();
            std::vector<mpv_node> values;
            std::vector<char *> names;
            for (auto it = map.cbegin(); it != map.cend(); ++it) {
                values.push_back(build(it.value()));
                names.push_back(store(it.key()));
            }
            arrays.push_back(std::move(values));
            keys.push_back(std::move(names));
            lists.push_back(mpv_node_list{int(arrays.back().size()), arrays.back().data(), keys.back().data()});
            node.format = MPV_FORMAT_NODE_MAP;
            node.u.list = &lists.back();
            break;
        }
        default:
            node.format = MPV_FORMAT_STRING;
            node.u.string = store(v.toString());
            break;
        }
        return node;
    }
};

QString trackTitle(const QVariantMap &t)
{
    QStringList parts;
    const QString title = t.value(QStringLiteral("title")).toString();
    const QString lang = t.value(QStringLiteral("lang")).toString();
    if (!title.isEmpty())
        parts << title;
    if (!lang.isEmpty()) {
        const QLocale locale(lang);
        const QString name = locale.language() != QLocale::C ? QLocale::languageToString(locale.language()) : lang;
        if (!title.contains(name, Qt::CaseInsensitive))
            parts << name;
    }
    const int channels = t.value(QStringLiteral("demux-channel-count")).toInt();
    if (channels == 2)
        parts << QStringLiteral("Stereo");
    else if (channels == 6)
        parts << QStringLiteral("5.1");
    else if (channels == 8)
        parts << QStringLiteral("7.1");
    if (t.value(QStringLiteral("forced")).toBool())
        parts << QCoreApplication::translate("Player", "Forced");
    if (t.value(QStringLiteral("external")).toBool())
        parts << QCoreApplication::translate("Player", "File");
    if (parts.isEmpty())
        parts << QCoreApplication::translate("Player", "Track %1").arg(t.value(QStringLiteral("id")).toInt());
    return parts.join(QStringLiteral(" · "));
}

} // namespace

MpvPlayer::MpvPlayer(Settings *settings, QObject *parent)
    : QObject(parent)
    , m_settings(settings)
{
    m_mpv = mpv_create();
    if (!m_mpv)
        qFatal("could not create the mpv context");

    m_volume = settings->volume();

    // the last position of a burst (pause right after a frame)
    m_timeFlush.setSingleShot(true);
    m_timeFlush.setInterval(130);
    connect(&m_timeFlush, &QTimer::timeout, this, [this] {
        m_timeClock.start();
        m_emittedTime = m_time;
        emit timeChanged();
    });
    m_enhanceTimer.setSingleShot(true);
    m_enhanceTimer.setInterval(350); // after a resize settles
    connect(&m_enhanceTimer, &QTimer::timeout, this, &MpvPlayer::applyEnhancements);

    connect(settings, &Settings::superResolutionChanged, this, &MpvPlayer::applyEnhancements);
    connect(settings, &Settings::frameInterpolationChanged, this, &MpvPlayer::applyEnhancements);
    connect(settings, &Settings::motionAiChanged, this, [this] {
        m_rifeFailed = false;
        m_rifeBudget[0] = m_rifeBudget[1] = 1e9;
        applyEnhancements();
    });
    connect(settings, &Settings::rtxHdrChanged, this, &MpvPlayer::applyEnhancements);
    connect(settings, &Settings::upscalerChanged, this, &MpvPlayer::applyEnhancements);
    connect(settings, &Settings::sharpenChanged, this, &MpvPlayer::applyEnhancements);
    connect(settings, &Settings::autoRotateChanged, this, &MpvPlayer::applyEnhancements);
    connect(settings, &Settings::hdrModeChanged, this, &MpvPlayer::applyHdrMode);
    connect(settings, &Settings::dolbyVisionChanged, this, [this] {
        applyDolbyVision();
        emit hdrChanged();
    });
    connect(settings, &Settings::nightModeChanged, this, &MpvPlayer::applyNightMode);
    // a seek by hand ends when no other follows for a moment
    m_seekGesture.setSingleShot(true);
    m_seekGesture.setInterval(1600);
    connect(&m_seekGesture, &QTimer::timeout, this, &MpvPlayer::seekGestureDone);
    connect(settings, &Settings::learnIntrosChanged, this, &MpvPlayer::seriesChanged);
    m_cropTimer.setSingleShot(true);
    connect(&m_cropTimer, &QTimer::timeout, this, &MpvPlayer::sampleCrop);
    connect(settings, &Settings::autoCropChanged, this, [this] {
        applyCrop();
        if (m_settings->autoCrop() && m_hasVideo && m_cropSamples == 0 && !m_cropDecided)
            m_cropTimer.start(500);
    });
    for (auto signal : {&Settings::audioDeviceChanged, &Settings::audioExclusiveChanged, &Settings::audioPassthroughChanged,
                        &Settings::audioChannelsChanged, &Settings::volumeMaxChanged, &Settings::replayGainChanged,
                        &Settings::gaplessChanged, &Settings::pitchCorrectionChanged})
        connect(settings, signal, this, &MpvPlayer::applyAudio);
    connect(settings, &Settings::volumeMaxChanged, this, &MpvPlayer::maxVolumeChanged);
    // the equalizer is rebuilt at most every 120 ms while a band is dragged
    m_equalizerTimer.setSingleShot(true);
    m_equalizerTimer.setInterval(120);
    connect(&m_equalizerTimer, &QTimer::timeout, this, &MpvPlayer::applyEqualizer);
    connect(settings, &Settings::equalizerChanged, this, &MpvPlayer::applyEqualizer);
    // the wanted languages, for the next file (and the menu's short list now)
    const auto languagesChanged = [this] {
        readWantedLanguages();
        if (!m_initialized)
            return;
        setProperty("alang", Languages::mpvList(m_audioWanted));
        setProperty("slang", Languages::mpvList(m_subWanted));
        if (!m_rawTracks.isEmpty()) {
            mpv_node node{};
            if (mpv_get_property(m_mpv, "track-list", MPV_FORMAT_NODE, &node) >= 0) {
                updateTracks(&node);
                mpv_free_node_contents(&node);
            }
        }
    };
    connect(settings, &Settings::audioLanguageChanged, this, languagesChanged);
    connect(settings, &Settings::subtitleLanguageChanged, this, languagesChanged);
    for (auto signal : {&Settings::subtitleStyleChanged, &Settings::subtitleColorChanged, &Settings::subtitleFontChanged,
                        &Settings::subtitleBackChanged, &Settings::subtitleSizeChanged, &Settings::subtitleRiseChanged, &Settings::subtitleLightChanged,
                        &Settings::subtitleOwnLookChanged})
        connect(settings, signal, this, &MpvPlayer::applySubtitleLook);
    connect(settings, &Settings::equalizerGainsChanged, &m_equalizerTimer, qOverload<>(&QTimer::start));

    m_sleepTimer.setSingleShot(true);
    connect(&m_sleepTimer, &QTimer::timeout, this, [this] {
        setPaused(true);
        setSleepTimer(0);
        emit sleepTimerFired();
    });
    // the picture's colors: a small frame every few seconds while a video plays
    m_ambientTimer.setInterval(3000);
    connect(&m_ambientTimer, &QTimer::timeout, this, &MpvPlayer::sampleAmbient);
    connect(this, &MpvPlayer::fileLoaded, this, [this] { QTimer::singleShot(700, this, &MpvPlayer::sampleAmbient); });
    connect(this, &MpvPlayer::pausedChanged, this, [this] {
        if (playing() && m_hasVideo && !m_listenOnly)
            m_ambientTimer.start();
        else
            m_ambientTimer.stop();
    });
    connect(this, &MpvPlayer::coverChanged, this, [this] {
        if (!m_hasVideo && !m_cover.isNull())
            setAmbient(m_cover);
    });
    m_sleepTick.setInterval(15000);
    connect(&m_sleepTick, &QTimer::timeout, this, &MpvPlayer::sleepTimerChanged);
    connect(settings, &Settings::hardwareDecodingChanged, this, [this] {
        setProperty("hwdec", m_settings->hardwareDecoding() ?
#ifdef Q_OS_WIN
                    // (RIFE takes the pictures from memory)
                    m_motionMode == 2 ? QStringLiteral("d3d11va-copy") : QStringLiteral("d3d11va")
#else
                    QStringLiteral("auto-safe")
#endif
                    : QStringLiteral("no"));
    });
}

MpvPlayer::~MpvPlayer()
{
    shutdown();
}

// music: by the file's extension (what is known before it opens)
bool MpvPlayer::isMusicPath(const QString &path)
{
    QString name = path;
    if (!QFileInfo(path).isAbsolute()) {
        const QUrl url(path);
        if (url.isValid() && !url.scheme().isEmpty() && url.scheme().size() > 1)
            name = url.path();
    }
    return Folders::kindOf(QFileInfo(name).suffix()) == u"audio";
}

// where a video was left, so it continues there; music never resumes
void MpvPlayer::saveResume()
{
    if (m_idle || !m_initialized)
        return;
    if (m_hasVideo && m_settings->resumePlayback()) {
        // (the user's own audio delay is kept, not what smooth motion adds)
        const double motion = m_motionDelayApplied;
        if (motion != 0)
            command({QStringLiteral("add"), QStringLiteral("audio-delay"), -motion});
        command({QStringLiteral("write-watch-later-config")});
        if (motion != 0)
            command({QStringLiteral("add"), QStringLiteral("audio-delay"), motion});
    }
    else if (!m_hasVideo)
        command({QStringLiteral("delete-watch-later-config")});
}

void MpvPlayer::shutdown()
{
    if (!m_mpv)
        return;
    if (m_initialized)
        saveResume();
    mpv_set_wakeup_callback(m_mpv, nullptr, nullptr);
    m_initialized = false;
    mpv_handle *mpv = m_mpv;
    m_mpv = nullptr;

    // mpv's video output owns a child window of our (GUI thread) window and
    // destroying it sends synchronous messages to the parent, so the GUI thread
    // must keep pumping messages while mpv shuts down, or both wait forever.
    std::atomic<bool> done{false};
    std::thread worker([mpv, &done] {
        mpv_terminate_destroy(mpv);
        done = true;
    });
    QElapsedTimer timer;
    timer.start();
    while (!done && timer.elapsed() < 5000)
        QCoreApplication::processEvents(QEventLoop::AllEvents, 10);
    if (done)
        worker.join();
    else
        worker.detach(); // the process is exiting anyway
}

void MpvPlayer::prepareExit()
{
    if (!m_initialized)
        return;
    saveResume();
    mpv_set_wakeup_callback(m_mpv, nullptr, nullptr);
    m_initialized = false;
}

void MpvPlayer::attachWindow(quintptr winId)
{
    if (m_initialized)
        return;
    m_videoHost = winId;

    const auto opt = [this](const char *name, const QString &value) {
        if (mpv_set_option_string(m_mpv, name, value.toUtf8().constData()) < 0)
            qCWarning(lcPlayer) << "option" << name << "=" << value << "rejected";
    };

    m_renderApi = (winId == 0);
    if (winId)
        opt("wid", QString::number(qint64(winId)));
    opt("config", QStringLiteral("no"));
    // VISIV_MPV_LOG=v (or debug) prints the mpv log on the console
    const QByteArray logLevel = qgetenv("VISIV_MPV_LOG");
    opt("terminal", logLevel.isEmpty() ? QStringLiteral("no") : QStringLiteral("yes"));
    opt("msg-level", QStringLiteral("all=%1").arg(logLevel.isEmpty() ? QStringLiteral("warn") : QString::fromLatin1(logLevel)));
    opt("idle", QStringLiteral("yes"));
    opt("keep-open", QStringLiteral("no"));
    opt("osc", QStringLiteral("no"));
    opt("osd-level", QStringLiteral("0"));
    opt("input-default-bindings", QStringLiteral("no"));
    opt("input-vo-keyboard", QStringLiteral("no"));
    opt("input-cursor", QStringLiteral("no"));
    opt("cursor-autohide", QStringLiteral("no"));
    // (ARIS's own in its place: assets/mpv/aris_pages.lua)
    opt("ytdl", QStringLiteral("no"));
    opt("volume-max", QString::number(std::clamp(m_settings->volumeMax(), 100, 200)));
    opt("volume", QString::number(m_volume));
    opt("audio-channels", m_settings->audioChannels().isEmpty() ? QStringLiteral("auto-safe") : m_settings->audioChannels());
    opt("audio-device", m_settings->audioDevice().isEmpty() ? QStringLiteral("auto") : m_settings->audioDevice());
    opt("audio-exclusive", m_settings->audioExclusive() ? QStringLiteral("yes") : QStringLiteral("no"));
    opt("audio-spdif", m_settings->audioPassthrough() ? QStringLiteral("ac3,eac3,dts,dts-hd,truehd") : QString());
    opt("replaygain", QStringList{QStringLiteral("no"), QStringLiteral("track"), QStringLiteral("album")}.value(m_settings->replayGain(), QStringLiteral("no")));
    opt("replaygain-clip", QStringLiteral("no"));
    opt("gapless-audio", m_settings->gapless() ? QStringLiteral("weak") : QStringLiteral("no"));
    opt("audio-pitch-correction", m_settings->pitchCorrection() ? QStringLiteral("yes") : QStringLiteral("no"));
    opt("screenshot-format", QStringLiteral("png"));
    opt("audio-display", QStringLiteral("embedded-first"));
    opt("sub-auto", QStringLiteral("fuzzy"));
    // text subtitles may sit in the black bars of the window (and stay there
    // when the bars of the picture are cropped away)
    opt("sub-use-margins", QStringLiteral("yes"));
    opt("sub-ass-force-margins", QStringLiteral("yes"));
    opt("deinterlace", QStringLiteral("auto")); // only interlaced material
    // repeat chosen last time
    opt("loop-file", m_settings->repeatMode() == 2 ? QStringLiteral("inf") : QStringLiteral("no"));
    opt("loop-playlist", m_settings->repeatMode() == 1 ? QStringLiteral("inf") : QStringLiteral("no"));

    // video quality: gpu-next (libplacebo) with sensible high quality defaults
    opt("vo", winId ? QStringLiteral("gpu-next,gpu,") : QStringLiteral("libmpv"));
    opt("profile", QStringLiteral("gpu-hq"));
    opt("scale", QStringLiteral("ewa_lanczossharp"));
    opt("cscale", QStringLiteral("ewa_lanczossharp"));
    // (diagnostics: mpv options to try, "name=value,name=value")
    for (const QString &o : qEnvironmentVariable("ARIS_MPV_OPTS").split(QLatin1Char(','), Qt::SkipEmptyParts))
        if (const int eq = o.indexOf(QLatin1Char('=')); eq > 0)
            opt(o.left(eq).toUtf8().constData(), o.mid(eq + 1));
    opt("dither-depth", QStringLiteral("auto"));
    opt("tone-mapping", QStringLiteral("auto"));
    opt("hdr-compute-peak", QStringLiteral("auto"));
#ifdef Q_OS_WIN
    opt("gpu-api", QStringLiteral("d3d11"));
    opt("gpu-context", QStringLiteral("d3d11"));
    // switch the swap chain to HDR10 when the content (HDR10, HLG, Dolby Vision,
    // or SDR through RTX Video HDR) is HDR. "target" adapts the video to the
    // display's real peak brightness; "source" sends it as it is mastered.
    opt("target-colorspace-hint", QStringLiteral("yes"));
    opt("target-colorspace-hint-mode", m_settings->hdrMode() == 1 ? QStringLiteral("source") : QStringLiteral("target"));
    opt("hwdec", m_settings->hardwareDecoding() ? QStringLiteral("d3d11va") : QStringLiteral("no"));
#else
    opt("hwdec", m_settings->hardwareDecoding() ? QStringLiteral("auto-safe") : QStringLiteral("no"));
#endif

    // (mpv's first choice; then the player's own, applySeriesTracks)
    readWantedLanguages();
    if (!m_audioWanted.isEmpty())
        opt("alang", Languages::mpvList(m_audioWanted));
    if (!m_subWanted.isEmpty())
        opt("slang", Languages::mpvList(m_subWanted));

    // resume where the user left off
    const QString watchLater = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
                               + QStringLiteral("/watch_later");
    QDir().mkpath(watchLater);
    opt("watch-later-dir", watchLater);
    opt("resume-playback", m_settings->resumePlayback() ? QStringLiteral("yes") : QStringLiteral("no"));
    opt("watch-later-options", QStringLiteral("start,vid,sub-delay,audio-delay"));

    // VISIV_MPV_OPTS="name=value;name=value" overrides any option (diagnostics)
    const QString extra = QString::fromLocal8Bit(qgetenv("VISIV_MPV_OPTS"));
    for (const QString &pair : extra.split(QLatin1Char(';'), Qt::SkipEmptyParts)) {
        const qsizetype eq = pair.indexOf(QLatin1Char('='));
        if (eq > 0)
            opt(pair.left(eq).trimmed().toUtf8().constData(), pair.mid(eq + 1).trimmed());
    }

    if (mpv_initialize(m_mpv) < 0)
        qFatal("could not initialize mpv");
    m_initialized = true;
    loadPagesScript();
    // before a file opens: music starts from the beginning even when a
    // position was saved for it (folder queues, older versions)
    mpv_hook_add(m_mpv, 0, "on_load", 50);
    // once the file is open and its tracks chosen, before audio starts: the
    // sound filters set up for its audio (none when it goes out encoded)
    mpv_hook_add(m_mpv, 0, "on_preloaded", 50);

    mpv_observe_property(m_mpv, 0, "pause", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, 0, "idle-active", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, 0, "time-pos", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, 0, "duration", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, 0, "seekable", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, 0, "demuxer-cache-time", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, 0, "volume", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, 0, "mute", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, 0, "speed", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, 0, "media-title", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, 0, "metadata", MPV_FORMAT_NODE);
    mpv_observe_property(m_mpv, 0, "path", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, 0, "track-list", MPV_FORMAT_NODE);
    mpv_observe_property(m_mpv, 0, "chapter-list", MPV_FORMAT_NODE);
    mpv_observe_property(m_mpv, 0, "chapter", MPV_FORMAT_INT64);
    mpv_observe_property(m_mpv, 0, "playlist", MPV_FORMAT_NODE);
    mpv_observe_property(m_mpv, 0, "playlist-pos", MPV_FORMAT_INT64);
    mpv_observe_property(m_mpv, 0, "video-params", MPV_FORMAT_NODE);
    // (RIFE makes pictures at its rate: a window on another screen, or the
    // screen's rate changed, chooses again)
    mpv_observe_property(m_mpv, 0, "display-fps", MPV_FORMAT_DOUBLE);
    mpv_observe_property(m_mpv, 0, "video-dec-params", MPV_FORMAT_NODE);
    mpv_observe_property(m_mpv, 0, "video-target-params", MPV_FORMAT_NODE);
    mpv_observe_property(m_mpv, 0, "loop-file", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, 0, "audio-params/samplerate", MPV_FORMAT_INT64);
    mpv_observe_property(m_mpv, 0, "current-tracks/audio/codec", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, 0, "paused-for-cache", MPV_FORMAT_FLAG);
    mpv_observe_property(m_mpv, 0, "loop-playlist", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, 0, "sub-text", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, 0, "sub-text/ass", MPV_FORMAT_STRING);
    mpv_observe_property(m_mpv, 0, "current-tracks/sub/codec", MPV_FORMAT_STRING);
    // mpv's errors (what its filters say when they fail: why RIFE did not
    // start, for one)
    mpv_request_log_messages(m_mpv, "error");
    for (const char *name : {"sub-delay", "audio-delay", "sub-scale", "sub-visibility", "video-aspect-override",
                             "panscan", "video-rotate", "deinterlace", "ab-loop-a", "ab-loop-b",
                             "audio-device", "audio-device-list", "hwdec-current", "ontop", "keepaspect", "current-ao"})
        mpv_observe_property(m_mpv, 0, name, MPV_FORMAT_NODE);

    for (const char *name : {"brightness", "contrast", "saturation", "gamma"})
        mpv_observe_property(m_mpv, 0, name, MPV_FORMAT_NODE);
    applyNightMode();
    applyEqualizer();
    applySubtitleLook();

    mpv_set_wakeup_callback(m_mpv, [](void *ctx) {
        QMetaObject::invokeMethod(static_cast<MpvPlayer *>(ctx), &MpvPlayer::processEvents, Qt::QueuedConnection);
    }, this);
    // events queued before the callback was installed do not trigger it
    QMetaObject::invokeMethod(this, &MpvPlayer::processEvents, Qt::QueuedConnection);
}

// ---- commands -------------------------------------------------------------

void MpvPlayer::commandAsync(const QVariantList &args)
{
    if (!m_initialized)
        return;
    NodeBuilder builder;
    mpv_node node = builder.build(args);
    const int err = mpv_command_node_async(m_mpv, 0, &node);
    if (err < 0)
        qCWarning(lcPlayer) << "command" << args.value(0).toString() << "failed:" << mpv_error_string(err);
}

void MpvPlayer::command(const QVariantList &args)
{
    if (!m_initialized)
        return;
    NodeBuilder builder;
    mpv_node node = builder.build(args);
    mpv_node result{};
    const int err = mpv_command_node(m_mpv, &node, &result);
    if (err < 0)
        qCWarning(lcPlayer) << "command" << args.value(0).toString() << "failed:" << mpv_error_string(err);
    mpv_free_node_contents(&result);
}

// (asked for without waiting: closing the video's window sends messages to
// ARIS's, whose thread would be waiting for it, both for ever)
// Listening only: mpv stops decoding the picture (and showing it); the
// sound goes on as it was. Seeing it again takes the same track back up
// (mpv then catches the picture up from the nearest keyframe).
void MpvPlayer::setListenOnly(bool on)
{
    if (on == m_listenOnly || (on && (!m_hasVideo || m_idle)))
        return;
    m_listenOnly = on;
    if (on) {
        m_listenVid = getProperty("vid").toInt();
        commandAsync({QStringLiteral("set"), QStringLiteral("vid"), QStringLiteral("no")});
        m_ambientTimer.stop();
    } else {
        commandAsync({QStringLiteral("set"), QStringLiteral("vid"), m_listenVid > 0 ? QString::number(m_listenVid) : QStringLiteral("auto")});
        m_listenVid = 0;
        if (playing() && m_hasVideo)
            m_ambientTimer.start();
    }
    qCDebug(lcPlayer) << "listen only" << on;
    emit listenOnlyChanged();
}

// a command with named arguments ({"name": "loadfile", "url": …})
void MpvPlayer::commandNamed(const QVariantMap &args)
{
    if (!m_initialized)
        return;
    NodeBuilder builder;
    mpv_node node = builder.build(args);
    mpv_node result{};
    const int err = mpv_command_node(m_mpv, &node, &result);
    if (err < 0)
        qCWarning(lcPlayer) << "command" << args.value(0).toString() << "failed:" << mpv_error_string(err);
    mpv_free_node_contents(&result);
}

// A link from an add-on: shown with `title`, fetched with the `headers` it
// asks for (only for this file), from `start` seconds
void MpvPlayer::openStream(const QString &url, const QString &title, const QVariantMap &headers, double start)
{
    // a MEGA link: what it holds first (its first video)
    if (m_hosts && Hosts::isMega(url)) {
        m_hosts->resolveMega(url, this, [this, url, title, headers, start](const QStringList &urls, const QStringList &names, const QString &error) {
            if (urls.isEmpty()) {
                emit openFailed(tr("The MEGA link did not open: %1.").arg(error));
                emit loadFailed(url, error);
                return;
            }
            openStream(urls.first(), title.isEmpty() ? QFileInfo(names.first()).completeBaseName() : title, headers, start);
        });
        return;
    }
    leaveProtected(false);
    if (m_renderApi && !m_renderReady) {
        open({QUrl(url)});
        return;
    }
    if (m_listenOnly)
        setListenOnly(false);
    saveResume();
    QVariantMap cmd{{QStringLiteral("name"), QStringLiteral("loadfile")},
                    {QStringLiteral("url"), url},
                    {QStringLiteral("flags"), QStringLiteral("replace")}};
    const QString options = streamOptions(url, title, headers, start);
    if (!options.isEmpty())
        cmd.insert(QStringLiteral("options"), options);
    commandNamed(cmd);
    setPaused(false);
}

// protected video: where to (it says back where it is)
static void seekProtected(DrmPlayback *drm, double &time, double duration, double to)
{
    time = std::max(0.0, duration > 0 ? std::min(to, duration - 1) : to);
    drm->seek(time);
}

void *MpvPlayer::protectedLayer() const
{
#ifdef Q_OS_MACOS
    return m_drmActive && m_drm ? m_drm->layer() : nullptr;
#else
    return nullptr;
#endif
}

void MpvPlayer::openProtected(const QVariantMap &stream)
{
    const QString url = stream.value(QStringLiteral("url")).toString();
    if (!m_drm) {
        m_drm = new DrmPlayback(this);
        connect(m_drm, &DrmPlayback::state, this, [this](double t, double d, bool paused, bool buffering, bool seekable) {
            if (!m_drmActive)
                return;
            if (paused != m_paused) {
                m_paused = paused;
                emit pausedChanged();
            }
            if (buffering != m_buffering) {
                m_buffering = buffering;
                emit loadingChanged();
            }
            if (seekable != m_seekable) {
                m_seekable = seekable;
                emit seekableChanged();
            }
            if (d != m_duration) {
                m_duration = d;
                emit durationChanged();
            }
            if (t != m_time) {
                m_time = t;
                emit timeChanged();
            }
        });
        connect(m_drm, &DrmPlayback::started, this, [this](int width, int height) {
            if (!m_drmActive)
                return;
            m_videoWidth = width;
            m_videoHeight = height;
            m_videoAspect = height > 0 ? double(width) / height : 0;
            setLoadingVideo(false);
            setPictureReady(true);
            emit hdrChanged();
            // (the video's window looks at its windows again)
            emit tracksChanged();
        });
        connect(m_drm, &DrmPlayback::tracks, this, [this](const QVariantList &audio, const QVariantList &text) {
            if (!m_drmActive)
                return;
            const auto entries = [this](const QVariantList &list, const QList<Languages::Wanted> &wanted) {
                QVariantList out;
                for (const QVariant &v : list) {
                    const QVariantMap t = v.toMap();
                    const QVariantMap described{{QStringLiteral("id"), t.value(QStringLiteral("id"))},
                                                {QStringLiteral("title"), t.value(QStringLiteral("label"))},
                                                {QStringLiteral("lang"), t.value(QStringLiteral("language"))},
                                                {QStringLiteral("demux-channel-count"), t.value(QStringLiteral("channels"))},
                                                {QStringLiteral("forced"), t.value(QStringLiteral("forced"))}};
                    out.append(QVariantMap{{QStringLiteral("id"), t.value(QStringLiteral("id")).toInt()},
                                           {QStringLiteral("title"), trackTitle(described)},
                                           {QStringLiteral("selected"), t.value(QStringLiteral("selected")).toBool()},
                                           {QStringLiteral("preferred"), Languages::rank(described, wanted)}});
                }
                return out;
            };
            m_audioTracks = entries(audio, m_audioWanted);
            m_subtitleTracks = entries(text, m_subWanted);
            emit tracksChanged();
        });
        connect(m_drm, &DrmPlayback::ended, this, [this] {
            if (!m_drmActive)
                return;
            leaveProtected(true);
            emit endOfFile();
            emit finished();
        });
        connect(m_drm, &DrmPlayback::failed, this, [this](const QString &why) {
            if (!m_drmActive)
                return;
            const QString failedUrl = m_drmUrl;
            leaveProtected(true);
            emit protectedFailed(failedUrl, why);
        });
    }
    if (m_listenOnly)
        setListenOnly(false);
    if (!m_drmActive) {
        saveResume();
        // (how far the last one was watched)
        if (!m_idle)
            emit endOfFile();
        if (!m_idle)
            command({QStringLiteral("stop")});
    }
    m_drmActive = true;
    m_drmUrl = url;
    m_idle = false;
    m_paused = false;
    m_time = m_duration = 0;
    m_seekable = false;
    m_buffering = false;
    m_bufferedEnd = -1;
    m_path = url;
    m_mediaTitle = stream.value(QStringLiteral("title")).toString();
    m_format.clear();
    m_cover = QImage();
    m_customCover = false;
    m_hasVideo = true;
    m_hasAlbumArt = false;
    m_audioTracks.clear();
    m_subtitleTracks.clear();
    m_chapters.clear();
    m_chapterList.clear();
    m_chapter = -1;
    m_videoWidth = m_videoHeight = 0;
    m_videoAspect = 0;
    m_resumedFrom = 0;
    setPictureReady(false);
    setLoadingVideo(true);
    emit protectedVideoChanged();
    emit idleChanged();
    emit pausedChanged();
    emit timeChanged();
    emit durationChanged();
    emit seekableChanged();
    emit bufferedChanged();
    emit coverChanged();
    emit chaptersChanged();
    emit chapterChanged();
    emit tracksChanged();
    emit hdrChanged();
    emit resumedChanged();
    emit metadataChanged();

    QVariantMap s = stream;
    s.insert(QStringLiteral("volume"), std::clamp(m_volume / 100.0, 0.0, 1.0));
    s.insert(QStringLiteral("muted"), m_muted);
    s.insert(QStringLiteral("audioLanguages"), Languages::mpvList(m_audioWanted).split(QLatin1Char(','), Qt::SkipEmptyParts));
    m_drm->open(m_videoHost, s);
#ifdef Q_OS_MACOS
    emit protectedVideoChanged(); // (its layer is there now)
#endif
    emit fileLoaded();
}

void MpvPlayer::leaveProtected(bool toIdle)
{
    if (!m_drmActive)
        return;
    m_drmActive = false;
    m_drm->close();
    m_drmUrl.clear();
    // what mpv has (its own events say what changes from here)
    m_paused = getProperty("pause").toBool();
    m_time = m_duration = 0;
    m_seekable = false;
    m_buffering = false;
    m_audioTracks.clear();
    m_subtitleTracks.clear();
    m_videoWidth = m_videoHeight = 0;
    m_videoAspect = 0;
    setPictureReady(false);
    setLoadingVideo(false);
    if (toIdle) {
        m_idle = true;
        m_hasVideo = false;
        m_path.clear();
        m_mediaTitle.clear();
    }
    emit protectedVideoChanged();
    emit pausedChanged();
    emit timeChanged();
    emit durationChanged();
    emit seekableChanged();
    emit loadingChanged();
    emit tracksChanged();
    emit hdrChanged();
    if (toIdle) {
        emit metadataChanged();
        emit idleChanged();
    }
}

void MpvPlayer::enqueueStream(const QString &url, const QString &title, const QVariantMap &headers, bool next)
{
    if (m_idle) {
        openStream(url, title, headers);
        return;
    }
    QVariantMap cmd{{QStringLiteral("name"), QStringLiteral("loadfile")},
                    {QStringLiteral("url"), url},
                    {QStringLiteral("flags"), QStringLiteral("append")}};
    const QString options = streamOptions(url, title, headers, 0);
    if (!options.isEmpty())
        cmd.insert(QStringLiteral("options"), options);
    commandNamed(cmd);
    if (next)
        command({QStringLiteral("playlist-move"), int(m_queue.size()), m_queuePos + 1});
}

// ---- a video on the web that opens as if it could not be moved through ----------------------

void MpvPlayer::checkStream()
{
    const QString url = m_opening;
    if (!m_initialized || m_idle || url != m_path || !(url.startsWith(QLatin1String("http://")) || url.startsWith(QLatin1String("https://"))))
        return;
    // (a link pasted, or from a list: with no headers of its own)
    auto it = m_opened.find(url);
    if (it == m_opened.end())
        it = m_opened.insert(url, {});
    if (it->checked)
        return;
    const QString format = getProperty("file-format").toString();
    // (a playlist with no end is called seekable too: in what it is given of it)
    if (!format.contains(QLatin1String("hls")) && getProperty("seekable").toBool() && !getProperty("partially-seekable").toBool())
        return; // (as it should be)
    it->checked = true;
    const Opened opened = *it;
    QStringList headers;
    for (auto h = opened.headers.cbegin(); h != opened.headers.cend(); ++h)
        if (!StreamCheck::ofOneRequest(h.key()))
            headers << h.key() + QStringLiteral(": ") + h.value().toString();
    const QString host = QUrl(url).host();
    if (format.contains(QLatin1String("hls"))) {
        StreamCheck::film(url, headers, QDir::tempPath() + QStringLiteral("/aris-lists"), this, [this, url, host, opened](const QString &file) {
            qCWarning(lcPlayer).noquote() << "stream:" << host << (file.isEmpty() ? "a broadcast" : "a film whose list has no end: closed");
            if (file.isEmpty())
                return;
            m_closedLists.insert(url, file);
            if (m_path == url && !m_idle)
                openAgain(opened.start);
        }, [this, url, host] {
            qCWarning(lcPlayer).noquote() << "stream:" << host << "a broadcast after all: its list has grown";
            m_closedLists.remove(url);
            if (m_path == url && !m_idle)
                openAgain(-1);
        });
        return;
    }
    if (!format.contains(QLatin1String("mp4")) && !format.contains(QLatin1String("matroska")) && !format.contains(QLatin1String("avi"))
        && !format.contains(QLatin1String("mpegts")) && !format.contains(QLatin1String("flv")))
        return;
    StreamCheck::pieces(url, headers, this, [this, url, host, opened](bool gives, qint64 size) {
        qCWarning(lcPlayer).noquote() << "stream:" << host << (gives ? "gives pieces, though it does not say so: opened again" : "gives the file only from its beginning");
        if (!gives) {
            if (m_path == url) {
                m_cacheOnly = true;
                m_seekable = true;
                emit seekableChanged();
                m_wholeBytes = size;
            }
            return;
        }
        m_inPieces.insert(url);
        if (m_path == url && !m_idle)
            openAgain(std::max(opened.start, m_time));
    });
}

void MpvPlayer::openAgain(double at)
{
    const qint64 index = getProperty("playlist-pos").toLongLong();
    m_restartAt = at;   // (less than 0: where it begins by itself)
    m_reloading = true;
    emit reloadingChanged();
    command({QStringLiteral("playlist-play-index"), index >= 0 ? QVariant(index) : QVariant(QStringLiteral("current"))});
    QTimer::singleShot(6000, this, [this] {
        if (m_reloading) {
            m_reloading = false;
            emit reloadingChanged();
        }
    });
}

// A file in fragments does not say its length at its beginning; where it cannot be
// read from its end, mpv only knows of what has come. With the file's size, what has
// come says about how long the whole is.
double MpvPlayer::wholeLength(double known)
{
    if (!m_cacheOnly || m_opening != m_path)
        return known;
    if (known > m_duration + 0.5 || m_guess > 0)
        ++m_grew;
    if (m_grew < 3)
        return known;
    const QVariantMap cache = getProperty("demuxer-cache-state").toMap();
    const QVariantList ranges = cache.value(QStringLiteral("seekable-ranges")).toList();
    // (all of it here: what mpv says is so)
    if (m_wholeBytes <= 0 || cache.value(QStringLiteral("eof-cached")).toBool())
        return known;
    if (cache.value(QStringLiteral("bof-cached")).toBool() && ranges.size() == 1) {
        const double span = ranges.first().toMap().value(QStringLiteral("end")).toDouble() - ranges.first().toMap().value(QStringLiteral("start")).toDouble();
        // (what it holds counts what each packet costs to keep, about half a kilobyte: not the file's)
        const double fps = std::clamp(getProperty("container-fps").toDouble(), 0.0, 120.0);
        const double sound = std::clamp(getProperty("audio-params/samplerate").toDouble() / 1024, 0.0, 100.0);
        const double bytes = cache.value(QStringLiteral("total-bytes")).toDouble() - span * (fps + sound) * 550;
        if (span > 20 && bytes > 0) {
            const double guess = span * m_wholeBytes / bytes;
            // (kept still: moved only when it was clearly off)
            if (m_guess <= 0 || std::abs(guess - m_guess) > m_guess * 0.03)
                m_guess = std::round(guess);
        }
    }
    return std::max(known, m_guess);
}

bool MpvPlayer::noFurther(double to)
{
    if (!m_cacheOnly || m_bufferedEnd < 0 || to <= m_bufferedEnd)
        return false;
    emit notice(tr("This server only gives the video from its beginning: you can go as far as it has loaded."));
    return true;
}

QString MpvPlayer::streamOptions(const QString &url, const QString &title, const QVariantMap &headers, double start)
{
    if (m_opened.size() > 400)
        m_opened.clear();
    m_opened.insert(url, {headers, start, false});
    // (a link that asks for headers of its own: the seek bar shows no frames of it)
    if (headers.isEmpty())
        m_guardedLinks.remove(url);
    else
        m_guardedLinks.insert(url);
    // per-file options; each value quoted as %bytes%value (commas and all)
    QStringList options;
    const auto add = [&options](const QString &name, const QString &value) {
        options << name + QLatin1Char('=') + QLatin1Char('%') + QString::number(value.toUtf8().size()) + QLatin1Char('%') + value;
    };
    if (!title.isEmpty())
        add(QStringLiteral("force-media-title"), title);
    if (start > 1)
        add(QStringLiteral("start"), QString::number(start, 'f', 1));
    QStringList fields;
    for (auto it = headers.cbegin(); it != headers.cend(); ++it) {
        const QString value = it.value().toString();
        if (StreamCheck::ofOneRequest(it.key()))
            continue;
        if (it.key().compare(QLatin1String("User-Agent"), Qt::CaseInsensitive) == 0)
            add(QStringLiteral("user-agent"), value);
        else if (it.key().compare(QLatin1String("Referer"), Qt::CaseInsensitive) == 0)
            add(QStringLiteral("referrer"), value);
        else if (!value.contains(QLatin1Char(',')) && !it.key().contains(QLatin1Char(',')))
            fields << it.key() + QStringLiteral(": ") + value;
    }
    if (!fields.isEmpty())
        add(QStringLiteral("http-header-fields"), fields.join(QLatin1Char(',')));
    return options.join(QLatin1Char(','));
}

void MpvPlayer::setProperty(const char *name, const QVariant &value)
{
    if (!m_initialized)
        return;
    NodeBuilder builder;
    mpv_node node = builder.build(value);
    const int err = mpv_set_property(m_mpv, name, MPV_FORMAT_NODE, &node);
    if (err < 0)
        qCDebug(lcPlayer) << "set" << name << value << "failed:" << mpv_error_string(err);
}

QVariant MpvPlayer::getProperty(const char *name) const
{
    if (!m_initialized)
        return {};
    mpv_node node{};
    if (mpv_get_property(m_mpv, name, MPV_FORMAT_NODE, &node) < 0)
        return {};
    const QVariant v = nodeToVariant(&node);
    mpv_free_node_contents(&node);
    return v;
}

void MpvPlayer::setRenderReady()
{
    if (m_renderReady)
        return;
    m_renderReady = true;
    if (!m_pending.isEmpty()) {
        const QList<QUrl> pending = m_pending;
        m_pending.clear();
        open(pending);
    }
}

void MpvPlayer::open(const QList<QUrl> &urls, bool append)
{
    // MEGA links: what they hold (a folder: its videos, in order), then all
    // of it in its place in the queue
    if (m_hosts) {
        for (qsizetype i = 0; i < urls.size(); ++i) {
            const QString link = urls.at(i).toString();
            if (!Hosts::isMega(link))
                continue;
            m_hosts->resolveMega(link, this, [this, urls, i, append, link](const QStringList &found, const QStringList &, const QString &error) {
                if (!found.isEmpty() && !append && i == 0)
                    m_settings->addRecent(link);
                QList<QUrl> next = urls.mid(0, i);
                for (const QString &f : found)
                    next << QUrl(f);
                if (found.isEmpty())
                    emit openFailed(tr("The MEGA link did not open: %1.").arg(error));
                next += urls.mid(i + 1);
                if (!next.isEmpty())
                    open(next, append);
            });
            return;
        }
    }
    // (protected video gives way: to a torrent, idle until its files come)
    if (m_drmActive && !urls.isEmpty())
        leaveProtected(m_torrents && TorrentEngine::isTorrent(urls.first()));
    if (m_renderApi && !m_renderReady) {
        // the video output needs the render context of the video item
        if (!append)
            m_pending.clear();
        m_pending += urls;
        return;
    }
    // a torrent: its files play once it says which there are (playTorrentFiles)
    for (const QUrl &url : urls) {
        if (m_torrents && TorrentEngine::isTorrent(url)) {
            if (!append)
                saveResume();
            m_torrents->open(url);
            return;
        }
    }
    // something new to play is seen (going on through the queue is not)
    if (!append && m_listenOnly)
        setListenOnly(false);
    bool first = true;
    for (const QUrl &url : urls) {
        const QString target = url.isLocalFile() ? QDir::toNativeSeparators(url.toLocalFile()) : url.toString();
        if (target.isEmpty())
            continue;
        const bool replace = first && !append;
        if (replace)
            saveResume();
        // music always starts from the beginning (also what older versions saved)
        if (isMusicPath(target))
            command({QStringLiteral("delete-watch-later-config"), target});
        command({QStringLiteral("loadfile"), target, replace ? QStringLiteral("replace") : QStringLiteral("append-play")});
        if (first && url.scheme() != QLatin1String(Hosts::kMegaProtocol))
            m_settings->addRecent(url.toString());
        first = false;
    }
    if (!append)
        setPaused(false);
}

void MpvPlayer::playTorrentFiles(const QList<QUrl> &files, int start)
{
    if (files.isEmpty())
        return;
    leaveProtected(false);
    start = std::clamp(start, 0, int(files.size()) - 1);
    const auto target = [](const QUrl &u) { return u.toString(QUrl::FullyEncoded); };
    setProperty("autocreate-playlist", QStringLiteral("no"));
    // the chosen one first (it starts downloading at once), the others put
    // back in their order around it
    command({QStringLiteral("loadfile"), target(files.at(start)), QStringLiteral("replace")});
    for (int i = 0; i < files.size(); ++i)
        if (i != start)
            command({QStringLiteral("loadfile"), target(files.at(i)), QStringLiteral("append")});
    for (int k = 0; k < start; ++k)
        command({QStringLiteral("playlist-move"), QString::number(k + 1), QString::number(k)});
    m_settings->addRecent(target(files.at(start)));
    setPaused(false);
}

void MpvPlayer::setTorrentEngine(TorrentEngine *engine)
{
    m_torrents = engine;
    connect(engine, &TorrentEngine::ready, this, [this](const QList<QUrl> &files, int start, const QString &) {
        playTorrentFiles(files, start);
    });
    // mpv reads the torrent's files through the engine
    struct Cookie { std::shared_ptr<TorrentEngine::Stream> stream; };
    mpv_stream_cb_add_ro(m_mpv, TorrentEngine::kProtocol, engine, [](void *user, char *uri, mpv_stream_cb_info *info) -> int {
        auto *e = static_cast<TorrentEngine *>(user);
        auto stream = e->openStream(QString::fromUtf8(uri));
        if (!stream)
            return MPV_ERROR_LOADING_FAILED;
        info->cookie = new Cookie{stream};
        info->read_fn = [](void *c, char *buf, uint64_t n) -> int64_t {
            return TorrentEngine::read(static_cast<Cookie *>(c)->stream.get(), buf, n);
        };
        info->seek_fn = [](void *c, int64_t offset) -> int64_t {
            const int64_t r = TorrentEngine::seek(static_cast<Cookie *>(c)->stream.get(), offset);
            return r < 0 ? MPV_ERROR_GENERIC : r;
        };
        info->size_fn = [](void *c) -> int64_t { return TorrentEngine::size(static_cast<Cookie *>(c)->stream.get()); };
        info->close_fn = [](void *c) { delete static_cast<Cookie *>(c); };
        info->cancel_fn = [](void *c) { TorrentEngine::cancel(static_cast<Cookie *>(c)->stream.get()); };
        return 0;
    });
}

void MpvPlayer::setHosts(Hosts *hosts)
{
    m_hosts = hosts;
    // mpv reads MEGA's files through it
    struct Cookie { std::shared_ptr<Hosts::Stream> stream; };
    mpv_stream_cb_add_ro(m_mpv, Hosts::kMegaProtocol, hosts, [](void *, char *uri, mpv_stream_cb_info *info) -> int {
        auto stream = Hosts::openStream(QString::fromUtf8(uri));
        if (!stream)
            return MPV_ERROR_LOADING_FAILED;
        info->cookie = new Cookie{stream};
        info->read_fn = [](void *c, char *buf, uint64_t n) -> int64_t { return Hosts::read(static_cast<Cookie *>(c)->stream.get(), buf, n); };
        info->seek_fn = [](void *c, int64_t offset) -> int64_t {
            const int64_t r = Hosts::seek(static_cast<Cookie *>(c)->stream.get(), offset);
            return r < 0 ? MPV_ERROR_GENERIC : r;
        };
        info->size_fn = [](void *c) -> int64_t { return Hosts::size(static_cast<Cookie *>(c)->stream.get()); };
        info->close_fn = [](void *c) {
            Hosts::close(static_cast<Cookie *>(c)->stream.get());
            delete static_cast<Cookie *>(c);
        };
        info->cancel_fn = [](void *c) { Hosts::cancel(static_cast<Cookie *>(c)->stream.get()); };
        return 0;
    });
}

// (once mpv runs: it takes no commands before)
void MpvPlayer::loadPagesScript()
{
    // websites' pages: mpv's own script for them, with yt-dlp run here
    // (mpv takes scripts from files only)
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    const QString script = dir + QStringLiteral("/aris_pages.lua");
    QFile source(QStringLiteral(":/mpv/aris_pages.lua")), copy(script);
    if (QDir().mkpath(dir) && source.open(QIODevice::ReadOnly) && copy.open(QIODevice::WriteOnly | QIODevice::Truncate) && copy.write(source.readAll()) > 0) {
        copy.close();
        command({QStringLiteral("load-script"), QDir::toNativeSeparators(script)});
    } else {
        qCWarning(lcPlayer) << "the websites' script is not there" << script;
    }
}

// a page to open: what yt-dlp says of it, back to the script
void MpvPlayer::pageAsked(const QString &id, const QString &url, const QString &format, bool wanted)
{
    const auto answer = [this, id](const QByteArray &json) {
        commandAsync({QStringLiteral("script-message-to"), QStringLiteral("aris_pages"), QStringLiteral("aris-page-read"), id,
                      json.isEmpty() ? QStringLiteral("1") : QStringLiteral("0"), QString::fromUtf8(json)});
    };
    if (!m_hosts || !m_hosts->helperReady()) {
        // (a queue of them: yt-dlp offered once, not each one failing)
        // (asked of mpv: at the first one the queue is not here yet)
        int64_t count = 0;
        mpv_get_property(m_mpv, "playlist-count", MPV_FORMAT_INT64, &count);
        if (m_hosts && wanted && count > 1) {
            command({QStringLiteral("stop"), QStringLiteral("keep-playlist")});
            m_hosts->openPage(url);
        }
        answer({});
        return;
    }
    if (wanted) {
        m_page = url;
        m_pageFormat = format;
        setLoadingVideo(true);
    }
    m_hosts->readPage(url, format, id, [this, answer, url, wanted](const QByteArray &json, const QString &why, bool all) {
        if (json.isEmpty() && wanted) {
            m_page.clear();
            // (an add-on's: the add-on's own words)
            const bool addon = m_queueInfoProvider && !m_queueInfoProvider(url).isEmpty();
            const QString name = title();
            const bool queue = m_queue.size() > 1;
            // the others would fare the same: it stops here, not at the end
            // of the queue
            if (queue && (all || ++m_pagesFailed >= 4)) {
                m_pagesFailed = 0;
                command({QStringLiteral("stop"), QStringLiteral("keep-playlist")});
            }
            if (!addon)
                emit openFailed(tr("%1 did not open: %2.").arg(name, why));
        }
        answer(json);
    });
}

// the next one in the queue read ahead: it starts at once
void MpvPlayer::prepareNextPage()
{
    if (!m_hosts || m_page.isEmpty() || m_queuePos < 0 || m_queuePos + 1 >= m_queue.size())
        return;
    const QString next = m_queue.at(m_queuePos + 1).toMap().value(QStringLiteral("filename")).toString();
    if (Hosts::isWebPage(next) && QUrl(next).host() == QUrl(m_page).host())
        m_hosts->readPage(next, m_pageFormat, QStringLiteral("ahead"), {});
}

void MpvPlayer::setLoadingVideo(bool loading)
{
    if (loading == m_loadingVideo)
        return;
    m_loadingVideo = loading;
    emit loadingChanged();
}

void MpvPlayer::setPictureReady(bool ready)
{
    if (!ready)
        m_pictureFrom = -1;
    if (ready == m_pictureReady)
        return;
    m_pictureReady = ready;
    emit pictureReadyChanged();
}

void MpvPlayer::openExternal(const QList<QUrl> &urls)
{
    const bool folder = m_settings->folderPlaylist() && urls.size() == 1 && urls.first().isLocalFile()
                        && QFileInfo(urls.first().toLocalFile()).isFile();
    if (m_initialized) {
        // mpv makes the folder (same kind of files) the queue, starting at this one
        setProperty("autocreate-playlist", folder ? QStringLiteral("same") : QStringLiteral("no"));
        // (its neighbours alone: not what is in the folders beside it, where
        // after the last one it went into anything, a picture or a text)
        setProperty("directory-mode", folder ? QStringLiteral("ignore") : QStringLiteral("auto"));
        m_folderPlaylistArmed = folder;
    }
    open(urls);
}

int MpvPlayer::sleepTimer() const
{
    if (m_sleepAtEnd)
        return -1;
    if (!m_sleepTimer.isActive())
        return 0;
    return std::max(1, (m_sleepTimer.remainingTime() + 59999) / 60000);
}

void MpvPlayer::setSleepTimer(int minutes)
{
    m_sleepAtEnd = minutes < 0;
    if (minutes > 0) {
        m_sleepTimer.start(minutes * 60000);
        m_sleepTick.start();
    } else {
        m_sleepTimer.stop();
        m_sleepTick.stop();
    }
    emit sleepTimerChanged();
}

// the white of the desktop on an HDR display, in nits (Windows: "SDR content
// brightness"); the usual one when it cannot be told
static double desktopWhite()
{
#ifdef Q_OS_WIN
    UINT32 paths = 0, modes = 0;
    if (GetDisplayConfigBufferSizes(QDC_ONLY_ACTIVE_PATHS, &paths, &modes) == ERROR_SUCCESS) {
        std::vector<DISPLAYCONFIG_PATH_INFO> p(paths);
        std::vector<DISPLAYCONFIG_MODE_INFO> m(modes);
        if (QueryDisplayConfig(QDC_ONLY_ACTIVE_PATHS, &paths, p.data(), &modes, m.data(), nullptr) == ERROR_SUCCESS) {
            double white = 0;
            for (UINT32 i = 0; i < paths; ++i) {
                DISPLAYCONFIG_SDR_WHITE_LEVEL level{};
                level.header.type = DISPLAYCONFIG_DEVICE_INFO_GET_SDR_WHITE_LEVEL;
                level.header.size = sizeof(level);
                level.header.adapterId = p[i].targetInfo.adapterId;
                level.header.id = p[i].targetInfo.id;
                // (1000 is 80 nits: a display with no HDR on)
                if (DisplayConfigGetDeviceInfo(&level.header) == ERROR_SUCCESS)
                    white = std::max(white, level.SDRWhiteLevel / 1000.0 * 80.0);
            }
            if (white > 80)
                return white;
        }
    }
#endif
    return 203;
}

void MpvPlayer::applySubtitleLook()
{
    if (!m_initialized)
        return;
    const QString style = m_settings->subtitleStyle();
    const QString font = m_settings->subtitleFont();
    QString color = m_settings->subtitleColor();
    if (!QColor::isValidColorName(color))
        color = QStringLiteral("#FFFFFF");
    const QString back = m_settings->subtitleBack();
    // (readable whatever was chosen: on paper, dark ink when the color is
    // light; on the dark, white when it is dark; as the bubbles do)
    if (style == u"box") {
        const QColor c(color);
        const double lum = 0.2126 * c.redF() + 0.7152 * c.greenF() + 0.0722 * c.blueF();
        if (back == u"paper" && lum > 0.62)
            color = QStringLiteral("#1F1B24");
        else if (back != u"paper" && lum < 0.3)
            color = QStringLiteral("#FFFFFF");
    }
    // (the typefaces Windows and macOS both have; elsewhere, the closest)
    const QString face = font == u"serif" ? QStringLiteral("Georgia") : font == u"mono" ? QStringLiteral("Courier New")
                       : font == u"comic" ? QStringLiteral("Comic Sans MS") : QStringLiteral("sans-serif");
    const QString backColor = back == u"black" ? QStringLiteral("#FF000000") : back == u"paper" ? QStringLiteral("#F2FBF8F3")
                                                                              : QStringLiteral("#C0140F1C");
    setProperty("sub-font", face);
    // how bright: on an HDR picture, in nits (the desktop's white, more or
    // less of it; subtitles that are pictures, as Blu-ray's, as much less or
    // more than usual); on any other, their colors dimmed
    const int light = std::clamp(m_settings->subtitleLight(), 20, 300);
    const bool nits = hdrOutput();
    setProperty("sub-hdr-peak", light == 100 ? QStringLiteral("auto") : QString::number(std::clamp(int(std::lround(desktopWhite() * light / 100.0)), 10, 10000)));
    setProperty("image-subs-hdr-peak", QString::number(std::clamp(int(std::lround(1000.0 * light / 100.0)), 10, 10000)));
    const auto dimmed = [&](const QString &name) {
        if (nits || light >= 100)
            return name;
        QColor c(name);
        const double f = std::pow(light / 100.0, 1 / 2.2);
        c.setRgbF(float(c.redF() * f), float(c.greenF() * f), float(c.blueF() * f), c.alphaF());
        return c.name(QColor::HexArgb).toUpper();
    };
    if (m_subFontSize <= 0)
        m_subFontSize = getProperty("sub-font-size").toDouble();
    if (m_subFontSize > 0)
        setProperty("sub-font-size", m_subFontSize * std::clamp(m_settings->subtitleSize(), 40, 250) / 100.0);
    setProperty("sub-pos", 100.0 - std::clamp(m_settings->subtitleRise(), 0, 80));
    // (a track with a look of its own, ASS: kept, or this one in its place;
    // what has a place on the picture, a sign translated, keeps its own)
    setProperty("sub-ass-override", m_settings->subtitleOwnLook() ? QStringLiteral("scale") : QStringLiteral("force"));
    if (style == u"bubble") {
        // (ARIS draws them, in their bubble: mpv's own text, none; the signs
        // of a styled track, and one that keeps its look, mpv draws)
        setProperty("sub-border-style", QStringLiteral("outline-and-shadow"));
        setProperty("sub-color", QStringLiteral("#00000000"));
        setProperty("sub-outline-color", QStringLiteral("#00000000"));
        setProperty("sub-back-color", QStringLiteral("#00000000"));
        setProperty("sub-outline-size", 0.0);
        setProperty("sub-shadow-offset", 0.0);
    } else if (style == u"box") {
        setProperty("sub-border-style", QStringLiteral("background-box"));
        setProperty("sub-color", dimmed(color));
        setProperty("sub-back-color", dimmed(backColor));
        setProperty("sub-outline-size", 6.0);
        setProperty("sub-shadow-offset", 0.0);
    } else {
        setProperty("sub-border-style", QStringLiteral("outline-and-shadow"));
        setProperty("sub-color", dimmed(color));
        setProperty("sub-outline-color", QStringLiteral("#FF000000"));
        setProperty("sub-back-color", QStringLiteral("#80000000"));
        setProperty("sub-outline-size", 3.0);
        setProperty("sub-shadow-offset", 1.0);
    }
}

void MpvPlayer::applyNightMode()
{
    if (!m_initialized)
        return;
    // dynamic range compression: quiet dialogue up, loud effects down
    command({QStringLiteral("af"), QStringLiteral("remove"), QStringLiteral("@night")});
    if (m_settings->nightMode() && !m_bitstream)
        command({QStringLiteral("af"), QStringLiteral("add"), QStringLiteral("@night:lavfi=[dynaudnorm=f=250:g=31:p=0.6:m=8]")});
}

// ---- Get Info -------------------------------------------------------------

static bool samePath(const QString &a, const QString &b)
{
    const QString x = QDir::cleanPath(QDir::fromNativeSeparators(a));
    const QString y = QDir::cleanPath(QDir::fromNativeSeparators(b));
#ifdef Q_OS_WIN
    return x.compare(y, Qt::CaseInsensitive) == 0;
#else
    return x == y;
#endif
}

void MpvPlayer::releaseFile(const QString &path, std::function<void()> whileReleased)
{
    if (m_idle || !samePath(m_path, path)) {
        whileReleased();
        return;
    }
    const double at = m_time;
    const bool paused = m_paused;
    const qint64 index = getProperty("playlist-pos").toLongLong();
    // the entry stays in the queue; mpv closes the file
    m_reloading = true;
    emit reloadingChanged();
    command({QStringLiteral("stop"), QStringLiteral("keep-playlist")});
    auto *wait = new QTimer(this);
    auto *elapsed = new QElapsedTimer;
    elapsed->start();
    wait->setInterval(40);
    connect(wait, &QTimer::timeout, this, [this, wait, elapsed, whileReleased, at, paused, index] {
        if (!m_idle && elapsed->elapsed() < 3000)
            return;
        wait->stop();
        wait->deleteLater();
        delete elapsed;
        whileReleased();
        m_restartAt = at;
        setPaused(paused);
        command({QStringLiteral("playlist-play-index"), index >= 0 ? QVariant(index) : QVariant(QStringLiteral("current"))});
        // done when it plays again (or after a while, if it does not)
        QTimer::singleShot(4000, this, [this] {
            // the same file again (repeat, a one-item queue) keeps no
            // "path" change: its cover is read again here
            if (m_cover.isNull())
                loadFileCover();
            if (m_reloading) {
                m_reloading = false;
                emit reloadingChanged();
            }
        });
    });
    wait->start();
}

// songs: the cover straight from the file (embedded picture, or cover.jpg
// next to it), read with FFmpeg on a worker thread, instead of a screenshot of
// mpv's picture that can come too early (and miss) on a quick reload
void MpvPlayer::loadFileCover()
{
    if (m_path.isEmpty() || m_customCover || !isMusicPath(m_path) || !QFileInfo(m_path).isFile())
        return;
    const QString path = m_path;
    QPointer<MpvPlayer> self(this);
    QThreadPool::globalInstance()->start([self, path] {
        const QImage image = Thumbnailer::frameAt(path, -1, 0, 1600);
        if (image.isNull())
            return;
        QMetaObject::invokeMethod(self, [self, path, image] {
            if (!self || self->m_path != path || self->m_customCover)
                return;
            self->m_cover = image;
            self->m_customCover = true; // known from the file: track changes keep it
            ++self->m_coverSerial;
            emit self->coverChanged();
        }, Qt::QueuedConnection);
    });
}

void MpvPlayer::reloadCover(const QString &path)
{
    if (m_idle || !samePath(m_path, path))
        return;
    const QImage custom = Thumbnailer::coverOverride(m_path, 1600);
    m_customCover = !custom.isNull();
    m_cover = custom;
    ++m_coverSerial;
    emit coverChanged();
    if (m_cover.isNull())
        loadFileCover();
    if (m_cover.isNull() && m_hasAlbumArt)
        grabCover();
}

// ---- sound ------------------------------------------------------------------

void MpvPlayer::applyAudio()
{
    if (!m_initialized)
        return;
    const QString device = m_settings->audioDevice().isEmpty() ? QStringLiteral("auto") : m_settings->audioDevice();
    const QString channels = m_settings->audioChannels().isEmpty() ? QStringLiteral("auto-safe") : m_settings->audioChannels();
    const QString spdif = m_settings->audioPassthrough() ? QStringLiteral("ac3,eac3,dts,dts-hd,truehd") : QString();
    const bool exclusive = m_settings->audioExclusive();
    // what needs the output opened again (only when it changed)
    const bool reopen = getProperty("audio-device").toString() != device
                        || getProperty("audio-exclusive").toBool() != exclusive
                        || getProperty("audio-spdif").toString() != spdif
                        || getProperty("audio-channels").toString() != channels;
    setProperty("audio-device", device);
    setProperty("audio-exclusive", exclusive);
    setProperty("audio-spdif", spdif);
    setProperty("audio-channels", channels);
    setProperty("volume-max", double(std::clamp(m_settings->volumeMax(), 100, 200)));
    setProperty("replaygain", QStringList{QStringLiteral("no"), QStringLiteral("track"), QStringLiteral("album")}
                                  .value(m_settings->replayGain(), QStringLiteral("no")));
    setProperty("gapless-audio", m_settings->gapless() ? QStringLiteral("weak") : QStringLiteral("no"));
    setProperty("audio-pitch-correction", m_settings->pitchCorrection());
    // passthrough turned on or off: the sound filters follow first
    if (updateBitstream(getProperty("current-tracks/audio/codec").toString())) {
        applyEqualizer();
        applyNightMode();
    }
    if (reopen && !m_idle)
        command({QStringLiteral("ao-reload")});
    // above the new highest volume: down to it
    if (m_volume / 100.0 > maxVolume())
        setVolume(maxVolume());
}

static const int kEqualizerBands[] = {31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000};

QVariantList MpvPlayer::equalizerBands() const
{
    QVariantList out;
    for (int hz : kEqualizerBands)
        out.append(hz);
    return out;
}

QVariantList MpvPlayer::equalizerPresets() const
{
    struct Preset { const char *id; const char *name; std::array<double, 10> gains; };
    // dB for 31 Hz .. 16 kHz
    static const Preset presets[] = {
        {"flat", QT_TR_NOOP("Flat"), {0, 0, 0, 0, 0, 0, 0, 0, 0, 0}},
        {"bass", QT_TR_NOOP("Bass Boost"), {6, 5, 4, 2.5, 1, 0, 0, 0, 0, 0}},
        {"bassless", QT_TR_NOOP("Bass Reducer"), {-6, -5, -4, -2.5, -1, 0, 0, 0, 0, 0}},
        {"treble", QT_TR_NOOP("Treble Boost"), {0, 0, 0, 0, 0, 1, 2.5, 4, 5, 6}},
        {"vocal", QT_TR_NOOP("Vocal"), {-2, -2, -1, 1, 3, 4, 3.5, 2, 0, -1}},
        {"spoken", QT_TR_NOOP("Spoken Word"), {-4, -3, -1, 1, 3, 4.5, 4.5, 3, 1, -2}},
        {"pop", QT_TR_NOOP("Pop"), {-1.5, -1, 0, 2, 4, 4, 2, 0, -1, -1.5}},
        {"rock", QT_TR_NOOP("Rock"), {5, 4, 3, 1.5, -0.5, -1, 0.5, 2.5, 3.5, 4.5}},
        {"electronic", QT_TR_NOOP("Electronic"), {4, 3.5, 1, 0, -2, 2, 1, 1, 3.5, 4.5}},
        {"hiphop", QT_TR_NOOP("Hip-Hop"), {5, 4, 1.5, 3, -1, -1, 1.5, -0.5, 2, 3}},
        {"jazz", QT_TR_NOOP("Jazz"), {4, 3, 1.5, 2, -1.5, -1.5, 0, 1.5, 3, 3.5}},
        {"classical", QT_TR_NOOP("Classical"), {4.5, 3.5, 3, 2.5, -1.5, -1.5, 0, 2, 3, 3.5}},
        {"acoustic", QT_TR_NOOP("Acoustic"), {4.5, 4.5, 3.5, 1, 1.5, 1.5, 3, 3.5, 3, 1.5}},
        {"loudness", QT_TR_NOOP("Loudness"), {6, 4, 0, 0, -2, 0, -1, -5, 5, 1}},
        {"small", QT_TR_NOOP("Small Speakers"), {5.5, 4.5, 3.5, 2.5, 1, 0, -1, -2, -2.5, -3}},
        {"night", QT_TR_NOOP("Late Night"), {-3, -2, 0, 1.5, 3, 3, 2, 0.5, -1, -2}},
    };
    QVariantList out;
    for (const Preset &p : presets) {
        QVariantList gains;
        for (double g : p.gains)
            gains.append(g);
        out.append(QVariantMap{{QStringLiteral("id"), QString::fromLatin1(p.id)},
                               {QStringLiteral("name"), tr(p.name)},
                               {QStringLiteral("gains"), gains}});
    }
    return out;
}

static QList<double> parseGains(const QString &text)
{
    QList<double> gains;
    for (const QString &part : text.split(QLatin1Char(',')))
        gains.append(std::clamp(part.trimmed().toDouble(), -12.0, 12.0));
    while (gains.size() < 10)
        gains.append(0);
    return gains.mid(0, 10);
}

void MpvPlayer::setEqualizerBand(int band, double gain)
{
    if (band < 0 || band >= 10)
        return;
    QList<double> gains = parseGains(m_settings->equalizerGains());
    gains[band] = std::round(std::clamp(gain, -12.0, 12.0) * 2.0) / 2.0;  // half dB steps
    QStringList parts;
    for (double g : gains)
        parts.append(QString::number(g));
    m_settings->setEqualizerPreset(QStringLiteral("custom"));
    m_settings->setEqualizerGains(parts.join(QLatin1Char(',')));
    if (!m_settings->equalizer())
        m_settings->setEqualizer(true);
}

void MpvPlayer::setEqualizerPreset(const QString &id)
{
    for (const QVariant &v : equalizerPresets()) {
        const QVariantMap p = v.toMap();
        if (p.value(QStringLiteral("id")).toString() != id)
            continue;
        QStringList parts;
        for (const QVariant &g : p.value(QStringLiteral("gains")).toList())
            parts.append(QString::number(g.toDouble()));
        m_settings->setEqualizerPreset(id);
        m_settings->setEqualizerGains(parts.join(QLatin1Char(',')));
        m_settings->setEqualizer(id != u"flat");
        // the gains may be the same as before; the switch may have changed
        applyEqualizer();
        return;
    }
}

QString MpvPlayer::expectedAudioCodec() const
{
    const QVariantList tracks = getProperty("track-list").toList();
    QString first;
    for (const QVariant &t : tracks) {
        const QVariantMap track = t.toMap();
        if (track.value(QStringLiteral("type")).toString() != u"audio")
            continue;
        const QString codec = track.value(QStringLiteral("codec")).toString();
        if (track.value(QStringLiteral("selected")).toBool() || track.value(QStringLiteral("default")).toBool())
            return codec;
        if (first.isEmpty())
            first = codec;
    }
    return first;
}

bool MpvPlayer::updateBitstream(const QString &codec)
{
    // the codecs passthrough sends (audio-spdif), when it is on
    static const QStringList encoded{QStringLiteral("ac3"), QStringLiteral("eac3"), QStringLiteral("dts"),
                                     QStringLiteral("dts-hd"), QStringLiteral("truehd")};
    const bool bitstream = m_settings->audioPassthrough() && encoded.contains(codec.toLower());
    if (bitstream == m_bitstream)
        return false;
    m_bitstream = bitstream;
    emit audioBitstreamChanged();
    return true;
}

void MpvPlayer::applyEqualizer()
{
    if (!m_initialized)
        return;
    m_equalizerTimer.stop();
    command({QStringLiteral("af"), QStringLiteral("remove"), QStringLiteral("@eq")});
    if (!m_settings->equalizer() || m_bitstream)
        return;
    const QList<double> gains = parseGains(m_settings->equalizerGains());
    QStringList chain;
    double boost = 0;
    for (int i = 0; i < 10; ++i) {
        // a band above what the sample rate can carry is refused by FFmpeg
        if (m_sampleRate > 0 && kEqualizerBands[i] * 2.2 > m_sampleRate)
            continue;
        boost = std::max(boost, gains.at(i));
        if (gains.at(i) != 0)
            chain.append(QStringLiteral("equalizer=f=%1:t=o:w=1:g=%2").arg(kEqualizerBands[i]).arg(gains.at(i)));
    }
    if (chain.isEmpty())
        return;
    // headroom for the boosted bands, so loud music does not clip
    if (boost > 0)
        chain.prepend(QStringLiteral("volume=%1dB").arg(-boost * 0.6, 0, 'f', 1));
    command({QStringLiteral("af"), QStringLiteral("add"), QStringLiteral("@eq:lavfi=[%1]").arg(chain.join(QLatin1Char(',')))});
}

void MpvPlayer::sampleAmbient()
{
    if (!m_hasVideo || m_listenOnly || m_idle || m_ambientBusy)
        return;
    if (!m_ambientTimer.isActive() && playing())
        m_ambientTimer.start();
    const QString path = m_path;
    if (!QFileInfo(path).isFile())
        return;
    // decoded off the GUI thread (FFmpeg, HDR tone mapped like the thumbnails)
    m_ambientBusy = true;
    const int request = ++m_ambientRequest;
    const double at = m_time;
    QPointer<MpvPlayer> self(this);
    QThreadPool::globalInstance()->start([self, path, at, request] {
        const QImage frame = Thumbnailer::frameAt(path, at, 0.0, 48);
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, frame, request] {
            if (!self)
                return;
            self->m_ambientBusy = false;
            if (request == self->m_ambientRequest && !frame.isNull() && self->m_hasVideo)
                self->setAmbient(frame);
        }, Qt::QueuedConnection);
    });
}

void MpvPlayer::setAmbient(const QImage &image)
{
    const QImage small = image.convertToFormat(QImage::Format_RGB32)
                              .scaled(24, 14, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
    // the average, and an average that favours the vivid colors (a gray
    // average of a colorful picture would tint the glass with nothing)
    double r = 0, g = 0, b = 0, vr = 0, vg = 0, vb = 0, vw = 0;
    const int n = small.width() * small.height();
    for (int y = 0; y < small.height(); ++y) {
        const QRgb *line = reinterpret_cast<const QRgb *>(small.constScanLine(y));
        for (int x = 0; x < small.width(); ++x) {
            const double pr = qRed(line[x]) / 255.0, pg = qGreen(line[x]) / 255.0, pb = qBlue(line[x]) / 255.0;
            r += pr; g += pg; b += pb;
            const double sat = std::max({pr, pg, pb}) - std::min({pr, pg, pb});
            const double w = 0.05 + sat * sat;
            vr += pr * w; vg += pg * w; vb += pb * w; vw += w;
        }
    }
    if (n == 0)
        return;
    r /= n; g /= n; b /= n;
    vr /= vw; vg /= vw; vb /= vw;
    const QColor color = QColor::fromRgbF(float(0.45 * r + 0.55 * vr), float(0.45 * g + 0.55 * vg), float(0.45 * b + 0.55 * vb));
    const qreal luma = 0.2126 * r + 0.7152 * g + 0.0722 * b;
    if (color == m_ambientColor && qFuzzyCompare(luma, m_ambientLuma))
        return;
    m_ambientColor = color;
    m_ambientLuma = luma;
    emit ambientChanged();
}

QUrl MpvPlayer::url() const
{
    if (m_path.isEmpty())
        return {};
    if (QFileInfo(m_path).isAbsolute() && QFileInfo::exists(m_path))
        return QUrl::fromLocalFile(m_path);
    return QUrl(m_path);
}

void MpvPlayer::openAt(const QList<QUrl> &urls, int index)
{
    if (index <= 0 || index >= urls.size() || (m_renderApi && !m_renderReady)) {
        QList<QUrl> rotated = urls;
        if (index > 0 && index < urls.size())
            rotated = urls.mid(index) + urls.mid(0, index);
        open(rotated);
        return;
    }
    // start with the chosen file right away, then put the others around it
    QList<QUrl> rest = urls.mid(0, index) + urls.mid(index + 1);
    open({urls.at(index)});
    open(rest, true);
    command({QStringLiteral("playlist-move"), 0, index + 1});
}

void MpvPlayer::setOption(const QString &name, const QVariant &value)
{
    // (without waiting for it: while the video's window is being moved or
    // closed mpv waits for this thread, which must not be waiting for mpv)
    if (!m_initialized)
        return;
    NodeBuilder builder;
    mpv_node node = builder.build(value);
    const int err = mpv_set_property_async(m_mpv, 0, name.toUtf8().constData(), MPV_FORMAT_NODE, &node);
    if (err < 0)
        qCDebug(lcPlayer) << "set" << name << value << "failed:" << mpv_error_string(err);
}

void MpvPlayer::adjust(const QString &name, double delta)
{
    command({QStringLiteral("add"), name, delta});
}

void MpvPlayer::run(const QVariantList &args)
{
    command(args);
}

QString MpvPlayer::screenshot(bool withSubtitles)
{
    if (!m_initialized || !m_hasVideo)
        return {};
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::PicturesLocation) + QStringLiteral("/ARIS");
    QDir().mkpath(dir);
    QString base = title();
    base.replace(QRegularExpression(QStringLiteral("[\\\\/:*?\"<>|]")), QStringLiteral("_"));
    const int t = int(m_time);
    const QString file = QStringLiteral("%1/%2 %3-%4-%5.png").arg(dir, base.left(80))
                             .arg(t / 3600, 2, 10, QLatin1Char('0'))
                             .arg((t / 60) % 60, 2, 10, QLatin1Char('0'))
                             .arg(t % 60, 2, 10, QLatin1Char('0'));
    command({QStringLiteral("screenshot-to-file"), QDir::toNativeSeparators(file),
             withSubtitles ? QStringLiteral("subtitles") : QStringLiteral("video")});
    return file;
}

void MpvPlayer::frameStep(bool back)
{
    command({back ? QStringLiteral("frame-back-step") : QStringLiteral("frame-step")});
}

void MpvPlayer::cycleAbLoop()
{
    command({QStringLiteral("ab-loop")});
}

void MpvPlayer::jumpTo(double seconds)
{
    if (m_drmActive) {
        if (m_seekable) {
            seekProtected(m_drm, m_time, m_duration, seconds);
            emit timeChanged();
        }
        return;
    }
    noteSeek(std::max(0.0, seconds));
    command({QStringLiteral("seek"), std::max(0.0, seconds), QStringLiteral("absolute+exact")});
}

static QString target(const QUrl &url)
{
    return url.isLocalFile() ? QDir::toNativeSeparators(url.toLocalFile()) : url.toString();
}

void MpvPlayer::enqueue(const QList<QUrl> &urls)
{
    if (m_idle) {
        open(urls);
        return;
    }
    for (const QUrl &url : urls)
        command({QStringLiteral("loadfile"), target(url), QStringLiteral("append")});
}

void MpvPlayer::playNext(const QList<QUrl> &urls)
{
    if (m_idle) {
        open(urls);
        return;
    }
    // append, then move each right after the current item (in order)
    // (commands run in order; the observed queue is updated asynchronously)
    int count = int(m_queue.size());
    int insertAt = m_queuePos + 1;
    for (const QUrl &url : urls) {
        command({QStringLiteral("loadfile"), target(url), QStringLiteral("append")});
        command({QStringLiteral("playlist-move"), count, insertAt});
        ++count;
        ++insertAt;
    }
}

void MpvPlayer::removeFromQueue(int index)
{
    command({QStringLiteral("playlist-remove"), index});
}

void MpvPlayer::moveInQueue(int from, int to)
{
    // mpv inserts before `to`
    command({QStringLiteral("playlist-move"), from, to > from ? to + 1 : to});
}

void MpvPlayer::clearQueue()
{
    command({QStringLiteral("playlist-clear")});
}

QVariantList MpvPlayer::mediaInfo() const
{
    QVariantList rows;
    if (!m_initialized)
        return rows;
    const auto get = [this](const char *name) -> QVariant {
        mpv_node node{};
        if (mpv_get_property(m_mpv, name, MPV_FORMAT_NODE, &node) < 0)
            return {};
        const QVariant v = nodeToVariant(&node);
        mpv_free_node_contents(&node);
        return v;
    };
    const auto row = [&rows](const QString &section, const QString &label, const QVariant &value) {
        const QString text = value.toString();
        if (!text.isEmpty())
            rows.append(QVariantMap{{QStringLiteral("section"), section}, {QStringLiteral("label"), label},
                                    {QStringLiteral("value"), text}});
    };
    const auto bitrate = [](const QVariant &v) -> QString {
        const double b = v.toDouble();
        return b > 0 ? (b >= 1e6 ? QString::number(b / 1e6, 'f', 1) + QStringLiteral(" Mb/s")
                                 : QString::number(b / 1e3, 'f', 0) + QStringLiteral(" kb/s")) : QString();
    };

    const QString file = tr("File");
    row(file, tr("Name"), get("filename"));
    row(file, tr("Container"), get("file-format"));
    const double size = get("file-size").toDouble();
    if (size > 0)
        row(file, tr("Size"), size >= 1e9 ? QString::number(size / 1e9, 'f', 2) + QStringLiteral(" GB")
                                          : QString::number(size / 1e6, 'f', 1) + QStringLiteral(" MB"));

    if (m_hasVideo) {
        const QString video = tr("Video");
        const QVariantMap vp = get("video-params").toMap();
        row(video, tr("Codec"), get("video-format").toString().toUpper() + QStringLiteral("  ") + get("video-codec").toString());
        if (vp.value(QStringLiteral("w")).toInt() > 0)
            row(video, tr("Resolution"), QStringLiteral("%1 × %2").arg(vp.value(QStringLiteral("w")).toInt()).arg(vp.value(QStringLiteral("h")).toInt()));
        const double fps = get("container-fps").toDouble();
        if (fps > 0)
            row(video, tr("Frame rate"), QString::number(fps, 'f', 3).remove(QRegularExpression(QStringLiteral("\\.?0+$"))) + QStringLiteral(" fps"));
        row(video, tr("Bit rate"), bitrate(get("video-bitrate")));
        row(video, tr("Pixel format"), vp.value(QStringLiteral("hw-pixelformat")).toString().isEmpty()
                                           ? vp.value(QStringLiteral("pixelformat"))
                                           : vp.value(QStringLiteral("hw-pixelformat")));
        row(video, tr("Color"), QStringLiteral("%1 / %2 / %3").arg(vp.value(QStringLiteral("primaries")).toString(),
                                                                  vp.value(QStringLiteral("gamma")).toString(),
                                                                  vp.value(QStringLiteral("colormatrix")).toString()));
        const QString hw = get("hwdec-current").toString();
        row(video, tr("Decoder"), (hw.isEmpty() || hw == u"no") ? tr("Software") : tr("Hardware (%1)").arg(hw));
        const QVariantMap out = get("video-out-params").toMap();
        if (out.value(QStringLiteral("w")).toInt() > 0)
            row(video, tr("Output"), QStringLiteral("%1 × %2, %3 / %4").arg(out.value(QStringLiteral("w")).toInt())
                                         .arg(out.value(QStringLiteral("h")).toInt())
                                         .arg(out.value(QStringLiteral("primaries")).toString(), out.value(QStringLiteral("gamma")).toString()));
        const QString hdr = hdrFormat();
        if (!hdr.isEmpty()) {
            QString detail = hdr;
            if (m_dvProfile >= 0)
                detail += tr(" profile %1").arg(m_dvProfile);
            const double peak = vp.value(QStringLiteral("max-luma")).toDouble();
            const double cll = vp.value(QStringLiteral("max-cll")).toDouble();
            if (cll > 0)
                detail += tr(" · MaxCLL %1 nits").arg(qRound(cll));
            else if (peak > 0)
                detail += tr(" · mastered at %1 nits").arg(qRound(peak));
            row(video, tr("HDR"), detail);
            const QVariantMap target = get("video-target-params").toMap();
            const double targetPeak = target.value(QStringLiteral("max-luma")).toDouble();
            row(video, tr("Display"), hdrOutput() ? (targetPeak > 0 ? tr("HDR, %1 nits").arg(qRound(targetPeak)) : tr("HDR"))
                                                  : tr("SDR (tone mapped)"));
        }
        row(video, tr("Enhancements"), m_enhancementStatus);
        QStringList filters;
        for (const QVariant &f : get("vf").toList())
            filters << f.toMap().value(QStringLiteral("name")).toString();
        row(video, tr("Filters"), filters.join(QStringLiteral(", ")));
    }

    const QVariantMap ap = get("audio-params").toMap();
    if (!ap.isEmpty()) {
        const QString audio = tr("Audio");
        row(audio, tr("Codec"), get("audio-codec-name").toString().toUpper() + QStringLiteral("  ") + get("audio-codec").toString());
        if (!m_audioBadges.isEmpty())
            row(audio, tr("Format"), m_audioBadges.join(QStringLiteral(" · ")));
        row(audio, tr("Sample rate"), QString::number(ap.value(QStringLiteral("samplerate")).toInt() / 1000.0, 'f', 1) + QStringLiteral(" kHz"));
        row(audio, tr("Channels"), ap.value(QStringLiteral("hr-channels")).toString().isEmpty()
                                       ? ap.value(QStringLiteral("channel-count")) : ap.value(QStringLiteral("hr-channels")));
        row(audio, tr("Bit rate"), bitrate(get("audio-bitrate")));
        row(audio, tr("Output"), get("current-ao").toString() + QStringLiteral(" · ") + get("audio-device").toString());
    }
    return rows;
}

void MpvPlayer::togglePause() { setPaused(!m_paused); }
void MpvPlayer::setPaused(bool paused)
{
    if (m_drmActive) {
        m_drm->setPaused(paused);
        return;
    }
    setProperty("pause", paused);
}

void MpvPlayer::stop()
{
    if (m_drmActive) {
        emit endOfFile();
        leaveProtected(true);
        return;
    }
    saveResume();
    command({QStringLiteral("stop")});
}

void MpvPlayer::seekRelative(double seconds)
{
    if (m_drmActive) {
        if (m_seekable) {
            seekProtected(m_drm, m_time, m_duration, m_time + seconds);
            emit timeChanged();
        }
        return;
    }
    if (seconds > 0 && noFurther((m_seekGesture.isActive() ? m_seekTo : m_time) + seconds))
        return;
    noteSeek((m_seekGesture.isActive() ? m_seekTo : m_time) + seconds);
    command({QStringLiteral("seek"), seconds, QStringLiteral("relative+exact")});
}

void MpvPlayer::seekToPosition(double position, bool exact)
{
    if (m_drmActive) {
        if (m_seekable && m_duration > 0) {
            seekProtected(m_drm, m_time, m_duration, std::clamp(position, 0.0, 1.0) * m_duration);
            emit timeChanged();
        }
        return;
    }
    if (m_cacheOnly && noFurther(std::clamp(position, 0.0, 1.0) * m_duration))
        return;
    // (its length is ours, not mpv's: said in seconds)
    if (m_guess > 0) {
        noteSeek(std::clamp(position, 0.0, 1.0) * m_duration);
        command({QStringLiteral("seek"), std::clamp(position, 0.0, 1.0) * m_duration,
                 exact ? QStringLiteral("absolute+exact") : QStringLiteral("absolute+keyframes")});
        return;
    }
    // keyframe seeks keep up while dragging; the exact one lands where released
    if (m_duration > 0)
        noteSeek(std::clamp(position, 0.0, 1.0) * m_duration);
    command({QStringLiteral("seek"), std::clamp(position, 0.0, 1.0) * 100.0,
             exact ? QStringLiteral("absolute-percent+exact") : QStringLiteral("absolute-percent+keyframes")});
}

void MpvPlayer::next()
{
    if (m_drmActive) {
        // (what was queued while it played, if anything)
        if (!m_queue.isEmpty())
            playIndex(0);
        return;
    }
    command({QStringLiteral("playlist-next"), QStringLiteral("force")});
}

void MpvPlayer::previous()
{
    if (m_drmActive) {
        jumpTo(0);
        return;
    }
    // like Apple Music: restart the song unless we are at its beginning
    if (m_time > 3.0)
        command({QStringLiteral("seek"), 0, QStringLiteral("absolute")});
    else
        command({QStringLiteral("playlist-prev")});
}

void MpvPlayer::playIndex(int index)
{
    leaveProtected(false);
    setProperty("playlist-pos", index);
    setPaused(false);
}

void MpvPlayer::setVolume(double volume)
{
    // (mpv keeps it, also while protected video plays, which goes up to 100 %)
    setProperty("volume", std::clamp(volume, 0.0, maxVolume()) * 100.0);
    if (m_drmActive)
        m_drm->setVolume(std::clamp(volume, 0.0, 1.0), m_muted);
}

double MpvPlayer::maxVolume() const
{
    return std::clamp(m_settings->volumeMax(), 100, 200) / 100.0;
}

void MpvPlayer::setMuted(bool muted)
{
    setProperty("mute", muted);
    if (m_drmActive)
        m_drm->setVolume(std::clamp(m_volume / 100.0, 0.0, 1.0), muted);
}
void MpvPlayer::setSpeed(double speed) { setProperty("speed", std::clamp(speed, 0.25, 4.0)); }
void MpvPlayer::setAudioTrack(int id)
{
    if (m_drmActive) {
        m_drm->selectAudio(id);
        return;
    }
    setProperty("aid", qlonglong(id));
    rememberTrack(QStringLiteral("audio"), id);
}

void MpvPlayer::setSubtitleTrack(int id)
{
    if (m_drmActive) {
        m_drm->selectText(std::max(0, id));
        return;
    }
    rememberTrack(QStringLiteral("sub"), id);
    if (id <= 0)
        setProperty("sid", QStringLiteral("no"));
    else
        setProperty("sid", qlonglong(id));
}

void MpvPlayer::addSubtitle(const QUrl &url)
{
    m_subSettled = true;
    command({QStringLiteral("sub-add"), url.isLocalFile() ? url.toLocalFile() : url.toString(), QStringLiteral("select")});
}

void MpvPlayer::setShuffle(bool shuffle)
{
    if (m_shuffle == shuffle)
        return;
    m_shuffle = shuffle;
    command({shuffle ? QStringLiteral("playlist-shuffle") : QStringLiteral("playlist-unshuffle")});
    emit shuffleChanged();
}

void MpvPlayer::setRepeatMode(int mode)
{
    mode = std::clamp(mode, 0, 2);
    m_settings->setRepeatMode(mode); // stays on for the next files and sessions
    setProperty("loop-file", mode == 2 ? QStringLiteral("inf") : QStringLiteral("no"));
    setProperty("loop-playlist", mode == 1 ? QStringLiteral("inf") : QStringLiteral("no"));
}

QString MpvPlayer::title() const
{
    if (m_titleProvider && !m_path.isEmpty()) {
        const QString t = m_titleProvider(m_path);
        if (!t.isEmpty())
            return t;
    }
    // (a playlist's link: its name, not its address while it opens)
    if (m_linkInfoProvider && m_path.contains(QLatin1String("://"))) {
        const QString t = m_linkInfoProvider(m_path).value(QStringLiteral("title")).toString();
        if (!t.isEmpty())
            return t;
    }
    if (!m_mediaTitle.isEmpty())
        return m_mediaTitle;
    return QFileInfo(m_path).completeBaseName();
}

QUrl MpvPlayer::cover() const
{
    if (m_cover.isNull())
        return {};
    return QUrl(QStringLiteral("image://visivcover/%1").arg(m_coverSerial));
}

// ---- events -------------------------------------------------------------

void MpvPlayer::processEvents()
{
    while (m_mpv) {
        mpv_event *event = mpv_wait_event(m_mpv, 0);
        if (event->event_id == MPV_EVENT_NONE)
            break;

        switch (event->event_id) {
        case MPV_EVENT_PROPERTY_CHANGE:
            handleProperty(static_cast<mpv_event_property *>(event->data));
            break;
        case MPV_EVENT_LOG_MESSAGE: {
            const auto *msg = static_cast<mpv_event_log_message *>(event->data);
            const QString prefix = QString::fromUtf8(msg->prefix);
            const QString text = QString::fromUtf8(msg->text).trimmed();
            // (a website's video: what the network or the script says)
            if (!m_page.isEmpty() && !text.isEmpty() && (prefix == u"curl" || prefix == u"ffmpeg" || prefix == u"aris_pages" || prefix == u"stream"))
                qCWarning(lcPlayer).noquote() << "mpv" << prefix + QLatin1Char(':') << Hosts::withoutAddresses(text).left(300);
            // (the video filters': RIFE's among them, its script's Python
            // errors too)
            if (prefix == u"vapoursynth" || prefix == u"user_filter_wrapper" || prefix == u"vf") {
                qCWarning(lcPlayer).noquote() << "mpv" << prefix + QLatin1Char(':') << text;
                // (the reason: a Python error's message, or mpv's first
                // words, not its "could not init VS" after them)
                static const QString python = QStringLiteral("Python exception: ");
                if (prefix == u"vapoursynth" && text.startsWith(python))
                    m_motionError = text.mid(python.size()).left(160);
                else if (prefix == u"vapoursynth" && m_motionError.isEmpty() && !text.isEmpty() && !text.endsWith(QLatin1Char(':'))
                         && text != u"could not init VS")
                    m_motionError = text.left(160);
            }
            break;
        }
        case MPV_EVENT_CLIENT_MESSAGE: {
            const auto *said = static_cast<mpv_event_client_message *>(event->data);
            if (said->num_args == 5 && qstrcmp(said->args[0], "aris-page") == 0)
                pageAsked(QString::fromUtf8(said->args[1]), QString::fromUtf8(said->args[2]), QString::fromUtf8(said->args[3]), qstrcmp(said->args[4], "yes") == 0);
            else if (said->num_args == 2 && qstrcmp(said->args[0], "aris-page-left") == 0 && m_hosts)
                m_hosts->leavePage(QString::fromUtf8(said->args[1]));
            break;
        }
        case MPV_EVENT_FILE_LOADED:
            setLoadingVideo(false);
            m_grew = 0;
            m_guess = 0;
            // (a moment later: what mpv knows of it is said after this)
            QTimer::singleShot(250, this, &MpvPlayer::checkStream);
            if (!m_page.isEmpty()) {
                m_pagesFailed = 0;
                QTimer::singleShot(3000, this, &MpvPlayer::prepareNextPage);
            }
            // (a new file: its enhancement for the size it is shown at now)
            m_bigWidth = m_displayWidth;
            m_bigHeight = m_displayHeight;
            if (m_folderPlaylistArmed) {
                // the folder became the queue; later files open on their own
                m_folderPlaylistArmed = false;
                setProperty("autocreate-playlist", QStringLiteral("no"));
            }
            if (m_reloading) {
                m_reloading = false;
                emit reloadingChanged();
                break; // the same file again: nothing new for the interface
            }
            m_listenVid = 0; // another file: its picture is mpv's choice
            m_resumedFrom = 0;
            m_firstRestart = true;
            m_seekGesture.stop();
            m_seekFrom = m_seekTo = -1;
            m_cropTimer.stop();
            m_cropSamples = 0;
            m_cropUnion = QRect();
            m_cropSeen.clear();
            m_cropDecided = false;
            if (!m_cropped.isEmpty()) {
                m_cropped.clear();
                emit croppedChanged();
            }
            emit resumedChanged();
            emit fileLoaded();
#ifdef Q_OS_MACOS
            // (its frame rate is known by now: smooth motion looks again)
            QTimer::singleShot(800, this, &MpvPlayer::applyEnhancements);
#endif
            if (qEnvironmentVariableIsSet("ARIS_VIDEO_TIMING"))
                QTimer::singleShot(3000, this, [this] {
                    if (m_initialized)
                        qInfo() << "video: decoder" << getProperty("hwdec-current").toString() << "vo" << getProperty("current-vo").toString()
                                << "size" << m_videoWidth << m_videoHeight << "fps" << getProperty("container-fps").toDouble();
                });
            // (after: the add-ons know by now which item it is)
            identifySeries();
            break;
        case MPV_EVENT_PLAYBACK_RESTART:
            ++m_paceBreaks;
            // (the first one after opening comes with its first frame)
            setPictureReady(true);
            if (m_firstRestart) {
                m_firstRestart = false;
                // it went on from where it was left (a saved position, or
                // the place an add-on's Continue gave)
                const double at = getProperty("time-pos").toDouble();
                const QString path = m_path;
                // (once its tracks are known: is it a video)
                QTimer::singleShot(500, this, [this, at, path] {
                    if (m_path != path || !m_hasVideo)
                        return;
                    if (at > 20 && (m_duration <= 0 || at < m_duration - 20)) {
                        m_resumedFrom = at;
                        emit resumedChanged();
                    }
                    if (m_settings->autoCrop())
                        m_cropTimer.start(2000);
                });
            }
            if (m_hasVideo) // after a seek: the colors of the new place
                QTimer::singleShot(250, this, &MpvPlayer::sampleAmbient);
            if (m_hasAlbumArt && m_cover.isNull()) {
                // the first frame may not be drawn yet: try again shortly
                grabCover();
                for (int delay : {250, 800, 2000})
                    QTimer::singleShot(delay, this, [this] {
                        if (m_hasAlbumArt && m_cover.isNull() && !m_idle)
                            grabCover();
                    });
            }
            break;
        case MPV_EVENT_END_FILE: {
            // (what mpv played before protected video: said when it began)
            if (m_drmActive)
                break;
            // (smooth motion's audio delay goes with the file it was for)
            if (m_motionDelayApplied != 0) {
                commandAsync({QStringLiteral("add"), QStringLiteral("audio-delay"), -m_motionDelayApplied});
                m_motionDelayApplied = 0;
            }
            setLoadingVideo(false);
            setPictureReady(false);
            const auto *ended = static_cast<mpv_event_end_file *>(event->data);
            if (!m_page.isEmpty()) {
                // read, but its video did not come: asked afresh next time,
                // and not the whole queue one after another
                if (ended->reason == MPV_END_FILE_REASON_ERROR && m_hosts) {
                    m_hosts->forgetPage(m_page.startsWith(QLatin1String("ytdl://")) ? m_page.mid(7) : m_page);
                    qCWarning(lcPlayer).noquote() << "a page's video:" << QUrl(m_page).host() << mpv_error_string(ended->error);
                    if (m_queue.size() > 1 && ++m_pagesFailed >= 3) {
                        m_pagesFailed = 0;
                        command({QStringLiteral("stop"), QStringLiteral("keep-playlist")});
                        emit openFailed(tr("The website does not let its videos be read now. Try again in a while."));
                    }
                }
                m_page.clear();
            }
            if (ended->reason == MPV_END_FILE_REASON_ERROR && !m_opening.isEmpty())
                emit loadFailed(m_opening, QString::fromUtf8(mpv_error_string(ended->error)));
            m_opening.clear();
            if (m_sleepAtEnd && static_cast<mpv_event_end_file *>(event->data)->reason == MPV_END_FILE_REASON_EOF) {
                // the next item loads paused (pause carries over)
                setPaused(true);
                setSleepTimer(0);
                emit sleepTimerFired();
            }
            emit endOfFile();
            if (ended->reason == MPV_END_FILE_REASON_EOF)
                emit finished();
            break;
        }
        case MPV_EVENT_HOOK: {
            const auto *hook = static_cast<mpv_event_hook *>(event->data);
            if (qstrcmp(hook->name, "on_load") == 0) {
                char *file = mpv_get_property_string(m_mpv, "stream-open-filename");
                m_opening = file ? QString::fromUtf8(file) : QString();
                // (looked at before: as it has to be opened)
                m_wholeBytes = -1;
                m_cacheOnly = false;
                if (m_inPieces.contains(m_opening)) {
                    // (by FFmpeg's own way to the web: it can be told, mpv's cannot)
                    mpv_set_property_string(m_mpv, "file-local-options/stream-lavf-o", "seekable=1");
                    mpv_set_property_string(m_mpv, "stream-open-filename", ("lavf://" + m_opening.toUtf8()).constData());
                }
                if (const QString copy = m_closedLists.value(m_opening); !copy.isEmpty() && QFileInfo::exists(copy)) {
                    mpv_set_property_string(m_mpv, "file-local-options/demuxer-lavf-o",
                                            "protocol_whitelist=[file,http,https,tcp,tls,crypto,data,httpproxy]");
                    mpv_set_property_string(m_mpv, "stream-open-filename", copy.toUtf8().constData());
                }
                if (m_restartAt >= 0) {
                    // back after Get Info rewrote it: where it was
                    const QByteArray at = QByteArray::number(m_restartAt, 'f', 3);
                    mpv_set_property_string(m_mpv, "file-local-options/start", at.constData());
                    m_restartAt = -1;
                } else if (file && isMusicPath(QString::fromUtf8(file))) {
                    mpv_set_property_string(m_mpv, "file-local-options/start", "none");
                }
                if (file && m_torrents && qstrncmp(file, "visiv-torrent:", 14) == 0) {
                    // its name (not the address), and a cache ahead of
                    // playback like a network stream's
                    // (an add-on's episode: as the add-on calls it)
                    const QString name = m_queueInfoProvider ? m_queueInfoProvider(QString::fromUtf8(file)).value(QStringLiteral("fullTitle")).toString() : QString();
                    const QByteArray title = (name.isEmpty() ? m_torrents->titleFor(QString::fromUtf8(file)) : name).toUtf8();
                    if (!title.isEmpty())
                        mpv_set_property_string(m_mpv, "file-local-options/force-media-title", title.constData());
                    mpv_set_property_string(m_mpv, "file-local-options/cache", "yes");
                    mpv_set_property_string(m_mpv, "file-local-options/cache-secs", "120");
                }
                mpv_free(file);
            } else if (qstrcmp(hook->name, "on_preloaded") == 0) {
                // the sound filters (equalizer, night mode) set up afresh for
                // every file, for its audio: a graph made for the previous
                // file, or any filter on audio sent encoded to a receiver,
                // would keep it from starting
                // (the track is not chosen yet: the one mpv will choose, the
                // default one or else the first; a different choice is
                // corrected when current-tracks changes)
                updateBitstream(expectedAudioCodec());
                applyEqualizer();
                applyNightMode();
            }
            mpv_hook_continue(m_mpv, hook->id);
            break;
        }
        case MPV_EVENT_SHUTDOWN:
            return;
        default:
            break;
        }
    }
}

static QString spokenLines(const QString &ass)
{
    static const QRegularExpression placed(QStringLiteral("\\{[^}]*\\\\(?:pos|move|i?clip|org|pbo|p[1-9])[^}]*\\}"));
    static const QRegularExpression codes(QStringLiteral("\\{[^}]*\\}"));
    QStringList out;
    for (QString line : ass.split(u'\n')) {
        if (line.contains(placed))
            continue;
        line.remove(codes);
        line.replace(QStringLiteral("\\N"), QStringLiteral("\n")).replace(QStringLiteral("\\n"), QStringLiteral(" ")).replace(QStringLiteral("\\h"), QStringLiteral(" "));
        line = line.trimmed();
        // (a line drawn twice, for its glow: once)
        if (!line.isEmpty() && !out.contains(line))
            out << line;
    }
    return out.join(u'\n');
}

void MpvPlayer::handleProperty(const mpv_event_property *prop)
{
    const QByteArray name(prop->name);
    const bool has = prop->format != MPV_FORMAT_NONE && prop->data;

    static const QHash<QByteArray, QString> tuningKeys{
        {"sub-delay", QStringLiteral("subDelay")}, {"audio-delay", QStringLiteral("audioDelay")},
        {"sub-scale", QStringLiteral("subScale")}, {"sub-visibility", QStringLiteral("subVisible")},
        {"video-aspect-override", QStringLiteral("aspect")}, {"panscan", QStringLiteral("panscan")},
        {"video-rotate", QStringLiteral("rotation")}, {"deinterlace", QStringLiteral("deinterlace")},
        {"ab-loop-a", QStringLiteral("abA")}, {"ab-loop-b", QStringLiteral("abB")},
        {"audio-device", QStringLiteral("audioDevice")}, {"audio-device-list", QStringLiteral("audioDevices")},
        {"hwdec-current", QStringLiteral("hwdec")}, {"ontop", QStringLiteral("ontop")},
        {"keepaspect", QStringLiteral("keepaspect")}, {"current-ao", QStringLiteral("ao")},
        {"brightness", QStringLiteral("brightness")}, {"contrast", QStringLiteral("contrast")},
        {"saturation", QStringLiteral("saturation")}, {"gamma", QStringLiteral("gamma")},
    };
    if (const auto it = tuningKeys.constFind(name); it != tuningKeys.constEnd()) {
        QVariant value = (has && prop->format == MPV_FORMAT_NODE) ? nodeToVariant(static_cast<mpv_node *>(prop->data)) : QVariant();
        // "no" for unset A-B points
        if ((name == "ab-loop-a" || name == "ab-loop-b") && value.typeId() == QMetaType::QString)
            value = -1.0;
        // (the user's own audio delay: without what smooth motion adds)
        if (name == "audio-delay" && m_motionDelayApplied != 0 && value.canConvert<double>())
            value = value.toDouble() - m_motionDelayApplied;
        m_tuning.insert(*it, value);
        emit tuningChanged();
        if (name == "video-rotate")
            m_enhanceTimer.start();
        return;
    }

    // protected video: where it is and what it is come from its own player
    if (m_drmActive) {
        static const QSet<QByteArray> its{"pause", "idle-active", "time-pos", "duration", "seekable", "demuxer-cache-time",
                                          "paused-for-cache", "path", "media-title", "metadata", "track-list", "chapter",
                                          "chapter-list", "video-params", "video-dec-params", "video-target-params",
                                          "current-tracks/audio/codec"};
        if (its.contains(name))
            return;
    }

    // the lines said, of a styled track: without its codes, and without what
    // has a place on the picture (mpv draws those)
    if (name == "sub-text/ass") {
        const QString value = (has && prop->format == MPV_FORMAT_STRING) ? spokenLines(QString::fromUtf8(*static_cast<char **>(prop->data))) : QString();
        if (value != m_subSpoken) {
            m_subSpoken = value;
            emit subTextChanged();
        }
        return;
    }
    if (name == "sub-text" || name == "current-tracks/sub/codec") {
        const QString value = (has && prop->format == MPV_FORMAT_STRING) ? QString::fromUtf8(*static_cast<char **>(prop->data)) : QString();
        if (name == "sub-text") {
            if (value == m_subText)
                return;
            m_subText = value;
        } else {
            const bool styled = value == u"ass" || value == u"ssa";
            if (styled == m_subStyled)
                return;
            m_subStyled = styled;
        }
        emit subTextChanged();
        return;
    }

    if (name == "paused-for-cache") {
        const bool buffering = has && *static_cast<int *>(prop->data);
        if (buffering != m_buffering) {
            m_buffering = buffering;
            ++m_paceBreaks;
            emit loadingChanged();
        }
        return;
    }

    if (name == "display-fps") {
        const double hz = has ? *static_cast<double *>(prop->data) : 0;
        if (std::abs(hz - m_displayHz) > 0.01) {
            m_displayHz = hz;
            m_enhanceTimer.start();
        }
        return;
    }

    if (name == "current-tracks/audio/codec") {
        // another audio track chosen during playback
        const QString codec = (has && prop->format == MPV_FORMAT_STRING)
                                  ? QString::fromUtf8(*static_cast<char **>(prop->data)) : QString();
        if (updateBitstream(codec)) {
            applyEqualizer();
            applyNightMode();
        }
        return;
    }

    if (name == "audio-params/samplerate") {
        const int rate = (has && prop->format == MPV_FORMAT_INT64) ? int(*static_cast<int64_t *>(prop->data)) : 0;
        // the equalizer's bands depend on it (only below 35 kHz: 22.05 kHz files)
        const auto bandsFor = [](int r) { return r > 0 && r < 35200; };
        const bool rebuild = rate > 0 && bandsFor(rate) != bandsFor(m_sampleRate) && m_settings->equalizer();
        if (rate > 0)
            m_sampleRate = rate;
        if (rebuild)
            applyEqualizer();
        return;
    }

    if (name == "pause") {
        m_paused = has && *static_cast<int *>(prop->data);
        ++m_paceBreaks;
        emit pausedChanged();
    } else if (name == "idle-active") {
        const bool idle = has && *static_cast<int *>(prop->data);
        if (idle != m_idle) {
            m_idle = idle;
            if (idle) {
                m_time = m_duration = 0;
                m_cover = QImage();
                m_hasVideo = m_hasAlbumArt = false;
                // the next video is seen again
                if (m_listenOnly)
                    setListenOnly(false);
                emit coverChanged();
                emit tracksChanged();
                emit timeChanged();
                emit durationChanged();
            }
            emit idleChanged();
            emit pausedChanged();
        }
    } else if (name == "time-pos") {
        m_time = has ? *static_cast<double *>(prop->data) : 0;
        if (!m_pictureReady && has) {
            if (m_pictureFrom < 0)
                m_pictureFrom = m_time;
            else if (m_time - m_pictureFrom > 0.5)
                setPictureReady(true);
        }
        // mpv reports it every frame: the interface (and with it the whole
        // window, blur included) is redrawn about 8 times a second instead;
        // jumps (seeks, new files) go out at once
        if (!m_timeClock.isValid() || m_timeClock.elapsed() >= 120 || std::abs(m_time - m_emittedTime) > 1.5) {
            m_timeClock.start();
            m_emittedTime = m_time;
            m_timeFlush.stop();
            emit timeChanged();
        } else if (!m_timeFlush.isActive()) {
            m_timeFlush.start();
        }
    } else if (name == "duration") {
        m_duration = has ? wholeLength(*static_cast<double *>(prop->data)) : 0;
        emit durationChanged();
        emit timeChanged();
        emit seekableChanged(); // (seekPreviews: a stream with a length)
        rebuildChapters();
    } else if (name == "demuxer-cache-time") {
        // (a file here is read as it plays: nothing to show of it)
        const bool local = m_path.isEmpty() || m_path.startsWith(QLatin1Char('/'))
                           || QUrl(m_path).isLocalFile() || QUrl(m_path).scheme().size() <= 1;
        const double end = (has && !local) ? *static_cast<double *>(prop->data) : -1;
        // (a change the bar can show: a tenth of a second at least)
        if (std::abs(end - m_bufferedEnd) >= 0.1 || (end < 0) != (m_bufferedEnd < 0)) {
            m_bufferedEnd = end;
            emit bufferedChanged();
        }
        return;
    } else if (name == "seekable") {
        m_seekable = (has && *static_cast<int *>(prop->data)) || (has && m_cacheOnly);
        emit seekableChanged();
    } else if (name == "volume") {
        if (has) {
            m_volume = *static_cast<double *>(prop->data);
            m_settings->setVolume(m_volume);
            emit volumeChanged();
        }
    } else if (name == "mute") {
        m_muted = has && *static_cast<int *>(prop->data);
        emit mutedChanged();
    } else if (name == "speed") {
        m_speed = has ? *static_cast<double *>(prop->data) : 1.0;
        ++m_paceBreaks;
        emit speedChanged();
    } else if (name == "media-title") {
        m_mediaTitle = has ? QString::fromUtf8(*static_cast<char **>(prop->data)) : QString();
        emit metadataChanged();
    } else if (name == "path") {
        m_path = has ? QString::fromUtf8(*static_cast<char **>(prop->data)) : QString();
        CrashNote::set(CrashNote::Playing, m_path);
        if (!m_path.isEmpty() && !m_settings->autoRotate() && m_tuning.value(QStringLiteral("rotation")).toInt() != 0)
            setProperty("video-rotate", 0);
        if (m_torrents)
            m_torrents->setPlaying(m_path);
        // until its tracks are known, the interface already knows it is a video
        setLoadingVideo(!m_path.isEmpty() && Folders::kindOf(QFileInfo(QUrl(m_path).path()).suffix()) == u"video");
        setPictureReady(false);
        const QString suffix = QFileInfo(m_path).suffix().toUpper();
        m_format = (suffix.size() <= 5) ? suffix : QString();
        m_cover = QImage();
        // the user's own cover for a file that cannot hold one
        m_customCover = false;
        if (!m_path.isEmpty()) {
            const QImage custom = Thumbnailer::coverOverride(m_path, 1600);
            if (!custom.isNull()) {
                m_cover = custom;
                m_customCover = true;
                ++m_coverSerial;
            }
        }
        emit coverChanged();
        emit metadataChanged();
        loadFileCover();
    } else if (name == "metadata") {
        if (has)
            updateMetadata(static_cast<mpv_node *>(prop->data));
    } else if (name == "track-list") {
        if (has)
            updateTracks(static_cast<mpv_node *>(prop->data));
    } else if (name == "chapter") {
        const int chapter = has ? int(*static_cast<int64_t *>(prop->data)) : -1;
        if (chapter != m_chapter) {
            m_chapter = chapter;
            emit chapterChanged();
        }
    } else if (name == "chapter-list") {
        if (has)
            updateChapters(static_cast<mpv_node *>(prop->data));
    } else if (name == "playlist") {
        if (has)
            updateQueue(static_cast<mpv_node *>(prop->data));
    } else if (name == "playlist-pos") {
        m_queuePos = has ? int(*static_cast<int64_t *>(prop->data)) : -1;
        emit queueChanged();
    } else if (name == "video-dec-params") {
        // the picture as the file has it: its shape and its own rotation
        // (video-params has the user's turn in it too)
        const QVariantMap params = has ? nodeToVariant(static_cast<mpv_node *>(prop->data)).toMap() : QVariantMap();
        m_videoDw = params.value(QStringLiteral("dw")).toInt();
        m_videoDh = params.value(QStringLiteral("dh")).toInt();
        m_videoRotate = params.value(QStringLiteral("rotate")).toInt();
        m_enhanceTimer.start();
    } else if (name == "video-params") {
        const QVariantMap params = has ? nodeToVariant(static_cast<mpv_node *>(prop->data)).toMap() : QVariantMap();
        m_videoWidth = params.value(QStringLiteral("w")).toInt();
        m_videoHeight = params.value(QStringLiteral("h")).toInt();
        // (its rotation: the file's and the user's turn together)
        m_shownRotate = params.value(QStringLiteral("rotate")).toInt();
        m_videoAspect = params.value(QStringLiteral("aspect")).toDouble();
        if (m_videoAspect <= 0 && m_videoHeight > 0)
            m_videoAspect = double(m_videoWidth) / m_videoHeight;
        const QString transfer = params.value(QStringLiteral("gamma")).toString();
        m_srcMatrix = params.value(QStringLiteral("colormatrix")).toString();
        m_srcLevels = params.value(QStringLiteral("colorlevels")).toString();
        const bool hdr10Plus = params.contains(QStringLiteral("scene-avg")) || params.contains(QStringLiteral("scene-max-r"));
        // (also when the size changes: videoQuality)
        m_srcTransfer = transfer;
        m_hdr10Plus = hdr10Plus;
        emit hdrChanged();
        m_enhanceTimer.start();
    } else if (name == "video-target-params") {
        const QVariantMap params = has ? nodeToVariant(static_cast<mpv_node *>(prop->data)).toMap() : QVariantMap();
        const QString transfer = params.value(QStringLiteral("gamma")).toString();
        if (transfer != m_outTransfer) {
            m_outTransfer = transfer;
            // (their brightness is told in nits on HDR)
            QTimer::singleShot(0, this, &MpvPlayer::applySubtitleLook);
            qCInfo(lcPlayer) << "output:" << params.value(QStringLiteral("primaries")).toString() << transfer
                             << params.value(QStringLiteral("max-luma")).toDouble() << "nits";
            emit hdrChanged();
            m_enhanceTimer.start();
        }
    } else if (name == "loop-file" || name == "loop-playlist") {
        int mode = 0;
        char *loopFile = nullptr;
        char *loopPlaylist = nullptr;
        mpv_get_property(m_mpv, "loop-file", MPV_FORMAT_STRING, &loopFile);
        mpv_get_property(m_mpv, "loop-playlist", MPV_FORMAT_STRING, &loopPlaylist);
        if (loopFile && qstrcmp(loopFile, "no") != 0)
            mode = 2;
        else if (loopPlaylist && qstrcmp(loopPlaylist, "no") != 0)
            mode = 1;
        mpv_free(loopFile);
        mpv_free(loopPlaylist);
        if (mode != m_repeatMode) {
            m_repeatMode = mode;
            emit repeatModeChanged();
        }
    }
}

void MpvPlayer::updateMetadata(const mpv_node *node)
{
    const QVariantMap meta = nodeToVariant(node).toMap();
    auto find = [&meta](std::initializer_list<const char *> keys) {
        for (const char *key : keys) {
            for (auto it = meta.cbegin(); it != meta.cend(); ++it)
                if (it.key().compare(QLatin1String(key), Qt::CaseInsensitive) == 0)
                    return it.value().toString();
        }
        return QString();
    };
    m_artist = find({"artist", "album_artist", "ARTIST"});
    m_album = find({"album"});
    emit metadataChanged();
}

void MpvPlayer::updateTracks(const mpv_node *node)
{
    const QVariantList tracks = nodeToVariant(node).toList();
    QVariantList audio, subs;
    bool hasVideo = false;
    bool hasAlbumArt = false;
    bool pictureTrack = false; // a video track, chosen or not (listening only)
    int dvProfile = -1;
    QVariantMap selectedAudio;
    bool subOnPicture = false;
    for (const QVariant &v : tracks) {
        const QVariantMap t = v.toMap();
        const QString type = t.value(QStringLiteral("type")).toString();
        const bool selected = t.value(QStringLiteral("selected")).toBool();
        QVariantMap entry{
            {QStringLiteral("id"), t.value(QStringLiteral("id")).toInt()},
            {QStringLiteral("title"), trackTitle(t)},
            {QStringLiteral("selected"), selected},
            // (where its language stands in the wanted ones; -1 not there)
            {QStringLiteral("preferred"), Languages::rank(t, type == QLatin1String("audio") ? m_audioWanted : m_subWanted)},
        };
        if (type == QLatin1String("audio")) {
            audio.append(entry);
            if (selected)
                selectedAudio = t;
        }
        else if (type == QLatin1String("sub")) {
            subs.append(entry);
            if (selected) {
                const QString codec = t.value(QStringLiteral("codec")).toString();
                subOnPicture = t.value(QStringLiteral("image")).toBool() || codec == u"ass" || codec == u"ssa";
            }
        }
        else if (type == QLatin1String("video") && !t.value(QStringLiteral("albumart")).toBool()
                 && !t.value(QStringLiteral("image")).toBool() && !selected) {
            pictureTrack = true;
        }
        else if (type == QLatin1String("video") && selected) {
            if (t.value(QStringLiteral("albumart")).toBool() || t.value(QStringLiteral("image")).toBool()) {
                hasAlbumArt = true;
            } else {
                hasVideo = true;
                dvProfile = t.contains(QStringLiteral("dolby-vision-profile"))
                                ? t.value(QStringLiteral("dolby-vision-profile")).toInt() : -1;
            }
        }
    }
    // listening to a video: it still is one (the queue going on to a song
    // brings its picture, the cover, back)
    if (m_listenOnly) {
        if (pictureTrack && !hasVideo)
            hasVideo = true;
        else if (hasVideo) // the next video of the queue: heard as well
            commandAsync({QStringLiteral("set"), QStringLiteral("vid"), QStringLiteral("no")});
        else if (!pictureTrack && !tracks.isEmpty()) { // (empty: between two files)
            m_listenOnly = false;
            m_listenVid = 0;
            commandAsync({QStringLiteral("set"), QStringLiteral("vid"), QStringLiteral("auto")});
            emit listenOnlyChanged();
        }
    }
    const auto chosen = [](const QVariantList &list) {
        for (const QVariant &v : list)
            if (v.toMap().value(QStringLiteral("selected")).toBool())
                return v.toMap().value(QStringLiteral("title")).toString();
        return QStringLiteral("-");
    };
    qCDebug(lcPlayer) << "tracks: video" << hasVideo << "albumart" << hasAlbumArt << "audio" << audio.size() << chosen(audio)
                      << "subs" << subs.size() << chosen(subs);
    const bool artChanged = hasAlbumArt != m_hasAlbumArt;
    m_audioTracks = audio;
    m_subtitleTracks = subs;
    // subtitles drawn on the picture itself (images: Blu-ray, DVD; styled
    // ASS): the picture is not cropped while they show, or they would be cut
    // (they often sit in the black bars) or grow with it
    {
        const bool onPicture = subOnPicture;
        if (onPicture != m_subsOnPicture) {
            m_subsOnPicture = onPicture;
            if (m_cropDecided)
                QMetaObject::invokeMethod(this, [this] { applyCrop(); }, Qt::QueuedConnection);
        }
    }
    m_rawTracks = tracks;
    m_hasVideo = hasVideo;
    m_hasAlbumArt = hasAlbumArt;
    m_audioBadges = computeAudioBadges(selectedAudio, hasVideo);
    if (dvProfile != m_dvProfile) {
        m_dvProfile = dvProfile;
        applyDolbyVision();
        emit hdrChanged();
        m_enhanceTimer.start();
    }
    emit tracksChanged();
    if (m_tracksPending)
        QMetaObject::invokeMethod(this, &MpvPlayer::applySeriesTracks, Qt::QueuedConnection);
    if (artChanged && !hasAlbumArt && !m_customCover) {
        m_cover = QImage();
        emit coverChanged();
    }
}

// what the sound is, the way Apple's TV and Music apps label it:
//  video: Dolby Atmos / DTS:X, else the codec (Dolby TrueHD, DTS-HD MA…), and the channels
//  music: Dolby Atmos, Hi-Res Lossless, Lossless
QStringList MpvPlayer::computeAudioBadges(const QVariantMap &track, bool video)
{
    if (track.isEmpty())
        return {};
    const QString codec = track.value(QStringLiteral("codec")).toString().toLower();
    const QString profile = track.value(QStringLiteral("codec-profile")).toString();
    const int channels = track.value(QStringLiteral("demux-channel-count")).toInt();
    const int rate = track.value(QStringLiteral("demux-samplerate")).toInt();
    const bool atmos = profile.contains(QLatin1String("Atmos"), Qt::CaseInsensitive);
    const bool dtsX = profile.contains(QLatin1String("DTS:X"), Qt::CaseInsensitive);
    const bool lossless = codec == u"flac" || codec == u"alac" || codec == u"wavpack" || codec == u"ape"
                          || codec == u"tta" || codec == u"mlp" || codec == u"truehd" || codec.startsWith(u"pcm_")
                          || (codec == u"dts" && profile.contains(QLatin1String("MA")));
    QStringList badges;
    if (video) {
        if (atmos)
            badges << QStringLiteral("Dolby Atmos");
        else if (dtsX)
            badges << QStringLiteral("DTS:X");
        else if (codec == u"truehd")
            badges << QStringLiteral("Dolby TrueHD");
        else if (codec == u"eac3")
            badges << QStringLiteral("Dolby Digital+");
        else if (codec == u"ac3")
            badges << QStringLiteral("Dolby Digital");
        else if (codec == u"ac4")
            badges << QStringLiteral("Dolby AC-4");
        else if (codec == u"dts")
            badges << (profile.contains(QLatin1String("HD MA")) ? QStringLiteral("DTS-HD MA")
                       : profile.contains(QLatin1String("HRA")) ? QStringLiteral("DTS-HD HRA")
                       : profile.contains(QLatin1String("Express")) ? QStringLiteral("DTS Express")
                       : QStringLiteral("DTS"));
        else if (lossless)
            badges << QStringLiteral("Lossless");
        // the speakers, when there are more than two
        if (channels >= 3) {
            const int lfe = (channels == 6 || channels == 8 || channels == 12) ? 1 : 0;
            badges << QStringLiteral("%1.%2").arg(channels - lfe).arg(lfe);
        }
    } else {
        if (atmos)
            badges << QStringLiteral("Dolby Atmos");
        else if (codec.startsWith(u"dsd_"))
            badges << QStringLiteral("DSD");
        else if (lossless)
            badges << (rate > 48000 ? QStringLiteral("Hi-Res Lossless") : QStringLiteral("Lossless"));
    }
    return badges;
}

void MpvPlayer::updateChapters(const mpv_node *node)
{
    m_chapterList = nodeToVariant(node).toList();
    rebuildChapters();
}

// [{ index, position (0..1), time, title }]; needs the duration, which can arrive later
void MpvPlayer::rebuildChapters()
{
    QVariantList chapters;
    if (m_duration > 0) {
        for (int i = 0; i < m_chapterList.size(); ++i) {
            const QVariantMap c = m_chapterList.at(i).toMap();
            const double t = c.value(QStringLiteral("time")).toDouble();
            QString title = c.value(QStringLiteral("title")).toString().trimmed();
            if (title.isEmpty())
                title = tr("Chapter %1").arg(i + 1);
            chapters.append(QVariantMap{
                {QStringLiteral("index"), i},
                {QStringLiteral("position"), qBound(0.0, t / m_duration, 1.0)},
                {QStringLiteral("time"), t},
                {QStringLiteral("title"), title},
            });
        }
    }
    if (chapters != m_chapters) {
        m_chapters = chapters;
        emit chaptersChanged();
    }
}

void MpvPlayer::setChapter(int index)
{
    if (index >= 0 && index < m_chapterList.size())
        setProperty("chapter", qint64(index));
}

void MpvPlayer::nextChapter()
{
    if (m_chapterList.isEmpty())
        return;
    if (m_chapter + 1 < m_chapterList.size())
        setChapter(m_chapter + 1);
    else
        next();
}

void MpvPlayer::previousChapter()
{
    if (m_chapterList.isEmpty())
        return;
    // like a track: restart the chapter unless we are at its start
    const double start = m_chapter >= 0 ? m_chapterList.at(m_chapter).toMap().value(QStringLiteral("time")).toDouble() : 0;
    if (m_chapter > 0 && m_time - start < 3)
        setChapter(m_chapter - 1);
    else
        setChapter(qMax(0, m_chapter));
}

void MpvPlayer::updateQueue(const mpv_node *node)
{
    m_queueRaw = nodeToVariant(node).toList();
    buildQueue();
}

void MpvPlayer::refreshQueueInfo()
{
    if (!m_queueRaw.isEmpty())
        buildQueue();
}

void MpvPlayer::buildQueue()
{
    QVariantList queue;
    int index = 0;
    for (const QVariant &v : std::as_const(m_queueRaw)) {
        const QVariantMap item = v.toMap();
        const QString filename = item.value(QStringLiteral("filename")).toString();
        const bool local = QFileInfo(filename).isAbsolute();
        QString title = item.value(QStringLiteral("title")).toString();
        if (title.isEmpty() && !local && m_torrents && filename.startsWith(QLatin1String(TorrentEngine::kProtocol)))
            title = m_torrents->titleFor(filename);
        if (title.isEmpty() && !local && m_linkInfoProvider)
            title = m_linkInfoProvider(filename).value(QStringLiteral("title")).toString();
        if (title.isEmpty() && !local) {
            // a link: its file's name as it reads ("Dragon Raja E04", not "Dragon%20Raja%20E04")
            const QString name = QUrl(filename).fileName(QUrl::FullyDecoded);
            title = name.isEmpty() ? filename : QFileInfo(name).completeBaseName();
        }
        if (title.isEmpty())
            title = QFileInfo(filename).completeBaseName();
        QVariantMap entry{
            {QStringLiteral("index"), index++},
            {QStringLiteral("title"), title},
            {QStringLiteral("filename"), filename},
            {QStringLiteral("url"), local ? QUrl::fromLocalFile(filename).toString() : filename},
            {QStringLiteral("current"), item.value(QStringLiteral("current")).toBool()},
        };
        if (m_queueInfoProvider && !local) {
            const QVariantMap info = m_queueInfoProvider(filename);
            for (auto it = info.cbegin(); it != info.cend(); ++it)
                if (!it.value().toString().isEmpty())
                    entry.insert(it.key(), it.value());
        }
        queue.append(entry);
    }
    m_queue = queue;
    emit queueChanged();
}

void MpvPlayer::grabCover()
{
    if (!m_initialized)
        return;
    mpv_node args{};
    NodeBuilder builder;
    args = builder.build(QVariantList{QStringLiteral("screenshot-raw"), QStringLiteral("video")});
    mpv_node result{};
    const int err = mpv_command_node(m_mpv, &args, &result);
    if (err < 0) {
        qCDebug(lcPlayer) << "cover grab:" << mpv_error_string(err);
        return;
    }
    const QVariantMap shot = nodeToVariant(&result).toMap();
    qCDebug(lcPlayer) << "cover grab:" << shot.value(QStringLiteral("w")).toInt() << "x" << shot.value(QStringLiteral("h")).toInt();
    mpv_free_node_contents(&result);

    const int w = shot.value(QStringLiteral("w")).toInt();
    const int h = shot.value(QStringLiteral("h")).toInt();
    const int stride = shot.value(QStringLiteral("stride")).toInt();
    const QByteArray data = shot.value(QStringLiteral("data")).toByteArray();
    if (w <= 0 || h <= 0 || data.size() < stride * h)
        return;

    const QString fmt = shot.value(QStringLiteral("format")).toString();
    const QImage::Format qfmt = (fmt == QLatin1String("bgra")) ? QImage::Format_ARGB32 : QImage::Format_RGB32;
    m_cover = QImage(reinterpret_cast<const uchar *>(data.constData()), w, h, stride, qfmt).copy();
    ++m_coverSerial;
    emit coverChanged();
}

// ---- RTX Video Super Resolution / RTX Video HDR ---------------------------

// a tall video in a wide window (or a wide one in a tall window) turned on
// its side to fill it; square ones, and those that already fit, as they are
void MpvPlayer::applyAutoRotate()
{
    if (!m_initialized || !m_hasVideo)
        return;
    if (!m_settings->autoRotate()) {
        // (turned by it: back as it was)
        if (m_rotateApplied > 0)
            setProperty("video-rotate", 0);
        m_rotateApplied = -1;
        return;
    }
    if (m_displayWidth <= 0 || m_displayHeight <= 0 || m_videoDw <= 0 || m_videoDh <= 0)
        return;
    const bool turned = (m_videoRotate % 180 + 180) % 180 == 90;
    const double video = turned ? double(m_videoDh) / m_videoDw : double(m_videoDw) / m_videoDh;
    const double view = double(m_displayWidth) / m_displayHeight;
    const bool across = (video < 0.9 && view > 1.1) || (video > 1.1 && view < 0.9);
    const int wanted = across ? 90 : 0;
    if (wanted != m_rotateApplied || m_tuning.value(QStringLiteral("rotation")).toInt() != wanted) {
        qCDebug(lcPlayer) << "turned to the window:" << wanted;
        setProperty("video-rotate", wanted);
        m_rotateApplied = wanted;
    }
}

QString MpvPlayer::rotateTo(const QString &value)
{
    if (value == u"auto") {
        m_rotateApplied = -1;
        if (m_settings->autoRotate())
            applyAutoRotate();
        else
            m_settings->setAutoRotate(true);   // (applies it)
        return tr("Rotation: automatic");
    }
    const int degrees = ((value.toInt() % 360) + 360) % 360;
    // (by hand: no more turned by itself, nor put back when that stops)
    m_rotateApplied = -1;
    m_settings->setAutoRotate(false);
    setProperty("video-rotate", degrees);
    return degrees == 0 ? tr("Rotation: none") : tr("Rotation: %1°").arg(degrees);
}

void MpvPlayer::setDisplaySize(int width, int height)
{
    if (width == m_displayWidth && height == m_displayHeight)
        return;
    m_displayWidth = width;
    m_displayHeight = height;
    // (smaller than it has been, this file: its enhancement stays as it is)
    if (width <= m_bigWidth && height <= m_bigHeight)
        return;
    m_bigWidth = std::max(m_bigWidth, width);
    m_bigHeight = std::max(m_bigHeight, height);
    m_enhanceTimer.start();
}

void MpvPlayer::reportNativeUpscale(double scale, bool artcnn)
{
    const int s = int(std::lround(scale * 100.0));
    const bool artChanged = m_artCnnUsed.exchange(artcnn) != artcnn;
    if (m_nativeScale.exchange(s) != s || artChanged)
        QMetaObject::invokeMethod(this, &MpvPlayer::applyEnhancements, Qt::QueuedConnection);
}

void MpvPlayer::reportVideoEffects(double appleScale, bool interpolating)
{
    const int s = int(std::lround(appleScale * 100.0));
    const bool changed = m_appleScale.exchange(s) != s;
    const bool motionChanged = m_interpolating.exchange(interpolating) != interpolating;
    if (changed || motionChanged)
        QMetaObject::invokeMethod(this, [this] { applyEnhancements(); applyMotionDelay(); }, Qt::QueuedConnection);
}

// RIFE's work for num/den of a video at `fps`: the pictures it works out a
// second (one in every `num` it makes is the video's own, as it is)
static double rifeWork(double fps, int num, int den)
{
    return fps * (num - 1) / den;
}

// RIFE's pictures for a video at `fps` on a screen at `hz`, as num/den of the
// video's rate ({0, 0}: none, `budget` too low): the fewest worked out that
// the screen still shows evenly (each picture as long as the next, give or
// take a refresh in seven: 48 a second on a 360 Hz screen, 60 on a 60 Hz
// one), at least about twice the video's, 90 a second at most; none even
// within `budget`, the cheapest (twice, unevenly). An unknown screen, twice.
static QPair<int, int> rifeFactor(double fps, double hz, double budget)
{
    if (fps <= 0)
        return {0, 0};
    struct Pick
    {
        int num, den;
        double work;
        bool even;
    };
    QList<Pick> picks;
    const auto consider = [&](int num, int den) {
        const double out = fps * num / den;
        if (num <= den || out < fps * 1.9 || out > 90.5 || (hz > 1 && out > hz * 1.01))
            return;
        bool even = true;
        if (hz > 1) {
            // (within a percent: a picture shown a refresh longer now and then)
            const double v = hz / out;
            even = std::abs(v - std::round(v)) <= 0.01 * v || 1.0 / std::floor(v) <= 0.15;
        }
        picks.append({num, den, rifeWork(fps, num, den), even});
    };
    for (int m = 2; m <= 4; ++m)
        consider(m, 1);
    // the screen's rate, a half, a third…: the nearest simple fraction
    for (int k = 1; hz > 1 && k <= 16; ++k) {
        const double f = hz / k / fps;
        if (f < 1.9)
            break;
        int num = 0, den = 1;
        double best = 1e9;
        for (int d = 1; d <= 16; ++d) {
            const int n = int(std::lround(f * d));
            const double err = std::abs(double(n) / d - f) / f;
            if (err < best - 1e-9) {
                best = err;
                num = n;
                den = d;
            }
        }
        if (best <= 0.01)
            consider(num, den);
    }
    const Pick *chosen = nullptr;
    for (const Pick &p : picks) {
        if (p.work > budget)
            continue;
        if (!chosen || (p.even && !chosen->even) || (p.even == chosen->even && p.work < chosen->work - 1e-6))
            chosen = &p;
    }
    return chosen ? QPair<int, int>(chosen->num, chosen->den) : QPair<int, int>(0, 0);
}

// RIFE works: in the chain, and its pictures out, looked at every 5 s after
// it was put there until there are pictures (30 s at most); otherwise
// blended, for the rest of the session
void MpvPlayer::checkRife(double wanted, int check, int tries)
{
    QTimer::singleShot(5000, this, [this, wanted, check, tries] {
        if (check != m_rifeCheck || m_motionMode != 2 || m_idle)
            return;
        bool present = false;
        for (const QVariant &f : getProperty("vf").toList())
            present = present || f.toMap().value(QStringLiteral("label")).toString() == u"motion";
        const double out = getProperty("estimated-vf-fps").toDouble();
        if (present && out >= wanted) {
            qCInfo(lcPlayer) << "smooth motion: RIFE works," << out << "fps out";
            if (m_motion)
                m_motion->setNote(QString());
            checkRifePace(check, 5);
            return;
        }
        // (nothing out yet: still starting, the first time it builds its
        // shaders, or the video paused or waiting for the stream)
        if (present && out <= 0) {
            if (tries > 1) {
                checkRife(wanted, check, tries - 1);
                return;
            }
            if (getProperty("pause").toBool() || getProperty("paused-for-cache").toBool())
                return;
        }
        if (m_motion)
            m_motion->setNote(m_motionError.isEmpty()
                                  ? tr("RIFE could not start with the last video: its frames were blended instead.")
                                  : tr("RIFE could not start (%1): frames are blended instead.").arg(m_motionError));
        qCWarning(lcPlayer) << "smooth motion: RIFE did not work (in the chain:" << present << ", out" << out
                            << "fps," << m_motionError << "); blended instead";
        m_rifeFailed = true;
        applyEnhancements();
    });
}

// RIFE keeping up, looked at while it works (5 s after its first pictures,
// then every 15 s): the video going on as fast as the clock (RIFE's pictures
// made in time: too slow, mpv has nothing it could drop, the picture just
// stays behind), and mpv dropping few of them (the rest of the way, Anime4K
// say, too slow). Too slow: as many pictures as it managed, a rate the screen
// still takes evenly, or none (frames blended), for videos that size, for the
// rest of the session. (A pause, a seek or the stream waiting meanwhile:
// looked at again. Dropping: twice in a row, catching up after it started
// left out.)
void MpvPlayer::checkRifePace(int check, int seconds, int strikes)
{
    const qint64 drops = getProperty("frame-drop-count").toLongLong();
    const double pos = getProperty("time-pos").toDouble();
    const double speed = std::max(0.01, m_speed);
    const int breaks = m_paceBreaks;
    QElapsedTimer clock;
    clock.start();
    QTimer::singleShot(seconds * 1000, this, [this, check, seconds, strikes, drops, pos, speed, breaks, clock] {
        if (check != m_rifeCheck || m_motionMode != 2 || m_idle)
            return;
        const double elapsed = clock.elapsed() / 1000.0;
        const double pace = (getProperty("time-pos").toDouble() - pos) / (elapsed * speed);
        if (m_paceBreaks != breaks || m_paused || m_buffering || pace < 0 || pace > 4) {
            checkRifePace(check, seconds, strikes);
            return;
        }
        const qint64 dropped = getProperty("frame-drop-count").toLongLong() - drops;
        const bool behind = pace < 0.88;
        const bool dropping = dropped > m_rifeFps * elapsed * 0.08;
        if (!behind && !dropping) {
            checkRifePace(check, 15);
            return;
        }
        if (!behind && strikes == 0) {
            checkRifePace(check, 10, 1);
            return;
        }
        // (behind: as much work as it managed, a little under; mpv dropping
        // pictures: less work than now)
        const bool uhd = m_videoWidth * m_videoHeight > 1920 * 1088;
        const double managed = m_rifeFps > 0 ? m_rifeWork * pace : 0;
        m_rifeBudget[uhd] = behind ? std::min(m_rifeWork * 0.95, managed * 0.9) : m_rifeWork * 0.95;
        const QPair<int, int> next = rifeFactor(getProperty("container-fps").toDouble(), m_displayHz, m_rifeBudget[uhd]);
        qCWarning(lcPlayer).nospace() << "smooth motion: RIFE too slow at " << m_rifeFps << " fps on " << m_displayHz << " Hz ("
                                      << m_videoWidth << "x" << m_videoHeight << ": the video at " << int(std::lround(pace * 100))
                                      << " % of the clock, " << dropped << " dropped in " << elapsed << " s); "
                                      << qPrintable(next.first ? QStringLiteral("x%1/%2 instead").arg(next.first).arg(next.second)
                                                               : QStringLiteral("blended instead"));
        if (next.first == 0 && m_motion)
            m_motion->setNote(tr("RIFE could not keep up with this video on this graphics card: frames are blended instead."));
        applyEnhancements();
    });
}

void MpvPlayer::applyMotionDelay()
{
    const double fps = m_motionFps.load();
    // (each picture shown a frame late: the frame made before it needs it)
    const double wanted = m_initialized && !m_idle && m_interpolating.load() && fps > 0 ? 1.0 / fps : 0;
    if (std::abs(wanted - m_motionDelayApplied) < 1e-4)
        return;
    if (m_initialized)
        command({QStringLiteral("add"), QStringLiteral("audio-delay"), wanted - m_motionDelayApplied});
    m_motionDelayApplied = wanted;
}

void MpvPlayer::setEdrHeadroom(double headroom)
{
    if (headroom == m_edrHeadroom)
        return;
    const bool was = m_edrHeadroom > 0;
    m_edrHeadroom = headroom;
    if (!m_initialized)
        return;
    if (headroom > 0) {
        // linear light, 1.0 = SDR white (203 nits for mpv), Display P3 as the
        // layer: mpv tone maps what is brighter than the screen can go
        setProperty("target-trc", QStringLiteral("linear"));
        setProperty("target-prim", QStringLiteral("display-p3"));
        setProperty("target-peak", QString::number(int(std::lround(203.0 * headroom))));
        if (!was)
            qCInfo(lcPlayer) << "HDR to the screen's EDR, headroom" << headroom;
    } else {
        setProperty("target-trc", QStringLiteral("auto"));
        setProperty("target-prim", QStringLiteral("auto"));
        setProperty("target-peak", QStringLiteral("auto"));
    }
    applyEnhancements();
}

void MpvPlayer::setHdrDisplay(bool hdr)
{
    if (m_hdrDisplay == hdr)
        return;
    m_hdrDisplay = hdr;
    m_enhanceTimer.start();
}

void MpvPlayer::setMotionRuntime(MotionRuntime *motion)
{
    m_motion = motion;
    if (motion)
        connect(motion, &MotionRuntime::changed, this, &MpvPlayer::applyEnhancements);
}

void MpvPlayer::setGpuVendor(uint vendorId)
{
    m_gpuVendor = vendorId;
}

void MpvPlayer::setEnhancementStatus(const QString &status)
{
    if (m_enhancementStatus == status)
        return;
    m_enhancementStatus = status;
    emit enhancementStatusChanged();
}

namespace {
// a shader of Settings › Video, out of the app for mpv to read (written again
// when a new version brings a different one)
QString shaderFile(const QString &name)
{
    const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/shaders");
    const QString path = dir + QLatin1Char('/') + name;
    QFile resource(QStringLiteral(":/mpv-shaders/") + name);
    const QFileInfo out(path);
    if (!out.exists() || out.size() != resource.size()) {
        QDir().mkpath(dir);
        QFile::remove(path);
        if (!resource.copy(path)) {
            qCWarning(lcPlayer) << "could not write the shader" << path;
            return {};
        }
        QFile::setPermissions(path, QFileDevice::ReadOwner | QFileDevice::WriteOwner);
    }
    return path;
}
}

// the upscaler and the sharpening chosen in Settings › Video: shaders mpv runs
// over the picture (empty: none). `status`: what they do now
QStringList MpvPlayer::chosenShaders(double factor, QStringList *status) const
{
    QStringList names;
    if (!m_hasVideo || m_videoWidth <= 0)
        return names;
    const QString by = QStringLiteral(" ×%1").arg(std::min(factor, 4.0), 0, 'f', 1);
    // (Super Resolution off: no upscaler of any kind)
    switch ((!asItIs() && m_settings->superResolution()) ? m_settings->upscaler() : 0) {
    case 1:
        names << QStringLiteral("FSR.glsl");
        if (factor > 1.05)
            *status << QStringLiteral("FSR") + by;
        break;
    case 2:
#ifdef Q_OS_MACOS
        break; // (compute shaders, which mpv on a Mac cannot run: the video item runs it in Metal)
#endif
        names << QStringLiteral("ArtCNN_C4F16.glsl");
        if (factor > 1.3)
            *status << QStringLiteral("ArtCNN") + by;
        break;
    case 3:
        // Anime4K's "mode A" (fast): restore the lines, then double twice
        names << QStringLiteral("Anime4K_Clamp_Highlights.glsl") << QStringLiteral("Anime4K_Restore_CNN_M.glsl")
              << QStringLiteral("Anime4K_Upscale_CNN_x2_M.glsl") << QStringLiteral("Anime4K_AutoDownscalePre_x2.glsl")
              << QStringLiteral("Anime4K_AutoDownscalePre_x4.glsl") << QStringLiteral("Anime4K_Upscale_CNN_x2_S.glsl");
        *status << (factor > 1.2 ? QStringLiteral("Anime4K") + by : QStringLiteral("Anime4K"));
        break;
    default:
        break;
    }
    // (made for SDR: an HDR picture keeps its own)
    if ((!asItIs() && m_settings->sharpen()) && hdrFormat().isEmpty()) {
        // at the video's own size, or while it is scaled (by mpv: the scaled
        // one also does the scaling, unless an upscaler above did)
        names << QStringLiteral("CAS.glsl") << QStringLiteral("CAS-scaled.glsl");
        *status << tr("Sharpened");
    }
    QStringList paths;
    for (const QString &n : std::as_const(names))
        if (const QString path = shaderFile(n); !path.isEmpty())
            paths << path;
    return paths;
}

void MpvPlayer::applyShaders(const QStringList &paths)
{
    if (paths == m_appliedShaders)
        return;
    QVariantList list;
    for (const QString &p : paths)
        list << p;
    {
        // (not waited for: mpv compiles them while the interface goes on)
        NodeBuilder builder;
        mpv_node node = builder.build(QVariant(list));
        if (m_initialized)
            mpv_set_property_async(m_mpv, 0, "glsl-shaders", MPV_FORMAT_NODE, &node);
    }
    m_appliedShaders = paths;
    qCInfo(lcPlayer) << "shaders:" << (paths.isEmpty() ? QStringLiteral("none") : paths.join(QStringLiteral(", ")));
}

void MpvPlayer::applyEnhancements()
{
    if (!m_initialized)
        return;
    applyAutoRotate();

    // (turned on its side, by the file or by the user: its width is its height)
    const bool sideways = (m_shownRotate % 180 + 180) % 180 == 90;
    const int shownWidth = sideways ? m_videoHeight : m_videoWidth;
    const int shownHeight = sideways ? m_videoWidth : m_videoHeight;
    const double viewFactor = (shownWidth > 0 && shownHeight > 0)
                                  ? std::min(double(std::max(m_displayWidth, m_bigWidth)) / shownWidth,
                                             double(std::max(m_displayHeight, m_bigHeight)) / shownHeight) : 1.0;
    QStringList shaderStatus;
    const QStringList shaders = chosenShaders(viewFactor, &shaderStatus);
    applyShaders(shaders);
    // an upscaler of its own: the GPU's video processor does not scale too
    const bool shaderUpscaler = (!asItIs() && m_settings->superResolution()) && m_settings->upscaler() != 0;

#ifdef Q_OS_WIN
    QStringList params;
    QStringList status;

    const bool nvidia = m_gpuVendor == kVendorNvidia;
    const bool intel = m_gpuVendor == kVendorIntel;

    // smooth motion: films and series (up to 30 frames a second). At its
    // best RIFE makes frames between each two, up to the display's rate (a
    // neural network, Vulkan; up to 1440p, the picture through the CPU, so
    // the GPU's video processor is left out); otherwise mpv blends frames at
    // the display's rate (no judder, no frame made)
    const double fps = m_hasVideo ? getProperty("container-fps").toDouble() : 0;
    const bool motion = (!asItIs() && m_settings->frameInterpolation()) && m_hasVideo && fps > 1 && fps <= 31;
    static const QHash<QString, QString> kMatrices = {
        {QStringLiteral("bt.709"), QStringLiteral("709")}, {QStringLiteral("bt.601"), QStringLiteral("170m")},
        {QStringLiteral("smpte-240m"), QStringLiteral("240m")}, {QStringLiteral("bt.2020-ncl"), QStringLiteral("2020ncl")},
    };
    const QString matrix = kMatrices.value(m_srcMatrix);
    QString motionFilter;
    // (up to 1440p: above 1080p its flow worked out at half the size, RIFE's
    // UHD mode. 4K: four times 1080p's pixels, through the CPU and back, no
    // graphics card makes them in time)
    const int pixels = m_videoWidth * m_videoHeight;
    const bool uhd = pixels > 1920 * 1088;
    const QPair<int, int> factor = rifeFactor(fps, m_displayHz, m_rifeBudget[uhd]);
    const bool rifeWanted = motion && m_settings->motionAi() && m_motion && m_motion->ready() && !m_rifeFailed
                            && !matrix.isEmpty();
    if (rifeWanted && pixels <= 2560 * 1440 && factor.first > 0) {
        const QString filter = m_motion->filter(matrix, m_srcLevels == u"full" ? QStringLiteral("full") : QStringLiteral("limited"),
                                                factor.first, factor.second, uhd);
        if (!filter.isEmpty())
            motionFilter = QStringLiteral("@motion:") + filter;
    } else if (rifeWanted && pixels > 2560 * 1440) {
        m_motion->setNote(tr("RIFE makes frames for videos up to 1440p: this one’s are blended."));
    }
    const bool rife = !motionFilter.isEmpty();
    const int motionMode = rife ? 2 : motion ? 1 : 0;
    if (motionMode != m_motionMode || motionFilter != m_appliedMotion) {
        if (!m_appliedMotion.isEmpty())
            commandAsync({QStringLiteral("vf"), QStringLiteral("remove"), QStringLiteral("@motion")});
        // (RIFE takes the pictures from memory: decoded on the GPU, copied back)
        if ((motionMode == 2) != (m_motionMode == 2) && m_settings->hardwareDecoding())
            setProperty("hwdec", motionMode == 2 ? QStringLiteral("d3d11va-copy") : QStringLiteral("d3d11va"));
        // (mpv's blended pictures: in step with the screen, at its rate.
        // RIFE's: at their own times, a rate the screen takes evenly; in step
        // with the screen mpv drops one whenever it comes 20 ms late, and
        // RIFE's do now and then, at 240 Hz ten a second)
        setProperty("video-sync", motionMode == 1 ? QStringLiteral("display-resample") : QStringLiteral("audio"));
        setProperty("interpolation", motionMode == 1);
        if (motionMode == 1)
            setProperty("tscale", QStringLiteral("oversample"));
        if (!motionFilter.isEmpty()) {
            m_motionError.clear();
            commandAsync({QStringLiteral("vf"), QStringLiteral("add"), motionFilter});
            checkRife(fps * factor.first / factor.second * 0.8, ++m_rifeCheck, 6);
        }
        m_motionMode = motionMode;
        m_appliedMotion = motionFilter;
        m_rifeFps = rife ? fps * factor.first / factor.second : 0;
        m_rifeWork = rife ? rifeWork(fps, factor.first, factor.second) : 0;
        emit motionModeChanged();
        qCInfo(lcPlayer) << "smooth motion:" << (motionMode == 2 ? QStringLiteral("RIFE") : motionMode == 1 ? QStringLiteral("blended at the display's rate")
                                                                                                          : QStringLiteral("off"))
                         << (rife ? QStringLiteral("x%1/%2 (%3 fps on %4 Hz%5)").arg(factor.first).arg(factor.second).arg(m_rifeFps, 0, 'f', 2)
                                        .arg(m_displayHz, 0, 'f', 2).arg(uhd ? QStringLiteral(", UHD") : QString())
                                  : QString());
    }
    if (motionMode == 2)
        status << tr("Smooth motion: %1 fps (RIFE)").arg(std::lround(m_rifeFps));
    else if (motionMode == 1)
        status << tr("Smooth motion");

    // the video's own HDR (its name is a badge): HDR on HDR displays,
    // tone mapped on SDR ones
    const QString hdr = hdrFormat();
    if (!hdr.isEmpty() && !hdrOutput() && !m_hdrDisplay)
        status << tr("Tone mapped to SDR");

    if (m_hasVideo && m_videoWidth > 0 && m_videoHeight > 0 && !rife) {
        // Super resolution: upscale on the GPU to the size the video is shown at
        const double factor = viewFactor;
        if ((!asItIs() && m_settings->superResolution()) && !shaderUpscaler && (nvidia || intel) && factor > 1.1) {
            const double scale = std::round(std::min(factor, 4.0) * 100.0) / 100.0;
            params << QStringLiteral("scaling-mode=%1").arg(nvidia ? QStringLiteral("nvidia") : QStringLiteral("intel"))
                   << QStringLiteral("scale=%1").arg(scale, 0, 'f', 2);
            status << QStringLiteral("%1 Super Resolution ×%2").arg(nvidia ? QStringLiteral("RTX Video") : QStringLiteral("Intel"))
                                                                 .arg(scale, 0, 'f', 1);
        }

        // RTX Video HDR: SDR -> HDR10, only worth it on an HDR display and
        // only for SDR videos (HDR ones keep their own)
        if ((!asItIs() && m_settings->rtxHdr()) && nvidia && m_hdrDisplay && hdr.isEmpty()) {
            params << QStringLiteral("nvidia-true-hdr");
            status << QStringLiteral("RTX Video HDR");
        }
    }

    const QString filter = params.isEmpty() ? QString()
                                            : QStringLiteral("@visiv:d3d11vpp=") + params.join(QLatin1Char(':'));
    if (filter != m_appliedFilter) {
        if (!m_appliedFilter.isEmpty())
            commandAsync({QStringLiteral("vf"), QStringLiteral("remove"), QStringLiteral("@visiv")});
        if (!filter.isEmpty())
            commandAsync({QStringLiteral("vf"), QStringLiteral("add"), filter});
        m_appliedFilter = filter;
        qCInfo(lcPlayer) << "video processing:" << (filter.isEmpty() ? QStringLiteral("none") : filter);
    }

    // empty when nothing applies: the settings explain why
    status << shaderStatus;
    setEnhancementStatus(status.join(QStringLiteral(" · ")));
#else
    QStringList status;
    if (!hdrFormat().isEmpty() && m_edrHeadroom <= 0)
        status << tr("Tone mapped to SDR");
#ifdef Q_OS_MACOS
    // Super Resolution: MetalFX upscales mpv's picture to the size shown
    // (the video item, which knows that size, says by how much); ArtCNN,
    // chosen, doubles it first (in Metal, by the video item too)
    const bool artcnn = (!asItIs() && m_settings->superResolution()) && m_settings->upscaler() == 2;
    const bool native = (!asItIs() && m_settings->superResolution()) && (!shaderUpscaler || artcnn) && m_hasVideo
                        && shownWidth > 0 && shownHeight > 0;
    const bool scalingChanged = native != m_nativeUpscale.load() || shownWidth != m_nativeWidth.load()
                                || shownHeight != m_nativeHeight.load() || (native && artcnn) != m_nativeArtCnn.load();
    m_nativeWidth = shownWidth;
    m_nativeHeight = shownHeight;
    m_nativeUpscale = native;
    m_nativeArtCnn = native && artcnn;
    if (scalingChanged)
        emit videoScalingChanged();
    // smooth motion: films and series (up to 30 frames a second), in SDR
    const double fps = m_hasVideo ? getProperty("container-fps").toDouble() : 0;
    const double motion = (!asItIs() && m_settings->frameInterpolation()) && m_hasVideo && m_edrHeadroom <= 0 && fps > 1 && fps <= 31 ? fps : 0;
    if (motion != m_motionFps.load()) {
        m_motionFps = motion;
        qCInfo(lcPlayer) << "smooth motion" << (motion > 0 ? QStringLiteral("for %1 fps").arg(motion) : QStringLiteral("off"));
        emit videoScalingChanged();
    }
    if (native && m_appleScale.load() > 105)
        status << tr("Apple super resolution ×%1").arg(m_appleScale.load() / 100.0, 0, 'f', 1);
    if (native && m_artCnnUsed.load())
        status << QStringLiteral("ArtCNN ×%1").arg(m_nativeScale.load() / 100.0, 0, 'f', 1);
    else if (native && m_nativeScale.load() > 105)
        status << QStringLiteral("MetalFX ×%1").arg(m_nativeScale.load() / 100.0, 0, 'f', 1);
    if (m_interpolating.load())
        status << tr("Smooth motion ×2");
    applyMotionDelay();
#else
    Q_UNUSED(shaderUpscaler)
#endif
    status << shaderStatus;
    setEnhancementStatus(status.join(QStringLiteral(" · ")));
#endif
}

QString MpvPlayer::videoQuality() const
{
    if (!m_hasVideo || m_videoWidth <= 0)
        return QString();
    if (m_videoWidth >= 3200 || m_videoHeight >= 2000)
        return QStringLiteral("4K");
    if (m_videoWidth >= 1200 || m_videoHeight >= 700)
        return QStringLiteral("HD");
    return QString();
}

QString MpvPlayer::hdrFormat() const
{
    if (!m_hasVideo)
        return QString();
    if (dolbyVisionApplied())
        return QStringLiteral("Dolby Vision");
    if (m_srcTransfer == u"pq")
        return m_hdr10Plus ? QStringLiteral("HDR10+") : QStringLiteral("HDR10");
    if (m_srcTransfer == u"hlg")
        return QStringLiteral("HLG");
    return QString();
}

bool MpvPlayer::dolbyVisionApplied() const
{
    return m_dvProfile >= 0 && (m_settings->dolbyVision() || !dolbyVisionSwitchable());
}

void MpvPlayer::applyDolbyVision()
{
    if (!m_initialized)
        return;
    // off: its dynamic metadata dropped, so the HDR10 (or HLG) base layer is
    // what plays; in place, without reopening the video. Profile 5 has no
    // such layer: always applied
    const bool strip = dolbyVisionSwitchable() && !m_settings->dolbyVision();
    if (strip == m_dvStripped)
        return;
    if (strip)
        commandAsync({QStringLiteral("vf"), QStringLiteral("add"), QStringLiteral("@dovi:format=dolbyvision=no")});
    else
        commandAsync({QStringLiteral("vf"), QStringLiteral("remove"), QStringLiteral("@dovi")});
    m_dvStripped = strip;
    qCInfo(lcPlayer) << "Dolby Vision" << (strip ? "off: base layer" : "applied");
}

// the picture as it is in the file (VS mode, to compare two monitors): nothing
// sharpens it, makes frames, turns it into HDR or changes its colors; HDR goes
// to the display as it was mastered. Only while it is asked for: the settings
// stay as they are, and so do the colors chosen for this video
void MpvPlayer::setUntouched(bool on)
{
    if (m_untouched == on)
        return;
    m_untouched = on;
    static const char *const kColors[] = {"brightness", "contrast", "saturation", "gamma"};
    for (const char *name : kColors) {
        if (on)
            m_colorsBefore.insert(QLatin1String(name), getProperty(name));
        setProperty(name, on ? QVariant(0) : m_colorsBefore.value(QLatin1String(name), 0));
    }
    applyHdrMode();
    applyEnhancements();
    emit untouchedChanged();
}

void MpvPlayer::applyHdrMode()
{
    setProperty("target-colorspace-hint-mode", m_untouched || m_settings->hdrMode() == 1 ? QStringLiteral("source") : QStringLiteral("target"));
}

bool MpvPlayer::seekPreviews() const
{
    // (protected video: nothing else can read its pictures)
    if (m_drmActive)
        return false;
    const QUrl u = url();
    if (u.isLocalFile())
        return true;
    // a plain web link to a file (not live, no headers of its own)
    const QString scheme = u.scheme();
    return (scheme == u"http" || scheme == u"https") && m_seekable && m_duration > 0
           && !m_guardedLinks.contains(u.toString()) && !m_guardedLinks.contains(m_path);
}

// ---- what is remembered of a series -----------------------------------------
// (series.ini: one group per series, by a hash of its key)

namespace {
QSettings &seriesStore()
{
    static QSettings store(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation)
                               + QStringLiteral("/series.ini"), QSettings::IniFormat);
    return store;
}
QString seriesGroup(const QString &key)
{
    return QString::fromLatin1(QCryptographicHash::hash(key.toUtf8(), QCryptographicHash::Sha1).toHex().left(16));
}
bool isCommentary(const QVariantMap &t)
{
    return t.value(QStringLiteral("title")).toString().contains(QLatin1String("comment"), Qt::CaseInsensitive);
}
} // namespace

void MpvPlayer::identifySeries()
{
    const QString key = m_seriesProvider && !m_path.isEmpty() ? m_seriesProvider(m_path) : QString();
    m_series = key;
    // (a film, a file on its own: what was picked for it, by itself)
    m_trackKey = !key.isEmpty() ? key : (m_path.isEmpty() ? QString() : QStringLiteral("file:") + m_path);
    m_seriesPrefs.clear();
    if (!m_trackKey.isEmpty()) {
        QSettings &store = seriesStore();
        store.beginGroup(seriesGroup(m_trackKey));
        for (const QString &k : store.childKeys())
            m_seriesPrefs.insert(k, store.value(k));
        store.endGroup();
    }
    if (!m_settings->seriesTracks()) {
        m_seriesPrefs.remove(QStringLiteral("audio"));
        m_seriesPrefs.remove(QStringLiteral("sub"));
    }
    m_audioSettled = m_audioWanted.isEmpty() && !m_seriesPrefs.contains(QStringLiteral("audio"));
    m_subSettled = m_subWanted.isEmpty() && !m_seriesPrefs.contains(QStringLiteral("sub"));
    m_audioRank = m_subRank = -1;
    m_tracksPending = !m_audioSettled || !m_subSettled;
    m_tracksSince.start();
    // (for messages.txt, a moment later: how its audio was chosen)
    QTimer::singleShot(4000, this, [this, key = m_trackKey] { if (key == m_trackKey) logAudioChoice(); });
    if (m_tracksPending)
        applySeriesTracks();
    emit seriesChanged();
}

void MpvPlayer::saveSeries()
{
    if (m_trackKey.isEmpty())
        return;
    QSettings &store = seriesStore();
    store.beginGroup(seriesGroup(m_trackKey));
    store.remove(QString());
    store.setValue(QStringLiteral("key"), m_trackKey);
    for (auto it = m_seriesPrefs.constBegin(); it != m_seriesPrefs.constEnd(); ++it)
        if (it.key() != u"key")
            store.setValue(it.key(), it.value());
    store.endGroup();
    store.sync();
}

// the tracks chosen for the series' other episodes, chosen here too: the
// same language, the same name if there is one like it (a commentary is not
// taken for the film's sound). A subtitle can come a little later (from the
// web, from an add-on): it is waited for a while.
void MpvPlayer::applySeriesTracks()
{
    if (!m_tracksPending || m_rawTracks.isEmpty())
        return;
    if (m_tracksSince.elapsed() > 30000) {
        m_tracksPending = false;
        return;
    }
    const auto pick = [this](const QString &type, const QVariantMap &pref, bool *found) -> int {
        const QString lang = pref.value(QStringLiteral("lang")).toString();
        const QString title = pref.value(QStringLiteral("title")).toString();
        const bool forced = pref.value(QStringLiteral("forced")).toBool();
        int best = -1, bestScore = 0, selected = -1;
        for (const QVariant &v : std::as_const(m_rawTracks)) {
            const QVariantMap t = v.toMap();
            if (t.value(QStringLiteral("type")).toString() != type)
                continue;
            const int id = t.value(QStringLiteral("id")).toInt();
            if (t.value(QStringLiteral("selected")).toBool())
                selected = id;
            int score = 0;
            if (!lang.isEmpty() && t.value(QStringLiteral("lang")).toString().compare(lang, Qt::CaseInsensitive) == 0)
                score += 4;
            else if (!lang.isEmpty())
                continue;
            if (!title.isEmpty() && t.value(QStringLiteral("title")).toString() == title)
                score += 2;
            if (t.value(QStringLiteral("forced")).toBool() == forced)
                score += 1;
            if (isCommentary(t) == pref.value(QStringLiteral("commentary")).toBool())
                score += 1;
            if (score > bestScore) {
                best = id;
                bestScore = score;
            }
        }
        *found = best > 0;
        return best > 0 && best != selected ? best : -1;
    };
    // the best track in the wanted languages: the first language there is,
    // and of its tracks the full one (not forced, not for the hard of
    // hearing, not a commentary), of this computer's region, the file's default
    const auto byLanguage = [this](const QString &type, const QList<Languages::Wanted> &wanted, int *rankOut) -> int {
        int best = -1, bestRank = -1, bestScore = -1;
        for (const QVariant &v : std::as_const(m_rawTracks)) {
            const QVariantMap t = v.toMap();
            if (t.value(QStringLiteral("type")).toString() != type)
                continue;
            const int r = Languages::rank(t, wanted);
            if (r < 0)
                continue;
            const QString title = t.value(QStringLiteral("title")).toString();
            const bool sdh = t.value(QStringLiteral("hearing-impaired")).toBool()
                             || title.contains(QLatin1String("SDH")) || title.contains(QLatin1String("hearing"), Qt::CaseInsensitive);
            const bool extra = isCommentary(t) || title.contains(QLatin1String("descri"), Qt::CaseInsensitive);
            const int score = (t.value(QStringLiteral("forced")).toBool() ? 0 : 32) + (extra ? 0 : 16)
                              + Languages::regionFit(t) * 4 + (sdh ? 0 : 2) + (t.value(QStringLiteral("default")).toBool() ? 1 : 0);
            if (bestRank < 0 || r < bestRank || (r == bestRank && score > bestScore)) {
                best = t.value(QStringLiteral("id")).toInt();
                bestRank = r;
                bestScore = score;
            }
        }
        *rankOut = bestRank;
        return best;
    };
    const auto selectedOf = [this](const QString &type) {
        for (const QVariant &v : std::as_const(m_rawTracks)) {
            const QVariantMap t = v.toMap();
            if (t.value(QStringLiteral("type")).toString() == type && t.value(QStringLiteral("selected")).toBool())
                return t.value(QStringLiteral("id")).toInt();
        }
        return -1;
    };
    // one kind: as remembered, or else by the wanted languages (a better one
    // can still come: a subtitle a little later)
    const auto choose = [&](const QString &type, const char *prop, bool &settled, int &rank,
                            const QList<Languages::Wanted> &wanted) {
        if (settled)
            return;
        const QVariantMap pref = m_seriesPrefs.value(type == u"audio" ? QStringLiteral("audio") : QStringLiteral("sub")).toMap();
        if (!pref.isEmpty()) {
            if (pref.value(QStringLiteral("off")).toBool()) {
                setProperty(prop, QStringLiteral("no"));
                settled = true;
                return;
            }
            bool found = false;
            const int id = pick(type, pref, &found);
            if (id > 0)
                setProperty(prop, qlonglong(id));
            if (found) {
                settled = true;
                return;
            }
        }
        int r = -1;
        const int id = byLanguage(type, wanted, &r);
        if (r >= 0 && (rank < 0 || r < rank)) {
            rank = r;
            if (id != selectedOf(type)) {
                qCDebug(lcPlayer) << "track by language:" << type << id << "rank" << r;
                setProperty(prop, qlonglong(id));
            }
        }
        if (pref.isEmpty() && (wanted.isEmpty() || rank == 0))
            settled = true;
    };
    choose(QStringLiteral("audio"), "aid", m_audioSettled, m_audioRank, m_audioWanted);
    choose(QStringLiteral("sub"), "sid", m_subSettled, m_subRank, m_subWanted);
    if (m_audioSettled && m_subSettled)
        m_tracksPending = false;
}

// a line in messages.txt: the audio wanted, what was remembered for it, the
// tracks it has (and how each reads), and the one playing
void MpvPlayer::logAudioChoice()
{
    QStringList tracks;
    for (const QVariant &v : std::as_const(m_rawTracks)) {
        const QVariantMap t = v.toMap();
        if (t.value(QStringLiteral("type")).toString() != u"audio")
            continue;
        tracks << QStringLiteral("%1%2 %3/%4 (rank %5, region %6)")
                      .arg(t.value(QStringLiteral("selected")).toBool() ? QStringLiteral("*") : QString())
                      .arg(t.value(QStringLiteral("id")).toInt())
                      .arg(t.value(QStringLiteral("lang")).toString(), t.value(QStringLiteral("title")).toString())
                      .arg(Languages::rank(t, m_audioWanted)).arg(Languages::regionFit(t));
    }
    if (tracks.size() < 2)
        return;
    qCWarning(lcPlayer).noquote() << "audio: wanted" << (m_settings->audioLanguage().isEmpty() ? QStringLiteral("(as it comes)") : m_settings->audioLanguage())
                                  << "| remembered" << (m_seriesPrefs.contains(QStringLiteral("audio")) ? m_seriesPrefs.value(QStringLiteral("audio")).toMap().value(QStringLiteral("lang")).toString() + QLatin1Char('/') + m_seriesPrefs.value(QStringLiteral("audio")).toMap().value(QStringLiteral("title")).toString() : QStringLiteral("-"))
                                  << "| tracks" << tracks.join(QStringLiteral(", "));
}

void MpvPlayer::readWantedLanguages()
{
    m_audioWanted = Languages::parse(m_settings->audioLanguage());
    m_subWanted = Languages::parse(m_settings->subtitleLanguage());
}

void MpvPlayer::rememberTrack(const QString &type, int id)
{
    // (chosen by hand: nothing more is chosen for it this time)
    if (type == u"audio")
        m_audioSettled = true;
    else
        m_subSettled = true;
    if (m_trackKey.isEmpty() || !m_settings->seriesTracks())
        return;
    const QString key = type == u"audio" ? QStringLiteral("audio") : QStringLiteral("sub");
    if (id <= 0) {
        m_seriesPrefs.insert(key, QVariantMap{{QStringLiteral("off"), true}});
        saveSeries();
        return;
    }
    for (const QVariant &v : std::as_const(m_rawTracks)) {
        const QVariantMap t = v.toMap();
        if (t.value(QStringLiteral("type")).toString() != type || t.value(QStringLiteral("id")).toInt() != id)
            continue;
        m_seriesPrefs.insert(key, QVariantMap{
            {QStringLiteral("lang"), t.value(QStringLiteral("lang")).toString()},
            {QStringLiteral("title"), t.value(QStringLiteral("title")).toString()},
            {QStringLiteral("forced"), t.value(QStringLiteral("forced")).toBool()},
            {QStringLiteral("commentary"), isCommentary(t)},
        });
        saveSeries();
        return;
    }
}

bool MpvPlayer::wantedAudioMissing() const
{
    const QList<Languages::Wanted> wanted = Languages::parse(m_settings->audioLanguage());
    if (wanted.isEmpty())
        return false;
    int audio = 0;
    for (const QVariant &v : std::as_const(m_rawTracks)) {
        const QVariantMap t = v.toMap();
        if (t.value(QStringLiteral("type")).toString() != u"audio")
            continue;
        ++audio;
        if (Languages::rank(t, wanted) >= 0)
            return false;
        // (a track that does not say its language might be the one)
        if (Languages::languageOf(t.value(QStringLiteral("lang")).toString()) == 0
            && Languages::languageOf(t.value(QStringLiteral("title")).toString()) == 0)
            return false;
    }
    return audio > 0;
}

QVariantMap MpvPlayer::learnedIntro() const
{
    if (!m_settings->learnIntros())
        return {};
    const QVariantMap intro = m_seriesPrefs.value(QStringLiteral("intro")).toMap();
    if (intro.value(QStringLiteral("hits")).toInt() < 2)
        return {};
    return {{QStringLiteral("start"), intro.value(QStringLiteral("start")).toDouble()},
            {QStringLiteral("end"), intro.value(QStringLiteral("end")).toDouble()}};
}

void MpvPlayer::forgetIntro()
{
    if (!m_seriesPrefs.contains(QStringLiteral("intro")))
        return;
    m_seriesPrefs.remove(QStringLiteral("intro"));
    saveSeries();
    emit seriesChanged();
}

// A seek by hand: the presses of a key in a row, or a drag of the bar, are
// one jump, from where it was to where it ends up
void MpvPlayer::noteSeek(double target)
{
    if (m_idle || !m_hasVideo)
        return;
    if (!m_seekGesture.isActive())
        m_seekFrom = m_time;
    m_seekTo = target;
    m_seekGesture.start();
}

// near the start of an episode, forward by an intro's length: an intro
// skipped. Twice at about the same place, and it is learned for the series.
void MpvPlayer::seekGestureDone()
{
    const double from = m_seekFrom, to = m_seekTo;
    m_seekFrom = m_seekTo = -1;
    if (m_series.isEmpty() || !m_settings->learnIntros() || from < 0 || m_duration < 600)
        return;
    const double jump = to - from;
    if (from > 600 || jump < 20 || jump > 200 || to > 900)
        return;
    QVariantMap intro = m_seriesPrefs.value(QStringLiteral("intro")).toMap();
    const double end = intro.value(QStringLiteral("end")).toDouble();
    int hits = intro.value(QStringLiteral("hits")).toInt();
    if (hits > 0 && std::abs(end - to) < 15) {
        // the same intro: where it ends, a little better known
        hits = std::min(hits + 1, 20);
        intro.insert(QStringLiteral("end"), (end * 2 + to) / 3);
        intro.insert(QStringLiteral("start"), std::min(intro.value(QStringLiteral("start")).toDouble(), from));
    } else {
        hits = 1;
        intro.insert(QStringLiteral("start"), from);
        intro.insert(QStringLiteral("end"), to);
    }
    intro.insert(QStringLiteral("hits"), hits);
    const bool learned = hits == 2;
    m_seriesPrefs.insert(QStringLiteral("intro"), intro);
    saveSeries();
    if (learned || hits > 2)
        emit seriesChanged();
}

// ---- black bars ---------------------------------------------------------------

namespace {
// the picture inside a frame (its black bars left out), as fractions of the
// frame; null when the frame is too dark to tell (a black frame, a night)
QRectF pictureIn(const QImage &source)
{
    const QImage img = source.convertToFormat(QImage::Format_RGB32);
    const int w = img.width(), h = img.height();
    if (w < 32 || h < 32)
        return {};
    const auto luma = [](QRgb p) { return (54 * qRed(p) + 183 * qGreen(p) + 19 * qBlue(p)) >> 8; };
    const auto rowDark = [&](int y, int x0, int x1) {
        const QRgb *line = reinterpret_cast<const QRgb *>(img.constScanLine(y));
        int bright = 0, n = 0;
        for (int x = x0; x < x1; x += 2, ++n)
            if (luma(line[x]) > 26)
                ++bright;
        return n == 0 || bright * 100 < n * 2;
    };
    const auto colDark = [&](int x, int y0, int y1) {
        int bright = 0, n = 0;
        for (int y = y0; y < y1; y += 2, ++n)
            if (luma(reinterpret_cast<const QRgb *>(img.constScanLine(y))[x]) > 26)
                ++bright;
        return n == 0 || bright * 100 < n * 2;
    };
    int top = 0, bottom = h - 1;
    while (top < h && rowDark(top, 0, w))
        ++top;
    while (bottom > top && rowDark(bottom, 0, w))
        --bottom;
    if (bottom - top < h / 4)
        return {};
    int left = 0, right = w - 1;
    while (left < w && colDark(left, top, bottom + 1))
        ++left;
    while (right > left && colDark(right, top, bottom + 1))
        --right;
    if (right - left < w / 4)
        return {};
    // bright enough to be sure of its edges
    double sum = 0;
    int n = 0;
    for (int y = top; y <= bottom; y += 4) {
        const QRgb *line = reinterpret_cast<const QRgb *>(img.constScanLine(y));
        for (int x = left; x <= right; x += 4, ++n)
            sum += luma(line[x]);
    }
    if (n == 0 || sum / n < 22)
        return {};
    return QRectF(double(left) / w, double(top) / h, double(right - left + 1) / w, double(bottom - top + 1) / h);
}
} // namespace

// Where the bars are is decided once, from several frames that agree, and
// then left alone: a picture that zooms in and out as scenes change is
// worse than bars. A file is sampled all along at once (decoded beside
// playback); a stream, from the frames on screen over its first minutes.
// Nothing is cut until enough frames say the same: a dark scene, a title
// on black or a night sky make the picture look smaller than it is, never
// larger, so each edge is where the frames that show most of it put it,
// as long as about half of them agree on it to a few thousandths.
void MpvPlayer::sampleCrop()
{
    if (!m_settings->autoCrop() || !m_hasVideo || m_listenOnly || m_idle || !m_initialized || m_cropDecided)
        return;
    const auto seen = [this](const QImage &frame) {
        const QRectF part = pictureIn(frame);
        if (part.isNull())
            return;
        m_cropSeen << QRect(qRound(part.x() * 1000), qRound(part.y() * 1000),
                            qRound(part.width() * 1000), qRound(part.height() * 1000));
    };
    const QString path = m_path;
    if (QFileInfo(path).isFile()) {
        if (m_cropSamples > 0)
            return;
        m_cropSamples = 1;
        // eight frames from a tenth of the way to nine tenths (a short clip:
        // from where it plays)
        const double length = m_duration;
        const double from = m_time;
        QPointer<MpvPlayer> self(this);
        QThreadPool::globalInstance()->start([self, path, length, from, seen] {
            QList<QImage> frames;
            for (int i = 0; i < 8; ++i) {
                const double at = length > 60 ? length * (0.1 + 0.8 * i / 7.0) : from + 2 + i * 3;
                if (length > 0 && at >= length - 0.5)
                    break;
                const QImage f = Thumbnailer::frameAt(path, at, 0.0, 480);
                if (!f.isNull())
                    frames << f;
            }
            QMetaObject::invokeMethod(QCoreApplication::instance(), [self, path, frames, seen] {
                if (!self || self->m_path != path)
                    return;
                for (const QImage &f : frames)
                    seen(f);
                self->decideCrop(true);
            }, Qt::QueuedConnection);
        });
        return;
    }
    // a stream: the frame on screen (uncut: nothing is cut until it is decided)
    const int sample = m_cropSamples++;
    static const int later[] = {8000, 15000, 25000, 40000, 60000, 60000, 90000};
    const bool last = sample >= int(std::size(later));
    if (!last)
        m_cropTimer.start(later[sample]);
    const char *args[] = {"screenshot-raw", "video", "bgr0", nullptr};
    mpv_node result{};
    int got = mpv_command_ret(m_mpv, args, &result);
    if (got < 0) { // (an older mpv: no format to ask for, bgr0 is its own)
        const char *plain[] = {"screenshot-raw", "video", nullptr};
        got = mpv_command_ret(m_mpv, plain, &result);
    }
    if (got < 0)
        qCDebug(lcPlayer) << "black bars: no frame" << mpv_error_string(got);
    if (got >= 0) {
        const QVariantMap shot = nodeToVariant(&result).toMap();
        const int w = shot.value(QStringLiteral("w")).toInt(), h = shot.value(QStringLiteral("h")).toInt();
        const int stride = shot.value(QStringLiteral("stride")).toInt();
        const QByteArray data = shot.value(QStringLiteral("data")).toByteArray();
        if (w > 0 && h > 0 && stride > 0 && data.size() >= qsizetype(stride) * h) {
            const QImage frame(reinterpret_cast<const uchar *>(data.constData()), w, h, stride, QImage::Format_RGB32);
            seen(frame.scaled(std::min(w, 480), std::min(h, 480 * h / std::max(1, w)), Qt::IgnoreAspectRatio, Qt::FastTransformation));
        }
    }
    mpv_free_node_contents(&result);
    decideCrop(last);
}

void MpvPlayer::decideCrop(bool last)
{
    const int n = int(m_cropSeen.size());
    qCDebug(lcPlayer) << "black bars: frames" << n << (last ? "(last)" : "");
    // (a stream waits for four frames; a file has all it will have)
    if (n < 3 || (!last && n < 4)) {
        if (last) {
            m_cropDecided = true;
            qCDebug(lcPlayer) << "black bars: not enough frames to tell" << n;
        }
        return;
    }
    // each edge's bar: the smallest one seen, if enough frames agree on it
    const auto edge = [&](const std::function<int(const QRect &)> &bar) {
        int least = 1000;
        for (const QRect &r : std::as_const(m_cropSeen))
            least = std::min(least, bar(r));
        int agree = 0;
        for (const QRect &r : std::as_const(m_cropSeen))
            if (bar(r) - least <= 4)
                ++agree;
        return agree * 2 >= n && agree >= 2 ? least : -1;
    };
    int top = edge([](const QRect &r) { return r.y(); });
    int bottom = edge([](const QRect &r) { return 1000 - r.y() - r.height(); });
    int left = edge([](const QRect &r) { return r.x(); });
    int right = edge([](const QRect &r) { return 1000 - r.x() - r.width(); });
    if (std::min({top, bottom, left, right}) < 0) {
        if (last) {
            m_cropDecided = true;
            qCDebug(lcPlayer) << "black bars: the frames do not agree" << m_cropSeen;
        }
        return;   // (a stream: more frames may settle it)
    }
    // bars come in pairs, centered: each pair as its thinner one (a
    // subtitle burnt into one bar does not make it thinner than it is)
    top = bottom = std::min(top, bottom);
    left = right = std::min(left, right);
    // (2 % or less is no bar)
    if (top < 20)
        top = bottom = 0;
    if (left < 20)
        left = right = 0;
    m_cropDecided = true;
    m_cropTimer.stop();
    m_cropUnion = QRect(left, top, 1000 - left - right, 1000 - top - bottom);
    qCDebug(lcPlayer) << "black bars from" << n << "frames:" << m_cropUnion;
    applyCrop();
}

void MpvPlayer::applyCrop()
{
    QString crop;
    if (m_settings->autoCrop() && !m_cropUnion.isNull() && m_hasVideo && !m_subsOnPicture) {
        const int vw = getProperty("video-dec-params/w").toInt(), vh = getProperty("video-dec-params/h").toInt();
        const int rotate = getProperty("video-dec-params/rotate").toInt();
        const QRect r = m_cropUnion;
        const bool rows = r.y() > 0, cols = r.x() > 0;
        // never a turned picture
        if (vw > 0 && vh > 0 && rotate % 180 == 0 && (rows || cols)) {
            // only the sides that have bars move, a pixel inside the edge;
            // even sizes (chroma)
            int x = 0, y = 0, cw = vw, ch = vh;
            if (cols) {
                x = (int(std::ceil(r.x() / 1000.0 * vw)) + 1) & ~1;
                cw = (vw - 2 * x) & ~1;
            }
            if (rows) {
                y = (int(std::ceil(r.y() / 1000.0 * vh)) + 1) & ~1;
                ch = (vh - 2 * y) & ~1;
            }
            if (cw > vw / 4 && ch > vh / 4 && (cw < vw - 8 || ch < vh - 8))
                crop = QStringLiteral("%1x%2+%3+%4").arg(cw).arg(ch).arg(x).arg(y);
        }
    }
    if (crop == m_cropped)
        return;
    m_cropped = crop;
    qCDebug(lcPlayer) << "black bars:" << (crop.isEmpty() ? QStringLiteral("none") : crop);
    // (for this file only: the next one is looked at afresh)
    mpv_set_property_string(m_mpv, "file-local-options/video-crop", crop.isEmpty() ? "" : crop.toUtf8().constData());
    emit croppedChanged();
}
