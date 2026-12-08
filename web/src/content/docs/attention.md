---
title: When an agent needs you
description: It says so, and one key takes you there
group: Sessions
order: 2
cover: attention
tour: needs-you
---

An agent that needs you says so, and Wortel shows it: an orange dot on its row and a badge on the Dock. When the session is out of sight, a notification brings the start of its question. `⌥⇧⌘↓` takes you to the next session waiting, and so does a click on the notification or the row. The dot goes once you have seen it. With several waiting, the inbox (`⇧⌘I`) lists them all over the terminal, the longest waiting first, and brings up the next once you have answered one.

## How the agents report

Agents report their own state through the Program Status Protocol, an open standard a program uses to tell its terminal that it is working, waiting on you, done or failed. Claude Code, Codex, Pi, opencode, crush, Qwen Code, GitHub Copilot CLI and Amp speak it. Wortel listens for the protocol and not for a list of names, so the next agent that speaks it works the day it ships.

## An agent that does not report

Wortel shows no status of its own for it: it does not guess when the agent is working or when its turn ends. A bell or a notification the program sends itself still raises a dot and a banner. Wortel used to guess the rest from the title and the screen, and stopped: a guess that is right most of the time is a false alarm the rest of it. A version too old to report is marked in the sidebar with the version it needs.

## Notifications

A notification arrives for a session out of sight, and it is the news itself: the start of the agent’s question, or of its answer. While you are at the Mac it never arrives for the session in front of you; after a minute away it does, since you are not looking. It never arrives for an answer you have already read.

## What is never done

Nothing is written into any agent’s configuration.

> A session can ask for you from a script too: `wortel notify <text>` raises it, as a build that finishes might. [The wortel command](/docs/cli).
