# SPDX-License-Identifier: BSL-1.0
# Run as: cmake -P tests/setup/test_source_testing.cmake
cmake_minimum_required(VERSION 3.24)
get_filename_component(toolkit_source "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
string(RANDOM LENGTH 16 ALPHABET 0123456789abcdef test_id)
set(test_root "${toolkit_source}/build/source-testing-${test_id}")
find_program(ctest NAMES ctest REQUIRED)

function(run)
    execute_process(COMMAND ${ARGV} RESULT_VARIABLE result
        OUTPUT_VARIABLE out ERROR_VARIABLE err)
    if(NOT result EQUAL 0)
        message(FATAL_ERROR "Command failed (${result}): ${ARGV}\n${out}\n${err}")
    endif()
endfunction()

function(verify_executions source)
    if(NOT EXISTS "${source}/in-source-executions")
        message(FATAL_ERROR "Embedded tests were not executed")
    endif()
    file(STRINGS "${source}/in-source-executions" executions)
    list(SORT executions)
    if(NOT executions STREQUAL "anonymous;component")
        message(FATAL_ERROR "Embedded tests did not execute exactly once: ${executions}")
    endif()
endfunction()

foreach(mode static-default shared-default shared-explicit)
    set(build "${test_root}/${mode}")
    set(shared ON)
    set(shared_main_args)
    if(mode STREQUAL "static-default")
        set(shared OFF)
    elseif(mode STREQUAL "shared-explicit")
        set(shared_main_args -DSHARED_TEST_MAIN=oN)
    endif()
    file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/source_testing/"
        DESTINATION "${build}/source")
    run("${CMAKE_COMMAND}" -S "${build}/source" -B "${build}/build" -G Ninja
        "-DTOOLKIT_SOURCE=${toolkit_source}" "-DBUILD_SHARED_LIBS=${shared}"
        "-DFILE_SET_GENERATION=${shared}"
        "-DCMAKE_UNITY_BUILD=${shared}"
        ${shared_main_args}
        "-DFETCHCONTENT_BASE_DIR=${test_root}/dependencies")
    run("${CMAKE_COMMAND}" --build "${build}/build" --target existing sample_in_source_tests)
    run("${CMAKE_COMMAND}" --build "${build}/build")
    execute_process(COMMAND "${CMAKE_COMMAND}" --build "${build}/build" --target rejected_fail
        RESULT_VARIABLE rejected OUTPUT_VARIABLE rejected_out ERROR_VARIABLE rejected_err)
    if(rejected EQUAL 0 OR NOT "${rejected_out}${rejected_err}" MATCHES "public_value")
        message(FATAL_ERROR "Compile-fail test did not reach its invalid call:\n${rejected_out}\n${rejected_err}")
    endif()
    if("${rejected_out}${rejected_err}" MATCHES "Public compile-fail tests must not")
        message(FATAL_ERROR "Compile-fail test received private implementation requirements")
    endif()
    run("${ctest}" --test-dir "${build}/build" --output-on-failure -R "^existing$")
    if(EXISTS "${build}/source/in-source-executions")
        message(FATAL_ERROR "Public tests executed embedded implementation tests")
    endif()
    execute_process(COMMAND "${ctest}" --test-dir "${build}/build" -V
        -R "^(shared_test|shared_comment|custom_main|included_main|implementation_only)$"
        RESULT_VARIABLE public_result OUTPUT_VARIABLE public_out ERROR_VARIABLE public_err)
    string(REGEX MATCHALL "test cases: *1 \\| *1 passed" executed "${public_out}")
    list(LENGTH executed executed_count)
    if(NOT public_result EQUAL 0 OR NOT executed_count EQUAL 5)
        message(FATAL_ERROR "Public doctest assertions did not all execute:\n${public_out}\n${public_err}")
    endif()
    run("${ctest}" --test-dir "${build}/build" --output-on-failure)
    verify_executions("${build}/source")
endforeach()
foreach(collision test example existing late)
    set(build "${test_root}/collision-${collision}")
    set(runtime_test shared_test)
    set(example example)
    set(shared_main_args)
    if(collision STREQUAL "test")
        set(runtime_test sample_doctest_main)
    elseif(collision STREQUAL "example")
        set(example sample_doctest_main)
        set(shared_main_args -DSHARED_TEST_MAIN=ON)
    elseif(collision STREQUAL "late")
        set(example sample_doctest_main)
    endif()
    file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/source_testing/"
        DESTINATION "${build}/source")
    run("${CMAKE_COMMAND}" -S "${build}/source" -B "${build}/build" -G Ninja
        "-DTOOLKIT_SOURCE=${toolkit_source}" -DBUILD_SHARED_LIBS=OFF
        "-DCOLLISION=${collision}" ${shared_main_args}
        "-DFETCHCONTENT_BASE_DIR=${test_root}/dependencies")
    run("${CMAKE_COMMAND}" --build "${build}/build"
        --target "${runtime_test}" "${example}" sample_in_source_tests)
    foreach(test_name "${runtime_test}" "${example}" sample_in_source_tests)
        run("${ctest}" --test-dir "${build}/build" --output-on-failure --no-tests=error
            -R "^${test_name}$")
    endforeach()
    verify_executions("${build}/source")
