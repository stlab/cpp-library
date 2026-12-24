# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this repository is

`cpp-library` is **not a C++ library itself** — it's a CMake infrastructure template/toolkit that other C++ library repositories consume (via `CPMAddPackage`) to get a standardized build, test, install, docs, and CI setup. There is no C++ source to compile in this repo; the "code" is CMake script (`.cmake` files) plus template files that get copied/configured into consumer projects.

Two ways consumers use this repo:
1. **`setup.cmake`** — a standalone script (`cmake -P setup.cmake`) that scaffolds a brand-new library project (directory structure, `CMakeLists.txt`, template header, git init).
2. **`cpp-library.cmake`** — included by a consumer's `CMakeLists.txt` via CPM; provides the `cpp_library_setup(...)` function and friends that an existing/generated project calls to wire up its library target, tests, docs, install rules, and CI.

## Commands

Run cpp-library's tests through CMake scripts. Integration fixtures require a
C++ compiler and Ninja; documentation rendering also requires Doxygen:

```bash
cmake -P tests/install/CMakeLists.txt              # dependency mapping/merging unit tests
cmake -P tests/install/test_provider_merge.cmake   # dependency provider merge tests
cmake -P tests/install/test_nested_install.cmake   # install and installed-consumer round trips
cmake -P tests/setup/test_setup_version_resolution.cmake  # setup.cmake version-resolution integration test
cmake -P tests/setup/test_runtime_dlls.cmake     # custom target DLL deployment; requires compiler and Ninja
cmake -P tests/docs/test_docs.cmake              # docs extensions and rendering; requires Doxygen and Ninja
```

CI (`.github/workflows/ci.yml`) runs these scripts in its unit-test, Windows
package, and documentation jobs. There is no library build step for cpp-library
itself; integration scripts configure and build their own consumer fixtures.

CI also runs an `integration-tests` job that generates a throwaway consumer project, configures/builds/installs it against this repo via `CPMAddPackage(... SOURCE_DIR ...)`, then verifies `find_package()` works against the installed package — this is the best reference for the full round-trip a downstream project goes through.

To exercise cpp-library manually against a local consumer project without publishing a release:

```cmake
CPMAddPackage(
    NAME cpp-library
    SOURCE_DIR "${CMAKE_SOURCE_DIR}/../cpp-library"
)
```

or pin to a specific commit: `CPMAddPackage("gh:stlab/cpp-library#<commit-sha>")`.

## Client setup and migration

Use `CPMAddPackage()` and ordinary `target_link_libraries()` calls for source
builds. Let cpp-library generate `find_dependency()` calls for supported target
and package identities; use explicit mappings only when automatic identification
or tracking cannot provide the correct package requirement.

Installation remains supported, but requires dependencies to be installed
separately before configuring the client and resolved as installed packages.
The client owns their installation methodology and package-manager choice.
Missing packages are prerequisite failures, not a reason to enable dependency
installation, bundle dependency targets in the client's export, or add deferred
install-interface expressions or manual mappings to bypass export requirements.
Never install or bundle CPM-fetched dependency sources as part of the client.

When working on a client, coding agents should validate supported source builds
and tests. Do not add or run client-specific installation or consumption tests,
temporary-prefix round trips, dependency-install scripts, or
package-manager-specific setup. CMake is not a
package manager, and CPM source declarations do not establish the full
transitive installation requirements.

This restriction applies to clients, not cpp-library itself. Test cpp-library's
installation support, including installed-consumer behavior, with required
dependencies already installed or with controlled test fixtures.

## Architecture

### Module structure (`cmake/`)

