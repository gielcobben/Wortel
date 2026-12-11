# Voice call (prototype)

A voice call with a session: you talk, Claude answers out loud, and anything
that needs the code goes to the agent in the session. Debug builds only, macOS
26 and later, behind Session ▸ Start Voice Call (⌃⌘T). Not decided for a
release, and kept to development builds until the privacy question is
settled (2026-12-11). The voice runs on the user's own Claude subscription
through the `claude` command, so Wortel itself sends nothing to Anthropic;
what the user says still goes to Anthropic, through `claude`. The first
route, the Messages API with a key in the data folder, sent it from Wortel
itself; it was kept as a fallback for a day and taken out (2026-12-11).

## How it fits together

| Part | File | What it does |
| --- | --- | --- |
| Sound | `Wortel/Voice/VoiceAudio.swift` | `AVAudioEngine` with voice processing on the input (echo cancellation), and a player node on the same engine for the voice, so the echo canceller hears what is played. The mixer feeds the speakers in mono at the mic's rate: left to the hardware's layout, voice processing refuses to start on a multichannel device (below) |
| Ears | `Wortel/Voice/VoiceListener.swift` | `SpeechAnalyzer` transcribing on the Mac as you talk, a loudness gate for the moment you start or stop, and a turn handed on whole after a pause |
| Voice | `Wortel/Voice/VoiceSpeaker.swift` | `AVSpeechSynthesizer` writing each piece of the reply to buffers, resampled and gathered into 100 ms chunks on the synthesizer's queue, played through the engine once 200 ms are queued; keeps where each piece starts, to say what was heard when cut off, and what has been spoken so far for the captions |
| Mind | `Wortel/Voice/VoiceBrain.swift` | Claude Sonnet 5.5 (Settings, Voice, Model picks Haiku or Opus instead) through `claude -p` on the user's subscription: one process for the call, stream-json in and out with partial messages, `--effort low`, our system prompt, no built-in tools, no settings or plugins (`--setting-sources ""`, `--strict-mcp-config`), no saved session, an empty folder of its own, and no `ANTHROPIC_*` or `CLAUDE_CODE_*` from the environment. Its tools, answered by the call: `ask_claude_code` (types into the session and presses Return, as `wortel send --enter`), `check_claude_code`, `draft_for_claude_code`, `search_this_call`, `end_call` and `sleep` |
| Tools for it | `Wortel/Voice/VoiceToolServer.swift` | The tools as an MCP server over HTTP on 127.0.0.1, a random port and a bearer token, for the length of the call |
| Settings | `Wortel/Voice/VoiceSettings.swift`, `Wortel/Voice/VoiceRows.swift` | The Voice tab of the Settings window, Debug builds on macOS 26 only: model, voice (picked from those installed, heard once when picked; the best installed unless set), language (`SpeechTranscriber.supportedLocales`; the Mac's unless set), the pause that ends a turn (short, normal or long: 0.7, 1 or 1.5 times `VoiceText.pauseToEndTurn`), and whether it speaks up when Claude Code finishes a turn (it always does when Claude Code needs the user or errs). Stored in the app's defaults under `VoiceCall*` keys. Interruption has no setting |
| Text rules | `Wortel/Voice/VoiceText.swift` | Pure, tested (`VoiceTextTests`): pieces of a streamed reply, Markdown out, what was heard, the interruption note, Claude Code's last message |
| The call | `Wortel/Voice/VoiceCall.swift` | Ties them together |
| The card | `Wortel/Voice/VoiceCallCard.swift` | A small card on the popover material in a floating panel of its own, above every app, on every Space and over full-screen apps, never key and never activating Wortel: state, a five-bar meter (a moon while asleep), how long the reply took, the sleep and hang-up buttons, and the conversation as a four-line stream whose words come in as they are spoken or heard |

Claude Code's results come in through `SessionManager.raiseReported`, the one
funnel for what an agent reports, and are told as their gist when nobody is
talking. For Claude Code, the whole last message is read from its transcript
(`VoiceText.lastClaudeMessage`), cut to 6,000 characters.

## Phase 1, what it does and doesn't

- A turn ends on a pause: about a second of quiet after words, and nearer
  two when it stops mid-sentence ("so I want to", "and um,"),
  `VoiceText.pauseToEndTurn`. Expect the first sound about 1.5 s after you
  stop.
- Talking over the voice silences it at once. Words that take a turn stop it;
  while the sound goes on it stays paused (up to 4 s) waiting for them, and
  only quiet with nothing said, or a backchannel ("mm-hm", "yeah"), lets it
  carry on. Words over the voice stop it even when the pause has come and
  gone. What was heard is estimated by how much of the sentence had played,
  cut back to a whole word.
- The voice's own words, heard back through the microphone, are dropped
  (`VoiceText.isEcho`: most of the words are in what it said in the last
  three seconds). Taken for the user's, they made it stop and answer itself,
  which was heard as it repeating its own sentences.
- The card is a window of its own (asked for 2026-12-11: it used to hang
  in the session's window and hid with it). Dragged anywhere on the card it
  follows the pointer, and its top-left corner is kept for the next call
  (`VoiceCallCardTopLeft` in the defaults). Decisions about barge-in and
  echo go to the `voice-call` log category.
- Talking again before the reply starts takes the reply back and sends the
  whole turn again.
- What was heard when cut off comes from the synthesizer's word markers
  (`write(_:toBufferCallback:toMarkerCallback:)`). Verified (2026-12-11, Ava
  Premium): a marker's `byteSampleOffset` is in bytes of the synthesizer's
  own audio (22.05 kHz mono float, 4 a frame), it comes a little before that
  audio, and it lands on the word. A word counts as heard once 150 ms of it
  has played. The share of frames played, used before, ran ahead for a piece
  still being made (its frames so far were the whole), so unheard words were
  reported as heard.
- On an interruption the reply is stopped (a `control_request` of subtype
  `interrupt`) and the next message opens with a note of what was heard and
  what wasn't (`VoiceText.interruptionNote`). `claude` keeps the
  conversation, so it can't be rewritten to what was heard, as the API route
  did, and a reply the user talked over before hearing any of it can't be
  taken back: the user's next words go in the next message, with the note.
- What counts as the voice's own words, for the echo check, is only what has
  been played (`recentlySaid`). It used to include pieces still queued, so
  the user's words that matched what the voice was about to say were dropped
  as echo.
- Every message to the model starts with a `<session_state>` note: Claude
  Code working (for how long, and its latest step from the transcript, with
  its age), waiting for the user, or idle (since when). The voice used to
  answer "is it still working?" from the last session update, and
  `check_claude_code` handed it the newest text in the transcript, which early
  in a turn was the previous turn's summary: it said "done" while Claude Code
  was still working. `check_claude_code` now gives only what was said this
  turn while it works (`VoiceText.claudeActivity`). The step is read off main
  when the user starts talking and when the session reports, so a turn never
  waits on the file; busy and its duration are live
  (`SessionManager.busyTimes`).
- Timing, once a turn, to the `voice-call` log category ("timing:" lines): gate
  to first words, how far the recogniser runs behind the audio (what was fed
  less the end of each result), first words to the card, the pause to the
  end of the turn, late results and echo drops; at the start, how long speech
  recognition took to be ready; and the first sound after the user stopped.
  Read them with
  `log show --last 10m --info --predicate 'category == "voice-call"'`.
  Words are logged `.private`.
- Claude Code's permission prompts are answered in the terminal, not by voice.
- The card's captions are the last four lines drawn whole, in a window
  about three of the large lines high, held to its bottom: earlier lines
  scroll up and out under a fade at the top. Before, the line in front was
  cut off after four lines, so its first three stayed and only the last
  moved. The card has a two-layer shadow inside its clear margin.
- `search_this_call`, the third tool, searches what has been said in the
  current call: the user's turns, the voice's replies as far as they were
  heard (a reply cut off is cut back to what was heard), Wortel's session
  updates and what was sent to Claude Code (`VoiceCall.record`,
  `VoiceText.searchCall`: the entries with most of the query's words, oldest
  first, with how long ago; the latest ten with no query). In memory only and
  gone with the call: earlier calls are never kept or searched (asked for
  2026-12-11; searching past calls was asked for and then taken back as
  weird). Answered in Wortel without a model call. The mind holds the call in
  its context anyway; the tool is for exact wording, what was really heard,
  and long calls whose start the local route may have compacted away.
- The voice's own tools, beside the two for Claude Code and the search
  (2026-12-11): `end_call` hangs up once its goodbye has been spoken;
  `sleep` stops taking turns once its last sentence has been spoken, until a
  turn holds a wake phrase (`VoiceText.wakePhrases`: hey Claude, wake up, I'm
  back and a few more), and Claude Code's updates wait meanwhile; nothing is
  sent to the mind while asleep, and the audio is heard on this Mac only, as
  always. Talking over the goodbye or the sleep line calls either off.
  `draft_for_claude_code` types into the agent's input without pressing
  Return, for the user to change and send. Still to come: switching session,
  reading the terminal aloud, stopping Claude Code.
- A turn's boundary in the recognizer's audio (`VoiceListener.handedOn`,
  `consumedBefore`), measured 2026-12-11 with a test program feeding spoken
  audio: a guess carries one time, where its stretch began, and the next
  stretch's guesses begin where the last one's final result ends, before
  the end of the last guess. The boundary was that last end, so the user's
  next words were dropped as late until their stretch was final: 1 to 14 s
  at the start of a turn, when the user cut in or carried on after a
  pause. Now the stretch still open when a turn is handed on is noted with
  how many of its words the turn took, and its later results lose those
  words. `SpeechAnalyzer.finalize(through:)` to close the stretch instead
  hung in that test, and per-word times are only on final results.
- The card is small and quiet (2026-12-11): 420 wide, the transcript one
  stream like a song's lyrics (14pt for every line, four lines high always,
  bottom-aligned and drifting up on a 0.5 s spring, older lines fading by
  opacity alone towards the top, its clip reaching 12pt past the text
  so a word blurring in at a line's end isn't cut off; it was a large line in front and a small
  one before it, and the card grew with each), on the system's popover material blurring
  what is behind the window (`CardMaterial`, an `NSVisualEffectView`), with
  a faint edge and a soft shadow. It was Liquid Glass, which made a near
  black of a dark desktop. Its moves are springs with no bounce
  (`.smooth`). Words come in one by one (`BlurIn`, a `TextRenderer`): from
  2.5pt of blur, clear and 1.5pt low to sharp and in place over 0.4 s on a
  critically damped spring, words that arrive together 45 ms apart and all
  within 0.4 s (`VoiceCallModel.stagger`), without the line around them
  cross-fading. Heavier tries (7pt and 5pt, then 3pt and 2pt, on Wortel's
  curve, which jumps most of the way in the first frames) were too much. A
  guess revised by speech recognition keeps the words it shares with the
  last guess at its start and its end, compared without case or punctuation
  (`VoiceCallModel.merged`, `same`); only the words between change, those
  in a place already shown with a quicker, fainter fade and blur and no
  rise. Matched by place, as at first, one word put in early made the whole
  sentence come in again. The window grows at once and shrinks once the
  card's animation has landed. After 6 s with nothing said and nobody
  talking, and while asleep, the captions step back to a third. The header's
  small meter is the only sign of listening: a ribbon of the last ten
  seconds of sound, and before it a wave that came forward when the call
  was quiet, were tried and taken out. The end button is a small red pill.
- Asleep, the card dims, a moon stands in for the meter, and a moon button
  beside the red pill puts the voice to sleep at once (stopping what it was
  saying or about to say) or wakes it (`VoiceCall.toggleSleep`). A wake
  phrase wakes the call the moment it is recognized, not when the turn ends;
  a turn that was only the phrase is answered "I'm here." on this Mac, with
  no call to the mind, and one with more is answered by the mind as usual.
  Before, waking waited for the end of the turn and then a reply from the
  mind: about two seconds before anything was heard.
- Sending to Claude Code (or typing a draft for it) shows in the header, in
  place of the state, with a paper plane (or a keyboard): "Sending to
  Claude Code", at least 1.2 s, then the state again. Same place and size,
  so the card keeps its height. It was a note under the captions with the
  whole message, and the card jumped taller with each send.
- The card starts in the bottom-left corner, 16pt in, unless it was left
  somewhere: not the top right, where the Mac's notifications come in, and
  not the top middle, where it began. In the lower half of a screen it grows
  upwards. It can be dragged up to the menu bar: AppKit kept the window's
  top below it, and the window's top is the clear margin for the shadow, so
  the card stopped 40pt short (measured 2026-12-11); the panel no longer
  constrains itself (`CardPanel`), and the drag keeps the card's top at the
  menu bar at most.
- The titlebar's trailing corner has a call button (`VoiceCallButton`): a
  phone that starts a call with the session in front (as ⌃⌘T), filled with
  a green dot during one, where a click puts the call to sleep, and while
  asleep a moon with an orange dot (the Mac's mic-in-use colour: the mic
  is on, listening for the wake phrase), the same still dot as the running
  list's, where a click
  wakes it. Asleep, the card shrinks into that button, the window moving to
  it as the card scales down and fades (`VoiceCallCard.shrink`), and grows
  back out of it on waking. Only while the button can be seen, Wortel in
  front with that window showing (`VoiceText.cardPlace`): otherwise the
  whole card stays, at its size and where it was, dimmed as asleep, and its
  moon wakes it. Closing Wortel's last window hides it
  (`../../docs/decisions.md`, 2026-12-11) and the call goes on, awake, the
  card as it is: closing the window to keep talking is the point. Putting
  the call to sleep there, and a small pill standing in for the card, were
  each tried for a build and taken out.
- The user's first word was sometimes lost (found 2026-12-11, from the
  code). Words heard were checked for echo against the reply for 3 s after
  the voice finished, and while it was paused by someone talking over it,
  by whether each word was somewhere in the reply. Recognition often gives
  a first word alone, and "do", "can" or "run" usually is in the reply, so
  it was dropped as echo, and the words after it were then trimmed by that
  count too. Now, once the voice is quiet, only its last words, in order,
  count as echo (`VoiceText.isTailEcho`, `VoiceListener.isEcho`); while it
  plays, nothing changed. Where in the audio the words end was tried first
  and taken out the same day: a guess runs on into the silence after it, so
  the voice's own tail got through as the user's.
  And the words a turn already took are dropped from the next guesses up
  to where the last of them is found (`VoiceText.dropping(handed:from:)`,
  `handedWords`, one per whitespace-separated word),
  not by count alone: recognition merging two words into one ("all right",
  "alright") made a count take the next first word. Nothing gates the audio
  itself: every mic buffer goes to recognition from the call's start, so
  there is no pre-roll to lose.
