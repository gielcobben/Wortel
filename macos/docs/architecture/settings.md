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

On macOS 26 there are two more pages, Voice and Speech Models, holding the
voice call prototype's settings (`docs/voice-call.md`). They are not held
to the rules above: they are for trying the call different ways. Since
2026-12-14 they ship in betas with the call, as they are (the owner's call:
testers know a feature may be unfinished). Before the call leaves its
prototype, each of its rows has to be argued for like any other, and most
would go. Voice's rows are in three groups, Hearing, Speaking and Thinking,
with a row at the foot to Speech Models and what the models take; they are
defaults: a session's language is chosen on the call's card and kept in the
app's defaults by session id, never in the session file
(`docs/decisions.md` at the root, 2026-12-12). Thinking is Agent and Model (the owner, 2026-12-14,
for simplicity and consistency; it was one Model menu grouped by agent). Agent:
"Same as the session" (the default), then Claude Code, Pi, Codex, OpenCode and
Gemini CLI, only those that can run here (Pi older than 1.9, a Codex signed in
through the keychain and a Gemini CLI with no key or sign-in file are not
offered). A choice that can't run any more stays shown, with
a line saying why (not installed, the version found and the one needed,
no version, not signed in), and no call starts until it can run or
another is picked: until 2026-12-15 a call fell back as "Same as the
session" does, and at work sent its words to another provider. Model:
the chosen agent's own default first, then its models (Claude Code's
Haiku, Sonnet and Opus; the others' lists as the agent gives them, Gemini
CLI's the models it offers a new session); with
"Same as the session" it holds only "The agent's default", each agent being
on its own. One agent key and one model key (`VoiceCallMindAgent`,
`VoiceCallMindModel`, `VoiceMindStore`), the model cleared when the agent
changes; the one explicit model of before is Claude Code's, with that model
(the menus `VoiceMindModels.agentMenu` and `modelMenu`). Under them, Show
what a call used (`VoiceCallShowsUsed`), off by default: on, a call that is
over keeps its card for 5 s with its new tokens and the agent's own estimate
of the cost (`VoiceCallCard.over`); off, the card closes at once, as before.

### The voice call's models

Nemotron and Parakeet (recognisers) and Supertonic 3 (a voice) are
downloads; Apple's recognisers and voices are not, and need no row. They are
the only rows in Settings that fetch something, and only on their button.
What each row says is `VoiceModelText` (Foundation only, tested); the rows
are `VoiceModelRow` in `Voice/VoiceRows.swift`.

- **With nothing chosen, the pickers show the best one ready here**
  (2026-12-16, `VoiceSetupRules.recogniser` and `engine`): Nemotron and
  Supertonic 3 once they are down and checked at speed, speech recognition
  and Apple's voice until then. The recogniser's key is read as empty
  rather than as speech recognition, so a page open while the voice's
  download ends shows the new default; a pick, Apple's included, is
  stored and stays. With nothing chosen the Language row offers Apple's
  recognisers' languages too, as a call falls back to them for a language
  Nemotron doesn't hear; nothing moves the stored language. Choosing a
  recogniser or an engine no longer cancels another model's download: the
  voice's setup may be fetching it, and Speech Models shows it.
- **Downloading the voice's two models goes through one owner**
  (`VoiceSetup`, `docs/voice-call.md`, "The voice's download"): a
  Download or Try Again on Nemotron's or Supertonic's row reads the free
  space first (5 GB), and its progress is the same the welcome and the
  titlebar show. Parakeet's row fetches on its own.
- **A row is titled with the model's name**, in every state. The first one
  said only its state ("Downloaded") over the licence line, so the one name
  on it was NVIDIA's.
- **Under its picker, while the one chosen is not here**: its size and
  licence and Download; how far, with Cancel; Setting it up for this Mac;
  or why it stopped, with Move to Trash and Try Again. The picker's own line
  adds what a call uses meanwhile ("Until it is here, calls hear with
  speech recognition", or dictation, whichever of Apple's hears the default
  language, as `VoiceRecognition.choose` picks). Once it is ready the row
  goes, and the model is managed on Speech Models.
