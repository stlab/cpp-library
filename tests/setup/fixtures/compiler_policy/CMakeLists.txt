# SPDX-License-Identifier: BSL-1.0
cmake_minimum_required(VERSION 3.24)
include("${TOOLKIT_SOURCE}/cpp-library.cmake")
project(policy LANGUAGES C CXX)
include(CTest)
set(CPP_LIBRARY_VERSION_policy 1.0.0)
set(FIXTURE_INSTALL OFF CACHE BOOL "" FORCE)
set(BUILD_DOCS OFF CACHE BOOL "" FORCE)

set(ambient_lint "${CMAKE_CXX_CLANG_TIDY}")
if(FIXTURE_LINT_TEST)
    set(explicit_command "${CMAKE_COMMAND};-DLINT_LOG=${FIXTURE_LINT_LOG};-DLINT_TAG=explicit;-P;${CMAKE_CURRENT_SOURCE_DIR}/lint_command.cmake;--fixture-explicit")
    add_library(unrelated OBJECT unrelated.cpp)
    add_library(explicit_parent OBJECT unrelated.cpp)
    set_property(TARGET explicit_parent PROPERTY CXX_CLANG_TIDY "${explicit_command}")
endif()

if(FIXTURE_SCAN_TEST)
    set(FIXTURE_EXPECT_OWNED_SCAN ON)
    if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU" AND
            CMAKE_CXX_COMPILER_VERSION VERSION_GREATER_EQUAL 14.0 AND
            CMAKE_VERSION VERSION_GREATER_EQUAL 3.28 AND FIXTURE_ANALYSIS)
        set(FIXTURE_EXPECT_OWNED_SCAN OFF)
    endif()
    file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/compiler-id.txt" "${CMAKE_CXX_COMPILER_ID}")
    file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/compiler-version.txt" "${CMAKE_CXX_COMPILER_VERSION}")
    function(check_scan_policy)
        foreach(target policy public_test development_example policy_in_source_tests)
            if(TARGET "${target}")
                get_property(scan TARGET "${target}" PROPERTY CXX_SCAN_FOR_MODULES)
                set(expected "${FIXTURE_EXPECT_OWNED_SCAN}")
                if(target STREQUAL "policy" AND FIXTURE_HEADER_ONLY)
                    set(expected "")
                endif()
                if(NOT "${scan}" STREQUAL "${expected}")
                    message(FATAL_ERROR "${target} module scanning was '${scan}', expected '${expected}'")
                endif()
            endif()
        endforeach()
        foreach(target unrelated explicit_parent dependency explicit_dependency consumer)
            get_property(scan TARGET "${target}" PROPERTY CXX_SCAN_FOR_MODULES)
            if(NOT scan)
                message(FATAL_ERROR "${target} module scanning changed unexpectedly")
            endif()
        endforeach()
        # This fixture's assertions complete here. GCC 13/CMake 3.28 cannot
        # generate ordinary targets while module scanning remains globally ON,
        # although this fixture uses C++17 sources. Restore the test's OFF state
        # before generation without changing the assertions above.
        foreach(target policy public_test warning_fail development_example policy_in_source_tests
                unrelated explicit_parent dependency explicit_dependency consumer)
            if(TARGET "${target}")
                set_property(TARGET "${target}" PROPERTY CXX_SCAN_FOR_MODULES OFF)
            endif()
        endforeach()
        set(CMAKE_CXX_SCAN_FOR_MODULES OFF PARENT_SCOPE)
        get_property(index_target TARGET policy PROPERTY _CPP_LIBRARY_CLANGD_TARGET)
        if(index_target)
            get_property(index_lint TARGET "${index_target}" PROPERTY CXX_CLANG_TIDY)
            get_property(index_scan TARGET "${index_target}" PROPERTY CXX_SCAN_FOR_MODULES)
            if(CMAKE_CXX_COMPILER_ID STREQUAL "GNU" AND
                    CMAKE_CXX_COMPILER_VERSION VERSION_GREATER_EQUAL 14.0 AND
                    CMAKE_VERSION VERSION_GREATER_EQUAL 3.28 AND index_lint)
                if(index_scan)
                    message(FATAL_ERROR "clangd header target still scans modules under GCC clang-tidy")
                endif()
            elseif(NOT index_scan)
                message(FATAL_ERROR "clangd header target scanning changed unexpectedly")
            endif()
        endif()
        get_property(dependency_index TARGET dependency PROPERTY _CPP_LIBRARY_CLANGD_TARGET)
        if(dependency_index)
            get_property(dependency_scan TARGET "${dependency_index}" PROPERTY CXX_SCAN_FOR_MODULES)
            if(NOT dependency_scan)
                message(FATAL_ERROR "dependency clangd target scanning changed unexpectedly")
            endif()
        endif()
        if(index_target)
            set_property(TARGET "${index_target}" PROPERTY CXX_SCAN_FOR_MODULES OFF)
        endif()
        if(dependency_index)
            set_property(TARGET "${dependency_index}" PROPERTY CXX_SCAN_FOR_MODULES OFF)
        endif()
        if(NOT CMAKE_CXX_SCAN_FOR_MODULES)
            message(FATAL_ERROR "The module scanning initializer changed unexpectedly")
        endif()
    endfunction()
