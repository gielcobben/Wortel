---
title: Settings
description: Six pages in a sidebar, a few settings, and everything else decided once
group: Reference
order: 4
cover: settings
---

Settings `⌘,` holds what differs from one person to the next, and it is short on purpose. It is a small window with a sidebar of six pages: General, Appearance, Voice, Speech Models, Privacy and Updates, which ends in About (Voice and Speech Models, for the voice call, need macOS 26). The table below lists the settings, without the voice call’s. Everything else was decided once.

| Row | What it does |
| --- | --- |
| New sessions start with | A command every new session runs, like `claude`. Empty is a terminal. [Start an agent](/docs/agents) |
| Start folder | Where new sessions start: New, `⌥⌘N`, a new window and the first session at launch. Your home folder until you choose another. `⌘N` in a folder stays in that folder |
| Appearance | System, Light or Dark. System follows the Mac. Under it, a picture of the sidebar’s top rows: switch one off to hide it, keeping its key, or drag one to move it. [The sidebar](/docs/sidebar) |
| Commit box | Shows or hides the message field in Changes |
| Open local servers in Wortel | A local server’s address opens in a tab in the app. Off, it opens in your browser. Other links always open in your browser |
| Update automatically | New versions install when you quit |
| Beta updates | New versions a few days before everyone else |
| Share anonymous usage data | Which features are used, never your work |

## What is not a setting

The font, the colours, the keys and the scrollback. The terminal’s whole configuration is a read-only file inside the app, and there are no themes, no plugins and no dotfile. Text size changes with `⌘+`, `⌘-` and `⌘0`, and light or dark is Appearance, which follows the Mac until you choose.

Your shell’s own configuration (`.zshrc`, `.bashrc`, fish) is yours and runs as it always does.

## What Wortel sends

Nothing about your work: Wortel sends no session names, paths, commands, file names or repository names. A voice call you start is the one exception, and then your own agent (Claude Code, Pi, Codex, OpenCode or Gemini CLI) sends it, not Wortel ([Privacy](/privacy#the-voice-call)).

The app reports which of its features are used, anonymously, until you turn Share anonymous usage data off, here or from the ⓘ at the bottom of the sidebar. Setting `DO_NOT_TRACK` does the same. It also checks for updates, which that switch does not cover. [Privacy](/privacy) lists every event.
