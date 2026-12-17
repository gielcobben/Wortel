# macos/: the app

For coding agents working on the macOS app. The repo-wide rules are in the root
`AGENTS.md` and still apply; this file adds what is specific to the app. All
paths and commands below are relative to `macos/`. Run them from this directory.

This file is short on purpose. The architecture record is in `docs/`, one file
per area, and the table below says which to read before touching what. Read the
one you need. Don't read them all.

## What Wortel is

A minimal, performance-first, fully native macOS terminal. It embeds Ghostty's
real engine (VT parser, Metal renderer, glyph atlas, per-surface IO threads) via
`GhosttyKit`, built here from source (`scripts/build-ghostty.sh`), so raw
terminal throughput/render/latency are Ghostty-class by construction. Each
session's terminal lives in the keeper (`docs/architecture/keeper.md`); the
app's surface is a copy of it. Wortel's own code is only the **app shell**: a
sidebar of named terminal sessions, session persistence, input plumbing, and
menu/keybind wiring. The design goal is "indistinguishable from Ghostty.app,
faster to launch, instant session switch" (see `bench/BENCHMARKS.md`).

The terminal's entire configuration is the bundled read-only
`Resources/wortel.conf`. The user's real `~/.config/ghostty` is never loaded.
What a person can change is a handful of switches in the Settings window (⌘,).

## Commands

```sh
scripts/build-ghostty.sh     # Ghostty from source; first, once per pinned commit
xcodegen generate            # after a fresh checkout or any change to project.yml
xcodebuild -project Wortel.xcodeproj -scheme Wortel -configuration Debug build
xcodebuild -project Wortel.xcodeproj -scheme WortelTests test    # about 85s
../scripts/check.sh macos    # generate, build the app, the tests, the ratchet
scripts/check-terminals.sh   # every terminal test, in throwaway copies, about 7 minutes
```

- The `.xcodeproj` is generated and gitignored. `project.yml` is the source of
  truth.
- `WortelTests` is not hosted by the app. `project.yml` lists each source it
  compiles, so **a new tested file is listed in both targets**.
- There is no UI test. For the app itself, "verify" means building it and
  using it.
- `check.sh` builds the app, runs the tests, then holds compiler warnings,
  SwiftLint's bug rules (no style rule) and Periphery's unused code to
  `quality-baseline.json`: a count may fall, never rise. When one rises, fix
  it rather than the baseline. `docs/quality.md` has the numbers and why.
- Don't `clean` a Debug build to fix something. It has cost a link failure on
  the YAML grammar's scanner, and a plain rebuild recovers. (A release does run
  `clean build`, against the pinned packages.)
- Everything else about building, signing, pinned packages, the test target and
  `wortel.conf` is in `docs/building.md`.

## Read before you touch

