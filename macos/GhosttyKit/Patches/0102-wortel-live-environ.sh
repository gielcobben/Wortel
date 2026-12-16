#!/bin/bash

set -euo pipefail

SOURCE_DIR="${1:?Usage: $0 <ghostty-source-dir>}"

# =============================================================================
# Wortel: the environment is read as it is now, not as it was at init
# =============================================================================
#
# `global.init` keeps a slice of libc's `environ` array (after ensureLocale,
# `syncEnviron`), and `global.environ()` / `global.environMap()` read that
# slice for the rest of the process's life. The array is libc's, not ours:
#
#   - An app launched from Finder or by an update has no LANG, so
#     ensureLocale sets it, and that first new variable makes libc copy
#     `environ` into a malloc'd array. That copy is the one kept.
#   - Any later new variable, set by anything in the process (a system
#     framework will do), grows that array with realloc. When the block
#     moves, the old one is freed, and the kept slice points into freed
#     memory. Measured with Apple's libc (2026-12-15): the tenth new
#     variable moved it.
#
# From then on `environMap()` copies whatever the freed block holds now. In
# Wortel 2026.51.1b6 (2026-12-15) that was an entry without '=', whose value
# slice ran backwards to a length near 2^64, so every map failed with
# OutOfMemory. Theme lookup builds that map, so every change of conditional
# state failed ("failed to apply conditional state to config"), and libghostty
# falls back to the config as loaded, which is the light theme: every terminal
# made or told dark from then on drew light, until the app was relaunched.
#
# So on a libc target these two read `environ` afresh each time. It costs a
# walk of the array, at the moments a map was built anyway (theme and config
# file lookup, a new surface).
#
# Additive edits only, every one an exact anchor (Script/support/anchored_edit.py).
# =============================================================================

PYTHONPATH="$(cd "$(dirname "$0")/../../Script/support" && pwd)" python3 - "$SOURCE_DIR" <<'PY'
import sys

from anchored_edit import Source

source_dir = sys.argv[1]

global_zig = Source(source_dir, "src/global.zig")

global_zig.replace(
    """pub fn environ() std.process.Environ {
    if (builtin.is_test) return std.testing.environ;

    return state.?.environ;
}
""",
    """pub fn environ() std.process.Environ {
    if (builtin.is_test) return std.testing.environ;

    // Wortel: libc's array as it is now. The one kept at init can be freed
    // under us by a later setenv (patch 0102).
    if (liveEnviron()) |live| return live;
    return state.?.environ;
}

/// Wortel: the process environment as libc holds it at this moment, on
/// targets where libc owns it. Null where the kept one is all there is.
fn liveEnviron() ?std.process.Environ {
    switch (builtin.target.os.tag) {
        .windows => return null,
        else => {
            if (comptime !builtin.link_libc) return null;
            const len: usize = len: {
                var n: usize = 0;
                while (std.c.environ[n]) |_| : (n += 1) {}
                break :len n;
            };
            return .{ .block = .{ .slice = std.c.environ[0..len :null] } };
        },
    }
}
""",
    marker="fn liveEnviron() ?std.process.Environ {\n",
)

global_zig.replace(
    """    return state.?.environ.createMap(state.?.alloc);
""",
    """    return environ().createMap(state.?.alloc);
""",
)

global_zig.save()
PY
