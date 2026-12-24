cmake_minimum_required(VERSION 3.24)

if(NOT DEFINED HTML_DIR)
    message(FATAL_ERROR "cpp-library-mathjax: HTML_DIR is required")
endif()

set(_cpp_library_mathjax_url "https://cdn.jsdelivr.net/npm/mathjax@3.2.2")
set(_cpp_library_mathjax_integrity
    "sha384-KKWa9jJ1MZvssLeOoXG6FiOAZfAgmzsIIfw8BXwI9+kYm0lPCbC6yTQPBC00F1/L")
set(_cpp_library_mathjax_script "src=\"${_cpp_library_mathjax_url}/es5/tex-svg.js\"")
set(_cpp_library_mathjax_integrated_script
    "${_cpp_library_mathjax_script} integrity=\"${_cpp_library_mathjax_integrity}\" crossorigin=\"anonymous\"")

file(GLOB_RECURSE _cpp_library_html_files "${HTML_DIR}/*.html")
foreach(_cpp_library_html_file IN LISTS _cpp_library_html_files)
    file(READ "${_cpp_library_html_file}" _cpp_library_html)
    string(FIND "${_cpp_library_html}" "${_cpp_library_mathjax_script}" _cpp_library_script_position)
    if(NOT _cpp_library_script_position LESS 0)
        string(REPLACE
            "${_cpp_library_mathjax_script}"
            "${_cpp_library_mathjax_integrated_script}"
            _cpp_library_html
            "${_cpp_library_html}")
        file(WRITE "${_cpp_library_html_file}" "${_cpp_library_html}")
    endif()
endforeach()