endif()

set(sources)
if(NOT FIXTURE_HEADER_ONLY)
    set(sources SOURCES implementation.cpp library.c)
endif()
set(development_args)
if(FIXTURE_SKIP_ALL_HEADERS)
    set_source_files_properties(include/fixture/policy.hpp PROPERTIES SKIP_LINTING ON)
endif()
if(BUILD_TESTING)
    include("${TOOLKIT_SOURCE}/tests/setup/fixtures/mock_doctest.cmake")
endif()
if(FIXTURE_DEVELOPMENT)
    set(development_args TESTS public_test.cpp warning_fail.cpp
        EXAMPLES development_example.cpp)
endif()
cpp_library_setup(
    DESCRIPTION "Compiler policy fixture"
    NAMESPACE fixture
    HEADERS policy.hpp
    REQUIRES_CPP_VERSION "${CMAKE_CXX_STANDARD}"
    ${sources}
    ${development_args}
)
if(FIXTURE_EXPECT_PRESET)
    get_property(command TARGET policy PROPERTY _CPP_LIBRARY_CXX_CLANG_TIDY)
    if(NOT command MATCHES "(^|/)clang-tidy([.]exe)?;--warnings-as-errors=[*](;--extra-arg=/EHsc)?$" OR
            DEFINED CMAKE_CXX_CLANG_TIDY)
        message(FATAL_ERROR "The generated lint preset must select only toolkit-owned targets")
    endif()
endif()
if(FIXTURE_SCAN_TEST AND FIXTURE_MODULE_SET)
    file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/fixture.cppm" "export module fixture;\n")
    target_sources(policy PUBLIC FILE_SET fixture_modules TYPE CXX_MODULES
        FILES "${CMAKE_CURRENT_BINARY_DIR}/fixture.cppm")
endif()
if(NOT FIXTURE_HEADER_ONLY)
    set_property(TARGET policy PROPERTY WINDOWS_EXPORT_ALL_SYMBOLS ON)
    if(FIXTURE_TIDY_FAILURE)
        target_compile_definitions(policy PRIVATE FIXTURE_TIDY_FAILURE)
    endif()
endif()

get_target_property(requirements policy INTERFACE_COMPILE_OPTIONS)
if(NOT "${requirements}" MATCHES "/Zc:__cplusplus")
    message(FATAL_ERROR "MSVC language-version usage requirement is missing: ${requirements}")
endif()

add_executable(consumer consumer.cpp consumer.c)
target_link_libraries(consumer PRIVATE fixture::policy)

