// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - mpv based player engine
#pragma once

#include <algorithm>

#include <QObject>
#include <QPointer>
#include <QSet>
#include <QColor>
#include <QImage>
#include <QRect>
#include <QTimer>
#include <QElapsedTimer>
#include <QUrl>
#include <QVariant>

#include <mpv/client.h>

#include <atomic>
#include <functional>

#include "languages.h"

class Settings;
class DrmPlayback;
class MotionRuntime;
class TorrentEngine;
class Hosts;

// Thin Qt wrapper around libmpv exposed to QML as the `Player` singleton.
//
// mpv renders into a native window (`attachWindow`) so that its D3D11 output
// can switch the swap chain to HDR and use the GPU video processor
// (NVIDIA RTX Video Super Resolution / RTX Video HDR, Intel VSR).
class MpvPlayer : public QObject
{
    Q_OBJECT

    Q_PROPERTY(bool idle READ idle NOTIFY idleChanged FINAL)
    Q_PROPERTY(bool paused READ paused NOTIFY pausedChanged FINAL)
    Q_PROPERTY(bool playing READ playing NOTIFY pausedChanged FINAL)
    Q_PROPERTY(double time READ time NOTIFY timeChanged FINAL)
    Q_PROPERTY(double duration READ duration NOTIFY durationChanged FINAL)
    Q_PROPERTY(double position READ position NOTIFY timeChanged FINAL)
    Q_PROPERTY(bool seekable READ seekable NOTIFY seekableChanged FINAL)
    // a stream (not a file here): how far it is already downloaded, 0..1 of
    // its length (-1: a file, or not known)
    Q_PROPERTY(double buffered READ buffered NOTIFY bufferedChanged FINAL)
    // the seek bar can show frames of it (a file, or a plain web link)
    Q_PROPERTY(bool seekPreviews READ seekPreviews NOTIFY seekableChanged FINAL)
    Q_PROPERTY(double volume READ volume WRITE setVolume NOTIFY volumeChanged FINAL) // 0..1.3
    Q_PROPERTY(bool muted READ muted WRITE setMuted NOTIFY mutedChanged FINAL)
    Q_PROPERTY(double speed READ speed WRITE setSpeed NOTIFY speedChanged FINAL)
    Q_PROPERTY(QString title READ title NOTIFY metadataChanged FINAL)
    // the subtitle shown now, as text (the bubbles ARIS draws), and whether
    // the track has a look of its own (ASS: libass draws it, as it is)
    Q_PROPERTY(QString subText READ subText NOTIFY subTextChanged FINAL)
    Q_PROPERTY(bool subStyled READ subStyled NOTIFY subTextChanged FINAL)
    Q_PROPERTY(QString artist READ artist NOTIFY metadataChanged FINAL)
    Q_PROPERTY(QString album READ album NOTIFY metadataChanged FINAL)
    Q_PROPERTY(QString path READ path NOTIFY metadataChanged FINAL)
    Q_PROPERTY(QUrl url READ url NOTIFY metadataChanged FINAL)
    Q_PROPERTY(QString format READ format NOTIFY metadataChanged FINAL)
    Q_PROPERTY(bool hasVideo READ hasVideo NOTIFY tracksChanged FINAL)
    // a video heard and not seen: the picture is not decoded (hasVideo stays)
    Q_PROPERTY(bool listenOnly READ listenOnly WRITE setListenOnly NOTIFY listenOnlyChanged FINAL)
    // the audio goes to the receiver encoded: the equalizer and night mode wait
    Q_PROPERTY(bool audioBitstream READ audioBitstream NOTIFY audioBitstreamChanged FINAL)
    Q_PROPERTY(bool hasCover READ hasCover NOTIFY coverChanged FINAL)
    Q_PROPERTY(QUrl cover READ cover NOTIFY coverChanged FINAL)
    Q_PROPERTY(QVariantList audioTracks READ audioTracks NOTIFY tracksChanged FINAL)
    Q_PROPERTY(QVariantList subtitleTracks READ subtitleTracks NOTIFY tracksChanged FINAL)
    // the audio language wanted (Settings › Playback) is surely not here:
    // every audio track says its language, and none is a wanted one
    Q_PROPERTY(bool wantedAudioMissing READ wantedAudioMissing NOTIFY tracksChanged FINAL)
    Q_PROPERTY(QVariantList chapters READ chapters NOTIFY chaptersChanged FINAL) // [{index, position, time, title}]
    Q_PROPERTY(int chapter READ chapter WRITE setChapter NOTIFY chapterChanged FINAL)
    Q_PROPERTY(QVariantList queue READ queue NOTIFY queueChanged FINAL)
    Q_PROPERTY(int queuePosition READ queuePosition NOTIFY queueChanged FINAL)
    Q_PROPERTY(bool shuffle READ shuffle WRITE setShuffle NOTIFY shuffleChanged FINAL)
    Q_PROPERTY(int repeatMode READ repeatMode WRITE setRepeatMode NOTIFY repeatModeChanged FINAL) // 0 off, 1 all, 2 one
    // the picture as it is in the file, for VS mode (setUntouched)
    Q_PROPERTY(bool untouched READ untouched WRITE setUntouched NOTIFY untouchedChanged FINAL)
    Q_PROPERTY(QString enhancementStatus READ enhancementStatus NOTIFY enhancementStatusChanged FINAL)
    // smooth motion now (Windows): 0 off, 1 frames blended, 2 RIFE
    Q_PROPERTY(int motionMode READ motionMode NOTIFY motionModeChanged FINAL)
    // RIFE's pictures a second (with motionMode 2)
    Q_PROPERTY(double motionFps READ motionFps NOTIFY motionModeChanged FINAL)
    // the video's HDR format ("Dolby Vision", "HDR10+", "HDR10", "HLG" or empty)
    Q_PROPERTY(QString hdrFormat READ hdrFormat NOTIFY hdrChanged FINAL)
    // the Dolby Vision profile of the video (-1: none), whether or not it is applied
    Q_PROPERTY(int dolbyVisionProfile READ dolbyVisionProfile NOTIFY hdrChanged FINAL)
    // Dolby Vision can be turned off for it (it has an HDR10 or HLG base layer)
    Q_PROPERTY(bool dolbyVisionSwitchable READ dolbyVisionSwitchable NOTIFY hdrChanged FINAL)
    // the output is HDR (the swap chain was switched to HDR10)
    Q_PROPERTY(bool hdrOutput READ hdrOutput NOTIFY hdrChanged FINAL)
    // "4K", "HD" or empty, for the badges next to the title
    Q_PROPERTY(QString videoQuality READ videoQuality NOTIFY hdrChanged FINAL)
    // width / height as shown (anamorphic videos included); 16:9 before it is known
    Q_PROPERTY(double videoAspect READ videoAspect NOTIFY hdrChanged FINAL)
    // what the sound of the playing track is: "Dolby Atmos", "Dolby TrueHD",
    // "DTS-HD MA", "5.1"… (video) or "Lossless", "Hi-Res Lossless" (music)
    Q_PROPERTY(QStringList audioBadges READ audioBadges NOTIFY tracksChanged FINAL)
    // live playback adjustments (keys: subDelay, audioDelay, subScale, subVisible,
    // aspect, panscan, rotation, deinterlace, abA, abB, audioDevice, audioDevices,
    // hwdec, ontop): set them with setOption(<mpv name>, value) / adjust()
    Q_PROPERTY(QVariantMap tuning READ tuning NOTIFY tuningChanged FINAL)
    // the highest volume (1 = 100 %), from Settings.volumeMax
    Q_PROPERTY(double maxVolume READ maxVolume NOTIFY maxVolumeChanged FINAL)
    // a moment without the file while Get Info rewrites it (idle meanwhile)
    Q_PROPERTY(bool reloading READ reloading NOTIFY reloadingChanged FINAL)
    // a video is opening: no picture yet (a torrent can take a while)
    Q_PROPERTY(bool loadingVideo READ loadingVideo NOTIFY loadingChanged FINAL)
    // playback waits for data (a stream or a torrent)
    Q_PROPERTY(bool buffering READ buffering NOTIFY loadingChanged FINAL)
    // the video's first picture is drawn (until then, the player shows its own ground)
    Q_PROPERTY(bool pictureReady READ pictureReady NOTIFY pictureReadyChanged FINAL)
    // equalizer: the bands' frequencies (Hz) and the presets {id, name, gains}
    Q_PROPERTY(QVariantList equalizerBands READ equalizerBands CONSTANT FINAL)
    Q_PROPERTY(QVariantList equalizerPresets READ equalizerPresets CONSTANT FINAL)
    // sleep timer: minutes left (rounded up), -1 at the end of the current item, 0 off
    Q_PROPERTY(int sleepTimer READ sleepTimer NOTIFY sleepTimerChanged FINAL)
    // the colors of what is playing (a frame sampled every few seconds, or the
    // cover): the glass of the controls takes them. Luma 0..1
    Q_PROPERTY(QColor ambientColor READ ambientColor NOTIFY ambientChanged FINAL)
    Q_PROPERTY(qreal ambientLuma READ ambientLuma NOTIFY ambientChanged FINAL)
    // the series what plays is an episode of (empty: none): the tracks chosen
    // for one episode are chosen for the next, and an intro skipped by hand is learned
    Q_PROPERTY(QString series READ series NOTIFY seriesChanged FINAL)
    // the intro learned from the earlier episodes (skipped by hand twice at
    // about the same place): {start, end} in seconds, or empty
    Q_PROPERTY(QVariantMap learnedIntro READ learnedIntro NOTIFY seriesChanged FINAL)
    // it went on from where it was left: there (seconds); 0 when it started
    // from the beginning (until another file opens)
    Q_PROPERTY(double resumedFrom READ resumedFrom NOTIFY resumedChanged FINAL)
    // the black bars cut away (Settings.autoCrop): the picture's rect in the
    // frame as "WxH+X+Y", empty when nothing is cut
    Q_PROPERTY(QString cropped READ cropped NOTIFY croppedChanged FINAL)
    // protected video (an add-on's, Windows): not mpv's, ARIS's protected
    // player plays it (DrmPlayback): no enhancements, speed or frames of it
    Q_PROPERTY(bool protectedVideo READ protectedVideo NOTIFY protectedVideoChanged FINAL)

public:
    explicit MpvPlayer(Settings *settings, QObject *parent = nullptr);
    ~MpvPlayer() override;

