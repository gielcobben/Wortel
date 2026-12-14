# Settings

Part of the app's architecture record; the index is in `macos/AGENTS.md`.
Paths are relative to `macos/`.

**Settings** (`Wortel/Settings/`) is one small window on ⌘, (Wortel ▸
Settings…). Until 2026-11-18 Wortel had none, on purpose; `docs/decisions.md`
has the reversal and why.

## What a row is for

A row is for something **decided once that truly differs per person**. Before
adding one, each of these has to be answered:

1. **Can the app know the answer?** Then it gets no switch.
2. **Is it flipped while working?** Then it is a checkmark in the View menu
   (Sort Unread First; and, until the splits of 2026-11-26,
   which side the column is on), as Finder keeps its
   sorting there.
3. **Is it about how the terminal looks or types?** Then it is decided in
   `Resources/wortel.conf`, which is read-only inside the app and cannot grow
   keys. Font size is ⌘+ and ⌘−.
4. **Who differs, and why?** If the honest answer is "someone might want it",
   it is not a row.

A row that survives gets a dated line in `docs/decisions.md`.

## The rows

| Row | Stored in | Read by |
| --- | --- | --- |
| New sessions start with | `AppSettings.newSessionCommand`, `sessions.newSessionCommand`, empty unless set | `SessionManager.makeSession`, through `SessionStart` |
| Start folder | `AppSettings.startFolder`, `sessions.startFolder`: a folder's path, absent for the home folder | `StartFolder.current` and `.home`, which `SessionManager.newSession`, `newHomeSession` and a terminal beside an agent under `~/Wortel` ask |
| Appearance | `AppSettings.appearance`, `app.appearance`: `system`, `light` or `dark`, System unless set | `AppAppearance.apply`, which sets `NSApp.appearance` at launch and at each choice (`AppDelegate`) |
| Appearance, the switches in its picture | `AppSettings.hiddenSidebarRows`, `sidebar.hiddenTopRows`: the names of the rows hidden (`SidebarTopRow`), none unless set. Also written by a row's right-click, Hide from Sidebar | `SidebarActions`, which leaves a hidden row out, and all of its air when every row is hidden. The menus keep each command and its key |
| Appearance, the order of its picture's rows | `AppSettings.sidebarRowOrder`, `sidebar.topRowOrder`: every row's name, hidden ones too, in order; nothing written until a row is moved, and read whole (`SidebarTopRow.order(from:)`: a name this build doesn't know is left out, a row it lacks goes in after the one it follows in `allCases`) | `SidebarActions` (`shownSidebarRows`) and the picture. Moved by dragging a row in either; a drag in the sidebar moves only the shown rows and leaves a hidden one in its place (`SidebarTopRow.order(_:withShown:)`) |
| Commit box in Source Control | `AppSettings.showsCommitBox`, `git.showsCommitBox`, on unless turned off | `SourceControlPanel` |
| Open local servers in Wortel | `AppSettings.opensServersInDefaultBrowser`, `browser.opensServersInDefaultBrowser`, off unless set; the row binds `opensServersInApp`, its inverse, so the switch is on by default and a choice made under the old wording carries over | `RunningJobsPopover`, and a ⌘-clicked `localhost` link (`AppDelegate`, `onOpenLocalServer`; with no session to hold a tab it opens in the browser either way). A server's right-click menu has the same choice from the other side, Always Open in Browser, checked when the switch is off: there it is an action on one server, and the browser is what it does |
| Update automatically | Sparkle's own preferences, through `Updater.updatesAutomatically` and `setUpdatesAutomatically` | Sparkle |
| Beta updates | `WortelBetaUpdates` in the app's defaults, through `Updater.getsBetaUpdates` and `setGetsBetaUpdates` | `Updater.allowedChannels(for:)`, which Sparkle asks on each check |
| Share anonymous usage data | `TelemetrySettings.isEnabledByUser`, through `Telemetry.setReporting` | `TelemetrySettings.isEnabled` |

On macOS 26 there is a third tab, Voice, holding the voice call
prototype's settings (`docs/voice-call.md`). It is not held to the rules
above: the tab is for trying the call different ways. Since 2026-12-14 it
ships in betas with the call, as it is (the owner's call: testers know a
feature may be unfinished). Before the call leaves its prototype, each of
its rows has to be argued for like any other, and most would go. Its rows are in three boxes, Hearing,
Speaking and Thinking (Speaking starts with the engine, and for Supertonic 3
a row for its model's download, `VoiceModelRow`; Hearing has the same row
under the recogniser for Nemotron's and for Parakeet's. They are the only rows in Settings
that fetch something, and only on their button), and are defaults: a session's language is chosen on
the call's card and kept in the app's defaults by session id, never in the
session file (`docs/decisions.md` at the root, 2026-12-12).

The last three are the Updates tab, and are absent on a build where they can do
nothing (a development build has no updater and never reports): absent, not
greyed. Beta updates shows on every build that updates, so anyone can join
the betas from Settings (since 2026-11-29; before, only a beta build or a Mac
already on the channel had the row). The first launch of a beta build turns
it on, once (`Updater.joinBetaOnce`), so a tester handed a DMG is never asked
to find it, and leaves with the same row. Off on a beta is stored, so the
beta's next launch doesn't join again; off on a regular build removes the
key, so a beta DMG installed later still joins. The usage-data
switch is also in the sidebar's ⓘ, which is where the first-run notice and
the privacy page point.

## Appearance

One row for how the window looks: System, Light or Dark in a switch, and
under it a picture of the top of a Wortel window on the lake that shows the
choice, with a switch on each of the rows over the session list (New, Open,
Search, Settings) to show or hide it (`AppearancePicker.swift`,
`SidebarRowsPicture.swift`). System is the Mac's light or dark, and is what
every Mac had before the row.

- **It sets `NSApp.appearance` and nothing else** (`nil` for System).
  Everything light or dark already follows the app's appearance, by one road
  (`../appearance.md`): the terminals and the theme reports, the keeper, the
  agents restarted to repaint, every layer. A choice here is to them what a
  change of the Mac's is.
- **Applied in `applicationWillFinishLaunching`**, before libghostty starts
  and the keeper is told, so a Mac in light with Dark chosen never shows a
  light terminal first. Checked 2026-12-01 with a copy launched with each
  value saved and a probe in its first session: on a light Mac, Dark
  started dark and Light light.
- **The switch is the app's own** (`ModeSwitch`, the pill of Diff · Source ·
  Rendered), with a glyph before each name (the Mac's half circle, a sun, a
  moon), its three parts sharing the column's width, and a control's 28pt
  high: the field's shape, so the column reads field, switch, picture on
  the same two edges. The row's name sits on the switch's centre line.