- Talked to while asleep, without the wake phrase, the card comes forward
  for a moment (a soft lift of its opacity and scale) and says how to wake
  it: once a whole turn has ended without the phrase, and at most every 20 s
  (`VoiceCall.sleepHintEvery`), never on each word.
- Measured 2026-12-11 (`claude` 2.1.345, Haiku 5.5, Wortel's own
  `VoiceToolServer` and the brain in a test program): first words 1.0 to
  1.1 s after a turn with a tool call, 0.35 to 0.5 s after a plain turn in a
  running process, and 0.8 s for the first turn including the process's
  start. In calls on Sonnet 5.5 the same day, 0.4 to 0.9 s, and 3.6 to 3.8 s
  with a tool call. An interrupted reply's `result` comes back as
  `error_during_execution` and is not an error. Not `--bare`: it only takes
  an API key.

## What was measured

- **-10875 at the start (2026-12-11, Studio Display).** The system log said
  "client-side input and output formats do not match": with voice processing
  on, the mic side was 10 channels at 48 kHz and the engine fed the speakers
  in the hardware's 8. A standalone copy of the setup failed the same way;
  connecting the mixer to the output in mono at the mic's rate started.
- **Crackle in the voice (2026-12-11, Ava Premium).** The synthesizer gives
  22.05 kHz mono float in buffers of 147 to 256 frames, 7 to 12 ms: 841 for
  ten seconds of speech, made in two. Its buffers are not reused after the
  callback, our resampling is seamless across them (no difference from one
  pass over the whole), and nothing clips (peak 0.71). Each buffer was
  scheduled through its own hop to main, and the player started on the
  first, so any 10 ms of a busy main thread ran it dry: a click. Now 100 ms
  chunks and a 200 ms cushion; a run dry mid-piece is still counted, in the
  `voice-call` log category ("voice ran dry"). Not measured yet: whether
  voice processing itself colours the voice on the way out.

