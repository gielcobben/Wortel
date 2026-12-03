# Code quality: the baseline

What the code's quality measures as, where each number came from, and what
holds it from getting worse. Measured 2026-12-01 on `main` at `8ad88b4b`.
Every number has the command that made it; run it again rather than trust
the number. Paths are relative to `macos/`.

Quality here means two things, and only these: fewer bugs reach people, and
a change costs less to make. Neither is style. Nothing below asks for a
reformat, and the linter has no style rule.

## What the numbers say, in short

- **Bugs come from a few files.** Fifteen files take most of the churn and
  most of the bugs. `Sessions/SessionManager.swift` alone (6,631 lines,
  197 commits since July) is blamed by fixes for 112 earlier commits, 87 of
  which reached a release before they were fixed.
- **Those files cannot be tested.** 12 of the 15 hotspots are not compiled
  into `WortelTests` at all: the test target is a list of files
  (`project.yml`), and the list holds the pure parts. The app files that
  are in it are 85% covered. The ones that cause the bugs are 0%.
- **CI never built the app.** `check.sh` ran the tests, and the tests
  compile 151 of the app's 252 files. It builds the app now, and the first
  run showed what that had hidden: since 2026-09-29 the app needs the
  macOS 27 SDK, and CI ran Xcode 26.6, which cannot build it. CI is on the
  `xcode-27` image now.
- **The compiler checks little of the threading.** Swift 5 mode with
  `targeted` concurrency checking gives 55 warnings. `complete` gives 317,
  and Swift 6 mode 74 errors. Nearly all are about isolation and Sendable,
  which is the class of bug in half the incidents.
- **The field cannot judge a release yet.** No `app_crashed` and no
  `app_hung` event has ever arrived. Since crash reporting shipped
  (2026.46.5) there were 66 launches from a handful of people, 9 after an
  unclean exit. A beta's verdict from this is noise; see "Field data".

## Hotspots

Revisions since 2026-06-01 (non-merge commits that touched the file) times
its total cyclomatic complexity, the hotspot method of *Your Code as a
Crime Scene*. Complexity is lizard's, summed over the file's functions;
"worst" is its most complex function.

```sh
lizard -l swift --csv Wortel WortelKeeper WortelCLI > /tmp/lizard.csv
scripts/quality/history.py --complexity /tmp/lizard.csv
```

| # | File | Revisions | Lines | Complexity (total / worst) | In tests |
| --- | --- | --- | --- | --- | --- |
| 1 | Sessions/SessionManager.swift | 197 | 6,631 | 1,476 / 63 | no |
| 2 | AppDelegate.swift | 176 | 2,776 | 639 / 71 | no |
| 3 | Ghostty/SurfaceView.swift | 79 | 2,442 | 496 / 24 | no |
| 4 | Git/GitPanelModel.swift | 78 | 1,904 | 466 / 22 | no |
| 5 | UI/ContentView.swift | 112 | 2,063 | 278 / 14 | no |
| 6 | UI/SidebarOutlineView.swift | 51 | 2,047 | 468 / 34 | no |
| 7 | Browser/BrowserTabs.swift | 37 | 1,819 | 413 / 27 | no |
| 8 | Git/GitService.swift | 43 | 1,446 | 258 / 15 | 91% |
| 9 | Ghostty/GhosttyRuntime.swift | 58 | 1,050 | 160 / 35 | no |
| 10 | UI/TitleBars.swift | 65 | 857 | 132 / 9 | no |
| 11 | UI/SideTabStrip.swift | 40 | 926 | 194 / 15 | 54% |
| 12 | CLI/WortelCLIService.swift | 33 | 875 | 192 / 25 | no |
| 13 | UI/BottomStrip.swift | 37 | 676 | 171 / 23 | no |
| 14 | Sessions/Session.swift | 71 | 599 | 79 / 15 | no |
| 15 | Sessions/WorkspaceTabs.swift | 20 | 817 | 243 / 28 | 98% |

