# SPDX-License-Identifier: BSL-1.0
cmake_minimum_required(VERSION 3.24)
project(dependency LANGUAGES CXX)
set(CPP_LIBRARY_VERSION_dependency 1.0.0)
cpp_library_setup(
    DESCRIPTION "Fetched compiler-policy dependency"
    NAMESPACE dependency
    HEADERS dependency.hpp
    SOURCES dependency.cpp
    REQUIRES_CPP_VERSION 20
)
add_library(explicit_dependency STATIC src/dependency.cpp)
set_property(TARGET explicit_dependency PROPERTY CXX_CLANG_TIDY "${explicit_command}")
