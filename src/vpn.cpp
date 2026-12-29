// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#ifdef _WIN32
#ifndef _WIN32_WINNT
#define _WIN32_WINNT 0x0A00
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#else
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>
#endif

#include "vpn.h"
#include "settings.h"

#include <QLoggingCategory>
#include <QRegularExpression>

#include <algorithm>

Q_LOGGING_CATEGORY(lcVpn, "aris.vpn", QtInfoMsg)

namespace {

#ifndef _WIN32
// the address the internet's packets would leave from (nothing is sent: a
// datagram socket only picks its way)
in_addr_t towardInternet()
{
    const int s = ::socket(AF_INET, SOCK_DGRAM, 0);
    if (s < 0)
        return 0;
    sockaddr_in to{};
    to.sin_family = AF_INET;
    to.sin_port = htons(53);
    to.sin_addr.s_addr = htonl(0x01010101);
    sockaddr_in me{};
    socklen_t len = sizeof me;
    in_addr_t out = 0;
    if (::connect(s, reinterpret_cast<sockaddr *>(&to), sizeof to) == 0 && getsockname(s, reinterpret_cast<sockaddr *>(&me), &len) == 0)
        out = me.sin_addr.s_addr;
    ::close(s);
    return out;
}
#endif

QString text(const in_addr &a)
{
    char buffer[INET_ADDRSTRLEN] = {};
    inet_ntop(AF_INET, &a, buffer, sizeof buffer);
    return QString::fromLatin1(buffer);
}

// (a self-assigned address: no network behind it)
bool usable(const in_addr &a)
{
    const quint32 n = ntohl(a.s_addr);
    return n != 0 && (n >> 16) != 0xA9FE && (n >> 24) != 127;
}

} // namespace

Vpn::Kind Vpn::kindOf(const QString &name, const QString &description, bool tunnel)
{
    static const auto i = QRegularExpression::CaseInsensitiveOption;
    // virtual machines', containers' and Windows' own tunnels: not VPNs
    static const QRegularExpression machine(QStringLiteral(
        "hyper-v|vethernet|virtualbox|vmware|\\bvmnet|\\bwsl\\b|docker|\\bveth|\\bvirbr|\\bbr-|npcap|loopback|teredo|isatap|6to4|bluetooth|wi-?fi direct|miniport \\((ip|ipv6|network monitor)\\)"), i);
    // one's own computers, joined: the internet does not go through them
    static const QRegularExpression mesh(QStringLiteral("tailscale|zerotier|\\bzt[a-z0-9]{8}|hamachi|radmin|netbird|nebula|meshnet"), i);
    static const QRegularExpression vpn(QStringLiteral(
        "\\bvpn|vpn\\b|wireguard|wintun|\\bwg\\d*\\b|nordlynx|nordvpn|proton|mullvad|openvpn|tap-windows|\\btap\\d*\\b|\\btun\\d*\\b|expressvpn|lightway|surfshark|windscribe|"
        "private internet access|\\bpia\\b|cyberghost|airvpn|ivpn|\\bhide\\.me|tunnelbear|ipvanish|purevpn|torguard|warp|anyconnect|fortinet|forticlient|pangp|globalprotect|juniper|softether|l2tp|pptp|sstp|ikev2|\\bppp\\d*\\b"), i);
    const QString both = name + QLatin1Char('\n') + description;
    if (machine.match(both).hasMatch())
        return NotVpn;
    if (mesh.match(both).hasMatch())
        return IsMesh;
    return tunnel || vpn.match(both).hasMatch() ? IsVpn : NotVpn;
}

const Vpn::Connection *Vpn::choose(const QList<Connection> &all, const QString &wanted)
{
    const auto first = [&](auto fits) {
        const auto it = std::find_if(all.cbegin(), all.cend(), fits);
        return it == all.cend() ? nullptr : &*it;
    };
    if (!wanted.isEmpty())
        return first([&](const Connection &c) { return c.name == wanted; });
    if (const Connection *c = first([](const Connection &c) { return c.routed; }))
        return c;
    return first([](const Connection &c) { return !c.mesh; });
}

