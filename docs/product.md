# Product

What Wortel is, who it is for, what it believes, and how to tell whether a
change belongs in it. Read this before proposing a feature.

## What it is

Wortel is a native macOS terminal for working next to coding agents. It runs
Ghostty's engine (built from Ghostty's source with two additions of Wortel's
own, `macos/GhosttyKit/Patches`, and nothing of Ghostty's changed), and the
rest of the window is arranged around it:
a sidebar of named sessions, a git worktree per agent, the diff of what each one
did beside it, and shells that keep running when the app quits.

It is free, signed and notarized, for macOS 14 or later, and it updates itself.
It is made in the Netherlands by one person.

## Who it is for

Someone who keeps several agents going at once, in several checkouts, on a Mac.

For that person the terminal stopped being about typing. The hard part became
knowing which agent is waiting, what each one changed, and not losing any of it
when the lid closes. The tools that grew up around this are mostly apps with a
terminal tucked inside. Wortel goes the other way: it is the terminal, and
everything else earns a place around it.

## What it is held to

Three things, in this order. A change that costs one of them needs a very good
reason.

1. **Fast.** Throughput and latency are Ghostty's, by construction. Wortel's
   job is to add nothing on top: a 7 MB bundle, a cold launch of 55 to 57 ms, a
   session switch in one frame (to a session seen in the last minute; one out
   of sight longer has given back its terminal's memory and is restored from
   the keeper in 30 to 45 ms, see `decisions.md`). Numbers on the site and in the docs are
   measured, never estimated. `macos/bench/BENCHMARKS.md` has the method.
2. **Native.** Swift and AppKit, Metal, the system's own controls. No web view
   under the terminal, no runtime underneath.
3. **Built for agents.** The window is for working beside programs that work
   by themselves: telling them apart, keeping them out of each other's way,
   and keeping them alive.

## What it believes

Six things it will not trade away. They are on the site at `/about`, and each
one decides real questions.

**Native, or nothing.** Where macOS already has a way to do something, Wortel
uses it, and behaves the way a Mac user expects. Selection follows Finder's
rules. Deleting goes to the Trash. Shortcuts follow the system's conventions
before anyone else's (`macos/docs/shortcuts.md` records which app each one is
borrowed from).

**Decided once.** Fonts, colours, keys and scrollback were chosen carefully and
then left alone. There is no user config. When something looks like it needs a
preference, the work is to find the right answer. If it truly varies per
person, it becomes a checkmark in a menu when it is flipped while working, or
one of a handful of rows in Settings (⌘,) when it is decided once.

**Calm by default.** Nothing moves unless something happened. A dot, not a
siren. A notification only for a session you are not looking at, and never for
an answer you have already read. False alarms are treated as bugs of the first
rank, because one of them teaches you to ignore the rest.

**The agent is a guest.** Nothing is written into an agent's configuration,
and nothing is installed into it, with one exception being tried in Debug
builds: a Stop hook for Claude Code, loaded only in Wortel's own shells from
Wortel's own folder, which tells the voice call that an answer is written
(`docs/decisions.md`, 2026-12-12). Wortel takes an agent's word for what it is
doing: an agent reports its own state (the Program Status Protocol), and
Wortel does not guess at one that says nothing. It may read the files an agent
keeps for itself (its conversation, to resume it exactly and to quote its
answer). It never asks an agent to change. This works for an agent Wortel has
never heard of, because what is listened for is a protocol and not a name: a
terminal that only understands six agents by name is wrong about the seventh.
Going the other way, the `wortel` command is the whole interface, so anything
that can run a command can drive the app.

**Your work outlives the window.** Quit, crash, update: the shells keep running
and come back with what they printed. And nothing destructive happens without
you choosing it. Closing archives. Removing goes to the Trash. When Wortel is
not sure, it keeps the thing. The one thing it ends by itself is an agent that
has sat idle and out of sight for an hour: the conversation is kept and comes
back when you select the session, the process and its memory do not
(`decisions.md`, 2026-11-18).

**Less, until it is right.** Every feature has to earn its place in the window,
and most of the work is taking things out. Several features were built, shipped
and removed. That is the process working, not churn. `docs/decisions.md` keeps
the list so nobody builds them a third time.

## The first minute

