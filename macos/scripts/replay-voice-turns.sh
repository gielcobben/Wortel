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
#                                 [--results <file>]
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
for argument in "$@"; do
    if [ "$argument" = "--smart" ]; then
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
exec "$bin" "$@"
