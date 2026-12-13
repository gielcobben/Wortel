#!/bin/sh
# Replays a recorded voice call's turns through the app's own turn rules:
# builds scripts/replay-voice-turns.swift with the voice files it uses and
# FluidAudio (Nemotron's and Parakeet's recognisers) as a small Swift package in $TMPDIR, and
# runs it with these arguments. The first build fetches and compiles
# FluidAudio (a few minutes, the network once); later ones only what changed.
# What it does, the modes, the marks file: the header of the .swift file.
#
#   scripts/replay-voice-turns.sh <recording.caf> [--gate-only] [--marks <file>]
#                                 [--pause short|normal|long] [--words] [--smart]
#                                 [--recogniser speech|dictation|nemotron|parakeet]
#                                 [--language <id>] [--models <folder>] [--rules]
#                                 [--results <file>] [--metrics <file>]
#
# Or a baseline pass, which runs each recording several times (the replay
# feeds in real time and isn't the same twice) and judges each metric's
# median against the baseline file beside the recordings:
#
#   scripts/replay-voice-turns.sh --baseline [--runs N] [--write] [<recording.caf>...]
#
# --runs: how many times each (3). --write: make this pass the baseline
# (`voice-recordings/baseline.json`). With no recordings, every one in the
# data folder's `voice-recordings/`, each with the recogniser it was
# recorded with. Exits 1 when a metric is worse than the baseline beyond its
# tolerance (`VoiceReplayScore`). Run it with no other replay or build
# going: either moves the numbers.
#
# With --smart it also compiles the app's Smart Turn model
# (Resources/SmartTurn.mlpackage, again only when it changed) and hands it on.
set -e
here=$(cd "$(dirname "$0")" && pwd)
app="$here/../Wortel"
tmp="${TMPDIR:-/tmp}"
bin="$tmp/wortel-replay-voice-turns"
package="$tmp/wortel-replay-voice-turns-package"
sources="$here/replay-voice-turns.swift
$app/Voice/VoiceText.swift
$app/Voice/VoiceScorecard.swift
$app/Voice/VoiceSamples.swift
$app/Voice/VoiceAudio.swift
$app/Voice/VoiceListener.swift
$app/Voice/VoiceRecogniser.swift
$app/Voice/VoiceNemotron.swift
$app/Voice/VoiceParakeet.swift
$app/Voice/VoiceModels.swift
$app/Voice/VoiceTurnDetector.swift
$app/Voice/VoiceSettings.swift
$app/DataDirectory.swift
$app/Sessions/AgentAnswer.swift
$app/Sessions/AgentNames.swift
$app/Sessions/ReportedStatus.swift
$app/Sessions/AttentionKind.swift
$app/Ghostty/ProgramStatus.swift
$app/Ghostty/TerminalNotification.swift
$app/Sessions/AgentFiles.swift"
# FluidAudio at the app's own pin (project.yml).
version=$(sed -n '/^  FluidAudio:/,/exactVersion/s/.*exactVersion: *//p' "$here/../project.yml")
[ -n "$version" ] || { echo "No FluidAudio pin in project.yml." >&2; exit 1; }
mkdir -p "$package/Sources/replay"
cat > "$package/Package.swift.new" <<EOF
// swift-tools-version: 6.0
// Made by scripts/replay-voice-turns.sh: the replay, with the app's voice files.
import PackageDescription
let package = Package(
    name: "replay",
    platforms: [.macOS("26.0")],
    dependencies: [.package(url: "https://github.com/FluidInference/FluidAudio", exact: "$version")],
    targets: [.executableTarget(
        name: "replay",
        dependencies: [.product(name: "FluidAudio", package: "FluidAudio")],
        swiftSettings: [.define("DEBUG"), .swiftLanguageMode(.v5)])]
)
EOF
cmp -s "$package/Package.swift.new" "$package/Package.swift" || mv "$package/Package.swift.new" "$package/Package.swift"
rm -f "$package/Package.swift.new"
build=no
[ -x "$bin" ] || build=yes
echo "$sources" | while read -r source; do
    copy="$package/Sources/replay/$(basename "$source")"
    cmp -s "$source" "$copy" || cp "$source" "$copy"
done
# A copy of a file no longer in the list goes, or it would still be
# compiled; the package is made newer than the binary so it is rebuilt.
for copy in "$package/Sources/replay/"*.swift; do
    if ! echo "$sources" | grep -q "/$(basename "$copy")\$"; then
        rm -f "$copy"
        touch "$package/Package.swift"
    fi
done
for copy in "$package/Sources/replay/"*.swift "$package/Package.swift"; do
    [ "$copy" -nt "$bin" ] && build=yes
done
if [ "$build" = yes ]; then
    swift build -c release --package-path "$package" >&2
    cp "$package/.build/release/replay" "$bin"
fi
baseline=no
for argument in "$@"; do
    [ "$argument" = "--baseline" ] && baseline=yes
done
for argument in "$@"; do
    if [ "$argument" = "--smart" ] || [ "$baseline" = yes ]; then
        model="$here/../Resources/SmartTurn.mlpackage"
        compiled="$tmp/wortel-replay-smart-turn"
        if [ ! -d "$compiled/SmartTurn.mlmodelc" ] || [ -n "$(find "$model" -newer "$compiled/SmartTurn.mlmodelc" -print -quit)" ]; then
            rm -rf "$compiled"
            mkdir -p "$compiled"
            xcrun coremlcompiler compile "$model" "$compiled" >/dev/null
        fi
        export WORTEL_SMART_TURN_MODEL="$compiled/SmartTurn.mlmodelc"
    fi
done
[ "$baseline" = yes ] || exec "$bin" "$@"

# The baseline pass: each recording --runs times, then their metrics judged.
runs=3
write=
recordings=
while [ $# -gt 0 ]; do
    case "$1" in
        --baseline) ;;
        --runs) shift; runs=$1 ;;
        --write) write=--write ;;
        *) recordings="$recordings
$1" ;;
    esac
    shift
done
folder=$("$bin" --recordings-folder)
if [ -z "$recordings" ]; then
    recordings=$(ls "$folder"/*.caf)
fi
metrics="$tmp/wortel-replay-metrics"
rm -rf "$metrics"
mkdir -p "$metrics"
began=$(date +%s)
echo "$recordings" | while read -r recording; do
    [ -n "$recording" ] || continue
    name=$(basename "$recording" .caf)
    run=1
    while [ "$run" -le "$runs" ]; do
        "$bin" "$recording" --smart --metrics "$metrics/$name.jsonl" > "$metrics/$name.$run.out" 2>&1 ||
            echo "$name run $run failed: $metrics/$name.$run.out" >&2
        run=$((run + 1))
    done
    echo "$name: $runs runs done, $(( $(date +%s) - began )) s so far" >&2
done
"$bin" --score "$folder/baseline.json" $write "$metrics"/*.jsonl
