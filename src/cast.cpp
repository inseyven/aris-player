// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "cast.h"
#include "http.h"
#include "mpvplayer.h"
#include "torrents.h"

#include <QCoreApplication>
#include <QCryptographicHash>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QLoggingCategory>
#include <QMutex>
#include <QPointer>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSet>
#include <QSettings>
#include <QXmlStreamReader>

#include <gnutls/gnutls.h>

extern "C" {
#include <libavcodec/avcodec.h>
#include <libavformat/avformat.h>
}
// (FFmpeg 7 made the buffer of a write callback const)
#if LIBAVFORMAT_VERSION_MAJOR >= 61
#define VISIV_AVIO_WRITE_BUF const uint8_t
#else
#define VISIV_AVIO_WRITE_BUF uint8_t
#endif

#include <atomic>
#include <chrono>
#include <functional>
#include <cstring>
#include <deque>
#include <map>
#include <mutex>
#include <thread>

#ifdef Q_OS_WIN
#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
using socklen = int;
using sock_t = SOCKET;
static constexpr sock_t kNoSocket = INVALID_SOCKET;
static void closeSocket(sock_t s) { closesocket(s); }
#else
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>
using socklen = socklen_t;
using sock_t = int;
static constexpr sock_t kNoSocket = -1;
static void closeSocket(sock_t s) { ::close(s); }
#endif

Q_LOGGING_CATEGORY(lcCast, "visiv.cast")

namespace {

// ---- sockets ------------------------------------------------------------------

void netInit()
{
#ifdef Q_OS_WIN
    static const bool done = [] {
        WSADATA data;
        return WSAStartup(MAKEWORD(2, 2), &data) == 0;
    }();
    Q_UNUSED(done);
#endif
}

void setTimeouts(sock_t s, int ms)
{
#ifdef Q_OS_WIN
    DWORD t = DWORD(ms);
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, reinterpret_cast<const char *>(&t), sizeof(t));
    setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, reinterpret_cast<const char *>(&t), sizeof(t));
#else
    timeval t{ms / 1000, (ms % 1000) * 1000};
    setsockopt(s, SOL_SOCKET, SO_RCVTIMEO, &t, sizeof(t));
    setsockopt(s, SOL_SOCKET, SO_SNDTIMEO, &t, sizeof(t));
#endif
}

bool sendAll(sock_t s, const char *data, qint64 size)
{
    while (size > 0) {
        const int n = int(::send(s, data, int(std::min<qint64>(size, 1 << 20)), 0));
        if (n <= 0)
            return false;
        data += n;
        size -= n;
    }
    return true;
}

// the address of this computer the device can reach it at (the one its
// packets would leave from)
QString localAddressToward(const QString &host)
{
    netInit();
    sock_t s = ::socket(AF_INET, SOCK_DGRAM, 0);
    if (s == kNoSocket)
        return {};
    sockaddr_in to{};
    to.sin_family = AF_INET;
    to.sin_port = htons(9);
    inet_pton(AF_INET, host.toLatin1().constData(), &to.sin_addr);
    QString out;
    if (::connect(s, reinterpret_cast<sockaddr *>(&to), sizeof(to)) == 0) {
        sockaddr_in me{};
        socklen len = sizeof(me);
        if (getsockname(s, reinterpret_cast<sockaddr *>(&me), &len) == 0) {
            char buf[INET_ADDRSTRLEN] = {};
            inet_ntop(AF_INET, &me.sin_addr, buf, sizeof(buf));
            out = QString::fromLatin1(buf);
        }
    }
    closeSocket(s);
    return out;
}

// this computer's network connections that can reach a local network (up,
// not the loopback, with an IPv4 address): a search is sent through each, as
// Windows sends multicast through one only (often a virtual adapter of WSL,
// Hyper-V or a VPN, where no TV listens)
struct LocalInterface
{
    QString name;
    in_addr address{};
};

QList<LocalInterface> localInterfaces()
{
    QList<LocalInterface> out;
#ifdef Q_OS_WIN
    ULONG size = 32 * 1024;
    QByteArray buffer;
    ULONG result = ERROR_BUFFER_OVERFLOW;
    for (int tries = 0; tries < 3 && result == ERROR_BUFFER_OVERFLOW; ++tries) {
        buffer.resize(int(size));
        result = GetAdaptersAddresses(AF_INET, GAA_FLAG_SKIP_ANYCAST | GAA_FLAG_SKIP_MULTICAST | GAA_FLAG_SKIP_DNS_SERVER,
                                      nullptr, reinterpret_cast<IP_ADAPTER_ADDRESSES *>(buffer.data()), &size);
    }
    if (result != NO_ERROR)
        return out;
    for (auto *a = reinterpret_cast<IP_ADAPTER_ADDRESSES *>(buffer.data()); a; a = a->Next) {
        if (a->OperStatus != IfOperStatusUp || a->IfType == IF_TYPE_SOFTWARE_LOOPBACK || (a->Flags & IP_ADAPTER_NO_MULTICAST))
            continue;
        for (auto *u = a->FirstUnicastAddress; u; u = u->Next) {
            if (!u->Address.lpSockaddr || u->Address.lpSockaddr->sa_family != AF_INET)
                continue;
            LocalInterface i;
            i.name = QString::fromWCharArray(a->FriendlyName);
            i.address = reinterpret_cast<sockaddr_in *>(u->Address.lpSockaddr)->sin_addr;
            out.append(i);
        }
    }
#else
    ifaddrs *list = nullptr;
    if (getifaddrs(&list) != 0)
        return out;
    for (ifaddrs *a = list; a; a = a->ifa_next) {
        if (!a->ifa_addr || a->ifa_addr->sa_family != AF_INET || !(a->ifa_flags & IFF_UP) || (a->ifa_flags & IFF_LOOPBACK))
            continue;
        LocalInterface i;
        i.name = QString::fromLocal8Bit(a->ifa_name);
        i.address = reinterpret_cast<sockaddr_in *>(a->ifa_addr)->sin_addr;
        out.append(i);
    }
    freeifaddrs(list);
#endif
    // (a self-assigned address, 169.254.x: no network behind it)
    out.removeIf([](const LocalInterface &i) { return (ntohl(i.address.s_addr) >> 16) == 0xA9FE; });
    return out;
}

QString addressText(const in_addr &a)
{
    char buf[INET_ADDRSTRLEN] = {};
    inet_ntop(AF_INET, &a, buf, sizeof(buf));
    return QString::fromLatin1(buf);
}

// sends `packets` to a multicast group through every connection of this
// computer and gathers the answers for `ms` (answers come back to the socket
// they were sent from). `asked`: the connections it went through, for the log
QList<QPair<QByteArray, QString>> askAround(const QList<QByteArray> &packets, const char *group, int port, int ms, int repeat,
                                            QStringList *asked = nullptr)
{
    netInit();
    QList<QPair<QByteArray, QString>> out;
    QList<LocalInterface> interfaces = localInterfaces();
    // (none found: the system's choice, as before)
    const bool systemChoice = interfaces.isEmpty();
    if (systemChoice)
        interfaces.append(LocalInterface{QStringLiteral("default"), in_addr{}});
    QList<sock_t> sockets;
    for (const LocalInterface &i : interfaces) {
        sock_t s = ::socket(AF_INET, SOCK_DGRAM, 0);
        if (s == kNoSocket)
            continue;
        sockaddr_in me{};
        me.sin_family = AF_INET;
        me.sin_addr = i.address;
        if (::bind(s, reinterpret_cast<sockaddr *>(&me), sizeof(me)) != 0) {
            closeSocket(s);
            continue;
        }
        const unsigned char ttl = 2;
        setsockopt(s, IPPROTO_IP, IP_MULTICAST_TTL, reinterpret_cast<const char *>(&ttl), sizeof(ttl));
        if (!systemChoice)
            setsockopt(s, IPPROTO_IP, IP_MULTICAST_IF, reinterpret_cast<const char *>(&i.address), sizeof(i.address));
        sockets.append(s);
        if (asked)
            asked->append(systemChoice ? i.name : QStringLiteral("%1 (%2)").arg(i.name, addressText(i.address)));
    }
    sockaddr_in to{};
    to.sin_family = AF_INET;
    to.sin_port = htons(quint16(port));
    inet_pton(AF_INET, group, &to.sin_addr);
    const auto start = std::chrono::steady_clock::now();
    int sent = 0;
    while (!sockets.isEmpty()) {
        const auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - start).count();
        if (elapsed > ms)
            break;
        // (asked again a few times: a packet can be lost)
        if (sent < repeat && elapsed >= sent * 700) {
            for (sock_t s : sockets)
                for (const QByteArray &packet : packets)
                    ::sendto(s, packet.constData(), int(packet.size()), 0, reinterpret_cast<sockaddr *>(&to), sizeof(to));
            ++sent;
        }
        fd_set ready;
        FD_ZERO(&ready);
        sock_t highest = 0;
        for (sock_t s : sockets) {
            FD_SET(s, &ready);
            highest = std::max(highest, s);
        }
        timeval wait{0, 100 * 1000};
        if (::select(int(highest + 1), &ready, nullptr, nullptr, &wait) <= 0)
            continue;
        for (sock_t s : sockets) {
            if (!FD_ISSET(s, &ready))
                continue;
            char buf[9000];
            sockaddr_in from{};
            socklen len = sizeof(from);
            const int n = int(::recvfrom(s, buf, sizeof(buf), 0, reinterpret_cast<sockaddr *>(&from), &len));
            if (n > 0)
                out.append({QByteArray(buf, n), addressText(from.sin_addr)});
        }
    }
    for (sock_t s : sockets)
        closeSocket(s);
    return out;
}

// asks one address (a TV given by its IP) directly, for `ms`
QList<QPair<QByteArray, QString>> askAt(const QList<QByteArray> &packets, const QString &host, int port, int ms)
{
    netInit();
    QList<QPair<QByteArray, QString>> out;
    sock_t s = ::socket(AF_INET, SOCK_DGRAM, 0);
    if (s == kNoSocket)
        return out;
    sockaddr_in any{};
    any.sin_family = AF_INET;
    ::bind(s, reinterpret_cast<sockaddr *>(&any), sizeof(any));
    sockaddr_in to{};
    to.sin_family = AF_INET;
    to.sin_port = htons(quint16(port));
    if (inet_pton(AF_INET, host.toLatin1().constData(), &to.sin_addr) != 1) {
        closeSocket(s);
        return out;
    }
    setTimeouts(s, 200);
    const auto start = std::chrono::steady_clock::now();
    int sent = 0;
    while (true) {
        const auto elapsed = std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now() - start).count();
        if (elapsed > ms)
            break;
        if (sent < 3 && elapsed >= sent * 600) {
            for (const QByteArray &packet : packets)
                ::sendto(s, packet.constData(), int(packet.size()), 0, reinterpret_cast<sockaddr *>(&to), sizeof(to));
            ++sent;
        }
        char buf[9000];
        sockaddr_in from{};
        socklen len = sizeof(from);
        const int n = int(::recvfrom(s, buf, sizeof(buf), 0, reinterpret_cast<sockaddr *>(&from), &len));
        if (n > 0)
            out.append({QByteArray(buf, n), addressText(from.sin_addr)});
    }
    closeSocket(s);
    return out;
}

