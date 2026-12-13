#!/bin/sh
# Replays a recorded voice call's turns through the app's own turn rules:
# compiles scripts/replay-voice-turns.swift with the voice files it uses
# (again only when one of them changed) and runs it with these arguments.
# What it does, the modes, the marks file: the header of the .swift file.
#
#   scripts/replay-voice-turns.sh <recording.caf> [--gate-only] [--marks <file>]
#                                 [--pause short|normal|long] [--words] [--smart]
#
# With --smart it also compiles the app's Smart Turn model
# (Resources/SmartTurn.mlpackage, again only when it changed) and hands it on.
set -e
here=$(cd "$(dirname "$0")" && pwd)
app="$here/../Wortel"
bin="${TMPDIR:-/tmp}/wortel-replay-voice-turns"
set -- "$here/replay-voice-turns.swift" \
    "$app/Voice/VoiceText.swift" "$app/Voice/VoiceAudio.swift" "$app/Voice/VoiceListener.swift" \
    "$app/Voice/VoiceRecogniser.swift" "$app/Voice/VoiceSamples.swift" \
    "$app/Voice/VoiceTurnDetector.swift" \
    "$app/Voice/VoiceSettings.swift" "$app/DataDirectory.swift" \
    "$app/Sessions/AgentAnswer.swift" "$app/Sessions/AgentFiles.swift" -- "$@"
build=no
[ -x "$bin" ] || build=yes
for source in "$@"; do
    [ "$source" = "--" ] && break
    [ "$source" -nt "$bin" ] && build=yes
done
if [ "$build" = yes ]; then
    sources=""
    for source in "$@"; do
        [ "$source" = "--" ] && break
        sources="$sources '$source'"
    done
    eval "swiftc -D DEBUG -parse-as-library -O -target $(uname -m)-apple-macos26.0 -o '$bin' $sources" >&2
fi
while [ "$1" != "--" ]; do shift; done
shift
for argument in "$@"; do
    if [ "$argument" = "--smart" ]; then
        package="$here/../Resources/SmartTurn.mlpackage"
        compiled="${TMPDIR:-/tmp}/wortel-replay-smart-turn"
        if [ ! -d "$compiled/SmartTurn.mlmodelc" ] || [ -n "$(find "$package" -newer "$compiled/SmartTurn.mlmodelc" -print -quit)" ]; then
            rm -rf "$compiled"
            mkdir -p "$compiled"
            xcrun coremlcompiler compile "$package" "$compiled" >/dev/null
        fi
        export WORTEL_SMART_TURN_MODEL="$compiled/SmartTurn.mlmodelc"
    fi
done
exec "$bin" "$@"
