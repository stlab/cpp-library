# SPDX-License-Identifier: BSL-1.0
#
# Unit tests for dependency mapping and merging
# These tests use cpp_library_map_dependency() for all dependencies since we're not
# running through the actual provider. In real usage, most dependencies work automatically.

# Test 1: System package (Threads) - no version required
run_test("System package without version")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED TRUE)
mock_target_links(test1_target "Threads::Threads")
_cpp_library_generate_dependencies(RESULT test1_target "mylib")
verify_output("${RESULT}" "find_dependency(Threads)" "Test 1")

# Test 2: Single external dependency with version (tracked)
run_test("External dependency with version")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED TRUE)
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Boost" "Boost 1.75.0")
mock_target_links(test2_target "Boost::filesystem")
_cpp_library_generate_dependencies(RESULT test2_target "mylib")
verify_output("${RESULT}" "find_dependency(Boost 1.75.0 COMPONENTS filesystem)" "Test 2")

run_test("CPM Boost ordinary linked components")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_TRACKED_DEP_Boost "")
set(CPM_PACKAGES Boost)
set(CPM_PACKAGE_Boost_VERSION "1.93.0")
set(BOOST_INCLUDE_LIBRARIES "system;date_time;unrelated")
mock_target_links(boost_mapping "Boost::system" "Boost::date_time" "Boost::system")
_cpp_library_generate_dependencies(RESULT boost_mapping "mylib")
verify_output("${RESULT}" "find_dependency(Boost 1.93.0 COMPONENTS system date_time)"
    "Ordinary Boost links infer components without broad package selection variables")

run_test("Boost pseudo and utility targets are not components")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_TRACKED_DEP_Boost "")
set(CPM_PACKAGES Boost)
set(CPM_PACKAGE_Boost_VERSION "1.93.0")
mock_target_links(boost_pseudo "Boost::headers" "Boost::boost" "Boost::disable_autolinking")
_cpp_library_generate_dependencies(RESULT boost_pseudo "mylib")
verify_output("${RESULT}" "find_dependency(Boost 1.93.0)"
    "Boost umbrella and utility targets do not become components")

run_test("Non-Boost component metadata confirms target suffix")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_TRACKED_DEP_Qt6 "")
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Qt6" "Qt6 6.5.0 CONFIG COMPONENTS Core")
set(Qt6_Widgets_FOUND TRUE)
mock_target_links(qt_mapping "Qt6::Core" "Qt6::Widgets")
_cpp_library_generate_dependencies(RESULT qt_mapping "mylib")
verify_output("${RESULT}" "find_dependency(Qt6 6.5.0 COMPONENTS Core Widgets CONFIG)"
    "Non-Boost package components merge only when its metadata confirms them")
unset(Qt6_Widgets_FOUND)

# Test 3: Internal cpp-library dependency (tracked)
run_test("Internal cpp-library dependency")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED TRUE)
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_stlab-enum-ops" "stlab-enum-ops 1.0.0")
mock_target_links(test3_target "stlab::enum-ops")
_cpp_library_generate_dependencies(RESULT test3_target "stlab")
verify_output("${RESULT}" "find_dependency(stlab-enum-ops 1.0.0)" "Test 3")

# Test 4: Multiple Qt components - should merge
run_test("Multiple Qt components merging")
cpp_library_map_dependency("Qt6::Core" "Qt6 6.5.0 COMPONENTS Core")
cpp_library_map_dependency("Qt6::Widgets" "Qt6 6.5.0 COMPONENTS Widgets")
cpp_library_map_dependency("Qt6::Network" "Qt6 6.5.0 COMPONENTS Network")
mock_target_links(test4_target "Qt6::Core" "Qt6::Widgets" "Qt6::Network")
_cpp_library_generate_dependencies(RESULT test4_target "mylib")
verify_output("${RESULT}" "find_dependency(Qt6 6.5.0 COMPONENTS Core Widgets Network)" "Test 4")