QList<Vpn::Connection> Vpn::find()
{
    QList<Connection> out;
#ifdef _WIN32
    // (the one the internet's packets leave by)
    DWORD best = 0;
    if (GetBestInterface(htonl(0x01010101), &best) != NO_ERROR)
        best = 0;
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
        if (a->OperStatus != IfOperStatusUp || a->IfType == IF_TYPE_SOFTWARE_LOOPBACK)
            continue;
        // PPP, a tunnel, a virtual one (WireGuard's and Wintun's say so)
        const bool tunnel = a->IfType == IF_TYPE_PPP || a->IfType == IF_TYPE_TUNNEL || a->IfType == IF_TYPE_PROP_VIRTUAL;
        const QString name = QString::fromWCharArray(a->FriendlyName);
        const Kind kind = kindOf(name, QString::fromWCharArray(a->Description), tunnel);
        if (kind == NotVpn)
            continue;
        for (auto *u = a->FirstUnicastAddress; u; u = u->Next) {
            if (!u->Address.lpSockaddr || u->Address.lpSockaddr->sa_family != AF_INET)
                continue;
            const in_addr address = reinterpret_cast<sockaddr_in *>(u->Address.lpSockaddr)->sin_addr;
            if (!usable(address))
                continue;
            out.append({name, text(address), best != 0 && a->IfIndex == best, kind == IsMesh});
            break;
        }
    }
#else
    const in_addr_t best = towardInternet();
    ifaddrs *list = nullptr;
    if (getifaddrs(&list) != 0)
        return out;
    for (ifaddrs *a = list; a; a = a->ifa_next) {
        if (!a->ifa_addr || a->ifa_addr->sa_family != AF_INET || !(a->ifa_flags & IFF_UP) || (a->ifa_flags & IFF_LOOPBACK))
            continue;
        const QString name = QString::fromLocal8Bit(a->ifa_name);
        // (macOS names every tunnel utun; its own ones have no IPv4 address)
        const Kind kind = kindOf(name, {}, (a->ifa_flags & IFF_POINTOPOINT) != 0);
        const in_addr address = reinterpret_cast<sockaddr_in *>(a->ifa_addr)->sin_addr;
        if (kind != NotVpn && usable(address)
            && std::none_of(out.cbegin(), out.cend(), [&](const Connection &c) { return c.name == name; }))
            out.append({name, text(address), best != 0 && address.s_addr == best, kind == IsMesh});
    }
    freeifaddrs(list);
#endif
    return out;
}

Vpn::Vpn(Settings *settings, QObject *parent)
    : QObject(parent), m_settings(settings)
{
    m_timer.setInterval(2000);
    connect(&m_timer, &QTimer::timeout, this, &Vpn::look);
    connect(settings, &Settings::torrentVpnChanged, this, [this] {
        rearm();
        look();
        emit changed();
    });
    connect(settings, &Settings::torrentVpnNameChanged, this, &Vpn::look);
    if (settings->torrentVpn())
        look();
    rearm();
}

bool Vpn::missing() const
{
    return m_settings->torrentVpn() && m_address.isEmpty();
}

QVariantList Vpn::connections() const
{
    QVariantList out;
    for (const Connection &c : m_all)
        out << QVariantMap{{QStringLiteral("name"), c.name}, {QStringLiteral("routed"), c.routed}, {QStringLiteral("mesh"), c.mesh}};
    return out;
}

void Vpn::setShown(bool shown)
{
    m_shown = shown;
    rearm();
    if (shown)
        look();
}

void Vpn::rearm()
{
    if (m_shown || m_settings->torrentVpn())
        m_timer.start();
    else
        m_timer.stop();
}

void Vpn::look()
{
    const QList<Connection> all = find();
    const Connection *c = choose(all, m_settings->torrentVpnName());
    const QString name = c ? c->name : QString(), address = c ? c->address : QString();
    if (all == m_all && name == m_current && address == m_address)
        return;
    if (name != m_current && m_settings->torrentVpn())
        qCInfo(lcVpn) << (name.isEmpty() ? "not connected" : "connected");
    m_all = all;
    m_current = name;
    m_address = address;
    emit changed();
}
