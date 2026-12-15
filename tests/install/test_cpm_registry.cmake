# SPDX-License-Identifier: BSL-1.0
#
# Unit tests for resolving dependencies added through CPM.
#
# CPM records every added package in `CPM_PACKAGES` and its version in
# `CPM_PACKAGE_<name>_VERSION`, including packages served from `CPM_SOURCE_CACHE`, which
# bypass `FetchContent_MakeAvailable()` and therefore the dependency provider.

run_test("CPM package from source cache without provider tracking")
set(CPM_PACKAGES "cel-runtime")
set(CPM_PACKAGE_cel-runtime_VERSION "1.1.0")
mock_target_links(cpm1_target "cel::runtime")
_cpp_library_generate_dependencies(RESULT cpm1_target "cel" UNVERIFIED)
verify_output("${RESULT}" "find_dependency(cel-runtime 1.1.0)" "CPM cached package resolves with version")
verify_output("${UNVERIFIED}" "" "CPM cached package is verified")

foreach(consumer_namespace adobe stlab)
    run_test("CPM source-cache packages consumed by ${consumer_namespace}")
    set(CPM_PACKAGES "stlab-copy-on-write;stlab-enum-ops;stlab")
    set(CPM_PACKAGE_stlab-copy-on-write_VERSION "1.1.1")
    set(CPM_PACKAGE_stlab-enum-ops_VERSION "1.2.0")
    set(CPM_PACKAGE_stlab_VERSION "2.0.0")
    foreach(package IN LISTS CPM_PACKAGES)
        set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_${package}" "")
    endforeach()
    mock_target_links(cpm_cross_namespace
        "stlab::copy-on-write" "stlab::enum-ops" "stlab::stlab")
    _cpp_library_generate_dependencies(RESULT cpm_cross_namespace "${consumer_namespace}" UNVERIFIED)
    verify_output("${RESULT}"
        "find_dependency(stlab-copy-on-write 1.1.1)\nfind_dependency(stlab-enum-ops 1.2.0)\nfind_dependency(stlab 2.0.0)"
        "CPM package identities are independent of consumer namespace")
    verify_output("${UNVERIFIED}" "" "Cached cross-namespace packages are verified")
endforeach()

run_test("CPM package tracked by FetchContent takes CPM version")
_cpp_library_dependency_provider(FETCHCONTENT_MAKEAVAILABLE_SERIAL stlab-enum-ops
    SOURCE_DIR /cache/stlab-enum-ops BINARY_DIR /build/_deps/stlab-enum-ops-build
    GIT_REPOSITORY https://github.com/stlab/stlab-enum-ops.git GIT_TAG v1.0.0
    EXCLUDE_FROM_ALL SYSTEM)
set(CPM_PACKAGES "stlab-enum-ops")
set(CPM_PACKAGE_stlab-enum-ops_VERSION "1.0.0")
mock_target_links(cpm2_target "stlab::enum-ops")
_cpp_library_generate_dependencies(RESULT cpm2_target "adobe")
verify_output("${RESULT}" "find_dependency(stlab-enum-ops 1.0.0)" "FetchContent-tracked CPM package gains version")

run_test("FetchContent tracking records only the dependency name")
_cpp_library_dependency_provider(FETCHCONTENT_MAKEAVAILABLE_SERIAL cel-runtime
    SOURCE_DIR /cache/cel-runtime GIT_TAG 2dd73e9c26c6d02c79bfb26f82521c62a1bfd079)
_cpp_library_get_all_tracked_deps(TRACKED)
verify_output("${TRACKED}" "cel-runtime" "Declaration arguments are not tracked as packages")

run_test("CPM package without a derivable version")
set(CPM_PACKAGES "cel-runtime")
set(CPM_PACKAGE_cel-runtime_VERSION "0")
mock_target_links(cpm4_target "cel::runtime")
_cpp_library_generate_dependencies(RESULT cpm4_target "cel" UNVERIFIED)
verify_output("${RESULT}" "find_dependency(cel-runtime)" "CPM placeholder version 0 is omitted")
verify_output("${UNVERIFIED}" "" "Versionless CPM package is verified")

