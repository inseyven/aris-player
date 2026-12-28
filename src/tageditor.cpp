// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "tageditor.h"

#include "folders.h"
#include "library.h"
#include "mpvplayer.h"
#include "thumbnailer.h"

#include <QBuffer>
#include <QCryptographicHash>
#include <QDir>
#include <QFile>
#include <QFileDialog>
#include <QFileInfo>
#include <QImage>
#include <QImageReader>
#include <QLoggingCategory>
#include <QPointer>
#include <QRunnable>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QTimer>
#include <QUrl>

#include <cstring>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
#include <libavutil/avstring.h>
#include <libavutil/dict.h>
#include <libavutil/mem.h>
}

Q_LOGGING_CATEGORY(lcTags, "visiv.tags")

namespace {

QString localPath(const QString &url)
{
    const QUrl u(url);
    return QDir::cleanPath(u.isLocalFile() ? u.toLocalFile() : QDir::fromNativeSeparators(url));
}

QString suffixOf(const QString &path) { return QFileInfo(path).suffix().toLower(); }

// the containers ARIS rewrites with new details
bool writable(const QString &ext)
{
    static const QStringList exts{"mp3", "flac", "m4a", "m4b", "mp4", "m4v", "mov", "mkv", "mka", "mk3d", "webm",
                                  "ogg", "oga", "opus", "wav", "aif", "aiff", "wma", "wmv", "asf", "avi"};
    return exts.contains(ext);
}

// … and that can carry a cover inside
bool coverInFile(const QString &ext)
{
    static const QStringList exts{"mp3", "flac", "m4a", "m4b", "mp4", "m4v", "mov", "mkv", "mka", "mk3d",
                                  "ogg", "oga", "opus", "aif", "aiff"};
    return exts.contains(ext);
}

bool isMatroska(const QString &ext) { return ext == u"mkv" || ext == u"mka" || ext == u"mk3d"; }
bool isOgg(const QString &ext) { return ext == u"ogg" || ext == u"oga" || ext == u"opus"; }

struct InputGuard {
    AVFormatContext *ctx = nullptr;
    ~InputGuard() { if (ctx) avformat_close_input(&ctx); }
};
struct OutputGuard {
    AVFormatContext *ctx = nullptr;
    ~OutputGuard()
    {
        if (!ctx)
            return;
        if (ctx->pb && !(ctx->oformat->flags & AVFMT_NOFILE))
            avio_closep(&ctx->pb);
        avformat_free_context(ctx);
    }
};
struct DictGuard {
    AVDictionary *d = nullptr;
    ~DictGuard() { av_dict_free(&d); }
};

QString ffError(int err)
{
    char buf[AV_ERROR_MAX_STRING_SIZE] = {};
    av_strerror(err, buf, sizeof(buf));
    return QString::fromUtf8(buf);
}

bool openInput(InputGuard &in, const QString &path)
{
    const QByteArray file = path.toUtf8();
    if (avformat_open_input(&in.ctx, file.constData(), nullptr, nullptr) < 0)
        return false;
    return avformat_find_stream_info(in.ctx, nullptr) >= 0;
}

// the tags of the file: the container's, then the first audio stream's (Ogg
// keeps its comments there)
QVariantMap tagsOf(const AVFormatContext *ctx)
{
    QVariantMap tags;
    const auto add = [&tags](const AVDictionary *d) {
        const AVDictionaryEntry *e = nullptr;
        while ((e = av_dict_get(d, "", e, AV_DICT_IGNORE_SUFFIX))) {
            const QString key = QString::fromUtf8(e->key).toLower();
            if (!tags.contains(key))
                tags.insert(key, QString::fromUtf8(e->value));
        }
    };
    add(ctx->metadata);
    for (unsigned i = 0; i < ctx->nb_streams; ++i)
        if (ctx->streams[i]->codecpar->codec_type == AVMEDIA_TYPE_AUDIO) {
            add(ctx->streams[i]->metadata);
            break;
        }
    return tags;
}

// the same detail under the names formats use for it
const QHash<QString, QStringList> &aliases()
{
    static const QHash<QString, QStringList> a{
        {QStringLiteral("album_artist"), {QStringLiteral("albumartist"), QStringLiteral("album artist")}},
        {QStringLiteral("date"), {QStringLiteral("year"), QStringLiteral("date_released")}},
        {QStringLiteral("track"), {QStringLiteral("tracknumber")}},
        {QStringLiteral("disc"), {QStringLiteral("discnumber")}},
        {QStringLiteral("description"), {QStringLiteral("synopsis"), QStringLiteral("summary")}},
        {QStringLiteral("episode_sort"), {QStringLiteral("episode")}},
        {QStringLiteral("season_number"), {QStringLiteral("season")}},
    };
    return a;
}

// tags that are part of the file's structure or of no interest to edit
bool technical(const QString &key)
{
    static const QStringList keys{"major_brand", "minor_version", "compatible_brands", "creation_time", "encoder",
                                  "handler_name", "vendor_id", "duration", "language", "itunsmpb", "itunnorm",
                                  "metadata_block_picture", "_statistics_tags", "_statistics_writing_app",
                                  "_statistics_writing_date_utc", "bps", "number_of_frames", "number_of_bytes",
                                  "lyrics", "encoded_by", "iTunes_CDDB_IDs"};
    return keys.contains(key, Qt::CaseInsensitive) || key.startsWith(u"_statistics") || key.startsWith(u"bps-")
           || key.startsWith(u"duration-") || key.startsWith(u"number_of");
}

// the cover image ready for a file: JPEG or PNG, at most 1600 pixels
struct Cover
{
    QByteArray data;
    bool png = false;
    int width = 0;
    int height = 0;
    bool valid() const { return !data.isEmpty(); }
    QString mime() const { return png ? QStringLiteral("image/png") : QStringLiteral("image/jpeg"); }
    QString fileName() const { return png ? QStringLiteral("cover.png") : QStringLiteral("cover.jpg"); }
};

Cover prepareCover(const QString &file)
{
    Cover c;
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly))
        return c;
    const QByteArray raw = f.readAll();
    QImage image;
    if (!image.loadFromData(raw))
        return c;
    const bool jpeg = raw.startsWith("\xFF\xD8");
    const bool png = raw.startsWith("\x89PNG");
    if ((jpeg || png) && raw.size() <= 4 * 1024 * 1024 && std::max(image.width(), image.height()) <= 3000) {
        c.data = raw;
        c.png = png;
    } else {
        if (std::max(image.width(), image.height()) > 1600)
            image = image.scaled(1600, 1600, Qt::KeepAspectRatio, Qt::SmoothTransformation);
        const bool alpha = image.hasAlphaChannel();
        QBuffer buf(&c.data);
        buf.open(QIODevice::WriteOnly);
        image.save(&buf, alpha ? "PNG" : "JPG", alpha ? -1 : 92);
        c.png = alpha;
    }
    c.width = image.width();
    c.height = image.height();
    return c;
}

