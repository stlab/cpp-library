# SPDX-License-Identifier: BSL-1.0
# Run as: cmake -P tests/setup/test_compiler_policy.cmake
cmake_minimum_required(VERSION 3.24)
get_filename_component(toolkit_source "${CMAKE_CURRENT_LIST_DIR}/../.." ABSOLUTE)
string(RANDOM LENGTH 16 ALPHABET 0123456789abcdef test_id)
set(test_root "${toolkit_source}/build/compiler-policy-${test_id}")

function(run)
    execute_process(COMMAND ${ARGV} RESULT_VARIABLE result
        OUTPUT_VARIABLE out ERROR_VARIABLE err)
    if(NOT result EQUAL 0)
        message(FATAL_ERROR "Command failed (${result}): ${ARGV}\n${out}\n${err}")
    endif()
endfunction()

set(scan_modes toolkit ambient ambient-header-only none)
if(CMAKE_VERSION VERSION_LESS 3.26)
    message(STATUS "SKIP module scan policy: CMake ${CMAKE_VERSION} < 3.26")
else()
    foreach(mode IN LISTS scan_modes)
        set(build "${test_root}/module-scan-${mode}")
        file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/compiler_policy/"
            DESTINATION "${build}/source")
        set(command "${CMAKE_COMMAND};-E;true")
        set(cache "${build}/initial-cache.cmake")
        file(WRITE "${cache}" "")
        set(analysis OFF)
        set(header_only OFF)
        if(mode STREQUAL "toolkit")
            file(APPEND "${cache}" "set(CPP_LIBRARY_CXX_CLANG_TIDY [[${command}]] CACHE STRING \"\")\n")
            set(analysis ON)
        elseif(mode MATCHES "^ambient")
            file(APPEND "${cache}" "set(CMAKE_CXX_CLANG_TIDY [[${command}]] CACHE STRING \"\")\n")
            set(analysis ON)
        endif()
        if(mode STREQUAL "ambient-header-only")
            set(header_only ON)
        endif()
        run("${CMAKE_COMMAND}" -C "${cache}" -S "${build}/source" -B "${build}/build" -G Ninja
            "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=17
            -DCMAKE_CXX_SCAN_FOR_MODULES=ON -DBUILD_TESTING=ON -DFIXTURE_DEVELOPMENT=ON
            -DCMAKE_EXPORT_COMPILE_COMMANDS=ON
            -DFIXTURE_LINT_TEST=ON -DFIXTURE_SCAN_TEST=ON "-DFIXTURE_ANALYSIS=${analysis}"
            "-DFIXTURE_HEADER_ONLY=${header_only}")
        message(STATUS "PASS ${mode}: owned module scan policy and unrelated target isolation")
    endforeach()
endif()

if(EXISTS "${test_root}/module-scan-toolkit/build/compiler-id.txt")
    file(READ "${test_root}/module-scan-toolkit/build/compiler-id.txt" compiler_id)
endif()
if(EXISTS "${test_root}/module-scan-toolkit/build/compiler-version.txt")
    file(READ "${test_root}/module-scan-toolkit/build/compiler-version.txt" compiler_version)