## Phase 2, next

- End of turn: a model that hears whether a sentence is finished (Smart Turn
  v3.2, on the Mac) on top of a speech detector, instead of a fixed pause.
- What was heard: word timings rather than a proportion of the sentence.
- A better local voice (Kokoro via FluidAudio), with a cloud voice as the
  fallback if it still sounds robotic.

## Call back (a proposal, not built)

Asked for 2026-12-11: hand Claude Code some work, hang up or go to sleep,
and be called back when it is done. Researched the same day; nothing here
is built.

### What it is

- **Opt in, once per request.** The voice gets a tool, `call_back_when_done`:
  "call me back when it's done" arms one callback for the call's session and
  the voice says it will, then hangs up. Nothing rings for work handed over
  without it. One ring per request; it disarms when it has rung, when the
  session closes, when Wortel quits, or after two hours with nothing.
- **What counts as done.** The same reports the call already hears
  (`SessionManager.raiseReported`): a finished turn, a block waiting for the
  user (a question, an approval), or an error. They arrive whether or not a
  call is open, so no new detection is needed: an armed callback is one more
  listener there, beside `VoiceCall.current`.
- **Sleep and call back are one idea.** A call asleep (`sleep`) that is told
  "wake me when it's done" wakes on the same reports and speaks the update;
  the call never closed, so nothing rings. Hanging up is for longer waits, and
  rings.

