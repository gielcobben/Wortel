#!/bin/zsh
# Flip a throwaway copy of Wortel between light and dark and check that every
# terminal follows, and that every program that listens is told the truth.
#
#   scripts/try-appearance.sh [path/to/Wortel.app] [--keep]
#
# Runs a copy beside yours, never your Wortel, and never changes the Mac's own
# appearance: a Debug build takes "be dark" and "be light" as a notification
# addressed to its pid (`AppearanceTestHook`), which AppKit then passes on the
# way it passes on a real change. So this needs a Debug build.
#
# What it checks, each of them a thing that was once wrong (docs/appearance.md):
#
#   1. A live change reaches a terminal on screen and one out of sight, and a
#      program that listens (`?2031`) hears only the new theme. Never the old
#      one first.
#   2. The same for terminals that have not been in the window since launch.
#   3. A session started after a change comes up in the new theme.
#   4. A terminal dropped out of sight in one appearance comes back in the
#      other, and a program that listens is told, by the keeper, while it
#      has no surface.
#   5. After something in the app sets new environment variables, a change
#      to dark still reaches the app's own terminals and a new one starts
#      dark (libghostty's side, which the probes cannot hear).
#
# Needs the screen unlocked: with it locked there is no display, libghostty
# cannot make a surface, nothing reads the ptys and nothing runs. --keep leaves
# the copy open afterwards, to look at.
set -u

app="" keep=0
for arg in "$@"; do
  case $arg in
    --keep) keep=1 ;;
    *) app=$arg ;;
  esac
done
here=${0:A:h}/..
if [[ -z $app ]]; then
  app="$(xcodebuild -project "$here/Wortel.xcodeproj" -scheme Wortel -configuration Debug \
    -showBuildSettings 2>/dev/null | awk -F' = ' '/ BUILT_PRODUCTS_DIR = /{print $2; exit}')/Wortel.app"
fi
[[ -d $app ]] || { print -u2 "no app at $app"; exit 2; }

# A display that is asleep gives a terminal nothing to draw on. A locked
# screen with the display awake does (measured 2026-11-19), so it is the
# display that is asked about: `caffeinate -u -t 5` wakes it.
displays=$(swift -e 'import CoreGraphics; var n: UInt32 = 0; CGGetActiveDisplayList(0, nil, &n); print(n)' 2>/dev/null)
[[ $displays == 0 ]] && { print -u2 "the display is asleep; wake it and run again"; exit 2; }

work=$(mktemp -d /tmp/wortel-ap.XXXXXX)
data=$HOME/.wap-$$                       # short: the sockets live here
copy=$work/WortelAT.app
probe=$data/probe.py
wortel=$copy/Contents/Resources/bin/wortel
failures=0
apppid=""

# Every pid under $1, and $1.
tree() {
  ps -axo pid=,ppid= | awk -v root=$1 '{p[$1]=$2} END {s[root]=1
    for (n = 0; n < 8; n++) for (x in p) if (p[x] in s) s[x]=1
    for (x in s) printf "%s ", x}'
}
cleanup() {
  [[ -n $apppid ]] && kill $apppid 2>/dev/null
  sleep 1
  for k in $(pgrep -f "$copy/Contents/Resources/bin/wortel-keeper"); do kill -9 $(tree $k) 2>/dev/null; done
  rm -rf "$work" "$data"
}
w() { WORTEL_DATA_DIR=$data "$wortel" "$@"; }
pause() { perl -e "select(undef,undef,undef,$1)"; }
wait_for() { # seconds, then a command that succeeds when ready
  local s=$1; shift
  for _ in $(seq 1 $((s * 4))); do "$@" >/dev/null 2>&1 && return 0; pause 0.25; done
  return 1
}
launch() { # how long a terminal out of sight keeps its surface, in seconds
  rm -f "$data/instance.lock"
  open -g -n --env WORTEL_DATA_DIR="$data" --env DO_NOT_TRACK=1 --env WORTEL_HIBERNATE_AFTER=$1 "$copy"
  wait_for 20 test -s "$data/instance.lock" || { print -u2 "the copy did not start"; cleanup; exit 2; }
  apppid=$(cat "$data/instance.lock")
  wait_for 20 w list || { print -u2 "the copy does not answer"; cleanup; exit 2; }
}
quit() {
  kill $apppid 2>/dev/null
  while kill -0 $apppid 2>/dev/null; do pause 0.2; done
  apppid=""
}
# Dark, light, or system: this copy only.
appear() {
  osascript -l JavaScript -e "ObjC.import('Foundation'); \$.NSDistributedNotificationCenter.defaultCenter.postNotificationNameObjectUserInfoDeliverImmediately('sh.wortel.test.appearance.$apppid', '$1', \$(), true)" >/dev/null
}
mark() { for name in $sessions; do print "MARK $1" >> "$data/$name.log"; done; }
has_colours() { grep -q colours "$data/$1.log"; }
session() { # name, then what its shell runs
  local name=$1; shift
  w new --cwd "$data" --name $name -- "$@" >/dev/null 2>&1
  wait_for 20 has_colours $name || { print -u2 "no terminal answered in $name"; cleanup; exit 2; }
  sessions+=($name)
}
# What a session's log says after a mark: the theme it ended on, every report
# it got, and whether that is what a change to $3 should look like.
expect() { # label, session, theme, "told" or "untold"
  local out
  out=$(python3 - "$data/$2.log" "$mark_now" "$3" "$4" <<'PY'
import sys
path, mark, theme, told = sys.argv[1:5]
lines = open(path).read().split("MARK " + mark + "\n")[-1].splitlines()
reports = [l.split()[-1] for l in lines if " report " in l]
colours = [l.rsplit("(", 1)[-1].rstrip(")") for l in lines if " colours " in l]
problems = []
if not colours or colours[-1] != theme:
    problems.append("its colours ended on %s" % (colours[-1] if colours else "the old theme"))
if any(r != theme for r in reports):
    problems.append("it was told " + ", ".join(reports))
if told == "told" and not reports:
    problems.append("it was told nothing")
if told == "untold" and reports:
    problems.append("it was told, and never asked")
print("; ".join(problems))
PY
)
  if [[ -z $out ]]; then
    print "  ok    $1"
  else
    print "  FAIL  $1: $out"
    failures=$((failures + 1))
  fi
}
change_to() { mark_now=$1-$RANDOM; mark $mark_now; appear $1; pause 2.5; }