    // must be called once, before any playback: with the native video window
    // (Windows) or 0 to render through the libmpv render API (MpvVideoItem)
    void attachWindow(quintptr winId);
    mpv_handle *handle() const { return m_initialized ? m_mpv : nullptr; }
    // render API: the video item created its render context, queued files can play
    void setRenderReady();
    // stop playback and destroy mpv. With a native video window this must run
    // while that window still exists (on quit), or the video output thread
    // keeps presenting into a destroyed HWND.
    void shutdown();
    // before a fast exit: remember the position, stop output
    void prepareExit();
    bool usesRenderApi() const { return m_renderApi; }
    // macOS (MetalFX): the video's size as shown (turned) while Super
    // Resolution should upscale it, else empty. Any thread.
    QSize nativeUpscaleSource() const
    {
        return m_nativeUpscale.load() ? QSize(m_nativeWidth.load(), m_nativeHeight.load()) : QSize();
    }
    // macOS: the video's size as shown (turned), whatever the settings. Any thread.
    QSize shownVideoSize() const { return QSize(m_nativeWidth.load(), m_nativeHeight.load()); }
    // the video item: how much it upscales right now (1: not), and whether
    // ArtCNN doubles first (MetalFX or Lanczos the rest). Any thread.
    void reportNativeUpscale(double scale, bool artcnn = false);
    // macOS: ArtCNN chosen (Super Resolution on), the video item running it
    // in Metal. Any thread.
    bool nativeArtCnn() const { return m_nativeArtCnn.load(); }
    // macOS: smooth motion wanted (VideoToolbox frame interpolation, Settings):
    // the video's frame rate, else 0. Any thread.
    double motionSourceFps() const { return m_motionFps.load(); }
    // the video item: Apple's super resolution in use (its factor, 1: none)
    // and whether it interpolates frames. Any thread.
    void reportVideoEffects(double appleScale, bool interpolating);
    // macOS: the video goes to an EDR layer that shows `headroom` × white at
    // most (0: SDR, the scene's): mpv draws linear light up to there
    void setEdrHeadroom(double headroom);

