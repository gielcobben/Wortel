# Voice call plan

A plan, not a record of what the app does. Written 2026-12-11 from the
`voice-timing` branch, after the voice call session's review. Nothing here is
built. When a step lands, its behaviour moves to `voice-call.md` and
`../../docs/decisions.md`, and its section here is deleted. When all are done,
so is this file.

Speech to speech (one model that hears and talks) is left out for now.

## Where the time goes today

Read from the code on the branch, not measured again for this plan:

| Step | Where | How long |
| --- | --- | --- |
| The loudness gate says the user stopped | `VoiceListener.buffersToStop`: 12 quiet buffers of 1024 frames | about 0.25 s at 48 kHz |
| The pause that ends the turn, counted from the gate | `VoiceText.pauseToEndTurn`, times the Settings pause (0.7, 1, 1.5) | 0.7 s, 1.5 s after a comma or a word like "and" |
| The mind's first words | `VoiceBrain`, measured in `voice-call.md` | Sonnet 0.4 to 0.9 s; 3.6 to 3.8 s with a tool call; a fresh process's first turn 2.6 s against 1.1 s warm (review) |
| The first piece made and cushioned | `VoiceSpeaker.cushionFrames` | 200 ms of audio queued, plus making it |

The review put a plain turn at about 1.9 s from the user stopping to the first
sound. The pause and the mind run one after the other; that is the second the
plan goes after first.

`voice-call.md` says a turn ends on "about a second of quiet"; the code says
0.7 s after the gate's quarter second. Correct the doc with the first step
that touches it.

## Order

Four phases. Numbered steps are the first plan's; lettered steps were added
on 2026-12-11 from the review's findings. The owner tries a build at the end
of each phase, with the list under "The owner checks" for that phase.

| Phase | # | Step | Size | Why here |
| --- | --- | --- | --- | --- |
| 1. Right | 0 | One timing line a turn | small | Every step below is judged by it |
| | A | The player knows what it played while paused | small | Every barge-in loses what was heard, and the voice's tail passes as the user |
| | 1 | A withdrawn turn can't act | small | Already a race today; speculation makes it common |
| | B | A short answer isn't dropped as echo | small | "Yes, run it again" vanishes after "run it again?" |
| | C | The card's three layout bugs | small | Seen on every call |
| 2. Fast | 3 | Speak before the tool | small | 39% of turns waited over 2 s for the mind, mostly tool turns |
| | 2 | Warm before the first turn | small | 1.5 s off a call's first reply only, so after 3 |
| | 4 | Speculative replies | medium | The biggest win, about 1.9 s to 1.2 s; needs 1 |
| | 5 | Barge-in and the stop gate | small to medium | Needs A and B: stopping on words leans on the echo test |
| 3. Smart | D | Recorded turns, replayed | medium | Smart Turn can only be judged on real turns |
| | E | A device change mid-call | medium | Headphones in or out stops the engine and nothing restarts it |
| | 6 | Smart Turn | medium | Fewer cut-offs, and fewer speculations thrown away |
| 4. Polish | F | What the voice says and what stops it | small | Dashes spoken, "got it" stops the voice, a false wake |
| | G | The card at rest, and its cost | small | Needs the owner's answer on the empty state |
| Parked | 7 | Voices per session, and a receptionist | large | See its section |

Sonnet stays the default model throughout (step 4 makes its speed matter
less). Write that down in `docs/decisions.md` with step 4, with the reason:
in the review's timing (three turns each, 2026-12-11) Haiku 5.5 was not
quicker than Sonnet 5.5 to its first words, and the latency work targets
the pause, not the model.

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
the voice makes it give way at once, and a cough only dips it.

