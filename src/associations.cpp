// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "associations.h"
#include "folders.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDesktopServices>
#include <QDir>
#include <QFile>
#include <QProcess>
#include <QSettings>
#include <QStandardPaths>
#include <QTextStream>
#include <QThread>
#include <QUrl>

#ifdef Q_OS_WIN
#include <windows.h>
#include <objbase.h>
#include <sddl.h>
#include <shlobj.h>
#include <shobjidl.h>

#include "userchoicehash.h"

namespace {

const wchar_t kRegisteredApps[] = L"Software\\RegisteredApplications";
const QString kClasses = QStringLiteral("Software\\Classes\\");
const QString kCapabilities = QStringLiteral("Software\\ARIS\\Capabilities");
const QString kFileExts = QStringLiteral("Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\FileExts\\");

std::wstring w(const QString &s) { return s.toStdWString(); }

bool setString(const QString &key, const QString &name, const QString &value)
{
    HKEY h = nullptr;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, w(key).c_str(), 0, nullptr, 0, KEY_SET_VALUE, nullptr, &h, nullptr) != ERROR_SUCCESS)
        return false;
    const std::wstring v = w(value);
    const LONG r = RegSetValueExW(h, name.isEmpty() ? nullptr : w(name).c_str(), 0, REG_SZ,
                                  reinterpret_cast<const BYTE *>(v.c_str()), DWORD((v.size() + 1) * sizeof(wchar_t)));
    RegCloseKey(h);
    return r == ERROR_SUCCESS;
}

void setDword(const QString &key, const QString &name, DWORD value)
{
    HKEY h = nullptr;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, w(key).c_str(), 0, nullptr, 0, KEY_SET_VALUE, nullptr, &h, nullptr) == ERROR_SUCCESS) {
        RegSetValueExW(h, w(name).c_str(), 0, REG_DWORD, reinterpret_cast<const BYTE *>(&value), sizeof(value));
        RegCloseKey(h);
    }
}

bool keyExists(const QString &key)
{
    HKEY h = nullptr;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, w(key).c_str(), 0, KEY_READ, &h) != ERROR_SUCCESS)
        return false;
    RegCloseKey(h);
    return true;
}

void deleteValue(const QString &key, const QString &name)
{
    HKEY h = nullptr;
    if (RegOpenKeyExW(HKEY_CURRENT_USER, w(key).c_str(), 0, KEY_SET_VALUE, &h) == ERROR_SUCCESS) {
        RegDeleteValueW(h, w(name).c_str());
        RegCloseKey(h);
    }
}

void deleteTree(const QString &key)
{
    RegDeleteTreeW(HKEY_CURRENT_USER, w(key).c_str());
    RegDeleteKeyW(HKEY_CURRENT_USER, w(key).c_str());
}

struct Kind { QString progId; const char *name; QStringList exts; };

// `app`: "ARIS", or "VLQD" for the registration of the old name
QList<Kind> kinds(const QString &app = QStringLiteral("ARIS"))
{
    return {
        {app + QStringLiteral(".Video"), QT_TRANSLATE_NOOP("Associations", "Video"), Folders::videoExtensions()},
        {app + QStringLiteral(".Audio"), QT_TRANSLATE_NOOP("Associations", "Audio"), Folders::audioExtensions()},
        {app + QStringLiteral(".Playlist"), QT_TRANSLATE_NOOP("Associations", "Playlist"), Folders::playlistExtensions()},
        {app + QStringLiteral(".Torrent"), QT_TRANSLATE_NOOP("Associations", "Torrent"), {QStringLiteral("torrent")}},
    };
}

// ARIS lives beside VISIV (and its old name, VLQD): it leaves their
// registrations alone
void removeLegacyRegistration()
{
}

