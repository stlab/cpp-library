# SPDX-License-Identifier: BSL-1.0
cmake_minimum_required(VERSION 3.24)
get_filename_component(toolkit_source "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
string(RANDOM LENGTH 16 ALPHABET 0123456789abcdef test_id)
set(root "${toolkit_source}/build/custom-policy-${test_id}")
file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/compiler_policy/" DESTINATION "${root}/source")
set(log "${root}/lint.log")
set(command "${CMAKE_COMMAND};-DLINT_LOG=${log};-DLINT_TAG=owned;-P;${root}/source/lint_command.cmake;--fixture-argument=preserved")
file(WRITE "${root}/initial-cache.cmake"
    "set(CPP_LIBRARY_CXX_CLANG_TIDY [[${command}]] CACHE STRING \"\")\n")

function(run)
    execute_process(COMMAND ${ARGV} RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
    if(NOT result EQUAL 0)
        message(FATAL_ERROR "Command failed (${result}): ${ARGV}\n${out}\n${err}")
    endif()
endfunction()

run("${CMAKE_COMMAND}" -C "${root}/initial-cache.cmake"
    -S "${root}/source" -B "${root}/build" -G Ninja
    "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
    -DCMAKE_EXPORT_COMPILE_COMMANDS=ON -DBUILD_TESTING=ON
    -DFIXTURE_CUSTOM_POLICY=ON -DFIXTURE_LINT_TEST=ON "-DFIXTURE_LINT_LOG=${log}")
run("${CMAKE_COMMAND}" --build "${root}/build" --target custom_executable consumer unrelated dependency)
file(STRINGS "${log}" records)
set(owned)
foreach(record IN LISTS records)
    if(record MATCHES "^owned\\|")
        list(APPEND owned "${record}")
        if(NOT record MATCHES "--fixture-argument=preserved")
            message(FATAL_ERROR "Owner lint command lost its argument: ${record}")
        endif()
    endif()
endforeach()
foreach(source custom_support.cpp custom_executable.cpp)
    if(NOT "${owned}" MATCHES "${source}")
        message(FATAL_ERROR "Owner lint command was not applied to ${source}: ${owned}")
    endif()
endforeach()
if("${owned}" MATCHES "consumer[.]cpp|unrelated[.]cpp|dependency[.]cpp|custom_support[.]c[|;]")
    message(FATAL_ERROR "Development lint leaked to a different target or C source: ${owned}")
endif()
file(READ "${root}/build/compile_commands.json" database)
if(NOT database MATCHES "custom_support[.]c" OR NOT database MATCHES "custom_executable[.]cpp")
    message(FATAL_ERROR "Custom target source configuration was lost")
endif()

foreach(target custom_support custom_executable)
    run("${CMAKE_COMMAND}" -S "${root}/source" -B "${root}/build"
        "-DFIXTURE_WARNING_TARGET=${target}")
    execute_process(COMMAND "${CMAKE_COMMAND}" --build "${root}/build" --target "${target}"
        RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
    if(result EQUAL 0 OR NOT "${out}${err}" MATCHES "unused_entity")
        message(FATAL_ERROR "${target} must reject C++ warnings:\n${out}\n${err}")
    endif()
endforeach()
message(STATUS "PASS custom targets: private C++ warnings, target configuration, lint and no leak")
