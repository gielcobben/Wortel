---
title: Privacy
description: What Wortel and wortel.sh record, what they never record, and how to turn the app's reporting off.
updated: 2026-12-30
nav: Privacy
order: 10
---

Wortel is free, has no account, and asks for nothing about you, unless you give
it an email address for the letter. This page is the whole of what is measured
and kept, written so you can check it rather than take it on trust.

The short version: the website counts pages and download clicks without storing
anything on your machine, the update server counts downloads and update checks,
and the app reports which of its features get used, in a form that cannot
describe you or your work. That last one you can switch off in one click. The
letter keeps an email address, and only for someone who asked for it and
confirmed.

## Who is responsible

Giel Cobben, in the Netherlands, is the controller for the processing described
here. Questions, objections and requests go to
[privacy@wortel.sh](mailto:privacy@wortel.sh).

If you think this processing breaches the GDPR you can complain to the Dutch
supervisory authority, the Autoriteit Persoonsgegevens.

## The app

Wortel reports which of its features are used, and nothing else. It is on by
default, it says so the first time you open it, and it is one click to turn off:
the **ⓘ** at the bottom of the sidebar, or **Share anonymous usage data** in
Settings (the Wortel menu, or ⌘,). Both are the same switch.

### What is never sent

Wortel itself never sends any of this anywhere, whether reporting is on or
off:

- what you type, and anything drawn on your screen
- the commands you run, and their output
- session names, window titles, directories or file paths
- repository names, branch names, or anything from your git history
- your user name, your computer's name, or your files

That is not a policy, it is the shape of the code. The list of things the app
can report is a single file with no free-form text in it: every value is chosen
from a fixed set, so there is no field a directory or a session name could be
put into even by mistake. A terminal sees everything you do, which is exactly
why the reporting was built this way.

