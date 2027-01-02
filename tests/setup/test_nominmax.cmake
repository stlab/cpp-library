# SPDX-License-Identifier: BSL-1.0
cmake_minimum_required(VERSION 3.24)

get_filename_component(toolkit "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
string(RANDOM LENGTH 12 ALPHABET 0123456789abcdef id)
set(root "${toolkit}/build/nominmax-${id}")
set(source "${root}/source[fixture]")
file(MAKE_DIRECTORY "${source}/include/fixture" "${source}/src" "${source}/tests")

function(run)
    execute_process(COMMAND ${ARGV} RESULT_VARIABLE status OUTPUT_VARIABLE out ERROR_VARIABLE err)
    if(NOT status EQUAL 0)
        message(FATAL_ERROR "Command failed (${status}): ${ARGV}\n${out}\n${err}")
    endif()
endfunction()

file(WRITE "${source}/CMakeLists.txt" [=[
cmake_minimum_required(VERSION 3.24)
include("${TOOLKIT}/cpp-library.cmake")
project(fixture LANGUAGES CXX)
include(CTest)
include("${TOOLKIT}/tests/setup/fixtures/mock_doctest.cmake")
set(CPP_LIBRARY_VERSION_fixture 1.0.0)
set(sources)
if(NOT HEADER_ONLY)
    set(sources SOURCES implementation.cpp)
endif()
cpp_library_setup(DESCRIPTION "Windows min/max policy fixture" NAMESPACE fixture
    HEADERS fixture.hpp ${sources} TESTS standalone.cpp SHARED_TEST_MAIN OFF)
if(OPT_OUT)
    set_property(TARGET fixture PROPERTY CPP_LIBRARY_DISABLE_NOMINMAX ON)
endif()
if(OPT_OUT)
    if(HEADER_ONLY)
        target_compile_definitions(fixture INTERFACE EXPECT_NO_NOMINMAX)
    else()
        target_compile_definitions(fixture PUBLIC EXPECT_NO_NOMINMAX)
    endif()
endif()
add_executable(consumer consumer.cpp)
target_link_libraries(consumer PRIVATE fixture::fixture)
function(add_same_named_consumer)
    add_executable(fixture_verify_interface_header_sets consumer.cpp)
    target_link_libraries(fixture_verify_interface_header_sets PRIVATE fixture::fixture)
endfunction()
if(DEFER_NAME_COLLISION)
    cmake_language(DEFER CALL add_same_named_consumer)
elseif(CHECK_NAME_COLLISION)
    add_same_named_consumer()
endif()
if(SKIP_VERIFICATION_HEADER)
    set_source_files_properties(include/fixture/fixture.hpp PROPERTIES SKIP_LINTING ON)
endif()
]=])

file(WRITE "${source}/include/fixture/fixture.hpp" [=[
#pragma once

#if defined(_WIN32) && !defined(EXPECT_NO_NOMINMAX)
#  if !defined(NOMINMAX)
#    error Windows toolkit targets must define NOMINMAX
#  endif
#  include <windows.h>
#  include <algorithm>
inline int fixture_minmax() { return std::min(1, std::max(2, 3)); }
#elif defined(NOMINMAX)
#  error NOMINMAX must not be added when opted out or on a non-Windows target
#endif
]=])
file(WRITE "${source}/src/implementation.cpp" "#include <fixture/fixture.hpp>\n")
file(WRITE "${source}/tests/standalone.cpp" "#include <fixture/fixture.hpp>\nint main() { return 0; }\n")
file(WRITE "${source}/consumer.cpp" [=[
#ifdef NOMINMAX
#  error The toolkit default must not propagate to consumers
#endif
int main() { return 0; }
]=])

set(modes no-verifier compiled header-only opt-out header-only-opt-out explicit-verifier)
if(CMAKE_VERSION VERSION_GREATER_EQUAL 3.27)
    list(PREPEND modes deferred-collision skipped-verifier)
endif()
foreach(mode IN LISTS modes)
    set(build "${root}/${mode}")
    set(options)
    set(build_target)
    set(testing ON)
    if(mode MATCHES "^header-only")
        list(APPEND options -DHEADER_ONLY=ON)
    endif()
    if(mode MATCHES "opt-out$")
        list(APPEND options -DOPT_OUT=ON)
    endif()
    if(mode STREQUAL "explicit-verifier")
        set(testing OFF)
        list(APPEND options -DCMAKE_VERIFY_INTERFACE_HEADER_SETS=ON)
        set(build_target --target fixture_verify_interface_header_sets)
    elseif(mode MATCHES "^(no-verifier|skipped-verifier|deferred-collision)$")
        set(testing OFF)
        list(APPEND options -DCHECK_NAME_COLLISION=ON)
        if(NOT mode STREQUAL "no-verifier")
            list(APPEND options -DCMAKE_VERIFY_INTERFACE_HEADER_SETS=ON -DSKIP_VERIFICATION_HEADER=ON)
        endif()
        if(mode STREQUAL "deferred-collision")
            list(APPEND options -DDEFER_NAME_COLLISION=ON)
        endif()
    endif()
    run("${CMAKE_COMMAND}" -S "${source}" -B "${build}" -G Ninja
        "-DTOOLKIT=${toolkit}" -DFIXTURE_INSTALL=OFF "-DBUILD_TESTING=${testing}" ${options})
    run("${CMAKE_COMMAND}" --build "${build}" ${build_target})
    message(STATUS "PASS NOMINMAX: ${mode}")
endforeach()

file(REMOVE_RECURSE "${root}")
