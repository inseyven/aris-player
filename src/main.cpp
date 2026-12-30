// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// VISIV - media player
#include <QDateTime>
#include <QMutex>
#include <QDir>
#include <QDirIterator>
#include <QFileInfo>
#include <QImage>
#include <QScreen>
#include <QSettings>
#include <QStandardPaths>
#include <QTimer>
#include <QElapsedTimer>
#include <QFontDatabase>
#include <QApplication>
#include <QIcon>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QFileOpenEvent>
#ifdef Q_OS_MACOS
#include <unistd.h>
#endif
#include <QUrl>

#include <clocale>

#ifdef Q_OS_WIN
#include <windows.h>
#include <tlhelp32.h>
#include <psapi.h>
#include <atomic>
#include <thread>
#endif

#include "eyeofficon.h"
#include "padsymbol.h"
#include "motionruntime.h"
#include "lens.h"
#include "hosts.h"
#include "pagerenderer.h"
#include "crashnote.h"
#include "decodeworker.h"
#include "mirrorplayer.h"
#include "releasesig.h"
#include "smoothwheel.h"
#include "interfacelanguage.h"
#include "arismark.h"
#include "valley.h"
#include "coverprovider.h"
#include "folders.h"
#include "library.h"
#include "mediasession.h"
#include "associations.h"
#include "thumbnailer.h"
#include "icons.h"
#include "mpvplayer.h"
#include "drmplayback.h"
#include "torrents.h"
#include "vpn.h"
#include "updater.h"
#include "addons.h"
#include "reader.h"
#include "rooms.h"
#include "estrenos.h"
#include "downloads.h"
#include "studio.h"
#include "http.h"
#include "nativeaddons.h"
#include "safemode.h"
#include "sampleaddon.h"
#include "cast.h"
#include "gamepad.h"
#include "details.h"
#include "subtitles.h"
#include "trakt.h"
#include "notices.h"
#include "lyrics.h"
#include "platform.h"
#include "settings.h"
#include "singleinstance.h"
#include "tageditor.h"
#include "videosurface.h"
#include "mpvvideoitem.h"

// VISIV used to be called VLQD: the first start takes its settings, library,
// playlists, history and resume positions along (moved, so it happens once)
static void migrateFromVlqd()
{
    const auto legacy = [](QString path) { return path.replace(QStringLiteral("VISIV"), QStringLiteral("VLQD")); };
    const auto removeIfEmpty = [](const QString &dir) { QDir().rmdir(dir); };
    const auto move = [&](const QString &to) {
        const QString from = legacy(to);
        const QFileInfo source(from);
        if (from == to || !source.exists() || QFileInfo::exists(to))
            return;
        QDir().mkpath(QFileInfo(to).absolutePath());
        if (!QFile::rename(from, to) && source.isDir()) {
            // another volume: copy, then the old copy goes
            QDirIterator it(from, QDir::Files | QDir::Hidden, QDirIterator::Subdirectories);
            bool ok = true;
            while (it.hasNext()) {
                const QString file = it.next();
                const QString target = to + file.mid(from.size());
                QDir().mkpath(QFileInfo(target).absolutePath());
                ok &= QFile::copy(file, target);
            }
            if (ok)
                QDir(from).removeRecursively();
        }
        removeIfEmpty(source.absolutePath());
    };
    move(QSettings(QSettings::IniFormat, QSettings::UserScope, QStringLiteral("VISIV"), QStringLiteral("VISIV")).fileName());
    move(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation));
    move(QStandardPaths::writableLocation(QStandardPaths::CacheLocation));
    // Windows: <LocalAppData>/VLQD/VLQD/cache; the folder above the one emptied
    const QString oldCache = legacy(QStandardPaths::writableLocation(QStandardPaths::CacheLocation));
    const QString oldCacheRoot = QFileInfo(QFileInfo(oldCache).absolutePath()).absolutePath();
    if (QFileInfo(oldCacheRoot).fileName() == u"VLQD")
        removeIfEmpty(oldCacheRoot);
}