endforeach()
foreach(mode default off)
    set(build "${test_root}/filter-${mode}")
    set(shared_main_args)
    if(mode STREQUAL "off")
        set(shared_main_args -DSHARED_TEST_MAIN=OFF)
    endif()
    file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/source_testing/"
        DESTINATION "${build}/source")
    run("${CMAKE_COMMAND}" -S "${build}/source" -B "${build}/build" -G Ninja
        "-DTOOLKIT_SOURCE=${toolkit_source}" -DBUILD_SHARED_LIBS=OFF -DSOURCE_ONLY=ON -DPREFIX_FILTER=ON
        ${shared_main_args} "-DFETCHCONTENT_BASE_DIR=${test_root}/dependencies")
    run("${CMAKE_COMMAND}" --build "${build}/build" --target sample_in_source_tests)
    run("${ctest}" --test-dir "${build}/build" --output-on-failure --no-tests=error
        -R "^filtered_in_source$")
    if(NOT EXISTS "${build}/source/in-source-executions")
        message(FATAL_ERROR "Prefixed doctest filter selected no tests (${mode})")
    endif()
    file(STRINGS "${build}/source/in-source-executions" executions)
    if(NOT executions STREQUAL "anonymous")
        message(FATAL_ERROR "Prefixed doctest filter selected the wrong tests (${mode}): ${executions}")
    endif()
endforeach()
foreach(standard 17 20 23)
    set(build "${test_root}/source-only-${standard}")
    file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/source_testing/"
        DESTINATION "${build}/source")
    run("${CMAKE_COMMAND}" -S "${build}/source" -B "${build}/build" -G Ninja
        "-DTOOLKIT_SOURCE=${toolkit_source}" -DBUILD_SHARED_LIBS=ON -DSOURCE_ONLY=ON
        -DFILE_SET_GENERATION=ON -DDEFAULT_HEADER_SET=ON
        "-DCMAKE_CXX_STANDARD=${standard}" "-DFETCHCONTENT_BASE_DIR=${test_root}/dependencies")
    run("${CMAKE_COMMAND}" --build "${build}/build" --target sample_in_source_tests)
    run("${ctest}" --test-dir "${build}/build" --output-on-failure)
    verify_executions("${build}/source")
endforeach()
set(build "${test_root}/failing")
file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/source_testing/" DESTINATION "${build}/source")
run("${CMAKE_COMMAND}" -S "${build}/source" -B "${build}/build" -G Ninja
    "-DTOOLKIT_SOURCE=${toolkit_source}" -DSOURCE_ONLY=ON -DFAIL_EMBEDDED=ON -DSHARED_TEST_MAIN=OFF
    -DFILE_SET_GENERATION=ON
    "-DFETCHCONTENT_BASE_DIR=${test_root}/dependencies")
run("${CMAKE_COMMAND}" --build "${build}/build" --target sample_in_source_tests)
execute_process(COMMAND "${ctest}" --test-dir "${build}/build" --output-on-failure
    RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
if(result EQUAL 0 OR NOT out MATCHES "anonymous component")
    message(FATAL_ERROR "Failing embedded assertion did not fail CTest:\n${out}\n${err}")
endif()
foreach(mode disabled header-only nested)
    set(build "${test_root}/${mode}")
    file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/source_testing/"
        DESTINATION "${build}/source/library")
    set(options -DBUILD_SHARED_LIBS=OFF)
    set(source "${build}/source/library")
    if(mode STREQUAL "disabled")
        list(APPEND options -DBUILD_TESTING=OFF)
    elseif(mode STREQUAL "header-only")
        list(APPEND options -DHEADER_ONLY=ON -DSHARED_TEST_MAIN=fAlSe)
    else()
        file(WRITE "${build}/source/CMakeLists.txt"
            "cmake_minimum_required(VERSION 3.24)\nproject(consumer LANGUAGES CXX)\nadd_subdirectory(library)\n")
        set(source "${build}/source")
    endif()
    run("${CMAKE_COMMAND}" -S "${source}" -B "${build}/build" -G Ninja
        "-DTOOLKIT_SOURCE=${toolkit_source}" ${options}
        "-DFETCHCONTENT_BASE_DIR=${test_root}/dependencies")
    run("${CMAKE_COMMAND}" --build "${build}/build")
    if(mode STREQUAL "header-only")
        run("${ctest}" --test-dir "${build}/build" --output-on-failure)
    endif()
endforeach()
file(REMOVE_RECURSE "${test_root}")
message(STATUS "PASS source testing: public and in-source tests with static/shared production")
