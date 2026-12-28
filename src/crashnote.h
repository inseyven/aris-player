// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
// What the program was busy with, for the crash report in messages.txt: a
// few fixed slots of text (the file playing, the files whose thumbnails are
// being decoded), written without locks and read by the crash handler.
#pragma once

#include <QString>

namespace CrashNote {
enum { Playing = 0, FirstThumb = 1, Slots = 10 };
// (empty text clears the slot)
void set(int slot, const QString &text);
// a free thumbnail slot for this decode (-1 none), and giving it back
int takeThumb(const QString &path);
void releaseThumb(int slot);
// the notes, one per line, for the crash handler
int format(char *out, int size);
} // namespace CrashNote