# Test 5: Multiple dependencies with different packages
run_test("Multiple different packages")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED TRUE)
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_stlab-enum-ops" "stlab-enum-ops 1.0.0")
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_stlab-copy-on-write" "stlab-copy-on-write 2.1.0")
mock_target_links(test5_target "stlab::enum-ops" "stlab::copy-on-write" "Threads::Threads")
_cpp_library_generate_dependencies(RESULT test5_target "stlab")
set(EXPECTED "find_dependency(stlab-enum-ops 1.0.0)\nfind_dependency(stlab-copy-on-write 2.1.0)\nfind_dependency(Threads)")
verify_output("${RESULT}" "${EXPECTED}" "Test 5")

# Test 6: Custom mapping with non-namespaced target
run_test("Non-namespaced target with custom mapping")
cpp_library_map_dependency("opencv_core" "OpenCV 4.5.0")
mock_target_links(test6_target "opencv_core")
_cpp_library_generate_dependencies(RESULT test6_target "mylib")
verify_output("${RESULT}" "find_dependency(OpenCV 4.5.0)" "Test 6")

# Test 7: Duplicate components should be deduplicated
run_test("Duplicate components deduplication")
cpp_library_map_dependency("Qt6::Core" "Qt6 6.5.0 COMPONENTS Core")
# Intentionally add Core twice
mock_target_links(test7_target "Qt6::Core" "Qt6::Core")
_cpp_library_generate_dependencies(RESULT test7_target "mylib")
verify_output("${RESULT}" "find_dependency(Qt6 6.5.0 COMPONENTS Core)" "Test 7")

# Test 8: Multiple Qt components with different versions (should NOT merge)
run_test("Different versions should not merge")
cpp_library_map_dependency("Qt6::Core" "Qt6 6.5.0 COMPONENTS Core")
cpp_library_map_dependency("Qt5::Widgets" "Qt5 5.15.0 COMPONENTS Widgets")
mock_target_links(test8_target "Qt6::Core" "Qt5::Widgets")
_cpp_library_generate_dependencies(RESULT test8_target "mylib")
set(EXPECTED "find_dependency(Qt6 6.5.0 COMPONENTS Core)\nfind_dependency(Qt5 5.15.0 COMPONENTS Widgets)")
verify_output("${RESULT}" "${EXPECTED}" "Test 8")

# Test 9: Component merging with additional args
run_test("Components with additional arguments")
cpp_library_map_dependency("Qt6::Core" "Qt6 6.5.0 COMPONENTS Core CONFIG")
cpp_library_map_dependency("Qt6::Widgets" "Qt6 6.5.0 COMPONENTS Widgets CONFIG")
mock_target_links(test9_target "Qt6::Core" "Qt6::Widgets")
_cpp_library_generate_dependencies(RESULT test9_target "mylib")
verify_output("${RESULT}" "find_dependency(Qt6 6.5.0 COMPONENTS Core Widgets CONFIG)" "Test 9")

# Test 10: Mixed components and non-component targets
run_test("Mixed Qt components and system packages")
cpp_library_map_dependency("Qt6::Core" "Qt6 6.5.0 COMPONENTS Core")
cpp_library_map_dependency("Qt6::Widgets" "Qt6 6.5.0 COMPONENTS Widgets")
mock_target_links(test10_target "Qt6::Core" "Qt6::Widgets" "Threads::Threads")
_cpp_library_generate_dependencies(RESULT test10_target "mylib")
set(EXPECTED "find_dependency(Qt6 6.5.0 COMPONENTS Core Widgets)\nfind_dependency(Threads)")
verify_output("${RESULT}" "${EXPECTED}" "Test 10")

# Test 11: Namespace matching (namespace::namespace)
run_test("Namespace equals component")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED TRUE)
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_mylib" "mylib 1.5.0")
mock_target_links(test11_target "mylib::mylib")
_cpp_library_generate_dependencies(RESULT test11_target "mylib")
verify_output("${RESULT}" "find_dependency(mylib 1.5.0)" "Test 11")

