// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// "Free Classics": a sample add-on inside the app (no server): public-domain
// films from the Internet Archive and Blender Studio's open movies, so the
// add-ons can be tried without looking for one. It answers at an address
// that never reaches the network (https://classics.visiv.invalid).
#pragma once

#include <QByteArray>
#include <QString>

namespace SampleAddon {
// its address, as it is added
QString manifestUrl();
// answers for its address (Http's local handler)
bool answer(const QString &url, int *status, QByteArray *body);
}
