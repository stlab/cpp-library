# SPDX-License-Identifier: BSL-1.0
include_guard(GLOBAL)

if(DEFINED CACHE{CPP_LIBRARY_CXX_CLANG_TIDY})
    set(CPP_LIBRARY_CXX_CLANG_TIDY "$CACHE{CPP_LIBRARY_CXX_CLANG_TIDY}" CACHE STRING
        "clang-tidy command list for the top-level cpp-library project")
endif()

function(_cpp_library_configure_preset_lint output)
    set(command "${CPP_LIBRARY_CXX_CLANG_TIDY}")
    if(NOT DEFINED CPP_LIBRARY_CXX_CLANG_TIDY)
        set(command "clang-tidy;--warnings-as-errors=*")
    endif()

    if(CMAKE_HOST_WIN32)
        if(CMAKE_TOOLCHAIN_FILE)
            if(CPP_LIBRARY_LLVM_ROOT)
                message(FATAL_ERROR
                    "cpp-library: CPP_LIBRARY_LLVM_ROOT cannot be combined with a custom CMAKE_TOOLCHAIN_FILE.")
            endif()
            if(command)
                list(GET command 0 analyzer)
                string(REPLACE "\\" "/" analyzer "${analyzer}")
                cmake_path(IS_ABSOLUTE analyzer absolute)
                if(NOT absolute)
                    message(FATAL_ERROR
                        "cpp-library: A custom Windows toolchain must select an absolute analyzer "
                        "in CPP_LIBRARY_CXX_CLANG_TIDY or set it to an empty string to disable toolkit lint.")
                endif()
            endif()
        else()
            get_property(compiler GLOBAL PROPERTY _CPP_LIBRARY_PRESET_CLANG_CL)
            get_property(analyzer GLOBAL PROPERTY _CPP_LIBRARY_PRESET_CLANG_TIDY)
            if(NOT compiler)
                message(FATAL_ERROR
                    "cpp-library: To select Windows LLVM automatically, load cpp-library before project() "
                    "and preserve its CMAKE_PROJECT_TOP_LEVEL_INCLUDES entry.")
            elseif(NOT CMAKE_CXX_COMPILER STREQUAL compiler)
                message(FATAL_ERROR
                    "cpp-library: The clang-tidy preset requires '${compiler}', but CMake selected "
                    "'${CMAKE_CXX_COMPILER}'. Reconfigure the lint build with --fresh.")
            endif()
            if(command MATCHES "^clang-tidy([.]exe)?(;|$)")
                list(REMOVE_AT command 0)
                list(PREPEND command "${analyzer}")
            endif()
        endif()
    endif()

    set("${output}" "${command}" PARENT_SCOPE)
endfunction()

# Reject module file sets added after toolkit target creation.
function(_cpp_library_check_gcc_tidy_modules target)
    get_property(modules TARGET "${target}" PROPERTY CXX_MODULE_SETS)
    get_property(interface_modules TARGET "${target}" PROPERTY INTERFACE_CXX_MODULE_SETS)
    if(modules OR interface_modules)
        message(FATAL_ERROR
            "cpp-library: GCC clang-tidy cannot analyze target '${target}' with CXX_MODULES file sets. "
            "CMake passes GCC-specific per-target module arguments that clang-tidy cannot ignore. "
            "Use a build without CPP_LIBRARY_CXX_CLANG_TIDY and CMAKE_CXX_CLANG_TIDY "
            "until supported GCC/CMake/clang-tidy combinations pass with module scanning enabled.")
    endif()
endfunction()

# Avoid GCC module scanner arguments on toolkit-owned clang-tidy targets.
function(_cpp_library_apply_gcc_tidy_scan_policy target)
    get_property(command TARGET "${target}" PROPERTY CXX_CLANG_TIDY)
    get_target_property(type "${target}" TYPE)
    if(PROJECT_IS_TOP_LEVEL AND CMAKE_CXX_COMPILER_ID STREQUAL "GNU" AND
            CMAKE_CXX_COMPILER_VERSION VERSION_GREATER_EQUAL 14.0 AND
            CMAKE_VERSION VERSION_GREATER_EQUAL 3.28 AND command AND
            type MATCHES "^(OBJECT_LIBRARY|STATIC_LIBRARY|SHARED_LIBRARY|MODULE_LIBRARY|EXECUTABLE)$")
        # GCC 14+ with CMake 3.28+ passes per-target module arguments to clang-tidy;
        # clang-tidy 19 and 21 reject -fmodule-mapper=<path>, for example.
        # Related upstream trackers:
        # https://gitlab.kitware.com/cmake/cmake/-/issues/26283
        # https://github.com/llvm/llvm-project/issues/108455
        # LLVM #108455 is closed and does not cover CMake's per-target mapper path.
        # Removal criterion: remove this helper and prove tests/setup/test_compiler_policy.cmake
        # passes a GCC 14+/CMake 3.28+/real-clang-tidy build and header analysis with
        # CMAKE_CXX_SCAN_FOR_MODULES=ON and no target-level scan override.
        set_property(TARGET "${target}" PROPERTY CXX_SCAN_FOR_MODULES OFF)
        cmake_language(EVAL CODE
            "cmake_language(DEFER CALL _cpp_library_check_gcc_tidy_modules [[${target}]])")
    endif()