// FLAC's picture block, base64: covers inside Ogg comments
QByteArray flacPicture(const Cover &c)
{
    QByteArray b;
    const auto be32 = [&b](quint32 v) {
        b.append(char(v >> 24)).append(char(v >> 16)).append(char(v >> 8)).append(char(v));
    };
    const QByteArray mime = c.mime().toLatin1();
    be32(3); // front cover
    be32(quint32(mime.size()));
    b.append(mime);
    be32(0); // no description
    be32(quint32(c.width));
    be32(quint32(c.height));
    be32(24);
    be32(0);
    be32(quint32(c.data.size()));
    b.append(c.data);
    return b.toBase64();
}

const AVOutputFormat *outputFormatFor(const QString &path, const AVFormatContext *in)
{
    const QByteArray name = QFileInfo(path).fileName().toUtf8();
    if (const AVOutputFormat *f = av_guess_format(nullptr, name.constData(), nullptr))
        return f;
    const QByteArray first = QByteArray(in->iformat->name).split(',').value(0);
    return av_guess_format(first.constData(), nullptr, nullptr);
}

void copyChapters(const AVFormatContext *in, AVFormatContext *out)
{
    if (in->nb_chapters == 0)
        return;
    auto **list = static_cast<AVChapter **>(av_calloc(in->nb_chapters, sizeof(AVChapter *)));
    if (!list)
        return;
    unsigned n = 0;
    for (unsigned i = 0; i < in->nb_chapters; ++i) {
        const AVChapter *src = in->chapters[i];
        auto *ch = static_cast<AVChapter *>(av_mallocz(sizeof(AVChapter)));
        if (!ch)
            break;
        ch->id = src->id;
        ch->time_base = src->time_base;
        ch->start = src->start;
        ch->end = src->end;
        av_dict_copy(&ch->metadata, src->metadata, 0);
        list[n++] = ch;
    }
    out->chapters = list;
    out->nb_chapters = n;
}