endif()
if(CMAKE_VERSION VERSION_GREATER_EQUAL 3.28 AND compiler_id STREQUAL "GNU" AND
        compiler_version VERSION_GREATER_EQUAL 14.0)
    execute_process(COMMAND "${CMAKE_COMMAND}"
        -C "${test_root}/module-scan-toolkit/initial-cache.cmake"
        -S "${test_root}/module-scan-toolkit/source" -B "${test_root}/module-set/build" -G Ninja
        "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
        -DCMAKE_CXX_SCAN_FOR_MODULES=OFF -DBUILD_TESTING=ON -DFIXTURE_DEVELOPMENT=ON
        -DFIXTURE_LINT_TEST=ON -DFIXTURE_SCAN_TEST=ON -DFIXTURE_ANALYSIS=ON
        -DFIXTURE_MODULE_SET=ON
        RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
    if(result EQUAL 0 OR NOT "${out}${err}" MATCHES "GCC clang-tidy" OR
            NOT "${out}${err}" MATCHES "CXX_MODULES")
        message(FATAL_ERROR "GCC clang-tidy with a module file set must fail clearly:\n${out}\n${err}")
    endif()
    message(STATUS "PASS GCC clang-tidy rejects module file sets")
endif()

find_program(clang_tidy NAMES clang-tidy)
if(clang_tidy)
    set(build "${test_root}/shared-doctest")
    file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/source_testing/"
        DESTINATION "${build}/source")
    run("${CMAKE_COMMAND}" -S "${build}/source" -B "${build}/bootstrap" -G Ninja
        "-DTOOLKIT_SOURCE=${toolkit_source}" -DBUILD_TESTING=OFF
        "-DFETCHCONTENT_BASE_DIR=${build}/dependencies")
    run("${CMAKE_COMMAND}" --preset clang-tidy -S "${build}/source"
        "-DTOOLKIT_SOURCE=${toolkit_source}" -DSHARED_TEST_MAIN=ON
        "-DFETCHCONTENT_BASE_DIR=${build}/dependencies")
    execute_process(COMMAND "${CMAKE_COMMAND}" --build --preset clang-tidy
        --target _cpp_library_sample_doctest_main --verbose
        WORKING_DIRECTORY "${build}/source"
        RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
    if(NOT result EQUAL 0)
        message(FATAL_ERROR "Shared doctest runtime must pass the generated clang-tidy policy:\n${out}\n${err}")
    endif()
    foreach(source sample_doctest_main.cpp sample_doctest_main_implementation.cpp)
        if(NOT "${out}${err}" MATCHES "__run_co_compile[^\n]*--tidy=[^\n]*${source}")
            message(FATAL_ERROR "Expected clang-tidy to analyze ${source}:\n${out}\n${err}")
        endif()
    endforeach()
    message(STATUS "PASS generated clang-tidy preset analyzes the shared doctest runtime")

    foreach(case clean library test header opt-out scoped)
        set(build "${test_root}/preset-${case}")
        file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/compiler_policy/"
            DESTINATION "${build}/source")
        file(WRITE "${build}/source/.clang-tidy"
            "Checks: '-*,modernize-use-nullptr'\nHeaderFilterRegex: '.*'\n")
        if(case STREQUAL "library" OR case STREQUAL "opt-out")
            file(APPEND "${build}/source/src/implementation.cpp"
                "\nint* tidy_diagnostic() { return 0; }\n")
        elseif(case STREQUAL "test")
            file(APPEND "${build}/source/tests/public_test.cpp"
                "\nint* tidy_diagnostic() { return 0; }\n")
        elseif(case STREQUAL "header")
            file(APPEND "${build}/source/include/fixture/policy.hpp"
                "\ninline int* tidy_diagnostic() { return 0; }\n")
        elseif(case STREQUAL "scoped")
            file(APPEND "${build}/source/dependency/src/dependency.cpp"
                "\nint* dependency_tidy_diagnostic() { return 0; }\n")
            file(APPEND "${build}/source/unrelated.cpp"
                "\nint* unrelated_tidy_diagnostic() { return 0; }\n")
        endif()
        set(header_only OFF)
        if(case STREQUAL "header")
            set(header_only ON)
        endif()
        run("${CMAKE_COMMAND}" -S "${build}/source" -B "${build}/bootstrap" -G Ninja
            "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
            "-DFIXTURE_HEADER_ONLY=${header_only}" -DBUILD_TESTING=OFF)
        set(override)
        if(case STREQUAL "opt-out")
            execute_process(COMMAND "${CMAKE_COMMAND}" --preset clang-tidy -S "${build}/source"
                "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
                -DFIXTURE_DEVELOPMENT=ON "-DCPP_LIBRARY_CXX_CLANG_TIDY=clang-tidy;--fix"
                RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
            if(NOT result EQUAL 0)
                message(FATAL_ERROR "Opt-out configuration failed:\n${out}\n${err}")
            endif()
        elseif(case STREQUAL "header")
            set(override -DFIXTURE_HEADER_ONLY=ON)
        elseif(case STREQUAL "scoped")
            set(override -DFIXTURE_LINT_TEST=ON "-DFIXTURE_LINT_LOG=${build}/lint.log")
        endif()
        if(NOT case STREQUAL "opt-out")
            run("${CMAKE_COMMAND}" --preset clang-tidy -S "${build}/source"
                "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
                -DFIXTURE_DEVELOPMENT=ON ${override})
        endif()
        set(target)
        if(case STREQUAL "library" OR case STREQUAL "opt-out")
            set(target --target policy)
        elseif(case STREQUAL "test")
            set(target --target public_test)
        elseif(case STREQUAL "header")
            set(target --target policy_check_headers)
        endif()
        execute_process(COMMAND "${CMAKE_COMMAND}" --build --preset clang-tidy ${target}
            WORKING_DIRECTORY "${build}/source"
            RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
        if(case STREQUAL "library" OR case STREQUAL "test" OR case STREQUAL "header")
            if(result EQUAL 0 OR NOT "${out}${err}" MATCHES "modernize-use-nullptr")
                message(FATAL_ERROR "${case}: preset must fail on a clang-tidy warning:\n${out}\n${err}")
            endif()
            if(case STREQUAL "header" AND NOT "${out}${err}" MATCHES "clang-tidy failed")
                message(FATAL_ERROR "The header case must fail through header lint:\n${out}\n${err}")
            endif()
        elseif(NOT result EQUAL 0)
            message(FATAL_ERROR "${case}: preset build must succeed:\n${out}\n${err}")
        elseif(case STREQUAL "opt-out" AND NOT "${out}${err}" MATCHES "modernize-use-nullptr")
            message(FATAL_ERROR "The opt-out build must still report the clang-tidy warning:\n${out}\n${err}")
        endif()
        if(case STREQUAL "opt-out")
            file(READ "${build}/source/src/implementation.cpp" fixed_source)
            if(NOT fixed_source MATCHES "tidy_diagnostic\\(\\) \\{ return nullptr; \\}")
                message(FATAL_ERROR "The opt-out build must apply the fix-it")
            endif()
        elseif(case STREQUAL "scoped" AND "${out}${err}" MATCHES "modernize-use-nullptr")
            message(FATAL_ERROR "The preset must not analyze dependencies or unrelated targets:\n${out}\n${err}")
        endif()
        message(STATUS "PASS generated preset: ${case}")
    endforeach()
else()
    message(STATUS "SKIP generated preset diagnostics: clang-tidy unavailable")
endif()

set(build "${test_root}/conditional-header-metadata")
file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/compiler_policy/"
    DESTINATION "${build}/source")
set(log "${build}/lint.log")
set(command "${CMAKE_COMMAND};-DLINT_LOG=${log};-DLINT_TAG=owned;-P;${build}/source/lint_command.cmake")
file(WRITE "${build}/initial-cache.cmake"
    "set(CPP_LIBRARY_CXX_CLANG_TIDY [[${command}]] CACHE STRING \"\")\n")
run("${CMAKE_COMMAND}" -C "${build}/initial-cache.cmake"
    -S "${build}/source" -B "${build}/build" -G Ninja
    "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
    -DCMAKE_BUILD_TYPE=Debug -DBUILD_TESTING=ON -DFIXTURE_HEADER_ONLY=ON
    -DCMAKE_EXPORT_COMPILE_COMMANDS:BOOL=OFF
    -DFIXTURE_LINT_TEST=ON "-DFIXTURE_LINT_LOG=${log}")
run("${CMAKE_COMMAND}" --build "${build}/build" --target policy_check_headers)
file(STRINGS "${log}" records)
if(NOT "${records}" MATCHES "policy[.]hpp[.]cxx" OR
        "${records}" MATCHES "c_language[.]hpp[.]c[|;]" OR
        "${records}" MATCHES "conditional_skipped[.]hpp[.]cxx")
    message(FATAL_ERROR "Header lint must preserve conditional source metadata: ${records}")
endif()
message(STATUS "PASS conditional source LANGUAGE and SKIP_LINTING metadata")

file(READ "${build}/build/CMakeCache.txt" cache)
file(READ "${build}/build/compile_commands.json" database)
if(NOT cache MATCHES "CMAKE_EXPORT_COMPILE_COMMANDS:BOOL=OFF" OR
        NOT database MATCHES "policy[.]hpp[.]cxx" OR
        database MATCHES "consumer[.]cpp")
    message(FATAL_ERROR "Header lint metadata must preserve the cache and ordinary target settings")
endif()
run("${CMAKE_COMMAND}" --build "${build}/build" --target policy_check_headers)
file(STRINGS "${log}" unchanged)
if(NOT "${unchanged}" STREQUAL "${records}")
    message(FATAL_ERROR "An unchanged header check must not repeat lint")
endif()
file(APPEND "${build}/source/include/fixture/policy.hpp" "\n")
run("${CMAKE_COMMAND}" --build "${build}/build" --target policy_check_headers)
file(STRINGS "${log}" changed)
if("${changed}" STREQUAL "${records}")
    message(FATAL_ERROR "Editing a public header must repeat lint")
endif()
message(STATUS "PASS incremental header lint and isolated compile-command metadata")

file(GLOB source_lists "${build}/build/cpp-library/header-lint/*/sources.txt")
execute_process(COMMAND "${CMAKE_COMMAND}" -P
    "${toolkit_source}/cmake/cpp-library-header-lint.cmake"
    -- "${build}/missing-database" "${source_lists}" "${CMAKE_COMMAND}" -E true
    RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
if(result EQUAL 0 OR NOT "${out}${err}" MATCHES "compilation database")
    message(FATAL_ERROR "Missing header compilation metadata must fail explicitly:\n${out}\n${err}")
endif()
message(STATUS "PASS missing header compilation metadata fails explicitly")

execute_process(COMMAND "${CMAKE_COMMAND}" -C "${build}/initial-cache.cmake"
    -S "${build}/source" -B "${build}/multi-config" -G "Ninja Multi-Config"
    "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
    -DBUILD_TESTING=ON -DFIXTURE_HEADER_ONLY=ON
    RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
if(result EQUAL 0 OR NOT "${out}${err}" MATCHES "single-configuration generator")
    message(FATAL_ERROR "Multi-config header lint must explain the generator requirement:\n${out}\n${err}")
endif()
message(STATUS "PASS unsupported multi-config header lint fails during configuration")

if(CMAKE_VERSION VERSION_GREATER_EQUAL 4.4)
    set(build "${test_root}/all-headers-skipped")
    file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/compiler_policy/"
        DESTINATION "${build}/source")
    set(command "${CMAKE_COMMAND};-E;false")
    file(WRITE "${build}/initial-cache.cmake"
        "set(CPP_LIBRARY_CXX_CLANG_TIDY [[${command}]] CACHE STRING \"\")\n")
    run("${CMAKE_COMMAND}" -C "${build}/initial-cache.cmake"
        -S "${build}/source" -B "${build}/build" -G Ninja
        "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
        -DBUILD_TESTING=ON -DFIXTURE_HEADER_ONLY=ON -DFIXTURE_SKIP_ALL_HEADERS=ON)
    run("${CMAKE_COMMAND}" --build "${build}/build" --target policy_check_headers)
    message(STATUS "PASS all-skipped verification sets do not invoke lint")
endif()

foreach(kind header-only static shared)
    foreach(standard 17 20 23)
        set(build "${test_root}/${kind}-${standard}")
        file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/compiler_policy/"
            DESTINATION "${build}/source")
        set(header_only OFF)
        set(shared OFF)
        if(kind STREQUAL "header-only")
            set(header_only ON)
        elseif(kind STREQUAL "shared")
            set(shared ON)
        endif()
        run("${CMAKE_COMMAND}" -S "${build}/source" -B "${build}/build" -G Ninja
            "-DTOOLKIT_SOURCE=${toolkit_source}" "-DFIXTURE_HEADER_ONLY=${header_only}"
            "-DBUILD_SHARED_LIBS=${shared}" "-DCMAKE_CXX_STANDARD=${standard}"
            -DBUILD_TESTING=OFF)
        run("${CMAKE_COMMAND}" --build "${build}/build")
        message(STATUS "PASS ${kind}: C++${standard} library and mixed-language consumer")
    endforeach()
endforeach()

set(build "${test_root}/development-clean")
file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/compiler_policy/"
    DESTINATION "${build}/source")