// a header of an SSDP message ("LOCATION", "NT"...), empty when it has none
QByteArray ssdpHeader(const QByteArray &message, const QByteArray &name)
{
    for (const QByteArray &line : message.split('\n')) {
        const int colon = line.indexOf(':');
        if (colon > 0 && line.left(colon).trimmed().toLower() == name.toLower())
            return line.mid(colon + 1).trimmed();
    }
    return {};
}

QList<QByteArray> dlnaSearches()
{
    // asked in several ways: some TVs answer only one of them (a renderer by
    // its type, its AVTransport, any root device, anything); what answers is
    // then asked what it is, and only renderers stay
    QList<QByteArray> out;
    for (const char *st : {"urn:schemas-upnp-org:device:MediaRenderer:1", "urn:schemas-upnp-org:service:AVTransport:1",
                           "upnp:rootdevice", "ssdp:all"})
        out << QByteArray("M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\n"
                          "ST: ") + st + "\r\nUSER-AGENT: " + QCoreApplication::applicationName().toLatin1()
                   + "/1 UPnP/1.1\r\n\r\n";
    return out;
}

} // namespace

// SSDP's own port (1900), shared with the system's: what TVs announce by
// themselves (some only do that, and do not answer a search), and answers
// sent to that port whatever port asked (some TVs do that). It listens for
// as long as the app runs once a search has been made.
class SsdpListener
{
public:
    using Found = std::function<void(const QString &location, const QString &from, const QByteArray &kind)>;

    ~SsdpListener() { stop(); }

    bool start(Found found)
    {
        netInit();
        m_socket = ::socket(AF_INET, SOCK_DGRAM, 0);
        if (m_socket == kNoSocket)
            return false;
        const int yes = 1;
        setsockopt(m_socket, SOL_SOCKET, SO_REUSEADDR, reinterpret_cast<const char *>(&yes), sizeof(yes));
        sockaddr_in me{};
        me.sin_family = AF_INET;
        me.sin_port = htons(1900);
        if (::bind(m_socket, reinterpret_cast<sockaddr *>(&me), sizeof(me)) != 0) {
            qCWarning(lcCast) << "SSDP: port 1900 is taken: only searches are heard";
            closeSocket(m_socket);
            m_socket = kNoSocket;
            return false;
        }
        m_interfaces = localInterfaces();
        int joined = 0;
        for (const LocalInterface &i : m_interfaces) {
            ip_mreq group{};
            inet_pton(AF_INET, "239.255.255.250", &group.imr_multiaddr);
            group.imr_interface = i.address;
            if (setsockopt(m_socket, IPPROTO_IP, IP_ADD_MEMBERSHIP, reinterpret_cast<const char *>(&group), sizeof(group)) == 0)
                ++joined;
        }
        if (m_interfaces.isEmpty()) {
            ip_mreq group{};
            inet_pton(AF_INET, "239.255.255.250", &group.imr_multiaddr);
            if (setsockopt(m_socket, IPPROTO_IP, IP_ADD_MEMBERSHIP, reinterpret_cast<const char *>(&group), sizeof(group)) == 0)
                ++joined;
        }
        const unsigned char ttl = 2;
        setsockopt(m_socket, IPPROTO_IP, IP_MULTICAST_TTL, reinterpret_cast<const char *>(&ttl), sizeof(ttl));
        qCWarning(lcCast) << "SSDP: listening on port 1900," << joined << "connection(s)";
        m_run = std::make_shared<std::atomic<bool>>(true);
        auto run = m_run;
        const sock_t socket = m_socket;
        m_thread = std::thread([run, socket, found] {
            while (run->load()) {
                fd_set ready;
                FD_ZERO(&ready);
                FD_SET(socket, &ready);
                timeval wait{0, 400 * 1000};
                if (::select(int(socket + 1), &ready, nullptr, nullptr, &wait) <= 0)
                    continue;
                char buf[9000];
                sockaddr_in from{};
                socklen len = sizeof(from);
                const int n = int(::recvfrom(socket, buf, sizeof(buf), 0, reinterpret_cast<sockaddr *>(&from), &len));
                if (n <= 0)
                    continue;
                const QByteArray message(buf, n);
                // (searches of other programs: not a device)
                if (message.startsWith("M-SEARCH"))
                    continue;
                if (message.startsWith("NOTIFY") && ssdpHeader(message, "NTS") != "ssdp:alive")
                    continue;
                const QByteArray location = ssdpHeader(message, "LOCATION");
                if (location.isEmpty())
                    continue;
                const QByteArray kind = message.startsWith("NOTIFY") ? ssdpHeader(message, "NT") : ssdpHeader(message, "ST");
                found(QString::fromLatin1(location), addressText(from.sin_addr), kind);
            }
        });
        return true;
    }

    // a search sent from this port, through every connection
    void search(const QList<QByteArray> &packets)
    {
        if (m_socket == kNoSocket)
            return;
        sockaddr_in to{};
        to.sin_family = AF_INET;
        to.sin_port = htons(1900);
        inet_pton(AF_INET, "239.255.255.250", &to.sin_addr);
        std::lock_guard<std::mutex> lock(m_sending);
        const QList<LocalInterface> through = m_interfaces.isEmpty() ? QList<LocalInterface>{LocalInterface{}} : m_interfaces;
        for (const LocalInterface &i : through) {
            if (!m_interfaces.isEmpty())
                setsockopt(m_socket, IPPROTO_IP, IP_MULTICAST_IF, reinterpret_cast<const char *>(&i.address), sizeof(i.address));
            for (const QByteArray &packet : packets)
                ::sendto(m_socket, packet.constData(), int(packet.size()), 0, reinterpret_cast<sockaddr *>(&to), sizeof(to));
        }
    }

    void stop()
    {
        if (m_run)
            m_run->store(false);
        if (m_thread.joinable())
            m_thread.join();
        if (m_socket != kNoSocket)
            closeSocket(m_socket);
        m_socket = kNoSocket;
    }

private:
    sock_t m_socket = kNoSocket;
    QList<LocalInterface> m_interfaces;
    std::shared_ptr<std::atomic<bool>> m_run;
    std::thread m_thread;
    std::mutex m_sending;
};

