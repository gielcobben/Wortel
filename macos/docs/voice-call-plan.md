# Voice call plan

A plan, not a record of what the app does. Written 2026-12-11 from the
`voice-timing` branch, after the voice call session's review. Nothing here is
built. When a step lands, its behaviour moves to `voice-call.md` and
`../../docs/decisions.md`, and its section here is deleted. When all are done,
so is this file.

Speech to speech (one model that hears and talks) is left out for now.

## Where the time goes today

Measured in the owner's first call on the phase 1 build (2026-12-11, the
"timing: reply" lines of 17 replies), each time counted from when the user
really stopped:

| Step | Where | How long |
| --- | --- | --- |
| The loudness gate says the user stopped | `VoiceText.Gate`: a quarter second of quiet, counted in 20 ms windows | **1.2 s** in that call (it counted 12 buffers, and the microphone's are 100 ms, not 21 ms: `quiet=1200` in every line). Fixed the same day (step I, `voice-call.md`): 0.25 to 0.35 s expected, plus the wait for recognition to catch up, both in the next call's timing lines |
| The pause that ends the turn, counted from the gate | `VoiceText.pauseToEndTurn`, times the Settings pause (0.7, 1, 1.5) | 0.7 s, 1.5 s after a comma or a word like "and" |
| The mind's first words | `VoiceBrain` | 0.55 to 0.75 s on six of seven plain turns; 2 to 5 s when it used a tool first (before step 3) |
| The first piece made | `VoiceText.pieces`, the synthesizer | about 0.3 s after the first text, most of it waiting for a clause to end |
| The first sound | `VoiceSpeaker` | about 10 ms after the piece is made |

A plain turn was a median 2.9 s from the user stopping to the first sound
(seven turns): 1.9 s of it before the mind was even sent the turn. Step I
(built 2026-12-11) takes about a second off that, less whatever the wait for
recognition to catch up costs; step 4 (built the same day,
`voice-call.md`, "Speculative replies") then runs the pause and the mind
side by side.

## Order

Four phases; phases 1 and 2 are built (2026-12-11) and wait for the owner's
call.
Numbered steps are the first plan's; lettered steps were added
on 2026-12-11 from the review's findings. The owner tries a build at the end
of each phase, with the list under "The owner checks" for that phase.

| Phase | # | Step | Size | Why here |
| --- | --- | --- | --- | --- |
| 3. Smart | D | The echo rule on final results | small | Recording and replay are built (2026-12-11); this waits for recorded calls with the voice's echo in them |
| | 6 | Smart Turn: judge it on recorded turns, then turn it on | small | Built and watching (2026-12-12); deciding waits for the owner's recorded turns. Silero VAD not built |
| 4. Polish | G | The card's empty state, and sleep's cost | small | Needs the owner's answer on the empty state |
| | H | Scroll back: a real trackpad, the record, Copy | small | Built; needs the owner's hand |
| 5. Languages | 1 | A second recogniser (dictation), Settings in Hearing and Speaking, a language per session, the call's menu (the card's language pull-down since 2026-12-12), Dutch in what the app says | large | Built 2026-12-12 (`voice-call.md`, "Hearing"); the owner's checks below |
| | 2 | NVIDIA's Nemotron through FluidAudio, as a third recogniser behind the same seam | large | Built 2026-12-12 (`voice-call.md`, "Nemotron"), proved on the owner's recordings through the replay, never in a call; the owner's checks below |
| | 2b | NVIDIA's Parakeet through FluidAudio, a fourth recogniser, read again every quarter second | large | Built 2026-12-13 (`voice-call.md`, "Parakeet"), proved on the owner's recordings through the replay, never in a call; the owner's checks below |
| Parked | 7 | Voices per session, and a receptionist | large | See its section |

Sonnet stays the default model throughout (`docs/decisions.md`,
2026-12-11).

Each step is a commit on `voice-timing`. Each one: the app builds without a
new warning, `./scripts/check.sh macos` passes, and `voice-call.md` is kept
true in the same commit. Only `VoiceText.swift` is compiled into the tests,
so a rule that can be pure goes there with its tests; the rest is proved by
a small program of its own or by the timing line in a real call, and the
commit says which.

### The owner checks

**After phase 1**, in one call on the Mac's speakers:

1. Cut in halfway through a long reply, then ask "what was the last thing I
   heard you say?". It should know, and it should not repeat the part heard.
2. Get it to ask "do you want me to run it again?" and answer "yes, run it
   again" at once. The answer must count.
3. Say half a request for Claude Code, stop for a second, then finish it.
   One message reaches Claude Code, the whole one.
4. Cough or type while it thinks. It still answers.
5. A long reply (over a minute of talking) never shows an empty row under
   its last lines; a three-line turn has no faded top line; with a call
   waiting, "Later" is on one line.

**After phase 2**: a call feels quicker throughout (the timing lines say by
how much); a request for Claude Code is acknowledged in words before it is
sent; the first reply of a new call is as quick as the fifth; talking over
the voice makes it give way at once, and a cough only dips it; on the
Mac's speakers, a quiet "no, stop" while it says what it will send stops
it, and it never stops for its own words (the `barge-in: words with the
gate shut` lines say why each time).

**Before phase 3's other steps**: record a call (Record This Call in the
menu bar's call section): the red dot and "Recording this call" show at
once, and the file plays in QuickTime. Then replay it in both modes
(`voice-call.md`, "Replaying it") with a marks file.

