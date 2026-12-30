// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "lens.h"
#ifndef LENS_WORKER_ONLY
#include "addons.h"
#include "cbz.h"
#include "http.h"
#include "reader.h"
#endif

#include <QBuffer>
#include <QColor>
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QImage>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QPainter>
#include <QRectF>
#include <QPointer>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QSettings>
#include <QRandomGenerator>
#include <QTimer>
#include <QStandardPaths>
#include <QThreadPool>
#include <QUrl>
#include <QUuid>

#include <algorithm>
#include <cctype>
#include <cmath>
#include <cstdio>
#include <iostream>
#include <string>
#include <thread>
#include <vector>

#ifdef Q_OS_WIN
#include <fcntl.h>
#include <io.h>
#include <winsock2.h>
#include <windows.h>
#include <tlhelp32.h>
#else
#include <dlfcn.h>
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>
#ifdef Q_OS_MACOS
#include <crt_externs.h>
#include <signal.h>
#include <spawn.h>
#include <sys/event.h>
#include <sys/wait.h>
#include <unistd.h>
#include <cerrno>
#endif
#endif

#define ORT_API_MANUAL_INIT
#include "onnxruntime_cxx_api.h"

Q_LOGGING_CATEGORY(lcLens, "visiv.lens")

#ifndef LENS_WORKER_ONLY
namespace {

// ---- what it is made of --------------------------------------------------------------------
// Each part: the file it becomes, where it comes from (a pinned revision),
// its SHA-256 and size. A part inside a zip (a NuGet package) is fetched as
// just its own bytes (`from`–`to`, its local header on), then inflated.
struct Part
{
    const char *file;
    const char *url;
    const char *sha256;
    qint64 size;
    qint64 from = -1, to = -1;   // its bytes in the zip
    quint32 compressed = 0;      // (deflated)
    int kits = 1;                // what it is for: 1 reading, 2 the fast translator, 4 the careful one
};
enum { KitLens = 1, KitFast = 2, KitCareful = 4 };

#define HF "https://huggingface.co/"
// llama.cpp's server for Windows (Vulkan and the CPU), its own release: open to
// anyone. (Up to 0.11.54, one built by ARIS, a single file: used where it is)
#define LLM_DIR "llm/b13566/"
#define LLAMA_ZIP "https://github.com/ggml-org/llama.cpp/releases/download/b13566/llama-b13566-bin-win-vulkan-x64.zip"
constexpr auto kOldServer = "/llm/llama-server.exe";
constexpr qint64 kOldServerSize = 53509632;
const Part kParts[] = {
#ifdef Q_OS_WIN
    // ONNX Runtime 1.24.4 with DirectML (MIT), and DirectML 1.15.4 (Microsoft's redistributable)
    {"onnxruntime.dll", "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime.directml/1.24.4/microsoft.ml.onnxruntime.directml.1.24.4.nupkg",
     "e7eedec6a6f26dc39dc948276a75ef6d2bee3fff944d874ceed0bbd3b97bff40", 17328152, 6342473, 12381652, 6039111},
    {"onnxruntime_providers_shared.dll", "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime.directml/1.24.4/microsoft.ml.onnxruntime.directml.1.24.4.nupkg",
     "265c8daf29637cb259cac8be9f08f2cd45f3883f0f0e4949cbfddd5b4cbec3b6", 22040, 12382394, 12394877, 12398},
    {"ONNXRUNTIME-LICENSE.txt", "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime.directml/1.24.4/microsoft.ml.onnxruntime.directml.1.24.4.nupkg",
     "c250d6278f0b47a6439fb7592b08b58a55eb9f535aa49a1db63211c3f982b674", 1094, 167629, 168302, 637},
    {"ONNXRUNTIME-ThirdPartyNotices.txt", "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime.directml/1.24.4/microsoft.ml.onnxruntime.directml.1.24.4.nupkg",
     "fb0af774b4d7cffc5b9d046f2aaeade2f37df2f80abf8033c95dfffcc77a8866", 331175, 12394878, 12426328, 31400},
    {"DirectML.dll", "https://api.nuget.org/v3-flatcontainer/microsoft.ai.directml/1.15.4/microsoft.ai.directml.1.15.4.nupkg",
     "9c9e6d822561c6c41b90e6994b3e8857cf1d66dbfb1e0c4c799c7c89b4e92da1", 18527776, 142873380, 152206174, 9332741},
    {"DirectML-LICENSE.txt", "https://api.nuget.org/v3-flatcontainer/microsoft.ai.directml/1.15.4/microsoft.ai.directml.1.15.4.nupkg",
     "a05138e3a085ff60a44881eedfa58dccb03ecc1d7b1f6ae888418e8c2fec4b8d", 10439, 105183221, 105187507, 4246},
#elif defined(Q_OS_MACOS)
    // ONNX Runtime 1.24.4 for Apple silicon (MIT)
    {"libonnxruntime.dylib", "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/1.24.4/microsoft.ml.onnxruntime.1.24.4.nupkg",
     "0db33e160224e480c17932799d1dfaea59853b8e722b57bf61932c87e03586f0", 35451632, 104682025, 114425069, 9742969},
    {"ONNXRUNTIME-LICENSE.txt", "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/1.24.4/microsoft.ml.onnxruntime.1.24.4.nupkg",
     "c250d6278f0b47a6439fb7592b08b58a55eb9f535aa49a1db63211c3f982b674", 1094, 124873754, 124874427, 637},
    {"ONNXRUNTIME-ThirdPartyNotices.txt", "https://api.nuget.org/v3-flatcontainer/microsoft.ml.onnxruntime/1.24.4/microsoft.ml.onnxruntime.1.24.4.nupkg",
     "fb0af774b4d7cffc5b9d046f2aaeade2f37df2f80abf8033c95dfffcc77a8866", 331175, 124874428, 124906831, 32353},
#endif
    // comic-text-detector (GPL-3.0; dmMaze), in ONNX
    {"comic-text-detector.onnx", HF "mayocream/comic-text-detector-onnx/resolve/a5d67ec772adef819ef5b0e7aa701fcf4c8bf74a/comic-text-detector.onnx",
     "1a86ace74961413cbd650002e7bb4dcec4980ffa21b2f19b86933372071d718f", 94669756},
    // LaMa fine-tuned on manga (MIT; dreMaz), in ONNX
    {"lama-manga.onnx", HF "mayocream/lama-manga-onnx/resolve/b55497aadbfcb9740e1ed16f008268d71b4f3f79/lama-manga.onnx",
     "4512adab295ee5a5e02ccd1bdf8d45dccbac88309d9cff1532ffd5de876f02a4", 207482644},
    // manga-ocr (Apache-2.0; kha-white), in ONNX
    {"manga-ocr/encoder_model.onnx", HF "mayocream/manga-ocr-onnx/resolve/24b12778d85800835e2ca409236de281b8ab7b9f/encoder_model.onnx",
     "15fa8155fe9bc1a7d25d9bb353debaa4def033d0174e907dbd2dd6d995def85f", 343454249},
    {"manga-ocr/decoder_model.onnx", HF "mayocream/manga-ocr-onnx/resolve/24b12778d85800835e2ca409236de281b8ab7b9f/decoder_model.onnx",
     "ef7765261e9d1cdc34d89356986c2bbc2a082897f753a89605ae80fdfa61f5e8", 117480262},
    {"manga-ocr/vocab.txt", HF "mayocream/manga-ocr-onnx/resolve/24b12778d85800835e2ca409236de281b8ab7b9f/vocab.txt",
     "5cb5c5586d98a2f331d9f8828e4586479b0611bfba5d8c3b6dadffc84d6a36a3", 30216},
    // PP-OCRv5 (Apache-2.0; PaddlePaddle): Chinese (and Japanese), Korean, Latin letters
    {"ppocr/zh.onnx", HF "PaddlePaddle/PP-OCRv5_mobile_rec_onnx/resolve/ed152b8b495f84de93cda5709d768548a9127622/inference.onnx",
     "da72dc72ca4dc220df0dfde68c1dedc31c58d3e76a25871122e5056227d50092", 16534782},
    {"ppocr/zh.yml", HF "PaddlePaddle/PP-OCRv5_mobile_rec_onnx/resolve/ed152b8b495f84de93cda5709d768548a9127622/inference.yml",
     "5dfeb2777f6d0db8177d8128a8acfcf6e6276dc4ac73ea3bf0dc06d6a5e85d8e", 148345},
    {"ppocr/ko.onnx", HF "PaddlePaddle/korean_PP-OCRv5_mobile_rec_onnx/resolve/5c6f574b8e2230adf4287b33e736d71b9fabd28e/inference.onnx",
     "92f0b7785e64fc9090106a241cf4c1eb97472824558272751b88a2a4476d3a08", 13418787},
    {"ppocr/ko.yml", HF "PaddlePaddle/korean_PP-OCRv5_mobile_rec_onnx/resolve/5c6f574b8e2230adf4287b33e736d71b9fabd28e/inference.yml",
     "f757fa1c40e99edcf27e9cce879b93eb2a51fa46f5ef39095689b8c37dd75998", 96039},
    {"ppocr/latin.onnx", HF "PaddlePaddle/latin_PP-OCRv5_mobile_rec_onnx/resolve/89d3a50e2c27e2e7cceeab0e944c25c807d5db4f/inference.onnx",
     "7888113072263cb471b93f66dd5e2ad70548dc526fa1ace760d0d973dd121498", 8042023},
    {"ppocr/latin.yml", HF "PaddlePaddle/latin_PP-OCRv5_mobile_rec_onnx/resolve/89d3a50e2c27e2e7cceeab0e944c25c807d5db4f/inference.yml",
     "0bbe984570f597af3638e50bdf2e8276f3ab26a61966096538b3b0d1849f5c84", 6817},
    // the translators: llama.cpp's server (MIT; b13566), and
    // Hy-MT2-1.8B (Tencent, Apache-2.0) or Qwen3.5-4B (Alibaba, Apache-2.0)
#ifdef Q_OS_MACOS
    // (its release for Apple silicon, whole: unpacked where it is, then the archive goes)
    {LLM_DIR "llama.tar.gz", "https://github.com/ggml-org/llama.cpp/releases/download/b13566/llama-b13566-bin-macos-arm64.tar.gz",
     "da35a53d9e46c8fe97768f6ef28c683664a3613f2beed9f64d9ee2bccfc7ad98", 17874629, -1, -1, 0, KitFast | KitCareful},
#else
    {LLM_DIR "llama-server.exe", LLAMA_ZIP, "705addec1fa2396dcb40101ed5d460551258f602c0487874e82df142d97b1aed", 10240, 7351820, 7355698, 3805, KitFast | KitCareful},
    {LLM_DIR "llama-server-impl.dll", LLAMA_ZIP, "a0c827e17b580dafb8ee79a94cba2ef7843e229223f416af745effb5bb0834a9", 10654208, 12296826, 17828470, 5531566, KitFast | KitCareful},
    {LLM_DIR "llama-common.dll", LLAMA_ZIP, "6c81615cdbc78c205922dc028022075152d0c419c2f17776a25482d65538da7e", 8945152, 21573398, 24565125, 2991654, KitFast | KitCareful},
    {LLM_DIR "llama.dll", LLAMA_ZIP, "ad220f2053edaf73ff66104144dddd68f63e5890bd3c66a35723f2b4c6cca5c7", 4703744, 9880957, 11637022, 1755999, KitFast | KitCareful},
    {LLM_DIR "mtmd.dll", LLAMA_ZIP, "5a1f04f139d75b64dd1d67a8414c7f5d1f926cea6fae466dd2534e1b91e23f3b", 3515904, 4781195, 6037190, 1255930, KitFast | KitCareful},
    {LLM_DIR "ggml.dll", LLAMA_ZIP, "b19f86ef9fe69bd37525fe23f18ae6fd4373de7485edac8d53907d28e28fff72", 78848, 8422697, 8454178, 31416, KitFast | KitCareful},
    {LLM_DIR "ggml-base.dll", LLAMA_ZIP, "c79596227ef115f377d67eb39bd7e447d9a5887ea1faf4220ef7d6c37191c5d5", 889856, 4429728, 4781194, 351396, KitFast | KitCareful},
    {LLM_DIR "libomp.dll", LLAMA_ZIP, "1e4222f195d84e7355109d778e751dfe3c085e42c947f7fe3d7853181329dd40", 856064, 8037131, 8422696, 385498, KitFast | KitCareful},
    {LLM_DIR "ggml-vulkan.dll", LLAMA_ZIP, "c6d62538c0b85380e88c967cb0e043a99848c136160013a0518df3a6b040295f", 8462336, 0, 2520830, 2520786, KitFast | KitCareful},
    {LLM_DIR "ggml-cpu-x64.dll", LLAMA_ZIP, "4591cc70f2f43b7408655fff1972238f8a5bcd42d4b021a246b90e20a2e4a928", 1002496, 9498112, 9880956, 382771, KitFast | KitCareful},
    {LLM_DIR "ggml-cpu-haswell.dll", LLAMA_ZIP, "42326fcae02c3c4c687764b5c77f3f00b1d30af07677f5dbf522695865a225b6", 1554432, 7408812, 8006014, 597125, KitFast | KitCareful},
    {LLM_DIR "ggml-cpu-skylakex.dll", LLAMA_ZIP, "05dc7a9702cfa539c67a2ee8bb724dae9e88b35e311102547bb2e4c5dc7a7ea9", 1775104, 11637023, 12296825, 659724, KitFast | KitCareful},
    {LLM_DIR "ggml-cpu-alderlake.dll", LLAMA_ZIP, "9dc69763076114b81eea06308bc4f58c37b619f4cac2763fa506ae1f1b853854", 1545728, 20979367, 21573397, 593951, KitFast | KitCareful},
    {LLM_DIR "ggml-cpu-icelake.dll", LLAMA_ZIP, "b21e38ea41aa77e74b7753ca81d28b71cc99bce4eed53d727dc1804e032eb7b9", 1761792, 6037191, 6695534, 658266, KitFast | KitCareful},
    {LLM_DIR "ggml-cpu-zen4.dll", LLAMA_ZIP, "5ee617f93724cc171a5621af0ec0c3c9d0158af73e551bc7ca5bff674d6f2c51", 1771008, 3236787, 3898007, 661146, KitFast | KitCareful},
#endif
    {"llm/Hy-MT2-1.8B-Q4_K_M.gguf", HF "tencent/Hy-MT2-1.8B-GGUF/resolve/6c541cd9ceb0f6ae60efb2c29fb597a498203db1/Hy-MT2-1.8B-Q4_K_M.gguf",
     "dc5f44fcf1fa496ee7ad725982c0c8c553a4de00259b53af84c4b89fb0c06699", 1133080448, -1, -1, 0, KitFast},
    {"llm/Qwen3.5-4B-Q4_K_M.gguf", HF "unsloth/Qwen3.5-4B-GGUF/resolve/e87f176479d0855a907a41277aca2f8ee7a09523/Qwen3.5-4B-Q4_K_M.gguf",
     "00fe7986ff5f6b463e62455821146049db6f9313603938a70800d1fb69ef11a4", 2740937888, -1, -1, 0, KitCareful},
};
#undef HF
constexpr int kPartCount = int(sizeof(kParts) / sizeof(kParts[0]));
// (a new set of parts: a new folder)
constexpr auto kVersion = "1";

qint64 downloadBytes(const Part &p)
{
    return p.from >= 0 ? p.to - p.from + 1 : p.size;
}

bool oldServer(const QString &base)
{
    return QFileInfo(base + QLatin1String(kOldServer)).size() == kOldServerSize;
}

// (an archive: its files beside it, and this one written once they all are)
bool isArchive(const Part &p) { return QLatin1String(p.file).endsWith(QLatin1String(".tar.gz")); }
QString unpackedMark(const Part &p, const QString &base) { return base + QLatin1Char('/') + QLatin1String(p.file) + QStringLiteral(".unpacked"); }

#ifdef Q_OS_MACOS
constexpr auto kServer = LLM_DIR "llama-server";
#else
constexpr auto kServer = LLM_DIR "llama-server.exe";
#endif

// (there already, or not needed: the older server does)
bool have(const Part &p, const QString &base)
{
    if (isArchive(p))
        return QFileInfo::exists(unpackedMark(p, base));
    return QFileInfo(base + QLatin1Char('/') + QLatin1String(p.file)).size() == p.size
           || (QLatin1String(p.file).startsWith(QLatin1String(LLM_DIR)) && oldServer(base));
}

int maskOf(const QStringList &kits)
{
    int m = 0;
    for (const QString &k : kits)
        m |= k == u"lens" ? KitLens : k == u"fast" ? KitFast : k == u"careful" ? KitCareful : 0;
    return m;
}

// the languages by name, as the translators are asked
QString languageName(const QString &code)
{
    static const QHash<QString, QString> names{
        {"en", "English"}, {"es", "Spanish"}, {"de", "German"}, {"fr", "French"}, {"it", "Italian"},
        {"pt", "Portuguese"}, {"ro", "Romanian"}, {"ja", "Japanese"}, {"zh", "Chinese"}, {"ko", "Korean"},
        {"nl", "Dutch"}, {"pl", "Polish"}, {"ru", "Russian"}, {"uk", "Ukrainian"}, {"tr", "Turkish"},
        {"cs", "Czech"}, {"ca", "Catalan"}, {"id", "Indonesian"}, {"vi", "Vietnamese"}, {"th", "Thai"}};
    return names.value(code.left(2).toLower(), QStringLiteral("English"));
}

QString hashOf(const QByteArray &data)
{
    return QString::fromLatin1(QCryptographicHash::hash(data, QCryptographicHash::Sha1).toHex());
}

} // namespace
#endif

