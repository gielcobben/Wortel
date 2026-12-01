#!/usr/bin/env python3
"""Hold the code's measured faults to a checked-in baseline: lower, never higher.

    scripts/quality/ratchet.py app.log tests.log --index-store <DerivedData>/Index.noindex/DataStore
    scripts/quality/ratchet.py --lower …     the same, then write every count that fell

check.sh runs the first; `RATCHET_LOWER=1 ../scripts/check.sh macos` runs
the second, with the logs and the index store it just made.

Run from macos/, after a build whose xcodebuild output went to the logs.
Called by ../scripts/check.sh. The baseline is quality-baseline.json, and
docs/quality.md says where each number came from.

What is held:

- swiftlint: findings per rule, for the bug rules in .swiftlint.yml only.
- warnings: compiler warnings in Wortel's own Swift, per target and file.
  Per file because an incremental build prints the warnings of the files it
  compiled and none of the others: a file it compiled has all of its
  warnings in the log, a file it skipped has none, so neither can pass for
  the other. A count that fell is only written by --lower when the file was
  compiled. Another compiler warns about other things, so these counts are
  compared only under the Xcode major version that made them ("xcode" in the
  baseline); under another one they are printed and not held.
- runtime: tests per test class during which the system reported a problem
  as a test warning (Auto Layout's "Conflicting constraints detected", for
  one). From the test log; held under the same Xcode rule as warnings.
- periphery: unused declarations in Wortel's own code, from the index store
  the app build left (--index-store), with the options in PERIPHERY_ARGS.
  Those retain what Periphery cannot see used: Objective-C entry points
  (menu actions, selectors), stored properties that only keep something
  alive, Codable fields, previews.

A count may go up only by editing quality-baseline.json by hand, which a
reviewer then sees in the diff.
"""
import argparse, collections, json, os, re, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
MACOS = os.path.dirname(os.path.dirname(HERE))
BASELINE = os.path.join(MACOS, "quality-baseline.json")
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
from diagnostics import parse, relative  # noqa: E402

# A SwiftCompile line lists its files with each space escaped as `\ `.
COMPILE_FILES = re.compile(r"(/(?:\\ |[^ ])+?\.swift)(?= |$)")
TARGET = re.compile(r"\(in target '([^']+)' from project")


def compiled_files(paths):
    """(target, file) for every Swift file a log shows being compiled."""
    out = set()
    for path in paths:
        for line in open(path, errors="replace"):
            if not line.startswith("SwiftCompile "):
                continue
            t = TARGET.search(line)
            if not t:
                continue
            for m in COMPILE_FILES.finditer(line):
                f = relative(m[1].replace("\\ ", " "))
                if f: out.add((t[1], f))
    return out


def warnings(paths):
    counts = collections.Counter()
    for t, f, _line, kind, _msg in parse(paths):
        if kind == "warning":
            counts[f"{t}|{f}"] += 1
    return counts


RUNTIME = re.compile(r"^/.+?:\d+: warning: -\[WortelTests\.(\w+) (\w+)\] : ")


def runtime(paths):
    tests = set()
    for path in paths:
        for line in open(path, errors="replace"):
            m = RUNTIME.match(line)
            if m: tests.add((m[1], m[2]))
    return collections.Counter(cls for cls, _ in tests)


def swiftlint():
    """Findings per rule, or None when SwiftLint isn't installed. A run that
    failed is an error, never an empty list: that would read as every
    finding fixed, and --lower would write it down."""
    try:
        r = subprocess.run(["swiftlint", "lint", "--quiet", "--reporter", "json"],
                           cwd=MACOS, capture_output=True, text=True)
    except FileNotFoundError:
        return None
    # 2 is SwiftLint's exit for findings of error severity (force_try, force_cast).
    try:
        found = json.loads(r.stdout) if r.returncode in (0, 2) else None
    except json.JSONDecodeError:
        found = None
    if not isinstance(found, list):
        raise SystemExit(f"✗ swiftlint failed (exit {r.returncode}):\n{r.stderr[-2000:]}")
    return collections.Counter(d["rule_id"] for d in found)


PERIPHERY_ARGS = [
    "--project", "Wortel.xcodeproj", "--schemes", "Wortel", "WortelTests",
    "--retain-objc-accessible", "--retain-assign-only-properties",
    "--retain-codable-properties", "--retain-swift-ui-previews",
    "--disable-update-check", "--report-include", "Wortel/**", "WortelCLI/**", "WortelKeeper/**",
    "--format", "json", "--quiet",
]


