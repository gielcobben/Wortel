---
name: Wortel
description: A native macOS terminal for working next to coding agents. One arrangement to start from in every window, glass chrome, opaque pages, almost no colour.
sources:
  app: macos/Wortel/UI/Chrome.swift
  terminal: macos/Resources/wortel.conf
  canvas: https://opmaak.dev/c/x7olxfuo7j
  site: web/src/styles/site.css
colors:
  light:
    page: "#ffffff"
    raised: "#ffffff"
    text: "rgb(0 0 0 / 0.7)"
    text-secondary: "rgb(0 0 0 / 0.5)"
    text-tertiary: "rgb(0 0 0 / 0.275)"
    glyph: "rgb(0 0 0 / 0.55)"
    glyph-disabled: "rgb(0 0 0 / 0.14)"
    list-wash: "rgb(255 255 255 / 0.35)"
    selected-on-glass: "rgb(0 0 0 / 0.08)"
    selected-on-page: "rgb(0 0 0 / 0.07)"
    hover: "rgb(0 0 0 / 0.05)"
    strip-band: "rgb(0 0 0 / 0.03)"
    hairline: "rgb(0 0 0 / 0.07)"
    hairline-strong: "rgb(0 0 0 / 0.10)"
    accent: "#0070f5"
    needs-you: "#ff9500"
    turn-done: "#00c7be"
    added: "#34c759"
    failed: "#ff3b30"
    finished: "#007aff"
  dark:
    page: "#1f1f1f"
    raised: "#2e2e2e"
    text: "rgb(255 255 255 / 0.9)"
    text-secondary: "rgb(255 255 255 / 0.55)"
    text-tertiary: "rgb(255 255 255 / 0.35)"
    glyph: "rgb(255 255 255 / 0.66)"
    glyph-disabled: "rgb(255 255 255 / 0.18)"
    list-wash: "rgb(255 255 255 / 0.02)"
    selected-on-glass: "rgb(255 255 255 / 0.08)"
    selected-on-page: "rgb(255 255 255 / 0.11)"
    hover: "rgb(255 255 255 / 0.07)"
    strip-band: "rgb(255 255 255 / 0.04)"
    hairline: "rgb(255 255 255 / 0.08)"
    hairline-strong: "rgb(255 255 255 / 0.12)"
    accent: "#007aff"
    needs-you: "#ff9f0a"
    turn-done: "#63e6e2"
    added: "#30d158"
    failed: "#ff453a"
    finished: "#0a84ff"
typography:
  ui: "-apple-system, SF Pro Text, 13pt"
  terminal: "SF Mono Medium, 14pt, cells 8.5 by 19pt"
  diff: "SF Mono, 12pt"
rounded:
  control: 8
  palette: 16
  window: 18
motion:
  opening: 0.26s
  closing: 0.18s
  tabs: 0.18s
  curve: "cubic-bezier(0.23, 1, 0.32, 1)"
---

# Wortel design

How Wortel is designed, and the numbers it is built from. Read this before
changing anything in `macos/Wortel/UI/`, adding a control anywhere in the app,
or touching how the app is drawn on the site. `docs/brand.md` covers the name
and the mark, `docs/voice.md` the words.

## Where the truth is

| For | The source |
| --- | --- |
| The app's colours, metrics and motion | `macos/Wortel/UI/Chrome.swift`. Every value below that has a `Chrome.` or `Motion.` name lives there. |
| The terminal's look | `macos/Resources/wortel.conf` |
| The app, drawn element by element | The design canvas. Its public copy is https://opmaak.dev/c/x7olxfuo7j: tokens and components, each pane by itself, twelve whole-window states in light and dark, and the same on wallpapers. Measured against the real app and checked pixel by pixel. The site's windows are generated from the working copy named in `web/README.md`. |
| The site | The header of `web/src/styles/site.css` |
| The app's tokens on the site | `web/src/styles/app.css`, scoped to `.wapp` |

When they disagree, the code is right for the app, and the canvas and the site
follow it. A change to a value in `Chrome.swift` is a change to make on the
canvas too, or the site will show an app that no longer exists.

Nothing keeps the canvas current by itself: it is drawn by hand from the app.
`web/scripts/opmaak/synced` names the commit it last showed,
`web/scripts/opmaak/drift.sh` lists what the app has gained since, and the
`sync-visuals` skill is how it is brought level again.

## The idea

Wortel has a handful of settings, and it is not a small app. It holds
sessions, tabs, the splits that hold them, a git client, a file
tree, previews, a browser, a process list and a command line of its own. The design problem is fitting all
of that into something that still reads as a terminal, with next to no
preferences to lean on.
These are the ideas that do it.

**One arrangement to start from, in every window.** Sessions on the left, and
beside them splits: parts with a row of tabs and a page under it. The window
you get without doing anything is the one Wortel has always had: the terminal
in the middle, the repository beside it, a second shell underneath. The side
column and the strip are splits that Wortel opens for you, at the place and
the size they always had. They are the default, not a different kind of thing.
Any split can be split again, zoomed, resized by its divider and dropped on,
and one is gone when its last tab closes. Nothing is hidden with its tabs
kept: a split is on screen while it holds a tab, and the way to have the
window for one of them is to zoom it. So there is still no layout to
configure: nothing is named, saved or loaded, and a window nobody arranged
is arranged exactly as it was before there were splits.
A second window (⇧⌘N) is the same again, with a sidebar of its own
sessions: windows are how work is set apart, never how a layout is built.
Until 2026-11-26 this idea was "a fixed frame of four places", and the side
column and the strip were places of their own (`docs/decisions.md`).

