# The voice call's states (mapped at 6402f2d5)

A map of `VoiceCall` as it was at commit 6402f2d5 (2026-12-13): every state
variable that decides behaviour, the 33 events that reach the call, what each
does in each state, the invariants that must hold, and the suspected defects
found on the way. It was read from the code, not run. `VoiceCallCore` was
built from it (`voice-call.md`, "The call's core"), and its tests name the
invariants (I1 to I17) and the suspects (S1 to S7) used here. Line numbers
are `VoiceCall.swift`'s at that commit unless another file is named; they
drift as the file changes, the names don't. "The five" are five defects
fixed in `VoiceCall` separately, in a694232c (listed at the end of section
5).

**Since the map was made** (to 9023e38e, 2026-12-13): a694232c fixed the
five; d14fce27 fixed S1, S2, S3, S6 and S7, held updates while muted for a
reply, and made a mute or the moon during a call-back's goodbye hang up at
once with the call-back kept armed; 9023e38e made a mind error during a
muted reply that armed a call-back do the same, and a call-back tell an
update that came while it started with its opening. Each "Broken" below says whether it is
fixed. S4 and S5 are still open in `VoiceCall`: the core gives such a reply
up after 30 s, and its shadow says so (section 7). Section 7 is where each
event the call handles is fed to the core.

**The controls rework (2026-12-13, after 1a925878)** changed the quiet this
map describes. Asleep is gone. Mute is the microphone's alone: the voice
talks on (the reply plays to its end, a new one may start, session news is
told), only the turn in hand at the press is still answered, and only a
press of the mic unmutes. Pause stops the voice at once and holds the reply
(`VoiceSpeaker.suspend`); the mind is not interrupted and writes on; only
"Hey Claude" is heard; a press or the phrase alone plays the reply on from
the start of the sentence it was cut in, or, nothing held, the ready chime;
the phrase with more words drops the held reply, tells the mind where it
was cut, and is a turn. News waits while paused and is told on the resume.
The mind's `sleep` tool is `pause_call`. Where sections 1 to 6 say asleep,
the moon, `muting` or muted-for-reply, read them as the call before that;
`voice-call.md` ("Muted and paused") has the call as it is, and the core
(`VoiceCallCore`, section 7) is where it is decided.

Where this map and the code disagreed, the code won; what was found is under
"Where the map was wrong", at the end.

Read from `macos/Wortel/Voice/VoiceCall.swift` (line numbers are that file's
unless another file is named), with `VoiceBrain`, `VoiceSpeaker`,
`VoiceListener`, `VoiceAudio`, `VoiceCallback` for what they report back.
Nothing here was run. "Forever" means: until the call ends, unless a row says
otherwise.

## 1. The state that decides behaviour

61 instance variables in `VoiceCall`, about 30 of which decide behaviour
(the rest are the log, the card or data), plus 10 in the parts it reads as if
they were its own (marked *part*). Grouped by what they decide. "Cleared by" lists
every place that resets it; a place not listed does not touch it.

### 1.1 The call's phase and its quiet

