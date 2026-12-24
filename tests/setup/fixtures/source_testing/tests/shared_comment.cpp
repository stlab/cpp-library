#include <doctest/doctest.h>
#include <fixture/api.hpp>

// Neither DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN nor main() is defined here.
TEST_CASE("shared runtime despite a comment") {
    CHECK(public_value() == 42);
}
