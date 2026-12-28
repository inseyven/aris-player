// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "crashnote.h"
#include "thumbnailer.h"
#include "decodeworker.h"

#include <memory>
#include <mutex>

#include <QCryptographicHash>
#include <QDir>
#include <QFileInfo>
#include <QMutex>
#include <QRunnable>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QUrl>

#include <algorithm>
#include <cmath>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/imgutils.h>
#include <libavutil/pixdesc.h>
#include <libswscale/swscale.h>
}

namespace {

struct FormatGuard {
    AVFormatContext *ctx = nullptr;
    ~FormatGuard() { if (ctx) avformat_close_input(&ctx); }
};
struct CodecGuard {
    AVCodecContext *ctx = nullptr;
    ~CodecGuard() { if (ctx) avcodec_free_context(&ctx); }
};
struct FrameGuard {
    AVFrame *frame = av_frame_alloc();
    ~FrameGuard() { av_frame_free(&frame); }
};
struct PacketGuard {
    AVPacket *pkt = av_packet_alloc();
    ~PacketGuard() { av_packet_free(&pkt); }
};

// ---- HDR (PQ / HLG, BT.2020) to SDR (sRGB, BT.709) -------------------------

double pqToNits(double e)
{
    const double m1 = 2610.0 / 16384, m2 = 2523.0 / 4096 * 128;
    const double c1 = 3424.0 / 4096, c2 = 2413.0 / 4096 * 32, c3 = 2392.0 / 4096 * 32;
    const double p = std::pow(std::max(e, 0.0), 1.0 / m2);
    return 10000.0 * std::pow(std::max(p - c1, 0.0) / (c2 - c3 * p), 1.0 / m1);
}

double hlgToLinear(double e) // relative scene light, 0..1 (+ OOTF approximated by the exposure below)
{
    const double a = 0.17883277, b = 1 - 4 * a, c = 0.5 - a * std::log(4 * a);
    return e <= 0.5 ? e * e / 3.0 : (std::exp((e - c) / a) + b) / 12.0;
}

double hable(double x)
{
    const double A = 0.15, B = 0.50, C = 0.10, D = 0.20, E = 0.02, F = 0.30;
    return ((x * (A * x + C * B) + D * E) / (x * (A * x + B) + D * F)) - E / F;
}

double srgbEncode(double v)
{
    v = std::clamp(v, 0.0, 1.0);
    return v <= 0.0031308 ? 12.92 * v : 1.055 * std::pow(v, 1 / 2.4) - 0.055;
}

// `src` is RGBX64 with BT.2020 primaries and a PQ/HLG transfer; returns sRGB / BT.709
QImage toneMap(const QImage &src, bool pq)
{
    QImage out(src.size(), QImage::Format_RGB888);
    const double white = hable(11.2);
    // 2020 -> 709 primaries
    static const double M[3][3] = {{1.6605, -0.5876, -0.0728}, {-0.1246, 1.1329, -0.0083}, {-0.0182, -0.1006, 1.1187}};
    // build a lookup for the transfer function (16-bit input)
    static QList<float> lutPq, lutHlg;
    static QMutex lutMutex;
    {
        QMutexLocker lock(&lutMutex);
        QList<float> &lut = pq ? lutPq : lutHlg;
        if (lut.isEmpty()) {
            lut.resize(65536);
            for (int i = 0; i < 65536; ++i) {
                const double e = i / 65535.0;
                // relative to SDR reference white (203 nits)
                lut[i] = float(pq ? pqToNits(e) / 203.0 : hlgToLinear(e) * 4.9);
            }
        }
    }
    const QList<float> &lut = pq ? lutPq : lutHlg;
    const double exposure = 2.0;
    for (int y = 0; y < src.height(); ++y) {
        const quint16 *in = reinterpret_cast<const quint16 *>(src.constScanLine(y));
        uchar *o = out.scanLine(y);
        for (int x = 0; x < src.width(); ++x) {
            const double r = lut[in[0]], g = lut[in[1]], b = lut[in[2]];
            in += 4;
            // tone map the luminance (per channel mapping shifts hues), then
            // convert the primaries and pull out of gamut colors toward grey
            const double Y = 0.2627 * r + 0.6780 * g + 0.0593 * b;
            const double mapped = hable(Y * exposure) / white;
            const double k = Y > 1e-6 ? mapped / Y : 0;
            double rgb[3] = {
                k * (M[0][0] * r + M[0][1] * g + M[0][2] * b),
                k * (M[1][0] * r + M[1][1] * g + M[1][2] * b),
                k * (M[2][0] * r + M[2][1] * g + M[2][2] * b),
            };
            const double peak = std::max({rgb[0], rgb[1], rgb[2]});
            if (peak > 1.0) {
                const double t = (peak - 1.0) / std::max(peak - mapped, 1e-6);
                for (double &c : rgb)
                    c = c + (mapped - c) * std::min(1.0, t);
            }
            for (double c : rgb)
                *o++ = uchar(std::lround(255.0 * srgbEncode(c)));
        }
    }
    return out;
}

int swsColorspace(AVColorSpace cs)
{
    switch (cs) {
    case AVCOL_SPC_BT2020_NCL:
    case AVCOL_SPC_BT2020_CL: return SWS_CS_BT2020;
    case AVCOL_SPC_BT470BG:
    case AVCOL_SPC_SMPTE170M: return SWS_CS_ITU601;
    default: return SWS_CS_ITU709;
    }
}

} // namespace