run("${CMAKE_COMMAND}" -S "${build}/source" -B "${build}/build" -G Ninja
    "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
    -DBUILD_TESTING=ON -DFIXTURE_DEVELOPMENT=ON)
run("${CMAKE_COMMAND}" --build "${build}/build")
message(STATUS "PASS warning-clean development targets and non-strict library/consumer C++ and C")

foreach(target public_test development_example policy_in_source_tests warning_fail)
    set(build "${test_root}/warning-${target}")
    file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/compiler_policy/"
        DESTINATION "${build}/source")
    run("${CMAKE_COMMAND}" -S "${build}/source" -B "${build}/build" -G Ninja
        "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
        -DBUILD_TESTING=ON -DFIXTURE_DEVELOPMENT=ON "-DFIXTURE_WARNING_TARGET=${target}")
    execute_process(COMMAND "${CMAKE_COMMAND}" --build "${build}/build" --target "${target}"
        RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
    if(result EQUAL 0 OR NOT "${out}${err}" MATCHES "unused_entity")
        message(FATAL_ERROR "${target} must fail on an unused entity:\n${out}\n${err}")
    endif()
    message(STATUS "PASS ${target}: warning fails compilation")
endforeach()

include("${toolkit_source}/cmake/cpp-library-compiler-policy.cmake")
foreach(selection "MSVC|MSVC" "MSVC|" "Clang|MSVC" "Clang|GNU"
        "GNU|GNU" "GNU|" "AppleClang|GNU" "AppleClang|")
    string(REPLACE "|" ";" compiler "${selection}")
    list(GET compiler 0 CMAKE_CXX_COMPILER_ID)
    list(GET compiler 1 CMAKE_CXX_COMPILER_FRONTEND_VARIANT)
    _cpp_library_get_development_warnings(warnings)
    if(selection MATCHES "^MSVC\\|")
        set(expected "/W4;/WX")
    elseif(selection STREQUAL "Clang|MSVC")
        set(expected "/W4;/WX;-Wpedantic")
    else()
        set(expected "-Wall;-Wextra;-Wpedantic;-Werror")
    endif()
    if(NOT warnings STREQUAL expected)
        message(FATAL_ERROR "${selection}: expected ${expected}, got ${warnings}")
    endif()
endforeach()
message(STATUS "PASS compiler/frontend warning selection, including older CMake frontend values")

foreach(mode normal selected header-only ambient)
    set(build "${test_root}/lint-${mode}")
    file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/compiler_policy/"
        DESTINATION "${build}/source")
    set(log "${build}/lint.log")
    set(command "${CMAKE_COMMAND};-DLINT_LOG=${log};-DLINT_TAG=owned;-P;${build}/source/lint_command.cmake;--fixture-argument=preserved")
    set(cache "${build}/initial-cache.cmake")
    file(WRITE "${cache}" "")
    if(NOT mode STREQUAL "normal")
        file(APPEND "${cache}" "set(CPP_LIBRARY_CXX_CLANG_TIDY [[${command}]] CACHE STRING \"\")\n")
    endif()
    if(mode STREQUAL "ambient")
        set(ambient "${CMAKE_COMMAND};-DLINT_LOG=${log};-DLINT_TAG=ambient;-P;${build}/source/lint_command.cmake")
        file(APPEND "${cache}" "set(CMAKE_CXX_CLANG_TIDY [[${ambient}]] CACHE STRING \"\")\n")
    endif()
    set(header_only OFF)
    if(mode STREQUAL "header-only")
        set(header_only ON)
    endif()
    run("${CMAKE_COMMAND}" -C "${cache}" -S "${build}/source" -B "${build}/build" -G Ninja
        "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
        -DCMAKE_BUILD_TYPE=Debug -DBUILD_TESTING=ON -DFIXTURE_DEVELOPMENT=ON
        -DFIXTURE_LINT_TEST=ON "-DFIXTURE_HEADER_ONLY=${header_only}"
        "-DFIXTURE_LINT_LOG=${log}")
    run("${CMAKE_COMMAND}" --build "${build}/build")
    file(STRINGS "${log}" records)
    set(owned)
    foreach(record IN LISTS records)
        if(record MATCHES "^owned\\|")
            list(APPEND owned "${record}")
        endif()
    endforeach()
    if(mode STREQUAL "normal")
        if(owned)
            message(FATAL_ERROR "Normal builds unexpectedly selected toolkit lint: ${owned}")
        endif()
    else()
        set(expected_sources "public_test.cpp" "development_example.cpp"
            "_verify_interface_header_sets/.*policy[.]hpp[.]cxx"
            "_verify_interface_header_sets/.*late[.]hpp[.]cxx")
        if(NOT header_only)
            list(APPEND expected_sources "src/implementation.cpp" "policy_in_source_tests.cpp")
        endif()
        foreach(source IN LISTS expected_sources)
            if(NOT "${owned}" MATCHES "${source}")
                message(FATAL_ERROR "Owned lint did not analyze ${source}:\n${owned}")
            endif()
        endforeach()
        if("${owned}" MATCHES "dependency[.]cpp|unrelated[.]cpp|consumer[.]cpp")
            message(FATAL_ERROR "Owned lint leaked to an unrelated target:\n${owned}")
        endif()
        if(NOT "${owned}" MATCHES "--fixture-argument=preserved")
            message(FATAL_ERROR "The selected lint command lost its custom arguments")
        endif()
    endif()
    message(STATUS "PASS ${mode}: owned lint coverage and explicit/unrelated target isolation")