Of the app's 4,725 functions, 108 are above complexity 15; 15 of those are
in `SessionManager`, whose worst (63) and `AppDelegate`'s (71) are the two
most complex in the app.

### What changes together

Pairs that change in the same commit most of the time (both files with at
least 10 revisions, at least 8 shared; degree is shared over the mean of
the two). A high degree across folders is a seam in the wrong place.

| A | B | Shared | Degree |
| --- | --- | --- | --- |
| Keeper/KeeperConnection.swift | Keeper/KeeperProtocol.swift | 10 | 67% |
| CLI/WortelCLIService.swift | CLI/WortelCommand.swift | 19 | 64% |
| Markup/MarkDrawing.swift | Markup/MarkupOverlayView.swift | 12 | 63% |
| Ghostty/GhosttyRuntime.swift | Ghostty/SurfaceView.swift | 38 | 55% |
| Sessions/Session.swift | Sessions/SessionStore.swift | 30 | 54% |
| UI/BottomStrip.swift | UI/MainSplitViewController.swift | 25 | 51% |
| AppDelegate.swift | MainMenu.swift | 63 | 50% |
| CLI/WortelCommand.swift | Telemetry/TelemetryBridging.swift | 10 | 48% |

`AppDelegate` and `MainMenu` changing together 63 times is the menu's
actions living in the app delegate. The CLI's commands and telemetry
changing together is each command reporting itself by hand.

## Where bugs came from

A fix commit is one whose message has a word of fixing in it (`FIX_WORDS`
in `scripts/quality/history.py`: fix, bug, crash, hang, leak, regress,
broke, no longer, deadlock, race, wrong, stale, lost, garbled, blank). The
lines a fix changed are blamed in the commit before it, and the commit that
last wrote such a line is counted as one that introduced a bug (the SZZ
algorithm, 2005). Blank and comment-only lines are left out.

```sh
scripts/quality/history.py --complexity /tmp/lizard.csv --json /tmp/history.json
```

- 311 of 709 commits that touched the app's Swift read as fixes. Of a
  random 30 of them, read by hand on 2026-12-01, 22 were fixes and 8 were
  features or polish whose message used one of the words: **precision about
  73%**, so read every count below as roughly three quarters true.
- 285 fixes could be traced; 26 only added lines, which SZZ cannot follow.
- They blame 450 distinct earlier commits. 344 of those were in a release
  (a commit that changed `releases/BUILD`) before the fix was: those are the
  bugs that reached people.

| File | Fixes touching | Commits blamed | Reached a release | Blamed / revisions |
| --- | --- | --- | --- | --- |
| Sessions/SessionManager.swift | 80 | 112 | 87 | 0.57 |
| AppDelegate.swift | 86 | 84 | 60 | 0.48 |
| Ghostty/SurfaceView.swift | 52 | 43 | 37 | 0.54 |
| UI/ContentView.swift | 36 | 42 | 36 | 0.38 |
| UI/MainSplitViewController.swift | 28 | 42 | 35 | 0.69 |
| UI/TitleBars.swift | 26 | 41 | 24 | 0.63 |
| Ghostty/GhosttyRuntime.swift | 39 | 39 | 33 | 0.67 |
| Git/GitPanelModel.swift | 37 | 34 | 25 | 0.44 |
| MainMenu.swift | 29 | 29 | 28 | 0.37 |
| Sessions/Session.swift | 30 | 15 | 11 | 0.21 |

The last column is how often a commit to that file later needed fixing.
`GhosttyRuntime`, `MainSplitViewController` and `TitleBars` are smaller than
the top two and worse per change: the code where AppKit, libghostty and
layout timing meet.

## The incidents, by kind

Each entry in `../docs/incidents.md` by what failed, and the files its fix
touched (from the commits the entry cites).