// warnings and errors (QML ones included) also go to messages.txt next to the
// settings: on Windows there is no console to read them from
static QtMessageHandler s_previousHandler = nullptr;
static QFile *s_messages = nullptr;
static QMutex s_messagesMutex;
// a line of its own in messages.txt, from any thread ("… note: …")
static void noteLine(const QByteArray &text)
{
    if (!s_messages)
        return;
    if (!s_messagesMutex.tryLock(2000)) {
#ifdef Q_OS_WIN
        // (the log held by a thread that does not let go: written beside it,
        // at its end, through a handle of its own)
        const HANDLE f = CreateFileW(reinterpret_cast<const wchar_t *>(s_messages->fileName().utf16()), FILE_APPEND_DATA,
                                     FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (f != INVALID_HANDLE_VALUE) {
            const QByteArray line = "(log held) " + text + "\n";
            DWORD written = 0;
            WriteFile(f, line.constData(), DWORD(line.size()), &written, nullptr);
            CloseHandle(f);
        }
#endif
        return;
    }
    s_messages->write(QDateTime::currentDateTime().toString(Qt::ISODate).toUtf8() + " " + text + "\n");
    s_messages->flush();
    s_messagesMutex.unlock();
}

// "… closed" at the end of messages.txt
static void closedNote()
{
    SafeMode::wentWell();
    if (s_messages) {
        s_messages->write(QStringLiteral("%1 closed\n").arg(QDateTime::currentDateTime().toString(Qt::ISODate)).toUtf8());
        s_messages->flush();
    }
}
static void messageHandler(QtMsgType type, const QMessageLogContext &context, const QString &text)
{
    // (measuring, with --trace: everything)
    static const bool trace = qEnvironmentVariableIsSet("VISIV_TRACE") || QCoreApplication::arguments().contains(QStringLiteral("--trace"));
    // (and the reader's own notes: how each page was read)
    const bool reader = type == QtInfoMsg && context.category && qstrcmp(context.category, "visiv.lens") == 0;
    if (s_messages && (trace || reader || (type != QtDebugMsg && type != QtInfoMsg))) {
        // from any thread (pictures, the network, the player's)
        QMutexLocker lock(&s_messagesMutex);
        static int lines = 0;
        if (++lines < (trace ? 40000 : 4000)) {
            static const char *names[] = {"debug", "warning", "critical", "fatal", "info"};
            s_messages->write(QStringLiteral("%1 %2: %3\n").arg(QDateTime::currentDateTime().toString(Qt::ISODate),
                                                              QLatin1String(names[std::min<int>(type, 4)]), text)
                                  .toUtf8());
            s_messages->flush();
        }
    }
    if (s_previousHandler)
        s_previousHandler(type, context, text);
}

#ifdef Q_OS_WIN
// a crash leaves where it happened in messages.txt: the code's address and
// the calls that led there (addresses in the program, to look up in a build)
static wchar_t s_crashLog[MAX_PATH] = {};
// (made in place: no room may be left on the stack, nor a heap to ask)
static char s_report[8192];
static volatile LONG s_reporting = 0;
static void writeReport(EXCEPTION_POINTERS *info, const char *what)
{
    if (!s_crashLog[0] || InterlockedExchange(&s_reporting, 1))
        return;
    char *line = s_report;
    const int size = int(sizeof(s_report));
    const auto base = reinterpret_cast<DWORD64>(GetModuleHandleW(nullptr));
    int n = snprintf(line, size, "%s: %08lx at %llx (program at %llx, thread %lu); calls:", what,
                     info->ExceptionRecord->ExceptionCode,
                     static_cast<unsigned long long>(reinterpret_cast<DWORD64>(info->ExceptionRecord->ExceptionAddress)),
                     static_cast<unsigned long long>(base), GetCurrentThreadId());
    // (an access violation: read or write, and where)
    if (info->ExceptionRecord->ExceptionCode == EXCEPTION_ACCESS_VIOLATION && info->ExceptionRecord->NumberParameters >= 2)
        n += snprintf(line + n, size - n, " [%s %llx]", info->ExceptionRecord->ExceptionInformation[0] ? "writing" : "reading",
                      static_cast<unsigned long long>(info->ExceptionRecord->ExceptionInformation[1]));
    CONTEXT ctx = *info->ContextRecord;
    for (int i = 0; i < 48 && ctx.Rip && n < size - 24; ++i) {
        n += snprintf(line + n, size - n, " %llx", static_cast<unsigned long long>(ctx.Rip));
        DWORD64 imageBase = 0;
        PRUNTIME_FUNCTION fn = RtlLookupFunctionEntry(ctx.Rip, &imageBase, nullptr);
        if (fn) {
            void *handlerData = nullptr;
            DWORD64 frame = 0;
            RtlVirtualUnwind(UNW_FLAG_NHANDLER, imageBase, ctx.Rip, fn, &ctx, &handlerData, &frame, nullptr);
        } else { // a leaf: its return address is on top
            if (!ctx.Rsp || IsBadReadPtr(reinterpret_cast<void *>(ctx.Rsp), 8))
                break;
            ctx.Rip = *reinterpret_cast<DWORD64 *>(ctx.Rsp);
            ctx.Rsp += 8;
        }
    }
    // the libraries (mpv's, the graphics driver's…) and where they sit
    const HMODULE where[] = {GetModuleHandleW(L"libmpv-2.dll"), GetModuleHandleW(L"ntdll.dll"), GetModuleHandleW(L"ucrtbase.dll"),
                             GetModuleHandleW(L"msvcrt.dll"), GetModuleHandleW(L"d3d11.dll")};
    const char *names[] = {"libmpv", "ntdll", "ucrtbase", "msvcrt", "d3d11"};
    n += snprintf(line + n, size - n, "\n  modules:");
    for (int i = 0; i < 5 && n < size - 48; ++i)
        if (where[i])
            n += snprintf(line + n, size - n, " %s %llx", names[i], static_cast<unsigned long long>(reinterpret_cast<DWORD64>(where[i])));
    HMODULE at = nullptr;
    if (GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                           static_cast<LPCWSTR>(info->ExceptionRecord->ExceptionAddress), &at) && at) {
        char name[MAX_PATH] = {};
        GetModuleFileNameA(at, name, MAX_PATH);
        const char *slash = strrchr(name, '\\');
        n += snprintf(line + n, size - n, "; in %s at %llx", slash ? slash + 1 : name,
                      static_cast<unsigned long long>(reinterpret_cast<DWORD64>(at)));
    }
    n += snprintf(line + n, size - n, "\n");
    // (and what it was busy with: the file playing, thumbnails being made)
    if (n < size - 2)
        n += CrashNote::format(line + n, size - n);
    const HANDLE f = CreateFileW(s_crashLog, FILE_APPEND_DATA, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_ALWAYS,
                                 FILE_ATTRIBUTE_NORMAL, nullptr);
    if (f != INVALID_HANDLE_VALUE) {
        DWORD written = 0;
        WriteFile(f, line, DWORD(strlen(line)), &written, nullptr);
        FlushFileBuffers(f);
        CloseHandle(f);
    }
    InterlockedExchange(&s_reporting, 0);
}
static LONG WINAPI crashLogger(EXCEPTION_POINTERS *info)
{
    static volatile LONG once = 0;
    if (!InterlockedExchange(&once, 1))
        writeReport(info, "crash");
    return EXCEPTION_CONTINUE_SEARCH;
}
// The filter above runs only if nothing replaced it since (a library may
// set its own) and the crash reaches it: this one sees every exception
// first, and notes the ones that end a program (a few: some are handled
// further on, by code that expects them)
// ---- a hang: the interface not answering ----------------------------------------
// The interface's thread beats four times a second; a thread of its own
// watches. Ten seconds without a beat (twenty-five while the interface is
// first loaded), and every thread's calls go to messages.txt (the program's
// addresses, and the libraries', to look up in a build); then whether it
// answered again, and after how long.
static std::atomic<long long> s_beat{0};
static std::atomic<bool> s_loading{true};
static DWORD s_guiThread = 0;
static char s_hang[65536];
// (the library an address is in: from the memory itself, never the
// loader's list, whose lock a hang may be holding)
struct HangModule { DWORD64 base; char name[40]; };
static HangModule s_mods[256];
static int s_modCount = 0;
static int hangFormat(char *out, int size, DWORD64 rip)
{
    MEMORY_BASIC_INFORMATION mbi{};
    if (VirtualQuery(reinterpret_cast<void *>(rip), &mbi, sizeof(mbi)) && mbi.AllocationBase) {
        const auto base = reinterpret_cast<DWORD64>(mbi.AllocationBase);
        int i = 0;
        while (i < s_modCount && s_mods[i].base != base)
            ++i;
        if (i == s_modCount && s_modCount < 256) {
            wchar_t path[MAX_PATH] = {};
            HangModule &h = s_mods[s_modCount++];
            h.base = base;
            h.name[0] = 0;
            if (K32GetMappedFileNameW(GetCurrentProcess(), mbi.AllocationBase, path, MAX_PATH)) {
                const wchar_t *file = wcsrchr(path, L'\\');
                WideCharToMultiByte(CP_UTF8, 0, file ? file + 1 : path, -1, h.name, sizeof(h.name) - 1, nullptr, nullptr);
            }
        }
        if (i < s_modCount && s_mods[i].name[0])
            return snprintf(out, size, " %s+%llx", s_mods[i].name, static_cast<unsigned long long>(rip - base));
    }
    return snprintf(out, size, " %llx", static_cast<unsigned long long>(rip));
}
// (the thread is suspended: nothing here allocates)
static int hangStack(HANDLE thread, char *out, int size, int depth = 28)
{
    CONTEXT ctx{};
    ctx.ContextFlags = CONTEXT_FULL;
    if (!GetThreadContext(thread, &ctx))
        return snprintf(out, size, " (its calls could not be read)");
    int n = 0;
    for (int i = 0; i < depth && ctx.Rip && n < size - 64; ++i) {
        n += hangFormat(out + n, size - n, ctx.Rip);
        DWORD64 imageBase = 0;
        PRUNTIME_FUNCTION fn = RtlLookupFunctionEntry(ctx.Rip, &imageBase, nullptr);
        if (fn) {
            void *handlerData = nullptr;
            DWORD64 frame = 0;
            RtlVirtualUnwind(UNW_FLAG_NHANDLER, imageBase, ctx.Rip, fn, &ctx, &handlerData, &frame, nullptr);
        } else {
            if (!ctx.Rsp || IsBadReadPtr(reinterpret_cast<void *>(ctx.Rsp), 8))
                break;
            ctx.Rip = *reinterpret_cast<DWORD64 *>(ctx.Rsp);
            ctx.Rsp += 8;
        }
    }
    return n;
}
static void hangReport(long long quiet)
{
    const DWORD pid = GetCurrentProcessId(), self = GetCurrentThreadId();
    // (said first, on its own: if what follows cannot be read, this much is known)
    noteLine("hang: the interface has not answered for " + QByteArray::number(quiet / 1000) + " s");
    // the threads: the interface's first, then the rest (named where they have a name)
    DWORD ids[96];
    int count = 0;
    if (s_guiThread)
        ids[count++] = s_guiThread;
    const HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
    if (snap != INVALID_HANDLE_VALUE) {
        THREADENTRY32 t{};
        t.dwSize = sizeof(t);
        for (BOOL ok = Thread32First(snap, &t); ok && count < 96; ok = Thread32Next(snap, &t))
            if (t.th32OwnerProcessID == pid && t.th32ThreadID != self && t.th32ThreadID != s_guiThread)
                ids[count++] = t.th32ThreadID;
        CloseHandle(snap);
    }
    using Describe = HRESULT(WINAPI *)(HANDLE, PWSTR *);
    static const auto describe = reinterpret_cast<Describe>(
        reinterpret_cast<void *>(GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "GetThreadDescription")));
    char *out = s_hang;
    const int size = int(sizeof(s_hang));
    int n = snprintf(out, size, "hang: its threads, and their calls:");
    for (int i = 0; i < count && n < size - 256; ++i) {
        const HANDLE th = OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT | THREAD_QUERY_LIMITED_INFORMATION, FALSE, ids[i]);
        if (!th)
            continue;
        char name[48] = {};
        if (describe) {
            PWSTR w = nullptr;
            if (SUCCEEDED(describe(th, &w)) && w) {
                WideCharToMultiByte(CP_UTF8, 0, w, -1, name, sizeof(name) - 1, nullptr, nullptr);
                LocalFree(w);
            }
        }
        n += snprintf(out + n, size - n, "\n  %s %lu%s%s:", ids[i] == s_guiThread ? "interface" : "thread", ids[i],
                      name[0] ? " " : "", name);
        if (SuspendThread(th) != DWORD(-1)) {
            n += hangStack(th, out + n, size - n);
            ResumeThread(th);
        }
        CloseHandle(th);
    }
    noteLine(QByteArray(out, n));
    // (an add-on's script running then: likely the one)
    const QByteArrayList busy = NativeAddons::busyNow();
    if (!busy.isEmpty())
        noteLine("hang: add-ons in their script at the time: " + busy.join(", "));
    SafeMode::hung(busy);
}
// (measuring, with --trace: what the interface was at in each of its stops)
static std::atomic<long long> s_look{0};
static void startStopWatch()
{
    const DWORD gui = GetCurrentThreadId();
    // (how long a stop, in ms, before it is looked into)
    const int least = qMax(20, qEnvironmentVariableIntValue("VISIV_TRACE_STOPS"));
    s_look = static_cast<long long>(GetTickCount64());
    std::thread([gui, least] {
        static char out[16384];
        const HANDLE th = OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT, FALSE, gui);
        while (th) {
            Sleep(12);
            const long long quiet = static_cast<long long>(GetTickCount64()) - s_look.load();
            if (quiet < least || SuspendThread(th) == DWORD(-1))
                continue;
            const int n = hangStack(th, out, int(sizeof(out)), 90);
            ResumeThread(th);
            noteLine("stop " + QByteArray::number(quiet) + QByteArray(out, n));
            Sleep(DWORD(least));
        }
    }).detach();
}
static void startHangWatch()
{
    s_guiThread = GetCurrentThreadId();
    s_beat = static_cast<long long>(GetTickCount64());
    std::thread([] {
        long long reportedAt = 0;
        for (;;) {
            Sleep(1000);
            const long long beat = s_beat.load();
            const long long quiet = static_cast<long long>(GetTickCount64()) - beat;
            if (!reportedAt && quiet > (s_loading ? 25000 : 10000)) {
                hangReport(quiet);
                reportedAt = beat;
            } else if (reportedAt && beat != reportedAt) {
                noteLine(QByteArrayLiteral("hang: the interface answered again after ")
                         + QByteArray::number((beat - reportedAt) / 1000) + " s");
                SafeMode::answeredAgain();
                reportedAt = 0;
            }
        }
    }).detach();
}

