---
title: Splits and tabs
description: Every split has its own row of tabs
group: The window
order: 1
cover: split
tour: arrange
page: [Everything a layout does, /layouts]
---

Everything beside the sidebar is made of splits, each with its own row of tabs: a diff, a browser or a second terminal sits beside the agent it belongs to. Nothing has to be arranged first.

A session starts with one split, its terminal, and Wortel opens two more where they have always been: `⌥⌘B` opens Changes and Files in a split at the right edge and closes them again, and `⌘J` takes you to a terminal under the main one, making it if there is none. So there is no layout to build before the window is useful.

## Making a split

`⌘D` splits the split you are in to the right and `⇧⌘D` splits it down, each with a new terminal. The two buttons at the end of a split’s row split it the same two ways, with an empty tab that asks what goes there.

A tab let go on the edge of a split makes a split there, and let go on its middle moves into it. A split is there while it holds a tab and gone when its last one closes.

## A new tab

The + in a split’s row, or `⌥⌘T`, opens an empty tab that lists what it can become: Terminal, Browser, Changes, History or Files. Click one, or press its first letter. Each has a key that skips the list: `⌘T`, `⇧⌘B`, `⇧⌘C`, `⇧⌘H` and `⇧⌘F`.

## Moving around

`⌘]` and `⌘[` walk the splits in reading order. ⌃⌥⌘ and an arrow goes to the split on that side, and ⌃⌘ and an arrow moves the tab in front there. The line between two splits drags, and `⌃⌘=` makes them equal.

## Zoom, and starting over

Nothing is hidden with its tabs kept. To have the whole window for one split, zoom it with `⇧⌘↩` or a double-click on one of its tabs, and do it again for the rest. When the splits have got away from you, View ▸ Reset Layout puts every tab back where a session starts with it, and closes nothing.

## From a command

An agent, a hook or a script can split the window too:

| Command | What it does |
| --- | --- |
| `wortel split` | A new terminal in a split beside the session’s own. The keyboard stays where it is |
| `wortel split down -- <command>` | The same under it, running a command: a dev server, a log |