### The ring

- **Wortel draws its own incoming call.** CallKit's incoming-call screen is
  documented for macOS 13 and later, but Apple's pages disagree about it, and
  developers report it doesn't appear on the Mac
  (developer.apple.com/forums/thread/719002, thread/726813). So the ring is
  the voice card, floating above every app as it does now, in an incoming
  state: the session's name, "Claude Code finished" or "needs you", the
  first sentence of its answer (`AgentAnswer`, as the banner has it), a
  green Answer and a red Decline. A soft ring from Wortel's bundle, played
  through `NSSound`, twice in all, then quiet.
- **And a notification, in a signed build.** A category with Answer and
  Decline actions (`UNNotificationCategory`), so the ring is answered from
  Notification Center too. On macOS a banner shows its buttons only under
  the pointer, unless the user sets Wortel's style to Alerts in System
  Settings; clicking the banner itself answers. To get past a Focus it would
  need `interruptionLevel = .timeSensitive` and the Time Sensitive
  Notifications entitlement, and the user can turn that off per app. Until
  it is signed, the card is the ring: an ad-hoc Debug build is told it may
  post, and nothing is shown (`AGENTS.md`).
- **Focus and a locked screen.** `NSSound` is not routed by Notification
  Center and would ring through a Focus. While a Focus is on
  (`INFocusStatusCenter`, which asks permission) or the screen is locked, it
  doesn't ring: the notification alone, which the system holds or shows.
