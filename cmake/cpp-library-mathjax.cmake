cmake_minimum_required(VERSION 3.24)

if(NOT DEFINED DOXYFILE)
    message(FATAL_ERROR "cpp-library-mathjax: DOXYFILE is required")
endif()
if(NOT DEFINED BINARY_DIR)
    message(FATAL_ERROR "cpp-library-mathjax: BINARY_DIR is required")
endif()
if(NOT EXISTS "${DOXYFILE}")
    message(FATAL_ERROR "cpp-library-mathjax: Doxyfile does not exist: ${DOXYFILE}")
endif()

function(_cpp_library_last_doxygen_assignment input_file tag output_variable)
    file(READ "${input_file}" doxyfile_contents)
    string(REGEX MATCHALL "(^|\r?\n)[ \t]*${tag}[ \t]*=[^\r\n]*"
        assignments "${doxyfile_contents}")
    if(assignments)
        list(GET assignments -1 assignment)
        string(REGEX REPLACE "^[ \t\r\n]*${tag}[ \t]*=[ \t]*" "" value "${assignment}")
        string(STRIP "${value}" value)
        string(REGEX REPLACE "^\"|\"$" "" value "${value}")
        set("${output_variable}" "${value}" PARENT_SCOPE)
    endif()
endfunction()

_cpp_library_last_doxygen_assignment("${DOXYFILE}" "OUTPUT_DIRECTORY" output_directory)
_cpp_library_last_doxygen_assignment("${DOXYFILE}" "HTML_OUTPUT" html_output)
_cpp_library_last_doxygen_assignment("${DOXYFILE}" "HTML_FILE_EXTENSION" html_extension)
_cpp_library_last_doxygen_assignment("${DOXYFILE}" "USE_MATHJAX" use_mathjax)
_cpp_library_last_doxygen_assignment("${DOXYFILE}" "MATHJAX_RELPATH" mathjax_relpath)
_cpp_library_last_doxygen_assignment("${DOXYFILE}" "MATHJAX_FORMAT" mathjax_format)
if(NOT DEFINED output_directory)
    set(output_directory "${BINARY_DIR}")
endif()
if(NOT DEFINED html_output)
    set(html_output "html")
endif()
if(NOT DEFINED html_extension)
    set(html_extension ".html")
endif()
if(IS_ABSOLUTE "${output_directory}")
    set(output_directory_absolute "${output_directory}")
else()
    get_filename_component(output_directory_absolute
        "${output_directory}" ABSOLUTE BASE_DIR "${BINARY_DIR}")
endif()
if(IS_ABSOLUTE "${html_output}")
    set(html_directory "${html_output}")
else()
    get_filename_component(html_directory
        "${html_output}" ABSOLUTE BASE_DIR "${output_directory_absolute}")
endif()

set(_cpp_library_mathjax_url "https://cdn.jsdelivr.net/npm/mathjax@3.2.2")
set(_cpp_library_mathjax_integrity
    "sha384-KKWa9jJ1MZvssLeOoXG6FiOAZfAgmzsIIfw8BXwI9+kYm0lPCbC6yTQPBC00F1/L")
set(_cpp_library_mathjax_script "src=\"${_cpp_library_mathjax_url}/es5/tex-svg.js\"")
set(_cpp_library_mathjax_integrated_script
    "${_cpp_library_mathjax_script} integrity=\"${_cpp_library_mathjax_integrity}\" crossorigin=\"anonymous\"")

string(TOUPPER "${use_mathjax}" _cpp_library_use_mathjax_upper)
string(TOUPPER "${mathjax_format}" _cpp_library_mathjax_format_upper)
string(REGEX REPLACE "/+$" "" mathjax_relpath "${mathjax_relpath}")

set(_cpp_library_mathjax_pinned false)
if(_cpp_library_use_mathjax_upper MATCHES "^(YES|TRUE|1)$"
    AND mathjax_relpath STREQUAL "${_cpp_library_mathjax_url}")
    set(_cpp_library_mathjax_pinned true)
endif()
if(_cpp_library_mathjax_pinned
    AND NOT _cpp_library_mathjax_format_upper STREQUAL "SVG")
    message(FATAL_ERROR
        "cpp-library-mathjax: pinned jsDelivr entry script is not SVG; "
        "SRI is defined for the pinned SVG script only")
endif()

file(GLOB_RECURSE _cpp_library_html_files
    "${html_directory}/*${html_extension}")
set(_cpp_library_patched_file_count 0)
foreach(_cpp_library_html_file IN LISTS _cpp_library_html_files)
    file(READ "${_cpp_library_html_file}" _cpp_library_html)
    string(FIND "${_cpp_library_html}" "${_cpp_library_mathjax_script}" _cpp_library_script_position)
    string(FIND "${_cpp_library_html}" "${_cpp_library_mathjax_integrated_script}" _cpp_library_integrated_position)
    if(NOT _cpp_library_integrated_position LESS 0)
        math(EXPR _cpp_library_patched_file_count
            "${_cpp_library_patched_file_count} + 1")
    elseif(NOT _cpp_library_script_position LESS 0)
        string(REPLACE
            "${_cpp_library_mathjax_script}"
            "${_cpp_library_mathjax_integrated_script}"
            _cpp_library_html
            "${_cpp_library_html}")
        file(WRITE "${_cpp_library_html_file}" "${_cpp_library_html}")
        math(EXPR _cpp_library_patched_file_count
            "${_cpp_library_patched_file_count} + 1")
    endif()
endforeach()
if(_cpp_library_mathjax_pinned
    AND _cpp_library_patched_file_count EQUAL 0)
    message(FATAL_ERROR
        "cpp-library-mathjax: pinned jsDelivr entry script was not found in generated HTML")
endif()