// ==== the worker ================================================================================

namespace {

struct Block
{
    float x, y, w, h;   // in the page's pixels
    float score;
    std::string text;
    bool vertical = false;
    QRgb fg = 0xff000000, bg = 0xffffffff;
    int lines = 1;
    float lineHeight = 0;
};

class Worker
{
public:
    explicit Worker(const QString &root) : m_root(root) {}
    bool load(QString *error);
    // the page at `in`: its blocks (JSON), the page without them saved to `out`
    QByteArray read(const QString &language, const QString &in, const QString &out, QString *error);

private:
    QByteArray readOnce(const QString &language, const QString &in, const QString &out, QString *error);
    void toCpu();
    bool m_failedOnGpu = false;
    // (the cleaner alone on the CPU: the one model some graphics cards can't run, the rest stay on the card)
    bool m_lamaOnCpu = false;
public:
    // (set for each page: the cleaner for words over drawings, or a plain patch)
    bool fine = false;
private:
    Ort::Session open(const QString &file, bool gpu = true);
    void detect(const QImage &page, std::vector<Block> &blocks, std::vector<float> &seg, std::vector<float> &lines,
                float *scale);
    struct Piece {
        int top = 0, tall = 0;
        float scale = 1;
        std::vector<float> seg;
    };
    void detectAll(const QImage &page, std::vector<Block> &blocks, std::vector<Piece> &pieces);
    std::string mangaOcr(const QImage &crop);
    std::string ppocr(const QString &which, const QImage &crop);
    struct Patch {
        int x0, y0, cw, ch;
        std::vector<uint8_t> mask;
    };
    bool cleanPatches(QImage &clean, const std::vector<Patch> &patches);
    const std::vector<std::string> &dictionary(const QString &which);

    QString m_root;
    std::unique_ptr<Ort::Env> m_env;
    bool m_gpu = false;
    QString m_device = QStringLiteral("CPU");
    std::unique_ptr<Ort::Session> m_ctd, m_lama, m_encoder, m_decoder;
    QHash<QString, std::shared_ptr<Ort::Session>> m_rec;
    QHash<QString, std::vector<std::string>> m_dicts;
    std::vector<std::string> m_vocab;
    Ort::MemoryInfo m_cpu{nullptr};
};

#ifdef Q_OS_WIN
std::wstring wide(const QString &s)
{
    return s.toStdWString();
}
#endif

bool Worker::load(QString *error)
{
#ifdef Q_OS_WIN
    const QString dll = QDir::toNativeSeparators(m_root + QStringLiteral("/onnxruntime.dll"));
    // (DirectML.dll beside it, not Windows' own)
    HMODULE lib = LoadLibraryExW(wide(dll).c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
    if (!lib) {
        *error = QStringLiteral("ONNX Runtime did not load (%1)").arg(GetLastError());
        return false;
    }
    using GetBase = const OrtApiBase *(ORT_API_CALL *)();
    const auto getBase = reinterpret_cast<GetBase>(reinterpret_cast<void *>(GetProcAddress(lib, "OrtGetApiBase")));
#else
    // (macOS: its .dylib; Linux, to try it: a libonnxruntime.so in the folder)
    void *lib = nullptr;
    const QStringList names = QDir(m_root).entryList({QStringLiteral("libonnxruntime.so*"), QStringLiteral("libonnxruntime*.dylib")}, QDir::Files);
    if (!names.isEmpty())
        lib = dlopen(QFile::encodeName(m_root + QLatin1Char('/') + names.first()).constData(), RTLD_NOW);
    if (!lib) {
        *error = QStringLiteral("ONNX Runtime did not load: %1").arg(QString::fromLocal8Bit(dlerror()));
        return false;
    }
    using GetBase = const OrtApiBase *(*)();
    const auto getBase = reinterpret_cast<GetBase>(dlsym(lib, "OrtGetApiBase"));
#endif
    const OrtApi *api = getBase ? getBase()->GetApi(ORT_API_VERSION) : nullptr;
    if (!api) {
        *error = QStringLiteral("ONNX Runtime is not the version expected");
        return false;
    }
    Ort::InitApi(api);
    try {
        m_env = std::make_unique<Ort::Env>(ORT_LOGGING_LEVEL_ERROR, "aris-lens");
        m_cpu = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
#ifdef Q_OS_MACOS
        // (measured on an M4 Max: Core ML takes longer than the processor with
        // these models, and reads some letters wrong; ARIS_LENS_COREML to try it)
        m_gpu = qEnvironmentVariableIntValue("ARIS_LENS_COREML") == 1;
#else
        m_gpu = qEnvironmentVariableIntValue("ARIS_LENS_CPU") == 0;
#endif
        m_ctd = std::make_unique<Ort::Session>(open(QStringLiteral("comic-text-detector.onnx")));
    } catch (const Ort::Exception &e) {
        *error = QString::fromUtf8(e.what());
        return false;
    }
    QFile vocab(m_root + QStringLiteral("/manga-ocr/vocab.txt"));
    if (vocab.open(QIODevice::ReadOnly))
        for (const QByteArray &l : vocab.readAll().split('\n'))
            m_vocab.push_back(l.trimmed().toStdString());
    return true;
}

Ort::Session Worker::open(const QString &file, bool gpu)
{
    Ort::SessionOptions options;
    options.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);
    // (denormal numbers make some of these models a hundred times slower on a CPU)
    options.AddConfigEntry("session.set_denormal_as_zero", "1");
    options.SetIntraOpNumThreads(std::max(1u, std::thread::hardware_concurrency() / 2));
    if (gpu && m_gpu) {
#ifdef Q_OS_WIN
        try {
            options.DisableMemPattern();
            options.SetExecutionMode(ExecutionMode::ORT_SEQUENTIAL);
            options.AppendExecutionProvider("DML", {});
            m_device = QStringLiteral("DirectML");
        } catch (const Ort::Exception &e) {
            qCWarning(lcLens) << "DirectML:" << e.what();
        }
#elif defined(Q_OS_MACOS)
        try {
            options.AppendExecutionProvider("CoreML", {});
            m_device = QStringLiteral("Core ML");
        } catch (const Ort::Exception &e) {
            qCWarning(lcLens) << "Core ML:" << e.what();
        }
#endif
    }
    const QString path = QDir::toNativeSeparators(m_root + QLatin1Char('/') + file);
    try {
#ifdef Q_OS_WIN
        return Ort::Session(*m_env, wide(path).c_str(), options);
#else
        return Ort::Session(*m_env, QFile::encodeName(path).constData(), options);
#endif
    } catch (const Ort::Exception &e) {
        if (!gpu || !m_gpu)
            throw;
        // (a card it cannot use: the CPU, for every model from here on)
        qCWarning(lcLens) << "falling back to the CPU:" << e.what();
        m_gpu = false;
        m_device = QStringLiteral("CPU");
        return open(file, false);
    }
}

// RGB of an image as floats, channel by channel: (v / 255 - mean) / std
void planar(const QImage &image, float *out, float mean = 0, float std = 1, bool gray = false, bool bgr = false)
{
    const int w = image.width(), h = image.height();
    const QImage rgb = image.convertToFormat(QImage::Format_RGB888);
    const qsizetype plane = qsizetype(w) * h;
    for (int y = 0; y < h; ++y) {
        const uchar *row = rgb.constScanLine(y);
        for (int x = 0; x < w; ++x) {
            float r = row[x * 3], g = row[x * 3 + 1], b = row[x * 3 + 2];
            if (gray)
                r = g = b = 0.299f * r + 0.587f * g + 0.114f * b;
            if (bgr)
                std::swap(r, b);
            const qsizetype i = qsizetype(y) * w + x;
            out[i] = (r / 255.f - mean) / std;
            out[plane + i] = (g / 255.f - mean) / std;
            out[2 * plane + i] = (b / 255.f - mean) / std;
        }
    }
}

float iou(const Block &a, const Block &b)
{
    const float x0 = std::max(a.x, b.x), y0 = std::max(a.y, b.y);
    const float x1 = std::min(a.x + a.w, b.x + b.w), y1 = std::min(a.y + a.h, b.y + b.h);
    const float inter = std::max(0.f, x1 - x0) * std::max(0.f, y1 - y0);
    const float uni = a.w * a.h + b.w * b.h - inter;
    return uni > 0 ? inter / uni : 0;
}

// the mask grown by `r` pixels (a square)
void dilate(std::vector<uint8_t> &m, int w, int h, int r)
{
    std::vector<uint8_t> t(m.size());
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x) {
            uint8_t v = 0;
            for (int dx = std::max(0, x - r); dx <= std::min(w - 1, x + r) && !v; ++dx)
                v = m[size_t(y) * w + dx];
            t[size_t(y) * w + x] = v;
        }
    for (int y = 0; y < h; ++y)
        for (int x = 0; x < w; ++x) {
            uint8_t v = 0;
            for (int dy = std::max(0, y - r); dy <= std::min(h - 1, y + r) && !v; ++dy)
                v = t[size_t(dy) * w + x];
            m[size_t(y) * w + x] = v;
        }
}

void Worker::detect(const QImage &page, std::vector<Block> &blocks, std::vector<float> &seg, std::vector<float> &lines,
                    float *scale)
{
    constexpr int S = 1024;
    const float s = float(S) / std::max(page.width(), page.height());
    const int nw = std::max(1, int(std::lround(page.width() * s))), nh = std::max(1, int(std::lround(page.height() * s)));
    QImage canvas(S, S, QImage::Format_RGB888);
    canvas.fill(Qt::black);
    {
        QPainter p(&canvas);
        p.drawImage(0, 0, page.scaled(nw, nh, Qt::IgnoreAspectRatio, Qt::SmoothTransformation));
    }
    std::vector<float> input(size_t(3) * S * S);
    planar(canvas, input.data());
    const int64_t shape[] = {1, 3, S, S};
    Ort::Value in = Ort::Value::CreateTensor<float>(m_cpu, input.data(), input.size(), shape, 4);
    const char *inNames[] = {"images"};
    const char *outNames[] = {"blk", "seg", "det"};
    auto out = m_ctd->Run(Ort::RunOptions{nullptr}, inNames, &in, 1, outNames, 3);
    // the blocks: [cx, cy, w, h, objectness, class 0, class 1] in the 1024 square
    const auto info = out[0].GetTensorTypeAndShapeInfo().GetShape();
    const float *b = out[0].GetTensorData<float>();
    std::vector<Block> found;
    for (int64_t i = 0; i < info[1]; ++i, b += info[2]) {
        const float conf = b[4] * std::max(b[5], b[6]);
        if (conf < 0.32f)
            continue;
        found.push_back({(b[0] - b[2] / 2) / s, (b[1] - b[3] / 2) / s, b[2] / s, b[3] / s, conf});
    }
    std::sort(found.begin(), found.end(), [](const Block &a, const Block &c) { return a.score > c.score; });
    for (const Block &f : found) {
        bool keep = true;
        for (const Block &k : blocks) {
            // (the same, or mostly inside one already kept: two bubbles read as one and one of them again)
            const float x0 = std::max(f.x, k.x), y0 = std::max(f.y, k.y);
            const float x1 = std::min(f.x + f.w, k.x + k.w), y1 = std::min(f.y + f.h, k.y + k.h);
            const float inter = std::max(0.f, x1 - x0) * std::max(0.f, y1 - y0);
            if (iou(f, k) > 0.35f || inter > 0.6f * std::min(f.w * f.h, k.w * k.h)) {
                keep = false;
                break;
            }
        }
        if (keep)
            blocks.push_back(f);
    }
    seg.assign(out[1].GetTensorData<float>(), out[1].GetTensorData<float>() + size_t(S) * S);
    lines.assign(out[2].GetTensorData<float>(), out[2].GetTensorData<float>() + size_t(S) * S);
    *scale = s;
    // words its mask marks and no block has: of two bubbles together it often boxes only one
    std::vector<uint8_t> left(size_t(S) * S, 0);
    for (int y = 0; y < nh; ++y)
        for (int x = 0; x < nw; ++x)
            left[size_t(y) * S + x] = seg[size_t(y) * S + x] > 0.5f;
    for (const Block &k : blocks) {
        const int m = 6;
        const int x0 = std::max(0, int(k.x * s) - m), x1 = std::min(S, int((k.x + k.w) * s) + m);
        const int y0 = std::max(0, int(k.y * s) - m), y1 = std::min(S, int((k.y + k.h) * s) + m);
        for (int y = y0; y < y1; ++y)
            for (int x = x0; x < x1; ++x)
                left[size_t(y) * S + x] = 0;
    }
    std::vector<uint8_t> joined = left;
    dilate(joined, S, S, 7);
    std::vector<int> stack;
    for (int start = 0; start < S * S; ++start) {
        if (!joined[size_t(start)])
            continue;
        int x0 = S, y0 = S, x1 = -1, y1 = -1, ink = 0, lined = 0;
        stack.assign(1, start);
        joined[size_t(start)] = 0;
        while (!stack.empty()) {
            const int i = stack.back();
            stack.pop_back();
            const int x = i % S, y = i / S;
            if (left[size_t(i)]) {
                x0 = std::min(x0, x), x1 = std::max(x1, x), y0 = std::min(y0, y), y1 = std::max(y1, y);
                ++ink;
                lined += lines[size_t(i)] > 0.3f;
            }
            const auto go = [&](int nx, int ny) {
                if (nx < 0 || ny < 0 || nx >= S || ny >= S || !joined[size_t(ny) * S + nx])
                    return;
                joined[size_t(ny) * S + nx] = 0;
                stack.push_back(ny * S + nx);
            };
            go(x - 1, y), go(x + 1, y), go(x, y - 1), go(x, y + 1);
        }
        // (big enough for a word, as much ink as words have, and lines of them seen there too)
        const int w = x1 - x0 + 1, h = y1 - y0 + 1;
        if (ink < 60 || w < 9 || h < 9 || ink * 10 < w * h || lined * 2 < ink)
            continue;
        blocks.push_back({(x0 - 3) / s, (y0 - 3) / s, (w + 6) / s, (h + 6) / s, 0.5f});
    }
}

// a page as the detector can see it: whole, or a webtoon's long one in pieces as tall as a
// page, each over a part of the one before (what a cut goes through is whole in the next)
void Worker::detectAll(const QImage &page, std::vector<Block> &blocks, std::vector<Piece> &pieces)
{
    const int W = page.width(), H = page.height();
    const int tall = H > W * 9 / 5 ? std::min(H, W * 142 / 100) : H;
    std::vector<int> tops;
    for (int y = 0;; y += tall * 7 / 10) {
        if (y + tall >= H) {
            tops.push_back(H - tall);
            break;
        }
        tops.push_back(y);
    }
    struct Found { Block b; bool cut; };
    std::vector<Found> all;
    for (const int top : tops) {
        Piece piece;
        piece.top = top;
        piece.tall = tall;
        std::vector<Block> here;
        std::vector<float> lines;
        detect(tops.size() == 1 ? page : page.copy(0, top, W, tall), here, piece.seg, lines, &piece.scale);
        for (Block b : here) {
            const float edge = 6 / piece.scale;
            const bool cut = (top > 0 && b.y < edge) || (top + tall < H && b.y + b.h > tall - edge);
            b.y += float(top);
            all.push_back({b, cut});
        }
        pieces.push_back(std::move(piece));
    }
    if (tops.size() == 1) {
        for (const Found &f : all)
            blocks.push_back(f.b);
        return;
    }
    std::stable_sort(all.begin(), all.end(), [](const Found &a, const Found &c) {
        return a.cut != c.cut ? c.cut : a.b.score > c.b.score;
    });
    for (const Found &f : all) {
        bool keep = true;
        for (const Block &k : blocks) {
            const float w = std::min(f.b.x + f.b.w, k.x + k.w) - std::max(f.b.x, k.x);
            const float h = std::min(f.b.y + f.b.h, k.y + k.h) - std::max(f.b.y, k.y);
            if (w > 0 && h > 0 && w * h > 0.4f * std::min(f.b.w * f.b.h, k.w * k.h)) {
                keep = false;
                break;
            }
        }
        if (keep)
            blocks.push_back(f.b);
    }
}

