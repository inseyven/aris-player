// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "motionruntime.h"
#include "http.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QLoggingCategory>
#include <QPointer>
#include <QProcess>
#include <QStandardPaths>

#include <thread>

#ifdef Q_OS_WIN
#include <windows.h>
#endif

Q_LOGGING_CATEGORY(lcMotion, "visiv.motion")

namespace {
// what it is made of: where it comes from, its SHA-256 and size, and what is
// done with it. A new version: a new folder (kVersion), the old one left
// for remove() or simply unused.
constexpr auto kVersion = "py3.13.17-vs81-rife-r9mod33";
constexpr auto kModel = "rife-v4.25-lite_ensembleFalse";
constexpr auto kModelCommit = "c3ec6aabc07c8fa37a4f58d7fed9e2ad1fc1b13f";

enum class Kind { Python, VapourSynth, Runtime, Plugin, ModelParam, ModelBin };

struct Part
{
    Kind kind;
    const char *url;
    const char *sha256;
    qint64 size;
};

const Part kParts[] = {
    {Kind::Python, "https://www.python.org/ftp/python/3.13.17/python-3.13.17-embed-amd64.zip",
     "9e35319bffedab8b36ad44d8f377cb4f1733bcec257a0b6d04d94f01486ddb38", 11441267},
    {Kind::VapourSynth,
     "https://files.pythonhosted.org/packages/6c/c1/d1448dd3a34ac2d3f439496167b3ffe14d6c0b7f9647d468c2292a06e4c2/"
     "vapoursynth-81-cp312-abi3-win_amd64.whl",
     "8de011b9d372ca1593ccbe6ea164c5d093ef44905a69597fa3d8099d38ce381c", 23726629},
    {Kind::Runtime,
     "https://files.pythonhosted.org/packages/c2/6e/7ba5696e9d8c1bcb01352f06e441497c308e84f75aba598400646ab31ca7/"
     "msvc_runtime-14.51.36231-cp313-cp313-win_amd64.whl",
     "f3c3ac4f733a774f6ae209567e533bfde6f72dc1c10977733bfe09ce01e5b624", 2052033},
    {Kind::Plugin,
     "https://github.com/styler00dollar/VapourSynth-RIFE-ncnn-Vulkan/releases/download/r9_mod_v33/librife_windows_x86-64.dll",
     "36a25b471be88e6f915320c818022dc8657dd9beac22a8c3158bd7f4260cc410", 5244416},
    {Kind::ModelParam, nullptr, "f750ec6723f05a800c8fb07ac0bf3537e741b6ff7fe61b3894e407bd10373a63", 35830},
    {Kind::ModelBin, nullptr, "350a15e464bea5ad378e06c0fb43996e90a0d35653d5a6ef6bc980d832538fb7", 11276252},
};
constexpr int kPartCount = int(sizeof(kParts) / sizeof(kParts[0]));

QString partUrl(const Part &part)
{
    if (part.url)
        return QString::fromLatin1(part.url);
    return QStringLiteral("https://raw.githubusercontent.com/styler00dollar/VapourSynth-RIFE-ncnn-Vulkan/%1/models/%2/%3")
        .arg(QLatin1String(kModelCommit), QLatin1String(kModel),
             part.kind == Kind::ModelParam ? QStringLiteral("flownet.param") : QStringLiteral("flownet.bin"));
}

qint64 totalBytes()
{
    qint64 total = 0;
    for (const Part &part : kParts)
        total += part.size;
    return total;
}

// mpv's filter options: a value said with its length, so ':' and '=' in it
// (a path) are its own
QString exact(const QString &value)
{
    return QStringLiteral("%%1%%2").arg(value.toUtf8().size()).arg(value);
}
}

