#!/bin/bash
# Does everything still work? The three apps' own checks, in one go:
#
#   ./scripts/check.sh            all three
#   ./scripts/check.sh macos      one of: macos, updates, web
#
# Nothing here deploys, signs or publishes. XCODEBUILD_FLAGS is passed to
# xcodebuild as given, for a machine that needs e.g.
#   XCODEBUILD_FLAGS="-clonedSourcePackagesDirPath /tmp/wortel-sp"
set -euo pipefail
cd "$(dirname "$0")/.."
ROOT=$(pwd)
only="${1:-all}"

run() { [ "$only" = all ] || [ "$only" = "$1" ]; }

if run macos; then
  echo "==> macos: tests"
  (
    cd "$ROOT/macos"
    command -v xcodegen >/dev/null || { echo "✗ xcodegen not found (brew install xcodegen)" >&2; exit 1; }
    # Ghostty, from source, if this checkout has no build of the pinned one
    # yet (a cached build is a copy; a new one is about five minutes).
    scripts/build-ghostty.sh
    xcodegen generate --quiet
    # The packages a release builds against (macos/Package.resolved), as
    # release.sh pins them: the project is generated, so its copy is put back.
    resolved=Wortel.xcodeproj/project.xcworkspace/xcshareddata/swiftpm
    mkdir -p "$resolved" && cp Package.resolved "$resolved/Package.resolved"
    # The app and its two tools, then the tests. The tests compile only the
    # files project.yml lists for them, so without the first build nothing
    # here proved the app itself compiles. Full output goes to a log, for the
    # ratchet (it needs the "in target" lines -quiet leaves out); the screen
    # gets the errors, the warnings and the verdict.
    logs="$(mktemp -d "${TMPDIR:-/tmp}/wortel-check.XXXXXX")"
    xcb() {
      local log="$1"; shift
      set +e
      # shellcheck disable=SC2086
      xcodebuild -project Wortel.xcodeproj ${XCODEBUILD_FLAGS:-} "$@" 2>&1 | tee "$log" \
        | grep -E '^(/[^:]+:[0-9]+(:[0-9]+)?: )?(error|warning): |^xcodebuild: error|^(ld|clang): |^Undefined symbols|^The following build commands failed:|^Testing failed:|^Test Case .* failed|^\*\* [A-Z ]+ (SUCCEEDED|FAILED) \*\*'
      local status=${PIPESTATUS[0]}
      set -e
      if [ "$status" -ne 0 ]; then
        # The end of the log says what failed when the lines above don't (a
        # link step), and on CI the log itself is gone with the runner.
        tail -40 "$log" >&2
        echo "✗ xcodebuild failed, full log: $log" >&2
        exit "$status"
      fi
    }
    xcb "$logs/app.log" -scheme Wortel -configuration Debug build
    xcb "$logs/tests.log" -scheme WortelTests test
    # Compiler warnings, SwiftLint's bug rules and Periphery's unused code,
    # each no higher than quality-baseline.json. Periphery reads the index
    # store the two builds above left in DerivedData. docs/quality.md.
    # shellcheck disable=SC2086
    products=$(xcodebuild -project Wortel.xcodeproj -scheme Wortel -configuration Debug ${XCODEBUILD_FLAGS:-} \
      -showBuildSettings 2>/dev/null | awk -F' = ' '/ BUILD_ROOT /{print $2; exit}')
    # RATCHET_LOWER=1 writes every count that fell into the baseline.
    python3 scripts/quality/ratchet.py "$logs/app.log" "$logs/tests.log" ${RATCHET_LOWER:+--lower} \
      --index-store "$(dirname "$(dirname "$products")")/Index.noindex/DataStore"
    rm -rf "$logs"
    # The release version numbers, held to Sparkle's comparator. After the
    # build, so a fresh machine has the pinned Sparkle to ask; on CI a missing
    # one fails rather than warns.
    scripts/test-version.sh
  )
fi

if run updates; then
  echo "==> updates: typecheck + tests"
  (
    cd "$ROOT/updates"
    [ -d node_modules ] || npm ci --silent
    npm run --silent typecheck
    npm test --silent
  )
fi

if run web; then
  echo "==> web: typecheck + tests + build"
  (
    cd "$ROOT/web"
    [ -d node_modules ] || npm ci --silent
    npm run --silent check
    npm test --silent
    npm run --silent build
    # No em-dash in anything that ships (web/README.md's rule).
    if grep -rl '—' dist/ ; then echo "✗ em-dash in the built site (files above)" >&2; exit 1; fi
    # A link to GitHub opens in a tab of its own, everywhere (astro.config.mjs).
    if find dist -name '*.html' -print0 | xargs -0 perl -ne 'while (/<a\s[^>]*>/g) { my $a = $&; print "$ARGV: $a\n" if $a =~ /href="https:\/\/(www\.)?github\.com/ && $a !~ /target="_blank"/ }' | grep . ; then
      echo "✗ a GitHub link that opens in the same tab (above)" >&2; exit 1
    fi
  )
fi

echo "==> ok"
