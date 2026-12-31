# SPDX-License-Identifier: BSL-1.0
#
# cpp-library-setup.cmake - Core library setup functionality

# Returns this project's scoped override, top-level legacy override, Git-tag version,
# or "0.0.0" when no tag is found.
function(_cpp_library_get_git_version OUTPUT_VAR)
    set(version_override "CPP_LIBRARY_VERSION_${PROJECT_NAME}")
    if(DEFINED "${version_override}" AND NOT "${${version_override}}" STREQUAL "")
        set(${OUTPUT_VAR} "${${version_override}}" PARENT_SCOPE)
        return()
    elseif(PROJECT_IS_TOP_LEVEL AND DEFINED CPP_LIBRARY_VERSION AND NOT CPP_LIBRARY_VERSION STREQUAL "")
        set(${OUTPUT_VAR} "${CPP_LIBRARY_VERSION}" PARENT_SCOPE)
        return()
    endif()
    
    # Try to get version from git tags
    execute_process(
        COMMAND git describe --tags --abbrev=0
        WORKING_DIRECTORY ${CMAKE_CURRENT_SOURCE_DIR}
        OUTPUT_VARIABLE GIT_TAG_VERSION
        OUTPUT_STRIP_TRAILING_WHITESPACE
        ERROR_QUIET
    )

    # If git tag found, use it (remove 'v' prefix if present)
    if(GIT_TAG_VERSION)
        string(REGEX REPLACE "^v" "" CLEAN_VERSION "${GIT_TAG_VERSION}")
        set(${OUTPUT_VAR} "${CLEAN_VERSION}" PARENT_SCOPE)
    else()
        # Fallback to 0.0.0 if no git tag found
        set(${OUTPUT_VAR} "0.0.0" PARENT_SCOPE)
        message(WARNING "No git tag found, using version 0.0.0. Consider creating a git tag for proper versioning.")
    endif()
endfunction()

