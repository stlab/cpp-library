# SPDX-License-Identifier: BSL-1.0

cmake_minimum_required(VERSION 3.24)
include("${CMAKE_CURRENT_LIST_DIR}/../../cmake/cpp-library-install.cmake")

macro(assert_equal ACTUAL EXPECTED DESCRIPTION)
    if(NOT "${ACTUAL}" STREQUAL "${EXPECTED}")
        message(FATAL_ERROR "${DESCRIPTION}: expected '${EXPECTED}', got '${ACTUAL}'")
    endif()
endmacro()

set_property(GLOBAL PROPERTY _CPP_LIBRARY_TRACKED_DEP_Qt6
    "Qt6 6.5.0 CONFIG COMPONENTS Core")
set(Qt6_Widgets_FOUND FALSE)

_cpp_library_resolve_dependency("Qt6::Core" "consumer" core_call unverified core_component)
assert_equal("${core_call}" "Qt6 6.5.0 CONFIG COMPONENTS Core"
    "Tracked Qt Core call")
assert_equal("${core_component}" "Core" "Tracked Qt Core target")

_cpp_library_resolve_dependency("Qt6::Widgets" "consumer" widgets_call unverified widgets_component)
assert_equal("${widgets_call}" "Qt6 6.5.0 CONFIG COMPONENTS Core"
    "Qt Widgets call retains tracked metadata")
assert_equal("${widgets_component}" "" "Unconfirmed Qt Widgets target is not inferred")

set(Qt6_Widgets_FOUND TRUE)
_cpp_library_resolve_dependency("Qt6::Widgets" "consumer" confirmed_call unverified confirmed_component)
assert_equal("${confirmed_component}" "Widgets"
    "Package component found metadata confirms Qt Widgets")

set_property(GLOBAL PROPERTY _CPP_LIBRARY_TRACKED_DEP_Boost
    "Boost 1.93.0 CONFIG")
set(BOOST_INCLUDE_LIBRARIES "system;date_time;unrelated")

_cpp_library_resolve_dependency("Boost::date_time" "consumer" boost_call unverified boost_component)
assert_equal("${boost_component}" "date_time"
    "Ordinary Boost library target infers its component")

_cpp_library_resolve_dependency("Boost::headers" "consumer" headers_call unverified headers_component)
assert_equal("${headers_component}" "" "Boost umbrella header target is not inferred")

message(STATUS "Dependency component inference checks passed")
