#include "included_main.hpp"
#include <fixture/api.hpp>

TEST_CASE("included implementation and main") {
    CHECK(public_value() == 42);
}