std::string Worker::mangaOcr(const QImage &crop)
{
    if (!m_encoder) {
        m_encoder = std::make_unique<Ort::Session>(open(QStringLiteral("manga-ocr/encoder_model.onnx")));
        m_decoder = std::make_unique<Ort::Session>(open(QStringLiteral("manga-ocr/decoder_model.onnx")));
    }
    std::vector<float> px(size_t(3) * 224 * 224);
    planar(crop.scaled(224, 224, Qt::IgnoreAspectRatio, Qt::SmoothTransformation), px.data(), 0.5f, 0.5f, true);
    const int64_t shape[] = {1, 3, 224, 224};
    Ort::Value in = Ort::Value::CreateTensor<float>(m_cpu, px.data(), px.size(), shape, 4);
    const char *encIn[] = {"pixel_values"};
    const char *encOut[] = {"last_hidden_state"};
    auto hidden = m_encoder->Run(Ort::RunOptions{nullptr}, encIn, &in, 1, encOut, 1);
    std::vector<int64_t> ids{2};
    std::string text;
    int same = 0;
    for (int step = 0; step < 300; ++step) {
        const int64_t idShape[] = {1, int64_t(ids.size())};
        Ort::Value idv = Ort::Value::CreateTensor<int64_t>(m_cpu, ids.data(), ids.size(), idShape, 2);
        Ort::Value inputs[] = {std::move(idv), std::move(hidden[0])};
        const char *decIn[] = {"input_ids", "encoder_hidden_states"};
        const char *decOut[] = {"logits"};
        auto logits = m_decoder->Run(Ort::RunOptions{nullptr}, decIn, inputs, 2, decOut, 1);
        hidden[0] = std::move(inputs[1]);
        const auto shp = logits[0].GetTensorTypeAndShapeInfo().GetShape();
        const float *last = logits[0].GetTensorData<float>() + (shp[1] - 1) * shp[2];
        const int64_t token = std::max_element(last, last + shp[2]) - last;
        if (token == 3)
            break;
        // (the same token again and again: it is stuck)
        // (a laugh or a cry is the same letter many times: only a long run is it stuck)
        same = token == ids.back() ? same + 1 : 0;
        if (same >= 16)
            break;
        ids.push_back(token);
        if (token >= 5 && size_t(token) < m_vocab.size()) {
            std::string t = m_vocab[size_t(token)];
            if (t.rfind("##", 0) == 0)
                t = t.substr(2);
            text += t;
        }
    }
    return text;
}

const std::vector<std::string> &Worker::dictionary(const QString &which)
{
    auto it = m_dicts.find(which);
    if (it != m_dicts.end())
        return *it;
    std::vector<std::string> chars;
    QFile f(m_root + QStringLiteral("/ppocr/") + which + QStringLiteral(".yml"));
    if (f.open(QIODevice::ReadOnly)) {
        bool on = false;
        for (QByteArray line : f.readAll().split('\n')) {
            if (line.endsWith('\r'))
                line.chop(1);
            if (line.startsWith("  character_dict:")) {
                on = true;
                continue;
            }
            if (!on)
                continue;
            if (!line.startsWith("  - "))
                break;
            QByteArray v = line.mid(4);
            if (v.size() >= 2 && v.front() == v.back() && (v.front() == '\'' || v.front() == '"')) {
                const char q = v.front();
                v = v.mid(1, v.size() - 2);
                if (q == '\'')
                    v.replace("''", "'");
            }
            chars.push_back(v.toStdString());
        }
    }
    chars.push_back(" ");
    return *m_dicts.insert(which, chars);
}

std::string Worker::ppocr(const QString &which, const QImage &line)
{
    std::shared_ptr<Ort::Session> rec = m_rec.value(which);
    if (!rec) {
        rec = std::make_shared<Ort::Session>(open(QStringLiteral("ppocr/") + which + QStringLiteral(".onnx")));
        m_rec.insert(which, rec);
    }
    const std::vector<std::string> &chars = dictionary(which);
    const int w = std::clamp(int(std::lround(48.0 * line.width() / std::max(1, line.height()))), 16, 3200);
    std::vector<float> px(size_t(3) * 48 * w);
    planar(line.scaled(w, 48, Qt::IgnoreAspectRatio, Qt::SmoothTransformation), px.data(), 0.5f, 0.5f, false, true);
    const int64_t shape[] = {1, 3, 48, w};
    Ort::Value in = Ort::Value::CreateTensor<float>(m_cpu, px.data(), px.size(), shape, 4);
    const char *inNames[] = {"x"};
    const char *outNames[] = {"fetch_name_0"};
    auto out = rec->Run(Ort::RunOptions{nullptr}, inNames, &in, 1, outNames, 1);
    const auto shp = out[0].GetTensorTypeAndShapeInfo().GetShape();
    const float *p = out[0].GetTensorData<float>();
    std::string text;
    int64_t last = -1;
    for (int64_t t = 0; t < shp[1]; ++t, p += shp[2]) {
        const int64_t id = std::max_element(p, p + shp[2]) - p;
        if (id != last && id != 0 && size_t(id - 1) < chars.size())
            text += chars[size_t(id - 1)];
        last = id;
    }
    return text;
}