// cover.jpg / folder.jpg … next to music without embedded artwork
static QImage folderCover(const QString &path, int maxWidth)
{
    const QDir dir = QFileInfo(path).absoluteDir();
    static const QStringList names{QStringLiteral("cover"), QStringLiteral("folder"), QStringLiteral("front"),
                                   QStringLiteral("album"), QStringLiteral("albumart")};
    const QFileInfoList files = dir.entryInfoList({QStringLiteral("*.jpg"), QStringLiteral("*.jpeg"), QStringLiteral("*.png"),
                                                   QStringLiteral("*.webp")}, QDir::Files);
    for (const QString &name : names)
        for (const QFileInfo &fi : files)
            if (fi.completeBaseName().compare(name, Qt::CaseInsensitive) == 0) {
                QImage img(fi.absoluteFilePath());
                if (!img.isNull())
                    return img.width() > maxWidth ? img.scaledToWidth(maxWidth, Qt::SmoothTransformation) : img;
            }
    return {};
}

QString Thumbnailer::coverOverridePath(const QString &path)
{
    const QByteArray key = QDir::cleanPath(QDir::fromNativeSeparators(path)).toUtf8();
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/covers/")
           + QString::fromLatin1(QCryptographicHash::hash(key, QCryptographicHash::Sha1).toHex()) + QStringLiteral(".jpg");
}

QImage Thumbnailer::coverOverride(const QString &path, int maxWidth)
{
    const QString file = coverOverridePath(path);
    if (!QFileInfo::exists(file))
        return {};
    QImage img(file);
    if (!img.isNull() && maxWidth > 0 && img.width() > maxWidth)
        img = img.scaledToWidth(maxWidth, Qt::SmoothTransformation);
    return img;
}

// (decoded by a helper process: a file that breaks FFmpeg ends that, not the app)
QImage Thumbnailer::frameAt(const QString &path, double seconds, double fraction, int maxWidth,
                            const std::atomic<bool> *cancel)
{
    return DecodeWorker::frameAt(path, seconds, fraction, maxWidth, cancel);
}

