# SPDX-License-Identifier: BSL-1.0
include_guard(GLOBAL)

set(CPP_LIBRARY_CXX_CLANG_TIDY "" CACHE STRING
    "clang-tidy command list for the top-level cpp-library project")

function(_cpp_library_apply_library_policy target visibility)
    target_compile_options("${target}" ${visibility}
        "$<$<COMPILE_LANG_AND_ID:CXX,MSVC>:/Zc:__cplusplus>")
    if(PROJECT_IS_TOP_LEVEL AND CPP_LIBRARY_CXX_CLANG_TIDY)
        _cpp_library_get_clang_tidy(command)
        set_property(TARGET "${target}" PROPERTY _CPP_LIBRARY_CXX_CLANG_TIDY "${command}")
        set_property(TARGET "${target}" PROPERTY CXX_CLANG_TIDY "${command}")
    endif()
endfunction()

function(_cpp_library_get_clang_tidy output)
    set(command "${CPP_LIBRARY_CXX_CLANG_TIDY}")
    if(MSVC AND command)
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

function(_cpp_library_apply_development_policy target owner)
    _cpp_library_get_development_warnings(warnings)
    target_compile_options("${target}" PRIVATE "$<$<COMPILE_LANGUAGE:CXX>:${warnings}>")
    get_property(command TARGET "${owner}" PROPERTY _CPP_LIBRARY_CXX_CLANG_TIDY)
    if(command)
        set_property(TARGET "${target}" PROPERTY CXX_CLANG_TIDY "${command}")
    endif()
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
    if(MSVC)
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