namespace {

// ---- mDNS (Chromecast) --------------------------------------------------------

QByteArray dnsQuery(const QByteArray &name, quint16 type)
{
    QByteArray q(12, '\0');
    q[5] = 1; // one question
    for (const QByteArray &label : name.split('.')) {
        q.append(char(label.size()));
        q.append(label);
    }
    q.append('\0');
    q.append(char(type >> 8)).append(char(type & 0xff));
    q.append('\0').append('\1');
    return q;
}

// a name in a DNS message (with its compression), from `pos`; `pos` moves past it
QString dnsName(const QByteArray &m, int &pos)
{
    QStringList labels;
    int p = pos, jumps = 0;
    bool jumped = false;
    while (p < m.size() && jumps < 20) {
        const quint8 len = quint8(m[p]);
        if (len == 0) {
            ++p;
            break;
        }
        if ((len & 0xC0) == 0xC0) {
            if (p + 1 >= m.size())
                break;
            const int target = ((len & 0x3F) << 8) | quint8(m[p + 1]);
            if (!jumped)
                pos = p + 2;
            jumped = true;
            p = target;
            ++jumps;
            continue;
        }
        labels << QString::fromUtf8(m.mid(p + 1, len));
        p += 1 + len;
    }
    if (!jumped)
        pos = p;
    return labels.join(QLatin1Char('.'));
}

struct CastFound { QString name, model, host; int port = 8009; };

QList<CastFound> parseMdns(const QList<QPair<QByteArray, QString>> &answers)
{
    QHash<QString, CastFound> byInstance;
    QHash<QString, QString> addressOf; // target host name → IP
    QHash<QString, QString> targetOf;  // instance → host name
    for (const auto &[m, from] : answers) {
        if (m.size() < 12)
            continue;
        const int qd = (quint8(m[4]) << 8) | quint8(m[5]);
        const int records = ((quint8(m[6]) << 8) | quint8(m[7])) + ((quint8(m[8]) << 8) | quint8(m[9]))
                            + ((quint8(m[10]) << 8) | quint8(m[11]));
        int pos = 12;
        for (int i = 0; i < qd && pos < m.size(); ++i) {
            dnsName(m, pos);
            pos += 4;
        }
        for (int i = 0; i < records && pos + 10 <= m.size(); ++i) {
            const QString name = dnsName(m, pos);
            if (pos + 10 > m.size())
                break;
            const int type = (quint8(m[pos]) << 8) | quint8(m[pos + 1]);
            const int len = (quint8(m[pos + 8]) << 8) | quint8(m[pos + 9]);
            pos += 10;
            const int data = pos;
            if (data + len > m.size())
                break;
            if (type == 12) { // PTR: an instance
                int p = data;
                const QString instance = dnsName(m, p);
                if (instance.contains(QLatin1String("_googlecast")) && !byInstance.contains(instance)) {
                    CastFound f;
                    f.host = from;
                    byInstance.insert(instance, f);
                }
            } else if (type == 33 && len > 6) { // SRV: its port, its host
                int p = data + 6;
                CastFound &f = byInstance[name];
                f.port = (quint8(m[data + 4]) << 8) | quint8(m[data + 5]);
                targetOf.insert(name, dnsName(m, p));
                if (f.host.isEmpty())
                    f.host = from;
            } else if (type == 16) { // TXT: its name (fn=) and model (md=)
                CastFound &f = byInstance[name];
                if (f.host.isEmpty())
                    f.host = from;
                int p = data;
                while (p < data + len) {
                    const int l = quint8(m[p]);
                    const QString kv = QString::fromUtf8(m.mid(p + 1, l));
                    if (kv.startsWith(QLatin1String("fn=")))
                        f.name = kv.mid(3);
                    else if (kv.startsWith(QLatin1String("md=")))
                        f.model = kv.mid(3);
                    p += 1 + l;
                }
            } else if (type == 1 && len == 4) { // A
                addressOf.insert(name, QStringLiteral("%1.%2.%3.%4").arg(quint8(m[data])).arg(quint8(m[data + 1]))
                                           .arg(quint8(m[data + 2])).arg(quint8(m[data + 3])));
            }
            pos = data + len;
        }
    }
    QList<CastFound> out;
    for (auto it = byInstance.begin(); it != byInstance.end(); ++it) {
        CastFound f = it.value();
        const QString target = targetOf.value(it.key());
        if (addressOf.contains(target))
            f.host = addressOf.value(target);
        if (f.name.isEmpty())
            f.name = it.key().section(QLatin1Char('.'), 0, 0);
        if (!f.host.isEmpty())
            out.append(f);
    }
    return out;
}

// ---- what is served ------------------------------------------------------------

QString mimeOf(const QString &name)
{
    const QString ext = QFileInfo(name).suffix().toLower();
    static const QHash<QString, QString> types{
        {QStringLiteral("mp4"), QStringLiteral("video/mp4")}, {QStringLiteral("m4v"), QStringLiteral("video/mp4")},
        {QStringLiteral("mov"), QStringLiteral("video/quicktime")}, {QStringLiteral("mkv"), QStringLiteral("video/x-matroska")},
        {QStringLiteral("webm"), QStringLiteral("video/webm")}, {QStringLiteral("avi"), QStringLiteral("video/x-msvideo")},
        {QStringLiteral("ts"), QStringLiteral("video/mp2t")}, {QStringLiteral("m2ts"), QStringLiteral("video/mp2t")},
        {QStringLiteral("mpg"), QStringLiteral("video/mpeg")}, {QStringLiteral("wmv"), QStringLiteral("video/x-ms-wmv")},
        {QStringLiteral("mp3"), QStringLiteral("audio/mpeg")}, {QStringLiteral("flac"), QStringLiteral("audio/flac")},
        {QStringLiteral("m4a"), QStringLiteral("audio/mp4")}, {QStringLiteral("aac"), QStringLiteral("audio/aac")},
        {QStringLiteral("ogg"), QStringLiteral("audio/ogg")}, {QStringLiteral("opus"), QStringLiteral("audio/ogg")},
        {QStringLiteral("wav"), QStringLiteral("audio/wav")},
    };
    return types.value(ext, QStringLiteral("video/mp4"));
}

// What plays, with only the audio (and the subtitles) chosen here, copied
// as it is (nothing re-encoded) into Matroska while it is sent: a TV plays
// the first or "default" audio of a file, or the one of its own language,
// and DLNA has no way to tell it which. `audio`, `sub`: stream indexes of the
// file (-1: its best audio / no subtitles); from `start` seconds. `write`
// sends a piece (false: the TV went, it stops).
bool remuxTo(const QString &input, int audio, int sub, double start,
             const std::function<bool(const uint8_t *, int)> &write, const std::atomic<bool> &running)
{
    AVFormatContext *in = nullptr;
    if (avformat_open_input(&in, input.toUtf8().constData(), nullptr, nullptr) < 0) {
        qCWarning(lcCast) << "remux: cannot open" << input;
        return false;
    }
    std::unique_ptr<AVFormatContext, void (*)(AVFormatContext *)> inGuard(in, [](AVFormatContext *c) { avformat_close_input(&c); });
    if (avformat_find_stream_info(in, nullptr) < 0)
        return false;
    const int video = av_find_best_stream(in, AVMEDIA_TYPE_VIDEO, -1, -1, nullptr, 0);
    if (audio < 0 || audio >= int(in->nb_streams) || in->streams[audio]->codecpar->codec_type != AVMEDIA_TYPE_AUDIO)
        audio = av_find_best_stream(in, AVMEDIA_TYPE_AUDIO, -1, -1, nullptr, 0);
    if (sub >= int(in->nb_streams) || (sub >= 0 && in->streams[sub]->codecpar->codec_type != AVMEDIA_TYPE_SUBTITLE))
        sub = -1;

    struct Sink { const std::function<bool(const uint8_t *, int)> *write; bool failed = false; } sink{&write};
    const auto open = [&](bool withSubtitles, AVFormatContext **made, QList<int> *map) {
        AVFormatContext *out = nullptr;
        if (avformat_alloc_output_context2(&out, nullptr, "matroska", nullptr) < 0 || !out)
            return false;
        const int size = 64 * 1024;
        auto *buffer = static_cast<unsigned char *>(av_malloc(size));
        out->pb = avio_alloc_context(buffer, size, 1, &sink, nullptr,
                                     [](void *opaque, VISIV_AVIO_WRITE_BUF *data, int n) -> int {
                                         auto *k = static_cast<Sink *>(opaque);
                                         if (!(*k->write)(data, n)) {
                                             k->failed = true;
                                             return AVERROR(EIO);
                                         }
                                         return n;
                                     }, nullptr);
        out->flags |= AVFMT_FLAG_CUSTOM_IO;
        map->fill(-1, int(in->nb_streams));
        for (int index : {video, audio, withSubtitles ? sub : -1}) {
            if (index < 0)
                continue;
            AVStream *from = in->streams[index];
            AVStream *to = avformat_new_stream(out, nullptr);
            if (!to || avcodec_parameters_copy(to->codecpar, from->codecpar) < 0)
                continue;
            to->codecpar->codec_tag = 0;
            to->time_base = from->time_base;
            av_dict_copy(&to->metadata, from->metadata, 0);
            to->disposition = AV_DISPOSITION_DEFAULT;
            (*map)[index] = to->index;
        }
        AVDictionary *options = nullptr;
        // (a stream: no index at the end to wait for)
        av_dict_set(&options, "live", "1", 0);
        const int ok = avformat_write_header(out, &options);
        av_dict_free(&options);
        if (ok < 0) {
            avio_context_free(&out->pb);
            avformat_free_context(out);
            return false;
        }
        *made = out;
        return true;
    };
    AVFormatContext *out = nullptr;
    QList<int> map;
    // (subtitles Matroska cannot carry, MP4's for one: without them)
    if (!open(sub >= 0, &out, &map) && (sub < 0 || sink.failed || !open(false, &out, &map))) {
        qCWarning(lcCast) << "remux: cannot write Matroska for" << input;
        return false;
    }
    if (start > 0.5)
        av_seek_frame(in, -1, int64_t(start * AV_TIME_BASE), AVSEEK_FLAG_BACKWARD);
    // timestamps from 0 where it starts (the TV counts from there; the app adds `start`)
    int64_t origin = AV_NOPTS_VALUE;
    AVPacket *packet = av_packet_alloc();
    while (running.load() && !sink.failed && av_read_frame(in, packet) >= 0) {
        const int to = packet->stream_index < map.size() ? map[packet->stream_index] : -1;
        if (to < 0) {
            av_packet_unref(packet);
            continue;
        }
        const AVRational fromBase = in->streams[packet->stream_index]->time_base;
        const int64_t at = packet->dts != AV_NOPTS_VALUE ? packet->dts : packet->pts;
        if (origin == AV_NOPTS_VALUE && at != AV_NOPTS_VALUE)
            origin = av_rescale_q(at, fromBase, AV_TIME_BASE_Q);
        av_packet_rescale_ts(packet, fromBase, out->streams[to]->time_base);
        const int64_t shift = origin == AV_NOPTS_VALUE ? 0 : av_rescale_q(origin, AV_TIME_BASE_Q, out->streams[to]->time_base);
        if (packet->pts != AV_NOPTS_VALUE)
            packet->pts -= shift;
        if (packet->dts != AV_NOPTS_VALUE)
            packet->dts -= shift;
        if ((packet->dts != AV_NOPTS_VALUE && packet->dts < 0) || (packet->dts == AV_NOPTS_VALUE && packet->pts != AV_NOPTS_VALUE && packet->pts < 0)) {
            av_packet_unref(packet);
            continue;
        }
        packet->stream_index = to;
        packet->pos = -1;
        if (av_interleaved_write_frame(out, packet) < 0)
            break;
    }
    av_packet_free(&packet);
    if (!sink.failed)
        av_write_trailer(out);
    avio_context_free(&out->pb);
    avformat_free_context(out);
    return true;
}

// Subtitles as SRT for a TV (what most read beside a video): the text ones
// of `input` (stream `index`, or its first subtitles with -1), decoded and
// written again as SubRip, from `start` seconds on (shifted to 0 there, as
// the video sent from there). Empty: none, or pictures (Blu-ray, DVD).
QByteArray subtitlesAsSrt(const QString &input, int index, double start)
{
    AVFormatContext *in = nullptr;
    if (avformat_open_input(&in, input.toUtf8().constData(), nullptr, nullptr) < 0) {
        qCWarning(lcCast) << "subtitles: cannot open" << input;
        return {};
    }
    std::unique_ptr<AVFormatContext, void (*)(AVFormatContext *)> inGuard(in, [](AVFormatContext *c) { avformat_close_input(&c); });
    if (avformat_find_stream_info(in, nullptr) < 0)
        return {};
    if (index < 0 || index >= int(in->nb_streams) || in->streams[index]->codecpar->codec_type != AVMEDIA_TYPE_SUBTITLE)
        index = av_find_best_stream(in, AVMEDIA_TYPE_SUBTITLE, -1, -1, nullptr, 0);
    if (index < 0)
        return {};
    AVStream *stream = in->streams[index];
    const AVCodec *decoder = avcodec_find_decoder(stream->codecpar->codec_id);
    const AVCodec *encoder = avcodec_find_encoder(AV_CODEC_ID_SUBRIP);
    const AVCodecDescriptor *kind = avcodec_descriptor_get(stream->codecpar->codec_id);
    if (!decoder || !encoder || !kind || !(kind->props & AV_CODEC_PROP_TEXT_SUB))
        return {};
    std::unique_ptr<AVCodecContext, void (*)(AVCodecContext *)> dec(avcodec_alloc_context3(decoder), [](AVCodecContext *c) { avcodec_free_context(&c); });
    std::unique_ptr<AVCodecContext, void (*)(AVCodecContext *)> enc(avcodec_alloc_context3(encoder), [](AVCodecContext *c) { avcodec_free_context(&c); });
    if (!dec || !enc || avcodec_parameters_to_context(dec.get(), stream->codecpar) < 0)
        return {};
    dec->pkt_timebase = stream->time_base;
    if (avcodec_open2(dec.get(), decoder, nullptr) < 0)
        return {};
    enc->time_base = AVRational{1, 1000};
    if (dec->subtitle_header && dec->subtitle_header_size > 0) {
        enc->subtitle_header = static_cast<uint8_t *>(av_mallocz(size_t(dec->subtitle_header_size) + 1));
        memcpy(enc->subtitle_header, dec->subtitle_header, size_t(dec->subtitle_header_size));
        enc->subtitle_header_size = dec->subtitle_header_size;
    }
    if (avcodec_open2(enc.get(), encoder, nullptr) < 0)
        return {};

    AVFormatContext *out = nullptr;
    if (avformat_alloc_output_context2(&out, nullptr, "srt", nullptr) < 0 || !out)
        return {};
    std::unique_ptr<AVFormatContext, void (*)(AVFormatContext *)> outGuard(out, [](AVFormatContext *c) { avformat_free_context(c); });
    AVStream *to = avformat_new_stream(out, nullptr);
    if (!to || avcodec_parameters_from_context(to->codecpar, enc.get()) < 0 || avio_open_dyn_buf(&out->pb) < 0)
        return {};
    to->time_base = AVRational{1, 1000};
    if (avformat_write_header(out, nullptr) < 0) {
        uint8_t *dropped = nullptr;
        avio_close_dyn_buf(out->pb, &dropped);
        av_free(dropped);
        out->pb = nullptr;
        return {};
    }
    const int64_t shift = int64_t(start * 1000);
    QByteArray text(64 * 1024, Qt::Uninitialized);
    AVPacket *packet = av_packet_alloc();
    while (av_read_frame(in, packet) >= 0) {
        if (packet->stream_index != index) {
            av_packet_unref(packet);
            continue;
        }
        AVSubtitle sub{};
        int got = 0;
        if (avcodec_decode_subtitle2(dec.get(), &sub, &got, packet) >= 0 && got) {
            // (milliseconds, from where the video sent starts)
            const int64_t at = (sub.pts != AV_NOPTS_VALUE ? av_rescale_q(sub.pts, AV_TIME_BASE_Q, AVRational{1, 1000})
                                                         : av_rescale_q(packet->pts, stream->time_base, AVRational{1, 1000}));
            int64_t from = at + sub.start_display_time - shift;
            int64_t until = sub.end_display_time > sub.start_display_time
                                ? at + sub.end_display_time - shift
                                : from + (packet->duration > 0 ? av_rescale_q(packet->duration, stream->time_base, AVRational{1, 1000}) : 3000);
            if (until > 0 && sub.num_rects > 0) {
                from = std::max<int64_t>(0, from);
                sub.pts = av_rescale_q(from, AVRational{1, 1000}, AV_TIME_BASE_Q);
                const uint32_t length = uint32_t(until - from);
                sub.start_display_time = 0;
                sub.end_display_time = length;
                const int n = avcodec_encode_subtitle(enc.get(), reinterpret_cast<uint8_t *>(text.data()), int(text.size()), &sub);
                if (n > 0) {
                    AVPacket *line = av_packet_alloc();
                    if (av_new_packet(line, n) == 0) {
                        memcpy(line->data, text.constData(), size_t(n));
                        line->pts = line->dts = from;
                        line->duration = length;
                        line->stream_index = 0;
                        av_interleaved_write_frame(out, line);
                    }
                    av_packet_free(&line);
                }
            }
            avsubtitle_free(&sub);
        }
        av_packet_unref(packet);
    }
    av_packet_free(&packet);
    av_write_trailer(out);
    uint8_t *bytes = nullptr;
    const int size = avio_close_dyn_buf(out->pb, &bytes);
    out->pb = nullptr;
    QByteArray srt(reinterpret_cast<const char *>(bytes), std::max(0, size));
    av_free(bytes);
    return srt;
}

} // namespace