- **The picture is the preview.** It follows the app's appearance as
  everything does, so a choice shows in it at once. Three small pictures of
  a window to pick from came first (System as light with dark over its right
  half); with the big picture under them they said the same thing twice, and
  went (2026-12-04). The cost: Light and Dark are no longer seen side by
  side before choosing, and System shows what the Mac is set to now.
- **Named System, not Auto.** The Mac's Auto is its own schedule; this
  follows the Mac whatever it is set to. The line under the name says so.

### The picture and its switches

- **Drawn from the sidebar's own numbers**: the row height, the glyphs'
  axis and the names' column are `SidebarPillRowView`'s and
  `SidebarActionRowView`'s, so the picture follows the sidebar when they
  change. It is drawn at 100%, never scaled (85% was built first and read
  as zoomed out), with 20pt of lake left of the window and above it. Its
  traffic lights and the sidebar's button are where the window has them.
- **The sidebar runs off the right and fades into the box**, and the four
  switches stand on the faded end with their right edge on the column's, in
  line with the page's other switches. Eyes on the rows came first and were
  less plainly a setting. Against the fade, the picture running on to the
  box's edge (it stuck out past the switch above) and the switches beside a
  narrower picture (no longer on their rows) were sketched and turned down.
- **A click on a row flips its switch**, as on every row of the page; a
  hidden row is faint in the picture and gone from the sidebar at once.
- **The glass is a fixed colour** per appearance (light measured off the
  real sidebar at 2x): the material shows the desktop, which a picture in
  another window can't.
- **A row is dragged up or down to move it**, as in the sidebar
  (2026-12-06): the others slide out of its way on the tabs' time and
  curve, hidden rows included, and where it lands is stored. One gesture on
  the row's empty part tells a click (flips the switch) from a drag (more
  than 4pt, as the sidebar's), so the two never compete for a press.
  VoiceOver has Move Up and Move Down on each switch.
