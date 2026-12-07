---
title: Review the work
description: Changes, History and Files, one key away
group: The window
order: 3
cover: review
tour: review
---

When an agent says it is done, what it did is one key away: the diff, the commits with their graph, and the project as a tree. Each is a tab in a split beside the terminal, and `⌥⌘B` opens Changes and Files there and closes them again.

| Tab | What it shows | Key |
| --- | --- | --- |
| Changes | The working tree file by file, each with its diff, and a place to write the commit | `⇧⌘C` |
| History | The commits, with their branch graph | `⇧⌘H` |
| Files | The project as a tree. Drag a row into the terminal and its path lands at the prompt | `⇧⌘F` |

`⌥⌘L` puts the keyboard in the list of whichever is in front, and `⌃⇧G` opens Changes or History, whichever you used last, and closes it again. The diff under the Changes list can be put away from View ▸ Show Diff in Changes.

## Previewing a file

Picking a file in Changes or Files opens it in a preview tab, and the next file you pick takes its place. The tab’s title is in italics until you keep it: double-click it. With the terminal in front a click only selects, so the agent stays in view, and Space or a double-click opens the preview.

A file opens as source, its diff, rendered Markdown, an image or a PDF, and as Quick Look shows it for anything else. `⌘+`, `⌘-` and `⌘0` size the preview in front, and so does a pinch. `⌘F` finds in a file, a PDF included, and a PDF an agent builds again keeps your place.

## Finding a file

`⌘P` finds any file in the session’s repository or folder once you type, and `name:120` opens it at that line. ⌘-click a path in the terminal and it opens the same way, even when an agent broke it over two rows.

## Pointing at it

A preview can be [marked up](/docs/mark-up) for an agent.