// keeps the codec tag when the new container knows it (hvc1 stays hvc1)
void chooseCodecTag(AVCodecParameters *par, const AVOutputFormat *ofmt)
{
    const unsigned tag = par->codec_tag;
    unsigned tmp = 0;
    if (!ofmt->codec_tag || av_codec_get_id(ofmt->codec_tag, tag) == par->codec_id
        || !av_codec_get_tag2(ofmt->codec_tag, par->codec_id, &tmp))
        par->codec_tag = tag;
    else
        par->codec_tag = 0;
}

struct Job
{
    QString path;
    QString temp;
    QString ext;
    QVariantMap fields;   // tag key -> value ("" removes it)
    QString coverMode;    // "" keep, "remove", "set"
    Cover cover;
    bool clearOthers = false;
    QStringList fieldKeys;  // the keys the editor sets (their aliases go too)
    QStringList removeKeys; // other tags to remove
};

// writes the new file; "" on success, otherwise what went wrong
QString rewrite(const Job &job, const std::atomic<bool> &cancel, const std::function<void(double)> &progress,
                bool dropData)
{
    InputGuard in;
    if (!openInput(in, job.path))
        return QObject::tr("Aris could not read this file.");
    const AVOutputFormat *ofmt = outputFormatFor(job.path, in.ctx);
    if (!ofmt)
        return QObject::tr("This kind of file cannot be rewritten.");

    OutputGuard out;
    const QByteArray tempName = job.temp.toUtf8();
    if (avformat_alloc_output_context2(&out.ctx, ofmt, nullptr, tempName.constData()) < 0 || !out.ctx)
        return QObject::tr("This kind of file cannot be rewritten.");
    out.ctx->flags |= AVFMT_FLAG_BITEXACT; // no "Lavf…" encoder tags

    const bool mkv = isMatroska(job.ext);
    const bool ogg = isOgg(job.ext);
    const bool replaceCover = job.coverMode == u"set" || job.coverMode == u"remove";

    // ---- the tags
    DictGuard tags;
    if (!job.clearOthers) {
        av_dict_copy(&tags.d, in.ctx->metadata, 0);
        if (ogg) // the comments of Ogg live in its audio stream
            for (unsigned i = 0; i < in.ctx->nb_streams; ++i)
                if (in.ctx->streams[i]->codecpar->codec_type == AVMEDIA_TYPE_AUDIO) {
                    av_dict_copy(&tags.d, in.ctx->streams[i]->metadata, AV_DICT_DONT_OVERWRITE);
                    break;
                }
    } else {
        // the technical ones stay (dates, brands)
        const AVDictionaryEntry *e = nullptr;
        while ((e = av_dict_get(in.ctx->metadata, "", e, AV_DICT_IGNORE_SUFFIX)))
            if (technical(QString::fromUtf8(e->key).toLower()) && av_strcasecmp(e->key, "encoder") != 0)
                av_dict_set(&tags.d, e->key, e->value, 0);
    }
    for (const QString &key : job.fieldKeys) { // the editor's details replace what was there
        av_dict_set(&tags.d, key.toUtf8().constData(), nullptr, 0);
        for (const QString &alias : aliases().value(key))
            av_dict_set(&tags.d, alias.toUtf8().constData(), nullptr, 0);
    }
    for (auto it = job.fields.constBegin(); it != job.fields.constEnd(); ++it) {
        const QString value = it.value().toString().trimmed();
        if (!value.isEmpty())
            av_dict_set(&tags.d, it.key().toUtf8().constData(), value.toUtf8().constData(), 0);
    }
    for (const QString &key : job.removeKeys)
        av_dict_set(&tags.d, key.toUtf8().constData(), nullptr, 0);
    av_dict_set(&tags.d, "encoder", nullptr, 0);
    if (ogg)
        av_dict_set(&tags.d, "metadata_block_picture", nullptr, 0);

    // ---- the streams
    QVector<int> map(int(in.ctx->nb_streams), -1);
    Cover keptOgg;
    for (unsigned i = 0; i < in.ctx->nb_streams; ++i) {
        AVStream *ist = in.ctx->streams[i];
        const AVCodecParameters *ipar = ist->codecpar;
        const bool pic = ist->disposition & AV_DISPOSITION_ATTACHED_PIC;
        if (pic && replaceCover)
            continue;
        if (dropData && ipar->codec_type == AVMEDIA_TYPE_DATA)
            continue;
        if (pic && ogg) {
            // Ogg has no picture streams: the cover goes back into a comment
            if (keptOgg.data.isEmpty() && ist->attached_pic.size > 0) {
                keptOgg.data = QByteArray(reinterpret_cast<const char *>(ist->attached_pic.data), ist->attached_pic.size);
                keptOgg.png = ipar->codec_id == AV_CODEC_ID_PNG;
                keptOgg.width = ipar->width;
                keptOgg.height = ipar->height;
            }
            continue;
        }
        AVStream *ost = avformat_new_stream(out.ctx, nullptr);
        if (!ost)
            return QObject::tr("Out of memory.");
        if (avcodec_parameters_copy(ost->codecpar, ipar) < 0)
            return QObject::tr("Out of memory.");
        chooseCodecTag(ost->codecpar, ofmt);
        ost->time_base = ist->time_base;
        ost->avg_frame_rate = ist->avg_frame_rate;
        ost->r_frame_rate = ist->r_frame_rate;
        ost->sample_aspect_ratio = ist->sample_aspect_ratio;
        ost->disposition = ist->disposition;
        av_dict_copy(&ost->metadata, ist->metadata, 0);
        if (pic && mkv) {
            // Matroska keeps covers as attachments (cover.jpg)
            const QByteArray data(reinterpret_cast<const char *>(ist->attached_pic.data), ist->attached_pic.size);
            ost->codecpar->codec_type = AVMEDIA_TYPE_ATTACHMENT;
            ost->disposition = 0;
            av_freep(&ost->codecpar->extradata);
            ost->codecpar->extradata = static_cast<uint8_t *>(av_mallocz(size_t(data.size()) + AV_INPUT_BUFFER_PADDING_SIZE));
            if (!ost->codecpar->extradata)
                return QObject::tr("Out of memory.");
            std::memcpy(ost->codecpar->extradata, data.constData(), size_t(data.size()));
            ost->codecpar->extradata_size = int(data.size());
            const bool png = ipar->codec_id == AV_CODEC_ID_PNG;
            if (!av_dict_get(ost->metadata, "filename", nullptr, 0))
                av_dict_set(&ost->metadata, "filename", png ? "cover.png" : "cover.jpg", 0);
            if (!av_dict_get(ost->metadata, "mimetype", nullptr, 0))
                av_dict_set(&ost->metadata, "mimetype", png ? "image/png" : "image/jpeg", 0);
            map[int(i)] = -2; // its packet is not written
            continue;
        }
        if (ogg && ipar->codec_type == AVMEDIA_TYPE_AUDIO) {
            av_dict_free(&ost->metadata);
            av_dict_copy(&ost->metadata, tags.d, 0);
        }
        map[int(i)] = ost->index;
    }

    // ---- the new cover
    int coverStream = -1;
    const Cover &newCover = job.coverMode == u"set" ? job.cover : keptOgg;
    if (ogg) {
        if (newCover.valid()) {
            const QByteArray block = flacPicture(newCover);
            for (unsigned i = 0; i < out.ctx->nb_streams; ++i)
                if (out.ctx->streams[i]->codecpar->codec_type == AVMEDIA_TYPE_AUDIO)
                    av_dict_set(&out.ctx->streams[i]->metadata, "METADATA_BLOCK_PICTURE", block.constData(), 0);
        }
    } else if (job.coverMode == u"set" && job.cover.valid()) {
        AVStream *cs = avformat_new_stream(out.ctx, nullptr);
        if (!cs)
            return QObject::tr("Out of memory.");
        cs->codecpar->codec_id = job.cover.png ? AV_CODEC_ID_PNG : AV_CODEC_ID_MJPEG;
        cs->codecpar->width = job.cover.width;
        cs->codecpar->height = job.cover.height;
        if (mkv) {
            cs->codecpar->codec_type = AVMEDIA_TYPE_ATTACHMENT;
            cs->codecpar->extradata = static_cast<uint8_t *>(av_mallocz(size_t(job.cover.data.size()) + AV_INPUT_BUFFER_PADDING_SIZE));
            if (!cs->codecpar->extradata)
                return QObject::tr("Out of memory.");
            std::memcpy(cs->codecpar->extradata, job.cover.data.constData(), size_t(job.cover.data.size()));
            cs->codecpar->extradata_size = int(job.cover.data.size());
            av_dict_set(&cs->metadata, "filename", job.cover.fileName().toUtf8().constData(), 0);
            av_dict_set(&cs->metadata, "mimetype", job.cover.mime().toUtf8().constData(), 0);
        } else {
            cs->codecpar->codec_type = AVMEDIA_TYPE_VIDEO;
            cs->disposition = AV_DISPOSITION_ATTACHED_PIC;
            cs->time_base = AVRational{1, 90000};
            av_dict_set(&cs->metadata, "title", "Cover (front)", 0);
            av_dict_set(&cs->metadata, "comment", "Cover (front)", 0);
            coverStream = cs->index;
        }
    }

    av_dict_copy(&out.ctx->metadata, tags.d, 0);
    copyChapters(in.ctx, out.ctx);

    if (!(ofmt->flags & AVFMT_NOFILE) && avio_open(&out.ctx->pb, tempName.constData(), AVIO_FLAG_WRITE) < 0)
        return QObject::tr("Aris cannot write next to the file (is the folder read-only?).");
    DictGuard opts;
    if (job.ext == u"mp3")
        av_dict_set(&opts.d, "id3v2_version", "3", 0); // what every player reads
    if (job.ext == u"aif" || job.ext == u"aiff")
        av_dict_set(&opts.d, "write_id3v2", "1", 0);
    const int header = avformat_write_header(out.ctx, &opts.d);
    if (header < 0) {
        qCWarning(lcTags) << "header:" << ffError(header);
        return QStringLiteral("header");
    }

    AVPacket *pkt = av_packet_alloc();
    if (!pkt)
        return QObject::tr("Out of memory.");
    QString error;
    if (coverStream >= 0) {
        // the picture first: MP3 and FLAC hold the audio back until it is there
        if (av_new_packet(pkt, int(job.cover.data.size())) == 0) {
            std::memcpy(pkt->data, job.cover.data.constData(), size_t(job.cover.data.size()));
            pkt->stream_index = coverStream;
            pkt->flags |= AV_PKT_FLAG_KEY;
            pkt->pts = pkt->dts = 0;
            const int r = av_interleaved_write_frame(out.ctx, pkt);
            if (r < 0)
                error = QObject::tr("The cover could not be added: %1").arg(ffError(r));
        }
        av_packet_unref(pkt);
    }

    const qint64 total = std::max<qint64>(1, avio_size(in.ctx->pb));
    int counter = 0;
    while (error.isEmpty()) {
        if (cancel)
            break;
        const int r = av_read_frame(in.ctx, pkt);
        if (r < 0)
            break; // the end (or a damaged tail: what was readable is kept)
        const int target = pkt->stream_index < map.size() ? map.at(pkt->stream_index) : -1;
        if (target < 0) {
            av_packet_unref(pkt);
            continue;
        }
        AVStream *ist = in.ctx->streams[pkt->stream_index];
        AVStream *ost = out.ctx->streams[target];
        av_packet_rescale_ts(pkt, ist->time_base, ost->time_base);
        pkt->pos = -1;
        pkt->stream_index = target;
        const int w = av_interleaved_write_frame(out.ctx, pkt);
        if (w < 0)
            error = ffError(w);
        if (++counter % 256 == 0 && in.ctx->pb)
            progress(std::min(0.99, double(avio_tell(in.ctx->pb)) / double(total)));
    }
    av_packet_free(&pkt);
    if (cancel)
        return QStringLiteral("cancelled");
    if (!error.isEmpty())
        return QObject::tr("The file could not be rewritten: %1").arg(error);
    const int trailer = av_write_trailer(out.ctx);
    if (trailer < 0)
        return QObject::tr("The file could not be rewritten: %1").arg(ffError(trailer));
    return {};
}

