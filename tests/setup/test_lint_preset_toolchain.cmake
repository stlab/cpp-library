# SPDX-License-Identifier: BSL-1.0
cmake_minimum_required(VERSION 3.24)

get_filename_component(toolkit "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
string(RANDOM LENGTH 12 ALPHABET 0123456789abcdef id)
set(root "${toolkit}/build/lint-toolchain-${id}")
set(source "${root}/source")
file(MAKE_DIRECTORY "${source}/include/fixture")

function(run)
    execute_process(COMMAND ${ARGN} WORKING_DIRECTORY "${source}"
        RESULT_VARIABLE status OUTPUT_VARIABLE out ERROR_VARIABLE err)
    if(NOT status EQUAL 0)
        message(FATAL_ERROR "Command failed (${status}): ${ARGN}\n${out}\n${err}")
    endif()
endfunction()

file(WRITE "${source}/CMakeLists.txt" [=[
cmake_minimum_required(VERSION 3.24)
include("${TOOLKIT}/cpp-library.cmake")
cpp_library_enable_dependency_tracking()
project(fixture LANGUAGES CXX)
include(CTest)
set(CPP_LIBRARY_VERSION_fixture 1.0.0)
cpp_library_setup(DESCRIPTION "Lint preset toolchain fixture" NAMESPACE fixture HEADERS fixture.hpp)
get_property(provider GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED)
if(NOT provider)
    message(FATAL_ERROR "The generated preset prevented dependency-provider registration")
endif()
if(EXPECTED_TOOLCHAIN AND NOT marker STREQUAL EXPECTED_TOOLCHAIN)
    message(FATAL_ERROR "Expected '${EXPECTED_TOOLCHAIN}' toolchain, got '${marker}'")
endif()
if(CMAKE_HOST_WIN32 AND EXPECTED_TOOLCHAIN AND NOT CMAKE_CXX_COMPILER_ID STREQUAL "MSVC")
    message(FATAL_ERROR "The generated preset replaced the custom toolchain's MSVC compiler")
endif()
if(EXPECTED_TOOLCHAIN AND (CMAKE_CXX_CLANG_TIDY OR CMAKE_C_CLANG_TIDY))
    message(FATAL_ERROR "The generated preset initialized lint globally")
endif()
]=])
file(WRITE "${source}/include/fixture/fixture.hpp" "#pragma once\n")
foreach(selection env cli)
    file(WRITE "${root}/${selection}.cmake" [=[
if(CMAKE_HOST_WIN32)
    set(CMAKE_CXX_COMPILER cl)
endif()
]=])
endforeach()
file(APPEND "${root}/env.cmake" "set(marker from_environment)\n")
file(APPEND "${root}/cli.cmake" "set(marker from_command_line)\n")

unset(ENV{CMAKE_TOOLCHAIN_FILE})
run("${CMAKE_COMMAND}" -S "${source}" -B "${root}/bootstrap" -G Ninja
    "-DTOOLKIT=${toolkit}" -DFIXTURE_INSTALL=OFF -DBUILD_TESTING=OFF)
run("${CMAKE_COMMAND}" --preset init "-DTOOLKIT=${toolkit}")

set(ENV{CMAKE_TOOLCHAIN_FILE} "${root}/env.cmake")
set(analyzer "-DCPP_LIBRARY_CXX_CLANG_TIDY=${CMAKE_COMMAND};-E;true")
execute_process(COMMAND "${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/env"
    "-DTOOLKIT=${toolkit}" -DEXPECTED_TOOLCHAIN=from_environment "${analyzer}"
    WORKING_DIRECTORY "${source}" RESULT_VARIABLE status OUTPUT_VARIABLE out ERROR_VARIABLE err)
if(NOT status EQUAL 0)
    message(FATAL_ERROR "The generated preset ignored the environment toolchain:\n${out}\n${err}")
endif()
message(STATUS "PASS generated lint preset honors the environment toolchain and dependency provider")

execute_process(COMMAND "${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/cli"
    "-DTOOLKIT=${toolkit}" "-DCMAKE_TOOLCHAIN_FILE=${root}/cli.cmake"
    -DEXPECTED_TOOLCHAIN=from_command_line "${analyzer}"
    WORKING_DIRECTORY "${source}" RESULT_VARIABLE status OUTPUT_VARIABLE out ERROR_VARIABLE err)
if(NOT status EQUAL 0)
    message(FATAL_ERROR "The generated preset ignored the command-line toolchain:\n${out}\n${err}")
endif()
message(STATUS "PASS command-line toolchain takes precedence over the environment")

if(CMAKE_HOST_WIN32)
    execute_process(COMMAND "${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/bare-analyzer"
        "-DTOOLKIT=${toolkit}"
        WORKING_DIRECTORY "${source}" RESULT_VARIABLE status OUTPUT_QUIET ERROR_VARIABLE err)
    string(REGEX REPLACE "[ \t\r\n]+" " " diagnostic "${err}")
    if(status EQUAL 0 OR NOT diagnostic MATCHES "custom Windows toolchain must select an absolute analyzer")
        message(FATAL_ERROR "A bare analyzer name must not fall back to PATH:\n${err}")
    endif()
    run("${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/no-analyzer"
        "-DTOOLKIT=${toolkit}" -DEXPECTED_TOOLCHAIN=from_environment -DCPP_LIBRARY_CXX_CLANG_TIDY=)
    message(STATUS "PASS custom Windows toolchain rejects PATH analysis and accepts disabling lint")
endif()

file(REMOVE_RECURSE "${root}")