    // display size in device pixels, used to pick the super resolution factor
    bool untouched() const { return m_untouched; }
    void setUntouched(bool on);
    Q_INVOKABLE void setDisplaySize(int width, int height);
    // the picture turned: "auto" (to the window's shape, Settings.autoRotate)
    // or by hand, "0" (as the file has it), "90", "180", "270"; what to say of it
    Q_INVOKABLE QString rotateTo(const QString &value);
    void setHdrDisplay(bool hdr);
    void setGpuVendor(uint vendorId);
    // Windows: RIFE for smooth motion at its best
    void setMotionRuntime(MotionRuntime *motion);
    // a nicer title for local files (the library's), tried before the tags
    void setTitleProvider(std::function<QString(const QString &path)> provider) { m_titleProvider = std::move(provider); }
    // more about a queue item (an add-on's episode: {title, detail, image})
    void setQueueInfoProvider(std::function<QVariantMap(const QString &filename)> provider) { m_queueInfoProvider = std::move(provider); }
    // asks it again (what it knows changed)
    // what a link is, when a playlist knows it ({ title, artist, art, duration })
    void setLinkInfoProvider(std::function<QVariantMap(const QString &url)> provider) { m_linkInfoProvider = std::move(provider); }
    void refreshQueueInfo();
    void refreshTitle() { emit metadataChanged(); }
    // the series a file is an episode of ("" when it is none): a key that stays
    // the same for all its episodes
    void setSeriesProvider(std::function<QString(const QString &path)> provider) { m_seriesProvider = std::move(provider); }
    QString series() const { return m_series; }
    // what a list of languages was read as ("Spanish → English"), for Settings
    Q_INVOKABLE QString describeLanguages(const QString &text) const { return Languages::describe(text); }
    QVariantMap learnedIntro() const;
    // the learned intro is wrong: forgotten (learned again from scratch)
    Q_INVOKABLE void forgetIntro();
    double resumedFrom() const { return m_resumedFrom; }
    QString cropped() const { return m_cropped; }