cp -Rc "$app" "$copy"
/usr/libexec/PlistBuddy -c 'Set :CFBundleIdentifier com.gielcobben.Wortel.appearancetest' "$copy/Contents/Info.plist"
codesign --force --deep --sign - "$copy" 2>/dev/null
mkdir -p "$data"
cp "${0:A:h}/appearance-probe.py" "$probe"
cat > "$data/colours.sh" <<'EOF'
printf '\033[31mred \033[32mgreen \033[34mblue \033[37mwhite \033[97mbright white \033[30mblack\033[0m plain\n'
printf '\033[41m red \033[47m white \033[40m black \033[0m \033[38;2;63;185;80mits own green\033[0m\n'
EOF

typeset -a sessions
sessions=()
launch 3600
appear light
pause 1

print "A change while running"
session listens python3 "$probe" "$data/listens.log" --poll 0.25
session quiet sh -c "sh '$data/colours.sh'; exec python3 '$probe' '$data/quiet.log' --no-subscribe --poll 0.25"
session front python3 "$probe" "$data/front.log" --poll 0.25
change_to dark
expect "on screen, listening" front dark told
expect "out of sight, listening" listens dark told
expect "out of sight, not listening" quiet dark untold
change_to light
expect "and back: on screen" front light told
expect "and back: out of sight" listens light told

print "Terminals not in the window since launch"
quit
launch 3600
pause 4
appear light
pause 1.5
change_to dark
expect "listening" listens dark told
expect "not listening" quiet dark untold
expect "the one on screen" front dark told

print "A session started after the change"
session late python3 "$probe" "$data/late.log" --poll 0.25
first=$(grep -m1 colours "$data/late.log" | sed 's/.*(\(.*\))/\1/')
if [[ $first == dark ]]; then
  print "  ok    it starts dark"
else
  print "  FAIL  it starts $first"
  failures=$((failures + 1))
fi

print "A terminal dropped out of sight"
quit
launch 4
appear dark
session painted sh -c "sh '$data/colours.sh'; exec python3 '$probe' '$data/painted.log' --no-subscribe --poll 0.25"
session cover python3 "$probe" "$data/cover.log" --poll 0.25
painted_id=$(w list --json | python3 -c "import json,sys; print([s['id'] for s in json.load(sys.stdin) if s['name'].split('/')[-1]=='painted'][0])")
listens_id=$(w list --json | python3 -c "import json,sys; print([s['id'] for s in json.load(sys.stdin) if s['name'].split('/')[-1]=='listens'][0])")
dropped() {
  /usr/bin/log show --last 2m --predicate "processID == $apppid AND category == \"hibernation\"" 2>/dev/null \
    | grep -q "dropped the terminal of $1"
}
if wait_for 90 dropped $painted_id && wait_for 90 dropped $listens_id; then
  print "  ok    both terminals were dropped out of sight"
  # The keeper keeps their terminals, palette colours as palette colours
  # (a snapshot stores each cell's style as it is), and tells the one that
  # listens (`?2031`) itself, with no surface in the app.
  change_to light
  w read listens >/dev/null 2>&1
  w read painted >/dev/null 2>&1
  pause 3
  expect "dropped, listening" listens light told
  expect "dropped, not listening" painted light untold
else
  print "  FAIL  nothing was dropped in a minute and a half"
  failures=$((failures + 1))
fi

# The probes hear the keeper, which never had this wrong. What went wrong on
# 2026-12-15 was the app's own terminals: a variable set in the app after
# launch freed libc's environment array under libghostty, every change to
# dark then failed inside it, and each terminal drew the light theme until a
# relaunch. Launched by `open`, like the real app, so LANG is unset and
# libghostty's own setenv has already made that array a malloc'd one.
print "After something in the app sets new variables"
since=$(date '+%Y-%m-%d %H:%M:%S')
appear light
pause 1.5
appear grow-environment
pause 1
change_to dark
# A terminal made now takes dark the same way, in libghostty's surface init.
kill -0 $apppid 2>/dev/null && w new --cwd "$data" --name grown -- sleep 60 >/dev/null 2>&1
pause 2
if ! kill -0 $apppid 2>/dev/null; then
  print "  FAIL  the copy died"
  failures=$((failures + 1))
  apppid=""
elif /usr/bin/log show --start "$since" --predicate "processID == $apppid AND eventMessage CONTAINS \"conditional state\"" \
    2>/dev/null | grep -q "failed to apply"; then
  print "  FAIL  libghostty could not apply dark: its terminals are light"
  failures=$((failures + 1))
else
  print "  ok    its terminals took dark"
fi

if (( keep )); then
  print "left open: pid $apppid, data in $data, logs in $data/*.log"
  print "put it away: kill $apppid, end its keeper, rm -rf $work $data"
else
  cleanup
fi
if (( failures )); then
  print "FAILED: $failures"
  exit 1
fi
print "PASSED"