**The details are the product.** What makes Wortel feel like itself is
rarely a feature. It is where a fade ends, how a drag settles, whether a
panel comes to rest in a corner or a few points off it, what a scroll does
when it reaches the end. Each one is small enough to skip, and nobody would
report it missing. Together they are the difference between an app that
works and one people like to use, so they get real effort and are never
left as finishing touches for later. An interaction is not done when it
works. It is done when its edges have been thought through: where does what
scrolls out go, and what cuts it off? What does letting go do? Where does it
come to rest, and is that remembered? What happens at the smallest size, at
the largest, at the edge of the screen, and when it is interrupted halfway?
Anything that moves, resizes, scrolls or fades is asked those questions
before it is shown, and looked at zoomed in. The limit is the rest of this
page: a detail earns its place by making something clearer or calmer, never
by being noticed for itself.

**Glass for the frame, pages for the work.** The whole window sits on one
behind-window material, so the desktop tints it. The titlebar band and the
sidebar let that through. The terminal and the side column are opaque pages
laid on top. You can tell chrome from content without a single border doing
the telling.

**Almost no colour.** The interface is black or white at different opacities.
Colour appears only where it means a state: an agent that needs you, a changed
file, a branch lane, a diff. The attention dots are the only colour in the
sidebar, which is why they work.

**One set of numbers.** Every control in every row is 28pt high with 8pt
corners and a 14pt glyph. A tab and the button beside it are the same height,
the same roundness, the same glyph weight. The difference between a row that
looks designed and one that looks assembled is mostly that nothing in it is two
points off anything else.

**Hover sits a step under selection.** A row under the pointer never reads as
chosen: hover is 4% on the glass and selection is 8%.

**Absent, not greyed.** Chrome that has nothing to say is not drawn. The side
column appears with its first tab and goes with its last. The menu bar item
is the one exception, decided: always there, so Wortel can be reached from
any app (`docs/decisions.md`, 2026-12-11). A status sits beside the thing it describes.

**Power is in the keys, not in a window of switches.** Everything is a menu
command with a shortcut, ⌘P finds any of them by name (it reads the menus, so
it cannot drift), and the `wortel` command reaches the same things from a
script. Where another app would add a setting, Wortel picks the answer. Where
the answer truly differs per person, it is a checkmark in a menu if it is
flipped while working, and a row in Settings (⌘,) if it is decided once.

**Borrowed on purpose.** Each interaction comes from an app the user already
knows, so there is nothing to learn. Selection and tag colours from Finder.
Chrome, tab metrics and the motion curve from the ChatGPT desktop app. Open
Quickly from Xcode for ⌘P. The graph from Fork. Markdown metrics from GitHub.
`macos/docs/shortcuts.md` lists where every shortcut comes from.

**Native behaviour kept, only the look changed.** System selection, drag,
accessibility and text editing stay the system's. Web habits stay out: no
pointing-hand cursor over rows, no card fading into a corner.

**Nothing moves unless something happened.** Switching sessions is instant.
Opening takes a little longer than closing, because putting something away
should not make you watch it go.

## Colour

Every colour is one of these. The left column is the name on the canvas and in
`app.css`; the second is what it is in the code or in macOS.

### Surfaces and lines

| Token | In the app | Light | Dark | For |
| --- | --- | --- | --- | --- |
| `background` | `Chrome.content` | `#ffffff` | `#1f1f1f` | The pages: the terminal, the side column |
| `card` | `Chrome.raised` | `#ffffff` | `#2e2e2e` | The tab in front, on a page. Lifted in dark, where the page's own colour would vanish into it |
| `sidebar` | the window's vibrancy | grey 245 at 90% | `oklch(0.269 0 0)` at 85% | The glass behind everything. In the app it is a system material; these are the canvas's stand-ins |
| `sidebar-primary` | `Chrome.sidebar` | white 35% | white 2% | The session list's wash over the glass |
| `sidebar-accent` | `Chrome.raisedOnBand`, `pillAlpha` | black 8% | white 8% | A selection on the glass: the session pill, the tab in front of a titlebar row |
| `secondary` | `Chrome.selectedFill` | black 7% | white 11% | A selected row on a page, a glyph button that is on |
| `accent` | `Chrome.hoverFill` | black 5% | white 7% | Hover on a control |
| `muted` | `Chrome.stripBand` | black 3% | white 4% | The tab row of a split that is not along the top of the window: the bottom strip's, and any split under another. (The palette's footer is the label colour at 3%.) |
| `border` | `Chrome.hairline` | black 7% | white 8% | Hairlines |
| `input` | `Chrome.hairlineStrong` | black 10% | white 12% | Toolbar dividers, tab edges, field outlines |
| `popover` | the `.popover` material | 226 at 90% | 37 at 80% | The command palette |

On the glass, a tab in front is translucent, never opaque. An opaque tab there
read as a hole in the glass.

In the sidebar: hover 4%, selected 8%, also-selected (the rest of a multiple
selection) 6%, all of the label colour.

### Text and glyphs

| Token | macOS | Light | Dark | For |
| --- | --- | --- | --- | --- |
| `foreground` | `labelColor` | black 70% | white 90% | Text |
| `muted-foreground` | `secondaryLabelColor` | black 50% | white 55% | Quieter text, glyphs on a page |
| `sidebar-section-foreground` | `Chrome.sectionHeader` | black 38% | white 45% | Section headers in the sidebar |
| `sidebar-primary-foreground` | `tertiaryLabelColor` | black 27.5% | white 35% | Branch lines, line numbers |
| `sidebar-accent-foreground` | secondary glyph | black 55% | white 66% | Toolbar and row glyphs on the glass |
| `sidebar-ring` | disabled glyph | black 14% | white 18% | Back and Forward with nowhere to go |

Glyphs are SF Symbols tinted with a token, so they follow the appearance.

On a fill over the glass (a button in the note bar), draw text and glyphs
in `Chrome.textOnGlass`, `glyphOnGlass`, `faintOnGlass` and
`disabledOnGlass`, the four values above, and not in the system's label
colours. Inside the glass a view's appearance is the vibrant one, where the
secondary and tertiary label colours are opaque greys meant to be blended
with it: drawn plainly on a fill, the tertiary is darker than the fill and
cannot be read. A test window with no glass draws it right.

