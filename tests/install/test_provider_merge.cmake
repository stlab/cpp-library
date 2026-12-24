# SPDX-License-Identifier: BSL-1.0
#
# Integration test for dependency provider component merging
# Loads the production tracking function in test mode.

cmake_minimum_required(VERSION 3.24)

set(CPP_LIBRARY_TEST_MODE TRUE)
set_property(GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED TRUE)
include("${CMAKE_CURRENT_LIST_DIR}/../../cmake/cpp-library-dependency-provider.cmake")

message(STATUS "===========================================")
message(STATUS "Provider Component Merging Integration Test")
message(STATUS "===========================================")

# Test: Multiple find_package calls with same package, different components
message(STATUS "Test: Calling find_package(Qt6 COMPONENTS Core) then find_package(Qt6 COMPONENTS Widgets)")

# Clear any existing state
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Qt6")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_ALL_TRACKED_DEPS "")

# First call: find_package(Qt6 6.5.0 COMPONENTS Core)
_cpp_library_track_find_package("Qt6" "6.5.0" "COMPONENTS" "Core")

# Check what was stored
get_property(FIRST_CALL GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Qt6")
message(STATUS "After first call:  ${FIRST_CALL}")

# Second call: find_package(Qt6 6.5.0 COMPONENTS Widgets)
_cpp_library_track_find_package("Qt6" "6.5.0" "COMPONENTS" "Widgets")

# Check what was stored after merge
get_property(MERGED_CALL GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Qt6")
message(STATUS "After second call: ${MERGED_CALL}")

# Verify the result
set(EXPECTED "Qt6 6.5.0 COMPONENTS Core Widgets")
if("${MERGED_CALL}" STREQUAL "${EXPECTED}")
    message(STATUS "✓ PASS: Components correctly merged")
else()
    message(FATAL_ERROR "✗ FAIL: Expected '${EXPECTED}' but got '${MERGED_CALL}'")
endif()

# Test: Third call adds another component
message(STATUS "")
message(STATUS "Test: Adding Network component with third call")
_cpp_library_track_find_package("Qt6" "6.5.0" "COMPONENTS" "Network")

get_property(TRIPLE_CALL GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Qt6")
message(STATUS "After third call:  ${TRIPLE_CALL}")

set(EXPECTED3 "Qt6 6.5.0 COMPONENTS Core Widgets Network")
if("${TRIPLE_CALL}" STREQUAL "${EXPECTED3}")
    message(STATUS "✓ PASS: Third component correctly merged")
else()
    message(FATAL_ERROR "✗ FAIL: Expected '${EXPECTED3}' but got '${TRIPLE_CALL}'")
endif()

# Test: Duplicate component should not be added twice
message(STATUS "")
message(STATUS "Test: Calling again with Core component (should not duplicate)")
_cpp_library_track_find_package("Qt6" "6.5.0" "COMPONENTS" "Core")

get_property(DEDUP_CALL GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Qt6")
message(STATUS "After duplicate:   ${DEDUP_CALL}")

# Should still be the same (Core not duplicated)
if("${DEDUP_CALL}" STREQUAL "${EXPECTED3}")
    message(STATUS "✓ PASS: Duplicate component not added")
else()
    message(FATAL_ERROR "✗ FAIL: Expected '${EXPECTED3}' but got '${DEDUP_CALL}'")
endif()

# Test: CONFIG flag preserved when neither call has COMPONENTS
message(STATUS "")
message(STATUS "Test: CONFIG preserved when neither call has COMPONENTS")

# Clear state
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_MyPackage")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_ALL_TRACKED_DEPS "")

# First call: find_package(MyPackage 1.0 CONFIG)
_cpp_library_track_find_package("MyPackage" "1.0" "CONFIG")

get_property(CONFIG_FIRST GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_MyPackage")
message(STATUS "After first call:  ${CONFIG_FIRST}")

# Verify CONFIG was stored
set(EXPECTED_CONFIG1 "MyPackage 1.0 CONFIG")
if(NOT "${CONFIG_FIRST}" STREQUAL "${EXPECTED_CONFIG1}")
    message(FATAL_ERROR "✗ FAIL: Expected '${EXPECTED_CONFIG1}' but got '${CONFIG_FIRST}'")
endif()

# Second call: find_package(MyPackage 1.0) - no CONFIG flag
_cpp_library_track_find_package("MyPackage" "1.0")

get_property(CONFIG_MERGED GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_MyPackage")
message(STATUS "After second call: ${CONFIG_MERGED}")

# Verify CONFIG was preserved (this was the bug - it would be lost)
set(EXPECTED_CONFIG2 "MyPackage 1.0 CONFIG")
if("${CONFIG_MERGED}" STREQUAL "${EXPECTED_CONFIG2}")
    message(STATUS "✓ PASS: CONFIG flag preserved without components")
else()
    message(FATAL_ERROR "✗ FAIL: Expected '${EXPECTED_CONFIG2}' but got '${CONFIG_MERGED}'")
endif()

# Test: CONFIG keyword in component list bug fix
message(STATUS "")
message(STATUS "Test: CONFIG not treated as component when merging")

# Clear state
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Qt6")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_ALL_TRACKED_DEPS "")

# First call: find_package(Qt6 6.5.0 COMPONENTS Core CONFIG)
_cpp_library_track_find_package("Qt6" "6.5.0" "COMPONENTS" "Core" "CONFIG")

get_property(FIRST_CONFIG GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Qt6")
message(STATUS "After first call:  ${FIRST_CONFIG}")

# Verify initial state
set(EXPECTED_FIRST "Qt6 6.5.0 COMPONENTS Core CONFIG")
if(NOT "${FIRST_CONFIG}" STREQUAL "${EXPECTED_FIRST}")
    message(FATAL_ERROR "✗ FAIL: Expected '${EXPECTED_FIRST}' but got '${FIRST_CONFIG}'")
endif()

# Second call: find_package(Qt6 6.5.0 COMPONENTS Widgets CONFIG)
# This should merge components but NOT treat CONFIG as a component
_cpp_library_track_find_package("Qt6" "6.5.0" "COMPONENTS" "Widgets" "CONFIG")

get_property(MERGED_CONFIG GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Qt6")
message(STATUS "After second call: ${MERGED_CONFIG}")

# Verify CONFIG is at the end, not in the component list
set(EXPECTED_MERGED "Qt6 6.5.0 COMPONENTS Core Widgets CONFIG")
if("${MERGED_CONFIG}" STREQUAL "${EXPECTED_MERGED}")
    message(STATUS "✓ PASS: CONFIG keyword not treated as component")
else()
    message(FATAL_ERROR "✗ FAIL: Expected '${EXPECTED_MERGED}' but got '${MERGED_CONFIG}'")
endif()

# Test: version and component merges preserve the stronger version
message(STATUS "")
message(STATUS "Test: Later higher version is preserved during component merge")
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Versioned")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_ALL_TRACKED_DEPS "")
_cpp_library_track_find_package("Versioned" "1.0" "COMPONENTS" "Core")
_cpp_library_track_find_package("Versioned" "2.0" "COMPONENTS" "Widgets")
get_property(VERSION_MERGED GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Versioned")
set(EXPECTED_VERSION "Versioned 2.0 COMPONENTS Core Widgets")
if("${VERSION_MERGED}" STREQUAL "${EXPECTED_VERSION}")
    message(STATUS "✓ PASS: Stronger version and components are merged")
else()
    message(FATAL_ERROR "✗ FAIL: Expected '${EXPECTED_VERSION}' but got '${VERSION_MERGED}'")
endif()

# Test: EXACT and CONFIG are preserved with components
message(STATUS "")
message(STATUS "Test: EXACT and discovery mode remain in the tracked call")
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_ExactPkg")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_ALL_TRACKED_DEPS "")
_cpp_library_track_find_package("ExactPkg" "3.1.4" "EXACT" "COMPONENTS" "Core" "CONFIG")
get_property(EXACT_CALL GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_ExactPkg")
set(EXPECTED_EXACT "ExactPkg 3.1.4 EXACT COMPONENTS Core CONFIG")
if("${EXACT_CALL}" STREQUAL "${EXPECTED_EXACT}")
    message(STATUS "✓ PASS: EXACT, components, and CONFIG are preserved")
else()
    message(FATAL_ERROR "✗ FAIL: Expected '${EXPECTED_EXACT}' but got '${EXACT_CALL}'")
endif()

message(STATUS "")
message(STATUS "===========================================")
message(STATUS "All provider merging tests passed!")
message(STATUS "===========================================")