// The app's own little web server: files and torrents for the device, with
// ranges (the device seeks), on a port of its own
class CastServer
{
public:
    explicit CastServer(TorrentEngine *torrents) : m_torrents(torrents) {}
    ~CastServer() { stop(); }

    int port() const { return m_port; }
    bool start()
    {
        if (m_listen != kNoSocket)
            return true;
        netInit();
        m_listen = ::socket(AF_INET, SOCK_STREAM, 0);
        if (m_listen == kNoSocket)
            return false;
        sockaddr_in a{};
        a.sin_family = AF_INET;
        a.sin_addr.s_addr = htonl(INADDR_ANY);
        // a fixed port first (the firewall remembers it), else any
        for (int port : {50710, 50711, 50712, 0}) {
            a.sin_port = htons(quint16(port));
            if (::bind(m_listen, reinterpret_cast<sockaddr *>(&a), sizeof(a)) == 0)
                break;
        }
        if (::listen(m_listen, 16) != 0) {
            closeSocket(m_listen);
            m_listen = kNoSocket;
            return false;
        }
        sockaddr_in me{};
        socklen len = sizeof(me);
        getsockname(m_listen, reinterpret_cast<sockaddr *>(&me), &len);
        m_port = ntohs(me.sin_port);
        m_running = true;
        m_thread = std::thread([this] { acceptLoop(); });
        return true;
    }
    void stop()
    {
        if (m_listen == kNoSocket)
            return;
        m_running = false;
#ifdef Q_OS_WIN
        closesocket(m_listen);
#else
        ::shutdown(m_listen, SHUT_RDWR);
        ::close(m_listen);
#endif
        m_listen = kNoSocket;
        if (m_thread.joinable())
            m_thread.join();
    }
    // the path it is served at
    QString add(const QString &source)
    {
        const QString token = QString::fromLatin1(QCryptographicHash::hash((source + QString::number(QRandomGenerator::global()->generate())).toUtf8(),
                                                                          QCryptographicHash::Sha1).toHex().left(20));
        QMutexLocker lock(&m_mutex);
        m_sources.insert(token, source);
        QString name = QUrl(source).fileName();
        if (name.isEmpty() || QFileInfo(source).isFile())
            name = QFileInfo(source).fileName();
        name.replace(QRegularExpression(QStringLiteral("[^A-Za-z0-9._-]")), QStringLiteral("_"));
        if (name.isEmpty())
            name = QStringLiteral("video.mp4");
        return QStringLiteral("/m/%1/%2").arg(token, name);
    }
    // the path the subtitles of `input` are served at as SRT ("?t=": from there)
    QString addSubtitles(const QString &input, int index)
    {
        const QString token = QString::fromLatin1(QCryptographicHash::hash((input + QString::number(QRandomGenerator::global()->generate())).toUtf8(),
                                                                          QCryptographicHash::Sha1).toHex().left(20));
        QMutexLocker lock(&m_mutex);
        m_subtitles.insert(token, Remux{input, -1, index});
        return QStringLiteral("/s/%1/subtitles.srt").arg(token);
    }
    // what a remux tells the TV of its subtitles (the SRT's address, without ?t=)
    void setRemuxSubtitles(const QString &remuxPath, const QString &subtitlesUrl)
    {
        QMutexLocker lock(&m_mutex);
        const QString token = remuxPath.section(QLatin1Char('/'), 2, 2);
        if (m_remuxes.contains(token))
            m_remuxes[token].subtitlesUrl = subtitlesUrl;
    }
    // the path a remux of `input` is served at ("?t=<seconds>" starts it there)
    QString addRemux(const QString &input, int audio, int sub)
    {
        const QString token = QString::fromLatin1(QCryptographicHash::hash((input + QString::number(QRandomGenerator::global()->generate())).toUtf8(),
                                                                          QCryptographicHash::Sha1).toHex().left(20));
        QMutexLocker lock(&m_mutex);
        m_remuxes.insert(token, Remux{input, audio, sub});
        return QStringLiteral("/r/%1/video.mkv").arg(token);
    }

private:
    void acceptLoop()
    {
        while (m_running) {
            sockaddr_in from{};
            socklen len = sizeof(from);
            const sock_t c = ::accept(m_listen, reinterpret_cast<sockaddr *>(&from), &len);
            if (c == kNoSocket) {
                if (!m_running)
                    break;
                std::this_thread::sleep_for(std::chrono::milliseconds(20));
                continue;
            }
            std::thread([this, c] { serve(c); closeSocket(c); }).detach();
        }
    }
    void serve(sock_t c)
    {
        setTimeouts(c, 30000);
        const int one = 1;
        setsockopt(c, IPPROTO_TCP, TCP_NODELAY, reinterpret_cast<const char *>(&one), sizeof(one));
        // one request after another on the same connection
        for (int requests = 0; requests < 100 && m_running; ++requests) {
            QByteArray head;
            char buf[2048];
            while (!head.contains("\r\n\r\n") && head.size() < 16384) {
                const int n = int(::recv(c, buf, sizeof(buf), 0));
                if (n <= 0)
                    return;
                head.append(buf, n);
            }
            const QList<QByteArray> lines = head.left(head.indexOf("\r\n\r\n")).split('\n');
            const QList<QByteArray> request = lines.value(0).trimmed().split(' ');
            if (request.size() < 2)
                return;
            const QByteArray method = request[0];
            const QString path = QString::fromUtf8(QByteArray::fromPercentEncoding(request[1]));
            QByteArray range;
            bool close = false;
            for (const QByteArray &l : lines.mid(1)) {
                const int colon = l.indexOf(':');
                if (colon <= 0)
                    continue;
                const QByteArray key = l.left(colon).trimmed().toLower(), value = l.mid(colon + 1).trimmed();
                if (key == "range")
                    range = value;
                else if (key == "connection" && value.toLower() == "close")
                    close = true;
            }
            if (!answer(c, method, path, range) || close)
                return;
        }
    }
    bool answer(sock_t c, const QByteArray &method, const QString &path, const QByteArray &range)
    {
        if (path.startsWith(QLatin1String("/r/")))
            return answerRemux(c, method, path);
        if (path.startsWith(QLatin1String("/s/")))
            return answerSubtitles(c, method, path);
        const QString token = path.section(QLatin1Char('/'), 2, 2);
        QString source;
        {
            QMutexLocker lock(&m_mutex);
            source = m_sources.value(token);
        }
        const auto status = [&](const char *line) {
            const QByteArray r = QByteArray("HTTP/1.1 ") + line + "\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
            sendAll(c, r.constData(), r.size());
            return false;
        };
        if (source.isEmpty() || !path.startsWith(QLatin1String("/m/")))
            return status("404 Not Found");
        if (method != "GET" && method != "HEAD")
            return status("405 Method Not Allowed");

        // a file, or a torrent's file (read as mpv reads it)
        std::unique_ptr<QFile> file;
        std::shared_ptr<TorrentEngine::Stream> stream;
        qint64 size = -1;
        if (source.startsWith(QLatin1String(TorrentEngine::kProtocol))) {
            stream = m_torrents ? m_torrents->openStream(source) : nullptr;
            if (!stream)
                return status("404 Not Found");
            size = TorrentEngine::size(stream.get());
        } else {
            file = std::make_unique<QFile>(source);
            if (!file->open(QIODevice::ReadOnly))
                return status("404 Not Found");
            size = file->size();
        }
        if (size <= 0)
            return status("500 Internal Server Error");
        qint64 from = 0, to = size - 1;
        bool partial = false;
        if (range.startsWith("bytes=")) {
            const QByteArray r = range.mid(6).split(',').value(0);
            const int dash = r.indexOf('-');
            if (dash >= 0) {
                const QByteArray a = r.left(dash).trimmed(), b = r.mid(dash + 1).trimmed();
                if (a.isEmpty() && !b.isEmpty()) {
                    from = std::max<qint64>(0, size - b.toLongLong());
                } else {
                    from = a.toLongLong();
                    if (!b.isEmpty())
                        to = std::min(size - 1, b.toLongLong());
                }
                if (from > to || from >= size) {
                    const QByteArray r416 = "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */" + QByteArray::number(size)
                                            + "\r\nContent-Length: 0\r\n\r\n";
                    sendAll(c, r416.constData(), r416.size());
                    return true;
                }
                partial = true;
            }
        }
        const qint64 length = to - from + 1;
        QByteArray head = partial ? "HTTP/1.1 206 Partial Content\r\n" : "HTTP/1.1 200 OK\r\n";
        head += "Content-Type: " + mimeOf(path).toLatin1() + "\r\n";
        head += "Content-Length: " + QByteArray::number(length) + "\r\n";
        if (partial)
            head += "Content-Range: bytes " + QByteArray::number(from) + '-' + QByteArray::number(to) + '/' + QByteArray::number(size) + "\r\n";
        head += "Accept-Ranges: bytes\r\n";
        // (what TVs that speak DLNA look for)
        head += "transferMode.dlna.org: Streaming\r\n";
        head += "contentFeatures.dlna.org: DLNA.ORG_OP=01;DLNA.ORG_CI=0;DLNA.ORG_FLAGS=01700000000000000000000000000000\r\n";
        head += "Access-Control-Allow-Origin: *\r\n";
        head += "Connection: keep-alive\r\n\r\n";
        if (!sendAll(c, head.constData(), head.size()))
            return false;
        if (method == "HEAD")
            return true;
        if (file) {
            file->seek(from);
        } else if (TorrentEngine::seek(stream.get(), from) < 0) {
            return false;
        }
        QByteArray chunk(256 * 1024, Qt::Uninitialized);
        qint64 left = length;
        while (left > 0 && m_running) {
            const qint64 want = std::min<qint64>(left, chunk.size());
            const qint64 got = file ? file->read(chunk.data(), want)
                                    : TorrentEngine::read(stream.get(), chunk.data(), uint64_t(want));
            if (got <= 0 || !sendAll(c, chunk.constData(), got))
                return false;
            left -= got;
        }
        return true;
    }

