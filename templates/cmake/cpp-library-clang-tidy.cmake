# SPDX-License-Identifier: BSL-1.0
if(NOT CMAKE_HOST_WIN32)
    return()
endif()

# The caller's toolchain has already loaded, but no language has been enabled yet.
if(CMAKE_TOOLCHAIN_FILE)
    if(CPP_LIBRARY_LLVM_ROOT)
        message(FATAL_ERROR
            "cpp-library: CPP_LIBRARY_LLVM_ROOT cannot be combined with a custom CMAKE_TOOLCHAIN_FILE.")
    endif()
    if(CPP_LIBRARY_CXX_CLANG_TIDY)
        list(GET CPP_LIBRARY_CXX_CLANG_TIDY 0 _cpp_library_lint_analyzer)
        if(NOT IS_ABSOLUTE "${_cpp_library_lint_analyzer}")
            message(FATAL_ERROR
                "cpp-library: A custom Windows toolchain must select an absolute analyzer "
                "in CPP_LIBRARY_CXX_CLANG_TIDY or set it to an empty string to disable lint.")
        endif()
        unset(_cpp_library_lint_analyzer)
    endif()
    return()
endif()

set(CPP_LIBRARY_LLVM_ROOT "" CACHE PATH "Root of the standalone Windows LLVM installation for linting")
if(CPP_LIBRARY_LLVM_ROOT)
    set(llvm_root "${CPP_LIBRARY_LLVM_ROOT}")
elseif(NOT "$ENV{VCINSTALLDIR}" STREQUAL "")
    set(llvm_root "$ENV{VCINSTALLDIR}/Tools/Llvm/x64")
elseif(NOT "$ENV{VSINSTALLDIR}" STREQUAL "")
    set(llvm_root "$ENV{VSINSTALLDIR}/VC/Tools/Llvm/x64")
else()
    message(FATAL_ERROR
        "cpp-library: The Windows clang-tidy preset requires an x64 Visual Studio developer "
        "environment with the C++ Clang tools installed. Set CPP_LIBRARY_LLVM_ROOT to use "
        "a standalone LLVM installation with that developer environment.")
endif()

file(TO_CMAKE_PATH "${llvm_root}" llvm_root)
cmake_path(ABSOLUTE_PATH llvm_root NORMALIZE)
cmake_path(APPEND llvm_root "bin/clang-cl.exe" OUTPUT_VARIABLE clang_cl)
cmake_path(APPEND llvm_root "bin/clang-tidy.exe" OUTPUT_VARIABLE clang_tidy)
if(NOT EXISTS "${clang_cl}" OR NOT EXISTS "${clang_tidy}")
    message(FATAL_ERROR
        "cpp-library: '${llvm_root}' must provide both bin/clang-cl.exe and bin/clang-tidy.exe. "
        "Install the Visual Studio C++ Clang tools or set CPP_LIBRARY_LLVM_ROOT to a complete LLVM installation.")
endif()

# A dependency can enable C after the top-level project enables C++.
set(CMAKE_C_COMPILER "${clang_cl}")
set(CMAKE_CXX_COMPILER "${clang_cl}")

# Keep caller options, but bind the preset's bare analyzer name to the selected LLVM.
if(CPP_LIBRARY_CXX_CLANG_TIDY MATCHES "^clang-tidy([.]exe)?(;|$)")
    list(REMOVE_AT CPP_LIBRARY_CXX_CLANG_TIDY 0)
    list(PREPEND CPP_LIBRARY_CXX_CLANG_TIDY "${clang_tidy}")
endif()

unset(llvm_root)
unset(clang_cl)
unset(clang_tidy)