// The cleaner takes a 512-pixel square at a time, however little is in it: the page's
// blocks go into as few squares as they fit in, side by side with a white gap between
// (each its own size, a bigger one made smaller to fit), each square one run.
// False: one of the runs failed or changed nothing (run wrong: a graphics card's doing).
bool Worker::cleanPatches(QImage &clean, const std::vector<Patch> &patches)
{
    if (!m_lama)
        m_lama = std::make_unique<Ort::Session>(open(QStringLiteral("lama-manga.onnx"), !m_lamaOnCpu));
    constexpr int S = 512, gap = 16;
    struct Place {
        size_t patch;
        int x, y, w, h;
        float s;
    };
    // (tallest first, in rows: a square full, the next one)
    std::vector<size_t> order(patches.size());
    for (size_t i = 0; i < order.size(); ++i)
        order[i] = i;
    std::sort(order.begin(), order.end(), [&](size_t a, size_t b) { return patches[a].ch > patches[b].ch; });
    std::vector<std::vector<Place>> squares;
    int cx = 0, cy = 0, rowH = 0;
    for (size_t i : order) {
        const Patch &p = patches[i];
        const float s = std::min(1.f, float(S) / std::max(p.cw, p.ch));
        const int w = std::max(1, int(p.cw * s)), h = std::max(1, int(p.ch * s));
        if (squares.empty() || cx + w > S) {
            cx = 0, cy += rowH + (rowH ? gap : 0), rowH = 0;
        }
        if (squares.empty() || cy + h > S) {
            squares.emplace_back();
            cx = 0, cy = 0, rowH = 0;
        }
        squares.back().push_back({i, cx, cy, w, h, s});
        cx += w + gap;
        rowH = std::max(rowH, h);
    }
    bool ok = true;
    std::vector<float> image(size_t(3) * S * S), m(size_t(S) * S);
    for (const auto &square : squares) {
        QImage canvas(S, S, QImage::Format_RGB888);
        canvas.fill(Qt::white);
        std::fill(m.begin(), m.end(), 0.f);
        {
            QPainter painter(&canvas);
            for (const Place &pl : square) {
                const Patch &p = patches[pl.patch];
                painter.drawImage(pl.x, pl.y, clean.copy(p.x0, p.y0, p.cw, p.ch).scaled(pl.w, pl.h, Qt::IgnoreAspectRatio, Qt::SmoothTransformation));
                for (int y = 0; y < pl.h; ++y)
                    for (int x = 0; x < pl.w; ++x) {
                        const int sx = std::min(p.cw - 1, int(x / pl.s)), sy = std::min(p.ch - 1, int(y / pl.s));
                        m[size_t(pl.y + y) * S + pl.x + x] = p.mask[size_t(sy) * p.cw + sx] ? 1.f : 0.f;
                    }
            }
        }
        planar(canvas, image.data(), 0, 1, false, true);
        const int64_t ishape[] = {1, 3, S, S}, mshape[] = {1, 1, S, S};
        Ort::Value inputs[] = {Ort::Value::CreateTensor<float>(m_cpu, image.data(), image.size(), ishape, 4),
                               Ort::Value::CreateTensor<float>(m_cpu, m.data(), m.size(), mshape, 4)};
        const char *inNames[] = {"image", "mask"};
        const char *outNames[] = {"output"};
        std::vector<Ort::Value> out;
        try {
            out = m_lama->Run(Ort::RunOptions{nullptr}, inNames, inputs, 2, outNames, 1);
        } catch (const Ort::Exception &e) {
            qCWarning(lcLens) << "cleaning blocks:" << e.what();
            return false;
        }
        const float *o = out[0].GetTensorData<float>();
        // (0–1 or 0–255, depending on how it was exported)
        float top = 0;
        for (size_t i = 0; i < size_t(3) * S * S; i += 97)
            top = std::max(top, o[i]);
        const float k = top <= 1.5f ? 255.f : 1.f;
        QImage result(S, S, QImage::Format_RGB888);
        const size_t plane = size_t(S) * S;
        for (int y = 0; y < S; ++y) {
            uchar *row = result.scanLine(y);
            for (int x = 0; x < S; ++x) {
                const size_t i = size_t(y) * S + x;
                // (its channels come back as it was given them: blue first)
                row[x * 3] = uchar(std::clamp(o[2 * plane + i] * k, 0.f, 255.f));
                row[x * 3 + 1] = uchar(std::clamp(o[plane + i] * k, 0.f, 255.f));
                row[x * 3 + 2] = uchar(std::clamp(o[i] * k, 0.f, 255.f));
            }
        }
        long long diff = 0, n = 0;
        for (const Place &pl : square) {
            const Patch &p = patches[pl.patch];
            const QImage filled = result.copy(pl.x, pl.y, pl.w, pl.h).scaled(p.cw, p.ch, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
            for (int y = 0; y < p.ch; ++y) {
                uchar *row = clean.scanLine(p.y0 + y);
                const uchar *src = filled.constScanLine(y);
                for (int x = 0; x < p.cw; ++x)
                    if (p.mask[size_t(y) * p.cw + x]) {
                        uchar *d = row + (p.x0 + x) * 3;
                        diff += std::abs(src[x * 3] - d[0]) + std::abs(src[x * 3 + 1] - d[1]) + std::abs(src[x * 3 + 2] - d[2]), ++n;
                        std::copy(src + x * 3, src + x * 3 + 3, d);
                    }
            }
        }
        // (what it filled the same as what was there: run wrong)
        if (n > 0 && diff < n * 6) {
            qCWarning(lcLens) << "cleaning blocks changed nothing";
            ok = false;
        }
    }
    return ok;
}

int percentile(std::vector<int> &v, double p)
{
    if (v.empty())
        return 0;
    const size_t k = std::min(v.size() - 1, size_t(p * double(v.size() - 1)));
    std::nth_element(v.begin(), v.begin() + qsizetype(k), v.end());
    return v[k];
}

// (a model the graphics card could load but not run: the page again, on the CPU, and the CPU from then on)
QByteArray Worker::read(const QString &language, const QString &in, const QString &out, QString *error)
{
    m_failedOnGpu = false;
    QByteArray json = readOnce(language, in, out, error);
    // (a model that failed there, not a page that is no picture or could not be written)
    if (m_gpu && m_failedOnGpu) {
        qCWarning(lcLens) << "the graphics card failed a model: on to the CPU";
        toCpu();
        error->clear();
        json = readOnce(language, in, out, error);
    }
    return json;
}

void Worker::toCpu()
{
    m_gpu = false;
    m_device = QStringLiteral("CPU");
    m_lama.reset();
    m_encoder.reset();
    m_decoder.reset();
    m_rec.clear();
    try {
        m_ctd = std::make_unique<Ort::Session>(open(QStringLiteral("comic-text-detector.onnx"), false));
    } catch (const Ort::Exception &e) {
        qCWarning(lcLens) << "the detector on the CPU:" << e.what();
    }
}

QByteArray Worker::readOnce(const QString &language, const QString &in, const QString &out, QString *error)
{
    QImage page(in);
    if (page.isNull()) {
        *error = QStringLiteral("not a picture");
        return {};
    }
    page = page.convertToFormat(QImage::Format_RGB888);
    const int W = page.width(), H = page.height();
    std::vector<Block> blocks;
    std::vector<Piece> pieces;
    QElapsedTimer clock;
    clock.start();
    try {
        detectAll(page, blocks, pieces);
    } catch (const Ort::Exception &e) {
        *error = QString::fromUtf8(e.what());
        m_failedOnGpu = m_failedOnGpu || m_gpu;
        return {};
    }
    const qint64 detectMs = clock.elapsed();
    qint64 cleanMs = 0;
    const float s = pieces.front().scale;
    // the mask's value at a page's pixel (it is in each piece's 1024 square; where two are
    // over each other, the one that has it further from its edge)
    const auto marked = [&](int x, int y) {
        const Piece *in = &pieces.front();
        int best = -1;
        for (const Piece &p : pieces) {
            const int inside = std::min(y - p.top, p.top + p.tall - 1 - y);
            if (inside > best)
                best = inside, in = &p;
        }
        const int mx = std::min(1023, int(x * s)), my = std::clamp(int((y - in->top) * s), 0, 1023);
        return in->seg[size_t(my) * 1024 + mx];
    };
    QImage clean = page.copy();
    const QString which = language == u"ja" ? QStringLiteral("ja")
                          : language == u"zh" ? QStringLiteral("zh")
                          : language == u"ko" ? QStringLiteral("ko")
                                              : QStringLiteral("latin");
    // (its boxes are often tighter than the words: out to where the letters they cut end,
    // never into another box)
    for (Block &b : blocks) {
        int x0 = std::clamp(int(b.x), 0, W - 1), y0 = std::clamp(int(b.y), 0, H - 1);
        int x1 = std::clamp(int(std::ceil(b.x + b.w)), x0 + 1, W), y1 = std::clamp(int(std::ceil(b.y + b.h)), y0 + 1, H);
        const int most = std::max(int(8 / s), int(0.15f * std::min(b.w, b.h)));
        const auto free = [&](int ax0, int ay0, int ax1, int ay1) {
            for (const Block &o : blocks)
                if (&o != &b && ax0 < o.x + o.w && ax1 > o.x && ay0 < o.y + o.h && ay1 > o.y)
                    return false;
            return true;
        };
        const auto column = [&](int x) {
            for (int y = y0; y < y1; ++y)
                if (marked(x, y) > 0.3f)
                    return true;
            return false;
        };
        const auto row = [&](int y) {
            for (int x = x0; x < x1; ++x)
                if (marked(x, y) > 0.3f)
                    return true;
            return false;
        };
        for (int n = 0; n < most && x0 > 0 && column(x0 - 1) && free(x0 - 1, y0, x0, y1); ++n)
            --x0;
        for (int n = 0; n < most && x1 < W && column(x1) && free(x1, y0, x1 + 1, y1); ++n)
            ++x1;
        for (int n = 0; n < most && y0 > 0 && row(y0 - 1) && free(x0, y0 - 1, x1, y0); ++n)
            --y0;
        for (int n = 0; n < most && y1 < H && row(y1) && free(x0, y1, x1, y1 + 1); ++n)
            ++y1;
        b.x = float(x0), b.y = float(y0), b.w = float(x1 - x0), b.h = float(y1 - y0);
    }
    // (in reading order, roughly: top to bottom)
    std::sort(blocks.begin(), blocks.end(), [](const Block &a, const Block &b) { return a.y < b.y || (a.y == b.y && a.x < b.x); });
    QJsonArray list;
    std::vector<Patch> patches;
    for (Block &b : blocks) {
        const int bx = std::max(0, int(b.x)), by = std::max(0, int(b.y));
        const int bx1 = std::min(W, int(std::ceil(b.x + b.w))), by1 = std::min(H, int(std::ceil(b.y + b.h)));
        if (bx1 - bx < 4 || by1 - by < 4)
            continue;
        b.x = float(bx), b.y = float(by), b.w = float(bx1 - bx), b.h = float(by1 - by);
        b.vertical = b.h > b.w * 1.3f && (which == u"ja" || which == u"zh");
        try {
            const QImage crop = page.copy(bx, by, bx1 - bx, by1 - by);
            if (which == u"ja") {
                b.text = mangaOcr(crop);
                // (how big its characters are: a block of them, as many as it says)
                const int n = std::max(1, int(QString::fromStdString(b.text).size()));
                b.lineHeight = 0.75f * std::sqrt(float(crop.width()) * float(crop.height()) / float(n));
                b.lines = std::max(1, int(std::lround((b.vertical ? crop.width() : crop.height()) / std::max(1.f, b.lineHeight / 0.75f))));
            } else {
                // its lines: the rows (columns, for a column of Chinese) with ink in them
                const int cw = crop.width(), ch = crop.height();
                std::vector<int> lum(size_t(cw) * ch);
                std::vector<int> all;
                all.reserve(lum.size());
                for (int y = 0; y < ch; ++y) {
                    const uchar *row = crop.constScanLine(y);
                    for (int x = 0; x < cw; ++x) {
                        const int l = (row[x * 3] * 299 + row[x * 3 + 1] * 587 + row[x * 3 + 2] * 114) / 1000;
                        lum[size_t(y) * cw + x] = l;
                        all.push_back(l);
                    }
                }
                const int ground = percentile(all, 0.5);
                const bool light = ground >= 128;
                // (only near where the detector marks words: a bubble's edge or a drawing in the
                // box is no line of them)
                std::vector<uint8_t> beside(size_t(cw) * ch, 0);
                int words = 0;
                for (int y = 0; y < ch; ++y)
                    for (int x = 0; x < cw; ++x)
                        if (marked(bx + x, by + y) > 0.3f)
                            beside[size_t(y) * cw + x] = 1, ++words;
                if (words < cw * ch / 40)
                    std::fill(beside.begin(), beside.end(), uint8_t(1));
                else
                    dilate(beside, cw, ch, std::max(2, int(2 / s)));
                const auto ink = [&](int x, int y) {
                    if (!beside[size_t(y) * cw + x])
                        return false;
                    const int l = lum[size_t(y) * cw + x];
                    return light ? l < ground - 70 : l > ground + 70;
                };
                const bool columns = b.vertical;
                const int along = columns ? cw : ch, across = columns ? ch : cw;
                std::vector<int> count(size_t(along), 0);
                for (int y = 0; y < ch; ++y)
                    for (int x = 0; x < cw; ++x)
                        if (ink(x, y))
                            ++count[size_t(columns ? x : y)];
                struct Run { int a0, a1; };
                std::vector<Run> runs;
                const int least = std::max(1, across / 100);
                for (int i = 0; i < along;) {
                    if (count[size_t(i)] < least) {
                        ++i;
                        continue;
                    }
                    int j = i;
                    while (j < along && count[size_t(j)] >= least)
                        ++j;
                    runs.push_back({i, j - 1});
                    i = j;
                }
                // (a dot over an i, a comma: too thin for a line, part of the next or last one)
                std::vector<int> sizes;
                for (const Run &r : runs)
                    sizes.push_back(r.a1 - r.a0 + 1);
                const int typical = sizes.empty() ? 0 : percentile(sizes, 0.75);
                std::vector<Run> lines;
                for (const Run &r : runs) {
                    if (!lines.empty() && (r.a1 - r.a0 + 1 < typical / 3 || lines.back().a1 - lines.back().a0 + 1 < typical / 3)
                        && r.a0 - lines.back().a1 <= std::max(2, typical / 3))
                        lines.back().a1 = r.a1;
                    else
                        lines.push_back(r);
                }
                if (columns)
                    std::reverse(lines.begin(), lines.end());   // (right to left)
                std::string text;
                float heights = 0;
                for (const Run &r : lines) {
                    if (r.a1 - r.a0 + 1 < 4)
                        continue;
                    // its extent the other way
                    int c0 = across, c1 = -1;
                    for (int c = 0; c < across; ++c)
                        for (int t = r.a0; t <= r.a1; ++t)
                            if (columns ? ink(t, c) : ink(c, t)) {
                                c0 = std::min(c0, c), c1 = std::max(c1, c);
                                break;
                            }
                    if (c1 < c0)
                        continue;
                    const int pad = std::max(2, (r.a1 - r.a0 + 1) / 5);
                    const int a0 = std::max(0, r.a0 - pad), a1 = std::min(along - 1, r.a1 + pad);
                    const int k0 = std::max(0, c0 - pad), k1 = std::min(across - 1, c1 + pad);
                    QImage piece = columns ? crop.copy(a0, k0, a1 - a0 + 1, k1 - k0 + 1) : crop.copy(k0, a0, k1 - k0 + 1, a1 - a0 + 1);
                    if (columns)
                        piece = piece.transformed(QTransform().rotate(-90));
                    const std::string t = ppocr(which, piece);
                    if (t.empty())
                        continue;
                    if (!text.empty()) {
                        // (a word broken over two lines: one again)
                        if (which == u"latin" && text.back() == '-' && text.size() > 1 && std::isalpha(uchar(text[text.size() - 2])))
                            text.pop_back();
                        else if (which == u"latin" || which == u"ko")
                            text += " ";
                    }
                    text += t;
                    heights += float(r.a1 - r.a0 + 1);
                    ++b.lines;
                }
                // (no line found in it: the block as one line)
                if (text.empty() && cw >= 8 && ch >= 8) {
                    text = ppocr(which, crop);
                    heights = float(ch);
                    b.lines = 2;
                }
                if (b.lines > 1)
                    b.lineHeight = heights / float(b.lines - 1), --b.lines;
                b.text = text;
            }
        } catch (const Ort::Exception &e) {
            qCWarning(lcLens) << "reading a block:" << e.what();
            m_failedOnGpu = m_failedOnGpu || m_gpu;
        }
        if (b.text.empty())
            continue;
        // (no letter in it, only dots and marks: a sound or a sigh drawn, left as drawn)
        {
            bool any = false;
            for (const QChar c : QString::fromStdString(b.text))
                any = any || (c.isLetterOrNumber() && c != QChar(0x30FC) && c != QChar(0x301C));
            if (!any)
                continue;
        }
        // (letters taller than a bubble's ever are: a title, a logo, a sound drawn big — left as drawn)
        // (against a page's usual height: a strip is short and a webtoon long, their letters are not)
        if (b.lineHeight > 0.05f * std::clamp(float(H), W / 1.42f, W * 1.42f))
            continue;
        // (Latin letters read out of a drawing: mostly not letters, not words)
        if (which == u"latin") {
            const QString t = QString::fromStdString(b.text);
            int letters = 0, others = 0;
            for (const QChar c : t)
                c.isLetter() ? ++letters : c.isSpace() ? 0 : ++others;
            // (three or four letters the detector doubts: a sound drawn, a texture)
            if (letters < 2 || letters < others || (letters < 5 && b.score < 0.5f))
                continue;
        }

        // the text's own pixels, a little grown, inside the block
        const int m = std::max(6, int(0.15f * std::min(b.w, b.h)));
        const int x0 = std::max(0, bx - m), y0 = std::max(0, by - m), x1 = std::min(W, bx1 + m), y1 = std::min(H, by1 + m);
        const int cw = x1 - x0, ch = y1 - y0;
        std::vector<uint8_t> mask(size_t(cw) * ch, 0);
        for (int y = 0; y < ch; ++y)
            for (int x = 0; x < cw; ++x) {
                const int px = x0 + x, py = y0 + y;
                // (a little past the block: the detector's box is often tighter than the letters)
                if (px < bx - m / 2 || px > bx1 + m / 2 || py < by - m / 2 || py > by1 + m / 2)
                    continue;
                const float v = marked(px, py);
                if (v > 0.3f)
                    mask[size_t(y) * cw + x] = 1;
            }
        const int grow = std::max(2, int(std::lround(2.5f / s)));
        // (the detector's mask nearly empty where it found words: the words' own ink in the
        // block instead, against the block's edge)
        {
            int inked = 0;
            for (uint8_t v : mask)
                inked += v;
            if (inked < (bx1 - bx) * (by1 - by) / 40) {
                std::vector<int> er, eg, eb;
                for (int x = bx; x < bx1; ++x)
                    for (int y : {by, by1 - 1}) {
                        const uchar *c = page.constScanLine(y) + x * 3;
                        er.push_back(c[0]), eg.push_back(c[1]), eb.push_back(c[2]);
                    }
                for (int y = by; y < by1; ++y)
                    for (int x : {bx, bx1 - 1}) {
                        const uchar *c = page.constScanLine(y) + x * 3;
                        er.push_back(c[0]), eg.push_back(c[1]), eb.push_back(c[2]);
                    }
                const QRgb edge = qRgb(percentile(er, 0.5), percentile(eg, 0.5), percentile(eb, 0.5));
                for (int y = by; y < by1; ++y) {
                    const uchar *row = page.constScanLine(y);
                    for (int x = bx; x < bx1; ++x) {
                        const uchar *c = row + x * 3;
                        if (std::abs(c[0] - qRed(edge)) + std::abs(c[1] - qGreen(edge)) + std::abs(c[2] - qBlue(edge)) > 90)
                            mask[size_t(y - y0) * cw + (x - x0)] = 1;
                    }
                }
                qCInfo(lcLens) << "a block's mask was nearly empty: its ink instead";
            }
        }
        dilate(mask, cw, ch, grow * 2);
        // the ring around it: flat (a bubble) or not (a drawing)
        std::vector<uint8_t> ring = mask;
        dilate(ring, cw, ch, grow * 3);
        std::vector<int> rr, rg, rb;
        for (int y = 0; y < ch; ++y)
            for (int x = 0; x < cw; ++x)
                if (ring[size_t(y) * cw + x] && !mask[size_t(y) * cw + x]) {
                    const uchar *c = page.constScanLine(y0 + y) + (x0 + x) * 3;
                    rr.push_back(c[0]), rg.push_back(c[1]), rb.push_back(c[2]);
                }
        const auto spread = [&](std::vector<int> &v) { return percentile(v, 0.9) - percentile(v, 0.1); };
        bool flat = rr.size() > 20 && spread(rr) < 28 && spread(rg) < 28 && spread(rb) < 28;
        const QRgb bg = qRgb(percentile(rr, 0.5), percentile(rg, 0.5), percentile(rb, 0.5));
        // (a bubble all the same when a corner of its words comes near the outline)
        if (!flat && rr.size() > 20) {
            size_t same = 0;
            for (size_t i = 0; i < rr.size(); ++i)
                same += std::abs(rr[i] - qRed(bg)) + std::abs(rg[i] - qGreen(bg)) + std::abs(rb[i] - qBlue(bg)) < 42;
            flat = same * 100 >= rr.size() * 78;
        }
        // (words over a drawing the detector is not sure of: most often no words at all, a
        // texture or a glint read as some; left as drawn, unless a sentence is read there)
        if (!flat && b.score < 0.8f) {
            int letters = 0, spaces = 0;
            for (const QChar c : QString::fromStdString(b.text).simplified())
                c.isLetter() ? ++letters : c.isSpace() ? ++spaces : 0;
            // (the Japanese reader makes sentences up out of anything: not asked)
            const bool sentence = which == u"latin" ? letters >= 14 && spaces >= 3 : which != u"ja" && letters >= 8;
            if (b.score < 0.6f || !sentence)
                continue;
        }
        b.bg = bg;
        // in a bubble, everything near the words that is not the bubble's color is the words:
        // what the detector's mask missed of them goes too
        if (flat) {
            const int pad = 2 + int(0.04f * std::min(b.w, b.h));
            std::vector<uint8_t> extra(size_t(cw) * ch, 0);
            bool any = false;
            for (int y = 0; y < ch; ++y) {
                const int py = y0 + y;
                if (py < by - pad || py > by1 + pad)
                    continue;
                const uchar *row = page.constScanLine(py);
                for (int x = 0; x < cw; ++x) {
                    const int px = x0 + x;
                    if (px < bx - pad || px > bx1 + pad || mask[size_t(y) * cw + x])
                        continue;
                    const uchar *c = row + px * 3;
                    if (std::abs(c[0] - qRed(bg)) + std::abs(c[1] - qGreen(bg)) + std::abs(c[2] - qBlue(bg)) > 90)
                        extra[size_t(y) * cw + x] = 1, any = true;
                }
            }
            // (what comes in from the area's edge is the drawing around the bubble: left alone,
            // or its round corners would go square)
            if (any) {
                std::vector<int> edge;
                const int ax0 = std::max(0, bx - pad - x0), ax1 = std::min(cw - 1, bx1 + pad - x0);
                const int ay0 = std::max(0, by - pad - y0), ay1 = std::min(ch - 1, by1 + pad - y0);
                const auto drop = [&](int x, int y) {
                    if (x < ax0 || y < ay0 || x > ax1 || y > ay1 || !extra[size_t(y) * cw + x])
                        return;
                    extra[size_t(y) * cw + x] = 0;
                    edge.push_back(y * cw + x);
                };
                for (int x = ax0; x <= ax1; ++x)
                    drop(x, ay0), drop(x, ay1);
                for (int y = ay0; y <= ay1; ++y)
                    drop(ax0, y), drop(ax1, y);
                while (!edge.empty()) {
                    const int x = edge.back() % cw, y = edge.back() / cw;
                    edge.pop_back();
                    drop(x - 1, y), drop(x + 1, y), drop(x, y - 1), drop(x, y + 1);
                }
                dilate(extra, cw, ch, grow);
                for (size_t i = 0; i < extra.size(); ++i)
                    mask[i] |= extra[i];
            }
        }
        // the letters' color: under the mask, the pixels least like the ground
        {
            std::vector<std::pair<int, QRgb>> px;
            for (int y = 0; y < ch; ++y)
                for (int x = 0; x < cw; ++x)
                    if (mask[size_t(y) * cw + x]) {
                        const uchar *c = page.constScanLine(y0 + y) + (x0 + x) * 3;
                        const int d = std::abs(c[0] - qRed(bg)) + std::abs(c[1] - qGreen(bg)) + std::abs(c[2] - qBlue(bg));
                        px.push_back({d, qRgb(c[0], c[1], c[2])});
                    }
            if (!px.empty()) {
                std::sort(px.begin(), px.end(), [](const auto &a, const auto &c) { return a.first > c.first; });
                const size_t n = std::max<size_t>(1, px.size() / 10);
                std::vector<int> r, g, bl;
                for (size_t i = 0; i < n; ++i)
                    r.push_back(qRed(px[i].second)), g.push_back(qGreen(px[i].second)), bl.push_back(qBlue(px[i].second));
                b.fg = qRgb(percentile(r, 0.5), percentile(g, 0.5), percentile(bl, 0.5));
            }
        }
        // lettered in capitals (most comics are): said to the translator as a sentence, lettered back in capitals
        bool caps = false;
        if (which == u"latin") {
            const QString t = QString::fromStdString(b.text);
            int upper = 0, lower = 0;
            for (const QChar c : t)
                c.isUpper() ? ++upper : c.isLower() ? ++lower : 0;
            caps = upper > 2 * lower;
        }
        if (flat) {
            for (int y = 0; y < ch; ++y) {
                uchar *row = clean.scanLine(y0 + y);
                for (int x = 0; x < cw; ++x)
                    if (mask[size_t(y) * cw + x]) {
                        row[(x0 + x) * 3] = uchar(qRed(bg)), row[(x0 + x) * 3 + 1] = uchar(qGreen(bg)),
                                         row[(x0 + x) * 3 + 2] = uchar(qBlue(bg));
                    }
            }
        } else if (fine) {
            // (the cleaner's, once every block of the page is known: several to a run)
            patches.push_back({x0, y0, cw, ch, std::move(mask)});
        } else {
            // (quick: a plain patch of the color around the words, rounded, over all of them)
            int mx0 = cw, my0 = ch, mx1 = -1, my1 = -1;
            for (int y = 0; y < ch; ++y)
                for (int x = 0; x < cw; ++x)
                    if (mask[size_t(y) * cw + x])
                        mx0 = std::min(mx0, x), my0 = std::min(my0, y), mx1 = std::max(mx1, x), my1 = std::max(my1, y);
            if (mx1 >= mx0) {
                const QRectF area(x0 + mx0, y0 + my0, mx1 - mx0 + 1, my1 - my0 + 1);
                const qreal r = std::min(area.width(), area.height()) * 0.3;
                QPainter painter(&clean);
                painter.setRenderHint(QPainter::Antialiasing);
                painter.setPen(Qt::NoPen);
                painter.setBrush(QColor(bg));
                painter.drawRoundedRect(area, r, r);
            }
            flat = true;
        }
        list.append(QJsonObject{{QStringLiteral("x"), b.x / W}, {QStringLiteral("y"), b.y / H},
                                {QStringLiteral("w"), b.w / W}, {QStringLiteral("h"), b.h / H},
                                {QStringLiteral("text"), QString::fromStdString(b.text)}, {QStringLiteral("score"), double(b.score)},
                                {QStringLiteral("vertical"), b.vertical},
                                {QStringLiteral("fg"), QColor(b.fg).name()}, {QStringLiteral("bg"), QColor(bg).name()},
                                {QStringLiteral("flat"), flat},
                                {QStringLiteral("caps"), caps},
                                {QStringLiteral("lines"), b.lines},
                                {QStringLiteral("lineHeight"), b.lineHeight / H}});
    }
    if (!patches.empty()) {
        QElapsedTimer cleaning;
        cleaning.start();
        if (!cleanPatches(clean, patches) && m_gpu && !m_lamaOnCpu) {
            qCWarning(lcLens) << "the graphics card can't run the cleaner: it goes on the CPU, the rest stays on the card";
            m_lamaOnCpu = true;
            m_lama.reset();
            cleanPatches(clean, patches);
        }
        cleanMs += cleaning.elapsed();
    }
    // (one bubble read twice, alone and inside a block of two: the one alone goes)
    {
        QJsonArray kept;
        const auto norm = [](const QJsonObject &o) {
            return o.value(QStringLiteral("text")).toString().simplified().remove(QLatin1Char('.')).toLower();
        };
        for (int i = 0; i < list.size(); ++i) {
            const QJsonObject a = list.at(i).toObject();
            const QRectF ra(a.value(QStringLiteral("x")).toDouble(), a.value(QStringLiteral("y")).toDouble(),
                            a.value(QStringLiteral("w")).toDouble(), a.value(QStringLiteral("h")).toDouble());
            bool inside = false;
            for (int j = 0; j < list.size() && !inside; ++j) {
                if (i == j)
                    continue;
                const QJsonObject b = list.at(j).toObject();
                const QRectF rb(b.value(QStringLiteral("x")).toDouble(), b.value(QStringLiteral("y")).toDouble(),
                                b.value(QStringLiteral("w")).toDouble(), b.value(QStringLiteral("h")).toDouble());
                const QString ta = norm(a), tb = norm(b);
                inside = ra.intersects(rb) && tb.size() > ta.size() && !ta.isEmpty() && tb.contains(ta);
            }
            if (!inside)
                kept.append(a);
        }
        list = kept;
    }
    // the room each bubble has for its new words: from its words outward, as far as the
    // bubble's own color goes (the old words wiped by now), its outline or the panel's edge
    for (int i = 0; i < list.size(); ++i) {
        QJsonObject o = list.at(i).toObject();
        if (!o.value(QStringLiteral("flat")).toBool())
            continue;
        const QColor bg(o.value(QStringLiteral("bg")).toString());
        int x0 = int(o.value(QStringLiteral("x")).toDouble() * W), y0 = int(o.value(QStringLiteral("y")).toDouble() * H);
        int x1 = x0 + int(std::ceil(o.value(QStringLiteral("w")).toDouble() * W));
        int y1 = y0 + int(std::ceil(o.value(QStringLiteral("h")).toDouble() * H));
        x0 = std::clamp(x0, 0, W - 1), x1 = std::clamp(x1, x0 + 1, W);
        y0 = std::clamp(y0, 0, H - 1), y1 = std::clamp(y1, y0 + 1, H);
        // (how far it may go: a bubble is never much bigger than its words)
        const int longer = std::max(x1 - x0, y1 - y0);
        int lx = std::max(0, x0 - longer), rx = std::min(W, x1 + longer);
        int ty = std::max(0, y0 - (y1 - y0) / 3 - 4), by = std::min(H, y1 + (y1 - y0) / 3 + 4);
        // (nor past half way to other words: two bubbles can share their white)
        for (int j = 0; j < list.size(); ++j) {
            if (j == i)
                continue;
            const QJsonObject n = list.at(j).toObject();
            const int nx0 = int(n.value(QStringLiteral("x")).toDouble() * W), ny0 = int(n.value(QStringLiteral("y")).toDouble() * H);
            const int nx1 = nx0 + int(n.value(QStringLiteral("w")).toDouble() * W), ny1 = ny0 + int(n.value(QStringLiteral("h")).toDouble() * H);
            if (ny0 < by && ny1 > ty) {
                if (nx0 >= x1)
                    rx = std::min(rx, std::max(x1, (x1 + nx0) / 2));
                else if (nx1 <= x0)
                    lx = std::max(lx, std::min(x0, (x0 + nx1) / 2));
            }
            if (nx0 < x1 && nx1 > x0) {
                if (ny0 >= y1)
                    by = std::min(by, std::max(y1, (y1 + ny0) / 2));
                else if (ny1 <= y0)
                    ty = std::max(ty, std::min(y0, (y0 + ny1) / 2));
            }
        }
        const auto isBg = [&](int x, int y) {
            const uchar *c = clean.constScanLine(y) + x * 3;
            return std::abs(c[0] - bg.red()) + std::abs(c[1] - bg.green()) + std::abs(c[2] - bg.blue()) < 48;
        };
        const auto column = [&](int x) {
            int n = 0;
            for (int y = y0; y < y1; ++y)
                n += isBg(x, y);
            return n >= (y1 - y0) * 97 / 100;
        };
        const auto row = [&](int y) {
            int n = 0;
            for (int x = x0; x < x1; ++x)
                n += isBg(x, y);
            return n >= (x1 - x0) * 97 / 100;
        };
        for (bool grew = true; grew;) {
            grew = false;
            if (x0 > lx && column(x0 - 1))
                --x0, grew = true;
            if (x1 < rx && column(x1))
                ++x1, grew = true;
            if (y0 > ty && row(y0 - 1))
                --y0, grew = true;
            if (y1 < by && row(y1))
                ++y1, grew = true;
        }
        o.insert(QStringLiteral("room"), QJsonArray{double(x0) / W, double(y0) / H, double(x1 - x0) / W, double(y1 - y0) / H});
        list.replace(i, o);
    }
    QSaveFile file(out);
    if (!file.open(QIODevice::WriteOnly) || !clean.save(&file, "PNG") || !file.commit()) {
        *error = QStringLiteral("could not write the page");
        return {};
    }
    return QJsonDocument(QJsonObject{{QStringLiteral("width"), W}, {QStringLiteral("height"), H},
                                     {QStringLiteral("device"), m_device},
                                     {QStringLiteral("cleanerOnCpu"), m_lamaOnCpu && m_gpu},
                                     {QStringLiteral("ms"), double(clock.elapsed())},
                                     {QStringLiteral("detectMs"), double(detectMs)},
                                     {QStringLiteral("cleanMs"), double(cleanMs)},
                                     {QStringLiteral("blocks"), list}})
        .toJson(QJsonDocument::Compact);
}

void reply(const QByteArray &header, const QByteArray &body = QByteArray())
{
    fwrite(header.constData(), 1, size_t(header.size()), stdout);
    if (!body.isEmpty())
        fwrite(body.constData(), 1, size_t(body.size()), stdout);
    fflush(stdout);
}

} // namespace

