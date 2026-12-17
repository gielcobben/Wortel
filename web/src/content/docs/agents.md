---
title: Start an agent
description: It is one more command in a session
group: Get started
order: 2
cover: settings
tour: start
---

Any agent runs in Wortel as it is: to Wortel it is one more command in a shell. A new session `⌘N` is that shell: type `claude`, `codex` or `pi` and it runs. There is nothing to install per agent, and nothing is written into an agent’s configuration.

## In every new session

In Settings `⌘,`, “New sessions start with” takes any command. Type one, like `claude` or `codex`, or pick one of the agents Wortel finds on your Mac from the menu beside it, and every new session starts with it: `⌘N`, `⌥⌘N`, `⌥⇧⌘N`, `⌘O`, New at the top of the sidebar, a folder’s + and a folder dropped on the sidebar. The [welcome](/docs/install) sets it the first time Wortel opens.

Session ▸ New Terminal `⌃⌘N` opens one without it, and only exists while the field is filled. Left empty, a new session is a terminal and nothing more. `wortel new` and the sessions brought back at launch never use it.

OpenCode started this way runs with its own tabs off, for that run only, because they made it report finished too early. Tabs you set in its configuration yourself stand.

## A folder of its own

An agent session that would start in your home folder gets a folder of its own instead, in `~/Wortel`, named for the day: `~/Wortel/2026-11-19/1`, then `2`. Files the agent makes for you are there.

Claude Code asks whether to trust a folder the first time it runs in it, and never remembers the answer for your home folder, so the first one starts in `~/Wortel` itself and asks once. Every one after that is covered by that answer.

When a conversation there turns to a project somewhere else, Claude offers to move the session to it, and once you agree, the same conversation carries on in that folder, with its git. Your agent learns what it can ask Wortel for from a skill. The Setup section of the permissions popover offers it; once you say yes it is written to `~/.claude/skills/wortel`, for Claude Code and Grok, and `~/.agents/skills/wortel`, which Codex, Pi, OpenCode, Antigravity CLI and others share. Edit either and Wortel leaves it alone; delete one and it stays deleted. Moving a conversation to another folder works for Claude Code only.

Choose a Start folder in [Settings](/docs/settings), like `~/Sites`, and the agent starts there instead: no folder is made in `~/Wortel`, and Claude Code asks about your folder once.

## Memory given back

A Claude Code agent that has finished its turn, in a session that has not been on screen for an hour, is ended to give its memory back (130 to 400 MB each), and the shell stays. Select the session and the same conversation is resumed.

One waiting on your answer, with something still running under it, with a prompt typed and not sent, or with Remote Control on, gets eight hours instead. A working agent and the session in front of you are never touched, and neither is an agent in your home folder, where Claude Code would ask again whether to trust it.

## Back where it was

When the Mac restarts, or the process holding your sessions is lost, an agent session comes back in its conversation. Claude Code, Codex, Pi, OpenCode, Gemini CLI, Grok and Antigravity CLI are brought back to the conversation itself, so two in one folder each get their own, and all but Gemini CLI with the options they were started with. Another agent is started with its own “continue”, the latest conversation in that folder.

## Knowing what it is doing

Claude Code, Codex, Pi, opencode and others tell Wortel when they are working, waiting on you, done or failed, and the sidebar shows it. [How the agents report](/docs/attention).