### Colour that means something

| Token | macOS | Light | Dark | Means |
| --- | --- | --- | --- | --- |
| `primary` | `controlAccentColor` | `#0070f5` | `#007aff` | The accent: the selected row in ⌘P, checkboxes, the caret, focus, the ring on the chosen picture in Settings ▸ Appearance |
| `chart-1` | `systemOrange` | `#ff9500` | `#ff9f0a` | Needs you. Modified. The main lane |
| `chart-2` | `systemMint` | `#00c7be` | `#63e6e2` | Turn done |
| `chart-3` | `systemGreen` | `#34c759` | `#30d158` | Added. A server that is serving |
| `chart-4` | `systemRed` | `#ff3b30` | `#ff453a` | Failed. Deleted |
| `chart-5` | `systemBlue` | `#007aff` | `#0a84ff` | Finished. The second lane. Hunk headers |

These are the system's colours, not ours, so they change with the system's
settings where macOS lets them.

**Not tokens, on purpose:** the terminal's colours and syntax colours come from
the terminal theme (GitHub Light Default and GitHub Dark Default), never from
the app.

## Type

- **Interface:** the system font. Titles and rows 13pt regular. Folder headers
  are the same 13pt in a grey of their own (`Chrome.sectionHeader`), not
  smaller and not bold. Between the tertiary, too faint on the glass (2.2:1
  in dark, 1.9:1 in light), and the secondary, too close to the rows (4.5:1,
  3.9:1). It measures 3.2:1 and 2.6:1, chosen by eye.
- **Terminal:** SF Mono Medium 14pt on cells of 8.5 by 19pt, padding 5 by 2, a
  block cursor that does not blink. Regular weight at 14 with taller cells was
  tried; Medium stayed.
- **Diffs in the side column:** SF Mono 12pt, rows 18pt. A preview is for
  reading, so it starts at 13pt and ⌘+ and ⌘- take it from 9 to 24.
- **Rendered Markdown:** GitHub's metrics. Body 16 on 24, a 602pt measure,
  headings 32, 24, 20, 16, 14, 13.6 semibold, inline code at 85%.
- **Weight is used sparingly.** Bold marks the tool an agent called and the
  scope before the colon in a commit subject. Little else.
- **Settings' cards** have the section's name in 17pt semibold, the only
  other large type: the title of a page that holds a dozen rows, as System
  Settings heads its panes.
- **The welcome's heading is the one large type in the app**, and it is the
  site's: 28pt regular, two tones on two lines (the claim in ink, its other
  half in grey), with a 15pt paragraph under it. Only the welcome uses it
  (`WelcomeStyle`).

## Metrics

### Window

| | |
| --- | --- |
| Titlebar row | 40pt, measured from the system at launch (`Chrome.titlebarHeight`) |
| Room for the traffic lights | 78pt (`Chrome.trafficLightInset`) |
| Any control in a row | 28 by 28pt, corners 8pt (`controlSize`, `controlRadius`) |
| Any glyph in a row | 14pt regular; 13pt in menus |
| Sidebar | 234pt on the canvas; drags between 180 and 400 |
| Side column | 384pt on the canvas. In the app it opens at the width last chosen (440pt before anyone has), at least 260 and at most half the area. After that it is a share of the area, like any split |
| Bottom strip | Opens at the height last chosen (240pt before anyone has), at least 100 and at most six tenths of the area. After that a share |
| A split's row, along the top of the window | The titlebar row: 40pt, see-through, a hairline under it |
| A split's row, lower down | 36pt, on the strip's band (`SplitLeafView.rowHeight`), no hairline |
| A split | Never laid out under 160 by 100pt while there is room |
| Between two splits | A 1pt hairline (`Chrome.hairline`), with 4pt either side of it that take the press |
| Window corners | 18pt |
| A PDF's page | Corners 6pt on screen at any zoom, a soft round shadow (5pt blur, 1.5pt down, 20% black; 50% in dark), no line round it, on `Chrome.pageBackdrop`: #F2F2F2 in light (#EBEBEB until the owner asked for it lighter), the page colour in dark (`PageEdge`, `PageShadow`) |

The sidebar and every split along the top of the window draw their own 40pt
row of one flat band, with hairlines between them. The titlebar is Wortel's
own because macOS 26 and later put every toolbar item on a glass capsule, and
there is no switch for that.

**Every split's row is the same thing** (`PaneBar`): its tabs, a "+" right
after the last one, and at the row's end Split Right and Split Down. The "+"
opens an empty tab in that split, whose page asks what it should be (below).
It has no menu. The two split buttons split that split, whichever one has
the keyboard. A row with less than 240pt of its own shows neither, and the
tabs have the row. A zoomed split shows neither: its row ends in one glyph
button, two arrows pointing in, that shows the others again. It is alone,
unlit like the corner's buttons (filled only under the pointer), and spaced
as they are. ⌘D still splits a zoomed split, and ends the zoom. The main
row is no different. The session's
own terminal is a tab named after the session, pinned: it has no close
button and no menu, and it cannot leave its row. A session with nothing but
its terminal shows that one tab, never a bare title.