// the new copy plays the same as the original: same streams, same length
bool verify(const QString &original, const QString &copy)
{
    InputGuard a, b;
    if (!openInput(a, original) || !openInput(b, copy))
        return false;
    const auto count = [](const AVFormatContext *c, AVMediaType type) {
        int n = 0;
        for (unsigned i = 0; i < c->nb_streams; ++i)
            if (c->streams[i]->codecpar->codec_type == type && !(c->streams[i]->disposition & AV_DISPOSITION_ATTACHED_PIC))
                ++n;
        return n;
    };
    for (AVMediaType t : {AVMEDIA_TYPE_AUDIO, AVMEDIA_TYPE_VIDEO, AVMEDIA_TYPE_SUBTITLE})
        if (count(a.ctx, t) != count(b.ctx, t))
            return false;
    if (a.ctx->duration > 0 && b.ctx->duration > 0) {
        const double da = a.ctx->duration / double(AV_TIME_BASE), db = b.ctx->duration / double(AV_TIME_BASE);
        if (std::abs(da - db) > std::max(2.0, da * 0.01))
            return false;
    }
    return true;
}

class SaveTask : public QRunnable
{
public:
    std::function<void()> body;
    void run() override { body(); }
};

} // namespace

// ---- the editor -------------------------------------------------------------