# Test 12: OpenMP system package
run_test("OpenMP system package")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED TRUE)
mock_target_links(test12_target "OpenMP::OpenMP_CXX")
_cpp_library_generate_dependencies(RESULT test12_target "mylib")
verify_output("${RESULT}" "find_dependency(OpenMP)" "Test 12")

# Test 13: Empty INTERFACE_LINK_LIBRARIES
run_test("Empty link libraries")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED TRUE)
mock_target_links(test13_target)
_cpp_library_generate_dependencies(RESULT test13_target "mylib")
verify_output("${RESULT}" "" "Test 13")

# Test 14: Build-only links must not become installed package requirements
run_test("Generator expressions skipped")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED TRUE)
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_BuildOnly" "BuildOnly 1.0 CONFIG")
cpp_library_map_dependency("MappedBuildOnly::dep" "MappedBuildOnly 2.0 CONFIG")
mock_target_links(test14_target "Threads::Threads" "$<BUILD_INTERFACE:some_local_target>"
    "$<BUILD_INTERFACE:BuildOnly::dep>" "$<BUILD_INTERFACE:MappedBuildOnly::dep>"
    "$<INSTALL_INTERFACE:$<1:BuildOnly::dep>>")
_cpp_library_generate_dependencies(RESULT test14_target "mylib")
verify_output("${RESULT}" "find_dependency(Threads)" "Build-only dependencies are not installed requirements")

# Test 15: Multiple Boost components (same package, different components)
run_test("Boost with multiple components")
cpp_library_map_dependency("Boost::filesystem" "Boost 1.75.0 COMPONENTS filesystem")
cpp_library_map_dependency("Boost::system" "Boost 1.75.0 COMPONENTS system")
cpp_library_map_dependency("Boost::thread" "Boost 1.75.0 COMPONENTS thread")
mock_target_links(test15_target "Boost::filesystem" "Boost::system" "Boost::thread")
_cpp_library_generate_dependencies(RESULT test15_target "mylib")
verify_output("${RESULT}" "find_dependency(Boost 1.75.0 COMPONENTS filesystem system thread)" "Test 15")

# Test 16: Custom mapping overrides tracked dependency
run_test("Custom mapping override")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED TRUE)
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_stlab-enum-ops" "stlab-enum-ops 2.0.0")
# Manual mapping should override the tracked dependency
cpp_library_map_dependency("stlab::enum-ops" "stlab-enum-ops 1.5.0")
mock_target_links(test16_target "stlab::enum-ops")
_cpp_library_generate_dependencies(RESULT test16_target "stlab")
verify_output("${RESULT}" "find_dependency(stlab-enum-ops 1.5.0)" "Test 16")

# Test 17: ZLIB system package
run_test("ZLIB system package")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED TRUE)
mock_target_links(test17_target "ZLIB::ZLIB")
_cpp_library_generate_dependencies(RESULT test17_target "mylib")
verify_output("${RESULT}" "find_dependency(ZLIB)" "Test 17")

# Test 18: Complex real-world scenario
run_test("Complex real-world scenario")
set_property(GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED TRUE)
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_stlab-enum-ops" "stlab-enum-ops 1.0.0")
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Qt6" "Qt6 6.5.0 COMPONENTS Core Widgets")
# Non-namespaced opencv_core still needs manual mapping
cpp_library_map_dependency("opencv_core" "OpenCV 4.5.0")
mock_target_links(test18_target "stlab::enum-ops" "Qt6::Core" "Qt6::Widgets" "opencv_core" "Threads::Threads" "OpenMP::OpenMP_CXX")
_cpp_library_generate_dependencies(RESULT test18_target "stlab")
set(EXPECTED "find_dependency(stlab-enum-ops 1.0.0)\nfind_dependency(Qt6 6.5.0 COMPONENTS Core Widgets)\nfind_dependency(OpenCV 4.5.0)\nfind_dependency(Threads)\nfind_dependency(OpenMP)")
verify_output("${RESULT}" "${EXPECTED}" "Test 18")