| State | Set by | Cleared / changed by | If set forever |
| --- | --- | --- | --- |
| `state` (61): ringing, starting, listening, thinking, speaking, sleeping, ended | init (ringing), `answer` (starting), `connect` (listening, 534), `beginReply` / `commitSpeculation` (thinking), `onFirstAudio` (speaking, 779), `goToSleep` (sleeping), `wake` / `onFinished` / `interrupt` / `takeBack` / `onError` / `breakIn` (listening), `end` / `fail` (ended) | each of those | thinking or speaking with nothing in flight: card on Thinking, updates never told (`deliverUpdates` needs listening), speculation off, language switch never taken. See invariants I1 to I3 |
| `muted` (78) | `goToSleep(muted:)` (2371) | `goToSleep`, `muteBecomesSleep` (2326), state's didSet whenever state isn't sleeping (69) | can't outlive a sleep: the didSet clears it |
| `muting` (91): muted while the reply to the words in hand at the mute plays | `muteAnsweringTurn` (2271) only | `backFromTheCard` (2295), `quietNow` (2333), `goToSleep` (2374). **Not** by `end`, `fail`, `interrupt`, `takeBack`, `onError`, `breakIn` (at 6402f2d5; since a694232c `end` and `fail` clear it, and `onError` mutes at once) | the call ignores every sound, word and turn (`talkingChanged` 867, `wordsArrived` 1016, `turnEnded` 1154), the card's mic is lit, `quiet` says muted so errors are only shown (841) and updates held (1860). Only a press gets out. **The bug family's centre** |
| `keptTurnPending` (99) | `muteAnsweringTurn` (2272) | `keptTurnEnded` (2281, from the listener's `endingNow`), `quietNow` (2334) | `turnEnded` lets every turn through as the kept one while muting (1154); an unmute keeps what was heard (2297). Depends on `VoiceListener.endingNow` being called, which `forgetHeard` and `discardHeard` clear without calling (VoiceListener 1131, 1159) |
| `keptTurnLast` (102) | `turnEnded` (1162, = muting) | `turnEnded` (1155) | harmless while not muting (guard checks `muting` first) |
| `quiet` (105, derived) | from `state`, `muted`, `muting` | | |
| `afterSpeaking` (245): `.callBack` or `.sleep`, done when the voice finishes | `setAfterSpeaking` (2222) from the `call_back_when_done` tool (2030), the `sleep` tool (2040), a muted turn's reply (1300) | `dropAfterSpeaking` (2433) via `callOffAfterSpeaking` (interrupt 1410, takeBack 1467; both skip while `muting`), `muteAnsweringTurn` (2270), `backFromTheCard` (2296), `quietNow` (2335), `end_call` (2022), `setAfterSpeaking` itself; `carryOutAfterSpeaking` (2437). **Not** by `onError`, by an own line stopped (1401-1407), `end`, `fail` (at 6402f2d5; since d14fce27 an own line talked over calls it off, every new reply drops one an earlier reply owed (`dropEarlierOwed`), and a mute or the moon with a call-back owed hangs up) | carried out at the end of whatever reply next finishes, however unrelated; blocks speculation (1495) and break-ins (1918); `hangsUpToCallBack` routes this session's reports to the callback queue (VoiceCallback 367) |
| `afterSpeakingEntry` (250) | `setAfterSpeaking` | `dropAfterSpeaking`, `carryOutAfterSpeaking` | record only |
| `wokeThisTurn` (253) | `wake(byVoice:)` (2422) | `turnEnded` (1212, 1220), `wordsArrived` echo (1031), `wake` again | blocks speculation (1495); the next turn is sent with the "you were asleep" note |
| `wokeFromMute` (255) | `wake` (2423) | `wake` | note wording only |
| `lastSleepHint`, `sleepLine`, `sleptAt` (258, 2389, 2390) | `turnEnded`, `goToSleep` | overwritten | wake-echo window and hint pacing only |

### 1.2 The reply in progress

| State | Set by | Cleared by | If set forever |
| --- | --- | --- | --- |
| `speculation` (301) | `speculate` (1519) | `commitSpeculation` (1543), `abandonSpeculation` (1576) from words that differ, echo, `.sleep` (2269, 2337), `.ended` (576), `.failed` (664), `.error` (834), `.timeout` (1529) | bounded: `speculationTimeout` at 4 s (`VoiceText.speculationLimit`) |
| `speculationTimeout` (307) | `speculate` | `commitSpeculation`, `abandonSpeculation` | n/a |
| `keptSpeculationTurn` (304) | `commitSpeculation` | never (overwritten) | only compared to a tool's turn |
| `tally` (316) | `speculate`, `abandonSpeculation` | `talkingChanged` (874), `turnEnded` defer (1167), `wordsArrived` echo (1028), `takeTally` | log and the per-turn limit of 2 |
| `clock` (132) | `beginReply`, `speculate` | `logReply`, `abandonSpeculation` | log only |
| `unspoken`, `replyText`, `replyEntry`, `firstPieceOfReply`, `replyTools`, `unsaidAfterQuiet` (212-213, 238-239, 1645-1646) | streaming | `beginReply`, `speculate`, `abandonSpeculation`, `interrupt`, `takeBack`, `quietNow`, `breakIn`, `replyDone` | per reply, reset at each start |
| `asked` (216) | many | many | **never read**: dead state |
| `nod` (1361): a backchannel over the reply, sent at its end if it answered a question | `turnEnded` (1275) | `onFinished` (802), `interrupt` (1396), `turnEnded` (1283) | blocks break-ins (1918). Not cleared by `onError`'s stop; harmless there (the error line's piece number makes `nodAnswers` false) |
| `soundBeganOver` (1365) | `talkingChanged`, `wordsArrived` | `turnEnded` (1218), echo (1032) | nod judgement only |
| `cutInThisTurn` (1356) | `interrupt` (1409), `takeBack` (1465) | `turnEnded`'s defer (1168), which a turn ignored while muting skips (returns at 1159, before the defer) | the next wordless or filler turn is sent as "you cut in, no words made out" (1340, 1312). See S6 |
| `confirmInterruption` (260): the check of a sound over or before the reply | `confirmBargeIn` (931) from `talkingChanged` and `audioSwitched(.done)` | itself (re-arms until `giveUpAt`, 4 s), `interrupt`, `takeBack`, `speculate`, `end`, `fail` | bounded by `giveUpAt` |
| `duckCheck` (263) | `pauseIfTheSoundGoesOn` | itself (one shot) | bounded |
| `ungatedKeptOut`, `letItFinishLogged` | logs | `beginReply` | log only |
| `undecidedWaiters` (270): acting tools waiting | `mayAct` (2185) | `settled` (2193), from every hold or pause end, piece played, tool start, new reply, abandon, error, end, fail, and a timer armed by each wait | every wait has a timer or a settle that fires (checked, see I8) |
| `toolCalls` (273) | `tool` | overwritten | ordinal only |
| *part* `VoiceBrain.wanted`, `sent`, `finished` (VoiceBrain.swift 55-59) | `send` | `result`, `interrupt`, `withdraw`, `cancel`, `exited`, dead `send` | `isResponding` forever if no `result` ever comes: **no deadline exists** (S4) |
| *part* `VoiceSpeaker.isHeld`, `isPaused`, `isDucked`, `isSwitching`, `replyFinished`, `making`, `buffersInFlight`, `isOwnLine` | hold/pause/duck/cut, `beginReply`, `say`, `received` | `release`/`resume`/`reset`/`carryOn`, `finishIfDone` | `making` forever if an engine never ends a piece: Apple's has no timeout (S5) |

