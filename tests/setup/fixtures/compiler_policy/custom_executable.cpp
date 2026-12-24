// SPDX-License-Identifier: BSL-1.0
#include <custom.hpp>

int main() {
#ifdef FIXTURE_WARNING
    int unused_entity;
#endif
    return custom_value();
}
