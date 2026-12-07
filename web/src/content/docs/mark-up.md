---
title: Mark-up
description: Point at it, say it, paste it
group: The window
order: 5
cover: markup
tour: mark-up
page: [Everything mark-up does, /mark-up]
---

Mark-up is for what is hard to type: point at what a preview shows, write one sentence around the marks, and give it to an agent as text.

Mark Up is a button in a preview’s header, View ▸ Mark Up, and `⇧⌘M`. It works over a page in a browser tab, a file’s source, its diff, rendered Markdown, an image and a PDF, in a tab or a preview window. Not over a font or anything else Quick Look shows. With no preview in front, and from any other app, `⇧⌘M` marks up your screen instead.

## Marking

A click picks an element of a page or a line of a PDF, and a drag draws around anything, with a box, a pen, an arrow or a highlighter. Each mark gets a colour and a number. Hold Space while drawing to move the mark.

A PDF from a website stays in the browser’s own viewer until you press Mark Up, which opens it in Wortel’s.

## The note

A bar at the bottom of the preview holds your note, with each mark in it as a chip, so the sentence is written around them. Return copies the note as plain text and turns mark-up off:

- the sentence,
- the path of a picture of each mark,
- the page or file it was about,
- a picture of the whole with every mark on it,
- and a file of details.

Paste it to an agent, in this session or another.

`⌘Return` puts the note in the prompt of this session’s agent instead, and moves the keyboard there. It copies when there is no agent to take it: none running, one asleep, one that is asking you something, or one that does not report what it is doing. The note’s bar ends in a button for each: Copy, and one named for the agent.

Either way nothing is sent. Return in the terminal stays yours.

## Stopping, and what is kept

Esc stops and keeps the note: turn mark-up on again and it is there. A note you copied, with Return or `⌘Return`, is done with, and the next one starts empty. Deleting a chip removes its mark. A note is also dropped when you take the preview elsewhere: another address, a reload, a file switched between Diff, Source and Rendered, a closed tab.

A reload the page makes by itself, like a dev server’s after an agent saves a file, waits until you copy or press Esc, and Reload in the tab’s header shows a dot while it does; the note’s bar says the page changed. The pictures stay on your Mac, in Wortel’s cache folder, and are removed after seven days.

## Anywhere on your screen

Press `⇧⌘M` in any app and a clear layer goes over the display under the pointer. A click picks a window and a drag draws around anything, as over a preview. Use Apps, in the note’s bar, lets your clicks through to the apps underneath until you take up a pen again. A mark follows its window when you move it, but not a scroll inside it.

Return copies the note. `⌘Return` types it into the agent of the session in front in Wortel, and brings Wortel forward for you to send it. Esc leaves, and this note is not kept.

It needs Screen Recording. The first press opens System Settings, where you drag Wortel’s icon into the list. Programs you run in Wortel get that permission too. While Wortel is running, `⇧⌘M` is Wortel’s in every app, so another app that uses it does not get it.
