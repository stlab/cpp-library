// SPDX-License-Identifier: BSL-1.0
#pragma once

static_assert(__cplusplus >= 201703L);
#if defined(_MSC_VER) && !defined(__clang__)
static_assert(__cplusplus == _MSVC_LANG);
#endif

namespace fixture {
inline int value() { return 0; }
}