**After phase 3**: pausing mid-thought ("so I want to... hmm... change the
header") isn't cut off; a finished sentence is answered sooner than before;
plugging in headphones or connecting AirPods mid-call carries on, in Dutch
and in English.

**After phase 4**: listed with its steps.

---

## 0. One timing line a turn

The log already has the pieces ("timing:" lines in the `voice-call`
category), spread over several lines and missing two. Add one line a turn:
gate closed, turn ended, sent to the mind, first text, first piece made,
first sound, each as ms after the gate closed, plus whether a tool ran and
(from step 4) whether it was speculative and whether that held.

Touches: `VoiceCall.swift` (`beginReply`, `streamed`, `onFirstAudio`),
`VoiceSpeaker.swift` (when the first chunk of a reply is made),
`VoiceListener.swift` (`TurnTiming` gains the gate close). The `+ 0.25` in
`onFirstAudio` becomes derived from `buffersToStop` and the buffer's real
length, so step 5 can't leave it wrong.

**Kept in the log.** macOS keeps `.notice` and above and drops `.info`. The
review found none of the "barge-in:", "interrupted:" or "echo:" lines in a
day's log (0 of 1,224 lines), so cutting in could not be checked afterwards.
Every decision line goes to `.notice`: the gate pausing the voice, resume or
stop and why, words dropped as echo (which test, and whether the gate was
open), a turn taken back, a tool refused (step 1), a wake phrase heard or
missed. Counts and lengths only, never the words.

Done when: ten turns in a call give ten lines that add up, the plain-turn
total matches the review's 1.9 s or the plan's numbers get corrected, and
`log show --last 1h --predicate 'category == "voice-call"'` lists the
decisions.

## A. The player knows what it played while paused

**The problem, measured.** `VoiceAudio.playedFrames` asks
`AVAudioPlayerNode.playerTime(forNodeTime:)`, which is nil whenever the
player isn't playing, so it answers 0 (a test program on 2026-12-11: "just
paused, isPlaying false: playerTime nil"). Every barge-in pauses first
(`talkingChanged`), and then:

- `VoiceSpeaker.stop()` splits the reply at 0: the mind is told the user
  heard none of it, and the record drops the reply.
- `recentlySaid`, while paused, covers only the reply's first 0.3 s, so the
  voice's own tail, still in the room, passes the echo test as the user.

**The fix.** `VoiceAudio` owns pausing: it reads the player's sample time
just before `player.pause()` and holds it. The held value is the sample time
without the output latency taken off, since frames already handed to the
output still play out. While paused, `playedFrames` answers the held value;
on resume it goes back to the live one and never goes backwards within a
reply; after `player.stop()` it is 0. `VoiceSpeaker` stops reaching into
`audio.player` for pause, play and stop, so no path can skip this.

Check that the paused look of the card is unchanged: `spokenSoFar()` answers
"" unless the player is playing, on purpose.

Touches: `VoiceAudio.swift`, `VoiceSpeaker.swift`.

Proof: a program of its own that builds a `VoiceAudio`-shaped engine without
the microphone (no permission prompt), plays a buffer, pauses, and prints the
frames before, while and after; and in a call, "interrupted: N characters
heard" with N above zero after a cut mid-reply.

## 1. A withdrawn turn can't act

**The problem, today.** `takeBack()` (the user talks on while the mind is
thinking) and `interrupt()` stop the turn with a `control_request`, but a tool
call already on its way to `VoiceToolServer` still runs. `tool()` never asks
whether its turn is still wanted, and `type()` waits up to 5 s for the paste
and 0.2 s more before Return: a turn the user took back can still type into
Claude Code and press Return. `end_call`, `sleep` and `call_back_when_done`
can likewise set `afterSpeaking` from a turn that is gone. With speculation
(step 4) most turns start before they are certain, so this has to be closed
first.

**The fix.**

- `VoiceBrain` numbers its turns already (`sent`, `finished`, `wanted`). A
  tool call belongs to the running turn, `finished + 1`. Give `onTool` that
  number, and a way to ask `isWanted(turn)`.
- Tools split in two. **Reading** (`check_claude_code`, `search_this_call`,
  `read_claude_code_session`) always run: harmless, and in step 4 they save
  time. **Acting** (`ask_claude_code`, `draft_for_claude_code`, `end_call`,
  `sleep`, `call_back_when_done`) run only for a wanted turn, and (step 4)
  only once it is committed: until then they wait.
- `type()` checks again after `whenPasteReachesProgram` and again before
  `pressReturn`. Withdrawn after the text went in but before Return: leave it
  typed and unsent (never erase what is in someone's input), put that in the
  record, and say it in the next message's note so the voice can tell the
  user.
- A refused acting tool answers the mind with a plain line ("Not sent: the
  user was still talking"), so a turn that does run on doesn't claim it did.

Make the decision a small pure function (turn, wanted, committed, tool kind
to allowed, wait or refused) in `VoiceText` with tests in
`VoiceTextTests`, as the other text rules are.

Touches: `VoiceBrain.swift` (turn number to `onTool`, `isWanted`),
`VoiceCall.swift` (`tool`, `type`, `afterSpeaking`), `VoiceText.swift`,
`WortelTests/VoiceTextTests.swift`.

**A sound while it thinks.** Today any opening of the loudness gate in
`.thinking` calls `takeBack()` (`talkingChanged`): a cough or a key press
drops the reply, and with no words following nothing is ever said. Change:
in `.thinking` a sound only holds the reply (its audio is made but not
played); words that take a turn (`VoiceText.takesTurn`, not echo) take it
back as now; if the gate closes with no such words, the held reply plays.
Step 4 builds on the same hold.

Verify: the test program the measurements in `voice-call.md` used (the brain
and `VoiceToolServer` without the app), pointed at a throwaway session (the
`test-copy` skill): a turn that calls `ask_claude_code`, interrupted while the
tool waits, types nothing. Never against a real session.

## B. A short answer isn't dropped as echo

**The problem, measured.** After the voice asks "Do you want me to run it
again?", `VoiceText.isTailEcho` is true for "yes run it again", "run it
again" and "again" for 3 s (a probe against the real `VoiceText.swift`,
2026-12-11). "Wait" and "stop" fail the same way after a reply ending in
them. Of 23 echo drops in a day's log, 19 came with the gate open, which is
the user's voice, not the room's.

**The fix.** Echo of the tail arrives without a new gate opening: the room
decays, it doesn't start. Once the voice is quiet, words count as tail echo
only if the gate has not opened since the voice's last sound. A pure rule in
`VoiceText` (the words, what was said, whether the voice is audible, whether
the gate opened since), tested with the cases above and with a true echo
(tail words, gate never opened). While the voice is audible, `isEcho` stays
as it is.

Touches: `VoiceText.swift`, `VoiceListener.swift` (remember that the gate
opened since the voice stopped), `VoiceCall.swift`, `VoiceTextTests.swift`.

## C. The card's three layout bugs

All three reproduced with the real `VoiceCallCardView` drawn off screen
(2026-12-11).

- **An empty row under a scrolled reply.** `BlurIn.displayPadding` is 10 on
  all four sides. SwiftUI then draws the text 20pt wider than it sized it:
  of 71 reply lengths, 7 were sized for one more line than was drawn (69 to
  74 and 78 words), which is the empty row, and drawn lines ran past the
  right padding. With padding top and bottom only: 0 of 71. Fix: leading and
  trailing 0; `wordsBleed` already gives the blur its room at the sides.
  Check that a word blurring in at a line's start or end isn't clipped.
- **Three lines don't fit three lines.** `CaptionLine.lineHeight` is
  AppKit's `defaultLineHeight` (23pt) and the area is 3 × 23 + 4 = 73pt;
  SwiftUI lays three lines out at 76pt, so a three-line turn counts as
  overflowing: its first line fades and it sits 3pt high. Fix: measure what
  SwiftUI uses (24pt a line, 2pt between: 76pt), so the card grows 3pt, and
  say the new height wherever a doc gives the old one.
- **"Later" wraps** to "La / ter" with a call waiting from a session with a
  long name: `fixedSize()` on the button, the label truncates instead.

With them, two things that aren't layout:

- The build warning: the keyframe closure reads `model.shown` and
  `model.state` (main actor) from a `Sendable` closure. Read both into
  locals before it.
- A failed or ended card still shows the sleep button. Hide it there.

Touches: `VoiceCallCard.swift`, `voice-call.md` and `DESIGN.md` for the
height.

Proof: the off-screen harness, run before and after: the sizing check gives
0 of 71, the sweep of reply lengths has no empty row, a three-line turn has
no fade, and the gallery of states in light and dark shows nothing else
moved.

## 2. Warm before the first turn

A fresh call's first reply is 2.6 s against 1.1 s once warm (review). Two
things, both while the card says "Preparing speech recognition":

- **Start the mind beside speech recognition, not after it.** `begin()` now
  runs `listener.prepare` and only then `VoiceBrain.start`. Run them
  together (`async let`); the first call of the day, which downloads the
  speech model, gains most.
- **A silent first turn.** Once the process is up, send it a turn the user
  never hears: a `<warmup/>` message the system prompt says to answer with
  "ok" and nothing else, its output dropped (a send that doesn't set
  `wanted`). This pays for the process's own start, the connection to the
  tool server and the prompt cache before the user's first words. If the user
  speaks first, their turn stops the warm-up as any send does: nothing lost
  but the head start.

Not needed for a kept mind (`VoiceCall.keepMind`), which is warm. A ringing
callback starts its mind already; warm it there too, so Answer is quick.

Find out first what the 1.5 s is (process start, MCP connect, cold cache),
from `claude`'s stream: the `system` init event's time against the first
`stream_event`. If it is the process start alone, the warm-up turn adds
nothing and only the parallel start is built.

Touches: `VoiceCall.swift` (`begin`), `VoiceBrain.swift` (`warm()`, the
prompt line).

Done when: the first reply of a fresh call is within 0.3 s of a warm one in
the timing line.

## 3. Speak before the tool

Turns with a tool take 3.6 to 3.8 s on Sonnet before anything is heard: the
mind decides, calls `ask_claude_code`, Wortel types (the paste wait, then
0.2 s), and only the second half of the turn says "it's on its way".

- **Say it first.** The system prompt asks for a few words before any tool
  that takes time ("I'll ask Claude Code to..."), in the same reply, then the
  tool, then nothing more unless the result changes the story.
- **Let those words go at once.** `VoiceText.pieces` holds back a fragment
  until a sentence ends. When a `tool_use` block starts
  (`content_block_start` in the stream, ignored today), flush what is held
  with `lastPiece`, so the words before the tool are spoken while it runs.
- **Optional, decide after measuring:** return from `ask_claude_code` as soon
  as the text is handed over, and report a failed send as a session update
  later. It takes the paste wait off the turn, but "Sent" would then mean
  "being sent". Only if the first two leave the turn slow.

Touches: `VoiceBrain.swift` (the `content_block_start` event, a new
`onToolStarting`), `VoiceCall.swift` (flush on it, the prompt),
`VoiceText.swift` if the flush needs a rule.

Done when: a tool turn's first sound is about a plain turn's.

## 4. Speculative replies

Start the reply when the user stops talking, not when the pause has run out,
and play it only once the pause confirms the turn ended. The mind and the
pause then run at the same time: first sound at about the longer of the two
instead of their sum. The review's estimate: 1.9 s to 1.2 s.

**When it starts.** The gate closes with words in the turn, and the turn
doesn't sound unfinished (`pauseToEndTurn` would give the short pause: no
trailing comma, no "and", "so", "um"). From step 6, when Smart Turn says
complete instead.

**While it runs.** A `speculation` held by `VoiceCall` (not a new `State`:
the card stays on Listening and shows nothing of the reply):

- `brain.userSaid` sends the turn as now.
- Its text goes to the speaker in a held mode: pieces are made into chunks,
  but `startPlayingIfReady` waits for a release. Making audio is local and
  free to throw away.
- Acting tools wait for the commit (step 1); reading tools run.
- `deliverUpdates` doesn't send while one is open.

**Commit**: the pause runs out with the same turn (compared as
`VoiceCallModel.same` compares, without case or punctuation). The speaker is
released, the state goes to Thinking or Speaking, the record gets the turn,
waiting tools run. If recognition changed the words in between, treat it as
an abort and send the turn again.

**Abort**: words that take a turn (`VoiceText.takesTurn`, not echo) before
the commit. The mind is stopped, the held audio dropped, and the next
message starts with a new note: the last reply wasn't heard, the user hadn't
finished, and their whole turn so far is this. `claude` keeps the
conversation and can't be rewritten, so the note repeats the whole turn
rather than only what came after. A sound with no words (a cough, a breath)
doesn't abort: the pause starts again and the speculation stays.

**What it costs.** Every abort is a turn on the subscription and a note in
the mind's context. Log speculations, commits and aborts in the timing line;
if more than about one in four is thrown away, wait for step 6 before
turning it on by default.

Touches: `VoiceCall.swift` (the speculation, `talkingChanged`,
`wordsArrived`, `turnEnded`, `deliverUpdates`), `VoiceListener.swift`
(a "stopped, probably finished" callback before `onTurn`), `VoiceSpeaker.swift`
(held mode and release), `VoiceText.swift` (the continued-turn note, tested),
`VoiceBrain.swift` (nothing new beyond step 1).

## 5. Barge-in and the stop gate

**What cutting in does now** (`talkingChanged`, `confirmBargeIn`,
`wordsArrived`): over the voice the gate needs -32 dBFS (not -42) for four
buffers (about 85 ms), then the voice pauses and waits 0.8 s for words, then
every 0.3 s up to 4 s. Words stop it only while it is paused or the gate is
open. A user speaking under -32 dBFS never opens the gate over the voice,
and is only acted on when their turn ends, 0.7 s after they stop: that, not
the pause itself, is the likely "not instant". Confirm with step 0's line
before changing anything: onset to pause, and how often words came with the
gate shut (`wordsBeforeGate`).

- **Duck at once, stop on words.** At the first loud buffers over the voice
  fade it to about a fifth in 30 ms (the player's volume), rather than a
  hard pause at four. It sounds like the voice giving way, and a cough
  costs a dip instead of a gap. Stop on words as now.
- **Words stop it without the gate.** Words that take a turn and aren't echo
  (`listener.isEcho` against `recentlySaid`) stop the voice even when the
  gate is shut. The gate condition was there to keep echo out; try it on the
  Mac's speakers, not headphones, since that is where echo lives.
- **A shorter confirm.** 0.8 s was set before the recogniser's lag was
  measured; use step 0's "gate to first words" to set it.
- **The stop gate.** 12 buffers (0.25 s) to 8 (about 0.17 s) now, written
  in milliseconds rather than buffers, since a buffer's length follows the
  device's rate. It moves the speculative start (step 4) earlier, but flaps
  more between words: watch the abort count. Step 6's speech detector then
  replaces the loudness gate's stop altogether.

Touches: `VoiceListener.swift` (thresholds, `buffersToStop` as time),
`VoiceCall.swift` (`talkingChanged`, `confirmBargeIn`, `wordsArrived`),
`VoiceSpeaker.swift` and `VoiceAudio.swift` (ducking).

## D. Recorded turns, replayed

Nothing but the text rules is tested, and step 6 can't be judged without
real turns. Two parts:

- **Record**, in Debug, only when the owner turns it on for a call (a
  checkmark in the call's menu, off at every launch): the echo-cancelled
  microphone audio the recogniser is fed, as one file a call, and beside it
  the times of the gate opening and closing, each turn's end and the voice's
  start and stop. Written under the app's data folder in `voice-recordings/`,
  never in the repo, never sent anywhere, and removed after 30 days as
  `docs/decisions.md` says a cache file may be (add the line). The card's
  label says "Recording this call" while it is on.
- **Replay**, a command-line program in `macos/scripts/` that feeds a
  recording through the real `VoiceListener` (the gate, the recogniser, the
  turn end) and prints where each turn ended. The owner marks, by hand, in a
  text file beside the recording, the pauses that were mid-thought. The
  program then counts cut-offs and the time from the last word to the turn
  end, for the fixed pause and (step 6) for Smart Turn.

Also move the pure parts of the card's model (`merged`, `paced`, the
heard-so-far split) into `VoiceText` with tests.

Touches: `VoiceAudio.swift` or `VoiceListener.swift` (the tap that writes),
`VoiceCall.swift`, `MenuBarItem.swift` (the checkmark), a new
`scripts/replay-voice-turns.swift`, `VoiceText.swift`, `VoiceTextTests.swift`,
`../../docs/decisions.md`, `voice-call.md`.

## E. A device change mid-call

Nothing in `Voice/` listens for `AVAudioEngineConfigurationChange`. Apple's
documentation says that on a change of hardware format the engine stops and
uninitialises itself, and that reconnecting and restarting is the app's job;
voice processing can't be turned on while the engine runs. So plugging in
headphones or connecting AirPods mid-call most likely leaves a card that
says Listening over a dead engine. Not yet tried in a call: try it first and
write down what happens.

- Observe the notification on the call's engine. Outside the handler (never
  tear the engine down inside it), stop the taps, rebuild the engine with
  voice processing, reconnect the player at the new format, start again and
  carry on in the state the call was in. What the voice was saying is said
  again from the piece that was cut.
- The label says "Switching audio" while it happens. If it fails twice, the
  call ends with the reason on the card.
- A Bluetooth microphone makes the Mac play everything in call quality while
  it is in use (Apple's own support article). Nothing to fix; say it in
  `voice-call.md`.

Touches: `VoiceAudio.swift`, `VoiceListener.swift`, `VoiceSpeaker.swift`
(formats), `VoiceCall.swift`.

Proof: by the owner's hand, since it needs the devices: wired headphones in
and out, AirPods connected and disconnected, each while it speaks and while
it listens.

## 6. Smart Turn

A small model that hears whether the user has finished, from the sound
(pitch, the falling end of a sentence), not the words. The pause becomes
short when they have finished and long when they haven't, so they aren't cut
off mid-thought and aren't kept waiting after a finished one.

**The model** (from its own pages, checked 2026-12-11): Smart Turn v3.x from
the Pipecat project, BSD-2-Clause, an int8 ONNX of about 8 MB (32 MB full),
23 languages; Dutch is on its list, to be tried on the owner's Dutch. It takes
up to 8 s of 16 kHz mono, the end of the turn, run when a speech detector
reports a pause. About 12 ms on a modern CPU by Daily's figure, 36 ms with
ONNX Runtime on an M5 Pro in a third party's benchmark.

**The pieces.**

- A speech detector: Silero VAD, 32 ms frames, on the echo-cancelled mic. It
  replaces the loudness gate for start and stop, over the voice too.
- The last 8 s of audio at 16 kHz, kept in a ring on the audio path (the
  `Feeder` already converts for the recogniser).
- Smart Turn, run on each pause the detector reports.
- The policy, pure and tested: complete (above about 0.5) ends the turn after
  a short grace (about 250 ms, times the Settings pause); not complete waits
  up to about 3 s, running again at each new pause. The word rule in
  `pauseToEndTurn` stays as the fallback for a language the model doesn't
  have, or if it fails to load.
- Speculation (step 4) starts on "complete".

**How to run it.** Core ML, converted by us from the official ONNX, its hash
pinned, bundled with the app (8 MB, no download at run time). Core ML needs
no new runtime and can use the Neural Engine. Community Core ML conversions
exist; use them to check ours, not as the source. FluidAudio (Swift, Core ML)
ships Silero VAD and Kokoro, which `voice-call.md` names for a better voice;
it doesn't ship Smart Turn as far as found. Whether to take FluidAudio for
the VAD (and later Kokoro, which step 7 wants) or convert Silero too is a
decision for `docs/decisions.md`, with `THIRD-PARTY-NOTICES.md` either way.

**Threads.** The detector and the ring run off main, on the audio thread or
a serial queue of their own. That is a new exception to "main-thread only"
and goes in the list in `macos/AGENTS.md`.

**How to judge it.** A set of the owner's own recorded turns, Dutch and
English, with the places they paused mid-thought marked by hand. Kept on
this Mac, never in the repo. Count the cut-offs and the time to turn end
with the fixed pause and with Smart Turn.

Touches: `VoiceListener.swift` (the gate, the ring, the turn end),
`VoiceAudio.swift` (if the detector taps there), a new
`Voice/VoiceTurnDetector.swift`, `VoiceText.swift` (the policy, tested),
`project.yml` (the model resource, a package if FluidAudio), `voice-call.md`.

## F. What the voice says and what stops it

Each measured with a probe against the real `VoiceText.swift` (2026-12-11).

- **Dashes and symbols.** `speakable` lets an em-dash, an arrow and emoji
  through, and the card shows what is spoken. A dash between clauses becomes
  a comma, an arrow becomes "to", emoji are dropped. The prompt already
  forbids the dash; this is the net under it.
- **Backchannels.** "Okay okay", "got it", "I see", "oh", "right, right",
  "ja ja" and "precies" all stop the voice; only "yeah", "mm-hm" and "hmm"
  don't. A backchannel is up to three words, all from a wider list, English
  and Dutch.
- **The wake phrase.** "I told Claude to wake up the server" wakes the call;
  "hey cloud", "hey Claud" and "hé Claude" don't. The phrase must open the
  turn, and near-misses of the name count.
- **The sentence cutter.** A full stop before a closing quote isn't an end
  ('He said "stop." Then it ran.' is one piece), and "U.S." is cut in two.
- **Tone.** The prompt has nothing of `docs/voice.md`: plain, calm, no
  exclamation marks, no praise, no filler. Add it, and from OpenAI's voice
  prompting guide: don't guess at unclear audio, ask once and never the same
  way twice, and say nothing to speech that isn't meant for it.
- **A pause that doesn't cut.** `pause()` stops the player mid-sample. Fade
  out over 30 ms first (step 5's duck already does most of this).
- **Words over the voice on the card.** `wordsArrived` shows the user's
  words before it knows they take the turn, so "yeah" over the voice replaces
  the reply's line and the whole reply animates in again. Show them only once
  they take the turn.
- **Stale words in the code and the docs**: the "Use your Claude
  subscription" setting named in `VoiceBrain`'s error, "Haiku" and "two
  tools" in comments, and in `voice-call.md` the older card, "about 1.5 s",
  the two accounts of what was heard, and word timings listed as to come.

The owner checks: say "got it" and "okay okay" over a long reply (it carries
on); asleep, say "I told Claude to wake up" mid-sentence (it stays asleep)
and "hey Claude" (it wakes).

## G. The card at rest, and its cost

- **A finished turn goes away.** Today it stays and dims to 32% after 6 s. A
  few seconds after a turn ends (longer for a long one) it slides up and out
  as an older turn does. Live Captions on the Mac hides itself when there is
  nothing to show.
- **The empty state.** Empty, the card is two thirds blank and five small
  dots are the only sign it listens. What stands there is the owner's call
  (see the questions).
- **The user's words wrap before they arrive.** The layout makes the new row
  at once and the paced words follow up to half a second later. Add each word
  to the text at its own time.
- **Cost.** The card alone took 17% of a core with the 30-a-second meter
  updates and 6% without, in the off-screen harness (indicative only): the
  updates re-evaluate the whole card. Give the levels a small model of their
  own that only the meter reads. Asleep, recognition runs without pause; feed
  it only while there is sound.
- **VoiceOver and Reduce Motion.** Not yet looked at. The live text should be
  announced (`announcementRequested`), and with Reduce Motion words fade in
  without the blur and the slide.

---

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
  for "what did docs say?"), `end_call`, `sleep`. Not `ask_claude_code`: it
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
- Step 4: on as soon as fewer than one in four speculations is thrown away
  (the plan's default), or off until Smart Turn lands?
- Step 6: FluidAudio as a dependency (VAD now, Kokoro later), or convert
  Silero ourselves and decide on Kokoro separately?
- Step 7: names for the voices, or sessions only? The receptionist's
  shortcut. Haiku for it.
