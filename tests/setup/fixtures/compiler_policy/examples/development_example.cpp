// SPDX-License-Identifier: BSL-1.0
#include <fixture/policy.hpp>

int main() {
#ifdef FIXTURE_WARNING
    int unused_entity;
#endif
    return fixture::value();
}