### 1.3 Updates, call-backs, the call's edges

| State | Set by | Cleared by | If set forever |
| --- | --- | --- | --- |
| `pendingUpdates` (217) | `queueUpdate` (1858) | `deliverUpdates` (1900) only | the agent's news is never told (S2, S3) |
| `updateRetry` (227) | `deliverUpdates` while words may still come | itself | bounded |
| `heldAnswerTold` (221) | held-answer paths | `reported` (1730, 1739) | a repeat isn't told; fine |
| `waiting` (118): another session's call-back | `callWaiting` | `onLater`, `end` hands it to the callback | card only |
| `incoming` (115) | init | never | the call's opening |
| `prepared` (121), `connected` (144), `readyToneDone` (148), `keepCard` (136), `readyVoice`/`readyDetail` | start-up | `hangUpTone` clears `connected` | one-shot flags |
| `statusBeforeSwitch` (684) | `.began` | `.done` | card only |
| `activity` (278), `record` (234), `began` (224) | | | data, not decisions |
| *part* `VoiceCallback.armed[session]` | `arm` (callBack tool, 2031) | `disarm` (`dropAfterSpeaking` 1436), `reported` (369), expiry, look | a ring later; fine by design |
| static `Kept` (606), `hangUpPlayer`, `current` | `keepMind`, `hangUpTone`, `toggle`/`ring`/`callBack` | 30 min timer, `takeMind`, end | by design |

### 1.4 Hearing and language

| State | Set by | Cleared by | If set forever |
| --- | --- | --- | --- |
| `hearing` (2862): working, restarting, lost | `hearingEnded` | `hearAgain`, `heardByAnother` | `restarting` depends on `prepareNext` returning (not determined, U3); `lost` is final by design, card says so |
| `hearingTried`, `hearingStartedAgain`, `hearingStopped`, `fellBehind` | `hearingEnded`, `hearAgain` | | rule input |
| `language`, `recogniserKind`, `pendingLanguage`, `languageChanges`, `modelLoading`, `modelNotReady`, `menuLanguages`, `otherLanguages` | menu, start-up | `chooseLanguage`, `takeDownloaded` | a choice waits for "between turns, voice quiet" each 0.1 s for as long as the call lasts (3158): never taken while a stuck state lasts |
| *part* `VoiceListener.endingNow` | `endTurnNow` (L1576) | `handOn` (L1772), `forgetHeard` (L1131), `discardHeard` (L1159) | **the kept turn never ends**: see `keptTurnPending` |
| *part* `VoiceListener.voiceAudible` | `setVoiceAudible` from `onAudible` (796), `readyTone` (182, 190), `.began` (704) | same | the gate keeps its raised threshold; the 2026-12-13 tone fix closed the last path found |

## 2. The events that reach the call

33 events, by source:

- **Listener:** turn ended (`onTurn`), words (`onWords`), talking changed
  (`onTalkingChanged`), probably finished (`onProbablyFinished`), holding
  changed (`onHolding`), late-join window changed (`onLateJoinChanged`),
  recogniser ended or fell behind (`onHearingEnded`), recording changed.
- **Mind:** text, tool starting, tool call (async, answered), reply done,
  error (an `is_error` result, or a send to a dead process, synchronously,
  inside `userSaid`), process gone (`exited`, delivered as an error with
  `stoppedMessage`), idle.
- **Speaker:** first chunk, first audio, piece played (`onPlayed`), settled
  (`onSettled`), audible changed, finished (`onFinished`), break point.
  A piece the chosen engine can't make is remade by Apple's inside the
  speaker: no event. Apple's engine has no failure or timeout of its own.
- **Audio:** switch began, microphone back, cut again, done, failed. An engine
  that stops itself comes in as a switch (`stoppedByItself`).
- **The person:** mic, moon, the titlebar or menu-bar toggle, wake phrase
  (inside words or a turn), Answer, Decline/End (card, ⌃⌘T, titlebar), End &
  Answer, Later, a click on "Waiting for you to go on", a language or voice
  from the menu, Record This Call.
- **Sessions:** a report (`reported`: done, needs input, failed), answered
  while held, answer found in the transcript, Stop hook record, call waiting.
- **Lifecycle:** card replaced, ring ran out (`endKeepingCard`), the
  `end_call` tool, the call-back tool, the sleep tool, the app quitting (no
  handler: "Wortel quitting ends no call"; the mind's stdin closes with the
  process, so it exits).