    bool idle() const { return m_idle; }
    bool paused() const { return m_paused; }
    bool playing() const { return !m_idle && !m_paused; }
    double time() const { return m_time; }
    double duration() const { return m_duration; }
    double position() const { return m_duration > 0 ? m_time / m_duration : 0; }
    bool seekable() const { return m_seekable; }
    double buffered() const { return m_bufferedEnd >= 0 && m_duration > 0 ? std::min(1.0, m_bufferedEnd / m_duration) : -1; }
    bool seekPreviews() const;
    double volume() const { return m_volume / 100.0; }
    bool muted() const { return m_muted; }
    double speed() const { return m_speed; }
    // (of a styled track: the lines said, without its signs)
    QString subText() const { return m_subStyled ? m_subSpoken : m_subText; }
    bool subStyled() const { return m_subStyled; }
    QString title() const;
    QString artist() const { return m_artist; }
    QString album() const { return m_album; }
    QString path() const { return m_path; }
    QUrl url() const;
    QString format() const { return m_format; }
    bool audioBitstream() const { return m_bitstream; }
    bool hasVideo() const { return m_hasVideo; }
    bool protectedVideo() const { return m_drmActive; }
    // macOS: protected video's own layer (AVPlayerLayer), for MpvVideoItem to place
    void *protectedLayer() const;
    bool listenOnly() const { return m_listenOnly; }
    void setListenOnly(bool on);
    bool hasCover() const { return !m_cover.isNull(); }
    QUrl cover() const;
    QImage coverImage() const { return m_cover; }
    QVariantList audioTracks() const { return m_audioTracks; }
    QVariantList subtitleTracks() const { return m_subtitleTracks; }
    bool wantedAudioMissing() const;
    QVariantList chapters() const { return m_chapters; }
    int chapter() const { return m_chapter; }
    QVariantList queue() const { return m_queue; }
    int queuePosition() const { return m_queuePos; }
    bool shuffle() const { return m_shuffle; }
    int repeatMode() const { return m_repeatMode; }
    QString enhancementStatus() const { return m_enhancementStatus; }
    int motionMode() const { return m_motionMode; }
    double motionFps() const { return m_rifeFps; }
    QString hdrFormat() const;
    int dolbyVisionProfile() const { return m_dvProfile; }
    bool dolbyVisionSwitchable() const { return m_dvProfile >= 0 && m_dvProfile != 5; }
    bool dolbyVisionApplied() const;
    bool hdrOutput() const { return m_outTransfer == u"pq" || m_outTransfer == u"hlg"; }
    QString videoQuality() const;
    QStringList audioBadges() const { return m_audioBadges; }
    QVariantMap tuning() const { return m_tuning; }
    double maxVolume() const;
    double videoAspect() const { return m_videoAspect > 0.1 ? m_videoAspect : 16.0 / 9.0; }
    bool reloading() const { return m_reloading; }
    bool loadingVideo() const { return m_loadingVideo; }
    bool pictureReady() const { return m_pictureReady; }
    bool buffering() const { return m_buffering; }
    // torrents play through it (visiv-torrent://)
    void setTorrentEngine(TorrentEngine *engine);
    // videos on other websites: MEGA's read here, the pages through yt-dlp
    void setHosts(Hosts *hosts);
    QVariantList equalizerBands() const;
    QVariantList equalizerPresets() const;
    // a band's gain in dB (the preset becomes "custom"), or a whole preset
    Q_INVOKABLE void setEqualizerBand(int band, double gain);
    Q_INVOKABLE void setEqualizerPreset(const QString &id);

