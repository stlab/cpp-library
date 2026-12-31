# SPDX-License-Identifier: BSL-1.0
#
# cpp-library-testing.cmake - Private test configuration and executable support
# 
# Provides cpp_library_copy_runtime_dlls for custom and toolkit-created executables.
# _cpp_library_setup_testing delegates to _cpp_library_setup_executables for compatibility.

# Sets a generated test's project timeout, defaulting to 120 seconds.
function(_cpp_library_set_test_timeout library_target test_name)
    get_target_property(timeout "${library_target}" _CPP_LIBRARY_TEST_TIMEOUT)
    if(NOT timeout)
        set(timeout 120)
    endif()
    set_tests_properties("${test_name}" PROPERTIES TIMEOUT "${timeout}")
endfunction()

# Adds a private, always-defined function-style testing configuration.
function(_cpp_library_setup_testing_config)
    cmake_parse_arguments(ARG "" "TARGET;ENABLED" "" ${ARGN})
    set(directory "${CMAKE_CURRENT_BINARY_DIR}/cpp-library/testing-${ARG_ENABLED}")
    file(CONFIGURE OUTPUT "${directory}/cpp-library/testing.hpp"
        CONTENT "#pragma once\n#define CPP_LIBRARY_TESTING() @ARG_ENABLED@\n" @ONLY)
    target_include_directories("${ARG_TARGET}" BEFORE PRIVATE "${directory}")
endfunction()

# Returns the owner's shared doctest target, reserving names of executable sources in ARGN.
function(_cpp_library_setup_shared_doctest_main owner)
    get_property(main_target TARGET "${owner}" PROPERTY _CPP_LIBRARY_SHARED_TEST_MAIN)
    if(main_target)
        set(CPP_LIBRARY_SHARED_TEST_MAIN "${main_target}" PARENT_SCOPE)
        return()
    endif()

    set(reserved)
    foreach(source IN LISTS ARGN)
        if(EXISTS "${source}")
            get_filename_component(executable "${source}" NAME_WE)
            list(APPEND reserved "${executable}")
        endif()
    endforeach()
    set(base "${owner}_doctest_main")
    set(main_target "${base}")
    set(suffix 0)
    while(TARGET "${main_target}" OR main_target IN_LIST reserved)
        math(EXPR suffix "${suffix} + 1")
        set(main_target "${base}_${suffix}")
    endwhile()

    set(main "${CMAKE_CURRENT_BINARY_DIR}/cpp-library/${main_target}.cpp")
    set(implementation "${CMAKE_CURRENT_BINARY_DIR}/cpp-library/${main_target}_implementation.cpp")
    file(CONFIGURE OUTPUT "${main}" CONTENT
        "#include <doctest/doctest.h>\nauto main(int argc, char** argv) -> int { return doctest::Context(argc, argv).run(); }\n")
    file(CONFIGURE OUTPUT "${implementation}" CONTENT
        "#define DOCTEST_CONFIG_IMPLEMENT\n#include <doctest/doctest.h> // IWYU pragma: keep\n")
    add_library("${main_target}" STATIC "${main}" "${implementation}")
    # Keep archive members separate so custom mains and implementations can replace either one.
    set_target_properties("${main_target}" PROPERTIES UNITY_BUILD OFF)
    target_link_libraries("${main_target}" PUBLIC doctest::doctest)
    _cpp_library_apply_development_policy("${main_target}" "${owner}")
    set_property(TARGET "${owner}" PROPERTY _CPP_LIBRARY_SHARED_TEST_MAIN "${main_target}")
    set(CPP_LIBRARY_SHARED_TEST_MAIN "${main_target}" PARENT_SCOPE)
endfunction()

# Copies finalized build requirements without linking the production implementation.
function(_cpp_library_finish_test_target source destination)
    get_target_property(sources "${source}" SOURCES)
    target_sources("${destination}" PRIVATE ${sources})
    # File-set headers aren't SOURCES; share their generation before any compilation.
    set(header_target "${source}_test_headers")
    if(NOT TARGET "${header_target}")
        get_property(header_sets TARGET "${source}" PROPERTY HEADER_SETS)
        get_property(interface_sets TARGET "${source}" PROPERTY INTERFACE_HEADER_SETS)
        list(APPEND header_sets ${interface_sets})
        list(REMOVE_DUPLICATES header_sets)
        set(headers)
        foreach(header_set IN LISTS header_sets)
            if(header_set STREQUAL "HEADERS")
                get_property(files TARGET "${source}" PROPERTY HEADER_SET)
            else()
                get_property(files TARGET "${source}" PROPERTY "HEADER_SET_${header_set}")
            endif()
            list(APPEND headers ${files})
        endforeach()
        if(headers)
            list(REMOVE_DUPLICATES headers)
            add_custom_target("${header_target}" DEPENDS ${headers})
            add_dependencies("${source}" "${header_target}")
        endif()
    endif()
    if(TARGET "${header_target}")
        add_dependencies("${destination}" "${header_target}")
    endif()
    foreach(property INCLUDE_DIRECTORIES COMPILE_DEFINITIONS COMPILE_OPTIONS
            COMPILE_FEATURES CXX_STANDARD CXX_STANDARD_REQUIRED CXX_EXTENSIONS
            CXX_VISIBILITY_PRESET VISIBILITY_INLINES_HIDDEN POSITION_INDEPENDENT_CODE
            CXX_CLANG_TIDY CXX_COMPILER_LAUNCHER LINK_OPTIONS LINK_DIRECTORIES
            INTERFACE_SYSTEM_INCLUDE_DIRECTORIES
            INTERFACE_LINK_OPTIONS INTERFACE_LINK_DIRECTORIES
            INTERFACE_LINK_LIBRARIES_DIRECT INTERFACE_LINK_LIBRARIES_DIRECT_EXCLUDE)
        get_property(is_set TARGET "${source}" PROPERTY "${property}" SET)
        if(is_set)
            get_target_property(value "${source}" "${property}")
            set_property(TARGET "${destination}" PROPERTY "${property}" "${value}")
        endif()
    endforeach()
    get_target_property(links "${source}" LINK_LIBRARIES)
    if(links)
        target_link_libraries("${destination}" PRIVATE ${links})
    endif()
    get_target_property(interface_links "${source}" INTERFACE_LINK_LIBRARIES)
    if(interface_links)
        target_link_libraries("${destination}" INTERFACE ${interface_links})
    endif()
    get_target_property(dependencies "${source}" MANUALLY_ADDED_DEPENDENCIES)
    if(dependencies)
        add_dependencies("${destination}" ${dependencies})
    endif()