run_test("Exact install expression mapping overrides target tracking")
set(install_link "$<INSTALL_INTERFACE:$<1:Fake::dep>>")
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_TRACKED_DEP_Fake" "Fake 9.0 CONFIG")
cpp_library_map_dependency("Fake::dep" "Fake 8.0 CONFIG")
cpp_library_map_dependency("${install_link}" "Fake 1.0 COMPONENTS Core CONFIG")
mock_target_links(expression_target "$<BUILD_INTERFACE:Fake::dep>" "${install_link}")
_cpp_library_generate_dependencies(RESULT expression_target "mylib" UNVERIFIED)
verify_output("${RESULT}" "find_dependency(Fake 1.0 COMPONENTS Core CONFIG)"
    "Exact expression mapping supplies installed metadata")
verify_output("${UNVERIFIED}" "" "Explicit expression mapping is verified")

run_test("Conditional expression mappings retain all installed requirements")
set(config_link "$<INSTALL_INTERFACE:$<$<CONFIG:Debug>:Fake::core>>")
set(property_link "$<INSTALL_INTERFACE:$<$<BOOL:$<TARGET_PROPERTY:USE_WIDGETS>>:Fake::widgets>>")
cpp_library_map_dependency("${config_link}" "Fake 1.0 COMPONENTS Core CONFIG")
cpp_library_map_dependency("${property_link}" "Fake 1.0 COMPONENTS Widgets CONFIG")
cpp_library_map_dependency("$<INSTALL_INTERFACE:$<1:Unused::dep>>" "Unused 2.0 CONFIG")
mock_target_links(conditional_target "${config_link}" "${property_link}" "${config_link}")
_cpp_library_generate_dependencies(RESULT conditional_target "mylib")
verify_output("${RESULT}" "find_dependency(Fake 1.0 COMPONENTS Core Widgets CONFIG)"
    "Conditional requirements merge without evaluating producer conditions or unused mappings")

run_test("Build-only target mappings do not register installed requirements")
cpp_library_map_dependency("Fake::dep" "Fake 1.0 CONFIG")
cpp_library_map_dependency("$<INSTALL_INTERFACE:$<1:Fake::dep>>" "Fake 1.0 CONFIG")
mock_target_links(build_only_target "$<BUILD_INTERFACE:Fake::dep>")
_cpp_library_generate_dependencies(RESULT build_only_target "mylib")
verify_output("${RESULT}" "" "Only linked exact expressions contribute metadata")

set_property(GLOBAL PROPERTY _CPP_LIBRARY_PKG_KEYS "ResetProbe<|>1.0<|>" "OtherProbe<|>2.0<|>")
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_PKG_COMPONENTS_ResetProbe<|>1.0<|>" Core)
set_property(GLOBAL PROPERTY "_CPP_LIBRARY_PKG_COMPONENTS_OtherProbe<|>2.0<|>" Network)
get_property(previous_package_keys GLOBAL PROPERTY _CPP_LIBRARY_PKG_KEYS)

run_test("Component state does not survive the next case")
foreach(key IN LISTS previous_package_keys)
    get_property(remaining_components GLOBAL PROPERTY "_CPP_LIBRARY_PKG_COMPONENTS_${key}")
    verify_output("${remaining_components}" "" "Previous package components were cleared")
endforeach()
get_property(provider_installed GLOBAL PROPERTY _CPP_LIBRARY_PROVIDER_INSTALLED)
verify_output("${provider_installed}" "TRUE" "Provider fixture remains installed")
cpp_library_map_dependency("ResetProbe::Widgets" "ResetProbe 1.0 COMPONENTS Widgets")
mock_target_links(reset_probe "ResetProbe::Widgets")
_cpp_library_generate_dependencies(RESULT reset_probe "mylib")
verify_output("${RESULT}" "find_dependency(ResetProbe 1.0 COMPONENTS Widgets)" "Next case has only its own components")

