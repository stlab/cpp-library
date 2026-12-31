# Compiler-only fixtures do not test registration; source_testing uses real doctest.
if(NOT TARGET doctest::doctest)
    add_library(doctest::doctest INTERFACE IMPORTED)
    set(mock_doctest "${CMAKE_CURRENT_BINARY_DIR}/mock-doctest")
    file(WRITE "${mock_doctest}/doctest/doctest.h" [=[
#pragma once

namespace doctest {
struct Context {
    Context(int, char**) {}
    auto run() -> int;
};
}

#if defined(DOCTEST_CONFIG_IMPLEMENT) || defined(DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN)
auto doctest::Context::run() -> int { return 0; }
#endif

#if defined(DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN)
int main() { return 0; }
#endif
]=])
    set_property(TARGET doctest::doctest PROPERTY INTERFACE_INCLUDE_DIRECTORIES "${mock_doctest}")
endif()
