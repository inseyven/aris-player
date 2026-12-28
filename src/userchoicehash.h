// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - the hash Windows keeps next to the user's choice of default app
// (HKCU\...\FileExts\<ext>\UserChoice). The algorithm is the one documented by
// Mozilla's WindowsUserChoice.cpp (MPL 2.0) and PS-SFTA (MIT); it is checked
// against an independent port of the latter in tools/test_userchoicehash.
#pragma once

#include <QByteArray>
#include <QCryptographicHash>
#include <QString>

#include <cstdint>
#include <cstring>

namespace UserChoice {

// `input` is the lower-case string ext + user SID + ProgId + timestamp + the
// "User Choice set via Windows User Experience {...}" constant
inline QString hash(const QString &input)
{
    // UTF-16 with the terminator, as Windows hashes it
    QByteArray bytes(reinterpret_cast<const char *>(input.utf16()), (input.size() + 1) * 2);
    const int blocks = int(bytes.size() / 8); // incomplete blocks are ignored
    if (blocks == 0)
        return QString();

    const QByteArray digest = QCryptographicHash::hash(bytes, QCryptographicHash::Md5);
    uint32_t md5[2];
    std::memcpy(md5, digest.constData(), sizeof(md5));

    const uint32_t c0[2][5] = {{md5[0] | 1, 0xCF98B111u, 0x87085B9Fu, 0x12CEB96Du, 0x257E1D83u},
                               {md5[1] | 1, 0xA27416F5u, 0xD38396FFu, 0x7C932B89u, 0xBFA49F69u}};
    const uint32_t c1[2][5] = {{md5[0] | 1, 0xEF0569FBu, 0x689B6B9Fu, 0x79F8A395u, 0xC3EFEA97u},
                               {md5[1] | 1, 0xC31713DBu, 0xDDCD1F0Fu, 0x59C3AF2Du, 0x35BD1EC9u}};
    const auto swap = [](uint32_t v) { return (v >> 16) | (v << 16); };

    uint32_t h0 = 0, h1 = 0, h0Acc = 0, h1Acc = 0;
    for (int i = 0; i < blocks; ++i) {
        for (int j = 0; j < 2; ++j) {
            uint32_t in;
            std::memcpy(&in, bytes.constData() + (i * 2 + j) * 4, 4);

            h0 += in;
            h0 *= c0[j][0];
            h0 = swap(h0) * c0[j][1];
            h0 = swap(h0) * c0[j][2];
            h0 = swap(h0) * c0[j][3];
            h0 = swap(h0) * c0[j][4];
            h0Acc += h0;

            h1 += in;
            h1 = swap(h1) * c1[j][1] + h1 * c1[j][0];
            h1 = (h1 >> 16) * c1[j][2] + h1 * c1[j][3];
            h1 = swap(h1) * c1[j][4] + h1;
            h1Acc += h1;
        }
    }
    const uint32_t out[2] = {h0 ^ h1, h0Acc ^ h1Acc};
    return QString::fromLatin1(QByteArray(reinterpret_cast<const char *>(out), sizeof(out)).toBase64());
}

// the string hashed for `ext` (".mkv"), the user's SID, the ProgId and the
// minute the UserChoice key is written (FILETIME, UTC)
inline QString input(const QString &ext, const QString &sid, const QString &progId, uint32_t fileTimeHigh, uint32_t fileTimeLow)
{
    return (ext + sid + progId
            + QStringLiteral("%1%2").arg(fileTimeHigh, 8, 16, QLatin1Char('0')).arg(fileTimeLow, 8, 16, QLatin1Char('0'))
            + QStringLiteral("User Choice set via Windows User Experience {D18B6DD5-6124-4341-9318-804003BAFA0B}"))
        .toLower();
}

} // namespace UserChoice