QImage Thumbnailer::frameAtHere(const QString &path, double seconds, double fraction, int maxWidth,
                                const std::atomic<bool> *cancel)
{
    const auto cancelled = [cancel] { return cancel && cancel->load(); };

    // the user's own cover comes first (tiles; seek previews show the video)
    if (seconds < 0) {
        const QImage custom = coverOverride(path, maxWidth);
        if (!custom.isNull())
            return custom;
    }

    FormatGuard fmt;
    const QByteArray file = path.toUtf8();
    // a web link (the seek bar of a stream): short waits, given up when cancelled
    const bool remote = path.contains(QLatin1String("://"));
    AVDictionary *options = nullptr;
    if (remote) {
        av_dict_set(&options, "rw_timeout", "6000000", 0);
        av_dict_set(&options, "probesize", "2000000", 0);
        av_dict_set(&options, "analyzeduration", "2000000", 0);
        fmt.ctx = avformat_alloc_context();
        if (fmt.ctx && cancel) {
            fmt.ctx->interrupt_callback.callback = [](void *flag) -> int {
                return static_cast<const std::atomic<bool> *>(flag)->load() ? 1 : 0;
            };
            fmt.ctx->interrupt_callback.opaque = const_cast<std::atomic<bool> *>(cancel);
        }
    }
    const int opened = avformat_open_input(&fmt.ctx, file.constData(), nullptr, &options);
    av_dict_free(&options);
    if (opened < 0)
        return {};
    if (avformat_find_stream_info(fmt.ctx, nullptr) < 0)
        return {};

    // library tiles: a cover or poster in the file wins over a frame
    if (seconds < 0) {
        for (unsigned i = 0; i < fmt.ctx->nb_streams; ++i) {
            const AVStream *st = fmt.ctx->streams[i];
            if (!(st->disposition & AV_DISPOSITION_ATTACHED_PIC) || st->attached_pic.size <= 0)
                continue;
            QImage cover;
            cover.loadFromData(st->attached_pic.data, st->attached_pic.size);
            if (!cover.isNull())
                return cover.width() > maxWidth ? cover.scaledToWidth(maxWidth, Qt::SmoothTransformation) : cover;
        }
    }

    const int index = av_find_best_stream(fmt.ctx, AVMEDIA_TYPE_VIDEO, -1, -1, nullptr, 0);
    if (index < 0)
        return remote ? QImage() : folderCover(path, maxWidth);
    AVStream *stream = fmt.ctx->streams[index];

    // embedded cover art (music, some mkv/mp4)
    if (stream->disposition & AV_DISPOSITION_ATTACHED_PIC) {
        QImage cover;
        cover.loadFromData(stream->attached_pic.data, stream->attached_pic.size);
        return cover.isNull() ? cover : cover.scaledToWidth(std::min(maxWidth, cover.width()), Qt::SmoothTransformation);
    }

    const AVCodec *codec = avcodec_find_decoder(stream->codecpar->codec_id);
    if (!codec)
        return {};
    CodecGuard dec;
    dec.ctx = avcodec_alloc_context3(codec);
    if (!dec.ctx || avcodec_parameters_to_context(dec.ctx, stream->codecpar) < 0)
        return {};
    // (one keyframe is decoded; several of these run at once: a decoder each
    // with a thread per core, and HEVC's frame threads, ran memory out on a
    // folder of phone clips)
    dec.ctx->thread_count = 2;
    dec.ctx->thread_type = FF_THREAD_SLICE;
    dec.ctx->skip_frame = AVDISCARD_NONKEY;
    if (avcodec_open2(dec.ctx, codec, nullptr) < 0)
        return {};

    const double duration = fmt.ctx->duration > 0 ? fmt.ctx->duration / double(AV_TIME_BASE) : 0;
    double target = seconds >= 0 ? seconds : (duration > 0 ? duration * fraction : 0);
    if (seconds < 0 && duration > 0)
        target = std::min(target, std::max(0.0, duration - 1)); // stay inside short clips
    if (target > 0) {
        const int64_t ts = av_rescale_q(int64_t(target * AV_TIME_BASE), AV_TIME_BASE_Q, stream->time_base);
        av_seek_frame(fmt.ctx, index, ts, AVSEEK_FLAG_BACKWARD);
    }

    PacketGuard pkt;
    FrameGuard frame;
    bool got = false;
    for (int packets = 0; !got && packets < 2000 && !cancelled(); ++packets) {
        const int r = av_read_frame(fmt.ctx, pkt.pkt);
        if (r < 0) {
            avcodec_send_packet(dec.ctx, nullptr); // drain
        } else if (pkt.pkt->stream_index != index) {
            av_packet_unref(pkt.pkt);
            continue;
        } else {
            avcodec_send_packet(dec.ctx, pkt.pkt);
            av_packet_unref(pkt.pkt);
        }
        got = avcodec_receive_frame(dec.ctx, frame.frame) == 0;
        if (r < 0 && !got)
            break;
    }
    if (!got || cancelled())
        return {};

    AVFrame *f = frame.frame;
    if (f->width <= 0 || f->height <= 0 || f->width > 16384 || f->height > 16384)
        return {};
    // display size (sample aspect ratio)
    double dar = double(f->width) / std::max(1, f->height);
    if (f->sample_aspect_ratio.num > 0 && f->sample_aspect_ratio.den > 0)
        dar *= av_q2d(f->sample_aspect_ratio);
    const int outW = std::min(maxWidth, int(std::lround(f->height * dar)));
    const int outH = std::max(2, int(std::lround(outW / dar)) & ~1);

    const bool pq = f->color_trc == AVCOL_TRC_SMPTE2084;
    const bool hlg = f->color_trc == AVCOL_TRC_ARIB_STD_B67;
    const bool hdr = pq || hlg;

    QImage scaled(outW, outH, hdr ? QImage::Format_RGBX64 : QImage::Format_RGB888);
    const AVPixelFormat dstFmt = hdr ? AV_PIX_FMT_RGBA64 : AV_PIX_FMT_RGB24;
    SwsContext *sws = sws_getContext(f->width, f->height, AVPixelFormat(f->format), outW, outH, dstFmt,
                                     SWS_BICUBIC, nullptr, nullptr, nullptr);
    if (!sws)
        return {};
    const int *coeffs = sws_getCoefficients(swsColorspace(f->colorspace));
    int srcRange = f->color_range == AVCOL_RANGE_JPEG ? 1 : 0;
    sws_setColorspaceDetails(sws, coeffs, srcRange, coeffs, 1, 0, 1 << 16, 1 << 16);
    uint8_t *dst[4] = {scaled.bits(), nullptr, nullptr, nullptr};
    int dstStride[4] = {int(scaled.bytesPerLine()), 0, 0, 0};
    sws_scale(sws, f->data, f->linesize, 0, f->height, dst, dstStride);
    sws_freeContext(sws);

    return hdr ? toneMap(scaled, pq) : scaled;
}