- **A hidden row's shortcut still works**, and the line under the name says
  so, under one saying the rows move: "Drag a row to move it. Hide one,
  keep its shortcut."

## New sessions start with

One line, typed into a new session's shell as its first command. Empty is a
plain terminal.

- **Typed as written, never quoted** (`NewSessionCommand`): `claude --model
  opus` is a command and two arguments. It goes into the person's own login
  shell, so their PATH, aliases and functions apply. A control character
  inside it, a second line, or more than `MAX_CANON` bytes is refused with a
  reason under the field and never saved.
- **Saved when editing ends** (Return, leaving the field, picking from the
  menu, switching tab, closing the window), not per keystroke, so ⌘N pressed
  mid-word starts what was last saved. The text being typed lives in
  `SettingsTabState`, not in the field's view, because the field goes away
  with its tab and with the window: whoever takes it away saves it first
  (`commitCommand`).
- **One place decides who gets it**: `SessionStart`, which every way of
  making a session must name, with no default. The app's own ways in pass
  `.preferred`; `wortel new` passes its own line or `.plain`; the session
  made at launch and New Terminal pass `.plain`. `makeSession` reads the
  setting once, when the row is made, and uses the mechanism `wortel new --`
  already had (`Session.startupInput`: the keeper types it before the shell
  has read a byte; a worktree session gets it once git is done).
