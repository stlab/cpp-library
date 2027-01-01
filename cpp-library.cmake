# SPDX-License-Identifier: BSL-1.0
#
# cpp-library.cmake - Modern C++ Library Template
# 
# This file provides common CMake infrastructure for C++ libraries (header-only and compiled).
# Usage: include(cmake/cpp-library.cmake) then call cpp_library_setup(...)

# Determine the directory where this file is located
get_filename_component(CPP_LIBRARY_ROOT "${CMAKE_CURRENT_LIST_FILE}" DIRECTORY)

function(_cpp_library_append_lint_hook)
    if(CPP_LIBRARY_LINT_PRESET AND CMAKE_HOST_WIN32 AND CMAKE_CURRENT_SOURCE_DIR STREQUAL CMAKE_SOURCE_DIR)
        set(hook "${CPP_LIBRARY_ROOT}/cmake/cpp-library-lint-preset.cmake")
        if(NOT hook IN_LIST CMAKE_PROJECT_TOP_LEVEL_INCLUDES)
            list(APPEND CMAKE_PROJECT_TOP_LEVEL_INCLUDES "${hook}")
            set(CMAKE_PROJECT_TOP_LEVEL_INCLUDES "${CMAKE_PROJECT_TOP_LEVEL_INCLUDES}" PARENT_SCOPE)
        endif()
    endif()
endfunction()

if(NOT DEFINED PROJECT_NAME)
    _cpp_library_append_lint_hook()
endif()

# Public function to update project version from git tags after project() has been called.
# This is useful for projects that need custom setup and can't use cpp_library_setup()
# but still want automatic git-based versioning.
#
# Usage:
#   project(my-library)  # No VERSION specified
#   cpp_library_set_version()
#   # Now PROJECT_VERSION and related variables are set from git tags
#
# Uses CPP_LIBRARY_VERSION_<PROJECT_NAME> before Git tags, stripping the 'v' prefix
# from tags. Legacy CPP_LIBRARY_VERSION applies only to the top-level project.
function(cpp_library_set_version)
    _cpp_library_get_git_version(GIT_VERSION)

    # Parse version components
    string(REGEX MATCH "^([0-9]+)\\.([0-9]+)\\.([0-9]+)" VERSION_MATCH "${GIT_VERSION}")
    if(VERSION_MATCH)
        set(VERSION_MAJOR ${CMAKE_MATCH_1})
        set(VERSION_MINOR ${CMAKE_MATCH_2})
        set(VERSION_PATCH ${CMAKE_MATCH_3})
    else()
        set(VERSION_MAJOR 0)
        set(VERSION_MINOR 0)
        set(VERSION_PATCH 0)
    endif()

    # Update project version in parent scope
    set(PROJECT_VERSION ${GIT_VERSION} PARENT_SCOPE)
    set(PROJECT_VERSION_MAJOR ${VERSION_MAJOR} PARENT_SCOPE)
    set(PROJECT_VERSION_MINOR ${VERSION_MINOR} PARENT_SCOPE)
    set(PROJECT_VERSION_PATCH ${VERSION_PATCH} PARENT_SCOPE)

    message(STATUS "cpp-library: Set project version to ${GIT_VERSION}")
endfunction()

# Enable dependency tracking for accurate find_dependency() generation
# This function should be called BEFORE project() to install the dependency provider.
# Requires CMake 3.24+.
#
# Usage:
#   cmake_minimum_required(VERSION 3.24)
#   include(cmake/CPM.cmake)
#   CPMAddPackage("gh:stlab/cpp-library@X.Y.Z")
#   include(${cpp-library_SOURCE_DIR}/cpp-library.cmake)
#   
#   cpp_library_enable_dependency_tracking()  # Must be before project()
#   
#   project(my-library)
#   # Now all find_package/CPM calls are tracked
function(cpp_library_enable_dependency_tracking)
    _cpp_library_append_lint_hook()
    # Add the dependency provider to CMAKE_PROJECT_TOP_LEVEL_INCLUDES
    # This will be processed during the next project() call
    list(APPEND CMAKE_PROJECT_TOP_LEVEL_INCLUDES
        "${CPP_LIBRARY_ROOT}/cmake/cpp-library-dependency-provider.cmake")

    # Propagate to parent scope so project() sees it
    set(CMAKE_PROJECT_TOP_LEVEL_INCLUDES "${CMAKE_PROJECT_TOP_LEVEL_INCLUDES}" PARENT_SCOPE)

    message(STATUS "cpp-library: Dependency tracking will be enabled during project() call")
