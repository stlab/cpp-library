# SPDX-License-Identifier: BSL-1.0
#
# Run as: cmake -P tests/setup/test_gitignore.cmake
cmake_minimum_required(VERSION 3.24)

get_filename_component(toolkit_source "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
string(RANDOM LENGTH 16 ALPHABET 0123456789abcdef test_id)
set(test_root "${toolkit_source}/build/gitignore-${test_id}")
set(source "${test_root}/source")
set(binary "${test_root}/build")
file(MAKE_DIRECTORY "${source}/include/fixture")
file(WRITE "${source}/include/fixture/api.hpp" "#pragma once\n")
file(WRITE "${source}/CMakeLists.txt" [=[
cmake_minimum_required(VERSION 3.24)
project(gitignore_fixture LANGUAGES CXX)
include("${TOOLKIT_SOURCE}/cpp-library.cmake")
set(CPP_LIBRARY_VERSION 1.0.0)
set(FIXTURE_INSTALL OFF CACHE BOOL "" FORCE)
cpp_library_setup(DESCRIPTION "Git ignore fixture" NAMESPACE fixture
    HEADERS api.hpp ENABLE_THREADS OFF)
]=])

execute_process(COMMAND git init -q "${source}" RESULT_VARIABLE result ERROR_VARIABLE err)
if(NOT result EQUAL 0)
    message(FATAL_ERROR "git init failed: ${err}")
endif()

foreach(stage IN ITEMS fresh regenerated)
    if(stage STREQUAL regenerated)
        file(WRITE "${source}/.gitignore" "old-custom-rule\n")
        set(force_init -DCPP_LIBRARY_FORCE_INIT=ON)
    endif()
    execute_process(COMMAND "${CMAKE_COMMAND}" -S "${source}" -B "${binary}" -G Ninja
        "-DTOOLKIT_SOURCE=${toolkit_source}" -DBUILD_TESTING=OFF ${force_init}
        RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
    if(NOT result EQUAL 0)
        message(FATAL_ERROR "${stage} configure failed:\n${out}\n${err}")
    endif()
    file(READ "${source}/.gitignore" gitignore)
    string(REPLACE "\r\n" "\n" gitignore "${gitignore}")
    foreach(rule IN ITEMS ".worktrees/" ".claude/worktrees/")
        string(FIND "\n${gitignore}" "\n${rule}\n" rule_position)
        if(rule_position EQUAL -1)
            message(FATAL_ERROR "${stage} .gitignore is missing ${rule}")
        endif()
    endforeach()
    foreach(worktree_path IN ITEMS ".worktrees/example/file.txt" ".claude/worktrees/example/file.txt")
        get_filename_component(worktree_dir "${source}/${worktree_path}" DIRECTORY)
        file(MAKE_DIRECTORY "${worktree_dir}")
        file(WRITE "${source}/${worktree_path}" "fixture\n")
        execute_process(COMMAND git -C "${source}" check-ignore --no-index -v "${worktree_path}"
            RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
        if(NOT result EQUAL 0 OR NOT out MATCHES "[.]gitignore:[0-9]+:")
            message(FATAL_ERROR "${stage} worktree file not ignored by .gitignore:\n${out}\n${err}")
        endif()
    endforeach()
    message(STATUS "PASS ${stage} consumer .gitignore")
endforeach()
file(REMOVE_RECURSE "${test_root}")