#ifdef Q_OS_WIN
// the graphics cards Vulkan sees (RIFE runs on one of them); vulkan-1.dll is
// already in the process, mpv's. Without any, RIFE is not tried at all.
static int vulkanDevices()
{
    struct ApplicationInfo
    {
        int sType = 0; // VK_STRUCTURE_TYPE_APPLICATION_INFO
        const void *pNext = nullptr;
        const char *pApplicationName = "ARIS";
        quint32 applicationVersion = 0;
        const char *pEngineName = nullptr;
        quint32 engineVersion = 0;
        quint32 apiVersion = (1u << 22) | (1u << 12); // 1.1
    };
    struct InstanceCreateInfo
    {
        int sType = 1; // VK_STRUCTURE_TYPE_INSTANCE_CREATE_INFO
        const void *pNext = nullptr;
        quint32 flags = 0;
        const ApplicationInfo *pApplicationInfo = nullptr;
        quint32 enabledLayerCount = 0;
        const char *const *ppEnabledLayerNames = nullptr;
        quint32 enabledExtensionCount = 0;
        const char *const *ppEnabledExtensionNames = nullptr;
    };
    using CreateInstance = qint32(__stdcall *)(const InstanceCreateInfo *, const void *, void **);
    using EnumerateDevices = qint32(__stdcall *)(void *, quint32 *, void **);
    using DestroyInstance = void(__stdcall *)(void *, const void *);
    HMODULE vulkan = GetModuleHandleW(L"vulkan-1.dll");
    if (!vulkan)
        vulkan = LoadLibraryW(L"vulkan-1.dll");
    if (!vulkan)
        return 0;
    const auto create = reinterpret_cast<CreateInstance>(reinterpret_cast<void *>(GetProcAddress(vulkan, "vkCreateInstance")));
    const auto enumerate = reinterpret_cast<EnumerateDevices>(reinterpret_cast<void *>(GetProcAddress(vulkan, "vkEnumeratePhysicalDevices")));
    const auto destroy = reinterpret_cast<DestroyInstance>(reinterpret_cast<void *>(GetProcAddress(vulkan, "vkDestroyInstance")));
    if (!create || !enumerate || !destroy)
        return 0;
    const ApplicationInfo app;
    InstanceCreateInfo info;
    info.pApplicationInfo = &app;
    void *instance = nullptr;
    if (create(&info, nullptr, &instance) != 0 || !instance)
        return 0;
    quint32 count = 0;
    if (enumerate(instance, &count, nullptr) != 0)
        count = 0;
    destroy(instance, nullptr);
    return int(count);
}
#endif


MotionRuntime::MotionRuntime(QObject *parent)
    : QObject(parent)
{
    m_state = QStringLiteral("absent");
#ifdef Q_OS_WIN
    if (QFile::exists(root() + QStringLiteral("/ready")))
        m_state = QStringLiteral("ready");
#endif
}

MotionRuntime::~MotionRuntime()
{
    cancel();
}

bool MotionRuntime::supported() const
{
#ifdef Q_OS_WIN
    return true;
#else
    return false;
#endif
}

int MotionRuntime::downloadMegabytes() const
{
    return int((totalBytes() + 512 * 1024) / (1024 * 1024));
}

QString MotionRuntime::root() const
{
    return QStandardPaths::writableLocation(QStandardPaths::AppLocalDataLocation) + QStringLiteral("/motion/")
           + QLatin1String(kVersion);
}

void MotionRuntime::setState(const QString &state, const QString &error)
{
    m_state = state;
    m_error = error;
    emit changed();
}

void MotionRuntime::setNote(const QString &note)
{
    if (m_note == note)
        return;
    m_note = note;
    emit noteChanged();
}

void MotionRuntime::install()
{
    if (!supported() || m_state == QLatin1String("installing") || m_state == QLatin1String("ready"))
        return;
    const QString base = root();
    m_cancel = std::make_shared<std::atomic<bool>>(false);
    m_progress = 0;
    emit progressChanged();
    setState(QStringLiteral("installing"));
    qCInfo(lcMotion) << "smooth motion (RIFE): downloading into" << base;
    QPointer<MotionRuntime> self(this);
    auto cancel = m_cancel;
    std::thread([self, cancel, base] {
        QString error;
        const bool ok = installInto(base, cancel, &error, [self](double progress) {
            QMetaObject::invokeMethod(QCoreApplication::instance(), [self, progress] {
                if (self && self->m_state == QLatin1String("installing")) {
                    self->m_progress = progress;
                    emit self->progressChanged();
                }
            }, Qt::QueuedConnection);
        });
        if (!ok)
            QDir(base).removeRecursively();
        if (cancel->load())
            return;
        QMetaObject::invokeMethod(QCoreApplication::instance(), [self, ok, error] {
            if (!self)
                return;
            if (ok) {
                self->m_progress = 1;
                emit self->progressChanged();
                qCInfo(lcMotion) << "smooth motion (RIFE): ready";
                self->setState(QStringLiteral("ready"));
            } else {
                qCWarning(lcMotion) << "smooth motion (RIFE):" << error;
                self->setState(QStringLiteral("failed"), error);
            }
        }, Qt::QueuedConnection);
    }).detach();
}

void MotionRuntime::cancel()
{
    if (m_state != QLatin1String("installing"))
        return;
    if (m_cancel)
        m_cancel->store(true);
    setState(QStringLiteral("absent"));
}

void MotionRuntime::remove()
{
    cancel();
    QDir(root()).removeRecursively();
    setState(QStringLiteral("absent"));
}