#ifdef Q_OS_MACOS
// "--keep <program> <its arguments>": runs it, and ends it when ARIS goes,
// however ARIS ends (macOS has nothing of the kind of its own)
static int keep(char **argv)
{
    const pid_t aris = getppid();
    pid_t child = 0;
    if (posix_spawn(&child, argv[0], nullptr, nullptr, argv, *_NSGetEnviron()) != 0)
        return 127;
    signal(SIGTERM, SIG_IGN); // (heard below)
    const int queue = kqueue();
    struct kevent watch[3];
    EV_SET(&watch[0], uintptr_t(aris), EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, nullptr);
    EV_SET(&watch[1], uintptr_t(child), EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, nullptr);
    EV_SET(&watch[2], SIGTERM, EVFILT_SIGNAL, EV_ADD, 0, 0, nullptr);
    bool over = queue < 0;
    for (struct kevent &w : watch)
        over = over || kevent(queue, &w, 1, nullptr, 0, nullptr) < 0; // (one gone already)
    struct kevent said;
    while (!over && kevent(queue, nullptr, 0, &said, 1, nullptr) < 0 && errno == EINTR) { }
    kill(child, SIGKILL);
    int status = 0;
    waitpid(child, &status, 0);
    return WIFEXITED(status) ? WEXITSTATUS(status) : 1;
}
#endif

bool Lens::runIfAsked(int argc, char **argv, int *exitCode)
{
#ifdef Q_OS_MACOS
    if (argc >= 3 && strcmp(argv[1], "--keep") == 0) {
        *exitCode = keep(argv + 2);
        return true;
    }
#endif
    if (argc < 3 || strcmp(argv[1], "--lens-worker") != 0)
        return false;
#ifdef Q_OS_WIN
    _setmode(_fileno(stdin), _O_BINARY);
    _setmode(_fileno(stdout), _O_BINARY);
#endif
    QCoreApplication app(argc, argv);
    Worker worker(QString::fromUtf8(argv[2]));
    QString error;
    if (!worker.load(&error)) {
        reply("E " + QUrl::toPercentEncoding(error) + '\n');
        *exitCode = 1;
        return true;
    }
    reply("R\n");
    // a line each: "L <language> <page> <out>", the paths percent-encoded
    std::string line;
    while (std::getline(std::cin, line)) {
        if (!line.empty() && line.back() == '\r')
            line.pop_back();
        const QList<QByteArray> parts = QByteArray::fromStdString(line).split(' ');
        if ((parts.size() != 4 && parts.size() != 5) || parts[0] != "L") {
            reply("E bad%20request\n");
            continue;
        }
        worker.fine = parts.size() == 5 && parts[4] == "fine";
        QByteArray json;
        error.clear();
        // (whatever a page does — a model that will not load, no memory for it — is that page's alone)
        try {
            json = worker.read(QString::fromUtf8(parts[1]), QUrl::fromPercentEncoding(parts[2]),
                               QUrl::fromPercentEncoding(parts[3]), &error);
        } catch (const std::exception &e) {
            error = QString::fromUtf8(e.what());
        }
        if (json.isEmpty() && error.isEmpty())
            error = QStringLiteral("could not read the page");
        if (json.isEmpty())
            reply("E " + QUrl::toPercentEncoding(error) + '\n');
        else
            reply("J " + QByteArray::number(json.size()) + '\n', json);
    }
    *exitCode = 0;
    return true;
}

// ==== in ARIS ===================================================================================
#ifndef LENS_WORKER_ONLY

namespace {
void end(QProcess *proc)
{
#ifdef Q_OS_MACOS
    if (proc->arguments().value(0) == u"--keep") { // (it ends what it keeps)
        proc->terminate();
        return;
    }
#endif
    proc->kill();
}
#ifdef Q_OS_WIN
// what ARIS starts goes with ARIS, however it ends: closed (which is a
// TerminateProcess, no destructor runs), fallen over, or ended by the system
void tieToAris(QProcess *proc)
{
    static const HANDLE job = [] {
        HANDLE j = CreateJobObjectW(nullptr, nullptr);
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = {};
        limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        if (j)
            SetInformationJobObject(j, JobObjectExtendedLimitInformation, &limits, sizeof limits);
        return j;
    }();
    if (HANDLE p = job ? OpenProcess(PROCESS_SET_QUOTA | PROCESS_TERMINATE, FALSE, DWORD(proc->processId())) : nullptr) {
        if (!AssignProcessToJobObject(job, p))
            qCWarning(lcLens) << "not tied to ARIS:" << GetLastError();
        CloseHandle(p);
    }
}
// the translators earlier versions left running (only ARIS's own, by where they are)
void endStrays(const QString &folder)
{
    const HANDLE all = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (all == INVALID_HANDLE_VALUE)
        return;
    PROCESSENTRY32W e = {};
    e.dwSize = sizeof e;
    for (BOOL more = Process32FirstW(all, &e); more; more = Process32NextW(all, &e)) {
        if (QString::fromWCharArray(e.szExeFile).compare(QLatin1String("llama-server.exe"), Qt::CaseInsensitive) != 0)
            continue;
        const HANDLE p = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION | PROCESS_TERMINATE, FALSE, e.th32ProcessID);
        if (!p)
            continue;
        wchar_t path[2048];
        DWORD n = 2048;
        if (QueryFullProcessImageNameW(p, 0, path, &n)
            && QDir::fromNativeSeparators(QString::fromWCharArray(path, int(n))).startsWith(folder + QLatin1Char('/'), Qt::CaseInsensitive)) {
            TerminateProcess(p, 0);
            qCInfo(lcLens) << "a translator left running was ended";
        }
        CloseHandle(p);
    }
    CloseHandle(all);
}
#else
// (macOS: Lens::keepIfAsked goes between ARIS and what it starts)
void tieToAris(QProcess *) {}
void endStrays(const QString &) {}
#endif
} // namespace

Lens::Lens(QObject *parent) : QObject(parent)
{
    m_rest.setSingleShot(true);
    m_rest.setInterval(120000);
    connect(&m_rest, &QTimer::timeout, this, &Lens::stopIdle);
    // (a page takes seconds, a minute on a slow processor the first time)
    m_silent.setSingleShot(true);
    m_silent.setInterval(150000);
    connect(&m_silent, &QTimer::timeout, this, [this] {
        if (!m_busy || !m_worker)
            return;
        qCWarning(lcLens) << "a page's reader says nothing: started again";
        if (!m_current.again) {
            m_current.again = true;
            m_queue.prepend(m_current);
            m_busy = false;
        }
        m_worker->kill();   // (its end goes on with the others)
    });
    const QString folder = QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + QStringLiteral("/lens");
    if (QFileInfo::exists(folder))
        endStrays(folder);
    connect(this, &Lens::pageReady, this, &Lens::aheadSoon);
    connect(this, &Lens::translationReady, this, &Lens::aheadSoon);
    m_state = kits().contains(QStringLiteral("lens")) ? QStringLiteral("ready") : QStringLiteral("absent");
}

QStringList Lens::kits() const
{
    QStringList out;
    const QString base = root();
    for (const auto &[name, bit] : {std::pair{"lens", int(KitLens)}, std::pair{"fast", int(KitFast)}, std::pair{"careful", int(KitCareful)}}) {
        bool all = true, any = false;
        for (const Part &p : kParts) {
            if (!(p.kits & bit))
                continue;
            any = true;
            if (!have(p, base) || p.size == 0) {
                all = false;
                break;
            }
        }
        if (any && all)
            out << QLatin1String(name);
    }
    return out;
}

int Lens::megabytes(const QStringList &kits) const
{
    const int mask = maskOf(kits);
    const QString base = root();
    qint64 total = 0;
    for (const Part &p : kParts)
        if ((p.kits & mask) && !have(p, base))
            total += downloadBytes(p);
    return int((total + 512 * 1024) / (1024 * 1024));
}

namespace {
// a reading or a translation that failed, a while ago: asked for again, it is tried again
// (a translator of the user's that was not running, a worker stopped half way)
QVariantMap failure(const QVariant &error)
{
    return {{QStringLiteral("state"), QStringLiteral("failed")}, {QStringLiteral("error"), error},
            {QStringLiteral("at"), QDateTime::currentMSecsSinceEpoch()}};
}
bool staleFailure(const QVariantMap &result)
{
    return result.value(QStringLiteral("state")).toString() == u"failed"
           && QDateTime::currentMSecsSinceEpoch() - result.value(QStringLiteral("at")).toLongLong() > 10000;
}

QSettings &store()
{
    static QSettings s(QSettings::IniFormat, QSettings::UserScope, QStringLiteral("ARIS"), QStringLiteral("ARIS"));
    return s;
}
}

QString Lens::serverUrl() const
{
    return store().value(QStringLiteral("translate/serverUrl")).toString();
}

void Lens::setServerUrl(const QString &url)
{
    if (url.trimmed() == serverUrl())
        return;
    store().setValue(QStringLiteral("translate/serverUrl"), url.trimmed());
    emit serverChanged();
}

QString Lens::serverModel() const
{
    return store().value(QStringLiteral("translate/serverModel")).toString();
}

void Lens::setServerModel(const QString &model)
{
    if (model.trimmed() == serverModel())
        return;
    store().setValue(QStringLiteral("translate/serverModel"), model.trimmed());
    emit serverChanged();
}

Lens::~Lens()
{
    if (m_cancel)
        m_cancel->store(true);
    if (m_llm) {
        m_llm->disconnect(this);
        end(m_llm);
        m_llm->waitForFinished(2000);
    }
    if (m_worker) {
        m_worker->disconnect(this);
        m_worker->kill();
        m_worker->waitForFinished(2000);
    }
}

QString Lens::root() const
{
    return QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + QStringLiteral("/lens/")
           + QLatin1String(kVersion);
}

QString Lens::cacheDir() const
{
    return QStandardPaths::writableLocation(QStandardPaths::CacheLocation) + QStringLiteral("/lens");
}

int Lens::downloadMegabytes() const
{
    return megabytes({QStringLiteral("lens")});
}

void Lens::setState(const QString &state, const QString &error)
{
    m_state = state;
    m_error = error;
    emit changed();
}

