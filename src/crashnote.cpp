// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
#include "crashnote.h"

#include <atomic>
#include <cstdio>
#include <cstring>

namespace CrashNote {
namespace {
char s_text[Slots][600];
std::atomic<bool> s_used[Slots];
} // namespace

void set(int slot, const QString &text)
{
    if (slot < 0 || slot >= Slots)
        return;
    const QByteArray u = text.toUtf8().left(int(sizeof(s_text[0])) - 1);
    s_text[slot][0] = 0;
    memcpy(s_text[slot], u.constData(), size_t(u.size()));
    s_text[slot][u.size()] = 0;
}

int takeThumb(const QString &path)
{
    for (int i = FirstThumb; i < Slots; ++i) {
        bool expected = false;
        if (s_used[i].compare_exchange_strong(expected, true)) {
            set(i, path);
            return i;
        }
    }
    return -1;
}

void releaseThumb(int slot)
{
    if (slot < FirstThumb || slot >= Slots)
        return;
    s_text[slot][0] = 0;
    s_used[slot] = false;
}

int format(char *out, int size)
{
    int n = 0;
    for (int i = 0; i < Slots && n < size - 1; ++i) {
        if (!s_text[i][0])
            continue;
        n += snprintf(out + n, size_t(size - n), "%s: %s\n", i == Playing ? "playing" : "thumbnail", s_text[i]);
    }
    return n < size ? n : size - 1;
}
} // namespace CrashNote