// ---- image provider ---------------------------------------------------------

namespace {

// What a job and its response share. Qt deletes a response it cancels
// (deleteLater, right after cancel()) whether or not the job is done with
// it: the job never touches the response itself, only this, and tells the
// response it is done only while the response is still there.
struct ThumbState
{
    std::mutex lock;
    QObject *response = nullptr;   // (cleared when the response goes)
    std::atomic<bool> cancelled{false};
};

class ThumbResponse : public QQuickImageResponse
{
public:
    QImage image;
    std::shared_ptr<ThumbState> state = std::make_shared<ThumbState>();

    ThumbResponse() { state->response = this; }
    ~ThumbResponse() override
    {
        std::lock_guard<std::mutex> g(state->lock);
        state->response = nullptr;
        state->cancelled = true;
    }
    QQuickTextureFactory *textureFactory() const override
    {
        return QQuickTextureFactory::textureFactoryForImage(image);
    }
    void cancel() override { state->cancelled = true; }
};

// the job's image, handed to its response on the response's own thread
// (if it is still there)
void deliver(const std::shared_ptr<ThumbState> &state, const QImage &image)
{
    std::lock_guard<std::mutex> g(state->lock);
    if (!state->response)
        return;
    QMetaObject::invokeMethod(state->response, [state, image] {
        // (here, on its thread, it cannot go meanwhile; the lock is let go
        // before finished(), whose handlers may delete it)
        ThumbResponse *r = nullptr;
        {
            std::lock_guard<std::mutex> g2(state->lock);
            r = static_cast<ThumbResponse *>(state->response);
        }
        if (!r)
            return;
        r->image = image;
        emit r->finished();
    }, Qt::QueuedConnection);
}

class ThumbJob : public QRunnable
{
public:
    ThumbJob(std::shared_ptr<ThumbState> state, QString kind, double seconds, QString path, int width)
        : m_state(std::move(state)), m_kind(std::move(kind)), m_seconds(seconds), m_path(std::move(path)), m_width(width)
    {
    }