- **Timers the call owns:** confirm check, duck check, update retry,
  speculation timeout, ready-tone poll, `mayAct`'s wakes; plus the kept mind's
  30-minute timer and the ring's 30 s (in `VoiceCallback`).

## 3. What each event does in each state

Columns: **R** ringing, **St** starting, **L** listening, **T** thinking,
**Sp** speaking, **As** asleep, **Mu** muted (sleeping + `muted`), **MR**
muted-for-reply (`muting`, on top of L, T or Sp), **E** ended. "-" = ignored.
"?" = could not be determined from the code alone.

| Event | R | St | L | T | Sp | As | Mu | MR | E |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| turn ended | - (not wired until `begin` ends; wired before Answer, see note 1) | - (not wired) | echo: drop; no words: drop or "no words" reply if `cutInThisTurn`; fillers: drop; else send → T | take back the reply, send the turn whole → T | backchannel: keep as `nod`, resume; else interrupt, send → T | wake phrase: wake by voice (→ L, sent as wake turn); else hint, drop | wake phrase: unmute by voice; else drop silently | only the kept turn (or its late words) passes; it is sent with the muted note and `afterSpeaking = .sleep`; anything else: drop | - |
| words | - | - | show; echo: discard (and send held updates if a speculation was thrown) | held reply: any words take it back → L | over the voice: words that take the turn interrupt → L; gate shut: `ungatedStop` | final with wake phrase: wake at once | same, unmute | - (guard 1016) | - |
| talking (gate opens) | - | - | new turn's tally; speculation keeps | hold the reply, confirm check (4 s) | duck, confirm check, pause after 0.5 s | read activity only | same | - (guard 867) | - |
| probably finished | - | - | speculate if all clear | - | - | - | - | - | - |
| mind text | - | - | dropped unless speculating | spoken | spoken | dropped | dropped | spoken (the kept turn's reply) | - |
| mind tool call | only the warm-up runs then, and its tools are refused by the mind (VoiceBrain 223) | same | reading: runs; acting: `mayAct` | same | same | same (acting: wanted turn only, so refused) | same | same | refused |
| mind reply done | - | - | if speculating: mark done; else record | finish → onFinished | finish | - | - | as T/Sp, then afterSpeaking `.sleep` → muted | - |
| mind error | missed call | not wired (`begin` throws on its own failures) | not speculating: stop, say error, → L | stop, say error, → L | same | show only | show only | **show only, state and `muting` stay** (in the five) | - |
| mind process gone | as error | ? (found at `begin`'s `isAlive` check) | as error | as error | as error | show only | show only | show only (in the five) | `ending` guard: - |
| first audio | - | - | → Sp (an own line too) | → Sp | - | → Sp (**see note 2**) | same | → Sp | - |
| speaker finished | - | - | L: updates; a nod may be sent | if mind idle: afterSpeaking, else → L, nod, updates | same | as L (an own line in As? no: `announce` only from awake paths) | - | carry out `.sleep` → Mu | - |
| speaker settled / piece played | - | - | `settled` (tools ask again), break-in check | same | same | same | same | same | - |
| device began | - (no engine) | - | cut listener + speaker, audible re-read | same | same | same | same | same | - |
| device done | - | - | carry on; status back | same | carry on; **if the user is talking: duck, confirm, maybe pause** (719) | as L | as L | **as Sp, with no `muting` check** (S1) | - |
| device failed | - | - | `fail` → E | same | same | same | same | same, `muting` stays (in the five) | - |
| recogniser ended / fell behind | - | - | "Not hearing you", restart same, then other, then "Can't hear you" | same | same | same | same | same | - |
| mic press | - | - | words in hand: mute answering the turn (→ MR); none: mute (→ Mu) | same (stops the reply) | same (interrupts) | wake | unmute | unmute, reply untouched, `afterSpeaking` dropped | - |
| moon press | - | - | sleep (→ As) | same | same | wake | mute becomes sleep | sleep, reply stopped | - |
| titlebar / menu toggle | answers | - | sleep | sleep | sleep | wake | unmute | unmute | - |
| session update | updates the ringing card | queued, **never delivered until a later event** (S3) | delivered unless a turn is in hand, a speculation runs, or words may still come (retry only for the last) | queued; told after the reply | break in at a sentence's end if more than `breakInLeast` is left | wakes the call and is told | held, told on unmute by card | held | - |
| call waiting | ? (`callWaiting` only reached with a live call) | queued as update | told | after reply | may break in | wakes | held | held | - |
| end (button, ⌃⌘T, tool, card replaced, End & Answer, its session closed) | declined | ended | ended | ended | ended | ended | ended | ended, `muting` left true (in the five) | card closes |
| ring ran out | missed call, card kept | - | - | - | - | - | - | - | - |
| answer | → St, or → L if prepared | - | - | - | - | - | - | - | - |
| held-turn click | - | - | listener sends the held turn | - | - | - | - | - | - |
| language chosen | - | - | taken between turns with the voice quiet | waits | waits | taken (sleeping counts) | taken | waits | - |

Notes.

1. While ringing, `begin` runs and calls `wire` once ready (487): the listener's
   callbacks are wired, but `audio.onMicBuffer` is set only at `connect`, so
   no sound arrives. The mind's `onError` is wired and routes to a missed call
   (827).
2. `onFirstAudio` sets speaking from any state but ended (779). Nothing plays
   while asleep in normal flow, so this is theoretical; the reducer should
   make "audio starts while quiet" impossible rather than rely on it.
3. **Speculation** is an overlay on listening: the card stays on Listening,
   its tools wait, updates wait. Every exit is listed in 1.2 and it has a 4 s
   timeout, so it is never stuck by itself.
4. **Hold, duck and pause** are overlays on thinking and speaking owned by
   `confirmInterruption`, bounded by `giveUpAt` (4 s) and every path that
   stops the speaker. Found complete.

## 4. What must always be true

Statements over the state above, each checkable after every event. "Holds"
means the code at 6402f2d5 was read to keep it; "broken" names the path that
breaks it (section 5 has the suspects). `VoiceCallCore.violations` checks
those the state shows, `VoiceCallCore.violations(before:event:effects:)`
those only an event's effects show (I5, I17, nothing after the end), and the
random test I8 from the call-back effects.

### Safety: true after every event

**I1. Thinking has a way out.** `state == .thinking` implies one of: the
mind has a wanted turn open *and a deadline for it*; the speaker holds a reply
with a confirm check pending (`confirmInterruption`, 4 s); the speaker is
making or playing a finished reply. Motivated by beff5745 (a wordless reply
whose end came during a switch stayed Thinking) and b52dc7b2 (a turn sent to a
dead process waited for ever). **Broken:** there is no deadline on a mind turn
at all (S4, still open); an error delivered while muted leaves Thinking with
nothing open (one of the five, fixed in a694232c).

**I2. Speaking is something playing or about to.** `state == .speaking`
implies `speaker.isInReply || speaker.isGivingWay || brain.isResponding`.
Holds, except when an engine never ends a piece (S5, still open): then
`isInReply` stays true with nothing coming.

**I3. Nothing the agent reported is left untold while the call is idle.**
`state == .listening && quiet == nil && speculation == nil && !brain.isResponding
&& listener.currentTurn.isEmpty && !pendingUpdates.isEmpty` implies a delivery
is scheduled (`updateRetry`) or happens before the next event returns.
Motivated by 0e87c844 (a report during a call-back goodbye lost) and the
2026-12-11 decision that a cough must not keep an update back. **Broken:** an
update queued while a turn is in hand, when that turn is then dropped (S2);
an update queued while the call is starting (S3). Both fixed in d14fce27.

**I4. Muted-for-reply is always on its way out.** `muting` implies either
`keptTurnPending` with the listener's `endingNow` set and its catch-up bounded,
or `afterSpeaking == .sleep` and a reply in progress (`brain.isResponding ||
speaker.isInReply || speaker.isUndecided`). Motivated by b04500a3 and the
reviews after it. **Broken:** a device change's carry-on ducks and interrupts
the muted reply (S1, fixed in d14fce27); an error during it (one of the
five, fixed in a694232c); a gate that never closes keeps `endingNow` waiting
(fixed in a694232c: the kept turn has 1.5 s).

**I5. Muted-for-reply ignores the room entirely.** While `muting`, no listener
or device event changes the speaker or the mind except the kept turn and its
late words. **Broken:** `audioSwitched(.done)` ducks, pauses and may stop the
reply on the room's talking (719-725, S1). Fixed in d14fce27. And (review
of 35c9a012) a voice that dipped for the sound of the turn kept at a mute
stayed down when that turn wasn't answered, the room's sound re-arming the
giving-up time: the core now plays it on when the kept turn is let go, a
muted gate holds nothing down, and the check covers the `confirm` deadline
and a muted call with no kept turn whose voice is still given way
(`voiceDownWhileMuted`).

**I6. A pending hang-up or sleep belongs to the reply being made.**
`afterSpeaking != nil` implies a reply of the mind's is in progress or held
(`brain.isResponding || speaker.isInReply || speaker.isUndecided`) and
`!speaker.isOwnLine`. Motivated by 7ae06c61 (a taken-back reply still hung
up), 8a7a538b (a called-off call-back stayed armed; a held reply with nothing
to play hung up mid-sound). **Broken:** a mind error says its line with
`afterSpeaking` still set, and talking over that line leaves it set for the
next reply (S7). Fixed in d14fce27; the line still carries it if it plays to
its end, as decided.

**I7. Every `afterSpeaking` ends by a named event.** It is carried out
(`carryOutAfterSpeaking`, at the voice's finish or the reply's end) or dropped
(`dropAfterSpeaking`, by talking over, take-back, a mute with words, the mic
while muted-for-reply, a mute or the moon, `end_call`, another tool). A stop
of the speaker that is none of these (an error's `speaker.stop`, an own line
stopped) must drop it or keep a reply to carry it. **Broken:** S7, fixed in
d14fce27.

**I8. A call-back is armed during a call only while its goodbye is pending.**
`VoiceCallback.armed[session] != nil && call live` implies `afterSpeaking ==
.callBack`. Holds (arm and `setAfterSpeaking` go together, every drop
disarms). After the call ends an armed call-back stays, by design.

**I9. Quiet is one thing.** `state == .sleeping` iff `quiet ∈ {muted,
asleep}` without `muting`; `muted` implies `state == .sleeping`; `muting`
implies `state != .sleeping`. Holds (state's didSet, `goToSleep` order).

**I10. An undecided voice is being judged.** `speaker.isHeld || isPaused ||
isDucked` implies `confirmInterruption` pending, or a speculation holds it, or
the audio is switching. Holds: every duck, hold and pause arms or finds a
check; every exit (release, resume, stop, discard) clears it.

**I11. A speculation is short-lived and invisible.** `speculation != nil`
implies `state == .listening`, `speaker.isHeld`, `speculationTimeout`
pending, `afterSpeaking == nil`, `!muting`. Holds.

**I12. Every acting tool that waits will ask again.** Each `mayAct` wait has
a timer (`streamLeadLimit`, the cancel window, `stallLimit`, the late-join
window) or a settle that must come (a hold's or pause's end, a switch's
carry-on, a speculation's commit or drop, the call's end). Holds.

**I13. "Voice audible" is true only while sound plays.**
`listener.voiceAudible` implies `speaker.isAudible` or the ready tone is
playing with its completion pending. Motivated by b52dc7b2 (the flag stuck on
in a tool's gap) and 99b4428a (a tone cut by a device change). Holds since
99b4428a.

**I14. At most one card.** `VoiceCardSlot` holds one; a call is never live
without it. Motivated by 636470d5 and ec48c5d5. Holds (tested).

**I15. An ended call holds nothing live.** After `end` or `fail`: the engine
let go, recognition stopped, the mind kept (idle, callbacks cleared) or ended,
no acting tool waiting, `current !== self`, and no flag that would act if the
object lived on: `muting == false`, `speculation == nil`. Holds except
`muting` (one of the five, fixed in a694232c). Pending `duckCheck` and `updateRetry` work items
outlive it but guard on state: harmless, worth cancelling for the invariant's
sake.

**I16. A "you cut in" belongs to this turn.** `cutInThisTurn` implies the
voice was stopped or the reply taken back since the last turn ended.
**Broken:** a mute or sleep that interrupts the reply, with no turn ending
while quiet, carries it into the first turn after coming back (S6). Fixed in
d14fce27.

**I17. Nothing the user says while quiet reaches the mind.** A message is
sent only when `quiet == nil`, or for the kept turn of a mute, or for a wake
turn. Motivated by 0b5134f2. Holds (1154, 1191, `forgetHeard`).

### Liveness: from every state, back to rest

Rest is listening with nothing pending, asleep, muted, or ended. For each
state, the events that bring it back, and whether one may never come.

| From | Back to rest by | May wait for an event that never comes? |
| --- | --- | --- |
| Ringing | Answer, Decline, or the ring's 30 s timer (`VoiceCallback`) | No |
| Starting | `begin` finishing (permissions, recognition, the mind), or End | Yes, a permission prompt left unanswered or a model download that stalls; the person can always hang up. By design |
| Listening + turn in hand | the listener's pause, hold (12 s max), catch-up (1 s max) | No for the turn; **yes for an update queued meanwhile** if the turn is dropped (S2, fixed in d14fce27) |
| Listening + speculation | commit, a drop, or 4 s | No |
| Thinking | the mind's result | **Yes: no deadline** (S4, still open). The person can talk (take-back) or press, so it is not a trap, but the card says Thinking and every update waits |
| Thinking + held reply | the confirm check, 4 s | No |
| Speaking | the speaker's finish, then the mind's result if still responding | **Yes**: the mind (S4), and a piece Apple's engine never ends (S5), both still open |
| Speaking + ducked / paused | the confirm check, 4 s | No |
| Any + device switch | `.done` within the 30 s cap, or `.failed` after 10 s without a microphone | No |
| Any + hearing restarting | `hearAgain` taking a recogniser, or `lost` | Not determined: `prepareNext` has no timeout of the call's (U3) |
| Muted-for-reply, before hand-on | the kept turn's catch-up (1 s) | **Yes if the gate stays open**: the catch-up is undone by the user talking on, and the turn then waits for the gate to close. Fixed in a694232c: 1.5 s at most |
| Muted-for-reply, replying | the reply's end, then muted | **Yes**: after S1's interrupt or an error (the five) no reply ends; only a press gets out. Fixed: the error in a694232c, S1 in d14fce27 |
| Listening + stale `afterSpeaking` (S7) | the next reply's end, which then hangs up or mutes | Comes, but does the wrong thing. Fixed in d14fce27 |
| Acting tool waiting | timers and settles (I12) | No |
| Asleep, muted | the person (wake phrase, card, menu bar), an update (asleep only) | By design. With hearing lost, the card only |

## 5. The suspected defects (S1 to S7)

Each was read along its whole path at 6402f2d5, none was run. The core does
the right thing for each, and a test named for it (`VoiceCallCoreTests`,
`testS1_...` to `testS7_...`) pins that. `VoiceCall` fixed S1, S2, S3, S6
and S7 in d14fce27; S4 and S5 are still open there.

- **S1.** A device change during a muted reply ducks it (`audioSwitched(.done)`
  has no `muting` check, `talkingChanged` has), and a turn the room takes
  then interrupts it: `callOffAfterSpeaking` returns early while muting, so
  the call is left muted-for-reply with nothing to end it but a press.
- **S2.** An update that comes while a turn is in hand is never told if that
  turn is then dropped (no words, fillers, echo): `deliverUpdates` returns
  on a turn in hand with no retry, and the drops don't call it again.
- **S3.** An update that comes while the call is starting waits for the end
  of the first reply: `connect` never calls `deliverUpdates`.
- **S4.** A mind turn has no deadline: Thinking can last for ever if the
  request stalls with the process alive. Muted for a reply, it is a trap.
- **S5.** A piece Apple's engine never ends keeps the reply in progress for
  ever (the engine has no timeout; Supertonic's has).
- **S6.** A mute or sleep that cut the reply (`quietNow` calls `interrupt`)
  leaves "you cut in" set, and the first wordless turn back asks the mind to
  ask what was said.
- **S7.** An error said aloud keeps the reply's pending hang-up or mute;
  talked over, it is carried out at the end of the next reply.

Fixed in `VoiceCall` separately (a694232c), and pinned in the core's tests too:
words after a mute joining the kept turn, a mind error during a muted reply
stranding the call, an unmute during it disarming a call-back, `end` and
`fail` leaving `muting` set, and a faint final dropped before the kept turn
was taken.

## 6. Where the map was wrong

Found while building the core, the code read again:

- The titlebar's call button answers a ringing call (`AppDelegate`), but the
  menu bar's item calls `toggleSleep`, which ignores ringing: "the titlebar
  or menu toggle answers" holds for the titlebar only.
- The speaker never reports a reply finished while it is held, ducked or
  paused (`VoiceSpeaker.finishIfDone` checks `isUndecided`), and finishes it
  at the release or resume. So no "voice done" flag is needed beside the
  reply, and a finish while giving way is not an event to handle.
- "Every hearing and device event is ignored while muted for a reply"
  (the design's rule for I5) can't hold for the device: the voice and the
  ears must still be cut and carried on at a switch, or the audio is lost.
  What is ignored is the duck, and anything that would stop or take back the
  reply.
- I17's "a message is sent only when not quiet, or for the kept turn, or a
  wake turn" leaves out session updates: woken by voice with an update held,
  telling it once the call is idle is right, and the random test first
  flagged it as a breach.

## 7. The core in shadow: where each event is fed

`VoiceCallShadow` runs the core beside the call (`voice-call.md`, "The
call's core"). Each place in `VoiceCall.swift` that handles one of the
call's events feeds the core one event (`VoiceCallCore.Site`); the mind's
error feeds the process gone the first time its message says it stopped,
and an error of the reply otherwise. The core's own deadlines are fed by
the shadow's timer, from no site. `VoiceCallShadowTests` checks this table
against the code: each site is fed from one place in `VoiceCall.swift`,
and listed here with its kinds.

Since 2026-12-13 the core decides the quiet (`voice-call.md`, "The core
decides the quiet"): each event's step (`VoiceCallCore.step`) is done by
`VoiceCall.perform` as the event is handled. The sites whose handler needs
that decision before it goes on feed with `drive`, decided at once:
`press`, `togglePause`, `turnEnded` (the turn judged first),
`keptTurnEnded`, `voiceFinished`, `mindError`, `mindTool`, `queueUpdate`.
The rest feed as before. The variables of sections 1 and 2 that held the
quiet (`muted`, `muting`, `keptTurnPending`, `keptTurnLast`,
`unmutedWhileEnding`, `keptTurnID`, `afterSpeaking`, `wokeThisTurn`) are
the core's now. Since the controls rework the core keeps the quiet as a
phase, `paused`, and two fields beside it: `muted`, and `mutedTurn`, the
turn kept at a mute (still ending, or being answered). Its invariants for
it: a kept turn only while muted (`mutedTurnGoingNowhere`), nothing of the
room's touching the voice or the mind while muted, the session's news
aside (`roomTouchedWhileMuted`), nothing owed and no call-back net while
paused (`owedWhilePaused`, `pausedNotOneThing`), and nothing the user says
while paused reaching the mind but a wake turn (`pausedHeardByMind`).

Every way of ending is a `VoiceCallCore.EndedBy`, which `end(by:)` and
`fail(_:by:)` take instead of free words: each is an event fed there from
its site (the rows below marked *by `end`*), or the end of an event the
core was fed already (a tool, a press during the call-back's goodbye, the
mind's error, the device's failure), which a core not ended shows as a
difference at the finish. A new caller can't end the call without
choosing one; the test reads every caller of `end(by:)` in the app (the
menu bar's End and Decline were missed until 2026-12-13).

| Site (`VoiceCall`) | Core event | What it carries |
| --- | --- | --- |
| `VoiceCall.toggle` | `hang-up` | ⌃⌘T or the titlebar on a call going (ringing, it answers: `answer`); by `end` |
| `MenuBarItem (End, Decline)` | `hang-up` | the menu bar's End Voice Call and Decline Voice Call; by `end` |
| `answer` | `answer` | |
| `answer (connect threw)` | `start-failed` | by `fail` |
| `start (begin threw)` | `start-failed` | by `fail` |
| `init (panel.onClose)` | `hang-up` | the card's button, Decline too; by `end` |
| `init (panel.onReplaced)` | `card-replaced` | by `end` |
| `end (keepingWaiting: false)` | `hang-up` | End & Answer (`VoiceCallback.switchTo`); by `end` |
| `endKeepingCard` | `ring-ran-out` | a ring missed (`VoiceCallback.ringMissed`), a ring's call that couldn't start too; by `end` |
| `VoiceCall.sessionClosed` | `hang-up` | the call's session closed or archived (`VoiceCallback.forget`), ringing or going on; by `end` |
| `connect` | `connected` | |
| `sayLineAfterTone` | `announcing` | a line of the call's own said unprompted, as it is said: which agent it thinks with, after the ready tone (2026-12-15) |
| `audioSwitched` | `device` | began, microphone back, cut again, done, failed |
| `talkingChanged` | `gate` | open or shut |
| `wordsArrived` | `words` | the turn in hand's word count; echo, takes the turn, takes a held reply back (`takesTurnBack` on the words without the echo), a wake, keeps the speculation, an ungated stop, as the handler judged them. Words still undecided as echo feed nothing |
| `turnEnded` | `turn` | words without the echo, echo, fillers alone, takes the turn, late, wakes, words after the wake, matches the speculation, trailed off, whether the call's voice was in a reply or giving way at one (`overReply`, the call's fact), whether the turn is itself a goodbye (`goodbye`, `VoiceText.isGoodbye`, the call's fact), and whether it says not to call back (`refusesCallBack`, `VoiceText.refusesCallBack`, the call's fact) |
| `speculate` | `speculate` | fed only once the call's own start rule passed |
| `keptTurnEnded` | `kept-turn-ended` | |
| `wire (listener.onTurnEmpty)` | `turn-empty` | a turn ended with no words after all: over a call-back's goodbye, the call hangs up as it was about to, the call-back kept |
| `wire (brain.onText)` | `mind-text` | the reply last sent |
| `wire (brain.onToolStarting)` | `mind-tool-starting` | |
| `tool` | `mind-tool` | end call, call back, pause, stay quiet, other; of the reply last sent while its turn is wanted, of none after. Fed once an acting tool may act |
| `replyDone` | `mind-done` | |
| `wire (brain.onError)` | `mind-error`, `mind-gone` | |
| `wire (speaker.onFirstAudio)` | `voice-audible` | the reply last begun or announced |
| `wire (speaker.onPlayed)` | `voice-played` | |
| `wire (speaker.onFinished)` | `voice-finished` | whether a nod kept over it answered its question (`VoiceText.nodAnswers`), judged at the finish. The call's fact: the core takes it whatever it believes of the reply (still held or ducked, already over) |
| `tellVoiceStopped` | `voice-stopped` | the call stopped the voice it was playing: talked over (`interrupt`, `takeBack`, an error line's barge-in) or another reply begun in its place (`beginReply`). The only call-off of an owed hang-up or pause |
| `wire (speaker.onBreakPoint)` | `break-point` | |
| `queueUpdate` | `update` | |
| `press` | `press` | the mic or pause, and the words in the turn in hand (`listener.currentTurn`, words still undecided as echo included: the call's fact, which a mute goes by) |
| `togglePause` | `toggle` | the titlebar's call button and the menu bar's item: pause or resume |

What the call handles and the core has no event for, as it decides nothing
the core keeps: hearing lost and found, the recording switched, a turn held
for the user to go on, the mind idle, the speaker's first chunk, audible
flag and settle, the language, and the call's own timers (a sound's
judgement, the pause after a duck, a speculation's limit, an update's look
again), which the core keeps as deadlines of its own.

Hearing ended (`hearingEnded`, a recogniser stopping and another started
in its place) feeds nothing, checked 2026-12-13: the listener keeps the
turn in hand across the restart (only a mute, a pause, echo and the
turn's own end empty it), so the call holds updates and speculation on
it exactly as the core holds them on `heard`, and its end comes through
`turnEnded` as any turn's does. Were a restart ever to lose the turn
without ending it, the call would deliver an update the core still holds:
`updates core=1 call=0`, with `phase core=listening call=thinking`. That
pair after a `recognition ended` mark is that, not the core being wrong.
