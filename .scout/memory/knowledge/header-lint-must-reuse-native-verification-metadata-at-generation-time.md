---
title: "Header lint must reuse native verification metadata at generation time"
entity_type: decision
confidence: 0.99
created: 2026-12-16T01:03:07Z
last_accessed: 2026-12-16T01:03:07Z
last_reinforced: 2026-12-16T01:03:07Z
access_count: 1
sources:
  - "cmake/cpp-library-compiler-policy.cmake:94-134"
  - "tests/setup/fixtures/compiler_policy/CMakeLists.txt:174-205"
tags: ["cmake", "clang-tidy", "header-verification", "compiler-policy"]
tier: knowledge
---

# Header lint must reuse native verification metadata at generation time

Public-header clang-tidy must reuse CMake's native `<owner>_verify_interface_header_sets` sources rather than copy header file sets into a proxy target. The proxy approach lost source metadata for generator-expression header paths; preserve conditional header selection, `LANGUAGE`, and `SKIP_LINTING` through native verification.

Native verification targets are created after configuration. `_cpp_library_setup_header_lint()` therefore evaluates their source list through generation-time generator expressions and `file(GENERATE)`, filters C++ `.cxx` wrappers, and runs the captured lint command from a custom command. Its incremental stamp depends on native verification objects and the generated source list. Do not replace this with configure-time target inspection.

`_cpp_library_enable_header_compile_commands()` is deferred: it enables the directory variable after existing targets are initialized, allowing native verification compile metadata without changing existing targets or the user's cache setting. Preserve that timing when refactoring compile-database export.

Sources: cmake/cpp-library-compiler-policy.cmake:94-134. Regression fixture for late-generated, conditional, C-language, and skipped headers: tests/setup/fixtures/compiler_policy/CMakeLists.txt:174-205. Validate with `cmake -P tests/setup/test_compiler_policy.cmake`.