def periphery(index_store):
    """Unused declarations per file, or None when Periphery isn't installed."""
    try:
        r = subprocess.run(["periphery", "scan", *PERIPHERY_ARGS, "--index-store-path", index_store],
                           cwd=MACOS, capture_output=True, text=True)
    except FileNotFoundError:
        return None
    if r.returncode != 0:
        raise SystemExit(f"✗ periphery failed:\n{r.stderr[-2000:]}")
    found = json.loads(r.stdout or "[]")
    return collections.Counter(relative(d["location"].rsplit(":", 2)[0]) or d["location"] for d in found)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("logs", nargs="*")
    ap.add_argument("--lower", action="store_true")
    ap.add_argument("--index-store")
    a = ap.parse_args()

    base = json.load(open(BASELINE))
    worse, better = [], []

    lint = swiftlint()
    if lint is None:
        if os.environ.get("CI"):
            print("✗ swiftlint not found", file=sys.stderr); return 1
        print("  (swiftlint not installed, its counts not checked: brew install swiftlint)")
    else:
        for rule in sorted(set(lint) | set(base["swiftlint"])):
            now, was = lint.get(rule, 0), base["swiftlint"].get(rule, 0)
            if now > was: worse.append(f"swiftlint {rule}: {was} → {now}")
            elif now < was: better.append(("swiftlint", rule, now))

    xcode = re.search(r"Xcode (\d+)", subprocess.run(["xcodebuild", "-version"], capture_output=True, text=True).stdout)
    xcode = xcode[1] if xcode else "?"
    if a.logs and xcode != base["xcode"]:
        print(f"  (warnings and runtime issues not held: the baseline is Xcode {base['xcode']}'s, this is Xcode {xcode}; "
              f"{sum(warnings(a.logs).values())} counted)")
    elif a.logs:
        now = warnings(a.logs)
        built = compiled_files(a.logs)
        for key in sorted(set(now) | set(base["warnings"])):
            n, was = now.get(key, 0), base["warnings"].get(key, 0)
            target, f = key.split("|", 1)
            if n > was: worse.append(f"warnings {target} {f}: {was} → {n}")
            elif n < was and (target, f) in built: better.append(("warnings", key, n))
        # A rise counts from any test run; a fall only from one of all tests,
        # since a run of a few leaves the others out.
        ran = runtime(a.logs)
        whole = any("Test Suite 'All tests' started" in l for p in a.logs for l in open(p, errors="replace"))
        for cls in sorted(set(ran) | set(base["runtime"])):
            n, was = ran.get(cls, 0), base["runtime"].get(cls, 0)
            if n > was: worse.append(f"runtime issues in {cls}: {was} tests → {n}")
            elif n < was and whole: better.append(("runtime", cls, n))

    if a.index_store:
        unused = periphery(a.index_store)
        if unused is None:
            if os.environ.get("CI"):
                print("✗ periphery not found", file=sys.stderr); return 1
            print("  (periphery not installed, unused code not checked: brew install periphery)")
        else:
            for f in sorted(set(unused) | set(base["periphery"])):
                now, was = unused.get(f, 0), base["periphery"].get(f, 0)
                if now > was: worse.append(f"periphery {f}: {was} unused → {now}")
                elif now < was: better.append(("periphery", f, now))

    for line in worse:
        print(f"✗ {line}", file=sys.stderr)
    if better:
        print(f"  {len(better)} count(s) fell below the baseline"
              + ("; written" if a.lower and not worse
                 else "; `RATCHET_LOWER=1 ../scripts/check.sh macos` writes them into quality-baseline.json"))
        if a.lower and not worse:
            for kind, key, n in better:
                if n == 0: base[kind].pop(key, None)
                else: base[kind][key] = n
            with open(BASELINE, "w") as fh:
                json.dump(base, fh, indent=1, sort_keys=True); fh.write("\n")
    if worse:
        print("✗ more than quality-baseline.json allows. Fix them; raising the baseline"
              " is a hand edit a reviewer sees (docs/quality.md).", file=sys.stderr)
        return 1
    print(f"  ratchet holds: at most {sum(base['warnings'].values())} warnings, "
          f"{sum(base['swiftlint'].values())} swiftlint findings, "
          f"{sum(base['runtime'].values())} tests with runtime issues, "
          f"{sum(base['periphery'].values())} unused declarations")
    return 0


if __name__ == "__main__":
    sys.exit(main())