TagEditor::TagEditor(Library *library, MpvPlayer *player, QObject *parent)
    : QObject(parent)
    , m_library(library)
    , m_player(player)
{
    m_pool.setMaxThreadCount(1);
}

TagEditor::~TagEditor()
{
    m_cancel = true;
    m_pool.waitForDone(3000);
}

QStringList TagEditor::fieldsFor(const QString &kind)
{
    if (kind == u"video")
        return {QStringLiteral("title"), QStringLiteral("show"), QStringLiteral("season_number"), QStringLiteral("episode_sort"),
                QStringLiteral("date"), QStringLiteral("genre"), QStringLiteral("artist"), QStringLiteral("description"),
                QStringLiteral("comment")};
    return {QStringLiteral("title"), QStringLiteral("artist"), QStringLiteral("album"), QStringLiteral("album_artist"),
            QStringLiteral("genre"), QStringLiteral("date"), QStringLiteral("track"), QStringLiteral("disc"),
            QStringLiteral("composer"), QStringLiteral("comment")};
}

QVariantMap TagEditor::read(const QString &url) const
{
    QVariantMap out;
    const QString path = localPath(url);
    const QString ext = suffixOf(path);
    const QString kind = Folders::kindOf(ext) == u"video" ? QStringLiteral("video") : QStringLiteral("audio");
    out.insert(QStringLiteral("path"), path);
    out.insert(QStringLiteral("url"), QUrl::fromLocalFile(path).toString());
    out.insert(QStringLiteral("kind"), kind);
    out.insert(QStringLiteral("format"), ext.toUpper());
    out.insert(QStringLiteral("fileName"), QFileInfo(path).fileName());
    const QFileInfo fi(path);
    const bool canWrite = writable(ext) && fi.isWritable() && QFileInfo(fi.absolutePath()).isWritable();
    out.insert(QStringLiteral("writable"), canWrite);
    out.insert(QStringLiteral("coverInFile"), canWrite && coverInFile(ext));
    out.insert(QStringLiteral("size"), fi.size());

    InputGuard in;
    QVariantMap tags;
    bool hasCover = false;
    if (openInput(in, path)) {
        tags = tagsOf(in.ctx);
        for (unsigned i = 0; i < in.ctx->nb_streams; ++i)
            hasCover |= bool(in.ctx->streams[i]->disposition & AV_DISPOSITION_ATTACHED_PIC);
        if (in.ctx->duration > 0)
            out.insert(QStringLiteral("duration"), in.ctx->duration / double(AV_TIME_BASE));
    } else {
        out.insert(QStringLiteral("writable"), false);
        out.insert(QStringLiteral("coverInFile"), false);
    }
    const QString overrideCover = Thumbnailer::coverOverridePath(path);
    out.insert(QStringLiteral("hasCover"), hasCover || QFileInfo::exists(overrideCover));
    out.insert(QStringLiteral("customCover"), QFileInfo::exists(overrideCover));

    // the details: the file's, under any of their names; then ARIS's own
    QVariantMap fields;
    QStringList used;
    for (const QString &key : fieldsFor(kind)) {
        QString value = tags.value(key).toString();
        used << key;
        for (const QString &alias : aliases().value(key)) {
            used << alias;
            if (value.isEmpty())
                value = tags.value(alias).toString();
        }
        fields.insert(key, value);
    }
    const QVariantMap edits = m_library ? m_library->edits(path) : QVariantMap();
    for (auto it = edits.constBegin(); it != edits.constEnd(); ++it)
        fields.insert(it.key(), it.value());
    out.insert(QStringLiteral("fields"), fields);

    QVariantList others;
    for (auto it = tags.constBegin(); it != tags.constEnd(); ++it)
        if (!used.contains(it.key()) && !technical(it.key()))
            others.append(QVariantMap{{QStringLiteral("key"), it.key()}, {QStringLiteral("value"), it.value()}});
    out.insert(QStringLiteral("others"), others);
    return out;
}