**Smart Turn, watching** (step 6, built 2026-12-12, `voice-call.md`,
"Smart Turn, watching"). Record a call (Record This Call) with the log
open (`log stream --level debug --predicate 'category == "voice-call"'`),
in English and in Dutch: finished requests, pauses mid-thought ("so I
want to... change the header"), a short "yes", a cough. At the start the
log says `smart-turn: on for this call, watching only` and `the model
loaded in N ms`; nothing about the call is different. After each turn
there is one `smart-turn: turn ...` line: `p` is high (over 500) after a
finished sentence and low after a pause mid-thought; `would have cut off`
marks a pause where the policy would have ended the turn and today's rule
didn't, and `would have saved` or `kept the user waiting` how much sooner
or later the policy would have ended it. At the end, `smart-turn: the
call, ...` has the totals. Worth writing down: the cut-offs, the time
saved and the time cost, per language, and the judgement time. Then
replay the recording with `--gate-only --smart --marks` against a marks
file written while listening: the two "Marks" blocks count the cut-offs
and the time to turn end for today's rule and for the policy.

**Smart Turn's longer wait** (2026-12-13, `voice-call.md`, "Smart Turn
decides the unsure pauses"). Record a call with the log open, and pause
mid-sentence after words that look finished ("I want to change the
header... on the home page"), a second or so, several times, and finish
some requests plainly. At the start the log says `smart-turn: on for this
call, watching, and waiting longer where it is sure the user goes on`.
On a mid-sentence pause the log says `turn: Smart Turn is sure the user
goes on (p=N), the pause waits 1500 ms` (times the setting) and the turn
is not cut off when you go on within that; nothing shows on the card. A
finished request is answered no sooner than before, and at most 0.8 s
later (about one in nine, by the recordings). The first turn of a call,
before the model has loaded, ends by the word rule. In the events,
`turn end ... by=smart` marks the turns it waited on; count the cut-offs
(a `by=rule` turn end you went on from within 3 s) and the `by=smart`
turns that were finished. If finished turns wait too often, raise the
bar (`VoiceText.smartTurnUnsure`, lower) before shortening the wait.

**After phase 3**: pausing mid-thought ("so I want to... hmm... change the
header") isn't cut off; a finished sentence is answered sooner than before.

**A change of device** (step E, built 2026-12-12 and proved only offline,
`voice-call.md`, "A change of device"). Each of these while it speaks (a
long reply), while it listens, and asleep, in one call, with the log
open (`log stream --level debug --predicate 'category == "voice-call"'`,
or `log show` after):

1. Wired headphones in, then out.
2. AirPods connected (put in the ears, or chosen in the menu bar), then
   disconnected (back in the case).

Each time the label says "Switching audio" for about three seconds
(AirPods perhaps five to seven: the voice waits until the device has been
quiet 2.5 s), then the state it was in. Listening comes back sooner than
the voice: speak as soon as you like after the change. Speaking, the
sentence that was cut is said again from its start, once, with no hole and
no garble, however many changes one plug-in posts. Listening, a sentence
you were halfway through when it switched goes on as one turn. Asleep,
"hey Claude" after the switch wakes it. The log has, in order:
`audio: the device changed (...)`, `audio: the call was <state> at the
change`, while speaking `audio: the voice was cut, ...`, any
`audio: another change in the switch (..., building again in N ms)`,
`audio: the microphone is back N ms after the change ..., listening`
(once for each engine), then `audio: switched in N ms (..., try 1): input
A Hz ... to input B Hz ...` with the new rates (AirPods' microphone most
likely 16 or 24 kHz), and `audio: the call carries on <state>`. Worth
writing down: how many changes one plug-in posts and how far apart,
whether the later ones reach the new engine (`another change` after
`microphone is back`), N, and whether `engine running` said yes or no. A
`the switch failed` line, or a call ended with "The microphone or speakers
changed and the call could not carry on.", is a failure to report with its
error code. On AirPods the rest
of the Mac's sound drops to call quality while the call is on: expected
(Apple's support article 102217).

**Opening the menu bar menu mid-call** (built 2026-12-13, `voice-call.md`,
"A finished call's microphone"). Two calls in a row, with the log open:

1. In the first, open the menu bar item's menu and tick Record This Call;
   talk a little; end the call.
2. Start the second within a minute, open the same menu, tick Record This
   Call, and keep talking while you do.

No `audio: the device changed` line in either, no "Switching audio" on
the card, and nothing you said while the menu was open is missing from
the turn. Then three calls in quick succession (end one, start the next
at once): each starts and hears, and none ends with "The microphone or
speakers changed and the call could not carry on." If a change line does
come, it now says whether the devices and formats were the same and how
long after the engine's start, and a same-device change should read
`the engine started again in place` and the microphone back within about
half a second: note the time. Headphones in and out still switch as in
the check above.

**What the voice says and what stops it** (step F, built 2026-12-12,
`voice-call.md`). Over a long reply, say "got it", then "okay okay": the
voice carries on, and the card keeps the reply's words (your words don't
replace them). Say "wait, stop": it stops, and your words show. Put it to
sleep, then say "I told Claude to wake up" in the middle of a sentence,
"Claude's done" and "Claude Code is slow": it stays asleep. Then "hey
Claude": it wakes; asleep again, "Claude, wake up" wakes it too. Over the
end of a question that closes a reply, say "yes": it is sent, and shows
as your turn; say "mm-hm" over a statement that is followed by a
question: nothing is sent. A reply with a dash or an emoji
in it, if one comes, is spoken with a pause and without the emoji. Saying
nothing to speech meant for someone else in the room is not built (no
safe way yet, `voice-call.md`): decide whether it should be.

**After the first real calls** (built 2026-12-12). With Record This Call
on: put it to sleep and say "hey Claude" two or three seconds after the
sleep line ends: it wakes (the log says `sleep: woken by voice`, not `in
the sleep line's echo`), and the recording runs on through the sleep
and the wake, red dot on the sleeping card. Say "hey cloud" or "hay
Claude": it wakes; "hey, glad you're back": it stays asleep, and the log
gives the turn's shape (`opens with a greeting: yes, a name-like word
second: no`). Over an announcement, a quiet "no, stop" stops it at once;
someone else talking quietly in the room doesn't (a `voice carries on
(guess)` line). When a cut-in's words come to nothing (the log's `the
turn that cut in had no words`), the mind asks what you said rather than
answering a guess. Pause mid-sentence after "and" for two seconds: when
Smart Turn heard it unfinished (a `held:` line) the turn waits for you,
and goes on as one. Read the `level:` lines and `audio: input gain
control ...` after the call.

**After the second recorded call** (built 2026-12-12, replayed, not yet
in a call). With Record This Call on: say three words of a sentence and
stop for four or five seconds, then go on: it waits, and takes it as one
turn. Stop for longer than twelve (six until the third and fourth calls):
it answers with a short prompt to go on,
not a guess (the log: `turn: held for the user to go on, they didn't`).
Say "um" alone and nothing after: nothing is sent (`turn: fillers alone
... dropped`). The user's level only watches since the fourth call
(`voice-call.md`, "Watching only"): have someone talk across the room,
at their normal level, after your third turn, and the log says `level: a
sound would have been kept out` or `words with the gate shut would have
been kept out` while their words still get in (the mute button is for
that). Lean back or speak softly in a turn and watch for those same
lines on your own words: that says the margin (17 dB,
`VoiceText.UserLevel.margin`) is too small for you. Send the log's
`level:` lines.

**The card, resized** (built 2026-12-12, proved off screen only). Drag a
side of the card: it widens to that side, the pointer showing the resize
arrows only over the edge. Scroll up to open the history and drag its top
edge: more rows, one at a time, and it stays open while held. Double-click
an edge: back to the standard size. End the call and start another: the
size is as it was left. Try it with the card over another app's window,
and on the second screen if there is one. Your own turns are in the text
colour now, lighter in weight than the voice's.

**The card and the Dock** (built 2026-12-12, the rule tested, not seen
in the app). Start a call: the card is whole above the Dock, where it was
left. Put it bottom left, end the call, make the Dock bigger or move to
another display, start a call: bottom left again, 16pt above the Dock.
During a call, turn Dock hiding off and on, or resize the Dock under a
card at the bottom: it moves clear within half a second.

**The card, snapping** (built 2026-12-12, proved off screen only: its
feel is the owner's to judge). Move the card slowly into each corner and
the middles of the top and bottom: it is pulled onto the place a little
before it gets there, and lets go again a little farther out. Flick it
quickly across the middle of the screen: it passes through. Pick it up
from a corner: no tug. Hold Command and drag: no snapping. Open the
history and drag its top down about two rows below nine: it drops closed;
back up, it comes out again. A side edge near the standard width stops
there. Put a wide card in a right corner and drag its left edge: the
right edge stays. Scroll the history up, then back to the bottom, and
talk: it follows again. Move the card with the history open: it stays
open. Put the call to sleep with Wortel in front and wake it: the card
comes back to where it was, not the top right. A long turn sliding up,
and the history scrolled, fade out at the card's own top edge. Worth
saying back: whether the catch is too eager or too shy, and whether the
centre place gets in the way.

**Mute** (built 2026-12-12, the card drawn off screen only, not tried in
a call). With Record This Call on and the log open:

1. Press the mic (left of the moon) while the voice is mid-sentence: it
   stops at once, the mic is lit and struck through, the label says
   "Muted. Say “Hey Claude” to unmute", and the card stays where it is,
   Wortel in front or not. Talk to someone in the room for a while:
   nothing is sent, and the card doesn't pulse at you.
2. Press the mic again: no "I'm here.", the label says "Unmuted" for two
   seconds, then Listening. Mute again and say "hey Claude": it is a
   wake by voice ("I'm here.", or an answer if you said more).
3. Mute, then ask Claude Code something from the terminal and let it
   finish: the voice stays quiet (the label's tooltip says there is news,
   the log `sleep: muted, a session update is held`). Unmute: it tells
   you.
4. Mute, then press the moon: the moon lights, the mic goes out, the label
   says Sleeping, and with Wortel in front the card tucks into the
   titlebar's button. Press the moon (or the mic) to wake it: "I'm here."
5. Say "hold on a minute": the voice says you can say hey Claude or press
   the mute button, then the call is muted, the card in place.
6. Muted, look at the titlebar's call button (a struck-through mic, orange
   dot, "Click to unmute") and the menu bar's item ("Muted · session",
   "Unmute Voice Call"); click either: unmuted, without a word.
7. With the history open, mute and unmute: it stays open. Move and resize
   the card while muted: nothing different.
8. After the call, the recording's events file has `mute` and `unmute
   by=click` (`by=card` before 2026-12-13) or `by=voice`, and `sleep` where the moon turned a mute into
   a sleep.

**After the third and fourth calls** (built 2026-12-12, the rules tested
and the holds replayed, not yet tried in a call). With Record This Call
on and the log open:

1. Ask a few plain questions: each answer is a sentence or two, with no
   "let me know if" and no question at the end unless it needs your
   choice. Ask for more on one: it says more.
2. Say "okay" or "thanks" after an answer, and say something to
   yourself ("hm, where was that file"): it says nothing and the card
   goes back to Listening (the log `turn: answered with silence`, the
   timing line `outcome=silent`). Then ask something: it answers as
   usual.
3. Ask Claude Code something that takes a while, then ask the voice a
   question with a long answer ("explain how the sidebar sorts"). When
   Claude Code finishes during that answer, the voice stops at the end
   of a sentence, never mid-word, and opens on the news, without saying
   you interrupted (`update: broke in at a sentence's end`). With only a
   sentence or so left it finishes first (`it finishes first`). Talk
   over it as it is about to break in: it gives way to you, not the
   update (`the break-in was called off` or none at all).
4. Say three words of a sentence and stop: after about a second and a
   half the card's line says "Waiting for you to go on". Go on within
   twelve seconds: one turn. Do it again and click that line: it sends
   what you said at once, with no "you trailed off" from the voice.
   Again, and say "that's it" (or "dat is het"): the same, and "that's
   it" isn't in the turn (`turn: held, the user closed it in words, sent
   now`).
5. Say "um" and nothing after: the line says it is waiting, and after
   twelve seconds nothing is sent.
6. Talk to someone in the room without muting: their words get in as
   they did before the level was learned; the log says what it would
   have kept out. Send the `level:` lines with the recording.

**Words before a mute** (built 2026-12-13, by rule tests only, never in
a call). With the log open:

1. Say a request and press the mic before the pause runs out: the
   card's mic lights at once, the request is answered aloud with the mic
   still lit, and the voice asks nothing back. The log says `turn: muted
   with N words in hand, the turn ends now and is answered`, and the call
   is muted once the reply is over.
2. While that reply plays, talk: it carries on, nothing you say is sent,
   then or at the unmute.
3. Mute with nothing said: muted at once, the voice stopped, as before.
   Mute while the voice talks and you don't: the same.
4. Say something, press the mic, then the moon at once: asleep, the
   reply stopped.
5. Say something, press the mic, then the mic again while it answers:
   unmuted, the reply goes on, and you are heard from there.

**After the fifth call** (built 2026-12-12, the mute replayed on that
call's recording, not yet tried in a call). With Record This Call on:

1. Mute, say a sentence, wait a second, unmute with the mic: nothing of
   it is sent or shown, and the voice says nothing (the log `turn: what
   was heard up to the unmute is dropped`). Do it again, clicking unmute
   while still talking: still nothing of it.
2. Mute in the middle of your own sentence: since 2026-12-13 that
   sentence is answered (the next check), not dropped.
3. Mute, then say "hey Claude, what time is it": only the question is
   answered.
4. The same with the moon instead of the mic.
5. Ask the voice to suggest something ("what should we test next?"),
   then answer only "okay" or "yes": it goes ahead, it doesn't stay
   silent. Then, after it has finished something, say "okay, thanks":
   silence is right there.
6. Say "so I was thinking we could." and stop: the card says "Waiting
   for you to go on", as it does after a comma. Then say "that's it" or
   click the line to send it. One click is enough (a fix after the
   review of 2026-12-12: the first click used to do nothing).
7. Put the call to sleep, then say "hey Claude, what's 2 plus 2": the
   mind gets the whole question, the number kept.
8. End a few turns on "so", "I guess", "I guess so" and "where it comes
   from": each is answered within about 2 s, and the card never says
   "Waiting for you to go on". Then say "so I want to" and stop: that
   one still waits.
9. After the voice has finished something, say "okay, thanks": nothing
   is said back, then or a few seconds later.
10. Have Claude Code start a background agent and answer you, then ask
    "is it done?": the voice says it has answered and an agent is still
    running, not that it is still working.

**An answer while background agents run** (built 2026-12-12, the rules
tested, not yet tried in a call). With the log open: in a call, ask the
voice to have Claude Code start two background agents that take a few
minutes (for example two research subagents run in the background) and
answer you meanwhile. When its answer is written, the voice tells you it
answered and that agents are still running, with the gist of the answer
(`update: answered while 2 background agents run, told`), while the row
keeps its spinner. Ask "is it done?": it says it has answered and agents
are still going, not "still working"; ask it to check: the answer, not "so
far this turn". When the agents finish: if Claude Code adds something, you
hear it; if not, one short line that they finished. No answer is told
twice. The sidebar, its dot and the banner behave as before.

**Supertonic 3, the second voice** (built 2026-12-12, proved offline in a
harness, never in a call; `voice-call.md`, "Supertonic 3, a second
voice"). With the log open (`log stream --level debug --predicate
'category == "voice-call"'`):

1. Listen to the samples first (the report gives their folder) and say
   whether it is worth trying in a call.
2. Settings, Voice, Speaking, Engine: Supertonic 3. A "Not downloaded" row
   shows 222 MB and the licence link, and nothing is fetched yet. Start a
   call: Apple's voice, and the log says `voice: supertonic-3 chosen and
   not downloaded, Apple's voice speaks this call`. End it.
3. Download: a bar with megabytes, Cancel stops it and the row says "Not
   downloaded" again; Download again goes on from where it was, then
   Preparing for a few seconds, then "Downloaded". It is in the data
   folder's `voice-models/supertonic-3`, and nothing else was fetched
   (Little Snitch or `nettop` if you want to see it: huggingface.co and
   its CDN only).
4. Start a call: `voice: supertonic-3 loaded in N ms` within the first
   second, and the first reply after that line is in the new voice. Its
   first audio comes as quickly as Apple's did.
5. In English, then Dutch (the card's language pull-down): the
   voice switches language between replies and stays Supertonic. A reply
   of several sentences has no long gaps and no clipped first sounds ("f",
   "h", "s"). Times, versions and numbers are read right ("at 9:30",
   "version 0.18.7", "1234 lines"); listen for English words in a Dutch
   sentence.
6. The language pull-down's Voice list shows Female 1 to Male 5 with the
   Settings voice checked. Pick Male 1 mid-reply: the next piece is in it
   (`now voice M1`), and Settings shows Male 1 afterwards.
7. Cut in halfway through a long reply, then ask what you heard last: it
   knows, within a word or two, and the card's words stopped where it did.
8. Remove: the folder is in the Trash, the row says "Not downloaded", and
   the next call is Apple's. Engine back to Apple: nothing loaded (no
   `supertonic-3` line).
9. The same by hand, if wanted: `defaults write com.gielcobben.Wortel
   VoiceCallSpeakingEngine supertonic-3` (and `VoiceCallSpeakingVoice.supertonic-3
   M1`) shows in Settings as chosen; the download is still its button.
   That id is for a Mac that shares its data folder with Debug builds;
   otherwise a Debug build's is `com.gielcobben.Wortel.dev`.
10. Worth writing down: N from step 4, any `couldn't make a piece` line
    (Apple's voice says that piece), and whether a reply ever mixed voices.

**What the session is told about a call** (built 2026-12-12, not tried):

1. After the build is running, open `~/.claude/skills/wortel/SKILL.md`: it
   ends with "When a voice call drives this session". (If you ever edited
   that file, Wortel has left yours alone and the section is not there.)
2. In a new Claude Code session, on a call, ask for something that needs
   the code. The message in the terminal starts with "From the voice
   call:", and the answer starts with two or three plain sentences before
   any table or code.
3. Ask for something with a name said unclearly. It finds the near match
   or asks, and does not act on a name that matches nothing.

**Claude Code's Stop hook** (built 2026-12-12, Debug, not tried; a new
session is needed: shells opened before this build have no hook):

1. Open a new session, start Claude Code, and type `/hooks`: a Stop hook
   from the plugin `wortel` is listed. `/plugin` lists `wortel` (inline).
   Nothing about it was shown at start.
2. Ask it something short and watch the turn end: no "hook" line, no
   delay you can feel, nothing printed.
3. Call it, and ask for something that starts a background agent and
   answers at once. The voice tells you the answer unasked, once; when
   the agent finishes and Claude carries on, it tells you what is new.
4. Ask a question it answers in words alone while that agent still runs
   ("what branch are we on?"): told unasked, within a second.
5. Say "call me back when it's done" and hang up: it rings when the
   answer is written, background work or not.
6. In a session opened before this build, the same as 3 to 5: it still
   works, by the transcript (slower by a few milliseconds, no difference
   heard).

**Codex and Pi sessions** (built 2026-12-12, not tried; in this order):

1. Start Codex in a session in a small repository and call it. Say
   "what's running here?": the voice says Codex, never Claude Code.
2. Say "ask it to list the files in this folder and tell me which is the
   biggest". It says it has sent it to Codex. While Codex works, say "what
   is it doing?": the voice names a step ("reading ...", "running a
   command") or what Codex has said so far, not "working" alone.
3. When Codex finishes, the voice tells you its whole answer, not a
   one-line summary. Ask "what did it say exactly?": the same answer.
4. Say "what did I ask it earlier?": the voice reads back your request
   from the conversation, without Codex's own notes about the folder.
5. Quit Codex in that session and start Pi in it, still in the same call.
   Say "is it still Codex?": the voice says Pi is running now. Repeat 2 to
   4 with Pi; while Pi works, a step shows once Pi has asked for it.
6. Say "call me back when it's done" to Pi on a longer request: it rings
   at Pi's `done`, and the ring says "Pi finished".
7. In a session running an agent that doesn't report (Gemini CLI, for
   one), call and say "is it working?": the voice says its state isn't
   known, never that it is idle, and that its progress can't be read.

**A callback while background agents run** (built 2026-12-12, not tried):

1. In a session whose Claude Code has a background agent running, give
   it something that takes a minute and say "call me back when it's
   done". It says it will, and hangs up.
2. When its answer is written, with the agent still running and the
   sidebar still showing it working, Wortel rings at once (within a
   second). Answer: the voice tells you what it said.
3. Say "call me back when it's done" over an answer that is already
   there: it does not ring at once, it rings when the next turn ends.
4. Stay on the call instead: ask for something that starts a background
   agent, and wait. When the answer is written the voice tells you, once,
   unasked, that it answered and agents still run; when they finish it
   says only what is new.
5. With a background agent still running from before, ask a question it
   answers in words alone ("what branch are we on?", nothing to run): the
   voice tells you its answer, unasked, within a second of it showing in
   the terminal (the 23:42 case).

**A quiet start and a quiet end** (built 2026-12-12, not tried):

1. Start a call. Nothing is said; the card says Listening. Talk at once:
   the first words are heard.
2. Say "hang up". The call ends with nothing said. Then "goodbye" and
   "that's it for now" in other calls: the same.
3. Say "give me a minute": it still says how to come back, and mutes.
4. "Call me back when it's done" still says it will call, then hangs up.

**The two tones** (2026-12-13, `voice-call.md`, "Two tones: ready and
hang-up"). Start a call and say something the moment the card appears:
a soft rising pair of notes comes as it starts listening, quieter than
the voice, and the first words are heard whole (the log says `call: the
ready tone played, N ms after the microphone started`; N under about
200). Start one and wait: the tone, then nothing until you speak. Sleep
and wake it, plug headphones in mid-call: no tone again. Answer a ring
or return a missed call: no ready tone, the voice speaks first. Hang up
in words, on the card, from the menu bar: a falling pair each time,
after the microphone indicator has gone. Decline a ring: no tone. Quit
Wortel mid-call: no tone. With headphones and with the Mac's speakers,
staying quiet through the tone: its echo makes no turn (no words on the
card, nothing sent), and the tone is clearly quieter than the voice.

**After phase 4**: listed with its steps.

**After languages, step 1**, in the order to try them:

1. Settings, Voice: three boxes, Hearing, Speaking and Thinking. Pick
   Dictation, then Speech recognition again with the language on Dutch:
   the language falls to English at once, shown in its row.
2. In a session, start a call and click the language pull-down before
   the mic (it was a right-click on the mic until 2026-12-12; see "After
   the language pull-down" below): a menu of Language and Voice.
3. Choose Dutch mid-call while it is quiet: within about a second the
   card says "Hearing Dutch", and the next reply is Dutch,
   in the Dutch voice. Chosen while you talk or it speaks, it waits for
   the end of that and then switches. If Dutch dictation isn't on the Mac
   the card says "Downloading Dutch…" first.
4. End the call and start another in that session: it hears Dutch from
   the start, without a word said. Another session still hears English.
5. In the Dutch call: "Stop." while it speaks stops it; "Hoi Claude" or
   "Claude, word wakker" wakes it from a sleep; a held turn closed with
   "dat is het" is sent at once; "Ik wil dat je naar de" waits for more.
6. Mute, choose another language while muted, unmute: still one call, now
   in the other language.
7. With VoiceOver: the language pull-down is a pop-up button named
   Language, its value the call's language.
8. Record This Call in a Dutch call: the events file's first line says
   `language=nl_NL recogniser=dictation`; send it with the log.

**After the language pull-down** (built 2026-12-12 and redrawn the same
day as a circle with the code alone, after the owner's first call with
it; drawn off screen at 4x in every state over a dark and a light photo
with the glass imitated, at 420 and 560; nothing clicked for real;
`voice-call.md`, "The card's language pull-down"). In the order to try
them:

1. Start a call: while it says "Preparing speech recognition…" there is
   no language circle; with the call's first state it comes in before
   the mic, saying the session's language ("EN", "NL"), the same size,
   fill and grey as the mic and the moon, with even gaps between all
   four, and nothing else in the row moves. Listening, the label is
   "Listening" and the session's name whole or a word fewer, never a few
   letters and an ellipsis.
2. Click it once: the menu opens on the press, under it, or over it with
   the card on its place at the bottom of the screen; the circle stays
   lit while the menu is open, as the mic is while muted. Press, drag to a language and let go:
   that chooses it, as on any Mac pull-down. The card never moves.
3. Choose Dutch: the control says "NL" at once, the label "Switching to
   Dutch…", then "Hearing Dutch", and the control doesn't flicker on the
   way. Choose it while muted: the call stays muted and the control says
   "NL"; unmute, and it hears Dutch.
4. Other Languages: a language not on the Mac (French, say): the card
   says "Downloading French…", the call goes on meanwhile, then switches.
   Worth noting how long the download took.
5. The mic: a plain click mutes and unmutes, as quickly as any button;
   a press held on it does nothing more; a right-click on it opens the
   card's menu at the pointer, not a menu of the mic's.
6. Right-click anywhere else on the card: the same menu, at the pointer.
7. Record This Call from the menu: ticked, the red dot in the row; greyed
   while muted or asleep. Voice Settings…: Wortel comes forward with
   Settings on its Voice tab, also when another app was in front.
8. Drag the card by its background right beside the pull-down, and by
   the label: it moves as before. Make it wider and narrower by its sides:
   at 420 muted, the label is "Muted" with no session name, and the whole
   text is its tooltip.
9. With English (Canada) and English (United States) both installed, the
   circle says "EN" for either; the menu, the tooltip ("Language:
   English (Canada)") and VoiceOver say which.
10. VoiceOver: the pull-down reads "Language, English (United States),
    pop up button", and VO-Space opens the menu.

**After one card** (built 2026-12-12, after the owner's screen of a live
card and two ended ones; rendered off screen at 4x, no card opened on a
screen; `voice-call.md`, "One card, ever"). In the order to try them:

1. A call that fails (headphones in and out until it says "The
   microphone or speakers changed and the call could not carry on."):
   the card stays, saying so, with "Ended" and one grey Close circle
   where the red button was. Close closes it.
2. Let it fail again and leave the card up. Start a call from the
   titlebar's button: the ended card goes, and the new card opens
   exactly where it was, the same size. Never two cards.
3. With an ended card up, let a callback ring (`call_back_when_done`,
   then hang up): the ringing card takes its place, and there is one
   card.
4. Fail two calls in a row without closing anything: one ended card,
   saying the second reason, where the cards were.
5. Drag an ended card somewhere else, then start a call: the new card
   opens where the ended card was dragged to.
6. A call ended normally (End, "hang up"): no card is left, as before.

**After languages, step 2: Nemotron** (built 2026-12-12, proved on the
owner's recordings through the replay, never with a microphone;
`voice-call.md`, "Nemotron"). With the log open (`log stream --level debug
--predicate 'category == "voice-call"'`), in the order to try them:

1. Settings, Voice, Hearing, Recogniser: Nemotron. A "Not downloaded" row
   under it shows 620.9 MB and the licence link, like Supertonic's under
   Engine, and nothing is fetched yet. Start a call: it hears with speech
   recognition, the card says "Nemotron isn't ready yet", and nothing is
   downloaded. End it. The Language row still says "English (Canada), as
   the Mac", and still does after choosing speech recognition and
   Nemotron again (it said English (United States) before the review of
   2026-12-12).
2. Download: a bar with megabytes; Cancel, then Download again goes on
   from where it was; then Preparing, while Core ML sets the encoder up
   (7 s in the replay the first time), and the log's `nemotron: ready, ..., checked
   in N ms` (about 160 here); then "Downloaded". It is in
   the data folder's `voice-models/nemotron-labs-unified-asr`, and only
   huggingface.co and its CDN were asked.
3. Start a call: it starts at once with speech recognition, the start's
   detail says "until Nemotron has loaded", the log says `call: nemotron
   loaded in N` and the card "Hearing with Nemotron" at the first quiet
   moment. Worth writing down: N (under a tenth of a second in the
   replay once Core ML had set it up).
4. Talk as in a real call: short answers ("yes", "no"), a long request, a
   pause mid-thought. Turns end as soon as before, and the words on the
   card are as right as speech recognition's, or better. At the end the
   log's `nemotron: ... a word given back N s after its end, median` line
   says whether it kept up: well under a second is; over one, it ran on
   the CPU, and the call was late (`voice-call.md`, "On a Mac short of disk").
   The same line says `decoding took N% of the audio's time` (about 20
   here, 44 to 48 with builds running) and ends with the audio waiting
   after a step: about a tenth of a second when it keeps up. Only more
   than 2 s waiting at every step for 5 s sends the call back to speech
   recognition, the card saying "Nemotron fell behind". A call on a Mac
   busy with a build stays with Nemotron.
4a. The first words after the hand-over: start a call, wait for "Hearing
   with Nemotron", then at once a short command ("hang up", "stop"). Twice
   on 2026-12-12 that first command came out as another word; the new
   recogniser now hears the last second before it took over too.
5. Dutch from the mic's menu: still Nemotron (it hears Dutch), "Hearing
   Dutch" within about a second of a quiet moment. Then the Dutch checks
   of step 1 (stop, wake, "dat is het"), which were proved with dictation's
   writing of them, not Nemotron's.
6. Mute for a while and talk, then unmute and say something short: only
   what came after the unmute reaches Claude.
7. "Stop." while it speaks, and the wake phrase while asleep.
8. With Supertonic 3 speaking too: replies as quick as with Apple's voice,
   and no turn ending later (the two were measured together in a harness,
   never in a call).
9. Remove: the folder is in the Trash, the row says "Not downloaded", and
   the next call hears with speech recognition and says so.
10. Hearing that stops on its own (built 2026-12-12, proved only by a rule
    test and reading) can't be made to happen by hand. After any call that
    stopped answering, look in the log for `call: hearing ended`: the reason
    after it, and whether `call: hearing started again with` followed, and
    what the card said ("Not hearing you", "Hearing you again" or "Can't
    hear you").

**After languages, step 2b: Parakeet** (built 2026-12-13, proved on the
owner's recordings through the replay, never with a microphone;
`voice-call.md`, "Parakeet"). With the log open, as for Nemotron:

1. Settings, Voice, Hearing, Recogniser: Parakeet, among four choices. A
   "Not downloaded" row shows 483.3 MB and "NVIDIA's licence allows any
   use, with credit." Nothing is fetched until Download.
2. Download, then Preparing (13 s here the first time), the log's
   `parakeet: 2 s of silence read in N ms (check 1)` (about 280 here),
   then "Downloaded", in the data folder's
   `voice-models/parakeet-tdt-0.6b-v3`. Choosing Nemotron meanwhile
   cancels it.
3. Start a call: speech recognition at once, then "Hearing with
   Parakeet" at the first quiet moment, and a short command straight
   after is heard right.
4. Short answers ("yes", "no", "okay"), a long request, a pause
   mid-thought. The words should be the best of the four, and turns end
   about as soon as with Nemotron (1.17 s after the last sound in the
   replay, Nemotron 1.07). At the end the log's `parakeet: N reads, ...`
   line: a word given back about 0.35 s after its end, reading about a
   quarter of the audio's time, under half a second waiting after a read.
5. While it speaks, stay silent through a long reply: no turn of its own
   from the voice's echo (a "yeah" or "okay" nobody said), and the voice
   is never cut off. This is the one to watch: in the replay Parakeet
   heard words under the voice that would have stopped it 24 times in
   seven recordings, Nemotron 3, and only a call says how many of them
   the echo test drops (`echo: dropped` and `barge-in:` lines). Then a real "yeah" over it: kept as a nod, the voice
   carries on. Then "stop": it stops.
6. A Dutch sentence in an English call, and the reverse: heard in the
   language spoken, without choosing it.
7. Mute, talk, unmute: only what came after reaches Claude.
8. Remove: in the Trash, "Not downloaded", the next call with speech
   recognition.

---

## 3. Returning before the paste (left unbuilt)

Speaking before the tool and saying those words at once landed on
2026-12-11 (`voice-call.md`), and the same day a send was made to wait
until those words have been heard, plus a cancel window. Left out on
purpose: returning from `ask_agent` as soon as the text is handed
over and reporting a failed send later. It takes the paste wait off the
turn, but "Sent" would then mean "being sent", and the words before the
tool now cover the wait. Decide only once the timing lines (`text`, `tool`,
`waited`, `sound`) show a tool turn still slow.

## 5. Barge-in: what was left (unbuilt on purpose)

Ducking, the fade to a pause, words stopping the voice without the gate and
the check timed from recognition's lag landed on 2026-12-11
(`voice-call.md`). Left out:

- **A fade on a stop.** A stop drops what is scheduled at once, so it still
  ends mid-swing; after a duck that is at most a fifth as loud, and a stop
  that waited 30 ms for a fade would let a send's refusal or the next reply
  race it. Revisit only if a stop is heard as a click.
- **The stop gate.** Step 6's speech detector replaces the loudness gate's
  stop; nothing more is done to the gate here.

## H. Scroll back: what is left

Built on 2026-12-12 (see `voice-call.md`): scrolling up over the card grows
it upwards into the call's earlier turns, nine rows at most, and it closes
by itself. Decided without the owner, to be changed if they say so: nine
rows, no selection, open while the voice speaks. Left:

- **A real trackpad.** Drawn off screen only. To look at by hand: whether the
  scroll that opens it feels dead for its momentum, the rubber band on a hard
  flick down, and whether the pointer leaving the card (a panel that is never
  key) always closes it.
- **The call's record.** The history is the card's own lines, so a reply that
  was cut off shows as the card showed it, and a call that carries on from an
  earlier one starts empty. `VoiceCall.record` could seed it
  (`VoiceCallModel.seed(earlier:)`, not built).
- **Copy.** A right-click menu with Copy for the turn under the pointer shows
  from a panel that isn't key (`CardHostingView.menu(for:)`). Not built.
- The window shrinks about a second after the card has closed; until then a
  clear strip above the card may take a click.

## D. The echo rule, on final results

Recording a call and replaying its turns landed on 2026-12-11
(`voice-call.md`, "Recording a call, and replaying its turns"), and the
card's pure parts (`pacedWords`, `sameWord`, `mergeWords`) moved into
`VoiceText` with tests the same day. Left:

- **The echo rule's next form.** The first call measured what the
  recogniser's results carry (the `echo-result:` lines): a volatile result's
  range starts where the last final one ended, often many seconds earlier,
  and runs to the audio fed so far; only a final result's range is the
  words' own (start within 50 ms of the loud run in each case seen). So
  the cautious rule of 2026-12-11 always falls back to the tail test, and
  can only do better by judging a turn's words again when their final
  result arrives. Build that against recordings with the voice's echo in
  them (a call on the Mac's speakers, recorded), not by guesswork; no word
  was dropped as echo in that call, so nothing is lost by waiting.
- **The first recorded call.** Record one, replay it in both modes, and
  write down: whether the `buffers` line says 0.1 s (the analyzer's
  buffers were taken to be the microphone's length), how many of the
  call's gate changes the replay's gate finds within 0.06 s (the recording
  is band-limited to the analyzer's rate, the call's gate isn't), and
  whether the full replay's turn ends match the call's own `turn end`
  lines. The full mode has never run.
- **Smart Turn in the replay** came with step 6 (`--smart`, 2026-12-12):
  the same counts for its turn ends beside the fixed pause's.

Touches: `VoiceListener.swift`, `VoiceText.swift`, `VoiceTextTests.swift`,
`voice-call.md`.

## 6. Smart Turn

A small model that hears whether the user has finished, from the sound
(pitch, the falling end of a sentence), not the words. The pause becomes
short when they have finished and long when they haven't, so they aren't cut
off mid-thought and aren't kept waiting after a finished one.

**Built, watching** (2026-12-12, `voice-call.md`, "Smart Turn, watching";
`docs/decisions.md`): Smart Turn v3.2 converted to Core ML by us
(`scripts/smart-turn/`), in the Debug app only; a ring of what the
recogniser is fed; the model asked at each gate close after words; the
policy in `VoiceText.smartTurnPause`, tested; its lines in the log, the
recording's events and the replay (`--smart`). It decides nothing:
`VoiceListener.smartTurnActs` is false. Since the first real call it may
hold one kind of turn open (`VoiceListener.smartTurnHolds`, below), and
since 2026-12-13 it makes a pause it is sure isn't the end (p under 0.2)
wait 1.5 s instead of 0.7 (`VoiceListener.smartTurnWaits`; chosen on the
owner's 15 recordings, `voice-call.md`, "Smart Turn decides the unsure
pauses").

**First real-call evidence** (the owner's two calls of 2026-12-12,
English, 7 and 40 turn ends, the second recorded from 10:07:52 to
10:11:30):

- **It heard real pauses mid-sentence as unfinished.** Three turns the
  word rule ended were pauses mid-sentence, and the owner talked on 1.0
  to 2.3 s after the close: p 0.006, 0.005 and 0.169. Acting, the policy
  would have waited 3 s and kept each whole.
- **It also heard finished sentences as unfinished.** In the recording,
  a complete question at 19.49 s had p 0.236 and a complete statement at
  81.06 s p 0.019; and replaying the recording, the pause at 3.46 s had
  p 0.047 where the call itself had had p 0.754 for the same pause, so
  its answer isn't stable between runs on the same sound. Acting on any
  of those would have cost the owner 2.3 s of silence before the reply.
- So "incomplete" alone is not enough to wait on. The one place it is
  used (`smartTurnHolds`, on): where the words also sound unfinished
  (the word rule's long pause), the pause is a long wait: the policy's
  3 s at first, 6 s since the owner's second call, where 3 s was 0.4 s
  short and a restarted pause had lost the model's answer
  (`voice-call.md`, "Smart Turn, watching"). On this
  call that is one turn end, the second of the three above (p 0.005,
  today's 1.5 s), which the owner went on from 2.3 s after its close and
  which became a take-back. The other two ended with words that looked
  finished and still end at 0.7 s: the hold doesn't catch them, and
  nothing yet does without the false "incomplete"s.
- Once a pause it heard complete wasn't: p 0.749, and the owner went on
  0.501 s after the close, 1 ms after the policy's 0.5 s (the first
  call's one `would have cut off`). The floor is that close to real
  pauses.
- Several answers came after the word rule's pause had run out
  (`answer late`, policy `no answer` with a p): deciding would have
  changed nothing on those turns. (A policy `no answer` with a p after
  words that restarted the pause was the answer dropped; since the
  second call it is kept.)

What is left:

- **Judge it on the owner's recorded turns**, Dutch and English, with the
  pauses mid-thought marked by hand ("The owner checks", "Smart Turn,
  watching"). Kept on this Mac, never in the repo. On synthetic speech it
  took a sentence cut off mid-clause with a falling tone for finished
  (0.82 to 0.99), so the question is whether a person's real pauses
  mid-thought sound unfinished to it. Count the cut-offs and the time to
  turn end for today's rule and the policy, in the call's own lines and
  in the replay.
- **Turn it on** if they say it cuts off less and keeps the user waiting
  less: `static let smartTurnActs = true` in `VoiceListener.swift`. Tune
  the policy's numbers (`VoiceText.smartTurnComplete`, `smartTurnGrace`,
  `smartTurnWait`) on the same recordings first, if they say so.
- **Before the switch is flipped, check each of these** (from a review,
  2026-12-12). Each is a way deciding could do worse than the watching
  lines say:
  - The answer usually comes after the rule's 0.7 s has already started
    the catch-up for recognition, and is then ignored. The model is asked
    only once the turn has words, and a short answer's words often come
    0.5 to 1 s after the close. The lines say `answer late` for these;
    count them. If most turns are late, deciding changes little, and
    asking sooner (before the words, at the close) is the real question.
  - A "complete" asks recognition to finalize sooner and more often. When
    the user goes on, that cuts one sentence into pieces recognised
    separately, which can recognise worse than the whole.
  - A speculation started by a "complete" begins before the final for
    the last sound has come, so it may answer words that are still
    changing.
  - "Incomplete" costs the longer of 3 s and the rule's pause on every
    false "incomplete", and short answers ("yes", "ok") are the likely
    victims. That wait is not bounded by the Settings pause.
  - The words asked about may still be the voice's own echo (the ask now
    waits while they are undecided, but a decided echo is still possible),
    or late words of the turn before.
  - The first turn's answer may wait behind the model's load (about a
    second after a build). The lines show it as the wait after the ask.
  - Whether running the model on the Neural Engine beside speech
    recognition slows recognition. Measure it in a call: the time from a
    close to its final, with and without the detector.
- **A speech detector (Silero VAD) in place of the loudness gate, not
  built.** The gate's close is what asks the model now. Silero would hear
  speech rather than loudness, over the voice too; whether through
  FluidAudio or a conversion of our own is a decision for
  `docs/decisions.md`, with `THIRD-PARTY-NOTICES.md` either way. Worth it
  only if the recorded calls show the gate opening on what isn't speech or
  closing inside words.

## G. The card at rest: what is left

Built on 2026-12-11 (see `voice-call.md`): a finished turn goes away, a row
is made with its first word, the levels have their own model, Reduce Motion
and VoiceOver. Left:

- **The empty state.** Empty, the card is two thirds blank and five small
  dots are the only sign it listens. What stands there is the owner's call
  (see the questions).
- **Asleep, recognition runs without pause.** Feed it only while there is
  sound.
- **Heard with VoiceOver.** The tree and the announcements were read and
  posted in the harness, never heard; whether VoiceOver speaks an
  announcement posted from a panel that is never key is unknown.
- **The kept mind's prompt cache goes cold.** A call picked up again after
  some minutes pays a slow first turn; a warm-up there would cost a turn on
  the subscription each time. Not measured.

## 7. Parked: a voice per session, and a receptionist

Parked on 2026-12-11, for three reasons. Distinct voices lean on Kokoro,
which has no Dutch (its own list of voices), and FluidAudio's build of it
makes a whole utterance at once, so it can't start on the first words. The
receptionist sends every session's name and last message to Anthropic, wider
than one session's call. And one call has to be quick and sure of what it
hears before there are several. Part A below (the line and the parties) is
worth doing on its own if call waiting grows.

Each session sounds like a different person, and calls can move between
them. One light voice, the receptionist, can always be reached: it knows the
state of every session, says who needs the user, and puts them through. "Put
me through to the API session"; "back" returns.

### A. The line and the parties (no change you can see)

Today `VoiceCall` is one session's call: the mic, recognition, the card, one
mind, one voice. Split it:

- **The line**: audio, the listener, the card, barge-in, timing. One at a
  time (`VoiceCall.current`). Stays up across a transfer, so a switch needs no
  "Preparing" and no new microphone.
- **A party**: a session's mind (`VoiceBrain`), its voice, its record, its
  `<session_state>`. The receptionist is a party too, with no session.
- **A pool of minds** in place of `VoiceCall.kept`: a party's process lives
  on for 30 minutes after it was last on the line, as the kept mind does
  now. Capped (say four live), the one heard from longest ago ended first.

The existing call-waiting (`VoiceCallback`, End & Answer) becomes a switch
of party on the line.

### B. A voice per session

- A pool of distinct voices for the call's language, given out by a stable
  hash of the session's id, skipping voices other live parties are using.
  Derived each time, not stored: a new field in `sessions.json` is dropped
  by older builds (`macos/AGENTS.md`).
- `AVSpeechSynthesizer` has few good voices installed per language, fewer
  for Dutch. Count them on the owner's Mac first. Distinct people likely
  need Kokoro (many voices, local, through FluidAudio): this is where
  Phase 2's better voice and this idea meet. Pitch and rate changes of one
  voice sound like one person with a cold, not two people.
- No setting at first ("next to nothing to configure"). The card shows the
  voice's name beside the session.
- Open: does a session's voice have a name of its own ("this is Ava, on
  API"), or only the session's name?

### C. Switching between them

- **By voice**: a `put_through` tool on every party, given the sessions by
  name. The new party is handed a note: who put them through and what the
  user asked, and speaks first, short ("API here. It's still running the
  tests.").
- **By hand**: the session's name in the card's row becomes a menu; the menu
  bar item's Start Voice Call already lists sessions.
- **What happens to the last party**: it stays in the pool with its record,
  so going back carries on.
- **Reports from parties not on the line** go to the receptionist when it
  exists (D), and until then show in the card's label, as a call waiting
  does now.
- Only a session's own party can type into its session. The safety of step 1
  holds per party: a party not on the line can't act.

### D. The receptionist

- **Reached** with no session: the menu bar's item, and a shortcut that
  works from any app (which one is a question for `docs/shortcuts.md`). It
  opens with who needs the user ("API is asking for an approval, docs is
  done") or says nothing needs them.
- **A light mind**: Haiku is the likely model, since it only routes and
  summarises; sessions keep Sonnet. A decision to write down when built.
- **What it knows**: every message opens with a `<sessions_state>` note: each
  session's name, folder, agent, busy, idle, waiting or failed, since when,
  and the gist of an unread report, from `SessionManager` (attention,
  `busyTimes`) and `VoiceText.lastClaudeMessage`, read off main.
- **Its tools**: `put_through`, `read_session` (a session's last message,
  for "what did docs say?"), `end_call`, `sleep`. Not `ask_agent`: it
  never types into a session.
- **"Back"**: a turn that is only "back", "go back", "terug" or "reception"
  switches to the receptionist on this Mac at once, without a model, as a
  bare wake phrase is answered now. Longer phrasings go through a tool on
  every party. Matching "the API session" to a session (names, folders,
  close misses) is a pure function in `VoiceText`, tested, and asks when two
  match.
- **Privacy**: the receptionist sends every session's name, folder and last
  message gist to Anthropic through `claude`, wider than one session's call.
  It belongs to the open privacy question in `voice-call.md` and stays in
  Debug builds with the rest.

Build A, then C with the voices as now, then B, then D: switching proves the
line before the voices and the receptionist depend on it.

## Open questions for the owner

- Does the voice have to speak Dutch? It decides the better voice (Kokoro
  has none) and whether step 7 can ever be built.
- Step G: may the empty words area show something (what Claude Code is doing
  right now, or a plain "Listening"), or does every status stay in the row's
  one label?
- Should a call work with a session that isn't Claude Code? `type()` takes
  any running agent, the voice calls it Claude Code, and its reports go to
  Anthropic through the mind.
- Step 6: FluidAudio as a dependency (VAD now, Kokoro later), or convert
  Silero ourselves and decide on Kokoro separately?
- Step 7: names for the voices, or sessions only? The receptionist's
  shortcut. Haiku for it.
- Short Dutch replies that Parakeet writes as English (2026-12-13):
  telling it the call's language changes nothing (FluidAudio's hint is
  the script alone; 131 stretches read the same). Worth trying to read a
  short reply with the user's last turn before it, at the cost of a
  longer read and of words that turn may lend it, or leave it?