// the program Windows opens `ext` (".mkv") with, as a ProgId
QString currentDefault(const QString &ext)
{
    static const CLSID clsid = {0x591209c7, 0x767b, 0x42b2, {0x9f, 0xba, 0x44, 0xee, 0x46, 0x15, 0xf2, 0xc7}};
    static const IID iid = {0x4e530b0a, 0xe611, 0x4c77, {0xa3, 0xac, 0x90, 0x31, 0xd0, 0x22, 0x28, 0x1b}};
    const HRESULT init = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    QString result;
    IApplicationAssociationRegistration *aar = nullptr;
    if (SUCCEEDED(CoCreateInstance(clsid, nullptr, CLSCTX_INPROC_SERVER, iid, reinterpret_cast<void **>(&aar)))) {
        LPWSTR progId = nullptr;
        if (SUCCEEDED(aar->QueryCurrentDefault(w(ext).c_str(), AT_FILEEXTENSION, AL_EFFECTIVE, &progId)) && progId) {
            result = QString::fromWCharArray(progId);
            CoTaskMemFree(progId);
        }
        aar->Release();
    }
    if (SUCCEEDED(init))
        CoUninitialize();
    return result;
}

QString currentUserSid()
{
    HANDLE token = nullptr;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token))
        return QString();
    QString sid;
    DWORD size = 0;
    GetTokenInformation(token, TokenUser, nullptr, 0, &size);
    QByteArray buffer(int(size), 0);
    if (size && GetTokenInformation(token, TokenUser, buffer.data(), size, &size)) {
        LPWSTR text = nullptr;
        if (ConvertSidToStringSidW(reinterpret_cast<TOKEN_USER *>(buffer.data())->User.Sid, &text)) {
            sid = QString::fromWCharArray(text);
            LocalFree(text);
        }
    }
    CloseHandle(token);
    return sid;
}

bool sameMinute(const SYSTEMTIME &a, const SYSTEMTIME &b)
{
    return a.wYear == b.wYear && a.wMonth == b.wMonth && a.wDay == b.wDay && a.wHour == b.wHour && a.wMinute == b.wMinute;
}

// Windows 11 with the newer protection keeps the choices in "UserChoiceLatest"
// keys, which only Windows itself can write: apps cannot set defaults there
bool usesProtectedChoices()
{
    for (const char *ext : {".mp4", ".mkv", ".mp3", ".html", ".pdf", ".txt", ".jpg", ".png", ".zip"})
        if (keyExists(kFileExts + QLatin1String(ext) + QStringLiteral("\\UserChoiceLatest")))
            return true;
    return false;
}

// Windows Home: no policies (its own list of default apps among them)
bool homeEdition()
{
    wchar_t buf[128];
    DWORD size = sizeof(buf);
    if (RegGetValueW(HKEY_LOCAL_MACHINE, L"SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion", L"EditionID",
                     RRF_RT_REG_SZ, nullptr, buf, &size) != ERROR_SUCCESS)
        return false;
    return QString::fromWCharArray(buf).startsWith(u"Core");
}

// the user's choice of program for `ext`, written the way Windows' own
// Settings write it: the key (which denies changes) is recreated with the
// ProgId and its hash, within the minute the hash is made for
bool writeUserChoice(const QString &ext, const QString &progId, const QString &sid)
{
    SYSTEMTIME now;
    GetSystemTime(&now);
    if (now.wSecond >= 58) { // too close to the next minute
        QThread::msleep(2200);
        GetSystemTime(&now);
    }
    SYSTEMTIME minute = now;
    minute.wSecond = 0;
    minute.wMilliseconds = 0;
    FILETIME ft;
    if (!SystemTimeToFileTime(&minute, &ft))
        return false;
    const QString hash = UserChoice::hash(UserChoice::input(ext, sid, progId, ft.dwHighDateTime, ft.dwLowDateTime));
    if (hash.isEmpty())
        return false;

    HKEY assoc = nullptr;
    if (RegCreateKeyExW(HKEY_CURRENT_USER, w(kFileExts + ext).c_str(), 0, nullptr, 0, KEY_READ | KEY_WRITE, nullptr, &assoc, nullptr) != ERROR_SUCCESS)
        return false;
    const LONG removed = RegDeleteKeyW(assoc, L"UserChoice");
    if (removed != ERROR_SUCCESS && removed != ERROR_FILE_NOT_FOUND) {
        RegCloseKey(assoc);
        return false;
    }
    HKEY choice = nullptr;
    bool ok = RegCreateKeyExW(assoc, L"UserChoice", 0, nullptr, 0, KEY_READ | KEY_WRITE, nullptr, &choice, nullptr) == ERROR_SUCCESS;
    if (ok) {
        const std::wstring p = w(progId), h = w(hash);
        ok = RegSetValueExW(choice, L"ProgId", 0, REG_SZ, reinterpret_cast<const BYTE *>(p.c_str()), DWORD((p.size() + 1) * 2)) == ERROR_SUCCESS
             && RegSetValueExW(choice, L"Hash", 0, REG_SZ, reinterpret_cast<const BYTE *>(h.c_str()), DWORD((h.size() + 1) * 2)) == ERROR_SUCCESS;
        RegCloseKey(choice);
    }
    SYSTEMTIME after;
    GetSystemTime(&after);
    if (ok && !sameMinute(now, after)) { // the minute changed while writing
        RegDeleteKeyW(assoc, L"UserChoice");
        ok = false;
    }
    RegCloseKey(assoc);
    return ok;
}