    // the file `path` is rewritten (Get Info): if it is playing, it is let go
    // while `whileReleased` runs, then continues where it was. Otherwise
    // `whileReleased` runs at once.
    void releaseFile(const QString &path, std::function<void()> whileReleased);
    // the cover of `path` changed (a custom one was set or removed)
    void reloadCover(const QString &path);
    int sleepTimer() const;
    QColor ambientColor() const { return m_ambientColor; }
    qreal ambientLuma() const { return m_ambientLuma; }

    // codec, format, color and output details for the media info panel
    Q_INVOKABLE QVariantList mediaInfo() const;

public slots:
    void open(const QList<QUrl> &urls, bool append = false);
    // files opened from outside the library (command line, Explorer, drag and
    // drop, Open File): one file on its own continues with the rest of its folder
    void openExternal(const QList<QUrl> &urls);
    // 0 off, -1 at the end of what is playing, otherwise minutes; pauses then
    void setSleepTimer(int minutes);
    void openUrl(const QUrl &url) { open({url}); }
    // a link from an add-on: its title, the headers it asks for, where to start
    void openStream(const QString &url, const QString &title, const QVariantMap &headers, double start = 0);
    // an add-on's protected link: {url, title, start, drm: {system, licenseUrl,
    // headers, robustness}} (DrmPlayback, in the video's window; mpv stops)
    void openProtected(const QVariantMap &stream);
    // an add-on's link into the queue (after the current item, or at the end)
    void enqueueStream(const QString &url, const QString &title, const QVariantMap &headers, bool next);
    // play `urls` as the queue, starting at `index`
    void openAt(const QList<QUrl> &urls, int index);
    void togglePause();
    void setPaused(bool paused);
    void stop();
    void seekRelative(double seconds);
    void seekToPosition(double position, bool exact = false);
    void next();
    void previous();
    void playIndex(int index);
    void setVolume(double volume);
    void setMuted(bool muted);
    void setSpeed(double speed);
    void setAudioTrack(int id);
    void setSubtitleTrack(int id); // 0 disables
    void addSubtitle(const QUrl &url);
    void setShuffle(bool shuffle);
    void setRepeatMode(int mode);
    void applyEnhancements();
    void setChapter(int index);

    // generic access for the less common controls
    void setOption(const QString &name, const QVariant &value);
    void adjust(const QString &name, double delta);   // mpv "add"
    void run(const QVariantList &args);                // any mpv command

    QString screenshot(bool withSubtitles);            // returns the file written
    void frameStep(bool back);
    void cycleAbLoop();
    void jumpTo(double seconds);

