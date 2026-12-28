// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// ARIS - macOS: is an app signed by Seyven? (codesign_mac.mm)
#pragma once

#include <QString>

namespace MacCodeSign {
// the certificate ARIS for macOS is signed with (its SHA-1, public: what an
// official copy's signature has to chain to)
inline constexpr const char *kSeyvenCertificate = "29ff01c81d2f3949a5863855ec1131b395c25b9b";
// this running app (empty path) or the app at `bundle`: signed by Seyven,
// intact, ARIS's identifier
bool signedBySeyven(const QString &bundle = QString());
}