- **Speech Models is a page of its own** (`VoiceModelsRows`, since
  2026-12-14): every model a call can download, here or not, in one list,
  each with a tile for what it is for (an ear for hearing, a waveform for
  speaking), its name, its state on a tag beside the name, a grey line
  ("For hearing." then its size on disk, what it takes to download, or how
  far, then the licence) and the button that fits: Download, Cancel, Try
  Again, Move to Trash. The tags are In use (on the accent, the one
  loud one, its words white or black by what is readable on the Mac's
  accent: `AccentInk`), Downloaded, Not downloaded, Downloading, Paused,
  Setting up and Stopped (red on a wash of it). The total on this Mac, measured
  (`VoiceModelStorage`, off main, when the page is shown and when a state
  changes), is beside the list's name; every size in whole megabytes. Its
  footnote says Apple's recognisers and voices come with macOS and Smart
  Turn with Wortel, which is why none of them is listed. A page and not
  the foot of Voice: Voice is the longest page, and freeing a gigabyte is
  a different errand from choosing how a call hears. The list replaced On
  this Mac, which showed only the models that were here, and before that a
  model downloaded and then chosen away from was on disk with no row
  anywhere. Until 2026-12-14 the grey line began "In use." or "Not in
  use." on every row, and which one was in use had to be read row by row.
- **Move to Trash** puts the model's folder in the Trash
  (`FileManager.trashItem`; `VoiceModelDownload.remove`, one for each of
  the three models), never deletes it. Trashing the one in use leaves
  the picker where it was: the row under it comes back with Download, and
  the picker's line says what calls use until then. No confirmation: the
  Trash is the undo. A Trash that is refused says so and offers only the
  Trash again.