| You are changing | Read first |
| --- | --- |
| `Wortel/Ghostty/` | `docs/architecture/runtime-and-surface.md`, and `docs/terminal-modes.md` or `docs/accessibility.md` for those parts. Run `scripts/check-terminals.sh` before it is merged |
| Light and dark: a theme, a layer colour, what a program is told | `docs/appearance.md`. Run `scripts/try-appearance.sh` |
| `Wortel/Sessions/` | `docs/architecture/sessions.md`, `docs/session-naming.md` |
| Busy state, dots, notifications | `docs/agent-signals.md`. Run `scripts/verify-agent-status.py` before it ships |
| `Wortel/UI/`, the sidebar | `docs/architecture/window-and-sidebar.md`, and `../DESIGN.md` for anything that is drawn |
| `Wortel/Settings/`, a new setting | `docs/architecture/settings.md` |
| Tabs, `Wortel/Browser/` | `docs/architecture/workspace-tabs.md` |
| Splits, the side column and the bottom strip among them: `SplitLayout`, `SplitTreeView`, `SplitLeaf.swift`, `SplitPane.swift`, `MainArea.swift`, `BottomStrip.swift`, a row's two looks, a tab drag's landing | `docs/architecture/workspace-tabs.md` ("One tree of splits"). Run `scripts/try-splits.sh`, and `scripts/try-switch.sh --side --widths` when a session switch is involved |
| `Wortel/Git/` | `docs/architecture/git-panel.md` |
| Anything about worktrees | `docs/worktrees.md` (the model), `docs/architecture/worktrees.md` (the code) |
| `Wortel/Files/`, `Wortel/Preview/`, `Wortel/Markdown/` | `docs/architecture/files-and-previews.md`, `docs/file-preview.md` |
| `Wortel/Markup/`, a new kind of preview to mark up | `docs/architecture/mark-up.md` |
| `Wortel/Keeper/`, `WortelKeeper/` | `docs/architecture/keeper.md`, `../docs/incidents.md` |
| `Wortel/CLI/`, `WortelCLI/` | `docs/architecture/command-menus-hotkey.md`, `docs/cli.md` (design), `docs/wortel-command.md` (the user's guide) |
| `Wortel/Processes/` | `docs/running-processes.md`. Run `scripts/verify-running-jobs.py` before it ships |
| `Wortel/Telemetry/` | `docs/telemetry.md` |
| `MainMenu.swift`, `GlobalHotkey.swift`, any shortcut | `docs/architecture/command-menus-hotkey.md`, `docs/shortcuts.md` |
| `Resources/wortel.conf` | `docs/building.md` (no inline comments) |
| `Resources/ghostty/shell-integration/` | `docs/debugging.md` (three copies, kept in step) |
| `Wortel/InheritedEnvironment.swift` | `docs/inherited-launcher-environment.md` |
| `Grammars/`, a new language | `Grammars/README.md` |
| Launch time, throughput | `bench/BENCHMARKS.md` |
| Something that doesn't behave | `docs/debugging.md` |
| Where bugs come from, what the tests miss, the ratchet | `docs/quality.md` |

Before changing how something works, look it up in `../docs/decisions.md`. A lot
of what looks unfinished here was tried, measured and taken out.

## Working on the app

- **Building is always safe. Quitting Wortel is not.** Whoever asked is often
  typing to you from inside the app you are about to replace. Don't quit, kill
  or relaunch a running Wortel unless asked. "Run the new build" is that ask:
  it means replace the running app, and the `run-build` skill has the steps.
- **Don't drive the app or screenshot the screen to verify a change.** Build it,
  say what to look at, and let the person try it. Synthetic keystrokes have
  landed in other apps and in a running agent.
- **For a test of your own, use a throwaway copy**, never the real app and its
  data: the `test-copy` skill. A second Wortel on the same data folder, from
  any bundle, only brings the first one forward (`InstanceLock`).
- **A Debug build is its own app unless the Mac opted in.** Without
  `~/Library/Application Support/Wortel/debug-builds-share-this-folder` it uses
  `Wortel Dev` and the bundle id `com.gielcobben.Wortel.dev`. With it (the
  owner's Mac), a Debug build and the installed app share one data folder and
  one keeper: an older build opens a newer `sessions.json`, ignores the fields
  it doesn't know and saves it back without them, so install the new version
  before launching the installed app, not after. Never create or remove that
  file yourself (`docs/building.md`).
- **Notifications need a signed build in `/Applications`.** An ad-hoc Debug
  build is told `granted`, posts without error, and nothing is shown.
- **Test with real agents and real processes when the change is about them.**
  Fixtures hold the shapes somebody already thought of, and every bug in resume
  and in running processes has been a shape nobody had.
- Releasing is the `release` skill. Publishing is never done unasked.

Skills are in `../.agents/skills/` (Claude Code reads them through
`../.claude/skills`): `run-build`, `test-copy`, `release`, `release-note`,
`update-ghostty`.

## Conventions & constraints

- **No em-dashes in any string a user reads** — UI copy, notifications, the
  model prompts and what they are told to generate. Comments and commit
  messages are exempt. See the root `CLAUDE.md`.
- **Main-thread only** for everything Wortel owns; only libghostty callbacks
  cross threads, and they marshal to main immediately. `TelemetryClient` is the
  one deliberate exception: it is an actor, because it is the only code of the
  app's own that talks to a server (a browser tab's web view does its own
  fetching, a PDF's too) and must never make the terminal wait. `SerialGate`
  (`GitService.backgroundStatus`) is the other: a queue that lets background
  `git status` scans run one at a time app-wide, holding no state of Wortel's.
  `SurfaceAccessibilityWatch` is the third: the pty's output handler and
  libghostty's scrollbar action call it on their own threads, because a hop to
  main per read is what a terminal under `cat` can't afford. It holds two
  values behind a lock and throttles to one main-thread hop a quarter second.
  The fourth is computation fanned out over the cores for one call: ⌘P's
  `FileMatch.rank` and `FileListing.walk` share a result box (and the walk a
  lock) between their workers, and keep nothing once the call returns.
  The fifth is mark-up's pictures: `MarkupStore.queue` draws the marks onto
  the picture of the whole, encodes and writes every PNG and the details
  file, and sweeps old notes, one at a time and in order, so a copy never
  waits on an encoder. A `MarkupCanvas` is filled on main and then handed to
  that queue whole; nothing touches it on main after the hand-over, and the
  result comes back to main to go on the clipboard.
  The sixth is a PDF's ⌘F (`PDFPreviewCoordinator.search`): a queue of its
  own holds a `PDFDocument` parsed from the file's bytes for searching and
  nothing else, a lock guards which search is current, and the matches come
  back to main as page numbers and ranges.
  The seventh is a voice call's recording (Debug's Record This Call,
  `VoiceRecorder`): the microphone's tap copies each buffer speech
  recognition is fed into a ring made once, under a lock, and
  `VoiceRecorder.queue` drains it into the audio file, writes the events
  beside it, and sweeps old recordings, one at a time and in order. A full
  ring drops audio, counted, rather than growing; the events come from main
  as finished lines, and nothing of the call's state is touched there.
  The eighth is a voice call's Smart Turn (`VoiceTurnDetector`): the
  microphone's tap copies the same buffers into a ring made once, under a
  lock, and a queue of its own (`sh.wortel.voice-turn-detector`) loads the
  model and runs it on a stretch of that ring when main asks, one at a
  time and in order. Only a probability and its timings come back to main;
  nothing of the call's state is touched there.
  The ninth is a voice call's recogniser input (`VoiceRecogniserInput`,
  `VoiceListener.recogniserInput`): the microphone's tap hands each buffer
  to the input in a lock that main sets, so another recogniser can take
  its place mid-call, and the input keeps, under a lock of its own, where
  in the fed audio its first buffer began, which main reads to place the
  recogniser's results. Nothing else of the call's state is touched there.
  The tenth is a voice call's speech engine (`VoiceSpeechEngine`): a piece's
  text goes from main to the engine's own thread (Apple's synthesizer's
  queue, or a detached task for Supertonic 3 with the model in FluidAudio's
  actor), and its sound comes back through `VoicePieceOutput`'s closures,
  gathered into 100 ms chunks there by a chunker that belongs to that one
  piece, then handed to main with the call's generation. Only the text, the
  chunks, word marks and a fixed-word failure cross; the speaker's state
  is touched only on main, and a piece's end is claimed once under a lock,
  so a cancel or a timeout and the engine can't both end it.
  The eleventh is a downloaded recogniser hearing a call
  (`NemotronRecogniser`, `ParakeetRecogniser`): its input (the ninth's)
  turns each buffer into floats and adds them to a feed under a lock
  (`VoiceSampleFeed`), on the microphone's thread; a loop on main takes
  them, gives them to the model, which works in FluidAudio's actor, off
  main, and reads back its text and token times there (Parakeet: a copy of
  the turn's samples so far, read again every quarter second). Parakeet's
  model is loaded in a detached task, holding nothing of Wortel's. Only
  samples go in and text and times come out; the stretch, its counts and
  every result are main's.
  The twelfth is the voice's download (`VoiceSetup`): the free space on the
  data folder's volume is read in a detached task, which holds nothing of
  Wortel's and hands back a number; the downloads themselves are
  FluidAudio's, off main, their progress coming back to main as a
  fraction. The path monitor a waiting download reads (`VoiceConnection`)
  runs on the main queue, and the progress is coalesced under a lock on
  FluidAudio's thread so only steps of 0.2 % reach main.
  The thirteenth is a voice call's audio set-up (`VoiceAudio.buildOffMain`):
  turning voice processing on, preparing and starting the engine take
  0.8 s each, so they run on a queue of their own
  (`sh.wortel.voice-audio-build`) while main waits for them. The engine is
  the queue's until it is back (`buildingOffMain`): main leaves the player
  alone meanwhile, and a device change or a let-go is held and replayed
  once it is back. `VoiceTonePlayer`, the ring's own engine, stays on main.
- **Nothing about the user's work leaves the machine.** Wortel reports anonymous
  feature usage (`Wortel/Telemetry/`, opt-out, `docs/telemetry.md`) and that is
  the whole of it. No case in `TelemetryEvent` takes a `String`, which is what
  makes "could this leak a repo name" a question the compiler answers rather
  than one you have to audit. Adding a `String` parameter to any event is the
  change that breaks the promise on wortel.sh/privacy; if a question needs a
  value that is not a small closed set, the answer is a bucket or no event.
- Deliberately **feature-minimal**: a short Settings window (see
  `docs/architecture/settings.md` before adding a row), no user-config
  loading. The
  *terminal* has no tabs and no splits of its own: sessions are Wortel's tabs,
  and libghostty's tab/split actions still return `false`. The tabs and the
  splits that hold them are all Wortel's (see **Tabs and the workspace**),
  not libghostty's. Everything beside the sidebar is one tree of splits, and
  the side column and the strip are two of them, the ones Wortel opens for
  you: there is no separate pane for either. Splits came out in
  2026.50.1, after betas from 2026.48.2 (`../docs/decisions.md`, 2026-11-26).
- Resources are shipped as **folder references** (`Resources/terminfo`,
  `Resources/ghostty`) landing in `Contents/Resources/`; the Zig core locates
  them via the `terminfo/78/xterm-ghostty` sentinel. Don't restructure those
  paths.
- `GHOSTTY_BIN_DIR` points at `Resources/ghostty/bin`, which holds one small
  `sh` script named `ghostty` that answers `+ssh-cache` (the only `ghostty`
  command the integration runs). Without it the "terminfo already installed on
  this host?" check always failed, so every `ssh` reinstalled it, printed a
  setup line and left a `/tmp/ghostty-ssh-*` directory. The cache is
  `ssh-terminfo-hosts` in the data folder, 30-day entries, each with a
  checksum of the bundled terminfo, so a new entry reaches hosts already set
  up (the integration's remote step always runs `tic`). Keeper-spawned
  shells only: the exec fallback gets whatever libghostty sets.
- `GhosttyRuntime` init pins config loading to the bundle only — never
  `ghostty_config_load_default_files` (leaks the user's real config) or
  `load_cli_args` (reads Xcode debug flags on macOS).