The one time some of it leaves your Mac is a voice call, one you start or a
call-back you asked for, and then it is your own agent (Claude Code, Pi, Codex, OpenCode or Gemini CLI) that sends it, not Wortel: see
[The voice call](#the-voice-call).

### What is sent

One short message when something happens, saying what happened and nothing
about the thing it happened to:

- the app started, roughly how many sessions came back (as a range like "4-7",
  never an exact count), and roughly how many agents resumed; whether this is
  the first time it has started on this Mac; whether the time before, it quit
  normally or ended some other way (a crash, a hang or a force quit); and
  whether macOS allows it to show notifications
- if the time before ended in a crash that macOS kept a report of: which kind
  of crash it was, the version, whether the Mac is Apple silicon or Intel, and
  where in Wortel's own code it happened, as a number that only the build's
  own debug file can turn into a name. Never the report itself, nothing named
  in it, and nothing about other programs
- if the time before did not end normally and macOS kept a report of Wortel
  having stopped responding during it: the same as for a crash, plus what kind
  of code it was stuck in (for example drawing the window, or waiting),
  roughly how long it was stuck (as a range like "under an hour"), and roughly
  how much memory it was using (as a range like "2 to 8 GB")
- the app quit, and roughly how long it ran
- a session was created, and whether that was from the menu, the sidebar's
  New Session, the `wortel` command, a worktree, opening a folder, the shortcut that starts one in
  your home directory, or New Terminal (never which folder, or where it was
  opened), and a yes or no for whether it started with the command you set in
  Settings (never the command itself)
- a session was renamed
- the git panel was opened, on which of the three panes, and whether from the
  toolbar or the keyboard
- a file preview was opened, whether it showed source, a diff or Markdown, and
  whether it opened as a tab or a window
- a tab was opened, which kind (a terminal, a browser, a file or one of the git
  and file panes) and in which area of the window (never what is in it, where
  a browser is pointed, or which file)
- mark-up was turned on over a preview, and which kind (a page, source, a
  diff, Markdown, an image or a PDF); and a note was copied from it, with roughly how
  many marks it had (as a range) and a yes or no for whether any of them was a
  picked element (never what was marked, the address or the file, a word of
  the note, or anything in the pictures)
- the command palette was used (⌘P, ⇧⌘P or ⌘Y), whether it was opened from
  the sidebar's Search, and whether it ended with a
  session picked, a command run, a file opened, a prompt picked, or none of
  them (never what was typed or which session, command, file or prompt it was)
- a commit was made from the Changes pane, and whether its message was typed,
  drafted on your Mac and kept, or drafted and then edited (never the message,
  the files or the repository)
- the list of processes your sessions are still running was opened, with rough
  counts of how many there were and how many had outlived their session (never
  what they are, what they are serving, or where they are running)
- something was quit from that list, and whether it was one that had outlived
  its session
- an agent was started in a session, and which one, chosen from the fixed list
  of agents Wortel recognises (Claude Code, Codex, Pi, Gemini, OpenCode, Goose,
  Aider, Amp, Crush, Cline, Ollama, llm, Cursor, Grok, Antigravity). Anything else is reported as
  "other", never by its name, and never what it was asked or where it ran
- one of those agents ran in a version too old to say what it is doing, so
  Wortel showed its "update" warning, and which agent it was (never the
  version, and never what it was asked or where it ran)
- an idle agent was put to sleep to free memory, which one from that same
  list, and whether it was its time, the Mac running short of memory, or the
  Mac changing between light and dark; and
  that one was brought back when its session was selected
- a background session asked for attention, which kind of signal raised it,
  and which of those agents (if any) it came from
- the background process that keeps your terminals running stopped
  unexpectedly, and roughly how many sessions it took with it
- a session in a worktree was archived, or brought back from the archive
- a reminder was set on a session (never when it is for, or which session)
- the jump-to-next-waiting shortcut was used
- the shortcut that shows and hides Wortel from any app was used
- a window was opened, and roughly how many are open (never an exact count)
- sessions were moved to another window, and how: dragged onto another
  window, dragged out to a new one, from a menu, or by merging all windows
- a `wortel` command was run, and which one (`open`, `new`, `rename`, `notify`,
  `mark`, `remind`, `cd`, `close`, `split`, `list`, `read`, `send`, `wait`,
  `version`)
- a page of the welcome Wortel opens on (your start folder and agent, the
  voice, notifications) was shown, and whether the welcome opened by itself
  on a first launch, once after an update, or from the Help menu
- the welcome ended: finished or skipped, on which page, which agent new
  sessions now start (from the same fixed list, or none), whether it opened
  a folder you dropped on Wortel (never which folder), whether it asked for
  notifications, and what macOS answered (allowed, not allowed, or not
  asked yet)
- one last message when you turn reporting off, and then silence

Each carries the app version, your macOS version to one decimal place, and
whether the Mac is Apple silicon or Intel. That is the whole list.

### Who it says you are

A random identifier, made once on your machine and stored with your other
preferences. It is not derived from your hardware, your serial number or your
name, so it identifies nothing and nobody can recompute it. Deleting Wortel's
preferences loses it, and that is correct behaviour rather than a bug.

The events are marked anonymous at PostHog, which means no profile is built
from them: they are counted, not accumulated into a record of what one install
did.

### When it reports nothing at all

- you turned it off
- `DO_NOT_TRACK` is set in your environment, which Wortel honours like any other
  command line tool
- the build is a development build rather than a release

Your session list, window layout and preferences are stored in
`~/Library/Application Support/Wortel/` and in your preferences file, and stay
there. While Wortel is open it also keeps an empty file named `running` in that
folder, which is how the next launch knows whether it quit normally. Your shell configuration is yours and is never read by Wortel for any
purpose beyond running your shell, with one exception: when a voice call
starts, Wortel reads which provider, credentials and proxy the agent it
thinks with uses, from that agent's own settings and from the environment of
the agent running in that session, so the call goes the same way, and for
Pi your shell's environment as a whole, as Pi has it in your terminal (see
[the voice call](#the-voice-call)).

### The voice call

The voice call is optional, and on macOS 26 and later. Speech is recognised on
your Mac. The call thinks with your own Claude Code, Pi, Codex, OpenCode or Gemini CLI: the one
you chose in Settings, and no other: when it can't run here, the call
doesn't start and says why. With none chosen, the session's agent when it
is one of them and can run here, otherwise the first of them on your Mac.
When the session's agent is one of them and can't be used, the call says
which one it took instead, and why. What you say, and what the call reads from your agent (its
conversation, the session's name and folder), is sent by that agent to the
provider of its model, under its login and that provider's terms. When you ask to be called
back, the agent's answer is sent as the call starts ringing, before you pick
up, so the first words are ready. If your Claude Code goes through another
provider or gateway (Amazon Bedrock, Google Vertex AI, Microsoft Foundry or
a base URL of its own), and that is set in your own Claude Code settings, in
your organisation's managed settings or in Wortel's own environment, or
named in the shell of the agent running in that session, the call goes that
way too, with that route's own credentials, region and proxy. When that
agent is Claude Code with a settings folder of its own (`CLAUDE_CONFIG_DIR`),
the call uses that folder's login and settings. A key or proxy
exported in that shell without naming a route, and a project's own Claude
Code settings, are not used for the call. Codex and OpenCode take their own
keys, provider and proxy from the shell of the agent running in that
session only when that agent is the same one, and each its login and the
lines of its own settings that say which model and provider it uses and how
it reaches them. Pi is your own Pi setup, as in your terminal: its packages
and extensions, its settings, and your shell's keys (from the Pi running in
that session, or else from your login shell), but none of the MCP servers
in your MCP settings, and only the call's own tools. Your Pi extensions see
the call as they see any Pi conversation. An agent you chose in Settings that is not
the session's takes nothing from that session's shell, only its own login
and settings. None of your MCP settings, hooks, skills or projects are
loaded for the call, nor Claude Code's, Codex's, OpenCode's or Gemini CLI's plugins and
extensions. OpenCode keeps its login in its own database, so a call that
thinks with OpenCode writes its conversation there while it lasts and
deletes it when it ends (or, if Wortel quit first, when Wortel next opens).
Gemini CLI takes its API key and its Google routing and proxy from the
Gemini CLI running in that session, or else from your login shell, as in
your terminal, and its sign-in file and its `.env` file; its usage
statistics are off, and none of your settings, MCP servers, extensions or
GEMINI.md are loaded.
Wortel sends
none of it itself and reports nothing about calls. Optional speech models
download from Hugging Face only when you click Download, with no account of
yours attached. The first call in a language may have macOS download Apple's
speech recognition files for it, through macOS, as dictation does.

What the call keeps on your Mac, in Wortel's data folder, and never sends:
the speech models you downloaded (`voice-models/`); one line of counts and
times per call, with none of its words (`voice-scorecards.jsonl`); and, for
Claude Code, a small plugin Wortel loads in its sessions (`agent-plugin/`)
whose hook copies each answer into `agent-hooks/` only while a call or a
call-back is on, so the call can hear it.

The other things the app talks to are the update server, described next, which
the switch above does not cover, Hugging Face, only for that Download, and
Apple, through macOS, for those speech files.

## The update server

Wortel checks for updates through Sparkle, which asks
`updates.wortel.sh/appcast.xml` every four hours while it is open, and downloads an archive from
the same place when there is a new version. That is how the app stays current.

Those requests are counted. For each one, the following is recorded:

- which file was requested, so a first download can be told apart from an update
- the app version, which Sparkle puts in its user agent
- an approximate country
- a short identifier, described below, that changes every day

Nothing is stored that identifies your machine, and none of it is linked to
anything else.

**This is the one part you cannot switch off from inside the app, and "Share
anonymous usage data" does not cover it.** An update check is how the app learns
that a security fix exists, so it happens regardless of any other preference.
Turning reporting off stops everything in the section above and does not stop
this, and saying otherwise would be a lie. The only way to stop it is to turn
off automatic update checks, which also means updates stop arriving.

## The website

wortel.sh uses PostHog, hosted in the EU, to count how the page is doing. It
records page views, and four things worth naming: which download button was
clicked, which release note was opened, whether anyone interacted with the
demo window, and the version offered at the time. It also measures how quickly
each page loaded and responded, which shows whether the site is slow for anyone.

**Nothing is stored on your device.** No cookies, no local storage, no session
storage.

To count visitors without storing anything, PostHog combines your IP address,
your browser's user agent and the site's address with a secret that changes
every day, and keeps only the scrambled result (a hash), never the parts. The
same browser on the same day gives the same hash, which shows how many people
visited and how many pages each one read. The next day the secret changes and so
does the hash, so a visit can never be linked to one on another day, and a
returning reader cannot be told from a new one.

Analytics requests go to wortel.sh itself rather than to PostHog directly. That
is done so the page adds no third-party origin and so an ad blocker does not
change what the page does. The one thing it changes on the way is location: it
switches off PostHog's own lookup, which would record a city and postal code,
and adds only the country instead.

Your IP address reaches the server, because that is how the web works. It is
used for the daily hash above and to look up an approximate country, and then
thrown away: it is not stored, and neither is a city or anything finer than the
country. It is not used to build a profile of you.

There is no cookie banner because there are no cookies. What European law asks
consent for is storing things on your device, and none of this does.

## The letter

The letter is an email when something big ships, a few times a year. It is the
one place Wortel keeps something that identifies you, and only because you typed
it in and asked. The form is on the download page after you download, at the foot
of the changelog, and on [the letter's page](/letter).

When you send the form, this is kept:

- your email address
- the day you joined, and when the confirmation mail went out
- which of the three forms you used
- a random code that the links in the mails carry, so they work without an
  account or a password

Not your IP address, your browser, your country or anything else. To stop the
form being used to fill other people's inboxes, how often it is sent from one
connection is counted for a minute and never written down.

Nothing is sent until you confirm. The form sends one mail, with a link to a page
with a Confirm button, and until you press it the address is not on the list. An
address that is not confirmed within a week is deleted.

**Leaving deletes the address.** Every letter has a link to leave. That link,
or a mail to [privacy@wortel.sh](mailto:privacy@wortel.sh), removes the address
and everything kept with it, rather than marking it as unsubscribed.

The address is used for the letter and for nothing else: not for analytics, not
joined to anything the website or the app counts, and never shared or sold. The
mails carry no tracking pixel, and their links go straight to wortel.sh.

The list is stored in Cloudflare's D1 database, in the EU jurisdiction, and the
confirmation mail is sent through Cloudflare's email service.

## Who else is involved

- **PostHog**, EU region, receives the events described above and stores them.
- **Cloudflare** serves this site and the update files, and sees the requests
  that reach them, as any host does. It also stores the letter's list and sends
  its confirmation mail.

Nothing is sold, and nothing is shared with advertisers, data brokers or anyone
building an advertising profile. There is no such profile to share.

## The legal part

The lawful basis is legitimate interest under Article 6(1)(f) GDPR: knowing
roughly how many people use a free tool, and which parts they use, in the least
identifying way that answers the question.

The letter is different: its basis is your consent, under Article 6(1)(a). The
confirmation mail is the record of it, and leaving withdraws it.

The website stores nothing on your device, so there is nothing there for a
consent banner to ask about. The app is different and it is worth being straight
about it: it does keep one random identifier in its own preferences, and that is
storage on your machine. It is on by default, the app tells you so the first
time you open it, and it stops the moment you turn it off. If you would rather
it never started, `DO_NOT_TRACK` is honoured from the first launch.

You have the rights the GDPR gives you, including access, erasure and objection.
For the website and the update server there is an honest catch: nothing there
identifies you, and the update server's identifier is rebuilt daily from
information that is never stored, so there is generally no way to find "your"
data in order to show or delete it. That is a consequence of collecting so
little, not a way of dodging the question.

The letter is the exception, because it is kept under your address. Write to
[privacy@wortel.sh](mailto:privacy@wortel.sh) from that address and what is kept
with it can be shown to you or deleted, or use the link to leave and it is
deleted at once.

The app is the one place a request can actually be acted on, because its
identifier is stable. You can read it yourself:

```
defaults read com.gielcobben.Wortel TelemetryInstallID
```

Send that to [privacy@wortel.sh](mailto:privacy@wortel.sh) and the events under
it can be shown to you or deleted. Deleting it locally, or turning reporting
off, stops anything further being recorded under it.

Events are kept while they are useful for understanding how Wortel is used, and
are aggregate from the moment they arrive.

## Changes

The date at the top is the last time this page changed. If what is collected
ever grows, this page changes before the collecting starts, not after.
