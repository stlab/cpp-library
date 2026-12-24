#define DOCTEST_CONFIG_IMPLEMENT
#include <doctest/doctest.h>
#include <fixture/api.hpp>

TEST_CASE("custom implementation uses shared main") {
    CHECK(public_value() == 42);
}