endfunction()

# Include all the component modules
# Note: Some modules (CTest, cpp-library-install) require project() to be called first
# because they need language/architecture information. These are included in
# cpp_library_setup() which is called after project().
include("${CPP_LIBRARY_ROOT}/cmake/cpp-library-compiler-policy.cmake")
include("${CPP_LIBRARY_ROOT}/cmake/cpp-library-setup.cmake")
include("${CPP_LIBRARY_ROOT}/cmake/cpp-library-testing.cmake")
include("${CPP_LIBRARY_ROOT}/cmake/cpp-library-docs.cmake")
include("${CPP_LIBRARY_ROOT}/cmake/cpp-library-ci.cmake")
include("${CPP_LIBRARY_ROOT}/cmake/cpp-library-clangd.cmake")

# Creates test or example executables and registers them with CTest.
# - Precondition: doctest target available via CPM, source files exist in TYPE directory, enable_testing() called
# - Postcondition: executables created and added as tests (unless in clang-tidy mode)
# - Executables with "_fail" suffix are added as negative compilation tests
function(_cpp_library_setup_executables)
    set(oneValueArgs
        NAME
        NAMESPACE
        TYPE
        SHARED_TEST_MAIN
    )
    set(multiValueArgs
        EXECUTABLES
    )

    cmake_parse_arguments(ARG "" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

    # Extract the clean library name for linking (strip namespace prefix if present)
    string(REPLACE "${ARG_NAMESPACE}-" "" CLEAN_NAME "${ARG_NAME}")
    set(library_target "${ARG_NAMESPACE}::${CLEAN_NAME}")

    # Note: doctest dependency is downloaded by cpp_library_setup before deferring
    # This function assumes doctest::doctest target already exists

    # Determine source directory based on type
    if(ARG_TYPE STREQUAL "examples")
        set(source_dir "examples")
    elseif(ARG_TYPE STREQUAL "tests")
        set(source_dir "tests")
    else()
        message(FATAL_ERROR "_cpp_library_setup_executables: TYPE must be 'examples' or 'tests'")
    endif()
    set(shared_test_main "")

    # Add executables
    foreach(executable IN LISTS ARG_EXECUTABLES)
        # Extract the base name without extension for target naming
        get_filename_component(executable_base "${executable}" NAME_WE)

        if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/${source_dir}/${executable}")

            # Check if this is a compile-fail test (has "_fail" in the name)
            string(FIND "${executable_base}" "_fail" fail_pos)
            if(fail_pos GREATER -1)
                # Negative compile test: this executable must fail to compile
                add_executable(${executable_base} EXCLUDE_FROM_ALL "${source_dir}/${executable}")
                target_link_libraries(${executable_base} PRIVATE ${library_target})
                add_test(
                    NAME compile_${executable_base}
                    COMMAND ${CMAKE_COMMAND} --build ${CMAKE_BINARY_DIR} --target ${executable_base}
                    WORKING_DIRECTORY ${CMAKE_BINARY_DIR}
                )
                set_tests_properties(compile_${executable_base} PROPERTIES WILL_FAIL TRUE)
                _cpp_library_set_test_timeout("${ARG_NAME}" "compile_${executable_base}")
            else()
                # Regular executable - build and link normally
                add_executable(${executable_base} "${source_dir}/${executable}")
                if(NOT shared_test_main AND ARG_TYPE STREQUAL "tests" AND ARG_SHARED_TEST_MAIN)
                    _cpp_library_setup_shared_doctest_main("${ARG_NAME}")
                    set(shared_test_main "${CPP_LIBRARY_SHARED_TEST_MAIN}")
                endif()
                if(shared_test_main)
                    target_link_libraries(${executable_base} PRIVATE ${library_target} "${shared_test_main}")
                else()
                    target_link_libraries(${executable_base} PRIVATE ${library_target} doctest::doctest)
                endif()

                cpp_library_copy_runtime_dlls(${executable_base})

                # Register as CTest test
                add_test(NAME ${executable_base} COMMAND ${executable_base})
                _cpp_library_set_test_timeout("${ARG_NAME}" "${executable_base}")

                # Set test properties for better IDE integration (only for tests)
                if(ARG_TYPE STREQUAL "tests")
                    set_tests_properties(${executable_base} PROPERTIES
                        LABELS "doctest"
                        WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}
                    )
                endif()
            endif()
            _cpp_library_apply_development_policy("${executable_base}" "${ARG_NAME}")
            if(NOT DEFINED CMAKE_CXX_EXTENSIONS)
                set_target_properties(${executable_base} PROPERTIES CXX_EXTENSIONS OFF)
            endif()
        else()
            message(WARNING "${ARG_TYPE} file ${source_dir}/${executable} not found")
        endif()
    endforeach()

