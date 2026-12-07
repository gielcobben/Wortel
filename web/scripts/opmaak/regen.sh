#!/bin/bash
# The site's app windows, from the design canvas.
#
# A maintainer-only tool: it needs the private `opmaak` CLI. Contributors don't
# need it, because the generated src/app/gen is committed.
#
#   scripts/opmaak/regen.sh            write src/app/gen, fetch new images
#   scripts/opmaak/regen.sh --check    change nothing, say what would change
#
# Every file in src/app/gen is one named layer of one frame on the working
# canvas, run through jsx2astro.mjs. The table below is the whole mapping.
# --check exits 1 when the site and the canvas differ, so it can be scripted.
#
# Needs the `opmaak` command, signed in (`opmaak login`), and `npm install`.
# It only reads the canvas. It is not part of check.sh, which has to pass with
# no network and no login.
#
# Three more things are said either way, because nothing else would say them:
#   - a light pane whose markup differs from its dark twin. The site draws one
#     markup in both colour schemes, so that difference cannot reach the site.
#   - an image in public/app that no generated file uses any more.
#   - a layer name the site's scripts look up that no file defines. That is a
#     layer renamed on the canvas, and a film that quietly stopped working.
set -euo pipefail
cd "$(dirname "$0")/../.."                 # web/

PROJECT=2v3opz6osv                         # the working project, see web/README.md

# The project's frames are sorted onto canvases of their own (since about
# 2026-12-04): each row names the canvas its frame is on, and the light twin
# is on the same one.
# file | canvas | frame on it | layer in it | the frame's light twin, or -
TABLE='
Sidebar|Panes|Pane · Sidebar · Dark|Sidebar|Pane · Sidebar · Light
Terminal|Panes|Pane · Terminal · Dark|Terminal pane|Pane · Terminal · Light
TerminalNarrow|Panes|Pane · Terminal, beside a column · Dark|Terminal pane|Pane · Terminal, beside a column · Light
Changes|Panes|Pane · Changes · Dark|Changes pane|Pane · Changes · Light
History|Panes|Pane · History · Dark|History pane|Pane · History · Light
Files|Panes|Pane · Files · Dark|Files pane|Pane · Files · Light
FileColumn|Panes|Pane · File, in the side column · Dark|File pane|Pane · File, in the side column · Light
FileMain|Panes|Pane · File, in the main area · Dark|Main pane|Pane · File, in the main area · Light
Code|Panes|Pane · Code · Dark|Main pane|Pane · Code · Light
Browser|Panes|Pane · Browser · Dark|Main pane|Pane · Browser · Light
BottomStrip|Panes|Pane · Bottom strip · Dark|Bottom strip|Pane · Bottom strip · Light
Palette|Panes|Pane · Command palette · Dark|Command palette|Pane · Command palette · Light
WindowControls|Panes|Pane · Window controls · Dark|Window controls|Pane · Window controls · Light
NewTab|Panes|Pane · New Tab · Dark|New Tab pane|Pane · New Tab · Light
SplitTerminal|Panes|Pane · Terminal, in a split · Dark|Terminal pane|Pane · Terminal, in a split · Light
MarkUp|Panes|Pane · Mark-up · Dark|Main pane|Pane · Mark-up · Light
MarkUpPage|Panes|Pane · Mark-up, a page · Dark|Browser pane|Pane · Mark-up, a page · Light
NotePasted|Panes|Pane · Terminal, a note pasted · Dark|Terminal pane|Pane · Terminal, a note pasted · Light
ZoomedSplit|Splits|Zoomed split · Dark|Terminal pane|Zoomed split · Light
Settings|Other windows|Settings · General · Dark|Window|Settings · General · Light
HeroWindow|Marketing|Foggy Lake|Window|-
'

check=0
case "${1:-}" in
  --check) check=1 ;;
  "") ;;
  *) echo "usage: scripts/opmaak/regen.sh [--check]" >&2; exit 2 ;;
esac