    // queue
    void enqueue(const QList<QUrl> &urls);
    void playNext(const QList<QUrl> &urls);
    void removeFromQueue(int index);
    void moveInQueue(int from, int to);
    void clearQueue(); // everything but the current item
    void nextChapter();
    void previousChapter();

signals:
    void subTextChanged();
    void audioBitstreamChanged();
    void idleChanged();
    void pausedChanged();
    void timeChanged();
    void durationChanged();
    void seekableChanged();
    void bufferedChanged();
    void volumeChanged();
    void mutedChanged();
    void speedChanged();
    void metadataChanged();
    void tracksChanged();
    void listenOnlyChanged();
    void coverChanged();
    void chaptersChanged();
    void chapterChanged();
    void queueChanged();
    void shuffleChanged();
    void repeatModeChanged();
    void enhancementStatusChanged();
    void untouchedChanged();
    void motionModeChanged();
    // (macOS) the video item picks its sizes again
    void videoScalingChanged();
    void hdrChanged();
    void tuningChanged();
    void maxVolumeChanged();
    void reloadingChanged();
    void sleepTimerChanged();
    void ambientChanged();
    void sleepTimerFired();
    void fileLoaded();
    void loadingChanged();
    void pictureReadyChanged();
    void endOfFile();
    // it played to its end (not stopped, not replaced, not failed)
    void finished();
    // it could not be opened (a link that answers with an error, a file
    // that is not there): what it was, and mpv's reason
    void loadFailed(const QString &path, const QString &error);
    // a link that could not even be given to mpv (a MEGA link without its
    // file): why, in words
    void openFailed(const QString &why);
    // (something to say of what plays)
    void notice(const QString &text);
    // protected video that did not play: what it was, why (in words)
    void protectedFailed(const QString &url, const QString &why);
    void protectedVideoChanged();
    void seriesChanged();
    void resumedChanged();
    void croppedChanged();

    // (VS mode reads the main player's mpv and torrents)
    friend class MirrorPlayer;
    friend class Cast;

private:
    friend class Lyrics;
    void processEvents();
    void handleProperty(const mpv_event_property *prop);
    void updateTracks(const mpv_node *node);
    void updateChapters(const mpv_node *node);
    void rebuildChapters();
    void updateQueue(const mpv_node *node);
    void buildQueue();
    void updateMetadata(const mpv_node *node);
    void grabCover();
    void saveResume();
    void loadFileCover();
    static bool isMusicPath(const QString &path);
    void command(const QVariantList &args);
    // (the same, not waited for: the video's filters, which mpv may take a
    // second to rebuild, while the interface goes on)
    void commandAsync(const QVariantList &args);
    void commandNamed(const QVariantMap &args);
    void setProperty(const char *name, const QVariant &value);
    QVariant getProperty(const char *name) const;
    void setEnhancementStatus(const QString &status);
    QStringList chosenShaders(double factor, QStringList *status) const;
    QString streamOptions(const QString &url, const QString &title, const QVariantMap &headers, double start);
    void applyShaders(const QStringList &paths);
    QStringList m_appliedShaders;
    // ---- a video on the web that opens as if it could not be moved through (StreamCheck) ----
    void checkStream();
    void openAgain(double at);
    // its length, while it is not said and grows as it loads: from how much of the
    // file that much of it is
    double wholeLength(double known);
    // (past what has loaded, where only that can be reached: said, and true)
    bool noFurther(double to);
    struct Opened { QVariantMap headers; double start = 0; bool checked = false; };
    QHash<QString, Opened> m_opened;       // how each link was opened
    QSet<QString> m_inPieces;              // those whose server gives pieces, though it does not say so
    QHash<QString, QString> m_closedLists; // HLS films whose list was not closed: the copy opened in its place
    bool m_cacheOnly = false;              // only what has loaded can be reached
    int m_grew = 0;
    double m_guess = 0;
    qint64 m_wholeBytes = -1;              // (of what plays now, when mpv does not know)
    QSet<QString> m_guardedLinks; // opened with headers of their own

    Settings *m_settings = nullptr;
    std::function<QString(const QString &)> m_titleProvider;
    std::function<QVariantMap(const QString &)> m_queueInfoProvider;
    std::function<QVariantMap(const QString &)> m_linkInfoProvider;
    QVariantList m_queueRaw; // mpv's playlist as it came
    mpv_handle *m_mpv = nullptr;
    bool m_initialized = false;
    bool m_renderApi = false;
    bool m_renderReady = false;
    QList<QUrl> m_pending;
    QString m_opening; // what loads (for loadFailed)