run_test("CPM version derived from an abbreviated hash or branch")
set(CPM_PACKAGES "cel-runtime;stlab-enum-ops")
set(CPM_PACKAGE_cel-runtime_VERSION "2")
set(CPM_PACKAGE_stlab-enum-ops_VERSION "3.")
mock_target_links(cpm6_target "cel::runtime")
_cpp_library_generate_dependencies(RESULT cpm6_target "cel")
verify_output("${RESULT}" "find_dependency(cel-runtime)" "Single-component tag-derived version is omitted")
mock_target_links(cpm7_target "stlab::enum-ops")
_cpp_library_generate_dependencies(RESULT cpm7_target "stlab")
verify_output("${RESULT}" "find_dependency(stlab-enum-ops)" "Malformed tag-derived version is omitted")

run_test("Provider find_package tracking takes precedence over CPM registry")
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Qt6" "Qt6 6.5.0 COMPONENTS Core")
set_property(GLOBAL APPEND PROPERTY _CPP_LIBRARY_ALL_TRACKED_DEPS "Qt6")
set(CPM_PACKAGES "Qt6")
set(CPM_PACKAGE_Qt6_VERSION "6.5.0")
mock_target_links(cpm5_target "Qt6::Core")
_cpp_library_generate_dependencies(RESULT cpm5_target "mylib")
verify_output("${RESULT}" "find_dependency(Qt6 6.5.0 COMPONENTS Core)" "find_package details are preserved")

run_test("CPM registry resolution with dependency installation disabled")
get_filename_component(toolkit_source "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
string(RANDOM LENGTH 16 ALPHABET 0123456789abcdef test_id)
set(registry_root "${toolkit_source}/build/cpm-registry-${test_id}")
file(MAKE_DIRECTORY "${registry_root}/source/dependency/include/stlab")
file(WRITE "${registry_root}/source/dependency/include/stlab/api.hpp" "#pragma once\n")
file(WRITE "${registry_root}/source/dependency/CMakeLists.txt" [=[
project(stlab-enum-ops LANGUAGES CXX)
set(CPP_LIBRARY_VERSION_stlab-enum-ops 1.2.0)
cpp_library_setup(DESCRIPTION "Dependency registry fixture" NAMESPACE stlab HEADERS api.hpp)
]=])
file(WRITE "${registry_root}/source/CMakeLists.txt" [=[
cmake_minimum_required(VERSION 3.24)
include("${TOOLKIT_SOURCE}/cpp-library.cmake")
cpp_library_enable_dependency_tracking()
project(consumer LANGUAGES CXX)
set(STLAB_INSTALL OFF CACHE BOOL "" FORCE)
# Reproduce CPM's source-cache path: add the source directory without FetchContent tracking.
add_subdirectory(dependency)
set(CPM_PACKAGES stlab-enum-ops)
set(CPM_PACKAGE_stlab-enum-ops_VERSION 1.2.0)
add_library(consumer INTERFACE)
target_link_libraries(consumer INTERFACE stlab::enum-ops)
_cpp_library_generate_dependencies(result consumer adobe unverified)
if(NOT result STREQUAL "find_dependency(stlab-enum-ops 1.2.0)" OR unverified)
    message(FATAL_ERROR "Installation-disabled dependency was not resolved: '${result}', '${unverified}'")
endif()
get_property(tracked GLOBAL PROPERTY _CPP_LIBRARY_TRACKED_DEP_stlab-enum-ops)
if(tracked)
    message(FATAL_ERROR "Source-cache fixture unexpectedly used provider tracking: '${tracked}'")
endif()
get_target_property(install_option stlab-enum-ops _CPP_LIBRARY_INSTALL_OPTION)
if(${install_option} OR EXISTS "${CMAKE_CURRENT_BINARY_DIR}/dependency/stlab-enum-opsConfig.cmake")
    message(FATAL_ERROR "Dependency installation was unexpectedly enabled")
endif()
]=])
execute_process(COMMAND "${CMAKE_COMMAND}"
    -S "${registry_root}/source" -B "${registry_root}/build"
    "-DTOOLKIT_SOURCE=${toolkit_source}"
    RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
if(NOT result EQUAL 0)
    message(STATUS "CPM registry diagnostics:\n${out}\n${err}")
endif()
verify_output("${result}" "0" "Cross-namespace resolution does not require dependency installation")
file(REMOVE_RECURSE "${registry_root}")
