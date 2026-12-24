# SPDX-License-Identifier: BSL-1.0
#
# cpp-library-dependency-provider.cmake - Dependency tracking via CMake dependency provider
#
# This file is meant to be included via CMAKE_PROJECT_TOP_LEVEL_INCLUDES during the first
# project() call. It installs a dependency provider that tracks all find_package() and
# FetchContent calls, recording the exact syntax used so that accurate find_dependency()
# calls can be generated during installation.
#
# Usage:
#   cmake_minimum_required(VERSION 3.24)
#   include(cmake/CPM.cmake)
#   CPMAddPackage("gh:stlab/cpp-library@X.Y.Z")
#   include(${cpp-library_SOURCE_DIR}/cpp-library.cmake)
#   
#   # Enable dependency tracking BEFORE project()
#   cpp_library_enable_dependency_tracking()
#   
#   project(my-library)  # Provider is installed here
#   
#   # All subsequent dependency requests are tracked
#   CPMAddPackage("gh:stlab/stlab-enum-ops@1.0.0")
#   find_package(Boost 1.79 COMPONENTS filesystem)

# Require CMake 3.24+ for dependency provider support
if(CMAKE_VERSION VERSION_LESS "3.24")
    message(FATAL_ERROR 
        "cpp-library requires CMake 3.24+ for dependency tracking.\n"
        "Current version is ${CMAKE_VERSION}.\n"
        "Please upgrade CMake or use an older version of cpp-library.")
endif()

# Check if provider is already installed (avoid double-installation)
# Skip this check in test mode to allow function definitions to be loaded
get_property(_CPP_LIBRARY_PROVIDER_INSTALLED GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED)
if(_CPP_LIBRARY_PROVIDER_INSTALLED AND NOT CPP_LIBRARY_TEST_MODE)
    return()
endif()

# Define all functions BEFORE installing the provider
# The dependency provider implementation
# This function is called before every find_package() and FetchContent_MakeAvailable()
# It tracks dependency information; CMake automatically falls back to default behavior after return
#
# QUIET Dependency Handling:
# When find_package() is called with QUIET, we track it tentatively, then use cmake_language(DEFER)
# to verify after find_package() completes whether the package was found. If not found, we remove
# the tracking to prevent phantom dependencies in the generated Config.cmake.
function(_cpp_library_dependency_provider method)
    if(method STREQUAL "FIND_PACKAGE")
        _cpp_library_track_find_package(${ARGN})
    elseif(method STREQUAL "FETCHCONTENT_MAKEAVAILABLE_SERIAL")
        _cpp_library_track_fetchcontent(${ARGN})
    endif()
    
    # Return without satisfying the dependency - CMake automatically falls back to default behavior
    # (find_package() or FetchContent_MakeAvailable() will proceed normally)
endfunction()