// a ProgId that opens with ARIS (its types, or "Open with" → ARIS.exe)
bool isVisiv(const QString &progId)
{
    return progId.startsWith(u"ARIS.") || progId.endsWith(u"ARIS.exe", Qt::CaseInsensitive);
}

// ".ts" is also TypeScript: while a code editor opens it, it stays with it
bool keptByEditor(const QString &ext, const QString &current)
{
    if (ext.compare(u".ts", Qt::CaseInsensitive) != 0 || current.isEmpty())
        return false;
    for (const char *editor : {"Code", "TypeScript", "JetBrains", "WebStorm", "Sublime", "Notepad", "txtfile",
                               "Atom", "Zed", "Cursor", "VisualStudio", "Fleet", "Nova"})
        if (current.contains(QLatin1String(editor), Qt::CaseInsensitive))
            return true;
    return false;
}

// the choice for `ext`, written and confirmed by Windows itself; when Windows
// does not take it, the previous program is put back
bool tryChoice(const QString &ext, const QString &progId, const QString &sid, const QString &previous)
{
    // Windows 11 keeps this type's choice where only Windows writes
    if (keyExists(kFileExts + ext + QStringLiteral("\\UserChoiceLatest")))
        return false;
    const bool written = writeUserChoice(ext, progId, sid);
    if (written && isVisiv(currentDefault(ext)))
        return true;
    if (written) {
        RegDeleteKeyW(HKEY_CURRENT_USER, w(kFileExts + ext + QStringLiteral("\\UserChoice")).c_str());
        if (!previous.isEmpty())
            writeUserChoice(ext, previous, sid);
    }
    return false;
}

struct DefaultsResult
{
    int done = 0;
    QStringList missing; // ".ext" that still open with another program
};

// makes ARIS the default for every type it plays, checking each one with
// Windows. `only`: just the types whose current ProgId starts with it (VLQD's
// choices move to ARIS). A type that fails is tried again once at the end
// (the minute of the hash may have turned meanwhile).
DefaultsResult setDefaults(const QString &only = QString())
{
    DefaultsResult r;
    const QString sid = currentUserSid();
    const bool canWrite = !sid.isEmpty() && !usesProtectedChoices();
    struct Pending { QString ext, progId, previous; };
    QList<Pending> again;
    for (const Kind &k : kinds()) {
        for (const QString &e : k.exts) {
            const QString ext = QLatin1Char('.') + e;
            const QString current = currentDefault(ext);
            if (isVisiv(current)) {
                ++r.done;
                continue;
            }
            if (!only.isEmpty() && !current.startsWith(only))
                continue;
            if (keptByEditor(ext, current))
                continue;
            if (canWrite && tryChoice(ext, k.progId, sid, current)) {
                ++r.done;
                continue;
            }
            again.append({ext, k.progId, current});
        }
    }
    for (const Pending &p : std::as_const(again)) {
        if (canWrite && tryChoice(p.ext, p.progId, sid, p.previous))
            ++r.done;
        else
            r.missing.append(p.ext);
    }
    return r;
}

} // namespace
#else
namespace {
const QStringList &mimeTypes()
{
    static const QStringList mimes{
        "video/mp4", "video/x-matroska", "video/webm", "video/quicktime", "video/x-msvideo", "video/mpeg",
        "video/x-flv", "video/x-ms-wmv", "video/3gpp", "video/ogg", "video/mp2t", "video/x-m4v",
        "audio/mpeg", "audio/flac", "audio/x-flac", "audio/mp4", "audio/aac", "audio/ogg", "audio/opus",
        "audio/x-wav", "audio/wav", "audio/x-ms-wma", "audio/x-matroska", "audio/x-ape", "audio/x-wavpack",
        "audio/x-m4a", "audio/x-aiff", "application/x-mpegurl", "audio/x-mpegurl", "audio/x-scpls",
        "application/vnd.apple.mpegurl",
        "video/x-ogm+ogg", "video/x-theora+ogg", "video/x-flic", "video/dv", "video/mp2t", "video/vnd.avi",
        "video/x-ms-asf", "video/vnd.rn-realvideo", "video/x-matroska-3d", "video/mj2", "video/x-mjpeg",
        "audio/x-vorbis+ogg", "audio/x-opus+ogg", "audio/x-flac+ogg", "audio/x-speex+ogg", "audio/x-tta",
        "audio/x-musepack", "audio/x-dsf", "audio/x-dff", "audio/x-aiffc", "audio/amr", "audio/x-caf",
        "audio/vnd.rn-realaudio", "audio/ac3", "audio/vnd.dts", "audio/vnd.dts.hd", "audio/x-m4b",
        "audio/x-mpegurl", "audio/mpegurl", "audio/x-wavpack", "audio/basic", "audio/midi", "audio/webm",
        "application/x-cue", "application/xspf+xml"};
    return mimes;
}

QString applications() { return QStandardPaths::writableLocation(QStandardPaths::ApplicationsLocation); }

bool setXdgDefaults()
{
    QStringList args{QStringLiteral("default"), QStringLiteral("aris.desktop")};
    args += mimeTypes();
    return QProcess::execute(QStringLiteral("xdg-mime"), args) == 0;
}
} // namespace
#endif

