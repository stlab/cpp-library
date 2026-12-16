# SPDX-License-Identifier: BSL-1.0
# After --: database directory, source-list file, and the lint command.
set(command)
math(EXPR last "${CMAKE_ARGC} - 1")
foreach(index RANGE 6 "${last}")
    string(REPLACE ";" "\\;" argument "${CMAKE_ARGV${index}}")
    list(APPEND command "${argument}")
endforeach()
file(STRINGS "${CMAKE_ARGV5}" sources)
if(sources AND NOT EXISTS "${CMAKE_ARGV4}/compile_commands.json")
    message(FATAL_ERROR
        "cpp-library: header clang-tidy requires a compilation database; use the Ninja clang-tidy preset")
endif()
foreach(source IN LISTS sources)
    execute_process(COMMAND ${command} "-p=${CMAKE_ARGV4}" "${source}"
        RESULT_VARIABLE result)
    if(NOT result STREQUAL "0")
        message(FATAL_ERROR "cpp-library: clang-tidy failed for '${source}': ${result}")
    endif()
endforeach()