endfunction()

# Configures the separate runner after all implementation requirements are known.
function(_cpp_library_finish_in_source_tests source destination)
    cmake_parse_arguments(ARG "" "SHARED_TEST_MAIN" "" ${ARGN})
    _cpp_library_finish_test_target("${source}" "${destination}")
    _cpp_library_setup_testing_config(TARGET "${destination}" ENABLED 1)
    if(ARG_SHARED_TEST_MAIN)
        target_link_libraries("${destination}" PRIVATE "${ARG_SHARED_TEST_MAIN}")
    else()
        target_link_libraries("${destination}" PRIVATE doctest::doctest)
    endif()
    _cpp_library_apply_development_policy("${destination}" "${source}")
endfunction()

# Creates a separate in-source runner for compiled libraries.
function(_cpp_library_setup_test_support)
    cmake_parse_arguments(ARG "" "TARGET;SHARED_TEST_MAIN" "" ${ARGN})
    get_target_property(type "${ARG_TARGET}" TYPE)
    if(NOT type STREQUAL "INTERFACE_LIBRARY")
        set(runner "${ARG_TARGET}_in_source_tests")
        set(main "${CMAKE_CURRENT_BINARY_DIR}/cpp-library/${runner}.cpp")
        if(ARG_SHARED_TEST_MAIN)
            _cpp_library_setup_shared_doctest_main("${ARG_TARGET}")
            set(shared_main "${CPP_LIBRARY_SHARED_TEST_MAIN}")
            file(CONFIGURE OUTPUT "${main}" CONTENT "// Shared doctest runtime supplies main.\n")
        else()
            set(shared_main "")
            file(CONFIGURE OUTPUT "${main}" CONTENT
                "#define DOCTEST_CONFIG_IMPLEMENT_WITH_MAIN\n#include <doctest/doctest.h>\n")
        endif()
        add_executable("${runner}" "${main}")
        if(ARG_SHARED_TEST_MAIN)
            cmake_language(EVAL CODE
                "cmake_language(DEFER CALL _cpp_library_finish_in_source_tests
                    [[${ARG_TARGET}]] [[${runner}]] SHARED_TEST_MAIN [[${shared_main}]])")
        else()
            cmake_language(EVAL CODE
                "cmake_language(DEFER CALL _cpp_library_finish_in_source_tests
                    [[${ARG_TARGET}]] [[${runner}]])")
        endif()
        cpp_library_copy_runtime_dlls("${runner}")
        add_test(NAME "${runner}" COMMAND "${runner}")
        _cpp_library_set_test_timeout("${ARG_TARGET}" "${runner}")
        set_tests_properties("${runner}" PROPERTIES LABELS doctest
            WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}")
    endif()
endfunction()

# Deploys runtime DLLs beside a custom target on Windows; empty lists need no copy.
# Call in the directory that created the target, as required by POST_BUILD commands.
function(cpp_library_copy_runtime_dlls target)
    if(NOT TARGET "${target}")
        message(FATAL_ERROR "cpp_library_copy_runtime_dlls: Target does not exist: ${target}")
    endif()
    if(WIN32)
        add_custom_command(TARGET ${target} POST_BUILD
            COMMAND "${CMAKE_COMMAND}"
                "-DCPP_LIBRARY_RUNTIME_DLLS=$<TARGET_RUNTIME_DLLS:${target}>"
                "-DCPP_LIBRARY_RUNTIME_DESTINATION=$<TARGET_FILE_DIR:${target}>"
                -P "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/cpp-library-copy-runtime-dlls.cmake"
            VERBATIM)
    endif()
endfunction()

# Delegates to _cpp_library_setup_executables for backward compatibility.
# - Postcondition: test executables configured via _cpp_library_setup_executables
function(_cpp_library_setup_testing)
    set(oneValueArgs
        NAME
        NAMESPACE
        SHARED_TEST_MAIN
    )
    set(multiValueArgs
        TESTS
    )
    
    cmake_parse_arguments(ARG "" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})
    
    # Delegate to the consolidated implementation
    _cpp_library_setup_executables(
        NAME "${ARG_NAME}"
        NAMESPACE "${ARG_NAMESPACE}" 
        TYPE "tests"
        EXECUTABLES "${ARG_TESTS}"
        SHARED_TEST_MAIN "${ARG_SHARED_TEST_MAIN}"
    )
    
endfunction()
