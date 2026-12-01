#!/bin/bash
# What the compiler says about Wortel's own Swift under stricter settings.
#
#   scripts/quality/compiler-modes.sh <out-dir> [current complete swift6]
#
# Run from macos/. For each mode, a clean build of the Wortel and WortelTests
# schemes from a generated copy of the project (WortelQ-<mode>.xcodeproj,
# gitignored and removed after) into <out-dir>/dd-<mode>, so no other build
# is touched. Only project.yml's project-level Swift settings change, so
# packages keep theirs:
#   current   as project.yml has it (Swift 5, targeted concurrency)
#   complete  Swift 5, SWIFT_STRICT_CONCURRENCY=complete
#   swift6    Swift 6 language mode
# Logs land in <out-dir>/<mode>/; count them with scripts/quality/diagnostics.py.
# About 15 minutes for all three on an M-series Mac. docs/quality.md.
set -uo pipefail
[ $# -ge 1 ] || { sed -n '4p' "$0" | sed 's/^# //'; exit 2; }
OUT="$(mkdir -p "$1" && cd "$1" && pwd)"; shift
modes="${*:-current complete swift6}"
for mode in $modes; do
  spec=".quality-$mode.yml"; proj="WortelQ-$mode"; mkdir -p "$OUT/$mode"
  sed "s/^name: Wortel$/name: $proj/" project.yml > "$spec"
  case $mode in
    current) ;;
    complete) sed -i '' 's/SWIFT_STRICT_CONCURRENCY: targeted/SWIFT_STRICT_CONCURRENCY: complete/' "$spec" ;;
    swift6) sed -i '' -e 's/SWIFT_VERSION: "5.0"/SWIFT_VERSION: "6.0"/' \
              -e 's/SWIFT_STRICT_CONCURRENCY: targeted/SWIFT_STRICT_CONCURRENCY: complete/' "$spec" ;;
    *) echo "unknown mode: $mode" >&2; rm -f "$spec"; exit 2 ;;
  esac
  xcodegen generate --quiet --spec "$spec"; rm -f "$spec"
  # Clean each time: an incremental build prints no warnings for files it
  # did not compile, which would read as the warnings having gone.
  rm -rf "$OUT/dd-$mode"
  r="$proj.xcodeproj/project.xcworkspace/xcshareddata/swiftpm"; mkdir -p "$r"; cp Package.resolved "$r/"
  for scheme in Wortel WortelTests; do
    act=build; [ $scheme = WortelTests ] && act=build-for-testing
    # Past the first error, so a stricter mode counts every module it can.
    xcodebuild -project "$proj.xcodeproj" -scheme $scheme -configuration Debug \
      -derivedDataPath "$OUT/dd-$mode" $act -IDEBuildingContinueBuildingAfterErrors=YES \
      > "$OUT/$mode/$scheme.log" 2>&1
    echo "$mode $scheme: xcodebuild exit $?"
  done
  rm -rf "$proj.xcodeproj"
done