Associations::Associations(QObject *parent)
    : QObject(parent)
{
}

bool Associations::registered() const
{
#ifdef Q_OS_WIN
    wchar_t buf[512];
    DWORD size = sizeof(buf);
    return RegGetValueW(HKEY_CURRENT_USER, kRegisteredApps, L"ARIS", RRF_RT_REG_SZ, nullptr, buf, &size) == ERROR_SUCCESS;
#else
    return QFile::exists(applications() + QStringLiteral("/aris.desktop"));
#endif
}

bool Associations::isDefault() const
{
#ifdef Q_OS_WIN
    for (const char *ext : {".mp4", ".mkv", ".mp3"})
        if (!isVisiv(currentDefault(QLatin1String(ext))))
            return false;
    return true;
#else
    if (!registered())
        return false;
    QProcess p;
    p.start(QStringLiteral("xdg-mime"), {QStringLiteral("query"), QStringLiteral("default"), QStringLiteral("video/mp4")});
    return p.waitForFinished(2000) && p.readAllStandardOutput().trimmed() == "aris.desktop";
#endif
}

QVariantMap Associations::coverage() const
{
    QVariantMap out;
#ifdef Q_OS_WIN
    int total = 0, done = 0;
    QStringList missing;
    for (const Kind &k : kinds()) {
        for (const QString &e : k.exts) {
            const QString ext = QLatin1Char('.') + e;
            const QString current = currentDefault(ext);
            if (keptByEditor(ext, current))
                continue;
            ++total;
            if (isVisiv(current))
                ++done;
            else
                missing.append(ext);
        }
    }
    out.insert(QStringLiteral("total"), total);
    out.insert(QStringLiteral("done"), done);
    out.insert(QStringLiteral("missing"), missing);
#else
    const bool all = isDefault();
    out.insert(QStringLiteral("total"), int(mimeTypes().size()));
    out.insert(QStringLiteral("done"), all ? int(mimeTypes().size()) : 0);
    out.insert(QStringLiteral("missing"), QStringList());
#endif
    return out;
}

bool Associations::windowsKeepsChoices() const
{
#ifdef Q_OS_WIN
    return usesProtectedChoices();
#else
    return false;
#endif
}

QString Associations::applyAtSignIn()
{
    return applyPolicy(nullptr);
}