A new install opens on the welcome: three pages in a window of their own,
one idea each. The first asks which agent you use and makes that what a new
session starts with, with a switch for notifications (macOS asks as the
welcome ends). The second, on a Mac that can run it, offers the voice: one
click downloads it while you carry on. The third asks where your work is
(and, with a switch, whether the folder that is kept in is where new
sessions start: Start folder in Settings). Two minutes after a first launch someone has their own agent running
in their own folder. Skip and closing it leave a plain terminal, as before.
An install that never named a command meets it once after the update; Help ▸
Welcome to Wortel shows it again. Why, with the numbers: `decisions.md`,
2026-12-04.

## What it does not do

These are not gaps. Returning "unhandled" for them is how the design is
enforced.

- **No layout to build.** A window is a sidebar and, beside it, splits:
  parts with a row of tabs each. It starts as it always has. The session's
  terminal is there, Changes and Files open beside it (⌥⌘B) and a second
  terminal under it (⌘J), each where and as big as it always was. Those are
  splits that Wortel opens for you, and any split can be split again (⌘D,
  ⇧⌘D) and is gone when its last tab closes. So nothing has to be arranged
  before the window is useful. Nothing is hidden with its tabs kept either:
  a split is on screen while it holds a tab, and to have the window for one
  of them you zoom it (⇧⌘↩). That reversed "No splits" and "three fixed
  places". It came out in 2026.50.1, after betas from 2026.48.2 (`decisions.md`,
  2026-11-26). A split holds tabs, never another session. There are no
  named layouts to save and load. The terminal engine's own tab and split
  actions still return "unhandled": the splits are Wortel's.
- **No user config, no themes, no plugins.** Settings (⌘,) has a handful of
  switches and none of them is about how the terminal looks. The terminal's
  whole configuration is the read-only `macos/Resources/wortel.conf` inside
  the app. Font size is the one thing about the look a user changes.
- **Nothing installed into an agent:** no hooks, no plugins, no config
  written. The one file is the skill, and only on a yes: plain text in the
  folders agents read skills from. And no AI chat box of its own.
- **No search in the terminal's scrollback.** It was built and removed the same
  day: agents run in the alternate screen, so it only ever saw one screen.
- **No setup or run scripts for worktrees.** Files only (`.worktreeinclude`).
- **Nothing that needs the network to draw a row.** No pull request or CI state
  in the sidebar. A pull-request button was shipped and removed for making a
  network call on a timer.
- **No account, no sign-in, no cloud.**

## Does this change belong?

Ask these before building, and say the answers when you propose it.

1. **What does it cost when it is off screen?** Cost tracks the window on
   screen, never the size of the repository or the number of sessions. No git
   per row, no timers, no watch on something nobody is looking at.
2. **Does it need a setting?** Then it probably isn't decided yet. A row in
   Settings is only for something decided once that truly differs per person,
   and each one has to be argued for.
3. **Does it need anything from the agent's side?** A hook, a config line, a
   wrapper. Then no.
4. **Does anything about the user's work leave the machine?** Then no. See the
   privacy rule in `AGENTS.md`.
5. **Is there already a Mac way to do it?** Use that one.
6. **Is it another way to do something there is already a way to do?** Starting
   a session has four ways in and only four. Seven was more than anyone kept
   apart. (New Terminal is ⌘N without the command Settings names, New
   Terminal at Home is ⌥⌘N without it, and both are only there while it
   names one.)
7. **If it is wrong, what is lost?** Design it so the wrong answer keeps the
   work: archive, Trash, "unknown counts as running".
8. **Can it be taken out again?** Things get tried here. Build it so removing
   it is one commit.

## Where it sits

- **Ghostty** is the engine and a fine terminal. Wortel is a different app
  around the same engine: a sidebar of named sessions per window, worktrees, survival, no
  configuration.
- **Agent manager apps** hold worktrees, diffs and a review queue, with a
  terminal as a detail inside. Wortel is the terminal, with the worktrees and
  diffs in it, and its shells do not depend on the app being open.
- **Multiplexers** keep sessions alive inside whatever terminal you bring.
  Wortel keeps them alive the same way and adds the window a multiplexer has no
  room for.

`/compare` on the site puts Wortel beside named apps. Two rules keep that page
honest: every claim is read off that product's own site, docs or repository,
and "unknown" is a real answer, never rounded down to "no".