static LONG WINAPI firstChance(EXCEPTION_POINTERS *info)
{
    switch (info->ExceptionRecord->ExceptionCode) {
    case EXCEPTION_ACCESS_VIOLATION:
    case EXCEPTION_ILLEGAL_INSTRUCTION:
    case EXCEPTION_PRIV_INSTRUCTION:
    case EXCEPTION_INT_DIVIDE_BY_ZERO:
    case EXCEPTION_STACK_OVERFLOW:
    case EXCEPTION_ARRAY_BOUNDS_EXCEEDED:
    case EXCEPTION_DATATYPE_MISALIGNMENT:
    case EXCEPTION_IN_PAGE_ERROR:
    case 0xC0000374: // the heap found broken
    case 0xC0000409: // a stack buffer overrun, or a fast fail
    {
        static volatile LONG count = 0;
        if (InterlockedIncrement(&count) <= 12)
            writeReport(info, "exception");
        break;
    }
    default:
        break;
    }
    return EXCEPTION_CONTINUE_SEARCH;
}
#endif

int main(int argc, char *argv[])
{
    // (run as the decoding helper: decodeworker.h)
    {
        int code = 0;
        if (DecodeWorker::runIfAsked(argc, argv, &code))
            return code;
        // (or as the one that reads comic pages: lens.h)
        if (Lens::runIfAsked(argc, argv, &code))
            return code;
    }
#ifdef Q_OS_WIN
    // (file types, for the installer: let through even while it works)
    bool registering = false;
    for (int i = 1; i < argc; ++i)
        if (!strcmp(argv[i], "--register-file-types") || !strcmp(argv[i], "--unregister-file-types"))
            registering = true;
    // an update being installed (its installer holds this): it opens ARIS
    // itself when done. A copy opened meanwhile would be closed under the
    // user, or keep ARIS.exe from being replaced: it leaves at once
    if (!registering) {
        if (HANDLE busy = OpenMutexW(SYNCHRONIZE, FALSE, L"ARIS.Updating")) {
            CloseHandle(busy);
            return 0;
        }
    }
    // transparent windows through DirectComposition (overlay, desktop blur)
    qputenv("QT_QPA_DISABLE_REDIRECTION_SURFACE", "1");
    QQuickWindow::setGraphicsApi(QSGRendererInterface::Direct3D11);
    // (the threaded render loop: drawing on the interface thread made
    // resizing the window crawl)
#else
#ifdef Q_OS_MACOS
    // Metal: the video comes in through IOSurfaces (mpvvideoitem_mac.mm)
    QQuickWindow::setGraphicsApi(QSGRendererInterface::Metal);
    // animations by the clock, not by frames: Qt Quick counts each frame as
    // one refresh of the screen, and with 120 / 360 Hz screens (ProMotion,
    // a frame missed now and then) they went slow motion
    if (!qEnvironmentVariableIsSet("QSG_USE_SIMPLE_ANIMATION_DRIVER"))
        qputenv("QSG_USE_SIMPLE_ANIMATION_DRIVER", "1");
#else
    // the libmpv render API draws with OpenGL inside the scene
    QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
#endif
#endif
    QQuickWindow::setDefaultAlphaBuffer(true);

#ifdef Q_OS_LINUX
    // the AppImage brings its own OpenSSL, which looks for the certificate
    // authorities where the system it was built on keeps them; on others
    // (Arch, CachyOS, Fedora…) it finds none, and HTTPS (the trackers of a
    // torrent) fails. Pointed at this system's, unless set already
    if (qEnvironmentVariableIsEmpty("SSL_CERT_FILE") && qEnvironmentVariableIsEmpty("SSL_CERT_DIR")) {
        for (const char *bundle : {"/etc/ssl/certs/ca-certificates.crt", "/etc/pki/tls/certs/ca-bundle.crt",
                                   "/etc/ssl/ca-bundle.pem", "/etc/ssl/cert.pem", "/etc/pki/tls/cacert.pem"}) {
            if (QFileInfo::exists(QString::fromLatin1(bundle))) {
                qputenv("SSL_CERT_FILE", bundle);
                break;
            }
        }
    }
#endif
    QApplication app(argc, argv);
    QGuiApplication::setApplicationName(QStringLiteral("ARIS"));
    QGuiApplication::setOrganizationName(QStringLiteral("ARIS"));
    QGuiApplication::setApplicationVersion(QStringLiteral(VISIV_VERSION));
    QGuiApplication::setApplicationDisplayName(QStringLiteral("Aris Player"));
    {
        // the app's icon, in the sizes it was drawn at (the title bar and the
        // taskbar take the small ones as they are)
        QIcon icon;
        for (int px : {16, 24, 32, 48, 64, 128, 256})
            icon.addFile(QStringLiteral(":/icons/app%1.png").arg(px), QSize(px, px));
        QGuiApplication::setWindowIcon(icon);
    }
    // ARIS is a separate app: nothing of VISIV or VLQD is taken over
    {
        const QString dir = QStandardPaths::writableLocation(QStandardPaths::AppDataLocation);
        QDir().mkpath(dir);
        // (the installer's file-type runs write nothing: the last session's
        // report stays where it was)
        const QStringList early = QCoreApplication::arguments();
        const bool fileTypesRun = early.contains(QStringLiteral("--register-file-types"))
                                 || early.contains(QStringLiteral("--unregister-file-types"));
        // (the last session's, kept beside: a crash's report survives the next start)
        if (!fileTypesRun) {
            QFile::remove(dir + QStringLiteral("/messages-previous.txt"));
            QFile::rename(dir + QStringLiteral("/messages.txt"), dir + QStringLiteral("/messages-previous.txt"));
            s_messages = new QFile(dir + QStringLiteral("/messages.txt"));
            if (!s_messages->open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) {
                delete s_messages;
                s_messages = nullptr;
            }
        }
        s_previousHandler = qInstallMessageHandler(messageHandler);
        // (started, and later closed: a session without its "closed" line
        // ended without a word, the way a crash does that nothing caught)
        if (s_messages) {
            s_messages->write(QStringLiteral("%1 started %2 %3\n").arg(QDateTime::currentDateTime().toString(Qt::ISODate),
                                                                     QGuiApplication::applicationName(), QStringLiteral(VISIV_VERSION)).toUtf8());
            s_messages->flush();
        }
#ifdef Q_OS_WIN
        if (s_messages) {
            const std::wstring path = QDir::toNativeSeparators(s_messages->fileName()).toStdWString();
            if (path.size() < MAX_PATH) {
                wcscpy(s_crashLog, path.c_str());
                SetUnhandledExceptionFilter(crashLogger);
                AddVectoredExceptionHandler(1, firstChance);
                startHangWatch();
            }
        }
#endif
    }

    // command line: absolute file URLs (they may go to another instance)
    QStringList initialArgs;
    const QStringList args = QCoreApplication::arguments();
    // --enqueue: add to the queue of the running VISIV instead of playing now
    const bool enqueueArgs = args.contains(QStringLiteral("--enqueue"));
    for (int i = 1; i < args.size(); ++i) {
        if (args.at(i).startsWith(QLatin1Char('-')))
            continue;
        const QUrl url = QUrl::fromUserInput(args.at(i), QDir::currentPath(), QUrl::AssumeLocalFile);
        if (url.isValid())
            initialArgs.append(url.toString());
    }

    // installers / scripts: register or remove the file types and leave
    if (args.contains(QStringLiteral("--register-file-types")) || args.contains(QStringLiteral("--unregister-file-types"))) {
        Associations a;
        if (args.contains(QStringLiteral("--unregister-file-types")))
            a.unregister();
        else if (args.contains(QStringLiteral("--quiet")))
            a.refreshRegistration(); // the installer: new paths, the user's choices stay
        else
            a.makeDefault();
        return 0;
    }

    // --drm-test[=playready|widevine|axinom|fairplay]: protected video from public test
    // servers, what this computer can do written in the log (a second ARIS
    // if one is open)
    QString drmTest;
    for (const QString &a : args)
        if (a == u"--drm-test" || a.startsWith(QLatin1String("--drm-test=")))
            drmTest = a.section(QLatin1Char('='), 1).toLower();
    const bool drmTesting = args.contains(QStringLiteral("--drm-test")) || !drmTest.isEmpty();

    // aris:// links open ARIS (Windows: for this user, written when it changed)
    if (!drmTesting)
        Associations::registerLinks();

    // one VISIV: hand the files to the running one
    SingleInstance instance;
    if (!drmTesting && !qEnvironmentVariableIsSet("VISIV_MULTIPLE_INSTANCES")
        && instance.forwardToRunning(enqueueArgs ? QStringList{QStringLiteral("--enqueue")} + initialArgs : initialArgs))
        return 0;
    if (!drmTesting)
        instance.listen();

    // safe mode: by itself after two starts in a row that went wrong, or
    // asked for (Shift held, --safe): its add-ons paused, the simplest
    // drawing (on the interface's own thread)
    SafeMode safeMode(QStandardPaths::writableLocation(QStandardPaths::AppDataLocation), QCoreApplication::arguments());
    if (safeMode.active()) {
        if (qEnvironmentVariableIsEmpty("QSG_RENDER_LOOP"))
            qputenv("QSG_RENDER_LOOP", "basic");
#ifdef Q_OS_WIN
        noteLine("safe mode (" + safeMode.reason().toUtf8() + ")"
                 + (safeMode.suspects().isEmpty() ? QByteArray() : "; busy when it last hung: " + safeMode.suspects().join(QStringLiteral(", ")).toUtf8()));
#endif
    }

    // libmpv requires the C numeric locale
    std::setlocale(LC_NUMERIC, "C");

    for (const char *font : {"Regular", "Medium", "SemiBold", "Bold"})
        QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/Geist-%1.ttf").arg(QLatin1String(font)));
    for (const char *font : {"Regular", "Medium", "SemiBold", "Bold"})
        QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/Figtree-%1.ttf").arg(QLatin1String(font)));
    for (const char *font : {"Bold", "ExtraBold"})
        QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/BricolageGrotesque-%1.ttf").arg(QLatin1String(font)));
    // (cinema's letters: marquees, slates, tickets)
    for (const char *font : {"Medium", "SemiBold", "Bold"})
        QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/Oswald-%1.ttf").arg(QLatin1String(font)));
    // (the letters of a translated comic page)
    QFontDatabase::addApplicationFont(QStringLiteral(":/fonts/ComicNeue-Bold.ttf"));
    QFont font(QStringLiteral("Figtree"));
    font.setPixelSize(14);
    QGuiApplication::setFont(font);

    Settings settings;
    // the interface's language (before anything is shown)
    InterfaceLanguage language(&settings);
    Platform platform;
    Icons icons;
    Folders folders;
    Associations associations;
    Library library(&settings);
    MpvPlayer player(&settings);
    // VS mode (a lab): what plays, also on another monitor
    MirrorPlayer mirror(&player, &settings);
    Vpn vpn(&settings);
    TorrentEngine torrents(&settings);
    torrents.setVpn(&vpn);
    player.setTorrentEngine(&torrents);
    // videos on other websites (MEGA; the pages yt-dlp knows)
    Hosts hosts;
    player.setHosts(&hosts);
    // aris.browser.render(): pages loaded out of sight for ARIS's own add-ons
    PageRenderer pages;
    player.setGpuVendor(platform.gpuVendor());
    QObject::connect(&platform, &Platform::hdrDisplayChanged, &player, [&] { player.setHdrDisplay(platform.hdrDisplay()); });
    VideoSurface videoSurface(&player);
    MediaSession mediaSession(&player);
#ifndef Q_OS_WIN
    player.attachWindow(0); // render API
#endif
    MpvVideoItem::setPlayer(&player);
    qmlRegisterType<MpvVideoItem>("VISIV.Core", 1, 0, "MpvVideo");
    qmlRegisterType<EyeOffIcon>("VISIV.Core", 1, 0, "EyeOffIcon");
    qmlRegisterType<PadSymbol>("VISIV.Core", 1, 0, "PadSymbol");

    // add-ons: catalogs, details and links from web services the user adds
    // (made before the engine: it goes after the QML that uses it)
    // the sample add-on answers inside the app
    Http::setLocalHandler(&SampleAddon::answer);
    // ARIS's own add-ons: scripts inside the app, each on its own
    NativeAddons nativeAddons(&language);
    nativeAddons.setTmdbKey(settings.tmdbKey());
    if (safeMode.active())
        nativeAddons.pauseAll();
    Addons addons(&settings, &player, &torrents);
    addons.setHosts(&hosts);
    // ARIS Estrenos: box offices of the add-ons that sell their films, and
    // Studio for the creators (aris:// links bring their answers back)
    Estrenos estrenos(&addons, &player, &language);
    Studio studio(&addons);
    // films and episodes downloaded to watch offline
    Downloads downloads(&settings, &addons, &torrents);
    // Leer: manga and comics, from the add-ons and the user's own files
    Reader reader(&addons);
    Rooms rooms;
    // (NSFW is one switch, for the add-ons and for the works)
    QObject::connect(&addons, &Addons::nsfwChanged, &reader, [&] { reader.setShowNsfw(addons.showNsfw()); });
    QObject::connect(&reader, &Reader::showNsfwChanged, &addons, [&] { addons.setShowNsfw(reader.showNsfw()); });
    QObject::connect(&nativeAddons, &NativeAddons::refreshed, &addons, &Addons::refresh);
    QObject::connect(&addons, &Addons::removed, &nativeAddons, &NativeAddons::forget);
    QObject::connect(&settings, &Settings::tmdbKeyChanged, &nativeAddons, [&] { nativeAddons.setTmdbKey(settings.tmdbKey()); });

    MotionRuntime motion;
    player.setMotionRuntime(&motion);

    QQmlApplicationEngine engine;
    language.attach(&engine);
    engine.addImageProvider(QStringLiteral("visivcover"), new CoverProvider(&player));
    engine.addImageProvider(QStringLiteral("visivthumb"), new ThumbnailProvider);
    engine.addImageProvider(QStringLiteral("arismark"), new ArisMarkProvider);
    engine.addImageProvider(QStringLiteral("glyph"), new GlyphProvider);
    engine.addImageProvider(QStringLiteral("ticket"), new TicketProvider);
    engine.addImageProvider(QStringLiteral("valley"), new ValleyProvider);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Player", &player);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Motion", &motion);
    Lens lens;
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Lens", &lens);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Hosts", &hosts);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Pages", &pages);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Mirror", &mirror);
    ReleaseSignature release;
    // a mouse wheel that glides over the pages
    SmoothWheel smoothWheel;
    app.installEventFilter(&smoothWheel);
    release.checkSelf();
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Release", &release);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Language", &language);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Settings", &settings);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "NativeAddons", &nativeAddons);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "SafeMode", &safeMode);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Platform", &platform);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Icons", &icons);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Folders", &folders);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Associations", &associations);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Library", &library);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Torrents", &torrents);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Vpn", &vpn);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Addons", &addons);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Estrenos", &estrenos);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Studio", &studio);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Downloads", &downloads);
    // what plays, on a TV of the local network
    Cast cast(&player, &torrents);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Cast", &cast);
    // the controllers, and TV mode's keys
    Gamepad gamepad;
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Gamepad", &gamepad);
    // (for testing: VISIV_COMMAND=<id> runs one of the commands of the search,
    // "cast", "settings"..., 6 s after start)
    if (qEnvironmentVariableIsSet("VISIV_COMMAND"))
        QTimer::singleShot(6000, [] {
            const QVariant id = QString::fromLocal8Bit(qgetenv("VISIV_COMMAND"));
            for (QWindow *w : QGuiApplication::topLevelWindows())
                if (w->metaObject()->indexOfMethod("runCommand(QVariant)") >= 0) {
                    QMetaObject::invokeMethod(w, "runCommand", Q_ARG(QVariant, id));
                    break;
                }
        });
    // (for testing the search for TVs: VISIV_CAST_TEST=1 searches at start)
    if (qEnvironmentVariableIsSet("VISIV_CAST_TEST"))
        QTimer::singleShot(3000, &cast, [&cast] { cast.discover(); });
    // (VISIV_CAST_TEST=play: then plays on the first device found)
    if (qgetenv("VISIV_CAST_TEST") == "play")
        QTimer::singleShot(9000, &cast, [&cast] {
            if (!cast.devices().isEmpty())
                cast.castTo(cast.devices().first().toMap().value(QStringLiteral("id")).toString());
        });
    engine.addImageProvider(QStringLiteral("addonimg"), new AddonImageProvider);
    engine.addImageProvider(QStringLiteral("arispage"), new PageImageProvider);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Reader", &reader);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Rooms", &rooms);
    // new versions: looked for a while after the start, at most once a day
    Updater updater(&settings);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Updater", &updater);
    // what there is to see: new episodes, new in the folders and the add-ons, a new version
    Notices notices(&settings, &library, &addons, &updater);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Notices", &notices);
    QObject::connect(&updater, &Updater::quitRequested, &platform, &Platform::requestExit);
    updater.checkLater();
    // the words of the song playing (a file beside it, or inside it)
    Lyrics lyrics(&player);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Lyrics", &lyrics);
    TagEditor tags(&library, &player);
    Details details(&settings, &library, &addons, &tags);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Details", &details);
    // the series followed: what the web says each is, to tell the same one
    // under two names (a few asked at a time, once the app has settled)
    QTimer sameSeries;
    sameSeries.setSingleShot(true);
    sameSeries.setInterval(4000);
    QObject::connect(&sameSeries, &QTimer::timeout, &addons, [&] {
        QVariantMap ids;
        int asked = 0;
        for (const QVariant &v : addons.followedNames()) {
            const QVariantMap f = v.toMap();
            const QString metaId = f.value(QStringLiteral("metaId")).toString();
            if (metaId.startsWith(u"tt") && metaId.size() > 6) {
                ids.insert(metaId, metaId.section(u':', 0, 0));
                continue;
            }
            if (asked >= 3)
                continue;
            const int before = details.pending();
            const QVariantMap d = details.of(QStringLiteral("series"), f.value(QStringLiteral("name")).toString(), f.value(QStringLiteral("year")).toInt());
            asked += details.pending() > before ? 1 : 0;
            const QString id = d.value(QStringLiteral("imdb")).toString().isEmpty() ? d.value(QStringLiteral("id")).toString() : d.value(QStringLiteral("imdb")).toString();
            if (!id.isEmpty())
                ids.insert(metaId, id);
        }
        addons.setWebIds(ids);
    });
    QObject::connect(&details, &Details::changed, &sameSeries, qOverload<>(&QTimer::start));
    QObject::connect(&addons, &Addons::seriesChanged, &sameSeries, qOverload<>(&QTimer::start));
    sameSeries.start();
    // subtitles from the web for what plays
    Subtitles subtitles(&settings, &player, &addons, &library, &details);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Subtitles", &subtitles);
    // the user's Trakt account: what is watched, both ways
    Trakt trakt(&settings, &player, &addons, &library, &details);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Trakt", &trakt);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "Tags", &tags);
    // (a playlist's links by their names, before they are opened)
    player.setLinkInfoProvider([&library](const QString &url) { return library.linkInfo(url); });
    player.setTitleProvider([&library](const QString &path) {
        return library.info(QUrl::fromLocalFile(path).toString()).value(QStringLiteral("title")).toString();
    });
    QObject::connect(&library, &Library::changed, &player, &MpvPlayer::refreshTitle);
    // the series an episode is of: a show of the library, or an add-on's series
    player.setSeriesProvider([&library, &addons](const QString &path) -> QString {
        const QVariantMap info = library.info(QFileInfo(path).isAbsolute() ? QUrl::fromLocalFile(path).toString() : path);
        if (info.value(QStringLiteral("kind")).toString() == u"episode" && !info.value(QStringLiteral("show")).toString().isEmpty())
            return QStringLiteral("show:") + info.value(QStringLiteral("show")).toString().toLower();
        const QVariantMap item = addons.current();
        // a file outside the library, named like an episode
        if (QFileInfo(path).isAbsolute() && !addons.itemPlaying()) {
            const QString show = Library::showNameOf(path);
            if (!show.isEmpty())
                return QStringLiteral("show:") + show.toLower();
        }
        if (addons.itemPlaying() && (item.value(QStringLiteral("type")).toString() == u"series" || item.value(QStringLiteral("episode")).toInt() > 0)
            && !item.value(QStringLiteral("id")).toString().isEmpty())
            return QStringLiteral("addon:") + item.value(QStringLiteral("id")).toString();
        return {};
    });
    // recently played (once the title is known)
    QObject::connect(&player, &MpvPlayer::fileLoaded, &library, [&] {
        // (not protected video: only its add-on opens it)
        if (!player.protectedVideo())
            QTimer::singleShot(600, &library, [&] {
                if (!player.protectedVideo())
                    library.notePlayed(player.url(), player.title(), player.duration());
            });
    });
    // how far it was watched: when another file starts, when it ends, when it
    // is paused, every minute while it plays (Home follows it), on exit
    QUrl lastUrl;
    double lastTime = -1, lastDuration = 0;
    QElapsedTimer lastNoted;
    const auto noteWhere = [&] {
        // (-1: nothing played of it yet, the position kept from before stays)
        if (lastUrl.isValid() && lastTime >= 0)
            library.notePosition(lastUrl, lastTime, lastDuration);
        lastNoted.start();
    };
    QObject::connect(&player, &MpvPlayer::fileLoaded, &library, [&] {
        lastUrl = player.protectedVideo() ? QUrl() : player.url();
        lastTime = -1;
        lastNoted.start();
    });
    QObject::connect(&player, &MpvPlayer::timeChanged, &library, [&] {
        lastTime = player.time();
        lastDuration = player.duration();
        if (lastDuration > 0 && lastNoted.isValid() && lastNoted.elapsed() > 60000 && !player.paused())
            noteWhere();
    });
    QObject::connect(&player, &MpvPlayer::pausedChanged, &library, [&] {
        if (player.paused() && !player.idle() && lastDuration > 0)
            noteWhere();
    });
    QObject::connect(&player, &MpvPlayer::endOfFile, &library, noteWhere);
    qmlRegisterSingletonInstance("VISIV.Core", 1, 0, "VideoSurface", &videoSurface);

    // files given on the command line (QCoreApplication::arguments: Unicode safe)
    QList<QUrl> initial;
    for (const QString &url : std::as_const(initialArgs))
        initial.append(QUrl(url));

    QObject::connect(&engine, &QQmlApplicationEngine::objectCreationFailed, &app,
                     [] { QCoreApplication::exit(1); }, Qt::QueuedConnection);
    // (measuring: when each window's scene is made and let go of, and how long its frames take)
    if (qEnvironmentVariableIsSet("VISIV_TRACE") || QCoreApplication::arguments().contains(QStringLiteral("--trace")))
        QTimer::singleShot(3000, [] {
            {
                // (what the video does: its enhancements, as they are set)
                QSettings s;
                QStringList v;
                for (const QString &k : s.allKeys())
                    if (k.startsWith(QLatin1String("video/")) || k.startsWith(QLatin1String("playback/")))
                        v << k + QLatin1Char('=') + s.value(k).toString();
                qWarning("trace settings: %s", qPrintable(v.isEmpty() ? QStringLiteral("(as they come)") : v.join(QLatin1String(", "))));
            }
            for (QWindow *w : QGuiApplication::topLevelWindows())
                if (auto *q = qobject_cast<QQuickWindow *>(w)) {
                    const QString name = QStringLiteral("%1 %2x%3 %4").arg(QString::fromLatin1(q->metaObject()->className())).arg(q->width()).arg(q->height()).arg(quint64(q->flags().toInt()), 0, 16);
                    QObject::connect(q, &QQuickWindow::sceneGraphInitialized, q, [name] { qWarning("trace sg made: %s", qPrintable(name)); }, Qt::DirectConnection);
                    QObject::connect(q, &QQuickWindow::sceneGraphInvalidated, q, [name] { qWarning("trace sg let go: %s", qPrintable(name)); }, Qt::DirectConnection);
                    QObject::connect(q, &QWindow::visibleChanged, q, [name](bool v) { qWarning("trace shown %d: %s", int(v), qPrintable(name)); });
                    QObject::connect(q, &QWindow::visibilityChanged, q, [name](QWindow::Visibility v) { qWarning("trace visibility %d: %s", int(v), qPrintable(name)); });
                    auto *t = new QElapsedTimer;
                    // (how many it draws, second by second: at rest, none)
                    auto *drawn = new std::atomic<int>(0);
                    QObject::connect(q, &QQuickWindow::frameSwapped, q, [drawn] { ++*drawn; }, Qt::DirectConnection);
                    auto *each = new QTimer(q);
                    QObject::connect(each, &QTimer::timeout, q, [drawn, name] { if (const int n = drawn->exchange(0); n > 5) qWarning("trace %d frames in a second: %s", n, qPrintable(name)); });
                    each->start(1000);
                    QObject::connect(q, &QQuickWindow::beforeSynchronizing, q, [t] { t->start(); }, Qt::DirectConnection);
                    QObject::connect(q, &QQuickWindow::afterRendering, q, [t, name] {
                        if (t->isValid() && t->elapsed() > 30)
                            qWarning("trace slow frame %lld ms: %s", t->elapsed(), qPrintable(name));
                    }, Qt::DirectConnection);
                }
        });
    // (and the interface's own stops: how long it went without looking)
    if (qEnvironmentVariableIsSet("VISIV_TRACE") || QCoreApplication::arguments().contains(QStringLiteral("--trace"))) {
        auto *look = new QTimer(&app);
        auto *since = new QElapsedTimer;
        look->setTimerType(Qt::PreciseTimer);
        look->setInterval(4);
        since->start();
#ifdef Q_OS_WIN
        // (reading another thread's calls is not without its risks: asked for by name)
        if (qEnvironmentVariableIsSet("VISIV_TRACE_STOPS"))
            startStopWatch();
#endif
        QObject::connect(look, &QTimer::timeout, &app, [since] {
            if (since->elapsed() > 25)
                qWarning("trace the interface stopped %lld ms", since->elapsed());
            since->restart();
#ifdef Q_OS_WIN
            s_look = static_cast<long long>(GetTickCount64());
#endif
        });
        look->start();
    }