- **`cpp-library.cmake`** (root) — entry point; defines `cpp_library_set_version()` and `cpp_library_enable_dependency_tracking()`, then includes the modules below. `cpp_library_enable_dependency_tracking()` must be called *before* `project()` — it registers `cpp-library-dependency-provider.cmake` via `CMAKE_PROJECT_TOP_LEVEL_INCLUDES` so CMake's dependency-provider hook (3.24+) is active for the `project()` call that follows.
- **`cpp-library-setup.cmake`** — the core `cpp_library_setup(...)` function (called from `cpp-library.cmake`, which is why the module split doesn't map 1:1 to files: some logic that requires `project()` to already have run — install, docs, CI templating — is deferred and included lazily inside `cpp_library_setup()` rather than at top-level `include()` time).
- **`cpp-library-install.cmake`** — install rules, package `Config.cmake`/`ConfigVersion.cmake` generation, and the `find_dependency()` derivation logic. Only `include()`d inside `cpp_library_setup()` (needs `project()` for `GNUInstallDirs`).
- **`cpp-library-dependency-provider.cmake`** — implements the CMake dependency-provider callback (`SET_DEPENDENCY_PROVIDER`) that intercepts every `find_package()`/`FetchContent_MakeAvailable()` call to record the exact package/version/components used, so `Config.cmake` can regenerate accurate `find_dependency()` calls at install time. State is stored in `GLOBAL` properties (`_CPP_LIBRARY_TRACKED_DEP_*`, `_CPP_LIBRARY_PKG_KEYS`, etc.) — there's no other persistence mechanism, so tests reset these properties between cases (see `tests/install/CMakeLists.txt`). CPM packages served from `CPM_SOURCE_CACHE` bypass `FetchContent_MakeAvailable()`, so the provider never sees them; the install module resolves CPM packages and their versions from CPM's own registry (`CPM_PACKAGES`, `CPM_PACKAGE_<name>_VERSION`) instead.
- **`cpp-library-docs.cmake`** — Doxygen + doxygen-awesome-css target (`docs`).
- **`cpp-library-ci.cmake`** — generates `.github/workflows/ci.yml` for the *consumer* project from `templates/.github/workflows/ci.yml.in`, substituting the package name.
- **`cpp-library-testing.cmake`** — public `cpp_library_copy_runtime_dlls()` helper and backward-compatibility `_cpp_library_setup_testing()` wrapper; test/example executable creation lives in `_cpp_library_setup_executables()` in `cpp-library.cmake`.

### Key control flow

1. Consumer calls `cpp_library_enable_dependency_tracking()` before `project()`.
2. Consumer calls `project(name)`, then `include(CTest)` at directory scope, then
   `cpp_library_setup(NAMESPACE ... HEADERS ... [SOURCES ...] [TESTS ...] [EXAMPLES ...])`.
   Do not add a routine `PROJECT_IS_TOP_LEVEL` guard around `include(CTest)`.
   When reviewing or migrating a client, remove that guard unless it has a concrete,
   documented project-specific justification. Keep initialization separate from
   test-target selection: use `BUILD_TESTING` and the toolkit's top-level development
   logic to control test builds. Other uses of `PROJECT_IS_TOP_LEVEL`, such as
   installation defaults, are unaffected.
3. `cpp_library_setup()`:
   - Derives `PACKAGE_NAME` (namespace-prefixed, e.g. `stlab-enum-ops`) and `CLEAN_NAME` (namespace stripped from `PROJECT_NAME`).
   - Sets project version from git tags (`_cpp_library_get_git_version`, overridable via `CPP_LIBRARY_VERSION_<PROJECT_NAME>` for the exact CMake project name). Legacy `CPP_LIBRARY_VERSION` applies only to the top-level project.
   - Creates the library target (`INTERFACE` if no `SOURCES`, else a compiled target respecting `BUILD_SHARED_LIBS`) with `FILE_SET headers`, aliased as `NAMESPACE::CLEAN_NAME`.
   - Calls `_cpp_library_setup_install()`, which is gated by `${NAMESPACE}_INSTALL` (default `PROJECT_IS_TOP_LEVEL`) and uses `cmake_language(DEFER)` to generate `Config.cmake` and register install-time dependency validation *after* all `target_link_libraries()` calls in the consumer's `CMakeLists.txt` have executed (deferred calls run LIFO — validation is registered first so it executes last, right before config files are written).
   - If `PROJECT_IS_TOP_LEVEL`: also copies static template files (`.clang-format`, `.gitignore`, `CMakePresets.json`, etc. — skipped if already present unless `CPP_LIBRARY_FORCE_INIT` is set), configures the CI workflow, downloads doctest, and wires up `TESTS`/`EXAMPLES`/`docs`. When consumed as a subproject (not top-level), it returns early after target creation — "lightweight consumer mode".
4. At install time, if any dependency was linked but is neither in CPM's registry nor recorded by the provider (e.g. brought in by `add_subdirectory()`, or by `find_package()` before `project()`), the install step fails with a detailed error (`_cpp_library_setup_install_validation`) rather than silently emitting a broken `Config.cmake`. During plain `configure`/`build` (no install), the same situation is only a warning ("Untracked dependencies").

### Naming conventions consumers must follow

- `project(component-name)` + `NAMESPACE org` → target `component-name`, alias `org::component-name`, package `org-component-name`, GitHub repo must be `org/org-component-name`.
- Special case: `project(org)` + `NAMESPACE org` → package/target collapse to just `org` (no duplication).
- Non-namespaced link targets (e.g. `opencv_core`) can't be resolved automatically and require `cpp_library_map_dependency(target "Package Version")`.

### `templates/`

Static files copied verbatim (or via `configure_file()` for `.in` files) into a *consumer* project the first time it configures, or when `CPP_LIBRARY_FORCE_INIT`/`init` preset is used to regenerate them. Not used by cpp-library's own build — these are outputs, not inputs.

### `tests/`

These `cmake -P` scripts include both mocked unit tests and integration tests
that configure, build, install, and consume controlled fixtures. The dependency
mapping unit tests use mocked `get_target_property()` and reset `GLOBAL`
properties between cases (see `run_test()` in `tests/install/CMakeLists.txt`).
For new dependency-mapping cases, follow `tests/install/README.md`:
`run_test()` → set up mock target/links → call the function → `verify_output()`.
