#!/bin/bash
# Mutation testing with Muter: how many small changes to a file do its tests
# notice?
#
#   scripts/quality/mutate.sh <report.json> <file.swift ...> -- <TestClass ...>
#
# Run from macos/ of a checkout you don't mind Muter writing beside: it copies
# the folder to ../macos_mutated and logs to ../macos_muter_logs. A throwaway
# worktree is the place (`git worktree add --detach /tmp/q <commit>`).
#
# Muter runs the scheme's whole test suite for every mutant, whatever
# -only-testing says, and the whole suite (keeper tests, real shells) takes
# minutes: every mutant timed out, which says nothing. So the project is
# generated as WortelQ-mutate.xcodeproj, its WortelTests scheme selecting only
# the given test classes, and Muter is pointed at that. Removed after.
# docs/quality.md.
set -euo pipefail
[ $# -ge 4 ] || { sed -n '5p' "$0" | sed 's/^# //'; exit 2; }
report="$1"; shift
files=(); while [ $# -gt 0 ] && [ "$1" != "--" ]; do files+=("$1"); shift; done
shift
tests=("$@")
[ ${#files[@]} -gt 0 ] && [ ${#tests[@]} -gt 0 ] || { echo "need files and test classes" >&2; exit 2; }

scripts/build-ghostty.sh >/dev/null
spec=.quality-mutate.yml
python3 - "$spec" "${tests[@]}" <<'PY'
import sys
spec, tests = sys.argv[1], sys.argv[2:]
s = open("project.yml").read().replace("name: Wortel\n", "name: WortelQ-mutate\n", 1)
old = "    scheme:\n      testTargets:\n        - WortelTests\n"
assert old in s, "project.yml's WortelTests scheme block changed"
s = s.replace(old, "    scheme:\n      testTargets:\n        - name: WortelTests\n          selectedTests:\n"
              + "".join(f"            - {t}\n" for t in tests))
open(spec, "w").write(s)
PY
trap 'rm -rf "$spec" WortelQ-mutate.xcodeproj muter.conf.yml' EXIT
xcodegen generate --quiet --spec "$spec"
r=WortelQ-mutate.xcodeproj/project.xcworkspace/xcshareddata/swiftpm; mkdir -p "$r"; cp Package.resolved "$r/"
cat > muter.conf.yml <<'YML'
arguments:
- -project
- WortelQ-mutate.xcodeproj
- -scheme
- WortelTests
- -destination
- platform=macOS
- test
executable: /usr/bin/xcodebuild
exclude: []
excludeCalls: []
YML
# One --files-to-mutate per file: Muter takes the next word after it only.
args=(); for f in "${files[@]}"; do args+=(--files-to-mutate "$f"); done
muter run --skip-coverage --skip-update-check "${args[@]}" --format json --output "$report"