endforeach()

set(preset_source "${test_root}/lint-normal/source")
run("${CMAKE_COMMAND}" --preset clang-tidy -S "${preset_source}"
    "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
    -DFIXTURE_EXPECT_PRESET=ON)
message(STATUS "PASS generated clang-tidy preset selects toolkit lint without an ambient initializer")

set(ambient_source "${test_root}/lint-ambient/source")
run("${CMAKE_COMMAND}" --preset clang-tidy -S "${ambient_source}"
    -B "${test_root}/lint-migration" -DCMAKE_CXX_CLANG_TIDY=unused-tidy
    "-DTOOLKIT_SOURCE=${toolkit_source}")
run("${CMAKE_COMMAND}" --preset clang-tidy -S "${ambient_source}"
    -B "${test_root}/lint-migration" -U CMAKE_CXX_CLANG_TIDY
    "-DTOOLKIT_SOURCE=${toolkit_source}" -DFIXTURE_EXPECT_PRESET=ON)
message(STATUS "PASS explicit migration removes the old ambient lint cache entry")

foreach(source "src/implementation[.]cpp" "tests/public_test[.]cpp"
        "examples/development_example[.]cpp" "policy_in_source_tests[.]cpp"
        "policy[.]hpp[.]cxx$")
    string(MAKE_C_IDENTIFIER "${source}" key)
    set(build "${test_root}/lint-failure-${key}")
    file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/compiler_policy/"
        DESTINATION "${build}/source")
    set(command "${CMAKE_COMMAND};-DLINT_LOG=${build}/lint.log;-DLINT_TAG=owned;-DLINT_FAIL_REGEX=${source};-P;${build}/source/lint_command.cmake")
    file(WRITE "${build}/initial-cache.cmake"
        "set(CPP_LIBRARY_CXX_CLANG_TIDY [[${command}]] CACHE STRING \"\")\n")
    run("${CMAKE_COMMAND}" -C "${build}/initial-cache.cmake"
        -S "${build}/source" -B "${build}/build" -G Ninja
        "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
        -DBUILD_TESTING=ON -DFIXTURE_DEVELOPMENT=ON)
    execute_process(COMMAND "${CMAKE_COMMAND}" --build "${build}/build"
        RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
    if(result EQUAL 0 OR NOT "${out}${err}" MATCHES "Intentional fixture lint failure")
        message(FATAL_ERROR "Lint for ${source} must fail the build:\n${out}\n${err}")
    endif()
    message(STATUS "PASS ${source}: lint diagnostic fails the owned build")
endforeach()

set(MSVC TRUE)
set(CMAKE_CXX_COMPILER_ID Clang)
set(CMAKE_CXX_COMPILER_FRONTEND_VARIANT GNU)
set(CPP_LIBRARY_CXX_CLANG_TIDY "clang-tidy;--checks=modernize-use-nullptr")
_cpp_library_get_clang_tidy(command)
if(NOT command STREQUAL CPP_LIBRARY_CXX_CLANG_TIDY)
    message(FATAL_ERROR "Clang's GNU frontend must not receive clang-cl arguments: ${command}")
endif()

set(CMAKE_CXX_COMPILER_FRONTEND_VARIANT MSVC)
set(CPP_LIBRARY_CXX_CLANG_TIDY "clang-tidy;--checks=modernize-use-nullptr")
_cpp_library_get_clang_tidy(command)
if(NOT command STREQUAL "clang-tidy;--checks=modernize-use-nullptr;--extra-arg=/EHsc" OR
        NOT CPP_LIBRARY_CXX_CLANG_TIDY STREQUAL "clang-tidy;--checks=modernize-use-nullptr")
    message(FATAL_ERROR "MSVC compatibility must preserve the configured command: ${command}")
endif()
set(CPP_LIBRARY_CXX_CLANG_TIDY "clang-tidy;--extra-arg=/EHsc")
_cpp_library_get_clang_tidy(command)
if(NOT command STREQUAL "clang-tidy;--extra-arg=/EHsc")
    message(FATAL_ERROR "MSVC compatibility duplicated the exception-handling argument: ${command}")
endif()
message(STATUS "PASS MSVC clang-tidy compatibility without command mutation or duplicate arguments")

find_program(clang_tidy NAMES clang-tidy)
if(compiler_id STREQUAL "GNU" AND
        compiler_version VERSION_GREATER_EQUAL 14.0 AND
        CMAKE_VERSION VERSION_GREATER_EQUAL 3.28 AND clang_tidy)
    set(build "${test_root}/gcc-module-scan-compat")
    file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/compiler_policy/"
        DESTINATION "${build}/source")
    set(command "${clang_tidy};--checks=-*,modernize-use-nullptr;--warnings-as-errors=*")
    file(WRITE "${build}/initial-cache.cmake"
        "set(CPP_LIBRARY_CXX_CLANG_TIDY [[${command}]] CACHE STRING \"\")\n")
    run("${CMAKE_COMMAND}" -C "${build}/initial-cache.cmake"
        -S "${build}/source" -B "${build}/build" -G Ninja
        "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
        -DCMAKE_CXX_SCAN_FOR_MODULES=ON -DCMAKE_BUILD_TYPE=Debug
        -DBUILD_TESTING=ON -DFIXTURE_DEVELOPMENT=ON)
    run("${CMAKE_COMMAND}" --build "${build}/build")
    run("${CMAKE_COMMAND}" --build "${build}/build" --target policy_check_headers)
    message(STATUS "PASS GCC 14+ CMake 3.28+ build and header analysis with clang-tidy")
