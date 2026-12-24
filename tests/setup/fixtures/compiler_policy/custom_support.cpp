// SPDX-License-Identifier: BSL-1.0
#include <custom.hpp>
#include <fixture/policy.hpp>

#ifndef CUSTOM_SUPPORT_CONFIGURED
#error Target-specific compile definitions are missing.
#endif

int custom_value() {
#ifdef FIXTURE_WARNING
    int unused_entity;
#endif
    return fixture::value();
}