**The titlebar has two ends, and they are the window's, not a row's**
(`WindowControls`, one overlay over the whole titlebar). At the leading end,
by the traffic lights: the sidebar's toggle, then Back and Forward, which
ride the sidebar's edge. At the trailing end, two: what the session is
running, and the session's "…" menu at the edge, where a "more" button
usually is. Both are about the session. Debug builds on macOS 26 put the
voice call's button before them (`VoiceCallButton`), a voice's wave
(`waveform`, a phone until 2026-12-16; still "the phone" in the code's
comments): a call with the session in front, and a callback's incoming
call (green dot) and missed call (red dot), which keep the phone with its
incoming arrow, as a call coming in reads best as one; during a call it hides the call's card into itself and shows it
again, keeping its call look (green dot, or orange paused or muted). With
no call on and no missed call it wears the voice's download: a thin ring
around the phone while it comes down (25pt across, the glyph's 1.25pt
stroke, the track at the disabled glyph's strength and the arc at the
glyph's, from 12 o'clock clockwise), and a small "!" badge on the phone's
lower-left corner, where Apple puts its badges, when the download stopped;
a shape in the glyph's colour, never another dot. A call-back's blue dot
sits on the ring's edge with a gap cut round it. The click stays the
phone's (`VoiceDownloadRing`). A dot on a titlebar glyph sits at one place in every button, the
running list's top-right corner, whatever the glyph's size (`GlyphBadge`). They stay in their corners whatever
the splits do. The row under each end makes
room for it: the leftmost titlebar row for the leading end, the rightmost
for the trailing one. What the session is running and its "…" were on the
main row until 2026-11-26, which put them in the middle of the window as
soon as a split could sit to the right of it.

**A control sits on the thing it acts on.** What is about the session or the
window goes in a corner of the titlebar. What is about one split goes on
that split's row: its tabs, its "+", its two split buttons. Nothing about
the session goes back on a row, and nothing about one split goes in the
corner. The split buttons were in the corner for most of 2026-11-26, where
they split "the split you're in": to know what a click would do you had to
know where the keyboard was. There is no button for the side column. One sat in the
trailing corner for an hour and was taken out: with every split movable
there is no side column to show or hide, only Changes and Files, which ⌥⌘B
opens and closes (`docs/decisions.md`).

**A button asks, a key does not.** A split button makes a split beside or
under its own with an empty tab in it. The "+" puts an empty tab in the
split it belongs to. The keys go straight there: ⌘D and ⇧⌘D put a
terminal in the new split, ⌘T a terminal in this one, ⇧⌘C opens Changes. A
key says what it wants. A button is pressed by someone still deciding, so it
gives the place first and then the choice, on a page that is already there.
The "…" is the session itself: rename, pin, close, what its sidebar row's
menu has.

**The empty tab's page** (`NewTabPage`). A column of five rows in the middle
of the page: Terminal, Browser, Changes, History, Files.

| | |
| --- | --- |
| The column | As wide as the split, at most 320pt, 12pt from each side |
| A row | 34pt, 2pt apart, corners 8pt (`controlRadius`), 10pt inside each end |
| Glyph | 14pt, in a 20pt slot, 10pt before the title |
| Title | 14pt, the label colour |
| Count (Changes only) | 12pt, tabular digits, secondary |
| Shortcut | 12pt, tertiary, at the row's end. Dropped when the split is too narrow for title and shortcut |
| Under the pointer, or reached by an arrow | `hoverFill` |

No heading, no caption, no border. The tab is titled "New Tab". ↑ and ↓ move
through the rows, Return picks, Escape closes the tab. A row's first letter
alone picks it too (T, B, C, H, F), so a new row needs a first letter no
other row has.

What was tried and went, all on 2026-11-26. A "+" that opened a menu of
everything a tab can be: two clicks, with nothing on screen in between. The
"…" repeating what "+" opens. Changes, History, Files and a browser as
buttons in this corner, lit while open, in place of the split buttons: one
click, but they opened a thing in one place when anything can be anywhere,
and six buttons left the row under them short (with the split buttons too
it was eight, and two named tabs no longer fitted). And the split buttons
themselves in this corner, acting on a split somewhere else.

**The corner is paid for by the row under it**, so every point there counts.
The row clears the buttons, the 8pt to the window's edge, and 4pt before its
own "+". A row's zoom button takes no room while it is hidden. Before adding
a button here, render Changes and Files in a split at the 440pt they open at
and check both tabs still show their names.

A split's row has one of two looks, by where it is (`SplitLeafView`):

- **Along the top of the window, a titlebar row.** The titlebar's height,
  see-through to the glass, a hairline where the page starts, the tab in
  front raised off the band. Its empty part moves the window, and a
  double-click there does what the Mac is set to do. The leftmost one makes
  room for the controls at the leading end when the sidebar is collapsed,
  and the rightmost for those at the trailing end. The terminal with Changes
  beside it is two of these.
- **Lower down, the strip's kind of row.** 36pt on a faint band over the
  page, the tab in front raised in the page's own colour, the tabs, then
  "+". A double-click on its empty part zooms the split. It does not move
  the window.

The same split changes look when it changes place: a strip that is zoomed is
along the top, and has a titlebar row while it is.

**A double-click on a tab zooms its split**, in either look, and in the
zoomed split shows the others again: the mouse's ⇧⌘↩. The italic preview
tab is the exception: a double-click keeps it, and zooms nothing.

### Sidebar