QString Associations::applyPolicy(bool *applied)
{
    if (applied)
        *applied = false;
#ifdef Q_OS_WIN
    const wchar_t policyKey[] = L"SOFTWARE\\Policies\\Microsoft\\Windows\\System";
    const QString programData = QString::fromLocal8Bit(qgetenv("ProgramData"));
    if (programData.isEmpty())
        return tr("Windows did not say where to keep the list.");
    const QString dest = QDir::toNativeSeparators(programData + QStringLiteral("/ARIS/DefaultAssociations.xml"));
    // a list of the PC's administrator (or its company) is theirs to keep
    {
        wchar_t buf[1024];
        DWORD size = sizeof(buf);
        if (RegGetValueW(HKEY_LOCAL_MACHINE, policyKey, L"DefaultAssociationsConfiguration", RRF_RT_REG_SZ, nullptr, buf, &size) == ERROR_SUCCESS) {
            const QString current = QString::fromWCharArray(buf);
            if (!current.isEmpty() && current.compare(dest, Qt::CaseInsensitive) != 0)
                return tr("This PC already has a list of default apps, set by its administrator: Aris leaves it alone.");
        }
    }
    if (!registerTypes())
        return tr("Windows did not accept the registration.");

    // the list: every type (".ts" stays with a code editor that has it);
    // "Suggested": applied once per version, then the choices are the user's
    QSettings store;
    const qint64 version = std::max<qint64>(store.value(QStringLiteral("associations/policyVersion"), 0).toLongLong() + 1,
                                            QDateTime::currentSecsSinceEpoch() / 60);
    QString xml;
    QTextStream out(&xml);
    out << "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\r\n<DefaultAssociations Version=\"" << version << "\">\r\n";
    int count = 0;
    for (const Kind &k : kinds()) {
        for (const QString &e : k.exts) {
            const QString ext = QLatin1Char('.') + e;
            if (keptByEditor(ext, currentDefault(ext)))
                continue;
            out << "  <Association Identifier=\"" << ext << "\" ProgId=\"" << k.progId
                << "\" ApplicationName=\"ARIS\" Suggested=\"true\" />\r\n";
            ++count;
        }
    }
    out << "</DefaultAssociations>\r\n";
    out.flush();
    const QString temp = QDir::toNativeSeparators(QStandardPaths::writableLocation(QStandardPaths::TempLocation)
                                                  + QStringLiteral("/ARIS-DefaultAssociations.xml"));
    {
        QFile f(temp);
        if (!f.open(QIODevice::WriteOnly | QIODevice::Truncate))
            return tr("The list could not be written.");
        f.write(xml.toUtf8());
    }

    // as administrator: the list where only administrators change it, and
    // Windows told where it is (the policy's other values stay)
    const auto quoted = [](QString s) { return QLatin1Char('\'') + s.replace(QLatin1Char('\''), QStringLiteral("''")) + QLatin1Char('\''); };
    const QString script =
        QStringLiteral("$ErrorActionPreference='Stop';"
                       "$d=%1; $k='HKLM:\\SOFTWARE\\Policies\\Microsoft\\Windows\\System';"
                       "New-Item -ItemType Directory -Force -Path (Split-Path -Parent $d) | Out-Null;"
                       "Copy-Item -LiteralPath %2 -Destination $d -Force;"
                       "if (-not (Test-Path $k)) { New-Item -Path $k -Force | Out-Null };"
                       "New-ItemProperty -Path $k -Name DefaultAssociationsConfiguration -Value $d -PropertyType String -Force | Out-Null")
            .arg(quoted(dest), quoted(temp));
    const QByteArray encoded = QByteArray(reinterpret_cast<const char *>(script.utf16()), int(script.size() * 2)).toBase64();
    const std::wstring params = w(QStringLiteral("-NoProfile -NonInteractive -WindowStyle Hidden -EncodedCommand ")
                                  + QString::fromLatin1(encoded));
    SHELLEXECUTEINFOW info = {};
    info.cbSize = sizeof(info);
    info.fMask = SEE_MASK_NOCLOSEPROCESS | SEE_MASK_NOASYNC;
    info.lpVerb = L"runas";
    info.lpFile = L"powershell.exe";
    info.lpParameters = params.c_str();
    info.nShow = SW_HIDE;
    if (!ShellExecuteExW(&info)) {
        QFile::remove(temp);
        return GetLastError() == ERROR_CANCELLED ? tr("Nothing changed: Windows did not get the administrator's permission.")
                                                 : tr("Windows could not ask for the administrator's permission.");
    }
    DWORD code = 1;
    if (info.hProcess) {
        WaitForSingleObject(info.hProcess, 60000);
        GetExitCodeProcess(info.hProcess, &code);
        CloseHandle(info.hProcess);
    }
    QFile::remove(temp);
    if (code != 0)
        return tr("Windows did not take the list of default apps.");
    store.setValue(QStringLiteral("associations/policyVersion"), version);
    if (applied)
        *applied = true;
    return tr("Done: Windows gives Aris all %1 types the next time you sign in (sign out and in again, or restart). "
              "You can still change any of them afterwards.").arg(count);
#else
    return makeDefault();
#endif
}