#ifdef Q_OS_WIN
    // the interface's beat, for the watch above (and its first steps, noted)
    QTimer beat;
    beat.setInterval(250);
    QObject::connect(&beat, &QTimer::timeout, [] { s_beat = static_cast<long long>(GetTickCount64()); s_loading = false; });
    beat.start();
    QElapsedTimer loadClock;
    loadClock.start();
#endif
    engine.load(QUrl(QStringLiteral("qrc:/qt/qml/VISIV/Main.qml")));
    if (engine.rootObjects().isEmpty())
        return 1;
#ifdef Q_OS_WIN
    noteLine("note: the interface loaded in " + QByteArray::number(loadClock.elapsed()) + " ms");
    s_beat = static_cast<long long>(GetTickCount64());
#endif

    auto *window = qobject_cast<QQuickWindow *>(engine.rootObjects().first());
    // (the interface answering 20 s in: this start went well — a hang
    // before keeps the timer from coming)
    QTimer::singleShot(20000, &app, [] { SafeMode::wentWell(); });
#ifdef Q_OS_WIN
    {
        auto *once = new QMetaObject::Connection;
        *once = QObject::connect(window, &QQuickWindow::frameSwapped, window, [once, loadClock] {
            QObject::disconnect(*once);
            delete once;
            noteLine("note: the first frame was shown after " + QByteArray::number(loadClock.elapsed()) + " ms");
        }, Qt::DirectConnection);
        // (what the window shows, a few seconds in: how many frames it drew,
        // what the interface thinks it shows, and a small picture of it as
        // the interface draws it, beside messages.txt: when the window stays
        // empty, whether the interface drew nothing, or drew and it never
        // reached the screen)
        static std::atomic<int> frames{0};
        QObject::connect(window, &QQuickWindow::frameSwapped, window, [] { ++frames; }, Qt::DirectConnection);
        QTimer::singleShot(9000, window, [window] {
            const QRect g = window->geometry();
            noteLine(QStringLiteral("note: after 9 s: %1 frames; window %2,%3 %4x%5 visible %6 visibility %7 opacity %8 screen %9; "
                                    "mode %10, library shown %11, opened %12, TV %13")
                         .arg(frames.load()).arg(g.x()).arg(g.y()).arg(g.width()).arg(g.height())
                         .arg(window->isVisible()).arg(int(window->visibility())).arg(window->opacity())
                         .arg(window->screen() ? window->screen()->name() : QStringLiteral("none"))
                         .arg(window->property("mode").toString()).arg(window->property("libraryShown").toDouble())
                         .arg(window->property("_opened").toBool()).arg(window->property("tvMode").toBool())
                         .toUtf8());
            // (only when it looks empty: taking it stops the interface a while)
            const QImage look = frames.load() < 8 ? window->grabWindow() : QImage();
            if (!look.isNull() && s_messages)
                look.scaledToWidth(960, Qt::SmoothTransformation)
                    .save(QFileInfo(s_messages->fileName()).absolutePath() + QStringLiteral("/look.png"));
        });
    }