    bool m_idle = true;
    bool m_paused = false;
    double m_time = 0;
    double m_duration = 0;
    bool m_seekable = false;
    double m_bufferedEnd = -1; // seconds (demuxer-cache-time), streams only
    double m_volume = 100;
    bool m_muted = false;
    double m_speed = 1.0;
    QString m_mediaTitle;
    QString m_artist;
    QString m_album;
    QString m_path;
    QString m_format;
    bool m_hasVideo = false;
    bool m_listenOnly = false;
    // the picture to take back up (its track id; 0: mpv's choice)
    int m_listenVid = 0;
    bool m_hasAlbumArt = false;
    QImage m_cover;
    int m_coverSerial = 0;
    QVariantList m_audioTracks;
    QVariantList m_subtitleTracks;
    QVariantList m_chapters;
    QVariantList m_chapterList; // raw mpv chapter-list
    int m_chapter = -1;
    QVariantList m_queue;
    int m_queuePos = -1;
    bool m_shuffle = false;
    int m_repeatMode = 0;

    int m_videoWidth = 0;
    double m_videoAspect = 0;
    int m_videoHeight = 0;
    int m_displayWidth = 0;
    int m_displayHeight = 0;
    // the biggest it has been shown at, this file: smaller (the mini player)
    // keeps its enhancement as it was, scaled down, not rebuilt for the small size
    int m_bigWidth = 0;
    int m_bigHeight = 0;
    // the picture as the file means it to be seen (its size with the aspect,
    // its own rotation), for turning it to the window's shape (Settings.autoRotate)
    int m_videoDw = 0;
    int m_videoDh = 0;
    int m_videoRotate = 0;
    int m_shownRotate = 0;      // video-params' rotation (the file's and the user's)
    int m_rotateApplied = -1;   // what auto-rotation set (-1: nothing)
    void applyAutoRotate();
    bool m_hdrDisplay = false;
    // HDR source and output (video-params / track-list / video-target-params)
    QString m_srcTransfer;
    QString m_outTransfer;
    int m_dvProfile = -1;
    bool m_dvStripped = false;
    TorrentEngine *m_torrents = nullptr;
    Hosts *m_hosts = nullptr;
    bool m_loadingVideo = false;
    // websites' pages (assets/mpv/aris_pages.lua asks, Hosts reads)
    void pageAsked(const QString &id, const QString &url, const QString &format, bool wanted);
    void prepareNextPage();
    void loadPagesScript();
    QString m_page;       // being opened or played
    QString m_pageFormat;
    int m_pagesFailed = 0; // one after another
    bool m_pictureReady = false;
    double m_pictureFrom = -1; // (in case the first frame goes unannounced: time moving on)
    bool m_buffering = false;
    QString m_subText;
    QString m_subSpoken;
    double m_subFontSize = 0; // mpv's own
    bool m_subStyled = false;
    void setLoadingVideo(bool loading);
    void setPictureReady(bool ready);
    void playTorrentFiles(const QList<QUrl> &files, int start);
    bool m_hdr10Plus = false;
    QStringList m_audioBadges;
    static QStringList computeAudioBadges(const QVariantMap &track, bool video);
    void applyHdrMode();
    void applyDolbyVision();
    uint m_gpuVendor = 0;
    QString m_appliedFilter;
    // smooth motion (Windows): 0 off, 1 mpv's blending, 2 RIFE
    int m_motionMode = 0;
    bool m_rifeFailed = false;
    int m_rifeCheck = 0;
    // the screen's rate (mpv's display-fps; 0 unknown), RIFE's pictures a
    // second now and the ones of them it works out (the rest: the video's
    // own), and the most it may work out a second, for videos up to 1080p and
    // above (lowered when it cannot keep up)
    double m_displayHz = 0;
    double m_rifeFps = 0;
    double m_rifeWork = 0;
    double m_rifeBudget[2] = {1e9, 1e9};
    // a pause, a seek, the stream waiting or another speed: counted, so a
    // look at how RIFE keeps up leaves out the time it had one
    int m_paceBreaks = 0;
    // mpv's last error about RIFE's filter, since it was put in
    QString m_motionError;
    QString m_appliedMotion;
    QPointer<MotionRuntime> m_motion;
    QString m_srcMatrix;
    QString m_srcLevels;
    QString m_enhancementStatus;
    std::atomic<bool> m_nativeUpscale{false};
    std::atomic<bool> m_nativeArtCnn{false};
    std::atomic<bool> m_artCnnUsed{false};
    std::atomic<int> m_nativeWidth{0};
    std::atomic<int> m_nativeHeight{0};
    std::atomic<int> m_nativeScale{100}; // ×100
    double m_edrHeadroom = 0;
    std::atomic<double> m_motionFps{0};
    std::atomic<int> m_appleScale{100};
    std::atomic<bool> m_interpolating{false};
    // audio held back as long as each picture is (smooth motion shows it a
    // frame later); what is in mpv's audio-delay now on top of the user's
    double m_motionDelayApplied = 0;
    void applyMotionDelay();
    void checkRife(double wanted, int check, int tries);
    void checkRifePace(int check, int seconds, int strikes = 0);
    QVariantMap m_tuning;
    QTimer m_enhanceTimer;
    bool m_untouched = false;
    // (a test picture is always seen as it is: made frames or a sharper edge would spoil the test)
    bool asItIs() const { return m_untouched || url().toString().contains(QLatin1String("/aris-patterns/")); }
    QVariantMap m_colorsBefore; // the colors set by hand, while it is untouched
    QTimer m_sleepTimer;      // fires when the time is up
    QTimer m_sleepTick;       // refreshes the minutes left
    bool m_sleepAtEnd = false;
    bool m_folderPlaylistArmed = false;
    void applyNightMode();
    // Settings' subtitle look (style, color, typeface, background) to mpv
    void applySubtitleLook();
    void applyAudio();
    void applyEqualizer();

