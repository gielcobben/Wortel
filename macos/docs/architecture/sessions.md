# Sessions

Part of the app's architecture record; the index is in `macos/AGENTS.md`.
Paths are relative to `macos/`.

**`Session`** (`Wortel/Sessions/Session.swift`) — one sidebar entry = one shell
= one surface. The `SurfaceView` is created **lazily** (`ensureSurfaceView`) and
then kept alive until the session closes; switching sessions never rebuilds a
view.

**`SessionManager`** (`Wortel/Sessions/SessionManager.swift`) — `@Observable
@MainActor`, the single source of truth for the session list, the windows
(`SessionWindow`, each with the session in front there), and inline-rename
`editingID`. `selectedID` is the active window's; selecting goes through
`select(_:in:)` (from a click *or* a menu shortcut), the one code path that
lazily spawns the selected surface. "Is it on screen" is per window
(`isFront`, `isOnScreen`): two windows side by side show two sessions, and
neither raises attention or goes to sleep while it is shown. On
launch, `restore()` spawns only the selected session's shell before the first
frame, then `warmRemainingSurfaces()` warms the rest one-per-runloop-turn so
launch stays lean. `wire()` connects each surface's callbacks (title/pwd/bell/
close) back to session state.

**A first launch** (`Welcome.settle()` in `main.swift`, before the app
delegate is made, decides it from the files and keys an earlier Wortel
leaves) calls `restore(startsEmpty: true)`, so there is no plain session, and
the main window is held off screen (`AppDelegate.holdsMainWindow`) while the
welcome is up. It is let go below the welcome by the first thing that shows
a session (`MainWindowController.onWillShowSession`, so the terminal is made
at the window's real size), by `focusMainWindow()`, or by the welcome's end,
which opens the folder chosen with the agent chosen, or that agent at home.
Bringing Wortel forward while it is held (the hot key, a notification, the
menu-bar item) raises the welcome instead. A Dock folder dropped at a first
launch is held for the welcome's end too.

**Where a new session starts** is `SessionManager.newSession`, and it is the one
piece of session handling with a rule worth stating. A sidebar **folder carries a
directory** (`folderRoots`, UserDefaults beside the other three folder keys) —
before that it was purely the part of a name before the last slash, so "New
Session in “Acme”" filed a session under Acme and started it wherever the
*selected* session was standing, which looked exactly like it had worked. The
resolution order is: an explicit `cwd` (the CLI, a worktree, ⌘O), then the named
folder's directory, then the selected session's **`originCwd`**, then that
session's folder's directory, then the start folder if Settings names one
(`StartFolder`), then nil so `wortel.conf`'s `working-directory = home`
answers. An agent started by Settings' command that would land at home
(or in another agent's folder under `~/Wortel`) gets a folder of its own
instead (`ChatFolder`, see `settings.md`), or starts in the start folder
when one is set. `newHomeSession` (⌥⌘N, New, a new window) goes straight to
the start folder, else home. Two things about it are load-bearing:

- **`originCwd`, not `cwd`.** `cwd` tracks the shell's pwd reports, so
  inheriting it meant a session opened beside one you had taken three levels
  deep started three levels deep too, and the next one inherited the drift
  again. The birth directory is the deliberate answer and never moves.
- **Each remembered path is `stat`ed before it is used** (`existingDirectory`),
  because `chdir` is best-effort: a project that moved on disk would otherwise
  silently start the shell somewhere else instead of falling through to the next
  answer. The stored root is *not* cleared when that happens — an unmounted
  volume must not look like lost configuration.

`FolderRoot` (pure, in `WortelTests`) holds the path handling: containment that
respects component boundaries, the deepest-root match ⌘O files into, and the
one-time derivation that gives folders predating the feature a directory from
where their sessions already are.

**`SessionStore`** (`Wortel/Sessions/SessionStore.swift`) — debounced JSON
persistence of the session list (order, names, cwds and origin cwds, selection,
git-panel visibility) to `sessions.json` in the data folder (`DataDirectory`:
`~/Library/Application Support/Wortel`, or `Wortel Dev` for a Debug build
on a Mac that has not opted in, or `WORTEL_DATA_DIR`).
This is *app state*, not user config — Wortel stays zero-config. The decoder
needs only a session's id: a field missing, null, or of a type this build
doesn't expect (one an older or newer build wrote) reads as absent, so it
costs that field and never the list. `saveNow` runs synchronously on
termination, and writes nothing until `load` has run (the 2026-09-29
incident), whoever calls it.

**An agent across a quit** is `SavedAgent` (`Wortel/Sessions/SavedAgent.swift`,
in `WortelTests`, its process table, clock and conversation records passed
in): `toSave` is what a save records about a session's
agent (asleep, running and vouched for by the process table, owed, or ended
with its shell moments ago), and `restore` is what the next launch makes of
it (still running, asleep, owed a resume, or nothing, and in which
conversation). `SessionManager` hands it the session's fields and applies
what it decides. `SavedAgentTests` has a test per incident behind those
rules, and `scripts/quality/incident-rules.py` shows each one fails with its
rule taken out. An agent's own folder is saved beside the session's
(`runningCwd`), because bash reports its folder only at a prompt and
`cd ~/b && codex` leaves the session's at `~/a`: the conversation is looked
for there, and a fresh shell that is to bring the agent back starts there
(`SavedAgent.shellFolder`).

**Terminal modes** (`Wortel/Ghostty/TerminalModes.swift`): the keeper keeps
each session's terminal, so the modes a program set travel in every snapshot
and are never lost or declared again (`docs/architecture/keeper.md`). The app
still records them from the live output, for its own readers (whether to
bracket an inserted prompt, what to take back from an agent it ends). See
`docs/terminal-modes.md`.

**Attention** (`SessionManager`'s Attention section, `docs/agent-signals.md`)
— a session that wants you gets a dot, the Dock badge and a notification,
unless you're looking at it: Wortel frontmost, window on screen, session
selected, **and the Mac touched in the last minute** (`userIsAway`, the
window server's idle time, read when a signal arrives). An attention raised
on the session on screen while you were away is cleared only by your input in
its terminal or selecting it, never by activation, the window uncovering or
a `wortel send` (`raisedWhileAway`, `sendText(scripted:)`). A turn end's notification body is the start of the
agent's last answer (`AgentAnswer`, from Claude's transcript, Codex's rollout
or Pi's session file), with the old fixed text as the fallback.

**Session naming** (`Session.NameSource`, `Wortel/Sessions/AgentTitle.swift`,
`Wortel/Sessions/PromptCapture.swift`, `Wortel/Ghostty/PromptTap.swift`,
`SessionNameGenerator`) — a row's name comes from the best source that has
spoken, in this order: a user rename, the agent's own terminal title (Claude
Code titles its conversation from the first prompt and pushes `✳ <title>` as
the terminal title, which `AgentTitle` parses), a title the on-device model
makes from the first prompt the user typed into the agent (a `PromptTap` on
`PtyHost.write` reads it back for any agent, no hooks or config files
involved), the model's screen summary, and the placeholder (the directory, or
the branch for a worktree session). Worktree sessions are named for their task
and carry the branch on a second row line. See `docs/session-naming.md` for
the reasoning, the privacy scoping of the tap, and what the other tools do.

**Which conversation an agent comes back in** is one decision,
`AgentConversation.resumePoint`, used at launch and after a lost keeper. What
the agent itself said it was in comes first: its process file while it runs
(Claude's `~/.claude/sessions/<pid>.json`), or as saved at quit, if the save
was of the same run (`runningStartedAt`, `PersistedSession.savedConversation`).
If that conversation was never written, the agent was opened and never used,
and it is started again with its own command line, not resumed: anything
after this step can land on another session's conversation. Then the
conversation its command line names, then a match by start time, then the last
one the session was seen in, then the agent's own "continue the latest".

**Gemini CLI** (2026-12-14) is resumed by id like the others
(`gemini --resume <uuid>`). It tells Wortel nothing of its conversation, so
Wortel pins one: a new `gemini` line is typed as `gemini --session-id <uuid>`
(`AgentCommandLine.pinningGeminiSession`, applied where a launch is typed,
in `SessionManager`), never when the line names a conversation or is not a
plain launch, and only when the `gemini` the login shell runs is 0.41.0 or
newer (`SessionManager.geminiVersion`, read from its package, asked at
launch and again at most every five minutes when a Gemini starts): older
ones don't have the option and, parsing strictly, refuse the line with
"Unknown argument". 0.41.0 is the first that defines it (the packages of
0.30 to 0.45 unpacked, 2026-12-14; only 0.73.0 was run). Not known yet:
not pinned. The id then comes from the command line
(`AgentConversation.Gemini.target`), and for a Gemini started by hand from the
newest chat file of the folder made within 10 s of the process's start
(`started(near:)`; the file appears about 1.7 s after launch, measured, and
`noteConversation` looks once more 5 s after a Gemini starts). Chats are
`<home>/.gemini/tmp/<project>/chats/session-<date>-<id8>.jsonl`, the project
found through `projects.json`. A chat with no prompt in it (only Gemini's own
context message, a slash command or a `?`) is not a conversation: Gemini
deletes it when it quits cleanly, `--resume` refuses it, and the next Gemini
started in the folder removes it, so a session in that state comes back as a
fresh `gemini`, which is what Gemini itself would do. Two Gemini sessions in
one folder keep to their own ids. The pin is not carried to the resume
(`AgentCommandLine.flagTable` has no gemini). Not followed: a `/clear` or
`/chat resume` inside the process.

**Grok and Antigravity CLI** (2026-12-17) are resumed by id too
(`grok --resume <id>`, `agy --conversation <id>`), and each says which
conversation it is in by holding it open: Grok its session's
`events.jsonl` under `~/.grok/sessions/<cwd, percent-encoded>/<id>/`,
`agy` its `~/.gemini/antigravity-cli/brain/<id>` folder from its first
turn. `ProcessTable.openFilePaths` reads that from the live process, so a
`/new` or `/resume` inside either is followed. Without a live process, a
Grok is found by its command line, then by its session's `created_at`
(the folder is made as Grok starts, and kept with nothing typed); an
`agy` only by its command line, and otherwise comes back with
`agy --continue`, which is the folder's latest (checked 2026-12-17: run
in a folder with none, it started one there). Both carry their own flags
(`AgentCommandLine.flagTable`). Checked in a copy of the app: two of each
in one folder, the keeper killed, and each came back in its own
conversation.

**Deep sleep** (`AgentSleep`, and the "Deep sleep" section of `SessionManager`)
ends an idle agent and resumes it when its session is selected. The rule and
what was seen with a real agent are in `docs/decisions.md` (2026-11-18); how
it is built:

- **`AgentSleep.decide`** is the whole decision as values, tested alone. The
  two clocks are constants, shortened for a test by `WORTEL_SLEEP_AFTER` and
  `WORTEL_SLEEP_WAITING_AFTER`, which `main.swift` reads before the launch
  environment is scrubbed (read later, a test's thirty seconds is the hour).
- **No polling.** One timer per session with a resting agent, armed when it
  stops working (`clearBusy`) or its session is left, cancelled when it works
  or is selected. The process table is read when the timer fires.
- **`sleepCandidate`** establishes the agent from one process table: the
  marker on disk is this run's, its shell is this terminal's, the group in the
  terminal's foreground (the table and `PtyHost.foregroundProcessGroup` must
  agree) is led by a child of that shell, and a process in it has Claude's own
  record (`AgentResumeStore.claudeProcessState`), which gives the conversation
  and the status that picks the clock. Any miss leaves the agent alone and
  says why in the `sleep` log.
- **`Session.sleep`** (`awake`, `ending`, `asleep`) is apart from `owedResume`
  on purpose: an owed resume is typed when a terminal is made, and launch
  makes them all. It is not observed, so no view can draw it. Saved as
  `agentAsleep` beside `runningAgent`, before the signal is sent; a build
  from before the field resumes at launch instead.
- **Waking** (`wake`, which says what it came to: `AgentWake`): the selection
  staying 0.3 s, then the terminal back, the shell holding its own terminal
  with nothing under it and no marker, and the resume typed with
  `SurfaceView.typeCommand`. A shell not yet at a prompt is asked again for
  five seconds, because one made a moment ago for a restored session is
  still reading its startup files. The typed resume is an `owedResume` with
  `typedAt`, so the agent starting is confirmed as any typed resume is, and
  the session stays `asleep` until then. A resume that never starts is typed
  again when the session is next asked for, three times at most; after that
  the session is a plain shell, since one that says it is bringing an agent
  back for ever is worse.
- **The seconds between the signal and the agent going** are a state of
  their own (`.ending`). A session selected or sent to in them is remembered
  (`wantsWake`) and brought straight back once the agent has gone, and
  `wortel send` types nothing, as for one asleep. Whether it went is asked
  of the process, not of the marker, which is the shell's to remove at its
  next prompt and can lag by more than the ten seconds given.
- **Whose record.** The agent's own word comes from the process that has the
  terminal; through a wrapper, from the one process in its group that has a
  record, and from none if there are two.
- **A second reason to end one: it is painted for the other appearance**
  (`docs/appearance.md`). The same candidate, the same signal and the same
  wake, with a short clock (`AgentSleep.repaintAfter`), a verdict of its own
  (`.repaint`), and two things the hour does not have: the agent in front may
  be restarted where it stands (`repaintInPlace`, which `commitSleep` wakes
  at once), and Codex is among the agents. Codex has no record of itself, so
  its rest is read from its status reports (`AgentRest(reported:)`) and its
  conversation is the one Wortel saw it in, trusted only while no text has
  gone in since the last sign of it (`AgentConversation.lastSeenIn`).
- **What the agent switched on in the terminal is taken back before the
  signal** (`TerminalModes.undo`, written by `SurfaceView.writeAsOutput`
  through the keeper, so its terminal, the app's copy and the record all
  hear it). Claude Code tidies up after itself and the
  second telling does nothing; Codex does not.
- **Remote Control** on (`bridgeSessionId` in the agent's record) is the
  long clock too, under a memory warning as well: a phone can't wake it.
- **Typed and not sent** is `lastTypedAt`, saved with the session, so a
  relaunch (the agent lives on in the keeper) does not move a half-written
  prompt from the long clock to the short one.
- **A memory warning** looks at the process table and the markers once for
  every agent and saves once before the first signal.

**Prompt history** (⌘Y, `PromptHistory`, `PromptHistoryStore`,
`PromptHistoryModel` in `SessionSwitcher.swift`) is ⌘P's panel in a fourth
mode: everything typed to Claude Code, Codex, Pi, OpenCode, Grok or Antigravity CLI, the session's project
first (its repository home, so every worktree of it counts), and Return types
the pick into the session's own terminal **unsent**, as a paste
(`SurfaceView.sendText`, bracketed when the program asked for `?2004`; when it
didn't, the lines are joined, since an unbracketed newline is Return). Wortel
stores nothing for it: the agents' own files are read when the panel opens,
off the main thread, from their tail (4 MB a file; Pi's newest conversations
within a 16 MB budget, and Grok's per-folder files the same; OpenCode's newest 5000 from its database, read-only), cut at 5000 entries, and kept only in memory keyed by
size and modification date. That memory is a value (`PromptHistoryStore`),
not a locked shared object: the model keeps it on the main actor and a load
reads with a copy and hands the copy back, so the main-thread rule holds. Ranking runs off the main thread too, the
previous one cancelled per keystroke. No index on disk, ever: that would be
Wortel keeping the user's prompts, which `docs/session-naming.md` promises it
doesn't.

Claude keeps a conversation resumed from another folder in the *old*
folder's project directory and appends there, so
`AgentResumeStore.claudeTranscript(id:cwd:)` looks in every project folder when
the session's own has nothing.
