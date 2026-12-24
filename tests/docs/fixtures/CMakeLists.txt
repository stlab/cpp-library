cmake_minimum_required(VERSION 3.24)
project(docs-fixture LANGUAGES CXX)
include("${TOOLKIT_SOURCE}/cpp-library.cmake")
set(CPP_LIBRARY_VERSION 1.2.3)
set(FIXTURE_INSTALL OFF CACHE BOOL "")
set(BUILD_DOCS ON)

# Replace only the network theme download; exercise real configuration and Doxygen.
function(CPMAddPackage)
    file(MAKE_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/theme")
    foreach(stylesheet doxygen-awesome.css doxygen-awesome-sidebar-only.css)
        file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/theme/${stylesheet}" "")
    endforeach()
    set(doxygen-awesome-css_SOURCE_DIR "${CMAKE_CURRENT_BINARY_DIR}/theme" PARENT_SCOPE)
endfunction()

set(docs_args)
if(CASE STREQUAL "default" OR CASE STREQUAL "mathjax-lowercase-svg")
    list(APPEND docs_args DOCS_INPUTS "formulas.dox")
elseif(CASE STREQUAL "tutorials")
    list(APPEND docs_args DOCS_INPUTS "tutorials")
elseif(CASE STREQUAL "no-groups")
    file(WRITE "${CMAKE_CURRENT_SOURCE_DIR}/include/fixture/api.hpp"
        "/** @file\n * @brief An API without reference groups.\n */\n"
        "/** @brief Return the fixture value. */\n"
        "inline int value() { return 42; }\n")
elseif(CASE STREQUAL "path-overrides")
    list(APPEND docs_args DOCS_OPTIONS
        "FULL_PATH_NAMES = YES"
        "STRIP_FROM_PATH = \"${CMAKE_CURRENT_SOURCE_DIR}\"")
elseif(CASE STREQUAL "mathjax-disabled")
    list(APPEND docs_args DOCS_OPTIONS "USE_MATHJAX = NO")
elseif(CASE STREQUAL "mathjax-html-output")
    list(APPEND docs_args DOCS_INPUTS "formulas.dox"
        DOCS_OPTIONS "HTML_OUTPUT = mathjax-pages")
elseif(CASE STREQUAL "mathjax-html-extension")
    list(APPEND docs_args DOCS_INPUTS "formulas.dox"
        DOCS_OPTIONS
            "HTML_OUTPUT = mathjax-pages"
            "HTML_FILE_EXTENSION = .xhtml")
elseif(CASE STREQUAL "mathjax-unmatched-format")
    list(APPEND docs_args DOCS_OPTIONS "MATHJAX_FORMAT = chtml")
elseif(CASE STREQUAL "mathjax-lowercase-svg")
    list(APPEND docs_args DOCS_OPTIONS "MATHJAX_FORMAT = svg")
elseif(CASE STREQUAL "mathjax-lowercase-chtml")
    list(APPEND docs_args DOCS_INPUTS "formulas.dox"
        DOCS_OPTIONS
        "USE_MATHJAX = yes"
        "MATHJAX_FORMAT = chtml"
        "MATHJAX_RELPATH = https://cdn.jsdelivr.net/npm/mathjax@3.2.2/")
endif()
if(CASE STREQUAL "layout-brief")
    list(APPEND docs_args DOCS_OPTIONS "REPEAT_BRIEF = NO")
elseif(CASE STREQUAL "layout-review")
    list(APPEND docs_args DOCS_OPTIONS "WARN_LAYOUT_FILE = YES")
elseif(CASE STREQUAL "layout-review-all")
    list(APPEND docs_args DOCS_OPTIONS "WARN_LAYOUT_FILE = YES" "WARN_AS_ERROR = NO")
elseif(CASE STREQUAL "layout-override" OR CASE STREQUAL "invalid-layout")
    file(WRITE "${CMAKE_CURRENT_SOURCE_DIR}/custom layout.xml"
        "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
        "<doxygenlayout version=\"2.0\"><navindex>"
        "<tab type=\"mainpage\" visible=\"yes\"/>"
        "<tab type=\"topics\" visible=\"yes\" title=\"Custom reference\"/>"
        "</navindex></doxygenlayout>\n")
    if(CASE STREQUAL "invalid-layout")
        file(WRITE "${CMAKE_CURRENT_SOURCE_DIR}/custom layout.xml"
            "<doxygenlayout version=\"2.0\"><navindex>")
    endif()
    list(APPEND docs_args DOCS_OPTIONS
        "LAYOUT_FILE = \"${CMAKE_CURRENT_SOURCE_DIR}/custom layout.xml\"")
    if(CASE STREQUAL "invalid-layout")
        list(APPEND docs_args DOCS_OPTIONS "WARN_LAYOUT_FILE = YES")
    endif()
elseif(CASE STREQUAL "extended")
    list(APPEND docs_args
        DOCS_INPUTS "extra docs" "${CMAKE_CURRENT_SOURCE_DIR}/absolute docs/group.dox"
        DOCS_OPTIONS
            "PROJECT_BRIEF = \"Customized documentation\""
            "WARN_IF_UNDOCUMENTED = NO"
            [=[PREDEFINED = "FIXTURE_PATH=C:\\docs\\"]=]
            "EXCLUDE_SYMBOLS += fixture::extra"
        DOCS_EXCLUDE_SYMBOLS "fixture::hidden")
elseif(CASE STREQUAL "missing-input")
    list(APPEND docs_args DOCS_INPUTS "missing docs")
elseif(CASE STREQUAL "malformed-option")
    list(APPEND docs_args DOCS_OPTIONS "not a Doxygen assignment")
elseif(CASE STREQUAL "malformed-terminal-continuation-option")
    list(APPEND docs_args DOCS_OPTIONS [=[PREDEFINED = A= \]=])
elseif(CASE STREQUAL "malformed-continuation-option")
    list(APPEND docs_args DOCS_OPTIONS
        [=[PREDEFINED = A= \ ]=]
        "WARN_IF_UNDOCUMENTED = NO")
elseif(CASE STREQUAL "multiline-option")
    list(APPEND docs_args DOCS_OPTIONS "QUIET = YES\nGENERATE_XML = YES")
elseif(CASE STREQUAL "missing-input-value")
    list(APPEND docs_args DOCS_INPUTS)
elseif(CASE STREQUAL "missing-option-value")
    list(APPEND docs_args DOCS_OPTIONS)
elseif(CASE STREQUAL "custom")
    file(MAKE_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/docs")
    file(WRITE "${CMAKE_CURRENT_SOURCE_DIR}/docs/Doxyfile"
        "PROJECT_NAME = \"Legacy configuration\"\n"
        "INPUT = \"@INPUT_DIR@\"\n"
        "OUTPUT_DIRECTORY = \"@OUTPUT_DIR@\"\n"
        "GENERATE_LATEX = NO\nQUIET = YES\nWARN_AS_ERROR = YES\n")
    list(APPEND docs_args DOCS_INPUTS "extra docs"
        DOCS_OPTIONS "PROJECT_BRIEF = \"Customized documentation\"")
endif()

cpp_library_setup(
    DESCRIPTION "Documentation fixture"
    NAMESPACE fixture
    INSTALL_OPTION FIXTURE_INSTALL
    HEADERS api.hpp
    ${docs_args})