void Associations::openSystemSettings() const
{
#ifdef Q_OS_WIN
    QDesktopServices::openUrl(QUrl(QStringLiteral("ms-settings:defaultapps?registeredAppUser=ARIS")));
#else
    QProcess::startDetached(QStringLiteral("xdg-open"), {QStringLiteral("settings://default-apps")});
#endif
}

bool Associations::registerTypes()
{
#ifdef Q_OS_WIN
    removeLegacyRegistration();

    const QString exe = QDir::toNativeSeparators(QCoreApplication::applicationFilePath());
    const QString open = QStringLiteral("\"%1\" \"%2\"").arg(exe, QStringLiteral("%1"));
    const QString enqueue = QStringLiteral("\"%1\" --enqueue \"%2\"").arg(exe, QStringLiteral("%1"));
    const QString icon = QStringLiteral("\"%1\",0").arg(exe);
    const QString app = kClasses + QStringLiteral("Applications\\ARIS.exe");
    const QString toasts = QStringLiteral("Software\\Microsoft\\Windows\\CurrentVersion\\ApplicationAssociationToasts");

    bool ok = true;
    for (const Kind &k : kinds()) {
        const QString key = kClasses + k.progId;
        const QString friendly = QStringLiteral("%1 (Aris)").arg(tr(k.name));
        ok &= setString(key, {}, friendly);
        setString(key, QStringLiteral("FriendlyTypeName"), friendly);
        setString(key + QStringLiteral("\\DefaultIcon"), {}, icon);
        setString(key + QStringLiteral("\\shell"), {}, QStringLiteral("open"));
        setString(key + QStringLiteral("\\shell\\open"), QStringLiteral("MultiSelectModel"), QStringLiteral("Player"));
        ok &= setString(key + QStringLiteral("\\shell\\open\\command"), {}, open);
        setString(key + QStringLiteral("\\shell\\enqueue"), {}, tr("Add to Aris Queue"));
        setString(key + QStringLiteral("\\shell\\enqueue"), QStringLiteral("MultiSelectModel"), QStringLiteral("Player"));
        setString(key + QStringLiteral("\\shell\\enqueue\\command"), {}, enqueue);

        for (const QString &ext : k.exts) {
            const QString dotted = QLatin1Char('.') + ext;
            setString(kClasses + dotted + QStringLiteral("\\OpenWithProgids"), k.progId, QString());
            setString(app + QStringLiteral("\\SupportedTypes"), dotted, QString());
            setString(kCapabilities + QStringLiteral("\\FileAssociations"), dotted, k.progId);
            // no "a new app can open this" notification for each type
            setDword(toasts, k.progId + QLatin1Char('_') + dotted, 0);
        }
    }
    // magnet links: offered in Default apps, never taken from a torrent client
    {
        const QString magnet = kClasses + QStringLiteral("ARIS.Magnet");
        setString(magnet, {}, tr("Magnet link (Aris)"));
        setString(magnet, QStringLiteral("URL Protocol"), QString());
        setString(magnet + QStringLiteral("\\DefaultIcon"), {}, icon);
        setString(magnet + QStringLiteral("\\shell\\open\\command"), {}, open);
        setString(kCapabilities + QStringLiteral("\\URLAssociations"), QStringLiteral("magnet"), QStringLiteral("ARIS.Magnet"));
    }
    setString(app, QStringLiteral("FriendlyAppName"), QStringLiteral("Aris Player"));
    setString(app + QStringLiteral("\\DefaultIcon"), {}, icon);
    setString(app + QStringLiteral("\\shell\\open\\command"), {}, open);

    setString(kCapabilities, QStringLiteral("ApplicationName"), QStringLiteral("Aris Player"));
    setString(kCapabilities, QStringLiteral("ApplicationDescription"), tr("Video and music player"));
    setString(kCapabilities, QStringLiteral("ApplicationIcon"), icon);
    ok &= setString(QString::fromWCharArray(kRegisteredApps), QStringLiteral("ARIS"), kCapabilities);
    return ok;
#else
    // freedesktop: a .desktop file of its own (VISIV's stays)
    const QString dir = applications();
    QDir().mkpath(dir);
    QFile desktop(dir + QStringLiteral("/aris.desktop"));
    if (!desktop.open(QIODevice::WriteOnly | QIODevice::Truncate))
        return false;
    const QString exe = QCoreApplication::applicationFilePath();
    desktop.write(QStringLiteral(
        "[Desktop Entry]\nType=Application\nName=Aris Player\nGenericName=Media Player\n"
        "Comment=Video and music player\nExec=\"%1\" %U\nIcon=aris\nTerminal=false\n"
        "Categories=AudioVideo;Player;Video;Audio;\nMimeType=%2;\n"
        "Actions=Enqueue;\n\n[Desktop Action Enqueue]\nName=Add to Aris Queue\nExec=\"%1\" --enqueue %U\n")
                      .arg(exe, (mimeTypes() + QStringList{QStringLiteral("application/x-bittorrent"),
                                                           QStringLiteral("x-scheme-handler/magnet"),
                                                           QStringLiteral("x-scheme-handler/aris")})
                                    .join(QLatin1Char(';'))).toUtf8());
    desktop.close();
    QProcess::execute(QStringLiteral("update-desktop-database"), {dir});
    return true;
#endif
}