QUrl TagEditor::pickImage() const
{
    return QFileDialog::getOpenFileUrl(nullptr, tr("Choose a Cover"), QUrl(),
                                       tr("Images (%1)").arg(QStringLiteral("*.jpg *.jpeg *.png *.webp *.bmp *.gif")));
}

void TagEditor::setBusy(bool busy)
{
    if (m_busy == busy)
        return;
    m_busy = busy;
    emit busyChanged();
}

void TagEditor::bumpRevision(const QString &url)
{
    m_revisions.insert(url, m_revisions.value(url).toInt() + 1);
    emit revisionsChanged();
}

void TagEditor::save(const QVariantList &urls, const QVariantMap &fields, const QString &cover, bool clearOthers,
                     const QStringList &removeKeys)
{
    if (m_busy || urls.isEmpty())
        return;
    Cover image;
    QString coverMode;
    if (!cover.isEmpty() && cover != u"remove") {
        image = prepareCover(QUrl(cover).isLocalFile() ? QUrl(cover).toLocalFile() : cover);
        if (!image.valid()) {
            emit allSaved(0, int(urls.size()), tr("That image could not be opened."));
            return;
        }
        coverMode = QStringLiteral("set");
    } else if (cover == u"remove") {
        coverMode = QStringLiteral("remove");
    }
    m_queue.clear();
    for (const QVariant &u : urls)
        m_queue.append({u.toString(), fields, coverMode, clearOthers, removeKeys});
    m_coverData = image.data;
    m_coverPng = image.png;
    m_coverWidth = image.width;
    m_coverHeight = image.height;
    m_queueTotal = int(m_queue.size());
    m_queueOk = 0;
    m_queueFailed = 0;
    m_lastMessage.clear();
    m_cancel = false;
    m_progress = 0;
    emit progressChanged();
    setBusy(true);
    startNext();
}