endfunction()

function(_cpp_library_apply_library_policy target visibility)
    target_compile_options("${target}" ${visibility}
        "$<$<COMPILE_LANG_AND_ID:CXX,MSVC>:/Zc:__cplusplus>")
    if(PROJECT_IS_TOP_LEVEL AND CPP_LIBRARY_CXX_CLANG_TIDY)
        _cpp_library_get_clang_tidy(command)
        set_property(TARGET "${target}" PROPERTY _CPP_LIBRARY_CXX_CLANG_TIDY "${command}")
        set_property(TARGET "${target}" PROPERTY CXX_CLANG_TIDY "${command}")
    endif()
    _cpp_library_apply_gcc_tidy_scan_policy("${target}")
endfunction()

function(_cpp_library_get_clang_tidy output)
    set(command "${CPP_LIBRARY_CXX_CLANG_TIDY}")
    if(command AND (CMAKE_CXX_COMPILER_FRONTEND_VARIANT STREQUAL "MSVC" OR
            CMAKE_CXX_COMPILER_ID STREQUAL "MSVC"))
        # MSVC driver mode can ignore /EHsc in compiler arguments:
        # https://gitlab.kitware.com/cmake/cmake/-/issues/20512
        # Remove after supported Windows lint builds pass without the extra argument.
        string(FIND "${command}" "/EHsc" ehsc_found)
        if(ehsc_found EQUAL -1)
            list(APPEND command --extra-arg=/EHsc)
        endif()
    endif()
    set("${output}" "${command}" PARENT_SCOPE)
endfunction()

function(_cpp_library_get_development_warnings output)
    if(CMAKE_CXX_COMPILER_ID STREQUAL "MSVC")
        set(warnings /W4 /WX)
    elseif(CMAKE_CXX_COMPILER_ID STREQUAL "Clang" AND
            CMAKE_CXX_COMPILER_FRONTEND_VARIANT STREQUAL "MSVC")
        set(warnings /W4 /WX -Wpedantic)
    elseif(CMAKE_CXX_COMPILER_ID MATCHES "^(GNU|Clang|AppleClang)$")
        set(warnings -Wall -Wextra -Wpedantic -Werror)
    else()
        message(WARNING
            "cpp-library: no strict warning policy for C++ compiler '${CMAKE_CXX_COMPILER_ID}'")
        set(warnings)
    endif()
    set("${output}" "${warnings}" PARENT_SCOPE)
endfunction()

function(_cpp_library_apply_windows_build_policy target owner)
    if(NOT WIN32)
        return()
    endif()

    set(enabled "$<NOT:$<BOOL:$<TARGET_PROPERTY:${owner},CPP_LIBRARY_DISABLE_NOMINMAX>>>")
    get_target_property(type "${target}" TYPE)
    if(NOT type STREQUAL "INTERFACE_LIBRARY")
        target_compile_definitions("${target}" PRIVATE "$<${enabled}:NOMINMAX>")
    endif()
    if(target STREQUAL owner)
        get_property(owners DIRECTORY "${CMAKE_SOURCE_DIR}" PROPERTY _CPP_LIBRARY_WINDOWS_HEADER_OWNERS)
        if("${owners}" STREQUAL "")
            cmake_language(DEFER DIRECTORY "${CMAKE_SOURCE_DIR}" CALL _cpp_library_finish_windows_header_policy)
        endif()
        set_property(DIRECTORY "${CMAKE_SOURCE_DIR}" APPEND PROPERTY _CPP_LIBRARY_WINDOWS_HEADER_OWNERS "${owner}")
    endif()
endfunction()

function(_cpp_library_finish_windows_header_policy)
    # A parent directory or later deferred call can still declare a same-named user target.
    cmake_language(DEFER GET_CALL_IDS pending)
    if(NOT "${pending}" STREQUAL "")
        cmake_language(DEFER CALL _cpp_library_finish_windows_header_policy)
        return()
    endif()
    get_property(owners DIRECTORY PROPERTY _CPP_LIBRARY_WINDOWS_HEADER_OWNERS)
    foreach(owner IN LISTS owners)
        set(verifier "${owner}_verify_interface_header_sets")
        # CMake creates native verifiers after configuration. Any existing target is user-defined.
        if(TARGET "${verifier}")
            continue()
        endif()
        set(enabled "$<NOT:$<BOOL:$<TARGET_PROPERTY:${owner},CPP_LIBRARY_DISABLE_NOMINMAX>>>")
        set(verify "$<BOOL:$<TARGET_PROPERTY:${owner},VERIFY_INTERFACE_HEADER_SETS>>")
        set(check "$<STREQUAL:$<TARGET_PROPERTY:NAME>,${verifier}>")
        target_compile_definitions("${owner}" INTERFACE
            "$<BUILD_INTERFACE:$<$<AND:${enabled},${verify},${check}>:NOMINMAX>>")
    endforeach()