QString Associations::makeDefault()
{
    const bool ok = registerTypes();
#ifdef Q_OS_WIN
    const DefaultsResult r = ok ? setDefaults() : DefaultsResult{};
    SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST | SHCNF_FLUSHNOWAIT, nullptr, nullptr);
    emit changed();
    if (!ok)
        return tr("Windows did not accept the registration.");
    const int total = r.done + int(r.missing.size());
    if (r.missing.isEmpty())
        return tr("Done: Aris opens all %1 types of videos, music and playlists.").arg(total);
    // Windows 11's newer protection: its own list of default apps, applied
    // at the next sign-in (not on Home editions, which have no policies)
    if (usesProtectedChoices() && !homeEdition()) {
        bool applied = false;
        const QString message = applyPolicy(&applied);
        if (applied)
            return message;
    }
    // Windows has the last word: its page for ARIS has a "Set default"
    // button that takes every type at once
    QDesktopServices::openUrl(QUrl(QStringLiteral("ms-settings:defaultapps?registeredAppUser=ARIS")));
    if (r.done > 0)
        return tr("Aris opens %1 of %2 types. Windows keeps the choice of the rest to itself: press “Set default” "
                  "at the top of the window that opens to give Aris all of them.").arg(r.done).arg(total);
    return tr("This Windows only lets you choose in its Settings: press “Set default” at the top of the window "
              "that opens and Aris opens every type.");
#else
    const bool set = ok && setXdgDefaults();
    emit changed();
    if (!ok)
        return tr("Could not register Aris.");
    return set ? tr("Done: Aris opens your videos and music.") : tr("Registered; set the defaults in your desktop settings.");
#endif
}