namespace {
// Windows' own tar (bsdtar, which opens zip files too), without a console
bool tar(const QStringList &args)
{
    QProcess process;
    const QString exe = qEnvironmentVariable("SystemRoot", QStringLiteral("C:\\Windows")) + QStringLiteral("\\System32\\tar.exe");
    process.start(exe, args);
    if (!process.waitForFinished(180000) || process.exitStatus() != QProcess::NormalExit || process.exitCode() != 0) {
        qCWarning(lcMotion) << "smooth motion (RIFE): tar" << args << "failed:" << process.readAllStandardError();
        return false;
    }
    return true;
}
}

// (its own thread) every part downloaded, checked and laid out
bool MotionRuntime::installInto(const QString &base, const std::shared_ptr<std::atomic<bool>> &cancel, QString *error,
                                const std::function<void(double)> &progress)
{
    QDir(base).removeRecursively();
    const QString downloads = base + QStringLiteral("/downloads/");
    if (!QDir().mkpath(downloads)) {
        *error = tr("Could not write to %1").arg(QDir::toNativeSeparators(base));
        return false;
    }
    const double total = double(totalBytes());
    qint64 done = 0;
    for (int i = 0; i < kPartCount; ++i) {
        const Part &part = kParts[i];
        QFile out(downloads + QString::number(i));
        if (!out.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            *error = tr("Could not write to %1").arg(QDir::toNativeSeparators(base));
            return false;
        }
        QCryptographicHash sha(QCryptographicHash::Sha256);
        qint64 received = 0;
        int lastPermille = -1;
        QString fetchError;
        const int status = Http::fetch(partUrl(part), {}, [&](const char *data, qint64 n, qint64) {
            if (out.write(data, n) != n)
                return false;
            sha.addData(QByteArrayView(data, n));
            received += n;
            const int permille = int((done + received) * 1000 / total);
            if (permille != lastPermille) {
                lastPermille = permille;
                progress(std::min(0.98, permille / 1000.0));
            }
            return !cancel->load();
        }, &fetchError, 60000);
        out.close();
        if (cancel->load())
            return false;
        if (status != 200) {
            *error = tr("The download failed: %1").arg(status ? QStringLiteral("HTTP %1").arg(status) : fetchError);
            return false;
        }
        // (only exactly the file meant)
        if (received != part.size || sha.result().toHex() != QByteArray(part.sha256)) {
            *error = tr("A downloaded file is not the one expected");
            return false;
        }
        done += part.size;
    }
    if (!unpack(base)) {
        *error = tr("Could not unpack the files");
        return false;
    }
    QDir(downloads).removeRecursively();
    QFile ready(base + QStringLiteral("/ready"));
    return ready.open(QIODevice::WriteOnly);
}