| | |
| --- | --- |
| Row | 34pt, at the Claude app's scale. With a line under the name (a reminder's time, a folder that's gone), 48pt |
| Name | 13pt, 18pt in from the sidebar's edge (10pt into the pill). Section headers start there too |
| Section header | 34pt |
| Between sections | 14pt under an open section's last row, part of that row. None under a folded section, so folded folders stack like rows |
| Selection pill | 8pt corners, 8pt in from each side of the sidebar |
| Status | Centred in the last 34pt of the row. The dot and the close button share that slot, so nothing shifts on hover |
| Session colour | A 3pt bar inside the pill's leading edge, in Finder's tag colours |
| New, Open, Search, Settings | Four rows over the list (Settings can hide any), a session row's size, with the rows' hover pill and never a selected one. 8pt over them, under the titlebar row. The glyph at 14pt in the title's colour, every row's centred on one axis 27pt in (the widest, the folder, then starts on the names' column); the title 13pt at 44pt, as the Claude app has them. The first says "New" and is New Session at Home (⌥⌘N), its tooltip says so. They don't scroll: the list goes under them, fading over 20pt. 14pt under the last, as under a section |
| Their trailing slot | The row's key (⌥⌘N, ⌘O, ⌘P, ⌘,) on hover and while ⌘ is held, where a session row shows ⌘1 to ⌘9. On New, a "…" with its menu on hover, the key before it |
| Bottom edge | The list ends level with the top of ⓘ. While rows go on below, it fades out over the last 20pt, as an overflowing tab row does |

A row is one line. A worktree session has a small branch glyph in front of
its name, and its branch on the row's tooltip. Two rare things add a second
line, small and grey, under the name: a reminder's time ("Tomorrow at
09:00"), with a small clock, and "Folder is gone". A line too long for the
row slides on hover, as the name does.

### Tabs

One tab shape for every row: 10, a 16pt glyph, 8, the title, 4, a 20pt close
button, 4. Sized to its title, between 130 and 240pt, 4pt apart. The
session's own tab is never closed, so it has no room kept for a close
button: the same inset after its title as before its glyph.

When a row is short of room, it gives way in this order. First the tabs
behind the one in front give up the room each keeps for its close button:
the tab ends 6pt after its title and shows no close button at all, pointer
over it or not. Its glyph is never hidden. A close button is at a tab's
trailing end or nowhere: one place. (For a few hours on 2026-11-26 it showed
over the glyph on hover, and a click meant to pick a tab closed it.) Such a
tab is closed by bringing it forward first, by ⌘W, by a middle click, or
from its right-click menu. Then the titles shrink together, down to the
readable minimum. Only then does the row scroll, under 20pt faded edges, with
"+" pinned after the last tab.

### Side column

| | |
| --- | --- |
| Repository header | 34pt |
| Change row, file row | 22pt |
| File tree indent | 8, then 12 per level, a 16pt disclosure |
| Diff row | 18pt, tinted across the full width |
| Ignored files | Shown at 40%, never hidden |

### Command palette (⌘P)

560pt wide, 16pt corners, a 56pt field, 44pt rows with eight showing, a 32pt
footer with the keys. The selected row is the accent with white text.

## States

**A session, in the sidebar**

| What you see | Means |
| --- | --- |
| Three small dots in a soft wave | Working |
| Orange dot, breathing | Needs input |
| Red dot, breathing | Failed |
| Mint dot, breathing | The agent's turn is done |
| Blue dot, steady | Finished: a long command or a job ended |
| Hollow ring | Unread: you have not been there since. A finished agent turn's is not drawn beside the three dots, unless you marked it unread |
| Small orange triangle | No status: the agent is a version too old to say what it is doing. The sidebar's bar has the same triangle, and its popover says which version it needs |
| Number in place of the status | ⌘ is held: ⌘1 to ⌘9 |

A louder state is never replaced by a quieter one, and a collapsed folder shows
the loudest thing inside it after its chevron: a dot, or the three dots when
nothing in it is louder than working. A hidden sidebar does the same on its
toggle: the loudest dot on the glyph's corner, still, and never the
three dots. Sound only when a state gets louder.

**A control**

Rest, hover (`hoverFill`), on (`selectedFill`, held while its menu is open),
disabled (the glyph at 14% or 18%). A destructive control is grey until
hovered, and red then.

**Focus**

The list selection is the accent only while its list has the keyboard, and
grey otherwise, as in Finder. Moving between areas with ⌘] blinks a short
outline around the one that now has the keyboard.

With more than two splits on screen, the tab in front of a split you are not
in has a quiet title (the secondary label colour, glyph and all), the main
row's like any other. The one you are in has the usual one. That is the whole difference: no border, no tint. With one or two on
screen (the terminal, or the terminal and Changes beside it) nothing is
dimmed, as it never was: the cursor says where you are.

## Motion

| | |
| --- | --- |
| A pane opening | 0.26s (`Motion.opening`) |
| A pane closing | 0.18s (`Motion.closing`) |
| Tabs | 0.18s (`Motion.tabs`) |
| The curve | `cubic-bezier(0.23, 1, 0.32, 1)`: most of the distance early, a long gentle settle |

- Switching sessions is instant. A switch that changes whether a pane is
  showing snaps; it never animates.
- A terminal does not resize during an animation. It resizes once, when the
  pane lands.
- The side column and the strip slide open when you open one yourself
  (⌥⌘B, ⌘J, a tab opened there), in the opening time above, as the sidebar
  does. They are splits since 2026-11-26 and the tree of splits moves them
  itself: the one coming in grows from nothing against the edge of the
  neighbour that makes room. The lines between splits are not drawn while
  it moves, and each row has the look of where it will end up from the
  first frame.
- Putting them away cuts. ⌥⌘B closes the tabs of Changes and Files, and a
  split that has lost its last tab is gone at once: a slide would be of an
  empty page.
- A split you make or close appears and goes in one cut. So do a zoom and
  making the splits equal.
- A sidebar top row dragged to a new place follows the pointer, and the
  rows it passes slide out of its way in the tabs' time; let go, it
  settles into its place the same way. So do the rows in Settings'
  picture. A row hidden or shown cuts.
- A new session's terminal is under an empty page of its own colour until
  its program has drawn. A start still going after 0.75 s gets a small
  system spinner in the middle of the page. The page comes off in one cut,
  spinner and all, with no fade.
- A control that is there in both states moves; it is never hidden in one
  place and shown in another. The sidebar toggle stays by the traffic lights
  and Back and Forward ride the sidebar's edge.
- The sidebar never re-sorts under the pointer.
- A long name scrolls after resting a second, slowly, with faded edges.
- The titlebar phone's download ring fades in in the opening time, moves
  on with each count in 0.4 s on the curve, and when the voice is ready
  closes the circle, holds a moment and fades in 0.3 s; stopped or
  cancelled, it fades in the closing time. With no count yet a quarter of
  it turns once a second; Reduce Motion leaves the track still.