- **The start is kept under an empty page** (`StartCover`, in
  `Sessions/StartCover.swift`, with its clock in `Ghostty/StartWatch.swift`).
  `Session.ensureSurfaceView` asks for it for any session made with a line
  that will run (one ending in a newline, so not `offerCommand`'s);
  `GhosttyRuntime` grants it when the keeper has just forked the shell and
  typed the line, and the login shell is zsh or bash. Before the first read,
  `SurfaceView.coverStart` holds what is typed (`PtyHost.holdTyping`) and has
  `KeptTerminalFeed` read the output for the start (`StartScanner`, on the
  pty queue, events to the main thread). `SessionManager.refreshAgentActivity`
  says when the marker shows the line is an agent, and the watch reads
  the marker itself once before deciding there is none. Return is caught in
  `keyDown` (`PtyHost.cutHeldTyping`). When the rule ends, typing is
  released or dropped, `afterStart`'s waiters run (a paste, `wortel send`),
  and `TerminalHostViewController` takes its page off. A terminal closed,
  attached to again or left by its shell gives the start up
  (`StartWatch.giveUp`). The
  terminal is in the hierarchy and first responder the whole time. To watch
  one: `log stream --level debug --predicate 'subsystem ==
  "com.gielcobben.Wortel" && category == "session-start"'`. The rule, its
  numbers and what was left out are in `../../../docs/decisions.md`
  (Sessions, 2026-11-24).
- **An agent headed for the home folder gets a folder of its own**
  (`ChatFolder`): `~/Wortel/<day>/<n>`, numbered from 1 each day, made when
  the row is made. Only while Start folder is left at Home (with one set,
  the agent starts in that folder: "Start folder", below). Only for
  `.preferred` with a command set, and only when
  the session would otherwise start in `~`, in `~/Wortel` or in a folder
  under it (so ⌘N beside one makes another); ⌥⌘N included. A plain terminal,
  `wortel new` and anything given a directory are untouched. The reason is
  Claude's trust question, which it never saves for `~`: until
  `~/.claude.json` records `~/Wortel` (or a folder above it) as trusted, a
  Claude session starts in `~/Wortel` itself and Claude asks there once;
  after that every one gets its own folder and is never asked. The session
  is called by its command ("Claude") until the agent names it. Nothing
  made there is ever removed. Only a `~/Wortel` that Wortel made is used (a
  `.made-by-wortel` file in it; one holding only day folders and the
  unedited guide, from the first build, is recognised and marked): a folder
  of someone's own at that path, or at `~/wortel`, is never written to, and
  an agent then starts at home as before. Until `~/Wortel` is trusted, only
  one session waits in it at a time; another gets its own folder.
  `~/Wortel/CLAUDE.md` (written when missing,
  `ChatFolder.guide`) tells the agent to offer `wortel cd` when the work
  turns to a project elsewhere. A test copy keeps its own under its data
  folder. Such a folder only stands in for home, so a plain terminal opened
  from a session in it (a terminal tab, or ⌃⌘N with it selected) starts at
  home, not in `<day>/<n>` (`ChatFolder.terminalDirectory`); a `wortel split
  -- <command>` still runs in the agent's folder. In a project nothing
  changes.
- **New Terminal** (⌃⌘N) is hidden unless the field holds a command, in the
  Session menu (shown and hidden from `AppSettings.onNewSessionCommandChange`,
  as Restart to Update is by the updater), the sidebar's New row's menu
   (its "…" and right-click) and a folder's menu. **New Terminal
  at Home** (⌃⌥⌘N) is the same for ⌥⌘N, in the Session menu and the New
  row's menu.
- **The menu at the field's end** holds the known agents this Mac has, and
  Terminal, which empties the field. It opens under the field at the field's
  width (`MenuAnchor`), and is absent until there is an agent to offer
  (`AgentDiscovery`): the login shell is run once when the window opens,
  whichever tab is in front and however often they are switched, off the
  main thread, with `command -v` between two sentinel lines so nothing its
  startup files print can get in. The question adds `~/.local/bin` to that
  shell's PATH first, as the shell integration does for a session, so what
  runs in a session is what is listed. It has four seconds, counted by the
  discovery itself: the command runner waits for the shell's output to
  close, and a startup file that leaves something running keeps it open. If
  no answer comes, the usual install folders are scanned instead, and while
  one shell is still out no second one is started. The same question is
  asked at launch and when the permissions popover opens, only on a Mac
  where no agent has been seen yet (`Permissions.lookForAgent`); there no
  answer is left as no answer, and the folders are not taken for one.
  Otherwise nothing runs while the window is closed. The names are `AgentCommands`, which a test holds
  against the shell integration's six copies of the same list.

## Start folder

Where a session at Home starts (`Sessions/StartFolder.swift`). Left alone it
is the Mac's home folder, as it always was. The reason, and what was turned
down, is in `../../../docs/decisions.md` (2026-12-05).

- **It stands in for home, and for nothing else.** The session made at
  launch, New and ⌥⌘N (New Session at Home), ⌃⌥⌘N, a new window, ⌘N with
  nothing to inherit, and a terminal opened beside an agent in its folder
  under `~/Wortel` all start in it. So does ⌘N beside a session that was
  born in the home folder (`StartFolder.standingIn`): the session from
  before the setting is the one most people are standing on when they try
  it, and a new one at `~` there would look as if the row did nothing. With
  a start folder set, a session starts at `~` only when a path says so (⌘O,
  `wortel new --cwd`). ⌘N in a folder of the sidebar, or beside a session
  with a directory of its own, starts where it always did. The menu items
  keep their names: "at Home" is wherever you said you start.
- **An agent starts in it too, with no folder of its own.** The folders
  under `~/Wortel` are for Claude's trust question, which it forgets only
  for the home folder (below). Any other folder keeps the answer, so
  `agentFolder` returns the start folder instead of making one, also for ⌘N
  beside an agent already in `~/Wortel`. The session is still called for
  its agent ("Claude") until the agent names it, since every session there
  would share the folder's name; a plain terminal is called for the folder.
- **Filed at the top level, like home.** A session started there is in no
  folder of the sidebar, whether or not a folder's directory covers it: New
  reads as global, and the start folder is a place to start from, not a
  project. That is held in three places that know about home, found by the
  review: `wortel new` run by an agent standing there makes no sidebar
  folder for it (`ChatFolder.isProject(startFolder:)`; a folder inside it
  is a project); a worktree started after the shell `cd`s elsewhere follows
  the shell, as from home (`StartFolder.isHome`, `branchSource`); and the
  start folder never votes for a bare folder's root (`StartFolder.voting`,
  `adoptFolderRoots`), or ⌘N beside a home-born session would have made
  `~/Sites` a folder's root. **Known limit:** these compare with the start
  folder as it is now. A session born in a start folder that was changed
  since is treated as a project, as any folder is.
- **A folder that is gone is kept.** `StartFolder.custom` is nil while the
  path is no folder on disk (an unmounted disk, a rename), so sessions start
  at home meanwhile, and the row says so in the label colour: "This folder
  is not there now. Sessions start at home." The key is not
  cleared: a mounting problem must not look like a lost choice, as with a
  folder's root.