// laid out as pip would (Python, then its site-packages): VapourSynth's
// VSScript finds Python from where it is itself
bool MotionRuntime::unpack(const QString &base)
{
    const QString downloads = base + QStringLiteral("/downloads/");
    const QString sitePackages = base + QStringLiteral("/Lib/site-packages");
    const QString plugins = sitePackages + QStringLiteral("/vapoursynth/plugins");
    const QString model = base + QStringLiteral("/models/") + QLatin1String(kModel);
    const QString runtime = base + QStringLiteral("/downloads/runtime");
    QDir().mkpath(sitePackages);
    QDir().mkpath(model);
    QDir().mkpath(runtime);
    for (int i = 0; i < kPartCount; ++i) {
        const QString file = QDir::toNativeSeparators(downloads + QString::number(i));
        switch (kParts[i].kind) {
        case Kind::Python:
            if (!tar({QStringLiteral("-xf"), file, QStringLiteral("-C"), QDir::toNativeSeparators(base)}))
                return false;
            break;
        case Kind::VapourSynth:
            // (its debug symbols left out: 80 MB)
            if (!tar({QStringLiteral("-xf"), file, QStringLiteral("--exclude"), QStringLiteral("*.pdb"),
                      QStringLiteral("-C"), QDir::toNativeSeparators(sitePackages)}))
                return false;
            break;
        case Kind::Runtime: {
            if (!tar({QStringLiteral("-xf"), file, QStringLiteral("-C"), QDir::toNativeSeparators(runtime)}))
                return false;
            // its DLLs beside Python's (on the PATH of the app when it runs)
            QDirIterator it(runtime, {QStringLiteral("*.dll")}, QDir::Files, QDirIterator::Subdirectories);
            while (it.hasNext()) {
                const QString dll = it.next();
                const QString to = base + QLatin1Char('/') + QFileInfo(dll).fileName();
                if (!QFile::exists(to) && !QFile::copy(dll, to))
                    return false;
            }
            break;
        }
        case Kind::Plugin:
            QDir().mkpath(plugins);
            if (!QFile::copy(downloads + QString::number(i), plugins + QStringLiteral("/librife.dll")))
                return false;
            break;
        case Kind::ModelParam:
            if (!QFile::copy(downloads + QString::number(i), model + QStringLiteral("/flownet.param")))
                return false;
            break;
        case Kind::ModelBin:
            if (!QFile::copy(downloads + QString::number(i), model + QStringLiteral("/flownet.bin")))
                return false;
            break;
        }
    }
    // Python's search path: its own zip, its folder, site-packages
    QDir dir(base);
    const QStringList pth = dir.entryList({QStringLiteral("python*._pth")}, QDir::Files);
    if (pth.isEmpty())
        return false;
    QFile paths(base + QLatin1Char('/') + pth.first());
    const QString zip = QString(pth.first()).replace(QStringLiteral("._pth"), QStringLiteral(".zip"));
    if (!paths.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    paths.write(QStringLiteral("%1\n.\nLib\\site-packages\n").arg(zip).toUtf8());
    paths.close();
    return QFile::exists(sitePackages + QStringLiteral("/vapoursynth/vsscript.dll"));
}

QString MotionRuntime::filter(const QString &matrix, const QString &range, int num, int den, bool uhd)
{
    if (!ready())
        return QString();
    const QString base = root();
    // the script, as this version of ARIS has it
    const QString script = base + QStringLiteral("/motion.vpy");
    QFile source(QStringLiteral(":/motion/motion.vpy"));
    if (source.open(QIODevice::ReadOnly)) {
        const QByteArray text = source.readAll();
        QFile current(script);
        if (!current.open(QIODevice::ReadOnly) || current.readAll() != text) {
            current.close();
            QFile out(script);
            if (out.open(QIODevice::WriteOnly | QIODevice::Truncate))
                out.write(text);
        }
    }
#ifdef Q_OS_WIN
    // mpv reads its environment once, as it starts (a VSSCRIPT_PATH set now
    // never reaches it): it asks Windows for "VSScript.dll" by name, and finds
    // it already loaded, from here. Microsoft's runtime DLLs beside Python
    // (what VapourSynth and the RIFE plugin are built with) loaded first, when
    // the process has none yet, and their folder searched for the rest.
    static int loaded = 0; // (1: loaded, -1: it could not be)
    if (loaded < 0)
        return QString();
    if (!loaded) {
        if (vulkanDevices() == 0) {
            qCWarning(lcMotion) << "no graphics card with Vulkan: smooth motion blended";
            loaded = -1;
            setNote(tr("RIFE needs Vulkan, which no graphics card here has: frames are blended instead."));
            return QString();
        }
        const QString dir = QDir::toNativeSeparators(base);
        const DWORD length = GetEnvironmentVariableW(L"PATH", nullptr, 0);
        std::wstring path(length, L'\0');
        path.resize(GetEnvironmentVariableW(L"PATH", path.data(), length));
        if (!QString::fromStdWString(path).split(QLatin1Char(';')).contains(dir, Qt::CaseInsensitive))
            SetEnvironmentVariableW(L"PATH", (dir.toStdWString() + L';' + path).c_str());
        AddDllDirectory(reinterpret_cast<PCWSTR>(dir.utf16()));
        for (const char *name : {"vcruntime140.dll", "vcruntime140_1.dll", "msvcp140.dll", "msvcp140_atomic_wait.dll", "vcomp140.dll"}) {
            const QString file = dir + QLatin1Char('\\') + QLatin1String(name);
            if (!GetModuleHandleW(reinterpret_cast<PCWSTR>(QString::fromLatin1(name).utf16())) && QFile::exists(file))
                LoadLibraryExW(reinterpret_cast<PCWSTR>(file.utf16()), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
        }
        // (Python's own DLL too: python3.dll, which VSScript asks for, only
        // points to it)
        for (const QString &python : QDir(base).entryList({QStringLiteral("python3?*.dll")}, QDir::Files))
            LoadLibraryExW(reinterpret_cast<PCWSTR>((dir + QLatin1Char('\\') + python).utf16()), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
        const QString vsscript = QDir::toNativeSeparators(base + QStringLiteral("/Lib/site-packages/vapoursynth/vsscript.dll"));
        if (!LoadLibraryExW(reinterpret_cast<PCWSTR>(vsscript.utf16()), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH)) {
            qCWarning(lcMotion) << "VSScript could not be loaded, error" << GetLastError();
            loaded = -1;
            setNote(tr("RIFE could not start on this computer: frames are blended instead."));
            return QString();
        }
        loaded = 1;
    }
#endif
    const QString model = base + QStringLiteral("/models/") + QLatin1String(kModel);
    return QStringLiteral("vapoursynth=file=%1:buffered-frames=6:concurrent-frames=4:user-data=%2")
        .arg(exact(script), exact(QStringLiteral("%1;%2;%3;%4;%5;%6").arg(matrix, range).arg(num).arg(den).arg(uhd ? 1 : 0).arg(model)));
}