#endif
#ifdef Q_OS_WIN
    videoSurface.attach(window);
#endif
    mediaSession.attach(window);
    platform.updateDisplay(window);
    player.setHdrDisplay(platform.hdrDisplay());
    QObject::connect(window, &QWindow::screenChanged, &platform, [&] { platform.updateDisplay(window); });

    // files from another instance (double click in the file manager while playing)
    // Explorer may start one process per selected file: files arriving right
    // after others are added to the queue instead of replacing them
    auto *lastBatch = new QElapsedTimer;
    // aris:// links (a box office's checkout coming back, a Studio link)
    const auto handleLink = [&estrenos, &studio](const QUrl &url) {
        if (!estrenos.handleLink(url))
            studio.handleLink(url);
    };
    const auto bringUp = [window] {
        if (window->visibility() == QWindow::Minimized)
            window->showNormal();
        window->raise();
        window->requestActivate();
    };
    QObject::connect(&estrenos, &Estrenos::raise, window, bringUp);
    QObject::connect(&studio, &Studio::raise, window, bringUp);
    // an add-on's file (.arise, double-clicked): to the add-ons' page, not the player
    const auto addonFile = [](const QUrl &url) {
        if (!url.isLocalFile())
            return false;
        // (.arisaddon: its first name, for a few minutes in 0.11.8)
        const QString file = url.toLocalFile();
        return file.endsWith(QLatin1String(".arise"), Qt::CaseInsensitive) || file.endsWith(QLatin1String(".arisaddon"), Qt::CaseInsensitive);
    };
    QObject::connect(&instance, &SingleInstance::filesReceived, window, [&player, &nativeAddons, &reader, &rooms, &platform, addonFile, window, lastBatch, handleLink](const QStringList &urls) {
        QList<QUrl> list;
        const bool burst = lastBatch->isValid() && lastBatch->elapsed() < 1500;
        lastBatch->start();
        const bool enqueue = burst || (!urls.isEmpty() && urls.first() == u"--enqueue");
        for (const QString &u : urls) {
            if (u.startsWith(QLatin1String("aris:"), Qt::CaseInsensitive)) {
                handleLink(QUrl(u));
                continue;
            }
            if (addonFile(QUrl(u))) {
                nativeAddons.openPackage(QUrl(u).toLocalFile());
                continue;
            }
            // (a mood someone made)
            if (QUrl(u).isLocalFile() && Platform::isMoodFile(QUrl(u).toLocalFile())) {
                emit platform.moodOpened(QUrl(u).toLocalFile());
                continue;
            }
            // (a background for the reader)
            if (QUrl(u).isLocalFile() && Rooms::isRoomFile(u)) {
                rooms.install(QUrl(u).toLocalFile());
                continue;
            }
            // (a comic: to the reader)
            if (QUrl(u).isLocalFile() && reader.openComic(QUrl(u).toLocalFile()))
                continue;
            if (!u.startsWith(QLatin1Char('-')))
                list.append(QUrl(u));
        }
        if (!list.isEmpty()) {
            if (enqueue)
                player.enqueue(list);
            else
                player.openExternal(list);
        }
        if (window->visibility() == QWindow::Minimized)
            window->showNormal();
        window->raise();
        window->requestActivate();
    });