void Associations::registerLinks()
{
#ifdef Q_OS_WIN
    const QString exe = QDir::toNativeSeparators(QCoreApplication::applicationFilePath());
    const QString open = QStringLiteral("\"%1\" \"%2\"").arg(exe, QStringLiteral("%1"));
    const QString key = kClasses + QStringLiteral("aris");
    // and its own add-ons' files (.arise; .arisaddon, their first name): opened by ARIS, which installs them
    const QString addon = kClasses + QStringLiteral("ARIS.Addon");
    const auto current = [](const QString &k) {
        wchar_t buf[1024];
        DWORD size = sizeof(buf);
        return RegGetValueW(HKEY_CURRENT_USER, w(k + QStringLiteral("\\shell\\open\\command")).c_str(), nullptr, RRF_RT_REG_SZ,
                            nullptr, buf, &size) == ERROR_SUCCESS ? QString::fromWCharArray(buf) : QString();
    };
    // (already so: nothing written)
    wchar_t progId[64];
    DWORD progSize = sizeof(progId);
    const auto isOurs = [](const QString &ext, const QString &what) {
        wchar_t id[64];
        DWORD size = sizeof(id);
        return RegGetValueW(HKEY_CURRENT_USER, w(kClasses + ext).c_str(), nullptr, RRF_RT_REG_SZ, nullptr, id, &size) == ERROR_SUCCESS
               && QString::fromWCharArray(id) == what;
    };
    // and the moods people share (.arismood)
    const QString mood = kClasses + QStringLiteral("ARIS.Mood");
    if (current(mood) != open || !isOurs(QStringLiteral(".arismood"), QStringLiteral("ARIS.Mood"))) {
        setString(mood, {}, QStringLiteral("Aris mood"));
        setString(mood + QStringLiteral("\\DefaultIcon"), {}, QStringLiteral("\"%1\",0").arg(exe));
        setString(mood + QStringLiteral("\\shell\\open\\command"), {}, open);
        setString(kClasses + QStringLiteral(".arismood"), {}, QStringLiteral("ARIS.Mood"));
        SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST | SHCNF_FLUSHNOWAIT, nullptr, nullptr);
    }
    const bool ariseOurs = RegGetValueW(HKEY_CURRENT_USER, w(kClasses + QStringLiteral(".arise")).c_str(), nullptr, RRF_RT_REG_SZ,
                                        nullptr, progId, &progSize) == ERROR_SUCCESS && QString::fromWCharArray(progId) == u"ARIS.Addon";
    if (current(key) == open && current(addon) == open && ariseOurs)
        return;
    setString(key, {}, QStringLiteral("URL:ARIS"));
    setString(key, QStringLiteral("URL Protocol"), QString());
    setString(key + QStringLiteral("\\DefaultIcon"), {}, QStringLiteral("\"%1\",0").arg(exe));
    setString(key + QStringLiteral("\\shell\\open\\command"), {}, open);
    setString(addon, {}, QStringLiteral("Aris add-on"));
    setString(addon + QStringLiteral("\\DefaultIcon"), {}, QStringLiteral("\"%1\",0").arg(exe));
    setString(addon + QStringLiteral("\\shell\\open\\command"), {}, open);
    for (const QString &ext : {QStringLiteral(".arise"), QStringLiteral(".arisaddon")}) {
        setString(kClasses + ext, {}, QStringLiteral("ARIS.Addon"));
        setString(kClasses + ext, QStringLiteral("Content Type"), QStringLiteral("application/x-arise"));
    }
    SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST | SHCNF_FLUSHNOWAIT, nullptr, nullptr);
#endif
}

void Associations::refreshRegistration()
{
#ifdef Q_OS_WIN
    // (what VISIV opens stays VISIV's: ARIS takes nothing over)
    registerTypes();
    SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST | SHCNF_FLUSHNOWAIT, nullptr, nullptr);
#else
    registerTypes();
#endif
    emit changed();
}

void Associations::unregister()
{
#ifdef Q_OS_WIN
    for (const Kind &k : kinds()) {
        deleteTree(kClasses + k.progId);
        for (const QString &ext : k.exts)
            deleteValue(kClasses + QLatin1Char('.') + ext + QStringLiteral("\\OpenWithProgids"), k.progId);
    }
    deleteTree(kClasses + QStringLiteral("Applications\\ARIS.exe"));
    deleteTree(kClasses + QStringLiteral("ARIS.Addon"));
    deleteTree(kClasses + QStringLiteral(".arise"));
    deleteTree(kClasses + QStringLiteral(".arisaddon"));
    deleteTree(kClasses + QStringLiteral("ARIS.Mood"));
    deleteTree(kClasses + QStringLiteral(".arismood"));
    deleteTree(kCapabilities);
    deleteValue(QString::fromWCharArray(kRegisteredApps), QStringLiteral("ARIS"));
    removeLegacyRegistration();
    SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST | SHCNF_FLUSHNOWAIT, nullptr, nullptr);
#else
    QFile::remove(applications() + QStringLiteral("/aris.desktop"));
#endif
    emit changed();
}
