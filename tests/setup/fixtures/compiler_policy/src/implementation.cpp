// SPDX-License-Identifier: BSL-1.0
#include <fixture/policy.hpp>

int implementation() {
#ifdef FIXTURE_WARNING
    int unused_entity;
#endif
#ifdef FIXTURE_TIDY_FAILURE
    int* pointer = 0;
    return pointer ? 1 : 0;
#else
    return fixture::value();
#endif
}
