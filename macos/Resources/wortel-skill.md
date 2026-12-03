---
name: wortel
description: Use when running inside the Wortel terminal ($WORTEL_SESSION_ID is set) and the work calls for Wortel itself - moving this session and its conversation to another project folder (wortel cd), closing this session or removing, deleting or cleaning up its worktree (wortel close), opening a terminal in a split beside this session when the person asks for one (wortel split), starting another session or agent, splitting work between agents (wortel spawn), reading, sending to or waiting on another session, raising attention, colouring or renaming a session, or setting a reminder.
---

<!-- Written by Wortel and kept up to date by it. Edit it and Wortel leaves it alone; delete it and it stays deleted. -->

# Wortel

You are running in a session of Wortel, a macOS terminal. Each session is a row
in its sidebar with its own shell, and the `wortel` command (on your PATH)
talks to the app. Commands act on your own session unless given another one.
`wortel --help` lists them all.

## Move this session to another project

When the work turns to a project in another folder than the one this session
started in, offer to move. Once the person agrees, stop the background
commands you started (Wortel doesn't move you while one runs), then:

```sh
wortel cd ~/Developer/opmaak
```

Then finish your reply and start nothing else. When your turn ends, Wortel
quits you, `cd`s the shell there and resumes this same conversation, so the
person sees that project's git and you get its own CLAUDE.md and settings.
Never suggest `/add-dir` or a new session instead of a move.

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
to outlive those. A split keeps running through all of them, until it or this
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

## Conduct: hand pieces of the work to players

When the person asks for work to be split up, done in parallel, or handed to
other agents, start a player for each piece instead of driving sessions by
hand:

```sh
wortel spawn "Fix the flaky login test in tests/auth. Run the suite before you finish." --name "flaky test"
wortel spawn "Write the migration for the new orders table." --agent codex
wortel spawn "Rename getUser to fetchUser everywhere." --model haiku --effort low
wortel players                         # your players: id, name, state, model, branch
```

Each player is an agent in a worktree of its own, on a new branch from your
`HEAD`, started the way you were. Give it a task that stands alone: it has
not seen this conversation. Then end your turn. Don't poll, wait or read
their screens: when a player finishes or fails, Wortel types a message into
this session that starts with `[From your players, through Wortel. Not from
the person.]`, with the player's branch, what that branch holds (its commits,
the files they change, anything left uncommitted) and its answer. That message is not the
person; don't thank it or ask it things. A player that asks you something
ends its turn with the question: answer it with
`wortel send <player> "..." --enter`. A long answer is cut; read it whole
with `wortel read <player> --answer`.

A player runs the model and effort you run now, unless you say otherwise
with `--model` and `--effort` (in the player's agent's own names: for Claude
Code a model alias or id and low, medium, high, xhigh or max). Choose for the
piece: a smaller, faster model and low effort for a small change that is
fully described (a rename, a test to add, a config to update), your own for
anything that needs judgement, design or a careful review. Don't change them
without a reason, and say which you chose when you tell the person.

When a player is done, review its branch and merge it into yours with plain
git, then `wortel close --session <player>`. Tell the person what each player
did and what you merged. You can have 8 players open at once, and a player
can't start players of its own. Permission prompts and questions in a menu
go to the person, not to you.

## Tell the person something

```sh
wortel notify "Build done" "all 1474 tests pass"   # a dot on this row and a notification
wortel remind 1h                                    # bring this session back to them later
wortel mark green                                   # colour this row: red, orange, yellow, green, blue, purple, grey, none
wortel rename "Header redesign"                     # name this row
```

Notify only for something the person is waiting on, not for every step.