if(FIXTURE_CUSTOM_POLICY)
    add_library(custom_support STATIC custom_support.cpp custom_support.c)
    target_include_directories(custom_support PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/custom_include")
    target_compile_definitions(custom_support PRIVATE CUSTOM_SUPPORT_CONFIGURED)
    target_link_libraries(custom_support PRIVATE fixture::policy)
    cpp_library_apply_development_policy(TARGET custom_support OWNER policy)
    target_link_libraries(consumer PRIVATE custom_support)

    add_executable(custom_executable custom_executable.cpp)
    target_include_directories(custom_executable PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/custom_include")
    target_link_libraries(custom_executable PRIVATE custom_support)
    cpp_library_apply_development_policy(TARGET custom_executable OWNER policy)
    cpp_library_copy_runtime_dlls(custom_executable)
    if(FIXTURE_WARNING_TARGET)
        target_compile_definitions("${FIXTURE_WARNING_TARGET}" PRIVATE FIXTURE_WARNING)
    endif()
endif()

if(FIXTURE_DEVELOPMENT)
    if(FIXTURE_WARNING_TARGET STREQUAL "policy_in_source_tests")
        target_compile_definitions(policy PRIVATE
            "$<$<STREQUAL:$<TARGET_PROPERTY:NAME>,policy_in_source_tests>:FIXTURE_WARNING>")
    elseif(FIXTURE_WARNING_TARGET)
        target_compile_definitions("${FIXTURE_WARNING_TARGET}" PRIVATE FIXTURE_WARNING)
    endif()
endif()

if(FIXTURE_LINT_TEST)
    include(FetchContent)
    FetchContent_Declare(policy_dependency SOURCE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/dependency")
    FetchContent_MakeAvailable(policy_dependency)
    foreach(target unrelated dependency)
        get_property(command TARGET "${target}" PROPERTY CXX_CLANG_TIDY)
        if(NOT "${command}" STREQUAL "${ambient_lint}")
            message(FATAL_ERROR "${target} lint setting changed: ${command}")
        endif()
    endforeach()
    foreach(target explicit_parent explicit_dependency)
        get_property(command TARGET "${target}" PROPERTY CXX_CLANG_TIDY)
        if(NOT "${command}" STREQUAL "${explicit_command}")
            message(FATAL_ERROR "${target} explicit lint setting changed: ${command}")
        endif()
    endforeach()
    if(NOT "${CMAKE_CXX_CLANG_TIDY}" STREQUAL ambient_lint)
        message(FATAL_ERROR "Ambient CMake lint settings changed")
    endif()
    if(FIXTURE_HEADER_ONLY)
        set(visibility INTERFACE)
    else()
        set(visibility PUBLIC)
    endif()
    target_link_libraries(policy ${visibility} dependency::dependency)
    target_compile_definitions(policy ${visibility} FIXTURE_PUBLIC_REQUIREMENT)
    set(generated "${CMAKE_CURRENT_BINARY_DIR}/generated/late.hpp")
    add_custom_command(OUTPUT "${generated}"
        COMMAND "${CMAKE_COMMAND}" "-DOUTPUT=${generated}"
            -P "${CMAKE_CURRENT_SOURCE_DIR}/write_header.cmake")
    add_custom_target(generate_late_header DEPENDS "${generated}")
    add_dependencies(policy generate_late_header)
    target_sources(policy ${visibility}
        FILE_SET HEADERS TYPE HEADERS
        BASE_DIRS "${CMAKE_CURRENT_BINARY_DIR}/generated" FILES "${generated}")
    target_sources(policy ${visibility}
        FILE_SET conditional TYPE HEADERS
        BASE_DIRS "${CMAKE_CURRENT_SOURCE_DIR}/include"
        FILES "$<$<CONFIG:Never>:${CMAKE_CURRENT_SOURCE_DIR}/include/fixture/excluded.hpp>")
    set(c_header "${CMAKE_CURRENT_SOURCE_DIR}/include/fixture/c_language.hpp")
    set_source_files_properties("${c_header}" PROPERTIES LANGUAGE C)
    target_sources(policy ${visibility}
        FILE_SET c_language TYPE HEADERS
        BASE_DIRS "${CMAKE_CURRENT_SOURCE_DIR}/include"
        FILES "$<$<CONFIG:Debug>:${c_header}>")
    if(CMAKE_VERSION VERSION_GREATER_EQUAL 3.27)
        set(skipped "${CMAKE_CURRENT_SOURCE_DIR}/include/fixture/skipped.hpp")
        set_source_files_properties("${skipped}" PROPERTIES SKIP_LINTING ON)
        target_sources(policy ${visibility}
            FILE_SET skipped TYPE HEADERS
            BASE_DIRS "${CMAKE_CURRENT_SOURCE_DIR}/include" FILES "${skipped}")
        set(conditional_skipped "${CMAKE_CURRENT_SOURCE_DIR}/include/fixture/conditional_skipped.hpp")
        set_source_files_properties("${conditional_skipped}" PROPERTIES SKIP_LINTING ON)
        target_sources(policy ${visibility}
            FILE_SET conditional_skipped TYPE HEADERS
            BASE_DIRS "${CMAKE_CURRENT_SOURCE_DIR}/include"
            FILES "$<$<CONFIG:Debug>:${conditional_skipped}>")
    endif()
endif()
if(FIXTURE_SCAN_TEST)
    cmake_language(DEFER CALL check_scan_policy)
endif()
