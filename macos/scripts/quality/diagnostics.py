#!/usr/bin/env python3
"""Count compiler diagnostics in Wortel's own Swift, per target, from xcodebuild logs.

    scripts/quality/diagnostics.py build.log [more.log ...] [--list]

A diagnostic is counted once per target, file, line and message, so a file
compiled into two targets (the CLI and the keeper share some) counts in each.
Package and Ghostty code is left out. "concurrency" is the share that is
about isolation and Sendable, the class strict checking exists for.
"""
import collections, re, sys

DIAG = re.compile(r"^(/\S+/macos/((Wortel|WortelCLI|WortelKeeper|WortelTests)/\S+\.swift)):(\d+):\d+: (warning|error): (.+)$")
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
            if m:
                seen.add((target, m[2], int(m[4]), m[5], m[6]))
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
