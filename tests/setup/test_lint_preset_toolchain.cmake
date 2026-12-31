# SPDX-License-Identifier: BSL-1.0
cmake_minimum_required(VERSION 3.24)

get_filename_component(toolkit "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
string(RANDOM LENGTH 12 ALPHABET 0123456789abcdef id)
set(root "${toolkit}/build/lint-toolchain-${id}")
set(source "${root}/source")
file(MAKE_DIRECTORY "${source}/include/fixture")

function(run)
    execute_process(COMMAND ${ARGV} WORKING_DIRECTORY "${source}"
        RESULT_VARIABLE status OUTPUT_VARIABLE out ERROR_VARIABLE err)
    if(NOT status EQUAL 0)
        message(FATAL_ERROR "Command failed (${status}): ${ARGN}\n${out}\n${err}")
    endif()
endfunction()

file(WRITE "${source}/CMakeLists.txt" [=[
cmake_minimum_required(VERSION 3.24)
include("${TOOLKIT}/cpp-library.cmake")
cpp_library_enable_dependency_tracking()
if(CHECK_TOOLCHAIN_PRECEDENCE)
    project(fixture LANGUAGES NONE)
else()
    project(fixture LANGUAGES CXX)
endif()
get_property(provider GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED)
if(NOT provider)
    message(FATAL_ERROR "The generated preset prevented dependency-provider registration")
endif()
if(EXPECTED_TOOLCHAIN AND NOT marker STREQUAL EXPECTED_TOOLCHAIN)
    message(FATAL_ERROR "Expected '${EXPECTED_TOOLCHAIN}' toolchain, got '${marker}'")
endif()
if(EXPECTED_CALLER_HOOK AND NOT caller_hook)
    message(FATAL_ERROR "The generated preset replaced the caller's project hook")
endif()
if(CHECK_TOOLCHAIN_PRECEDENCE)
    return()
endif()
if(CMAKE_HOST_WIN32 AND EXPECTED_TOOLCHAIN AND NOT CMAKE_CXX_COMPILER_ID STREQUAL "MSVC")
    message(FATAL_ERROR "The generated preset replaced the custom toolchain's MSVC compiler")
endif()
if(EXPECTED_TOOLCHAIN AND (CMAKE_CXX_CLANG_TIDY OR CMAKE_C_CLANG_TIDY))
    message(FATAL_ERROR "The generated preset initialized lint globally")
endif()
include(CTest)
set(CPP_LIBRARY_VERSION_fixture 1.0.0)
cpp_library_setup(DESCRIPTION "Lint preset toolchain fixture" NAMESPACE fixture HEADERS fixture.hpp)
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
file(WRITE "${root}/caller.cmake" "set(caller_hook TRUE)\n")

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

# Assert the outer toolchain precedence separately from try_compile, which can
# pick up the environment toolchain again on CMake 4.5.
execute_process(COMMAND "${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/cli"
    "-DTOOLKIT=${toolkit}" "-DCMAKE_TOOLCHAIN_FILE=${root}/cli.cmake"
    -DCHECK_TOOLCHAIN_PRECEDENCE=ON -DEXPECTED_TOOLCHAIN=from_command_line "${analyzer}"
    WORKING_DIRECTORY "${source}" RESULT_VARIABLE status OUTPUT_VARIABLE out ERROR_VARIABLE err)
if(NOT status EQUAL 0)
    message(FATAL_ERROR "The generated preset ignored the command-line toolchain:\n${out}\n${err}")
endif()
message(STATUS "PASS command-line toolchain takes precedence without a compiler probe")

unset(ENV{CMAKE_TOOLCHAIN_FILE})
execute_process(COMMAND "${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/cli-native"
    "-DTOOLKIT=${toolkit}" "-DCMAKE_TOOLCHAIN_FILE=${root}/cli.cmake"
    -DEXPECTED_TOOLCHAIN=from_command_line "${analyzer}"
    WORKING_DIRECTORY "${source}" RESULT_VARIABLE status OUTPUT_VARIABLE out ERROR_VARIABLE err)
if(NOT status EQUAL 0)
    message(FATAL_ERROR "The command-line toolchain did not configure a native compiler:\n${out}\n${err}")
endif()
message(STATUS "PASS command-line-only toolchain configures a native compiler")

# No compiler probe or analyzer override should obscure the cached hook replay.
run("${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/caller"
    "-DTOOLKIT=${toolkit}" "-DCMAKE_PROJECT_TOP_LEVEL_INCLUDES=${root}/caller.cmake"
    "-DCMAKE_TOOLCHAIN_FILE=${root}/cli.cmake" -DCPP_LIBRARY_CXX_CLANG_TIDY=
    -DCHECK_TOOLCHAIN_PRECEDENCE=ON -DEXPECTED_CALLER_HOOK=ON)
run("${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/caller")
message(STATUS "PASS bare reconfigure preserves the cached caller hook and dependency provider")

if(CMAKE_HOST_WIN32)
    set(ENV{CMAKE_TOOLCHAIN_FILE} "${root}/env.cmake")
    execute_process(COMMAND "${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/bare-analyzer"
        "-DTOOLKIT=${toolkit}"
        WORKING_DIRECTORY "${source}" RESULT_VARIABLE status OUTPUT_QUIET ERROR_VARIABLE err)
    string(REGEX REPLACE "[ \t\r\n]+" " " diagnostic "${err}")
    if(status EQUAL 0 OR NOT diagnostic MATCHES "custom Windows toolchain must select an absolute analyzer")
        message(FATAL_ERROR "A bare analyzer name must not fall back to PATH:\n${err}")
    endif()
    run("${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/no-analyzer"
        "-DTOOLKIT=${toolkit}" -DEXPECTED_TOOLCHAIN=from_environment -DCPP_LIBRARY_CXX_CLANG_TIDY=)
    run("${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/env")
    run("${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/no-analyzer")
    message(STATUS "PASS bare reconfigure preserves an absolute or explicitly empty toolkit command")

    foreach(path IN ITEMS "C:clang-tidy.exe" "/clang-tidy.exe")
        execute_process(COMMAND "${CMAKE_COMMAND}" --preset clang-tidy -B "${root}/invalid-analyzer"
            "-DTOOLKIT=${toolkit}" "-DCPP_LIBRARY_CXX_CLANG_TIDY=${path}"
            WORKING_DIRECTORY "${source}" RESULT_VARIABLE status OUTPUT_QUIET ERROR_VARIABLE err)
        string(REGEX REPLACE "[ \t\r\n]+" " " diagnostic "${err}")
        if(status EQUAL 0 OR NOT diagnostic MATCHES "custom Windows toolchain must select an absolute analyzer")
            message(FATAL_ERROR "A drive-relative or drive-less analyzer must be rejected:\n${err}")
        endif()
    endforeach()
    message(STATUS "PASS custom Windows toolchain rejects partially rooted analyzer paths")
endif()

file(REMOVE_RECURSE "${root}")