# Returns standardized example usage string with current cpp-library version
# This ensures consistent error messages across the library
function(_cpp_library_example_usage OUTPUT_VAR)
    # Get the current cpp-library version
    _cpp_library_get_git_version(LIB_VERSION)
    
    # If version detection failed, use X.Y.Z placeholder
    if(LIB_VERSION STREQUAL "0.0.0")
        set(LIB_VERSION "X.Y.Z")
    endif()
    
    set(${OUTPUT_VAR} 
"cmake_minimum_required(VERSION 3.24)
include(cmake/CPM.cmake)
CPMAddPackage(\"gh:stlab/cpp-library@${LIB_VERSION}\")
include(\${cpp-library_SOURCE_DIR}/cpp-library.cmake)
cpp_library_enable_dependency_tracking()
project(my-library)" 
        PARENT_SCOPE)
endfunction()

# Creates library target (INTERFACE or compiled) with headers and proper configuration.
# - Precondition: NAME, NAMESPACE, PACKAGE_NAME, CLEAN_NAME, and REQUIRES_CPP_VERSION specified
# - Postcondition: library target created with alias NAMESPACE::CLEAN_NAME; install rules when
#   INSTALL_OPTION (or uppercase ${NAMESPACE}_INSTALL) is ON
function(_cpp_library_setup_core)
    set(oneValueArgs
        NAME
        VERSION
        DESCRIPTION
        NAMESPACE
        PACKAGE_NAME
        CLEAN_NAME
        REQUIRES_CPP_VERSION
        INSTALL_OPTION
    )
    set(multiValueArgs
        HEADERS
        SOURCES
        LICENSE_FILES
    )

    cmake_parse_arguments(ARG "" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})
    if("INSTALL_OPTION" IN_LIST ARG_KEYWORDS_MISSING_VALUES)
        message(FATAL_ERROR "_cpp_library_setup_core: INSTALL_OPTION requires a value")
    endif()
    set(install_args)
    if(DEFINED ARG_INSTALL_OPTION)
        list(APPEND install_args INSTALL_OPTION "${ARG_INSTALL_OPTION}")
    endif()
    if(ARG_LICENSE_FILES)
        list(APPEND install_args LICENSE_FILES ${ARG_LICENSE_FILES})
    endif()

    # Get version from git tags if not provided
    if(NOT ARG_VERSION)
        _cpp_library_get_git_version(GIT_VERSION)
        set(ARG_VERSION "${GIT_VERSION}")
    endif()

    if(ARG_SOURCES)
        # Respect the consumer's BUILD_SHARED_LIBS setting.
        add_library(${ARG_NAME} ${ARG_SOURCES})
        _cpp_library_setup_testing_config(TARGET "${ARG_NAME}" ENABLED 0)
        target_include_directories(${ARG_NAME} PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
        if(NOT DEFINED CMAKE_CXX_EXTENSIONS)
            set_target_properties(${ARG_NAME} PROPERTIES CXX_EXTENSIONS OFF)
        endif()
        add_library(${ARG_NAMESPACE}::${ARG_CLEAN_NAME} ALIAS ${ARG_NAME})
        target_include_directories(${ARG_NAME} PUBLIC
            $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
            $<INSTALL_INTERFACE:include>
        )
        target_compile_features(${ARG_NAME} PUBLIC cxx_std_${ARG_REQUIRES_CPP_VERSION})
        _cpp_library_apply_library_policy("${ARG_NAME}" PUBLIC)
        if(ARG_HEADERS)
            target_sources(${ARG_NAME} PUBLIC
                FILE_SET headers
                TYPE HEADERS
                BASE_DIRS ${CMAKE_CURRENT_SOURCE_DIR}/include
                FILES ${ARG_HEADERS}
            )
        endif()
    else()
        # Header-only INTERFACE target
        add_library(${ARG_NAME} INTERFACE)
        add_library(${ARG_NAMESPACE}::${ARG_CLEAN_NAME} ALIAS ${ARG_NAME})
        target_include_directories(${ARG_NAME} INTERFACE
            $<BUILD_INTERFACE:${CMAKE_CURRENT_SOURCE_DIR}/include>
            $<INSTALL_INTERFACE:include>
        )
        target_compile_features(${ARG_NAME} INTERFACE cxx_std_${ARG_REQUIRES_CPP_VERSION})
        _cpp_library_apply_library_policy("${ARG_NAME}" INTERFACE)
        if(ARG_HEADERS)
            target_sources(${ARG_NAME} INTERFACE
                FILE_SET headers
                TYPE HEADERS
                BASE_DIRS ${CMAKE_CURRENT_SOURCE_DIR}/include
                FILES ${ARG_HEADERS}
            )
        endif()
    endif()
    
    # Setup installation (defaults to PROJECT_IS_TOP_LEVEL)
    # The option is defined and checked inside _cpp_library_setup_install()
    _cpp_library_setup_install(
        NAME "${ARG_NAME}"
        PACKAGE_NAME "${ARG_PACKAGE_NAME}"
        VERSION "${ARG_VERSION}"
        NAMESPACE "${ARG_NAMESPACE}"
        HEADERS "${ARG_HEADERS}"
        ${install_args}
    )

endfunction()

# Maps a CMake C++ compile feature version to clang-format's Standard value.
function(_cpp_library_clang_format_standard OUTPUT_VAR REQUIRES_CPP_VERSION)
    if(REQUIRES_CPP_VERSION MATCHES "^((c\\+\\+)?03|98)$")
        set(CLANG_FORMAT_STANDARD "c++03")
    elseif(REQUIRES_CPP_VERSION MATCHES "^((c\\+\\+)?11|gnu\\+\\+11)$")
        set(CLANG_FORMAT_STANDARD "c++11")
    elseif(REQUIRES_CPP_VERSION MATCHES "^((c\\+\\+)?14|gnu\\+\\+14)$")
        set(CLANG_FORMAT_STANDARD "c++14")
    elseif(REQUIRES_CPP_VERSION MATCHES "^((c\\+\\+)?17|gnu\\+\\+17)$")
        set(CLANG_FORMAT_STANDARD "c++17")
    elseif(REQUIRES_CPP_VERSION MATCHES "^((c\\+\\+)?20|gnu\\+\\+20)$")
        set(CLANG_FORMAT_STANDARD "c++20")
    elseif(REQUIRES_CPP_VERSION MATCHES "^((c\\+\\+)?23|gnu\\+\\+23)$")
        set(CLANG_FORMAT_STANDARD "Latest")
    elseif(REQUIRES_CPP_VERSION MATCHES "^((c\\+\\+)?26|gnu\\+\\+26)$")
        set(CLANG_FORMAT_STANDARD "Latest")
    else()
        message(FATAL_ERROR
            "_cpp_library_clang_format_standard: Unsupported C++ standard '${REQUIRES_CPP_VERSION}'")
    endif()
    set(${OUTPUT_VAR} "${CLANG_FORMAT_STANDARD}" PARENT_SCOPE)
endfunction()

# Copies static templates and configures project-specific presets and CI if missing.
# - Precondition: PACKAGE_NAME, INSTALL_OPTION, and REQUIRES_CPP_VERSION identify the current project
# - Postcondition: missing template files copied to project, CI workflow configured with PACKAGE_NAME substitution
# - With FORCE_INIT: overwrites existing files
function(_cpp_library_copy_templates PACKAGE_NAME)
    set(options FORCE_INIT)
    cmake_parse_arguments(ARG "${options}" "INSTALL_OPTION;REQUIRES_CPP_VERSION" "" ${ARGN})
    if(NOT ARG_INSTALL_OPTION)
        message(FATAL_ERROR "_cpp_library_copy_templates: INSTALL_OPTION is required")
    endif()
    if(NOT ARG_REQUIRES_CPP_VERSION)
        message(FATAL_ERROR "_cpp_library_copy_templates: REQUIRES_CPP_VERSION is required")
    endif()

    # List of static template files to copy
    set(TEMPLATE_FILES
        ".clang-tidy"
        ".gitignore"
        ".gitattributes"
        ".vscode/extensions.json"
        ".vscode/settings.json"
        ".vscode/tasks.json"
        "cmake/cpp-library-clang-tidy.cmake"
        "docs/index.html"
    )

    foreach(template_file IN LISTS TEMPLATE_FILES)
        set(source_file "${CPP_LIBRARY_ROOT}/templates/${template_file}")
        set(dest_file "${CMAKE_CURRENT_SOURCE_DIR}/${template_file}")

        if(EXISTS "${source_file}" AND (NOT EXISTS "${dest_file}" OR ARG_FORCE_INIT))
            get_filename_component(dest_dir "${dest_file}" DIRECTORY)
            file(MAKE_DIRECTORY "${dest_dir}")
            if(ARG_FORCE_INIT)
                file(COPY_FILE "${source_file}" "${dest_file}" ONLY_IF_DIFFERENT)
            else()
                file(COPY "${source_file}" DESTINATION "${dest_dir}")
            endif()
            message(STATUS "Copied template file: ${template_file}")
        elseif(NOT EXISTS "${source_file}")
            message(WARNING "Template file not found: ${source_file}")
        endif()
    endforeach()

    set(clang_format_dest "${CMAKE_CURRENT_SOURCE_DIR}/.clang-format")
    if(NOT EXISTS "${clang_format_dest}" OR ARG_FORCE_INIT)
        _cpp_library_clang_format_standard(CPP_LIBRARY_CLANG_FORMAT_STANDARD
            "${ARG_REQUIRES_CPP_VERSION}")
        configure_file("${CPP_LIBRARY_ROOT}/templates/.clang-format.in"
            "${clang_format_dest}" @ONLY)
        message(STATUS "Configured template file: .clang-format")
    endif()

    set(preset_dest "${CMAKE_CURRENT_SOURCE_DIR}/CMakePresets.json")
    if(NOT EXISTS "${preset_dest}" OR ARG_FORCE_INIT)
        set(CPP_LIBRARY_INSTALL_OPTION "${ARG_INSTALL_OPTION}")
        configure_file("${CPP_LIBRARY_ROOT}/templates/CMakePresets.json.in"
            "${preset_dest}" @ONLY)
        message(STATUS "Configured template file: CMakePresets.json")
    endif()
    
    # Setup CI workflow with PACKAGE_NAME substitution
    _cpp_library_setup_ci("${PACKAGE_NAME}" ${ARG_FORCE_INIT})
endfunction()
