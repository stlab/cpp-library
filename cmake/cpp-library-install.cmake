# SPDX-License-Identifier: BSL-1.0
#
# cpp-library-install.cmake - Installation support for cpp-library projects
#
# This module provides minimal but complete CMake installation support for libraries
# built with cpp-library. It handles:
# - Header-only libraries (INTERFACE targets)
# - Static libraries
# - Shared libraries (when BUILD_SHARED_LIBS is ON)
# - CMake package config generation for find_package() support
#
# Note: GNUInstallDirs and CMakePackageConfigHelpers are included inside
# _cpp_library_setup_install() to avoid requiring project() to be called
# when this module is loaded.

# Registers a project-local dependency mapping for find_dependency() generation.
# - TARGET is a target name or one complete generator-expression link entry.
# - Postcondition: FIND_DEPENDENCY_CALL overrides TARGET's requirement only for libraries
#   declared in this CMake project, including its non-project subdirectories
# - FIND_DEPENDENCY_CALL should be the complete arguments to find_dependency(), including version if needed
# - Multiple components of the same package (same name+version+args) are automatically merged into one call
# - Exact expression mappings contribute requirements without evaluating their conditions;
#   unmapped expressions remain excluded. Map each installed link entry separately.
# - Examples:
#   - cpp_library_map_dependency("Qt6::Core" "Qt6 6.5.0 COMPONENTS Core")
#   - cpp_library_map_dependency("Qt6::Widgets" "Qt6 6.5.0 COMPONENTS Widgets")
#     → Generates: find_dependency(Qt6 6.5.0 COMPONENTS Core Widgets)
#   - cpp_library_map_dependency("stlab::enum-ops" "stlab-enum-ops 1.0.0")
#   - cpp_library_map_dependency("opencv_core" "OpenCV 4.5.0")
#   - cpp_library_map_dependency("$<INSTALL_INTERFACE:$<1:Fake::dep>>" "Fake 1.0 CONFIG")
# - Note: Most namespaced dependencies work automatically; only use when automatic detection fails or special syntax needed
function(cpp_library_map_dependency TARGET FIND_DEPENDENCY_CALL)
    string(SHA256 project_key "${PROJECT_BINARY_DIR}")
    set(mapping_property "_CPP_LIBRARY_DEPENDENCY_MAP_${project_key}_${TARGET}")
    set_property(GLOBAL PROPERTY "${mapping_property}" "${FIND_DEPENDENCY_CALL}")
    # Track property names for cleanup in script-mode tests.
    set_property(GLOBAL APPEND PROPERTY _CPP_LIBRARY_ALL_MAPPING_PROPERTIES "${mapping_property}")
endfunction()

# Generates find_dependency() calls for target's INTERFACE link libraries
# - Precondition: TARGET_NAME specifies existing target with INTERFACE_LINK_LIBRARIES, dependency provider installed
# - Postcondition: OUTPUT_VAR contains newline-separated find_dependency() calls for public dependencies
# - Optional fourth argument receives only this target's unverified dependencies
# - Uses dependency tracking data from cpp_library_dependency_provider to generate accurate calls
# - Automatically includes version constraints from tracked find_package() calls
# - Common system packages (Threads, OpenMP, etc.) are handled automatically
# - Merges multiple components of the same package into a single find_dependency() call with COMPONENTS
# - cpp_library_map_dependency() can override tracked dependencies for non-namespaced targets or special cases
# - cpp-library dependencies: namespace::namespace → find_dependency(namespace VERSION), namespace::component → find_dependency(namespace-component VERSION)
# - External dependencies: name::name → find_dependency(name VERSION), name::component → find_dependency(name VERSION)
function(_cpp_library_generate_dependencies OUTPUT_VAR TARGET_NAME NAMESPACE)
    set(UNVERIFIED_DEPS "")
    if(ARGC GREATER 3)
        set(${ARGV3} "" PARENT_SCOPE)
    endif()
    get_target_property(LINK_LIBS ${TARGET_NAME} INTERFACE_LINK_LIBRARIES)
    
    if(NOT LINK_LIBS)
        set(${OUTPUT_VAR} "" PARENT_SCOPE)
        return()
    endif()

    get_target_property(TARGET_BINARY_DIR ${TARGET_NAME} BINARY_DIR)
    get_directory_property(MAPPING_PROJECT DIRECTORY "${TARGET_BINARY_DIR}"
        DEFINITION PROJECT_BINARY_DIR)
    string(SHA256 project_key "${MAPPING_PROJECT}")
    
    # Process each linked library
    foreach(LIB IN LISTS LINK_LIBS)
        set(FIND_DEP_CALL "")
        set(INFERRED_COMPONENT "")
        
        # Check for custom mapping first (allows overrides for non-namespaced targets)
        get_property(CUSTOM_MAPPING GLOBAL
            PROPERTY "_CPP_LIBRARY_DEPENDENCY_MAP_${project_key}_${LIB}")
        
        if(CUSTOM_MAPPING)
            # Use explicit custom mapping
            set(FIND_DEP_CALL "${CUSTOM_MAPPING}")
            message(DEBUG "cpp-library: Using custom mapping for ${LIB}: ${CUSTOM_MAPPING}")
        elseif(LIB MATCHES "^\\$<")
            # Explicit mappings describe opaque install expressions without evaluating build conditions.
            continue()
        else()
            # Use tracked dependency data from provider
            _cpp_library_resolve_dependency("${LIB}" "${NAMESPACE}" FIND_DEP_CALL UNVERIFIED_DEP INFERRED_COMPONENT)
            if(UNVERIFIED_DEP)
                list(APPEND UNVERIFIED_DEPS "${UNVERIFIED_DEP}")
            endif()
        endif()
        
        # Add the dependency to the merged list
        if(FIND_DEP_CALL)
            _cpp_library_add_dependency("${FIND_DEP_CALL}" "${INFERRED_COMPONENT}")
        endif()
    endforeach()
    
    # Generate merged find_dependency() calls
    _cpp_library_get_merged_dependencies(DEPENDENCY_LINES)
    
    set(${OUTPUT_VAR} "${DEPENDENCY_LINES}" PARENT_SCOPE)
    if(ARGC GREATER 3)
        set(${ARGV3} "${UNVERIFIED_DEPS}" PARENT_SCOPE)
    endif()
