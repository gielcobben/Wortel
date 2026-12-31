---
title: The wortel command
description: So an agent can drive Wortel too
group: Reference
order: 2
cover: together
tour: together
---

Anything that can run a command can drive Wortel: an agent, a hook, a script. The `wortel` command is on every session’s `PATH`, with nothing to install.

It is inside the app, asks for no admin prompt, speaks to the running app over a socket, and works only inside a session.

| Command | What it does |
| --- | --- |
| `wortel open <path>` | Opens a file in a tab, an .html file as a page |
| `wortel new` | A session, in the folder it was run in |
| `wortel new -- <command>` | The same, running a command: an agent, with its task |
| `wortel new --branch <name>` | A worktree session on that branch |
| `wortel new --branch <name> --from <ref>` | Forks the new branch from something else |
| `wortel rename <name>` | Renames the session it was run in, in its folder. `folder/name` moves it, `/name` takes it out |
| `wortel notify <text>` | This session wants you |
| `wortel mark <colour>` | Colours the session in the sidebar |
| `wortel remind <when>` | Brings the session back to you later. [What it takes](/docs/reminders) |
| `wortel cd <dir>` | Moves the session, and its Claude Code conversation, to another folder. Claude Code only |
| `wortel close` | Closes the session when the agent is done, and its worktree with it |
| `wortel close <session>…` | Closes other sessions, unless one is working, waiting for you, on a voice call, pinned or reminded |
| `wortel split` | A new terminal in a split beside the session’s own. The keyboard stays where it is |
| `wortel split down -- <command>` | The same under it, running a command: a dev server, a log |
| `wortel list` | The open sessions, in sidebar order, with how long since you used each |
| `wortel read <session>` | Prints the text on a session’s screen |
| `wortel send <session> <text>` | Types text into a session as a paste |
| `wortel wait <session>` | Waits until something happens in a session |

This is how Wortel avoids shipping an integration per agent. An agent that just wrote a file opens a preview of it. A hook you wrote names the session after the ticket you are on. A build that finishes raises attention.

## Agents working together

One agent can hand another a task, wait for it and read what it said. A session is named by its name or the start of it, as `wortel list` prints them, and an exact name wins.

```
wortel send Gift "Keep each paragraph to two sentences." --enter
wortel wait Gift --timeout 5m
wortel read Gift --lines 2
```

- `wortel send` types into another session as a paste. `--enter` presses Return after it.
- `wortel wait` waits until that session is idle, or until some text appears on its screen. `--timeout` says how long.
- `wortel read` prints what is on its screen, for the agent that asked. `--lines` says how many.

## Where a new session goes

Without `--`, a new session is a shell, whatever Settings says new sessions start with: that setting is for the sessions you start by hand, and a script says what it wants run.

`wortel new` files its session by where the command was run, not by what is selected: in the folder that covers its directory, or in a new folder for that project when none does. In the folder of the session that ran it, the new row goes right after that session. Closing the new session takes you back there. `--name` names the row where it was filed: only a `/` in the name puts it in another folder.