command -v opmaak >/dev/null || { echo "✗ opmaak not found. It is the design canvas's command line." >&2; exit 2; }
[ -d node_modules/@babel/parser ] || { echo "✗ run npm install in web/ first" >&2; exit 2; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/gen" "$work/light"
: > "$work/ids"

# One frame as JSX. The command prints a line or two of its own first.
dump() {
  opmaak tree "$2" --project "$PROJECT" --canvas "$1" | sed -n '/^</,$p' > "$3"
}
# The same pane with its pictures taken out, to compare light with dark.
no_pictures() { sed -E 's#/app/[0-9a-f]{32}\.png##g' "$1"; }

changed=0 notes=0
: > "$work/to-write"
while IFS='|' read -r file canvas frame layer light; do
  [ -n "$file" ] || continue
  dump "$canvas" "$frame" "$work/$file.jsx"
  node scripts/opmaak/jsx2astro.mjs "$work/$file.jsx" "$work/gen/$file.astro" \
    --select "$layer" --assets "$work/ids" >/dev/null

  if cmp -s "$work/gen/$file.astro" "src/app/gen/$file.astro" 2>/dev/null; then
    echo "  same     $file"
  else
    changed=$((changed + 1))
    echo "$file" >> "$work/to-write"
    if [ $check = 1 ]; then echo "  differs  $file   ($frame)"; fi
  fi

  [ "$light" = - ] && continue
  dump "$canvas" "$light" "$work/$file.light.jsx"
  node scripts/opmaak/jsx2astro.mjs "$work/$file.light.jsx" "$work/light/$file.astro" \
    --select "$layer" >/dev/null
  if cmp -s "$work/light/$file.astro" "$work/gen/$file.astro"; then
    :
  elif [ "$(no_pictures "$work/light/$file.astro")" = "$(no_pictures "$work/gen/$file.astro")" ]; then
    notes=$((notes + 1))
    echo "  note     $file: the light pane has a picture of its own. The site shows the dark one in both."
  else
    notes=$((notes + 1))
    echo "  note     $file: the light pane's markup differs from the dark one ($light)."
  fi
done <<< "$TABLE"

# A generated file with no row above was made some other way.
for f in src/app/gen/*.astro; do
  name=$(basename "$f" .astro)
  [ -f "$work/gen/$name.astro" ] || { notes=$((notes + 1)); echo "  note     $name.astro has no row in this script's table."; }
done

# Images. The canvas serves each by id, and an id never changes its bytes.
sort -u "$work/ids" | grep . > "$work/need" || true
while read -r id; do
  [ -f "public/app/$id.png" ] && continue
  changed=$((changed + 1))
  if [ $check = 1 ]; then
    echo "  new      public/app/$id.png"
  else
    # Into a temporary file first: a cut-off download must not leave a file
    # that the next run takes for the finished one.
    curl -fsS "https://opmaak.dev/a/$id" -o "$work/$id.png"
    mv "$work/$id.png" "public/app/$id.png"
    echo "  fetched  public/app/$id.png"
  fi
done < "$work/need"
# Every frame converted and every image fetched: only now does the site change,
# so a run that fails part way leaves it as it was.
if [ $check = 0 ]; then
  while read -r file; do
    cp "$work/gen/$file.astro" "src/app/gen/$file.astro"
    echo "  written  $file"
  done < "$work/to-write"
fi
for f in public/app/*.png; do
  id=$(basename "$f" .png)
  grep -qx "$id" "$work/need" || { notes=$((notes + 1)); echo "  note     $f is not used by any generated file. Remove it in the same commit."; }
done

# Layer names. Looked up: [data-name="X"], named(root, 'X'), and the controls
# the window film lets a visitor press, which are the keys of PRESS in
# src/scripts/panes.ts (a line of the form `  'Name': () => …`: they reach a
# selector through a template string, so the first two never see them).
# Defined: the generated files, markup the components write, and names the
# scripts set.
gen_dir=src/app/gen
[ $check = 1 ] && gen_dir="$work/gen"
{
  grep -rhoE '\[data-name="[^"$]+"\]' src/scripts src/components src/pages src/styles | sed -E 's/^\[data-name="//; s/"\]$//' || true
  grep -rhoE "named\([^,()]+, '[^']+'" src/scripts src/components | sed -E "s/.*, '//; s/'\$//" || true
  grep -hoE "^ +'[^']+': \(\) =>" src/scripts/panes.ts | sed -E "s/^ +'//; s/': \(\) =>\$//" || true
} | sort -u > "$work/looked-up"
{
  grep -hoE 'data-name="[^"]+"' "$gen_dir"/*.astro | sed -E 's/^data-name="//; s/"$//' || true
  grep -rhoE '[^[]data-name="[^"$]+"' src/components src/pages | sed -E 's/^.data-name="//; s/"$//' || true
  grep -rhoE "dataset\.name = '[^']+'" src/scripts | sed -E "s/.*= '//; s/'\$//" || true
} | sort -u > "$work/defined"
while read -r name; do
  notes=$((notes + 1))
  echo "  note     the site looks up a layer named \"$name\", and nothing has one."
done < <(comm -23 "$work/looked-up" "$work/defined")

echo
if [ $check = 1 ]; then
  if [ $changed = 0 ]; then echo "The site's windows match the canvas."; else echo "$changed to regenerate. Run it without --check."; fi
else
  if [ $changed = 0 ]; then echo "Nothing to write: the site's windows match the canvas."; else echo "$changed written. Look at the site in light and dark before committing."; fi
fi
[ $notes = 0 ] || echo "$notes to read above."
[ $check = 1 ] && [ $changed != 0 ] && exit 1
exit 0