| Kind | Incidents | Files |
| --- | --- | --- |
| Saved state lost or overwritten | 07-22 resume marker, 09-29 empty save, 09-30 stale write-back, 10-08 lost resume | SessionManager, SessionStore, AgentResumeStore, Session, InstanceLock |
| A session outliving its terminal | 09-17 paste modes, 10-07 kill and replay, 10-08 keeper killed, 10-21 replay dropped modes, 11-19 screen in pieces | Keeper/*, TerminalModes, ReplayBuffer, SessionManager, SurfaceView, GhosttyRuntime |
| The main thread blocked | 10-07 replay on main, 11-25 path walk | GhosttyRuntime, PtyHost, TerminalLink, PathWalk |
| Memory across the C boundary | 11-17 read_text leak, 11-17 freed layer | SurfaceView, GhosttyRuntime |
| Guessing from the screen | 08-05 idle dots, 10-27 colour as name, 11-09 Codex wave | AgentActivity, SessionManager, AppDelegate, SurfaceView |
| Paths not counted | 10-20 and 11-19 appearance, 11-19 side column | GhosttyRuntime, SurfaceView, the terminal pane |
| What a shell is given | 08-08 `wortel` opened the app | GhosttyRuntime (shell integration) |
| Release, signing, testing setup | 07-08, 07-30, 08-09 twice | scripts and process, not the app's code |

Eighteen of the 22 are in the app's code. Of the 16 whose fix commit is
cited or could be found, 13 touched `SessionManager`, `SurfaceView` or
`GhosttyRuntime`; the other three are the keeper's protocol and replay and
the path walk. The two largest kinds, saved state and a session outliving its terminal, are both
about state that crosses a boundary (a file, a process, a quit) and a thread.

## Field data

PostHog, project Wortel, 2026-12-01. `app_crashed` and `app_hung` per
release, symbolicated with `scripts/symbolicate.sh`:

- `app_crashed`: none, ever. Sent since 2026.46.5.
- `app_hung`: none, ever. Sent since 2026.48.1. The one hang known (2026.47.4,
  the path walk above) came by mail before it shipped.
- `app_launched.previous_exit` since 2026.46.5: 66 launches, 9 `unclean`,
  0 `crashed`, 0 `hung`. `unclean` with no report means the run ended
  without quitting and without a crash or hang report: a force quit, a
  kill, a power loss, or an update's relaunch.

| Version | Launches | People | Unclean |
| --- | --- | --- | --- |
| 2026.46.5 | 4 | 2 | 1 |
| 2026.46.6 | 9 | 4 | 0 |
| 2026.47.1 | 4 | 3 | 0 |
| 2026.47.2 | 14 | 4 | 4 |
| 2026.47.3 | 2 | 2 | 0 |
| 2026.47.4 | 26 | 9 | 4 |
| 2026.48.1 | 4 | 4 | 0 |
| 2026.48.4b1 | 3 | 2 | 0 |

At these numbers one person's bad afternoon moves a release's rate by 30
points. Per active user, crashes and hangs cannot tell a better build from a
worse one yet, and the plan should not wait on them to say so. Until they
can, the verdict on a change is the measures that do not need users: the
counts held below, a regression test that fails on the old code, and the
mutation score. The field numbers are kept here so they can be compared
once there are enough launches to mean something (a few hundred a release).

## The compiler

Clean builds of `Wortel` (app, CLI, keeper) and `WortelTests`, each from a
generated copy of the project with only the project-level Swift settings
changed, so packages keep theirs. Diagnostics in Wortel's own Swift only,
counted once per target, file, line and message:

```sh
# from macos/; the script builds three projects into the scratch folder you give it
scripts/quality/compiler-modes.sh /tmp/wortel-modes
scripts/quality/diagnostics.py /tmp/wortel-modes/<mode>/*.log
```

| Mode | Target | Warnings | Concurrency | Errors |
| --- | --- | --- | --- | --- |
| today: Swift 5, `targeted` | Wortel | 31 | 26 | 0 |
| | WortelKeeper | 1 | 1 | 0 |
| | WortelCLI | 0 | 0 | 0 |
| | WortelTests | 23 | 21 | 0 |
| Swift 5, `complete` | Wortel | 172 | 167 | 1 |
| | WortelKeeper | 7 | 7 | 0 |
| | WortelCLI | 0 | 0 | 0 |
| | WortelTests | 138 | 136 | 1 |
| Swift 6 | Wortel | 109 | 102 | 38 |
| | WortelKeeper | 6 | 5 | 2 |
| | WortelCLI | 0 | 0 | 0 |
| | WortelTests | 99 | 95 | 34 |

`WortelTests` compiles many app files too, so its count overlaps the app's.
The `complete` error is one (`BrowserPDF.Fetch` no longer conforms to
`WKDownloadDelegate`), and an error stops that module's later stages, so the
counts in the two stricter modes are at least what they say. The Swift 6
errors are concentrated: 18 in one test file (`WorktreeCleanupTests`), then
`StoredHeight`, `GhosttyRuntime`, `AgentFiles`, `MarkupSession`,
`GitService`. Under `complete`, `GhosttyRuntime` (42), `DiffView` (30),
`SurfaceView` (13) and `Hibernation` (12) carry most of the warnings.

The most common warning today: a non-Sendable closure handed where a
Sendable one is expected (18), then a captured `var` read from concurrent
code (9), then main-actor state read from a nonisolated place (9).

## Tests

```sh
xcodebuild -project Wortel.xcodeproj -scheme WortelTests test -enableCodeCoverage YES -resultBundlePath /tmp/cov.xcresult
xcrun xccov view --report --json /tmp/cov.xcresult
```

- 2,137 tests, 1 skipped on this Mac, 0 failures (156 s) in the
  coverage run.
- Skipped by design where the tool is missing: fish
  (`ShellIntegrationAgentMarkerTests`), a real agent binary
  (`KeeperAgentTests`), root, Reduce Motion.
- Left out of CI only: `KeeperTerminalProtocolTests`, the keeper attach
  race under load (`.github/workflows/macos.yml`), open since 2026-11-23.
- Coverage of the 151 app files the tests compile: 23,067 of 27,156
  executable lines, 85%. The other 101 app files, the hotspots among them,
  are not measured because they are not built.

Hotspot coverage, of those that are compiled: `GitService` 91%,
`WorkspaceTabs` 98%, `SideTabStrip` 54%, `SessionStore` 81%,
`AgentResumeStore` 71%, `KeeperProtocol` 65%, `KeeperConnection` 4%.

### Under the sanitizers, and run again

Eight full runs of `WortelTests` on 2026-12-01: one with coverage, four
plain, one each under Address Sanitizer, Main Thread Checker and Thread
Sanitizer (`halt_on_error=0`, so one report does not end the run).

```sh
xcodebuild … -scheme WortelTests test -enableThreadSanitizer YES     # TEST_RUNNER_TSAN_OPTIONS=halt_on_error=0
xcodebuild … -scheme WortelTests test -enableAddressSanitizer YES
TEST_RUNNER_DYLD_INSERT_LIBRARIES=$(xcode-select -p)/usr/lib/libMainThreadChecker.dylib xcodebuild … test
```

- **Address Sanitizer:** no report.
- **Main Thread Checker:** no report. It was loaded (`DYLD_PRINT_LIBRARIES`
  showed it, and showed that an Xcode test run already inserts it, so every
  plain run checks this too).
- **Thread Sanitizer:** 8 reports, in two places.
  - `Files/FileMatch.swift:127-128`, ⌘P's ranking: every worker of
    `concurrentPerform` assigns `box.tops[chunk]` and
    `box.survivors[chunk]`, which is a modifying access to one array
    property from many threads at once. Each writes its own slot, so it
    works today; by Swift's rules it is a data race, and the compiler may
    one day make it a wrong answer. Real, in the app.
  - `Processes/ProcessExitWatch`, `ProcessTable.swift:365-380`: `fired`
    and `source` read and written from two threads, so the handler can run
    twice. Only under the tests, which hand it a concurrent queue; the app
    gives it `.main` (`KeeperConnection.swift:157`), where nothing races.
    The type does not say it needs a serial queue.
- **Layout conflicts:** Xcode reports Auto Layout's "Conflicting
  constraints detected" as a test warning. 40 tests raised it, 489 times in
  one run: 30 in `MarkupOverlayTests`, 9 in `TabStripTests`, 1 in
  `MarkupPDFTests`. Each is a view whose constraints cannot all hold, so
  AppKit breaks one of its choosing. 2026-12-03: 9, all in
  `TabStripTests`. Mark-up's were one cause, its bar's buttons laid out by
  frame while keeping their 28 pt size constraints (`MarkupNoteBar.byFrame`
  lets them go), and `MarkupPDFTests`' went with the 1x page fix.
- **Run again:** two tests failed once each and passed the other seven
  times. `ShellIntegrationAgentMarkerTests.testZshKeepsAStoppedAgentsMarker`
  (a plain run: the marker was cleared where it should have been kept) and
  `KeeperAgentTests.testPiSurvivesTheAppDisappearing` (under Thread
  Sanitizer's slowdown: "the agent produced no output at all"). Both drive a
  real shell or agent with timeouts. `KeeperTerminalProtocolTests`, skipped on
  CI for its race under load, passed all eight times here.

## What holds the numbers

`../scripts/check.sh macos` builds the app, runs the tests, then
`scripts/quality/ratchet.py` compares what it found with
`quality-baseline.json`:

- **Compiler warnings** in Wortel's own Swift, per target and file. Per
  file because an incremental build prints only the warnings of the files
  it compiled: a file it skipped shows none and can only pass. Another
  Xcode warns about other things, so warnings and runtime issues are held
  only under the Xcode major version the baseline came from (27); CI picks
  the newest Xcode on its runner, and says so when it is another.
- **SwiftLint findings** per rule, for the rules in `.swiftlint.yml`.
- **Tests with a runtime issue** per test class (the layout conflicts
  above), from the test log. A fall is written only from a run of all the
  tests.
- **Periphery's unused declarations** in Wortel's own code, per file, read
  from the index store the two builds leave. 54 today; of 10 checked by
  hand, 6 have no caller at all (`GitRepoModel.jumpToHead`,
  `ProcessMonitor.stopSampling` and four more), 1 is unused on purpose
  (`Updater.checkCallbacksAreOurs`, which only has to compile), 3 have a
  name that also appears elsewhere, not read further.

A count may fall; `RATCHET_LOWER=1 ../scripts/check.sh macos` writes the
lower numbers, a warning's only for a file the build compiled. A count may rise only by editing the
baseline by hand, which the reviewer sees. On CI a missing SwiftLint fails
the run; on a Mac without it the lint counts are skipped with a note.

Homebrew's Periphery formula is deprecated and is disabled on 2027-08-12;
before then CI needs Periphery from its own release instead
(`.github/workflows/macos.yml`).

### When the ratchet stops you

Fix what it names; the numbers it compares against are main's. Three things
that are not obvious (2026-12-10):

- **The warnings themselves.** `check.sh` removes its logs when it ends,
  failed or not. Touch the files the ratchet names and build again; an
  incremental build prints the warnings of exactly those files.
- **Periphery's findings for one file.** Run the scan the ratchet runs,
  `periphery scan` with `PERIPHERY_ARGS` from `ratchet.py` and
  `--index-store-path <DerivedData>/Index.noindex/DataStore`, and look for
  the file in its output.
- **A runtime issue only CI sees.** CI's runner runs the tests at Utility
  priority, so a high-priority queue waiting on the test thread is a
  priority inversion there and nowhere else. Reproduce it with
  `taskpolicy -c utility xcodebuild ... test`, or the whole check with
  `taskpolicy -c utility ../scripts/check.sh macos`. In a test, wait by
  polling a flag behind a lock rather than on a semaphore the other side
  signals (`PtyHostCloseTests`).

### The SwiftLint rules

Each one finds a bug, not a style. Nothing else is on, and the code is not
reformatted.

| Rule | Why | Today |
| --- | --- | --- |
| `force_try` | a thrown error becomes a crash | 3 |
| `force_cast` | a wrong type becomes a crash | 4 |
| `unowned_variable_capture` | a capture that outlives its object is a crash, where `weak` is a nil | 1 |
| `discarded_notification_center_observer` | a block observer nobody keeps can never be removed | 2 |
| `unhandled_throwing_task` | a `Task` that throws drops the error unseen | 0 |
| `identical_operands`, `duplicate_conditions` | a comparison or branch that can never be what it reads as | 0 |
| `duplicated_key_in_dictionary_literal` | the first value silently lost | 0 |
| `unused_setter_value` | a setter that ignores what it was given | 0 |
| `self_in_property_initialization` | `self` there is not the instance | 0 |

## The plan

Ranked by bugs prevented times change cost saved, over effort, each scored 1
to 5 from the numbers above. The scores are judgement; the inputs are not.
Decided with the owner on 2026-12-01.

| # | Work | Bugs | Cost saved | Effort | Score |
| --- | --- | --- | --- | --- | --- |
| 1 | Saved state and resume out of `SessionManager` into tested value types, with a test per incident and property tests on the session file and the keeper's wire | 5 | 4 | 3 | 6.7 |
| 2 | `SWIFT_STRICT_CONCURRENCY=complete` everywhere (one error to fix), the ratchet holding its warnings; `WortelCLI` to Swift 6 now, `WortelKeeper` after its two errors, the app file by file | 3 | 1 | 1 | 3.0 |
| 3 | The terminal boundary: what `GhosttyRuntime` and `SurfaceView` decide (size, appearance, a freed surface) into tested types | 4 | 3 | 4 | 3.0 |
| 4 | Agent signals out of `SessionManager` (activity, busy, OSC 7501, attention) | 3 | 3 | 3 | 3.0 |
| 5 | The two races: `FileMatch.rank`'s shared arrays, `ProcessExitWatch` made safe on any queue; Thread Sanitizer on CI weekly | 2 | 1 | 1 | 2.0 |
| 6 | The keeper attach race under load (open, skipped on CI) | 4 | 2 | 4 | 2.0 |
| 7 | Menu actions out of `AppDelegate` (63 commits shared with `MainMenu`) | 2 | 3 | 3 | 2.0 |
| 8 | The 40 tests with Auto Layout conflicts (9 left, in `TabStripTests`, 2026-12-03) | 1 | 1 | 2 | 0.5 |
| 9 | Periphery's 54 unused declarations | 1 | 1 | 2 | 0.5 |

The decisions behind it:

- **Code gets under test by taking its pure parts out**, into small types
  `WortelTests` already compiles, not by hosting the tests in the app (every
  test would launch libghostty, Metal and a shell) and not by a framework
  split (a move across every hotspot at once). The big files shrink as each
  slice leaves.
- **The compiler goes to complete checking now**, with the ratchet holding
  what it finds; Swift 6 comes per target, the smallest first.
- **`SessionManager` is cut at saved state and resume first**: the largest
  kind of incident, and where the session file is read.
- **The verdict on a slice is what needs no users**: each incident's test
  failing on the code before its fix, the mutation score of the module, the
  ratchet's counts, and over months the rate at which commits to a hotspot
  need fixing (`history.py` again). Crashes, hangs and unclean exits per
  launch stay recorded in "Field data" and are read as a verdict only past a
  few hundred launches a release.

## Slice 1: saved state and resume (2026-12-01)

What a save records about a session's agent and what the next launch makes
of it left `SessionManager` for `SavedAgent` (`Wortel/Sessions/SavedAgent.swift`),
compiled into `WortelTests`, with the process table, the clock and the
agents' conversation records passed in. `SessionStore` took the 2026-09-29 rule
(no save before the file is read) from `SessionManager`, so it holds for any
caller. Behaviour is otherwise unchanged, with one fix below.

**Each incident's test fails without its rule.** The commits before the
fixes cannot build these tests (the types they call are new), so
`scripts/quality/incident-rules.py` takes each rule out of today's code,
runs that incident's test and expects it to fail, then runs them all with
every rule in place:

| Incident | Rule | Without it |
| --- | --- | --- |
| 2026-07-22 | the agent running at quit is saved | fails |
| 2026-09-29 | nothing is saved before the file is read | fails |
| 2026-10-07 | a crash's newer run does not take the saved conversation | fails |
| 2026-10-10 | an owed resume survives the next save | fails |
| 2026-10-10 | an agent that ended with its shell is saved (logout) | fails |
| 2026-11-20 | a conversation never written starts afresh | fails |

**Property tests** (`Seeded`, 200 cases each by default;
`TEST_RUNNER_WORTEL_TEST_SEEDS=100000 xcodebuild … test` for more): the session file round trip, damaged files, one odd field in one
session (`SessionFileTests`); the keeper's channel cut anywhere, any bytes,
headers, commands and replies round trip, damaged lines
(`KeeperWirePropertyTests`).

**What they found:** any optional field of a type this build doesn't expect,
in any one session, made the whole `sessions.json` unreadable, and the app
started with no sessions. Every field but the id is now read leniently. The
round trip also showed the one migration the decoder makes on purpose
(`lastConversationID` taken from the running conversation), which the test
now names. The keeper's wire held for every case.

**Mutation testing** (Muter 17, `scripts/quality/mutate.sh`, the files'
own test classes):

| File | Before | After |
| --- | --- | --- |
| `SavedAgent.swift` (the rules, in `SessionManager` before) | not compiled into any test: 0 | 7 of 7 killed, 100% |
| `SessionStore.swift` | 10 of 21 killed, 47% | 13 of 22 killed, 59% |

The first pass after the change left three mutants alive that a test can
see (the default shell check, the scheduled save's debounce, the error kept
for the log); each has a test now. The nine still alive are not reachable by
a test: two remove log lines, and seven change one of the three overlapping
conditions that recognise a missing file, where for every error Foundation
gives here another condition answers the same.

**What moved in the baseline's numbers:** `SessionManager` went from 6,631
to 6,536 lines and from 1,476 to 1,450 total complexity (26 fewer: 27 left,
1 is the adapter that hands a session's fields over). `SavedAgent` holds them
at 36, every branch under test. A small first cut, and
the one the incidents pointed at. The verdict on it over time is the
"Where bugs came from" table run again: commits to these files that later
need a fix.

**Found by the review, fixed after it (2026-12-03):** the `/code-review
max` of this slice found that an agent's launch folder was not saved.
`toSave` knew it (the marker's `cwd`), `PersistedSession` had no field for
it, and `restore` used the session's folder. In bash, which reports the
folder only at a prompt, `cd ~/proj && codex` in a session at `~/a`, then a
quit and a launch (or an archived session restored), looked for the
conversation in `~/a`, found none, and started Codex afresh, in `~/a`. Pi the
same; Claude looks in every project folder, and zsh and fish report the
folder on every change. It was so before this slice (the logic moved
unchanged). Now the session file keeps `runningCwd`, `restore` looks there,
and a fresh shell that is to bring an agent back starts there
(`SavedAgent.shellFolder`), as one after a lost keeper already did.
`incident-rules.py 2026-12-03` shows both tests fail without the change.

With real Codex (0.172), from a session file as such a quit leaves it and no
keeper: the build without the change started plain `codex` in `~/a`, a new
empty conversation; the build with it started `codex resume <id>` in
`~/proj`, and the conversation came back. The bash half (typing the `cd`)
could not run here: macOS's own `/bin/bash` is 3.2, which does not read the
`ENV` file the integration is injected through (`--posix`, checked outside
Wortel too), so it gets no integration at all: no marker, no busy state, no
resume. Ghostty documents `/bin/bash` as unsupported for the same reason.
The bug needs a newer bash, from Homebrew or elsewhere.