void Lens::install(const QStringList &kits)
{
    if (m_state == QLatin1String("installing"))
        return;
    QStringList wanted = kits;
    // (a translator reads the pages first)
    if (!this->kits().contains(QStringLiteral("lens")) && !wanted.contains(QStringLiteral("lens")))
        wanted.prepend(QStringLiteral("lens"));
    const int mask = maskOf(wanted);
    if (!mask)
        return;
    m_installing = wanted;
    m_progress = 0;
    emit progressChanged();
    setState(QStringLiteral("installing"));
    m_cancel = std::make_shared<std::atomic<bool>>(false);
    const QString base = root();
    QPointer<Lens> self(this);
    auto cancel = m_cancel;
    std::thread([self, cancel, base, mask] {
        QString error;
        const bool ok = installInto(base, mask, cancel, &error, [self](double progress) {
            QMetaObject::invokeMethod(QCoreApplication::instance(), [self, progress] {
                if (self && self->m_state == QLatin1String("installing")) {
                    self->m_progress = progress;
                    emit self->progressChanged();
                }
            }, Qt::QueuedConnection);
        });
        if (cancel->load())
            return;
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, ok, error] {
            if (!self)
                return;
            self->m_installing.clear();
            if (ok) {
                self->m_progress = 1;
                emit self->progressChanged();
                qCInfo(lcLens) << "local reading:" << self->kits();
                self->setState(QStringLiteral("ready"));
                self->pump();
                self->translatePump();
            } else {
                qCWarning(lcLens) << "local reading:" << error;
                self->setState(self->kits().contains(QStringLiteral("lens")) && error.isEmpty() ? QStringLiteral("ready")
                                                                                                 : QStringLiteral("failed"),
                               error);
            }
        }, Qt::QueuedConnection);
    }).detach();
}

void Lens::cancel()
{
    if (m_state != QLatin1String("installing"))
        return;
    if (m_cancel)
        m_cancel->store(true);
    m_installing.clear();
    setState(kits().contains(QStringLiteral("lens")) ? QStringLiteral("ready") : QStringLiteral("absent"));
}

void Lens::remove(const QString &kit)
{
    cancel();
    // (what waited is not started again while its files go)
    dropAhead();
    m_queue.clear();
    m_wordsQueue.clear();
    if (m_llm) {
        end(m_llm);
        m_llm->waitForFinished(3000);
    }
    if (kit.isEmpty() || kit == u"lens") {
        if (m_worker) {
            m_worker->kill();
            m_worker->waitForFinished(3000);
        }
        QDir(QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + QStringLiteral("/lens")).removeRecursively();
        QDir(cacheDir()).removeRecursively();
        m_done.clear();
        m_translated.clear();
        setState(QStringLiteral("absent"));
        return;
    }
    // one translator: its files, not those the other one still uses
    const int gone = maskOf({kit});
    int keep = KitLens;
    for (const QString &k : kits())
        if (k != kit)
            keep |= maskOf({k});
    for (const Part &p : kParts)
        if ((p.kits & gone) && !(p.kits & keep)) {
            const QString file = root() + QLatin1Char('/') + QLatin1String(p.file);
            if (isArchive(p))
                QDir(QFileInfo(file).absolutePath()).removeRecursively();
            else
                QFile::remove(file);
        }
    // (the older server, with the last translator)
    if (!(keep & (KitFast | KitCareful)))
        QFile::remove(root() + QLatin1String(kOldServer));
    emit changed();
}

static double bytesIn(const QString &dir)
{
    double total = 0;
    QDirIterator it(dir, QDir::Files | QDir::Hidden, QDirIterator::Subdirectories);
    while (it.hasNext()) {
        it.next();
        total += double(it.fileInfo().size());
    }
    return total;
}

double Lens::diskBytes(const QString &kit) const
{
    if (kit.isEmpty())
        return bytesIn(QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + QStringLiteral("/lens"));
    const int mask = maskOf({kit});
    double total = 0;
    for (const Part &p : kParts)
        if ((p.kits & mask) && isArchive(p))
            total += bytesIn(QFileInfo(root() + QLatin1Char('/') + QLatin1String(p.file)).absolutePath());
        else if (p.kits & mask)
            total += double(QFileInfo(root() + QLatin1Char('/') + QLatin1String(p.file)).size());
    return total;
}

double Lens::cacheBytes() const
{
    return bytesIn(cacheDir());
}

void Lens::clearCache()
{
    dropAhead();
    m_queue.clear();
    m_wordsQueue.clear();
    if (m_llm) {
        end(m_llm);
        m_llm->waitForFinished(3000);
    }
    if (m_worker) {
        m_worker->kill();
        m_worker->waitForFinished(3000);
    }
    QDir(cacheDir()).removeRecursively();
    m_done.clear();
    m_translated.clear();
    emit changed();
}

bool Lens::fineCleaning() const
{
    return store().value(QStringLiteral("translate/fineCleaning"), false).toBool();
}

void Lens::setFineCleaning(bool on)
{
    if (on == fineCleaning())
        return;
    store().setValue(QStringLiteral("translate/fineCleaning"), on);
    // (pages read again the new way when next shown)
    m_done.clear();
    emit changed();
}

bool Lens::enabled() const
{
    return store().value(QStringLiteral("translate/enabled"), true).toBool();
}

void Lens::setEnabled(bool on)
{
    if (on == enabled())
        return;
    store().setValue(QStringLiteral("translate/enabled"), on);
    dropAhead();
    if (!on) {
        // (nothing of it left running: the reader and the translator stop)
        cancel();
        m_queue.clear();
        if (m_llm) {
            end(m_llm);
            m_llm->waitForFinished(3000);
        }
        if (m_worker) {
            m_worker->kill();
            m_worker->waitForFinished(3000);
        }
    }
    // (what was stopped half way is read again when it is on)
    m_wordsQueue.clear();
    m_done.clear();
    m_translated.clear();
    emit changed();
}

// (its own thread) every part not there yet downloaded, checked and put in
// place; the ones already there (an earlier try) kept
bool Lens::installInto(const QString &base, int mask, const std::shared_ptr<std::atomic<bool>> &cancel,
                       QString *error, const std::function<void(double)> &progress)
{
    if (!QDir().mkpath(base)) {
        *error = tr("Could not write to %1").arg(QDir::toNativeSeparators(base));
        return false;
    }
    double total = 0;
    for (const Part &p : kParts)
        if ((p.kits & mask) && !have(p, base))
            total += double(downloadBytes(p));
    total = std::max(1.0, total);
    qint64 done = 0;
    for (const Part &part : kParts) {
        if (!(part.kits & mask))
            continue;
        const QString target = base + QLatin1Char('/') + QLatin1String(part.file);
        if (have(part, base))
            continue;
        if (part.size == 0) {
            *error = tr("This part is not available yet");
            return false;
        }
        QDir().mkpath(QFileInfo(target).absolutePath());
        const QString partial = target + QStringLiteral(".part");
        QFile out(partial);
        if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            *error = tr("Could not write to %1").arg(QDir::toNativeSeparators(base));
            return false;
        }
        QCryptographicHash sha(QCryptographicHash::Sha256);
        qint64 received = 0;
        int lastPermille = -1;
        QString fetchError;
        QStringList headers;
        if (part.from >= 0)
            headers << QStringLiteral("Range: bytes=%1-%2").arg(part.from).arg(part.to);
        const int status = Http::fetch(QString::fromLatin1(part.url), headers, [&](const char *data, qint64 n, qint64) {
            if (out.write(data, n) != n)
                return false;
            if (part.from < 0)
                sha.addData(QByteArrayView(data, n));
            received += n;
            const int permille = int(double(done + received) * 1000 / total);
            if (permille != lastPermille) {
                lastPermille = permille;
                progress(std::min(0.99, permille / 1000.0));
            }
            return !cancel->load();
        }, &fetchError, 60000);
        out.close();
        if (cancel->load()) {
            QFile::remove(partial);
            return false;
        }
        if (status != 200 && status != 206) {
            QFile::remove(partial);
            *error = tr("The download failed: %1").arg(status ? QStringLiteral("HTTP %1").arg(status) : fetchError);
            return false;
        }
        if (part.from >= 0) {
            // (a file inside a zip: its local header, then its deflated bytes)
            Cbz::Entry entry;
            entry.method = 8;
            entry.compressed = part.compressed;
            entry.size = quint32(part.size);
            entry.offset = 0;
            QString zipError;
            const QByteArray bytes = Cbz::read(partial, entry, &zipError, part.size + 1);
            QFile::remove(partial);
            if (QCryptographicHash::hash(bytes, QCryptographicHash::Sha256).toHex() != QByteArray(part.sha256)) {
                *error = tr("A downloaded file is not the one expected");
                return false;
            }
            QSaveFile file(target);
            if (!file.open(QIODevice::WriteOnly) || file.write(bytes) != bytes.size() || !file.commit()) {
                *error = tr("Could not write to %1").arg(QDir::toNativeSeparators(base));
                return false;
            }
        } else {
            // (only exactly the file meant)
            if (received != part.size || sha.result().toHex() != QByteArray(part.sha256)) {
                QFile::remove(partial);
                *error = tr("A downloaded file is not the one expected");
                return false;
            }
            QFile::remove(target);
            if (!QFile::rename(partial, target)) {
                *error = tr("Could not write to %1").arg(QDir::toNativeSeparators(base));
                return false;
            }
            if (isArchive(part)) {
                QProcess tar;
                tar.start(QStringLiteral("/usr/bin/tar"), {QStringLiteral("-xzf"), target, QStringLiteral("--strip-components"), QStringLiteral("1"),
                                                           QStringLiteral("-C"), QFileInfo(target).absolutePath(),
                                                           QStringLiteral("*/llama-server"), QStringLiteral("*/lib*"), QStringLiteral("*/LICENSE")});
                const bool ok = tar.waitForFinished(120000) && tar.exitStatus() == QProcess::NormalExit && tar.exitCode() == 0;
                QFile::remove(target);
                QFile mark(unpackedMark(part, base));
                if (!ok || !mark.open(QIODevice::WriteOnly)) {
                    *error = tr("Could not write to %1").arg(QDir::toNativeSeparators(base));
                    return false;
                }
            }
        }
        done += downloadBytes(part);
    }
    return true;
}

QVariantMap Lens::page(const QString &source, const QString &language)
{
    return readPage(source, language, false);
}

QVariantMap Lens::readPage(const QString &source, const QString &language, bool ahead)
{
    if (!enabled())
        return {{QStringLiteral("state"), QStringLiteral("failed")}, {QStringLiteral("error"), tr("Translating comics is off in Settings.")}};
    const QString key = source + QLatin1Char('|') + language;
    const auto it = m_done.constFind(key);
    if (it != m_done.constEnd()) {
        if (!staleFailure(*it))
            return *it;
        m_done.remove(key);
    }
    if (!ready())
        return {{QStringLiteral("state"), QStringLiteral("failed")}, {QStringLiteral("error"), QStringLiteral("absent")}};
    for (int i = 0; i < m_queue.size(); ++i)
        if (m_queue.at(i).source == source && m_queue.at(i).language == language) {
            // (it was only for later, and now it is looked at)
            if (!ahead && m_queue.at(i).ahead) {
                Job j = m_queue.takeAt(i);
                j.ahead = false;
                m_queue.insert(std::find_if(m_queue.cbegin(), m_queue.cend(), [](const Job &o) { return o.ahead; }) - m_queue.cbegin(), j);
            }
            return {{QStringLiteral("state"), QStringLiteral("working")}};
        }
    if ((m_busy && m_current.source == source && m_current.language == language) || m_reading.contains(key))
        return {{QStringLiteral("state"), QStringLiteral("working")}};
    Reader::Source src;
    if (!Reader::source(QString(source).remove(QStringLiteral("image://arispage/")).section(QLatin1Char('?'), 0, 0), &src))
        return {{QStringLiteral("state"), QStringLiteral("failed")}, {QStringLiteral("error"), QStringLiteral("no such page")}};
    // its bytes (off the GUI thread): what it is decides where its reading is kept
    m_reading.insert(key);
    const QString cache = cacheDir();
    QPointer<Lens> self(this);
    const bool fine = fineCleaning();
    QThreadPool::globalInstance()->start([self, src, source, language, key, cache, fine, ahead] {
        QByteArray data;
        QString error;
        if (src.kind == Reader::Source::File) {
            QFile f(src.path);
            if (f.open(QIODevice::ReadOnly))
                data = f.read(64 * 1024 * 1024);
        } else if (src.kind == Reader::Source::Zip) {
            Cbz::Entry e;
            e.name = src.entry;
            e.method = quint16(src.method);
            e.compressed = src.compressed;
            e.size = src.size;
            e.offset = src.offset;
            data = Cbz::read(src.path, e, &error);
        } else {
            QFile f(Reader::pageCacheFile(src.url));
            if (f.open(QIODevice::ReadOnly))
                data = f.readAll();
        }
        Job job;
        job.source = source;
        job.language = language;
        job.ahead = ahead;
        const bool web = src.kind == Reader::Source::Web;
        if (!data.isEmpty()) {
            QDir().mkpath(cache + QStringLiteral("/in"));
            job.hash = hashOf(data);
            job.input = cache + QStringLiteral("/in/") + job.hash;
            // (".6": how it reads them now; an older reading is read again)
            // ("f": the drawings under the words put back by the cleaner)
            const QString how = fine ? QStringLiteral(".7f.") : QStringLiteral(".6.");
            job.cleanPath = cache + QLatin1Char('/') + job.hash + how + QStringLiteral("png");
            job.jsonPath = cache + QLatin1Char('/') + job.hash + how + language + QStringLiteral(".json");
            if (!QFile::exists(job.jsonPath) || !QFile::exists(job.cleanPath)) {
                // (WebP the worker cannot read: decoded here, as the viewer does, and handed over as PNG)
                QByteArray bytes = data;
                if (data.size() > 12 && data.startsWith("RIFF") && data.mid(8, 4) == "WEBP") {
                    const QImage image = decodeAddonImage(data, QSize());
                    QBuffer png(&bytes);
                    bytes.clear();
                    png.open(QIODevice::WriteOnly);
                    if (image.isNull() || !image.save(&png, "PNG"))
                        bytes.clear();
                }
                QSaveFile in(job.input);
                if (!bytes.isEmpty() && in.open(QIODevice::WriteOnly)) {
                    in.write(bytes);
                    in.commit();
                }
            }
        }
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, job, key, web] {
            if (!self)
                return;
            self->m_reading.remove(key);
            if (job.hash.isEmpty()) {
                // (not on disk yet: asked again once it is shown. A file's that
                // cannot be read, or one asked for ahead, has no other time)
                if (!web || job.ahead) {
                    self->m_done.insert(key, failure(QStringLiteral("no such page")));
                    emit self->pageReady(job.source, job.language);
                    self->translatePump();
                }
                return;
            }
            QFile json(job.jsonPath);
            if (QFile::exists(job.cleanPath) && json.open(QIODevice::ReadOnly)) {
                QVariantMap result = QJsonDocument::fromJson(json.readAll()).object().toVariantMap();
                result.insert(QStringLiteral("state"), QStringLiteral("done"));
                result.insert(QStringLiteral("clean"), QUrl::fromLocalFile(job.cleanPath).toString());
                self->m_done.insert(key, result);
                emit self->pageReady(job.source, job.language);
                self->translatePump();
                return;
            }
            // (those in sight before those for later)
            self->m_queue.insert(job.ahead ? self->m_queue.size()
                                           : std::find_if(self->m_queue.cbegin(), self->m_queue.cend(), [](const Job &o) { return o.ahead; })
                                                 - self->m_queue.cbegin(), job);
            self->pump();
        }, Qt::QueuedConnection);
    });
    return {{QStringLiteral("state"), QStringLiteral("working")}};
}

void Lens::clearQueue()
{
    m_queue.clear();
}

void Lens::startWorker()
{
    m_worker = new QProcess(this);
    m_buffer.clear();
    // (it ends by itself with ARIS: what it reads from closes)
    m_worker->setProgram(QCoreApplication::applicationFilePath());
    m_worker->setArguments({QStringLiteral("--lens-worker"), root()});
    m_worker->setProcessChannelMode(QProcess::SeparateChannels);
    connect(m_worker, &QProcess::readyReadStandardOutput, this, &Lens::onOutput);
    // (what it says goes into ARIS's own log: what to look at when a page reads wrong)
    connect(m_worker, &QProcess::readyReadStandardError, this, [this] {
        if (!m_worker)
            return;
        for (const QByteArray &line : m_worker->readAllStandardError().split('\n'))
            if (!line.trimmed().isEmpty())
                qCWarning(lcLens).noquote() << "reader:" << QString::fromUtf8(line.trimmed()).left(400);
    });
    connect(m_worker, &QProcess::finished, this, [this] {
        // (it fell over: what it was reading fails, the next one starts it again)
        QProcess *gone = m_worker;
        m_worker = nullptr;
        gone->deleteLater();
        if (m_busy) {
            qCWarning(lcLens) << "the worker stopped:" << gone->readAllStandardError().right(400);
            finish(failure(QStringLiteral("stopped")));
        } else {
            pump();
        }
    });
    connect(m_worker, &QProcess::started, m_worker, [proc = m_worker] { tieToAris(proc); });
    m_worker->start();
}

