// Copyright © 2026 Seyven. SPDX-License-Identifier: GPL-3.0-or-later
//
// Qt's static libraries are built by MinGW GCC 14, whose code calls
// __cxa_call_terminate when an exception leaves a noexcept function; an older
// GCC's runtime does not have it. The same as GCC 14's own: the exception
// caught, then std::terminate.
#if defined(__MINGW32__) && defined(__GNUC__) && !defined(__clang__) && __GNUC__ < 14
#include <exception>

extern "C" void *__cxa_begin_catch(void *) noexcept;

extern "C" [[noreturn]] void __cxa_call_terminate(void *exception) noexcept
{
    if (exception)
        __cxa_begin_catch(exception);
    std::terminate();
}
#endif
