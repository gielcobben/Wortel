# Voice call (prototype)

A voice call with a session: you talk, Claude answers out loud, and anything
that needs the code goes to the agent in the session. macOS 26 and later,
behind Session ▸ Start Voice Call (⌃⌘T). Kept to development builds until
the privacy question was settled (2026-12-11); since 2026-12-14 it ships in
betas and releases as it is, with no switch to turn it on: beta testers know
a feature may be unfinished (`../../docs/decisions.md`). Debug keeps only
the developer's tools: Record This Call ("Recording a call", below). The
voice thinks with the user's own agent: Claude Code, Pi or Codex, the
session's own when it is one of them (since 2026-12-14, "The mind runs on
the session's agent", below). Wortel itself sends nothing to a model's
provider; what the user says still goes there, through that agent, under
its login ("Privacy, before it shipped", below). The first
route, the Messages API with a key in the data folder, sent it from Wortel
itself; it was kept as a fallback for a day and taken out (2026-12-11).

## How it fits together

| Part | File | What it does |
| --- | --- | --- |
| Sound | `Wortel/Voice/VoiceAudio.swift` | `AVAudioEngine` with voice processing on the input (echo cancellation), and a player node on the same engine for the voice, so the echo canceller hears what is played. The mixer feeds the speakers in mono at the mic's rate: left to the hardware's layout, voice processing refuses to start on a multichannel device (below). Built again on a change of device ("A change of device") |
| Ears | `Wortel/Voice/VoiceListener.swift` | Speech recognition on the Mac as you talk, a loudness gate for the moment you start or stop, and a turn handed on whole after a pause |
| Recognisers | `Wortel/Voice/VoiceRecogniser.swift` | What the ears ask of a recogniser (`VoiceRecogniser`: prepare for a language, be fed the call's audio, finalize through a time, hand over results as final or guess, text, start and end in the fed audio, forget what came before a point, stop), and Apple's two through `SpeechAnalyzer` (`AppleRecogniser`): `SpeechTranscriber`, as the call has always used it, and `DictationTranscriber` ("Hearing", below). The third, NVIDIA's Nemotron, is in `Wortel/Voice/VoiceNemotron.swift` ("Nemotron, a third recogniser", below), the fourth, NVIDIA's Parakeet, in `VoiceParakeet.swift` ("Parakeet, a fourth recogniser"), their models' download in `VoiceModelDownload.swift`, and the pinned revisions of the three downloaded models, Nemotron's, Parakeet's and Supertonic 3's, with their ready marks and what Settings needs of a recogniser's model (`VoiceDownloadedModel`), in `VoiceModels.swift`. The feed both downloaded recognisers are given the microphone's samples through (`VoiceSampleFeed`) and their keep-up check (`VoiceKeepUp`) are in `VoiceRecogniser.swift` |
| Turn model | `Wortel/Voice/VoiceTurnDetector.swift` | Smart Turn v3.2 in Core ML: hears from the sound whether the user has finished. Watches, and logs what it would have done; holds a turn open only where the words sound unfinished too ("Smart Turn, watching") |
| Voice | `Wortel/Voice/VoiceSpeaker.swift`, `VoiceSpeechEngine.swift` | A speech engine (`VoiceSpeechEngine`: Apple's `AVSpeechSynthesizer`, `AppleSpeechEngine`) making each piece of the reply into buffers, resampled and gathered into 100 ms chunks on the engine's own thread, played through the engine once 200 ms are queued; keeps where each piece starts, to say what was heard when cut off, and what has been spoken so far for the captions ("The speech engine", below) |
| Mind | `Wortel/Voice/VoiceBrain.swift`, `VoiceMind.swift`, `VoiceMindEngine.swift`, `VoiceMindEvents.swift` | The user's own agent, through one adapter per engine (`VoiceMind`): Claude Code (`claude -p`, stream-json in and out with partial messages, `--effort low`), Pi (`pi --mode rpc`, `--thinking low`) or Codex (`codex app-server`, `effort: low`), the agent chosen in Settings when it runs here, else the session's own agent when it is one of them and runs here, else the first of those three that does. The agent's own default model unless Settings, Voice, Model sets one for the agent chosen there. One process for the call, our system prompt, none of the agent's own coding tools, no settings, plugins, skills, context files or project config of the user's (Pi: their packages, extensions and settings, as in their terminal), no saved session, an empty folder of its own (`work`), and an environment built for it (`VoiceMindEnvironment`). Every engine's output is read into one stream of events (`VoiceMindEvent`), so the rest of the call doesn't know which runs. Its tools, answered by the call: `ask_agent` (types into the session and presses Return, as `wortel send --enter`), `check_agent`, `draft_for_agent`, `search_this_call`, `end_call` and `pause_call` |
| Tools for it | `Wortel/Voice/VoiceToolServer.swift` | The tools as an MCP server over HTTP on 127.0.0.1, a random port and a bearer token, for the length of the call |
| Settings | `Wortel/Voice/VoiceSettings.swift`, `Wortel/Voice/VoiceRows.swift` | Settings ▸ Voice and Settings ▸ Speech Models, on macOS 26 and later; Voice in three groups and a row to Speech Models (`macos/docs/architecture/settings.md`). Hearing: the recogniser (speech recognition, dictation, Nemotron or Parakeet, "Hearing", "Nemotron" and "Parakeet", below; with none chosen, the best ready: Nemotron once downloaded, "The voice's download"), Nemotron's or Parakeet's model while it is the one chosen (the same row as Supertonic's), the language (the chosen recogniser's, those on this Mac first; the Mac's unless set), the pause that ends a turn (short, normal or long: 0.7, 1 or 1.5 times `VoiceText.pauseToEndTurn`). Speaking: the engine (Apple or Supertonic 3, "Supertonic 3, a second voice", below; with none chosen, Supertonic once downloaded), Supertonic's model while it is the one chosen and not here (its name, size and licence, then Download, a bar with Cancel, Setting it up; Stopped with the reason, Move to Trash and Try Again), the voice (Apple's for that language, picked from those installed, heard once when picked, the best installed unless set; or Supertonic's one voice for every language, Female 1 to 5 and Male 1 to 5, not heard when picked, as that would load the model), and whether it speaks up when the agent finishes a turn (it always does when the agent needs the user or errs). Thinking: the agent ("Same as the session", Claude Code, Pi or Codex, those that run here) and its model (its own default first), two rows ("The mind runs on the session's agent"). Speech Models: every model a call can download, here or not, for hearing or speaking, its state on a tag (In use, Downloaded, Not downloaded, Downloading, Paused, Setting up, Stopped), its size or how far, and Download, Cancel, Try Again or Move to Trash, with the total on this Mac. Voice's rows are defaults: a session's language is its own once chosen on the card's language pull-down ("Hearing"). Stored in the app's defaults under `VoiceCall*` keys. Interruption has no setting |
| Text rules | `Wortel/Voice/VoiceText.swift` | Pure, tested (`VoiceTextTests`): pieces of a streamed reply, Markdown, dashes, arrows and emoji out, what was heard, the interruption note, backchannels, the wake phrase, Claude Code's last message |
| The call | `Wortel/Voice/VoiceCall.swift` | Ties them together |
| The call's core | `Wortel/Voice/VoiceCallCore.swift` | Pure, tested (`VoiceCallCoreTests`): the call's phase, quiet, reply and what waits on them, as a value with its invariants. Not yet driving the call ("The call's core", below) |
| The card | `Wortel/Voice/VoiceCallCard.swift` | A small card on the popover material in a floating panel of its own, above every app, on every Space and over full-screen apps, never key and never activating Wortel. Words first: the turn being spoken, three lines high, whose words come in as they are spoken or heard; under them one row with the label (the state, or a status in its place), the session, a small meter (a pause glyph while paused, a struck-through mic while muted), and the call's language as a pull-down with the call's menu, then the mic, pause and hang-up buttons |

## Privacy, before it shipped (2026-12-14)

A read-only audit of the call before its first beta, and what changed for
it. The public account is the voice call section of `web/src/content/legal/privacy.md`
(drafted on the branch, not published until the owner approves its words).

- **What leaves the Mac, and how.** Speech is recognised on the Mac (Apple's
  `SpeechAnalyzer`, or a downloaded Nemotron or Parakeet). What the user
  says, and what the call reads of the session (the agent's messages, the
  session's name and folder), goes to the mind, the user's own Claude
  Code, Pi or Codex, which sends it under their login (since 2026-12-14;
  until then always `claude -p`). Wortel sends none of it,
  and no `TelemetryEvent` is about a call (no case of it takes a `String`,
  and none was added for the call). Scorecards, the log and Debug's
  recordings stay on the Mac.
- **The mind keeps the user's routing** (`VoiceMindEnvironment`). What
  follows is Claude Code's; Pi's and Codex's are in "The mind runs on the
  session's agent". It used
  to lose every `ANTHROPIC_` and `CLAUDE_CODE_` variable, so a Bedrock,
  Vertex or proxy user's words went to Anthropic's consumer service, and
  `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` was dropped. Now routing,
  credentials and opt-outs pass, each over the one before: Wortel's own
  environment (launchd's), the environment of the agent running in the
  session, its job's root process alone and nothing when that can't be
  read, from the kernel (`ProcessTable.environment(of:)`,
  `KERN_PROCARGS2`: a `.zshrc` export, the usual Bedrock setup, is there;
  its opt-outs always, the rest only when it names a route, Bedrock,
  Vertex, Foundry or `ANTHROPIC_BASE_URL`, so a bare `ANTHROPIC_API_KEY`
  exported for Pi never bills the call, `VoiceMindEnvironment.agentRouting`;
  and, when that agent is Claude Code itself, its `CLAUDE_CONFIG_DIR`, so
  the call is on the session's login and not the one in `~/.claude`:
  `withClaudeFolder`, 2026-12-30, a mind kept from another folder not
  carried on),
  then the `env` blocks of Claude Code's user and managed settings, read
  for those names alone, as `--setting-sources ""` keeps the mind from
  loading them. Never a project's `.claude/settings.json` or
  `settings.local.json`: a cloned repository could point the user's words
  and credentials at its own server there, with none of Claude Code's
  folder-trust prompt (a security review the same day; the first version
  read them). What ties the mind to a session is still dropped. Not
  covered: a `.zshrc` export when no agent runs in the session (nothing to
  read it from), routing a person put in a project's settings, and
  whatever else of the managed settings than `env` Claude Code would apply.
- **No typing into a prompt.** `ask_agent` and `draft_for_agent` type
  nothing while the agent waits on the user, judged by the program's own
  state (its OSC 7501 block, how its last turn ended), not the sidebar's
  dot, which showing the session clears. Asked before the wait for the
  terminal, before the text and again before Return, 0.2 s later. Each
  asking first checks that the agent still has the terminal
  (`ProcessTable.agentHasTerminal`): it can quit while the message waits for
  the user to stop talking, and the shell takes a paste too, so until the
  review of 2026-12-30 the text landed at its prompt. An agent stopped with
  ^Z keeps its marker and its report, so the terminal is asked, not only
  the marker. An agent
  that can report and isn't (an old version, a reporter's first seconds,
  one started before Wortel) gets nothing. One with no reporting at all
  gets the text and never Return, which is the guard: a prompt answers on
  Return or on a key the text can't hold. It goes only as a bracketed
  paste (`?2004` on, as Wortel last saw it), so it arrives as a paste and
  not as keystrokes; that is no sign no prompt is up, since terminal
  interfaces (Ink, crossterm) keep `?2004` on through approval dialogs.
  The voice tells the user it waits for their Return, and types nothing
  more there until the user has typed in that terminal, a Return or an
  edit (`VoiceText.typing`, `SessionManager.typing`,
  `VoiceText.typesOntoUnsent`). What is typed is one line with no control
  character or escape sequence in it (`VoiceText.typeable`), so a newline
  in it can't press Return.
- **No Hugging Face token** goes with a model download: Wortel's process
  forgets `HF_TOKEN` and its two other names at launch, which FluidAudio's
  `HFClient` would send as a Bearer header, and hands them back to every
  new shell (`HuggingFaceToken`, merged as `ClaudeRenderer.forNewShell`
  is), so a shell has what it inherited, one set with `launchctl setenv`
  included. Unsetting only around a download was not taken: shells
  started meanwhile take this process's environment, and FluidAudio has no
  other way to be given no token.
- **Recordings** (Debug's Record This Call) are swept at launch as well as
  at a call's start, and a ring's failure is logged as private.

## Muted and paused (2026-12-13)

The call's quiet is two controls, each its own switch, and asleep is gone
(the owner's plan of 2026-12-13; the root `docs/decisions.md`). Where a later
section says asleep, the moon, sleep, muted for a reply or "I'm here", it
describes the call before this.

**Muted is the microphone's alone.** The card's mic button mutes and
unmutes, and nothing else unmutes: not "Hey Claude", not the end of a
reply. The voice talks on: a reply under way plays to its end, a new one
may start, and what the session reports is told aloud as it comes (the
room is not waited on: it isn't heard). The room is ignored: no sound
ducks or holds the voice, no words stop it, no turn reaches the mind, no
speculation starts. Words in hand at the press are still answered: the
turn ends at the press (`listener.endTurnNow`), goes to the mind with
`VoiceText.mutedTurnNote`, and nothing said after the press joins it
(`VoiceText.pastMute`, the core's `mutedTurn` and `keptTurn(late:)`).
What is left of "muted for a reply" is that kept turn only: once its
reply is over (or it is not one to answer, or never handed on), the call
simply stays muted; nothing is owed and nothing goes quiet. A mind error
or the watchdog during it is said aloud, as unmuted. The card says
"Muted. You still hear Claude" for as long as the call is muted, whatever
the voice is doing (a new state takes the call's status away, so the label
falls back to it, ahead of "Recording this call"); the mic lit and struck
through, and in place of the meter. ⌃⌘M (Session ▸ Mute) is the mic.

**Paused stops the voice at once, and holds the reply.** The card's pause
button (play while paused), ⌃⌘P (Session ▸ Pause) and the menu bar pause and
resume (`VoiceText.toggleStep`); the mind's `pause_call` tool pauses once its reply
has been spoken. The speaker suspends (`VoiceSpeaker.suspend`): its engines
cancelled, the sentence it was in and everything after kept, what was
heard so far kept for a later stop. The mind is not interrupted and writes
on; its text and its end are held too, and an acting tool of the held
reply waits for the resume (the speaker is undecided while suspended). No
watchdog runs while paused. A line of the call's own (an error, a tone) is
dropped, as is a speculation and the turn in hand. The microphone hears
only the wake phrase (`VoiceText.afterWake`, its echo rule against the
pause line, `wakeIsThePauseLine`): a turn without it is nobody's, and the
card hints how to resume. News while paused waits (`newsWaiting` on the
card's model) and is told on the resume, after the held reply.

**The wake phrase follows the session's agent** (decided 2026-12-13). In a
Pi session "Hey Pi" also resumes a paused call, in a Codex session "Hey
Codex"; "Hey Claude" works in every session, as the voice is Claude. The
agent's name counts only after a greeting, never alone, and only in its
own session (`VoiceText.afterWake`'s `agent`, `wakeAgentSpellings`): "pie"
or "codex" said in another session is no wake. The card's label and hint,
the title bar's tooltip and what the mind is told name the agent's phrase
(`VoiceText.wakeCall`, `wakeSaid`), read from the session's agent, running
or asleep, each time (`VoiceCall.wakeAgent`), so a card that outlives Pi
says "Hey Claude". The recognition hints are unchanged: "Pi" was not in
the measurement, and could turn "okay bye" into "okay Pi". The spellings were measured, not guessed: generated speech
(`say`, six English and two Dutch voices, "hey/hi/okay Pi", "hey/hi/okay
Codex", the Dutch "hé/hoi/oké", and in a sentence) through Apple's speech
and dictation, Nemotron and Parakeet (`scripts/replay-voice-turns.sh
--results`). Pi came back "pie", "pi", "p", "pai"; Codex "codex",
"kodex", "kodak", "codix", "codecs", "dex"; "hi" now and then as "high",
and the greeting and the name as one word ("Okepi", "Heekodex"), all
accepted, after a one-word greeting only (not "hey there" or "excuse
me"). People's names it also came back as ("Piet", "Pete", "Kobe", one
voice each) are left out: "hoi Piet" in the room is no wake. So, known
and deliberate, "okay pie chart" wakes a Pi session. Near-misses
("okay bye", "hey, by the way", "happy", "pie chart", "pay", "code",
"codecs are fine", "the codex") were run too, and what they came back as
decided what is left out: "bye", "by" and "buddy" (dictation wrote "okay
Pi" as "OK bye"), "b" ("hey, B" for "hey, by the way"), "pay" ("okay.
pay."), "pa" (Dutch for dad), "code" and "co", and two-word spellings
("code X", "called X"). Generated voices are not people: a real call that
misses is the next measurement.

In an OpenCode session (2026-12-14) "Hey OpenCode" resumes it too, its
name written as one word or two ("opencode", "open code", matched word for
word), after a one-word greeting as the others. Not measured: a spelling
a recogniser makes of it ("open coat", say) wakes nothing until it is, and
"Hey Claude" still does. "Open the code" and "hey there open code" don't.

Resumed by a press, or by "Hey Claude" alone, the held reply plays on from
the start of the sentence it was cut in (`VoiceSpeaker.unsuspend`), then
the rest, what the mind wrote while paused included. With nothing held,
the resume plays the ready tone ("Two tones"), not "I'm here". "Hey
Claude" with more words is a turn of its own, which wins: the held reply
is dropped, the mind told where it was cut as when talked over, and the
words go with `VoiceText.resumedNote`.

Both at once: the card says "Paused and muted" (`VoiceText.quietLook`,
`quietStatus`), "Hey Claude" isn't heard (muted), and only play or ⌃⌘P
resumes, the call still muted after.

**The card while paused, and the controls (phase B, 2026-12-13).** The card
stays out paused, where it was and at its size, and no longer shrinks into the titlebar's phone. Its words, glyph and label step back to 72%
as before (`CardDim`); its buttons don't: the red pill dimmed with the rest
read as one that couldn't be pressed, and it, play, the mic and the
language all work paused (review of 2026-12-13). Nor do its glass and
edge (2026-12-16): the material at 72% let what is behind the card show
through unblurred, and on a busy background the paused card looked
see-through. Its label is "Paused. “Hey Claude”
resumes" (the hint of how to resume that fits beside the buttons at 420;
talked to without the phrase it says "Say “Hey Claude” or press play" for
4 s), pause is play, and with news waiting (`newsWaiting`) play has a still
6pt mint dot on its corner, a ring cut out of the symbol around it as a
titlebar glyph's dot has (`GlyphBadge`); the tooltip and VoiceOver's value
say "The session has news". The mic's and play's tooltips are their
VoiceOver label and key: "Mute (⌃⌘M)", "Resume (⌃⌘P)". The Session menu has
Mute (⌃⌘M) and Pause (⌃⌘P) beside Start Voice Call (⌃⌘T), Unmute and
Resume while they would undo, greyed outside a call (ringing, starting or
over), and Hide Call / Show Call with no key.

**The titlebar's phone hides the card.** During a call a click on it (or
Hide Call) shrinks the card into it with the animation asleep had, and a
second click (Show Call, or the menu bar's Show Voice Call) grows it back
out; the call goes on either way (`VoiceCallCard.hidden`, `toggleHidden`).
It paused and resumed the call until now. The phone keeps its look, filled
with a green dot, or the struck-through mic or pause with an orange dot, so
a call with its card hidden still reads as one going on; only its tooltip
changes ("Click to show the call"). It can be hidden only while the
button can be seen (`VoiceCallCard.canHide`), and a card the owner hid
stays hidden, Wortel behind or not (`VoiceText.cardPlace`; the owner,
2026-12-13): hiding is their choice, the Mac's own mic indicator still
shows the mic is live, and the phone shows the card again. Asleep, the
card the app had put away came back out whenever the button couldn't be
seen. It comes out by itself, and stays out, only when the call needs the
owner (`VoiceCallCard.comeOut`): the call failing, a call waiting, hearing stopped, an error from the mind, and a pause the mind
asked for (`pause_call`), so "Paused" and play are there to press. Not
for a mute or a pause of the owner's, nor for a call ending without a
failure, whose card closes where it is (out of the button first, it
flashed there, over other apps too). While the card can't be hidden (a
call waiting, hearing stopped), a click on the phone brings it to the
front, and the tooltip says "Click to show the call". Ringing, the phone still answers,
and with a missed call it still calls back.

**During a call-back's goodbye.** A pause hangs up at once, the call-back
kept armed (`VoiceText.pressHangsUpForCallBack`); a mute lets the goodbye
play out, and the call hangs up at its end, the call-back kept, words in
hand dropped. Talked over first, then paused: hung up, the call-back kept.

The rules are the core's (`VoiceCallCore`: the phase `paused`, the fields
`muted` and `mutedTurn`, its invariants and random run), done by
`VoiceCall.mute`, `unmute`, `pause` and `resume` ("The core decides the
quiet", below).

Claude Code's results come in through `SessionManager.raiseReported`, the one
funnel for what an agent reports, and are told as their gist when nobody is
talking. For Claude Code, the whole last message is read from its transcript
(`VoiceText.lastClaudeMessage`), cut to 6,000 characters.

## Phase 1, what it does and doesn't

- A turn ends on a pause: the loudness gate closes after a quarter second
  of quiet (`VoiceText.Gate`), and the turn ends 0.7 s after that, or
  1.5 s when it stops mid-sentence ("so I want to", "and um,"), times the
  Settings pause (`VoiceText.pauseToEndTurn`): about 0.95 s after you stop
  (1.75 s after "and", "so" or a comma), and as soon as speech recognition
  has caught up (below). Until 2026-12-11 the gate counted buffers, written
  for 21 ms ones, and the microphone hands over 100 ms: it closed after
  1.2 s and a turn ended 1.9 s after you stopped (2.7 s after "and"). That
  extra second was a bug that happened to be forgiving: a pause in the
  middle of a thought now ends the turn sooner, and more turns will be cut
  short until a model hears whether a sentence is finished (Smart Turn, the
  plan's step 6, which only watches so far, and holds a turn whose words
  sound unfinished: "Smart Turn, watching"). The
  Settings pause (0.7, 1 or 1.5 times) is the way to lengthen it. Each reply's timing line (below) says what it really was.
- **The loudness gate counts time** (2026-12-11). The microphone's tap
  measures each buffer in windows of about 20 ms (`VoiceAudio`,
  `VoiceText.Gate.windows`: five in a 100 ms buffer, one in a 21 ms one)
  and the gate steps once a window, whatever length the device hands over.
  Loud is above -42 dBFS, -32 while the voice plays, each window judged on
  its own, not a running mean (a mean would smear a click over its length
  and close every turn later by it). A window's loudness is the quieter of
  its two 10 ms halves (`VoiceText.Gate.level(of:)`): a voice fills both,
  a key click seldom does. Each window keeps its loudness and is judged
  against the stricter of its own moment's threshold and the current one,
  so sound just before the voice starts doesn't count towards opening over
  it. It opens once the last 0.16 s holds 0.1 s of loud windows, 0.08 s of
  them unbroken (a vowel's core); over the voice the same within 0.24 s,
  where the raised threshold is the cautious side. It closes on 0.25 s of
  quiet windows in a row: the closure of a stop or the dip between
  syllables is far shorter. A window half sound and half quiet is quiet,
  so the quiet can begin up to 10 ms before the sound ends. At first it
  opened on an unbroken run (0.1 s, over the voice 0.2 s), and one window
  the other way started it again: against words shaped as words
  (`VoiceTextTests`: onset, closure, vowel, decay), over the voice it
  opened for "no" and "wait" at -22 dBFS only and for "stop" only with
  100 ms buffers, so a spoken "stop" waited for its words to be
  recognised. The next rule (0.1 s within 0.16 s, 0.06 s unbroken, whole
  windows judged by their RMS; over the voice 0.12 s within 0.24 s) was
  opened by fast typing as a microphone hears it (key-down and key-up
  clicks, rolled keys 20 to 60 ms apart, bursts of 3 to 5 keys at 6 to 10
  a second, -20 to -30 dBFS): in about two runs of three at -20 dBFS, in
  silence and over the voice, as a click made its whole window loud. With
  the halves and the 0.08 s core, 2 of 7,200 four-second runs opened it,
  both in silence with 21 ms windows; a longer core alone (0.1 s) still
  let about one run in five through. When it
  opens after the word begins (100 ms, 21 ms and 10 ms buffers):

  | Word | -22 dBFS, quiet | -28, quiet | -22, over the voice | -28, over the voice |
  | --- | --- | --- | --- | --- |
  | stop | 0.10 to 0.27 s | 0.27 to 0.28 | 0.27 to 0.29 | 0.30 to 0.31 |
  | no | 0.10 | 0.10 to 0.12 | 0.10 to 0.12 | 0.16 to 0.18 |
  | wait | 0.10 | 0.10 to 0.12 | 0.10 to 0.12 | 0.16 |
  | okay | 0.10 | 0.10 to 0.12 | 0.10 to 0.12 | 0.22 to 0.24 |
  | hey | 0.10 to 0.12 | 0.10 to 0.12 | 0.16 | 0.16 to 0.18 |
  | um | 0.10 | 0.10 to 0.12 | 0.10 to 0.12 | 0.13 to 0.14 |

  Against the rule before: over the voice the same or up to 0.02 s
  sooner (0.1 s of loud time, not 0.12); in silence up to a window later
  with 21 ms buffers, and "stop" at -22 dBFS waits for its vowel there
  (its "s" falls a window short). At -34 dBFS in silence all open 0.1 to
  0.29 s in; over the voice nothing at -34, under the threshold. A cough
  opens it 0.1 s in; a 15 ms click, clicks every 80 to 125 ms, and the
  voice's echo hovering at -36 to -33 dBFS never do. An opening with no
  words gets a line of its own (below). The gate still hears the audio a
  buffer at a time, so a close is noticed 0.25 to 0.35 s after the sound
  stopped. All first values, to be set from recorded turns; synthetic
  envelopes and synthetic typing, not voices or keyboards, and not yet
  tried in a call.
- **A turn waits for recognition to catch up** (2026-12-11). Speech
  recognition hands its words over in bursts about a second apart (the
  first call's `echo-result` lines), and with the gate closing in a quarter
  second the pause can run out before a turn's last words have come. When
  it does, the turn isn't handed on until the analyzer has been asked to
  finalize through the gate's close (`SpeechAnalyzer.finalize(through:)`,
  which returns once that audio has been analysed and its final results
  published) and its results have had `VoiceText.finalizeGrace` (0.1 s) to
  reach the results loop, or a final has come that leaves no stretch open;
  always that grace, even with no stretch open when it returns, as the
  finalize can publish a final for a stretch that had no guess (a lone
  "Yes."). Not for Nemotron or Parakeet, whose finals are handed on before its
  finalize returns (`VoiceRecogniser.finalsBeforeReturn`): its turns are
  caught up at the return (they waited the grace too until the review of
  2026-12-12, "Nemotron", below). At most `VoiceText.recognitionLag` (1 s): a stuck recogniser
  costs a turn no more than the slow gate always did, and the turn then
  ends with what it has. One finalize at a time: a turn ending while one
  is still out waits for it, at most as long, and asks for its own when
  it returns (it used not to wait at all, so one finalize that never
  returned would have ended the waiting for every turn after it). One
  older than `recognitionLag` when a turn needs its own, or one a turn
  waited behind to its limit, is taken as lost: said once in the log, its
  return ignored if it ever comes, and the turn asks for its own, so a
  finalize that never returns costs one turn the limit, not every turn
  after it. Never at the gate's close
  itself, which comes in every quarter-second gap between phrases and
  would cut a sentence into separately recognised pieces. A close with no
  words yet (a cough, or a short answer whose words come after its own
  close) runs the same pause and wait; with no words by then, nothing is
  handed on.
- **Words after the close** (`VoiceText.pauseAfterWords`). A result that
  adds no words re-times the pause from the close, against the words as
  they now stand (a late "and" gets the longer pause). A final says where
  its words end: before the close, it re-times; after, it starts the pause
  again. A guess carries only where its stretch began, before the close
  for every guess after one, so it can't say; its new words re-time only
  within `VoiceText.lateWordsBound` (0.5 s of audio) after the close and
  before recognition has caught up with it, and otherwise start the pause
  again. Every guess re-timed at first (the same day), so someone trailing
  off under the threshold had the turn ended while still talking; never
  cutting someone off comes first. The cost: the close is itself 0.25 s
  after the last sound, so a guess bringing words more than about 0.75 s
  after the last word restarts the pause, and the turn ends later by the
  time from the close to that guess, half a second at least and with
  guesses about a second apart often a second or more. After a restart the
  close stays where it was: a result that only revises words re-times, and
  only new words restart it again (at first every result after a restart
  restarted it, and the turn didn't wait for recognition); the turn's end
  waits for recognition as far as the audio fed when the words that
  restarted it came. Words with no close at all
  (a voice too quiet for the gate) start the pause again, as they always
  did, without waiting for recognition.
- **The turn's words, stretch by stretch** (`VoiceText.Heard`). A stretch
  also ends without a final of its own (allowed for a guess a finalize left
  unchanged) when a guess with a later start comes, or a result at or
  after where it was finalized (the finalize's time, or the audio fed when
  its turn was handed on), or a guess back at its own start whose words
  don't go on from its words (`VoiceText.continuation`: the last of them
  isn't in it and it begins with another word): its guess is then its
  words, and a final for it that still comes replaces them, never adds
  them twice, or takes them away when it has no words. A new stretch
  whose first result is a final ("yes", with no guess before it) is kept
  whole after a hand-on, and doesn't lose the open guess inside a turn.
  The documentation says the next guess after a finalize starts after its
  time; whether it does, or at the stretch's start repeating its words,
  or there with only the new ones, is not known, and all three are tested
  in a turn and after a hand-on (with only the new ones, a turn had them
  replace the old words and then doubled, and after a hand-on the user's
  first words were dropped by the count of the old ones). New words that
  begin with the stretch's first word ("the tests", then "the build") look
  like a revision: that guess is held until its final says, by its own
  time, so a word is shown late rather than lost or doubled; a one-word
  stretch is held the same way. A finalize asked for with nothing open is
  let go once a stretch opens, and one asked for after the open stretch
  began is let go at once: no stretch is ended at or before its own start.
- **Late words join the turn they belong to.** A final that brings words
  ending before the turn handed on ended, within `recognitionLag` of the
  hand-on, or later while the finalize that turn was handed on with is
  still out (up to `VoiceText.finalizeLost`, 3 s, and not taken as lost)
  or returned less than `finalizeGrace` ago, makes that turn the start of
  the next (`VoiceListener.lateMayJoin`; measured from the hand-on alone,
  the window was shortest when recognition was slowest): with nothing new in it,
  it is handed on again at once, whole (`TurnEnd.late`). While the reply is
  still being thought of, that takes it back and sends the whole sentence,
  with the note that the user spoke before hearing it, so the mind isn't
  left with the last word alone (`thinking: late words of the turn` in
  the log; the reply's line says `kind=late`). A reply already playing is
  stopped by it as by any turn over the voice. The card shows the turn
  again as a line of its own. Not tried in a call: the timing lines
  (below) count it.
- Talking over the voice ducks it once the gate opens (0.1 s of sound
  within 0.24 s over -32 dBFS, 0.08 s of it unbroken; until 2026-12-11
  0.2 s unbroken, and 0.4 s before that): a fifth as loud
  (`VoiceText.duckedVolume`, -14 dB), playing on (`VoiceSpeaker.duck`,
  2026-12-11; it used to pause at once). If the gate is still open half a
  second later (`VoiceText.duckBeforePause`) it is someone talking, not a
  cough, and the voice pauses too, faded to silence first. Words that take
  a turn stop it, ducked or paused; while the sound goes on, and for a
  second after it (`VoiceText.recognitionLag`,
  `VoiceListener.wordsMayStillCome`), it stays down (up to 4 s) waiting for
  them, and only quiet with nothing said, or a backchannel ("mm-hm",
  "yeah"), brings it back up. **Once it has given way, only a final
  stops it** (2026-12-14): a guess of words that take a turn pauses it
  (if it was only ducked) and keeps it paused (`barge-in: words over the
  voice, a guess: paused|kept paused until their final`); their final
  stops it, and the mind is told what was heard, while a final with no
  words, or echo, or a backchannel brings it back up from where it
  paused. On 2026-12-13, on the Mac's speakers, a one-word guess stopped a
  reply twice and its final then had no words (a ducked guess kept, then
  one kept by the tail test; the echo level and the code were the same
  as before, so a lone guess could always do this). A turn that ends
  while its words are still such a guess, as both did (not a nod or a
  cough), asks recognition for
  its final first (`VoiceListener.waitsForFinal`: `turn: its words still
  a guess over the voice, waiting for their final`, at most
  `VoiceText.recognitionLag`, 1 s, once a turn; Nemotron's asked-for
  finals come back in about 0.1 s), and ends on the final, or on the
  guess at the limit, which stops it as before. Words that stand as a
  guess for 4 s from the first (`VoiceText.guessWaitsForFinal`, the same
  as a sound's limit) stop it anyway (`barge-in: words that stood as a
  guess for T, voice stopped`): someone talking on. Of that day's 42
  stops over the voice, 20 had their final within 2.8 s of the guess and
  23 saw none before their turn ended, which now asks for it. A stop word
  is no faster than other words here: the voice is already silent. The
  core keeps it as the reply's `guessSince` beside `givingWay`, judged at
  `confirm`; muted, nothing of this runs (a muted call never ducks), and
  no speculation starts meanwhile, as before (none starts while the voice
  is in a reply). The mind hears nothing until the stop. Pinned by `VoiceCallCoreTests`
  (`testAGuessOverAVoiceThatGaveWayWaitsForItsFinal`) and the random
  sequences, which send guesses and must reach each end (2026-12-14, 100,000
  sequences: a final stopped it 212 times, a guess that stood 63, played
  on 108); not tried in a call, and not replayed: the replay runs the ears
  alone, in real time. A cough costs a dip, about 1.35 s from the
  gate opening for a cough that holds it open 0.35 s. The check looks again
  when words can no longer come (the second after the gate's close), or
  every 0.3 s while it is open (`VoiceText.nextBargeInLook`); it used to
  look first at a fixed 0.8 s and then every 0.3 s, set before
  recognition's lag was measured, which kept the voice down up to 0.3 s
  longer than needed. The slow gate used to stay open 1.2 s after the
  sound, which gave the words that second by accident. Words over the
  voice stop it even when the pause has come and gone. A session update
  waits out the same second, and is tried again
  when it is over (`VoiceCall.deliverUpdates`; until 2026-12-11 nothing
  tried again, so an update held back by a cough waited for the next
  turn). One held for a turn in hand is tried again whenever that turn
  ends with no reply (echo, fillers, no words; 2026-12-13: only a reply
  or the next turn told it before), and one that came while the call was
  starting is told once it listens (unless the call is a call-back: its
  opening tells it, with the call-back's framing, in one message).
  Unmuted while the turn kept at a mute ended, an update held meanwhile
  goes once it has. Muted for a reply, an update is held
  as in any mute: told then, its reply would take the place of the one
  the mute waits for. What was heard is the words that had played (the synthesizer's
  word markers, below), less every stretch it played ducked or paused
  in this reply, as the user was talking over those: a cough's dip and the
  words after it are joined with an ellipsis. Until 2026-12-11 only the
  first stretch was kept out, and a resume forgot it, so a stop after a
  cough counted the ducked words as heard.
- **Ducked, what each reader sees** (2026-12-11). `playedFrames` goes on
  with the sound, and so does `recentlySaid`: the ducked voice still
  reaches the microphone, and its echo must still be dropped. `spokenSoFar`
  goes on too, so the card's words keep up with what plays; its meter
  shows the voice as it comes out (`VoiceAudio.voiceLevelHeard`), a fifth.
  `isAudible` stays true: the gate keeps its raised threshold and opening
  time, `quietAt` isn't set, the `echo-result` lines say `voice=on`, and a
  recording marks no `voice quiet`. The echo rule changes for words whose
  audio begins with or after the loud run that ducked it
  (`VoiceListener.noteDuck`, `VoiceText.echoVerdict`): they are echo only
  as a run of what the voice said since the duck (from half a second
  before it, `duckLookBack`), in order, three words in four matching
  (`isRunEcho`); the `echo-result` line says `keptDucked` or
  `droppedDucked`, and `duckRun=` where that run began. Under the any-word
  test, "the build" over "...unit tests or the whole build?" was the
  voice's, and the voice came back up over the answer. The voice's own echo
  at a fifth is still dropped: it is the words playing then, in order. The
  tail test would not drop it: the voice plays on, so by the time its
  echo's words come, up to a second late, its tail has moved past them.
  Words that begin before the run were spoken over the voice at full
  volume, and with no start known, the any-word test holds, as before.
  Where words begin is the turn's earliest result, or the latest result
  once it is a stretch's final (its words' own time): a guess starts where
  recognition's stretch began, often before the run, and judged by that
  alone "the build" still got the any-word test and was dropped, and a
  real "stop" with it (review, 2026-12-12). So a guess only the any-word
  test would drop is `undecidedDucked`: neither dropped nor a turn, not
  shown, and the voice stays ducked (pausing at 0.5 s if the sound goes
  on, as always) until its final decides, by the final's own start, with
  the run rule. `confirmBargeIn` keeps looking while it is undecided, up
  to its 4 s; the turn's end, which waits for recognition to catch up,
  judges what it has as final. Until that review the run rule's drop
  counted for nothing (`VoiceListener.isEcho` returned only the any-word
  and tail drops), so the ducked voice's own echo stopped it. Words added
  to undecided ones in the same stretch are judged on their own as well
  (`VoiceText.addedAfterUndecided`): if they take the turn and aren't a
  run of what the voice said since, they are the user's and the held
  words are left out of what is shown and sent (`keptAdded`,
  `VoiceListener.withoutEcho`). Judged whole, "whole build" held and then
  "stop" read "whole build stop", two words in three the voice's, and
  the stop was dropped with the echo (second review, 2026-12-12). An
  echo growing word by word adds the voice's words, and stays echo.
  Pinned by tests with guess-then-final sequences; not tried in a call.
  Counting ducked as quiet was the other way, and was not taken: the
  gate's threshold would fall to -42 dBFS under a voice still playing, and
  the tail test would let its echo through. `isUndecided` is true, as for a pause: acting
  tools and a hang-up wait for the judgement, and the reply doesn't finish
  while ducked even when its audio has all played, so a goodbye's hang-up
  isn't carried out over a "wait". Words that finished playing while it
  was ducked or paused are over only when it comes back up
  (`VoiceSpeaker.resume` moves their times), so a send they announced gets
  its whole cancel window after the voice is back; before, it went ahead
  at the resume. `stop` doesn't count what played ducked or paused as
  heard; `recentlySaid` keeps all that played. Paused,
  it is silent from the start of the fade and not audible; `playedFrames`
  is held at the pause. The card's state stays Speaking throughout, as it
  did while paused.
- **Paused, its echo is still a run** (2026-12-15). Paused by the sound
  that ducked it, the voice keeps the run rule: `saidSinceDuck` is what
  played from `duckLookBack` before the duck to the pause (plus the 0.3 s
  `playedSoFar` reaches ahead), and words that began with or after the
  run are echo only as a run of it. A guess that is a run is
  `undecidedDucked` until its final, which drops it (`droppedDucked`); a
  guess that isn't is kept, as ducked. An opening since the voice went
  quiet still comes first (`skippedTail`), and words that began before the
  run get the any-word test. The `echo:` line says `test=paused`. Until
  then a paused voice got the tail test, and in the owner's call of
  2026-12-15 that let the voice's own words through as the user's: its
  reply's first words opened the gate with their echo, the voice ducked
  0.3 s into the reply and paused 0.5 s later (`barge-in: the sound went
  on, paused the voice 513 ms after the gate opened`), the words came
  after the pause ("You're right. I said the", every `echo-result` line
  `voice=off rule=kept`, `turnStart` 0.05 s after `duckRun`), and what
  the voice had said ran past them, so they weren't its tail; they
  stopped the reply (`interrupted: 6 characters heard`) and went to the
  mind as a turn. The log has the same shape at the first sounded reply
  of the first call of 2026-12-15 (6 characters) and of 2026-12-14 (4
  characters), and in another of 2026-12-14 the ducked rule dropped the
  same kind of echo while the voice still played: the first reply of a
  call, while the echo canceller of the call's new engine hasn't settled,
  is where the voice's echo is loud enough to open the gate (the stopped
  turn peaked at -17 dBFS). That part isn't changed; the echo test is the
  net under it. Pinned by `testPausedAfterADuckItsEchoIsARunOfWhatItSaidSince`;
  not tried in a call.
- **A turn the gate never heard, over the reply, is judged as words
  over the voice are** (2026-12-16). A turn that ends while the voice is
  in its reply (a tool's gap included) and whose sound never opened the
  gate (`TurnEnd.openedGate`) is dropped as the voice's echo when its
  words couldn't have stopped the voice as they came
  (`VoiceText.ungatedTurnIsEcho`: `ungatedStop` says short, shared or a
  fragment). A backchannel is still kept as a nod. Logged as `echo: a turn
  over the reply that never opened the gate, dropped (short, N words)`.
  In the owner's call on a Studio Display at 13:39 the voice's echo,
  misheard as two words it hadn't said, came with the gate shut
  (median -45, peak -29 dBFS): the any-word test dropped the first
  guesses, the voice carried on (`barge-in: words with the gate shut,
  voice carries on (short)`), and 1.4 s later the turn ended on a guess
  (`the turn's sound never opened the gate`), stopped the reply
  (`interrupted: 62 characters heard`) and refused the `ask_agent` it
  waited to run. Its final came 2.3 s after and was the voice's own
  words (`droppedAny`), too late. The same shape stopped a reply on the
  Mac's own microphone at 13:25 that day. The cost: a real "go ahead"
  under the gate over the voice, under -32 dBFS, is dropped, as it
  already couldn't stop the voice. Pinned by
  `testATurnThatNeverOpenedTheGateOverTheReplyIsEchoUnlessItWouldStopTheVoice`;
  not tried in a call.
  A turn whose words began while the voice could be heard counts as over
  the reply even when it ends after the reply did
  (`TurnEnd.beganOverVoice`, `VoiceText.turnBeganOverVoice`: where the
  turn's words began before where the voice last went quiet in the fed
  audio). Where they began is the turn's `turnStart`: the earliest start
  of its results. An Apple guess starts where its stretch did, so a
  stretch begun on echo makes a quiet "go ahead" just after a reply count
  as begun over it, and the ungated rule drops it (review of a866ebcf,
  2026-12-16). Kept as it is, on purpose. Two fixes were built and taken
  out the same day, before release: judging by the turn's first final
  changed nothing for SpeechTranscriber (its final starts where its
  guesses do) and let a later stretch's final hide an earlier one's start;
  flooring the start where earlier words were dropped moved the reply's
  tail echo, dropped about a second after the voice went quiet, past that
  point, so it went to the mind as the user's turn. Echo taken for the
  user is the worse failure: a dropped "go ahead" is said again. A fix
  needs the words' own times from a real call first.
  `recentlySaid` keeps a finished reply's words for 3 s, so `said` still
  holds them. Logged as `echo: a turn begun over the reply that never
  opened the gate, ended after it, dropped (short, N words)`. In the
  owner's next call on the Studio Display (14:00, Nemotron, Supertonic)
  two turns of the echo, the gate shut all through (peaks -36 and -40
  dBFS, the user's level -15 to -17), began at 254.59 s and 383.63 s,
  the voice went quiet at 260.17 s and 385.21 s, and each turn ended
  1.2 s after its reply was over (`the turn's sound never opened the
  gate`, no `echo:` line): neither `isInReply` nor `isGivingWay` held, so
  they went to the mind as the user's. The voice answered the first
  (14:05:17); the mind answered the second with silence (14:07:22), and
  the user's next words took that back. The log has no words, so
  whether `ungatedStop` would have called them short, shared or a
  fragment isn't shown. The cost: a quiet turn
  of the user's under the gate (with the voice quiet it opens near
  -42 dBFS) whose words began before the voice went quiet and that
  `ungatedStop` doesn't call a stop is dropped. Pinned by
  `testATurnBegunOverTheVoiceCountsAsOverTheReplyAfterItEnds`; not tried
  in a call.
- **Words far under the user's level, with the gate shut over the reply,
  are its echo** (2026-12-16). Words or a turn are taken for the voice's
  echo, whatever their words, when their sound never opened the gate,
  they came while the voice played a reply or began over it (the same
  condition as the turn rule above), the user's level is known (after
  its three turns), their loudest 20 ms window, judged as faint words
  are (`Levels.around` from `UserLevel.wordsSlack` before them to
  `wordsSlackAfter` after), is `UserLevel.margin` (17 dB) or more under
  it, and they don't ask the voice to stop (`asksToStop`)
  (`VoiceText.quietEchoUnderTheUser`). At a turn's end
  (`VoiceCall.turnEnded`, `TurnEnd.wordsPeak` from
  `VoiceListener.turnWordsPeak`) such a turn is dropped as echo: it
  can't take the turn or cut the reply, and it counts in the scorecard's
  `echoDrops` as any echo turn. A backchannel ("yeah") is left to the nod
  rule, as the text rule leaves it (`takesTurn`). Live, with the gate shut
  (`VoiceCall.wordsArrived`), words `ungatedStop` would have let stop the
  voice don't. Logged as `echo: a turn far under the user's level with
  the gate shut, dropped (peak -39, user -15, N words)`, and `echo: words
  far under the user's level with the gate shut, voice carries on (peak,
  user, N words)` once a reply. Measured: in the owner's call on the
  Studio Display at 14:00 (Nemotron, Supertonic) a garbled turn of up to
  nine words came at 14:05:43 with the gate shut all through (`the turn's
  sound never opened the gate`), the voice on, its peak -39 dBFS (median
  -58 to -79, and -39 again with the slack, `would have been kept out`),
  the user's level -15 and known since 14:01:27. Its words passed the
  text test (live a `guess`, at the end `stops`, as no `echo:` line said
  otherwise: three words or more, few
  shared, no fragment), the turn cut the reply (`interrupted: 109
  characters heard, 60 not said`) and the mind answered the garble. Every
  echo hiccup of that call peaked at -32 to -40 dBFS; the user's own
  turns at -11 to -18. Nothing changes with the voice quiet, when the
  gate opened, or before the user's level is known; the gate's levels
  are as they were. The cost: a whispered aside 17 dB or more under the
  user's level can't interrupt the voice mid-reply, unless it says "wait"
  or "stop". Pinned by
  `testWordsFarUnderTheUsersLevelWithTheGateShutAreEcho`; not tried in a
  call.
- **A stretch whose words were dropped ends there** (2026-12-16). When
  words are dropped with the gate shut, as the voice's echo
  (`discardHeard`, or a turn dropped as echo in `turnEnded`) or as faint
  (a guess, in `isFromAfar`), the stretch they are of ends at the audio
  fed by then (`VoiceListener.endDroppedStretch`): the recogniser
  forgets what came before (`forget(before:)`, as at a mute) and every
  result that begins before that point is dropped as it comes
  (`heardFrom`, counted with the turn's `late results dropped`). Once a
  stretch, never with the gate open, and only for Nemotron and Parakeet
  (`VoiceRecogniserKind.forgetEndsStretch`, `VoiceText.endsDroppedStretch`):
  Apple's end a stretch on their own after a pause, and their guesses
  carry the stretch's start, so dropping what begins before the point
  would drop the user's words said in the same stretch. Logged as
  `echo: the stretch with the dropped words ended (echo|faint|turn), begun
  N ms before; its later results are dropped`, and `stretch ended` in a
  recording's events. In the owner's call on the Studio Display at 14:00
  (Nemotron) the echo of a stretch begun at 254.59 s was dropped with the
  gate shut (14:05:13 as a turn, 14:05:15 as words), but Nemotron's
  stretch ran on: its own final needs 3 s past its last word, and the
  voice spoke again. When the user spoke at 266.7 s its final (254.59 to
  266.75 s) brought the voice's words in front of theirs (the turn read
  "The alternative is a small switch on the very definitely", the voice's
  words but the last), past the words the drop had handed on, which
  match by place, and past the 3 s `recentlySaid` holds the voice's
  words for. At 14:06:15 the same with faint echo (12 faint drops, peaks
  -49 to -41 dBFS): the turn's first words came 60 ms after the gate
  opened and were 3.6 s behind the audio, the stretch's words from the
  echo, let in once the gate was open (`isFromAfar` judges only with it
  shut). The cost: Nemotron drops what it had been given and not yet
  decoded (it holds back 0.4 s and decodes 0.16 s a step) and what was
  still in its feed, and its next stretch begins at the point with
  nothing heard before it, so a word the user begins in the same half
  second as the drop is lost or misheard; Parakeet loses the part of a
  word before the point. Words the user says while their own drop is
  judged were dropped with it already. Pinned by
  `testAStretchWhoseWordsWereDroppedWithTheGateShutEndsThere`; not tried
  in a call.
- **No clicks** (2026-12-11). The mixer fades every change of the player's
  volume itself, at a fixed pace, with nothing more on the audio thread:
  1 to 0.2 in about 20 ms, 0 to 1 in about 25 ms, with no step between two
  samples larger than the voice's own (measured on an engine with a player
  only, rendering 5 to 100 ms at a time). A pause sets the volume to 0 and
  pauses the player 30 ms later (`VoiceAudio.pausePlayer`,
  `VoiceText.fadeToPause`); a resume sets it back just before playing, so
  it fades in from silence. Paused at full volume, as before, the sound
  stopped mid-swing: the last sample before the silence was 0.3 to 0.6 of
  full scale, a click. With the fade it was under 0.01 in every pause, and
  under 0.01 in the first millisecond after every resume, checked with the
  real `VoiceSpeaker` and `VoiceAudio` on that engine with speech from the
  synthesizer. A volume change while paused waits for the resume: run in
  silence, the fade would be over before the sound came back. A stop is
  still immediate, at most a fifth as loud when it follows a duck.
- **Words stop the voice without the gate** (2026-12-11). Over the voice
  the gate needs -32 dBFS, so a user under that, or a quiet "no, stop" in
  the cancel window before a send, used to be acted on only when the turn
  ended, after the send. Now words heard while the voice is speaking (or in
  a gap of its reply) with the gate shut stop it if they pass the echo test
  and a stricter one (`VoiceText.ungatedStop`): they take a turn; one or
  two words need a word that stops ("stop", "wait", "no", "hold on",
  "cancel", "nee", "wacht") and nothing the voice said in the last three
  seconds; longer ones share at most a third of their words with it, and no
  two words in a row that it said in a row. A stop word counts as said when
  the voice said a form of it ("stops", "stopped", "holding",
  "cancelled", "paused"), its pair ("nope" for "no", "held" for "hold") or
  a word recognition could make it of ("quite", "know", "now", "weight",
  "whole"; `VoiceText.saidLike`): its echo comes back as the stop word
  (2026-12-11). Only those, as whole words: matched as a beginning either
  way until the review of 2026-12-12, "not", "nothing", "note", "node" and
  "north" counted as "no", "can" as "cancel", "so" as "sorry" and "en" as
  "enough", and a real stop over them didn't stop the voice. Words with a stop word
  that the echo test drops with the gate shut log `echo: dropped words
  with a stop word, gate shut (words=N voice=on|off)`, to see whether a
  real "stop" is lost there. A stopped send is refused as
  any withdrawn turn's (the tool's cancel window is 0.7 s after its words
  played, so the words must come in that time). Not over
  "I'm here" or an error said aloud (`VoiceSpeaker.isOwnLine`): only over
  a reply of the mind's. Talked over, such a line stops, and the mind is
  told nothing: it never said it. Before 2026-12-11 the mind was told it
  had been cut off in a line it never said. Each stop logs
  `barge-in: words with the gate shut, stopped it words=N shared=S
  voice=on|off gateClosed=T` (T how long ago the gate last closed, `-`
  for open or never), and a reply's first words that weren't enough log
  `voice carries on (backchannel|short|shared|fragment)` with the same
  numbers. Not tried on the Mac's speakers, where echo lives: read those
  lines after a call, and a stop on the voice's own words would show as a
  `stopped it` line with `shared` above 0 or a reply cut off for nothing.
  **A guess needs a word that asks** (2026-12-12): words that pass all that
  stop the voice at once only if they hold "stop", "wait", "no", "nope",
  "hold on", "hang on", "wacht", "nee", "ho" or the name
  (`VoiceText.asksToStop`); any other guess waits for its final, which
  stops it if the words are still there, or for the gate
  (`voice carries on (guess)`). In the owner's call that morning a guess
  of two words with the gate shut stopped a reply and its final had no
  words: someone else in the room, most likely. A quiet "no, stop" over an
  announcement, what this is for, still stops at its first guess; "sorry",
  "cancel" or a longer "actually, don't" wait about half a second more
  for their final. How loud the sound around such words was is logged
  (`level: words with the gate shut`, below in the recording's events).
- While the voice is paused, what it had played is the player's sample
  time at the pause, held by `VoiceAudio.pausePlayer` (only `VoiceAudio`
  pauses, plays and stops the player). The player itself gives no time
  while paused (`playerTime(forNodeTime:)` is nil), so until 2026-12-11
  every barge-in, which pauses first, read 0: the mind was told nothing was
  heard, and the echo test while paused saw only the reply's first 0.3 s.
  The held time doesn't take the output's latency off, as the frames already
  handed to the output still play out; after a resume the count never goes
  below it, and it is 0 once the player is stopped. Checked with a program
  that compiles `VoiceAudio.swift` and plays silence through its player
  (no microphone): 46,592 frames held through 0.6 s of pause, never lower
  after the resume, 0 after the stop.
- The voice's own words, heard back through the microphone, are dropped
  (`VoiceText.isEcho`: most of the words are in what it said in the last
  three seconds). Taken for the user's, they made it stop and answer itself,
  which was heard as it repeating its own sentences.
- The card is a window of its own (asked for 2026-12-11: it used to hang
  in the session's window and hid with it). Dragged anywhere on the card it
  follows the pointer, and its top-left corner is kept for the next call
  (`VoiceCallCardTopLeft` in the defaults). Decisions about barge-in and
  echo go to the `voice-call` log category, at `.notice` (below).
- A sound before any of the reply has been heard (Thinking) holds it: its
  audio is made but not played (`VoiceSpeaker.hold`), as a sound over the
  voice ducks it, and the same check decides (`confirmBargeIn`). Any
  words that aren't echo take the reply back, and the user's words go to
  the mind with a note that they cut in. Not only words that take a turn:
  none of the reply has been heard, so "yes" is an answer to what was said
  before, not a backchannel to it (`VoiceText.takesTurnBack`). A session
  update told as the user answered "yes" to the voice's question held the
  reply, was let go as a backchannel, and the "yes" was never sent
  (review of 2026-12-11). A turn that ends while it thinks is the same:
  the reply is taken back and the turn is sent. Quiet with no words plays
  the held reply; a sound that goes on is given up on after 4 s and the
  reply plays. Until 2026-12-11 any sound took the reply back at once, so
  a cough or a key press dropped it and, with no words after it, nothing
  was ever said. Every way out of a hold plays the reply or drops it:
  released by the check, or stopped (taken back, talked over, put to
  sleep, an error, the call ending). A held reply that finishes with
  nothing to play stays held until the check is done, so a hang-up or sleep
  it asked for waits for the check too (`carryOutAfterSpeaking`): it used
  to hang up in the middle of the user's sound. The timing line counts the
  holds (`holds`).
- **A withdrawn turn can't act** (2026-12-11). A tool call belongs to the
  turn whose stream had its `tool_use` block (`VoiceBrain.turnOf`): `claude`
  sends the block's id with the call over MCP, as
  `_meta["claudecode/toolUseId"]` (seen with 2.1.346: the same
  `toolu_...` id in both).
  Tools that only read (`check_agent`, `search_this_call`,
  `read_agent_session`) always run. Tools that act (typing into
  Claude Code, a draft, hanging up, sleep, a callback, and any name not on
  the reading list) run only while their turn's reply is still wanted, and
  wait while it is held by a sound, or the voice is paused by one
  (`VoiceText.toolDecision`, `VoiceCall.mayAct`): the mind says "I'll ask
  Claude Code", the voice starts, the user says "no, wait", and the tool
  call lands in the 0.8 s before the words are recognised. The end of a
  hold or a pause, played on or dropped, wakes the waiting tools once
  (`VoiceSpeaker.onSettled`). Refused, the mind is told "Not sent: the
  user was still talking." (or "Not done"). Typing asks again once the
  paste can reach the program, the point of no return: withdrawn by then,
  nothing is typed. Once the text is in, Return follows 0.2 s later
  without asking again. A third check there was tried the same day and
  taken out: refused, it left the text typed and unsent, and the mind,
  told so, sent it again, pasted after the leftover, and both went in as
  one message. A hang-up in those 0.2 s doesn't stop the Return either.
  A reply taken back also calls off the hang-up or sleep it asked for, as
  talking over it already did; called off, a callback is disarmed
  (`VoiceCallback.disarm`) and the record loses its "(ended the call)"
  line. Before, a turn the user had taken back could still type into
  Claude Code and press Return, and its `end_call` could still hang up.
  Refusals are logged at `.notice`.
  It was known by counting until 2026-12-11: the turn after the last whose
  result had been read. A speculation thrown away as its turn ended with
  other words, and the turn sent in the same pass, put the thrown turn's
  `result` (4 to 15 ms after the interrupt) ahead of its tool call, which
  travels over HTTP: the call was counted as the new turn's, wanted, and
  could type into Claude Code. With a stand-in `claude` that posts the call
  after the result (or after the next turn's first event), and the real
  `VoiceBrain` and tool server, the counting gave the new turn 100 calls
  in 100 in each of four timings (withdrawn or taken back); by the id, all
  400 were refused, and 100 calls of turns not withdrawn all ran. Every
  turn's blocks are noted, wanted or not, so the warm-up's calls, a queued
  turn's, two in one turn and one after its turn's result each find their
  own turn. A call whose block hasn't been read waits for it up to
  `streamLeadLimit` (0.5 s) and is no turn's if it never comes. A call
  whose id was already answered, or is being answered, gets that answer
  again and nothing is done (`VoiceBrain.answer`, the latest 64 ids): a
  client that sends a call twice can't type twice (review, 2026-12-12;
  the stand-in sending each call twice at once and once more, 60 calls,
  20 tool runs, three equal answers each). Without an
  id (a `claude` that stops sending it), every call logs that the ids are
  missing, and:
  - A reading tool takes a block of the running turn's that no call has
    claimed, waited for the same way. Had the next turn started one
    already, a withdrawn turn's reading call would take it; reading costs
    nothing.
  - An acting tool (since 2026-12-12) takes only a complete block of the
    wanted turn with the same tool and the same input, compared once the
    block's streamed input is whole (`VoiceBrain.noteBlock`), waited for up
    to `streamLeadLimit`; otherwise it is refused. With the stand-in
    streaming its input in pieces (20 to 30 rounds a timing, 2026-12-12):
    a withdrawn turn's call was refused in every round, posted at once,
    300 ms late, after the next turn's first event, or taken back; turns
    not withdrawn ran every call. With the next turn starting a block that
    asks for exactly the same thing, one of the two calls ran and the
    other was refused, every round: the action the wanted turn asked for,
    once. Since the review of 2026-12-12 the second gets the first one's
    answer (`VoiceBrain.identicalAnswer`, waited for up to 30 s) instead
    of a refusal, so the mind hears what was done: in the same harness,
    40 calls in 20 rounds, 20 tool runs, each answer given to both calls.
    Before that, when the withdrawn call was the one that ran, its
    result went to the withdrawn turn, and the wanted turn's own call was
    told it was refused, so the mind could say it didn't happen. Left
    over: when the withdrawn call is the one that ran, the action is still
    counted as the withdrawn turn's, though the wanted turn asked for the
    same. That needs a `claude` without ids; the id, which `claude` sends,
    rules it out.
- **What is spoken, and what stops it** (2026-12-12, step F of the plan).
  Each was measured against the real `VoiceText` the day before, and is
  pinned by `VoiceTextTests` now; none tried in a call.
  - A dash between clauses (an em or en dash, or a hyphen with spaces
    round it) is spoken as a comma, a dash between numbers with no space
    as a range ("to", in Dutch "tot"), an arrow as "to" ("naar"), and emoji
    not at all (`VoiceText.speakable`): the prompt forbids the dash, and
    the card shows what is spoken, so this is the net under it. A hyphen
    inside a word stays. In another language a range keeps a plain hyphen
    and an arrow is a pause (a comma), as English words in it were wrong;
    how its voice reads "3-5" is not checked. An en dash with spaces
    between numbers ("3 – 5") is a range too; an em dash with spaces
    ("in 2026 — 5 more") is between clauses. A space is taken out
    before punctuation only where a space or the end follows: ".env" and
    ".5" are words, and "Add .env" became "Add.env" (review, 2026-12-12).
  - An HTML line break (`<br>`, `<br/>`, `<br />`) the mind writes is a
    line break (`VoiceText.lineBreaks`, 2026-12-15): in the reply as it
    streams, before it is cut into pieces, in `speakable`, and in the
    reply the record keeps. A reply of only `<br>`, which the mind wrote
    after a tool that acts where the prompt tells it to stop, was shown on
    the card and sent to the voice as a piece: twice in one of the owner's
    recorded calls (its voice file has `said <br>` right after "I'll put
    that to it now"). Now it is no piece at all, and one between sentences
    ends a piece there. One in a code span names the tag and stays. Pinned
    by `VoiceTextTests`; not yet heard in a call.
  - A backchannel is up to three words, every one of them from a list of
    English and Dutch ones ("got it", "I see", "oh", "right, right",
    "okay okay", "ja ja", "precies", "klopt", "ik snap het"), alone or in
    one of its phrases (`VoiceText.takesTurn`). Before, only one or two
    words from a short list were, and "got it" stopped the voice.
  - A turn that is only a backchannel, over the reply or as it gives way,
    is kept until the reply ends, and sent then as the user's turn, shown
    and recorded, only if the piece playing as the user's sound began (the
    gate's opening, or its first words if the gate never opened) asked
    something (ends in "?", `VoiceText.asks`) and was the reply's last,
    and the user isn't talking or into a new turn by then
    (`VoiceText.nodAnswers`): "yes" over the end of "Shall I run the
    tests?" was dropped as a nod and never sent (review, 2026-12-12).
    Otherwise it is dropped, as before: a "yeah" in the middle of an
    explanation, or near the end of a statement, is a nod. The first
    form read the piece when the turn ended, a second or two later, and
    also sent a nod when the reply ended within a second: an "mm-hm" over
    "The build failed on the linker." went as "yes" to the "Want me to ask
    Claude Code to fix it?" after it (review of the same day). Logged
    `kept for the reply's end, over a question: yes|no`, then `answered
    the reply's closing question, sent` or `was a nod, dropped (why)`.
    Words that take the turn, or a stop, drop it.
  - **A turn of no words** (2026-12-12): recognition sometimes makes only
    punctuation (".") of a sound, or revises a guess's words away. Such a
    turn is never an answer and never a nod (`VoiceCall.turnOfNoWords`):
    in the owner's call three were kept as nods over a reply, which the
    reply's end could have sent as the user's turn, and one, after the
    owner had cut in over an announcement, went to the mind as "." with
    the note that it was cut off, and the mind guessed. Now, if the voice
    was stopped or the reply taken back for that turn, the mind is sent
    `VoiceText.noWordsNote` (the user cut in, none of their words were
    made out: ask, don't guess) after the cut-off note; otherwise the
    turn is dropped (`turn: a turn with no words, dropped`) and a voice
    that gave way for it carries on. No speculation starts on one, and
    `answered` refuses one as a second lock. A reply cut by the mic or
    the moon isn't a cut-in: since 2026-12-13 going quiet clears it
    (`goToSleep`), so the first cough after coming back is dropped, not
    sent as "no words made out".
  - The wake rule (`VoiceText.afterWake`, the cautious form after a
    second review, 2026-12-12). After at most two sounds like "uh",
    "okay", "yeah", "hmm", "right", "ja" or "nou":
    - a greeting and the name (hey, hi, hello, hallo, okay, yo, hé, hoi,
      "hey there", "excuse me", accents taken off, and what recognition
      makes of "hey": hay, hei, he, eh, a, ay), the name being any word
      that sounds like it (`VoiceText.soundsLikeTheName`: c, k or g, then
      l, then a, au, aw, o, ou, ow, oa or y, then nothing, d, de, des,
      ds, ed, t, te, th or dy, "'s" taken off; so claud, clawd, cloud,
      clout, clot, cloth, clyde, klaut, glowed, but not "glad"), or a
      wake phrase ("wake up", "are you there", "I'm back", "hey Wortel",
      "Wortel, wake up"), opening the turn, a later sentence in it, or a
      later stretch of it (`VoiceListener.stretches`: late words of a turn
      ignored before can be in front);
    - the name alone (Claude, Claud, Klaud, never cloud or claw) only
      opening the turn, and only with nothing after it, a wake phrase
      after it, or a comma, question or exclamation mark after it from
      recognition, or a pause (its stretch is the name alone).
    "Claude Code" is never the name. A wake phrase right after the name
    is part of it ("Claude, wake up" says "I'm here."). What follows the
    phrase is cut from the text as recognition wrote it, digits, paths and
    hyphens kept: lining the words up by spaces lost them ("Hey Claude,
    what's 2 plus 2?" reached the mind as "what's plus", 2026-12-12
    review), and the comma after the name is read from the text the same
    way. Wakes: "hey
    Claude", "Claude, wake up", "Claude, what's the status", "Claude?",
    "yeah, hey Claude", "see you later. Hey Claude", "hoi Claude", "Klaud,
    ben je er?". Stays asleep: "Claude's done", "Yeah, Claude Code is
    slow", "I asked it. Claude said the tests pass.", "Cloud storage is
    cheap", "Claude Monet painted that", "I told Claude to wake up the
    server", "Claude is klaar", and, the cost, "Claude what's the status"
    said in one breath with no comma from recognition. The loosened rule
    of the first review woke on all of those, and a call woken by mistake
    listens to the room and may act, so a phrase said again is the
    cheaper miss. The tolerant name is only after a greeting: in the
    owner's call of 2026-12-12 a "hey Claude", misheard, left the call
    asleep, and a list of spellings misses the next mishearing. A greeting and an ordinary
    word ("hey, glad you're back", "hello class", "a lot of clouds")
    still don't wake it; the cost is a rare ordinary phrase that fits
    ("a cloud of dust", "he glowed" at a turn's start). Only a final wakes it,
    never a guess: the echo test has then had the whole words (up to
    about half a second asleep for it). Words that are mostly the sleep
    line's own don't wake it when their sound began while the voice
    played or within `VoiceText.sleepEchoTail` (0.24 s: the echo rule's
    tail, `voiceTailGrace`, and its slack for where recognition places a
    start, `openingMargin`) of its going quiet
    (`wakeIsTheSleepLine`, the latest result's own start against
    `VoiceListener.voiceWentQuietAt`). Words begun later are the user's,
    whatever they say. It went by the clock until 2026-12-12, 5 s after
    the sleep, and the owner's "hey Claude" 3 s after the sleep line,
    its sound begun 1.2 s after the voice went quiet, was taken for the
    line, twice; the clock is left only for words with no start. Waking
    words dropped as echo don't leave the next turn marked as the one
    that woke it. A turn heard asleep that doesn't wake it logs its
    shape, never its words: `sleep: a turn without a wake phrase,
    ignored (N words, opens with a greeting: yes|no, a name-like word
    second: yes|no)`.
  - A full stop, question or exclamation mark followed by closing quotes
    or brackets ends the sentence after them, and letters each with a full
    stop ("U.S.", "a.m.") are a word, not an end (`VoiceText.pieces`).
  - Words heard over the voice show on the card only once they are known
    to take the turn (`VoiceCall.wordsArrived`): stopping the voice,
    taking back a held reply, or over no voice at all. Shown at once, a
    "yeah" over the voice took the reply's place on the card, and the
    reply came in again when it carried on. A turn that ends over the voice
    and takes it shows when it ends, as before.
  - The prompt asks for a plain, calm tone (no exclamation marks, no praise,
    no filler, from `docs/voice.md`), and, from OpenAI's voice prompting
    guide, not to guess at words it couldn't make out but to ask once, never
    the same way twice. Its third point, saying nothing to speech not meant
    for it, isn't in the prompt: asked to "reply with an empty message",
    Sonnet 5.5 wrote `</invoke></function_calls>` instead (the one reply
    read, 2026-12-12), which the call would have spoken and shown. Saying nothing
    needs a reply the call knows to drop, which is a choice still to make.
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
  as echo. A reply that has played nothing (held, or a speculation) counts
  for nothing: its first 0.3 s of words, counted from a stopped player's
  zero, used to be taken as played (2026-12-11).
- Every message to the model starts with a `<session_state>` note: Claude
  Code working (for how long, and its latest step from the transcript, with
  its age), waiting for the user, or idle (since when). The voice used to
  answer "is it still working?" from the last session update, and
  `check_agent` handed it the newest text in the transcript, which early
  in a turn was the previous turn's summary: it said "done" while Claude Code
  was still working. `check_agent` now gives only what was said this
  turn while it works (`VoiceText.claudeActivity`). The step is read off main
  when the user starts talking and when the session reports, so a turn never
  waits on the file; busy and its duration are live
  (`SessionManager.busyTimes`).
- **An answer while background agents run** (2026-12-12). Claude Code says
  `done` while subagents it started are still running; the row keeps its
  spinner and "finished its turn" comes only when the last one ends
  (`docs/agent-signals.md`, "Records"). In a call that was eight minutes of
  "still working" with the answer on screen. Now the `done` itself is told
  (`SessionManager.programStatus` → `VoiceCall.answeredWhileHeld`, once per
  `done`, never from a replay), after the same 0.4 s settle as a finished
  turn and only if it still stands: "Claude Code answered. N background
  agents it started are still running, so it may add more. Its message:"
  and the message (`VoiceText.heldAnswerUpdate`). Meanwhile
  `<session_state>` says it has answered, how long ago and how many agents
  run (`SessionManager.answeredWhileHeld`, `VoiceText.heldAnswerState`), in
  place of "working", the system prompt tells the mind to say it has
  answered, and `check_agent` gives the last message as for a session
  at rest. Claude Code goes back to `working` when an agent reports and may
  say `done` again: a new message is told again, the same one never
  (`heldAnswerTold`). When the hold ends, the finished turn is told with its
  message if that is new, else in one short line that the agents finished
  and nothing new was said (`VoiceText.turnDoneUpdate`): the mind was told
  "it may add more", so the end of that is worth a sentence. "Say when
  the agent finishes" governs it as it governs a finished turn; muted and asleep
  it goes through `queueUpdate` like any update. Its log lines: `update:
  answered while N background agents run, told (message read)`, `update:
  answered again while held, nothing new, not told`, `update: the answer
  while held did not stand, not told`, `update: the held turn ended with
  nothing new since the answer told`, and the `check_agent` line ends
  with `background agents holding N`.
- **When Claude Code doesn't say `done`** (2026-12-12). In the owner's call
  at 21:22 `check_agent` said "working, last step 2 min 41 s ago,
  background agents holding 0": the turn had ended at 21:20:04 with one
  background agent running, eight seconds after the app was replaced. No
  `done` was lost in the relaunch: in the agent-status stream, the same
  session's turn ends at 22:08:09 (again just after a relaunch) and at
  22:11:28 (none) both came as the root saying `working`, not `done`, so
  the held path never starts. Whether a shell a subagent started keeps it
  `working` was not found out. The transcript knows: Claude Code writes a
  `turn_duration` line at each turn's end, with
  `pendingBackgroundAgentCount`. When that is the newest line of the
  conversation, agents are left, and the session reads busy with nothing
  held, `<session_state>` and `check_agent` say it has answered
  (`VoiceText.ClaudeActivity.ended`, `heldAnswerState`) and give its last
  message. The voice is told the moment it answers, once: from the
  transcript (`VoiceCall.answeredInTranscript`, heard by
  `VoiceTranscriptWatch`) and, on macOS 26, sooner from Claude Code's
  Stop hook (`VoiceCall.answeredByHook`), whichever comes first.
- Timing, once a turn, to the `voice-call` log category ("timing:" lines): gate
  to first words, how far the recogniser runs behind the audio (what was fed
  less the end of each result: for `SpeechTranscriber` a guess's end is the
  audio fed, so this is about zero by construction and says nothing of how
  late words are: a word first shows in a guess a median 0.62 to 0.66 s
  after it ends in the audio, measured 2026-12-12 on three English files fed
  in real time (dictation's 0.41 to 0.53 s on the same files and four Dutch
  ones). For `DictationTranscriber` a guess ends with its last word, 0.1 to
  0.2 s before the audio fed, so the number is that), first
  words to the card, the pause to the
  end of the turn (from the gate's close to the turn handed on, the wait
  for recognition included), late results and echo drops, then
  `last words N ms after the close, pause restarted R` (how much audio had
  been fed since the last close when the last result that added words came,
  `-` for none; how many results started the pause again,
  `VoiceText.pauseAfterWords`) and the catch-up: `catch-up waited N ms
  (caught up)`, `(limit)` when it waited the whole `recognitionLag`,
  `(threw)` when the finalize threw, with `, queued` when it waited behind
  an earlier finalize still out; `catch-up -` when the turn didn't wait or
  the user went on and the wait was cut short. A turn handed on again for
  its late words adds `late words joined N ms after the last turn`, and
  such words get a line of their own: `timing: late words N ms after the
  hand-on, W words, joined to the turn handed on`. A finalize taken as
  lost says `timing: finalize lost, no return N ms after it was asked`,
  with why (`older than the limit`, or `a turn waited behind it to its
  limit`). A gate opening no words came for by `recognitionLag` after its
  close says `timing: the gate was open N ms and no words came (loudest
  window D dBFS, over the voice: yes|no)`: typing, a cough, or a voice
  recognition didn't make out; words for any other sound in that second
  count too, so it can miss one, never names one that had words. Read from the log: a
  turn cut short shows as a `late words` line, or as a turn whose line
  says `first words before the gate opened` logged right after another; `(caught
  up)` on nearly every turn, `(limit)` or `queued` rare; and `late results
  dropped 0` on the turn after each (a result for a turn already handed
  on, adding nothing, is counted there). How fast the gate opens over the
  voice: the `barge-in: ducked the voice` line against the `echo-result`
  lines' `run`. At the start, how long speech recognition took to be
  ready.
- **One timing line a reply** ("timing: reply", `VoiceText.timingLine`),
  logged once the reply is over, however it ended, as `key=value` in a fixed
  order: `kind` (turn, wake, update, late), `ref`, `quiet`, `end`, `sent`, `text`
  (the mind's first text), `made` (the first chunk of audio made), `sound`
  (the first sound played), `total`, `tool` (when its first tool call began
  in the stream: after `text` when it spoke first), `tools` (tool calls of
  the reply that ran), `waited` (the longest an acting tool waited for the
  words before it to be heard and the cancel window), `holds` (times a
  sound held it while it was thought of), then the turn's speculations
  (below): `spec` (`kept` when the reply is one, `lost` when all were
  thrown away, `-` for none), `specAt` (when the first started), `thrown`
  (how many), `why` (the last one's end) and `gain` (how much sooner a kept
  one's first audio was made than a reply sent at the turn's end would
  have made it: `end` less `sent`, or `made` less `sent` when the audio
  was ready first), and
  `outcome` (done, silent, interrupted, brokeIn, takenBack, error, asleep,
  replaced, ended; `silent` a turn answered with `stay_quiet` and no
  words, `brokeIn` a reply the voice stopped itself at a sentence's end
  for a session update, both 2026-12-12, "Shorter replies" below).
  Every time is whole ms after the gate closed (`ref=gate`), or the turn's
  end when the gate never closed (a voice too quiet for it), or the send
  for a session update. `quiet` is how long the user had been quiet when
  the gate's close was heard: the quarter second of quiet windows and the
  rest of the buffer it closed in, in the audio's own time (it used to be a
  fixed 0.25 s added on, then the buffers' whole length: 1200 in every
  reply of the first call), so `total`, quiet plus sound, is from the user
  stopping to the first sound: expect 250 to 350. `-` for what didn't
  happen. A gate close before words whose audio begins after it (a cough, then a voice too quiet
  for the gate) isn't theirs: the turn is timed from its end instead.
- **Speculative replies** (2026-12-11, `VoiceCall.speculate`, behind the
  private switch `VoiceCall.speculates`). The reply is started while the
  pause still runs, once the turn's words look whole, and its audio made
  but held (`VoiceSpeaker.hold`); it plays when the turn ends with the same
  words (`VoiceText.sameWords`: without case or punctuation), and is thrown
  away otherwise. The pause and the mind then take their time side by side.
  The gate's close is too early to start: it comes 0.25 to 0.35 s after
  the user stops, and in the first call a stretch's final came about 0.5 s
  after its last word, guesses up to a second apart, so "run the" would be
  sent and "tests" come after. So it starts (`VoiceText.wordsLookWhole`,
  asked by the listener at the close, at each result and on a timer) with
  the gate shut, the pause running from the close and not restarted by
  words, a turn that doesn't sound unfinished (the short pause: never after
  a comma, "and", "so" or "um"), and either a final whose words end within
  0.1 s of the turn's last sound (about 0.2 s after the close), or half a
  second of audio since the close (`lateWordsBound`: words after that are
  the user going on anyway). And only with nothing else under way: the
  call listening, no reply in the speaker, no turn running or queued in
  the mind. A turn queued behind another (the warm-up among them) can't be
  stopped reliably, so a speculation waits for the mind to be free
  (`VoiceBrain.onIdle` asks the listener again); the first turn of a call
  whose warm-up is still running is sent at its end, as before. Two at most
  a turn. Expected gain on a plain turn (first text 0.55 to 0.75 s after
  the send, first audio 0.3 s after that): the turn is handed on about 1.1
  s after the user stops, so a reply sent then sounds at about 2.0 to 2.2
  s; started by the final rule (about 0.5 s after the user stops) it is
  ready at about 1.35 to 1.55 s and sounds as the turn ends, about 0.6 s
  sooner; by the quiet rule (about 0.8 s) about 0.3 s sooner. Not yet
  measured in a call.
  Nothing of it shows or sounds until it is committed: the card stays on
  Listening, a reading tool shows no label, the record and the timing line
  get nothing, acting tools wait (`mayAct`, as for a held reply), a session
  update waits (`deliverUpdates`), and its words don't count for the echo
  test. Committed, the card and the record get the turn (and the reply, if
  the mind has finished it), the state goes to Thinking, the audio plays,
  and the waiting tools go on. Thrown away, the mind no longer wants it
  and stops it if it still runs (`VoiceBrain.withdraw`), its audio is
  dropped unheard (`VoiceSpeaker.discard`), its waiting tools are refused,
  and the next message opens with a note (`VoiceText.speculationNote`):
  the reply was never heard and the message is the whole turn so far, or,
  when the turn didn't go on, that the message was withdrawn. The note the
  withdrawn message carried (an interruption's, a new call's) goes again,
  in front of it, as the mind is told to set that message aside; a second
  speculation thrown away replaces the first's note. A turn that then goes
  without being sent (dropped as echo, sleep, the call's end) turns a
  "whole turn so far" note into the withdrawn one. That note says that
  what follows it is new and to be answered (2026-12-12): it said "don't
  act on it or mention it", and in the owner's fifth call it stood in
  front of the next words the user said, after a turn whose words
  recognition lost had withdrawn the speculation; that speculation was
  thrown away too, the turn went with the "whole turn so far" note, and
  the owner heard the reply treat their words as withdrawn (the mind
  keeps no transcript, so which note misled it is not known). Checked with the real
  `VoiceBrain` and a stand-in that logs each message (2026-12-11). A kept
  speculation's acting tool with nothing said before it waits while the
  turn's late words may still join it (`VoiceListener.lateMayJoinUntil`:
  a second from the hand-on, or while its `finalize` is out, up to 3 s),
  woken early when that window closes (`onLateJoinChanged`); late words
  take the reply back, and the tool is refused. With words before it, the
  cancel window after them is the longer wait. Measured with
  `claude -p` (2026-12-11): an interrupted turn's result comes 4 to 15 ms
  after the interrupt, a second interrupt in a row is harmless, and after
  the note the mind answered the whole turn without mentioning the reply
  thrown away. How one ends (`why`, `VoiceText.SpeculationEnd`):
  - the turn ends with the same words: committed;
  - a sound with no words: kept, and the pause starts again;
  - the words change with the gate shut (recognition revising them, or the
    catch-up bringing a late word): `revised`; with the gate opened since:
    `wentOn`. Either way the turn goes on, and is speculated on again when
    its words look whole, or sent at its end;
  - the turn ends with other words: thrown away and the turn sent, as
    without one;
  - its words or its turn taken for the voice's echo: `echo`;
  - put to sleep: `sleep`; the call hung up or switched (End & Answer):
    `ended`, the note waiting in a kept mind for the next call; the call
    failing: `failed`;
  - the mind answering with an error, or its process gone: `error`, not
    said; the turn is sent again at its end, which says it then;
  - no end of the turn 4 s after it started (`speculationLimit`, a sound
    that keeps the gate open): `timeout`;
  - a session update or a call waiting: nothing; it is told once the
    speculation is over.
  Each start logs `speculation: started N ms after the gate closed (final
  or quiet), try k`, each throw `speculation: thrown away (why), started N
  ms after the gate closed, M ms before this, text yes|no, audio made
  yes|no, try k`. Read from a call's log: the share thrown away is the
  thrown-away lines over the started lines; the head start is the timing
  lines' `gain` where `spec=kept`. If more than about one in four is thrown
  away, wait for Smart Turn (plan step 6) and turn it off
  (`../../docs/decisions.md`). Known cost: a final that writes "two" as
  "2" after a guess said "two" is a revision, and thrown away.
- **Decisions are logged at `.notice`**, since macOS keeps `.notice` and
  above and drops `.info`: a day's log had none of the barge-in, interrupted
  or echo lines (2026-12-11). Logged: the voice ducked by a sound, paused
  when it went on (`the sound went on, paused the voice N ms after the
  gate opened`), resumed (from a duck or a pause) or stopped and why, what was heard when it stopped (in characters), words
  dropped as echo (which test, whether the gate was open, how many words), a
  reply taken back, a sleeping call's turn without the wake phrase, and the
  wake. Counts, lengths, times and fixed words only, never what was said,
  and no paths: the mind's start says `claude` was found, not where (its
  path holds the user's name), and "timing: words dropped as echo" gives
  how many words (both carried more until 2026-12-11). Read them with
  `log show --last 1h --predicate 'category == "voice-call"'`.
- **`echo-result:` lines measure the echo rule** and can go once it is
  settled. One per recognition result while the voice plays or for 3 s
  after it went quiet, in this order: `final` (1 or 0), `start` and `end`
  (the result's place in the fed audio, in seconds), `fed` (audio fed by
  now), `words` (a count), `gate` (open, shut), `voice` (on, off),
  `quietAt` (where the voice went quiet), `run` (where the current or last
  loud run that opened the gate began), `opening` (the run the rule
  compares with: the first opening since the voice went quiet that counts),
  `turnStart` (where the turn's words begin, as the rule saw them) and
  `rule` (kept, droppedAny, droppedTail, skippedTail, or none when the
  words weren't tested). `-` for none. Never the words.
- Claude Code's permission prompts are answered in the terminal, not by voice.
- The card is words first, as Live Voicemail shows a message being left,
  with one row under them (picked from sketches 2026-12-11): the turn being
  spoken, 20pt, one speaker's turn at a time (Claude's semibold in the
  text colour, the user's regular at 60% of it. The grey the user's turns
  had until 2026-12-12 was 3.8:1 on the light card, below the 4.5:1 body
  text needs, and the owner found it faded after a call, so both were the
  text colour, apart by weight alone; a bar beside them and a medium
  weight were tried in renders, the bar one thing too many on a small
  card, medium too close to semibold. On 2026-12-16 the owner found the
  two read as the same black in the history and asked for the voice's
  whole and theirs at about 60%: worked out at about 5.6:1 in light and
  6:1 in dark, not measured on screen. No tint: colour means a state),
  in a window three lines high: from the top
  left while the turn fits, then held to its bottom, earlier lines sliding
  up and out under a fade at the top that is there only then (at first it
  was held to the bottom from the first line, so a short turn sat low with
  space above it). A new turn takes the last one's place: the last slides
  up and out, fading, in 0.32 s, and the new one's words start 0.12 s later
  (it blurred and faded where it was, under the new words, and the owner
  didn't like it). The row is the status label, the session, and the
  buttons; the reply's delay in seconds was shown there too and was taken
  out (it doesn't matter to the user; the log still has it). The card has
  a close shadow for its edge and a deep soft one, 26% black, 18pt of blur,
  9pt down, inside its clear margin: the 16%, 12pt one before was at most
  4% darker than the desktop and gone 16pt under the card, and read as no
  shadow (measured 2026-12-11 by rendering the card off screen).
- **Words held, shown at once** (2026-12-16, the owner: the voice must
  feel snappy and the speaker in control). Words the call hasn't decided
  are the user's turn used to show nothing until it had: a guess over the
  ducked voice waiting for its final (`echoUndecided`), words while a
  reply is held that don't take it back, a backchannel over the reply,
  a guess the voice paused for until its final. Now they show at once,
  at 32% of the text colour (`CaptionLine.heldOpacity`; a turn of the
  user's is 60%), under the reply they came over (or, while the mind
  thinks, under the user's own turn), a turn's gap below it,
  never in its place (`VoiceCallModel.shownTurn`): a "yeah" that took the
  reply's place had the reply come in again when the voice went on
  (2026-12-12). Decided the user's, the same line firms up to 60% where
  it is, its words staying put, and stays under that reply until another
  turn comes or its time is up (`youSaid`, `underReply`). Not the user's
  (echo, the turn over without them being sent, a mute, a pause, the
  call's end), they go (`dropHeld`), and the reply settles back; held
  words with nothing new for 5 s go too (`heldLasts`), the net under a
  path that forgets to. Words with the gate shut over the voice are not
  shown held: most of them are the voice's echo misheard, and they
  would flicker under every reply on a setup with more echo. Only the
  card changed: what the call decides, and when, is as it was. Not
  shown in the open history; VoiceOver reads the turn and the words
  under it. Not yet seen in a call.
- Every status is the row's one label, in place of the state (`VoiceCallCard.status`):
  "Preparing speech recognition", "Starting Claude", "Voice: Ava" (for
  3 s), "Ending the call", "Sleeping. Say Hey Claude to wake", "Muted.
  Say Hey Claude to unmute", a call
  waiting ("docs is calling", with Later and End & Answer beside it), and
  "Recording this call" in place of Listening while a call is recorded
  ("Recording a call", below). What
  more it could say (the first time downloads the model, everything the
  call was set up with) is the label's tooltip. A status lasts until the
  state changes, or for its few seconds. A call that couldn't go on says
  why where the words go.
- **One card, ever** (2026-12-12, the owner: "There should always be just
  one voice window open"). At most one card is on screen at any moment,
  whatever it shows (ringing, a call, asleep, a missed call, a failed
  call's reason), across every session and every window. It is held by
  one owner (`VoiceCardSlot`, `VoiceCallCard.slot`): a card's window is
  made only in `VoiceCallCard.open`, which takes the slot first, and the
  card that was up gives way (`giveWay`): it closes, its owner is told
  (`onReplaced`), and the new card opens exactly where it was, on its
  place if it was on one, at its own size. A test reads the card's
  source to keep it so (`VoiceCardSlotTests`).
  Before, a failed call's card stayed until closed while its call was
  over (`VoiceCall.current` nil), and nothing knew of it: the owner's next
  click opened a new card on the place remembered, and a second failure
  left a second ended card, so a live card and two ended ones were on
  screen at once, at three places (the owner's screenshot, 2026-12-12).
  The ended ones were where their own calls' cards had been; the new one
  opened on the remembered place. And the card itself was held only by
  its call, and its buttons reach it through a weak reference: with the
  call let go of, they could likely do nothing (read from the code, not
  seen). The slot holds the card, so a card left saying why can always be
  closed or dragged.
  What each way to a card does to the card that is up: the owner's click
  (⌃⌘T, the titlebar's button, the menu bar), a callback's ring, a missed
  call shown with nothing ringing, End & Answer, and a call carried on
  (the same session within half an hour, its mind kept) all open a card,
  so each takes the place of a failed call's card or a missed call's,
  which closes (a missed call keeps the phone's red dot). A missed
  call's own card returned (Call Back) is the same card, turned into the
  call where it is. Two calls at once was never possible:
  `VoiceCall.current` is one call, every way to a new call waits for it
  to be nil, ⌃⌘T during a call ends it, the menu bar's Start Voice Call
  is off during one, and another session's callback during a call is a
  call waiting (End & Answer or Later), so a card is never replaced under
  a live call. Were one to be, that call ends with its card
  (`VoiceCall`'s `onReplaced`) rather than going on with none.
  A failed call's card has one control, Close: one of the row's circles
  with an xmark, where the red pill was, which read as a call that could
  still be hung up. It stays until closed or replaced, not timed away:
  what it says is why the call ended, and a card gone by itself while the
  person looked elsewhere would leave them not knowing. A call that ends
  normally leaves no card, as before. Rendered off screen at 4x, light
  and dark, 2026-12-12; nothing opened on a screen.
- The card is one height in every state, ringing, in a call and missed,
  from the moment it opens: 420 by 134pt, measured 2026-12-11 by rendering
  each state off screen. The words' area is three lines as SwiftUI lays them
  out (24pt a line, 2pt between: 76pt), asked of SwiftUI itself
  (`CaptionLine.lineHeight`): AppKit's line height is a point less, and a
  turn of exactly three lines then faded its first. The words' renderer
  takes room for its blur above and below only: room at the sides made
  SwiftUI draw the text wider than it had sized it, and a long reply
  sometimes had an empty row under it. It used to open short and grow when the user first
  spoke; then it kept a slot of one height under the captions for a note or
  a call waiting, empty most of the call, which read as space reserved for
  nothing (2026-12-11).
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
  (2026-12-11): `end_call` hangs up at once and in silence (since
  2026-12-12; before, once a goodbye had been spoken, and the owner asked
  for a hang-up that just hangs up: the mind is told to say nothing, and
  anything it says before the call stops with it);
  `sleep` stops taking turns once its last sentence has been spoken, until a
  turn opens with a wake phrase (`VoiceText.afterWake`: the name, alone or
  after a greeting, wake up, I'm back and a few more), or until the card's
  mic is pressed; what the user says while asleep is sent nowhere, and
  the audio is heard on this Mac only, as always. Talking over the
  sleep line calls it off. Since 2026-12-12 the
  break it asks for is a mute (below, "Muted"): the card stays in view,
  and what Claude Code reports meanwhile is held and told once the user
  is back. Before, a report woke it to say so, as the moon's sleep still
  does ("Call back" below).
  `call_back_when_done` hangs up once its goodbye has been spoken, and
  Wortel rings when the session reports ("Call back"). The goodbye is
  said once (2026-12-15: both of the owner's call-backs that day said it,
  called the tool, and said the same line again after its answer, which
  read "the call ends once your goodbye has been spoken" as if one were
  still owed; the recording's voice file has the line twice, back to
  back). With words of the reply before the call
  (`VoiceText.callBackGoodbyeSaid`), the answer says the goodbye has been
  said and to write nothing more (`VoiceText.callBackSet`), nothing the
  reply writes after it is spoken (`VoiceText.speaksAfter`), and the
  voice's part ends there, as after `stay_quiet`, so the hang-up comes as
  the goodbye ends, not when the mind's turn does. With none before it,
  the answer asks for the goodbye now, and it is said. Words are what the
  voice would say of the reply (`speakable`): a lone `<br>` or an emoji
  before the call is none, where counted as a goodbye it hung up without
  a word (review, 2026-12-16). Talked over, the
  turn decides as it ends (the owner, 2026-12-13, after a call where
  "okay, bye" over the goodbye took the turn, called the call-back off,
  and the mind then hung up with nothing armed): a goodbye of the user's
  own (`VoiceText.isGoodbye`: short closing words only, "bye", "okay,
  bye", "thanks, bye", "doei", "oké doei", "tot zo"; never "wait", "no",
  "one more thing", a question or a request) keeps the call-back and
  hangs up, as if the goodbye had played out; any other turn calls it
  off and keeps the call open, "Still here" on the card, and the mind is
  told so with that turn (`VoiceText.callBackCalledOffNote`), so it can
  set it again if asked (the note says only then). A goodbye judged a
  backchannel never stopped the voice and still hangs up at the
  goodbye's end. A turn that takes the turn from the goodbye only as it
  ends (the gate shut, or the stricter test still waiting, so no words
  were in hand before) is decided the same way: a quiet "okay bye" at
  the goodbye's end keeps the call-back (review of 9641b004: it was
  called off and the net pointed at the turn after). The note carried
  with the turn survives the interrupt's own note (`VoiceBrain.interrupt`
  keeps what was carried). The turn's words are judged as it ends, not
  on the first guess; the call feeds the verdict with the turn
  (`Turn.goodbye`), and the core decides (`callBackTalkedOver`). No
  speculation runs while that turn decides, so the turn is sent after
  the call-off and its note goes with it. A turn that says not to call
  back (`VoiceText.refusesCallBack`: a negation and a word for calling
  the user back in one clause, "don't call me back, bye", "no need to
  ring me", "bel me niet terug"; never "call me back if it's not done",
  "don't forget to call", "vergeet niet terug te bellen", or "don't call
  that function") calls the call-back off and sets no net, so the mind's
  `end_call` after it hangs up plainly, and cancels every call-back of
  the session, one armed before the call too (`VoiceCallback.cancel`;
  it used to be put back and ring). With a call-back at stake (its
  goodbye talked over, owed, or the net out) short ways of saying no
  count too: "no need, bye", "never mind, bye", "skip the call back",
  "niet nodig, doei", "hoeft niet", "laat maar, doei"; anywhere else
  they mean something else. The words dropped with no turn (echo), or a
  kept turn lost, call it off as before. A mute pressed meanwhile with
  words in hand keeps them as any mute does, and the kept turn decides
  the same way; the moon, or a mute with none, hangs up with the
  call-back kept, as during the goodbye. A safety net
  (`callBackNet`): if the mind ends the call in its reply to the turn
  that called the call-back off (the turn after, when it was called off
  with no words in hand), or to a goodbye of the user's straight after
  that, the call-back is put back as it was armed (its arming time and
  request, `VoiceCallback.putBack`) and the call ends with it kept; any
  other turn, an update told, a quiet or a new call-back clears it. The mic or the moon pressed during that
  goodbye hangs up at once, the call-back kept armed
  (`VoiceText.pressHangsUpForCallBack`, the owner, 2026-12-13: it used to
  disarm it without a word); a mute with words in hand too, since words
  that took a turn would have stopped the goodbye already. An error line
  said in its place still hangs up after it (decided the same day);
  talked over, it calls the hang-up off, as over the goodbye. A hang-up or
  sleep owed belongs to the reply that asked for it: one still owed as
  another reply begins is dropped (`dropEarlierOwed`), not carried out at
  that reply's end. An error from the mind while muted for a reply
  that asked for a call-back hangs up the same way, the call-back kept
  (`VoiceText.mutedErrorHangsUp`; it used to mute the call and disarm
  it). If the mind's process stops while the
  call is muted or asleep, the card shows it and the call stays quiet; the
  first turn after waking says it (2026-12-12 review: it was said at once,
  and woke or unmuted the call). `read_agent_session` reads back
  through the whole conversation in the session's Claude Code (the user's
  messages and its replies, not its tool calls, up to the transcript's last
  32 MB): the messages matching a query, or the latest. Measured 2026-12-11
  on a 15 MB transcript: 114 messages, read in about half a second.
- **A call carries on from the last one** (2026-12-11, asked for: calling
  again a few minutes later, it should remember). When a call ends, its
  `claude` process is kept running for 30 minutes (`VoiceCall.keepMind`),
  and the next call with that session, started by the user or a callback
  ringing, carries on with it and with that call's record for
  `search_this_call`; the mind is told it is a new call, and how long after.
  After 30 minutes, or when Wortel quits, it ends, and the next call starts
  fresh. In memory only; nothing of a call is written down
  (`--no-session-persistence`). A mind that was never talked to (a ring
  declined at once) isn't kept. Once a mind's process has exited, its
  output pipes are at their end and stop being read: the handlers that
  read them were left set, and were then called about 760,000 times a
  second each, a core busy until Wortel quit, after every call whose mind
  ended (measured in a scratch program, 2026-12-12 review).
  `draft_for_agent` types into the agent's input without pressing
  Return, for the user to change and send. Still to come: switching session,
  reading the terminal aloud, stopping Claude Code.
- A turn's boundary in the recognizer's audio (`VoiceText.Heard`), measured 2026-12-11 with a test program feeding spoken
  audio: a guess carries one time, where its stretch began, and the next
  stretch's guesses begin where the last one's final result ends, before
  the end of the last guess. The boundary was that last end, so the user's
  next words were dropped as late until their stretch was final: 1 to 14 s
  at the start of a turn, when the user cut in or carried on after a
  pause. Now the stretch still open when a turn is handed on is noted with
  how many of its words the turn took, and its later results lose those
  words. `SpeechAnalyzer.finalize(through:)` to close the stretch instead
  hung in that test, and per-word times are only on final results. The
  test program stopped feeding audio while it waited, and `finalize` waits
  for the analyzer to consume audio up to the time it is given; in a call
  the microphone feeds it all along. Since 2026-12-11 a turn's end asks for
  it, bounded (above).
- The card can be made bigger by its edges (2026-12-12, the owner's ask
  after a call; `VoiceCallCard`'s edge bands, 5pt inside the card and 4pt
  outside). Its sides make it wider, from 420 up to 720 or the screen's
  width, the other side staying put; with the history open its top, and the
  two top corners, make the history taller: the top follows the pointer
  and, let go, settles on the nearest whole row (0.24 s, cut under Reduce
  Motion), up to the menu bar or as many rows as the turns fill. Dragged
  down more than two rows past the fewest (or halfway to the resting card
  for a short history) and let go, the history closes, and its remembered
  rows stay as they were (the owner's ask after trying it: a way to put the
  card back by hand). A step of a whole row at a time, as first built,
  read as unpolished. The bottom never moves,
  the body still moves the card, and a double-click on any edge puts it
  back to 420 wide and nine rows, with the same settle motion as an edge
  let go; the side that wasn't clicked stays put, and dragging on after
  the double-click changes nothing. The width and the rows are two plain
  numbers in UserDefaults (`VoiceCallCardWidth`,
  `VoiceCallCardHistoryRows`), removed again at the standard size: not a
  setting, nothing in Settings. The history doesn't close while an edge is
  held; its 2 s start when it is let go. The resize pointer shows only over
  an edge, with arrows only in the directions the card can still go, set
  from the card's own tick when the pointer has moved. Nothing animates
  while an edge is held, and VoiceOver isn't offered the edges: the card
  works the same at any size. Proved off screen with events sent to the
  real panel; a real trackpad, the pointer over a panel of an app in the
  background, and a card saved wide opening on a smaller screen are the
  owner's to try.
- The words fade out at the card's own edge (2026-12-12, the owner's ask).
  Both the live turn and the history run up through the card's 12pt top
  padding, cut by the card's rounded shape, under a fade that is clear at
  the edge, 55% at the padding's lower boundary and full 10pt below it.
  Before, a row passing the top was cut flat at the padding, an invisible
  line inside the card. The fade is there only when there is something
  above: at the top of the call, or with a turn that fits, nothing fades
  and the first row sits where it always did. At the bottom, where the
  history meets the row of controls, a row scrolled out now fades to
  nothing instead of stopping at 12%, and no text runs into the 6pt gap
  above the controls.
- The card snaps (2026-12-12, the owner's idea). Moved, it has seven
  places on the screen under the pointer, measured on the visible frame
  (clear of the menu bar and the Dock): the four corners, the middle of
  the top and of the bottom, and the centre, each 16pt in, which is where
  a first call opens it. It is caught within 48pt when moving slower than
  1400 pt/s, so a card thrown across the middle passes through; let go
  again past 72pt; pulled across in about 0.15 s both ways, never a jump
  (24pt, 40pt and 700 pt/s as first built: too shy in the owner's hand,
  into the corners and the centre alike, so the reach and the speed were
  doubled the same day);
  and let go within 48pt it settles onto the place (0.24 s, cut under
  Reduce Motion). Picked up from a place it moves at once, and that place
  doesn't catch it again until it has left its reach. Command held turns
  snapping off. It snaps by the resting card: an open history gives up
  rows where a place has no room. A card on a place keeps it as its width
  changes (in a middle place it grows from both sides) and through a
  reset. The edges stop only at sizes that mean something: a side at 420
  and at the widest, the history's top at its fewest rows and its most,
  and below the point where letting go closes it the top drops to the
  closed card, coming back out 10pt higher. A detent on every row was
  driven in the harness and not taken: the edge hung at each row and
  lurched after the pointer. A 120 Hz timer runs only while something is
  held. Driven off screen only; the catch distance, the speed and the
  pull are for the owner's hand to judge.
- The card opens, and stays, whole on its screen (2026-12-12). It used
  to open wherever its top-left corner had last been, checked only for
  that corner being in view and for its right side. A place left at the
  bottom of a screen with no Dock then opened behind the Dock of another:
  the card's window floats over ordinary windows and under the Dock, and
  the owner started a call with the card's lower half behind it. Now a
  card left on a place is remembered by the place's name
  (`VoiceCallCardPlace`) and opens on that place of the screen it was
  left on, or of the one the call starts on, 16pt clear of whatever Dock
  is there. A card left anywhere else opens where it was, moved the least
  that puts all of it in view (`VoiceText.cardFitted`): an edge that was
  out of view comes 16pt in, one in view is left alone. And when the
  screen changes under a call (the Dock shown, hidden or resized, a
  display plugged in or taken away) the card is fitted again 0.4 s later,
  on its place if it had one, and where a card asleep in the call button
  comes back out to is fitted too. The rule is tested; the opening and
  the screen change are not yet seen in the app.
- The card comes back out of the call button by moving its own window
  (2026-12-12). Asleep with Wortel in front it shrinks into the titlebar's
  button, top right, and grows back out when Wortel goes behind or the
  call wakes. That move went through the window's animator with nothing
  setting the final place after it, and in the harness on macOS 27 the
  animator did not move a window at all: the card stayed on the button,
  where the owner found it after a sleep and a wake, and a drag from there
  would have saved that as its place. It now steps the window itself for
  the 0.4 s and always ends exactly at the resting place. Only the person
  moving the card, or a left edge they drag or double-click, writes the
  place, and only if the card actually moved. The cause is inferred from
  the harness and the call's events, not seen in the app.
- The card is small and quiet (2026-12-11): 420 wide, the turn being spoken
  sliding up on a 0.5 s spring as it wraps, its clip reaching 12pt past the
  text so a word blurring in at a line's end isn't cut off (before the
  words-first card: a stream of the last lines at 14pt, four high, and
  before that a large line in front and a small one before it, the card
  growing with each), on the system's popover material blurring
  what is behind the window (`CardMaterial`, an `NSVisualEffectView`), with
  a faint edge and a soft shadow. It was Liquid Glass, which made a near
  black of a dark desktop. Its moves are springs with no bounce
  (`.smooth`). Words come in one by one (`BlurIn`, a `TextRenderer`): from
  2.5pt of blur, clear and 1.5pt low to sharp and in place over 0.4 s on a
  critically damped spring, without the line around them cross-fading.
  Words come in at least 0.12 s apart, after the word before them, as a
  voice reads them out (`VoiceText.pacedWords`), and never more than 0.6 s
  behind what was heard: speech recognition hands over the user's words
  three to six at a time, and 45 ms apart within 0.4 s, as at first, each
  word's fade overlapped the next and a batch came in as a clump. Claude's
  words, arriving as the voice says them, are never held back. Heavier tries (7pt and 5pt, then 3pt and 2pt, on Wortel's
  curve, which jumps most of the way in the first frames) were too much. A
  guess revised by speech recognition keeps the words it shares with the
  last guess at its start and its end, compared without case or punctuation
  (`VoiceText.mergeWords`, `sameWord`, tested; `VoiceCallModel.merged` builds the
  card's words from it); only the words between change, those
  in a place already shown with a quicker, fainter fade and blur and no
  rise. Matched by place, as at first, one word put in early made the whole
  sentence come in again. The window grows at once and shrinks once the
  card's animation has landed, and it grows only upwards: its bottom edge
  and the row never move (`VoiceCallCard.resize`). Scrolled up over the
  card, it grows upwards into the call's earlier turns (`History`): nine
  rows at most, or the whole rows there is room for under the menu bar
  (it doesn't open for fewer than four), the user's turns in regular weight
  at 60% and the voice's semibold and whole, a 14pt gap between turns, the live turn still coming in at the bottom; scrolled
  up, new words don't move what is being read, and scrolled back to within
  2pt of the bottom it follows the call again, new words and turns
  scrolling along as they do at rest (`History` keeps whether it is
  following: only a person's scroll turns that off. Relying on the scroll
  view's anchor alone, it stopped following after the first scroll up and
  down, which the owner met in a call and the harness reproduced,
  2026-12-12). The scroll that opens it is
  the card's to its end, momentum included: passed on, it moved the turn as
  the card grew. It closes once it is back at the bottom with the pointer
  off the card for 2 s (asked of the pointer's own place each tick, since a
  panel that is never key can miss the hover's end), or on a click on the
  words. Moving the card keeps the history open and as tall as it was
  (until 2026-12-12 a drag closed it; the owner asked for it to stay):
  where there is less room above it loses rows from its top, down to the
  card's three, and gets them back as there is room again; it never closes
  while the button is down, and the 2 s count from letting go. The place
  remembered for the next call is the card at rest; the panel never takes
  the keyboard, so there is no Escape and no selection. Not while ringing,
  missed, failed, ended or docked; asleep or muted it opens. An old turn keeps its
  final text only, 200 turns at most, taken from the card's own lines, not
  the call's record, so a call that carries on from an earlier one starts
  with none; and a finished turn doesn't leave while the history is open.
  To VoiceOver it is a scroll area of turns, each read as "You" or "Claude"
  with its words. Drawn off screen and compared frame by frame; not yet
  scrolled with a real trackpad (2026-12-12). A finished turn goes away 4 s after its
  last word has come in (6 s when it fills more than two rows), the way an
  older turn goes when a new one comes, and the words area is then empty
  until the next turn (`VoiceCallModel.settleTurn`). Only a turn of the call
  goes, and only while the call listens or sleeps: a failure's text, a
  ringing or missed call's text and the user's turn while the mind thinks
  all stay. Before, it stayed and dimmed to a third after 6 s. After 6 s of
  quiet, and asleep, only the row's label comes forward. A row is made when
  its first word comes in: the text laid out holds only the words shown so
  far (`CaptionLine`); laid out whole, a batch of words made its row up to
  0.6 s before its words. The levels are an observable of their own
  (`VoiceLevels`) that only the meter reads, the meter's timeline is
  stopped while it listens to silence, and the words' timeline stops when
  the last word has landed: in the off-screen harness (indicative only) the
  card at rest went from 5% of a core to 0%, and a level update now
  redraws the meter alone (the card's body ran 348 times in 10 s before, 3
  after). With Reduce Motion words only fade, turns cross-fade, and
  nothing slides or scales. To VoiceOver the card is one group: the words
  are one element whose value is the text and which is not announced (the
  voice says it aloud already), the row's label and each button are read,
  and an incoming call, a call waiting, a missed call, a failed call,
  falling asleep and waking, and muting and unmuting ("Muted",
  "Unmuted") are announced once each. Read from the
  accessibility tree, not heard with VoiceOver (2026-12-11). The row's
  small meter is the only sign of listening: a ribbon of the last ten
  seconds of sound, and before it a wave that came forward when the call
  was quiet, were tried and taken out. The end button is a small red pill.
- (Until the controls rework of 2026-12-13, "Muted and paused" above; this
  bullet and the next describe the call before it.)
- Asleep, the card dims, a moon stands in for the meter, and a moon button
  beside the red pill puts the voice to sleep at once (stopping what it was
  saying or about to say) or wakes it (`VoiceCall.press`). A call
  that failed or ended has no moon button, nor a mic, nor the language
  pull-down. A wake
  phrase wakes the call the moment it is recognized, not when the turn ends;
  a turn that was only the phrase is answered "I'm here." on this Mac, with
  no call to the mind, and one with more is answered by the mind as usual.
  Before, waking waited for the end of the turn and then a reply from the
  mind: about two seconds before anything was heard.
- **Muted** (2026-12-12, asked for to talk to someone in the room
  mid-call). A mic button left of the moon, the same small capsule, mutes
  the call at once, as the moon puts it to sleep, and a second press
  unmutes it. Muted is asleep with a flag (`VoiceCall.muted`,
  `VoiceText.Quiet`): the same state (`State.sleeping`), the voice
  stopped, a turn under way dropped, the room ignored but for the wake
  phrase, a recording running on. Its own look: the mic lit and struck
  through (`microphone.slash.fill`, swapped with the system's replace
  transition), the same mic standing in for the meter, the label "Muted.
  Say “Hey Claude” to unmute", the card dimmed as asleep, and the card
  staying where it is: it never shrinks into the titlebar's call button,
  Wortel in front or not (`VoiceText.cardPlace`). The rules are in
  `VoiceText` and tested: the mic mutes and unmutes; the moon puts a
  call to sleep, a muted one too (the same state, now with the sleeping
  look, so it may tuck away); either wakes a call asleep; the mic is lit
  only muted and the moon only asleep (`quietStep`, `isLit`). The mic's
  tooltip and VoiceOver label say what a press does: Mute, Unmute, or
  Wake while asleep. Unmuted by a click (the mic, the titlebar's button,
  the menu bar) the voice says nothing aloud, unlike "I'm here." after a
  sleep: the label says "Unmuted" for 2 s and VoiceOver announces it. By
  the wake phrase it is a wake by voice, and the mind's note says it was
  muted. What Claude Code reports while muted is held, not woken for
  (`VoiceText.updateWakes`): the label's tooltip says there is news, and
  it is told on unmuting, as held updates are after a wake from the
  card. Talked to while muted, the card doesn't nudge with how to wake
  (`hintsWhenTalkedTo`): talking to the room is the point. A break the
  person asks for out loud (the `sleep` tool) is a mute too. Muting while
  ringing, starting, failed or ended does nothing, as the moon.
- **Words said just before the mute are answered** (2026-12-13, the
  owner's decision after a mute dropped 42 words said while a pause was
  waited out). A mute from the card, the titlebar's button or the menu
  bar with the user's words in hand (a turn begun and not yet ended)
  ends that turn at once (`VoiceText.muteTurn`, `VoiceListener.endTurnNow`):
  no pause, hold or Smart Turn wait, only recognition's catching up with
  the audio fed up to the mute (at most `recognitionLag`), so its last
  words are in it. It goes to the mind as any turn, with one sentence
  after it (`VoiceText.mutedTurnNote`: they hear the reply but can't be
  heard, so ask nothing now), and the reply is spoken while the mic is
  lit as muted (`VoiceCall.muting`, `VoiceCallCard.showMutedForReply`).
  Nothing the user says meanwhile acts: no barge-in, no duck, no turn
  (`muted ignored words=N` in the events), and once the reply is over
  the call is muted as ever (`afterSpeaking`, as a break asked for out
  loud), dropping what was said meanwhile. The events say `heard kept
  why=mute words=N` where a mute used to say `heard dropped`. Decided
  with it: a speculation on the turn is thrown away and the turn goes
  whole; a reply still being thought of for the turn before is taken
  back when this one ends, as when the user goes on while it thinks; a
  reply being spoken is interrupted by the turn, unless the words are
  only a nod, and words that turn out to be no turn at all (echo,
  fillers, a nod, none) leave the mute as it always was. The mic while
  the reply goes on unmutes, the reply untouched; the moon puts the call
  to sleep, which stops the reply, as a sleep stops any. The turn's own
  late words, handed on again, join it; nothing else heard while muted
  does. A mute with no words in hand, the voice speaking or not, and the
  moon, words or not, are as before.

  **Nothing said after the press reaches the mind** (a review of
  2026-12-13 found three ways it could). The listener keeps where in
  the audio mute was pressed, and from then until the call is unmuted,
  put to sleep or muted as ever (`forgetHeard`) drops every result whose
  sound began at the press or after, or runs on past it, by
  recognition's 0.05 s either way (`VoiceText.pastMute`): a guess of
  the turn's stretch read during the wait covers words said after the
  press, and the final the wait asks for ends at it. While the turn
  ends, the gate opening no longer carries it on and a late final no
  longer starts its pause again: only the wait for recognition ends it.
  Room talk after the press can't ride in as the kept turn's late words,
  as its results never get into a turn. Unmuted while that turn is
  still ending, hearing starts again once it has (up to a second of
  what was said meanwhile is lost). A kept turn that isn't one to
  answer (`VoiceText.keptTurnAnswered`: no words, fillers alone, a nod
  over the reply) starts no reply and tells the mind nothing
  (`muted not answered words=N`). An error from the mind while muted
  for a reply mutes the call as ever at once, as the reply would have
  (it used to leave the call thinking, the mute never carried out), and
  unmuting drops only the mute owed after the reply: a call-back the
  reply armed stays armed. A click on the titlebar or the menu is
  marked `unmute by=click` now, as the card's is. The call always hears
  back about the turn: it has a deadline of its own, 1.5 s from the
  press (`VoiceText.mutedTurnDeadline`, half a second past
  recognition's), at which it is handed on as it is whatever its wait
  does, and a turn forgotten or thrown away as echo while it ends calls
  back as not handed on, so a mute it should become is never lost.
  Muted again while that turn still ends, after an unmute, its end
  starts no hearing again (`VoiceText.keptTurnEndHearsAgain`): it did,
  and let go of the second press's cutoff. A result with no real time
  (NaN) is taken as past the press, and as before a cutoff.
- **What is said muted is never heard** (2026-12-12, after the owner's
  fifth call). Recognition runs on while muted or asleep, for the wake
  phrase, and the turn that was open when the card unmuted went on:
  twice in that call the owner muted, said something not meant for the
  voice, unmuted by the card, and it was sent (18 words, then 1; the
  events: `mute`, the user's sound, `unmute by=card`, then `turn end
  kind=normal`). Now the listener forgets what it has heard at each of
  these moments (`VoiceListener.forgetHeard`): a mute, a sleep (the
  moon, or the voice's own break), an unmute or a wake from the card
  (and the titlebar's button and the menu bar, which go the same way),
  and a wake by a session update. The turn under way is dropped, and
  every result whose audio begins before that point is dropped as it
  comes, late finals and guesses of a stretch still open
  (`VoiceText.heardBefore`, tested, with 0.05 s of slack for where
  recognition places a stretch's start). Pressing mute mid-sentence means
  "not for you": the turn in progress goes too, words still being
  finalised included. After an unmute from the card only sound from that
  moment counts; a stretch the user talks on into across the click is
  dropped until recognition ends it, as what was said muted must never
  get through. After a wake by the phrase, only what follows the phrase
  counts, as before (`VoiceText.afterWake`). The log: `turn: what was
  heard up to the mute|sleep|unmute|wake is dropped (N words)`, `heard
  dropped why= words=` in the events. A mute that becomes a sleep
  forgets nothing more: it was already deaf.
- The row's label keeps its room: the session's name after it is whole,
  a word fewer at a time, or left out with its gap (`TitleFit`). It was
  cut short to no fewer than 44pt until 2026-12-12, which in the owner's
  real call ("Listening" with a session's real name, "EN-US" beside it)
  was a few letters of the name and an ellipsis; the off-screen sheets
  had all used a four-letter name, so they never showed it. With the mic, a quiet label and the recording dot at 420
  wide, the name was drawn as a stray letter or two and the label was cut
  ("Muted. Say “Hey Claude” to un..."), rendered off screen 2026-12-12.
  The gap before the buttons is at least 16pt (it was 24). The name is
  one view throughout, so coming back it slides along the row as before:
  chosen among views, it flew in from the card's corner.
  Since the language pull-down (2026-12-12, "The card's language
  pull-down", below) the row gives way in a fixed order (`RowLabelFit`):
  the name first, a word at a time and then left out; then the label, its first
  sentence ("Muted" of "Muted. Say “Hey Claude” to unmute"), then a word
  fewer at a time with an ellipsis, never after a word like "to"
  (`VoiceText.labelForms`, tested). A word is never cut, and the name
  never comes back beside a label cut short ("Muted docs" read as one
  phrase). A label cut short has its whole text in its tooltip, and
  VoiceOver always reads it whole. Even the shortest form is never
  squeezed: it asks the row for its whole width. At 420 with the
  language circle, rendered off screen 2026-12-12 with every status in
  the code and a session named "Voice call speaking polish": every label
  fits whole but the muted and sleeping ones, which are "Muted" and
  "Sleeping"; Listening keeps "Voice call speaking…", "Sending to Claude
  Code" keeps "Voice…". At 560 the muted one fits whole too. "Preparing speech recognition…" has the room it had, as
  the language circle isn't there while the call starts.
- Each of the voice's tools that takes a moment shows in the row's label
  while it runs, in place of the state, with a symbol: "Sending to Claude
  Code" (a paper plane), "Typing for Claude Code" (a keyboard, a draft),
  "Checking on Claude Code", "Reading the session" and "Searching this
  call" (since 2026-12-11; only sends and drafts showed before), at least
  1.2 s, then the state again. Hanging up, sleep and a callback return at
  once and say what they do in a status of their own. Sending was a note
  under the captions with the whole message, and the card jumped taller
  with each send.
- **It speaks before a tool** (2026-12-11). The mind is told to say one short
  sentence of what it is about to do before any tool call, in the same
  reply ("I'll ask Claude Code to run the tests", never "done" before it is),
  and nothing after a tool that acts unless the result changes that; no
  filler, worded differently each time, and nothing before a direct answer.
  It used to call the tool first and speak after: a day's log (243 turns)
  had the mind's first words a median 1.4 s after the send and over 2 s in
  39% of turns, the slow ones tool turns. `VoiceText.pieces` holds a
  sentence back until more text follows it, and the sentence before a tool
  is the last text before it, so it would be heard only after the tool and
  the mind's next request (about 0.8 to 0.95 s, measured). When the stream
  says a tool call is starting (`content_block_start` with a `tool_use`
  block, `VoiceBrain.onToolStarting`), what is held is said at once
  (`VoiceCall.speakWhatIsHeld`), and again when the tool call itself comes
  in, in case it overtakes the stream. Measured with `claude` 2.1.346 and
  Sonnet 5.5 (2026-12-11, six turns): the tool block started 37 to 430 ms
  before the call reached the tool server, the words before it all in by
  then; checked again in the app's own `VoiceBrain` and `VoiceToolServer`
  against a stand-in `claude` that calls the tool at once: text, then the
  start, then the call, on the main thread. In the six turns, on two
  earlier wordings of the prompt, the mind spoke first on three of four tool turns (once a
  check went without), and said more after each of the three sends ("It's
  started"), once after checking on it; the wording was tightened after
  that, and the final one isn't measured. Not tried in a call.
- **A send waits to be heard** (2026-12-11, asked for after the owner's
  first call on the phase 1 build: the voice said "I'll ask Claude Code to
  say hello back", the message was typed and sent before any of that
  sentence had been heard, and "no, stop" came too late). A tool that types
  into the session (`ask_agent`, `draft_for_agent`, and any
  acting tool not listed) waits until everything the reply said before the
  call has been played to the end, then `VoiceText.cancelWindow` (0.7 s, a
  first value: about 0.3 s to react, 0.1 s of sound for the gate to open
  at the quiet threshold, heard up to a buffer, 0.1 s, late, and 0.2 s of
  margin; it was 0.5 s with none) more (`VoiceText.announcement`, one more
  input to `toolDecision`). Words the mind writes after the call don't
  lengthen it, and a call with nothing said before it runs at once, as
  before. The words before it are known once the stream has said the tool
  is starting (`VoiceBrain.toolStarts`); a call over the tool server that
  comes before that waits for it, at most `VoiceText.streamLeadLimit`
  (0.5 s), then goes on with the words come by then, so it can't go ahead
  of its own sentence (the stream led by 37 to 430 ms where measured). While it waits, phase 1's rules
  hold: a sound ducks (then pauses) or holds the reply and the tool waits for the
  verdict, words that take the turn stop it and the tool is refused ("Not
  sent: the user was still talking."), a backchannel or a cough lets it go
  on and the tool runs. `sleep` and `call_back_when_done` don't
  wait: what they do already waits for the voice to finish
  (`VoiceText.actsOnceSpoken`); `end_call` doesn't either, as it ends the
  call at once. The row shows the state while it waits
  ("Thinking", then "Speaking" through the sentence and the window), and
  "Sending to the agent" only once it goes. The cost: a request reaches
  Claude Code later by the length of its sentence plus the window, and the
  mind's next words come that much later too (the prompt already asks for
  none after a send). "I'll ask Claude Code to run the tests." took 3.3 s
  from being said to its last audio played, in a program running the real
  `VoiceSpeaker` against an offline engine in real time; with the window
  (0.7 s) that is about 4 s before the send. Not timed in a call: the timing
  line's `waited` says it.
  Every way the wait ends goes through `VoiceCall.settled`, the one place
  waiting tools are resumed: the sentence's last piece played
  (`VoiceSpeaker.onPlayed`, from the player's played-back callbacks) and
  then a timer at the window's end; a pause or hold ending (`onSettled`);
  the stream's tool start (`onToolStarting`), or a timer at its limit;
  the reply stopped, taken back or put to sleep (the stop marks its pieces
  over, `onPlayed`, and the turn is no longer wanted: refused); a new reply
  begun (`beginReply`); the mind's error (stopped, refused); the call's end
  (refused); a piece the synthesizer made no audio for (over at once: it
  goes). If the voice makes no progress (no audio made or played, not
  paused or held) for `VoiceText.stallLimit`, 3 s, while the sentence is
  unheard, a stalled synthesizer or audio device, the tool is refused and
  the mind is told the voice stalled before the user heard it, worded per
  tool ("Not sent" for a send, "Not typed" for a draft, so a draft isn't
  turned into a send). A timer at
  the window's end or that limit is armed on every wait while the reply is
  committed; while it is held or paused, the check of the sound ends that
  within 4 s (`confirmBargeIn`), so no tool waits for ever. Checked in
  the offline program: the mark is over when its audio has played and not
  moved by a later piece, a stop marks unplayed pieces over at once and
  wakes, and a device that stops rendering gives "stalled" 3.0 s after the
  last progress.
- While a tool waits after the words before it, nothing is made or played,
  yet the reply isn't over (`VoiceSpeaker.isInReply`). Those words count
  for the echo test (`recentlySaid` takes a reply in progress, not only
  while it plays), or their echo, recognised late, could be taken for a
  turn of the user's. A sound ducks the reply there as over the voice
  (`duck` and `pause` take a reply in a gap), so the waiting tool waits for the
  verdict; words that take the turn stop it, and a backchannel at the turn's
  end no longer goes to the mind as a turn of its own. A reply that
  finishes while paused there is over once resumed, as a held one is once
  released. Put to sleep in the gap, the mind is told what was heard, as
  over the voice (`VoiceCall.quietNow` asks `isInReply`; muted too).
- **The voice is audible only while sound comes out**
  (`VoiceSpeaker.isAudible`, 2026-12-11): the player running, not paused,
  with audio queued. It is the one source for
  `VoiceListener.setVoiceAudible`, through `onAudible`. It used to be set at
  a reply's first sound and cleared only at its end or a pause, so in the
  gap after the words before a send the gate kept its raised threshold
  (-32 dBFS, 0.2 s), a "no" at a normal voice opened nothing and the send
  went; a cough in the gap also set it back on over silence. In the gap
  each reader now sees the voice quiet: the gate opens at -42 dBFS after
  0.1 s; the echo rule uses the tail test, and an opening 0.2 s or more
  after the gap began (`voiceTailGrace`) counts as the user's, so words
  starting after it skip that test; `recentlySaid` still holds the reply's
  words played so far (it asks whether a reply is under way, not this);
  the `echo-result` lines say `voice=off` with `quietAt` where the gap
  began; the card doesn't read it and still says "Speaking". When the
  next piece plays it is audible again, which resets the opening the echo
  rule counts. Also quiet for a moment when the player runs dry inside a
  piece. The cost: the room's ring in the first moments of a gap can open
  the gate at the lower threshold, which pauses the reply and holds a
  waiting send until the sound is judged: about 1.4 s after it (the
  gate's close, 0.25 s of quiet, plus `recognitionLag`, looked at once
  that is over); not measured in a call. Checked offline against the real `VoiceSpeaker`:
  audible off at the moment a piece's last audio played, before the waiting
  tool is told, on again when the next piece played, and still off after
  a pause and a resume in the gap.
- The card starts in the bottom-left corner, 16pt in, unless it was left
  somewhere: not the top right, where the Mac's notifications come in, and
  not the top middle, where it began. Wherever it is, it grows only
  upwards. It can be dragged up to the menu bar: AppKit kept the window's
  top below it, and the window's top is the clear margin for the shadow, so
  the card stopped 40pt short (measured 2026-12-11); the panel no longer
  constrains itself (`CardPanel`), and the drag keeps the card's top at the
  menu bar at most.
- Wortel's menu bar item (`MenuBarItem`) has the call too: Start Voice
  Call with any session, from any app, without bringing Wortel forward;
  during a call its state and the session ("Muted" for a mute), Show Voice
  Call (Wortel in front with that session, and the card, out of the phone
  if it was hidden), Pause Voice Call or Resume Voice Call, Record This
  Call ("Recording a call", below), and End; ringing,
  Answer and Decline; with a missed call, Call Back. Beside the mark, the
  titlebar button's dot: green in a call or ringing, orange paused or
  muted, red missed.
- The titlebar's trailing corner has a call button (`VoiceCallButton`): a
  phone that starts a call with the session in front (as ⌃⌘T), filled with
  a green dot during one; paused, pause with an orange dot (the Mac's
  mic-in-use colour); muted, a struck-through mic with the same still dot
  as the running list's. During a call a click hides the card into it and
  shows it again ("The card while paused, and the controls", above, since
  2026-12-13; before, it put the call to sleep and woke it). Closing
  Wortel's last window hides the button (`../../docs/decisions.md`,
  2026-12-11) and the call goes on, the card out as it is: closing the
  window to keep talking is the point. Putting the call to sleep there,
  and a small pill standing in for the card, were each tried for a build
  and taken out.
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
  The tail rule then dropped short answers that repeat the question's last
  words: "yes, run it again", "run it again" and "again" after "Do you want
  me to run it again?", and "wait" or "stop" after a reply ending in them,
  for 3 s (found 2026-12-11; of 23 echo drops in a day's log, 19 came with
  the gate open). Now, once the voice is quiet, words skip the tail test
  only when both hold (`VoiceText.echoVerdict`): the loudness gate opened
  since its last sound (`VoiceListener.gateOpenedSinceVoice`), and the
  words' audio begins at or after where that opening's loud run began, less
  two of the gate's windows (`VoiceText.openingMargin`, 40 ms; it was two
  buffers, meant as 43 ms and in fact 0.2 s). The run's start, not the
  moment the gate said open: it needs 0.1 s of sound, so speech began
  before it. The words' start is the earliest start of the results the
  turn is made of. A new opening alone was tried first (885b65a6, the same
  day) and a review turned it down: recognition runs 0.3 to 1 s behind the
  audio, so words for the voice's last second arrive after it went quiet,
  and a cough opening the gate let them through as the user's. After "Do
  you want me to send it?", a late "send it" would have been taken for
  consent. Echo taken as consent is the failure this must never allow; a
  short answer dropped is only said again. A gate already open when the
  voice goes quiet doesn't count, nor one opening in its first 0.2 s
  (`VoiceText.voiceTailGrace`): the threshold has just dropped from -32 to
  -42 dBFS and the last of the voice, heard late through the microphone,
  can open it with a run that begins inside that last sound. 0.2 s is
  reasoned, not measured. Both ends are in the audio's own time: the
  opening's run start against where in the fed audio the voice went
  quiet (`VoiceListener.audioNow`: what was fed, and the time since). It
  compared when the main thread heard of each (fixed the same day), and
  heard of an opening up to a buffer late. Since the gate opens on 0.1 s of sound
  (2026-12-11; it took 0.4 s), the voice's last 0.1 s, heard a buffer late,
  can open it on its own: inside the 0.2 s, so it doesn't count, and an
  opening after it has a run that begins at most a little before the voice
  went quiet, which with the 40 ms margin leaves only a last word under
  about 0.1 s long inside it (with buffers it was any word in the last
  0.5 s). While the voice plays, nothing changed.
  **The cautious form, not measured in a call.** It rests on the note
  above that a guess carries one time, where its stretch began. Whether a
  result after a silence starts at the new speech or at the end of the
  result before it is not known. If it starts earlier, the words get the
  tail test as before (a short answer repeating the tail is dropped), the
  safe side. The `echo-result` lines (below) answer it. The echo log line
  says whether the gate had opened since (`openedSince`).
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
  (`VoiceCall.sleepHintEvery`), never on each word. Not while muted: the
  label already says how to unmute, and the person is talking to the room.
- Measured 2026-12-11 (`claude` 2.1.345, Haiku 5.5, Wortel's own
  `VoiceToolServer` and the brain in a test program): first words 1.0 to
  1.1 s after a turn with a tool call, 0.35 to 0.5 s after a plain turn in a
  running process, and 0.8 s for the first turn including the process's
  start. In calls on Sonnet 5.5 the same day, 0.4 to 0.9 s, and 3.6 to 3.8 s
  with a tool call. An interrupted reply's `result` comes back as
  `error_during_execution` and is not an error. Not `--bare`: it only takes
  an API key.
- **Warm before the first turn** (2026-12-11). The mind starts beside
  speech recognition, not after it (`VoiceCall.begin`, `async let`), and
  once its process is up it is sent a silent first turn
  (`VoiceBrain.warm`): the message `<warmup/>`, which the system prompt
  says comes from Wortel before the user has spoken, to be answered "ok"
  with no tool and never mentioned. Its reply isn't wanted, so nothing of
  it is heard, shown, timed or kept in the call's record, its tool calls
  are refused before they reach the call, and it doesn't count as having
  talked (`hasTalked`), so an unanswered ring doesn't keep the mind. A
  turn of the user's sent while it runs waits behind it rather than
  stopping it (`stopRunningTurn` never interrupts the warm-up): measured,
  a message sent 0.1 or 0.5 s after the spawn behind an interrupted
  warm-up was answered "ok", as a warm-up, while one queued behind a
  running warm-up got its own answer, 1.38 s after it was sent (0.54 s of
  it waiting for the warm-up). Both gave one `result` per message. A turn
  taken back while it waits there runs anyway, unheard, its acting tools
  refused. A carried-on mind isn't warmed again: it is warm. Nor is a
  call that opens by sending at once (a missed call returned, a waiting
  one switched to: `callBack`): it would only wait behind it. A ringing
  callback is warmed, as it has until Answer. The card says "Preparing
  speech recognition" while both start, and "Starting Claude" only when a
  kept mind ran out meanwhile and a new one is started after. Measured the
  same day with `claude` 2.1.346, Sonnet 5.5, the call's flags and a
  do-nothing tool server, time to the first words of a turn:

  | Process | First turn | Second turn |
  | --- | --- | --- |
  | Idle 3 s, cold prompt cache | 1919 ms (cache written) | 650 ms |
  | Idle 3 s, cold prompt cache | 861 ms (cache written) | 792 ms |
  | Idle 3 s, warm prompt cache | 743 ms | 623 ms |
  | Warm-up sent at the spawn, the turn 1 s after it ended | 675 ms (cache read) | |
  | The turn sent at the spawn (two runs) | 1182, 1268 ms | |

  The process had its tool server connected 0.14 to 0.16 s after the
  spawn, before any turn, so the slow first turn is not the process's
  start but its first request, which only a turn makes: hence the warm-up
  as well as the parallel start. The warm-up itself took 3.1 s to its
  first words when sent at the spawn. Speech recognition's prepare took 5
  to 132 ms in earlier logs (no download), so the parallel start gains
  little except on the first call of the day. Not timed in a call: the
  first reply's timing line against a later one's says whether it is
  within 0.3 s. How the warm-up ends on each way out: recognition failing
  ends the started mind; a call hung up, declined or replaced while it
  started ends the mind and stops recognition, and reports nothing, even
  if the mind or recognition also failed; the mind failing is ended where
  it started and reported once recognition is prepared; a kept mind that
  ran out meanwhile is replaced by a new one. A process that exited while
  recognition prepared, when nothing was wired to hear it, is found before
  the call begins and reported as stopped; and a turn sent to a process
  that is gone reports the same through `onError` instead of being
  written into nothing and waited on for ever (checked with a stand-in
  `claude` that exits at once). A `result` with no turn waiting for it is
  logged and ignored, as it would put every later reply one turn off; the
  other way, a lost `result`, has no sign that can't also be a slow
  request, so nothing guesses at it. With a stand-in that queues as
  `claude` did, a turn sent 0.1, 0.5 and 2 s after the warm-up got its own
  reply each time, with no interrupt written.

## Two tones: ready and hang-up (2026-12-13)

A call still opens without a word (`../../docs/decisions.md`,
2026-12-12), and now with a sound: a soft pair of notes rising (G5 then
C6, 0.29 s, peak about -18 dBFS, `VoiceText.callToneSamples(.ready)`)
once the microphone is really listening, and the same pair falling
(`.hangUp`) once a call that opened has closed. Made in code, a sine with
a little of its octave under a 12 ms attack, a decay and a 60 ms
raised-cosine release to exactly 0: no sound file, nothing new linked.

**Ready.** `VoiceCall.connect` starts the engine and then waits for the
microphone's first buffer (polled every 10 ms, at most a second; without
one the log says so and no tone plays), so the tone means "it hears you
now", not "it is about to". It plays through the voice's own player
(`VoiceAudio.playTone`): out of the speakers the call is on, measured by
the player's tap as the voice is, and in what voice processing takes back
out of the microphone. While it plays the call counts the voice as
playing (`voice audible`, then `voice quiet` in the events), so the gate
needs the louder level over it and the echo rules apply, as for the
voice. Hearing is not delayed: the microphone is fed to recognition from
its first buffer, tone or not. A word said over the tone is treated as
one said over the voice: recognition hears it, and the gate needs it a
little louder to open in those 0.29 s. Once it has played the player is stopped
again, so the first reply starts on a clock at 0 as before; if the voice
were to start in the 0.29 s, it plays on after the tone.

It plays once a call. A wake, a recogniser taking over and a change of
device go nowhere near `connect`, so they never play it again. A change
of device while it plays cuts it: the player is stopped before a rebuild
lets it go (stopped, it calls back; let go playing it may never), and the
switch's start sets the voice as audible only if the voice really is
(`VoiceSpeaker.isAudible`), so a tone that never said it ended can't
leave the first words after it judged as said over the voice (review of
2026-12-13). A call
Wortel rings, or one that returns a missed call or is switched to
(`incoming`), has no ready tone: it opens by saying what happened, which
says the same at once, and the tone would only put the voice later. A
call carried on within the half hour of the last (the kept mind) is a
new call with a new microphone, and plays it.

**Never heard on Bluetooth headphones, so later and longer
(2026-12-13).** The log said the ready tone played on every call that
day, 107 to 113 ms after the microphone started, and the owner, on
Bluetooth headphones, heard none of them. Read, not measured: headphones
move to their call profile as the microphone opens and drop the first
moments of what they are sent, and 0.29 s at -18 dBFS fitted inside
that. Now (owner's decision):

- **When.** `VoiceCall.readyTone` asks `VoiceText.readyTone` every 20 ms
  (tested): it plays only while the call is listening, with no switch
  under way (a start that failed and is tried again is a switch), and
  once the engine that runs now has handed over a microphone buffer. On
  built-in or wired output that is all, as before. On Bluetooth
  (`VoiceAudio.outputIsBluetooth`, the default output's transport) it
  also waits until 0.5 s of output has rendered
  (`readyToneBluetoothAfter`): the output node's render time, counted
  from its first reading after the engine's latest start
  (`VoiceAudio.outputRendered`). That is the nearest signal there is to
  sound actually going out: macOS has no route-change notification, and
  none says when headphones have settled on a profile, so the half second
  is a reading of how long the move takes, not a measurement; where the
  render time can't be read, the time since the engine started stands in.
  The limit is 2 s from the engine's latest start (`readyToneWaitsFor`,
  a switch's engine starts it again); past it, or once the call stops
  listening, the tone gives up its one chance: `call: the ready tone
  didn't play, nothing ready in time` or `..., the call was no longer
  listening`. It played: `call: the ready tone played, N ms after the
  engine started, Bluetooth`. Still once a call, still never for a call
  that opens speaking.
- **What.** About half a second, a bit louder: each note 0.32 s, the
  second at 0.2 s over the first's 0.12 s release, 0.52 s in all, a 15 ms
  attack, a strike decaying to a sustain of 0.55, peak 0.2 (about -14
  dBFS: under the ring's 0.35, and the voice, which comes near full
  scale; the voice's level in a call isn't measured here). The hang-up
  tone is the same code falling, so it is lengthened and raised the same
  way.
- **Its echo.** The call counts the voice as playing from the tone's
  first sample to the player's report that its last was played back
  (`dataPlayedBack`), so the raised gate and the echo rules cover the
  whole longer tone wherever the device's latency puts it.

The seam for a spoken "Hi", if one is ever wanted, is the tone's
completion in `VoiceCall.readyTone`: a line of the app's own there
(`VoiceText.ownLine`, said with `speaker.announce` as the wake's "I'm
here" is), after the tone and with the microphone already listening.

**Hang-up.** After `audio.stop()` in `end` and `fail`, the engine let go:
a plain `AVAudioPlayer` on the default output (the ring's way), kept in a
static until it has played. Every end of a call whose microphone came on
(gave its first buffer, the ready tone's test too; until the review of
2026-12-13 an engine that started was enough):
"hang up" in words (the mind's `end_call`), the card's button, the menu
bar, a failure (a change of device given up). Not for a ring declined or
missed, or a call that failed before its microphone came on: those never
opened. Not for End & Answer either (2026-12-13): the next call opens at
once and would only wait for the tone to let go of the headphones. It is
the ready tone's code falling, so since the ready tone was lengthened the
same evening it is 0.52 s at peak 0.2 too. Wortel quitting ends no call, so it plays nothing.

**The ring.** `VoiceCallback.playRing` already sounds (2026-12-11): two
soft two-note chimes every 3 s (`VoiceText.ringSamples`, peak 0.35), unless
a Focus is on. Nothing about it changed.

**Checked** (2026-12-13), without a call: the tones rendered at 16, 44.1
and 48 kHz are 0.29 s, peak 0.125 (-18 dBFS), finite, unclipped, start at
0 and end within 0.001 of it, the first rising and the second falling
(`testTheCallTonesAreShortSoftAndEndInSilence`). The ready tone was
mixed at -34 dBFS (echo level) 0.1 s into the first 12 s of each of the
owner's 15 recordings, with `voice audible` and `voice quiet` around it
in the events, and each copy replayed with and without it through each
recogniser (speech recognition, Dictation, Nemotron; 45 pairs): no gate
opening in the tone, no turn from it, the same number of turns and words
per turn in 43 of 45. But the words came out different in 4 of the 45,
the same way on each of three runs, where the copy without the tone gave
the same words every time: twice the first turn's first word (one
replaced, one added before it, in turns starting 2.5 and 3.7 s after the
tone), twice a word later in a turn. At -40 dBFS the same four still
differ, so the recognisers' first words move with any small change at
the start of the audio, not only with a sound they take for a word.
Whether that happens in a call, where the tone always comes before the
first word, only calls can say.
Not checked: the tone in a call, its loudness against a real voice, and
the echo it leaves on each device. The longer tone (2026-12-13) is
checked by the tests only (0.52 s, peak 0.2, silent ends, the sustain,
when it may play); whether it is heard on Bluetooth headphones, and
whether its echo stays out of the gate, only a call shows.

## The speech engine (2026-12-12)

What makes the voice's sound is behind a protocol of the app's own,
`VoiceSpeechEngine` (`Wortel/Voice/VoiceSpeechEngine.swift`), so another
engine can take Apple's place. The speaker asks it for one piece at a
time (`make`, with the text already `VoiceText.speakable`), and it hands
back, on a thread of its own and in order, buffers in its own format
(mono float at its own rate), word marks if it has them (a frame of its
own audio and where the word ends in the text), and an end, once, which
may say the piece couldn't be made. `cancel` stops it at once; what was
already on its way is dropped by the speaker's generation, as before.
Everything after that is the speaker's and the same for every engine:
the chunker and resampling to the player's format, the cushion, what was
heard, the captions, `recentlySaid`, `timeLeft`.

Apple's synthesizer is the first engine (`AppleSpeechEngine`), and taking
it behind the protocol changed nothing: the same chunks, sample for
sample, and the same word marks, frame for frame, for five pieces in
English (Ava Premium) and Dutch (Xander), made the old way and the new
and compared (2026-12-12, a harness outside the repository running the
code before and after side by side; the synthesizer is deterministic, two
runs the old way were identical too).

## Supertonic 3, a second voice (2026-12-12)

A second engine: Supertone's Supertonic 3, run
on the Neural Engine through FluidAudio (`Wortel/Voice/VoiceSupertonic.swift`,
the choice in `VoiceSpeaking.swift`). It sounded best of the voices tried
in Dutch and well in English. Apple's voice was the default until
2026-12-16; since then a call with no engine chosen speaks with
Supertonic once its model is here and checked ("The voice's download",
below).

**Choosing it.** Settings, Voice, Speaking: the Engine row picks Apple or
Supertonic 3. With Supertonic chosen, the row under it is its model's:
"Not downloaded", its size (222 MB) and a link to its licence, and
Download. Nothing is fetched until Download is clicked; choosing the
engine only chooses it. Then a bar with the megabytes and Cancel (a
spinner until the first count), Preparing with a spinner while Core ML
sets it up, and "Downloaded" with Remove, which puts the folder in the
Trash and leaves the engine chosen, to be downloaded again. A failure is
"Stopped", with the reason as the row's line (the connection, or that it
couldn't be set up), Try Again and Remove. The Voice row under it lists
Supertonic's ten voices, named Female 1 to 5 and Male 1 to 5 (the model's
F1 to M5 presets have no names), one voice for every language, as a
person sounds the same in each; for a language Supertonic hasn't got it
lists Apple's and says Apple's voice speaks it. The call's menu (the
card's language pull-down) follows the same engine: Supertonic's voices when the call has it,
Apple's otherwise. Drawn off screen in every state, light and dark, and
looked at (2026-12-12); not clicked.

`VoiceSpeaking` holds it: the engines (id, name, a one-line note, download
size, licence line and link), the chosen one in UserDefaults
(`VoiceCallSpeakingEngine`: `apple` or `supertonic-3`), Supertonic's voice
(`VoiceCallSpeakingVoice.supertonic-3`, F4 unless set, F1 before
2026-12-16; Apple's stay
`VoiceSettings.voice(for:)`, one per language), and the model's state:
not downloaded, downloading with a fraction, preparing, ready, or failed
with a reason. From the command line, with the Debug build's bundle id:
`com.gielcobben.Wortel.dev`, or `com.gielcobben.Wortel` on a Mac that
shares its data folder with Debug builds (`docs/building.md`), as below:

```sh
defaults write com.gielcobben.Wortel VoiceCallSpeakingEngine supertonic-3
defaults write com.gielcobben.Wortel VoiceCallSpeakingVoice.supertonic-3 M1   # optional
defaults write com.gielcobben.Wortel VoiceCallSpeakingEngine apple             # Apple's, whatever is downloaded
defaults delete com.gielcobben.Wortel VoiceCallSpeakingEngine                  # the best one ready
```

The download is still asked for (the welcome's Download Voice, or
Settings): a call that starts with Supertonic chosen and not downloaded
fetches nothing and speaks with Apple's voice (the log says so). One
whose download ends during the call speaks with it from the next reply
("The voice's download", below).

**In a call, changing things.** A language chosen on the card's menu
(`VoiceCall.chooseLanguage`) reaches the speaker between replies
(`speak(in:)`): Apple's voice for it, and the same Supertonic model told
the other language, or Apple's for a language it hasn't got. A session
whose language is Dutch, with Supertonic chosen, speaks Dutch with
Supertonic from its first reply after the load. A Supertonic voice chosen
on the menu is the voice for every call from then on, and this call's from
its next piece: the voice's style, a small file, is read off main and
swapped in, the model staying loaded (`VoiceSupertonicEngine.use`). One
chosen while the model loads is taken when it has.

**The model.** `FluidInference/supertonic-3-coreml` on Hugging Face, pinned
to revision `2b5b939dfa1bca362c5212dcafeb8aadde90b1bc` (in
`Wortel/Voice/VoiceModels.swift`, with Nemotron's and Parakeet's, all set
in FluidAudio in one assignment: two models each adding their own, from
two threads at once, could lose one): FluidAudio's
int6 Neural Engine variant (its default since it loses no words on 110
character chunks, where int4 did), the shared encoder, duration predictor
and vocoder, `tts.json`, `unicode_indexer.json` and the ten voice styles.
209 MB on disk (214,428 KB measured), about 222 MB to fetch, of a repository
of 3.15 GB. It lives in the data folder, `voice-models/supertonic-3`
(`~/Library/Application Support/Wortel/voice-models/supertonic-3`, or
`Wortel Dev`), never in `~/.cache`. FluidAudio downloads the files
(resuming a `.partial`, refetching a file whose size is wrong); then
Wortel loads them and makes a sentence, timed, and only if it has sound
and took no more than half as long as the sound (`VoiceText.runsTooSlowly`)
does it write `wortel-ready` with the revision in it. A slow sentence is
made again, two seconds later, up to three in all (`VoiceText.readyCheckTries`),
and the fastest counts: a build running beside it can make one slow. Slower
every time, the mark
says so (`VoiceModels.Mark`), the engine isn't used, and the row says it
runs too slowly on this Mac right now, which a nearly full disk can
cause, with Try Again (2026-12-12; measured: the sentence's 3.3 s of sound
in 45 ms on the Neural Engine, 130 ms on the CPU alone, so only a Mac in
real trouble is turned away). The engine is used only with a ready mark, so a download that stopped, failed or was cancelled is
never half used: the next try goes on from what is there. Measured
2026-12-12 on this Mac: 8.7 s to fetch, 7 s to prepare (Core ML compiling
for this Mac), and a cancel at 31% left it "not downloaded" with no mark,
the next try finishing from 50%. Remove puts the folder in the Trash and
goes back to Apple's voice.

**A call.** As a call begins (`VoiceCall.begin`), the chosen engine is made
and loads off main, beside recognition and the mind: 159 ms with Core ML's
compiled cache warm, including a word said to warm it. Until it is ready a
reply is Apple's; a reply that begins with it ready is Supertonic's to its
end, so a reply is never in two voices. When the call ends (`end`, `fail`)
the model is let go. The call's language is set on the engine when the
speaker is made; a language the model hasn't got means Apple's voice for
the call, with a line in the log. It has 31: all the call's main ones.

**A piece.** Supertonic makes a piece whole, not as a stream: 42 to 100 ms
for 24 to 126 characters, warm (Apple's first buffer: 10 to 80 ms warm,
1.2 s the first time in a process). Longer than 110 characters, FluidAudio
splits it and joins the parts with 50 ms, which the model surrounds with
its own quiet, up to 0.9 s measured. Its pieces also start with 275 to
460 ms of quiet and end with 310 to 610 ms. So each is tightened first
(`VoiceSamples.tightened`, tested): 20 ms kept before the first sound, 200
ms after the last (Apple's own end, and what `breakInTail` counts on), and
any pause inside cut to 250 ms. Sound is a 5 ms window peaking at -60 dBFS
or more: the model's quiet is -94 to -102, its soft "f" and "h" pass -60
30 to 70 ms before their vowel, and the breath at its end sits at -55 to
-65. Then it goes into the chunker as Apple's does, 44.1 kHz in. Pieces are
made one at a time while earlier ones play, so one ready ahead is enough:
a piece takes at most 150 ms to make and every one measured plays for over
a second. No gap between pieces but their own 200 ms and 20 ms.

**Text.** `VoiceText.speakable` runs first, as for Apple. Then, for this
engine only, `VoiceText.spelledOut` writes as words what it misread when
its samples were read back (Parakeet v3, 2026-12-12): times ("9:30" was
"39" in Dutch), versions ("0.18.7" was "19.7"), a number of three digits
or more ("1234" was "134", "123" was "133": now in words with
`NumberFormatter`), thousands separators, "ms", a file name's dot, and
"e.g.", "bijv." and the like. Since a review of 2026-12-12 it leaves
alone what it read wrongly the other way: the dots of an abbreviation of
a letter or two a part ("U.S.", "a.m.", "Ph.D.", "v.d.", which came out
"U dot S"), and digits glued to letters ("sha256", "ES2022", a commit
hash, whose digits came out in words in the middle). A file name or a
domain still gets its "dot". The piece's text is unchanged, so captions and
what was heard count in what the card shows. Still read wrongly, not fixed:
English words inside Dutch are read the Dutch way ("main" as "mijn",
"build" as "beeld", "branch" as "branche"); "src" is read as a word;
"README" in Dutch. Supertonic's own front end turns `/ # _ |` into spaces,
"@" into "at", and drops emoji. A character it doesn't know is masked;
Dutch spelled-out numbers came with soft hyphens, which made a piece
silent, so they are taken out.

**What was heard.** It gives no word marks. A piece made whole has its
words placed instead (`VoiceText.estimatedWordStarts`): its speech, all
but the 20 ms and 200 ms kept, shared out by characters, a word's comma or
full stop inside the piece counting two more. Read as marks are, a word
counts as heard 0.15 s into it, and the captions go word by word with it.
Measured against Apple's marks (136 words, English and Dutch): when a word
counts as heard is off by 150 ms at the median, 424 ms at the 90th
percentile and 793 ms at most, mostly late, so it says less was heard
rather than more. The share of characters it replaced was 322, 682 and
1520 ms. Not measured on Supertonic's own audio, which has no truth to
hold it to. A piece cut while still being made keeps the old share.

**Cancel and failure.** A cut cancels the engine with the speaker's
generation: the piece is claimed once, under a lock, by its result, its
2 s timeout or a cancel, whichever is first, and nothing of a claimed
piece is handed on. Measured: cancelled at 0, 10 and 30 ms into making,
no buffer and no end arrived after. A piece that fails, times out or has
no sound is made by Apple's voice instead, and the log says
`voice: supertonic-3 couldn't make a piece (failed)` (or `timed out`,
`no sound`, `not loaded`). The call never goes quiet over the model.

**Release.** Linked, as in Debug, since 2026-12-14, with its resource
bundle. Until then a release compiled the package but didn't link it and
removed the bundle (`docs/building.md`); linked, it adds about 48 MB to a
universal binary (measured 2026-12-12).

**Licences.** This is diligence, not legal advice.
- FluidAudio is Apache-2.0: a copy of the licence and its notices with
  what is distributed. Every build links it since 2026-12-14, a release
  included, and `THIRD-PARTY-NOTICES.md` carries the licence and the
  credits, which travel in the app's `Contents/Resources`. Linked with it: fastcluster (BSD-2-Clause), FluidAudio's
  `text-processing-rs` (Apache-2.0, with Apache-2.0 and MIT parts), and
  the code of its Japanese frontend, ported from cutlet and num2kana (MIT,
  both notices in `THIRD-PARTY-NOTICES.md`), which Wortel doesn't call.
  FluidAudio's resource bundle of LuxTTS pronunciation data (espeak-ng,
  GPL-3.0-or-later; FrequencyWords, CC-BY-SA-4.0) is removed from every
  build by a build phase ("No LuxTTS data", 2026-12-14): only
  `LuxTtsManager` reads it (through `LuxTtsG2p`, the one user of
  `LuxTtsG2pResources.bundle` in FluidAudio 0.18.7's sources), nothing
  else in FluidAudio makes one, and Wortel names no LuxTTS type.
- The weights are Supertone's, under BigScience OpenRAIL-M (2022-08-18),
  converted by FluidInference. Wortel doesn't ship them: the person's Mac
  fetches them from Hugging Face when they choose the voice. Paragraph 4
  (keep the use restrictions in any licence you distribute under, give a
  copy of the licence, mark modified files) binds whoever distributes; a
  download on the person's behalf is likely not that, but it is not settled here.
  Paragraph 5 binds Wortel either way: it must require its users to keep
  to the use restrictions of Attachment A. So the engine's entry carries a
  licence line and a link to the licence at the pinned revision, to be
  shown before the download. Paragraph 6: Supertone claims nothing in what
  is said with it. Paragraph 7 lets Supertone restrict use of the model
  by an update; a pinned revision doesn't change that.

## Recording a call, and replaying its turns (2026-12-11)

To judge the turn rules on real turns, and Smart Turn after them (the
plan's step 6), the owner can record a call and replay it through the
real gate and turn end. Debug builds only, though the call itself ships
(2026-12-14): it is a developer's tool, and a release has no Record This
Call item to start one. Old recordings are swept at launch as well as at
a call's start, so a Mac that stops calling still loses them on time.

- **Turned on by hand, for one call.** Record This Call, with a
  checkmark, in the menu bar item's call section
  (`VoiceCall.setRecording`), while the call is on and awake (listening,
  thinking or speaking). Every call starts unrecorded and nothing about it
  is stored. On starts a file there; off closes it, and on again starts
  another. It goes on through sleep and waking, and a mute and an unmute (2026-12-12: it used to end
  at sleep, and the owner's failed wakes that morning weren't in it), and
  can be unticked asleep. The call ending, failing, a hang-up and End &
  Answer end it (`VoiceListener.stop`), and so does a quit: the call isn't
  ended at a quit, so the recording waits for its writer at
  `willTerminate`, 2 s at most.
- **The person sees it** for as long as it lasts: a small steady red dot in
  the card's row, beside the meter, whatever the label says (Speaking, a
  tool, a status, asleep), and the label says "Recording this call" where
  it would say Listening. The label's tooltip says it is kept on this Mac
  for 30 days and never sent anywhere; asleep the label is the sleeping
  one, and its tooltip opens with "Recording this call." (the dot's own
  tooltip says it too). VoiceOver reads ", recording this call" after the
  row's label, and the start and the stop are announced.
- **What is recorded** is what speech recognition is fed, as it is fed it:
  the microphone after voice processing (echo cancellation), its first
  channel, converted by the listener's feeder to the analyzer's format
  (`SpeechAnalyzer.bestAvailableAudioFormat`), handed to the recorder in
  `Feeder.yield` right after the analyzer has it. Mono, at the analyzer's
  rate, 16-bit integers or 32-bit floats as the analyzer takes them, in a
  CAF file. Not the voice itself: what echo cancellation left of it is
  there, as recognition heard it. The gate in a call measures the
  microphone's own buffers before that conversion; a recording at 16 kHz
  has nothing above 8 kHz, so its windows' loudness can differ a little
  from the call's (a click's most). The replay says how near its gate
  came to the call's.
- **Where**: the data folder (`DataDirectory`: `~/Library/Application
  Support/Wortel Dev` for a Debug build on its own folder, `.../Wortel` on a
  Mac whose Debug builds share the usual one), in `voice-recordings/`, as
  `<date>-<time>.caf` (`2026-12-11-143012.caf`, `-2` after it for a second
  in the same second), `<date>-<time>-events.txt` beside it, and since
  2026-12-13 `<date>-<time>-voice.txt`, the voice's own words (below). A disk
  that refuses a write ends that file's writing, logged, and the call goes
  on: the events file used the old `FileHandle.write`, which takes the app
  down on a full disk, until 2026-12-12. Never in
  the repository, never in a temp folder, never sent anywhere, and no
  telemetry. Removed once 30 days have passed since it was last written, at
  the start of every call (`VoiceRecorder.sweep`, `../../docs/decisions.md`):
  only files named as a recording's (the three above), so a marks file
  beside one stays.
- **The voice file** (`<date>-<time>-voice.txt`, 2026-12-13, the owner's
  call: this Mac only, Record This Call only) is the one file of a
  recording that holds words: what the voice said. A `#` header, then one
  line a piece: the seconds into the recording it began to sound and
  stopped, `said` or `cut` (stopped part way), and the piece's text on one
  line (`VoiceSpeaker.onPieceSounded`, `VoiceListener.noteVoice`,
  `VoiceRecorder.noteVoice`). Its start is its end less how long it
  played, so a piece paused for a sound in the middle starts later here
  than it did. Written on the recorder's queue as the events are, closed
  with them, swept with them. It is there to judge echo against: the
  replay counts how many words heard with the gate shut over the voice
  were among what the voice was saying ("Replaying it"). The user's own
  words are in no file: the recording is their sound, never their text.
- **The events file** has one line an event: seconds into the recording,
  the event, and its numbers. No words of the call: counts, times and
  fixed words, as the log. The lines:
  - `setup rate= pause= scale= language= recogniser= turns= bits=` (at 0;
    `turns=hold|wait|smart` since 2026-12-13, which rule ended turns;
    `recogniser=speech|dictation` since 2026-12-12, and a recording
    without it was heard by speech recognition), and
    `buffers seconds=` (the first buffer's length);
  - `recogniser speech|dictation language=` when the language was changed
    mid-call from the card's language pull-down ("Hearing", below), at the buffer the
    new recogniser heard first;
  - `gate open run= voice=on|off` (the sound began `run` before) and
    `gate close quiet=` (the quiet began `quiet` before), at the gate's own
    place in the audio;
  - `turn end kind=normal|late|empty words=N by=rule|smart|hold|fillers
    wait=done|limit|none` (`empty`: the pause ran out with no words,
    nothing handed on; `by`, since 2026-12-13, what timed the pause that
    ended it: the word rule, Smart Turn's longer wait, a hold, or a turn of
    fillers alone; `wait`, since 2026-12-13 too, how the wait for
    recognition after it ended: caught up, ran to `recognitionLag`, or
    none was needed);
  - `voice audible`, `voice quiet` (`VoiceSpeaker.isAudible`);
  - `duck`, `pause`, `resume`, `stop gate=open|shut` (the voice stopped by
    the user; the gate since 2026-12-13);
  - since 2026-12-13, for the scorecard (below): `reply kind=turn|update|…`
    (a reply of the mind's begins, `VoiceCall.beginReply`), `reply taken
    back why=wentOn|late`, `echo turn words=N` (a whole turn dropped as the
    voice's), `update queued` and `update held` (muted), `callback armed`,
    `mind error`, and `recognition ended why=fell-behind|other`;
  - `speculation started by=final|quiet`, `speculation kept`,
    `speculation thrown why=`;
  - `echo dropped words=N`;
  - `sleep`, `wake by=voice|card`, and `asleep ignored words=N
    greeting=yes|no name=yes|no` for each turn heard asleep that didn't
    wake it (its shape, `VoiceText.wakeShape`); a mute is `mute` and
    `unmute by=voice|card` (2026-12-12), its ignored turns the same
    `asleep ignored` line, and a mute the moon turns into a sleep `sleep`.
    The log has `sleep: muted`, `sleep: unmuted by voice|from the card`,
    `sleep: a mute became a sleep` and `sleep: muted, a session update is
    held`. The replay reads none of these;
  - `level turn median= peak= windows=` at a turn's end: how loud the
    microphone's windows were while the gate was open for it, in whole
    dBFS; `level shut median= peak= windows= voice=on|off words=N` for
    words heard with the gate shut, over the voice or begun after the
    gate's last close, over the windows of the result's range (a guess's
    range is its whole stretch, so its peak says more than its median).
    Measured only (2026-12-12), to choose the gate's levels from calls;
    the same in the log, `level:` lines. `level turn` also gives `p90=`,
    the turn's level for the user's (below, "The gate knows the user");
  - the user's level: `level user known user= floor= turns=`, `level user
    reset`, `level kept sound loudest= user= margin= voice=on|off
    acted=yes|no` (a sound the floor kept out, or watching only, would
    have: `acted=no`), and `level words peak= user= margin= words= from=
    to= in|out|would-out` for each lot of words heard with the gate shut
    and the voice quiet once the level is known (`would-out`: watching
    only, they would have been dropped and were kept);
  - `turn silent` (the mind answered with `stay_quiet`), `update finish
    left=N` and `update broke in left=N` (a session update while the
    voice spoke: it lets the reply finish, or stops it at a sentence's
    end, N characters left);
  - `turn hold sent by=card` and `turn hold closed by=words` (a held turn
    sent at once, by a click on the card's line or by "that's it");
  - `heard dropped why=mute|sleep|unmute|wake words=N` (what was heard up
    to a mute, a sleep or a click back is forgotten, "Muted" above);
    `heard kept why=mute words=N` (a mute with words in hand: they are
    answered) and `muted ignored words=N` (a turn said while muted for
    that reply);
  - `turn trailed off` (a hold ran out on unfinished words) and `trailed
    off sent`, `turn dropped fillers words=N` and `turn fillers trailed
    off words=N` (`VoiceCall.turnOfFillers`);
  - Smart Turn's (below), all at the close they are about:
    `smart p= ms= wait= asked= heard=` (its answer: the prediction, the
    wait from the ask, the ask from the close, in ms), `smart pause
    wentOn= would= why= late= cutoff=yes|perhaps|no` (the user went on)
    and `smart turn ended= rule= would= why= late= cutoffs= held= by=`
    (the turn ended), `would` the pause as deciding would have timed it,
    `rule` the call's own pause, a hold's when `held=yes`
    (`smartTurnHolds`), Smart Turn's longer wait's when `by=smart`
    (`smartTurnWaits`, 2026-12-13); and `smart wait p= pause= rule=` where
    that longer wait was taken;
  - `end seconds= dropped=` when it closes.
  The gate's lines are at the place the gate found; the rest at the moment
  the main thread acted, placed in the audio by `VoiceListener.audioNow`
  (what was fed, and the time since, so up to a buffer late). The lines
  are in the order they were written, not always in time order.
- **Threads.** The feeder hands each buffer to `VoiceRecorder.take` on the
  audio thread, which copies it into a ring made once (10 s), under a lock,
  and wakes a serial queue of its own (`VoiceRecorder.queue`) that owns the
  files: no allocation and no wait on the disk on the audio thread. A full
  ring drops the buffer, counted and logged once, and it is written later
  as silence of the same length, so the file's time stays the fed audio's
  and memory never grows (`macos/AGENTS.md`, main-thread only).
- **The log**: `recording: started, 16000 Hz, 16-bit` and `recording:
  stopped, 61.3 s, 1962000 bytes, 0 buffers dropped`, at `.notice`, no
  path; `recording: the disk fell behind, audio is dropped and written as
  silence` once if it does.
- **Checked** (2026-12-11) with a program driving the real `VoiceRecorder`
  from a background thread with synthetic 0.1 s buffers: in real time and
  ten times faster, in 16-bit and float, the file opens in `afinfo` as
  CAF, mono, 16 kHz, as long as what was fed to the sample, 16-bit samples
  back exactly, and a click put in at 3.25 s lands on the sample where an
  event noted at the same moment says; start, stop and start again make
  two whole files; with the writer stalled 14 s while 30 s were fed at
  twice real time, 162 buffers were dropped and counted, the file was
  still 30 s long with 16.2 s of silence for them, and the process grew by
  nothing; stopped while buffers kept coming, the file ended whole at the
  stop; a terminate notification closed it before the post returned; even
  a process killed mid-write left a CAF `afinfo` reads. The sweep took
  files 31 and 30 days old and kept those of 29 days, a marks file and a
  file of another name. Not yet recorded in a real call.

### Replaying it

`scripts/replay-voice-turns.sh <recording.caf> [--gate-only] [--marks
<file>] [--pause short|normal|long] [--words] [--smart] [--recogniser
speech|dictation|nemotron] [--language <id>] [--models <folder>]
[--rules]` builds `scripts/replay-voice-turns.swift` with the app's own
`VoiceText`, `VoiceAudio`, `VoiceListener` and recognisers (no copy of a
rule), as a Swift package against the FluidAudio version `project.yml`
pins (the first build fetches and compiles it, a minute or two), and
prints, a turn a
line, when the gate opened and closed and where the turn ended, in the
recording's seconds, and how long after the last sound. It reads the
events file beside the recording for the voice's sound (over it the gate
takes -32 dBFS), the pause setting, the language and the buffer length,
and says how many of the call's own gate changes its gate found within
0.06 s, with the call's own turn ends. `--pause` replays another setting.
In full mode it also takes the call's `mute`, `sleep`, `unmute by=click`
and `wake by=click` events (`by=card` before 2026-12-13, when the
titlebar's and the menu's clicks were marked so too) and has the
listener forget what it heard at each, as the call does (2026-12-12),
and a `heard kept why=mute` ends the turn at once as the call has it
(`endTurnNow`); a turn that ends while muted or
asleep is printed as heard then, which the call ignores unless it holds
the wake phrase.

- **`--gate-only`**: the gate, fed the audio window by window as the
  microphone's tap measures it (`VoiceAudio.windowLoudness`), its change
  heard at the end of the buffer it was in, and the pause that ends a turn
  timed from then (`VoiceText.pauseToEndTurn` of a turn that sounds
  finished, times the setting). No recognition: every sound is a turn, no
  turn waits for recognition, and the longer pause after "and" or a comma
  is never taken. A few seconds for a long call, and no permission.
- **Full** (the default): the real `VoiceListener`, fed the recording a
  buffer at a time in real time from a thread of its own, as the tap feeds
  it, with the voice's sound set when the events file says; the gate's
  lines and the turn ends come from the listener itself (`onMark`, the
  same lines a recording's events are). Real time because the listener's
  waits are timers on the clock: a ten-minute call takes ten minutes. It
  gives recognition the fixed hints (Claude Code,
  Claude, Wortel); a call adds the session's name and folder, which are
  not recorded. `--words` prints each turn's words, to the terminal only.
  `--recogniser` and `--language` hear it with another recogniser or in
  another language than the events file says (by default what it says,
  and speech recognition for a recording from before 2026-12-12, or with
  no events file, in en-US). `--rules`, with `--words`, prints under each
  turn what the word rules make of it: a wake, a stop, fillers alone, a
  backchannel, a closing phrase, words that sound unfinished, and what
  the turn ends with: for checking a language's word lists against what
  a recogniser writes ("Hearing", below). `--recogniser nemotron` hears it
  with Nemotron ("Nemotron", below), from the model in the data folder or
  under `--models <folder>` (the folder holding
  `nemotron-labs-unified-asr`), and says how long it took to load;
  `--recogniser parakeet` the same with Parakeet ("Parakeet", below),
  `--models` then being the folder its files are in. `--results <file>`
  writes a line for every change of the turn's words: final or guess,
  how many, whether the voice was audible and the gate open, and what
  the call would do with them over the voice (`VoiceCall.wordsArrived`
  less its echo test, which needs what the voice said), then the words;
  with Parakeet, also each result it hands on with its words'
  confidence. The file holds what was said, so it stays beside the
  recording. Under
  each turn `--words` also says what a speculation on its words would
  have come to (`VoiceText.speculationStep`): `kept`, or `thrown` as
  `revised` (the words changed after the pause) or `wentOn` (the user
  went on), up to `speculationsPerTurn` a turn. It counts every pause
  the listener calls probably finished, so it is the most a call would
  have started, not what one did.
  It asks for no permission and checks none: it was run on 2026-12-12 on
  a 218 s recording from a plain shell, Speech Recognition's status
  undetermined, and `SpeechAnalyzer` ran. Where the permission was
  refused it hasn't been tried.
  The seam is the one a call already has: `VoiceListener.hear`, which the
  microphone's tap calls with each buffer and its windows' loudness, and
  which takes a file's buffers the same way. All it needed was
  `VoiceAudio.windowLoudness` no longer private, and `onMark` to read the
  gate's changes and the turn ends; neither changes what a call does.
- **`--smart`**: Smart Turn as well. The wrapper compiles
  `Resources/SmartTurn.mlpackage` (into the temp folder, again only when
  it changed) and the app's own `VoiceTurnDetector` runs it. Under each
  turn it prints each pause the model judged: `smart at the close 11.780:
  p=7 (3 ms, 3.42 s heard), policy 3.000 s (incomplete)`, the pause timed
  as deciding would (`VoiceText.smartTurnEnd`, the answer in after the
  prediction). Then the turn ends the policy would have made, and with a
  marks file the marks are counted twice, for today's rule and for the
  policy. A recording at the model's 16 kHz only. In `--gate-only` it asks
  at every close the gate hears, on the turn's audio from its first sound
  (less 0.2 s) to the close, the turn being today's rule's as in a call;
  with no words every sound is taken for speech whose words sound
  finished, so the model alone decides the policy, and it is asked about
  coughs and keys a call never asks it about (it waits for words). In
  full mode the listener judges as in a call and its `smart` events are
  read back.
- **The user's level** (`VoiceText.UserLevel`), in both modes, as `level
  at` lines among the turns. `--gate-only` prints every sound: its loudest
  window, the user's level then, the level it had to reach, and `in` or
  `KEPT OUT`; with no words, a turn counts towards the level when the call
  ended a turn with words within its sound and 1.5 s after it (the events
  file). Full mode takes a turn with words as sent when the call ended
  one with words within 1.5 s of it (a call sends fewer than it hears: no
  echo, none heard asleep), and prints the listener's own
  `level` events: each sound kept out, and each lot of words with the
  gate shut, `in` or `out`.
- **The marks file** is written by hand after listening: a time a line in
  seconds (or minutes:seconds) where you paused mid-thought, `end` after
  the time where a turn really ended, `#` for a comment:

  ```
  12.4          so I want to... (paused)
  31.0 end
  1:02.5 pause
  ```

  A mark belongs to the pause the gate heard around it, from half a second
  before its quiet began until the sound came back. A pause mark is cut
  off when a turn ended in its pause; an end mark gets the time from the
  last sound to the turn's end there, or "not ended there". The summary:
  how many pauses were cut off, and the median, mean and longest time from
  the last sound to the turn's end.
- **Checked** (2026-12-11) in `--gate-only` on a synthetic recording:
  four phrases of the word shapes in `VoiceTextTests` at -22 dBFS, with
  pauses of 0.3, 0.8 and 1.5 s, then a sound at -35 dBFS over the voice and
  the same sound in quiet. Every gate time and turn end it printed was the
  one worked out by hand from the rules (the 0.3 and 0.8 s pauses kept,
  the 1.5 s one cut off 1.02 s after the last sound, the end 1.04 s after
  it; with the short pause the 0.8 s one cut off too, 0.79 s in), the
  sound over the voice opened nothing and in quiet it did, and a marks
  file with four pauses (one inside a phrase, which it said had no pause)
  and an end counted as it should.
- **The voice file** (2026-12-13): with a recording's `-voice.txt` beside
  it, full mode counts, for each final heard with the gate shut over the
  voice, its new words and how many of them were among the pieces the
  voice was saying then (sounding within the 3 s before: a final covers a
  stretch and comes up to a second late), and prints the two totals at
  the end: counts only. `VoiceScorecard.wordsInVoice`, case and
  punctuation aside. The recordings from before 2026-12-13 have none.

### The replay's baseline (2026-12-13)

The replay feeds in real time, and recognition's timing moves with the
machine, so the same recording isn't replayed the same twice: one
recording moved by one or two stops of the voice between runs on
2026-12-13. One run says little; a baseline of several says whether a
change made things worse.

- `--metrics <file>` (full mode) appends one JSON line for the run: the
  recording, its recogniser, and `VoiceReplayScore.measure`'s numbers:
  `userTurns` (turns with words and a gate opening since the last),
  `phantomVoice` and `phantomQuiet` (turns with words and no gate
  opening, while the voice sounded and not), `emptyTurns`,
  `stopsGateShut` and `stopsGateOpen` (what the call would have done
  with words over the voice, `stops` and `stops (gate open)` less than
  1.5 s apart counted once), `turnEndMedian` (the median from the last
  sound to the turn's end, seconds), `faintDrops` (a stretch once) and
  `speculationsKept`.
- `scripts/replay-voice-turns.sh --baseline [--runs N] [--write]
  [<recording.caf>...]` builds once, replays each recording `--runs`
  times (3) with `--smart` and its own recogniser, then judges: each
  metric's median over the runs against the baseline's, and exits 1 when
  one is worse beyond its tolerance, printing which. With no recordings,
  every one in the data folder's `voice-recordings/`. `--write` makes the
  pass the baseline instead.
- **The baseline** is `voice-recordings/baseline.json` in the data
  folder, never the repository: per recording, its recogniser, how many
  runs, each metric's median, and its tolerance, the spread measured
  (most less least) and at least one turn or stop, or 0.1 s for
  `turnEndMedian` (`VoiceReplayScore.entry`). Counts and seconds only.
  `userTurns` is worse lower, `stopsGateOpen`, `faintDrops` and
  `speculationsKept` are reported and not judged, the rest are worse
  higher (`VoiceReplayScore.metrics`). Words per run aren't a metric:
  one recording's swung from 225 to 411 between runs.
- **Run it with nothing else heavy going** (no build, no other replay):
  either moves recognition's timing and so the numbers.
- **Making it deterministic**, not built: Apple's recognisers take the
  audio as it is fed and answer on their own clock, and the listener's
  waits are timers on the wall clock, so a replay faster than real time
  ends turns at other places. What it would take: the listener's timers
  and `Date()` behind a clock the replay owns (a dozen `asyncAfter` and
  every `Date()` in `VoiceListener` and `VoiceSmartTurn`), advanced by
  the samples fed; and for Nemotron and Parakeet, which are called by
  the listener's own loop, feeding the next buffer only once the model
  has read the last, which makes them repeatable. Apple's `SpeechAnalyzer`
  can be fed as fast as it reads too, but when its results come is its
  own, so even then its runs would differ, if less.

## The scorecard (2026-12-13)

At a call's end, one line of counts and times (`VoiceScorecard`): in the
`voice-call` log (`scorecard: {…}`) and appended to
`voice-scorecards.jsonl` in the data folder, one JSON object a line.
Kept on this Mac, never sent anywhere. It is counted from the
call's own marks (`VoiceListener.onMark`: the lines a recording's events
file holds, with or without a recording), so a count means the same as in
the events. Written once, on the main loop's turn after the end, so the
core's `core: summary` line is in it. The file is capped at 512 KB: an
append that would reach it first drops the older half of the lines
(about 250 calls kept at the least).

The keys, the scorecard's contract (sorted as written):

| Key | What |
| --- | --- |
| `started` | When the call began, local time, `2026-12-13T14:02:11` |
| `seconds` | How long it lasted |
| `recogniser`, `language` | What heard it at the end (`speech`, `dictation`, `nemotron`, `parakeet`) |
| `endedBy` | The words `end(by:)` or `fail(by:)` logged |
| `endedByItself` | A code when nobody asked (below), else null |
| `callBack` | The call was a call-back (rung, or a missed call returned) |
| `turnsAnswered` | Replies to the user's turns: `reply kind=` other than `update`, and speculations kept |
| `turnsNoWords`, `turnsFillers` | Turns that ended with no words; turns of fillers alone, dropped or trailed off |
| `phantomTurns` | Turns with words and no gate opening since the last turn end |
| `echoDrops`, `echoWords` | Words dropped as the voice's own (`echo dropped`, `echo turn`), and how many |
| `faintDrops`, `afarDrops` | Stretches of words dropped as faint, or kept out as from afar (once a stretch) |
| `takenBack` | Replies taken back once under way, by why: `wentOn`, `late` |
| `speculationsThrown` | Replies begun before the turn ended and thrown, by why (`VoiceText.SpeculationEnd`), the call's end left out |
| `stopsGateOpen`, `stopsGateShut` | The voice stopped by the user, by the gate then |
| `cutOffs` | Replies taken back, by what ended the turn: `rule`, `hold`, `smart` |
| `smartWaits` | Pauses Smart Turn's longer wait was taken for |
| `updatesTold`, `updatesHeld` | Session updates told; updates held while muted |
| `updateLongestWait` | The longest an update waited to be told, seconds; null when none was |
| `callBacksArmed` | `call_back_when_done` taken |
| `replyLatencyMedian`, `replyLatencyP90`, `replyLatencyMost` | From a turn's end to its reply's first sound, seconds; null with no reply. A mute or sleep before it sounds stops the clock (a turn the mind's silent `sleep` tool answered has no latency; until 2026-12-13 the next voice after the unmute was counted) |
| `catchUpLimits` | Turns whose wait for recognition ran to its limit |
| `recogniserFellBehind`, `recogniserStarts` | A downloaded recogniser that fell behind; recognisers started (the first and every switch) |
| `deviceChanges` | Changes of microphone or speakers met |
| `mutes`, `keptTurns`, `mindErrors` | Mutes; mutes with words in hand that were answered; the mind's errors |
| `shadowEvents`, `shadowDiffers`, `shadowBreaks`, `shadowOdd` | The core's summary: events fed, and its three tallies added up |

**A call ends by itself** (`endedByItself`, `VoiceScorecard.endedByItself`)
when neither the owner nor the mind asked: `ringRanOut` (a call-back's
ring went unanswered), `startFailed` (the call couldn't start),
`answerFailed` (a ring answered and the call couldn't start),
`deviceFailed` (a change of device it couldn't carry on through),
`ringFailed` (the mind failed while it rang), `errorBeforeCallBack` (the
mind failed while muted for the reply that was to say the call-back's
goodbye), `cardReplaced` (another card took the card's place), and
`unknown` for words it doesn't know, so a new way is never counted as
asked for. Asked for: the card's button, the menu bar, the Start Voice
Call command, End & Answer, a press during the call-back's goodbye, and a
tool (`end_call`, or the call-back's goodbye spoken).

Not counted, as nothing marks it: how long the user waited when they
went on (a cut-off is counted, not timed), a stop the voice made for an
update (that is `update broke in`), and the time to the first sound of
a reply that was cut before it sounded.

## A change of device (2026-12-12)

Headphones plugged in or out, AirPods connected or gone: the engine is
built again and the call carries on.

- **What happened before.** Connecting AirPods during a call on 2026-12-11
  stopped the microphone, and the card went on saying Listening. The app's
  log at that moment: Core Audio's voice processor logged "begin
  configuration change" and "end configuration change", and AVAudioEngine
  "iounit configuration changed > posting notification". So
  `AVAudioEngineConfigurationChange` was posted, and nothing in `Voice/`
  observed it. Apple's documentation of it (the SDK's `AVAudioEngine.h`):
  on a change of the input or output hardware's channel count or sample
  rate "the engine stops itself ... and issues this notification", "the app
  must reestablish connections if the connection formats need to change
  (e.g. in an input node chain, connections must follow the hardware sample
  rate", and "the engine must not be deallocated from within the client's
  notification handler". And of `setVoiceProcessingEnabled`: voice
  processing "can only be be enabled or disabled when the engine is in a
  stopped state", and the input node's output format and the output node's
  input format "have to be the same".
- **Measured on an engine with a player only (2026-12-12).** Stopping an
  engine calls every buffer scheduled on its player back at once, as
  played back (`.dataPlayedBack`, with the engine no longer running), for
  audio never heard; the player still says it is playing and has no render
  time. Counted as played, a change of device would have finished the
  reply unheard, run out a send's cancel window and let the send go.
  `play()` on a stopped engine's player did nothing (no exception, on this
  SDK). Removing a tap from a player on no engine, or asking it for its
  render time, raises an exception ("NULL != engine", "_engine != nil"),
  as `VoiceAudio.stop` did for a call whose sound never started; it now
  checks.
- **Seeing it** (`VoiceAudio.changed`). The notification on the call's
  engine, hopped to main (the handler never touches the engine), and a
  played-back callback that comes while the engine isn't running: the
  engine stopped by itself, whether or not a notification follows. No
  other observer: the documentation names none, and `AVAudioSession`
  doesn't exist on macOS. Only between the call's `start` and `stop`: a
  ringing or missed card has no engine and hears none of it.
- **The switch.** At once: the taps off (a buffer of the old engine still
  on its way is dropped, `liveBuild`), the engine stopped, the meters at
  nothing, the label "Switching audio" (the row's one label; tooltip "The
  microphone or speakers changed."; said again if the state changes
  meanwhile, and the status it covered back after, if the state is the
  same). The engine is built again 0.5 s after the last notification
  (`VoiceAudio.settle`): a burst coalesces into one rebuild (connecting a
  Bluetooth headset posts several), and building too early costs only
  another switch, as the new engine posts its own notification when the
  device moves again. A new `AVAudioEngine` and player, built by the same
  steps as at the call's start (`build`): voice processing is set up on a
  stopped engine, the speakers connected in mono at the new microphone's
  rate, the player at its fixed 48 kHz, both taps at the new formats. The
  old one is stopped and let go on main, and gone before the new one is
  built (`VoiceEngineLeaving`, below, 2026-12-31). Every format is checked before
  it is connected or tapped (`VoiceAudio.require`): a device gone or
  mid-change reads 0 Hz or no channels, and `connect` and `installTap`
  given that raise an Objective-C exception no `try` catches, which would
  take Wortel down; checked, it is a failed try, and at a call's start the
  call fails with "The microphone or speakers aren't available. Check
  Sound in System Settings, then call again." (found in review
  2026-12-12, not seen). The other calls on this path don't raise here:
  `attach` and `connect` on a new engine, `play` only while the engine
  runs (`playPlayer`), and buffers always in the player's own fixed
  format. Listening carries on when the new microphone hands over its
  first buffer (`microphoneBack`); a start whose microphone stays silent
  for 2 s (`microphoneWithin`), or 4 s while the engine says it runs
  (`microphoneWithinRunning`: a Bluetooth hands-free link may be slow to
  start; neither is measured), has failed, as a start that throws has.
  The voice carries on, and the switch is done, only once the device has
  been quiet for 2.5 s (`quietBeforeVoice`): the label stays "Switching
  audio" until then. AirPods connecting in the first call posted the
  change at 0, 0.115, 2.004 and 4.202 s (the owner's log, 2026-12-11):
  with the voice back as soon as the microphone was, each of the later two
  would have been a switch of its own, the sentence cut and said again
  each time. A change during that wait cuts the new engine too
  (`cutAgain`: the listener is cut again), and one that comes after a
  rebuild in the same switch, or within 5 s of the last switch, is given
  1 s (`settleAgain`) rather than 0.5 s before the next engine. A change
  after the new engine's first microphone buffer cuts the listener again
  even if the switch hasn't looked at the microphone yet (`heardAtRebuild`).
  After a failure, one more try 1.5 s later (`retryAfter`: a device
  still settling has had about 2 s by then); a second failure, or 10 s
  without a working microphone (`switchLimit`, counted from the first
  change or from the last change that cut a working one), ends the call
  with "The microphone or speakers changed and the call could not carry
  on." on the card. A switch whose microphone keeps coming back lasts at
  most 30 s (`switchCap`): then the voice carries on if the microphone is
  back, or as soon as it is, and a later change is a new switch; the call
  doesn't end for it. Until the second review (2026-12-12) the 10 s ran
  from the first change, and a link flapping every 2 s, never quiet for
  2.5 s, ended a call that had a microphone most of the time. Offline, a
  change every 2.2 s for 40 s: no failure, the voice back at 30.0 s, the
  later changes a second switch, carried on once they stopped. If the user
  is talking as the voice carries on, it comes back ducked and the sound
  is judged as any over it (`VoiceCall.audioSwitched`): the piece said
  again used to start at full volume over them. Not while muted for a
  reply (2026-12-13): nothing said then is heard, and the reply plays on. A new change during the switch
  starts the wait again and forgets the failures: the device has moved on.
  Replayed offline (2026-12-12), the 23:07 sequence posted on the engine
  of each moment made one switch, three engines, the listener cut twice
  more, the voice silent from the first change to the carry-on 6.7 s
  after it and the cut piece said once more; posted only on the first
  engine (the new one may not get them), one engine and the carry-on at
  2.6 s. Either way one "Switching audio", one replay, one carry-on.
- **An engine let go is destroyed later** (`VoiceEngineLeaving`,
  2026-12-31). AirPods taken out and put back during a call crashed Wortel:
  `EXC_BAD_ACCESS` in `dispatch_async` under
  `AVAudioIOUnit::IOUnitPropertyListener`, on the queue
  `com.apple.coreaudio.AUVoiceProcessingIO`, while main was in
  `-[AVAudioEngine dealloc]` for the rebuild, waiting for the unit. Read from
  AVFAudio's code (macOS 27.0.1): the I/O unit's destructor takes its
  property listener off, releases the queue the listener hands its work to,
  then disposes of the unit; a notification the unit had already lined up
  runs in that wait and uses the released queue. Reproduced outside Wortel,
  with freed memory overwritten (`MallocScribble=1`) and the unit's device
  changed just before the engine went: 4 of 6 runs crashed. With the unit
  shut down first (`AudioUnitUninitialize`) and the engine destroyed once it
  had told its listeners nothing for 0.4 s: 0 of 5 runs, 44 engines. The
  last notifications came within 8 ms of the shutdown, so Wortel waits for
  0.3 s (`VoiceText.engineQuiet`), at most 3 s (`limit`). Keeping the old engine past the
  new one's start is no way out: destroyed while a newer one runs, it stops
  the newer one, shut down or not (measured the same day). So every build
  waits until the old engine is gone, about 0.3 s more for each switch.
- **The voice** (`VoiceSpeaker.cut`, `carryOn`). The player's format is
  fixed at 48 kHz mono, whatever the device, and the mixer converts it to
  the speakers' rate: buffers and every frame count mean the same before
  and after, at any device rate. At the cut, the piece playing and every
  one after it go back to be made again from their start by the
  synthesizer (the path every piece takes; a piece half made needs it
  anyway), and the player's clock goes back to the cut piece's start
  (`VoiceAudio.continueClock`): the user hears a short repeat, never a
  hole, and until it is played again the cut piece counts as not heard,
  by `stop` and by a tool it announces. Pieces over before stay over;
  one that finished playing within a cancel window (0.7 s) of the cut is
  over again at the carry-on, so a send it announced gets its whole
  window with the microphone back. The callbacks of the stopped engine
  count for nothing (the generation moves on). While switching the reply
  is undecided (`isUndecided`): acting tools and a hang-up wait, the
  reply doesn't finish, no speculation starts; a reply whose end came
  meanwhile finishes at the carry-on, also one with nothing to say (only
  a tool call, or only what `speakable` empties), which until the review
  never finished, leaving the call Thinking. It isn't audible, so the
  gate's threshold drops as for a quiet voice. What had reached the
  microphone before the cut stays the echo test's words
  (`reachedBeforeCut`) until the replay has gone past it: the cut piece's
  echo can still be on its way. Paused, held (a speculation's audio) or
  ducked, it stays so: made again, the paused or held reply doesn't
  start until resumed or released, and the ducked one plays at a fifth.
  A stretch given way that is to be played again is forgotten. Stopped
  during the switch, the cut piece is in what was not said.
- **The ears** (`VoiceListener.cut`). A gate open at the change closes
  there, where the audio fed ends. The turn under way doesn't end while
  the microphone is gone: its pause starts again once the microphone is
  back (`carriedOn`), so a sentence the user was halfway through goes on
  as the same turn. Ended 0.7 s after the cut, as at first, it went as a
  turn before the new microphone was up and the rest came as a take-back.
  Words said during the switch are lost. If the switch fails the call
  ends, and nothing waits.
  The analyzer's format is ours, not the device's, so its session and its
  input stream carry on. The first buffer from the new engine starts a
  fresh gate and feeds the analyzer silence for the gap, by the clock, in
  one step (`Feeder.bridgeGap`), and the converter starts afresh at the
  new rate; the gate's windows follow each buffer's rate as before. The
  fed audio's time, `audioNow` and a recording's file keep counting with
  the clock: the file is one stretch, with zeros for the gap, and its
  events say `device change` at the cut and `device ready` once the
  microphone is back. Asleep, it stays asleep and hears the wake phrase
  again once the microphone is back; thinking, the mind is untouched.
- **The log** (`.notice`, numbers and fixed words, never a device's
  name): `audio: the device changed (a change notification | stopped by
  itself, engine running: yes|no), switching from input 48000 Hz 1 ch,
  output 48000 Hz 2 ch`; `audio: the call was Speaking at the change`;
  `audio: the voice was cut, N pieces to make again from S s into the
  reply (P s of the cut piece had played)`; `audio: the gate was open at
  the change, closed there`; `audio: another change in the switch (N so
  far, ..., building again in 500|1000 ms)`; `audio: the microphone is
  back N ms after the change (N changes, try T), listening`; `audio:
  switched in N ms (N changes, try T): input ... to input ...` once the
  device has been quiet 2.5 s; `audio: the call carries on Speaking`;
  and on failure `audio: the switch failed (error C | no usable format |
  no microphone audio 2000|4000 ms after the start, try T), trying again
  in 1500 ms`, after `audio: no usable microphone|speakers format (0 Hz 0
  ch)` for the format check, then, at `.error`, `audio:
  the switch failed (..., try T, N ms after the change), the call ends`.
  A tool waiting meanwhile says `waits, the audio is switching`.
- **Bluetooth.** While a Bluetooth headset's microphone is in use the Mac
  plays everything through it in call quality, not only the voice:
  Bluetooth headphones switch to a mode that carries the microphone, and
  output quality drops until the microphone is released (Apple's support
  article "If sound quality is reduced when using Bluetooth headphones
  with your Mac", support.apple.com/102217). Nothing to fix: the call
  needs that microphone. Opening it is itself likely to change the
  device's format again, so a switch to AirPods may take two rebuilds.
- **Checked (2026-12-12)** with the real `VoiceAudio` (its engine's input
  side replaced by an offline engine at a chosen rate and a counted
  stand-in for the microphone: no input node, no microphone) and the real
  `VoiceSpeaker` with speech from the synthesizer: an engine stopped mid
  reply plus three notifications 0.25 s apart made one switch and one
  rebuild, 0.67 s after the last; the flushed callbacks finished nothing;
  the clock went back 1.26 s to the cut piece's start and the piece played
  again from it at 44.1 kHz, counting 48,000 frames a second; heard plus
  not said was the reply, each word once; a piece over 0.3 s before the
  cut was over again at the carry-on; paused, held and ducked replies
  stayed so on the new engine; a stop during the switch finished nothing
  at the carry-on; an engine stopped with no notification switched too; a
  change while the new engine waited for its microphone made one switch
  of two builds; a silent microphone was tried again 1.5 s later; two
  failed starts ended it, 1.5 s apart. And the real `VoiceListener`'s
  `hear`, `cut`, feeder and `VoiceRecorder`, fed 48 kHz then 16 kHz
  buffers with 1.2 s of nothing between (no recognition: the analyzer's
  input stream read by the program): the gate closed at the cut and
  opened afresh after, the fed time stayed within 0.16 s of the clock,
  `audioNow` never stepped back across the gap, the analyzer got exactly
  what was fed, and the recording was one file as long as that, zeros in
  the gap. **Not checked**: anything with a real device, voice processing
  on one, how many notifications a real change posts, how long a new
  engine takes to hand over its first buffer, whether the engine is still
  running when the notification comes. The owner's checks are in the
  plan.

### A finished call's microphone (2026-12-13)

**What the owner saw** (2026-12-12): in four of seven recorded calls, and
in none of twelve unrecorded ones, a "device change" seconds into
the call, two seconds of hearing lost, and a switch from "input 48000
Hz 9 ch" to the same. Then two calls in a row ended by themselves: each
new engine stopped about 50 ms into its start, the notification came 150
ms later, every rebuild was answered the same way, and after 10 s "The
microphone or speakers changed and the call could not carry on."

**The cause, proven from the log** (AVAudioEngine's own `avae` lines
beside the call's). The menu bar item's call items (`MenuBarItem`) held
the call strongly in their closures, and the menu is kept until it is
next opened. A call the owner opened that menu in, to tick Record This
Call, therefore outlived its end, and with it its `VoiceAudio` and its
engine, with voice processing set up on the input. At the next call the
owner opened the menu again to record: 20 to 40 ms after the menu-bar
menu opened (`NSMenuBarNavigateAction`) the old engine was let go (its
second `stop, was running 0`), and 320 ms after that the live engine's
I/O unit changed and it stopped (`iounit configuration changed >
stopping the engine`), every time: 22:40:38, 23:46:58, 23:47:05,
23:49:05, 23:52:09. "Recording: started" follows the switch because the
owner clicked the item two seconds after opening the menu; the recording
itself plays no part. Calls the menu was never opened in let go of their
engine within 100 ms of their end. In the two calls that ended, the
engine of the call at 23:52 (recorded, so kept) was still alive, and from
23:55:23, three seconds after the next call ended, it posted a change of
its own each time a new call's engine started or stopped: two voice
processing units in one process, and the new one never ran for longer
than 50 ms. Why the old unit started answering only then, and why the
input read 7 channels instead of 9 while it did, is not known: that much
is a reading, and Core Audio's side of it isn't logged.

**What changed:**

- The menu's items hold the call weakly: an ended call goes when it ends.
- `VoiceAudio.stop` lets go of the engine and the player at the call's
  end (`letGo`), for fresh ones whose input node is never asked for: no
  call kept alive by anything holds voice processing. And a build lets
  go of a finished call's voice processing first, should anything still
  hold one (`VoiceAudio.voiceProcessing`, one per process).
- A change after which the default devices, their nominal rates and the
  engine's formats read as before is answered by starting the same
  engine again (`restart`), after 0.25 s (`settleSame`) instead of 0.5,
  once a switch. What a rebuild protects against is a new device or a
  new rate under the engine (connections made at the old rate raise an
  exception or fail with -10875, and voice processing was set up for the
  old device); neither is the case then, and a rebuild costs 1.3 to 1.9 s
  of setting voice processing up again with no microphone. A restart
  whose microphone isn't heard within 0.5 s (`microphoneWithinRestart`),
  or that throws, is followed at once by a new engine, without counting
  as a failed try. A real change (headphones, AirPods: a new default
  device or rate) takes the rebuild as before.
- **The loop can't run on.** A change within 0.5 s of the engine's start
  with nothing changed is the engine answering its own start
  (`VoiceText.ownStop`). The first and the second are answered with a
  new engine (never the restart in place, since 2026-12-13, below), and
  the third ends the switch at once
  (`switchGivesUp`, tested), where it used to build again until 10 s ran
  out. Its line: `audio: the switch failed (the engine stopped at its
  start 3 times, nothing changed, ...)`.
- The log's change lines say `, the same devices and formats` and `, N ms
  after the engine started` when so, and `(N changes, try T, in place)`
  when the microphone came back on a restart; a restart says `audio: the
  same devices and formats, the engine started again in place`, and one
  that failed `audio: the restart in place failed (...), building a new
  engine`.

**Checked**: the build, and the decisions' test. **Not checked** (no
microphone here): that an engine stopped by a change that changed
nothing starts again in place and hears, how long that takes, and that
no change comes now when the menu is opened mid-call. The owner's check
is in the plan.

### A call opened on Bluetooth headphones right after other sound (2026-12-13)

Two calls on AirPods the same evening had a strange, robot-like voice and
a microphone that heard nothing: a call-back answered from the ring, and
a call opened by End & Answer a second after the last call's engine was
let go. Both started voice processing while this process's previous sound
was still letting go of the headphones (the ring's `AVAudioPlayer`, or the
last call's engine and its hang-up tone), and both starts struggled
through the system's own errors (`StartIO` error 35, `-10877`, a timeout
waiting for streams in the voice-processing aggregate). The first came up
after 2.5 s, stopped 141 ms later, and was started again in place on the
same device ids, rates and formats. The second took 6.1 s, through
"stream formats are invalid": the aggregate built at 48 kHz while the
headphones had moved to their 24 kHz call profile; the change after it got
a full new engine, which came up at 48 kHz again. In both, the microphone
handed over buffers, which was all "the microphone is back" asked, and
they were silence (about -83 dBFS, the owner's speech 40 dB under its
usual level). Calls started on the same headphones with nothing playing
just before started cleanly.

Read, not shown: opening the microphone moves such headphones to their
call profile, letting go of it moves them back, and a start during either
move sets voice processing up on a device changing under it. What changed:

- **The sound before a call lets go first** (`VoiceAudio.waitForLetGo`).
  The ring stopping (`VoiceCallback.stopRing`), a call's engine let go
  (`letGo`) and the hang-up tone each mark the time
  (`VoiceAudio.soundPlayed`). A call's audio started within 2 s of that
  mark (`letGoLimit`) waits until this process runs neither the default
  output nor the default input (`kAudioDevicePropertyDeviceIsRunning`),
  at most 2 s from the start of the wait, polled every 10 ms in an async
  wait that doesn't hold main. The mark is not cleared by a wait: it ages
  out, so a call ended while it waits (End & Answer twice) leaves the next
  one waiting too. Only the default devices are read, never the
  voice-processing aggregate, which goes with its engine. The output's
  nominal rate is logged, not waited on: whether it moves, and when,
  after End & Answer is for a call to show (it may hold at 24 kHz before
  the move begins). Neither number is measured. Its lines: `audio:
  waiting for the sound before the call (the ring|the last call|the
  hang-up tone, N ms ago): output running yes|no|unknown, input running
  ..., output R Hz`, then `audio: the sound before the call let go|still
  ran, waited N ms, the output's rate moved K times, now R Hz`.
- **No hang-up tone on End & Answer**: the next call opens at once, and the
  tone would be one more sound for it to wait out.
- **No restart in place after a start that didn't hold.** A change that is
  the engine stopping at its own start (`ownStop`, within 0.5 s, nothing
  changed) is answered with a new engine, never the same one started
  again (`VoiceText.restartsInPlace(ownStops:)`, tested). The engine is never running when
  a change notification is handled (every change in the log since
  2026-12-12 says `engine running: no`), so "not running at the change"
  can't tell this case apart; the start that didn't hold can.
- **The devices' rates in every start and switch line, logged only.** A
  healthy AirPods engine (21:18) and the dead End & Answer one (21:27)
  read the same engine formats (input 48000 Hz 3 ch, output 48000 Hz 2
  ch), the dead ring-answer one output 24000 Hz, and no log held the
  devices' own rates. A new engine whenever the engine's rate differs
  from the device's was built and taken out again in review: if the call
  profile reads 24 kHz, every Bluetooth start and switch would pay a
  needless new engine; if 48 kHz, it misses End & Answer. Now the start's
  line, `the device changed` and `switched in` end with `devices input R
  Hz, output R Hz, unit R Hz|the input|unknown` (the voice-processing
  unit's own device, from `kAudioOutputUnitProperty_CurrentDevice`), so
  the next healthy and dead calls say what tells them apart.
- **A restart in place is taken back only with its input running.** Its
  buffers count only once the default input device runs in this process
  too; one whose buffers come with the input not running is followed by
  a new engine, as one with no buffers is. Both lines say `input running
  yes|no|unknown`.
- **Not by level.** Measured on the 24 recordings kept here (levels only):
  calls that heard well have stretches of digital silence (-120 dBFS)
  under voice processing, medians from -48 to -82 dBFS, and one's first
  1.5 s peaked at -72 dBFS where a dead call's peaked at -70. No level
  tells a quiet room from a dead microphone, so none is used.
- **One card on screen.** End & Answer closed the old card with its
  closing animation, and the new call's engine start, which holds main,
  froze it on screen under the new card. A card still closing is now
  ordered out at once when another opens (`VoiceCallCard.closing`).
- **The start's line says more**: `audio: input gain control ..., device
  Bluetooth, started in N ms, input R Hz C ch, output R Hz C ch, input
  running yes|no, devices input R Hz, output R Hz, unit ...`.

**Main during the start.** Every call's engine start (voice processing
set up, the engine started) runs on main: on every call that evening the
models' "loaded in" lines came 1.6 s after the call began, to the
millisecond with the engine's line, as they report on main; in the End &
Answer call it was 6.2 s, and the system's errors in between were logged
on the main thread. The wait for the sound before no longer holds main;
the engine's own start still does. Moving it off main would make
`AVAudioEngine`, touched from main everywhere in `VoiceAudio`, another
thread's: its own change, not this one.
(Until 2026-12-16: the build and the start now run on a queue of their
own, "A call's start, made fast" below.)

**Checked**: the build, the suite (the rule's tests), and the levels
above. **Not checked**, as only a real call on Bluetooth headphones can:
that the wait prevents the struggled start, how long it takes, whether
`DeviceIsRunning` reads this process's use through a voice-processing
aggregate at all, whether a healthy Bluetooth call's engine and device
rates match (the new rate fields will say), and that a new engine after
a start that didn't hold hears.
The owner's check, with AirPods on: (1) in a call, have another session
call back, take End & Answer, and say a sentence at once; (2) end it,
have a session call back, answer the ring on the headphones, and say a
sentence at once; each time the card should hear it and the voice sound
as usual, and one card should be on screen; (3) send the `audio:` lines
of both calls.

### A call's start, made fast (2026-12-16)

The owner: calling, and answering a call-back, took "around 5 seconds or
longer" before the call could hear them. The log said so too: from a
call's begin to its microphone running, 1.7 s on the Mac's own devices
and 4.5 s on AirPods, and from Answer on a call-back 4 s and 6.5 s. Where
it went, measured with the call's own `VoiceAudio` built into a test
program (the scratchpad's, not kept), one run after another:

- **The ring and the hang-up tone held the speakers 2 s.** An
  `AVAudioPlayer` keeps the output device running about 2.1 s after it is
  stopped or has played to its end (2142, 2132 and 2196 ms, read with
  `kAudioDevicePropertyDeviceIsRunning`), so every call-back's start
  waited `waitForLetGo` out to its 2 s limit (`still ran, waited 2000
  ms` on every answer that day). An `AVAudioEngine` with a player node
  lets go 39 ms after `stop()`. Both tones now play through one
  (`VoiceTonePlayer`), and the next start waits about nothing (`let go,
  waited 0 ms`).
- **Voice processing's set-up is 1.7 s, and none of it needs the
  microphone.** `setVoiceProcessingEnabled(true)` takes 0.8 s on the
  Mac's own devices and `prepare()` 0.8 s; `start()` takes 70 ms and the
  first microphone buffer comes 0.1 s after it. An engine set up and
  prepared but not started runs neither device (`DeviceIsRunningSomewhere`
  no for both, so no microphone light) and starts in the same 70 ms three
  seconds later. So the call's engine is now made ready ahead
  (`VoiceAudio.prepare`): at every call's begin, beside recognition and
  the mind; while a call-back rings; and when the pointer rests on the
  titlebar's phone for 0.15 s (`VoiceAudio.makeReady`, let go unused
  after 30 s, its log line `the engine made ready for a call went unused`).
  The start then only starts it (`starting the engine made ready N ms
  ago`), unless the devices changed since, which builds it again.
- **AirPods are slow only while they play.** With nothing playing on
  them, the set-up takes 0.9 s and the engine runs at 48 kHz. With sound
  going out to them (the ring, or another call's tone), setting voice
  processing up takes 2 to 3.6 s, the system's `SetBluetoothAudioFormatAndWait`
  timing out after 3 s inside it, and the start moves them to their call
  profile (24 kHz, 0.4 to 0.6 s). Made ready while they play, they stay at
  48 kHz and in use as they were until the start, so the ring sounds as
  it did. Setting voice processing up on the output node first was 0.15
  s faster with them quiet; not taken, as on these devices it is the
  ready engine that counts, and it changes the set-up for every device.
- **The set-up and the start ran on main**, so the app froze for them:
  1.8 s at every call's start on the Mac's own devices (main's longest
  stall, timed by a 10 ms tick), the card's opening included. Both now
  run on a queue of their own (`buildOffMain`, `startPrepared`): the
  engine is that queue's until it is back, a `stop` meanwhile only marks
  it closed and the build lets go when it returns, and a change of device
  that comes meanwhile is held and handled once it is back
  (`replayChange`), as it was when the build held main and the
  notification waited behind it. Main's longest stall in a start is now
  13 to 24 ms.

Measured, from the click or Answer to the first microphone buffer:

| | Before | Now |
| --- | --- | --- |
| Mac's own devices, pointer on the phone 2.5 s first | 1.9 s | 0.18 s |
| Mac's own devices, call-back answered | about 4 s | 0.22 s |
| AirPods, pointer on the phone 2.5 s first | 4.5 s | 0.14 s |
| AirPods, clicked at once | 4.5 s | 1.5 to 1.9 s |
| AirPods, call-back answered 5 s into the ring | 6.5 s | 0.72 s |

In the owner's calls that evening on AirPods (22:51 to 22:54): two calls
started 0.03 and 0.04 s after their wait began, at 48 kHz, the ready tone
0.5 s later (the Bluetooth wait, `readyToneBluetoothAfter`); a call-back
made ready under the ring in 3.6 s, done 1.5 s before Answer, the ring let
go in 0 ms, and the microphone ran 0.65 s after Answer, at 24 kHz. The
owner: fast, the voice sounds great on AirPods, no echo. Not measured:
how echo cancellation does at 48 kHz on other headphones.

### A call-back's first words, ready at Answer (2026-12-16)

With the microphone listening 0.65 s after Answer, what was left of a
call-back's wait was the mind: the opening was composed only once the
call connected (`callbackOpening`, then `queueUpdate`), and the mind took
0.3 to 1.5 s to its first words and 0.1 s more to the first sound (the
`text=` and `made=` of that day's `timing: reply kind=update` lines).
Now the opening is sent as soon as the call is prepared
(`sendEarlyOpening`): while it rings, or, for a missed call returned or a
waiting one switched to, while its audio starts. What the mind answers
(its text, a tool starting, the reply's end) is held (`EarlyOpening`),
and its tool calls wait; once the call connects the opening is told as
any update is (the same marks, core event, record and call-back
bookkeeping as `queueUpdate` and `deliverUpdates`), and what was held is
handled in order, then the tools go on (`adoptEarlyOpening`). Its line:
`callback: the opening was sent N ms before the call connected, K pieces
of its reply held, all|not all of it`. An opening that arrives after the
call connected is not sent: the call sends its own, as before.

A call that rang and was never answered (declined, missed, failed)
doesn't keep its mind for the next call (`keepMind`): it would remember
telling the user what nobody heard. Its held tools are told the call has
ended. Built and not yet tried in a call when this was written.

From the review of both (2026-12-16):

- An error that ends the opening before the call connects is held with
  the rest and said once it has: a passing error no longer turns the
  ring into a missed call. A mind that has gone is still not held.
- Newer news while it rings (`reported`): the opening sent early is
  dropped, its turn cancelled and its tools told no, and the call opens as
  it did before (`callback: the opening sent early was about older news`).
- A call that carried on an earlier call's mind keeps it when the ring is
  declined or missed, told the opening was never heard; only a mind
  started for this call ends.
- `EarlyOpening` is the main actor's: its tools' wait and the release
  can't race.
- A build let go of while it runs (another engine taking voice
  processing, as a hover's could under a click) gives up and is built
  again by the start, once; a start that can't build throws, never a call
  that says Listening with no microphone. The hover's make-ready asks
  again whether a call is on as it fires, a click cancels it, and it
  waits for the microphone to have been allowed.
- While the build queue holds the engine, main leaves the player alone
  (`stopPlayer`, `playedFrames`, `voiceLevelHeard`).
- A ready engine records the devices as its set-up began, so a change
  during it builds again at the start; a ready engine that won't start is
  built afresh once. A cancelled wait for the speakers stops polling.
- The ring goes on when the output changes under it (headphones put on).

## Any agent in the session, not only Claude Code (2026-12-12)

A call starts with any session, and what it sends goes to whatever agent
runs there. Its state comes from the agent's own reports
(`docs/agent-signals.md`: Claude Code, Codex and Pi all report working,
blocked, done and error), so updates and a call back work for each.

**Named, never assumed.** The mind is told the agent's name in every
`<session_state>` note ("Codex is working, for 2 minutes.", "Pi is
idle, waiting for a message."), in every update and in the tools'
answers, from one place: `VoiceText.agentName`, which is
`WelcomeModel.displayName` ("Claude Code", "Codex", "Pi", "OpenCode",
"Gemini CLI"), or "the agent" when none runs. It is read afresh each
time, since the user can quit one agent and start another in the same
session during a call, and a mind kept for the next call can come back
to a session running another. The system prompt and the tools' descriptions
name no agent: they say "the agent", say that the state note names it,
and say that the newest note is the truth. The voice itself stays Claude.
The ring of a call back names the agent too; the card's activity line
("Sending to the agent") and the Settings switch ("Say when the agent
finishes") say "the agent".

**Tool names.** `ask_agent`, `check_agent`, `draft_for_agent` and
`read_agent_session` (until 2026-12-12 `ask_claude_code`,
`check_claude_code`, `draft_for_claude_code`, `read_claude_code_session`).
The log lines follow: `status: check_agent called`.

**An agent that doesn't report** (Gemini CLI, goose, aider): the call
starts and sends as with any other. Its state is never "idle", which
nothing says: the note reads "Gemini CLI is running, but it doesn't report
its state, so whether it is working or waiting for a message isn't known"
(`VoiceText.unreportedState`), unless Wortel's other signs say it is
working. Before this, such a session read "idle, waiting for a message"
whatever it was doing.

**Read from each agent's own files.** What the call reads of Claude
Code's transcript it reads of Codex's rollout and Pi's session file too
(`VoiceAgentReading.swift`, the layouts read on 2026-12-12 from Codex
0.174.0 and Pi 0.82.1): the whole last answer at a turn's end and in
`check_agent` (`lastCodexMessage`, `lastPiMessage`, cut to `updateLimit`
as Claude Code's), what it has said so far this turn and its latest step
while it works (`codexActivity`, `piActivity`), and `read_agent_session`
in the same shape (`codexMessages`, `piMessages`). The file is found as a
finished turn's answer is (`AgentConversation.Codex.file`; Codex with no
known id: the folder's newest rollout of the last twelve hours no other
session owns; Pi: below), and its tail read off main.

**Which Pi file (2026-12-14).** The call kept the file of the
conversation Pi started in. After a `/new` or a `/resume` inside Pi it
read the conversation Pi had left, and at a turn's end read that one's
last answer aloud as this turn's. `pi -r` (Pi's picker) found no file;
`pi -c` took the folder's newest, which with two Pi sessions in a folder
can be the other's; a session folder of the person's own was never looked
in. Now the file is the one the session's latest turn wrote
(`AgentConversation.Pi.current` and `turn`, the shape of Codex's
`turnReading`): the conversation it knows, if a turn wrote to it and the
id is exact (named on the command line, or started when Pi started,
`Pi.isExact`); else the one file of the folder a turn began in (a user's
message stamped since the turn began: one only written to, by an
extension or another session's answer, is not this turn's) that no other
session is in. A session is in the conversation it knows and in the file
its turns were last found in, for as long as that run of Pi goes on
(`SessionManager.conversationsHeld`, `notePiFile`): without the second, a
Pi session moved by `/new` wrote a file nobody held, and another Pi
session in the folder whose turn wrote nothing (a `/new` not yet written,
an extension's command) read that one's answer as its own. Two such files
(two Pi sessions busy in one folder, neither known) give none, rather than
the other's words. Between turns, the conversation it knows, unless that is only a
`-c` guess another session holds too. Where Pi writes is read from Pi's
own code (0.82.1 and 1.10.0, `Pi.places`): `--session-dir`, then
`PI_CODING_AGENT_SESSION_DIR`, then `sessionDir` in the project's
`.pi/settings.json` over the agent dir's `settings.json`, else
`<agent dir>/sessions/--<cwd>--`, the agent dir being
`PI_CODING_AGENT_DIR` or `~/.pi/agent`; a `/new` writes into the same
folder, a set one holding every project's files, told apart by the `cwd`
in their first line. The environment is Pi's own, read from its process
once per run of Pi in a call, else the app's. The finished turn's banner finds its answer the same way
(`announceFinishedTurn`). Not covered: a `/resume` into another project's
conversation, which Pi appends to in that project's folder.

**Never an answer older than the turn (2026-12-14).** A finished turn's
start comes with its report (`raiseReported`, `turnSince`, kept on a
callback's `VoiceIncoming`), and the call reads the agent's answer only
from what was written since (`VoiceText.tail(_:since:)`, every line of
Claude Code's, Codex's and Pi's files being stamped, and OpenCode's lines
made with one). An older answer is
nothing, and the banner's words are told instead. This is the one turn-end
read for every agent, so Claude Code and Codex have the rule too: a Codex
session moved by `/new` hears the banner's start of the answer, found by
`turnReading`, rather than the old rollout's last. `check_agent`'s "last
answer" is not limited: it is the latest, whenever.

- **Codex** writes each step as it happens: its commentary is a message
  (`phase` `commentary`), a command a `custom_tool_call` (`exec`) or an
  older `function_call` (`exec_command`), and a finished one an
  `item_completed` saying what kind it was (`parsed_cmd`: read, search,
  list_files) or which files it changed. A turn runs from `task_started`.
  What Codex adds as user messages itself (the folder's context,
  AGENTS.md, an interruption, each in a tag of its own) is not the user's
  and is left out.
- **Pi** writes each message whole once it ends: a step shows once Pi has
  asked for it, and a reply being written only once it is done. A turn
  runs from the user's last message. A failed turn with no words is told
  as Pi's error. A branch Pi left (`/tree`) is read as part of the line.
- **OpenCode** (2026-12-14) keeps its conversations in its database, not
  a file. Which one is the session's is what OpenCode itself reports: each
  status record names its conversation (`ses_…`), and the one it last
  reported working or waiting in is `Session.liveConversationID`
  (`noteReportedConversation`), exact as Pi's turn-written file is. The
  call reads its latest messages from the database, read-only, as lines
  stamped like the others' (`OpenCodeStore.conversation`: 200 for a turn,
  4,000 for `read_agent_session`), so the turn-end rule below is the same
  read. A step is written as it happens, so its progress is as live as
  Claude Code's: a step's last tool call is said by OpenCode's tool names
  (read, edit, write, shell, glob, grep, webfetch, question and the rest).
  A turn is one `assistant` message a step, and ends with an `idle` one;
  its notes (`synthetic`) are not the user's. A turn that failed with no
  words is told as its error. Typing and its guard were already right:
  OpenCode reports working, blocked and idle (`ReportedStatus`). Not
  covered: a session whose OpenCode hasn't reported since Wortel started
  (no conversation known yet), which reads as "couldn't be found" until
  its next turn.
- **Another agent** (Gemini CLI, and the rest): its state is
  what it reports, and `check_agent` says "its progress can't be read",
  or that its messages can't, rather than guessing; `read_agent_session`
  says its conversation can't be read.

**An agent too old for the call (2026-12-14).** An agent that can report
its state (`ReportedStatus.knownReporters`) and doesn't is never sent to
(`VoiceText.typing`, `.silent`), and the mind found that out from the
first refusal. Now a call on a session whose agent is a version too old
to report says so at once. At the call's start (`checkAgentVersion`) the
version the sidebar's watch read is used (`Session.silentAgentVersion`),
else it is read then, off main, as the watch reads it (`AgentVersion`):
so a call on an agent that was running before Wortel was, or one whose
watch hasn't looked yet, knows too. And the watch finding it during the
call tells the call (`agentOutOfDate`). Then:

- The card says "Pi 0.82.1 can't take messages from a call." where the
  words go whenever no turn is shown, in the turn's large grey type, with
  an "Update Pi" button that opens the sidebar's update popover, off the
  button (`OutdatedAgentLine`, `AgentUpdateNotice.show(_:from:)`). Read
  to VoiceOver once.
- Each `<session_state>` note carries a line for the mind: the version,
  the one it needs, and to say once, if the user asks for something to be
  sent, that it needs updating first (`VoiceText.outdatedAgentNote`).

Nothing for an agent with no reporting at all (Gemini CLI, goose: it is
typed to, as before), one that reports, one current, or one whose version
can't be read. Both go once the agent quits or is started again.

**Claude Code only:** an answer given while background agents still run
("An answer while background agents run", its reading of the transcript's
`turn_duration` line, and the callback's look on a `working` report).
Codex and Pi have no background agents and say `done` at every turn's end
(`docs/agent-signals.md`).

## The mind runs on the session's agent (2026-12-14)

Until this day the mind was always `claude -p` on Sonnet 5.5, so a person
with Pi or Codex and no Claude Code couldn't call. Now it thinks with the
user's own agent, and every engine works the same way
(`../../docs/decisions.md`, 2026-12-14).

- **Which.** The agent chosen in Settings, Voice, Agent, whatever the
  session runs; when it can't run here, no call at all, never another
  (2026-12-15, "No fallback from a chosen agent", below). With "Same as
  the session" (the default): the session's own
  agent when it is Claude Code, Pi, Codex, OpenCode or Gemini CLI and runs
  here; otherwise the first of those five that does, in that order (the
  last added is last, so no one's call moved)
  (`VoiceMindEngine.pick`, `choose`, tested with a chosen agent and with one that can't run). None: the call doesn't start, and says "A
  call needs Claude Code, Pi, Codex, OpenCode or Gemini CLI installed.
  Install one, then call again." "Runs here" is the command found and its
  `--version` answering, at least Pi 1.9.0 (built-in MCP; "Pi in general",
  below), Codex 0.174.0, OpenCode 2.4.3 (the V2 server; the 1.x line has
  none) and Gemini CLI 0.73.0 (`--acp` with HTTP MCP servers)
  (`VoiceMinds.lookUp`; a version good enough is kept by the file, its
  links followed, and its date, one too old is asked again). The command
  of the session's own agent is the file its process runs
  (`VoiceCall.agentExecutable`, `VoiceMindEngine.agentCommand`: the
  executable, or for node the script argv names, absolute and that
  engine's); any other engine is looked for on Wortel's own `PATH`, in the
  usual install folders, then as the login shell finds it, only absolute
  folders, never a `node_modules` one, and nothing in the session's
  folders or their repositories (`VoiceMindEngine.searchPlaces`). Until
  the security review of 1d8df1b2 the session agent's `PATH` came first,
  so a project could have its own `pi` run with the user's login. Pi
  alone is looked for the other way round: the `pi` the login shell runs
  comes first, then the session's own file, then the rest
  (`VoiceMindEngine.commandSources`, "Pi in general", below). Gemini CLI
  looks for its command as Claude Code, Codex and OpenCode do, not as Pi:
  Pi's wrapper is Pi's setup, and Gemini's settings and key are read from
  its files and the shell's environment either way. Codex
  whose login can't be used, and OpenCode and Gemini CLI not signed in (below), are
  passed over, and when nothing else runs the card says why and what to
  do.
- **Which model.** The agent's own default: no `--model` is passed, for
  Claude Code too, which was held to Sonnet 5.5. Settings, Voice has two
  rows (the owner, 2026-12-14: simplicity and consistency). **Agent**:
  "Same as the session" (default), then Claude Code, Pi, Codex, OpenCode and
  Gemini CLI, only those that run here; a stored one that doesn't is still shown, with a line
  saying why and that no call starts until it is fixed or another is
  picked (2026-12-15; until then it said "Pi isn't here, or is older than
  1.9, so a call follows the session's agent.", and the call did). **Model**:
  the chosen agent's models, "<Agent>'s default" first: Claude Code's are
  the aliases haiku, sonnet and opus; Pi's are `pi --list-models` on an
  agent folder, flags and environment as a call's (below), so a model a
  package of the user's adds is there; Codex's the app-server's
  `model/list`; OpenCode's `opencode models`, run as a call's would be
  (below); Gemini CLI's the `availableModels` its ACP session reports (`auto`
  and the models its login can use), asked with no MCP server.
  With "Same as the session" the Model row holds only "The agent's
  default". A list that can't be read leaves the agent its default
  (`VoiceMindModels.modelMenu`, tested). Stored as one agent and one model
  (`VoiceCallMindAgent`, `VoiceCallMindModel`, `VoiceMindStore`); the model
  is cleared when the agent changes; a call on "Same as the session" uses
  the engine's default. An explicit model chosen before
  agents were (`VoiceCallModel`, Claude's) became Claude Code with that
  model on first read; the per-agent keys of the day's first step
  (`VoiceCallModel.pi`, `.codex`) were dropped, nothing else moved.
  **Credentials:** a chosen agent that is not the session's takes nothing
  from the session's shell (`VoiceBrain.start` passes no session
  environment, so no route, key or proxy of it, Claude Code's included);
  only its own login and config apply, and Pi's the login shell's
  environment, as in a terminal. The session's environment is used
  only by the session's own agent, and by Claude Code's route as before
  when a call follows "Same as the session".
- **One stream of events.** Each engine's output is read into
  `VoiceMindEvent` (text, a tool started, its input, the turn's end), and
  `VoiceBrain` keeps its turn accounting on those alone: every message
  sent gets exactly one turn's end, in order. Claude Code queues messages
  itself; Pi, Codex, OpenCode and Gemini CLI take one turn at a time
  (OpenCode steers a message sent mid-turn into the running one), so their
  adapters queue
  (`VoiceMindQueue`). The parsers are tested on recorded output
  (`VoiceMindEventsTests`).
- **What it is told it is.** The prompt opens with what the mind is
  (`VoiceMindModels.identity`): the voice of the call, which the user may
  wake by the wake phrase, thinking with that engine on that model (the one
  chosen, else its default when its settings say: Claude Code's
  `ANTHROPIC_MODEL` or `model`, Pi's `defaultProvider`/`defaultModel`,
  Codex's `model`, OpenCode's global config's `model`, Gemini CLI's
  `GEMINI_MODEL` or settings' `model.name`), and never claiming
  a model it isn't. So the engine is
  chosen before the prompt is made. Until the review of 1d8df1b2 it was
  "You are Claude" on every engine, and a mind on GPT said it was Claude.
  An error shows as "The call ran into a problem".
- **Claude Code** is as it was, the model aside, and its `--mcp-config`
  is a file in the call's folder readable by the user alone
  (`VoiceMindLaunch.writePrivate`): it was the JSON itself, the tool
  server's token on the command line, where `ps` shows it.
- **Pi** is the user's Pi as they set it up, the way it runs in their
  terminal (the owner, 2026-12-14, "Pi on a work setup", below): `pi
  --mode rpc` with `--no-session --offline --no-skills --no-context-files
  --no-prompt-templates --no-themes --no-approve --thinking low`, its
  tools only `mcp__wortel__*`, which hides every extension's tool too,
  and Wortel's tool server added by a small extension the call writes
  into its folder (`-e`, the only one on the command line), through Pi's
  built-in MCP (`exposure: "direct"`). An `abort` written before Pi has
  started the run is lost (the prompt was answered in full), so it waits
  for `agent_start`. Its agent folder is the call's own (`--agent-dir`
  and `PI_CODING_AGENT_DIR`, `VoiceMindLaunch.makePiAgentDir`) and mirrors
  the user's (`PI_CODING_AGENT_DIR` from their shell, else `~/.pi/agent`):
  every entry linked (`auth.json`, `models.json`, `models-store.json`,
  `extensions`, `npm`, `git`, `bin`, `trust.json` and the rest), except
  their MCP servers and what Pi keeps of them (`mcp.json`, `mcp-*`,
  `mcp.log`) and `sessions`, and a `settings.json` that is a 0600 copy of
  theirs without `codemode` (its `only` would hide Wortel's direct tools)
  and `sessionDir`, the built-in MCP kept on (`+builtin:mcp`, a
  `-builtin:mcp` of theirs taken out), and a listed path that climbs out
  of the folder (`../`) made absolute from theirs. Pi connects every
  server in the agent folder's `mcp.json` when a session starts and
  `--tools` only hides their tools, so with the user's folder their
  servers started with the call's environment, the token in it, and a
  `!command` header ran (the review of 1d8df1b2). A refreshed login
  lands in the user's own file: Pi 1.10.0 writes `auth.json` with
  `writeFileSync` on the path, which follows the link, and locks the
  resolved file ("so symlinked aliases of auth.json share one lock", its
  own comment), read in its `core/auth-storage.js` on 2026-12-14. So
  does whatever else Pi or an extension writes through a link (an
  extension's own state, `models-store.json`, `trust.json`): a call's Pi
  writes there as the user's Pi would. Only `settings.json` (a copy) and
  `sessions` (left out) are the call's own. A server a package registers
  from its own `session_start`, or a package's own MCP client, gets past
  the guard (its tools stay hidden), so the privacy page says "none of
  the MCP servers in your MCP settings", not none at all.
- **Codex** is `codex app-server` with Wortel's server as its one MCP
  server (`-c mcp_servers.wortel...`, the token by its variable's name,
  `default_tools_approval_mode="approve"`, or every call fails), its shell,
  exec, web search, apps, plugins, hooks, memories, skills' instructions
  and the rest off, a `read-only` sandbox, `approvalPolicy: "never"`, and
  an ephemeral thread whose `developerInstructions` are the prompt. It runs
  with a `CODEX_HOME` of the call's own (`VoiceMindLaunch.makeCodexHome`):
  `auth.json` is a symlink to the user's (never copied), `auth.lock`
  beside it too, so a refresh here and one in their own Codex take the
  same lock, and `config.toml`, 0600, holds only how they reach their
  model (`model`, `model_provider`, `profile`, base URLs,
  `[model_providers.*]` whole, a profile's model, provider and base URL
  alone, `VoiceMindLaunch.codexRouting`, read a statement at a time so a
  multi-line string or array is taken or left whole), so none of the
  user's MCP servers, plugins, hooks or projects load. A refreshed login
  lands in the user's file: Codex 0.174.0 writes a temporary file and
  renames it over the link's target, not the link (`login/src/auth/
  storage_file.rs`, "Symlinks retain their target", read 2026-12-14).
  The store is always `file` there. A login kept in the keychain
  (`cli_auth_credentials_store` `keyring` or `auto`) is under a name made
  from the user's own `CODEX_HOME` path, which the call's home can't
  reach, and a refresh would be saved under the call's name and lost, the
  user's own left with a used refresh token: so Codex with such a login,
  and no key in its environment or provider of its own, isn't a mind
  (`VoiceMindLaunch.codexSignIn`): "Codex keeps its sign-in in the
  keychain, where a call can't use it.", and the same for a Codex not
  signed in. `features.code_mode_host` stays on: off,
  Wortel's tools were gone. Codex sends `server/discover` and a GET before
  `initialize`; the tool server answers `{}` and 405, and it carries on.
- **OpenCode** (2026-12-14) is `opencode serve --stdio --hostname
  127.0.0.1 --port 0`: a server of the call's own, which prints where it
  listens and ends when its stdin closes, spoken to over HTTP with a
  random password of the call's (`OPENCODE_SERVER_PASSWORD`, basic auth,
  never on a command line), one session made with an agent of the call's
  config (`wortel-voice`, its prompt read from a file in the call's
  folder: OpenCode fills `{env:…}` and `{file:…}` in a config's text, so
  a prompt written inline could have read a file into itself), a prompt
  per turn, `/interrupt` to stop one, and the reply read from its event
  stream (`OpenCodeEventParser`, tested on recorded output). A stop asked
  for before the execution has started waits for its start, and one
  OpenCode answers "nothing to stop" is asked again, a tenth of a second
  apart, while that execution runs (one stop in two runs was lost without
  it). Its config (`OPENCODE_CONFIG`, a file, 0600) has Wortel's tool
  server as its one MCP server, the token by name (`{env:…}`), sharing off,
  and of the user's own config files only `model`, `small_model`,
  `provider`, `enabled_providers` and `disabled_providers`
  (`openCodeRouting`, comments and trailing commas read); never a file a
  session's `OPENCODE_CONFIG` names, which a project's `.envrc` can, and a
  provider there can name a package OpenCode installs. Where those config
  files are is Wortel's own `XDG_CONFIG_HOME` or `~/.config`, never the
  session's, which a project can set (review of 8a348ba9). Its config,
  data, state and cache folders are the call's own (`XDG_*`), so none of
  the user's MCP servers, plugins, agents or commands load, and
  `OPENCODE_DISABLE_PROJECT_CONFIG` and `OPENCODE_DISABLE_CLAUDE_CODE`
  keep out the folder's and Claude Code's files. Its home as OpenCode
  sees it (`OPENCODE_TEST_HOME`) is the call's too: 2.4.3 loads
  `~/.agents` (skills) whatever the `XDG_*` say, and `~/.claude`, and
  keeps its Plan agent's files in `~/.opencode/plan`, all through that one
  value (read from its code). It loads no config from `~/.opencode`, as
  1.x did: an agent put in a home's `.opencode/agent` was not in
  `opencode debug agents`, with that home or the real one (measured
  2026-12-14). `HOME` stays the user's, so a provider's own files
  (`~/.aws`) are found as the session's OpenCode finds them. **The permission:**
  everything denied but `wortel_*`, and OpenCode's `read` in the call's
  empty folder only. All of its own tools denied was the plan: then
  OpenCode's hosted free models refused every turn ("Free usage limit
  reached", 429), and the same request with `read` allowed was answered;
  bisected on 2026-12-14 (2.4.3), `read` limited to the folder is enough,
  and a read of `/etc/hosts` is refused (`external_directory`). It stays,
  as Codex's `apply_patch` does, held by its sandbox. **The login:**
  OpenCode 2.4.3 keeps it in its database, beside the conversations
  (`credential`, no `auth.json`), so the call opens the user's database
  where it is (`OPENCODE_DB`), never a copy: a refreshed token is written
  to their own row by OpenCode itself. What that costs: the call's
  conversation is written there for the call's length, so it is deleted
  through OpenCode's API when the call ends. One Wortel quit or crashed
  before deleting is deleted at its next launch: a trace
  (`voice-opencode-leftovers.json` in the data folder: the database and
  the OpenCode, never a word) is written before the conversation is made
  and removed once it is gone, and a launch with a trace starts a server
  of its own on that database five seconds in and sweeps
  (`OpenCodeMind.sweepLeftovers`); a launch without one runs nothing. Each
  OpenCode call's start sweeps too. **A sweep deletes only what is surely
  a call's:** a conversation whose folder is the call's folder exactly,
  whose title is the call's ("Wortel voice call"), with no parent, no
  mind's still running here, and made at least 30 s ago, so a call
  starting at the same moment isn't swept by another
  (`VoiceMindLaunch.openCodeLeftovers`). The first version deleted every
  conversation the list returned for the folder, trusting OpenCode to
  filter by it, and 1.x had kept every folder outside a repository in one
  project (review of 8a348ba9). Checked on 2.4.3 on 2026-12-14: a
  conversation titled as a call's in another folder, one in the call's
  folder with another title, and a child of it with the call's title all
  survived a launch sweep and a call's, while the crash leftovers went.
  The project OpenCode keeps for the call's folder stays: 2.4.3's API
  deletes conversations, not projects (`/api/project` only lists and
  renames), and Wortel never writes to OpenCode's database itself. It is
  one row per Wortel (the folder is named for the bundle), holding the
  folder's path and nothing of a call. They are held in one folder
  (`wortel-voice-opencode-<bundle>` in the temporary folder), so they are
  one project in OpenCode, apart from the user's, and ⌘Y leaves its
  prompts out. The call reads a session's OpenCode conversation from the
  database the session's OpenCode uses (its `OPENCODE_DB` or
  `XDG_DATA_HOME`, as the mind finds it), not Wortel's default. OpenCode keeps a project for
  every folder it is run in, `auth list` too, so the model list and the
  sign-in check run there as well. Archiving the conversation at its start
  was tried and found undone after a turn. Not offered without a login:
  `opencode auth list --format json` naming none ("OpenCode isn't signed
  in."), since without one it still lists anonymous free models. Every
  command runs `--standalone`: without it OpenCode asks the user's
  background service, which takes none of the call's settings.
- **Gemini CLI** (2026-12-14) is `gemini --acp -e none --approval-mode
  yolo` (and `-m <model>` when one is chosen) in the call's empty folder:
  JSON-RPC over its stdin and stdout (`GeminiMind`, `GeminiACPParser`:
  `initialize`, `session/new`, `session/prompt`, `session/cancel`, and
  `session/update`'s `agent_message_chunk` and `tool_call`). Wortel's tool
  server is its only MCP server, its URL and token in `session/new`'s
  JSON on stdin (an HTTP server with an `Authorization` header), so the
  token is on no command line. The folder holds a private home
  (`GEMINI_CLI_HOME`) with a `settings.json` of the call's own (0600):
  usage statistics, telemetry, checkpointing, updates, the context file
  and directory tree, hooks, skills, to-dos, agents, memory and folder
  trust all off, `mcp.allowed` Wortel's server only, `tools.core` the exact
  names of Wortel's tools (`mcp_wortel_<tool>`), and low thinking for every
  model (`modelConfigs.overrides` on `chat-base-3` and `chat-base-2.5`:
  first words after 3.0 to 3.9 s on `gemini-3.8-flash` without, 1.4 to
  1.8 s with it). The prompt is a `GEMINI_SYSTEM_MD` file. Of the user's
  own settings only the model (`model.name`) and the auth type are
  taken. **Login:** an API key (and Vertex, gateway and compute settings)
  comes from the login shell's environment, or from the session's shell
  when the session is Gemini's, as Codex's and OpenCode's routing does,
  only its own names (`GEMINI_API_KEY`, `GOOGLE_*`, a proxy); an OAuth login
  is the user's `oauth_creds.json`, linked into the private home. Wortel
  never calls ACP's `authenticate`. Gemini CLI is offered only when one of
  these exists (`GeminiMind.isSignedIn`); a key Gemini keeps in the
  keychain, typed into its own dialog, is not seen, so such a Gemini isn't
  offered ("Gemini CLI isn't here, is older than 0.73, or isn't signed in").
  A stop is `session/cancel`, repeated each second while the same prompt
  still runs (a cancel is a notification, and one sent before Gemini has
  started the turn is lost); `session/request_permission` is answered
  "cancelled" and any other request from Gemini is refused. Gemini's
  `tool_call` updates carry neither the input nor the tool-use id, and the
  tool server's `tools/call` has none either, so an acting call is matched
  to the turn's block by its name alone (`VoiceMindEngine.knowsToolInput`,
  `StreamBlock.inputUnknown`). Each engine is on its own default model:
  Gemini starts on `auto`. Nothing is left in `~/.gemini`: the call's
  home is its own. A key in the user's `~/.gemini/.env` counts as a login
  (only that a name is set is read, never its value) and the file is linked
  into the call's home, as the sign-in file is. **Not in the call's
  hands:** Gemini CLI reads system settings
  (`/Library/Application Support/GeminiCli/settings.json`, or where
  `GEMINI_CLI_SYSTEM_SETTINGS_PATH` says) over the user's and the call's,
  so a managed Mac can turn statistics, MCP servers or the rest back on.
  **Folders left by a crash:** a call's folder in the temporary directory
  (`wortel-voice-`, `-home-` and `-models-` and a UUID) holds Gemini's
  chats and, after a token refresh, a real OAuth file; one a crash or a
  force quit left is removed at the next launch, off main, only when it is
  a directory, not a link, and made more than a day ago
  (`VoiceCallFolders.sweep`). A quit takes them along: it ends every mind
  still running, waiting 1.5 s at most, and removes this run's folders
  (`VoiceMindProcess.endAllForQuit`, 2026-12-30; until then a quit in a
  call, or in the half hour its mind is kept, left them for a day).

- **The tool's id.** Claude Code's tools/call carries
  `_meta["claudecode/toolUseId"]`, Codex's `_meta.callId` (the item's id),
  Pi's, OpenCode's and Gemini CLI's nothing, so their tool calls are matched by
  name, as before. OpenCode names Wortel's tools `wortel_<tool>`, Gemini CLI
  `mcp_wortel_<tool>`.

Measured on 2026-12-14 with a harness outside the app (the real adapters,
the real `VoiceToolServer`, a stand-in `check_agent`), on this Mac's own
logins: Claude Code 2.1.346 on its default, Pi 1.10.0 on its default
(claude-opus-4-8), Codex 0.174.0 on its default (gpt-6-luna):

| | Claude Code | Pi | Codex | OpenCode |
| --- | --- | --- | --- | --- |
| Warm-up turn, first text | 0.72 s | 0.95 to 1.65 s | 2.49 s | 3.82 to 5.46 s |
| "Say hello in five words.", first text | 0.57 s | 0.70 to 1.68 s | 1.14 s | 2.59 to 5.87 s |
| A `check_agent` turn, first text / done | 0.54 / 1.51 s | 0.68 / 2.12 s | 1.40 / 5.01 s | 4.54 / 8.12 s to 5.10 / 9.50 s |
| Stopped after its first words, the next at once | two turn ends | two turn ends | two turn ends | two turn ends |
| Sent, stopped and sent again at once | two ends, the first stopped | two ends, the first stopped (after the `agent_start` fix) | two ends | two ends, the first stopped (4 of 4, after the retry) |
| Processes left after the end | 0 | 0 | 0 | 0 |

OpenCode 2.4.3 is on its default, `opencode/big-pickle`, OpenCode's own
hosted model (the only login here), which thinks before every reply and
often sends a reply's words in one piece at its end: the slowest of the
four by far, and its first words are its whole sentence. Its server
starts in 0.5 s. A model of the user's own provider was not tried. The
call's conversation was gone from the user's database after each run,
and one left by a run that quit without stopping was deleted by the
next.

Gemini CLI 0.73.0 on `auto` (2026-12-14, the same harness, signed in with an
API key, the real adapter and tool server, a stand-in `check_agent`;
proxied through a logger): the process starts the session in 0.46 to
0.54 s; the warm-up's first words came after 2.0 to 2.6 s, "Say hello in
five words." 1.5 to 2.1 s, a `check_agent` turn 1.5 to 2.3 s with its end
at 3.1 to 3.7 s (the tool server saw one `check_agent`); a stop sent while
a long reply was being said ended the turn 25 ms later; sent, stopped and
sent again gave two ends; no process was left; the only host contacted was
`generativelanguage.googleapis.com`; `~/.gemini` was the same, file by
file, before and after. The model list was `auto`,
`gemini-3.1-pro-preview-customtools`, `gemini-3-flash-preview`,
`gemini-2.5-pro`, `gemini-3.8-flash` and `gemini-3.5-flash-lite`. Not tried:
an OAuth login (none here), Vertex or a gateway, the 2.5 models' thinking
setting (the key was refused `gemini-2.5-pro`), a call in the app, a Gemini
wake word's spelling, and reading a Gemini session for the call (it has
none: Gemini CLI is "another agent" below).

Codex is slow on a tool turn: it says what it will do and looks the tool
up before calling it ("I'll look up the check_agent tool…"). Turning off
`features.incremental_tools` and `tool_suggest` didn't change it (4.7 s),
and the server's tools have no exposure setting in 0.174.0 (`exposure`
and `tool_exposure` are refused as unknown). Left as it is.

Not tried: a call in the app with Pi, Codex, OpenCode or Gemini CLI, an OpenCode
reading of a session in the app, a Codex whose credentials
are in the keychain (the rule above is read from Codex's code), a Codex or
Pi on a provider of the user's own, a token refresh through the links
(read from each one's code, not seen).

The mind's process, for every engine (review of 1d8df1b2): its stdin
pipe raises no SIGPIPE (`VoiceMindLaunch.inputPipe`), as a write to a
mind that died would have ended Wortel; a line of its output past 4 MB is
dropped up to its end (`VoiceMindLines`); and at the end, stdin closed,
SIGTERM a second later, SIGKILL two seconds after that if it is still
there.

### Pi on a work setup (2026-12-14)

On a work laptop a call whose mind was Pi said Pi was "not logged in, run
/login", though Pi worked in the terminal there. That Pi reaches its model
through a company package (one `packages` URL in `settings.json`, about
30 extensions in `extensions/`, a proxy extension among them) and gateway
keys exported in the shell (`LLM_GATEWAY_TOKEN` and the like). The call
ran Pi with `--no-extensions`, a settings file of a dozen keys and an
environment of Pi's routing names only, so none of that loaded. The owner's
decision ("consistency and simplicity"): a Pi mind is the user's Pi as
they set it up, with their packages, extensions, settings and shell
environment. What still differs from their Pi:

- **No MCP server of theirs.** No `mcp.json` (nor `mcp-auth.json`,
  `mcp-cache.json`, `mcp-onboarding.json`, `mcp.log`) in the call's
  folder. A server an extension registers (`pi.registerMcpServer`) is
  turned off by Wortel's extension: on `session_start` it writes the
  call folder's own `mcp.json` naming each one with `enabled: false`, and
  Pi lets an `mcp.json` entry stand over a registered server of the same
  name and connects none that is off (Pi 1.10.0, `extensions/mcp/
  index.js`, `registeredServers`, read 2026-12-14). Its handler runs before
  the built-in MCP's because Wortel's extension is the only `-e` and the
  built-in MCP comes from the settings, last: `-e builtin:mcp` would put
  the built-in first (a command line's built-ins are added before its
  files). A server registered later in the session isn't caught: Pi
  offers no way to refuse one, and its tools stay hidden by `--tools`.
- **Only Wortel's tools.** `--tools 'mcp__wortel__*'` keeps every
  extension's tool from the model.
- **An empty folder** (`work`), no context files, skills, prompt
  templates or themes, no session saved, nothing installed (`--offline`:
  packages already installed load, a missing one is skipped).
- **The call's token by environment only**, and Wortel's extension takes
  it out of the environment as it loads (kept on `globalThis`, as Pi may
  load the file twice), so no extension's process or server Pi starts
  inherits it.
- **The environment** is the user's shell's, as Pi has it in a terminal
  (`VoiceMindEnvironment.pi`): the login shell's, as typing `pi` in a new
  terminal has it (`VoiceMinds.loginShellEnvironment`: `$SHELL -l -i -c`
  printing `env -0` between two marker lines, asked at each start, 0.37 s
  cold and 0.05 s warm here, four seconds at most). Only when the shell
  gives nothing, the session's Pi's own when the session runs Pi
  (`ProcessTable.environment(of:)`), else Wortel's. The session's Pi's
  came first until 2026-12-15 (below, "The wrapper's own environment"). Without session markers (`isSessionMarker`: Wortel's session
  variables, `GHOSTTY_`, `WORTEL_`, `CONDUCTOR_`, `CLAUDECODE` and the
  other `CLAUDE_CODE_` and `CODEX_` markers, Pi's own `PI_CODING_AGENT`
  and `PI_SESSION*`) and the call's internals, with the call's agent
  folder, URL and token. This replaces Pi's list of routing names only:
  Claude Code and Codex keep theirs. Pi's model list in Settings is read
  the same way (extensions loaded, the login shell's environment), so a
  provider a package adds is offered.
- **An extension's question** (Pi's RPC extension UI: `select`,
  `confirm`, `input`, `editor`) is answered at once as Pi answers a
  cancelled one (`undefined`, `false` for a confirm): by Wortel's extension
  itself, from the first `session_start` handler, and for any that still
  reaches the call, by a cancel written back
  (`VoiceMindLaunch.piUIAnswer`), logged in fixed words; a notice, a
  status or a widget wants no answer and is dropped. Until 2026-12-14
  only the second existed, and a question asked while the session starts
  could not be answered ("Pi in general", below).
- A settings file that is a link (a dotfiles folder's) is now read
  through it, for Claude Code's too (`VoiceMindEnvironment.readSettings`):
  unresolved, it read as no file.

Measured 2026-12-14 on this Mac, Pi 1.10.0, through the real `PiMind` and
`VoiceToolServer` outside the app, on a stand-in of the work setup: a
throwaway agent folder (a copy of this Mac's Pi login, never the real
`~/.pi`) whose `settings.json` lists a local package as `../pkg` and
`-builtin:mcp`, with `codemode` `only`; an extension in `extensions/`
whose requests go out unauthenticated without `LLM_GATEWAY_TOKEN_TEST`,
that registers a tool and an MCP server (a stand-in HTTP listener) and
asks a `confirm` before each turn; and an `mcp.json` whose stdio server
writes a file when started. With the key in a `.zshrc` (`ZDOTDIR`) and
not in the harness's own environment: the login shell gave 72 variables
with the key, the extension and the package loaded, the extension saw
the key and not Wortel's token, first text 1.9 s on the first turn, a
`check_agent` turn reached the tool server, an interrupt gave two turn
ends, each request offered only `mcp__wortel__check_agent` and
`ask_agent` (and Pi's placeholder), each `confirm` came back `false`, the
call's `mcp.json` named `company-tools` off, neither stand-in server was
contacted, and no process was left. With the key in the session Pi's
environment instead: the same, first text 0.9 s. Without the key: "401
Invalid bearer token", as on the work laptop. A control without Wortel's
guards (the user's `mcp.json` linked, no override) had both stand-ins
contacted within a second. Not tried: the real work setup, a call in the
app, a login refresh through the links on this path, an extension that
registers its server after the session started.

### The wrapper's own environment (2026-12-15)

Beta 4 on the work laptop: "The agent behind the call stopped." The
call's Pi exited with status 1 about 10 ms after it started. Their `pi` is
a company wrapper that fetches a token with another tool (on the `PATH`
their `.zshrc` sets up) before it runs the real Pi, and says "Failed to
get LLM token" and exits when that tool isn't on `PATH`. The session ran
Pi, so the call took the session's Pi's environment, read from the
kernel: the environment the wrapper made for the Pi behind it, not the
shell's, and without that tool's folder (the call started 3 ms after it
was asked, too soon for the login shell to have been). Run by hand with
the interactive login shell's environment, the same call folder, flags
and extension answered its first prompt.

The call's Pi now has the login shell's environment, as typing `pi` in a
new terminal has it (`PiMind.shellEnvironment`); the session's Pi's only
when the shell doesn't answer, then Wortel's. What that gives up: a key
exported by hand in that one session, and in no startup file, is no
longer seen by a call's Pi. Gemini CLI keeps the session's first, as
Claude Code's, Codex's and OpenCode's routing do: nothing says its
command is a wrapper (decisions, 2026-12-14).

Beta 5 on the same Mac: the call answered "not logged in" from Claude
Code, not Pi. Pi had been passed over before it ever ran: the version
check (`VoiceMinds.isNewEnough`) ran `pi --version` with Wortel's own
environment, a Mac app's bare PATH and the command's folder, and the
wrapper, needing a tool on the shell's PATH before it answers even
that, exited with an error and no version. Pi was then left out of
Settings ▸ Voice and the call fell back to Claude Code, saying nothing.
Now `--version` runs in the environment the command will run in
(`VoiceMindEnvironment.version`): the login shell's for Pi, whose command
is looked for there (`prefersLoginShell`), with `PI_OFFLINE` and
`PI_SKIP_VERSION_CHECK` so it stays off the network; Wortel's for the
others, as before. A version is read only from a command that exited 0,
so a dotted number in an error message can't pass for one. The login
shell's environment is kept five seconds (`recentShellEnvironment`, never
a failed answer), so the check and the start right after it ask the shell
once. Found and fixed on that Mac by an agent there; compiled and tested
here.

### No fallback from a chosen agent (2026-12-15)

Beta 5 on the work laptop again: Pi was chosen in Settings, Voice, its
version check failed (above), and the call thought with Claude Code
instead, which answered "not logged in". Nothing said so. At work that is
worse than a failed call: the conversation went to another provider than
the one picked. The owner's decision, the same day:

- **A chosen agent that can't run starts no call.** The card says what
  stands in the way and what to do, ending "or pick another agent in
  Settings, Voice.", the way any call that can't start ends
  (`VoiceCall.fail`: the card, and VoiceOver), and the same words are
  said aloud (below). Nothing else is looked for
  (`VoiceMinds.choose` takes the chosen one alone, `VoiceMindEngine.pick`).
- **"Same as the session" still falls back**, and says so once a call:
  when the session's agent is one of the five and couldn't be used, the
  ready line's label is "Thinking with Claude Code" for 6 s in place of
  "Voice: …", its tooltip ending "thinking with Claude Code's default
  model, because Pi here didn't say its version." (beside a downloaded
  recogniser not ready yet, that line's tooltip carries the sentence). A
  plain shell or another agent says nothing new. The sentence is said
  aloud too (below).
- **The reason is specific** (`VoiceMindProblem`): not installed, too old
  (the version found and the one needed), no version (the command failed
  or printed none), not signed in (Codex's, OpenCode's and Gemini CLI's
  sentences as before). Met as the command is looked for
  (`VoiceMinds.lookUp`, `versionProblem`, the first problem in the search's
  order that is more than "not found"), and kept per engine for the app's
  run (`VoiceMinds.problems`), so Settings' Agent row says the same:
  "Pi here is version 1.8, and a call needs 1.9 or later. A call can't
  start until that's fixed or another agent is picked." Never a path or a
  file name: a path holds the user's name.
- **Every error says what, then what to do.** The chosen agent's: "Pi, the
  agent picked in Settings, isn't installed here. Install it, or pick
  another agent in Settings, Voice."; "Pi here is version 1.8, and a call
  needs 1.9 or later. Update Pi, or …"; "Pi didn't say its version when
  Wortel asked, so a call can't use it. Check that pi --version works in a
  new terminal, or …"; "Codex isn't signed in. Sign in to Codex, or …".
  Nothing running at all, with one that is there but unusable: its words,
  then "or install Claude Code, Codex, OpenCode or Gemini CLI, then call
  again." An engine that was found but didn't start gets its adapter's
  words, then "Call again. If it happens again, check that codex works in
  a new terminal." (`VoiceMindEngine.startFailure`); an error that isn't
  the adapter's own (a launch's, which can name a folder) is logged
  privately and shown as "Codex couldn't be started." The errors a turn
  can end in got their second half too ("The reply was cut off. Ask again
  for a shorter answer.", "OpenCode didn't take the message. Say it
  again."), and the Dutch line for a stopped mind no longer says "claude".

**Said aloud, the same day.** The owner: a call is voice first, and the
person is often not looking at the card. Two things are now heard:

- **Which agent it thinks with.** With "Same as the session" and the
  session's agent unusable, the call says its sentence ("Thinking with
  Claude Code, because Pi here didn't say its version.") once, right
  after the ready tone, in the call's own voice (`sayLineAfterTone`,
  from the tone's end, or at once when the tone is passed over or can't
  play). It is a line of the call's own, as an error said aloud is: as
  it is said, the core is told `announcing(.thinkingInstead)` from a site
  of its own (`sayLineAfterTone`), and makes it a reply of its own
  (`OwnLine.thinkingInstead`), so a sound holds or ducks it, words stop
  it and are answered (`interrupt`'s own-line path), and an update that
  comes meanwhile is told once it has finished, not over it. (First
  built telling the core at `connect`: the review found its reply open
  up to 2.5 s before any voice, on Bluetooth, and for good when the line
  was left out.) Not said by a mind carried on from the last call (it
  said it then), by a call that opens with what happened (the
  call-back's opening is the mind's), or once the call has moved on
  before the tone ends: a turn, a pause, or an update that waited for
  the call and was told at `connect`, first. The 6 s label stays. The
  sentence is English, said in the call's voice whatever its language.
- **Why a call can't start, when it is the mind's doing**: no agent it
  may use (the chosen one's words above, or what to install), an agent
  that wouldn't start, or one that stopped before the call began
  (`VoiceText.saysStartFailure`, `VoiceCall.startFailure`). The card shows
  it as before, and it is said once by Apple's synthesizer on the default
  output, in the English voice picked in Settings or the best one
  (`VoiceAloneSpeech`): nothing of the call's own voice exists yet, the
  speaker being made once the mind is up and the engine started at
  `connect`. The call's last sounds (`audio.stop`, the hang-up tone, which
  a call that never connected doesn't play anyway) wait for it, at most
  10 s (`startFailureSpeechLimit`), after which the message plays on to
  its end on its own: the longest run past 10 s, and cut there they lost
  their "what to do" (review). The next call starting cuts it short.
  A permission (microphone, speech recognition) is shown only: it is
  fixed in System Settings, on screen. A ringing call that can't start is
  a missed call, as before, and says nothing. With VoiceOver on, nothing
  is said by the call: the card's announcement reads the same words, and
  the two spoke over each other. A call hung up while its mind started
  says nothing, and `fail` on a call already ended does nothing (it ran
  the call-back's and the scorecard's ending twice).
- **A kept mind follows Settings** (review, the same day). A mind kept
  from the last call (half an hour) carried on whatever Settings said
  since: a call on "Same as the session" thinking with Claude Code, then
  Pi picked, and the next call still thought with Claude Code, saying
  nothing. Now it carries on only as a fresh start would have it, the
  chosen agent on the chosen model (`VoiceMindEngine.keptMindFits`,
  checked in `begin` and `takeMind`); otherwise it is ended and the call
  starts afresh, so a chosen agent that can't run refuses the call.
  Changing the agent or the model in Settings ends every kept mind
  (`VoiceCall.endKeptMinds`).

Tested: the choice, the words for each reason, the note
and when a kept mind fits (`VoiceMindEngineTests`); the core's line as
it is said, an update behind it or before it, words over it
(`VoiceCallCoreTests`); which failures are said (`VoiceTextTests`); the
new site's wiring (`VoiceCallShadowTests`). Not tried in a call: the card's words, the ready
line, either line heard, Settings' row; and the work laptop itself.

### Pi in general (2026-12-14)

A user's report, after the work-setup change: their terminal's `pi` is a
wrapper script earlier on their login shell's `PATH` that sets up their
provider and then runs the real Pi. A call ran another `pi` (the first on
Wortel's own `PATH` or in an install folder, or the node script the
session's Pi runs, which is behind the wrapper) and said "not logged in".
A package in their `settings.json` asks a `select` while Pi starts, and the
call hung. Their Pi is 1.9.0, which Wortel refused. Three general fixes,
nothing specific to their setup:

- **The login shell's `pi` first.** For Pi the order is the `pi` the login
  shell finds (`command -v`, an absolute path that
  `VoiceMindEngine.isTrusted` allows and that is new enough), then the
  file the session's Pi runs, then Wortel's own `PATH`, the install
  folders and the rest (`VoiceMindEngine.commandSources`,
  `VoiceMinds.choose`). The shell is asked once, for every engine's
  command, and again when what it said has gone (`VoiceMinds.shellCommand`);
  a function or an alias can't be started and is passed over. The
  session's folders stay out. The same order is Settings' list (so the
  model list is the same Pi's). Claude Code, Codex and OpenCode are left as
  they were: their command is not a wrapper that sets up a provider
  (Claude Code's routing and Codex's and OpenCode's logins are read from
  the session's environment and their own files), and for them the file the
  session runs is the one exact thing known. Not measured for them.
- **A question at startup.** Pi in RPC mode (1.9.0 and 1.10.0 alike) reads
  no input until every extension's `session_start` handler has returned,
  so an extension that awaits a dialog there can never be answered from
  outside. On a stand-in package: awaited with nothing else running, Pi
  ended with status 0 and the call said the agent stopped; awaited with
  anything keeping Pi alive (a timer, as an open connection does), it
  waited for ever and the call's first turn never began; awaited with a
  `timeout`, the cancel written back was lost and Pi waited out the
  timeout (4.9 s to first text with 3 s of it); only a question not
  awaited by `session_start` was answered by the cancel, and the prompt
  written at once got through. Two changes. Wortel's extension, the first
  `session_start` handler, replaces the four dialogs on `ctx.ui` (the one
  object every extension is given) with answers as a cancel gives
  (`piDialogs`), so nothing is asked and `session_start` returns. And
  `PiMind` holds the first prompt until Pi answers a `get_state` it was
  sent at start (`PiStartGate`): the answer comes only once Pi reads input.
  A Pi that doesn't answer in 30 s (`PiMind.startLimit`) is stopped, and
  its turns end with "Pi didn't finish starting, so the call can't think.
  One of its extensions may be waiting for an answer." instead of waiting
  for ever.
- **Pi 1.9.0.** Run whole through the real `PiMind` and `VoiceToolServer`
  (see below), it did everything 1.10.0 does. The minimum is now 1.9.0.
  Older was not tried.

Measured 2026-12-14 on this Mac, outside the app, the real `PiMind`, tool
server and `VoiceMinds.choose`, a throwaway agent folder holding a copy of
this Mac's Pi login (the real `~/.pi` never touched):

- **Wrapper.** A `pi` script first on a fake login shell's `PATH`
  (`ZDOTDIR`'s `.zshrc`) that exports a variable and runs the real Pi, the
  session's Pi being the real script behind it. Before: `choose` picked the
  session's script, the wrapper never ran. After: `choose` picked the
  wrapper; it ran for `--version` and for the call's Pi, whose own
  extension saw the wrapper's variable, and the first turn was answered
  (1.4 s to first text).
- **A question at startup**, through the wrapper, Pi 1.10.0, before and
  after (first text, s): awaited with a timer keeping Pi alive, no answer
  in 40 s, then 1.6; awaited with nothing else, Pi gone (status 0), then
  1.5; awaited with a 3 s timeout, 4.9, then 1.2; not awaited, 2.0 and
  2.1; a `confirm` before the agent starts, 0.85 and 0.95. The extension's
  log shows the dialogs answered `undefined` or `false` and `session_start`
  done before the first prompt reached Pi. The watchdog and the held
  prompt are in the unit tests (`PiStartGate`); not made to fire against a
  real Pi, which no stand-in could keep from reading once the extension
  declines.
- **Pi 1.9.0** (`npm install --prefix`, never global) on that same agent
  folder: every flag the call passes is accepted (each is in 1.9.0's
  argument parser); Wortel's extension loads first (the call's `mcp.json`
  named the stand-in package's server off, and that server, a listener,
  was never contacted); first text 1.0 s; a turn with a real `check_agent`
  call went through Pi's built-in MCP to the tool server (2.96 s to first
  text, the tool server saw `check_agent`); an interrupt after 20 words
  gave two turn ends and "Ready." for the next; `--list-models` as the app
  asks it answered (17 lines, status 0); each of the five startup
  questions above, answered. Without Wortel's extension's declining (the
  earlier build), the same hang and the same delay happen on 1.9.0, and the cancel
  written back answered a question not awaited by `session_start` and a
  `confirm` there, as on 1.10.0. No process was left.

Not verified: the reporter's own wrapper, package and gateway; a call in
the app with any of this; Pi older than 1.9.0; a question an extension asks
by another route than `ctx.ui` (a terminal it opens itself); the wrapper
case on a Mac where the session's Pi and the login shell's differ in
version.

## What the session is told about a call (2026-12-12)

The agent in the session is on the other end of everything the voice
sends, and until now knew nothing of it: a request arrived as typed text,
with misheard names in it, and the answer came back as a table for someone
who was in the kitchen. Two things now say so.

- **The skill** (`AgentSkill`, `Resources/wortel-skill.md`) is the context
  Wortel gives every agent: its description is in every conversation.
  Wortel adds a section to it, `Resources/wortel-skill-voice.md`,
  "When a voice call drives this session", and a clause to the description
  so the agent reads the section when a message says it comes from the
  voice call (`AgentSkill.withVoiceCall`, `voiceCallTrigger`). The section
  says: the words are second-hand (spoken, recognised, written out by the
  voice), so read for what was meant and never guess on something hard to
  undo; the person may not see the screen, so a turn ends on a message
  that stands alone and starts with what matters, sayable aloud; a
  question is one thing with its choices named; a terminal prompt waits
  for the keyboard; answer first and keep working; an app restart ends the
  call; write to the person, not the voice. Until 2026-12-14 a release
  left the file out and installed the skill without it; every build now
  installs the same skill.
- **The voice starts what it sends with "From the voice call:"**
  (`VoiceBrain.tools`, the description of `ask_agent`), and writes a
  name it is unsure of as heard, saying so. It did this by itself in most
  messages before, in several wordings; the section names those too.

**Checked**: the composed skill against the real files (description 650
characters of 1,024, one plain YAML line, the skill's own text unchanged,
the section once), in `AgentSkillTests`. **Not checked**: an agent reading
it in a real session, and the voice's messages in a real call.

## Shorter replies, silence, and breaking in for an update (2026-12-12)

After the owner's third and fourth calls: the voice was ducked or stopped
63 times in them, and the replies cut into had a median of 130 to 260
characters before the cut. In the owner's words it talked back a bit too
long, and often wanted the last word.

- **Shorter, and no last word** (`VoiceCall.systemPrompt`). The "How you
  speak" line is now: one sentence, two at most; more only when asked;
  answer and stop, with no recap, no closing offer ("let me know if"),
  and no question at the end unless the user's decision is needed to go
  on. A session update is told in a sentence and the details are left
  for the user to ask about (it said "offer the details", which the
  voice did out loud, every time); a callback's opening the same.
- **Saying nothing** (`VoiceBrain.quietTool`, `stay_quiet`). A real way
  to answer with silence, for a turn that needs no answer: thanks, an
  okay or got it that acknowledges something the voice finished, a
  remark to themselves or to someone in the room, thinking aloud. Never
  when the voice's last reply ended in a question or an offer, was
  waiting for a go-ahead, or was cut off: there a short okay, yes or go
  on is an answer, and the prompt and the tool's description both say so
  (2026-12-12: in the owner's fifth call "okay" after the voice asked a
  question was answered with silence). The mind has its own last reply in
  the conversation, and an interruption's note says what of it was heard,
  which is what it judges by. A tool, so that silence is something the mind chooses and the
  log can tell from a reply that never came; the prompt calls it the
  one tool call with no sentence before it, and it waits for nothing
  (`VoiceText.actsOnceSpoken`). The call logs `turn: answered with
  silence` (`turn silent` in the events), the timing line's outcome is
  `silent` (`ReplyTiming.silent`, when no words came), and the tool's
  result tells the mind its reply ends there. What the reply writes after
  it is not said and not kept as said (`VoiceText.speaksAfter`); the log
  counts it: `turn: N characters written after staying quiet, not said`.
  In the owner's call of 2026-12-12 at 21:38 the mind called the tool,
  the call logged the silent answer, and 3.5 s later it wrote a line
  anyway, which was spoken (the timing line: tool at 1361 ms, text at
  4853 ms, outcome `done`). It was the only silent answer that evening.
  The day's other one, at 15:24, also had text after the tool (at 2499
  ms, the tool at 1237), though none of it was made into sound. Nothing else is special: the reply ends as any
  reply does, so the card goes back to Listening, and the next turn or
  update is handled as after any other.
- **No listener rule for backchannels.** Dropping "okay" or "thanks"
  after a reply that didn't end in a question, before the mind sees it,
  was left out: a silent answer from the mind sounds the same, so it
  would save nothing heard, and "yes" after an offer made without a
  question mark is an answer that rule would drop.
- **Breaking in on itself for an update** (`VoiceCall.considerBreakingIn`,
  `VoiceSpeaker.breakAtSentenceEnd`). A `<session_update>` that comes
  while the voice speaks used to wait for the whole reply. Now, when more
  than 2 s of it is left (`VoiceText.breaksIn`, by the pieces' frames as
  made and the reply's own pace for the rest, `VoiceSpeaker.timeLeft`),
  the voice stops at the end of the sentence playing: 0.12 s before its
  piece's last frame (`VoiceText.breakInTail`), inside the 0.2 s of quiet
  the Premium English voice leaves after a sentence's last sound
  (measured 2026-12-12 on each piece of a sample reply: 0 ms of quiet
  before the first sound, 200 to 220 ms after the last), so never
  mid-word. With 2 s or less it finishes and the update goes after, as
  before. The mind is told with the update (`VoiceText.breakInNote`):
  it came while it was speaking, Wortel stopped it at a sentence's end,
  the user didn't interrupt, what they heard and what wasn't said; the
  prompt asks it to open on the news and pick up the rest only if it
  still matters. Never over the user, and never across a tool: only
  while the call is not muted or asleep, the reply is speaking and not a
  tool's spoken line, nothing is undecided (ducked, paused, held,
  switching), the mind has finished the reply (so every tool in it has
  gone ahead or been refused, and no cancel window is open), no
  speculation, no turn under way and no words still due. It is checked
  again at the break: if any of that changed it is called off (`update:
  the break-in was called off, the voice plays on`). The log: `update:
  came while the voice spoke, it finishes first (N characters left)`
  (`update finish left=N`), `update: came while the voice spoke, it
  breaks in at the end of the sentence (N characters left)`, then
  `update: broke in at a sentence's end (N characters left, M heard)`
  (`update broke in left=N`); the reply's outcome is `brokeIn`, and the
  record keeps what was heard. Built and its rules tested; not yet
  heard in a call.
- **Noise that stops the voice, measured and left alone.** Every stop
  in the four calls' logs (47, after the duplicate log of the fourth
  call is taken out) was read with the results around it. A wordless
  sound stopped the voice twice: in the first call a paused voice, its
  sound 0.85 s, a one-word guess followed by two words 3 ms later, the
  final empty 0.44 s on; in the fourth a ducked voice, the gate shut, a
  short sound (0.6 s heard by Smart Turn, peak -24 dBFS), three
  one-word guesses, the final empty 29 ms after the first. Three more
  took back a reply while it was thought of (sounds of about 0.25 to
  0.4 s, peaks -16 to -20 dBFS), and twice a sound ducked the voice and
  brought no words. The real stops start the same way: 39 of 47 on a
  one-word guess, and in 13 of them the next word came 0.87 to 1.9 s
  later. So a one-word guess that has to wait for a second word or the
  final would have held back 13 real stops by about a second; waiting
  for 150 ms of open gate would not have caught the first call's (the
  gate was open), and a ducked, gate-shut, one-word guess waiting for
  its final would have caught the fourth's but held a real stop in the
  same call 1.1 s. One case on each side and nothing between them that
  holds: no rule was built.

## Smart Turn, watching (2026-12-12)

The pause rule ends a turn on how long the user has been quiet and how
their last words look. Smart Turn v3.2 (Daily's, for Pipecat) hears from
the sound itself, its rhythm and its pitch, whether the user has finished,
in 23 languages including English and Dutch. It is in the app as a
Core ML model, `Contents/Resources/SmartTurn.mlmodelc` (9 MB, from
`Resources/SmartTurn.mlpackage`; how it was made and checked:
`scripts/smart-turn/README.md`), and runs on the Mac: nothing is fetched,
nothing leaves. A release carries it too since 2026-12-14.

**It only watches, and may hold one kind of turn open, and since
2026-12-13 make a pause it is sure of longer** ("Smart Turn decides the
unsure pauses" below).
`VoiceListener.smartTurnActs` is false: it never ends a turn sooner, and
the model's lines say what its policy would have done. On synthetic
speech it took a sentence cut off mid-clause for finished, and on the
owner's first real calls it took finished sentences for unfinished, so it
decides nothing until recorded turns say it cuts off less and keeps the
user waiting less (`../../docs/decisions.md`, 2026-12-12).

`VoiceListener.smartTurnHolds` is true (2026-12-12, after those calls):
where the words sound unfinished (the word rule's long pause, 1.5 s times
the setting, after "and", "so", "um" or a comma) and the model heard the
turn not complete, before that pause ran out, the pause is a long wait
instead (4 s since 2026-12-16, 12 s from the owner's fourth call, 6 s
from the second, `VoiceText.smartTurnHoldWait`; "Four seconds" below,
or the rule's pause if the setting makes that longer; the policy's own
3 s, `smartTurnWait`, stays what the watching lines report), by the same
sum as deciding (`VoiceText.smartTurnHold`, tested; `Judged.hold`).
Counted from where the pause began: the close, or the words that
restarted it. Every other
turn ends by the word rule to the millisecond. The policy is read again
at the answer and at each result that times the pause again, with the
words as they are then. Its lines: `held: the words unfinished and heard
not complete, today's pause N ms after the close` on the pause, `today's
pause N ms (held)` on the turn, `held=yes` in the events. Worked out on
those calls' log lines, it would have held one of the 47 turn ends of the owner's two calls that
morning: the only one where the words
stopped mid-sentence and the model answered in time, p 0.005, which the
owner went on from 2.3 s after the close and which became a take-back.
It catches nothing where the words looked whole: two real mid-sentence
pauses of that call (p 0.006 and 0.169) ended with words that looked
finished, and still end at 0.7 s.

The owner's second call (2026-12-12, 11:20) tried it on purpose: three
unfinished words and a long pause, then the same again, then a filler
alone, then four words ending in a filler. What changed from it, and what
the rule now does at each of those four turn ends (tested with the call's
timings, `testAHeldTurnWaitsTwelveSecondsAndARestartedPauseKeepsItsAnswer`,
and seen on the full replay of its recording):

- **6 s, not 3.** The first was held 3 s and sent; the second was held
  3 s and sent, and the owner went on 3.5 s after the close, 0.4 s late,
  and the reply was taken back. Now the first is held 6 s and sent with
  the note below (the replay: ended 6.36 s after its last sound); the
  second goes on.
- **A restarted pause keeps its answer.** Words that come more than half
  a second after the close restart the pause, and until now that dropped
  the model's answer (`p=- (no answer)`, or `policy ... no answer` with a
  `p` beside it), so neither of the last two could be held. The gate
  hasn't opened since the close (an opening ends the judging), so the
  sound the model judged is still the turn's last: the answer stands, and
  a close not yet asked about is asked after the restart too, on the same
  audio up to the close. The filler alone (its words 0.6 s after its
  close) is now asked and held; in the call it went as a turn of its own.
  With the second already going on, the filler joins it, and the four
  words after join that too: one turn of eight words, held 6.4 s after
  its last sound and sent with the note (the replay: `ended 90.345 (8
  words), 6.429 s after the last sound`).
- **Fillers alone are never a turn** (`VoiceText.onlyFillers`: um, uh,
  uhm, er, erm, eh, ehm, hmm, so, well, and euh, nou, dus, hè, tja, eeh).
  A turn of nothing else waits 12 s (`VoiceText.fillersHoldWait`, as long
  as a hold was from the fourth call to 2026-12-16) for the words after it, the model or
  not, while the call listens and no reply is playing or giving way
  (`VoiceListener.mayHoldFillers`; over a reply a filler is a
  backchannel, as before). If none come it is dropped: `turn: fillers
  alone and no words after them within the hold, dropped (N words)`,
  `turn dropped fillers` in the events. If the voice was stopped or its
  reply taken back for it, dropping it would leave the call silent, so
  the mind gets the note alone instead (`turn: fillers alone that cut
  in, ...`). Never speculated on.
- **The mind is told they may have trailed off.** A held turn whose hold runs out
  with the words still unfinished goes with ` (They may have stopped
  mid-sentence.)` after it (until 2026-12-16 "They trailed off
  mid-sentence.") (`VoiceText.trailedOffNote`,
  `TurnEnd.trailedOff`; `turn: held for the user to go on, they didn't`,
  `turn trailed off` and `trailed off sent` in the events). The system
  prompt says what to do with it: one short prompt to go on, a few words,
  no guess at the rest. The card and the record show the words alone.

**Twelve seconds, and a way out** (2026-12-12, after the third and fourth
calls). The 6 s hold passed the owner's own test, and twice held a turn
that was finished (its words ended on a comma or a filler, the model said
not complete), whose replies then came about 8 s after the user stopped.
The owner pauses for longer than 6 s while thinking, so the hold is 12 s
(`smartTurnHoldWait`, fillers alone too), and the wrong holds get a way
out instead of a shorter wait:

- **The card says it waits.** Once the word rule's own pause is over and
  the hold goes on (`VoiceListener.isHolding`, `onHolding`; never for a
  pause the turn goes on from within the rule's time, so it doesn't
  flicker), the card's label says "Waiting for you to go on", its
  tooltip "Click to send what you said now, or say “that’s it”." It goes
  when the user talks, the turn is handed on, or the state changes.
- **A click on that line** sends the held turn at once
  (`VoiceListener.sendHeldTurn`): `turn: held, sent from the card`, `turn
  hold sent by=card`. Until a fix of 2026-12-12 the first click did
  nothing: the wait for recognition it starts timed the pause again and
  held again, and only a second click sent it. Replayed on a clip of the
  fifth call with a click 1 s after the line showed: before, the line came
  back 0.2 s after the click and the turn went at the second; now it goes
  0.28 s after the first. "That's it", replayed with a synthetic "that's
  it" mixed into the same clip, went the first time before and after.
- **"That's it"** (or "that's all", "that is it", "that was it", "dat is
  het", "dat was het", "dat is alles") as the whole of what comes after
  the held words sends it at once (`VoiceText.closesHeldTurn`, tested):
  the phrase must come after the words the turn had when it was last
  held, with nothing else new, and something before it; the phrase is
  taken off the turn. `turn: held, the user closed it in words, sent
  now`, `turn hold closed by=words`.
- Either way the turn goes without the note that they trailed off.

Replayed (full mode, `--smart`, 2026-12-12): in the second call's
recording the two hold cases end as before, only later. Three unfinished
words held to 12.8 s after their last sound and sent with the note (6.4 s
at 6 s); the owner spoke again 15 s after them. The second case, the
filler and the four words are one turn of eight words, held 12.5 s after
its last sound (6.4 s before). The mid-sentence stretch of the fourth call
(gaps of 4.4 and 3.8 s between its parts) is one turn of 10 words ending
1.1 s after its last sound, as in the call and at 6 s: its gaps never
reached the hold. The two finished turns that were held in the fourth
call aren't in a recording; at 12 s they would wait about 12.5 s, unless
sent from the card or with "that's it".

**A word that can't end a sentence** (2026-12-12, after the fifth call).
The owner tried the hold twice. The first, "...we could", went through as
finished: the model heard it unfinished (p 0.008), but "could" wasn't a
word the rule knew to go on after, and the hold needs both. The second
ended on a comma and was held. The word rule (`VoiceText.continuing`)
now also knows English modals, a few more prepositions and conjunctions,
"I" and "we", the contractions that open a clause ("it's", "let's"), and
Dutch "ik", "wij", "te", "omdat", "want", "zodat", "als", "toen",
whatever the punctuation after them. Dutch modals stay out: a Dutch
sentence often ends on one. Measured first over the day's six recordings,
replayed in full (77 turns with words): it newly calls 2 turn ends
unfinished, both really unfinished, and Smart Turn called both
incomplete, so both are now held; in one the owner went on 9.7 s later,
inside the 12 s. The turns of the fifth call that Smart Turn called
incomplete but ended in 0.7 to 1.5 s were finished sentences (one of them
no words), so not holding them was right. All six recordings are English;
the Dutch words are untested on a call.

**"So" hands the turn over** (2026-12-12, the call at 21:22). The owner
ends a turn on "so", "I guess so" or a word a sentence often ends on, and
the call held it 12 s: "I guess so", "for example when I say so", "where
it actually comes from", "what do you mean by that?". Smart Turn hears
all of those incomplete (p 0.008 to 0.141), so the model is no help
there. Each time the owner waited and then spoke again to prod it ("Why
are you waiting", "you're waiting now", "Oh, is it waiting again?", "Why
is it waiting on me?") 4.2 to 7.4 s after the close, and the one nobody
prodded ran its 12 s and went with the note that they trailed off, which
was false. Three more pauses before the recording began were prodded the
same way (words unknown). Of the 23 held pauses in the log from 21:21 to
21:28, 15 ended with the owner going on by themselves within 1.7 s.

A hold now goes by a narrower list than the long pause does
(`VoiceText.endsMidSentence`, `cannotEnd`): an article or a possessive,
"to", "and", "because", "if", a modal, "is"/"are"/"was", "I", "we", a
contraction that opens a clause, a thinking sound, "and then", their
Dutch counterparts, and a comma that doesn't follow a hand-over. A turn
that ends on a hand-over ("so", "but", "or", "then", "like", "maybe",
"also", "dus", "maar") or on a word finished sentences end on ("that",
"this", "which", a stranded preposition) still waits the long pause,
1.5 s, but is never held, so it goes without the note. Phrases like "I
guess", "I think", "you know", "or something", "and stuff", "anyway",
"though", "right", "denk ik", "zeg maar", "of zo", "toch" end on words in
neither list, so they end at 0.7 s as before. Smart Turn's bar is
unchanged: on the day's recordings it called every turn that ended on one
of these words incomplete, held or not, so a lower bar would change
nothing, and a shorter hold on weaker evidence would have cut the 9.7 s
pause the hold was built for.

Replayed over the day's eight recordings, holds went from 18 to 12. All
four in the call at 21:22 are gone, and in it no turn with words ends
more than 1.99 s after its last sound (before, one ended 12.4 s after).
The holds the rule was built for stay: "I want to" in the third call, "a
note from the uh, I..." (9.7 s), "so I was thinking we could" and "I was
thinking," in the fifth. Two holds the owner went on from by themselves
are lost: "Yeah, this." (went on 3.8 s after the close) and "That's also
weird. So" (6.5 s after); each now goes as a turn of its own after 1.5 s,
and what follows is a new turn. Speaking again during a hold still joins
the held turn ("I guess so. Why are you waiting"); only a closing phrase
or a click sends it.

- **What it hears.** `VoiceTurnDetector` keeps the last 12 s of what speech
  recognition is fed, in a ring made once: the feeder copies each buffer
  in on the audio thread right after the recorder has it, under a lock,
  no allocation (16-bit samples are scaled through 512 floats on the
  stack). Only when that is 16 kHz mono, the model's own: otherwise, or
  with no model in the build, the call has no detector and the log says
  why once (`smart-turn: off for this call, ...`). A change of device feeds
  the ring the same silence it feeds the analyzer and the recorder, so its
  samples keep counting with the fed audio. Made at the call's start, with
  the model loaded and run once on its own queue; let go at the end.
- **When it is asked.** At each gate close after the turn has words, or
  when its first words come while that pause still runs (a short "yes"'s
  words often come after its own close); once a pause. Never on a sound
  with no words, never while its words may still be the voice's echo
  (heard while the voice was ducked, waiting for their final), never on a
  close made by a change of device or on a pause whose end one held,
  never in a
  language not on its list (the call says so at its start), and not once
  4 s have passed since the close. It hears the turn from 0.2 s before its
  first sound up to the close, the last 8 s of it, zero-padded at the
  front, as Smart Turn's own recorder gives it; never the turn before, and
  never the voice. It answers on its own queue (`sh.wortel.voice-turn-detector`)
  in about 10 to 15 ms, and the answer comes back to main.
- **The policy** (`VoiceText.smartTurnPause`, tested):
  - complete (0.5 or more): the turn ends 0.25 s times the Settings pause
    after the close, never under 0.5 s (`VoiceText.smartTurnFloor`, the
    time recognition's words keep coming after the close) and never longer
    than the word rule's own pause;
  - not complete: it waits up to 3 s (or the word rule's pause, if that is
    longer), and asks again at the next pause;
  - the word rule's pause, unchanged, when the words stop mid-sentence
    ("and", "so", a comma: the model alone doesn't shorten those), when
    the turn has no words yet, when the model has no answer (not loaded,
    failed, too late), and in a language it doesn't know.

  Deciding, a "complete" also counts as the words looking whole for a
  speculation (`VoiceText.wordsLookWhole`, `by=smart`), and a "not
  complete" holds one off on that close.
- **When the pause would end, deciding** (`VoiceText.smartTurnEnd`,
  tested): the word rule's pause until the answer is in, since the model
  is asked only once the turn has words, which a short answer's often
  bring 0.5 to 1 s after the close (and its answer takes the prediction,
  and on a call's first turn perhaps the model's load). An answer in
  before the rule's pause ran out: the policy's pause, but never before
  the answer came. An answer at or after it: the rule's, as the turn's
  end had begun by then and the answer changes nothing (`answer late`).
  The deciding listener times its pause by this sum, and the watching
  log reports it, so the two can't drift (2026-12-12; the first lines
  counted from the close as if the answer were always in, and overstated
  what it would save by up to the whole wait for it).
- **Its lines**, at `.notice` in the `voice-call` category, numbers and
  fixed words only:
  - at the call's start, `smart-turn: on for this call, watching only`
    (or `deciding the pause`; `, but not in this language: the word rule
    decides`) and `smart-turn: the model loaded in 120 ms, warmed up in 70
    ms` (the first load after a build is about a second);
  - one line for each pause of a turn, once it is over (the user went on,
    or the turn ended). From the check below, a "yes" whose words came
    after its close:

    ```
    smart-turn: pause 1: p=885, asked 602 ms after the close, answered 16 ms
    later (prediction 16 ms, 0.88 s heard); policy 500 ms complete, deciding
    it would end 619 ms after the close; turn ended
    ```

    `p` is the answer in thousandths; `asked` when the model was asked,
    from the close (at the close, or when the turn's first words came);
    `answered ... later` the wait for the answer, which is the prediction
    unless it queued behind the model's load; `heard` how much of the turn
    it had. Without an answer, `p=-` and why: `no words`, `not answered
    yet` (the turn ended first), `no answer` (the model failed), `too
    late`, `language`, `device change`. Then the policy's pause and when
    the pause would have run out, deciding, from the close (`answer late`
    when it came after today's pause had run out). Last, what became of
    it: `turn ended`, or `went on at N ms` and `kept`; `would have cut
    off` when the pause, deciding, had run out by then and today's hadn't;
    `would perhaps have cut off` when both had and only the wait for
    recognition kept the turn (deciding would have started that wait
    sooner). A pause whose end a change of device held (its end waited for
    the microphone and then started again) says `a device change held its
    end, not counted` and counts in no total.
  - then one line for the turn:

    ```
    smart-turn: turn of 1 pause ended 708 ms after its last close; today's
    pause 700 ms, deciding 619 ms (complete): would have saved 81 ms;
    would-be cut-offs 0
    ```

    `ended` is from the last close to the turn handed on (today's pause
    and the wait for recognition after it), `today's pause` the word
    rule's, `deciding` when the pause would have run out once it decides,
    and why (`, answer late` when the answer came after today's pause had
    run out: then the same). `saved` or `kept the user waiting` is the
    difference, the wait for recognition taken to be the same. On the
    same turn the first lines said `would have saved 200 ms`: they didn't
    count the 619 ms the answer took to come.
  - at the call's end: `smart-turn: the call, 5 turns, 8 pauses judged,
    would have cut off 0 (perhaps 0 more), 0 turns' answers late, would
    have saved 681 ms and kept the user waiting 2300 ms longer, a
    judgement took 13 ms (median)`.

  The recording's events have the same as `smart` lines (above). Nothing
  of a turn's pauses is kept once its line is written, so a long turn
  costs nothing and no line grows with it.
- **To turn it on**: `static let smartTurnActs = true` in
  `VoiceListener.swift`, and build, once the list in the plan's step 6 is
  through. The pause is then `VoiceText.smartTurnEnd`'s, its "complete"
  may start a speculation, and the lines are the same (`ended` is then the
  pause, deciding, plus the wait).
- **Memory** (2026-12-12, the process's footprint, in programs, not the
  app): on the listener's own path 7 MB before the call, 28 to 32 MB with
  the detector loaded and through the call, 21 to 25 MB after it (two
  runs). A detector made,
  asked three times and let go five times over: 2 MB before, 62 to 63 MB
  while each lived, 23 to 24 MB after each, the detector itself freed
  every time. What stays (about 21 MB) is Core ML's own, kept by the
  process once it has loaded a model, and doesn't grow call by call.
- **Checked** (2026-12-12) without a call, in a program running a copy of
  `VoiceListener` with three seams (no analyzer; words handed in by the
  second as recognition would; its pause and the model's window printed),
  fed a synthetic recording (macOS voices with pauses, a noise burst, a
  "yes" whose words come after its close) in real time: the lines came out
  as above; each window's probability matched the model run on the same
  stretch of the recording from the command line, to 0.001, before and
  after a change of device (the ring's sample count equal to the fed
  audio's at every ask); nothing was asked about the noise burst; with
  `smartTurnActs` false every pause scheduled, every turn end's kind and
  words and every text were those of a run without the model (their times
  within 11 ms of each other, as two runs without it are); with it true the
  turns ended where the policy says (0.5 s into the pause after a complete
  close, and a 3 s wait carrying the pause after "Thanks, that is all I
  needed for now", which the model heard as not complete, into the next
  turn). Not yet in a call.

  Again after the lines were corrected (2026-12-12, same program and
  recording): with `smartTurnActs` false every pause scheduled, every turn
  end's kind and words and every text were again those of a run without
  the model; the "yes" (asked 602 ms after its close, answered 16 ms
  later) now says deciding would end it 619 ms after the close and save
  81 ms, where the first lines said 500 ms and 200 ms; the call's saving
  went from 800 ms to 681 ms. With `smartTurnActs` true that turn ended
  619 ms after its close, as the line said it would. With the "yes"'s
  words held back past the rule's 0.7 s, the turn ended on the rule and
  its pause said `not answered yet`. A change of device while a pause was
  pending made its line say `a device change held its end, not counted`.


**Four seconds** (2026-12-16). The owner reported finished turns that
stayed listening, "as if ending on a certain word makes it think I'm not
done". The log of 2026-12-15 and 16 holds 51 holds (`held:` lines): in 47
the owner went on within 1.2 s of the close, in two more at 2.1 and 2.9 s,
and in the last two, at 23:26 and at 10:56 (the turn asking for the
sidebar's call-back dot), they had finished, waited, and spoke again 7.3
and 9.1 s after the close to get an answer. Both times Smart Turn heard
the turn incomplete (p 0.009 and 0.115) and the words ended on a word of
`cannotEnd`: a finished sentence the word list and the model both took
for unfinished, the case the 21:22 call of 2026-12-12 showed four times
(prodded 4.2 to 7.4 s after the close). Every other end-of-turn system
caps such a wait: Pipecat's Smart Turn forces the turn complete after 3 s
of silence (`stop_secs`), LiveKit's detector after 2.5 to 3 s
(`max_delay`), Deepgram Flux after 5 s (`eot_timeout_ms`), OpenAI's
semantic VAD after 2 to 8 s by eagerness, AssemblyAI after 1.3 s.
So the hold is 4 s (`smartTurnHoldWait`, tested on those pauses:
`testTheHoldKeepsTheOwnersPausesAndEndsTheFinishedTurns`). It keeps every
pause the owner went on from by themselves in the logs and recordings,
3.5 s the longest, but one at 9.7 s on 2026-12-12; words that come after
it, while the mind thinks (about 2.5 s more), still take the reply back
and join the turn, and later ones break in on the reply. Fillers alone
keep 12 s (`fillersHoldWait`): nothing is sent if no words follow them,
so the wait keeps no one from an answer. The note the mind gets is softer
("They may have stopped mid-sentence."), and the system prompt now says
to answer what can be answered and to ask them to go on only when the
words make no sense alone: most turns a hold runs out on were finished.
### Smart Turn decides the unsure pauses (2026-12-13)

`VoiceListener.smartTurnWaits` is true: where the model is sure the turn
isn't complete (p under 0.2, `VoiceText.smartTurnUnsure`) and answered
before the word rule's pause ran out, the pause is 1.5 s times the setting
(`smartTurnUnsureWait`) instead of 0.7, counted as the rule's is, from
where the pause began (`VoiceText.turnPauseEnd`, tested on every shape
below). Everything else is the word rule to the millisecond: no answer
(the model not loaded yet, slow, failed), an answer after the rule's pause
ran out, a "complete", a "not complete" it is unsure of (p 0.2 to 0.5), no
words, another language. A "complete" never ends a turn sooner than the
rule. The hold (above) is part of the same rule and still comes first, and
"go ahead" and the card's button still close a hold; the longer wait is
not shown on the card (it is 0.8 s past the rule's pause, times the
setting, and showing it would flicker) and is not a hold. `smartTurnActs` (Smart Turn's own policy)
stays false, and the watching lines go on, so a recorded call can still
be judged against the policy.

The reply's early start (`wordsLookWhole`, the speculation) moves as much
later as the pause does: it waits up to 0.1 s for the model's answer
(`smartTurnAnswerWait`; it answers 5 to 15 ms after the close), and on a
longer wait both its rules (the final at the last sound, and the quiet
`lateWordsBound`) run 0.8 s later, so the reply starts as far ahead of
the turn's end as before, not at the close, where the user is likely to
go on.

Its lines: `turn: Smart Turn is sure the user goes on (p=N), the pause
waits N ms, the word rule's N ms` in the log; `smart wait p= pause= rule=`
in the events; `turn end ... by=rule|smart|hold|fillers` on every turn's
end; `by=` on the `smart turn` line and `(waited)` in its log line; and
`turns=wait` on a recording's `setup` line (`hold` before this, `smart`
if `smartTurnActs` is ever turned on).

**Why this rule, and not the policy.** Every pause the model judged in the
owner's 15 recordings of 2026-12-12 (369 pauses: 214 the owner went on
from, 155 turn ends, 151 of those with an answer in time), tabulated from
their events files; a cut-off is a turn that ended and the owner spoke
again within 3 s of the close. Later and sooner are against today's end
of the same turn.

| Rule | Cut-offs | Replies later (count, median, worst) | Replies sooner |
| --- | --- | --- | --- |
| Today: the word rule and the hold | 20 | none | none |
| Smart Turn's policy (3 s not complete, 0.5 s complete) | 25 | 24, 2.3 s, 2.3 s | 92, by 0.2 s |
| Not complete waits 1.2 s | 15 | 19, 0.5 s, 0.5 s | none |
| Not complete waits 1.5 s | 13 | 23, 0.8 s, 0.8 s | none |
| Not complete waits 2.0 s | 12 | 25, 1.3 s, 1.3 s | none |
| p under 0.05 waits 1.5 s | 15 | 8, 0.8 s, 0.8 s | none |
| p under 0.1 waits 1.5 s | 15 | 13, 0.8 s, 0.8 s | none |
| **p under 0.2 waits 1.5 s (chosen)** | **13** | **17, 0.8 s, 0.8 s** | **none** |
| p under 0.2 waits 2.0 s | 12 | 19, 1.3 s, 1.3 s | none |
| Graded (p under 0.05: 2.0, 0.2: 1.5, 0.5: 1.2 s) | 12 | 24, 0.5 s, 1.3 s | none |

Of today's 20 cut-offs, 9 were heard not complete, 1 had no words and 10
were heard complete (p 0.5 and over), which no wait on "not complete"
can reach. The chosen rule keeps 7 of the 9 (p 0.005 to 0.159; the owner
went on 0.76 to 1.67 s after the close). It leaves two: p 0.027, the
owner going on at 1.97 s over a reply already playing, and p 0.009 after
words that already had the 1.5 s pause, the owner going on at 2.59 s.
The cost: 17 of the 155 finished turns (11%) are answered 0.8 s later,
and no turn waits more than 0.8 s times the setting longer than before,
outside a hold. Smart Turn's own policy does worse on both counts: its
0.5 s on "complete" cuts off 14 pauses the rule kept, and its 3 s on "not
complete" costs 2.3 s each. A wait of 2 s keeps one more turn for 0.5 s
more on each of the others. Of the owner's three take-backs that night
(23:43 to 23:50), it keeps the one heard not complete (p 0.045); the
other two were heard complete (p 0.664 and 0.551), which only a better
model or the words can fix.

**Checked** (2026-12-13) by replaying two recordings of that night with
the app's own `VoiceListener` and Nemotron, once with `smartTurnWaits`
false and once true (`--smart`). The 183 s one (11 turns): a turn the
rule cut off at p 0.061, the owner going on 0.8 s after the close, was
kept whole, and the merged turn was answered 0.85 s later than the second
half had been. The 63 s one (7 turns): the cut-off at p 0.013 was kept
(two turns of 3 and 4 words became one of 7), and two finished turns were
answered 0.79 and 0.73 s later (p 0.055, and p 0.102 on the merged turn,
which the model heard as 0.417 on its second half alone). Every other
turn ended within 0.06 s of the rule's replay. Not yet in a call: the
card, the speculation's later start and the log lines are proved only by
the tests and the build.

## Loudness, measured for the gate (2026-12-12)

The gate's levels (-42 dBFS in silence, -32 over the voice) are first
values. To choose them from real calls, the call measures, and changes
nothing:

- **Each turn's sound** while the gate was open for it: the median and
  the peak window, in whole dBFS, at its end (`level: the turn's sound
  with the gate open, median -31 dBFS, peak -18 dBFS over 140 windows`,
  or `never opened the gate`; `level turn` in a recording's events).
  The windows are counted per whole dBFS on the audio thread, in a tally
  made once (`VoiceText.Levels`, under `VoiceListener.loudness`'s lock),
  taken and emptied at each turn's end, and emptied by a sound with no
  words and by words dropped as echo.
- **Words heard with the gate shut**, over the voice or begun after the
  gate's last close: the windows of the result's range, kept for the last
  512 (about 10 s), once each time the turn has more words (`level: words
  with the gate shut (voice on, 2 words), median ... peak ...`; `level
  shut`). A guess's range is its whole stretch, quiet and all, so its
  peak says more than its median.
- **At the call's start and after each change of device**, read only:
  whether voice processing's automatic gain control is on
  (`isVoiceProcessingAGCEnabled`), the system's microphone mode and the
  one asked for (`AVCaptureDevice.activeMicrophoneMode`,
  `preferredMicrophoneMode`: standard, voice isolation, wide spectrum),
  and the input's transport as a fixed word (built-in, Bluetooth, USB,
  other), never its name: `audio: input gain control on, microphone mode
  standard (preferred standard), device built-in`.

Numbers and fixed words only, as every line. Seen in the owner's second
call (2026-12-12), which is what the next section is built on.

### Steady background noise (2026-12-15)

The owner felt the voice struggled more, with its echo and with hearing
them, with the heating on. Measured on the 33 recordings of 2026-12-12 to
2026-12-15 (the microphone after voice processing, 100 ms RMS, the
stretches with the gate shut and the voice quiet for a second either
side), nothing changed:

- **The floor.** Quiet calls (2026-12-13, evening) sit at -77 to -83 dBFS;
  the noisy ones (2026-12-12 21:22, 2026-12-14, 2026-12-15) at -55 to -62.
  The extra is mostly low: 25 to 40 dB more under 250 Hz, 15 to 20 dB
  more from 250 Hz to 2 kHz, about 10 dB more above 4 kHz. Every call ran
  voice processing with its gain control on, not bypassed, microphone mode
  standard (the `audio:` line): Voice Isolation, the system's stronger
  noise removal, was never chosen.
- **It doesn't open the gate.** In the noisy calls 0.4 to 0.6% of those
  100 ms windows pass -42 dBFS, about as many as in quiet ones. The 108
  openings with no words on 2026-12-14 and 2026-12-15 all peaked above
  -40 dBFS (99 above -30), and in the recordings they are short and
  sharp (above -15 dB under their peak for 6 to 50% of the time, where
  speech is 45 to 80%): knocks, typing and the like, not the noise. The
  noisy calls have more of them (10 to 17 a call, against 2 to 4).
- **Nor the echo.** While the voice plays, the microphone's level tracks
  the floor (90th percentile -52 to -54 dBFS in the noisy calls), and
  windows above the gate's -32 over the voice are no more common than in
  quiet calls (1.1 to 2.6% against 0.9 to 5.5%). The loud echo at a
  call's first reply comes in quiet calls too (2026-12-13 21:02, floor
  -83: 40% of the voice's windows above -32, 90th percentile -17).
- **The owner** speaks at -26 to -40 dBFS (medians), 20 to 30 dB over the
  loudest floor; the gate's -42 sits 13 to 20 dB over it.

Not measured: whether recognition gets words wrong under the noise (no
transcript to check against). Worth trying first: Mic Mode, Voice
Isolation, in Control Center during a call (not tried).

## The gate knows the user (2026-12-12)

In the owner's second recorded call someone else talked in the room. Their
voice opened the gate and kept the owner's turn going (in the call) or made
a turn of no words (in the replay), and words of theirs heard with the gate
shut went into the owner's turn. Measured from the recording in 200 ms RMS:
the owner at the Mac about -17 to -30 dBFS, the other voice about -37 to
-48; the owner's turns peaked at -11 to -20; input gain control on, the
built-in microphone. `VoiceListener.gateKnowsTheUser` acted on it until
the owner's third and fourth calls; it is off since (below, "Watching
only").

**Watching only (2026-12-12, after the third and fourth calls).**
`gateKnowsTheUser` is false: the gate opens on its fixed levels and every
word joins a turn exactly as before the user's level existed, and the
level is still learned. A second gate runs beside the real one on the
audio thread with the user's opening level (`VoiceListener.watchGate`),
for its kept-out sounds alone, so the lines still say what it would have
done: `level: a sound would have been kept out, ...` (`level kept sound
... acted=no`) and `level: words with the gate shut would have been kept
out, ...` (`level words ... would-out`); the replay prints `WOULD BE KEPT
OUT`. Why: it needs three turns each call and the calls were short, so
across three calls it kept out one faint sound and dropped nothing; it was
tuned on one recording, with 1 to 4 dB to spare either side, and is
unproven beyond it; and the owner now has the mute button for talking to
someone in the room, which is certain where a level never is. What would
turn it back on: calls with another voice in the room, or in another room
or on another microphone, whose `would have been kept out` lines are all
someone else's and none of the user's (read against the recording with
`scripts/replay-voice-turns.sh`). The code and the 17 dB margin are kept.

- **The user's level** (`VoiceText.UserLevel`): for each turn sent to the
  mind (`VoiceListener.turnWasTheUsers`, from `VoiceCall`: a turn, a
  wake, a kept speculation; never echo, a turn heard asleep, no words or
  fillers), the 90th percentile of its windows with the gate open,
  counted in the same tally as the `level turn` line. Not the median: it
  ran from -25 to -42 dBFS for the same speaker in that call, as it counts
  however much of the turn is the quiet ends of words the gate stays open
  through; not the peak, one window that a plosive or a knock sets. The
  90th percentile is the turn's vowels: -13 to -25 for the owner's turns
  in both calls, -35 for the other voice. The level is the median of the
  last 5 turns of 10 open windows or more, unknown until 3 are in,
  forgotten on a change of device (`cut`), kept in memory only.
- **The gate's opening level** (`Gate.step`'s `floor`): once the level is
  known, a sound must reach the user's level less 17 dB
  (`UserLevel.margin`) to open the gate, as the same span and core as
  before; never less than the fixed -42, never more than -30
  (`UserLevel.ceiling`); over the voice the higher of that and -32. Only
  the opening: the gate still closes on the fixed level's quiet, so a
  user's turn ends where it did. A sound that would have opened it at the
  fixed level and doesn't is counted once, at the point its quiet would
  have closed it, with its loudest window: `level: a sound kept out,
  loudest -39 dBFS, the user's level -20 dBFS, margin 17 dB`, `level
  kept sound` in the events. The audio thread reads the floor from a lock
  once a buffer (`VoiceListener.gateFloor`).
- **The ceiling is safe**: every one of the owner's turns in both calls
  opened the gate with a floor of -28 or higher (the lowest, -28, a turn
  of 44 words; most opened up to -14 to -20), so -30 leaves every turn of
  theirs 2 dB or more, however loud a run of turns makes the level look.
- **Words with the gate shut and the voice quiet**, once the level is
  known: the windows from 0.5 s before the result's range
  (`UserLevel.wordsSlack`: recognition placed a final of the owner's last
  two words 0.03 s after their sound) to 0.25 s after its end
  (`wordsSlackAfter`: a range of the owner's ended 0.08 s into a loud
  run, short of the 0.1 s the gate needs) are put through a fresh
  gate with the user's opening level (`Levels.wouldOpen`), the gate's own
  test. Judged by their loudest window instead, a word of the other
  voice's (one window at -32 dBFS, its loudest 0.1 s under -34) was let
  in in a replay after the gate had kept its sound out, and made a turn.
  Words that come while the voice plays are judged so too when their
  sound (and its slack) was over before it began: the other voice's last
  word came 0.6 s into the call's reply. When their sound wouldn't have
  opened it, they are someone else's:
  they don't join the turn, start
  no pause and make no turn (`isFromAfar`, `from afar N` in the turn's
  timing line). Kept whatever their level: words that ask the voice to
  stop, and anything while asleep, which only the wake rule judges
  (`keepsWordsFromAfar`). Each lot is marked `level words peak= user=
  margin= words= from= to= in|out`; kept out, `level: words with the
  gate shut kept out, peak -35 dBFS, the user's level -19 dBFS, margin
  17 dB (4 words)`.
- **Lines**: `level: the user's level is known, -19 dBFS over 3 turns; a
  sound must reach -33 dBFS to open the gate` (`level user known`), and
  `level: the user's level starts again (device change)` (`level user
  reset`). The turn's `level:` line now gives the 90th percentile too.

**The margin, from the two recordings.** Each turn was replayed through
the gate (`--gate-only`, `scripts/replay-voice-turns.sh`) with the
opening level fixed at every whole dB from -41 to -10, to find the
highest at which it still opens and ends where it does without one (its
reach); the user's level is the one learned at that point of the replay.
The owner's turns sent once the level was known, the tightest first:

| Call | Turn | Its 90th pct | User then | Floor at 14 dB | Reach | Slack |
| --- | --- | --- | --- | --- | --- | --- |
| first | 67.9 s | -19 | -19 | -33 | -32 | 1 dB |
| second | 187.6 s | -20 | -20 | -34 | -33 | 1 dB |
| second | 230.3 s | -22 | -20 | -34 | -31 | 3 dB |
| second | 310.9 s | -19 | -20 | -34 | -30 | 4 dB |
| second | 129.4 s | -23 | -18 | -32 | -28 | 4 dB |
| first | 201.0 s | -16 | -16 | -30 | -24 | 6 dB |
| both | 17 more | -13 to -23 | -16 to -23 | -30 to -37 | -14 to -28 | 6 to 22 dB |

The turn at 246.9 s of the second call was opened by the other voice and
went on into the owner's: with the floor it opens 0.4 s later, on the
owner. Two of the owner's sounds are kept out at every margin from 10 to 16 dB:
the soft end of a turn at 256.1 s of the second call (two windows over
-34), and a one-word sound at 154.0 s of the first that the call itself
dropped as a turn of no words. The first only moves where the gate-only
replay ends that turn; its words still come and are in.

The other voice, against the same floor: its stretches at 242.6 to 243.2
s and 245.4 to 247.0 s never opened the gate (their loudest 0.1 s is under
-34); the one at 263.8 to 266.2 s, which opened it in the call, opens it
at a floor of -35 and lower, so it is kept out with 0 dB to spare at
-34. Both hold only at 13 or 14 dB with the user at -20, 1 dB wide: at
the gate's own measure, the loudest 0.1 s of a sound, the other voice
reached -33 dBFS and the owner's softest openings inside a turn -32,
though their speech is 15 dB apart in RMS. That is too thin to stand on
in a room, and the two mistakes are not equal: a user shut out of their
own call is worse than a far voice let in. So the margin is 17 dB
(the same day, replayed on both recordings): the owner's turns then have
4 dB, every turn of both calls ends where it did at 14 with the same
number of words, the other voice's words that got into a turn are still
dropped (their sound never opened the gate at any level), and what is
given up is that its loudest stretch, 263.8 to 266.2 s, opens the gate
again and ends as a turn of no words, which is dropped. The table above
is the sweep at 14; at 17 each floor is 3 dB lower and each slack 3 dB
more.

**Not yet seen acting in a call.** What it can't do:
- The user turning to talk to someone else is still at the Mac and
  passes. A far voice that is loud enough passes: one 2 dB louder than
  this one would have. A user who leans back or speaks softly may be
  kept out, or have quiet words dropped; a level learned from a run of
  loud turns raises the floor up to the ceiling.
- The level wobbles turn to turn, and the other side has 0 dB to spare:
  in a full replay of the second call that learned from every turn with
  words (the call sends fewer, and the replay now takes only those) the
  level read -22 by 264 s, the floor fell to -36, and the other voice
  opened the gate and made a turn of one word.
- The owner's soft words are judged by the same test and can be lost:
  in the second call two of them at 256.1 s (two windows over -34, the
  gate's 0.1 s not reached) are dropped as someone else's, and that
  turn has 4 words where it had 6.
- How the log shows it, to tune it: `level: a sound kept out` with the
  loudest window against the user's level; `level: words with the gate
  shut kept out`; `from afar N` in a turn's timing line; and each
  turn's 90th percentile. A turn of the user's whose start is missing,
  or whose last words are, next to one of those lines, says the margin
  is too small; another voice's turn with no such line, too large.
- **Gain control.** The automatic gain control was left as it is. From
  the recordings it doesn't move enough to matter: the loudest 1% of
  each 20 s stayed within -12 to -18 dBFS through both calls (one -24,
  where the owner hardly spoke), and the owner's turns' 90th percentile
  show no drift from start to end (-16 and -24 at the start of the
  second, -19 and -20 at its end), only a turn-to-turn spread of about
  ±4 dB, which the median of five absorbs to about ±2. Its quiet floor
  can't be read: voice processing hands silence over as zeros.

## Faint words (2026-12-13)

In the owner's two Dutch calls of 2026-12-13, with Parakeet hearing,
Parakeet wrote words under the voice with the gate shut: fillers ("yeah",
"mm-hmm", "okay") from the voice's echo and the room in the first, and in
the second whole made-up English phrases of three to eleven words, read
out of the Dutch voice's echo. Each lot became a turn with no gate
opening, and finals of them would have stopped the voice: in the first
call one did. Nemotron and Whisper, read on the same stretches, wrote
nothing there. Level told them apart: in the first call all of
Parakeet's words under the voice with the gate shut were at -45 dBFS or
under (the loudest 20 ms window, from 0.5 s before to 0.25 s after them),
8 dB or more under the gate's opening level, and none of the owner's
roughly 330 words was under -37, the owner's own level -17 to -20. In the
second the made-up phrases sat higher, -40 to -49, all of it the echo's
own loudness: under the voice the gate already takes nothing under -32
for the user.

**The rule** (`VoiceText.FaintWords`, `VoiceListener.isFromAfar`): words
that come with the gate shut, whose loudest window from
`UserLevel.wordsSlack` before them to `wordsSlackAfter` after is at or
under the opening level that knows the user less 8 dB, are faint:
nobody's at the Mac. That level is the user's less 17 dB once three
turns are in, as "The gate knows the user" (above) sets it; while
`gateKnowsTheUser` only watches, as it has since 2026-12-12, the gate
itself opens at the fixed -42 (-32 over the voice) and the line follows
the watching gate's level, which is learned all the same. They join no turn, start none, hold no pause or reply and
stop no voice; the turn's timing line counts them (`faint N`), the events
mark each lot (`level faint peak= highest= user= voice=on|off words=
stop=yes|no from= to=`, `stop` whether they ask the voice to stop), and the log says `level: faint words with the gate shut
dropped` with the same numbers, never the words. A faint final still
ends the stretch it is of, which left open kept the turn's end waiting
for recognition, and the guess that stood for that stretch stays as its
words (`Heard.endWithoutWords`: a guess's range is its whole stretch,
and this one held the user's speech); nothing is judged again. A guess
running past the final's end (`heardSlack`) is dropped instead: a
recogniser whose guess outruns its final gives its later words again
in the next stretch, and kept, the turn held them twice, with the faint
words; the turn just has fewer words, still judged by no one. For a
few hours on 2026-12-13 (a694232c) the final was taken as one of no
words instead, which took the stretch's words out of the turn (35 words
down to 18 in one replay), and what was left was judged again over the
voice with the gate shut. Replayed with Parakeet, the call of 15:21 on
2026-12-12 was stopped with the gate shut 5 and 2 times in two runs of
that build, once in the build before it and once in each of two runs
of this one; the 18-word stop at 50 s came in both runs of that build
and in no other. For every recogniser,
over the voice or not, and whether `gateKnowsTheUser` acts or not. The
line:

| | Voice quiet | Over the voice |
| --- | --- | --- |
| The user's level not known yet | -50 (the fixed -42, less 8) | -40 (-32, less 8) |
| Known, -20 | -45 (the watching gate's -37, less 8) | -40 |
| Known, loud (-10) | -38 (the ceiling -30, less 8) | -38 |

Over the voice means the words come while it plays and their sound
(with the slack) wasn't over before it began, as the from-afar test
reads it. While asleep faint words are kept, as the wake rule alone
judges them (`keepsFaintWords`).

**Why the from-afar test skips the voice, and why this one doesn't.**
The from-afar test (above) asks whether words were someone else's, as
loud as a person across the room, by whether their sound would have
opened the gate at the user's level; while the voice plays its echo is
in those windows and would set the level the words are judged by, so it
judges only words whose sound was over before the voice began. That
still holds. The faint test asks the other way round: whether there was
any sound near the words at all. The echo can only make a window
louder, so over the voice it keeps more, never less: it can't drop the
user's words for the echo's sake. And it reads the loudest window, not
the gate's 0.1 s, so one window of the user's speech near the words
keeps them.

**The 8 dB, from the nine recordings** (the seven of 2026-12-12 and the
two of 2026-12-13, replayed with Parakeet, every result with the gate
shut marked with its loudest window; a result is "near the user" when
its range is within 1 s of the gate being open):
- Away from the user's speech: with the voice quiet 90 results, 58 of
  them faint; over the voice 424, 314 faint. Most of the rest over the
  voice, -39 to -22, are the voice's own words heard back, which the
  call's echo test drops and the replay can't run.
- Near the user's speech: 245 results, 21 of them faint (-45 to -64),
  every one read before or after the user's turn, not inside it. The
  nearest to the line on the user's side was a soft start read 0.4 s
  before the gate opened, at -44: over the line (-50 then, the level not
  yet known; -45 once known at -20, so 1 dB). A guess, and the next read of the same stretch takes in the
  louder words after it, so only a final whose whole range is faint is
  lost.
- With the rule acting, every turn of the user's in the nine stays a
  turn of the user's (88 and 10, as without it). Their word counts move
  both ways between two replays of the same call (Parakeet's reads
  aren't the same twice: one recording 269 words then 309, another 361
  then 287), so the replay can't count a word or two; read privately,
  the results dropped within half a second of a user's turn were all
  fillers before or after it, or over the voice at -42 to -67 inside a
  long one.

**Not known.** The owner's echo was quiet (-59 to -67 dBFS at the 90th
percentile in the first Dutch call): built-in speakers at the owner's
volume, with voice processing on. On loud speakers, or a microphone
nearer them, the echo sits higher, and words made of it can be louder
than the line: there the echo rules hold as before (the raised gate over
the voice, the echo test on what the voice said, `ungatedStop`'s stricter
test for words with the gate shut), and this one adds nothing. A user
who speaks very softly, more than 25 dB under their own level, has
those words dropped; none of the owner's were.

## Hearing: two recognisers, and a language per session (2026-12-12)

The owner speaks Dutch in some sessions and English in others, and
`SpeechTranscriber`, which the call was built on, has no Dutch. So a
call can be heard by one of two of Apple's recognisers, behind one seam
of the app's own, and each session keeps its own language.

**The seam.** `VoiceRecogniser` (`VoiceRecogniser.swift`) is all the
listener asks of a recogniser: `prepare(locale:hints:downloading:)`,
which downloads the model first if it isn't on the Mac and returns the
locale used and the audio format it wants; an input the feeder hands each
buffer to (`VoiceRecogniserInput`, on the audio thread, converting if the
format differs, and keeping where in the fed audio its first buffer
began); `finalize(through:)`; results as `VoiceRecognised` (final or
guess, text, start and end in the fed audio); `stop()`. `VoiceText.Heard`,
the pause, echo and stop rules read only those, so another recogniser,
Apple's or not, conforms the same way and changes none of them (it did,
"Nemotron, a third recogniser", below). A recogniser that stops hearing
on its own says so once, with fixed words for why (`onEnded`: Apple's when its results end or fail, logged
`recognition: ended with an error (domain code)`; Nemotron's when its
audio, decoding, finish or reset fails), and never after the call's own
`stop()`. It ended in silence until a review of 2026-12-12. The listener
logs `call: hearing ended (why) with kind`, marks it in a recording, and
tells the call (`VoiceCall.hearingEnded`), which starts the same
recogniser again, then the other that hears the session's language,
once each (`VoiceText.recogniserAfterEnd`, tested), and hands it the
call at once, not between turns, since nothing is heard meanwhile. One
that ends again within 30 s counts as the same trouble
(`hearingWorksAfter`). Meanwhile the card says "Not hearing you", in a
line of its own over every status and state (`VoiceCallCard.hearing`:
until the review of 2026-12-12 it was a status, which the next one, a
"Voice: ..." or a hint, replaced, the card then saying "Listening" over a
call that didn't hear), "Hearing you again" when it does, and "Can't hear
you" (hang up and call again) when nothing could be started; it never
says it listens when it can't. A recogniser made ready beside the call
(a language chosen, Nemotron loading) that ends while it waits to take
over has nobody to tell: `take` reads `endedOnItsOwn` and refuses it,
the call keeps the one hearing and says so ("Couldn't switch to Dutch",
"Nemotron stopped"), and a restart counts it as a failed try. Until the
review it took the call over the working one, deaf: a harness had the
old code stop the hearing recogniser for
one that had ended, and the new keep it. A mute or a sleep stays
as it was (they are the call's, not the recogniser's), and a change of
language or Nemotron taking over meanwhile brings hearing back by
itself. None of it has happened in a call: proved by the rule's test and
by reading, not by a recogniser made to fail. The seam changed nothing
in what the built-in recogniser hears: the owner's five recordings of
2026-12-12 (63 turns), replayed with the old code twice and with the
seam, had 60 and 62 turns end within 0.3 s of their counterpart (57 and
60 of them with the same words), where the old code against itself had
60 (58): the rest are turns one run splits differently from another.

**The two.** Both through `SpeechAnalyzer` (`AppleRecogniser`), measured
on this Mac on 2026-12-12:

| | Speech recognition (`SpeechTranscriber`) | Dictation (`DictationTranscriber`) |
| --- | --- | --- |
| Languages | 45, no Dutch | 54, Dutch (Netherlands, Belgium) among them |
| Options | as always: volatile and fast results | punctuation; volatile results and frequent finalization; each word's time range |
| A word first in a guess, after it ends in the audio | median 0.62 to 0.66 s (three English files) | median 0.41 to 0.53 s (the same three, and four Dutch) |
| A guess's range | from where its stretch began to the audio fed | from where its stretch began to its last word, 0.1 to 0.2 s before the audio fed |
| A final's range | from where the last final ended | from its first word |
| Punctuation | in the text | a sentence's mark comes at the start of the next stretch ("? What is in"), or alone as a final of no length |
| Technical words | good | weaker ("the bill is failing", "pool request") |

What the call's rules assumed of the first holds for the second, with
one exception the recogniser itself takes care of: a result with no
word in it would close the stretch open after it in `Heard`, and a mark
in front is a stray character in the turn, so for dictation a result
with no letter or digit is dropped and marks before its first word are
taken off (`AppleRecogniser.deliver`). Its time range is kept. The pause
rule reads a trailing comma and the last word, never a full stop or a
question mark, so dictation's punctuation, here or not, changes no turn's
end; the wake rule reads a comma or question mark after the name, and
falls back to the pause after it (`afterWake`'s stretches) when the
mark isn't there. A guess's words still span its
whole stretch, so words with the gate shut are measured against the same
windows (`isFromAfar`). The timing line's "how far behind" is the audio
fed less a result's end: about zero for speech recognition by
construction, 0.1 to 0.2 s for dictation, neither the lag above.

Fed generated speech through the real listener
(`scripts/replay-voice-turns.sh --recogniser dictation --language nl-NL
--words --rules`, 2026-12-12; `say` voices Xander and Samantha, which are
easier to hear than a person): every turn ended 1.1 to 2.0 s after its
last sound, as with speech recognition, so finalize returns in time;
"Stop." and "nee wacht even" ask to stop; "Hey Claude, are you there?"
wakes. On two of the owner's English recordings dictation ended the same
turns within 0.8 s of speech recognition, with about as many words.

**Which hears a call.** Settings, Voice, Recogniser is the one a call
prefers; a session in a language it doesn't hear is heard by the other
(`VoiceRecognition.choose`, `VoiceText.recogniser(for:preferred:supported:)`).
Nobody has to know which recogniser has which language: Dutch is heard by
dictation whatever Settings says. The call's start says which in its
detail ("Hearing Dutch (Netherlands) with dictation") and in the log
(`call: hearing nl_NL with dictation`). Changing the recogniser in
Settings to one that doesn't hear the language set there, in any
region, moves the language at once to the nearest it hears (the Mac's,
English: `VoiceText.fallbackLocale`), shown in its row, so a call never
fails on it. One that hears it in some region leaves it alone, "as the
Mac" too (`VoiceText.settingsLocale`), so switching recognisers back and
forth never changes it by itself: until 2026-12-12 only the very locale
counted, and a Mac in English (Canada), or English with the Netherlands
region, had "as the Mac" made a fixed English (United States) by
choosing Nemotron, which knows no regions, and kept it after. A language not on the Mac yet is in the menu
under "Downloaded at the first call", and a call that needs it says
"Downloading Dutch…" while it does.

**A language per session.** The session's own language comes first, the
Settings one is the default (`VoiceSettings.language(for:)`). It is kept
in the app's defaults, one dictionary by session id
(`VoiceCallSessionLanguages`), not in `sessions.json`
(`../../docs/decisions.md`, 2026-12-12): an entry goes when the
dictionary is next written and its session is neither open nor archived.
The voice is chosen per language (`VoiceCallVoices`, by language code:
Settings, or the card's menu), so a Dutch call speaks with the Dutch
voice chosen once; the one voice of before (`VoiceCallVoice`) still
counts for its own language. The mind is told the language in its
system prompt ("This call is set to Dutch: speak it"), and a call that
carries on with a kept mind is told again in its first note, so the
first reply is in the call's language.

**The card's language pull-down** (2026-12-12, the owner after a call:
"the language menu hidden behind right-clicking the microphone button is a
bad place for it, nobody will find it"). The call's language is a control
of its own on the card's row, before the mic: one of the row's circles,
with the language's code in it and nothing else (`LanguagePullDown`).
"EN", "NL": the one fact a person who speaks Dutch in one session and
English in another wants at a glance. The circle is drawn by the view
that draws the mic and the moon (`RowCircle`): 28 by 26, their fill, a
little stronger under the pointer, lit while the menu is open as the
mic is while muted, and the letters in the symbols' colour, so they dim
with them while muted or asleep. The letters are the symbols' 11pt
medium, rounded, tracked 0.2: semibold and 10pt were rendered beside
them at 4x and read heavier or smaller than the mic's stroke. The code
in capitals, at most three letters, never the region and never a name
("YUE", a step smaller at 9.5pt) (`VoiceText.languageBadge`, tested):
English (Canada) and English (United States) are told apart by the
menu, the tooltip and VoiceOver. Its tooltip is the full name
("Language: Dutch (Netherlands)"), and to VoiceOver it is a pop-up
button named Language whose value is that name, pressed to open the
menu. A press opens the menu at once, on the press as a Mac menu does,
under the control with its left edge on the control's, or over it when
the screen has no room below, which is the case on the card's own place
at the bottom of the screen (`CardPullDownView.menuOrigin`); lit while
it is open. The press is an AppKit view's over the drawn circle
(`CardPullDownView`), so it never reaches the card's drag, and the
card's edges are well clear of it.

What the menu has (`VoiceCall.callMenu`): Language, every language a
recogniser on this Mac has installed, each once and none of them named
by recogniser, the one in use ticked; Other Languages, a submenu of those
Apple's recognisers can fetch, "Downloaded when chosen" (chosen, the card
says "Downloading Dutch…" and the call goes on as it was meanwhile);
Voice, the voices installed for that language, best first, or the
chosen engine's; Record This Call, ticked while it records, greyed while
muted or asleep, as the menu bar item's is; and Voice Settings…, which
brings Wortel forward with Settings on Voice. What is decided
once stays in Settings and is reached from there: the recogniser,
the speaking engine and its download, Nemotron's and Parakeet's
downloads, the pause.
Mute, sleep and End are the card's buttons and are not repeated. Chosen
there, a voice is that language's from then on, in every session, and
this call's from its next piece; a language is this session's from then
on.

When it is there: in a call, awake, muted or asleep (a language changed
while muted stays muted, "A language changed mid-call" below). Not while
the call rings, starts, failed or ended, nor while another call waits
(Later and End & Answer have the row). While it starts the menu has
nothing to change yet, and "Preparing speech recognition…" needs the
room; it comes in with the call's first state, already saying the
session's language, which the call knows from its first moment (the
session's own, or the Settings default). During a switch it says the
language the call is going to from the moment it is chosen, while the
label says "Switching to Dutch…", and goes back only if the switch
fails ("Couldn't switch to Dutch"): it never flickers between the two.

The mic is only mute again: a plain button. From ea666563 to this change
a right-click, a Control-click or a press held half a second on it
opened this menu, timed beside the button (`MicMenuAnchor`,
`MenuCatcher`), and VoiceOver had it as the mic's action "Language and
Voice"; all of that is gone. A right-click or a Control-click anywhere
on the card (not in its clear margin) still opens the same menu, at the
pointer (`CardPanel.onContextMenu`), for the hand that reaches for it
there; the pull-down is the way to it that can be seen. The mic acts on
its release, as every button on the Mac does, and as it did before it
had a menu; nothing on it waits on a press any more.

First built as a capsule of its own: the End pill's 44pt width, "EN-US"
in 11pt semibold with a chevron. In a real call the owner found it loud
and not of the row: a third shape, bold letters over a fill that hardly
showed (2026-12-12). It is a circle like its neighbours since.

Placements tried in off-screen renders and turned down (2026-12-12): the
language's name in the capsule ("English", "Dutch"), which reads well
but is twice as wide, differs from language to language and leaves the
muted label less room; a borderless pull-down at the start of the
status row, which read as part of the label and pushed the state along;
one after the label, which moved every time the label changed (Listening,
Thinking, Speaking); and a globe glyph, which says there is a language
without saying which.

**A language changed mid-call** (`VoiceCall.chooseLanguage`). Its
recogniser is made ready at once (`VoiceListener.prepareNext`, the
download said on the card if there is one), and the card says
"Switching to Dutch…". It takes over at the first moment no turn of the
user's is in hand (`VoiceListener.isBetweenTurns`: the gate shut, no
words since the last turn, no catch-up, finalize or pause counting,
nothing held) and the voice is quiet, the call listening or asleep:
checked every 0.1 s, so when the call is quiet it is within about a
second of the choice, and otherwise at the end of what is being said,
so no turn is heard half in one language and no reply changes voice
halfway. Then the new recogniser is fed from the next buffer and the old
one stopped (`VoiceListener.take`), the voice speaks the language
(`VoiceSpeaker.speak(in:)`), the mind gets a note it doesn't read out
("The user switched this call to Dutch…", `VoiceBrain.carry`), and the
card says "Hearing Dutch" for two seconds. A mute or a
sleep stays as it was, and the call, its mind and the record go on. The
last choice wins; one that fails says "Couldn't switch to Dutch" and
leaves the call as it was. The events file marks the change.

**Dutch in what the app says.** The mind answers in the call's language;
what Wortel says itself, without the mind, is in it too
(`VoiceText.ownLine`): "Ik ben er." on waking, and the line for a mind
that stopped. (A call said "I'm listening." or "Ik luister." as it
started until 2026-12-12; the owner asked for a call that opens quietly,
and the card already says it listens. Since 2026-12-13 a tone, no word,
says the microphone is on: "Two tones: ready and hang-up".) What the card shows stays
in English, as the rest of the app does, and so do the notes to the mind,
which it reads and never says. Dictation's Dutch, generated speech fed
through the listener (2026-12-12), set the word lists:

- "word wakker" (written "wordt wakker"), "ben je er", "ben je daar" and
  "ik ben terug" woke nothing; they are wake phrases now, as "are you
  there" is, and "Claude, ben je er?" wakes without sending "ben je er"
  on, as its English does. "Hé Claude" and "hallo Claude" woke already.
- "Hou op" didn't ask the voice to stop; it does now, as "hold on" does,
  and "hou", "houd" and "genoeg" are stop words over the voice.
- A held turn closed with "dat is het" waited the long pause, as "het"
  is a word that goes on mid-sentence; a turn that ends on a closing
  phrase is over now (`pauseToEndTurn`).
- "Eh", "ehm" and "nou" alone came back as no words at all, so the
  filler rule never sees them; "ja" and "oké, prima" are backchannels.

Not fixed, and not known on a person's voice: "Hoi Claude" was written
"Home Claude", which doesn't wake; dictation left a trailing "en" off
("ligt en" came back "ligt."), so that turn didn't get the long pause;
and "Dat was het." or "That's it." after a question came back as
nothing, from speech recognition too, which looks like the generated
voice more than either recogniser.

## The voice's download (2026-12-16)

Supertonic 3 and Nemotron are downloaded together, as "the voice", on one
click: the welcome's Download Voice, the call card's offer, or Download and
Try Again on their rows in Settings ▸ Speech Models. Nothing is fetched
without a click (the privacy page says so, and Supertonic's licence is
shown before it). One owner, `VoiceSetup` (`Wortel/Voice/VoiceSetup.swift`,
main thread, observable), so the welcome, the titlebar's phone, the call
card and Settings read the same. Its rules are `VoiceSetupRules`
(Foundation only, tested).

- **Offered only on macOS 26 with Apple silicon**
  (`VoiceSetupRules.isOffered`, read at run time): the models need the
  Neural Engine, and on Intel the speed check would mark them slow. On
  Intel, Settings lists them with no Download, saying what they need
  (2026-12-30).
- **5 GB free first.** The data folder's volume is read
  (`volumeAvailableCapacityForImportantUsage`, off main) before anything
  is fetched; less, and each model stops with "There isn't enough free
  space. Free at least 5 GB, then try again." A disk that fills as it
  comes down stops the same way.
- **Supertonic first**, being smaller (222 MB): the welcome can play it
  (`VoiceSetup.supertonicReady`) while Nemotron (621 MB) comes down. 843 MB
  in all (`VoiceSetup.downloadBytes`). The welcome's Hear It
  (`WelcomeVoiceSample`) loads the model, makes one sentence in Female 4,
  lets the model go and plays the sound through an `AVAudioPlayer` of its
  own, kept for a second press: never during a call, and with no
  microphone or call audio.
- **The network.** A download stopped by the network (offline, a timeout,
  a stall, a rate limit, a 5xx) waits (`VoiceModelState.waiting`) and goes
  on by itself, from the files and partial files that came down: once the
  Mac is back online (`NWPathMonitor` on the main queue, read each second
  while it waits), or, online, after 5 s, doubling each time it fails again
  without getting further, at most 5 minutes (`VoiceSetupRules.retryDelay`).
  Every model's download does this, Parakeet's too; Cancel stops it.
- **Files gone upstream.** Supertonic's upstream was archived on
  2026-09-09 and the conversion is pinned to a revision on Hugging Face,
  which may go. Asked for a revision that is gone, Hugging Face answers the
  file listing with a 404 and a JSON object, which FluidAudio reports as
  `invalidResponse`; a file gone is a 404 for the file; a repository gone,
  401 (measured with curl, 2026-12-16). All of these, and any other 4xx
  but 408 and 429, stop the model with "It can't be downloaded right now:
  its files aren't on Hugging Face any more." (`VoiceModels.signal`,
  `VoiceSetupRules.outcome`). Calls stay on Apple's.
- **The phase** over both (`VoiceSetupRules.phase`): not downloaded,
  checking space, downloading (which model, whether it is being set up,
  bytes done and total over both, about how long is left), paused (the
  network), failed (no space, files gone, too slow, couldn't be set up), or
  ready. Under way wins over a failure, so the ring turns while Nemotron
  comes down after Supertonic stopped. The time left is the bytes left at
  the rate over the last 8 s, read once a second while it runs, and 10 s
  for each model still to set up.
- **What a call uses unless chosen** (`VoiceSettings.recogniser`,
  `VoiceSpeaking.chosenEngine`): the best ready, Nemotron and Supertonic
  once their marks say ready, Apple's until then. A choice stored in
  Settings stays, Apple's too; nothing was migrated. Supertonic's voice is
  Female 4 unless one was chosen.
- **A call started mid-download** runs on Apple's from its start. Once
  Nemotron is ready, and it is what a call starting then would hear with,
  it is loaded and takes the call at the first moment no turn is in hand
  and the voice is quiet (`VoiceCall.watchVoiceSetup`, `takeDownloaded`);
  once Supertonic is, it is made and loaded, and speaks from the first
  reply that begins after it has loaded (`VoiceSpeaker.adopt`: each reply's
  engine is decided as it begins, so the one in progress stays Apple's).
  Read once a second while one of them is still to come.
- **Apple's Speech Recognition permission** is asked only when a call
  hears with one of Apple's recognisers: at the start of one that does, or
  when a call on Nemotron falls back (`VoiceRecognition.speechAuthorized`,
  asked in `AppleRecogniser.prepare` too). A call on Nemotron never asks.
  The microphone is still asked at the first call.
- **The Settings language never moves** for a fall back: a language
  Nemotron doesn't hear is heard by Apple's for that call
  (`VoiceRecognition.choose`), and the stored default stays as it is.

**Checked**: the rules' tests and the build. **Not checked**: a real
download through it (the models were not fetched for this), the network
dropping mid-download, a revision really gone, a call taking either model
mid-call, and a first call on Nemotron with Speech Recognition never asked.

**Where the download shows, outside Settings** (2026-12-16). Its words
are `VoiceSetupLook` and `VoiceCallBackLook` (Foundation only, tested).

- **The titlebar's phone** (`VoiceCallButton`, `VoiceDownloadRing`). While
  the voice comes down, a thin ring around the phone: 25pt across in the
  28pt button, at the glyph's own stroke (1.25pt), the track at the
  disabled glyph's strength and the arc at the glyph's, from 12 o'clock
  clockwise; fainter where it stopped while it waits for the network; a
  quarter of it turning while the free space is read (still, with Reduce
  Motion, only the track). It fades in, moves on with each count in 0.4 s,
  and when the voice is ready closes the circle, holds a moment and fades.
  Its tooltip says what is coming down: "Downloading the voice: 312 of 843
  MB, about 2 minutes left", "Setting up the voice for this Mac", or that it
  paused at 312 of 843 MB and goes on by itself; then what a click does,
  which is unchanged (it calls the session in front). When the download
  stopped, the ring goes and the phone carries a small "!" badge on its
  lower-left corner, where Apple puts the phone's badges
  (`phone.badge.checkmark`, its checkmark filled and an exclamation mark cut
  out), drawn in the glyph's colour; its tooltip is the reason and
  "Settings ▸ Speech Models has Try Again". It goes when a try starts again
  or the voice is ready. A shape, not a dot: red is a missed call, blue a
  call-back waiting. The ring and the "!" show beside the plain phone and a
  call-back's blue dot (the dot sits on the ring's edge with a gap cut
  around it); a call on, ringing and a missed call keep their own looks
  (`VoiceCallBackLook.wearsDownload`). Only on a Mac the voice is offered
  on; a refused Move to Trash is not the download's, and shows nothing.
- **The call card** (`VoiceSetupCardLine`). Where the words go while no
  turn is shown, never over a turn, a failure or an agent too old: while
  the voice comes down, one quiet line at the foot of the area in the row
  label's type, "Better voice downloading, 64%" (rounded down, so never
  100 before it is), "Better voice paused at 64%" while it waits for the
  network, "Better voice setting up" at the end; gone once it is here,
  when the call takes it between turns. A failure is said there only to
  someone who pressed the card's Download ("Better voice not ready." and
  the reason); otherwise the card stays quiet about it.
- **The one-time offer** (`VoiceSetupLook.offersDownload`). At a call,
  where the voice is offered, nothing of it is under way, failed or here
  (one model here and the other not counts as not downloaded, offered for
  what is left), and it has not been offered before: "Get the better voice
  (843 MB)" in the turn's large grey type, "Hears and speaks on this Mac.
  Supertonic’s licence rules out some uses." under it with the licence's
  link, then Download (the card's grey pill; `VoiceSetup.start`) and Not
  Now. It is decided as the card opens and shown for the rest of that call
  between turns, until Download or Not Now closes it. Once it has been on
  the card, it is never offered again, answered or not: the UserDefaults
  key `voice.downloadOffered` (`VoiceSetupLook.offeredKey`, a Bool) is set
  then. The welcome's Voice page sets the same key when it is answered
  (Download Voice or Not Now), so someone who said Not Now there isn't
  offered it again at their first call. Who already did the welcome needs
  no flag of its own: for them the key is simply not set.
- **The Setup popover** (`PermissionsView`, `VoiceSetupRow`). An optional
  Voice row while the voice isn't here, read as the popover opens: its
  size and the licence with Download, then how far and about how long is
  left with the system's small ring, a spinner while the space is read or
  it is set up, the waiting line with the ring stepped back, the reason
  with Try Again, or the checkmark once it is ready while the popover is
  open. It never raises the permissions icon's dot.

**Checked** (2026-12-16): the rules' tests and the build; the ring (at
38%, paused, turning, with the blue dot's gap, in a flipped and an
unflipped view) and the "!" with and without the dot, drawn offscreen by
`VoiceDownloadRing` itself in light and dark at 2x and 8x; the offer's
note (381 of the card's 388 points) and the Voice row's detail (two lines
at 212 points) measured. **Not checked**: any of it in the running app
(the ring's motion, the titlebar's glass under it, the card's offer and
line, the popover's row), and a real download behind them.

## Nemotron, a third recogniser (2026-12-12)

NVIDIA's Nemotron-Labs-Unified-ASR 0.6B, through FluidAudio's
`StreamingUnifiedAsrManager` (`Wortel/Voice/VoiceNemotron.swift`), behind
the same seam as Apple's two ("Hearing", above). It hears 25 languages,
Dutch among them, with one model (`VoiceText.nemotronLanguages`), streams
a guess about every 0.2 s, and in the research never rewrote a word it had
given (0 of 859 guesses).

**How a final is made.** It has no finals of its own and nothing like
Apple's `finalize(through:)`. A loop on main (`NemotronRecogniser.run`)
takes what the microphone's thread put in its feed, gives it to the model,
asks it to decode what it can, and hands on a guess when the text changed.
A `finalize(through:)` waits until every sample fed through that point has
been given to the model, which is always so by the time it is asked: the
feeder puts a buffer in the feed before the fed audio counts it. Then the
model is asked to `finish()` (it decodes the 0.4 s it holds back), the
text is handed on as the final, and the model is `reset()`; the next
sample starts a new stretch. What the model had been given past `through`
is in that final; what was still in the feed is the next stretch's.
Nothing is given twice or dropped: the samples are counted here, and a
stretch's times, which the model starts from 0 at every reset, are moved
by where it began. A finalize asked for while a guess is being decoded
waits for that step; one through a point already final returns at once.
So does a finalize or a forget asked before its first buffer (a take-over
just as a turn ends, or a mute in the moment after it): there is nothing
to finish or drop, and until the review of 2026-12-12 it read the stretch
as beginning at 0 s, so a finalize waited for audio that had already gone
by and never returned, and a forget dropped the first seconds it was
given. Measured with a harness (Nemotron taking a call over 90 s in, a
forget and a finalize through 90 s before its first buffer, 30 s of
speech after): before, 0 words in finals and the finalize never returned;
now 34 words, the finalize back at once, 0.00 s forgotten.

The feed is two arrays that change places under its lock: main empties
its own and makes room in it outside the lock, and the microphone's thread
only appends, into room made for it, so nothing is allocated in the lock
that thread takes.

Its own final: Apple's recognisers end a stretch after a pause by
themselves; Nemotron never does, and a stretch would run on to the next
turn's end, carrying at its start words the call had set aside (echo,
someone across the room). So once it has decoded 3 s past its last word
(`VoiceText.ownFinalGap`, longer than any pause a turn ends on) it
finishes the stretch itself.

**Where its words are.** Its token times place a word later than the
sound, against speech recognition on the owner's calls: starts by 0.28 s
(median), ends by 0.12 s. Both are taken off (`VoiceText.nemotronSpan`), so
the rules that read a result against the loudness, the voice and a mute
read it as they read Apple's. A guess runs from its first word to its last.

**Mute and forgetting.** `forgetHeard` (a mute, a sleep, a click back)
asks every recogniser to `forget(before:)` the fed audio; Apple's need
nothing, Nemotron drops what is in its feed up to that point, drops the
stretch it was on and resets, so nothing heard before a mute can come back
in the model's context after it.

**A language switch** makes a new model: the language is a prompt fixed
when it loads. It is made ready beside the call, as any change of language
is ("Hearing", above), and takes over between turns.

**The call follows the one that took over.** The language a recogniser
hears can differ from the one asked for (Nemotron hears Dutch where
speech recognition doesn't). Once one takes over, the call's language,
the speaker's and the mind's language note are the one it hears
(`VoiceCall.follow`), as a language chosen from the microphone's menu
already was, and hearing started again after an end reads that one. A
recogniser that ended on its own while it waited is never handed the
call (`VoiceListener.take` says no, and the one hearing keeps it); the
card says so for 4 s.

**Taking over** gives the new recogniser the last second the old one
heard first (`VoiceText.leadIn`), from the buffers the feeder keeps for
that, but nothing from before the last sound went quiet: a take lands at
the first quiet moment, which can be the moment the user starts again.
Twice on 2026-12-12 the first command after Nemotron took a call over
came out as another word. Measured on short turns cut from the owner's
recordings, against Parakeet TDT v3 run offline on each as the reference
(a harness, nothing played):

- Nemotron alone, its stretch begun at a set point around the gate's
  first sound, 12 two- or three-word turns: begun 0.2 s after the sound,
  0 right; 0.1 s after, 2; at it, 5; 0.1 s before, 7; 0.25 s or 0.5 s
  before, 8; 1 s before, 7; 2 s before, 6. Cold and warm (after a
  finalize, as mid-call) the same: every stretch starts from a reset.
- The real listener, speech recognition hearing from 3 s before the turn
  and Nemotron taking over at its first sound or 0.1 s after it, 25 two-
  or three-word turns: without the lead-in 7 and 2 right; with it 8 and
  9 (10 and 11 counting a turn whose earlier words, from the 3 s before,
  were joined to it); Nemotron hearing the same turns alone, 12 (13).
  Of the rest, two came back empty; the harness takes over whenever told,
  mid-turn too, which a call never does, and that wasn't looked into
  further.

**The model.** FluidInference's Core ML conversion, a pinned revision
(`VoiceModels.nemotron`, set beside Supertonic's in one place before
either is fetched or loaded), with the 0.56 s streaming context and
8-bit encoder weights the research measured: 620.9 MB, in the data
folder's `voice-models/nemotron-labs-unified-asr`, fetched only on the
Download button in Settings (never by choosing it, never by a call), then
loaded once to prepare it, with a mark written only after that (as
Supertonic's, "Supertonic 3", above). Remove puts it in the Trash.

The mark means it works at speed: after loading, it decodes 2 s of
silence, timed. On this Mac that took 158 to 161 ms on the Neural Engine
and 528 to 539 ms on the CPU alone. If it takes more than half the
audio's length (`VoiceText.runsTooSlowly`) three times running, two
seconds apart (`VoiceText.readyCheckTries`; one slow check on a Mac busy
with a build is taken again), the mark says slow instead,
the row says "It runs too slowly on this Mac right now, which a nearly
full disk can cause. Free some space, then try again." with Try Again
and Remove, and no call is handed to it. Supertonic's mark is written the
same way, after a timed sentence (`VoiceSupertonicModel.prepare`).

**Falling behind in a call.** What the person feels is how late the
words are, so that is what is checked: after each decoding step, how much
audio is waiting in the feed for the next (`VoiceText.LagWatch`). A model
that keeps up leaves about a step's worth, whatever share of the audio's
time it takes; one slower than the audio leaves more at every step,
without end. More than 2 s waiting at every step for 5 s
(`VoiceText.behindLag`, `behindFor`) and the recogniser ends as fallen
behind. The call then goes back to the recogniser it would otherwise use,
through the same path as any end of hearing ("Hearing again", above),
without trying Nemotron again in that call, and the card's hearing line
says "Nemotron fell behind". The stop line ends with the audio waiting
after a step (median, 90th, most).

Until 2026-12-12 it checked the decoding time instead, every 5 s of audio,
and ended at two checks in a row over half the audio's time. That ended
Nemotron twice in one evening of the owner's calls on a Mac busy with
builds and replays: 2,766, 2,615 and 3,164 ms per 5 s, while the call's own
line said decoding took 44 to 48% of the audio's time overall and each
word came back 0.51 s after its end (median, 0.59 s at the 90th). It was
keeping up; the calls got worse after the fall back to speech recognition.
In the harness (the app's recogniser, a recording fed in real time, each
step made to take a set share of the audio's time): made to take 65%, a
whole 489 s call (70% overall, with the finals), and 45%, a whole 247 s
call (52%), it never ended, with at most 0.40 and 0.20 s waiting after a
step; the old check would have ended both. At 1.2 times the audio's time
it ended 21.4 s into the call, at twice 11.4 s, with 3.0 and 5.4 s
waiting by then. A model that never returns from a step
isn't caught: the check comes at a step's end. The card's path was not
seen in a call.

**A call with it.** Nemotron is chosen, or nothing is and its model is
ready (the default since 2026-12-16), and it hears the session's
language: the call starts on it, with no hand-over
(`VoiceCall.prepareRecognition`); it loads in under a tenth of a second once Core ML
has set it up. If it can't start, the call hears with Apple's and doesn't
try it again. Until 2026-12-16 the call started on Apple's recogniser and
handed over to Nemotron between turns once it had loaded beside it
(`VoiceCall.takeDownloaded`, still how Parakeet takes a call, and how
Nemotron does when its download ends during one).
Not ready: the call hears with Apple's, the start's detail says "until Nemotron is
downloaded", and the card "Nemotron isn't ready yet". It hears only once
its model is ready (`VoiceRecogniserKind.usableLocales`), so the session
language rules (`VoiceRecognition.choose`) and the call's menu count it
then and not before; a language it hears and the one preferred doesn't
goes, in order, to speech recognition, dictation, Nemotron, then
Parakeet.

**No hints.** FluidAudio can bias Nemotron towards words (vocabulary
boosting), but only with a second model, English-only Parakeet CTC, and a
second pass over the turn at every `finish()`: another download, a delay at
every turn's end, and nothing for Dutch. The hints are left out.

**Measured on the owner's seven recordings** (2026-12-12, through the real
listener, `scripts/replay-voice-turns.sh
--recogniser nemotron --words --smart --rules`, one replay at a time;
Apple's two through the same replay):

| | Speech recognition | Nemotron | Dictation |
| --- | --- | --- | --- |
| Turns (with words) | 109 (75) | 94 (91) | 92 (86) |
| Words | 1130 | 1192 | 1106 |
| Turn end after the last sound, median and 90th | 1.71 s, 16.3 s | 1.16 s, 1.95 s | 1.20 s, 2.05 s |
| Speculations kept, thrown as revised, thrown as the user went on | 38, 28, 15 | 70, 3, 11 | 57, 17, 11 |
| A word given back after its end in the audio, median | 0.62 to 0.66 s ("Hearing", above) | 0.50 s (0.64 s at most) | 0.41 to 0.53 s |
| A final, `finalize` to its return | | 31 to 39 ms median, 73 ms at most | |

Speech recognition's 34 turns with no words are its stray finals (a lone
full stop), each ending a "turn" long after the sound, which is its 90th.
Nemotron's words differ from speech recognition's by about a fifth either
way (214 of speech recognition's not in Nemotron's, 171 the other way),
nearly all where speech recognition misheard, or wrote a stretch of
Dutch spoken off to the side as English words. It almost never
revises (3 speculations thrown as revised against speech recognition's
28), which is what it was chosen for. Like dictation, it gives words
sooner than speech recognition, and the pause rule then ends a turn a
little sooner: 7 of its turns ended while the user was already talking
again, as 7 of dictation's did and 3 of speech recognition's. The stop words, the wake
phrase and the words that hold a turn read its text as they read Apple's
(11 turns asked to stop, 9 sounded unfinished, "Hey Claude" woke; 8, 8
and the same wake for speech recognition, 13, 8 and the same for
dictation), and no rule needed a change for it.

The mute in 2026-12-12-152146: what was said while muted (5 words in the
first mute, 16 in the second) was dropped at the unmute, and nothing of
it reached a turn. The Dutch stretch of 2026-12-12-132728, heard in Dutch:
Nemotron wrote it as Dutch mixed with English words, in two turns,
where dictation made one short turn (four turns over the whole recording
against dictation's three), and speech recognition has no Dutch.

Loading: 7.2 s the first time after the files were fetched (Core ML
setting the encoder up for the Neural Engine), then 0.06 to 0.08 s.

Turn ends since its finals stopped waiting the grace (2026-12-12 review,
the same replay before and after, on two recordings): every Nemotron turn
ended about 0.1 s sooner, a median of 1.15 s after the last sound before
(five turns) and 1.05 s after (six: one turn split in two), the one long
turn 2.02 s and 1.92 s.

**Short turns, the three recognisers** (the same 2026-12-12 harness, each
alone through the real listener from 1 s before the turn, 54 turns of one
to six words cut from the owner's eight recordings, Parakeet TDT v3
offline as the reference): of the 25 of two or three words, speech
recognition got 14 exactly right, Nemotron 12, dictation 11; of all 54,
33, 27 and 23. Too few turns to tell the three apart on short answers;
the reference is a model too, not a person's transcript.

**Nemotron and Supertonic 3 at once** (a harness of its own, nothing
played: 50 s of speech fed in real time while Supertonic made a sentence
every 1.5 s, run twice): Supertonic made a piece in 105 ms (median, 110
ms at the 90th) against 100 ms alone; Nemotron gave a word back 0.46 s
after its end against 0.46 s alone. Neither slows the other enough to
matter.

**On a Mac short of disk.** Partway through these measurements the Mac's
disk filled (a few hundred megabytes free) and Core ML stopped running
either model on the Neural Engine: the same harness then used 40 s of
CPU where it had used 1.6 s, Supertonic took 0.68 s a piece, and
Nemotron fell seconds behind, so turns ended seconds late. With space
free again it was as above. Each Nemotron recogniser logs, as it stops,
how it kept up (`nemotron: N finals asked for, N of its own, finishing a
stretch median N ms, ...; a word given back N s after its end, median,
...; decoding took N% of the audio's time`), and the replay prints the
same line at its end, so a Mac in that state shows. Since the review of
2026-12-12 the ready check and the check every 5 s act on it ("The
model" and "Falling behind in a call", above). A Mac with its disk full
couldn't be made again on purpose, so neither has been seen catching
that state itself; the CPU alone, which is what Core ML fell back to,
passes both.

**Licences.** The weights are NVIDIA's, under the OpenMDW License 1.1:
use without restriction, the licence and notices kept by whoever
distributes them, the grant ended for anyone who sues over the model's
patents or copyright, nothing on what is transcribed. Wortel doesn't
distribute them: each Mac fetches them from Hugging Face. FluidAudio is
Apache-2.0, and the `NemoTextProcessing` library it links (Apache-2.0)
is not used on this path. `THIRD-PARTY-NOTICES.md` has both.

## Parakeet, a fourth recogniser (2026-12-13)

NVIDIA's Parakeet TDT 0.6B v3, through FluidAudio's `AsrManager`
(`Wortel/Voice/VoiceParakeet.swift`), behind the same seam. It hears the
same 25 languages as Nemotron (`VoiceText.parakeetLanguages`), and in the
research on the owner's recordings, read once per turn, it got as many
short turns exactly right as any (18 of 19, as dictation; Nemotron 17,
speech recognition 14; 51 of 62 clips, 2.8% of words
wrong, against Nemotron's 56 and 1.5%). It isn't made to stream: it reads
a stretch whole. So it is read again.

**How it hears.** A loop on main (`ParakeetRecogniser.run`) takes what the
microphone's thread put in the feed (`VoiceSampleFeed`, Nemotron's), adds
it to the stretch, and every quarter second (`VoiceText.parakeetStep`)
reads the stretch again from its first sound, whole, with a fresh decoder
state and the stretch's own `BatchWindowReuseContext`, so a read past 15 s
stays at 70 to 80 ms. Each read gives every word so far; a guess is
handed on when the text changed. FluidAudio's `SlidingWindowAsrManager`
is not used. A `finalize(through:)` waits for every sample through that
point, reads the stretch once more and hands that on as the final; the
next sample starts a new stretch. Its own final is Nemotron's: 3 s read
past its last word (`VoiceText.ownFinalGap`). A read with no words keeps
only the last second (`VoiceText.parakeetKeepsBeforeWords`), so quiet
isn't read again and again and a word just begun is read whole. A
guess the next read takes away again is answered with an empty final, so
it doesn't stand, and the stretch keeps its last second the same way,
read again whole: until the review of 2026-12-13 the whole stretch went,
so a word read away for one read ("Hang" under the floor below) never
came back when the model was surer of it. A
`forget(before:)` drops what came before its point and starts afresh
there. Reads shorter than 0.3 s are padded with silence, as the model
needs.

**Where its words are.** A word ends at its last letter or digit, not at
the end of a punctuation token after it, which runs to the end of the
audio read: "Yeah." read at the end of a stretch ended seconds after the
word did (`VoiceText.parakeetWords`). How sure it is of a word is its
least sure token with a letter or digit: the punctuation after it can be
far less sure ("Stop" 0.92, its full stop 0.31), and counted, it made a
"Stop." look like sound to the floor below. In the seven recordings'
replay, 318 of 8,160 marks in its reads were under 0.4, and 64 reads of
one or two words would have been no words for a mark alone.

**What changes after it is shown.** Read again, a word can change: in the
research 15% of words changed after they first showed, and in the
replays below 615 of 1,818 of Parakeet's guesses changed a word already
shown. Every rule that acts on a guess reads it as it reads Apple's,
whose guesses change too: a speculation is thrown away when the words
differ (45 thrown as revised, against Nemotron's
4 and speech recognition's 28), a stop over the voice needs the gate open or a final
with the gate shut (`VoiceText.ungatedStop` keeps a guess waiting), the
wake phrase is looked for in finals only, and nods and the words that
hold a turn are judged on the turn's final text. None needed a change.

**A word or two it isn't sure of is taken for sound.** Over the voice's
echo, and in a quiet room, it wrote a word at a time ("yeah", "okay",
"mm") that the next reads took away again: in the replays, 283
guesses of one or two words with the voice audible and the gate shut,
232 of them under 0.4 (their words' mean), and 245 of the 283 read
away again. Shown, each began
or kept up a turn, held the pause open, and one that stood could stop the
voice or, over a question, be sent as the user's "yes". A read of one or
two words none of which the model is surer of than 0.4
(`VoiceText.parakeetHeard`, `parakeetLeastSure`) is now no words. What it
costs, on the 55 short turns cut from the owner's recordings (the
harness, each heard alone from 1 s before): 4 turns lose every word, all
4 heard wrong anyway; the 6 one-word turns all stay. In the replay
(below), turns with no sound of the user's went from 178 over the voice
and 42 in quiet to 54 and 3, and turns ended 1.15 s after the last
sound (median) instead of 1.54: those guesses had held the pause open.
The review of 2026-12-13 made two words count that the floor had wrongly
taken (a mark's doubt, and a word read away for one read), and they cost
some of that back: 72 and 13, turns ending 1.17 s after (2.81 s at the
90th, from 2.05). At most 13 of them began within a second of a read
taken away, so most of the rise is words no longer doubted for their
mark.

**The floor, chosen again (2026-12-13)**, with faint words dropped
("Faint words", above) and marks no longer counted, on the seven
recordings and the owner's two Dutch calls, one replay at a time:

| Nine recordings | Before (floor 0.4) | Faint words, floor 0.4 | Faint words, no floor |
| --- | --- | --- | --- |
| Turns with no sound of the user's: over the voice, in quiet | 81, 6 | 42, 5 | 60, 9 |
| Of those over the voice, not a nod (a reply the call would cut short) | 32 | 16 | 22 |
| Stops over the voice with the gate shut | 8 | 5 | 10 |
| Turns of the user's (their words) | 98 (2943) | 98 (2850) | 99 (2833) |
| Their end after the last sound, median: English, Dutch | 1.19, 1.85 s | 1.17, 1.18 s | 1.84, 1.87 s |
| Short real turns lost (55, each read whole) | 0 | 0 | 0 |

The floor stays at 0.4. Without it the made-up words come back (18 more
turns over the voice, 4 in quiet, 5 more stops with the gate shut) and
a guess of a word or two holds the pause open, the user's turns ending
0.7 s later; and it costs no short real turn: each of the 55 read
whole once, from 0.3 s before its sound to 0.3 s after, as a final reads
it, with marks not counted (the 4 lost above were heard through the
listener with marks counted). Word counts move both ways
between two replays of the same call, so the words column says nothing
finer than that every turn is still there. The stops with the gate shut
include the user's own, quiet under the voice; a replay can't tell
them apart.

**Language.** Parakeet tells which of its languages is spoken itself. The
`Language` FluidAudio takes only says which script its words may be
written in, and every Latin-script language's is the same but for three
that also take out words: French blocks English function words, Czech
and Slovak each other's letters. So a call in any Latin-script language
tells it "en", the plain Latin script; Russian, Ukrainian and Bulgarian
get their own, Greek its own (`VoiceText.parakeetScript`). The call's
language says which script, which voice speaks and what the mind is
told; the language heard is the model's. Measured (2026-12-13) after
the owner's Dutch call, where Parakeet wrote three short Dutch replies
as English that it read as Dutch with the turn around them: 131
stretches (every turn of the user's in the nine recordings, 43 of them
from the two Dutch calls with their short pieces cut alone, 88 English)
read with no hint, "en" and "nl" came out the same, word for word, all
131. Telling it the call's language can't make a short reply Dutch;
only more of the user's own Dutch around it could, which is not tried.
The language row and the
card's circle list its 25, with the row's note saying so: "What it
speaks. It hears any of these, as you speak them."

**The model.** FluidInference's Core ML conversion at a pinned revision
(`VoiceModels.parakeet`), its 8-bit encoder: 483.3 MB, in the data
folder's `voice-models/parakeet-tdt-0.6b-v3`, fetched only on the Download
button (`VoiceModelDownload.parakeet`, the same row and states as
Nemotron's), loaded off main in a detached task. Measured into a
throwaway data folder (2026-12-13): fetched in 7.9 s, prepared in 13.4 s
(Core ML setting it up for the Neural Engine, once), 2 s of silence read
as a call reads it in 281 ms, loaded again in 0.08 s. The mark means it
works at speed, as Nemotron's: the same half of the audio's time, the
same three tries.

**Keeping up.** The same rule as Nemotron's, the same code (`VoiceKeepUp`):
the audio waiting in the feed after each read, more than 2 s at every
read for 5 s and it ends, "Parakeet fell behind" on the card. In the
replays a read took 65 to 80 ms (median, per recording), reading took 25
to 31% of the audio's time, and at most 0.5 s of audio waited after a
read.

**A call with it** is as with Nemotron: the call starts with Apple's,
loads Parakeet beside it (`VoiceCall.takeDownloaded`), hands it the call
at the first quiet moment with the second before (`VoiceText.leadIn`),
and goes back to Apple's if it ends. Nemotron and Parakeet are never each
other's stand-in.

**Measured on the owner's seven recordings** (2026-12-13, the replay as
for Nemotron above, `--recogniser parakeet`, with `--results` saying what
the call would do with words over the voice, one replay at a time; a
replay has no record of what the voice said, so the echo test that drops
the voice's own words heard back can't run, and turns over the voice
count what the call's echo test would mostly drop):

| | Nemotron | Parakeet, no floor | Parakeet |
| --- | --- | --- | --- |
| Turns with the user's sound (their words) | 95 (1196) | 95 (2543) | 88 (2552) |
| Their end after the last sound, median and 90th | 1.07 s, 1.83 s | 1.54 s, 2.57 s | 1.17 s, 2.81 s |
| Turns with no sound of the user's: over the voice, in quiet | 1, 0 | 178, 42 | 72, 13 |
| Speculations kept, thrown as revised, thrown as the user went on | 74, 4, 12 | 44, 50, 12 | 48, 45, 6 |
| Words over the voice that would stop it: gate open, gate shut | 1, 2 | 25, 10 | 20, 4 |
| A word given back after its end, median per recording | 0.49 to 0.52 s | 0.22 to 0.44 s | 0.36 to 0.47 s |
| Its share of the audio's time | 20 to 21% | 20 to 27% | 25 to 31% |

The last column is after the review of 2026-12-13 (with the floor alone
it was 87 turns (2324 words), 1.15 s and 2.05 s, 54 and 3, 53, 36 and 6,
21 and 5). It ran after Smart Turn began deciding the pauses it is
sure of ("Smart Turn decides the unsure pauses", above), which only ever
makes a pause longer; the other two before it. Parakeet hears far more
under the voice than Nemotron does: words in sound too quiet to open the
gate, with the voice playing, that Nemotron leaves out, and twice the
words in the user's turns. Some are the voice's own words, which the
call's echo test drops and the replay can't; some, read privately, are
the owner talking over the voice. Which share is which, and so how often
a real call with Parakeet would be cut off or start a turn from the
voice, is not known until it is tried in a call. Speech recognition, in
the earlier replay (Nemotron's table, above), ended turns 1.71 s after
the last sound (median) and threw 28 speculations as revised.

**Licence.** The weights are NVIDIA's, under CC BY 4.0 (its model card):
any use, with credit and a link to the licence, which
`THIRD-PARTY-NOTICES.md` gives. FluidInference's conversion is tagged CC
BY 4.0 too; its card's prose names FluidAudio's Apache 2.0, the code's.

## The call's core (2026-12-13)

The call is meant to be as solid as a phone call, and the reviews kept
finding one kind of bug: a state that never clears. A card left on
Thinking, a muted-for-reply the call can't leave, a hang-up carried out at
the end of an unrelated reply, an update never told. `VoiceCallCore`
(`Wortel/Voice/VoiceCallCore.swift`) is the first step against that: the
decisions those states live in, as one value type that can be run against
any sequence of events.

**It drives the quiet, and shadows the rest** (below, "The core decides
the quiet" and "The core in shadow"). Since 2026-12-13 the mute, the sleep,
muted-for-reply with its kept turn, and the hang-up or mute a reply asks
for are the core's to decide, and `VoiceCall` does what it says. For the
rest `VoiceCall` decides itself and feeds the core the same events; the log
says where the two differ. The other areas follow one at a time: the
reply's lifecycle, the updates, the end.

**What it holds.** The phase (ringing, starting, listening, thinking,
speaking, muted or asleep, ended), the reply in progress (its id, whether it
is the mind's or one of the call's own lines, a speculation, done in the
mind, held or ducked by a sound, a nod kept over it), muted-for-reply
(waiting for the kept turn, or its reply playing), the hang-up or mute a
reply asked for (tied to that reply's id), the count of updates waiting, the
turn in hand's word count, the gate, whether the mind's process is alive, and
five deadlines: the reply's watchdog, a sound's judgement, a speculation's
limit, the kept turn's limit, and an update's look again. It sees shapes and
counts, never words: a turn arrives already judged by `VoiceText`'s rules.
Time is passed in, and a deadline fires as an event when the caller's clock
reaches it. Every reply has an id, and an event about another one (a late
result of an interrupted turn) is ignored.

**What it does.** `VoiceCall` has caught up with most of it since the core
was built (a694232c, d14fce27, 9023e38e), and each is pinned by a test named
for it:

- Muted for a reply, no sound, word or device touches the reply, and any end
  of it (its finish, an error; the watchdog, where it acts) leaves the call
  muted (S1, and two of the five). The turn being kept at a mute has a
  second past the listener's own backstop to be handed on
  (`VoiceText.mutedTurnDeadline` plus one), then the call is muted without
  it; one
  that isn't a turn to answer (no words, fillers, a nod over the reply)
  starts no reply; an error while the turn is ending mutes at once.
- The hang-up or mute a reply asked for belongs to that reply: taken back,
  talked over (its own error line too), or stopped any way but its finish,
  it goes, and a call-back is disarmed with it (S7), once the call says it
  stopped its voice (`voice-stopped`). Unmuting during a muted
  reply calls off only the mute, not a call-back the reply asked for. A mute
  or the moon while a call-back's goodbye is owed hangs up at once, the
  call-back kept armed (`VoiceText.pressHangsUpForCallBack`), words in hand
  or not; so does a mind error during a muted reply that armed one
  (`VoiceText.mutedErrorHangsUp`).
- Updates are looked at after every event: told as soon as the call is idle
  and nothing could still be the user's words (S2, S3), and held while muted
  for a reply. A call-back holds them for its opening and tells them with
  it, in one message.
- A mute or sleep clears "you cut in" (S6); the end clears everything.

Where the core still differs from `VoiceCall`, and its shadow will say so:
a reply that hears nothing from the mind or the voice for 30 s is given up,
and the voice says it is taking too long (S4, S5). There is no such line in
`VoiceText` yet; the step that hands the reply over adds it.

**The tests** (`WortelTests/VoiceCallCoreTests.swift`): each event in each
state (one test per state, 142 cells), one test per past bug by
its commit, one per suspect, and a random-sequence test. That one plays
scripts of the person's, the room's, a device's and the sessions' doings
against a small world that answers the core's effects as the mind, the
voice and the listener would, late results of interrupted turns, a mind that
hangs, a voice that never finishes and a kept turn never handed on
included. After every event it checks the invariants (I1 to I17 in
`voice-call-states.md`); after the script, the world goes quiet but for what
it always delivers, and the call must come to rest (listening with nothing
pending, muted, asleep, or ended) within 180 simulated seconds. A failure
prints its seed, the invariant, and the script shrunk to the fewest acts that
still fail, with every event and the state after it.

The suite runs 20,000 sequences (about a second). The long run:

```sh
cd macos && TEST_RUNNER_VOICE_CORE_SEQUENCES=1000000 xcodebuild \
  -project Wortel.xcodeproj -scheme WortelTests test \
  -only-testing:WortelTests/VoiceCallCoreTests/testRandomSequences
```

`TEST_RUNNER_VOICE_CORE_FIRST_SEED` starts elsewhere, and
`TEST_RUNNER_VOICE_CORE_SEED=n` replays one sequence and prints it. On
2026-12-13: 100,000 sequences of up to 60 events (19 on average before the
world goes quiet) in 4.3 s, and 1,000,000 in 44 s, no invariant broken and
none stuck. The first long run did fail, at seed 2059, on the check itself:
an update told once a wake by voice left the call idle is right, and I17
now counts only the user's own words. Broken on purpose the way `VoiceCall`
was at 6402f2d5 (the device's duck over a muted reply, a muted reply's end not muting,
the end leaving muted-for-reply set, an error keeping the reply's mute, a
mute leaving "you cut in", a take-back keeping the hang-up, a call-off
leaving the call-back armed, no look again for a held update), the random
test caught each within the first 861 seeds (5 at the quickest), and the
named test failed too.

**Decided by the owner (2026-12-13).** A mute or the moon during a
call-back's goodbye hangs up at once and keeps the call-back. A goodbye cut
by an error line still hangs up once the line has played; talked over, it is
called off with the line. An error during a muted reply that armed a
call-back ends the call to ring back.

`voice-call-states.md` has the map the core was built from: every state
variable, the events, what each does in each state, the invariants and the
suspects, as `VoiceCall` was at 6402f2d5, with what has been fixed since.

### The core decides the quiet (2026-12-13)

The first part handed over: mute and sleep (the card's mic and moon, the
titlebar's button, the mind's `sleep` tool, the wake phrase, a click back,
an update waking a sleep), muted-for-reply with its kept turn, and the
hang-up or mute a reply asked for (`sleep`, `call_back_when_done`) with
the call-back it arms. Since the controls rework the same holds for mute
and pause ("Muted and paused", above), with the calls below. `VoiceCall` keeps no flag of its own for any of it:
`muted`, `muting`, `quiet`, `afterSpeaking` and `wokeThisTurn` read the
core, and `keptTurnPending`, `keptTurnLast`, `unmutedWhileEnding` and
`keptTurnID` are gone (the core's `mutedForReply`, its `lateMayJoin`, and
`hearsAgainAtKeptTurnEnd`, which every way into a quiet sets back).

How it is done. After each event the core is fed, `VoiceCallCore.step`
turns the change it made into calls (`VoiceCallCore.Call`), and the
shadow hands each to `VoiceCall.perform`, which does it with one function
each, that nothing else calls:

| Call | Made when | Done by |
| --- | --- | --- |
| `mute(keepingTurn:)` | `muted` becomes true | `mute`: the card's mic; with words in hand, `listener.endTurnNow`; else the turn in hand forgotten. The voice is left alone |
| `unmute(forget:)` | `muted` becomes false | `unmute`: hearing again at once, or (the kept turn still ending) once it has |
| `pause(noted:holds:)` | the phase becomes paused | `pause`: the speaker suspended (a reply held) or stopped (an own line), the turn dropped, the record's "(the user paused the call)" unless the mind asked for it |
| `resume(how:held:)` | the phase leaves paused, by a click or the phrase | `resume`: the held reply plays on, the ready tone (nothing held), the held reply dropped and the mind told (the phrase with more), or, nothing held, the phrase with more as a turn alone (`turn`: the mind told of no interruption, review of 35c9a012) |
| `hearAgain` | the kept turn ends after an unmute | `listener.forgetHeard` |
| `owe`, `callOff` | the hang-up or pause owed changes | `owe`, `callOff`: the record's line, the card's status |
| `armCallBack`, `disarmCallBack` | `.callback(armed:)` | `VoiceCallback.arm`, `disarm` |
| `putBackCallBack` | `.callback(armed: true)` with `.count(.callBackPutBack)` (the safety net) | `VoiceCallback.putBack`: the call-back called off, as it was armed |
| `hangUpForCallBack` | `.end(.callBack)` | `hangUpKeepingCallBack`, by how (`EndedBy`) |

Every other effect is still `VoiceCall`'s own to decide and do, and the
core only shadows it (`Step.shadowed`); an exhaustive switch in the tests
places each kind of effect, and every step of the random run is checked
against it, so none is done twice or by nobody. The events whose handlers
need the decision before they go on are fed with `drive` and decided at
once: a press, the toggle, a turn's end (judged first, then acted on: a
turn said while muted for a reply is ignored by `keptTurn(late:)`, the
core's one rule; the wake turn follows the core's wake), the kept turn's
end, the voice finishing, the mind's error, a tool, an update. Driven
inside another site's handler, inside a batch, or between another event's
calls (whose later calls were decided before it), it is handled at once,
out of order, and the log says `core: odd driven-inside` the first time.
The kept turn ending inside `muteForReply`, that step's last call, is in
order.

**The call's facts, not the core's guesses (review, 2026-12-13).** A
decision handed over must not rest on something the core only shadows.
The reply (open or not, finished, held or ducked, sent or not) is still
`VoiceCall`'s, so wherever the quiet's decisions read it, the call tells
the core what it did, the core takes that, and where its own model had
said otherwise it counts it (`.count(.adopted)`) and the shadow logs
`core: differs adopted=…` the first time. The reads, and how each is fed:

| The quiet reads | Fed by the call's fact |
| --- | --- |
| the voice finished the reply (an owed hang-up or mute carried out, a muted reply's end muting) | `voice-finished` from `speaker.onFinished`, taken whatever the core believes: still held or ducked (the call resumed it on its own timer a moment before the core's confirm deadline), its mind not done, or the reply already over by the core's own barge-in |
| the reply was stopped, not finished (the owed action called off, the call-back disarmed) | `voice-stopped` from `tellVoiceStopped`: `interrupt`, `takeBack`, an error line talked over, another reply begun over it. The core's own barge-in or take-back stops its model of the reply and calls nothing off |
| words in hand at a mute (the turn kept and answered, or a plain mute) | the press's `wordsInHand`, counted from `listener.currentTurn`: words still undecided as echo are never told the core as `words`, and the call kept and answered them before the handover. The moon and the toggle drop words whatever their count |
| a kept turn is over a reply (answered, or muted as a nod) | the turn's `overReply`: the call's speaker in a reply or giving way, read where the call decides |
| the tool armed for this reply (owed) | `mind-tool` with the reply last sent while its turn is wanted (`mayAct`), taken when the core's reply is another or none, outside a quiet |
| the reply failed (a muted reply's error mutes, or hangs up for its call-back) | `mind-error`: taken whenever a hang-up or mute is owed or the call is muted for a reply, as the call's error handler acts on every error |
| the reply went 30 s without a word | not read: the watchdog only counts (below) |

The random run plays a world that disagrees with the core: its voice
plays on through a hold or duck about a third of the time and finishes
while the core still believes it held, half the goodbyes talked over
play through the core's barge-in, and a tenth of turns carry an
`overReply` the core's model would not. Each such run must still reach
rest with the owed hang-up or mute carried out and the call-back armed
(100,000 sequences, 2026-12-13: 2,026 finishes while the core gave way,
69 goodbyes and sleeps played through, 8,163 turns whose fact differed).

For this part the comparison runs the other way: the call's side is what
it shows and does (the card's look and lit mic, the record's line for a
hang-up or mute owed, the call-back armed), and a `core: differs` line is
the call not matching what the core's phase implies.

What changes for the person: little, by design. The call's record says
"(the user muted the call)" once the kept turn's reply is over, not when
the turn was sent. The reply's 30 s watchdog does not act: the call never
had one, and a slow first token, a retry or a tool's long answer passes
30 s, which stopped a muted reply's answer and disarmed call-backs in
review. It counts, and the shadow logs `core: watchdog … not acted on`
once a reply (every look counted in the summary's `watchdog`), until the owner chooses its behaviour from real numbers
(`VoiceCallCore.watchdogActs`, off in the call; its own tests turn it on).
A silent goodbye never loses its call-back: only talking over it does.

The core's kept-turn deadline is `mutedTurnDeadline` plus a second, after
the listener's own backstop (which hands the turn on as it is at
`mutedTurnDeadline`, measured a moment after the press): equal, the core's
fired first, its mute's forget cancelled the backstop's hand-on, and the
kept words were dropped in the slow-recognition case the backstop is for.

The past bugs of this family each had their own fix in `VoiceCall`; now
their code paths are gone:

- A muted reply stranded by an error: the core mutes (or hangs up for a
  call-back), and the call's error handler only shows the problem.
- Unmuting during a muted reply disarming a call-back: an unmute clears
  only `mutedForReply`; the random run fails on a disarm by anything but
  the call's `voice-stopped` or another tool.
- `end()` or `fail()` leaving the mute: there is no flag to leave; the
  core ends with the call, and the reads say nothing while the call is
  over.
- A second mute keeping the unmute's flag: the flag is the core's, and
  every way into a quiet sets it back (a test).
- An owed action after an unrelated reply: it carries its reply's id.
- A press during a goodbye: the core's step hangs up, kept call-back.
- `cutInThisTurn` surviving a quiet: every way into one is `goQuiet`,
  whose doer clears the call's own (the core's is invariant I16).
- A device switch ducking a muted reply: the device stays the call's,
  which reads `muting` from the core; the core's own rule is invariant I5.

What only a real call exercises: the listener ending the kept turn and
calling back, the speaker finishing, held and released, the card's look,
and the ordering of a decision made inside another handler. The tests
reach the core, the step and the shadow's ordering, not `VoiceCall`.

### The core in shadow (2026-12-13)

`VoiceCallShadow` (`Wortel/Voice/VoiceCallShadow.swift`) runs a core beside
every call. For the quiet it decides (above); for the rest it decides
nothing. Each place in `VoiceCall` that handles one of
its events feeds the core the same event, judged as the handler judged it
(the table is section 7 of `voice-call-states.md`, and a test checks it
against the code). The core's effects are read only for the reply ids and
the call-back they carry; none is applied. After the events of one turn of
the main loop, the two are compared on the phase, muted-for-reply, the
hang-up or mute owed, whether a reply is open, a speculation, the updates
held and the call-back armed (`VoiceCallCore.differences`). The core's own
deadlines fire from one timer of the shadow's that does nothing else.

Every way of ending is fed too: `end(by:)` and `fail(_:by:)` take a
`VoiceCallCore.EndedBy`, each either an event for the core fed there (the
card's button, the menu bar's End and Decline, ⌃⌘T, End & Answer, a ring
run out, a start that failed) or the end of an event fed already (a tool,
a press or the mind's error during a call-back's goodbye, the device
failing). Before 2026-12-13 the menu bar's two ended the call unseen, and
the finish logged `differs phase core=listening call=ended`.

A difference counts once it has lasted a second: the core decides at once
what the call decides after a timer of its own (a sound's judgement, an
update's look again), and the two can be a moment apart on the way to the
same place. Nothing about a difference touches the call: no assertion, no
effect. A handler's event is fed once the handler is done, in the order
handlers began, so an event raised inside another (a send to a stopped mind
erring at once) comes after it.

**The lines**, in the `voice-call` log at notice level, and in the
recording's events when Record This Call is on. Fixed words and codes only,
never a word of the call; each kind once a call, then counted:

- `core: differs <field> core=<value> call=<value> after=<event>`: the two
  disagreed for a second, from the event named.
- `core: breaks <invariant> after=<event>`: the core broke one of its own
  invariants (`VoiceCallCore.Invariant`).
- `core: odd <what> after=<event>`: `stale-ended` (the core ended, the call
  goes on and events keep coming), `site-mismatch` (a site fed an event it
  isn't wired for), `mind-without-reply` or `voice-without-reply` (an event
  of the mind's or the voice's with no reply of the core's to belong to).
- `core: summary events=<n> differs=[...] breaks=[...] odd=[...]`: at the
  call's end, each kind with its count. The recording closes after it, so
  a recorded call's events end with it (until 2026-12-13 the recorder was
  gone first, and the last comparison and summary were only in the log).

```sh
log show --last 2h --info --predicate \
  'subsystem == "com.gielcobben.Wortel" AND category == "voice-call" AND eventMessage BEGINSWITH "core: "'
```

**Differences to expect.**

- `phase core=listening call=thinking after=deadline-reply` (or `speaking`):
  the mind or the voice went quiet for 30 s (S4, S5). The core is the one
  that is right.
- Not expected, and worth a look if it shows: `updates core=1 call=0` with
  `phase core=listening call=thinking`. The core holds updates while it
  takes a turn to be in hand (words came and no turn ended), and a turn the
  listener drops without ending would hold them in the core only. A
  recogniser restart (`hearingEnded`) feeds nothing, and was checked not
  to drop the turn (`voice-call-states.md`, section 7); after a
  `recognition ended` mark, this pair would say it does.

The owner's first five calls in shadow (2026-12-13, 2,158 events) broke
no invariant and had nothing odd; the two kinds of difference they showed
were the shadow's, not the call's, and are fixed:

- `phase core=thinking call=speaking after=deadline-confirm`: a cough held
  a reply, and the call's own look found it quiet and played it a few
  milliseconds before the core's `confirm` deadline did. The voice's
  audible came while the core still held the reply and was dropped, so
  the core stayed thinking. It now keeps that audible
  (`Reply.audibleWhileHeld`) and speaks once its own judgement plays the
  reply; words that take the reply back still stop it.
- `after-speaking core=none call=sleep after=kept-turn-ended`: after a
  mute with words in hand, the call owes the mute as a sleep after the
  reply (`afterSpeaking`), the core as the reply being muted-for
  (`mutedForReply`, replying). Both mute once the reply is over; the
  core's view now says it as the call does.

A call-back armed before the call no longer differs: the owner decided it
stays until the call tells the news (75ff1bff, "Call back" below), and
the core models it (`callBackFromBefore`).

**Tested and not.** The comparison, the bookkeeping, the table and the
adapter (its order, timers and odd moments) are tested
(`VoiceCallShadowTests`). Nothing drives `VoiceCall` itself in a test, and
the replay tool drives the listener alone: whether each site judges its
event as the handler did, and whether the call's side of the comparison
(`VoiceCall.shadowView`) reads its state right, is first seen in a real
call. In that call, each of these should end with a summary saying
`differs=[none] breaks=[none] odd=[none]`, and no `core: ` line before it:

1. Talk, let the reply finish; talk again and cut it off mid-sentence.
2. Cough while it thinks (the reply is held, then plays).
3. Press mute mid-sentence (words in hand): the sentence is answered, then
   muted. Unmute. Press mute with nothing said. Unmute.
4. Mute mid-sentence, and unmute while its reply plays.
5. The moon, then a click back ("I'm here"); the moon, then "hey Claude".
6. Ask it to call back, let the goodbye play: the call ends. Again, and
   press mute during the goodbye: the call ends at once.
7. Change the output (headphones in or out) while it speaks.
8. Have the agent finish a turn while the voice talks, and while muted.
9. Hang up from the card; on another call, from the menu bar's End Voice
   Call.
10. With a call-back armed from an earlier call, start a call to that
    session, ask it to call back, and talk over the goodbye: the call goes
    on, and `callback: ... the call-back from before is back` is in the
    log.

## What was measured

- **-10875 at the start (2026-12-11, Studio Display).** The system log said
  "client-side input and output formats do not match": with voice processing
  on, the mic side was 10 channels at 48 kHz and the engine fed the speakers
  in the hardware's 8. A standalone copy of the setup failed the same way;
  connecting the mixer to the output in mono at the mic's rate started.
- **The Studio Display's echo, cancelled (2026-12-16).** A standalone copy
  of the call's sound (voice processing on, the speakers fed mono, a
  player on the same engine, `say` reading a paragraph at the usual
  volume) on a Studio Display, its own microphone and speakers: with
  voice processing the input is 10 channels, and all 10 carried the same
  signal, sample for sample in every measure, so which one the tap takes
  doesn't matter. The voice's echo was -33 dBFS (90th percentile of 20 ms
  windows) with voice processing off and -68 with it on, under the room's
  quiet (-64): about 35 dB taken out, once settled. The person's own
  speech wasn't in the test (nobody counted), so whether voice processing
  turns the user down over the voice there is not measured. In calls the
  echo that reaches recognition is the residue the gate keeps out (peak
  -29 dBFS with the gate shut, against the user's -12), and what made it
  a turn was the rule above, not the channel.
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

- End of turn: Smart Turn deciding, once the owner's recorded turns say
  so ("Smart Turn, watching"); a speech detector (Silero VAD) in place of
  the loudness gate, not built.
- A better local voice (Kokoro via FluidAudio), with a cloud voice as the
  fallback if it still sounds robotic.

## Call back (built 2026-12-11, not yet tried in a call)

Hand Claude Code some work, hang up or go to sleep, and hear back when it
is done, as a phone call would. Built the same day it was asked for, to
the answers the owner gave; not yet tried by the owner in a call.

### Asleep: the voice wakes itself

Since the controls rework (2026-12-13) a paused call holds what its session
reports and tells it on the resume, and a muted one tells it at once; what
follows is how it was. A call asleep (the moon, or the titlebar's call button) wakes by itself on
any update from its session (a finished turn, a question, an approval, an
error) and says it (`VoiceCall.queueUpdate`). A finished turn only when
Settings, Voice, "Say when the agent finishes" is on, as when awake. The
call never closed, so nothing rings. A muted call doesn't: the update is
held and told when it is unmuted (2026-12-12, "Muted" above). A break
asked for out loud, through the `sleep` tool, is a mute since then, so
"hold on" no longer wakes for a report; the moon does.

### Hung up: Wortel rings

- **The titlebar's phone shows a call-back waiting** (the owner,
  2026-12-13). With no call on and a call-back armed, the plain phone
  carries a steady blue dot (`VoiceCallBackLook`, `VoiceCallButton`); a
  call on, ringing or a missed call (red) win over it. Its tooltip names
  the latest armed: "Calls you back about “docs” when it's done. Click to
  call the session you're in", with two or more "and 1 more session when
  they're done". A click calls the session in front, as ⌃⌘T does,
  whichever is waiting; with that session's own call-back waiting, it
  stays armed until the call tells the news, as for any call with it
  (`callback: called now from the titlebar`), and another session's stays
  armed and comes into the call as a call waiting. With no session in
  front, the latest armed is called. Until 2026-12-16 a click always
  called the latest armed, so from another session it rang the session
  that asked to call back, not the one in front (the owner's report, with
  Pi on a work laptop; any agent did it). Session ▸ Cancel
  Call-Back About “…” cancels the call-back of the session in front, or
  the latest (`VoiceCallback.cancel`, `callback: cancelled, by Session,
  Cancel Call-Back`), and is greyed with none waiting or a call on (the call's
  core keeps a call-back during a call, and "don't call me back" is said
  to it). The set-aside call-back exists only during a call, so it never
  shows. `VoiceCallback` posts `VoiceCallNotice.changed` once after every
  change of what is armed (armed, put back, disarmed, cancelled, used up,
  rung, run out when looked at), so the phone and the menu bar follow, and
  again when a call-back runs out of its two hours (a timer at the next
  end, `VoiceCallBackLook.nextRunOut`), when its dot goes and the
  call-back is let go of, its transcript no longer watched. Closing or
  archiving a session forgets its call-back, its news held for a ring and
  its missed call (`VoiceCallback.forget`, `callback: its session was
  closed, forgotten`): its dot stayed, naming a session that was gone, and
  once it was freed a click called the session in front (review of
  8120dcb5). A rename tells the phone too, whose tooltip names it. Blue is the sidebar's "finished" too;
  on the phone it reads as the call's own, and the owner asked for it.
- **Asked for each time.** The voice's `call_back_when_done` tool, for
  "call me back" or "ring me when it's done": it says it will call, and
  hangs up once that is spoken. The microphone is off while it waits. One
  callback per request, for the call's session; it is used up by its ring
  and runs out after two hours, or when Wortel quits (`VoiceCallback`, in
  memory only). A report that comes while the goodbye is still being said
  rings once the call has ended (`CallbackRoute.queue`): it used to go
  into that call, which hung up before telling it (2026-12-12 review).
  Talking over the goodbye keeps the call, and the report is told in it.
- **The goodbye doesn't wait on the mind** (2026-12-13). A call took 33 s
  and three rounds to hang up: after its goodbye the mind called
  `stay_quiet` 15 times in 13 s, each answer telling it to write nothing
  more, and the voice's finish waited for the mind's turn to end; the
  owner's "okay" after a goodbye said whole then counted as talking over
  it and called the call-back off. Now the first `stay_quiet` of a reply
  that owes a hang-up or pause finishes the voice (nothing after it is
  said anyway), so the hang-up follows the goodbye's sound; a second
  `stay_quiet` in the same reply is told to end its turn
  (`VoiceText.quietAgain`); and the same reply asking for the call-back
  again changes nothing. Words over a call-back's goodbye with nothing of
  it left to say (`VoiceText.goodbyeHeardWhole`) leave it to the turn, as
  over any goodbye: a goodbye keeps it and hangs up, and so, the goodbye
  said whole, does an acknowledgement, a nod or a filler ("okay",
  "thanks"); "don't call me back" cancels it, and a question or request
  calls it off and keeps the call (review of 2d723518: hanging up on the
  words themselves cut "wait, one more thing" off, and kept a call-back
  refused). An update that comes while the goodbye is owed waits, as
  every update waits for a reply, and is never said into a goodbye. The
  session's news still untold at the call-back's hang-up rings with it
  once the call has ended (`VoiceCallback.untoldAtHangUp`), however long
  before the request it came: dropped, the ring waited for a next answer
  that might never come.
- **An answer no report announces rings too** (2026-12-12). Claude Code
  ends a turn that leaves a background agent running by reporting itself
  `working`, not `done` (`docs/agent-signals.md`), and a `done` can be
  held open by work still going: neither reaches `reported`, so a
  callback armed for that turn never rang (the owner, 22:38: "I'll call
  you back", the answer 40 s later, nothing). The report is the trigger
  and the transcript confirms; there is no timer. Each root `working`,
  and each record of a piece of work opening or clearing, from a Claude
  Code session with a callback armed or a call on
  (`ReportedStatus.asksForALook`, tapped where every report is logged,
  repeats included) has `VoiceCallback.look` read the tail of its
  transcript once, off main. Measured on 2026-12-12: Claude Code sends
  its root report only when the state or its words change, so a turn's
  end shows as the words being dropped (5 of 5 turns that had words),
  and a turn that never had words ends with no root report at all (1
  seen). The look on a record's change and the look at arming narrow
  that gap but don't close it. A live call missed one at 23:42 (a
  10 s reply with no tool step, one long background agent whose record
  never changed). So the transcript is heard as well
  (`VoiceTranscriptWatch`): while a call is on with a Claude Code session
  or a callback is armed for it, a file-system event source on its
  transcript (on main, `O_EVTONLY`, opened again when the file is replaced
  or the conversation moves) asks for one look per burst of writes, by
  the same one-at-a-time rule. No timer, and nothing read until a write.
  It ends with the call or the callback. It reads the same undocumented
  `turn_duration` line, as a fallback only.
- **Claude Code's Stop hook** (2026-12-12, every build on macOS 26 since 2026-12-14; `AgentHooks`,
  `AgentHookInbox`, `docs/agent-signals.md`): the signal meant for this
  moment, for a Claude Code started in a shell opened since the build that
  installs it. Each `Stop` (the answer written, background work or not, a
  turn Claude carried on with by itself included) reaches
  `VoiceCallback.stopped`: a callback armed before it rings, with
  `last_assistant_message`; a call on with the session is told it once
  while background work still runs (`VoiceCall.answeredByHook`,
  `VoiceText.tellsHookAnswer`, `heldAnswerTold`), and with none says
  nothing, since Claude Code's `done` comes within milliseconds and tells
  it. The transcript looks and watch go on beside it, so a record lost
  (cut, refused, never written) costs a moment and not the answer; each
  answer is taken once, from whichever comes first. The last answer is
  kept, so a callback armed a moment after it still rings. The hook
  writes only while a call or a call-back is on (`agent-hooks/listening`,
  `AgentHooks.listen`, 2026-12-14): an answer written before either
  comes from the transcript instead.
  Logged as `hooks: an answer written, N background pieces running` and
  `callback: an answer the hook told of`. It rings as for a finished turn when the
  turn ended after the arming (the transcript's `turn_duration` line;
  `VoiceText.callbackAnswered`, 5 s of slack for a state a moment old).
  The answer must be newer than the request it waits on (the owner,
  2026-12-13): with `ask_agent` sent in the turn that armed it, only an
  answer written after that send counts, and never one a call told
  before the arming (`VoiceCallback.answerTold`; one told into the call
  after it still comes into the call, or rings, as before). Told means
  sent to the mind (`VoiceCall.deliverUpdates`, the answer's end kept
  with the queued update, `VoiceText.UpdateQueue`), not queued: an answer
  still waiting when the call-back is armed, and never told because the
  goodbye ended the call first, stays the call-back's. In a real call a call-back armed
  0.2 s after its request took the answer before, told a moment earlier,
  for its own: it was queued as news and the call-back dropped, so the
  goodbye would have been followed by a ring at once with old news and
  none for the real answer; the core kept it armed, and the shadow said
  `core: differs call-back core=yes call=no`.
  One look at a time per session; a report during a look asks for one
  more after it; a look that finds the turn still running looks once
  more 0.3 s later (`callbackLooksAgainAfter`: the report comes 3 to 8 ms
  after the line, and can beat the write), then stops. A `working` in the
  middle of a turn costs one small read and rings nothing. There is one
  look when the callback is armed, too, for a turn that ended just
  before. A held `done` (`ReportedStatus.answersWhileHeld`) rings
  straight from the report (`VoiceCallback.answeredWhileHeld`), reading
  the file only for the words. An answer already there when the callback
  was asked for doesn't ring: "call me when it's done" then means the
  work still running, which ends in a turn of its own. Logged as
  `callback: an answer no report announced, found in the transcript` or
  `callback: answered while work goes on, from its report`. The same look
  tells a call on with the session, once, when the turn ended during the
  call with agents still running (`VoiceCall.answeredInTranscript`,
  `VoiceText.tellsAnswerFound`, `heldAnswerUpdate`; never the message
  already told, `heldAnswerTold`), so the voice announces the answer when
  it lands and not only when asked. If Claude Code drops `turn_duration`
  or `pendingBackgroundAgentCount` (internal, not documented), nothing is
  found and the callback rings at the real `done`. **Not checked**: a
  real ring from it.
- **What rings.** The session's next report, the same ones a call hears
  (`SessionManager.raiseReported`): a finished turn, a question or an
  approval, an error. A plain command finishing doesn't.
- **The ring** is the call card itself, in its place and at its size, in
  an incoming state (`VoiceCallModel.Phase`): what happened in the large
  text ("Claude Code finished", "needs you", "stopped with an error"), and
  in the row a wiggling green phone, "Incoming call", the session, a red
  Decline and a green Accept; the report's text is the label's tooltip.
  Wortel's icon with rings going out from it, and the report's text under
  "Claude Code", were taken out the same day: too much for a ring. Accept
  turns the card into the call in place: what happened fades into the
  words, and Decline glides into the red hang-up button. The Dock icon
  bounces while it rings. 30 seconds, then a missed call. While it rings,
  the voice's mind starts (or the last call's carries on), so it is warm;
  speech recognition is prepared, but the microphone starts only on Accept.
  The titlebar's phone shows an incoming call (green dot), and ⌃⌘T or a
  click on it answers. Tried the same day and changed: the voice card in its
  corner, silent (the owner's first callback rang unseen and unheard); then
  a window of its own at the top of the screen, whose look and place didn't
  match the card it turned into.
- **Answer** opens the call, and the voice speaks first, as a caller does:
  which session, what happened and what it needs, in a sentence or two,
  then it offers the details (`VoiceCall.callbackOpening`). Another report
  from that session while it rings replaces what the card says, and the
  call opens with the latest.
- **Decline** stops the ring, as on a Mac's FaceTime call: no missed call.
  What any report leaves stays: the session's dot, its Dock badge, its
  banner.
- **Missed** (30 seconds and no answer, longer for a ring begun with
  the display asleep or the screen locked, below): the card stays, as "Missed call"
  with Close and Call Back, and the titlebar's phone keeps a red dot,
  "Missed call about ...". Call Back, or a click on the phone, turns the
  card into a call with that session, answered at once, opening with what
  happened. Close clears both; a call the user starts closes the card, and
  clears the dot when it is with that session. Nothing rang (another
  app's call): the missed card opens where the call card goes.
- **Sound.** A two-note chime, twice, every 3 seconds, as a phone's ring
  and pause (`VoiceText.ringSamples`), for as long as it rings. Aloud, Focus or
  not, for now: Wortel can't tell whether a Focus is on without the
  Communication Notifications entitlement (without it the Focus always
  reads as off, developer.apple.com/forums/thread/856012), and the Focus's
  own file needs Full Disk Access (checked 2026-12-11). It rang silently at
  first, and the owner missed the callback. With the entitlement, in a
  signed build, it rings only when no Focus is on (`INFocusStatusCenter`).

### Edge cases, as a real call has them

- **On a call with that session already:** nothing rings; the call hears
  the report as any update. Since 2026-12-13 (the owner's call) a
  call-back armed before the owner started that call is used up only once
  the call has told the session's news, sent to the mind
  (`VoiceCallback.told`, from `VoiceCall.deliverUpdates`): its answer, a
  held answer while background work runs, a question or an error. Queued
  is not told. So:
  - the call ends while the agent still works: the call-back stays armed,
    and rings when the agent is done;
  - the news came in the call and wasn't told before it ended (muted, or
    the call ended at once): it stays armed and rings with that news, once
    the call's end is over (`VoiceCallback.ended`; after End & Answer the
    next call is on, so it is a call waiting);
  - the news was told and the agent then went back to work in the same
    call: that new work has no call-back, unless the mind arms one
    (`call_back_when_done`, which takes the old one's place);
  - another session's call waiting, told in the call, uses nothing up;
  - a call-back's ring answered is its own path, unchanged: the ring used
    the call-back up.
  - the mind arms its own (`call_back_when_done`) and the owner talks over
    the goodbye, or another reply begins before it is said: the mind's is
    called off, and the one from before is armed again, unless the news
    was told since or it ran out (decided 2026-12-13,
    `VoiceText.callBackPutBack`; `VoiceCallback.disarm`). Before, calling
    it off disarmed every call-back for the session while the agent still
    worked, and nothing rang;
  - with "Say when the agent finishes" off, a finished turn is never
    queued in the call (questions, approvals and errors still are): the
    news can't be told, so the call-back from before stays, and rings the
    moment the owner hangs up if the agent finished during the call
    (`VoiceCallback.ended`). Written down, not changed (2026-12-13).
  The rules are pure and tested (`VoiceText.callBackUsedUp`,
  `callBackAtEnd`, `callBackPutBack`).
  Before, starting the call left the call-back armed and the first report
  routed into the call used it up when it came, told or not: an answer
  held by a mute and never told was lost. The core models it (`VoiceCallCore.callBackFromBefore`, an
  update's `news`), so the shadow compares the two.
- **On a call with another session (call waiting):** the voice says so in a
  sentence, and the card's label says who is calling, with End & Answer and
  Later beside it.
  End & Answer ends this call and opens that one; Later, or hanging up, makes
  it a missed call. No hold: one call at a time.
- **Several at once:** one ring at a time. Others wait; they ring after a
  decline or a missed call, and are told in the call an answer opens.
  A ring that runs out with another waiting goes in order
  (`VoiceCallback.ringMissed`): its ring stops, its call ends, its card
  becomes the missed call, and only then does the next ring, whose card
  takes its place (the phone's red dot stays). The next used to ring from
  inside the call's end: the stop after it silenced the new ring for good,
  and the missed call kept a card that had closed, whose Call Back was a
  live call with no card (2026-12-13 review). A card handed on is reused
  only while it is the one on screen (`VoiceCardSlot.stillShown`);
  otherwise Call Back opens a card of its own.
- **On another app's call or meeting** (another app recording from a
  microphone, read from Core Audio's process list; a system daemon doesn't
  count): no ring at all, a missed call. A Mac doesn't ring over a call.
- **The display asleep or the screen locked:** it rings all the same
  (the owner, 2026-12-13, `VoiceText.mayRing`): the sound aloud, the Dock
  bouncing, the card waiting behind the lock, there to answer once the
  owner is in. It used to be a missed call at once, and two call-backs
  were missed that way in one evening: the Mac kept awake by an app, the
  display asleep, and macOS raising its lock screen as the display slept,
  then letting the owner back in on the first touch with no password (a
  grace period), so neither the dark display nor the lock meant away. A
  ring begun that way rings until the display wakes or the screen
  unlocks, up to 60 seconds, and 20 seconds more from then, at least the
  usual 30 and at most 80 (`VoiceText.ringEnds`): time to wake the Mac
  and type a password. Unanswered, a missed call as ever. The sound's
  path to the output with the display off was not measured (no audio is
  played in tests): Core Audio's output does not follow the display.
  A Mac that is asleep runs nothing, and rings nothing.

### Apple's calling APIs, and what waits for a signed build

Researched 2026-12-11. CallKit's `CXProvider` and LiveCommunicationKit's
`ConversationManager` are `API_UNAVAILABLE(macos)` in the macOS 27 SDK:
Mac Catalyst only, where developers report the incoming screen doesn't
appear (developer.apple.com/forums/thread/719002). The 30-second ringtone
sound for a call notification (`UNNotificationSound.ringtoneSoundNamed`)
is iOS only. What macOS does offer, all needing a signed build in
`/Applications` (an ad-hoc Debug build shows no notification, `AGENTS.md`):

- a notification with Answer and Decline (`UNNotificationCategory`), time
  sensitive to come through a Focus that allows it (the Time Sensitive
  entitlement), so a ring also shows on a locked screen and in Notification
  Center;
- the Focus itself (`INFocusStatusCenter`), with the Communication
  Notifications entitlement. Whether Apple grants that to a Developer ID app
  that isn't a messaging app is not known.

Both are for the signed beta, not built.

### Hibernation

A call ended but still listening for a wake phrase, so "hey Claude" starts a
new one with no shortcut. What it costs: the microphone stays open, with the
orange light in the menu bar the whole time; Apple's speech recognition runs
on this Mac nonstop (a full transcriber, not a low-power wake word spotter
like Siri's), using CPU and battery; and the audio never leaves the Mac, as
now. Not built, as decided 2026-12-11: sleep covers a short break with
the call kept, and call back covers a long one with the microphone off. If
it is built: opted into each time, a pill on screen saying it is listening,
one click to stop, and an end after 30 minutes.