void Lens::pump()
{
    if (m_busy || m_queue.isEmpty() || !ready())
        return;
    m_current = m_queue.takeFirst();
    m_busy = true;
    if (!m_worker)
        startWorker();
    const QByteArray line = "L " + m_current.language.toUtf8() + ' ' + QUrl::toPercentEncoding(m_current.input) + ' '
                            + QUrl::toPercentEncoding(m_current.cleanPath) + (m_current.cleanPath.contains(QStringLiteral(".7f.")) ? " fine" : "") + '\n';
    m_worker->write(line);
    m_silent.start();
}

void Lens::onOutput()
{
    m_buffer += m_worker->readAllStandardOutput();
    while (true) {
        const qsizetype nl = m_buffer.indexOf('\n');
        if (nl < 0)
            return;
        const QByteArray head = m_buffer.left(nl);
        if (head == "R") {
            m_buffer.remove(0, nl + 1);
            continue;
        }
        if (head.startsWith("E ")) {
            m_buffer.remove(0, nl + 1);
            const QString error = QUrl::fromPercentEncoding(head.mid(2));
            qCWarning(lcLens) << "reading a page:" << error;
            if (m_busy)
                finish(failure(error));
            continue;
        }
        if (head.startsWith("J ")) {
            const qsizetype size = head.mid(2).toLongLong();
            if (m_buffer.size() < nl + 1 + size)
                return;
            const QByteArray json = m_buffer.mid(nl + 1, size);
            m_buffer.remove(0, nl + 1 + size);
            QSaveFile out(m_current.jsonPath);
            if (out.open(QIODevice::WriteOnly)) {
                out.write(json);
                out.commit();
            }
            QFile::remove(m_current.input);
            QVariantMap result = QJsonDocument::fromJson(json).object().toVariantMap();
            const QString device = result.value(QStringLiteral("device")).toString();
            qCInfo(lcLens).noquote() << QStringLiteral("read a page on %1 in %2 ms (finding %3 ms, the cleaner%4 %5 ms): %6 blocks")
                                            .arg(device).arg(result.value(QStringLiteral("ms")).toInt())
                                            .arg(result.value(QStringLiteral("detectMs")).toInt())
                                            .arg(result.value(QStringLiteral("cleanerOnCpu")).toBool() ? QStringLiteral(" on the CPU") : QString())
                                            .arg(result.value(QStringLiteral("cleanMs")).toInt())
                                            .arg(result.value(QStringLiteral("blocks")).toList().size());
            if (device != m_device) {
                m_device = device;
                emit changed();
            }
            result.insert(QStringLiteral("state"), QStringLiteral("done"));
            result.insert(QStringLiteral("clean"), QUrl::fromLocalFile(m_current.cleanPath).toString());
            finish(result);
            continue;
        }
        m_buffer.remove(0, nl + 1);
    }
}

void Lens::finish(const QVariantMap &result)
{
    const Job job = m_current;
    m_silent.stop();
    m_busy = false;
    m_done.insert(job.source + QLatin1Char('|') + job.language, result);
    emit pageReady(job.source, job.language);
    pump();
    translatePump();
    restIdle();
}
// ---- translating -------------------------------------------------------------------------------

namespace {
// a port on this computer nothing listens on
int freePort()
{
#ifdef Q_OS_WIN
    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) == 0) {
        SOCKET sock = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
        if (sock != INVALID_SOCKET) {
            sockaddr_in addr{};
            addr.sin_family = AF_INET;
            addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
            addr.sin_port = 0;
            int len = sizeof(addr);
            int port = 0;
            if (bind(sock, reinterpret_cast<sockaddr *>(&addr), sizeof(addr)) == 0
                && getsockname(sock, reinterpret_cast<sockaddr *>(&addr), &len) == 0)
                port = ntohs(addr.sin_port);
            closesocket(sock);
            WSACleanup();
            if (port > 0)
                return port;
        } else {
            WSACleanup();
        }
    }
#else
    const int sock = socket(AF_INET, SOCK_STREAM, 0);
    if (sock >= 0) {
        sockaddr_in addr{};
        addr.sin_family = AF_INET;
        addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
        socklen_t len = sizeof addr;
        const bool ok = bind(sock, reinterpret_cast<sockaddr *>(&addr), sizeof addr) == 0
                        && getsockname(sock, reinterpret_cast<sockaddr *>(&addr), &len) == 0;
        const int port = ok ? ntohs(addr.sin_port) : 0;
        close(sock);
        if (port > 0)
            return port;
    }
#endif
    return 20000 + int(QRandomGenerator::global()->bounded(20000));
}

// the request for one line, in the translators' own words (Hy-MT2's prompt)
// names said by the reader, as "Carrot, キャロット = Carrot": what each is here and what it is there
using Names = QList<QPair<QString, QString>>;
Names namesOf(const QString &said)
{
    Names out;
    static const QRegularExpression between(QStringLiteral("[,;\\n、，]"));
    for (const QString &one : said.split(between, Qt::SkipEmptyParts)) {
        const QString a = one.section(QLatin1Char('='), 0, 0).trimmed();
        const QString b = one.contains(QLatin1Char('=')) ? one.section(QLatin1Char('='), 1).trimmed() : a;
        if (!a.isEmpty() && !b.isEmpty())
            out.append({a, b});
    }
    std::sort(out.begin(), out.end(), [](const auto &a, const auto &b) { return a.first.size() > b.first.size(); });
    return out;
}

// where a name is in a text: a word of its own in Latin letters, anywhere in the others
QRegularExpression nameIn(const QString &name)
{
    const bool latin = !name.isEmpty() && name.at(0).unicode() < 0x250 && name.back().unicode() < 0x250;
    const QString e = QRegularExpression::escape(name);
    return QRegularExpression(latin ? QStringLiteral("(?<![\\p{L}\\d])") + e + QStringLiteral("(?![\\p{L}\\d])") : e,
                              QRegularExpression::CaseInsensitiveOption | QRegularExpression::UseUnicodePropertiesOption);
}

QByteArray chatBody(const QString &text, const QString &from, const QString &to, const QString &model, const Names &names)
{
    // (the names in it, given with their translation: the form these translators were taught)
    QString told;
    for (const auto &[a, b] : names)
        if (text.contains(nameIn(a)))
            told += a + QStringLiteral(" 翻译成 ") + b + QLatin1Char('\n');
    if (!told.isEmpty())
        told = QStringLiteral("参考下面的翻译：\n") + told + QLatin1Char('\n');
    const QString prompt = told
                           + ((!told.isEmpty() || to.startsWith(u"zh") || from.startsWith(u"zh"))
                                  ? QStringLiteral("将以下文本翻译为%1，注意只需要输出翻译后的结果，不要额外解释：\n\n%2")
                                        .arg(languageName(to), text)
                                  : QStringLiteral("Translate the following segment into %1, without additional explanation.\n\n%2")
                                        .arg(languageName(to), text));
    QJsonObject body{{QStringLiteral("messages"), QJsonArray{QJsonObject{{QStringLiteral("role"), QStringLiteral("user")},
                                                                          {QStringLiteral("content"), prompt}}}},
                     {QStringLiteral("temperature"), 0.0},
                     {QStringLiteral("max_tokens"), 400},
                     {QStringLiteral("stream"), false},
                     // (Qwen3.5 thinks first unless told not to)
                     {QStringLiteral("chat_template_kwargs"), QJsonObject{{QStringLiteral("enable_thinking"), false}}}};
    if (!model.isEmpty())
        body.insert(QStringLiteral("model"), model);
    return QJsonDocument(body).toJson(QJsonDocument::Compact);
}
} // namespace

QStringList Lens::namesSeen(const QStringList &sources, const QString &language) const
{
    // words with a capital in the middle of a sentence. (German has every noun so; the
    // others written without capitals say nothing of it)
    static const QStringList with{QStringLiteral("en"), QStringLiteral("es"), QStringLiteral("fr"), QStringLiteral("it"), QStringLiteral("pt")};
    if (!with.contains(language))
        return {};
    static const QRegularExpression word(QStringLiteral("[\\p{L}][\\p{L}'’-]*"));
    QHash<QString, int> seen;
    QSet<QString> plain;
    for (const QString &source : sources) {
        const auto it = m_done.constFind(source + QLatin1Char('|') + language);
        if (it == m_done.constEnd())
            continue;
        for (const QVariant &b : it->value(QStringLiteral("blocks")).toList()) {
            const QVariantMap m = b.toMap();
            if (m.value(QStringLiteral("caps")).toBool())
                continue;
            const QString text = m.value(QStringLiteral("text")).toString();
            for (auto w = word.globalMatch(text); w.hasNext();) {
                const QRegularExpressionMatch match = w.next();
                QString said = match.captured();
                if (said.endsWith(QStringLiteral("'s")) || said.endsWith(QStringLiteral("’s")))
                    said.chop(2);
                if (said.size() < 3 || said.contains(QLatin1Char('\'')) || said.contains(QChar(0x2019)))
                    continue;
                if (said.at(0).isLower()) {
                    plain.insert(said);
                    continue;
                }
                if (said == said.toUpper())
                    continue;
                int before = int(match.capturedStart()) - 1;
                while (before >= 0 && text.at(before).isSpace())
                    --before;
                if (before >= 0 && (text.at(before).isLetterOrNumber() || text.at(before) == u','))
                    ++seen[said];
            }
        }
    }
    QStringList out;
    for (auto it = seen.cbegin(); it != seen.cend(); ++it)
        if (!plain.contains(it.key().toLower()))
            out << it.key();
    std::sort(out.begin(), out.end(), [&](const QString &a, const QString &b) { return seen[a] != seen[b] ? seen[a] > seen[b] : a < b; });
    return out.mid(0, 6);
}

QVariantMap Lens::translation(const QString &source, const QString &from, const QString &to, const QString &engine,
                              const QString &names)
{
    return corrected(wordsOf(source, from, to, engine, names, false), source, from, to);
}

QVariantMap Lens::wordsOf(const QString &source, const QString &from, const QString &to, const QString &engine,
                          const QString &names, bool ahead)
{
    if (!enabled())
        return {{QStringLiteral("state"), QStringLiteral("failed")}, {QStringLiteral("error"), tr("Translating comics is off in Settings.")}};
    const QString key = source + QLatin1Char('|') + from + QLatin1Char('|') + to + QLatin1Char('|') + engine + QLatin1Char('|') + names;
    const auto it = m_translated.constFind(key);
    if (it != m_translated.constEnd()) {
        if (!staleFailure(*it))
            return *it;
        m_translated.remove(key);
    }
    if (engine == u"server" ? serverUrl().isEmpty() : !kits().contains(engine))
        return {{QStringLiteral("state"), QStringLiteral("failed")}, {QStringLiteral("error"), QStringLiteral("absent")}};
    if (m_translating && m_words.key == key)
        return {{QStringLiteral("state"), QStringLiteral("working")}};
    const auto later = [](const Words &o) { return o.ahead; };
    for (int i = 0; i < m_wordsQueue.size(); ++i)
        if (m_wordsQueue.at(i).key == key) {
            if (!ahead && m_wordsQueue.at(i).ahead) {
                Words w = m_wordsQueue.takeAt(i);
                w.ahead = false;
                m_wordsQueue.insert(std::find_if(m_wordsQueue.cbegin(), m_wordsQueue.cend(), later) - m_wordsQueue.cbegin(), w);
                readPage(source, from, false);
            }
            return {{QStringLiteral("state"), QStringLiteral("working")}};
        }
    // (the same page with other names, or another translator: the one asked for before is no use now.
    // Not those of a chapter translated ahead: they are another's)
    if (!ahead) {
        const auto stale = [&](const Words &o) { return !o.ahead && o.source == source && o.from == from && o.to == to; };
        m_wordsQueue.removeIf(stale);
        if (m_translating && stale(m_words)) {
            ++m_wordsSerial;   // (its answer, when it comes, is dropped)
            m_translating = false;
        }
    }
    Words w;
    w.source = source;
    w.from = from;
    w.to = to;
    w.engine = engine;
    w.names = names;
    w.key = key;
    w.ahead = ahead;
    m_wordsQueue.insert(ahead ? m_wordsQueue.size() : std::find_if(m_wordsQueue.cbegin(), m_wordsQueue.cend(), later) - m_wordsQueue.cbegin(), w);
    translatePump();
    return {{QStringLiteral("state"), QStringLiteral("working")}};
}

void Lens::translatePump()
{
    // (while one is being said, those said before are given all the same)
    for (int i = 0; i < m_wordsQueue.size(); ++i) {
        Words w = m_wordsQueue.at(i);
        const QVariantMap read = readPage(w.source, w.from, w.ahead);
        const QString state = read.value(QStringLiteral("state")).toString();
        if (state == u"working")
            continue;   // (its pageReady brings it back here)
        m_wordsQueue.removeAt(i);
        if (state != u"done") {
            m_translated.insert(w.key, failure(read.value(QStringLiteral("error"))));
            emit translationReady(w.source, w.to);
            --i;
            continue;
        }
        const QString clean = QUrl(read.value(QStringLiteral("clean")).toString()).toLocalFile();
        const QString model = w.engine == u"server" ? serverModel() : w.engine;
        w.file = clean.left(clean.size() - 4) + QLatin1Char('.') + w.from + QLatin1Char('-') + w.to + QLatin1Char('.')
                 + QString::fromLatin1(QCryptographicHash::hash((w.names.isEmpty() ? model : model + QLatin1Char('|') + w.names).toUtf8(), QCryptographicHash::Sha1).toHex().left(8))
                 + QStringLiteral(".json");
        QFile cached(w.file);
        if (cached.open(QIODevice::ReadOnly)) {
            const QJsonArray texts = QJsonDocument::fromJson(cached.readAll()).array();
            m_translated.insert(w.key, {{QStringLiteral("state"), QStringLiteral("done")}, {QStringLiteral("texts"), texts.toVariantList()}});
            emit translationReady(w.source, w.to);
            --i;
            continue;
        }
        if (m_translating) {
            m_wordsQueue.insert(i, w);
            continue;
        }
        for (const QVariant &b : read.value(QStringLiteral("blocks")).toList()) {
            const QVariantMap m = b.toMap();
            QString t = m.value(QStringLiteral("text")).toString();
            if (m.value(QStringLiteral("caps")).toBool()) {
                // ("IT WAS KINDA FUN TOO." → "It was kinda fun too.": translators read capitals as shouting, or names)
                t = t.toLower();
                bool start = true;
                for (QChar &c : t) {
                    if (start && c.isLetter()) {
                        c = c.toUpper();
                        start = false;
                    } else if (c == u'.' || c == u'!' || c == u'?') {
                        start = true;
                    }
                }
                t.replace(QStringLiteral(" i "), QStringLiteral(" I ")).replace(QStringLiteral(" i'"), QStringLiteral(" I'"));
                for (const auto &name : namesOf(w.names))
                    t.replace(nameIn(name.first), name.first);
            }
            w.texts << t;
        }
        m_words = w;
        m_out.clear();
        m_translating = true;
        ++m_wordsSerial;
        ensureServer(w.engine, [this](const QString &base, const QString &error) {
            if (!error.isEmpty()) {
                finishWords(error);
                return;
            }
            Q_UNUSED(base)
            translateNext();
        });
        return;
    }
}

