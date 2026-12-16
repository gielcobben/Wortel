#!/bin/bash

set -euo pipefail

SOURCE_DIR="${1:?Usage: $0 <ghostty-source-dir>}"

# =============================================================================
# Wortel: libghostty keeps a copy of the environment of its own
# =============================================================================
#
# `global.init` keeps a slice of libc's `environ` array (after ensureLocale,
# `syncEnviron`), and `global.environ()`, `global.environMap()` and the I/O
# instance's spawns read that slice for the rest of the process's life. The
# array is libc's, not ours:
#
#   - An app launched from Finder or by an update has no LANG, so
#     ensureLocale sets it, and that first new variable makes libc copy
#     `environ` into a malloc'd array. That copy is the one kept.
#   - Any later new variable, set by anything in the process (a system
#     framework will do), grows that array with realloc. When the block
#     moves, the old one is freed, and the kept slice points into freed
#     memory. Measured with Apple's libc (2026-12-15): the tenth new
#     variable moved it in Wortel's environment; in a small one, the first.
#
# From then on `environMap()` copies whatever the freed block holds now. In
# Wortel 2026.51.1b6 (2026-12-15) that was an entry without '=', whose value
# slice ran backwards to a length near 2^64, so every map failed with
# OutOfMemory. Theme lookup builds that map, so every change of conditional
# state failed ("failed to apply conditional state to config"), and libghostty
# falls back to the config as loaded, which is the light theme: every terminal
# made or told dark from then on drew light, until the app was relaunched.
#
# So `syncEnviron` keeps a copy of the array and its strings, made once, in
# memory nobody else frees. Reading libc's array afresh on each call instead
# would race a setenv on another thread (Core ML's, during a compile) with no
# lock to take: libc's (`environ_lock_np`) is not in the SDK. A copy taken at
# init is what upstream means by the slice ("beyond initialization, favor
# Environ.Map"); nothing in Wortel sets a variable after ghostty_init that a
# shell should see. The copy is never freed: a slice of it may be held
# anywhere, and on macOS this runs once.
#
# Additive edits only, every one an exact anchor (Script/support/anchored_edit.py).
# =============================================================================

PYTHONPATH="$(cd "$(dirname "$0")/../../Script/support" && pwd)" python3 - "$SOURCE_DIR" <<'PY'
import sys

from anchored_edit import Source

source_dir = sys.argv[1]

global_zig = Source(source_dir, "src/global.zig")

global_zig.replace(
    """            const new_environ: std.process.Environ = .{ .block = .{ .slice = std.c.environ[0..env_len: {
                var len: usize = 0;
                while (std.c.environ[len]) |_| : (len += 1) {}
                break :env_len len;
            } :null] } };
""",
    """            const live: std.process.Environ = .{ .block = .{ .slice = std.c.environ[0..env_len: {
                var len: usize = 0;
                while (std.c.environ[len]) |_| : (len += 1) {}
                break :env_len len;
            } :null] } };
            // Wortel: a copy of our own, not a slice of libc's array, which a
            // later setenv anywhere in the process can move and free (patch
            // 0102). Never freed: slices of it may be held anywhere.
            const new_environ: std.process.Environ = .{
                .block = live.createPosixBlock(std.heap.c_allocator, .{}) catch live.block,
            };
""",
    marker="            // Wortel: a copy of our own, not a slice of libc's array, which a\n",
)

# Every reader goes through state.environ, which is now the copy. A new
# direct read of libc's array would bring the bug back: fail so it is looked at.
global_zig.expect_count("std.c.environ", 2)

global_zig.save()
PY