endfunction()

# Returns the find_dependency() arguments for a package added through CPMAddPackage()
# - Postcondition: OUTPUT_VAR is "package_name [version]" if CPM registered package_name in this
#   configuration, and empty otherwise; version is included only when CPM recorded a version of
#   the form major.minor[.patch[.tweak]]
# - Note: CPM registers every added package, including packages served from CPM_SOURCE_CACHE,
#   which bypass FetchContent_MakeAvailable() and therefore the dependency provider
# - Note: without an explicit VERSION, CPM derives the version from the leading digits of
#   GIT_TAG (0 for a full commit hash), so an abbreviated hash or branch name yields a
#   meaningless value such as "2" or "3."; omitting it is safe, emitting it is not
# - Complexity: O(n) in the number of CPM packages
function(_cpp_library_get_cpm_dependency OUTPUT_VAR package_name)
    set(FIND_DEP_CALL "")
    if(package_name IN_LIST CPM_PACKAGES)
        set(FIND_DEP_CALL "${package_name}")
        set(VERSION "${CPM_PACKAGE_${package_name}_VERSION}")
        if(VERSION MATCHES "^[0-9]+(\\.[0-9]+)(\\.[0-9]+)?(\\.[0-9]+)?$")
            string(APPEND FIND_DEP_CALL " ${VERSION}")
        endif()
    endif()
    set(${OUTPUT_VAR} "${FIND_DEP_CALL}" PARENT_SCOPE)
endfunction()