| State | Under its picker | On Speech Models (after "For hearing." or "For speaking.") |
| --- | --- | --- |
| Not downloaded | "621 MB to download." and the licence; Download | Not downloaded: "621 MB to download.", "Chosen, and used once it is here." when chosen; Download. With files left by a stopped download: "211 MB of 621 MB came down."; Move to Trash too, when not chosen |
| Starting | "Starting the download."; spinner, Cancel | Downloading: the same |
| Downloading | "211 MB of 621 MB."; bar, Cancel | Downloading: the same |
| Waiting for the network | "The download paused: no connection. It continues when you’re back online."; the bar where it stopped, Cancel. It goes on by itself, from what came down | Paused: the same |
| Preparing | "Setting it up for this Mac."; spinner | Setting up: the same |
| Ready | absent | In use or Downloaded: "621 MB on this Mac." and the licence; Move to Trash |
| Stopped | the reason in the label colour (less than 5 GB free; the files gone from Hugging Face; too slow on this Mac; couldn't be set up); Move to Trash, Try Again | Stopped: the same |
| Trash refused | "Its files couldn’t be moved to the Trash."; Move to Trash | Stopped: the same |

Update automatically and Beta updates are on Updates, and Share anonymous
usage data is on Privacy. Each is absent on a build where it can do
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

A page of its own, built for itself, with no names on a left column. First
light or dark: System, Light and Dark as three small pictures of a Wortel
window on the lake, the chosen one ringed (`ThemePicker`,
`AppearancePicker.swift`). Then **Sidebar**: a picture of a whole Wortel
window as wide as the page, with a switch on each of the rows over the
session list (New, Open, Search, Settings) to show or hide it, and one line
of help under it (`SidebarRowsPicture.swift`). System is the Mac's light or
dark, and is what every Mac had before the row.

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
- **Three pictures, as the Mac's own Appearance pane has.** Each is the
  top left of a window on the lake in that appearance whatever the app's
  is: the glass with three rows and the first one's pill, the page beside
  it, the traffic lights in grey. System is light with dark over its right
  half. The chosen one has a 3pt ring in the accent, 1pt off it, and its
  name in the label colour; a click chooses. The row takes the keyboard:
  left and right move the choice, and VoiceOver reads a radio group
  (`accessibilityRepresentation`). They came first on 2026-12-04 in one row
  with the sidebar's picture, where they said the same thing twice, and a
  pill switch (`ModeSwitch`) replaced them; with the sidebar a group of
  its own (2026-12-13), they say only which, and the switch beside a name
  that repeated the page's title went.
- **Named System, not Auto.** The Mac's Auto is its own schedule; this
  follows the Mac whatever it is set to. Its picture's tooltip says so.

### The picture and its switches

- **Drawn from the sidebar's own numbers**: the row height, the glyphs'
  axis and the names' column are `SidebarPillRowView`'s and
  `SidebarActionRowView`'s, so the picture follows the sidebar when they
  change. It is drawn at 100%, never scaled (85% was built first and read
  as zoomed out). The window is whole, with 20pt of lake round it, a
  sidebar of the starting 220pt and an empty page beside it, its traffic
  lights and the sidebar's button where the window has them. It is as wide
  as the box (464pt) and follows the app's appearance, so a choice above
  shows in it at once.
- **The switches stand at the sidebar's trailing edge**, 12pt in, one on
  each row. Eyes on the rows came first and were less plainly a setting.
  Until 2026-12-13 the picture was 280pt on the controls' column, the
  window running off its right into a fade with the switches on the faded
  end, in line with the page's other switches: half a window pinned top
  right over half an empty page.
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
  menu, switching section, closing the window), not per keystroke, so ⌘N pressed
  mid-word starts what was last saved. The text being typed lives in
  `SettingsState`, not in the field's view, because the field goes away
  with its section and with the window: whoever takes it away saves it first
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
  -- <command>` still runs in the agent's folder. For the same reason,
  quitting the agent takes the session's own shell back home (the start
  folder, when one is set): the shell is told the agent's folder and
  where to go back to (`ChatFolder.environment`, `WORTEL_AGENT_FOLDER` and
  `WORTEL_RETURN_FOLDER`), and the shell integration goes back whenever
  an agent ends there by its own hand. Not when
  the shell was moved elsewhere, and not when a signal other than Ctrl-C
  ended the agent (status above 128, 130 aside): SIGTERM is how sleep,
  `wortel cd` and a repaint end it, SIGHUP a relaunch, and after any of
  them a resume is typed into the shell where it stands. Should a shell
  have gone home anyway (an agent that answers SIGTERM with a status of
  its own), the resume `cd`s back into the agent's folder first. In a
  project nothing changes.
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
  (`SettingsWindowController`): one behind-window material under
  everything (`BackdropController`), a sidebar on it, and the section in
  front on an opaque page beside it (`ChromePaneController`), with a 1pt
  hairline between them through the titlebar rows, as the main window's
  dividers run. Six pages since 2026-12-14, in three groups: **General**
  (sections Tabs: the commit box, where servers open; New sessions: the
  command and the start folder; Agents: the wortel skill and the agents
  found on this Mac) and **Appearance** (light or dark, the sidebar's
  rows); **Voice** and **Speech Models** (macOS 26 and later, with the
  call); **Privacy** (usage data, the two permissions) and **Updates**
  (the version, automatic updates, betas, and About as its last section:
  What's New, shortcuts, privacy policy, source, feedback, as System
  Settings keeps About and Software Update together):
  `SettingsSection`, which says which a build shows, in which group, and
  is tested. The same day there were nine, one subject each (Sessions,
  Agents and About were pages), and the owner, after clicking through them,
  asked for fewer. A stored `settings.section` of Sessions or Agents opens
  General and About's opens Updates (`SettingsSection.replacement`). Before
  the nine there were four: the models were On this Mac at Voice's foot.
- **The sidebar is drawn to the main sidebar's numbers**
  (`SettingsSidebar`): 34pt rows 8pt under the titlebar row, the page's
  tile (20pt, its colour, its glyph in white: `SettingsTile`) centred 27pt in and the name at 44pt, as the top rows (New, Open, Search, Settings)
  have their glyphs and names, and the session list's pill, 8pt in from
  each side, at 8% selected and 4% under the pointer. A section is chosen
  on the press. 200pt wide, the hairline included. Like the main sidebar it
  never takes the keyboard, so it has no focus ring; the up and down arrows
  move through it from anywhere in the window but a text field
  (`SettingsWindow.keyDown`). The groups have 12pt between them, as
  System Settings spaces its own, and the list scrolls when the window is
  shorter than it: no limit on how many pages it holds. The version was at
  its foot until 2026-12-14, and is the first row of Updates now.
- **The page's titlebar row names the section in front**, 13pt semibold,
  starting where the rows' names start (28pt in), as System Settings names
  its pane. The window's title is the section too, which the Window menu
  and VoiceOver read.
- **One size, 720 by 560pt** (`SettingsMetrics.windowHeight`; the owner's
  ask on 2026-12-14, after clicking through nine pages: a smaller window,
  mainly the height): the 520pt page and the sidebar. A page taller than
  that scrolls: Voice, General, Updates and Appearance, whose picture of the
  window is dragged in, so a drag near its scrolling edge is a fight the
  taller window (740pt, then) used to avoid; each page opens at its top.
  General's card and first group (Tabs) are in view without scrolling.
  Until 2026-12-14 it was 740pt with the cards and 600pt without, and
  until 2026-12-13 the window was 520pt
  wide and as tall as its tab, growing and shrinking on the app's motion
  curve between tabs; a window that changes height under a sidebar that
  stays put reads as broken, so the page scrolls instead.
- **Not resizable**, so zoom is dimmed, and not minimisable either, as
  Apple's guidance asks of a settings window (⌘, brings it back). A
  double-click on its titlebar rows does nothing.
- **It opens on the section last used** (`settings.section` in the app's
  defaults; General when there is none or the build lacks it). The voice
  call card's Voice Settings… opens it on Voice (`show(tab:)`). Its place
  on screen is saved under `settings.window`; the tabs' old frame, saved
  under `settings`, is not read, so its size can't come back.
- **Pictures of it** (`SettingsSnapshots`, Debug only): every page in
  light and dark, with its card and without, as a window and whole, a
  release's set of pages, Voice and Speech Models in three states, the
  sidebar in a short window at its top and scrolled to its foot, and a
  model's row in each state, drawn
  offscreen at 2x on the glass's fixed colour. It stages the call's
  choices in the app's defaults, so it runs only in a copy with a bundle id
  of its own (the `test-copy` skill), and refuses otherwise:
  `WORTEL_DATA_DIR=~/.wt/snap WORTEL_SETTINGS_SNAPSHOTS=<folder>
  WortelSnap.app/Contents/MacOS/Wortel`.
- **Why not the system's preferences window.** It was built first and run
  for an afternoon (2026-11-18, commit `37b52e6`): an `NSTabViewController`
  with icon tabs and the system's grouped form. It was correct and felt like
  another app's window beside this one. Before that, one pane with no
  toolbar, which is what the guidelines say for five rows and read as a
  dialog. The owner chose the app's own tabs after using all three, and the
  sidebar replaced those tabs on 2026-12-13 (`docs/decisions.md`).
- **The pages are as finished as System Settings', without a row more**
  (2026-12-14, the owner's ask: "General is very empty"). The parts are in
  `SettingsParts.swift`. Groups have a name and may have a footnote. Each
  page can open on a card (`SettingsHeader`), compact so that the first
  group is in view in the 560pt window: a 40pt tile with its name beside it
  and one sentence saying what the page is for under that, about 64pt tall.
  Whether it does is one constant in the
  code, `SettingsCards.shown`, not a setting: the owner is deciding from
  pictures of both. Voice's card has a
  Beta tag after its name and what a call hears, speaks and thinks with under it; the footnote
  on where the words go ("Speech is recognised on your Mac. What you say
  and what the call reads from the agent go to Claude through your own
  Claude Code.", with wortel.sh/privacy) is under the card, or under
  Thinking without one. What filled the pages is what the
  app already knew and did, shown, with nothing new to set:
  - **Agents** (on General, one group): the wortel skill, Installed (or for which agent) as
    `AgentSkill.isInstalled` reads it, read when the page is shown, with
    Install only while the popover would offer it (`AgentSkill.isOffered`),
    and that is the popover's own action; then the agents found on this
    Mac (`AgentDiscovery`, the list the command's menu offers), in the same box.
  - **Privacy**: the usage-data switch, where a build sends any, then
    Notifications and Full Disk Access, On or Off as the sidebar's ⓘ reads
    them (`Permissions`; nothing while unknown), each a row that does what
    the popover's button does (`fixNotifications`, `fixFullDiskAccess`).
  - **About** (the last group of Updates, under the version row): What's New (wortel.sh/updates), Keyboard Shortcuts and Send
    Feedback (the Help menu's own actions, sent up the responder chain),
    Privacy Policy (wortel.sh/privacy) and Source Code (the repository,
    GPL 3.0 or later, as the site says).
  Updates opens on the version and what is waiting, as Software Update
  does: Restart to Update while one is (`Updater.readyVersion`), else
  Check for Updates… while Sparkle can check, and how new versions come.
  Considered and left out: a "Wortel is up to date" line (the updater
  doesn't know when it last looked without a new read of Sparkle's), the
  licence's text from the bundle (TextEdit could save over a signed app's
  file), and anything about the `wortel` command besides the skill (it is
  on the PATH in every session, always).
- **The page** (`SettingsPage` in `SettingsView.swift`) is the app's type and
  numbers: 13pt names, 12pt grey lines, small switches, and a 28pt field
  with 8pt corners, with the rows that belong together in a box
  (`SettingsBox`: the bottom strip's faint band, 10pt corners, a hairline
  between its rows), as the system groups its own. The page with hairlines
  alone was tried and the boxes were missed. The page is 520pt wide (380
  until 2026-12-04): a row's name and line on the left, its control on a
  280pt column on the right (`SettingsMetrics.controlWidth`) that the
  fields, the pop-ups and the switches share, as System Settings lays its
  rows out. Appearance alone has no such column: its pictures are the
  page. Each row is a name and one
  grey line saying what it does, and a click on either flips the switch
  (`SwitchRow`: the gesture is on the label only, since the switch takes its
  own clicks). A click on the command's name puts the cursor in its field.
- **On a development build the Updates section stays**, with one line saying
  there is nothing to set, since its rows are absent there: a window
  whose sections come and go with the build is a different window to test.
- **It stays open when the last main window is closed**, since that only
  hides the window and the app keeps running (2026-12-11; before, the app
  quit and Settings with it). Only if the last main window were ever really
  gone would it close with it (`AppDelegate.windowClosed`), so as not to be
  all there is of the app.
- **⌘,** is the menu item's. Ghostty binds the same key to opening its config
  file, so `wortel.conf` unbinds it.
- **⌘P lists "Settings"** because it reads the menu bar.