- **Answer** opens a call with the session at once. The mind's process is
  started when the ring starts, so it is warm; the first message it gets is
  the update, with a note that the user asked to be called back: say which
  session, whether it worked and what it needs, in a sentence or two, then
  offer the details. About a second from Answer to the first words, by the
  timings measured with Sonnet 5.5.
- **Decline** stops the ring and leaves what any finished turn leaves: the
  session's dot, its Dock badge and its banner with the start of the answer.
  The summary is one click away in the session. **Missed** (30 s and no
  answer) is a decline, with "Missed call" in the banner's title.

### Edge cases

- **On a call already:** nothing rings. The same session's update arrives in
  the call as now; another session's is said in a sentence ("Wortel says the
  other session finished too") without switching the call.
- **Several sessions at once:** one ring at a time. The first rings; the
  others wait, and are told in the call it opens.
- **The user is in that session already** (typing in it in the last
  minute, `isActivelyViewing`): no ring; the card offers the call quietly,
  without sound.
- **Repeats:** never rings twice for one request. A block followed by a
  finished turn, each after the ring was missed, is one missed call.
- **Asleep or away from the Mac:** rings unheard, missed, and the banner is
  there when the user is back.

### A phone in the window

A small phone control in the session's row of the sidebar, or beside its
tabs, for the call ⌃⌘T starts now: a call with this session, open (the
glyph filled), ringing (green, pulsing) or missed (a dot until seen). One
control for every state, so the incoming call has somewhere to live in the
window as well as on the card. Debug-only while the call is.

### Hibernation

A call ended but still listening for a wake phrase, so "hey Claude" starts a
new one with no shortcut. What it costs: the microphone stays open, with the
orange light in the menu bar the whole time; Apple's speech recognition runs
on this Mac nonstop (a full transcriber, not a low-power wake word spotter
like Siri's), using CPU and battery; and the audio never leaves the Mac, as
now. The proposal is not to build it yet: sleep covers a short break with
the call kept, and call back covers a long one with the microphone off. If
it is built: opted into each time, a pill on screen saying it is listening,
one click to stop, and an end after 30 minutes.

### Open questions

- Ring on a block (a question or an approval) as well as a finished turn,
  or only when the turn is done?
- Should "call me back" also cover the other sessions ("when they're all
  done")? The call belongs to one session today.
- Decline with "call me again in 10 minutes"?
- Should an armed callback survive Wortel quitting and coming back?
- Is a ring that ignores the Mac's Focus ever right, for a callback the user
  asked for?
- Hibernation at all, given the microphone light?