- **Picked, never typed.** The row is a pop-up the shape of the command's
  field over it, with the same arrow in the same place (as Finder's "New
  Finder windows show"): Home, the folder chosen, Choose Folder…, which
  puts the system's panel on the Settings window. So what is stored is
  always a folder that existed. The pop-up shows the folder's name; its
  tooltip has the path. Choosing the home folder itself stores nothing.
- **The welcome offers it on its last page** (`WelcomeModel
  .offeredStartFolder`, `StartFolder.offer`): under the folder to begin in,
  a switch for the folder that one is kept in (`~/Sites` for
  `~/Sites/shop`), off until switched on, saved only when the page's button
  opens the folder. Never offered: the home folder or anything above it,
  Documents, Desktop and Downloads (every new session would stand in a
  folder macOS asks about), a hidden or temporary folder, another disk, the
  folders under `~/Wortel`, and the folder that is the start folder
  already.
- **Not counted.** No event says whether a start folder is set: that would
  be a new property on the privacy page for a row whose use shows in
  nothing else. Add one if the question comes up.

## How it is built

- **`AppSettings`** holds only what is plain `UserDefaults`, is `@Observable`
  so a view follows a change at once, and takes its `UserDefaults` in `init`
  so `AppSettingsTests` can run it on a throwaway suite. Sparkle's and
  telemetry's preferences each have one owner already and are not copied here.
- **The window is drawn as Wortel's own windows are**
  (`SettingsWindowController`): the titlebar row on the window's glass, an
  opaque page under its hairline (`BackdropController`,
  `ChromePaneController`, as the main and preview windows). The row holds
  the two tabs in its middle, **General** (what a new session starts,
  light or dark with the sidebar's rows, the commit box, where servers open) and **Updates** (automatic
  updates, usage data), drawn as every tab in the app is (`SettingsTabStrip`,
  to `SideTabStrip`'s numbers: 28pt, 8pt corners, a glyph and the name, the
  one in front on the band's selection fill). A pill switch like the
  preview's Diff · Source · Rendered was there for an hour and read as a
  control, not as tabs. The window keeps its width and follows the height of
  its rows on the app's motion curve (`SettingsPage.onHeight`). The rows are
  laid over the page from its top and clipped to it, because rows taller
  than a window still growing were centred on it and ran up over the
  titlebar row. Made when asked for and released when closed, so nothing of
  it exists off screen.
- **Why not the system's preferences window.** It was built first and run
  for an afternoon (2026-11-18, commit `37b52e6`): an `NSTabViewController`
  with icon tabs and the system's grouped form. It was correct and felt like
  another app's window beside this one. Before that, one pane with no
  toolbar, which is what the guidelines say for five rows and read as a
  dialog. The owner chose this one after using all three.
- **The page** (`SettingsPage` in `SettingsView.swift`) is the app's type and
  numbers: 13pt names, 12pt grey lines, small switches, and a 28pt field
  with 8pt corners, with the rows that belong together in a box
  (`SettingsBox`: the bottom strip's faint band, 10pt corners, a hairline
  between its rows), as the system groups its own. The page with hairlines
  alone was tried and the boxes were missed. The window is 520pt wide (380
  until 2026-12-04): a row's name and line on the left, its control on a
  280pt column on the right (`SettingsMetrics.controlWidth`) that the field,
  the appearance switch, the picture and the switches share, as System
  Settings lays its rows out. Each row is a name and one
  grey line saying what it does, and a click on either flips the switch
  (`SwitchRow`: the gesture is on the label only, since the switch takes its
  own clicks). A click on the command's name puts the cursor in its field.
- **On a development build the Updates tab stays**, with one line saying
  there is nothing to set, since its two rows are absent there: a window
  whose tabs come and go with the build is a different window to test.
- **It stays open when the last main window is closed**, since that only
  hides the window and the app keeps running (2026-12-11; before, the app
  quit and Settings with it). Only if the last main window were ever really
  gone would it close with it (`AppDelegate.windowClosed`), so as not to be
  all there is of the app.
- **⌘,** is the menu item's. Ghostty binds the same key to opening its config
  file, so `wortel.conf` unbinds it.
- **⌘P lists "Settings"** because it reads the menu bar.