    // a remux, sent as it is made (no length, no ranges: seeking asks again
    // with ?t=); the connection closes at its end
    bool answerRemux(sock_t c, const QByteArray &method, const QString &path)
    {
        const QString token = path.section(QLatin1Char('/'), 2, 2);
        Remux r;
        {
            QMutexLocker lock(&m_mutex);
            if (!m_remuxes.contains(token)) {
                const QByteArray nf = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
                sendAll(c, nf.constData(), nf.size());
                return false;
            }
            r = m_remuxes.value(token);
        }
        const int q = path.indexOf(QLatin1String("?t="));
        const double start = q >= 0 ? path.mid(q + 3).toDouble() : 0;
        QByteArray head = "HTTP/1.1 200 OK\r\nContent-Type: video/x-matroska\r\n";
        head += "transferMode.dlna.org: Streaming\r\n";
        head += "contentFeatures.dlna.org: DLNA.ORG_OP=00;DLNA.ORG_CI=1;DLNA.ORG_FLAGS=01700000000000000000000000000000\r\n";
        // (where TVs that read subtitles beside the video find them)
        if (!r.subtitlesUrl.isEmpty())
            head += "CaptionInfo.sec: " + r.subtitlesUrl.toUtf8() + "?t=" + QByteArray::number(qint64(start)) + "\r\n";
        head += "Access-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n";
        if (!sendAll(c, head.constData(), head.size()) || method == "HEAD")
            return false;
        qCInfo(lcCast) << "remux: sending" << r.input << "audio" << r.audio << "subtitles" << r.sub << "from" << start;
        remuxTo(r.input, r.audio, r.sub, start,
                [c](const uint8_t *data, int n) { return sendAll(c, reinterpret_cast<const char *>(data), n); }, m_running);
        return false;
    }

    // subtitles as SRT (made on each request: small, and from where it starts)
    bool answerSubtitles(sock_t c, const QByteArray &method, const QString &path)
    {
        const QString token = path.section(QLatin1Char('/'), 2, 2).section(QLatin1Char('?'), 0, 0);
        Remux r;
        {
            QMutexLocker lock(&m_mutex);
            r = m_subtitles.value(token);
        }
        const int q = path.indexOf(QLatin1String("?t="));
        const QByteArray srt = r.input.isEmpty() ? QByteArray() : subtitlesAsSrt(r.input, r.sub, q >= 0 ? path.mid(q + 3).toDouble() : 0);
        if (srt.isEmpty()) {
            const QByteArray nf = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
            sendAll(c, nf.constData(), nf.size());
            return false;
        }
        QByteArray head = "HTTP/1.1 200 OK\r\nContent-Type: text/srt; charset=utf-8\r\n";
        head += "Content-Length: " + QByteArray::number(srt.size()) + "\r\n";
        head += "transferMode.dlna.org: Interactive\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n";
        if (!sendAll(c, head.constData(), head.size()) || method == "HEAD")
            return false;
        sendAll(c, srt.constData(), srt.size());
        return false;
    }

    struct Remux
    {
        QString input;
        int audio = -1;
        int sub = -1;
        QString subtitlesUrl;
    };
    QHash<QString, Remux> m_remuxes;
    QHash<QString, Remux> m_subtitles;
    TorrentEngine *m_torrents;
    sock_t m_listen = kNoSocket;
    int m_port = 0;
    std::atomic<bool> m_running{false};
    std::thread m_thread;
    QMutex m_mutex;
    QHash<QString, QString> m_sources;
};

// ---- a device it plays on ---------------------------------------------------------

class CastLink
{
public:
    virtual ~CastLink() = default;
    virtual void load(const QString &url, const QString &title, const QString &mime, double start) = 0;
    virtual void setPaused(bool paused) = 0;
    virtual void seek(double seconds) = 0;
    virtual void stop() = 0;
    bool paused = false;
    // subtitles for the TV, as SRT (DLNA: beside the video), with its ?t=
    QString subtitles;
};

namespace {

// ---- DLNA: SOAP to the renderer's AVTransport ----
class DlnaLink : public CastLink
{
public:
    DlnaLink(Cast *cast, const QString &control) : m_cast(cast), m_control(control)
    {
        m_poll.setInterval(1000);
        QObject::connect(&m_poll, &QTimer::timeout, cast, [this] { poll(); });
    }
    ~DlnaLink() override { m_poll.stop(); *m_alive = false; }

    void load(const QString &url, const QString &title, const QString &mime, double start) override
    {
        m_startAt = start;
        m_seen = false;
        // (a remux: made as it is sent, no seeking by bytes)
        const QString features = url.contains(QLatin1String("/r/")) ? QStringLiteral("DLNA.ORG_OP=00;DLNA.ORG_CI=1")
                                                                    : QStringLiteral("DLNA.ORG_OP=01;DLNA.ORG_CI=0");
        const QString esc = title.toHtmlEscaped();
        const QString didl = QStringLiteral(
            "<DIDL-Lite xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\" xmlns:dc=\"http://purl.org/dc/elements/1.1/\" "
            "xmlns:upnp=\"urn:schemas-upnp-org:metadata-1-0/upnp/\" xmlns:dlna=\"urn:schemas-dlna-org:metadata-1-0/\" "
            "xmlns:sec=\"http://www.sec.co.kr/\">"
            "<item id=\"0\" parentID=\"-1\" restricted=\"1\"><dc:title>%1</dc:title><upnp:class>object.item.videoItem</upnp:class>"
            "<res protocolInfo=\"http-get:*:%2:%4;DLNA.ORG_FLAGS=01700000000000000000000000000000\">%3</res>%5"
            "</item></DIDL-Lite>").arg(esc, mime, url.toHtmlEscaped(), features,
                                       // the subtitles, the ways TVs look for them (a resource of their own;
                                       // Samsung's and the ones that copied it)
                                       subtitles.isEmpty() ? QString()
                                       : QStringLiteral("<res protocolInfo=\"http-get:*:text/srt:*\">%1</res>"
                                                        "<sec:CaptionInfoEx sec:type=\"srt\">%1</sec:CaptionInfoEx>"
                                                        "<sec:CaptionInfo sec:type=\"srt\">%1</sec:CaptionInfo>").arg(subtitles.toHtmlEscaped()));
        soap(QStringLiteral("SetAVTransportURI"),
             QStringLiteral("<CurrentURI>%1</CurrentURI><CurrentURIMetaData>%2</CurrentURIMetaData>").arg(url.toHtmlEscaped(), didl.toHtmlEscaped()),
             [this](bool ok, const QString &) {
                 if (!ok) {
                     m_cast->setState(QStringLiteral("error"), QCoreApplication::translate("Cast", "The TV did not take the video."));
                     return;
                 }
                 soap(QStringLiteral("Play"), QStringLiteral("<Speed>1</Speed>"), [this](bool, const QString &) { m_poll.start(); });
             });
    }
    void setPaused(bool p) override
    {
        paused = p;
        soap(p ? QStringLiteral("Pause") : QStringLiteral("Play"), p ? QString() : QStringLiteral("<Speed>1</Speed>"), {});
    }
    void seek(double seconds) override
    {
        const int s = std::max(0, int(seconds));
        soap(QStringLiteral("Seek"), QStringLiteral("<Unit>REL_TIME</Unit><Target>%1:%2:%3</Target>")
                                         .arg(s / 3600).arg((s / 60) % 60, 2, 10, QLatin1Char('0')).arg(s % 60, 2, 10, QLatin1Char('0')), {});
    }
    void stop() override
    {
        m_poll.stop();
        soap(QStringLiteral("Stop"), QString(), {});
    }

private:
    void soap(const QString &action, const QString &args, std::function<void(bool, const QString &)> done)
    {
        const QByteArray body = QStringLiteral(
            "<?xml version=\"1.0\" encoding=\"utf-8\"?><s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" "
            "s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\"><s:Body><u:%1 xmlns:u=\"urn:schemas-upnp-org:service:AVTransport:1\">"
            "<InstanceID>0</InstanceID>%2</u:%1></s:Body></s:Envelope>").arg(action, args).toUtf8();
        const QStringList headers{QStringLiteral("Content-Type: text/xml; charset=\"utf-8\""),
                                  QStringLiteral("SOAPAction: \"urn:schemas-upnp-org:service:AVTransport:1#%1\"").arg(action)};
        auto alive = m_alive;
        Http::send(QByteArrayLiteral("POST"), m_control, headers, body, m_cast,
                   [alive, done](int status, const QByteArray &answer, const QString &) {
            if (*alive && done)
                done(status == 200, QString::fromUtf8(answer));
        }, 256 * 1024, 8000);
    }
    static QString tag(const QString &xml, const QString &name)
    {
        const QRegularExpression re(QStringLiteral("<(?:\\w+:)?%1>([^<]*)</").arg(name));
        return re.match(xml).captured(1);
    }
    static double seconds(const QString &hms)
    {
        const QStringList p = hms.split(QLatin1Char(':'));
        if (p.size() != 3)
            return 0;
        return p[0].toDouble() * 3600 + p[1].toDouble() * 60 + p[2].toDouble();
    }
    void poll()
    {
        soap(QStringLiteral("GetTransportInfo"), QString(), [this](bool ok, const QString &xml) {
            if (!ok)
                return;
            const QString s = tag(xml, QStringLiteral("CurrentTransportState"));
            if (s == u"PLAYING") {
                paused = false;
                if (m_startAt > 1) { // where it was here
                    seek(m_startAt);
                    m_startAt = 0;
                }
                m_seen = true;
                m_cast->setState(QStringLiteral("playing"));
            } else if (s == u"PAUSED_PLAYBACK") {
                paused = true;
                m_cast->setState(QStringLiteral("paused"));
            } else if (s == u"TRANSITIONING") {
                m_cast->setState(m_seen ? QStringLiteral("buffering") : QStringLiteral("loading"));
            } else if (s == u"STOPPED" && m_seen) {
                m_cast->setState(QStringLiteral("ended"));
            }
        });
        soap(QStringLiteral("GetPositionInfo"), QString(), [this](bool ok, const QString &xml) {
            if (ok)
                m_cast->setTime(seconds(tag(xml, QStringLiteral("RelTime"))), seconds(tag(xml, QStringLiteral("TrackDuration"))));
        });
    }

