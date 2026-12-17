# Agent busy/attention signals

How Wortel knows a terminal agent is working (sidebar spinner) or wants you
(attention dot + Dock badge + notification). Written 2026-11-19, when the
guessing was taken out. `docs/incidents.md` has what it cost while it was in.

**A program says what it is doing, or Wortel does not claim to know.** An
agent reports its state itself, in a status report, and is taken at its word.
Nothing is read off a title or a screen to work it out. Beside the reports,
three older things a program can say are still heard, because they are said
and not inferred: a notification of its own, the bell, and progress.

## A program's own report (OSC 7501)

The [Program Status Protocol](https://www.superlogical.com/rex/docs/build/program-status)
is a program telling its terminal what it is doing:

```
ESC ] 7501 ; state=blocked:kind=permission:app=codex ESC \
```

`state` is `idle`, `working`, `blocked`, `done`, `error` or `clear`; `kind`
(with `blocked`) is `permission`, `question` or `auth`; `msg` is one line of
base64 text. It is what Wortel used to reconstruct from a title, a screen and
a conversation file: every dot incident in `docs/incidents.md` is one piece of
that evidence overruling another.

Which agents report, each read in its own latest source or release on
2026-11-19 (searched by the protocol's name as well as its number: opencode's
own code never spells `7501`, and a search for the number alone called it a
no):

| Agent | Reports | Since | Asks first | Says `done` |
|---|---|---|---|---|
| Codex | yes | 0.163 (2026-10-09); `done`, `error`, `kind` from 0.164 | no | yes |
| Claude Code | yes | 2.1.295; child records and the compaction fix in 2.1.326 | yes | yes |
| Pi | yes | 1.1.0 (2026-10-07) | yes (`PI_PROGRAM_STATUS=1` skips it) | yes |
| OpenCode V2 (`@opencode/cli`, also run as `opencode2`) | yes | 2.0.29 (2026-10-14) | no | **no**: `working`, `blocked`, `idle` only |
| opencode 1.x (`opencode-ai`, what `npm i -g opencode-ai` still installs) | no (1.19.6, run here: silent) | | | |
| crush | yes | 2026-10-08 (in 0.101.0) | no | yes |
| Qwen Code | yes | design dated 2026-11-06, in 0.28.0 | no | yes |
| GitHub Copilot CLI | yes, by its changelog and tracker | 1.0.107 | not read (closed binary) | not read |
| Amp | yes, in its binary: the question and a `state=`/`kind=`/`app=`/`msg=` writer | not known | yes | not read |
| Grok Build (`grok`) | yes, as `app=grok` (1.0.112, run here 2026-12-17) | not known | yes, `TERM_PROGRAM=ghostty` included | yes, with how long the turn took |
| Antigravity CLI (`agy`) | yes, as `app=antigravity` | 1.4.0; `done` held for background work from 1.5.10 | yes | yes, with the start of its answer |
| Gemini CLI | no (0.69.0); asked for in its #29710, open | | | |
| Kilo | no (7.8.27); asked for in its #14973, open | | | |
| goose, aider, cline, Auggie, Kimi, ollama, llm | no | | | |
| cursor-agent | not checked | | | |

So Gemini CLI, goose, aider, cline and cursor-agent show no spinner and no
turn end, and neither does an agent in a version older than the column above
("What else a program can say", below, is what they still have).

**A program that never says `done`.** opencode reports only `working`,
`blocked` and `idle`, so its turns end by going idle. Taken literally that is
"at rest, no news", and every opencode turn would end in silence. So `idle`
straight after
`working` counts as a turn that ended, after at least 2s of work, for any
program that has not shown it tells a finish from a stop: one not in
`ReportedStatus.saysDone` (codex, claude-code, pi, crush, grok,
antigravity, each read to say `done`) that has not yet said `done` or `error` in its run
(`SessionManager.saidDone`). The list is what keeps Codex quiet while it
starts its MCP servers, `working` then `idle`, before any first turn. What it
costs: Codex 0.163 exactly, which had no `done` yet, ends its turns silently.

**OpenCode's own tabs.** OpenCode V2 can hold several conversations in one
terminal, as tabs, and reports one record per conversation (`ses_…`) under
a root that sums them up. It means to report every open tab, but in 2.4.3
opening another tab while the first is working clears the first one's
record and sends `idle`, so Wortel announces a finished turn at once, and
nothing when the first tab really finishes (measured 2026-12-02, a 45s
command in tab one and a new tab opened). Read literally, the reports say
nothing is working, so nothing in Wortel can tell; it is OpenCode's to fix. Until it does, Wortel
starts OpenCode with its tabs off (`OpenCodeTabs`): one conversation per
session, and the reports are exact. Someone who sets `tabs` in OpenCode's
`cli.json` keeps their choice, and its cost.
`docs/decisions.md`, 2026-12-02.

Measured with Claude Code 2.1.328 in a pty that answered the question: `idle`
at start, `working` as the prompt was sent, `done` 1.7s later, `clear` on
exit, and at the trust dialog of an untrusted folder
`blocked:kind=permission:msg=` "trust this folder".

Run for real in a copy of the app on 2026-11-19, each agent's reports read
from the app's log:

- **Codex 0.170**: `idle`, `working` then `idle` as its MCP servers started
  (four seconds once, and nothing was raised), a turn as `working` then `done`
  (announced with its answer), an approval as `blocked/permission` (announced,
  and cleared when it was answered with Enter), `idle` on the next key after
  `done`. Three sessions finishing within a second were three announcements.
  Left idle for 33 minutes after three turns each, past its 30-minute recap:
  see "Tested how".
- **Claude Code 2.1.328**: the above, and its `done` heard from a terminal
  hibernated four seconds earlier, and after being put to sleep and woken.
- **Pi 1.5.2**: answered, then `idle`, `working`, and `error` with its own
  words when its login had expired (announced as failed).
- **OpenCode V2 2.3.2**: `idle` at start; a turn as `working` with a child
  record for its session, that record cleared, then `idle`, announced as a
  finished turn 0.4s later by the rule below.
- **OpenCode V2 2.4.3** (2026-12-02, its free model): the same turns,
  announced with the start of its answer, read from its database; a
  question from its question tool as `blocked/question`, announced and
  cleared when answered. With its default permissions it asked nothing for
  a shell command, a file written outside the project or a server started,
  so `blocked/permission` was not seen. Its tabs: above.
- **Grok 1.0.112** (2026-12-17, run in a pty answering as the keeper does,
  then in a copy of the app): its trust question as
  `blocked/permission` ("Trust this folder?"), not signed in as
  `blocked/auth`, a turn as `working` then `done` ("Turn complete in
  1.9s."), announced with its answer read from its chat history, and
  `clear` on exit. Its own progress (OSC 9;4) runs beside the reports and
  is ignored, as for any program that reports.
- **Antigravity CLI 1.5.32** (2026-12-17, the same way): `blocked/auth`
  ("Sign in required") for some 30 ms as it starts, even signed in, which
  the block's settle never announces; its trust question as
  `blocked/permission`; a turn as `working` then `done` with the answer as
  its message, announced with it; `idle` rather than `clear` on exit, which
  the shell's prompt coming back clears anyway.

**What each one sends**, read from its own code on 2026-11-19:

| | Codex 0.170 | Claude Code 2.1.328 | Pi (current) |
|---|---|---|---|
| `working` | a turn, a review, MCP servers starting | busy, or idle with a message queued, or a finished turn still waiting on background work | a run or a compaction |
| `blocked` | approval (`permission`), a question or MCP form (`question`), sign-in (`auth`) | a permission, sandbox or worker request and a goal proposal (`permission`), input needed (`question`), an open dialog (no kind), a failed sign-in (`auth`); `msg` says which | an extension dialog or login; `msg` is its title |
| `done` | a turn completed, until a key or click | a turn completed with nothing awaited | a run finished |
| `error` | a turn that failed | a turn that failed, with the failure as `msg` | an error that is not retried |
| `idle` | at rest, an interrupt, a replayed conversation | no turn yet, or one that was stopped | started, or cancelled |
| child records (`id=`) | none | background commands, monitors and remote agents, each `working` or `blocked`, cleared one by one | none |
| `clear` | exit, suspend, handing the terminal on | exit | |

So three things no title or screen could tell are said outright: a turn that
failed, a finished turn that is still waiting on its own background work, and
why a program is blocked.

**Claude Code's turn end with background agents still running**, measured on
2026-12-12 with Claude Code 2.1.346 (the app's debug stream beside the
session's transcript, six turns): the root report is sent only when its
state or `msg` changes. A turn's end shows as the `msg` being dropped: a root
`working` with no `msg`, 3 to 13 ms after the transcript's `turn_duration`
line (which carries `pendingBackgroundAgentCount`), in 5 of 5 turns that had
set one. A turn that never set a `msg` ended with no root report at all (1
seen), and a turn's start sends none, the root being `working` already. No
`done` came, and none comes until that work has ended (the table). Child
records did not change at those moments. Nothing is built on the missing
words: a voice call and an armed callback take any root `working`, and any
child record opening or clearing, as the cue to look in the transcript
(`VoiceCallback.reportedWorking`, `docs/voice-call.md`), which narrows the
silent turn's gap without closing it; a write to the transcript, heard by a
file-system event source while a call or a callback needs it
(`VoiceTranscriptWatch`), closes it. The transcript's `turn_duration` and
`pendingBackgroundAgentCount` are Claude Code's own and may change; if they
go, the callback rings at the real `done`.

**Wortel's Stop hook** (since 2026-12-12, every build on macOS 26 since 2026-12-14; `AgentHooks`,
`AgentHookInbox`). Claude Code's documented signal for "the answer is
written" is its Stop hook (https://code.claude.com/docs/en/hooks.md#stop-input),
and the owner loosened "nothing installed into an agent" for it
(`docs/decisions.md`, 2026-12-12). What is installed, and where: at launch the
app writes a plugin, `wortel`, into its data folder (`agent-plugin/wortel`:
`.claude-plugin/plugin.json`, `hooks/hooks.json` registering `Stop` alone, and
`hooks/stop.sh`), rewriting a file only when its content differs, and sets
`CLAUDE_CODE_PLUGIN_DIRS` to that folder alone in every new shell. Nothing goes
into `~/.claude`, and a Claude Code started
outside Wortel never loads it. The data folder is never moved under a running
session, which a plugin needs: with its folder gone every turn says "hook
failed". The script, `sh` with `head` and `mv` only, exits at once unless
`agent-hooks/listening` exists, which the app makes while a voice call or a
call-back is on and removes when neither is, and at quit. A crash leaves
it behind, and the hooks of shells still running in the keeper keep
writing until the next launch, whose `install` removes it first thing
(`AgentHooks.listeningFlag`, `listen`; a review of 2026-12-14: until then
every Claude Code in a Wortel shell on macOS 26 wrote its last answer to
disk at every Stop, call or not). It exits at once too without
`WORTEL_SESSION_ID` or for a nested `claude -p` (`CLAUDE_CODE_ENTRYPOINT`
`sdk-cli`, which the voice call's own mind is, its environment also stripped
of `WORTEL_SESSION_ID`); otherwise it copies at most 1 MB of its input into
`agent-hooks/` and renames it to `stop-<session>-<CLAUDE_PID>.json`, one
name per Claude Code process, which its next Stop replaces: with no inbox
reading (the installed app, sharing this Mac's data folder, has none, and
shells a Debug build made live on in the keeper) a file per Stop kept every
answer's text on disk until the next Debug launch (2026-12-13 review).
It prints nothing and always exits 0, also with the folder missing. Measured
over 100 runs on a captured input: 9.5 ms median, 12.6 ms at worst, of which
an empty `sh` is 4.7 ms. The app watches the folder (a file-system event
source, no timer), believes a record only from a live Claude Code whose
environment carries that session's id, which has its own process file, and
which is the session's own Claude Code, the one nearest its shell
(`AgentLiveness.locate`; a `claude` started from inside it or a teammate's
carries the same id and entrypoint). That is by pid, not by the record's
`session_id`, which a `/clear` or `/resume` changes under the same process.
It decodes `last_assistant_message`, trimmed and cut to 6000 characters as
the transcript's last message is so the two compare equal, and the running
`background_tasks`; renames each record aside before reading it, so a Stop
replacing it meanwhile is a new file, deletes it once read, and sweeps those
older than its launch unread.

Measured with a stand-in plugin on 2.1.346 (2026-12-12): `Stop` fires when
the answer is written, also while background work runs, and again when
Claude carries on by itself and finishes. Its input has `session_id`,
`transcript_path`, `cwd`, `last_assistant_message` (equal to the
transcript's last answer in 18 of 18), `background_tasks` (`type` subagent
or shell, `status`) and `stop_hook_active`. The turn, and Claude Code's own
`done`, wait for the hook; a hook's timeout leaves a line in the
conversation. No hook runs before the folder is trusted. The plugin shows
nothing at start and is listed in `/plugin` (inline) and `/hooks`.
`CLAUDE_PID` is the Claude process, the hook's parent.

What it drives is the voice call's and the callback's news alone: OSC 7501
stays the only authority on busy, needs-you and done, and the sidebar, dots
and notifications don't read it. It only makes that news sooner: the
reports' looks and the transcript watch go on beside it, for every session
with a call on or a callback armed, and each answer is taken once, from
whichever comes first (the call by its message, `heldAnswerTold`; the
callback is used up when it rings). A record cut at 1 MB, refused, or never
written then costs a moment, not the answer. Before 2026-12-13 a session
whose Claude Code had given one record stopped being looked at, and one
record lost lost that answer. The hook's messages matched the transcript's
last message in 15 of 15 Stops whose transcript was still there (the other
3 were gone), so a message is not told twice.

**A person's own `CLAUDE_CODE_PLUGIN_DIRS`.** Not kept, and not added to. The
app inherits nothing of it: `InheritedEnvironment` scrubs every `CLAUDE_CODE_`
variable at launch, and letting this one through was weighed and left out.
What the app inherits comes from the shell that launched it, which when
Wortel is built and tried from a Wortel shell is another Wortel's plugin
folder (the installed app's, a test copy's), whose hook would then run in
every shell here; a person's own setting lives in their rc files, which the
scrub can't touch. An `export CLAUDE_CODE_PLUGIN_DIRS=...` there is run by
the login shell after Wortel set the variable, so it wins: that session's
Claude Code has no Wortel hook, and the voice call has the transcript alone.
The log says so: `callback: hearing the transcript of N sessions, no hook
record from this one's Claude Code` (`with hook records` once one came). A record that reaches
the folder and is dropped says why at debug level (`hooks: a record
refused, ...`: made before this launch, its process carries no Wortel
session or another one's, it is not a Claude Code with a process file, it
is not the session's own Claude Code, not a Stop Wortel can read, its session is gone, or its session is not running
Claude Code by Wortel's marker, as when `claude` runs under a relay or was
typed after `clear;` on one line). **Open, for the phase that reaches
everyone:** add Wortel's folder from the shell integration, after the rc
files have run, to whatever value they set: three copies kept in step (zsh,
bash, fish, and fish can't be tried here). Not built.

**Claude Code's `done` waits for the slowest Stop hook of any plugin**
(measured 2026-12-12, 2.1.346): with two other plugins' Stop hooks installed,
the turn end came 164 to 207 ms after the answer, while Wortel's own hook
took 14 to 19 ms by Claude Code's own line. A person's other plugins set
that delay, not this one.

**How it is read.** libghostty ignores the sequence, and Wortel owns the pty,
so `ProgramStatusWatch` reads it off the output on its way to the terminal
(`ProgramSignalScanner`: outside a match it only looks for the next ESC). It
only listens. The question is answered by the keeper, whose terminal reads
every byte first (`KeeperTerminal`, libghostty-vt's own answer), so the answer
goes out in order with its answers to everything else, with Wortel open or
closed. It has to: Claude Code sends DA1 right behind its question and takes a
DA1 answer that comes first as "no". While the app answered, after a round
trip through the keeper's channel, the keeper's DA1 got there first every time
it was measured, and about half the Claude Codes seen starting (in a dropped
terminal, or resumed from sleep) stayed silent for their whole run
(2026-11-20). A session whose terminal was dropped is heard the same way,
since the output is read with or without a surface. What the program wrote
while Wortel was closed reaches the app as the keeper's tail of the session's
output (`OutputTail`), and is old news: of it, only what it leaves standing is passed on, marked as replayed: a `clear` if there was one, the last root
report, each child record still there, and the last notification. The
children come before the root when the root's `done` was held open by them
(below), since only work already there when `done` arrives holds it; a
replay put the root first until 2026-11-21, and a turn held by a subagent
came back from a relaunch as finished. Not heard
at all: a session on the exec backend (no keeper), where libghostty owns the
pty, and whose notifications libghostty still forwards.

**Records.** A report with no `id` is about the program itself (the root
record); one with an `id` is about a piece of its work. `ProgramRecords` holds
them as the spec has a terminal hold them (64 besides the root, the one
updated longest ago making room). Two things are read from them, apart. The
root says whether the program is working or has finished. The `block` says
whether it wants an answer: the root when that is `blocked`, else a piece of
its work that is, which is the program waiting on you whatever the root says
meanwhile (Claude Code's root reads `done` while a remote agent it started
waits for an answer). They are kept apart so that one changing never looks
like the other: a background task's question, once answered, must not
announce the finished turn behind it a second time. A turn that says `done`
while a piece of its work is still unfinished (`working`, or `blocked` on a
question) is held open (`ProgramRecords.standing`, `finishHeld`): the spinner
stays, and the turn is announced finished once the last of those pieces has
ended, after 3 s instead of 0.4 s (`settleAfterWork`), because Claude Code
carries on by itself with what a background agent left. Only a `done` is
held (an `idle` is a stop, Esc), and work listed after a turn was over changes
nothing.

A voice call is the one place told at the `done` itself (2026-12-12): the
answer has landed, and someone listening asked for it. The moment the root
says `done` while work holds the turn (`ProgramRecords.answeredWhileHeld`,
`ReportedStatus.answersWhileHeld`, once per `done`, never from a replay),
`SessionManager.programStatus` tells `VoiceCall.answeredWhileHeld`, and the
call reports the answer with its message and how many agents still run
(`docs/voice-call.md`). It is not one of `effects`: the row, its dot, the
banner, `wortel wait` and telemetry see the held turn exactly as above, and
the call hears the turn's ordinary end later too.

Of Claude Code's work, only a subagent holds a turn open
(`ProgramRecords.holdsTurnOpen`, 2026-11-21). Its record ids name the kind
of task, a letter and eight of `[0-9a-z]`: `a`, `r`, `t` and `w` are its
agents, `b` a background command, and the rest monitors and its own
housekeeping. A dev server it started is a `b` record `working` for hours,
and holding the turn on it kept the spinner on and every "finished" dot away
for as long as the server ran; the server is in the running processes
popover instead. A command Claude Code does wait on is said by its root
anyway: it reports `working` ("1 shell still running") after a turn while a
command started since the last message runs that it does not read as a
server or watcher, and while a monitor runs, and `done` beside a server. A
piece blocked on a question holds whatever it is, and other programs' pieces
hold as before. Deep sleep, a half-typed prompt's protection and what a relaunch
remembers (`said`) go by the root, so nothing restored can spin with no record
left to end it.

**What a report comes to** is `ReportedStatus.effects`, pure and tested:

| Report | What happens |
|---|---|
| `working` | the spinner; a turn's end still settling is dropped; and the "finished" or "failed" dot of the turn before goes, since it is working again and that is no longer the news |
| `idle` | no spinner, nothing said (an interrupt, or `done` once the user touched the program) |
| `blocked` | "needs input", the loud kind, with the program's `msg`, else "Waiting for your approval", "Asking you a question", "Waiting for you to sign in" |
| `done` | "turn done", the soft kind, quoting the agent's last answer (below) |
| `error` | "failed", with its `msg` |
| a block that ends (`working`, `idle`, `done`, `clear` after `blocked`) | the dot that block raised is cleared, whoever answered it |
| the same report again | nothing |
| replayed `blocked`, `done`, `error` | the dot, no banner, no sound |

`blocked`, `done` and `error` are announced once they have stood for 0.4s
(`ReportedStatus.settle`), on the timer the App Nap assertion already covers.
A program can change state as fast as it can write, so a banner that is not
louder than the last one the session put on screen is held to one per 3s
(`reportIsTooSoon`, counted from `lastBanner`, which outlives the attention:
a program that blocks and is answered every second still gets one banner in
three). The dot and the note still change; no banner slides in, and a rename
does not post one later either (`refreshAttentionNotification` only rewrites
a banner that was shown).
A program's line is cut to 180 characters for a banner, and loses direction
overrides and invisible characters before it leaves the terminal.

**Against the spec** (revision 0.4, 2026-10-10), checked line by line on
2026-11-19. Followed: both terminators, the pair grammar, skipped malformed
pairs, the last of a repeated key, base64 with or without padding, every
limit as "discard the whole report", an unknown state ignoring its report, a
bad `id` ignoring its report rather than landing on the root, `kind` only
with `blocked`, `app` outside its character set treated as absent, the reply
to the question written before the terminal's own answers to anything asked
after it, working and blocked records dropped when the program exits or the
shell is back. The reply lists the states and kinds, which are exactly the
ones read here. Not followed, on purpose: a full reset (RIS) does not remove
the records (a reset in the middle of an agent's run would leave the session
with no state until its state next changed), and `progress` is not shown.

**What a reporting session's other signals come to**
(`SessionManager.reports`): OSC 9;4 from it is ignored (it is a build the
agent ran, not the agent), a bell raises nothing, and a notification of its
own (OSC 9, 777, 99) is never the news. Codex's turn-end OSC 9 is the start of
its answer with no fixed wording, which is how four in five Codex turns
arrived as "needs input" while notifications were sorted by keyword (measured
2026-11-19). Its approval OSC 9 ("Approval requested: npm test") is good
words, so one arriving within 2s of a reported block becomes that banner's
text.

**Its conversation is read for words only.** A finished turn is announced
with the start of the agent's last answer (`announceFinishedTurn`, below):
Claude Code's transcript, Codex's rollout, Pi's session file, or OpenCode's
database (`OpenCodeStore`, opened read-only). The
file used to be asked for a verdict too: was there a turn at all, was it an
error, a question, an idle compaction. A program that says `done` is not
second-guessed, and a file that can't be found (another `CODEX_HOME`) costs
the quote, never the announcement. What that gives up: Codex says `working`
while it restarts an MCP server and then falls back to a `done` nobody
acknowledged, which is one turn announced twice, and Claude Code 2.1.295 to
2.1.325 said `done` after an idle compaction (fixed in 2.1.326).

**When it ends.** `clear` (the program exited, was suspended, or handed the
terminal on), the agent's marker going, or the shell back at its prompt. A
block goes with the program; what `done` or `error` raised stays, because the
result is still there to look at. Across a relaunch the last state is kept in
`sessions.json` (`reportedState`) and restored for an agent still running,
since it says nothing new until its state changes.

**An agent too old to report.** Codex, Claude Code, Pi, opencode and crush are
known to report (`ReportedStatus.knownReporters`, with the version each needs
and where its release notes are). One of them seen starting has its version
read two seconds after its interface is up (it turned on bracketed paste, so
not `codex exec` or `claude -p`; looked for every half second for 20s,
`ReportedStatus.oldVersionLook`), and is told to update at once if that
version is too old (`SessionManager.watchForSilence`). The two seconds are
for one that reports: it does so as its interface comes up, so a version
misread as old is still caught by its first report, as the 20s used to
catch it. Until 2026-12-14 it
first had to say nothing for 20s, a leftover from when silence was the
evidence. It isn't: a new one that took its question for unanswered says
nothing for its whole run too, and on 2026-12-03 the triangle told someone
running Claude Code 2.1.335 it needed 2.1.295. So the version running
decides (`AgentVersion`), read from where it runs from, and
nothing is run to ask: Claude Code's own installer runs
`~/.local/share/claude/versions/<version>`, Homebrew a folder named for the
version under one named for the agent (any other number in a path is a
toolchain's and says nothing), and npm, bun and pnpm a file in a package whose `package.json` says
(for `node cli.js` the script is read, never node, whose Homebrew folder names
node's version). Only a version found older than the one each needs is told
to update. One new enough, or one whose version can't be read (a binary in
`~/go/bin`), gets nothing: the debug log says what was read, and the session
shows no status, as an agent that never reports does. A voice call on the
session says so too, on its card (`docs/voice-call.md`, "An agent too old
for the call").
Only a version known to be old leaves the person something to do. With
nothing guessed, such a session shows
no spinner and no dot, so it says why, in two places while the agent runs. Its
row has a small orange triangle in the slot where its status would be, the one
a worktree that failed has. And the sidebar's bar shows an orange warning
triangle beside the update and permissions icons (`AgentUpdateIndicator`); a
click opens a popover with which agent, the version it needs, a Release Notes
button, and that the agent has to be started again after updating. The row's
triangle can't be clicked, so the session's menu (its "…", a right-click, the
titlebar's "…") starts with "Update Pi…", which opens that popover, and so
does Session ▸ Update Pi… for the selected session, which puts it in ⌘P.
For opencode the popover also says that from 1.x the new version is a new
install, with the command (`npm i -g @opencode/cli`): its 1.x `opencode upgrade`
stays on 1.x, and `npm i -g opencode-ai` still installs 1.19.6
(`Reporter.install`). With
the sidebar hidden there is no icon to hang the popover off, and the item
opens the agent's release notes instead. It was a grey line under the
session's name first, which read as disabled and was cut off at the sidebar's
width. An agent that does not report in any version
(Gemini CLI, goose, aider, cline) gets neither: there is nothing to update to.

**Known limits.** A server Claude Code does not read as one (it knows
`vite`, `next`, `nodemon`, `serve`, `uvicorn`, `gunicorn`, `streamlit`, and a
package script named `dev`, `start`, `serve`, `watch`, `preview` and the
like; not `python3 -m http.server` or `rails s`) is a command it says it
waits on, so its row is working until the next message is sent.
Codex's own (openai/codex issues, read 2026-11-19):
approvals inside background subagent threads are not reported (#61124), a
stalled subagent can hold `working` (#60325), and startup dialogs are not
covered (#61778). A crashed agent leaves `working` until the marker sweep
finds it gone, within about two minutes. A new Claude Code can still go
unheard for its whole run: 2.1.335 sends its question and DA1 in one write,
reports if the status answer comes first and never if DA1's does (measured
2026-12-03, on a pty with a script answering in each order). The keeper answers
both in the order asked, from one read and one queue (`KeeperServer`,
`Session.replies`), and the app's copy answers nothing
(`ghostty_surface_set_responds`), so where a DA1 answer that comes first could
come from was not found. Which run it was is not known; every Claude Code
running then had been started by one relaunch, which resumed eleven at
once. Such a run is told nothing (above); quitting the
agent and starting it again asks again. And Wortel's: Claude Code and Pi ask
their question once, at startup. One that was already running when a Wortel
that answers was installed asked a Wortel that did not, and says nothing
until it is next started. It does not get the "out of date" triangle, which is
only for an agent seen starting. One started while Wortel was closed is
answered by the keeper and reports as usual.

**Tested how.** `ProgramStatusTests` (the grammar and the records),
`ReportedStatusTests` (every effect), `ProgramStatusWatchTests` (what is
heard), `KeeperTerminalTests` (the answer, byte for byte, before DA1 asked
behind it) and `KeeperTerminalProtocolTests`, which runs what Claude Code does
on a real pty with no app attached and checks the status answer came first. What `SessionManager` does with an
effect is not in the test target, so that half is checked in a running copy
of the app: `scripts/verify-agent-status.py` starts stand-in agents that say
what a script tells them to, under the names the shell integration knows
(`codex`, `claude`, `pi`, `opencode`, `gemini`), and reads the app's log for
what it decided. Fifty-three cases: a turn, a block and its answer, timing,
rubbish, programs that never say `done`, old versions, plain programs,
background agents and servers, terminals dropped out of sight, and the app
closed and reopened around five sessions. `--real` adds the real Claude Code
being put to sleep and woken, and the real Claude Code waiting on a `sleep 20`
it started in the background and then starting a dev server (`npm run dev`)
and finishing beside it (2.1.330, 2026-11-21: working until the command
ended, then one turn-done; turn-done with the server still running). `--soak`
is the nearest thing to a day of use: twenty stand-ins, forty random changes
of state each, some standing and some flickering past faster than an
announcement settles, held against the log three ways (every report sent was
heard, in order; everything announced has a state that stood behind it; every
state that stood was announced, and taken back when it ended). Three seeds,
2,400 changes, on 2026-11-19: all held. Run both before a change here ships.

The last step, the banner itself, is not something a log can see. On
2026-11-19 a copy signed with a development certificate (an ad-hoc one is
never shown a banner) posted the three kinds to a person watching: the banner
each time, the soft chime for a finished turn, the alert sound for "needs
input" and "failed". Each post is logged now (`banner handed to Notification
Center … allowed= banners=`), so "the dot came and the banner didn't" can be
told from "nothing was raised".

Writing the script found five things no unit test had:
the terminal core's limit on notifications (below), a finished turn announced
twice after a background task's question, a "finished" dot left on a session
that was working again, a stale "needs you" in `wortel list` after an agent
died while blocked, and the selected session of a Wortel never brought to the
front counting as watched ("Away from the Mac").

To watch it: every report is logged as `status …` in the `agent-status`
category (`docs/debugging.md`).

## What else a program can say

Heard for any session, agent or not, and each of them said outright.

1. **A notification of its own** (OSC 9 with text, OSC 777, OSC 99). It
   raises attention and a banner. Wortel reads it off the pty itself
   (`ProgramSignalScanner`, `TerminalNotificationReader`), where libghostty's
   core would have: the core allows one desktop notification a second for the
   whole app and drops one that says the same as the last inside five seconds
   (`showDesktopNotification` in Ghostty's `Surface.zig`). Right for one
   terminal; in a window of agents, two that finish in the same second were
   one notification, and the other was lost without a trace. Measured
   2026-11-19: three sessions sending the same approval text a second apart,
   one arrival. What the core forwards is now ignored for a terminal whose pty
   Wortel holds, and the limit is kept per session instead: one banner a
   second, the rest changing the dot quietly. One sent while Wortel was
   closed is the dot and no banner.
   This is what a Codex older than 0.163 still sends for a turn end and an
   approval, while it believes its terminal is unfocused. Sorted by how the
   text *opens* (`AttentionKind.classify`): a request leads with its request
   ("Approval requested: …", "Waiting for Approval"), so only the title and
   the first 40 characters of the body are read, and anything else is a turn
   that ended. A word somewhere in the text decides nothing. `wortel notify`
   takes the same path.
2. **The bell** is "needs input".
3. **Progress** (OSC 9;4) is the spinner and nothing more. The bundled shell
   integration sends it as a command starts, except for programs known to stay
   open (agents, editors, pagers, REPLs: `_ghostty_wortel_interactive` in the
   zsh, bash and fish integrations), and tools like cargo send their own. Its
   end clears the spinner. It is not read as a turn that finished.
4. **A command ending** (OSC 133;D) clears the spinner, and after 10s or more
   in a session you are not looking at raises "finished", or "failed" on a
   non-zero exit. Ignored while an agent's marker is live: Pi wraps every
   message it draws in 133 marks, and the core closes a "command" for each.

Focus still matters to an old Codex: it sends its own notification only while
its terminal reports unfocused (DECSET 1004). Wortel reports per-surface focus
as first responder **and** key window (`SurfaceView.updateFocus`), so
switching sessions, ⌘-tabbing away and minimising all reach the agent.

**What is not read, and was.** A title was read for a spinner glyph and for
"Action Required". A screen was hashed once a second per agent, and one that
kept changing and then held still was a turn ending. Progress ending was a
turn ending. A stopped screen was searched for the wording of a prompt. The
agent's conversation file was asked whether any of those guesses had been a
turn. Each was right most of the time, and each incident about a dot in
`docs/incidents.md` is one of them being wrong: a recap read as a turn, a
repaint read as work, "would you like" read as a prompt. They are gone, and
with them the timer that read every agent's screen.

**What that costs.** An agent that reports nothing has no spinner and no
turn-end notification: Gemini CLI, goose, aider, cline, cursor-agent, and any
agent in a version from before it reported. A notification or a bell of its
own still arrives.

## While a terminal has no surface

A session whose terminal was dropped out of sight (`docs/glossary.md`) has no
libghostty surface in the app; the keeper still has its terminal, and the app
still reads the session's output from the keeper. Status reports are heard as
always, since `ProgramStatusWatch` reads that output, not the surface. For the
rest, `SignalScanner` reads it (OSC 0/2, 7, 9, 9;4, 99, 133;D, 777 and BEL)
and raises the same `SurfaceView` callbacks, until a surface is restored and
takes over from its snapshot on, so nothing is raised twice. The program's
terminal queries are answered by the keeper either way, so an agent at work
loses nothing when its surface goes. `../../docs/decisions.md`, 2026-11-20.

## While an agent is asleep

A sleeping session (`docs/glossary.md`) has no agent and no marker, only its
shell. Its dot, ring and unread state are whatever they were: nothing about
going to sleep or waking raises or clears attention. The agent's exit when it
is ended (status 143) is not read as a command that failed
(`SessionManager.sleepIsSettling`), and the resume typed on waking is confirmed
as Wortel's own (`AgentConversation.confirms`), so it is not counted as an
agent someone started. Which clock an agent is on comes from its own record,
not from these signals: Wortel's signals only say "working", which keeps it
awake. To see why an agent is still awake, or that one went:

```sh
log stream --level info --predicate 'subsystem == "com.gielcobben.Wortel" && category == "sleep"'
```

## Still true, and learned the hard way

- macOS notification banners require a signed `/Applications` build
  (`./scripts/release.sh`); ad-hoc Debug builds only get the sidebar dot and
  Dock badge.
- macOS asks about notifications once, so the question is put with the first
  banner or the first reminder, never at launch
  (`AppDelegate.whenNotificationsAnswered`). The first banner waits for the
  answer and is dropped if its session was seen to meanwhile. Once macOS has
  an answer a post is handed over in the same call, as before. Reminders
  handed over again at launch and on the way out skip the question
  altogether (`scheduleReminderFallback(asking: false)`): launch has not
  read the answer yet, and the way out cannot wait for a reply.
- Ghostty's GTK apprt drops progress not refreshed within 15s. Wortel must not
  copy that: a spinner that is still true must not go out. Stuck-busy safety
  comes from the command ending at the next shell prompt instead.
- **A failed `KERN_PROCARGS2` read is not an absent agent.** `AgentLiveness`
  finds most agents only by their arguments, because the cheap `p_comm` pass
  misses them: pi, gemini and amp are `node`, aider is `python3`, and Claude
  Code renames itself to its version (`p_comm` reads `2.1.272`, measured).
  That read is a size probe followed by a read, and a live process can grow
  its argv in between, so it fails routinely on a healthy one. Flattened to
  "no arguments" it looks exactly like a process that was searched and didn't
  match, and the minute sweep once declared a running Pi gone and deleted its
  marker. `ProcessTable.argumentsIfReadable` returns nil for "couldn't read",
  `locate` turns that into `.unknown`, and `sweepsBeforeDroppingMarker` means
  no single reading can delete a marker. Anything else that decides an agent
  is gone owes the same two guarantees. The sweep runs on its own timer, once
  a minute while any agent is running (`updateMarkerSweep`).

## Away from the Mac

A session never raises attention while you are looking at it
(`isActivelyViewing`). That used to mean "Wortel is frontmost, the window is
on screen, the session is selected", so walking away from an agent mid-turn
cost you its turn end: no dot, no banner, because the window was taken for
your eyes.

Now nobody touching the Mac for a minute (`SessionManager.awayAfter`; any key,
click, scroll or pointer move, in any app) counts as not looking. The idle time
comes from `CGEventSource.secondsSinceLastEventType(.combinedSessionState, …)`
for any input type, which needs no permission, and it is read only when a
signal arrives: no timer. The selected session then raises its dot and banner
exactly like one in the background. Using another app was already "away".

"Frontmost" is AppKit's word (`NSApp.isActive`), not only the flag the app
layer sets on activate and resign. The flag starts out true, so a Wortel that
was never in front (opened in the background, as a login item is, or relaunched
behind another app) took its selected session for watched and raised nothing
for it. Found 2026-11-19, in a copy opened in the background.

What clears it differs on purpose. A background session's attention is
answered by Wortel coming forward with it selected, or by selecting it. An
attention raised while its session was *already on screen* can't be answered
by being on screen: a display waking from sleep uncovers the window, and
re-activation can happen without anyone reading anything. So such a session is
remembered (`raisedWhileAway`), and `appDidBecomeActive` and
`windowVisibilityChanged` leave it alone; it clears when you type, click,
paste or scroll in its terminal (`SurfaceView.onUserInput`, the hook the screen
sampler already uses), or select it as usual. Coming back and clicking
another session leaves it as any background session's dot. A `wortel send`
into it doesn't clear it either (`onScriptedInput`): text typed by another
agent while you're gone is not you coming back.

## What the banner says

A finished turn (`announceFinishedTurn`) is announced with the start of the
agent's last answer, not a fixed "Finished, your move": with three agents
going, the fixed text said a turn ended and not which one or how it went.
`AgentAnswer` makes the first paragraph of prose of the final message into
plain text: code blocks, tables, rules, JSON and HTML lines skipped (an HTML
line break inside a line is a space), headings
skipped unless nothing else is left, list markers dropped (each item made a
sentence), emphasis, links, images and code spans unwrapped, whitespace
collapsed, cut to 180 characters at a word with an ellipsis.

Where it is read from, each found the way resume finds the conversation
(`liveConversationID`), only the last 256 KB, off the main thread:

- **Claude**: the transcript (`ClaudeTranscriptTail.lastAnswer`).
- **Codex**: the rollout (`AgentConversation.Codex.turnReading`, which also
  finds the one a `/new` or `/resume` inside Codex moved to):
  `task_complete`'s `last_agent_message`, else the last assistant `message`.
- **Grok**: its session's `chat_history.jsonl`
  (`AgentConversation.Grok.lastAnswer`), if written since the turn began:
  the last `assistant` line's text. Its `done` message only says how long
  the turn took.
- **Antigravity CLI**: nothing is read. Its `done` carries the start of the
  answer as its `msg` (`ReportedStatus.doneSaysTheAnswer`), which the
  banner takes as written. Every other program's `done` message is left
  out: Pi's names the session.
- **Pi**: the session file a turn wrote since it began
  (`AgentConversation.Pi.turn`, which also finds the one a `/new` or
  `/resume` inside Pi moved to, one picked with `pi -r`, and one in a
  session folder set by the person; `docs/voice-call.md`, "Which Pi
  file"): the last assistant `message`'s text.

The fixed text stays for everything else: another agent, no conversation id,
an answer that is only code, nothing written since the turn began. The text is
the agent's own, so it is quoted as written, dashes and all.

A block is announced in the program's own words where it gave any (`msg`, or
its notification), else "Waiting for your approval", "Asking you a question",
"Waiting for you to sign in". An error is its `msg`, else "Stopped with an
error".

## The name on the banner

A notification is posted with the session's name, and the session is very
often renamed moments later: `announceFinishedTurn` raises the attention and
then calls `considerAutoName` on the next line, which runs the on-device model
off-main and comes back seconds afterwards. The agent-title path
(`adoptAgentTitle`) renames on the same terms.

Left alone that produces a banner reading "Session 3" beside a sidebar row
reading "Wortel memory usage visualization" — one event described by two
names, which reads as a notification about a different session.

So `SessionManager` remembers what each standing notification says and
re-posts it when the session is renamed. The app layer keys notifications by
session id, so the re-post replaces the banner in place rather than adding a
second one, and it goes out with `alert: false`: the ding belonged to the
original event, and correcting a name is not a new one.

Bounded to a minute (`attentionRewriteWindow`). The renames this exists for
land within seconds; past that the banner has been seen or dismissed, and
putting a fresh one on screen for an event already dealt with would be worse
than the stale name it corrected.