# Track a find_package() call
# Records: package name, version, components, and full call syntax
# For QUIET packages, defers verification until after find_package() completes
function(_cpp_library_track_find_package package_name)
    # Parse find_package arguments
    set(options QUIET REQUIRED NO_MODULE CONFIG EXACT)
    set(oneValueArgs)
    set(multiValueArgs COMPONENTS OPTIONAL_COMPONENTS)
    
    cmake_parse_arguments(FP "${options}" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})
    
    # Extract version if present (first unparsed argument that looks like a version)
    # Pattern requires at least major.minor format (e.g., "1.2", "1.23", "1.2.3")
    set(VERSION "")
    foreach(arg IN LISTS FP_UNPARSED_ARGUMENTS)
        if(arg MATCHES "^[0-9]+\\.[0-9]+")
            set(VERSION "${arg}")
            break()
        endif()
    endforeach()
    
    # Build the canonical find_dependency() call syntax
    set(FIND_DEP_CALL "${package_name}")
    
    if(VERSION)
        string(APPEND FIND_DEP_CALL " ${VERSION}")
    endif()
    if(FP_EXACT)
        string(APPEND FIND_DEP_CALL " EXACT")
    endif()
    
    # Add components if present
    if(FP_COMPONENTS)
        list(JOIN FP_COMPONENTS " " COMPONENTS_STR)
        string(APPEND FIND_DEP_CALL " COMPONENTS ${COMPONENTS_STR}")
    endif()
    
    if(FP_OPTIONAL_COMPONENTS)
        list(JOIN FP_OPTIONAL_COMPONENTS " " OPT_COMPONENTS_STR)
        string(APPEND FIND_DEP_CALL " OPTIONAL_COMPONENTS ${OPT_COMPONENTS_STR}")
    endif()
    
    # Add other flags
    if(FP_CONFIG)
        string(APPEND FIND_DEP_CALL " CONFIG")
    elseif(FP_NO_MODULE)
        string(APPEND FIND_DEP_CALL " NO_MODULE")
    endif()
    
    # Check if this package was already tracked and merge components if needed
    get_property(EXISTING_CALL GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_${package_name}")
    if(EXISTING_CALL)
        set(EXISTING_VERSION "")
        if(EXISTING_CALL MATCHES "^${package_name} ([0-9][^ ]*)")
            set(EXISTING_VERSION "${CMAKE_MATCH_1}")
        endif()
        set(MERGED_VERSION "${EXISTING_VERSION}")
        if(VERSION)
            if(NOT MERGED_VERSION OR MERGED_VERSION STREQUAL "0")
                set(MERGED_VERSION "${VERSION}")
            elseif(VERSION AND MERGED_VERSION VERSION_LESS VERSION)
                set(MERGED_VERSION "${VERSION}")
            endif()
        endif()

        # Parse existing components (match until ) or OPTIONAL_COMPONENTS)
        set(EXISTING_COMPONENTS "")
        if(EXISTING_CALL MATCHES "COMPONENTS +([^ )]+( +[^ )]+)*)")
            set(TEMP_MATCH "${CMAKE_MATCH_1}")
            # If OPTIONAL_COMPONENTS is present, only take everything before it
            if(TEMP_MATCH MATCHES "^(.+) +OPTIONAL_COMPONENTS")
                set(TEMP_MATCH "${CMAKE_MATCH_1}")
            endif()
            # Strip keywords (CONFIG, NO_MODULE, REQUIRED) that aren't component names
            string(REGEX REPLACE " +(REQUIRED|CONFIG|NO_MODULE).*$" "" TEMP_MATCH "${TEMP_MATCH}")
            string(REGEX REPLACE " +" ";" EXISTING_COMPONENTS "${TEMP_MATCH}")
        endif()
        
        # Merge new components with existing ones (deduplicate)
        set(MERGED_COMPONENTS ${EXISTING_COMPONENTS})
        foreach(comp IN LISTS FP_COMPONENTS)
            if(NOT comp IN_LIST MERGED_COMPONENTS)
                list(APPEND MERGED_COMPONENTS "${comp}")
            endif()
        endforeach()

        set(MERGED_EXACT FALSE)
        if(EXISTING_CALL MATCHES "(^| )EXACT( |$)" OR FP_EXACT)
            set(MERGED_EXACT TRUE)
        endif()

        set(OPT_COMPONENTS ${FP_OPTIONAL_COMPONENTS})
        if(EXISTING_CALL MATCHES "OPTIONAL_COMPONENTS +([^ ]+( +[^ ]+)*)")
            string(REGEX REPLACE " +" ";" EXISTING_OPT "${CMAKE_MATCH_1}")
            string(REGEX REPLACE " +(CONFIG|NO_MODULE|REQUIRED).*" "" EXISTING_OPT "${EXISTING_OPT}")
            foreach(comp IN LISTS EXISTING_OPT)
                if(NOT comp IN_LIST OPT_COMPONENTS)
                    list(APPEND OPT_COMPONENTS "${comp}")
                endif()
            endforeach()
        endif()

        set(FIND_DEP_CALL "${package_name}")
        if(MERGED_VERSION)
            string(APPEND FIND_DEP_CALL " ${MERGED_VERSION}")
        endif()
        if(MERGED_EXACT)
            string(APPEND FIND_DEP_CALL " EXACT")
        endif()
        if(MERGED_COMPONENTS)
            list(JOIN MERGED_COMPONENTS " " MERGED_COMPONENTS_STR)
            string(APPEND FIND_DEP_CALL " COMPONENTS ${MERGED_COMPONENTS_STR}")
            message(DEBUG "cpp-library: Merged find_package(${package_name}) components: ${MERGED_COMPONENTS_STR}")
        endif()
        if(OPT_COMPONENTS)
            list(JOIN OPT_COMPONENTS " " OPT_COMPONENTS_STR)
            string(APPEND FIND_DEP_CALL " OPTIONAL_COMPONENTS ${OPT_COMPONENTS_STR}")
        endif()
        if(EXISTING_CALL MATCHES "NO_MODULE" OR FP_NO_MODULE)
            string(APPEND FIND_DEP_CALL " NO_MODULE")
        elseif(EXISTING_CALL MATCHES "CONFIG" OR FP_CONFIG)
            string(APPEND FIND_DEP_CALL " CONFIG")
        endif()
    endif()
    
    # Store the dependency information globally
    # Key: package_name, Value: find_dependency() call syntax
    set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_${package_name}" "${FIND_DEP_CALL}")
    
    # Also maintain a list of all tracked packages for iteration
    get_property(ALL_DEPS GLOBAL PROPERTY _CPP_LIBRARY_ALL_TRACKED_DEPS)
    if(NOT package_name IN_LIST ALL_DEPS)
        set_property(GLOBAL APPEND PROPERTY _CPP_LIBRARY_ALL_TRACKED_DEPS "${package_name}")
    endif()
    
    message(DEBUG "cpp-library: Tracked find_package(${package_name}) → find_dependency(${FIND_DEP_CALL})")
    
    # For QUIET packages, defer a check to remove the tracking if the package wasn't found
    # This prevents phantom dependencies from QUIET find_package() calls that fail
    if(FP_QUIET)
        cmake_language(DEFER CALL _cpp_library_verify_quiet_dependency "${package_name}")
    endif()
endfunction()

# Verify that a QUIET find_package() call actually found the package
# Called via cmake_language(DEFER) after find_package() completes
# Removes the tracking if the package wasn't found (prevents phantom dependencies)
function(_cpp_library_verify_quiet_dependency package_name)
    # Check if the package was found using various possible _FOUND variable names
    # CMake allows packages to set <PackageName>_FOUND or <PACKAGENAME>_FOUND
    set(FOUND FALSE)
    
    if(DEFINED ${package_name}_FOUND AND ${package_name}_FOUND)
        set(FOUND TRUE)
    else()
        # Try uppercase version
        string(TOUPPER "${package_name}" package_upper)
        if(DEFINED ${package_upper}_FOUND AND ${package_upper}_FOUND)
            set(FOUND TRUE)
        endif()
    endif()
    
    # If not found, remove from tracking
    if(NOT FOUND)
        # Remove from the tracked dependency
        set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_${package_name}" "")
        
        # Remove from the list of all tracked dependencies
        get_property(ALL_DEPS GLOBAL PROPERTY _CPP_LIBRARY_ALL_TRACKED_DEPS)
        list(REMOVE_ITEM ALL_DEPS "${package_name}")
        set_property(GLOBAL PROPERTY _CPP_LIBRARY_ALL_TRACKED_DEPS "${ALL_DEPS}")
        
        message(DEBUG "cpp-library: Removed QUIET dependency ${package_name} (not found)")
    else()
        message(DEBUG "cpp-library: Verified QUIET dependency ${package_name} (found)")
    endif()
endfunction()

# Tracks one dependency made available through FetchContent_MakeAvailable()
# - Precondition: package_name is the dependency name; ARGN holds its FetchContent_Declare()
#   arguments, which CMake passes to FETCHCONTENT_MAKEAVAILABLE_SERIAL providers
# - Postcondition: package_name is tracked as find_dependency(package_name [version]), where version
#   comes from a <package_name>_VERSION variable when one is already set
# - Note: CPM sets <package_name>_VERSION after this call; the install module resolves the version
#   of CPM packages from CPM's package registry instead
function(_cpp_library_track_fetchcontent package_name)
    string(TOLOWER "${package_name}" package_lower)
    string(TOUPPER "${package_name}" package_upper)
    string(REPLACE "-" "_" package_var "${package_lower}")

    set(VERSION "")
    if(DEFINED ${package_name}_VERSION AND NOT "${${package_name}_VERSION}" STREQUAL "")
        set(VERSION "${${package_name}_VERSION}")
    elseif(DEFINED ${package_var}_VERSION AND NOT "${${package_var}_VERSION}" STREQUAL "")
        set(VERSION "${${package_var}_VERSION}")
    elseif(DEFINED ${package_upper}_VERSION AND NOT "${${package_upper}_VERSION}" STREQUAL "")
        set(VERSION "${${package_upper}_VERSION}")
    endif()

    set(FIND_DEP_CALL "${package_name}")
    if(VERSION)
        string(APPEND FIND_DEP_CALL " ${VERSION}")
    endif()

    set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_${package_name}" "${FIND_DEP_CALL}")

    get_property(ALL_DEPS GLOBAL PROPERTY _CPP_LIBRARY_ALL_TRACKED_DEPS)
    if(NOT package_name IN_LIST ALL_DEPS)
        set_property(GLOBAL APPEND PROPERTY _CPP_LIBRARY_ALL_TRACKED_DEPS "${package_name}")
    endif()

    message(DEBUG "cpp-library: Tracked FetchContent(${package_name}) → find_dependency(${FIND_DEP_CALL})")
endfunction()

# Helper function to retrieve tracked dependency information for a specific package
# Used by the install module to look up the correct find_dependency() syntax
function(_cpp_library_get_tracked_dependency OUTPUT_VAR package_name)
    get_property(FIND_DEP_CALL GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_${package_name}")
    set(${OUTPUT_VAR} "${FIND_DEP_CALL}" PARENT_SCOPE)
endfunction()

# Helper function to get all tracked dependencies
# Returns a list of package names that have been tracked
function(_cpp_library_get_all_tracked_deps OUTPUT_VAR)
    get_property(ALL_DEPS GLOBAL PROPERTY _CPP_LIBRARY_ALL_TRACKED_DEPS)
    set(${OUTPUT_VAR} "${ALL_DEPS}" PARENT_SCOPE)
endfunction()

# Now install the dependency provider (after all functions are defined)
# Only install if not already marked as installed (allows tests to skip installation)
if(NOT _CPP_LIBRARY_PROVIDER_INSTALLED)
    set_property(GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED TRUE)

    cmake_language(SET_DEPENDENCY_PROVIDER _cpp_library_dependency_provider
        SUPPORTED_METHODS 
            FIND_PACKAGE
            FETCHCONTENT_MAKEAVAILABLE_SERIAL
    )

    message(STATUS "cpp-library: Dependency tracking enabled")
endif()