    Cast *m_cast;
    QString m_control;
    QTimer m_poll;
    double m_startAt = 0;
    bool m_seen = false;
    std::shared_ptr<bool> m_alive = std::make_shared<bool>(true);
};

// ---- Chromecast: the Cast protocol (protobuf messages over TLS on 8009) ----
QByteArray varint(quint64 v)
{
    QByteArray out;
    do {
        quint8 b = v & 0x7F;
        v >>= 7;
        if (v)
            b |= 0x80;
        out.append(char(b));
    } while (v);
    return out;
}
QByteArray field(int number, const QByteArray &bytes)
{
    return varint(quint64(number << 3 | 2)) + varint(quint64(bytes.size())) + bytes;
}
QByteArray castMessage(const QString &source, const QString &destination, const QString &ns, const QByteArray &json)
{
    QByteArray m = varint(1 << 3) + varint(0)                   // protocol_version CASTV2_1_0
                   + field(2, source.toUtf8()) + field(3, destination.toUtf8()) + field(4, ns.toUtf8())
                   + varint(5 << 3) + varint(0)                 // payload_type STRING
                   + field(6, json);
    const quint32 n = quint32(m.size());
    QByteArray framed;
    framed.append(char(n >> 24)).append(char(n >> 16)).append(char(n >> 8)).append(char(n));
    return framed + m;
}
// the namespace, the source and the JSON of a message
struct Parsed { QString ns, source; QJsonObject payload; };
Parsed parseCastMessage(const QByteArray &m)
{
    Parsed out;
    int p = 0;
    const auto readVarint = [&](quint64 &v) {
        v = 0;
        for (int shift = 0; p < m.size() && shift < 64; shift += 7) {
            const quint8 b = quint8(m[p++]);
            v |= quint64(b & 0x7F) << shift;
            if (!(b & 0x80))
                return true;
        }
        return false;
    };
    while (p < m.size()) {
        quint64 key = 0;
        if (!readVarint(key))
            break;
        const int number = int(key >> 3), wire = int(key & 7);
        if (wire == 0) {
            quint64 v;
            readVarint(v);
        } else if (wire == 2) {
            quint64 len = 0;
            readVarint(len);
            const QByteArray bytes = m.mid(p, int(len));
            p += int(len);
            if (number == 2)
                out.source = QString::fromUtf8(bytes);
            else if (number == 4)
                out.ns = QString::fromUtf8(bytes);
            else if (number == 6)
                out.payload = QJsonDocument::fromJson(bytes).object();
        } else {
            break;
        }
    }
    return out;
}

// the connection, shared with the thread that reads it (it may outlive the
// link: a handshake still under way when the link is let go)
struct CastConn
{
    sock_t socket = kNoSocket;
    gnutls_session_t session = nullptr;
    gnutls_certificate_credentials_t creds = nullptr;
    std::mutex sendMutex;
    std::atomic<bool> running{true};
    ~CastConn()
    {
        if (session)
            gnutls_deinit(session);
        if (creds)
            gnutls_certificate_free_credentials(creds);
        if (socket != kNoSocket)
            closeSocket(socket);
    }
    void close()
    {
        running = false;
        if (socket != kNoSocket) {
#ifdef Q_OS_WIN
            ::shutdown(socket, SD_BOTH);
#else
            ::shutdown(socket, SHUT_RDWR);
#endif
        }
    }
};

class ChromecastLink : public CastLink
{
public:
    ChromecastLink(Cast *cast, const QString &host, int port) : m_cast(cast), m_host(host), m_port(port)
    {
        m_heartbeat.setInterval(5000);
        QObject::connect(&m_heartbeat, &QTimer::timeout, cast, [this] {
            send(QStringLiteral("receiver-0"), QStringLiteral("urn:x-cast:com.google.cast.tp.heartbeat"), {{QStringLiteral("type"), QStringLiteral("PING")}});
        });
        m_poll.setInterval(1000);
        QObject::connect(&m_poll, &QTimer::timeout, cast, [this] {
            if (!m_transport.isEmpty() && m_mediaSession >= 0)
                send(m_transport, kMedia, {{QStringLiteral("type"), QStringLiteral("GET_STATUS")}, {QStringLiteral("mediaSessionId"), m_mediaSession}});
        });
    }
    ~ChromecastLink() override
    {
        m_heartbeat.stop();
        m_poll.stop();
        *m_alive = false;
        m_conn->close();
        // (the thread ends on its own, with its share of the connection)
        if (m_reader.joinable())
            m_reader.detach();
    }

    void load(const QString &url, const QString &title, const QString &mime, double start) override
    {
        m_url = url;
        m_title = title;
        m_mime = mime;
        m_start = start;
        auto alive = m_alive;
        // connected on a thread of its own (a TLS handshake takes a moment)
        auto conn = m_conn;
        m_reader = std::thread([this, alive, conn] {
            if (!connectTls(conn.get())) {
                QMetaObject::invokeMethod(QCoreApplication::instance(), [this, alive] {
                    if (*alive)
                        m_cast->setState(QStringLiteral("error"), QCoreApplication::translate("Cast", "The Chromecast did not answer."));
                }, Qt::QueuedConnection);
                return;
            }
            QMetaObject::invokeMethod(QCoreApplication::instance(), [this, alive] { if (*alive) begin(); }, Qt::QueuedConnection);
            readLoop(conn.get(), alive);
        });
    }
    void setPaused(bool p) override
    {
        paused = p;
        if (m_mediaSession >= 0)
            send(m_transport, kMedia, {{QStringLiteral("type"), p ? QStringLiteral("PAUSE") : QStringLiteral("PLAY")},
                                       {QStringLiteral("mediaSessionId"), m_mediaSession}});
    }
    void seek(double seconds) override
    {
        if (m_mediaSession >= 0)
            send(m_transport, kMedia, {{QStringLiteral("type"), QStringLiteral("SEEK")}, {QStringLiteral("mediaSessionId"), m_mediaSession},
                                       {QStringLiteral("currentTime"), seconds}});
    }
    void stop() override
    {
        m_poll.stop();
        if (!m_appSession.isEmpty())
            send(QStringLiteral("receiver-0"), QStringLiteral("urn:x-cast:com.google.cast.receiver"),
                 {{QStringLiteral("type"), QStringLiteral("STOP")}, {QStringLiteral("sessionId"), m_appSession}});
    }

private:
    static constexpr const char *kSender = "sender-visiv";
    const QString kMedia = QStringLiteral("urn:x-cast:com.google.cast.media");