- Reduce Motion stills the dots and the wave. On the voice card, words only
  fade (no blur or slide), turns cross-fade, and nothing scales; its history
  grows the card upwards as one surface in 0.4 s and shrinks back in 0.3 s,
  the row never moving, and with Reduce Motion it cuts both ways. The start spinner is the
  system's, and turns as it does everywhere else on the Mac. The flash
  around a session that starts wanting you still fades out, without its
  fade in.

## Which surface for what

- **A popover belongs to a control. A sheet belongs to the window.** A notice
  hangs off the control it is about and uses a switch, not two buttons. A sheet
  is for a decision that stops the window: a new worktree, cleaning up.
- **A menu for commands.** Every command is in the menu bar; that is what ⌘P
  lists. The Session menu comes before Edit. There is no File menu.
- **Settings is one of Wortel's own windows.** One size, 720 by 560pt
  (the owner's ask, 2026-12-14: a smaller window, mainly the height; the
  pages scroll, and the cards are `SettingsCards.shown`, a constant),
  not resizable or minimisable: a sidebar of its pages on the glass
  (General, Appearance; Voice, Speech Models on macOS
  26; Privacy, Updates, which ends in About), drawn to the main sidebar's numbers
  (34pt rows, the page's tile centred 27pt in, the name at 44pt, the
  session list's pill at 8% and 4%), its groups 12pt apart, scrolling when
  the window is shorter than the list; a 1pt hairline through the
  titlebar rows; and the section in front on a page that scrolls when it is
  taller, under a titlebar row naming it in 13pt semibold where the rows'
  names start. Switching section is instant, and a section opens at its top.
  **Each section has a tile**, as System Settings gives each pane one: a
  20pt rounded square (corners a quarter of the side, a hairline round it)
  in the section's colour with its glyph in white. The one place colour
  stands for a place rather than a state, asked for by the owner
  (2026-12-14), and kept to the palette and the Mac's: General and Updates
  the Mac's grey, Appearance near-black (white 16%, 30% in dark), Voice and
  Speech Models `systemGreen` (a call), Privacy `systemBlue`.
  **Each page opens on a card** (`SettingsHeader`), kept short so a page's
  first group is in view in the 560pt window: the tile at 40pt on the left,
  the section's name beside it in 17pt semibold (the one large type outside
  the welcome) and under the name one 13pt grey sentence saying what the
  page is for, on the boxes' band with their 10pt corners; Voice's name
  wears a "BETA" capsule after it (white on the accent) and the card
  ends in what a call hears, speaks and thinks with. **Groups** have a 13pt
  semibold name over the box and may have a 12pt grey footnote under it,
  20pt between groups. **A row that goes somewhere** (a pane of System
  Settings, a web page, Mail) is drawn as System Settings' rows with a
  chevron are (`LinkRow`): a 20pt tile, the name and its grey line, the
  value in grey, then a chevron, or an arrow out for what leaves the app;
  the whole row is the button, and the hairlines under such rows start at
  the name. Permissions' tiles are the Mac's own colours for those panes
  (Notifications red, Full Disk Access blue); the About group's are grey.
  **Speech Models' tags** sit beside a model's name, 11pt in a 16pt
  capsule: In use semibold on the accent, the one to find at a
  glance and the accent because it marks the chosen one, as the ring on
  Appearance's picture does; its words are white, or black where white is
  under 3:1 on the Mac's accent (a yellow, orange or green one), as a mark's
  solid chip chooses (`AccentInk`); Stopped red on red at 12%; the rest grey on
  the label colour at 7%.
  The rows on the page: 13pt
  names, a 12pt grey line under each saying what it does, rows that belong
  together in a box (a faint band, 10pt corners), small switches, a 28pt
  field with 8pt corners for what is typed, a pop-up of the same shape for
  what is picked (Start folder: a glyph, the folder's name, the field's
  arrow at its end, the system's menu under it). The name is
  on the left and the control on one 280pt column on the right, which
  every control shares, so they end on one edge. Where the choice is
  something to see, the page is the pictures, with no names column
  (Appearance: System, Light and Dark as three 120 by 76pt pictures of the
  window on the lake, 8pt corners, the chosen one in a 3pt accent ring 1pt
  off it and its name in the label colour; then, under Sidebar, a whole
  window as wide as the box, at 100%, a switch at the sidebar's trailing
  edge on each of its top rows, which drag up or down to move as they do
  in the sidebar). A row whose controls are
  buttons alone (a model's Move to Trash) lets its lines run up to them; a
  progress bar fills the column. A group of boxes with a name (the Voice
  page's Hearing, Speaking, Thinking) has it over the box in
  13pt semibold; Speech Models has the models' total beside its list's
  name, in the grey of a value. A row coming or going on the Voice page (a download done)
  opens and closes in the pane times on the app's curve.
  The whole of a row's text is the switch's to click. A row that can do
  nothing on this build is absent. The system's preferences window was
  built and used first, then tabs in the titlebar
  (`macos/docs/architecture/settings.md` has why each went).
- **One voice call card, and a failed call's card closes quietly**
  (Debug builds): never two cards on screen, whatever they show; a new
  one takes the place of the one that was up (`VoiceCardSlot`). A failed
  call's card keeps its reason until closed, with one control, a Close
  circle (`CardCloseButton`: `RowCircle`, an xmark at the symbols' 11pt
  medium) where the red End pill was: red is for a call that can still
  be hung up.
- **A dot on the voice card's play button means news** (Debug builds,
  `QuietButtonView`): paused with the session's news waiting, a still 6pt
  mint dot on the symbol's corner with a ring cut out around it, as a
  titlebar glyph's dot is drawn (`GlyphBadge`), on the button that will
  tell it. Mint is the sidebar's colour for an agent with something for
  you.
- **The voice call card's one pull-down is its language** (Debug builds,
  `LanguagePullDown`): one of the row's circles, drawn by the same view
  as the mic and pause (`RowCircle`: 28 by 26, their fill, hover and
  lit state, lit while open), before the mic, with the language's code
  in it and nothing else: "EN", "NL", in the symbols' 11pt medium,
  rounded, tracked 0.2, and 9.5pt for a three-letter code ("YUE"). No
  chevron and never the region: "EN-US" with a chevron in its own
  capsule was a third shape in the row and louder than the symbols
  (2026-12-12). The region is the menu's, the tooltip's and
  VoiceOver's. The menu opens on the press, under it, or over it where
  the screen has no room below; to VoiceOver it is a pop-up button with
  the language as its value. A code, not a name, so it fits the circle
  whatever the language.
  A menu that holds a call's choices is a visible control, never a
  right-click or a held press on a button that does something else: the
  mic's hidden menu was not found (2026-12-12). When the row is short,
  the session's name gives way first, then the label, each a word at a
  time, never a word cut.
- **The same menu everywhere** for the same thing. A session's menu is one
  menu, in one order, wherever it opens.
- **A tooltip says what the eye cannot see, and nothing cleverer:** a name
  that was cut off, a glyph button's name and shortcut, a folder's directory,
  what a waiting session wants and for how long.
- **A notification is the news itself:** the start of the agent's answer. One
  per question. None for the session you are looking at.
- **An empty state is a few centred lines**, with a small grey glyph at most.
  Never an illustration.
- **The welcome is a window of its own, and it looks like the site**, not
  like the rest of the app: it is where the site hands over. 880 by 560, in
  the middle of the screen, the site's fog and ink, the words at the left
  edge and the page's photo at the right (the site's four, neighbours never
  the same). 40 to the window's edge, the photo, the top and the foot.
