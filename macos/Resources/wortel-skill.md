---
name: wortel
description: Use when running inside the Wortel terminal ($WORTEL_SESSION_ID is set) and the work calls for Wortel itself - moving this session and its conversation to another project folder (wortel cd, Claude Code only), closing this session or removing, deleting or cleaning up its worktree (wortel close), opening a terminal in a split beside this session when the person asks for one (wortel split), starting another session or agent, reading, sending to or waiting on another session, cleaning up, closing or organising the person's other sessions, raising attention, colouring or renaming a session, or setting a reminder.
---

<!-- Written by Wortel and kept up to date by it. Edit it and Wortel leaves it alone; delete it and it stays deleted. -->

# Wortel

You are running in a session of Wortel, a macOS terminal. Each session is a row
in its sidebar with its own shell, and the `wortel` command (on your PATH)
talks to the app. Commands act on your own session unless given another one.
`wortel --help` lists them all.

## Move this session to another project

Only Claude Code can be moved: Wortel resumes its conversation in the new
folder. Any other agent is told "Wortel can only move a Claude Code
conversation so far": then say so, and offer to start a session there instead
(`wortel new --cwd <folder> -- <your agent>`, below).

When the work turns to a project in another folder than the one this session
started in, offer to move. Once the person agrees, stop the background
commands you started (Wortel doesn't move you while one runs), then:

```sh
wortel cd ~/Developer/opmaak
```

Then finish your reply and start nothing else. When your turn ends, Wortel
quits you, `cd`s the shell there and resumes this same conversation, so the
person sees that project's git and you get its own instructions and
settings. In Claude Code, never suggest `/add-dir` or a new session instead of
a move.

## Close this session, and its worktree with it

When the person asks to close this session, or to remove, delete or clean up
the worktree you are working in, don't run `git worktree remove` or
`git branch -d`, and don't tell them to. Stop the background commands you
started (one left running makes Wortel ask before closing), then run:

```sh
wortel close
```

Then finish your reply and start nothing else. When your turn ends, Wortel
closes the session and moves its worktree to the Trash, with the branch if
nothing on it is unique. If there are uncommitted or untracked files, Wortel
asks the person in the app first; if they keep it, the session is archived.
Before you run it, say anything worth knowing that would go: work not yet
copied or committed somewhere else.

## A dev server, a watcher, a log

Run it yourself, as a background command of your own (your tool's option for
that, not `nohup` or `&`), so you can read what it prints, see that it came up,
and stop or restart it. Wortel shows it in the session's running processes. If
your tool gives a background command a time limit, start it with the longest
`timeout` it allows and tell the person when it will stop. It also stops when
your conversation ends, and when Wortel puts you to sleep after hours out of
sight. Not `wortel split`, unless the person asks for it in a split or wants it
to outlive those, or your tool has no way to run a command in the
background. A split keeps running through all of them, until it or this
session is closed.

## Open a terminal beside this session

When the person asks for a split, open a terminal beside this session:

```sh
wortel split -- npm run dev          # a split to the right, running the command
wortel split down -- tail -f app.log # under the terminal: right, down, left or up
wortel split                         # a plain shell for the person to use
```

It starts in this session's folder, takes no keyboard and changes nothing the
person is looking at, so it is safe to run while they type. The command is
typed into a shell, so the shell stays when it exits; for a pipeline or `&&`,
use `-- sh -c '...'`. It prints nothing. You can't read that terminal's output
or close it. Don't open a second split for something already running in one.

## Start and drive other sessions

```sh
wortel new --cwd ~/Developer/site --name "Site build" -- claude   # a session running a command
wortel new --worktree --name "Try idea"                             # on a new branch, in its own worktree
wortel list                                                         # every open session: id, name, state, agent
wortel send "Site build" "fix the failing test" --enter             # type a prompt into it
wortel wait "Site build" --idle --timeout 10m                       # until it has finished its turn
wortel read "Site build" --lines 80                                 # what it says
```

A session is named by its id (the short one `list` prints) or its name. Use
this when the person asks for work in parallel, or to hand a task to another
agent; tell them which sessions you started.

## Tidy up the sidebar

When the person asks you to clean up, close or organise their sessions:

```sh
wortel list                                   # USED: how long since they last pressed Return there
wortel close "Email" 3F2A91C0                 # close other sessions, by id or name
wortel rename --session 3F2A91C0 "Site/Bio"   # file one in a folder; "/Bio" back to the top level
wortel mark --session 3F2A91C0 grey           # colour one
```

Name sessions by the id `list` prints: two can share a name, and `close`
takes only a whole name, never its start. Before closing
sessions the person didn't name themselves, tell them which ones you picked
and how long since each was used, and ask. A finished one may hold an
answer they haven't read, and one that isn't in a worktree doesn't come
back once closed. Wortel leaves open a session that is working, waiting for
the person, on a voice call with them, pinned or has a reminder, and says so:
pass that on rather than working around it. A worktree with uncommitted files is asked about in the
app, as for `wortel close` on your own.

## Tell the person something

```sh
wortel notify "Build done" "all 1474 tests pass"   # a dot on this row and a notification
wortel remind 1h                                    # bring this session back to them later
wortel mark green                                   # colour this row: red, orange, yellow, green, blue, purple, grey, none
wortel rename "Header redesign"                     # name this row
```

Notify only for something the person is waiting on, not for every step.