    void run() override
    {
        const bool tile = m_kind == u"tile";
        QString cacheFile;
        if (tile) {
            const QFileInfo fi(m_path);
            const QFileInfo custom(Thumbnailer::coverOverridePath(m_path));
            const QByteArray key = (m_path + QString::number(fi.lastModified().toMSecsSinceEpoch())
                                    + QString::number(m_seconds) + QString::number(m_width)
                                    + (custom.exists() ? QString::number(custom.lastModified().toMSecsSinceEpoch()) : QString()))
                                       .toUtf8();
            const QString dir = QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/thumbnails");
            QDir().mkpath(dir);
            cacheFile = dir + QLatin1Char('/') + QString::fromLatin1(QCryptographicHash::hash(key, QCryptographicHash::Sha1).toHex()) + QStringLiteral(".jpg");
            QImage cached;
            if (QFileInfo::exists(cacheFile) && cached.load(cacheFile)) {
                deliver(m_state, cached);
                return;
            }
        }
        QImage image;
        if (!m_state->cancelled) {
            // (cancelled ones skip the decode: seek previews moved past,
            // tiles scrolled or resized away)
            const int note = CrashNote::takeThumb(m_path);
            image = Thumbnailer::frameAt(m_path, m_seconds, 0.15, m_width, &m_state->cancelled);
            CrashNote::releaseThumb(note);
            if (tile && !image.isNull())
                image.save(cacheFile, "JPG", 85);
        }
        deliver(m_state, image);
    }

private:
    std::shared_ptr<ThumbState> m_state;
    QString m_kind;
    double m_seconds;
    QString m_path;
    int m_width;
};

} // namespace

ThumbnailProvider::ThumbnailProvider()
{
    m_tiles.setMaxThreadCount(std::max(2, QThread::idealThreadCount() / 3));
    m_seek.setMaxThreadCount(1);
}

QQuickImageResponse *ThumbnailProvider::requestImageResponse(const QString &id, const QSize &requestedSize)
{
    auto *response = new ThumbResponse;
    const QString kind = id.section(QLatin1Char('/'), 0, 0);
    const double seconds = id.section(QLatin1Char('/'), 1, 1).toDouble();
    QString encoded = id.section(QLatin1Char('/'), 2);
    // "<path>|<revision>": a new cover of the same file is a new image
    if (const qsizetype bar = encoded.lastIndexOf(QLatin1Char('|')); bar >= 0)
        encoded.truncate(bar);
    QString path = QUrl::fromPercentEncoding(encoded.toUtf8());
    // (the bar may have come encoded, %7C: then it is still here)
    static const QRegularExpression revision(QStringLiteral("\\|\\d+$"));
    path.remove(revision);
    if (path.startsWith(QLatin1String("file:")))
        path = QUrl(path).toLocalFile();
    // only the seek bar asks for web links
    if (kind != u"seek" && path.contains(QLatin1String("://"))) {
        deliver(response->state, QImage());
        return response;
    }
    // tiles: one size for every layout (and one cache entry)
    const int width = kind == u"seek" ? (requestedSize.width() > 0 ? requestedSize.width() : 320) : 480;

    if (kind == u"seek") {
        // one at a time; previews the seek bar moved past are cancelled by the
        // Image and return at once
        m_seek.start(new ThumbJob(response->state, kind, seconds, path, width));
    } else {
        m_tiles.start(new ThumbJob(response->state, kind, seconds, path, width));
    }
    return response;
}