    // (on the reader's thread: nothing of the link but its constants)
    bool connectTls(CastConn *c)
    {
        netInit();
        c->socket = ::socket(AF_INET, SOCK_STREAM, 0);
        if (c->socket == kNoSocket)
            return false;
        sockaddr_in to{};
        to.sin_family = AF_INET;
        to.sin_port = htons(quint16(m_port));
        inet_pton(AF_INET, m_host.toLatin1().constData(), &to.sin_addr);
        setTimeouts(c->socket, 6000);
        if (::connect(c->socket, reinterpret_cast<sockaddr *>(&to), sizeof(to)) != 0 || !c->running)
            return false;
        static const bool initialized = gnutls_global_init() == GNUTLS_E_SUCCESS;
        if (!initialized)
            return false;
        gnutls_certificate_allocate_credentials(&c->creds);
        gnutls_init(&c->session, GNUTLS_CLIENT);
        gnutls_set_default_priority(c->session);
        // (its certificate is its own, self-signed: not checked)
        gnutls_credentials_set(c->session, GNUTLS_CRD_CERTIFICATE, c->creds);
        gnutls_transport_set_int(c->session, int(c->socket));
        gnutls_handshake_set_timeout(c->session, 8000);
        int r;
        do {
            r = gnutls_handshake(c->session);
        } while (r < 0 && gnutls_error_is_fatal(r) == 0 && c->running);
        if (r < 0) {
            qCWarning(lcCast) << "TLS handshake failed:" << gnutls_strerror(r);
            return false;
        }
        // reads wait for as long as it takes (closing the socket ends them)
        setTimeouts(c->socket, 0);
        return true;
    }
    static bool readExact(CastConn *c, char *buf, int n)
    {
        int got = 0;
        while (got < n && c->running) {
            const ssize_t r = gnutls_record_recv(c->session, buf + got, size_t(n - got));
            if (r > 0)
                got += int(r);
            else if (r == GNUTLS_E_AGAIN || r == GNUTLS_E_INTERRUPTED)
                continue;
            else
                return false;
        }
        return got == n;
    }
    void readLoop(CastConn *c, std::shared_ptr<bool> alive)
    {
        while (c->running) {
            char len[4];
            if (!readExact(c, len, 4))
                break;
            const quint32 n = quint32(quint8(len[0])) << 24 | quint32(quint8(len[1])) << 16 | quint32(quint8(len[2])) << 8 | quint8(len[3]);
            if (n > 4 * 1024 * 1024)
                break;
            QByteArray body(int(n), Qt::Uninitialized);
            if (!readExact(c, body.data(), int(n)))
                break;
            const Parsed msg = parseCastMessage(body);
            QMetaObject::invokeMethod(QCoreApplication::instance(), [this, alive, msg] { if (*alive) handle(msg); }, Qt::QueuedConnection);
        }
        if (c->running)
            QMetaObject::invokeMethod(QCoreApplication::instance(), [this, alive] {
                if (*alive && m_cast->state() != u"ended")
                    m_cast->setState(QStringLiteral("error"), QCoreApplication::translate("Cast", "The connection to the Chromecast was lost."));
            }, Qt::QueuedConnection);
    }
    void send(const QString &destination, const QString &ns, const QJsonObject &payload)
    {
        CastConn *c = m_conn.get();
        if (!c->session)
            return;
        QJsonObject p = payload;
        if (!p.contains(QStringLiteral("requestId")) && p.value(QStringLiteral("type")).toString() != u"PING"
            && p.value(QStringLiteral("type")).toString() != u"PONG" && p.value(QStringLiteral("type")).toString() != u"CONNECT")
            p.insert(QStringLiteral("requestId"), ++m_request);
        const QByteArray m = castMessage(QLatin1String(kSender), destination, ns, QJsonDocument(p).toJson(QJsonDocument::Compact));
        std::lock_guard<std::mutex> lock(c->sendMutex);
        qint64 off = 0;
        while (off < m.size()) {
            const ssize_t r = gnutls_record_send(c->session, m.constData() + off, size_t(m.size() - off));
            if (r == GNUTLS_E_AGAIN || r == GNUTLS_E_INTERRUPTED)
                continue;
            if (r <= 0)
                return;
            off += r;
        }
    }
    void begin()
    {
        m_cast->setState(QStringLiteral("loading"));
        send(QStringLiteral("receiver-0"), QStringLiteral("urn:x-cast:com.google.cast.tp.connection"), {{QStringLiteral("type"), QStringLiteral("CONNECT")}});
        m_heartbeat.start();
        // the Default Media Receiver: plays a link
        send(QStringLiteral("receiver-0"), QStringLiteral("urn:x-cast:com.google.cast.receiver"),
             {{QStringLiteral("type"), QStringLiteral("LAUNCH")}, {QStringLiteral("appId"), QStringLiteral("CC1AD845")}});
    }
    void handle(const Parsed &m)
    {
        const QString type = m.payload.value(QStringLiteral("type")).toString();
        if (type == u"PING") {
            send(m.source, QStringLiteral("urn:x-cast:com.google.cast.tp.heartbeat"), {{QStringLiteral("type"), QStringLiteral("PONG")}});
            return;
        }
        if (type == u"RECEIVER_STATUS" && m_transport.isEmpty()) {
            for (const QJsonValue &v : m.payload.value(QStringLiteral("status")).toObject().value(QStringLiteral("applications")).toArray()) {
                const QJsonObject app = v.toObject();
                if (app.value(QStringLiteral("appId")).toString() != u"CC1AD845")
                    continue;
                m_transport = app.value(QStringLiteral("transportId")).toString();
                m_appSession = app.value(QStringLiteral("sessionId")).toString();
                send(m_transport, QStringLiteral("urn:x-cast:com.google.cast.tp.connection"), {{QStringLiteral("type"), QStringLiteral("CONNECT")}});
                QJsonObject media{
                    {QStringLiteral("contentId"), m_url},
                    {QStringLiteral("streamType"), QStringLiteral("BUFFERED")},
                    {QStringLiteral("contentType"), m_mime},
                    {QStringLiteral("metadata"), QJsonObject{{QStringLiteral("metadataType"), 0}, {QStringLiteral("title"), m_title}}},
                };
                send(m_transport, kMedia, {{QStringLiteral("type"), QStringLiteral("LOAD")}, {QStringLiteral("media"), media},
                                           {QStringLiteral("autoplay"), true}, {QStringLiteral("currentTime"), m_start}});
                return;
            }
            return;
        }
        if (type == u"MEDIA_STATUS") {
            const QJsonArray all = m.payload.value(QStringLiteral("status")).toArray();
            if (all.isEmpty())
                return;
            const QJsonObject s = all.first().toObject();
            m_mediaSession = s.value(QStringLiteral("mediaSessionId")).toInt(m_mediaSession);
            if (!m_poll.isActive())
                m_poll.start();
            const QString player = s.value(QStringLiteral("playerState")).toString();
            const double duration = s.value(QStringLiteral("media")).toObject().value(QStringLiteral("duration")).toDouble(m_duration);
            if (duration > 0)
                m_duration = duration;
            m_cast->setTime(s.value(QStringLiteral("currentTime")).toDouble(), m_duration);
            if (player == u"PLAYING") {
                paused = false;
                m_cast->setState(QStringLiteral("playing"));
            } else if (player == u"PAUSED") {
                paused = true;
                m_cast->setState(QStringLiteral("paused"));
            } else if (player == u"BUFFERING") {
                m_cast->setState(QStringLiteral("buffering"));
            } else if (player == u"IDLE") {
                const QString why = s.value(QStringLiteral("idleReason")).toString();
                if (why == u"FINISHED")
                    m_cast->setState(QStringLiteral("ended"));
                else if (why == u"ERROR")
                    m_cast->setState(QStringLiteral("error"), QCoreApplication::translate("Cast", "The Chromecast could not play this video (its format, most likely)."));
            }
            return;
        }
        if (type == u"LOAD_FAILED" || type == u"LAUNCH_ERROR" || type == u"INVALID_REQUEST")
            m_cast->setState(QStringLiteral("error"), QCoreApplication::translate("Cast", "The Chromecast could not play this video (its format, most likely)."));
    }

    Cast *m_cast;
    QString m_host;
    int m_port;
    QString m_url, m_title, m_mime;
    double m_start = 0;
    double m_duration = 0;
    std::shared_ptr<CastConn> m_conn = std::make_shared<CastConn>();
    std::thread m_reader;
    QTimer m_heartbeat;
    QTimer m_poll;
    QString m_transport;
    QString m_appSession;
    int m_mediaSession = -1;
    int m_request = 0;
    std::shared_ptr<bool> m_alive = std::make_shared<bool>(true);
};

} // namespace

// ---- Cast ---------------------------------------------------------------------------

Cast::Cast(MpvPlayer *player, TorrentEngine *torrents, QObject *parent)
    : QObject(parent)
    , m_player(player)
    , m_torrents(torrents)
{
    connect(player, &MpvPlayer::metadataChanged, this, &Cast::canCastChanged);
    connect(player, &MpvPlayer::idleChanged, this, &Cast::canCastChanged);
    m_hosts = store().value(QStringLiteral("cast/hosts")).toStringList();
}

void Cast::listenForTvs()
{
    if (m_ssdp)
        return;
    auto listener = std::make_shared<SsdpListener>();
    auto alive = m_alive;
    const bool ok = listener->start([this, alive](const QString &location, const QString &from, const QByteArray &kind) {
        QMetaObject::invokeMethod(QCoreApplication::instance(), [this, alive, location, from, kind] {
            if (!*alive || m_described.contains(location))
                return;
            qCWarning(lcCast).noquote() << "SSDP: heard" << from << QString::fromLatin1(kind) << location;
            seen(location);
        }, Qt::QueuedConnection);
    });
    if (ok)
        m_ssdp = listener;
}

void Cast::seen(const QString &location)
{
    if (location.isEmpty() || m_described.contains(location))
        return;
    m_described.insert(location);
    describeDlna(location);
}

QSettings Cast::store()
{
    return QSettings(QSettings::IniFormat, QSettings::UserScope, QCoreApplication::organizationName(), QCoreApplication::applicationName());
}

void Cast::addHost(const QString &address)
{
    const QString host = address.trimmed();
    in_addr check{};
    if (inet_pton(AF_INET, host.toLatin1().constData(), &check) != 1) {
        emit hostChecked(host, false, tr("That is not an address like 192.168.1.20."));
        return;
    }
    if (!m_hosts.contains(host)) {
        m_hosts.append(host);
        QSettings s = store();
        s.setValue(QStringLiteral("cast/hosts"), m_hosts);
        emit hostsChanged();
    }
    // asked at once, and what answers is described as from a search
    auto alive = m_alive;
    std::thread([this, alive, host] {
        const auto answers = askAt(dlnaSearches(), host, 1900, 3000);
        QSet<QString> locations;
        for (const auto &[data, from] : answers) {
            const QByteArray location = ssdpHeader(data, "LOCATION");
            if (!location.isEmpty())
                locations.insert(QString::fromLatin1(location));
        }
        qCWarning(lcCast).noquote() << "DLNA: asked" << host << "directly -" << locations.size() << "answer(s)";
        QMetaObject::invokeMethod(QCoreApplication::instance(), [this, alive, host, locations] {
            if (!*alive)
                return;
            for (const QString &l : locations) {
                m_described.remove(l);
                seen(l);
            }
            emit hostChecked(host, !locations.isEmpty(),
                             locations.isEmpty() ? tr("%1 did not answer. Check the address in the TV's network settings, and that DLNA (or screen sharing) is on.").arg(host)
                                                 : tr("%1 answered: it shows in the list if it can play videos.").arg(host));
        }, Qt::QueuedConnection);
    }).detach();
}

void Cast::removeHost(const QString &host)
{
    if (!m_hosts.removeAll(host))
        return;
    QSettings s = store();
    s.setValue(QStringLiteral("cast/hosts"), m_hosts);
    emit hostsChanged();
}

Cast::~Cast()
{
    *m_alive = false;
    m_link.reset();
    // (stopped, and left: a connection may still be sending from it as the app closes)
    if (m_server) {
        m_server->stop();
        (void)m_server.release();
    }
}

bool Cast::canCast() const
{
    if (m_player->idle())
        return false;
    const QUrl url = m_player->url();
    const QString scheme = url.scheme();
    return url.isLocalFile() || scheme == u"http" || scheme == u"https" || scheme == QLatin1String(TorrentEngine::kProtocol);
}

void Cast::addDevice(const QVariantMap &device)
{
    const QString id = device.value(QStringLiteral("id")).toString();
    for (int i = 0; i < m_devices.size(); ++i) {
        if (m_devices[i].toMap().value(QStringLiteral("id")).toString() == id) {
            m_devices[i] = device;
            emit devicesChanged();
            return;
        }
    }
    m_devices.append(device);
    std::sort(m_devices.begin(), m_devices.end(), [](const QVariant &a, const QVariant &b) {
        return a.toMap().value(QStringLiteral("name")).toString().localeAwareCompare(b.toMap().value(QStringLiteral("name")).toString()) < 0;
    });
    emit devicesChanged();
}

void Cast::discover()
{
    if (m_searching > 0)
        return;
    m_described.clear();
    searchDlna();
    searchChromecast();
}

void Cast::searchDlna()
{
    ++m_searching;
    emit searchingChanged();
    listenForTvs();
    auto alive = m_alive;
    std::shared_ptr<SsdpListener> ssdp = m_ssdp;
    const QStringList hosts = m_hosts;
    std::thread([this, alive, ssdp, hosts] {
        const QList<QByteArray> searches = dlnaSearches();
        QStringList asked;
        // (from port 1900 too: some TVs answer only there)
        if (ssdp)
            ssdp->search(searches);
        auto answers = askAround(searches, "239.255.255.250", 1900, 3500, 3, &asked);
        if (ssdp)
            ssdp->search(searches);
        // the TVs given by their address, asked directly
        for (const QString &host : hosts)
            answers += askAt(searches, host, 1900, 2500);
        QSet<QString> locations, from;
        for (const auto &[data, host] : answers) {
            from.insert(host);
            for (const QByteArray &line : data.split('\n')) {
                if (line.toLower().startsWith("location:"))
                    locations.insert(QString::fromLatin1(line.mid(9).trimmed()));
            }
        }
        // (in messages.txt: where it asked and who answered, for a TV that
        // does not show)
        qCWarning(lcCast).noquote() << "DLNA search through" << asked.join(QStringLiteral(", "))
                                    << "- answers from" << (from.isEmpty() ? QStringLiteral("nobody") : QStringList(from.values()).join(QStringLiteral(", ")));
        QMetaObject::invokeMethod(QCoreApplication::instance(), [this, alive, locations] {
            if (!*alive)
                return;
            for (const QString &l : locations)
                seen(l);
            --m_searching;
            emit searchingChanged();
        }, Qt::QueuedConnection);
    }).detach();
}

