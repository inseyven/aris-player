// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// Small secrets kept by the system for ARIS: a film's code bought from an
// add-on, a Studio device key. Windows: the Credential Manager; macOS: the
// keychain; Linux: a file only its user can read.
#pragma once

#include <QByteArray>
#include <QString>
#include <QStringList>

namespace SecretStore {

// names are "ARIS/<what>/<which>"
bool set(const QString &name, const QByteArray &secret);
QByteArray get(const QString &name);
void remove(const QString &name);
// the names that start with `prefix`
QStringList list(const QString &prefix);

} // namespace SecretStore
