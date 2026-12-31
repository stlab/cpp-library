# SPDX-License-Identifier: BSL-1.0
cmake_minimum_required(VERSION 3.24)

if(NOT CMAKE_HOST_WIN32)
    message(STATUS "SKIP Windows lint preset: requires Windows")
    return()
endif()

get_filename_component(toolkit "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
string(RANDOM LENGTH 12 ALPHABET 0123456789abcdef id)
set(root "${toolkit}/build/windows-lint-${id}")
set(source "${root}/source")
file(MAKE_DIRECTORY "${source}/include/fixture" "${source}/tests" "${source}/dependency")

function(run result)
    execute_process(COMMAND ${ARGN} WORKING_DIRECTORY "${source}"
        RESULT_VARIABLE status OUTPUT_VARIABLE out ERROR_VARIABLE err)
    if(NOT status EQUAL 0)
        message(FATAL_ERROR "Command failed (${status}): ${ARGN}\n${out}\n${err}")
    endif()
    set("${result}" "${out}${err}" PARENT_SCOPE)
endfunction()

file(WRITE "${source}/CMakeLists.txt" [=[
cmake_minimum_required(VERSION 3.24)
include("${TOOLKIT}/cpp-library.cmake")
set(CMAKE_PROJECT_TOP_LEVEL_INCLUDES "${CMAKE_CURRENT_LIST_DIR}/caller.cmake")
cpp_library_enable_dependency_tracking()
project(fixture LANGUAGES CXX)
if(NOT caller_hook)
    message(FATAL_ERROR "The generated preset replaced the caller's normal hook")
endif()
include(CTest)
include("${TOOLKIT}/tests/setup/fixtures/mock_doctest.cmake")
set(CPP_LIBRARY_VERSION_fixture 1.0.0)
cpp_library_setup(DESCRIPTION "Windows lint fixture" NAMESPACE fixture
    REQUIRES_CPP_VERSION 20 HEADERS fixture.hpp TESTS fixture_test.cpp)
add_subdirectory(dependency)
if(TARGET fixture_test)
    target_link_libraries(fixture_test PRIVATE dependency)
endif()
if(EXPECTED_LLVM_ROOT)
    if(NOT CMAKE_CXX_COMPILER_FRONTEND_VARIANT STREQUAL "MSVC" OR
            NOT CMAKE_CXX_COMPILER STREQUAL "${EXPECTED_LLVM_ROOT}/bin/clang-cl.exe")
        message(FATAL_ERROR "Expected an absolute clang-cl compiler, got '${CMAKE_CXX_COMPILER}'")
    endif()
    get_property(tidy TARGET fixture_test PROPERTY CXX_CLANG_TIDY)
    if(CPP_LIBRARY_LINT_PRESET AND NOT EXPECT_LINT_DISABLED)
        if(NOT tidy)
            message(FATAL_ERROR "The generated clang-tidy preset did not enable lint on the test")
        endif()
        list(GET tidy 0 analyzer)
        if(NOT analyzer STREQUAL "${EXPECTED_LLVM_ROOT}/bin/clang-tidy.exe")
            message(FATAL_ERROR "Expected an analyzer that matches clang-cl, got '${tidy}'")
        endif()
    elseif(tidy)
        message(FATAL_ERROR "Expected toolkit lint to be disabled, got '${tidy}'")
    endif()
    if(CMAKE_CXX_CLANG_TIDY OR CMAKE_C_CLANG_TIDY)
        message(FATAL_ERROR "Lint must not be initialized globally")
    endif()
elseif(NOT CMAKE_CXX_COMPILER_ID STREQUAL "MSVC")
    message(FATAL_ERROR "Expected the normal preset to use MSVC")
endif()
]=])
file(WRITE "${source}/caller.cmake" "set(caller_hook TRUE)\n")
file(WRITE "${source}/dependency/CMakeLists.txt" [=[
project(dependency LANGUAGES C)
add_library(dependency STATIC dependency.c)
if(EXPECTED_LLVM_ROOT)
    if(NOT CMAKE_C_COMPILER_FRONTEND_VARIANT STREQUAL "MSVC" OR
            NOT CMAKE_C_COMPILER STREQUAL "${EXPECTED_LLVM_ROOT}/bin/clang-cl.exe")
        message(FATAL_ERROR "Expected dependency C compiler to be clang-cl, got '${CMAKE_C_COMPILER}'")
    endif()
    get_property(tidy TARGET dependency PROPERTY C_CLANG_TIDY)
    if(tidy)
        message(FATAL_ERROR "The generated preset linted the C dependency")
    endif()
    add_library(unrelated OBJECT unrelated.cpp)
    get_property(tidy TARGET unrelated PROPERTY CXX_CLANG_TIDY)
    if(tidy)
        message(FATAL_ERROR "The generated preset linted an unrelated C++ target")
    endif()
endif()
]=])
file(WRITE "${source}/dependency/dependency.c" "int fixture_value(void) { return 20; }\n")
file(WRITE "${source}/dependency/unrelated.cpp" "int unrelated() { return 0; }\n")
file(WRITE "${source}/include/fixture/fixture.hpp" [=[
#pragma once
#include <span>

namespace fixture {
inline auto size(std::span<const int> values) -> decltype(values.size()) {
    return values.size();
}
}
]=])
file(WRITE "${source}/tests/fixture_test.cpp" [=[
#include <fixture/fixture.hpp>

extern "C" auto fixture_value() -> int;

auto main() -> int {
    const int value = fixture_value();
    return fixture::size({&value, 1}) == 1 ? 0 : 1;
}
]=])

if(NOT DEFINED ENV{VCINSTALLDIR})
    message(FATAL_ERROR "Run the Windows lint preset regression in an x64 Visual Studio developer environment")
endif()
file(TO_CMAKE_PATH "$ENV{VCINSTALLDIR}" vc)
cmake_path(SET vs_llvm NORMALIZE "${vc}/Tools/Llvm/x64")

run(log "${CMAKE_COMMAND}" -S "${source}" -B "${root}/bootstrap" -G Ninja
    "-DTOOLKIT=${toolkit}" -DFIXTURE_INSTALL=OFF -DBUILD_TESTING=OFF)
file(WRITE "${source}/.clang-tidy" "Checks: invalid-fixture-check\n")
run(log "${CMAKE_COMMAND}" --preset init "-DTOOLKIT=${toolkit}")
file(READ "${source}/.clang-tidy" generated_policy)
if(generated_policy MATCHES "invalid-fixture-check")
    message(FATAL_ERROR "The init preset did not regenerate .clang-tidy")
endif()

run(log "${CMAKE_COMMAND}" --preset test "-DTOOLKIT=${toolkit}")
run(log "${CMAKE_COMMAND}" --build --preset test)
run(log "${CMAKE_CTEST_COMMAND}" --preset test --no-tests=error)
message(STATUS "PASS init-generated normal MSVC configure, build and test")

set(path "$ENV{PATH}")
if(WINDOWS_LINT_HOSTILE_PATH)
    set(hostile "${WINDOWS_LINT_HOSTILE_PATH}")
else()
    set(hostile "${root}/hostile")
    file(MAKE_DIRECTORY "${hostile}")
    file(COPY_FILE "${CMAKE_COMMAND}" "${hostile}/clang-tidy.exe")
endif()
set(ENV{PATH} "${hostile};${path}")

run(log "${CMAKE_COMMAND}" --preset test -B "${root}/transition" "-DTOOLKIT=${toolkit}"
    "-DEXPECTED_LLVM_ROOT=${vs_llvm}" "-DCMAKE_C_COMPILER=${vs_llvm}/bin/clang-cl.exe"
    "-DCMAKE_CXX_COMPILER=${vs_llvm}/bin/clang-cl.exe")
run(log "${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/transition")
message(STATUS "PASS the lint preset enables analysis in an ordinary clang-cl build tree")
run(log "${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/transition"
    -DCPP_LIBRARY_CXX_CLANG_TIDY= -DEXPECT_LINT_DISABLED=ON)
run(log "${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/transition")
message(STATUS "PASS an explicitly empty toolkit command stays disabled on reconfigure")
run(log "${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/transition"
    -U CPP_LIBRARY_CXX_CLANG_TIDY -U EXPECT_LINT_DISABLED)
message(STATUS "PASS clearing an empty cache entry restores the preset default")

run(log "${CMAKE_COMMAND}" --preset clang-tidy "-DTOOLKIT=${toolkit}"
    "-DEXPECTED_LLVM_ROOT=${vs_llvm}")
run(log "${CMAKE_COMMAND}" --preset clang-tidy)
run(log "${CMAKE_COMMAND}" --build --preset clang-tidy --target fixture_check_headers --verbose)
if(NOT log MATCHES "cpp-library-header-lint[.]cmake[^\n]*clang-tidy[.]exe")
    message(FATAL_ERROR "The lint build did not analyze the public header:\n${log}")
endif()
run(log "${CMAKE_COMMAND}" --build --preset clang-tidy --verbose)
if(NOT log MATCHES "__run_co_compile[^\n]*clang-tidy[^\n]*fixture_test[.]cpp")
    message(FATAL_ERROR "The lint build did not analyze the test:\n${log}")
endif()
run(log "${CMAKE_CTEST_COMMAND}" --preset clang-tidy --no-tests=error)
file(READ "${source}/build/clang-tidy/compile_commands.json" database)
if(database MATCHES "/analyze:external-|-fexceptions|-ftemplate-backtrace-limit|-gdwarf")
    message(FATAL_ERROR "The clang-cl build received flags for another compiler")
endif()
message(STATUS "PASS Visual Studio clang-cl (C/C++) and clang-tidy with hostile PATH, header lint and test lint")

if(WINDOWS_LINT_STANDALONE_ROOT)
    file(TO_CMAKE_PATH "${WINDOWS_LINT_STANDALONE_ROOT}" standalone_llvm)
    cmake_path(ABSOLUTE_PATH standalone_llvm NORMALIZE)
    run(log "${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/override"
        "-DTOOLKIT=${toolkit}" "-DCPP_LIBRARY_LLVM_ROOT=${WINDOWS_LINT_STANDALONE_ROOT}"
        "-DEXPECTED_LLVM_ROOT=${standalone_llvm}")
    message(STATUS "PASS explicit LLVM root configures matching absolute C/C++ and analyzer paths")
else()
    message(STATUS "SKIP standalone LLVM configure: set WINDOWS_LINT_STANDALONE_ROOT")
endif()

execute_process(COMMAND "${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/invalid"
    "-DTOOLKIT=${toolkit}" "-DCPP_LIBRARY_LLVM_ROOT=${root}/missing"
    WORKING_DIRECTORY "${source}" RESULT_VARIABLE status OUTPUT_QUIET ERROR_VARIABLE error)
string(REGEX REPLACE "[ \t\r\n]+" " " diagnostic "${error}")
if(status EQUAL 0 OR NOT diagnostic MATCHES "must provide both bin/clang-cl[.]exe and bin/clang-tidy[.]exe")
    message(FATAL_ERROR "An invalid LLVM root must fail without falling back to PATH:\n${error}")
endif()
message(STATUS "PASS invalid LLVM root fails without falling back to PATH")

file(REMOVE_RECURSE "${root}")
