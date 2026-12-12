#!/usr/bin/env python3
"""Count compiler diagnostics in Wortel's own Swift, per target, from xcodebuild logs.

    scripts/quality/diagnostics.py build.log [more.log ...] [--list]

A diagnostic is counted once per target, file, line and message, so a file
compiled into two targets (the CLI and the keeper share some) counts in each.
Package and Ghostty code is left out. "concurrency" is the share that is
about isolation and Sendable, the class strict checking exists for.
"""
import collections, os, re, sys

MACOS = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OWN = ("Wortel/", "WortelCLI/", "WortelKeeper/", "WortelTests/")
DIAG = re.compile(r"^(/.+?\.swift):(\d+):\d+: (warning|error): (.+)$")


def relative(path):
    """`path` as macos/'s own file (`Wortel/Sessions/Session.swift`), or None
    for anything else: a package, Ghostty, another checkout."""
    rel = os.path.relpath(os.path.realpath(path), os.path.realpath(MACOS))
    return rel if rel.startswith(OWN) else None
TARGET = re.compile(r"\(in target '([^']+)' from project")
CONCURRENCY = re.compile(r"Sendable|actor|isolat|concurren|data race|@MainActor|sending|nonisolated|global variable|static property", re.I)

def parse(paths):
    seen = set()
    for path in paths:
        target = "?"
        for line in open(path, errors="replace"):
            m = TARGET.search(line)
            if m:
                target = m[1]; continue
            m = DIAG.match(line.rstrip("\n"))
            if m and (f := relative(m[1])):
                seen.add((target, f, int(m[2]), m[3], m[4]))
    return seen

def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    diags = parse(args)
    counts = collections.Counter()
    for t, f, l, kind, msg in diags:
        counts[(t, kind)] += 1
        if CONCURRENCY.search(msg): counts[(t, kind + "-concurrency")] += 1
    targets = sorted({t for t, *_ in diags})
    print("target | warnings | of which concurrency | errors")
    for t in targets:
        print(f"{t} | {counts[(t,'warning')]} | {counts[(t,'warning-concurrency')]} | {counts[(t,'error')]}")
    if "--list" in sys.argv:
        for d in sorted(diags): print(*d, sep=" | ")
    if "--files" in sys.argv:
        byfile = collections.Counter((t, f) for t, f, *_ in diags)
        for (t, f), n in byfile.most_common(25): print(n, t, f)

if __name__ == "__main__":
    main()
