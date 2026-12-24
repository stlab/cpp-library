# Test installation in your own workflow

If you maintain a library that needs installation testing, provide a separate
GitHub Actions workflow. Generated cpp-library CI tests source builds, not
installation. You do not need installation-specific dependency declarations
in your library's `CMakeLists.txt`.

This example is for maintainers who choose their own installation workflow.
Coding agents must not add or run client-specific installation or consumption
tests, temporary-prefix round trips, dependency-install scripts, or
package-manager-specific setup. This restriction does not apply to cpp-library's
own installation and installed-consumer tests, which verify toolkit behavior
using controlled fixtures and independently installed dependencies where needed.

## Before you begin

Declare dependencies after `cpp_library_setup()`. Generate your consumer
presets and CI with cpp-library, and use ordinary `target_link_libraries()`
calls for dependencies.

Identify the full transitive set of required dependencies, their versions, and
how to install them independently, using dependency documentation or a supported
package manager. CMake is not a package manager, and CPM source declarations
alone do not describe installation recipes or the complete dependency graph.
Dependencies must be available as installed packages before you configure your
library for installation.

## Add a workflow

The [cel-euclid installation workflow](examples/cel-euclid-install.yml) is a
project-specific illustration, not a generated or generally applicable recipe.
Before adapting it, verify the full dependency closure and installation procedures
for the versions you use. Do not assume that installing the direct dependencies
from their CPM source declarations also installs their dependencies.

The example runs on manual dispatch and performs these steps:

1. Check out the client and pinned dependency sources. Fetch tags for CEL
   packages so cpp-library discovers their release versions.
2. Build and install GLM 1.0.3 in its own build with `GLM_BUILD_INSTALL=ON`.
3. Build and install cel-runtime 1.1.2, then cel-parser 1.1.1, in separate builds.
4. Configure cel-euclid with its `install` preset and the installation prefix
   in `CMAKE_PREFIX_PATH`, then build and install it.
5. Run the existing cpp-library package-artifact check.

The GLM-specific setting belongs in GLM's installation command, not the
client's `CPMAddPackage()` declaration. The example names cel-runtime and
cel-parser as well as GLM, but their own requirements must also be checked.

Run the workflow from your repository's **Actions** tab. During configuration,
confirm that CPM reports local packages for the installed dependencies rather
than fetching them into the client's build. If it fetches one, check the
installed version and `CMAKE_PREFIX_PATH`.

`CPM_USE_LOCAL_PACKAGES=ON` prefers installed packages; it does not prohibit
source fallback. The workflow still fetches cpp-library itself through CPM.
Do not set `CPM_LOCAL_PACKAGES_ONLY` globally unless you also arrange for that
toolkit dependency to be satisfied.

## Check the result

The final step prints `Installed cel-euclid artifacts found` with the package
directory. A missing package artifact or an artifact absent from the install
manifest fails the check.

This verifies the root package's installation artifacts only. It does not
compile an installed consumer or guarantee that downstream dependency
resolution succeeds.