# Resolve dependency using tracked provider data
# - Precondition: LIB is a target name, NAMESPACE is the project namespace
# - Postcondition: OUTPUT_VAR contains find_dependency() call syntax or error is raised
# - Optional fourth argument receives the unverified dependency, or an empty string
# - Optional fifth argument receives a component inferred from the linked target
function(_cpp_library_resolve_dependency LIB NAMESPACE OUTPUT_VAR)
    set(_CPP_LIBRARY_SYSTEM_PACKAGES "Threads" "OpenMP" "ZLIB" "CURL" "OpenSSL")
    if(ARGC GREATER 3)
        set(${ARGV3} "" PARENT_SCOPE)
    endif()
    if(ARGC GREATER 4)
        set(${ARGV4} "" PARENT_SCOPE)
    endif()
    # Parse the target name to extract package name
    if(LIB MATCHES "^([^:]+)::(.+)$")
        set(PKG_NAME "${CMAKE_MATCH_1}")
        set(COMPONENT "${CMAKE_MATCH_2}")
        
        # CPM package identities do not depend on the consumer's namespace.
        set(CPM_PACKAGE_NAME "${PKG_NAME}-${COMPONENT}")
        if(PKG_NAME STREQUAL NAMESPACE OR CPM_PACKAGE_NAME IN_LIST CPM_PACKAGES)
            # Internal cpp-library dependency
            if(PKG_NAME STREQUAL COMPONENT)
                set(FIND_PACKAGE_NAME "${PKG_NAME}")
            else()
                set(FIND_PACKAGE_NAME "${PKG_NAME}-${COMPONENT}")
            endif()
        else()
            # External dependency - use package name
            set(FIND_PACKAGE_NAME "${PKG_NAME}")
        endif()
        
        # Look up tracked dependency data
        get_property(TRACKED_CALL GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_${FIND_PACKAGE_NAME}")

        # A bare tracked name carries no more than CPM's registry, which also records the version
        if(NOT TRACKED_CALL OR TRACKED_CALL STREQUAL FIND_PACKAGE_NAME)
            _cpp_library_get_cpm_dependency(CPM_CALL "${FIND_PACKAGE_NAME}")
            if(CPM_CALL)
                set(TRACKED_CALL "${CPM_CALL}")
            endif()
        endif()

        if(TRACKED_CALL)
            # Found tracked data - use it directly
            set(${OUTPUT_VAR} "${TRACKED_CALL}" PARENT_SCOPE)
            if(ARGC GREATER 4 AND FIND_PACKAGE_NAME STREQUAL PKG_NAME
                    AND NOT COMPONENT STREQUAL PKG_NAME)
                set(HAS_COMPONENTS FALSE)
                if(PKG_NAME STREQUAL "Boost"
                        AND COMPONENT MATCHES "^(headers|boost)$")
                    set(HAS_COMPONENTS FALSE)
                else()
                    set(TRACKED_COMPONENTS "")
                    if(TRACKED_CALL MATCHES "(^| )COMPONENTS +")
                        string(REGEX REPLACE "^.* COMPONENTS +" "" COMPONENTS_PART "${TRACKED_CALL}")
                        string(REGEX REPLACE " +(OPTIONAL_COMPONENTS|CONFIG|NO_MODULE|REQUIRED).*" "" COMPONENTS_PART "${COMPONENTS_PART}")
                        string(STRIP "${COMPONENTS_PART}" COMPONENTS_PART)
                        string(REPLACE " " ";" TRACKED_COMPONENTS "${COMPONENTS_PART}")
                    endif()
                    if(COMPONENT IN_LIST TRACKED_COMPONENTS)
                        set(HAS_COMPONENTS TRUE)
                    elseif(PKG_NAME STREQUAL "Boost"
                            AND NOT COMPONENT MATCHES "(^|[-_])(headers?|boost)($|[-_])"
                            AND NOT COMPONENT MATCHES "^(disable_autolinking|dynamic_linking|diagnostic_definitions)$")
                        set(HAS_COMPONENTS TRUE)
                    endif()
                    set(COMPONENT_FOUND_VAR "${FIND_PACKAGE_NAME}_${COMPONENT}_FOUND")
                    set(COMPONENT_CONFIRMED FALSE)
                    if(DEFINED ${COMPONENT_FOUND_VAR} AND ${COMPONENT_FOUND_VAR})
                        set(HAS_COMPONENTS TRUE)
                        set(COMPONENT_CONFIRMED TRUE)
                    endif()
                    set(IS_HEADER_TARGET FALSE)
                    if(COMPONENT MATCHES "(^|[-_])headers?($|[-_])"
                            OR (PKG_NAME STREQUAL "Boost" AND COMPONENT STREQUAL "boost"))
                        set(IS_HEADER_TARGET TRUE)
                    endif()
                    if(PKG_NAME STREQUAL "Boost"
                            AND COMPONENT MATCHES "^(disable_autolinking|dynamic_linking|diagnostic_definitions)$")
                        set(HAS_COMPONENTS FALSE)
                    endif()
                    string(REPLACE " " ";" TRACKED_TOKENS "${TRACKED_CALL}")
                    if(IS_HEADER_TARGET AND NOT COMPONENT_CONFIRMED AND NOT COMPONENT IN_LIST TRACKED_TOKENS)
                        set(HAS_COMPONENTS FALSE)
                    endif()
                    if(HAS_COMPONENTS)
                        set(${ARGV4} "${COMPONENT}" PARENT_SCOPE)
                    endif()
                endif()
            endif()
            message(DEBUG "cpp-library: Using tracked dependency for ${LIB}: ${TRACKED_CALL}")
        else()
            # Not tracked - check if it's a system package
            if(FIND_PACKAGE_NAME IN_LIST _CPP_LIBRARY_SYSTEM_PACKAGES)
                set(${OUTPUT_VAR} "${FIND_PACKAGE_NAME}" PARENT_SCOPE)
                message(DEBUG "cpp-library: System package ${FIND_PACKAGE_NAME} (no tracking needed)")
            else()
                # Not tracked and not a system package - check if provider is installed
                get_property(PROVIDER_INSTALLED GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED)
                if(NOT PROVIDER_INSTALLED)
                    _cpp_library_example_usage(EXAMPLE)
                    message(FATAL_ERROR 
                        "cpp-library: Dependency provider not installed.\n"
                        "You must call cpp_library_enable_dependency_tracking() before project().\n"
                        "\n"
                        "Example:\n"
                        "${EXAMPLE}\n"
                    )
                else()
                    # Provider is installed but dependency wasn't tracked
                    # Check if we're in strict install validation mode
                    get_property(IN_INSTALL_MODE GLOBAL PROPERTY _CPP_LIBRARY_IN_INSTALL_MODE)
                    
                    if(IN_INSTALL_MODE)
                        # Strict mode during install: error out
                        message(FATAL_ERROR 
                            "cpp-library: Cannot install - Dependency ${LIB} (package: ${FIND_PACKAGE_NAME}) was not tracked.\n"
                            "\n"
                            "The dependency provider is installed, but this dependency was not captured.\n"
                            "Common causes:\n"
                            "  - The package was added with add_subdirectory() instead of CPMAddPackage()\n"
                            "  - find_package() was called before project() (must be after)\n"
                            "\n"
                            "Solution: Add the dependency with CPMAddPackage() or find_package() after project(),\n"
                            "or use cpp_library_map_dependency() to map the target to its package.\n"
                            "\n"
                            "Correct order:\n"
                            "    cpp_library_enable_dependency_tracking()\n"
                            "    project(my-library)\n"
                            "    cpp_library_setup(...)\n"
                            "    find_package(SomePackage)  # or CPMAddPackage(...)\n"
                            "    target_link_libraries(...)\n"
                        )
                    else()
                        # Lenient mode during configure: notify and use fallback
                        # Print header message before first untracked dependency
                        get_property(HEADER_PRINTED GLOBAL PROPERTY _CPP_LIBRARY_UNTRACKED_HEADER_PRINTED)
                        if(NOT HEADER_PRINTED)
                            message(STATUS "cpp-library: Untracked dependencies (see: https://github.com/stlab/cpp-library#untracked-dependencies)")
                            set_property(GLOBAL PROPERTY _CPP_LIBRARY_UNTRACKED_HEADER_PRINTED TRUE)
                        endif()
                        
                        # Print concise message about this specific dependency
                        message(STATUS "cpp-library: Dependency ${LIB} (package: ${FIND_PACKAGE_NAME}) was not tracked.")
                        
                        # Track this as an unverified dependency for install-time validation
                        if(ARGC GREATER 3)
                            set(${ARGV3} "${LIB}|${FIND_PACKAGE_NAME}" PARENT_SCOPE)
                        endif()
                        
                        # Use a reasonable fallback for development builds
                        set(${OUTPUT_VAR} "${FIND_PACKAGE_NAME}" PARENT_SCOPE)
                        return()
                    endif()
                endif()
            endif()
        endif()
    else()
        # Non-namespaced target - requires explicit mapping
        message(FATAL_ERROR 
            "cpp-library: Non-namespaced dependency '${LIB}' cannot be automatically resolved.\n"
            "\n"
            "Non-namespaced targets (like 'opencv_core') don't indicate which package they came from.\n"
            "You must use cpp_library_map_dependency() to map the target to its package:\n"
            "\n"
            "    cpp_library_map_dependency(\"${LIB}\" \"<PACKAGE_NAME> <VERSION>\")\n"
            "\n"
            "For example, if ${LIB} comes from OpenCV:\n"
            "    find_package(OpenCV 4.5.0 REQUIRED)\n"
            "    cpp_library_map_dependency(\"${LIB}\" \"OpenCV 4.5.0\")\n"
            "\n"
            "Add this mapping after find_package() or CPMAddPackage() in your CMakeLists.txt.\n"
        )
    endif()
endfunction()

# Helper function to parse and store a dependency for later merging
# - Parses find_dependency() arguments to extract package, version, and components
# - Stores in global properties for merging by _cpp_library_get_merged_dependencies()
function(_cpp_library_add_dependency FIND_DEP_ARGS)
    # Parse: PackageName [Version] [COMPONENTS component1 component2 ...] [other args]
    string(REGEX MATCH "^([^ ]+)" PKG_NAME "${FIND_DEP_ARGS}")
    
    # Remove package name from args - use string(REPLACE) for literal match
    string(LENGTH "${PKG_NAME}" PKG_NAME_LEN)
    string(LENGTH "${FIND_DEP_ARGS}" TOTAL_LEN)
    if(TOTAL_LEN GREATER PKG_NAME_LEN)
        math(EXPR START_POS "${PKG_NAME_LEN}")
        string(SUBSTRING "${FIND_DEP_ARGS}" ${START_POS} -1 REMAINING_ARGS)
        string(STRIP "${REMAINING_ARGS}" REMAINING_ARGS)
    else()
        set(REMAINING_ARGS "")
    endif()
    
    # Extract version (first token that looks like a semantic version number: major.minor[.patch]...)
    set(VERSION "")
    if(REMAINING_ARGS MATCHES "^([0-9]+\\.[0-9]+(\\.[0-9]+)*)")
        set(VERSION "${CMAKE_MATCH_1}")
        # Remove version from args - use substring to avoid regex issues with dots
        string(LENGTH "${VERSION}" VERSION_LEN)
        string(LENGTH "${REMAINING_ARGS}" TOTAL_LEN)
        if(TOTAL_LEN GREATER VERSION_LEN)
            math(EXPR START_POS "${VERSION_LEN}")
            string(SUBSTRING "${REMAINING_ARGS}" ${START_POS} -1 REMAINING_ARGS)
            string(STRIP "${REMAINING_ARGS}" REMAINING_ARGS)
        else()
            set(REMAINING_ARGS "")
        endif()
    endif()
    
    # Extract COMPONENTS if present
    set(COMPONENTS "")
    set(BASE_ARGS "${REMAINING_ARGS}")
    if(REMAINING_ARGS MATCHES "(^| )COMPONENTS +(.+)")
        set(COMPONENTS_PART "${CMAKE_MATCH_2}")
        # Extract just the component names (until next keyword or end)
        string(REGEX REPLACE " +(REQUIRED|OPTIONAL_COMPONENTS|CONFIG|NO_MODULE).*$" "" COMPONENTS "${COMPONENTS_PART}")
        # Remove COMPONENTS and component names from base args
        # Escape all regex special characters in COMPONENTS for safe regex use
        # Must escape: \ first (to avoid double-escaping), then all other special chars
        string(REPLACE "\\" "\\\\" COMPONENTS_ESCAPED "${COMPONENTS}")
        string(REPLACE "." "\\." COMPONENTS_ESCAPED "${COMPONENTS_ESCAPED}")
        string(REPLACE "*" "\\*" COMPONENTS_ESCAPED "${COMPONENTS_ESCAPED}")
        string(REPLACE "+" "\\+" COMPONENTS_ESCAPED "${COMPONENTS_ESCAPED}")
        string(REPLACE "?" "\\?" COMPONENTS_ESCAPED "${COMPONENTS_ESCAPED}")
        string(REPLACE "^" "\\^" COMPONENTS_ESCAPED "${COMPONENTS_ESCAPED}")
        string(REPLACE "$" "\\$" COMPONENTS_ESCAPED "${COMPONENTS_ESCAPED}")
        string(REPLACE "|" "\\|" COMPONENTS_ESCAPED "${COMPONENTS_ESCAPED}")
        string(REPLACE "(" "\\(" COMPONENTS_ESCAPED "${COMPONENTS_ESCAPED}")
        string(REPLACE ")" "\\)" COMPONENTS_ESCAPED "${COMPONENTS_ESCAPED}")
        string(REPLACE "[" "\\[" COMPONENTS_ESCAPED "${COMPONENTS_ESCAPED}")
        string(REPLACE "]" "\\]" COMPONENTS_ESCAPED "${COMPONENTS_ESCAPED}")
        string(REPLACE "{" "\\{" COMPONENTS_ESCAPED "${COMPONENTS_ESCAPED}")
        string(REPLACE "}" "\\}" COMPONENTS_ESCAPED "${COMPONENTS_ESCAPED}")
        string(REGEX REPLACE "(^| )COMPONENTS +${COMPONENTS_ESCAPED}" " " BASE_ARGS "${REMAINING_ARGS}")
        string(STRIP "${COMPONENTS}" COMPONENTS)
    endif()
    if(ARGC GREATER 1 AND NOT "${ARGV1}" STREQUAL "")
        string(APPEND COMPONENTS " ${ARGV1}")
        string(STRIP "${COMPONENTS}" COMPONENTS)
    endif()
    string(STRIP "${BASE_ARGS}" BASE_ARGS)
    
    # Create a key for this package (package_name + version + base_args)
    # Use <|> as delimiter (unlikely to appear in package arguments)
    set(PKG_KEY "${PKG_NAME}<|>${VERSION}<|>${BASE_ARGS}")
    
    # Get or initialize the global list of package keys
    get_property(PKG_KEYS GLOBAL PROPERTY _CPP_LIBRARY_PKG_KEYS)
    if(NOT PKG_KEY IN_LIST PKG_KEYS)
        set_property(GLOBAL APPEND PROPERTY _CPP_LIBRARY_PKG_KEYS "${PKG_KEY}")
    endif()
    
    # Append components to this package key
    if(COMPONENTS)
        get_property(EXISTING_COMPONENTS GLOBAL PROPERTY "_CPP_LIBRARY_PKG_COMPONENTS_${PKG_KEY}")
        if(EXISTING_COMPONENTS)
            set_property(GLOBAL PROPERTY "_CPP_LIBRARY_PKG_COMPONENTS_${PKG_KEY}" "${EXISTING_COMPONENTS} ${COMPONENTS}")
        else()
            set_property(GLOBAL PROPERTY "_CPP_LIBRARY_PKG_COMPONENTS_${PKG_KEY}" "${COMPONENTS}")
        endif()
    endif()
endfunction()

# Helper function to generate merged find_dependency() calls
# - Reads stored dependency info and merges components for the same package
# - Returns newline-separated find_dependency() calls
function(_cpp_library_get_merged_dependencies OUTPUT_VAR)
    get_property(PKG_KEYS GLOBAL PROPERTY _CPP_LIBRARY_PKG_KEYS)
    
    set(RESULT "")
    foreach(PKG_KEY IN LISTS PKG_KEYS)
        # Parse the key: package_name<|>version<|>base_args
        # Use <|> as delimiter (unlikely to appear in package arguments)
        string(REPLACE "<|>" ";" KEY_PARTS "${PKG_KEY}")
        list(LENGTH KEY_PARTS PARTS_COUNT)
        if(PARTS_COUNT GREATER_EQUAL 3)
            list(GET KEY_PARTS 0 PKG_NAME)
            list(GET KEY_PARTS 1 VERSION)
            # Get remaining parts in case BASE_ARGS was split (shouldn't happen with <|> delimiter)
            list(SUBLIST KEY_PARTS 2 -1 BASE_ARGS_PARTS)
            list(JOIN BASE_ARGS_PARTS "<|>" BASE_ARGS)
        else()
            message(WARNING "Invalid package key format: ${PKG_KEY}")
            continue()
        endif()
        
        # Build the find_dependency() call
        set(FIND_CALL "${PKG_NAME}")
        
        if(VERSION)
            string(APPEND FIND_CALL " ${VERSION}")
        endif()
        
        # Add components if any
        get_property(COMPONENTS GLOBAL PROPERTY "_CPP_LIBRARY_PKG_COMPONENTS_${PKG_KEY}")
        if(COMPONENTS)
            # Remove duplicates from components list
            string(REPLACE " " ";" COMP_LIST "${COMPONENTS}")
            list(REMOVE_DUPLICATES COMP_LIST)
            list(JOIN COMP_LIST " " UNIQUE_COMPONENTS)
            string(APPEND FIND_CALL " COMPONENTS ${UNIQUE_COMPONENTS}")
        endif()
        
        if(BASE_ARGS)
            string(APPEND FIND_CALL " ${BASE_ARGS}")
        endif()
        
        list(APPEND RESULT "find_dependency(${FIND_CALL})")
        
        # Clean up this key's component list
        set_property(GLOBAL PROPERTY "_CPP_LIBRARY_PKG_COMPONENTS_${PKG_KEY}")
    endforeach()
    
    # Clean up the keys list
    set_property(GLOBAL PROPERTY _CPP_LIBRARY_PKG_KEYS "")
    
    if(RESULT)
        list(JOIN RESULT "\n" RESULT_STR)
    else()
        set(RESULT_STR "")
    endif()
    
    set(${OUTPUT_VAR} "${RESULT_STR}" PARENT_SCOPE)
endfunction()

# Deferred function to generate Config.cmake after all target_link_libraries() calls
# This runs at the end of CMakeLists.txt processing via cmake_language(DEFER)
function(_cpp_library_deferred_generate_config TARGET_NAME)
    # Include required modules
    include(CMakePackageConfigHelpers)
    
    set(ARG_NAME "${TARGET_NAME}")
    get_target_property(ARG_PACKAGE_NAME ${TARGET_NAME} _CPP_LIBRARY_INSTALL_PACKAGE_NAME)
    get_target_property(ARG_VERSION ${TARGET_NAME} _CPP_LIBRARY_INSTALL_VERSION)
    get_target_property(ARG_NAMESPACE ${TARGET_NAME} _CPP_LIBRARY_INSTALL_NAMESPACE)
    get_target_property(CPP_LIBRARY_ROOT ${TARGET_NAME} _CPP_LIBRARY_INSTALL_ROOT)
    get_target_property(BINARY_DIR ${TARGET_NAME} _CPP_LIBRARY_INSTALL_BINARY_DIR)
    
    # Now generate find_dependency() calls with complete link information
    _cpp_library_generate_dependencies(PACKAGE_DEPENDENCIES ${ARG_NAME} ${ARG_NAMESPACE}
        UNVERIFIED_DEPS)
    
    # Generate package version file
    write_basic_package_version_file(
        "${BINARY_DIR}/${ARG_PACKAGE_NAME}ConfigVersion.cmake"
        VERSION ${ARG_VERSION}
        COMPATIBILITY SameMajorVersion
    )
    
    # Generate package config file from template
    configure_file(
        "${CPP_LIBRARY_ROOT}/templates/Config.cmake.in"
        "${BINARY_DIR}/${ARG_PACKAGE_NAME}Config.cmake"
        @ONLY
    )
    
    # Save unverified dependencies to a file for install-time validation
    set_property(TARGET ${TARGET_NAME} PROPERTY _CPP_LIBRARY_INSTALL_UNVERIFIED_DEPS
        "${UNVERIFIED_DEPS}")
    if(UNVERIFIED_DEPS)
        set(UNVERIFIED_FILE "${BINARY_DIR}/${ARG_PACKAGE_NAME}_unverified_deps.cmake")
        file(WRITE "${UNVERIFIED_FILE}" "# Unverified dependencies for ${ARG_PACKAGE_NAME}\n")
        file(APPEND "${UNVERIFIED_FILE}" "set(_UNVERIFIED_DEPS_LIST [[${UNVERIFIED_DEPS}]])\n")
    endif()
    
    message(STATUS "cpp-library: Generated ${ARG_PACKAGE_NAME}Config.cmake with dependencies")
endfunction()

# Rejects setup after a descendant project using the same installation switch.
# Repeated setup in one project is allowed; ancestor marking takes O(directory depth).
function(_cpp_library_check_install_order INSTALL_OPTION)
    set(property "_CPP_LIBRARY_INSTALL_ORDER_${INSTALL_OPTION}")
    get_property(already_setup DIRECTORY "${PROJECT_SOURCE_DIR}" PROPERTY "${property}_SETUP")
    if(already_setup)
        return()
    endif()
    get_property(descendant DIRECTORY "${PROJECT_SOURCE_DIR}" PROPERTY "${property}_DESCENDANT")
    if(NOT "${descendant}" STREQUAL "")
        message(FATAL_ERROR
            "cpp-library: ${descendant} called cpp_library_setup() before ${PROJECT_NAME}; "
            "both use ${INSTALL_OPTION}. "
            "Call cpp_library_setup() before loading dependencies in ${PROJECT_NAME}.")
    endif()
    set_property(DIRECTORY "${PROJECT_SOURCE_DIR}" PROPERTY "${property}_SETUP" TRUE)
    get_directory_property(parent DIRECTORY "${PROJECT_SOURCE_DIR}" PARENT_DIRECTORY)
    while(parent)
        set_property(DIRECTORY "${parent}" PROPERTY "${property}_DESCENDANT" "${PROJECT_NAME}")
        get_directory_property(parent DIRECTORY "${parent}" PARENT_DIRECTORY)
    endwhile()
endfunction()

# Configures CMake install rules for library target and package config files.
# - Precondition: NAME, PACKAGE_NAME, VERSION, and NAMESPACE specified; target NAME exists
# - Postcondition: install rules created for target, config files, and export with NAMESPACE:: prefix
# - Supports header-only (INTERFACE) and compiled libraries, uses SameMajorVersion compatibility
# - Installation is controlled via INSTALL_OPTION or uppercase ${NAMESPACE}_INSTALL
#   (defaults to PROJECT_IS_TOP_LEVEL)
# - Installs the project's existing LICENSE and LICENSE_FILES under the package's license directory
# - Missing explicit LICENSE_FILES are configuration errors when installation is enabled
function(_cpp_library_setup_install)
    set(oneValueArgs
        NAME            # Target name (e.g., "stlab-enum-ops")
        PACKAGE_NAME    # Package name for find_package() (e.g., "stlab-enum-ops")
        VERSION         # Version string (e.g., "1.2.3")
        NAMESPACE       # Namespace for alias (e.g., "stlab")
        INSTALL_OPTION  # Optional custom installation option name
    )
    set(multiValueArgs
        HEADERS     # List of header file paths (for FILE_SET support check)
        LICENSE_FILES # Additional project-relative or absolute license/notice files
    )
    
    cmake_parse_arguments(ARG "" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})
    if("INSTALL_OPTION" IN_LIST ARG_KEYWORDS_MISSING_VALUES)
        message(FATAL_ERROR "_cpp_library_setup_install: INSTALL_OPTION requires a value")
    endif()
    
    # Validate required arguments
    if(NOT ARG_NAME)
        message(FATAL_ERROR "_cpp_library_setup_install: NAME is required")
    endif()
    if(NOT ARG_PACKAGE_NAME)
        message(FATAL_ERROR "_cpp_library_setup_install: PACKAGE_NAME is required")
    endif()
    if(NOT ARG_VERSION)
        message(FATAL_ERROR "_cpp_library_setup_install: VERSION is required")
    endif()
    if(NOT ARG_NAMESPACE)
        message(FATAL_ERROR "_cpp_library_setup_install: NAMESPACE is required")
    endif()
    
    if(DEFINED ARG_INSTALL_OPTION)
        set(install_option "${ARG_INSTALL_OPTION}")
    else()
        string(TOUPPER "${ARG_NAMESPACE}" NAMESPACE_UPPER)
        set(install_option "${NAMESPACE_UPPER}_INSTALL")
    endif()
    _cpp_library_check_install_order("${install_option}")
    set_property(TARGET "${ARG_NAME}" PROPERTY _CPP_LIBRARY_INSTALL_OPTION "${install_option}")
    option(${install_option} "Enable installation of ${ARG_PACKAGE_NAME}" ${PROJECT_IS_TOP_LEVEL})
    
    # Check if installation is enabled
    if(NOT ${install_option})
        message(STATUS "cpp-library: Installation disabled for ${ARG_PACKAGE_NAME} (${install_option}=OFF)")
        return()
    endif()
    
    # Include required CMake modules (deferred from top-level to avoid requiring project() before include)
    include(GNUInstallDirs)
    include(CMakePackageConfigHelpers)

    set(license_files)
    if(EXISTS "${PROJECT_SOURCE_DIR}/LICENSE" AND NOT IS_DIRECTORY "${PROJECT_SOURCE_DIR}/LICENSE")
        list(APPEND license_files "${PROJECT_SOURCE_DIR}/LICENSE")
    endif()
    foreach(license IN LISTS ARG_LICENSE_FILES)
        get_filename_component(license_path "${license}" ABSOLUTE BASE_DIR "${PROJECT_SOURCE_DIR}")
        if(NOT EXISTS "${license_path}" OR IS_DIRECTORY "${license_path}")
            message(FATAL_ERROR "cpp-library: License file not found: ${license_path}")
        endif()
        list(APPEND license_files "${license_path}")
    endforeach()
    if(license_files)
        list(REMOVE_DUPLICATES license_files)
        set(license_names)
        foreach(license IN LISTS license_files)
            get_filename_component(license_name "${license}" NAME)
            if(license_name IN_LIST license_names)
                message(FATAL_ERROR
                    "cpp-library: License files have the same installed name: ${license_name}")
            endif()
            list(APPEND license_names "${license_name}")
        endforeach()
        install(FILES ${license_files}
            DESTINATION "${CMAKE_INSTALL_DATADIR}/licenses/${ARG_PACKAGE_NAME}")
    endif()
    
    # Install the library target
    # For header-only libraries (INTERFACE), this installs the target metadata
    # For compiled libraries, this installs the library files and headers
    if(ARG_HEADERS)
        # Install with FILE_SET for modern header installation
        install(TARGETS ${ARG_NAME}
            EXPORT ${ARG_NAME}Targets
            FILE_SET headers DESTINATION ${CMAKE_INSTALL_INCLUDEDIR}
            ARCHIVE DESTINATION ${CMAKE_INSTALL_LIBDIR}
            LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}
            RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR}
        )
    else()
        # Install without FILE_SET (fallback for edge cases)
        install(TARGETS ${ARG_NAME}
            EXPORT ${ARG_NAME}Targets
            ARCHIVE DESTINATION ${CMAKE_INSTALL_LIBDIR}
            LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}
            RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR}
        )
    endif()
    
    set_target_properties(${ARG_NAME} PROPERTIES
        _CPP_LIBRARY_INSTALL_PACKAGE_NAME "${ARG_PACKAGE_NAME}"
        _CPP_LIBRARY_INSTALL_VERSION "${ARG_VERSION}"
        _CPP_LIBRARY_INSTALL_NAMESPACE "${ARG_NAMESPACE}"
        _CPP_LIBRARY_INSTALL_ROOT "${CPP_LIBRARY_ROOT}"
        _CPP_LIBRARY_INSTALL_BINARY_DIR "${CMAKE_CURRENT_BINARY_DIR}")

    # Freeze the target name now: deferred arguments are evaluated after function locals expire.
    cmake_language(EVAL CODE
        "cmake_language(DEFER CALL _cpp_library_finish_install [[${ARG_NAME}]])")
    