    void sampleAmbient();
    void setAmbient(const QImage &image);
    QColor m_ambientColor = QColor(40, 40, 46);
    qreal m_ambientLuma = 0.15;
    QTimer m_ambientTimer;
    QTimer m_equalizerTimer;
    int m_sampleRate = 0;
    // the audio goes to the receiver encoded (passthrough of Dolby/DTS):
    // no filter can touch it, and one in the chain keeps playback from starting
    bool m_bitstream = false;
    bool updateBitstream(const QString &codec);
    QString expectedAudioCodec() const;
    double m_restartAt = -1;
    QElapsedTimer m_timeClock;  // since the last timeChanged()
    double m_emittedTime = 0;
    QTimer m_timeFlush;      // the position to continue at after releaseFile()
    bool m_customCover = false;
    bool m_reloading = false;
    int m_ambientRequest = 0;
    bool m_ambientBusy = false;

    // ---- what is remembered of a series (series.ini) ----
    std::function<QString(const QString &)> m_seriesProvider;
    QString m_series;
    QVariantMap m_seriesPrefs;     // audio: {lang, title}, sub: {lang, title, forced, off}, intro: {start, end, hits}
    QVariantList m_rawTracks;      // mpv's track-list as it came
    QString m_trackKey;            // where tracks picked by hand are kept: the series, or else the file
    bool m_tracksPending = false;  // tracks still to choose (they may come later: a subtitle from an add-on)
    QElapsedTimer m_tracksSince;
    bool m_audioSettled = false;   // chosen by hand, or as remembered, or in the first wanted language
    bool m_subSettled = false;
    int m_audioRank = -1;          // where what was chosen stands in the wanted languages
    int m_subRank = -1;
    QList<Languages::Wanted> m_audioWanted, m_subWanted;
    void readWantedLanguages();
    void logAudioChoice();
    void identifySeries();
    void saveSeries();
    void applySeriesTracks();
    void rememberTrack(const QString &type, int id);
    // a seek by hand: one gesture (several presses of a key, a drag) from where it started to where it ended
    double m_seekFrom = -1;
    double m_seekTo = -1;
    QTimer m_seekGesture;
    void noteSeek(double target);
    void seekGestureDone();
    // resuming
    double m_resumedFrom = 0;
    bool m_firstRestart = false;
    // black bars
    QString m_cropped;
    QRect m_cropUnion;   // the picture, once the samples agree on its bars (in 1/1000 of the frame)
    QList<QRect> m_cropSeen; // where the picture was in each sampled frame (too dark ones left out)
    int m_cropSamples = 0;
    bool m_subsOnPicture = false;
    bool m_cropDecided = false;
    QTimer m_cropTimer;
    void sampleCrop();
    void decideCrop(bool last);
    void applyCrop();

    // ---- protected video ----
    DrmPlayback *m_drm = nullptr;
    bool m_drmActive = false;
    quintptr m_videoHost = 0; // the video's window
    QString m_drmUrl;
    // back to mpv: to nothing (stopped, ended, failed), or to what it opens now
    void leaveProtected(bool toIdle);
};