void TagEditor::setItemProgress(double p)
{
    const int done = m_queueOk + m_queueFailed;
    m_progress = std::min(1.0, (done + p) / std::max(1, m_queueTotal));
    emit progressChanged();
}

void TagEditor::itemDone(const QString &url, bool ok, const QString &message)
{
    if (ok)
        ++m_queueOk;
    else
        ++m_queueFailed;
    if (!message.isEmpty() && (!ok || m_lastMessage.isEmpty()))
        m_lastMessage = message;
    emit saved(url, ok, message);
    setItemProgress(0);
    QMetaObject::invokeMethod(this, &TagEditor::startNext, Qt::QueuedConnection);
}

void TagEditor::startNext()
{
    if (m_queue.isEmpty() || m_cancel) {
        const int skipped = int(m_queue.size());
        m_queue.clear();
        m_coverData.clear();
        setBusy(false);
        QString message = m_lastMessage;
        if (m_cancel)
            message = tr("Cancelled: the files not saved yet stay as they were.");
        else if (m_queueTotal > 1 && m_queueFailed == 0)
            message = tr("Saved into %n files.", nullptr, m_queueOk);
        emit allSaved(m_queueOk, m_queueFailed + skipped, message);
        return;
    }
    const Pending item = m_queue.takeFirst();
    const QString url = item.url;
    const QString path = localPath(url);
    const QString ext = suffixOf(path);
    const QString kind = Folders::kindOf(ext) == u"video" ? QStringLiteral("video") : QStringLiteral("audio");
    const QFileInfo fi(path);
    if (!fi.exists()) {
        itemDone(url, false, tr("The file is not there any more."));
        return;
    }
    const bool canWrite = writable(ext) && fi.isWritable() && QFileInfo(fi.absolutePath()).isWritable();
    const bool coverFits = canWrite && coverInFile(ext);

    Job job;
    job.path = path;
    job.ext = ext;
    job.clearOthers = item.clearOthers;
    job.removeKeys = item.removeKeys;
    const QStringList known = fieldsFor(kind);
    for (auto it = item.fields.constBegin(); it != item.fields.constEnd(); ++it)
        if (known.contains(it.key())) {
            job.fields.insert(it.key(), it.value());
            job.fieldKeys.append(it.key());
        }
    job.coverMode = item.coverMode;
    job.cover.data = m_coverData;
    job.cover.png = m_coverPng;
    job.cover.width = m_coverWidth;
    job.cover.height = m_coverHeight;

    // the cover ARIS keeps itself: for formats without room for one, and
    // removed when the file gets its own
    const QString fileUrl = QUrl::fromLocalFile(path).toString();
    const QString overridePath = Thumbnailer::coverOverridePath(path);
    if (job.coverMode == u"set" && !coverFits) {
        QDir().mkpath(QFileInfo(overridePath).absolutePath());
        QFile::remove(overridePath);
        QImage image;
        image.loadFromData(job.cover.data);
        image.save(overridePath, "JPG", 92);
        job.coverMode.clear();
        bumpRevision(fileUrl);
        m_player->reloadCover(path);
    } else if (job.coverMode == u"remove" || job.coverMode == u"set") {
        if (QFile::remove(overridePath)) {
            bumpRevision(fileUrl);
            m_player->reloadCover(path);
        }
        if (!coverFits)
            job.coverMode.clear();
    }

    // videos: the library names them from the file name unless told otherwise;
    // formats ARIS cannot rewrite keep every detail in the library
    QVariantMap edits = m_library->edits(path);
    for (auto it = job.fields.constBegin(); it != job.fields.constEnd(); ++it) {
        const QString value = it.value().toString().trimmed();
        if ((kind == u"video" || !canWrite) && !value.isEmpty())
            edits.insert(it.key(), value);
        else
            edits.remove(it.key());
    }
    if (job.clearOthers && canWrite && kind != u"video")
        edits.clear();
    m_library->setEdits(path, edits);

    const bool nothingForFile = job.fields.isEmpty() && job.removeKeys.isEmpty() && job.coverMode.isEmpty() && !job.clearOthers;
    if (!canWrite || nothingForFile) {
        if (!canWrite)
            itemDone(url, true, writable(ext) ? tr("The file is read-only: Aris keeps these details in its library.")
                                              : tr("This format cannot hold these details: Aris keeps them in its library."));
        else
            itemDone(url, true, QString());
        return;
    }

    // room for the new copy
    const QStorageInfo volume(fi.absolutePath());
    if (volume.isValid() && volume.bytesAvailable() < fi.size() + 16 * 1024 * 1024) {
        itemDone(url, false, tr("There is not enough free space on the drive for the new copy of the file."));
        return;
    }

    job.temp = fi.absolutePath() + QStringLiteral("/.") + fi.completeBaseName() + QStringLiteral(".visiv-tmp.") + fi.suffix();
    QPointer<TagEditor> self(this);
    const bool coverChanged = !job.coverMode.isEmpty();
    auto *task = new SaveTask;
    task->body = [self, job, url, coverChanged, cancel = &m_cancel]() {
        const auto report = [self](double p) {
            QMetaObject::invokeMethod(self, [self, p] {
                if (self)
                    self->setItemProgress(p);
            }, Qt::QueuedConnection);
        };
        QString error = rewrite(job, *cancel, report, false);
        if (error == u"header") {
            // a stream the container does not take back (timecode, data):
            // without them
            QFile::remove(job.temp);
            error = rewrite(job, *cancel, report, true);
            if (error == u"header")
                error = QObject::tr("This file's streams cannot be written back into it.");
        }
        const bool ok = error.isEmpty() && verify(job.path, job.temp);
        if (error.isEmpty() && !ok)
            error = QObject::tr("The new copy did not check out; the original stays untouched.");
        if (!ok)
            QFile::remove(job.temp);
        QMetaObject::invokeMethod(self, [self, job, url, ok, error, coverChanged] {
            if (self)
                self->finish(url, job.path, job.temp, ok, error, coverChanged);
        }, Qt::QueuedConnection);
    };
    m_pool.start(task);
}

void TagEditor::finish(const QString &url, const QString &path, const QString &temp, bool ok, const QString &error,
                       bool coverChanged)
{
    if (!ok) {
        itemDone(url, false, error == u"cancelled" ? tr("Cancelled: the file stays as it was.") : error);
        return;
    }
    // the playing file is let go for a moment, then continues where it was
    QPointer<TagEditor> self(this);
    m_player->releaseFile(path, [self, url, path, temp, coverChanged] {
        bool replaced = false;
        // the original goes to the Recycle Bin (or, where there is none, away)
        if (QFile::moveToTrash(path) || QFile::remove(path))
            replaced = QFile::rename(temp, path);
        if (!replaced && !QFileInfo::exists(path)) {
            // the original is gone and the copy did not move in: try again
            QFile::rename(temp, path);
            replaced = QFileInfo::exists(path);
        }
        if (!replaced)
            QFile::remove(temp);
        if (!self)
            return;
        self->m_library->refreshFile(path);
        if (coverChanged)
            self->bumpRevision(QUrl::fromLocalFile(path).toString());
        self->itemDone(url, replaced, replaced ? tr("Saved into the file. The original is in the Recycle Bin.")
                                               : tr("The file is in use by another program: close it and try again."));
    });
}