endfunction()

# Finalizes one target after its directory has finished declaring link dependencies.
# - Postcondition: configuration generated before validation and export installation are registered
function(_cpp_library_finish_install TARGET_NAME)
    _cpp_library_deferred_generate_config("${TARGET_NAME}")
    _cpp_library_setup_install_validation("${TARGET_NAME}")
endfunction()

# Deferred function to setup install validation after config generation
# This runs after _cpp_library_deferred_generate_config() has created the unverified deps file
# Registers validation BEFORE export/config file installation to prevent broken configs from being written
function(_cpp_library_setup_install_validation TARGET_NAME)
    set(NAME "${TARGET_NAME}")
    get_target_property(PACKAGE_NAME ${TARGET_NAME} _CPP_LIBRARY_INSTALL_PACKAGE_NAME)
    get_target_property(NAMESPACE ${TARGET_NAME} _CPP_LIBRARY_INSTALL_NAMESPACE)
    get_target_property(BINARY_DIR ${TARGET_NAME} _CPP_LIBRARY_INSTALL_BINARY_DIR)
    
    # Check if there are unverified dependencies
    get_target_property(UNVERIFIED_DEPS ${TARGET_NAME} _CPP_LIBRARY_INSTALL_UNVERIFIED_DEPS)
    
    if(UNVERIFIED_DEPS)
        set(UNVERIFIED_FILE "${BINARY_DIR}/${PACKAGE_NAME}_unverified_deps.cmake")
        
        # Add install-time validation to ensure all dependencies are properly tracked
        # This runs before config files are installed and will fail if untracked dependencies exist
        install(CODE "
            message(STATUS \"cpp-library: Validating tracked dependencies for ${PACKAGE_NAME}...\")
            
            # Load the list of unverified dependencies
            include(\"${UNVERIFIED_FILE}\")
            
            if(_UNVERIFIED_DEPS_LIST)
                # Parse the unverified dependencies list
                string(REPLACE \";\" \"\\n  - \" FORMATTED_DEPS \"\${_UNVERIFIED_DEPS_LIST}\")
                string(REGEX REPLACE \"\\\\|[a-zA-Z0-9_:. -]+\" \"\" FORMATTED_DEPS \"\${FORMATTED_DEPS}\")
                
                message(FATAL_ERROR
                    \"cpp-library: Cannot install ${PACKAGE_NAME} - untracked dependencies detected:\\n\"
                    \"  - \${FORMATTED_DEPS}\\n\"
                    \"\\n\"
                    \"These dependencies were not captured by the dependency provider.\\n\"
                    \"Common causes:\\n\"
                    \"  - The package was added with add_subdirectory() instead of CPMAddPackage()\\n\"
                    \"  - find_package() was called before project() (must be after)\\n\"
                    \"\\n\"
                    \"Solution: Add the dependency with CPMAddPackage() or find_package() after project().\\n\"
                    \"Or use cpp_library_map_dependency() to manually register each dependency.\\n\"
                )
            endif()
            
            message(STATUS \"cpp-library: Dependency validation passed for ${PACKAGE_NAME}\")
        ")
    else()
        install(CODE "
            message(STATUS \"cpp-library: All dependencies properly tracked for ${PACKAGE_NAME}\")
        ")
    endif()
    
    # Now register the export and config file installations AFTER validation
    # This ensures validation runs first at install time, preventing broken configs from being written
    
    # Install export targets with namespace
    # This allows downstream projects to use find_package(package-name)
    # and link against namespace::target
    install(EXPORT ${NAME}Targets
        FILE ${PACKAGE_NAME}Targets.cmake
        NAMESPACE ${NAMESPACE}::
        DESTINATION ${CMAKE_INSTALL_LIBDIR}/cmake/${PACKAGE_NAME}
    )
    
    # Install package config and version files
    install(FILES
        "${BINARY_DIR}/${PACKAGE_NAME}Config.cmake"
        "${BINARY_DIR}/${PACKAGE_NAME}ConfigVersion.cmake"
        DESTINATION ${CMAKE_INSTALL_LIBDIR}/cmake/${PACKAGE_NAME}
    )
endfunction()
