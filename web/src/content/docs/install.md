---
title: Install
description: From the download to a running agent
group: Get started
order: 1
cover: icon
insert: install
---

Wortel is one app for Apple silicon and Intel Macs, on macOS 14 Sonoma or later. It is free, and its source is open under the GPL, version 3 or later.

## Updates

Wortel updates itself through Sparkle, from a signed and notarized build. That is why it lives in Applications: from there it can replace itself when a new version comes out. [Settings](/docs/settings) has the switch for updating automatically, and one for beta updates, which come a few days before everyone else’s. Every release and what it changed is on the [changelog](/updates).

## Removing it

Close your sessions, quit Wortel and move it to the Trash.

What Wortel kept stays until you remove it too. The four you are most likely to want gone: your sessions in `~/Library/Application Support/Wortel`, worktrees in `~/.wortel/worktrees`, the folders it made for agents in `~/Wortel`, and the skill it gave your agents in `~/.claude/skills/wortel` and `~/.agents/skills/wortel`. Its preferences, its cache and the browser tab’s website data stay with the rest of the Mac’s, and a repository it made a worktree in keeps a note of that in its own git config.

## What it does not come with

An agent. Wortel runs the one you already use, as it is, with nothing written into its configuration. Install Claude Code, Codex, Pi or another one the way its own site says, then [start it in a session](/docs/agents).

Worktrees, Changes and History need git, which comes with Apple’s command line tools. On a Mac without them Wortel says so and opens Apple’s installer for you.

## The welcome

The first time Wortel opens, a short welcome asks which agent new sessions start and whether to send notifications, offers the voice (on macOS 26 with Apple silicon: one click downloads it while you carry on), and ends in a folder you pick, with your agent running. With no agent on the Mac yet, pick one and it types that agent’s own install command into a terminal, for you to read and run. Help ▸ Welcome to Wortel shows it again, and starts nothing unless you open a folder.