elseif(compiler_id STREQUAL "GNU")
    message(STATUS "SKIP GCC module-scan compatibility: requires GCC 14+, CMake 3.28+, and clang-tidy")
endif()

if(clang_tidy)
    foreach(failing OFF ON)
        set(build "${test_root}/native-lint-${failing}")
        file(COPY "${CMAKE_CURRENT_LIST_DIR}/fixtures/compiler_policy/"
            DESTINATION "${build}/source")
        set(command "${clang_tidy};--checks=-*,modernize-use-nullptr;--warnings-as-errors=*")
        file(WRITE "${build}/initial-cache.cmake"
            "set(CPP_LIBRARY_CXX_CLANG_TIDY [[${command}]] CACHE STRING \"\")\n")
        run("${CMAKE_COMMAND}" -C "${build}/initial-cache.cmake"
            -S "${build}/source" -B "${build}/build" -G Ninja
            "-DTOOLKIT_SOURCE=${toolkit_source}" -DCMAKE_CXX_STANDARD=20
            -DBUILD_TESTING=ON -DFIXTURE_DEVELOPMENT=ON "-DFIXTURE_TIDY_FAILURE=${failing}")
        execute_process(COMMAND "${CMAKE_COMMAND}" --build "${build}/build"
            RESULT_VARIABLE result OUTPUT_VARIABLE out ERROR_VARIABLE err)
        if(failing)
            if(result EQUAL 0 OR NOT "${out}${err}" MATCHES "modernize-use-nullptr")
                message(FATAL_ERROR "Real clang-tidy must reject the intentional diagnostic:\n${out}\n${err}")
            endif()
        elseif(NOT result EQUAL 0)
            message(FATAL_ERROR "Real clang-tidy rejected the clean fixture:\n${out}\n${err}")
        endif()
    endforeach()
    message(STATUS "PASS real clang-tidy: clean build and diagnostic-as-error failure")
else()
    message(STATUS "SKIP real clang-tidy: executable unavailable; deterministic command coverage ran")
endif()

message(STATUS "All compiler policy cases passed!")
