#include <doctest/doctest.h>
#include <fixture/api.hpp>

TEST_CASE("custom main uses shared implementation") {
    CHECK(public_value() == 42);
}

int main(int argc, char** argv) {
    return doctest::Context(argc, argv).run();
}