void Lens::ensureServer(const QString &engine, const std::function<void(const QString &, const QString &)> &then)
{
    if (engine == u"server") {
        QString url = serverUrl();
        while (url.endsWith(QLatin1Char('/')))
            url.chop(1);
        if (!url.contains(QStringLiteral("://")))
            url.prepend(QStringLiteral("http://"));
        if (!url.endsWith(QStringLiteral("/v1")))
            url += QStringLiteral("/v1");
        m_llmBase = url;
        then(url, QString());
        return;
    }
    if (m_llm && m_llmEngine == engine && m_llm->state() == QProcess::Running && !m_llmBase.isEmpty()) {
        then(m_llmBase, QString());
        return;
    }
    if (m_llm) {
        m_llm->disconnect(this);
        end(m_llm);
        m_llm->waitForFinished(3000);
        m_llm->deleteLater();
        m_llm = nullptr;
    }
    QString model;
    for (const Part &p : kParts)
        if (p.kits == (engine == u"fast" ? KitFast : KitCareful))
            model = root() + QLatin1Char('/') + QLatin1String(p.file);
    const int port = freePort();
    m_llmEngine = engine;
    m_llmBase.clear();
    m_llm = new QProcess(this);
    m_llm->setProgram(oldServer(root()) ? root() + QLatin1String(kOldServer) : root() + QLatin1Char('/') + QLatin1String(kServer));
    // (a key of its own each time: a web page open in the browser could ask it otherwise)
    m_llmKey = QUuid::createUuid().toString(QUuid::Id128);
    // (all its layers on the graphics card when there is one; Vulkan picks it)
    m_llm->setArguments({QStringLiteral("-m"), model, QStringLiteral("--host"), QStringLiteral("127.0.0.1"),
                         QStringLiteral("--port"), QString::number(port), QStringLiteral("-ngl"), QStringLiteral("99"),
                         QStringLiteral("-c"), QStringLiteral("4096"), QStringLiteral("--no-webui"),
                         QStringLiteral("--jinja"), QStringLiteral("--api-key"), m_llmKey});
#ifdef Q_OS_MACOS
    m_llm->setArguments(QStringList{QStringLiteral("--keep"), m_llm->program()} + m_llm->arguments());
    m_llm->setProgram(QCoreApplication::applicationFilePath());
#endif
    m_llm->setProcessChannelMode(QProcess::MergedChannels);
    QPointer<QProcess> proc(m_llm);
    connect(m_llm, &QProcess::finished, this, [this, proc] {
        if (proc != m_llm)
            return;
        qCWarning(lcLens) << "the translator stopped:" << m_llm->readAll().right(600);
        m_llmBase.clear();
        if (m_translating)
            finishWords(QStringLiteral("stopped"));
    });
    // (not there, or not allowed to run: said, not waited for)
    connect(m_llm, &QProcess::errorOccurred, this, [this, proc, then](QProcess::ProcessError what) {
        if (proc != m_llm || what != QProcess::FailedToStart)
            return;
        qCWarning(lcLens) << "the translator did not start:" << m_llm->errorString();
        m_llmBase.clear();
        then(QString(), QStringLiteral("the translator did not start"));
    });
    connect(m_llm, &QProcess::started, m_llm, [proc = m_llm] { tieToAris(proc); });
    m_llm->start();
    // ready once it answers /health
    const QString base = QStringLiteral("http://127.0.0.1:%1").arg(port);
    auto tries = std::make_shared<int>(0);
    auto check = std::make_shared<std::function<void()>>();
    *check = [this, proc, base, tries, check, then] {
        if (!proc || proc != m_llm || proc->state() != QProcess::Running)
            return;
        Http::get(base + QStringLiteral("/health"), {}, this, [this, proc, base, tries, check, then](int status, const QByteArray &, const QString &) {
            if (!proc || proc != m_llm)
                return;
            if (status == 200) {
                m_llmBase = base + QStringLiteral("/v1");
                then(m_llmBase, QString());
                return;
            }
            if (++*tries > 240) {
                then(QString(), QStringLiteral("the translator did not start"));
                return;
            }
            QTimer::singleShot(500, this, *check);
        }, 4096, 3000);
    };
    QTimer::singleShot(400, this, *check);
}

void Lens::translateNext()
{
    const int i = int(m_out.size());
    if (i >= m_words.texts.size()) {
        finishWords(QString());
        return;
    }
    const QString text = m_words.texts.at(i).trimmed();
    if (text.isEmpty()) {
        m_out << QString();
        translateNext();
        return;
    }
    // (only names in it, called out: nothing to translate)
    const Names names = namesOf(m_words.names);
    {
        QString left = text, same = text;
        for (const auto &[a, b] : names) {
            left.remove(nameIn(a));
            same.replace(nameIn(a), b);
        }
        if (left != text && std::none_of(left.cbegin(), left.cend(), [](QChar c) { return c.isLetterOrNumber(); })) {
            m_out << same;
            translateNext();
            return;
        }
    }
    const QString model = m_words.engine == u"server" ? serverModel() : QString();
    const int serial = m_wordsSerial;
    Http::send("POST", m_llmBase + QStringLiteral("/chat/completions"), m_words.engine == u"server" ? QStringList{QStringLiteral("Content-Type: application/json")}
                                           : QStringList{QStringLiteral("Content-Type: application/json"), QStringLiteral("Authorization: Bearer ") + m_llmKey},
               chatBody(text, m_words.from, m_words.to, model, names), this,
               [this, serial](int status, const QByteArray &body, const QString &error) {
        // (an answer that comes after its words were given up is not for the ones being said now)
        if (!m_translating || serial != m_wordsSerial)
            return;
        if (status != 200) {
            finishWords(status ? QStringLiteral("HTTP %1: %2").arg(status).arg(QString::fromUtf8(body.left(200))) : error);
            return;
        }
        QString out = QJsonDocument::fromJson(body).object().value(QStringLiteral("choices")).toArray().at(0).toObject()
                          .value(QStringLiteral("message")).toObject().value(QStringLiteral("content")).toString();
        // (a thinking model's thoughts, if it had them anyway)
        const qsizetype think = out.lastIndexOf(QStringLiteral("</think>"));
        if (think >= 0)
            out = out.mid(think + 8);
        m_out << out.trimmed();
        translateNext();
    }, 1024 * 1024, 120000);
}

void Lens::finishWords(const QString &error)
{
    const Words w = m_words;
    m_translating = false;
    if (error.isEmpty()) {
        QSaveFile f(w.file);
        if (f.open(QIODevice::WriteOnly)) {
            f.write(QJsonDocument(QJsonArray::fromStringList(m_out)).toJson(QJsonDocument::Compact));
            f.commit();
        }
        m_translated.insert(w.key, {{QStringLiteral("state"), QStringLiteral("done")}, {QStringLiteral("texts"), m_out}});
    } else {
        qCWarning(lcLens) << "translating:" << error;
        m_translated.insert(w.key, failure(error));
    }
    emit translationReady(w.source, w.to);
    translatePump();
    restIdle();
}

// ---- a chapter ahead of its reading -----------------------------------------------------------
// Two of its pages at a time (one is read while the other is translated), so a
// page looked at waits for one at most.

QVariantList Lens::ahead() const
{
    QVariantList out;
    for (const Ahead &a : m_ahead)
        out.append(QVariantMap{{QStringLiteral("key"), a.key}, {QStringLiteral("title"), a.title},
                               {QStringLiteral("total"), a.sources.size()}, {QStringLiteral("done"), a.done},
                               {QStringLiteral("failed"), a.failed}, {QStringLiteral("state"), a.state},
                               {QStringLiteral("error"), a.error}});
    return out;
}

void Lens::translateAhead(const QString &key, const QString &title, const QStringList &sources, const QString &from,
                          const QString &to, const QString &engine, const QString &names)
{
    if (!enabled() || !ready() || key.isEmpty() || sources.isEmpty())
        return;
    for (const Ahead &a : std::as_const(m_ahead))
        if (a.key == key && (a.state == u"waiting" || a.state == u"working"))
            return;
    m_ahead.removeIf([&](const Ahead &a) { return a.key == key; });
    // (of those done, the last few)
    while (m_ahead.size() > 8 && m_ahead.first().state != u"waiting" && m_ahead.first().state != u"working")
        m_ahead.removeFirst();
    Ahead a;
    a.key = key;
    a.title = title;
    a.sources = sources;
    a.from = from;
    a.to = to;
    a.engine = engine;
    a.names = names;
    m_ahead.append(a);
    emit aheadChanged();
    aheadSoon();
}

void Lens::stopAhead(const QString &key)
{
    // (what it has done stays done; the page it was at is finished, for whoever opens it)
    if (m_ahead.removeIf([&](const Ahead &a) { return a.key == key; }) == 0)
        return;
    m_wordsQueue.removeIf([](const Words &w) { return w.ahead; });
    m_queue.removeIf([](const Job &j) { return j.ahead; });
    for (Ahead &a : m_ahead)   // (another's, taken with them: asked for again)
        a.state = a.state == u"working" ? QStringLiteral("waiting") : a.state;
    emit aheadChanged();
    aheadSoon();
    restIdle();
}

void Lens::dropAhead()
{
    if (m_ahead.isEmpty())
        return;
    m_ahead.clear();
    emit aheadChanged();
}

bool Lens::aheadGoing() const
{
    return std::any_of(m_ahead.cbegin(), m_ahead.cend(), [](const Ahead &a) { return a.state == u"waiting" || a.state == u"working"; });
}

// (once, after what is being done now: the signals that call for it come in the middle of it)
void Lens::aheadSoon()
{
    if (m_aheadAsked || !aheadGoing())
        return;
    m_aheadAsked = true;
    QMetaObject::invokeMethod(this, [this] { m_aheadAsked = false; aheadStep(); }, Qt::QueuedConnection);
}

void Lens::aheadOver(Ahead &a, const QString &error)
{
    a.state = error.isEmpty() ? QStringLiteral("done") : QStringLiteral("failed");
    a.error = error;
    a.flying.clear();
    a.coming.clear();
    const QString key = a.key, title = a.title;
    qCInfo(lcLens).noquote() << "a chapter ahead:" << a.done << "pages," << a.failed << "not" << error;
    emit aheadChanged();
    emit aheadFinished(key, title, error);
    aheadSoon();
    restIdle();
}

void Lens::aheadStep()
{
    const auto at = std::find_if(m_ahead.begin(), m_ahead.end(), [](const Ahead &a) { return a.state == u"waiting" || a.state == u"working"; });
    if (at == m_ahead.end())
        return;
    Ahead &a = *at;
    const int before = a.done + a.failed;
    const bool starting = a.state == u"waiting";
    a.state = QStringLiteral("working");
    // how the ones asked for are doing: {true} when it is over
    const auto settle = [&](const QVariantMap &r) {
        const QString state = r.value(QStringLiteral("state")).toString();
        if (state == u"working")
            return false;
        if (state == u"done") {
            ++a.done;
            a.inRow = 0;
        } else {
            ++a.failed;
            ++a.inRow;
            a.error = r.value(QStringLiteral("error")).toString();
        }
        return true;
    };
    for (const QString &source : a.flying.values())
        if (settle(wordsOf(source, a.from, a.to, a.engine, a.names, true)))
            a.flying.remove(source);
    while (a.inRow < 3 && a.flying.size() + a.coming.size() < 2 && a.next < a.sources.size()) {
        const QString source = a.sources.at(a.next++);
        Reader::Source src;
        if (!Reader::source(QString(source).remove(QStringLiteral("image://arispage/")).section(QLatin1Char('?'), 0, 0), &src)) {
            ++a.failed;
            continue;
        }
        if (src.kind == Reader::Source::Web && !QFileInfo::exists(Reader::pageCacheFile(src.url))) {
            // (it has not been seen: fetched first, as the pages next to the one read are)
            a.coming.insert(source);
            const QString key = a.key;
            Http::get(src.url, src.headers, this, [this, key, source, url = src.url](int status, const QByteArray &body, const QString &) {
                const bool kept = status == 200 && Reader::storePage(url, body);
                for (Ahead &b : m_ahead) {
                    if (b.key != key || !b.coming.remove(source))
                        continue;
                    if (kept) {
                        b.flying.insert(source);
                    } else {
                        ++b.failed;
                        ++b.inRow;
                        b.error = tr("its pages did not come");
                        emit aheadChanged();
                    }
                }
                aheadSoon();
            }, 64 * 1024 * 1024, 30000, Http::Lane::Pictures);
            continue;
        }
        if (!settle(wordsOf(source, a.from, a.to, a.engine, a.names, true)))
            a.flying.insert(source);
    }
    // (one after another failed: something is wrong with all of them)
    if (a.inRow >= 3) {
        aheadOver(a, a.error.isEmpty() ? QStringLiteral("?") : a.error);
        return;
    }
    if (a.flying.isEmpty() && a.coming.isEmpty() && a.next >= a.sources.size()) {
        aheadOver(a, a.done == 0 ? (a.error.isEmpty() ? QStringLiteral("?") : a.error) : QString());
        return;
    }
    if (starting || a.done + a.failed != before)
        emit aheadChanged();
}

// ---- put right by hand ------------------------------------------------------------------------
// Beside the user's other things, not with the pages read: those are cleared.
// One file a page and language, {"<bubble>": {"read": what it said, "said": theirs}}.

namespace {
QString fixesFile(const QString &key)
{
    return QStandardPaths::writableLocation(QStandardPaths::AppDataLocation) + QStringLiteral("/reading-words/") + key + QStringLiteral(".json");
}
}

QString Lens::fixesKey(const QString &source, const QString &from, const QString &to) const
{
    const auto it = m_done.constFind(source + QLatin1Char('|') + from);
    if (it == m_done.constEnd())
        return {};
    // (its wiped page's name begins with the hash of its bytes)
    const QString hash = QFileInfo(QUrl(it->value(QStringLiteral("clean")).toString()).toLocalFile()).fileName().section(QLatin1Char('.'), 0, 0);
    return hash.isEmpty() ? QString() : hash + QLatin1Char('.') + from + QLatin1Char('-') + to;
}

QJsonObject &Lens::fixes(const QString &key)
{
    const auto it = m_fixes.find(key);
    if (it != m_fixes.end())
        return *it;
    QFile f(fixesFile(key));
    return *m_fixes.insert(key, f.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(f.read(1024 * 1024)).object() : QJsonObject());
}

QVariantMap Lens::corrected(const QVariantMap &words, const QString &source, const QString &from, const QString &to)
{
    if (words.value(QStringLiteral("state")).toString() != u"done")
        return words;
    const QString key = fixesKey(source, from, to);
    if (key.isEmpty() || fixes(key).isEmpty())
        return words;
    const QJsonObject all = fixes(key);
    const QVariantList blocks = m_done.value(source + QLatin1Char('|') + from).value(QStringLiteral("blocks")).toList();
    const auto read = [&](int i) { return i >= 0 && i < blocks.size() ? blocks.at(i).toMap().value(QStringLiteral("text")).toString() : QString(); };
    QVariantMap out = words;
    QVariantList texts = words.value(QStringLiteral("texts")).toList(), which;
    while (texts.size() < blocks.size())
        texts.append(QString());
    for (auto it = all.begin(); it != all.end(); ++it) {
        const QJsonObject one = it->toObject();
        const QString was = one.value(QStringLiteral("read")).toString();
        // (the page read again another way: its bubble by what it said)
        int i = it.key().toInt();
        if (read(i) != was) {
            i = -1;
            for (int k = 0; k < blocks.size() && i < 0; ++k)
                if (read(k) == was)
                    i = k;
        }
        if (i < 0)
            continue;
        texts[i] = one.value(QStringLiteral("said")).toString();
        which.append(i);
    }
    out.insert(QStringLiteral("texts"), texts);
    out.insert(QStringLiteral("corrected"), which);
    return out;
}

void Lens::saveFixes(const QString &key, const QString &source, const QString &to)
{
    const QString path = fixesFile(key);
    if (fixes(key).isEmpty()) {
        QFile::remove(path);
    } else {
        QDir().mkpath(QFileInfo(path).absolutePath());
        QSaveFile f(path);
        if (f.open(QIODevice::WriteOnly)) {
            f.write(QJsonDocument(fixes(key)).toJson(QJsonDocument::Compact));
            f.commit();
        }
    }
    emit translationReady(source, to);
}

void Lens::correct(const QString &source, const QString &from, const QString &to, int index, const QString &said)
{
    const QString key = fixesKey(source, from, to);
    const QVariantList blocks = m_done.value(source + QLatin1Char('|') + from).value(QStringLiteral("blocks")).toList();
    if (key.isEmpty() || index < 0 || index >= blocks.size())
        return;
    fixes(key).insert(QString::number(index), QJsonObject{{QStringLiteral("read"), blocks.at(index).toMap().value(QStringLiteral("text")).toString()},
                                                          {QStringLiteral("said"), said.trimmed().left(1000)}});
    saveFixes(key, source, to);
}

void Lens::uncorrect(const QString &source, const QString &from, const QString &to, int index)
{
    const QString key = fixesKey(source, from, to);
    if (key.isEmpty())
        return;
    const QString read = m_done.value(source + QLatin1Char('|') + from).value(QStringLiteral("blocks")).toList().value(index).toMap()
                             .value(QStringLiteral("text")).toString();
    QJsonObject &all = fixes(key);
    const auto was = [&](const QString &k) { return all.value(k).toObject().value(QStringLiteral("read")).toString(); };
    const QString own = QString::number(index);
    if (was(own) == read) {
        all.remove(own);
    } else {
        // (kept under the number it had when the page was read another way)
        for (const QString &k : all.keys())
            if (was(k) == read) {
                all.remove(k);
                break;
            }
    }
    saveFixes(key, source, to);
}

void Lens::restIdle()
{
    if (m_busy || m_translating || !m_queue.isEmpty() || !m_wordsQueue.isEmpty() || aheadGoing())
        m_rest.stop();
    else
        m_rest.start();
}

void Lens::stopIdle()
{
    if (m_busy || m_translating || !m_queue.isEmpty() || !m_wordsQueue.isEmpty() || aheadGoing())
        return;
    for (QProcess **which : {&m_llm, &m_worker}) {
        QProcess *proc = *which;
        if (!proc)
            continue;
        *which = nullptr;
        proc->disconnect(this);
        connect(proc, &QProcess::finished, proc, &QObject::deleteLater);
        proc->state() == QProcess::NotRunning ? proc->deleteLater() : end(proc);
        qCInfo(lcLens) << "nothing to translate: put away";
    }
    m_llmBase.clear();
}

#endif // LENS_WORKER_ONLY