- **Each welcome page has one short paragraph** under its heading, whose
  last two or three words are held together with no-break spaces so none
  ends alone. Evening out every line was tried and was too much. A shortcut
  in it is a keycap, as the site's `kbd` (21pt, 13pt type), in a paragraph
  laid out word by word so the caps don't push lines apart.
- **Three pages** (2026-12-16): what Wortel is, with the agent new sessions
  start and two switches (1); the voice, only where it can run (2); the
  folder to begin in (3).
- **What a welcome page asks is asked in the words' column**, in a pop-up:
  44pt, 10pt corners, the choice in 15pt medium, the command or the folder's
  place in grey, the system's menu under it. Nobody saw that the card on the
  photo could be clicked, so the question is not left to it. The whole box
  takes the click, from an AppKit view over the page. Page 1's menu ends in
  "Custom Command…", which turns the box into the command field. A yes or
  no that goes with a page is a mini switch and a 12pt line under the
  pop-up, never a second pop-up: usage data and notifications on page 1
  (10 apart, 20 under the pop-up's line), the start folder on page 3.
- **The voice's download is one place under the paragraph** (page 2): the
  13pt line saying what Download Voice fetches, with the licence's link;
  pressed, a 4pt bar the column's width (the accent on a faint track,
  gliding between counts, grey while it waits for the network) with the
  13pt line under it, its digits monospaced so the line doesn't shimmer as
  they count. Paused, stopped or done, the words change in that place, in
  ink when it stopped or is done. Nothing else on the page moves, and
  Continue replaces Download Voice the moment it is pressed. Once the voice
  that speaks is here, Hear It sits beside Continue: the quiet pill with
  the speaker's glyph, its waves running while the sentence plays, and the
  small turning ring in the glyph's place while the model loads.
- **On the photo stands the real thing the page is about**, at the app's
  own sizes, never scaled: the app's icon in the middle (1); the app's
  window from its top-left corner, running off the photo's right and
  bottom (2 and 3), with its titlebar row, New, Open, Search and Settings,
  34pt rows with the sidebar's real dots, and the terminal's own type; on
  page 2 the call's own card over it (`VoiceCallCardView`, 420 wide, on a
  model of its own, nothing in it clickable), the agent answering. A scene
  per page that played the app was tried and turned down (2026-12-04).
- **The welcome's buttons are the site's pills**: ink for the main one
  (what Return presses), the quiet grey for the rest.
- **Its dots**: one a page, the one you are on a short ink pill, every other
  one a click away, back or ahead, darkening under the pointer. A click on
  the row goes to the nearest dot it can, never the one you are on. ← and →
  go a page back and on, as the dots do (→ never presses the main button),
  except while typing in the command field. The window does not move by its
  background: clicks on rows were taken as drags.
- **Between welcome pages only what changes moves**: the buttons and the
  dots stay put (their words cross-fade, the pill glides). The old words
  leave in 0.14s, softening as they fade; the new heading, paragraph and
  controls follow 50ms apart, rising 10pt out of a 6pt blur with the site's
  settle curve (dropping, going back). The card settles in larger from 0.96,
  the photo cross-fades and settles from 1.05. Reduce Motion keeps only the
  fades.

Wording rules for all of these are in `docs/voice.md`.

## The site

The site is the same hand in a different material: quiet, left-aligned, and
built around the real app.

### What is there

A fog-white page. A wordmark and four links, and one black pill that says
Download. Then the name in two tones on two lines, "Meet Wortel" in ink and
"A terminal for your agents." in grey, one short paragraph, one pill, and a
few words of small print beside it.

Under it, a stage: a rounded frame holding a photograph of mist over water,
and standing on it, the app. Not a picture of the app. The window is live
markup at the app's own sizes, and its sessions select, its tabs switch and
its sidebar folds.

Every section after that opens with the same row, 160px below the last. A
hairline across the page. Under it, at the left, a light heading in two short
lines: the claim in ink, its other half in grey. At the right, starting at the
middle of the page, one short paragraph and a link with a small arrow. The
words stay as they are while the film below plays.