endfunction()

# Sets up a C++ header-only or compiled library with testing, docs, and install support.
# - Precondition: PROJECT_NAME defined via project(), at least one HEADERS specified
# - Postcondition: library target created, version set from git tags, optional tests/docs/examples configured
# - When PROJECT_IS_TOP_LEVEL: also configures templates, testing, and docs
# - Installation is controlled by INSTALL_OPTION or uppercase ${NAMESPACE}_INSTALL
#   (defaults to PROJECT_IS_TOP_LEVEL)
# - Installs an existing project-root LICENSE and optional LICENSE_FILES; relative paths
#   are project-root relative, and missing explicit files are errors when installation is enabled
function(cpp_library_setup)
    # Parse arguments
    set(oneValueArgs
        DESCRIPTION # Description string
        NAMESPACE # Namespace (e.g., "stlab")
        REQUIRES_CPP_VERSION # C++ version (default: 20)
        ENABLE_THREADS # Portable thread requirements (default: ON)
        TEST_TIMEOUT # Generated-test timeout in seconds (default: 120)
        INSTALL_OPTION # Custom installation option name
        SHARED_TEST_MAIN # Shared doctest implementation/main target (default: ON)
    )
    set(multiValueArgs
        HEADERS # List of header filenames (e.g., "your_header.hpp")
        SOURCES # List of source filenames (e.g., "your_library.cpp")
        EXAMPLES # Example source files to build (e.g., "example.cpp example_fail.cpp")
        TESTS # Test source files to build (e.g., "tests.cpp")
        DOCS_EXCLUDE_SYMBOLS # Symbols to exclude from docs
        DOCS_INPUTS # Additional documentation files or directories
        DOCS_OPTIONS # Single-line Doxygen assignments applied after the template
        LICENSE_FILES # Additional project-relative or absolute license/notice files
    )

    cmake_parse_arguments(ARG "" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

    if("INSTALL_OPTION" IN_LIST ARG_KEYWORDS_MISSING_VALUES)
        message(FATAL_ERROR "cpp_library_setup: INSTALL_OPTION requires a value")
    endif()
    foreach(keyword DOCS_INPUTS DOCS_OPTIONS LICENSE_FILES ENABLE_THREADS TEST_TIMEOUT SHARED_TEST_MAIN)
        if(keyword IN_LIST ARG_KEYWORDS_MISSING_VALUES)
            message(FATAL_ERROR "cpp_library_setup: ${keyword} requires a value")
        endif()
    endforeach()
    if(DEFINED ARG_SHARED_TEST_MAIN)
        string(TOUPPER "${ARG_SHARED_TEST_MAIN}" ARG_SHARED_TEST_MAIN)
        if(NOT ARG_SHARED_TEST_MAIN MATCHES "^(ON|OFF|YES|NO|TRUE|FALSE|1|0)$")
            message(FATAL_ERROR "cpp_library_setup: SHARED_TEST_MAIN must be ON or OFF")
        endif()
    else()
        set(ARG_SHARED_TEST_MAIN ON)
    endif()
    if(NOT DEFINED ARG_ENABLE_THREADS)
        set(ARG_ENABLE_THREADS ON)
    endif()
    if(DEFINED ARG_TEST_TIMEOUT)
        if(NOT ARG_TEST_TIMEOUT MATCHES "^[0-9]+$" OR
                ARG_TEST_TIMEOUT LESS 1 OR ARG_TEST_TIMEOUT GREATER 2147483647)
            message(FATAL_ERROR
                "cpp_library_setup: TEST_TIMEOUT must be a positive integer in seconds (1 through 2147483647)")
        endif()
    endif()
    set(install_args)
    if(DEFINED ARG_INSTALL_OPTION)
        list(APPEND install_args INSTALL_OPTION "${ARG_INSTALL_OPTION}")
    endif()
    if(ARG_LICENSE_FILES)
        list(APPEND install_args LICENSE_FILES ${ARG_LICENSE_FILES})
    endif()

    # Validate required arguments
    if(NOT ARG_DESCRIPTION)
        message(FATAL_ERROR "cpp_library_setup: DESCRIPTION is required")
    endif()
    if(NOT ARG_NAMESPACE)
        message(FATAL_ERROR "cpp_library_setup: NAMESPACE is required")
    endif()
    if(NOT ARG_HEADERS)
        message(FATAL_ERROR "cpp_library_setup: HEADERS is required")
    endif()

    # Use PROJECT_NAME as the library name
    if(NOT DEFINED PROJECT_NAME)
        message(FATAL_ERROR "cpp_library_setup: PROJECT_NAME must be defined. Call project() before cpp_library_setup()")
    endif()
    if(PROJECT_IS_TOP_LEVEL AND CPP_LIBRARY_LINT_PRESET)
        _cpp_library_configure_preset_lint(CPP_LIBRARY_CXX_CLANG_TIDY)
    endif()
    set(ARG_NAME "${PROJECT_NAME}")

    # IMPORTANT: For SOURCES, TESTS, or EXAMPLES, include(CTest) MUST be called
    # at directory scope before cpp_library_setup(). This enables the testing infrastructure
    # required for add_test() and defines the BUILD_TESTING option.
    #
    # Required structure:
    #   project(my-library)
    #   include(CTest)
    #   cpp_library_setup(...)

    # Include installation module that requires project() to be called first
    # (GNUInstallDirs needs language/architecture information)
    include("${CPP_LIBRARY_ROOT}/cmake/cpp-library-install.cmake")
    include(GNUInstallDirs)
    foreach(dir IN ITEMS BINDIR SBINDIR LIBEXECDIR SYSCONFDIR SHAREDSTATEDIR
            LOCALSTATEDIR RUNSTATEDIR LIBDIR INCLUDEDIR OLDINCLUDEDIR
            DATAROOTDIR DATADIR INFODIR LOCALEDIR MANDIR DOCDIR)
        set(CMAKE_INSTALL_${dir} "${CMAKE_INSTALL_${dir}}" PARENT_SCOPE)
        set(CMAKE_INSTALL_FULL_${dir} "${CMAKE_INSTALL_FULL_${dir}}" PARENT_SCOPE)
    endforeach()

    # Calculate clean name (without namespace prefix) for target alias
    # If PROJECT_NAME starts with NAMESPACE-, strip it; otherwise use PROJECT_NAME as-is
    string(REPLACE "${ARG_NAMESPACE}-" "" CLEAN_NAME "${ARG_NAME}")
    # If no replacement happened, CLEAN_NAME equals ARG_NAME (which is what we want)

    # Always prefix package name with namespace for collision prevention
    # Special case: if namespace equals clean name, don't duplicate (e.g., stlab::stlab → stlab)
    if(ARG_NAMESPACE STREQUAL CLEAN_NAME)
        set(PACKAGE_NAME "${ARG_NAMESPACE}")
    else()
        set(PACKAGE_NAME "${ARG_NAMESPACE}-${CLEAN_NAME}")
    endif()

    # Set defaults
    if(NOT ARG_REQUIRES_CPP_VERSION)
        set(ARG_REQUIRES_CPP_VERSION 20)
    endif()

    # Get version from git tags and update project version variables
    cpp_library_set_version()

    # Retrieve the version that was just set
    set(ARG_VERSION "${PROJECT_VERSION}")
    set(ARG_VERSION_MAJOR ${PROJECT_VERSION_MAJOR})
    set(ARG_VERSION_MINOR ${PROJECT_VERSION_MINOR})
    set(ARG_VERSION_PATCH ${PROJECT_VERSION_PATCH})

    # Propagate project version to caller's scope (backward compatibility)
    set(PROJECT_VERSION ${ARG_VERSION} PARENT_SCOPE)
    set(PROJECT_VERSION_MAJOR ${ARG_VERSION_MAJOR} PARENT_SCOPE)
    set(PROJECT_VERSION_MINOR ${ARG_VERSION_MINOR} PARENT_SCOPE)
    set(PROJECT_VERSION_PATCH ${ARG_VERSION_PATCH} PARENT_SCOPE)

    # Generate full paths for HEADERS and SOURCES based on conventions
    set(GENERATED_HEADERS "")
    foreach(header IN LISTS ARG_HEADERS)
        list(APPEND GENERATED_HEADERS "${CMAKE_CURRENT_SOURCE_DIR}/include/${ARG_NAMESPACE}/${header}")
    endforeach()

    set(GENERATED_SOURCES "")
    foreach(source IN LISTS ARG_SOURCES)
        list(APPEND GENERATED_SOURCES "${CMAKE_CURRENT_SOURCE_DIR}/src/${source}")
    endforeach()

    # Create the basic library target (always done)
    _cpp_library_setup_core(
        NAME "${ARG_NAME}"
        VERSION "${ARG_VERSION}"
        DESCRIPTION "${ARG_DESCRIPTION}"
        NAMESPACE "${ARG_NAMESPACE}"
        PACKAGE_NAME "${PACKAGE_NAME}"
        CLEAN_NAME "${CLEAN_NAME}"
        HEADERS "${GENERATED_HEADERS}"
        SOURCES "${GENERATED_SOURCES}"
        REQUIRES_CPP_VERSION "${ARG_REQUIRES_CPP_VERSION}"
        ${install_args}
    )

    if(DEFINED ARG_TEST_TIMEOUT)
        set_property(TARGET "${ARG_NAME}" PROPERTY _CPP_LIBRARY_TEST_TIMEOUT "${ARG_TEST_TIMEOUT}")
    endif()

    _cpp_library_apply_windows_build_policy("${ARG_NAME}" "${ARG_NAME}")

    if(ARG_ENABLE_THREADS)
        set(THREADS_PREFER_PTHREAD_FLAG TRUE)
        find_package(Threads REQUIRED)
        if(ARG_SOURCES)
            target_link_libraries("${ARG_NAME}" PUBLIC Threads::Threads)
        else()
            target_link_libraries("${ARG_NAME}" INTERFACE Threads::Threads)
        endif()
    endif()

    cpp_library_add_clangd_headers(TARGET "${ARG_NAME}" HEADERS ${GENERATED_HEADERS})

    # Only setup development infrastructure when building as top-level project
    if(NOT PROJECT_IS_TOP_LEVEL)
        return() # Early return for lightweight consumer mode
    endif()

    if(BUILD_TESTING)
        set_property(TARGET "${ARG_NAME}" PROPERTY VERIFY_INTERFACE_HEADER_SETS ON)
        add_custom_target("${ARG_NAME}_check_headers" ALL)
        add_dependencies("${ARG_NAME}_check_headers" "${ARG_NAME}_verify_interface_header_sets")
        get_property(clang_tidy TARGET "${ARG_NAME}" PROPERTY _CPP_LIBRARY_CXX_CLANG_TIDY)
        if(clang_tidy)
            _cpp_library_setup_header_lint("${ARG_NAME}")
        endif()
    endif()

    _cpp_library_setup_package_test("${PACKAGE_NAME}")

    # Copy static templates and configure project-specific presets and CI.
    get_target_property(install_option "${ARG_NAME}" _CPP_LIBRARY_INSTALL_OPTION)
    if(DEFINED CPP_LIBRARY_FORCE_INIT AND CPP_LIBRARY_FORCE_INIT)
        _cpp_library_copy_templates("${PACKAGE_NAME}"
            INSTALL_OPTION "${install_option}"
            REQUIRES_CPP_VERSION "${ARG_REQUIRES_CPP_VERSION}"
            FORCE_INIT)
    else()
        _cpp_library_copy_templates("${PACKAGE_NAME}"
            INSTALL_OPTION "${install_option}"
            REQUIRES_CPP_VERSION "${ARG_REQUIRES_CPP_VERSION}")
    endif()

    # Download doctest if we'll need it for tests or examples
    # This must happen during normal configuration (not deferred) because CPMAddPackage uses add_subdirectory
    if(BUILD_TESTING AND (ARG_TESTS OR ARG_EXAMPLES OR ARG_SOURCES))
        if(NOT TARGET doctest::doctest)
            # [DEPENDENCY] https://github.com/doctest/doctest/releases
            CPMAddPackage("gh:doctest/doctest@2.5.3")
        endif()
    endif()

    if(BUILD_TESTING AND ARG_SOURCES)
        _cpp_library_setup_test_support(TARGET "${ARG_NAME}")
    endif()

    # Setup testing (if tests are specified)
    # enable_testing() has already been called above via include(), so we can add tests immediately
    if(BUILD_TESTING AND ARG_TESTS)
        _cpp_library_setup_executables(
            NAME "${ARG_NAME}"
            NAMESPACE "${ARG_NAMESPACE}"
            TYPE "tests"
            EXECUTABLES "${ARG_TESTS}"
            SHARED_TEST_MAIN "${ARG_SHARED_TEST_MAIN}"
        )
    endif()

    # Setup documentation (always for top-level)
    if(BUILD_DOCS)
        _cpp_library_setup_docs(
            NAME "${ARG_NAME}"
            VERSION "${ARG_VERSION}"
            DESCRIPTION "${ARG_DESCRIPTION}"
            DOCS_EXCLUDE_SYMBOLS "${ARG_DOCS_EXCLUDE_SYMBOLS}"
            DOCS_INPUTS "${ARG_DOCS_INPUTS}"
            DOCS_OPTIONS "${ARG_DOCS_OPTIONS}"
        )
    endif()



    # Build examples if specified (only when BUILD_TESTING is enabled)
    # enable_testing() has already been called above, so we can add examples immediately
    if(BUILD_TESTING AND ARG_EXAMPLES)
        _cpp_library_setup_executables(
            NAME "${ARG_NAME}"
            NAMESPACE "${ARG_NAMESPACE}"
            TYPE "examples"
            EXECUTABLES "${ARG_EXAMPLES}"
        )
    endif()

endfunction()