endfunction()

function(_cpp_library_apply_development_policy target owner)
    _cpp_library_apply_windows_build_policy("${target}" "${owner}")
    _cpp_library_get_development_warnings(warnings)
    target_compile_options("${target}" PRIVATE "$<$<COMPILE_LANGUAGE:CXX>:${warnings}>")
    get_property(command TARGET "${owner}" PROPERTY _CPP_LIBRARY_CXX_CLANG_TIDY)
    if(command)
        set_property(TARGET "${target}" PROPERTY CXX_CLANG_TIDY "${command}")
    endif()
    _cpp_library_apply_gcc_tidy_scan_policy("${target}")
endfunction()

# Applies the owner's development policy privately to a compiled target.
# See the cpp_library_apply_development_policy example in README.md.
function(cpp_library_apply_development_policy)
    cmake_parse_arguments(ARG "" "TARGET;OWNER" "" ${ARGN})
    if(ARG_UNPARSED_ARGUMENTS OR ARG_KEYWORDS_MISSING_VALUES OR
            NOT ARG_TARGET OR NOT ARG_OWNER)
        message(FATAL_ERROR
            "cpp_library_apply_development_policy requires TARGET <target> OWNER <owner>")
    endif()
    if(NOT TARGET "${ARG_TARGET}" OR NOT TARGET "${ARG_OWNER}")
        message(FATAL_ERROR
            "cpp_library_apply_development_policy: TARGET and OWNER must be existing targets")
    endif()
    _cpp_library_apply_development_policy("${ARG_TARGET}" "${ARG_OWNER}")
endfunction()

function(_cpp_library_setup_header_lint owner)
    if(CMAKE_CONFIGURATION_TYPES)
        message(FATAL_ERROR
            "cpp-library: header clang-tidy requires a single-configuration generator; use the clang-tidy preset")
    endif()
    get_property(command TARGET "${owner}" PROPERTY _CPP_LIBRARY_CXX_CLANG_TIDY)
    string(SHA256 key "${owner}")
    string(SUBSTRING "${key}" 0 12 key)
    set(lint_target "_cpp_library_header_lint_${key}")
    set(verification "${owner}_verify_interface_header_sets")
    set(sources "$<FILTER:$<TARGET_GENEX_EVAL:${verification},$<TARGET_PROPERTY:${verification},SOURCES>>,INCLUDE,[.]cxx$>")
    set(objects "$<$<STREQUAL:$<TARGET_PROPERTY:${verification},TYPE>,OBJECT_LIBRARY>:$<TARGET_OBJECTS:${verification}>>")
    set(directory "${CMAKE_CURRENT_BINARY_DIR}/cpp-library/header-lint/${key}")
    file(MAKE_DIRECTORY "${directory}")
    set(source_list "${directory}/sources.txt")
    file(GENERATE OUTPUT "${source_list}" CONTENT "$<JOIN:${sources},\n>\n")
    set(stamp "${directory}/lint.stamp")
    if(CMAKE_CXX_COMPILER_FRONTEND_VARIANT STREQUAL "MSVC" OR
            CMAKE_CXX_COMPILER_ID STREQUAL "MSVC")
        set(driver cl)
    else()
        set(driver g++)
    endif()
    add_custom_command(OUTPUT "${stamp}"
        COMMAND "${CMAKE_COMMAND}" -P "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/cpp-library-header-lint.cmake"
            -- "${CMAKE_BINARY_DIR}" "${source_list}" ${command}
            "--extra-arg-before=--driver-mode=${driver}"
        COMMAND "${CMAKE_COMMAND}" -E touch "${stamp}"
        DEPENDS "${objects}" "${source_list}"
            "${CMAKE_CURRENT_FUNCTION_LIST_DIR}/cpp-library-header-lint.cmake"
        VERBATIM)
    add_custom_target("${lint_target}" DEPENDS "${stamp}")
    add_dependencies("${lint_target}" "${verification}")
    add_dependencies("${owner}_check_headers" "${lint_target}")
    cmake_language(DEFER CALL _cpp_library_enable_header_compile_commands)
endfunction()

function(_cpp_library_enable_header_compile_commands)
    # Native verification targets are created after configuration. Export their
    # metadata without changing existing targets or the user's cache setting.
    set(CMAKE_EXPORT_COMPILE_COMMANDS ON PARENT_SCOPE)
endfunction()