Then a stage at full width, with a glass pill of chapter names and a round
pause button floating over the window. The chapters play by themselves until
you press something.

After three stages comes a poster of thirteen tiles, each one piece of the real
app with a label of a few words. Then the questions, which open in place: they
sit in the right column, and their heading stays beside them while they scroll.
The page ends on the icon on the lake with "Put down roots." The footer says
"Wortel is Dutch for root."

Inner pages open with one large line and one grey sentence, then the same
rows in a wider measure: a smaller heading in a narrow column on the left (on
the changelog, the version with its date in grey under it), the text in the
wide column beside it, a hairline between rows.

At night the page is near-black, the photographs are the same places in the
dark, and the app is its dark self. On a phone the window is not scaled down.
It is a small window instead: as wide as the stage, its sidebar folded the way
the app folds it, the terminal wrapped to that width. A film about two parts
of the window keeps both in a wider window, and the stage shows one at a time.

### The numbers

| Token | Light | Dark | For |
| --- | --- | --- | --- |
| `--fog-0` | `#fbfaf7` | `#0e0e0c` | The page |
| `--fog-1` | `#f3f2ed` | `#151512` | A raised band: code, a table's own column |
| `--btn-2` | ink at 6% | ink at 8% | The one grey: the quiet button, a chosen row, the panel under the bento |
| `--ink` | `#1b1b17` | `#ecebe6` | Text, and the primary button |
| `--ink-2`, `--ink-3` | `#6b6960` `#77746a` | `#9e9b90` `#8a877c` | Secondary, tertiary |
| `--tone` | `#9c998e` | `#6c6a61` | The grey half of a heading. Large type only |
| `--line`, `--line-2` | ink at 10%, 16% | ink at 9%, 15% | Hairlines |
| `--accent` | `#0070f5` | `#4a9bff` | The cursor's blue. The only accent |

| Style | Size / line | Tracking |
| --- | --- | --- |
| Display | 56 / 64, weight 500. 48 / 56 under 1000px, 36 / 44 under 640px | -0.012em |
| Heading | 28 / 36, weight 400. 24 / 32 under 640px | -0.02em |
| Lead | 19 / 28 | -0.01em |
| Copy | 17 / 28. The paragraph beside a section's heading | |
| Body | 15 / 24 | |
| Label | 13 / 16 | |

- **Fonts:** the system's. SF Pro for text and display, SF Mono for code.
- **Weights:** light. 500 for a page's one large line, 400 for a heading, 500
  for small headings and labels that need it. 600 only for bold inside prose.
- **Container:** 1200px with 32px gutters, twelve columns with 32px between.
  Headings and visuals start at the left edge. Reading starts at column 7 on
  the homepage and at column 4 on a page of text.
- **Grid:** every margin, padding, gap and fixed height is a multiple of 8.
  The insides of the pills below are the exception.
- **Sections:** 160px above each (112 under 900px). Each opens with a hairline,
  then 48px, then the row: its name in columns 1 to 5, the reading column in
  7 to 12, on one baseline. What it shows follows 48px under the row. On an
  inner page the row's name is 20 / 28 in columns 1 to 3 and the text has
  columns 4 to 11.
- **Stage:** 20px corners (16 on a phone), a 1px inset line. The window inside
  has 18px corners, one 0.5px hairline as a real border, and one soft shadow.
  On a phone (760px and under) the stage's padding is 16px and the window is
  512px high at most.
- **Under a finger:** a control takes taps from at least 40px each way. One
  drawn smaller (a 32px button, a chapter tab, a link with an arrow) keeps its
  size and has a larger area around it.
- **Buttons:** pills, 40px high, 20px side padding. The primary is ink on fog.
  A press scales to 0.97. Small ones are 32px.
- **Chapter tabs:** a pill of 32px pills; the lit one slides. Play is a 40px
  circle.
- **Traffic lights:** drawn in CSS as true 14pt circles, `#f35f55`, `#fcbf00`,
  `#37c000`.

Motion on the site has its own rules in `web/README.md` (Motion and
interaction): three curves, no ease-in, answers under 300ms, nothing tied to
scroll but the photographs' small drift.

## Tried, and taken out

Look here before proposing one of these again. Most of the reasons are in
`docs/decisions.md`; for the selection colour and the tabs on the glass they
are in the comments in `SidebarOutlineView.swift` and `Chrome.swift`.

- A second line on sidebar rows (the path, then the running agent).
- A "Needs You" section at the top of the sidebar, and an Archived fold.
- An accent-coloured selection in the sidebar. It is grey: the sidebar never
  holds the keyboard.
- A custom card for "new tab". A native menu does it.
- Opaque tabs on the glass.
- Two toolbar glyphs for one running state.
- A sparkle after an update.
- On the site: a dark centred page, a drawn icon, scroll snapping, a pinned
  scrolling explainer, a row of steps under the window, a raster screenshot, a
  window wider than the app really is, a heading whose grey half changed with
  the chapter, a two-tone heading run on as one long line, numbered sections
  and a margin index in mono, grey photographs with film grain.

## Do, and don't

**Do**

- Use a token. If a colour or a size is not in `Chrome.swift`, ask why you need
  it before adding it.
- Make a new control 28pt high with 8pt corners and a 14pt glyph.
- Put a control beside what it controls.
- Use the system's component and keep its behaviour.
- Check light and dark, and on a wallpaper: the glass takes its colour.
- Look at it zoomed in before calling it done.
- Finish the edges of an interaction before calling it done: where a fade
  ends, how a drag settles, where a thing comes to rest ("The details are
  the product", above).

**Don't**

- Add a colour that does not mean a state.
- Add a border where a surface change already says it.
- Animate a session switch, or resize a terminal mid-animation.
- Grey out chrome that has nothing to say. Leave it out.
- Add a setting where an answer would do. Decide first; a row in Settings is
  for what truly differs per person.
- Scale, crop or redraw the app anywhere it is shown.