// what a renderer is (its name) and where its AVTransport is controlled
void Cast::describeDlna(const QString &location)
{
    Http::get(location, {}, this, [this, location](int status, const QByteArray &body, const QString &) {
        if (status != 200) {
            qCWarning(lcCast) << "DLNA: no description from" << location << status;
            return;
        }
        QXmlStreamReader xml(body);
        QString name, model, control, base, serviceType, controlUrl;
        while (!xml.atEnd()) {
            xml.readNext();
            if (!xml.isStartElement())
                continue;
            const auto tagName = xml.name();
            if (tagName == u"friendlyName" && name.isEmpty())
                name = xml.readElementText().trimmed();
            else if (tagName == u"modelName" && model.isEmpty())
                model = xml.readElementText().trimmed();
            else if (tagName == u"URLBase")
                base = xml.readElementText().trimmed();
            else if (tagName == u"serviceType")
                serviceType = xml.readElementText().trimmed();
            else if (tagName == u"controlURL") {
                controlUrl = xml.readElementText().trimmed();
                if (serviceType.contains(QLatin1String("AVTransport")) && control.isEmpty())
                    control = controlUrl;
            }
        }
        if (control.isEmpty()) {
            // (a router, a media server...: not something to play on)
            qCWarning(lcCast) << "DLNA: not a renderer (no AVTransport):" << name << model << location;
            return;
        }
        qCWarning(lcCast) << "DLNA: found" << name << model << location;
        const QUrl resolved = QUrl(base.isEmpty() ? location : base).resolved(QUrl(control));
        addDevice({{QStringLiteral("id"), QStringLiteral("dlna:") + location},
                   {QStringLiteral("name"), name.isEmpty() ? QUrl(location).host() : name},
                   {QStringLiteral("model"), model},
                   {QStringLiteral("kind"), QStringLiteral("dlna")},
                   {QStringLiteral("host"), QUrl(location).host()},
                   {QStringLiteral("control"), resolved.toString()}});
    });
}

void Cast::searchChromecast()
{
    ++m_searching;
    emit searchingChanged();
    auto alive = m_alive;
    std::thread([this, alive] {
        const auto answers = askAround({dnsQuery("_googlecast._tcp.local", 12)}, "224.0.0.251", 5353, 3200, 3);
        const QList<CastFound> found = parseMdns(answers);
        QMetaObject::invokeMethod(QCoreApplication::instance(), [this, alive, found] {
            if (!*alive)
                return;
            for (const CastFound &f : found)
                addDevice({{QStringLiteral("id"), QStringLiteral("cast:%1:%2").arg(f.host).arg(f.port)},
                           {QStringLiteral("name"), f.name},
                           {QStringLiteral("model"), f.model},
                           {QStringLiteral("kind"), QStringLiteral("chromecast")},
                           {QStringLiteral("host"), f.host},
                           {QStringLiteral("port"), f.port}});
            --m_searching;
            emit searchingChanged();
        }, Qt::QueuedConnection);
    }).detach();
}

QString Cast::serve(const QString &source, const QString &host)
{
    if (!m_server)
        m_server = std::make_unique<CastServer>(m_torrents);
    if (!m_server->start())
        return {};
    const QString me = localAddressToward(host);
    if (me.isEmpty())
        return {};
    return QStringLiteral("http://%1:%2%3").arg(me).arg(m_server->port()).arg(m_server->add(source));
}

void Cast::castTo(const QString &id)
{
    QVariantMap device;
    for (const QVariant &v : std::as_const(m_devices))
        if (v.toMap().value(QStringLiteral("id")).toString() == id)
            device = v.toMap();
    if (device.isEmpty() || !canCast())
        return;
    m_link.reset();
    m_device = device;
    m_title = m_player->title();
    m_time = m_player->time();
    m_duration = m_player->duration();
    m_startAt = m_time;
    m_error.clear();

    // the link for the device: from the web as it is, a file or a torrent served from here
    const QUrl url = m_player->url();
    const QString host = device.value(QStringLiteral("host")).toString();
    QString link;
    QString nameForType;
    if (url.isLocalFile()) {
        link = serve(url.toLocalFile(), host);
        nameForType = url.toLocalFile();
    } else if (url.scheme() == QLatin1String(TorrentEngine::kProtocol)) {
        link = serve(url.toString(), host);
        nameForType = m_torrents ? m_torrents->titleFor(url.toString()) : QString();
        if (QFileInfo(nameForType).suffix().isEmpty())
            nameForType = url.path();
    } else {
        link = url.toString(QUrl::FullyEncoded);
        nameForType = url.path();
    }
    if (link.isEmpty()) {
        setState(QStringLiteral("error"), tr("The network could not be reached from here."));
        return;
    }
    QString mime = mimeOf(nameForType);
    m_remuxing = false;
    m_offset = 0;
    // several audio tracks (or subtitles chosen here): the TV gets only the
    // ones chosen here, copied into a Matroska stream (DLNA TVs only; a file
    // or a torrent, served from here)
    const bool dlna = device.value(QStringLiteral("kind")).toString() != u"chromecast";
    const bool ours = url.isLocalFile() || url.scheme() == QLatin1String(TorrentEngine::kProtocol);
    const QVariant audioIndex = m_player->getProperty("current-tracks/audio/ff-index");
    const bool audioOutside = m_player->getProperty("current-tracks/audio/external").toBool();
    const QVariant subIndex = m_player->getProperty("current-tracks/sub/ff-index");
    const bool subOutside = m_player->getProperty("current-tracks/sub/external").toBool();
    const bool subChosen = subIndex.isValid() && !subOutside;
    const QString subFile = subOutside ? m_player->getProperty("current-tracks/sub/external-filename").toString() : QString();
    const bool subVisible = m_player->getProperty("sub-visibility").toBool();
    m_subtitlesBase.clear();
    if (dlna && ours && !link.isEmpty() && !audioOutside
        && (m_player->audioTracks().size() > 1 || (subVisible && (subChosen || !subFile.isEmpty())))) {
        // the input: the file, or a torrent through this server (read as the TV would)
        const QString input = url.isLocalFile() ? url.toLocalFile()
                                                : QStringLiteral("http://127.0.0.1:%1%2").arg(m_server->port()).arg(QUrl(link).path(QUrl::FullyEncoded));
        const QString me = QUrl(link).host();
        m_remuxBase = QStringLiteral("http://%1:%2%3").arg(me).arg(m_server->port())
                          .arg(m_server->addRemux(input, audioIndex.isValid() ? audioIndex.toInt() : -1, subChosen ? subIndex.toInt() : -1));
        // the subtitles chosen here as SRT beside it: the file's own (text
        // ones), or a file or address added (downloaded, an add-on's)
        if (subVisible && (subChosen || !subFile.isEmpty())) {
            const QString subtitlesInput = subFile.isEmpty() ? input
                                           : QUrl(subFile).isLocalFile() ? QUrl(subFile).toLocalFile() : subFile;
            m_subtitlesBase = QStringLiteral("http://%1:%2%3").arg(me).arg(m_server->port())
                                  .arg(m_server->addSubtitles(subtitlesInput, subFile.isEmpty() ? subIndex.toInt() : -1));
            m_server->setRemuxSubtitles(QUrl(m_remuxBase).path(), m_subtitlesBase);
        }
        m_remuxing = true;
        m_offset = m_startAt;
        link = m_remuxBase + QStringLiteral("?t=") + QString::number(qint64(m_startAt));
        mime = QStringLiteral("video/x-matroska");
        qCWarning(lcCast) << "casting with only the tracks chosen here: audio" << audioIndex << "subtitles" << (subChosen ? subIndex : QVariant());
    }
    qCDebug(lcCast) << "casting" << link << "to" << device.value(QStringLiteral("name")).toString() << mime;
    // the player here waits (where it is, for coming back)
    m_player->setPaused(true);
    setState(QStringLiteral("connecting"));
    if (device.value(QStringLiteral("kind")).toString() == u"chromecast")
        m_link = std::make_unique<ChromecastLink>(this, host, device.value(QStringLiteral("port")).toInt());
    else
        m_link = std::make_unique<DlnaLink>(this, device.value(QStringLiteral("control")).toString());
    m_castMime = mime;
    m_link->subtitles = m_subtitlesBase.isEmpty() ? QString() : m_subtitlesBase + QStringLiteral("?t=") + QString::number(qint64(m_startAt));
    // (a remux starts where it plays: nothing to seek to)
    m_link->load(link, m_title, mime, m_remuxing ? 0 : m_startAt);
    emit message(tr("Playing on %1").arg(deviceName()));
}

void Cast::togglePause()
{
    if (m_link)
        m_link->setPaused(!m_link->paused);
}

void Cast::seek(double seconds)
{
    if (!m_link)
        return;
    const double to = std::max(0.0, seconds);
    if (m_remuxing) {
        // a remux starts again from there (the TV cannot seek in it)
        m_offset = to;
        if (!m_subtitlesBase.isEmpty())
            m_link->subtitles = m_subtitlesBase + QStringLiteral("?t=") + QString::number(qint64(to));
        m_link->load(m_remuxBase + QStringLiteral("?t=") + QString::number(qint64(to)), m_title, m_castMime, 0);
    } else {
        m_link->seek(to);
    }
    m_time = to;
    emit timeChanged();
}

void Cast::seekRelative(double seconds)
{
    seek(m_time + seconds);
}

void Cast::stop()
{
    if (!m_link)
        return;
    const double at = m_time;
    m_link->stop();
    // (a moment for the last word to go out)
    CastLink *closing = m_link.release();
    QTimer::singleShot(800, QCoreApplication::instance(), [closing] { delete closing; });
    m_device.clear();
    m_remuxing = false;
    setState(QString());
    // here again, where the TV was
    if (!m_player->idle() && at > 1)
        m_player->jumpTo(at);
    emit message(tr("Playing here again"));
}

void Cast::setState(const QString &state, const QString &error)
{
    if (state == m_state && error == m_error)
        return;
    m_state = state;
    m_error = error;
    emit stateChanged();
}

void Cast::setTime(double time, double duration)
{
    // (a remux: the TV counts from where it started, and knows no length)
    if (m_remuxing) {
        m_time = m_offset + time;
        emit timeChanged();
        return;
    }
    m_time = time;
    if (duration > 0)
        m_duration = duration;
    emit timeChanged();
}
