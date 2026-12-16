# SPDX-License-Identifier: BSL-1.0
file(WRITE "${OUTPUT}" "#pragma once\n#ifndef FIXTURE_PUBLIC_REQUIREMENT\n#error Missing late public requirement\n#endif\n")