#ifdef Q_OS_MACOS
    // Finder (open with, a double click, a drop on the Dock icon) and magnet
    // links come as events, also the ones ARIS was started for
    struct FileOpenFilter : QObject
    {
        SingleInstance *instance = nullptr;
        bool eventFilter(QObject *o, QEvent *e) override
        {
            if (e->type() != QEvent::FileOpen)
                return QObject::eventFilter(o, e);
            const QUrl url = static_cast<QFileOpenEvent *>(e)->url();
            if (url.isValid())
                emit instance->filesReceived({url.toString()});
            return true;
        }
    };
    auto *fileOpen = new FileOpenFilter;
    fileOpen->setParent(&app);
    fileOpen->instance = &instance;
    app.installEventFilter(fileOpen);
#endif

    QList<QUrl> initialLinks;
    for (auto it = initial.begin(); it != initial.end();) {
        if (it->scheme().compare(QLatin1String("aris"), Qt::CaseInsensitive) == 0) {
            initialLinks.append(*it);
            it = initial.erase(it);
        } else if (addonFile(*it)) {
            const QString file = it->toLocalFile();
            QTimer::singleShot(600, window, [&nativeAddons, file] { nativeAddons.openPackage(file); });
            it = initial.erase(it);
        } else if (it->isLocalFile() && Platform::isMoodFile(it->toLocalFile())) {
            const QString file = it->toLocalFile();
            QTimer::singleShot(600, window, [&platform, file] { emit platform.moodOpened(file); });
            it = initial.erase(it);
        } else if (it->isLocalFile() && Rooms::isRoomFile(it->toLocalFile())) {
            const QString file = it->toLocalFile();
            QTimer::singleShot(600, window, [&rooms, file] { rooms.install(file); });
            it = initial.erase(it);
        } else if (it->isLocalFile() && Reader::isComicFile(it->toLocalFile())) {
            const QUrl file = *it;
            QTimer::singleShot(400, window, [&reader, &player, file] {
                if (!reader.openComic(file.toLocalFile()))
                    player.openExternal({file});
            });
            it = initial.erase(it);
        } else {
            ++it;
        }
    }
    if (!initialLinks.isEmpty())
        QTimer::singleShot(400, window, [initialLinks, handleLink] {
            for (const QUrl &u : initialLinks)
                handleLink(u);
        });
    if (!initial.isEmpty()) {
        player.openExternal(initial);
        lastBatch->start();
    }
    if (drmTesting) {
        QVariantMap test;
        if (drmTest == u"widevine") {
            test = {{QStringLiteral("url"), QStringLiteral("https://storage.googleapis.com/shaka-demo-assets/angel-one-widevine/dash.mpd")},
                    {QStringLiteral("title"), QStringLiteral("Angel One (Widevine test)")},
                    {QStringLiteral("drm"), QVariantMap{{QStringLiteral("system"), QStringLiteral("widevine")},
                                                        {QStringLiteral("licenseUrl"), QStringLiteral("https://proxy.uat.widevine.com/proxy")}}}};
        } else if (drmTest == u"fairplay") {
            // (Axinom's public test video, as its documentation gives it)
            test = {{QStringLiteral("url"), QStringLiteral("https://media.axprod.net/TestVectors/Cmaf/protected_1080p_h264_cbcs/manifest.m3u8")},
                    {QStringLiteral("title"), QStringLiteral("Axinom (FairPlay test)")},
                    {QStringLiteral("drm"), QVariantMap{{QStringLiteral("system"), QStringLiteral("fairplay")},
                                                        {QStringLiteral("licenseUrl"), QStringLiteral("https://69e54088.drm-fairplay-licensing.axprod.net/AcquireLicense")},
                                                        {QStringLiteral("certificateUrl"), QStringLiteral("https://tools.axinom.com/FPScert/fairplay.cer")},
                                                        {QStringLiteral("headers"), QVariantMap{{QStringLiteral("X-AxDRM-Message"),
                                                            QStringLiteral("eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.ewogICJ2ZXJzaW9uIjogMSwKICAiY29tX2tleV9pZCI6ICI2OWU1NDA4OC1lOWUwLTQ1MzAtOGMxYS0xZWI2ZGNkMGQxNGUiLAogICJtZXNzYWdlIjogewogICAgInR5cGUiOiAiZW50aXRsZW1lbnRfbWVzc2FnZSIsCiAgICAidmVyc2lvbiI6IDIsCiAgICAibGljZW5zZSI6IHsKICAgICAgImFsbG93X3BlcnNpc3RlbmNlIjogdHJ1ZQogICAgfSwKICAgICJjb250ZW50X2tleXNfc291cmNlIjogewogICAgICAiaW5saW5lIjogWwogICAgICAgIHsKICAgICAgICAgICJpZCI6ICIzMDJmODBkZC00MTFlLTQ4ODYtYmNhNS1iYjFmODAxOGEwMjQiLAogICAgICAgICAgImVuY3J5cHRlZF9rZXkiOiAicm9LQWcwdDdKaTFpNDNmd3YremZ0UT09IiwKICAgICAgICAgICJ1c2FnZV9wb2xpY3kiOiAiUG9saWN5IEEiCiAgICAgICAgfQogICAgICBdCiAgICB9LAogICAgImNvbnRlbnRfa2V5X3VzYWdlX3BvbGljaWVzIjogWwogICAgICB7CiAgICAgICAgIm5hbWUiOiAiUG9saWN5IEEiLAogICAgICAgICJwbGF5cmVhZHkiOiB7CiAgICAgICAgICAibWluX2RldmljZV9zZWN1cml0eV9sZXZlbCI6IDE1MCwKICAgICAgICAgICJwbGF5X2VuYWJsZXJzIjogWwogICAgICAgICAgICAiNzg2NjI3RDgtQzJBNi00NEJFLThGODgtMDhBRTI1NUIwMUE3IgogICAgICAgICAgXQogICAgICAgIH0KICAgICAgfQogICAgXQogIH0KfQ._NfhLVY7S6k8TJDWPeMPhUawhympnrk6WAZHOVjER6M")}}}}}};
        } else if (drmTest == u"open") {
            // (macOS: the same player with nothing protected, which can be captured: to look at its layer)
            test = {{QStringLiteral("url"), QStringLiteral("https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8")},
                    {QStringLiteral("title"), QStringLiteral("Apple (open test)")},
                    {QStringLiteral("drm"), QVariantMap{{QStringLiteral("system"), QStringLiteral("fairplay")}}}};
        } else if (drmTest == u"axinom") {
            // (a licence server that wants a header of its own)
            test = {{QStringLiteral("url"), QStringLiteral("https://media.axprod.net/TestVectors/v7-MultiDRM-SingleKey/Manifest.mpd")},
                    {QStringLiteral("title"), QStringLiteral("Axinom (PlayReady test)")},
                    {QStringLiteral("drm"), QVariantMap{{QStringLiteral("system"), QStringLiteral("playready")},
                                                        {QStringLiteral("licenseUrl"), QStringLiteral("https://drm-playready-licensing.axtest.net/AcquireLicense")},
                                                        {QStringLiteral("headers"), QVariantMap{{QStringLiteral("X-AxDRM-Message"),
                                                            QStringLiteral("eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJ2ZXJzaW9uIjoxLCJjb21fa2V5X2lkIjoiYjMzNjRlYjUtNTFmNi00YWUzLThjOTgtMzNjZWQ1ZTMxYzc4IiwibWVzc2FnZSI6eyJ0eXBlIjoiZW50aXRsZW1lbnRfbWVzc2FnZSIsImtleXMiOlt7ImlkIjoiOWViNDA1MGQtZTQ0Yi00ODAyLTkzMmUtMjdkNzUwODNlMjY2IiwiZW5jcnlwdGVkX2tleSI6ImxLM09qSExZVzI0Y3Iya3RSNzRmbnc9PSJ9XX19.4lWwW46k-oWcah8oN18LPj5OLS5ZU-_AQv7fe0JhNjA")}}}}}};
        } else {
            test = {{QStringLiteral("url"), QStringLiteral("https://test.playready.microsoft.com/media/profficialsite/tearsofsteel_4k.ism/manifest.mpd")},
                    {QStringLiteral("title"), QStringLiteral("Tears of Steel (PlayReady test)")},
                    {QStringLiteral("drm"), QVariantMap{{QStringLiteral("system"), QStringLiteral("playready")},
                                                        {QStringLiteral("licenseUrl"), QStringLiteral("https://test.playready.microsoft.com/service/rightsmanager.asmx?cfg=(persist:false,sl:150)")},
                                                        {QStringLiteral("robustness"), drmTest == u"3000" ? QStringLiteral("3000") : QString()}}}};
        }
        qWarning().noquote() << "drm: test" << (drmTest.isEmpty() ? QStringLiteral("playready") : drmTest)
                             << "— unavailable:" << (DrmPlayback::unavailable().isEmpty() ? QStringLiteral("no") : DrmPlayback::unavailable());
        QTimer::singleShot(2500, &player, [&player, test] { player.openProtected(test); });
        // (what did not play, said)
        QObject::connect(&player, &MpvPlayer::protectedFailed, &player, [](const QString &, const QString &why) {
            qWarning().noquote() << "drm: test failed:" << why;
        });
    }

    // Leaving: the main window must NOT be closed normally while mpv renders
    // into it. QWindow::close() destroys the native window, which tears mpv's
    // video window away from under its render thread (crash / deadlock on
    // Windows). Main.qml cancels the close and asks for this instead.
    QObject::connect(&platform, &Platform::exitRequested, &app, [&] {
#ifdef Q_OS_MACOS
        // gone at once: what follows (the torrents' trackers) can take a moment
        for (QWindow *w : QGuiApplication::topLevelWindows())
            w->hide();
        QCoreApplication::processEvents(QEventLoop::ExcludeUserInputEvents);
#endif
        noteWhere();
        player.prepareExit();
        // the torrent cache goes with VISIV
        torrents.shutdown();
        settings.sync();
#ifdef Q_OS_WIN
        platform.note(QStringLiteral("exit"));
        closedNote();
        // everything worth keeping is saved; the system reclaims the rest
        TerminateProcess(GetCurrentProcess(), 0);
#elif defined(Q_OS_MACOS)
        // everything worth keeping is saved: no taking apart the interface,
        // mpv and the video's GPU state one by one (seconds) only to leave
        closedNote();
        _exit(0);
#else
        QCoreApplication::quit();
#endif
    });
    QObject::connect(&app, &QCoreApplication::aboutToQuit, &player, [&] {
#ifdef Q_OS_WIN
        player.prepareExit();
        torrents.shutdown();
        settings.sync();
        closedNote();
        TerminateProcess(GetCurrentProcess(), 0);
#elif defined(Q_OS_MACOS)
        // (⌘Q, the Dock's Quit: the same quick way out)
        for (QWindow *w : QGuiApplication::topLevelWindows())
            w->hide();
        player.prepareExit();
        torrents.shutdown();
        settings.sync();
        closedNote();
        _exit(0);
#else
        torrents.shutdown();
        if (!player.usesRenderApi())
            player.shutdown();
#endif
    });

    // (for testing VS mode: VISIV_VS_TEST=1 starts it after 6 s)
    if (qEnvironmentVariableIsSet("VISIV_VS_TEST"))
        QObject::connect(qGuiApp, &QGuiApplication::focusWindowChanged, [](QWindow *w) {
            qWarning() << "focus window:" << (w ? w->title() + " " + w->objectName() + " " + QString::fromLatin1(w->metaObject()->className()) : QString("none"))
                    << QGuiApplication::applicationState();
        });
    if (qEnvironmentVariableIsSet("VISIV_VS_TEST") && qgetenv("VISIV_VS_TEST") != "button")
        QTimer::singleShot(6000, &mirror, [&mirror] {
            const auto windows = QGuiApplication::topLevelWindows();
            for (QWindow *w : windows)
                if (w->isVisible() && qobject_cast<QQuickWindow *>(w)) {
                    mirror.start(w);
                    break;
                }
        });
    // (for timing the way out: ARIS_EXIT_TEST=<seconds> leaves as the window's close does)
    if (qEnvironmentVariableIsSet("ARIS_EXIT_TEST"))
        QTimer::singleShot(qEnvironmentVariableIntValue("ARIS_EXIT_TEST") * 1000, &platform, [&platform] {
            qWarning("exit test: leaving");
            platform.requestExit();
        });
    // (for testing the crash report: VISIV_CRASH_TEST=1 crashes on purpose)
    if (qEnvironmentVariableIsSet("VISIV_CRASH_TEST"))
        QTimer::singleShot(8000, [] { volatile int *nowhere = nullptr; *nowhere = 1; });
    const int code = app.exec();
    closedNote();
    return code;
}
