import AVFAudio
import CoreMedia
import Foundation
import os
import Speech

/// The ears of a call (`VoiceCall`): Apple's on-device transcription
/// (`SpeechAnalyzer`), fed the call's microphone, plus a loudness gate that
/// says the moment someone starts or stops talking, sooner than words can.
///
/// A turn is everything said from the first word until a pause long enough
/// (`VoiceText.pauseToEndTurn`) with words in it; the whole of it is handed on as text
/// (`onTurn`), once recognition has handed over everything up to where the
/// pause began (`catchUp`). Results that arrive late for audio already handed
/// on belong to the turn that's gone: dropped, or, when they bring its last
/// words, that turn is handed on again with them (`VoiceText.Heard`).
///
/// The pause is the word rule's (`VoiceText.pauseToEndTurn`). Smart Turn, a
/// model that hears from the sound whether the user has finished
/// (`VoiceTurnDetector`), judges each pause beside it and logs what its
/// policy would have done (`VoiceText.smartTurnPause`); it decides only once
/// `smartTurnActs` is true.
@available(macOS 26.0, *)
@MainActor
final class VoiceListener {
    /// Whether Smart Turn's policy decides the pause that ends a turn, and
    /// may start a speculation when it hears the turn complete. False: it
    /// only watches, every turn ends as it did without it, and its
    /// `smart-turn:` lines say what it would have done (`docs/voice-call.md`,
    /// "Smart Turn, watching"). Turned on by hand once those lines on
    /// recorded calls say it cuts off less and keeps the user waiting less.
    static let smartTurnActs = false

    /// While it only watches, whether Smart Turn may still hold a turn
    /// open: when the words sound unfinished (the word rule's long pause)
    /// and the model heard the turn not complete, the pause is its long
    /// wait (`VoiceText.smartTurnHold`). Every other turn ends by the word
    /// rule, as without it. Only longer, never shorter: on the owner's
    /// call of 2026-12-12 the model called finished sentences unfinished
    /// too, and alone it would have kept them waiting 2.3 s.
    static let smartTurnHolds = true

    /// Whether Smart Turn's sure "not complete" makes the pause longer
    /// (`VoiceText.turnPauseEnd`, from 2026-12-13): under p 0.2, answered
    /// before the word rule's pause ran out, the pause waits 1.5 s times
    /// the setting rather than 0.7, and the reply's early start moves
    /// with it (`considerWhole`). A "complete" never ends a turn sooner,
    /// and with no answer the word rule decides to the millisecond. The
    /// hold above is part of it. Its watching lines go on as before, so
    /// recorded calls can still be judged against Smart Turn's own policy.
    static let smartTurnWaits = true

    /// How long the reply's early start waits for Smart Turn's answer on
    /// a close it was asked about: it answers in 5 to 15 ms, and its "not
    /// complete" moves that start later (`considerWhole`). Past this, as
    /// on a call's first turn while the model loads, it starts without.
    static let smartTurnAnswerWait: TimeInterval = 0.1

    /// Whether the gate goes by how loud the user is in this call
    /// (`VoiceText.UserLevel`): once three turns are in, a sound must reach
    /// the user's level less a margin to open it, and words heard with the
    /// gate shut and the voice quiet, that far under the user, are someone
    /// else's and are dropped. False: watching only. The level is still
    /// learned, a second gate with the user's opening level runs beside the
    /// real one (`watchGate`), and every `level:` line and event says what it
    /// would have done, while the gate's opening level and the words that
    /// join a turn are exactly as they were before it existed.
    ///
    /// False since 2026-12-12, after the owner's third and fourth calls: it
    /// needed three turns each call and the calls were short, so it kept out
    /// one faint sound in three calls and dropped nothing of the owner's;
    /// it is unproven beyond the one recording it was tuned on, with 1 to 4
    /// dB to spare either side; and the mute button is now the owner's way
    /// to talk to someone in the room. What would turn it back on: calls in
    /// another room or with another person nearby whose `would have kept
    /// out` lines are all someone else's, and none of the user's.
    nonisolated static let gateKnowsTheUser = false

    /// Someone started talking (by loudness), or stopped.
    var onTalkingChanged: ((Bool) -> Void)?
    /// The turn so far, as words come in: final words and the current guess.
    var onWords: ((String) -> Void)?
    /// A whole turn, once it has ended, and when it ended (`TurnEnd`), for
    /// the reply's timing line.
    var onTurn: ((String, TurnEnd) -> Void)?
    /// Before `onTurn`: the gate is shut and the turn's words look whole
    /// (`VoiceText.wordsLookWhole`), so the reply may be started on them
    /// while the pause runs (`VoiceCall`'s speculation). Said again at each
    /// result and on `considerWhole` while that holds; `onTurn` says
    /// whether the turn really ended with these words.
    var onProbablyFinished: ((ProbablyFinished) -> Void)?
    /// The recogniser hearing the call ended on its own, which, and fixed
    /// words for why (`VoiceRecogniser.onEnded`): nothing more is heard
    /// until another takes its place (`take`). It stays in place, stopped,
    /// until then, so a change of language can still take over.
    var onHearingEnded: ((VoiceRecogniserKind, String) -> Void)?

    struct ProbablyFinished {
        let words: String
        let by: VoiceText.WholeBy
        /// When the gate closed, on the close the pause runs from.
        let closedAt: Date
    }

    /// Where a turn ended in time: the gate closing (nil when the turn ended
    /// on words alone, from a voice too quiet for the gate), how much quiet
    /// that took until the gate heard it, and the moment the turn was handed
    /// on: the pause ran out and recognition had caught up.
    struct TurnEnd {
        let gateClosedAt: Date?
        let quietBeforeGate: TimeInterval?
        let endedAt: Date
        /// The turn handed on before, again, with its last words that came
        /// after it (`VoiceText.Heard.Taken.lateWords`), and perhaps more.
        var late = false
        /// A hold kept the turn open for the user to go on
        /// (`VoiceText.smartTurnHold`), and it ran out with the words still
        /// unfinished: the user trailed off (`VoiceText.trailedOffNote`).
        var trailedOff = false
        /// Some of the turn's sound opened the gate. False when all of it
        /// stayed under the gate: what was heard came with the gate shut
        /// (`VoiceText.ungatedTurnIsEcho`). A turn handed on again for its
        /// late words says true, as it did the first time.
        var openedGate = true
        /// The turn's words began while the voice could be heard
        /// (`VoiceText.turnBeganOverVoice`): a turn that never opened the
        /// gate is judged as over the reply though it ends after it.
        var beganOverVoice = false
        /// The loudest window around the turn's words (`turnWordsPeak`),
        /// for a turn that never opened the gate: whether it was the
        /// voice's echo, far under the user's level
        /// (`VoiceText.quietEchoUnderTheUser`). Nil when not measured.
        var wordsPeak: Float?
    }

    /// Set while the voice is speaking: raises the loudness that counts as
    /// talking. Read on the audio thread, so a plain flag behind a lock.
    let voiceIsSpeaking = LockedFlag()

    /// What hears the words (`VoiceRecogniser`): Apple's speech
    /// recognition, its dictation, or Nemotron, chosen per call
    /// (`VoiceRecognition.choose`).
    private var recogniser: VoiceRecogniser?
    /// Its way in, which the feeder hands each buffer to on the audio
    /// thread: under a lock, so another can take its place mid-call.
    nonisolated let recogniserInput = OSAllocatedUnfairLock<VoiceRecogniserInput?>(initialState: nil)
    /// Only ever stepped on the audio thread.
    nonisolated(unsafe) private var gate = VoiceText.Gate()
    /// Watching only (`gateKnowsTheUser` false): the same gate with the
    /// user's opening level, stepped beside the real one for its kept-out
    /// sounds alone. Only ever stepped on the audio thread.
    nonisolated(unsafe) private var watchGate = VoiceText.Gate()
    nonisolated(unsafe) private var feeder: Feeder?
    /// The format the recogniser is fed, and its language, for a recording
    /// (`startRecording`).
    private var analyzerFormat: AVAudioFormat?
    private var language = ""

    /// This call's recording while the owner has Record This Call on
    /// (`VoiceRecorder`): on main, and in a lock the feeder reads on the
    /// audio thread.
    private var recorder: VoiceRecorder?
    nonisolated let recording = OSAllocatedUnfairLock<VoiceRecorder?>(initialState: nil)
    /// The recording started or stopped, by the owner or by the call's end.
    var onRecordingChanged: ((Bool) -> Void)?
    /// Each event `mark` notes, with where it was in the fed audio: what the
    /// replay of a recording reads instead of a file
    /// (`scripts/replay-voice-turns.swift`).
    var onMark: ((String, Double) -> Void)?

    /// Smart Turn for this call (`VoiceTurnDetector`): made in `prepare`
    /// when the analyzer's audio is the model's (16 kHz mono), let go in
    /// `stop`; and in a lock the feeder appends to on the audio thread, as
    /// it hands the recording its buffers. Its samples are numbered from
    /// `detectorBase` in the fed audio.
    private var detector: VoiceTurnDetector?
    nonisolated let turnDetector = OSAllocatedUnfairLock<VoiceTurnDetector?>(initialState: nil)
    /// How loud the microphone's windows were (`VoiceText.Levels`),
    /// measured for the log and a recording's events only: each turn's
    /// sound while the gate was open, and the sound around words heard with
    /// it shut. Written on the audio thread, read on main, under its lock.
    nonisolated let loudness = OSAllocatedUnfairLock<VoiceText.Levels>(initialState: VoiceText.Levels())
    /// How loud the user is in this call, from the turns sent to the mind
    /// (`turnWasTheUsers`), and the last turn's loudness until it is known
    /// whether it was sent. On main; the gate's opening level it gives is
    /// in `gateFloor`, which the audio thread reads once a buffer.
    private var userLevel = VoiceText.UserLevel()
    private var lastTurnLoudness: VoiceText.Loudness?
    nonisolated let gateFloor = OSAllocatedUnfairLock<Float>(initialState: -160)
    /// Whether words heard with the gate shut, far under the user's level,
    /// are still to be kept: the words that ask the voice to stop, and
    /// anything while the call is paused, which only the wake rule judges
    /// (`VoiceCall`). Nil keeps none.
    var keepsWordsFromAfar: ((String) -> Bool)?
    /// Whether faint words (`VoiceText.FaintWords`) are still to be kept:
    /// while the call is paused, where only the wake rule judges. Nil
    /// keeps none.
    var keepsFaintWords: (() -> Bool)?
    /// Whether a turn whose words are still a guess waits for their final
    /// before it ends: over a voice that gave way, where a guess no longer
    /// stops it (`VoiceCall.wordsArrived`), so its final decides
    /// (2026-12-13). Nil waits for none.
    var waitsForFinal: (() -> Bool)?
    /// This turn's end has waited for its final once already (`endTurn`).
    private var waitedForFinal = false
    /// Whether a turn of fillers alone may wait for more words
    /// (`VoiceText.onlyFillers`): while the call listens and no reply is
    /// playing or giving way. Over a reply a filler is a backchannel and
    /// its turn ends as before. Nil: always.
    var mayHoldFillers: (() -> Bool)?
    /// The last words with the gate shut whose level was marked, so a guess
    /// revised in place isn't marked again.
    private var lastFarMark: (start: Double, end: Double, words: Int, kept: Bool)?
    private var lastFaintMark: (start: Double, end: Double, words: Int)?
    private var detectorBase: Double = 0
    /// The model `prepare` loads: the app's own, unless the replay of a
    /// recording gives one (`scripts/replay-voice-turns.swift`), or nil for
    /// none.
    var turnDetectorModel: URL? = VoiceTurnDetector.bundledModelURL
    /// Whether the call's language is one of the model's.
    private var smartTurnLanguage = false
    /// Where in the fed audio the turn's first sound began (the loud run of
    /// its first gate opening): the model hears the turn from there, less
    /// `VoiceText.smartTurnPreRoll`, never the turn before or the voice.
    private var turnSoundStart: Double?
    /// The pause in progress as Smart Turn judges it, beside the word rule:
    /// its number, where the gate closed (in the fed audio) and when, when
    /// the model was asked and why not, its answer and when it came,
    /// whether a change of device held its end, and as last timed
    /// (`notePolicy`) where the pause began, the word rule's pause and the
    /// policy. Nil while the gate is open, and when there is no detector.
    private struct Judged {
        let id: Int
        let close: Double
        let closedAt: Date
        var asked: Date?
        var skipped: String?
        var answer: VoiceTurnDetector.Answer?
        var answeredAt: Date?
        var switched = false
        var started: Date?
        var rule: TimeInterval?
        var policy: VoiceText.SmartTurnPause?
        /// Whether the words sounded unfinished when the policy was last
        /// read, and when that was: what holding goes by
        /// (`VoiceText.smartTurnHold`).
        var wordsUnfinished = false
        var policyAt: Date?
        /// The Settings pause's scale when the policy was read, for the
        /// call's pause (`callEnd`); and whether its longer wait was logged.
        var scale: Double = 1
        var waitNoted = false

        /// The call's pause from `started` (`VoiceText.turnPauseEnd`): the
        /// word rule's, Smart Turn's longer wait, or a hold.
        var callEnd: VoiceText.TurnPauseEnd? {
            guard let started, let rule else { return nil }
            return VoiceText.turnPauseEnd(rule: rule, policy: policy, probability: answer?.probability,
                                          wordsUnfinished: wordsUnfinished,
                                          answeredAfter: answeredAt.map { $0.timeIntervalSince(started) }, scale: scale)
        }

        /// When the pause runs out by the word rule, and when it would once
        /// Smart Turn decides: the one sum the deciding listener times its
        /// pause by (`VoiceText.smartTurnEnd`).
        var ends: (rule: Date, smart: Date, end: VoiceText.SmartTurnEnd)? {
            guard let started, let rule else { return nil }
            let end = VoiceText.smartTurnEnd(rule: rule, policy: policy,
                                             answeredAfter: answeredAt.map { $0.timeIntervalSince(started) })
            return (started.addingTimeInterval(rule), started.addingTimeInterval(end.seconds), end)
        }

        /// The pause from `started` while Smart Turn only watches and may
        /// hold (`VoiceListener.smartTurnHolds`): the rule's, or its long
        /// wait (`VoiceText.smartTurnHold`), from the same arithmetic.
        var hold: VoiceText.SmartTurnEnd? {
            guard let started, let rule else { return nil }
            return VoiceText.smartTurnHold(rule: rule, policy: policy, wordsUnfinished: wordsUnfinished,
                                           answeredAfter: answeredAt.map { $0.timeIntervalSince(started) })
        }

        /// How long after the close a hold ends the pause, when it is
        /// longer than the rule's; nil when it holds nothing.
        var heldTo: TimeInterval? {
            guard let started, let rule, let hold, hold.seconds > rule + 1e-6 else { return nil }
            return started.timeIntervalSince(closedAt) + hold.seconds
        }

        /// When today's pause runs out: the call's (`callEnd`) when
        /// `waits` (`VoiceListener.smartTurnWaits`), else the word rule's,
        /// or a hold's when `holding` (`VoiceListener.smartTurnHolds`).
        func today(waits: Bool, holding: Bool) -> Date? {
            guard let started, let rule else { return nil }
            if waits, let end = callEnd { return started.addingTimeInterval(end.seconds) }
            return started.addingTimeInterval(holding ? hold?.seconds ?? rule : rule)
        }
    }
    private var judging: Judged?
    private var judgings = 0
    /// What the pause in progress was last timed by, for the turn's end in
    /// the events (`turn end ... by=`).
    private var pauseBy: VoiceText.TurnPauseBy = .rule
    /// The turn's pauses logged so far (each its own line, `logPause`), and
    /// its would-be cut-offs: counts only, so a long turn keeps nothing.
    private var turnPauses = 0
    private var turnCutOffs = 0
    /// The call's totals, for the line at its end.
    private var smartTotals = SmartTotals()
    private struct SmartTotals {
        var turns = 0
        var judged = 0
        var cutOffs = 0
        var maybeCutOffs = 0
        var late = 0
        var saved: TimeInterval = 0
        var cost: TimeInterval = 0
        /// Judgement times for the median, the first `tookKept` of them.
        var took: [TimeInterval] = []
        static let tookKept = 4096
    }

    /// The words of the turn so far, and which results are of a turn
    /// already handed on (`VoiceText.Heard`).
    ///
    /// Measured 2026-12-11: a guess (volatile result) carries one time, where
    /// its stretch began, not one per word, and the next stretch's guesses
    /// begin where the last one's final result ends. The boundary used to be
    /// the furthest end of any guess, which runs on into the silence after,
    /// past where the next stretch begins: the user's next words were taken
    /// for the last turn's and dropped until their stretch was final, 1 to
    /// 14 s at the start of a turn.
    private var heard = VoiceText.Heard()
    /// The last turn handed on: when, and its `TurnEnd`, for its late words;
    /// the `finalize` it was handed on with still out, if one was, and when
    /// that returned (`lateMayJoin`).
    private var lastHandOn: (at: Date, end: TurnEnd, finalize: Int?, returned: Date?)?
    /// Whether the voice is playing: its echo can be anywhere in the reply
    /// then, and only its last words once it is quiet (`VoiceText.isTailEcho`).
    private(set) var voiceAudible = false
    private var talking = false
    private var endTimer: DispatchWorkItem?

    /// The pause is held past the word rule's (a Smart Turn hold, or
    /// fillers alone), and the rule's own pause has run out: the turn waits
    /// for the user to go on. `onHolding` says so, for the card.
    private(set) var isHolding = false {
        didSet { if isHolding != oldValue { onHolding?(isHolding) } }
    }
    var onHolding: ((Bool) -> Void)?
    /// Sets `isHolding` once the rule's pause has run out.
    private var holdingWork: DispatchWorkItem?
    /// The turn has been held, and how many words it had then: what
    /// follows them may close it (`VoiceText.closesHeldTurn`).
    private var heldWords: Int?
    /// The held turn was sent from the card (`sendHeldTurn`).
    private var sentByUser = false

    /// No longer holding: the pause ended, the user went on, the turn was
    /// handed on or dropped.
    private func stopHolding() {
        holdingWork?.cancel()
        holdingWork = nil
        isHolding = false
    }

    /// The card's waiting line was clicked: the held turn goes now, as it
    /// is, without the note that they trailed off.
    func sendHeldTurn() {
        guard isHolding, !talking, catchingUp == nil else { return }
        sentByUser = true
        mark("turn hold sent by=card")
        VoiceAudio.log.notice("turn: held, sent from the card")
        endTimer?.cancel()
        stopHolding()
        endTurn()
    }
    /// When the gate last closed, while it is shut.
    private var gateClosedAt: Date?
    /// The most words the turn has had since the gate last closed: a result
    /// with more adds words (`VoiceText.pauseAfterWords`).
    private var wordsSinceClose = 0
    /// The pause that ends a turn: where in the fed audio it began, when it
    /// began at the gate's close (nil when words with the gate shut started
    /// it), and when it began. A turn's end waits for recognition to catch
    /// up with `pauseFrom`, or with `restartedThrough` once words after the
    /// close started the pause again: the audio fed when they came.
    private var pauseFrom: Double?
    private var pauseStartedAt: Date?
    private var restartedThrough: Double?
    /// A turn whose pause has run out, waiting for recognition to hand over
    /// everything up to where the pause began (`catchUp(through:)`): its
    /// number, that point, when the wait began, and whether it began with
    /// an earlier `finalize` still out. Nil when none waits.
    private var catchingUp: (id: Int, through: Double, began: Date, queued: Bool)?
    /// The call was muted with words in hand (`endTurnNow`): told whether
    /// a turn was handed on, once the turn has ended.
    private var endingNow: ((Bool) -> Void)?
    /// Where in the fed audio mute was pressed with words in hand
    /// (`endTurnNow`): every result past it is dropped
    /// (`VoiceText.pastMute`) until the call is unmuted, paused or muted
    /// again (`forgetHeard`): the kept turn answered, the call still muted,
    /// nothing said after the press is the call's.
    private var mutedAt: Double?
    /// The latest the turn ending for a mute is handed on, whatever its
    /// wait for recognition does (`VoiceText.mutedTurnDeadline`).
    private var endingDeadline: DispatchWorkItem?
    private var catchUps = 0
    private var catchUpLimit: DispatchWorkItem?
    /// The short wait after `finalize` returned (`VoiceText.finalizeGrace`).
    private var catchUpGrace: DispatchWorkItem?
    /// Where in the fed audio the last sound before the gate's close ended
    /// (its quiet run's start), and where the latest final with words of
    /// this turn ends: the turn looks whole once a final runs to that sound
    /// (`considerWhole`). And the look again `wordsLookWhole` asked for.
    private var lastSoundAudio: Double?
    /// The same, kept across turns: where the last sound of all went
    /// quiet, so a recogniser taking over isn't given it again
    /// (`VoiceText.leadInStart`).
    private var lastQuietAudio: Double?
    private var lastFinalEnd: Double?
    private var wholeCheck: DispatchWorkItem?
    /// The `finalize(through:)` asked for and not yet returned: its number,
    /// where it runs to, and when it was asked. One at a time: a turn ending
    /// while one is out waits for it, and asks for its own once it returns
    /// (`finalized`), unless it is lost (`loseFinalize`).
    private var finalizing: (id: Int, through: Double, asked: Date)?
    private var finalizes = 0
    /// The furthest point in the fed audio a turn's end has finished
    /// waiting for, caught up or given up: a turn ending on the same pause
    /// doesn't wait again.
    private var settledThrough: Double = -1

    /// Seconds of audio handed to the analyzer so far, against which each
    /// result's place in the audio says how far behind recognition runs,
    /// and when the last of it was handed over (`DispatchTime`'s
    /// nanoseconds), to place a moment of the main thread's in the audio
    /// (`audioNow`). Written on the audio thread.
    nonisolated let fedAudio = OSAllocatedUnfairLock<Fed>(initialState: Fed())
    struct Fed: Sendable {
        var seconds: Double = 0
        var at: UInt64 = 0
    }
    nonisolated var fedSeconds: Double { fedAudio.withLock { $0.seconds } }

    /// Where in the fed audio this moment is: what was fed, and the time
    /// since. The microphone's next buffer will hold it, up to 0.1 s on.
    private func audioNow() -> Double {
        let fed = fedAudio.withLock { $0 }
        let since = Double(DispatchTime.now().uptimeNanoseconds &- fed.at) / 1e9
        return fed.seconds + min(max(0, since), 0.25)
    }
    /// Where the time goes in the current turn, logged when it ends
    /// (`TurnTiming`, the `voice-call` log category).
    private var timing = TurnTiming()

    /// The voice started or stopped making sound (`VoiceSpeaker.isAudible`:
    /// its first sound, a gap in a reply, paused by someone talking over
    /// it, resumed, finished): raises the gate while it plays.
    func setVoiceAudible(_ audible: Bool) {
        voiceIsSpeaking.value = audible
        if audible != voiceAudible { mark(audible ? "voice audible" : "voice quiet") }
        if audible {
            if !voiceAudible { voiceAudibleAudio = audioNow() }
            voiceQuietSince = nil
            voiceQuietAudio = nil
            gateOpenedSinceVoice = false
            openingStart = nil
        } else if voiceAudible {
            // Went quiet now. A gate already open (the voice's own tail, or
            // someone talking over it) doesn't count as opening since.
            voiceQuietSince = Date()
            voiceQuietAudio = audioNow()
            gateOpenedSinceVoice = false
            openingStart = nil
        }
        voiceAudible = audible
    }

    /// When the voice last went quiet, while it is; nil while it plays. And
    /// where that was in the fed audio (`audioNow`), against which a gate
    /// opening's sound is timed (`VoiceText.gateOpeningIsUsers`).
    private var voiceQuietSince: Date?
    private var voiceQuietAudio: Double?
    /// Where in the fed audio the voice last began to play: words whose
    /// sound ended before it are judged as with the voice quiet
    /// (`isFromAfar`), though they come while it plays.
    private var voiceAudibleAudio: Double?
    /// The gate has opened since the voice went quiet, later than its tail
    /// could have opened it (`VoiceText.gateOpeningIsUsers`): the user.
    private(set) var gateOpenedSinceVoice = false
    /// Where in the fed audio the loud run of that first opening began (the
    /// gate needs 0.1 s of sound, so the speech began before it said open).
    private var openingStart: Double?
    /// Where the current or last loud run that opened the gate began, for
    /// the `echo-result` lines.
    private var lastRunStart: Double?
    /// Where the words of the turn so far begin in the fed audio: the
    /// earliest start of the results they came from. Earliest, so words
    /// that run on from before an opening put the whole turn before it.
    private var turnStart: Double?
    /// Where in the fed audio the words of the turns before were last let
    /// go of: dropped as echo, forgotten, or handed on. No word of the turn
    /// now began before it, though an Apple result still carries its
    /// stretch's start, from before it. Only ever moves on. What "began
    /// over the voice" is floored at (`VoiceText.wordsBegan`).
    private var wordsLetGoAt: Double?
    /// And where they end: the latest end of those results.
    private var turnWordsEnd: Double?
    /// Where the latest result with words began, its own range's start,
    /// and whether it was final: a stretch's final carries its words' own
    /// time, as the turn's earliest guess may not (`VoiceText.echoVerdict`).
    private var latestWords: (start: Double, isFinal: Bool)?
    /// What the echo rule last decided, for the `echo-result` line of the
    /// result that asked it.
    private var lastVerdict: VoiceText.EchoVerdict?

    /// The ducked echo test waits for a stretch's final to judge the words
    /// (`VoiceText.EchoVerdict.undecidedDucked`): they are neither dropped
    /// nor a turn yet.
    var echoUndecided: Bool { lastVerdict == .undecidedDucked }

    /// The turn as it stood at the last undecided verdict: words added to
    /// it later are judged on their own too (`VoiceText.addedAfterUndecided`).
    private var undecidedWords: String?
    /// Those words, once words added after them were kept as the user's
    /// (`EchoVerdict.keptAdded`): the voice's, left out of what is shown
    /// and sent (`withoutEcho`).
    private var echoPrefix: String?

    /// `text` without the voice's words that came before the user's in the
    /// same stretch (`echoPrefix`), when there were any.
    func withoutEcho(_ text: String) -> String {
        echoPrefix.map { VoiceText.dropping(handed: VoiceText.handedWords($0), from: text) } ?? text
    }

    /// Whether the latest result with words was a final: a guess doesn't
    /// resume a paused call (`VoiceCall.wordsArrived`).
    var latestWordsFinal: Bool { latestWords?.isFinal ?? false }

    /// Where the latest result with words began in the fed audio, and where
    /// the voice last went quiet (nil while it plays, or if it never did):
    /// whether words heard paused are the pause line's echo
    /// (`VoiceText.wakeIsThePauseLine`).
    var latestWordsStart: Double? { latestWords?.start }
    var voiceWentQuietAt: Double? { voiceAudible ? nil : voiceQuietAudio }

    /// The user's level once known (`VoiceText.UserLevel`), nil before
    /// its `needed` turns: what quiet echo is judged against
    /// (`VoiceText.quietEchoUnderTheUser`).
    var knownUserLevel: Float? { userLevel.level }

    /// The loudest 20 ms window around the turn's words so far, as faint
    /// words are judged (`isFromAfar`): from `UserLevel.wordsSlack` before
    /// their start to `wordsSlackAfter` after their end. Nil with no words,
    /// or when the kept windows don't reach back that far.
    var turnWordsPeak: Float? {
        guard let start = turnStart, let end = turnWordsEnd else { return nil }
        let from = start - VoiceText.UserLevel.wordsSlack, through = end + VoiceText.UserLevel.wordsSlackAfter
        return loudness.withLock { levels in
            guard levels.reaches(back: from) else { return nil }
            return levels.around(from: from, through: through)?.peak
        }
    }

    /// The texts of the turn's stretches, in order (`VoiceText.Heard`):
    /// where a wake phrase may open it (`VoiceText.afterWake`). The ended
    /// turn's while it is handed on.
    var stretches: [String] { endedStretches ?? heard.stretches }
    private var endedStretches: [String]?

    /// Results with words so far, and the gate's opening in progress: where
    /// in the fed audio, whether over the voice, and that count then. For
    /// the line that says an opening brought no words (`talkingChanged`).
    private var wordResults = 0
    private var opening: (at: Double, overVoice: Bool, words: Int)?

    /// Where in the fed audio the loud run began that the voice last ducked
    /// for (`noteDuck`), for the ducked echo test.
    private var duckRunStart: Double?

    /// The voice ducked for the gate's opening just now (`VoiceCall`):
    /// words that begin with or after its loud run get the ducked echo
    /// test while it lasts (`isEcho`). Marked in a recording too.
    func noteDuck() {
        duckRunStart = lastRunStart
        mark("duck")
    }

    /// Whether `heard` is the voice's own words heard back: anywhere in what
    /// it said while it plays; once it is quiet, its last words, unless the
    /// words began after the user opened the gate; ducked, or paused since
    /// (`duckedSince`, what it said since the duck, nil when it isn't
    /// giving way), a run of what it said since, for words that began with
    /// the sound that ducked it (`VoiceText.echoVerdict`).
    ///
    /// `turnOver` when the turn has ended: its words are as final as they
    /// will get, and nothing is left undecided.
    func isEcho(_ heard: String, of said: String, duckedSince: String? = nil, turnOver: Bool = false) -> Bool {
        let ducked = duckedSince.flatMap { since in duckRunStart.map { (since: since, runStart: $0) } }
        let latest = latestWords.map { (start: $0.start, isFinal: $0.isFinal || turnOver) }
        let verdict = VoiceText.echoVerdict(heard, of: said, voiceAudible: voiceAudible, gateOpenedSince: gateOpenedSinceVoice,
                                            wordsStart: turnStart, openingStart: openingStart, margin: VoiceText.openingMargin,
                                            ducked: ducked, latest: latest, undecided: undecidedWords)
        lastVerdict = verdict
        if verdict == .undecidedDucked { undecidedWords = heard }
        if verdict == .keptAdded, echoPrefix == nil { echoPrefix = undecidedWords }
        // The run rule's drop counts too: until the review of 2026-12-12 it
        // didn't, and the voice's own echo while ducked stopped it.
        return verdict == .droppedAny || verdict == .droppedTail || verdict == .droppedDucked
    }

    /// Whether the loudness gate says someone is talking now.
    var isTalking: Bool { talking }

    /// When the gate last closed, for the log: nil while it is open, and
    /// before its first close.
    var lastGateClose: Date? { gateClosedAt }

    /// Whether words for the sound just heard may still be on their way:
    /// the gate is open, or closed less than `VoiceText.recognitionLag` ago.
    var wordsMayStillCome: Bool {
        talking || gateClosedAt.map { Date().timeIntervalSince($0) < VoiceText.recognitionLag } ?? false
    }

    /// When the words for the sound just heard stop being on their way
    /// (`wordsMayStillCome`): nil when they aren't, or while the gate is
    /// open and when it will close isn't known.
    var wordsMayComeUntil: Date? {
        guard !talking else { return nil }
        return gateClosedAt.map { $0.addingTimeInterval(VoiceText.recognitionLag) }.flatMap { $0 > Date() ? $0 : nil }
    }

    /// The words of the turn so far.
    var currentTurn: String { heard.text }

    // MARK: Start and stop

    /// Prepares `kind` of recogniser for `locale`, downloading its model if
    /// it isn't on this Mac yet (`downloading` is said first). Returns the
    /// locale used.
    func prepare(locale: Locale, hints: [String], kind: VoiceRecogniserKind = .speech,
                 downloading: @escaping () -> Void = {}) async throws -> Locale {
        let began = Date()
        var downloadStarted: Date?
        defer {
            let total = Date().timeIntervalSince(began)
            let downloaded = downloadStarted.map { Date().timeIntervalSince($0) }
            VoiceAudio.log.notice("timing: speech recognition ready in \(Self.ms(total), privacy: .public) (model download \(downloaded.map(Self.ms) ?? "not needed", privacy: .public))")
        }
        let recogniser = VoiceRecognition.make(kind)
        let (supported, format) = try await recogniser.prepare(locale: locale, hints: hints) {
            downloadStarted = Date()
            downloading()
        }
        if let why = recogniser.endedOnItsOwn { throw VoiceCallError("Speech recognition ended (\(why)). Call again.") }
        recogniser.onResult = { [weak self] result in self?.received(result) }
        watchEnd(of: recogniser)
        self.recogniser = recogniser
        let input = recogniser.input
        recogniserInput.withLock { $0 = input }
        self.feeder = Feeder(target: format, sink: recogniserInput, fed: fedAudio, recording: recording,
                             detector: turnDetector)
        self.analyzerFormat = format
        self.language = supported.identifier
        startTurnDetector(format: format)
        return supported
    }

    // MARK: Another language mid-call

    /// Whether no turn of the user's is in hand: the gate shut, no words
    /// heard since the last turn was handed on, no catch-up or finalize
    /// waited for, no pause counting and nothing held. Where another
    /// recogniser can take over without losing a word (`take`).
    var isBetweenTurns: Bool {
        !talking && heard.text.isEmpty && catchingUp == nil && finalizing == nil && pauseFrom == nil
            && !isHolding && recogniser != nil
    }

    /// A recogniser for `locale` made ready beside the one hearing the
    /// call, downloading its model first if it isn't on this Mac
    /// (`downloading` is said first). Nothing is fed to it until `take`.
    func prepareNext(locale: Locale, hints: [String], kind: VoiceRecogniserKind,
                     downloading: @escaping () -> Void) async throws -> (VoiceRecogniser, Locale) {
        let began = Date()
        let next = VoiceRecognition.make(kind)
        let (supported, _) = try await next.prepare(locale: locale, hints: hints, downloading: downloading)
        VoiceAudio.log.notice("timing: next speech recognition ready in \(Self.ms(Date().timeIntervalSince(began)), privacy: .public)")
        return (next, supported)
    }

    /// `next` hears the call from the next buffer on, and the one before
    /// is stopped: only between turns (`isBetweenTurns`), so no words are
    /// half one's and half the other's. Its results are placed by where its
    /// first buffer began in the fed audio (`VoiceRecogniserInput`), so
    /// the pause and echo rules read them as they read the first one's.
    /// False, and `next` stopped, when there is no call to hear or `next`
    /// ended on its own while it waited (`endedOnItsOwn`): with nobody to
    /// tell then, it would have taken the call deaf over one that hears.
    @discardableResult
    func take(_ next: VoiceRecogniser, language supported: Locale) -> Bool {
        guard recogniser != nil else {
            next.stop()
            return false
        }
        if let why = next.endedOnItsOwn {
            VoiceAudio.log.error("call: \(next.kind.rawValue, privacy: .public) ended (\(why, privacy: .public)) before it took over, kept the one hearing")
            next.stop()
            return false
        }
        let old = recogniser
        next.onResult = { [weak self] result in self?.received(result) }
        watchEnd(of: next)
        recogniser = next
        // The last second heard goes to it first (`VoiceText.leadIn`), and
        // what comes after, without a gap or a buffer twice.
        let from = VoiceText.leadInStart(now: fedSeconds, lastQuiet: lastQuietAudio, heardFrom: heardFrom)
        let input = next.input
        if let feeder {
            feeder.hand(to: input, leadFrom: from)
        } else {
            recogniserInput.withLock { $0 = input }
        }
        old?.stop()
        language = supported.identifier
        smartTurnLanguage = VoiceText.smartTurnHears(language: language)
        mark("recogniser \(next.kind.rawValue) language=\(language)")
        VoiceAudio.log.notice("call: now hearing \(self.language, privacy: .public) with \(next.kind.rawValue, privacy: .public)")
        return true
    }

    /// Says so when `recogniser` ends on its own while it is the one
    /// hearing the call; one that was replaced or stopped says nothing.
    private func watchEnd(of recogniser: VoiceRecogniser) {
        recogniser.onEnded = { [weak self, weak recogniser] why in
            guard let self, let recogniser, self.recogniser === recogniser else { return }
            self.mark("recognition ended why=\(why == VoiceRecognition.fellBehind ? "fell-behind" : "other")")
            VoiceAudio.log.error("call: hearing ended (\(why, privacy: .public)) with \(recogniser.kind.rawValue, privacy: .public)")
            self.onHearingEnded?(recogniser.kind, why)
        }
    }

    /// Smart Turn for this call, if the model is in this build and the
    /// analyzer is fed what the model hears (16 kHz mono): no conversion of
    /// our own on the audio thread, which would allocate there. Otherwise
    /// the call has none, said once, and the word rule decides as it did.
    private func startTurnDetector(format: AVAudioFormat) {
        guard detector == nil else { return }
        guard let url = turnDetectorModel else {
            VoiceAudio.log.notice("smart-turn: off for this call, the model isn't in this build")
            return
        }
        let sampleType = format.commonFormat == .pcmFormatInt16 ? 16 : format.commonFormat == .pcmFormatFloat32 ? 32 : 0
        guard Int(format.sampleRate) == VoiceTurnDetector.sampleRate, format.channelCount == 1, sampleType != 0 else {
            VoiceAudio.log.notice("smart-turn: off for this call, speech recognition takes \(Int(format.sampleRate), privacy: .public) Hz, \(format.channelCount, privacy: .public) ch, \(sampleType, privacy: .public)-bit, not the model's 16000 Hz mono")
            return
        }
        smartTurnLanguage = VoiceText.smartTurnHears(language: language)
        let detector = VoiceTurnDetector(modelURL: url)
        self.detector = detector
        detectorBase = fedSeconds
        turnDetector.withLock { $0 = detector }
        VoiceAudio.log.notice("smart-turn: on for this call, \(Self.smartTurnActs ? "deciding the pause" : Self.smartTurnWaits ? "watching, and waiting longer where it is sure the user goes on" : "watching only", privacy: .public)\(self.smartTurnLanguage ? "" : ", but not in this language: the word rule decides", privacy: .public)")
    }

    /// The microphone's buffers, with their loudness window by window
    /// (`VoiceAudio`). The gate steps once a window. Audio thread.
    nonisolated func hear(_ buffer: AVAudioPCMBuffer, levels: UnsafeBufferPointer<Float>) {
        if afterCut.value {
            // The first buffer from the new engine after a change of device
            // (`cut`): the gate starts afresh, closed, as the main thread
            // already closed it, and the gap is fed as silence.
            afterCut.value = false
            gate = VoiceText.Gate()
            watchGate = VoiceText.Gate()
            feeder?.bridgeGap(before: buffer)
        }
        feeder?.feed(buffer)
        guard !levels.isEmpty else { return }
        let overVoice = voiceIsSpeaking.value
        let window = Double(buffer.frameLength) / buffer.format.sampleRate / Double(levels.count)
        // This buffer was fed just now: the fed audio ends where it ends.
        let fed = fedSeconds
        // The user's level less the margin, once known (`UserLevel`).
        let floor = gateFloor.withLock { $0 }
        // Acted on, or watched: the real gate's floor, or the watching one's.
        let acts = Self.gateKnowsTheUser
        for index in levels.indices {
            let keptBefore = acts ? gate.keptOut : watchGate.keptOut
            let change = gate.step(level: levels[index], seconds: window, overVoice: overVoice, floor: acts ? floor : -160)
            if !acts { _ = watchGate.step(level: levels[index], seconds: window, overVoice: overVoice, floor: floor) }
            let counted = acts ? gate : watchGate
            // The rest of the buffer after this window: the gate hears of a
            // change in it only now, that much later.
            let after = Double(levels.count - 1 - index) * window
            let level = levels[index], open = gate.talking
            loudness.withLock { $0.add(level, endingAt: fed - after, gateOpen: open) }
            if counted.keptOut != keptBefore {
                let loudest = counted.keptOutLoudest, at = fed - after
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated { self?.keptOut(loudest: loudest, at: at, overVoice: overVoice) }
                }
            }
            guard let change else { continue }
            let at = fed - after
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.talkingChanged(change.talking, run: change.run, heardAfter: change.run + after, at: at,
                                         loudest: change.loudest, overVoice: overVoice)
                }
            }
        }
    }

    /// Set by `cut`, cleared by the audio thread at the next buffer.
    nonisolated let afterCut = LockedFlag()

    /// The microphone went away under the call (`VoiceAudio`'s switch):
    /// nothing is heard until the new engine is up, and words said
    /// meanwhile are lost. A gate open now closes here, so a turn under way
    /// ends after the usual pause with what it has, its end waiting for
    /// recognition as ever (bounded by `VoiceText.recognitionLag`). The
    /// first buffer after the gap starts a fresh gate and feeds the
    /// analyzer silence for the gap (`Feeder.bridgeGap`): the analyzer's
    /// format is ours, not the device's, so its session and its input
    /// stream carry on, and the fed audio's time, `audioNow` and a
    /// recording's file keep counting with the clock.
    ///
    /// The turn's end waits until the microphone is back (`carriedOn`),
    /// and its pause starts again from then: ended 0.7 s after the cut, a
    /// sentence the user was halfway through went as a turn before the new
    /// microphone was up, and the rest of it came as a take-back. If the
    /// switch fails the call ends, and nothing waits.
    func cut() {
        mark("device change")
        afterCut.value = true
        audioSwitching = true
        // Another microphone hears the user at another level.
        if !userLevel.levels.isEmpty {
            userLevel.reset()
            gateFloor.withLock { $0 = -160 }
            mark("level user reset")
            VoiceAudio.log.notice("level: the user's level starts again (device change)")
        }
        // Smart Turn: a pause whose end the switch holds isn't timed as the
        // user's (its end waits for the microphone, then starts again), so
        // it is not asked about if it wasn't yet, and not counted.
        if judging != nil {
            judging?.switched = true
            if judging?.asked == nil, judging?.skipped == nil { judging?.skipped = "device change" }
        }
        guard talking else { return }
        VoiceAudio.log.notice("audio: the gate was open at the change, closed there")
        // Not a sound without words: its words were cut off. Closed where
        // the last audio fed ends, so the turn's wait for recognition asks
        // for nothing past what was fed (`catchUp`).
        opening = nil
        // Not a pause of the user's: the sound was cut mid-word, and Smart
        // Turn isn't asked about it (`beginJudging`). The word rule's pause
        // ends the turn.
        cutting = true
        talkingChanged(false, run: 0, heardAfter: 0, at: fedSeconds, loudest: -160, overVoice: voiceIsSpeaking.value)
        cutting = false
    }
    private var cutting = false
    /// In `received`, while a turn is handed on again for its late words.
    private var handingOnAgain = false
    /// Between `cut` and `carriedOn`: a turn's end waits.
    private var audioSwitching = false

    /// The new engine is up and its microphone heard. A turn whose end
    /// waited (`cut`) gets its pause again from now, so the user can go on.
    func carriedOn() {
        mark("device ready")
        audioSwitching = false
        guard pauseStartedAt != nil, !talking, catchingUp == nil else { return }
        pauseStartedAt = Date()
        timeEndOfTurn()
    }

    /// `keepingRecording`: the call closes the recording itself, once the
    /// core's last lines are in it (`VoiceCall.finishShadow`).
    func stop(keepingRecording: Bool = false) {
        if !keepingRecording { stopRecording() }
        endTimer?.cancel()
        wholeCheck?.cancel()
        stopCatchingUp()
        recogniser?.stop()
        recogniser = nil
        logSmartTotals()
        // The model and its ring go with the call: let go here, under the
        // lock, so the audio thread's last append is over first and the
        // last reference isn't dropped there.
        turnDetector.withLock { $0 = nil }
        detector = nil
        judging = nil
    }

    // MARK: Recording (Debug's Record This Call)

    var isRecording: Bool { recorder != nil }

    /// Starts recording what the analyzer is fed, from the next buffer on
    /// (`VoiceRecorder`). Only once recognition is running.
    func startRecording() throws {
        guard recorder == nil else { return }
        guard let format = analyzerFormat, feeder != nil, recogniser != nil else {
            throw VoiceCallError("Speech recognition isn't running.")
        }
        // `turns=` which rule ends a turn: the word rule with Smart Turn's
        // hold, or with its longer wait too (`smartTurnWaits`).
        let setup = String(format: "rate=%d pause=%@ scale=%.2f language=%@ recogniser=%@ turns=%@", Int(format.sampleRate),
                           VoiceSettings.pause.rawValue, VoiceSettings.pause.scale, language,
                           recogniser?.kind.rawValue ?? VoiceRecogniserKind.speech.rawValue,
                           Self.smartTurnActs ? "smart" : Self.smartTurnWaits ? "wait" : "hold")
        let recorder = try VoiceRecorder(folder: VoiceRecorder.folder, format: format, startFed: fedSeconds, setup: setup)
        self.recorder = recorder
        recording.withLock { $0 = recorder }
        onRecordingChanged?(true)
    }

    /// A piece of the voice's that sounded for `seconds` up to now, and
    /// its words, for the recording's voice file (`VoiceRecorder.noteVoice`):
    /// `cut` when it was stopped before its end. Only while recording.
    func noteVoice(_ text: String, seconds: Double, cut: Bool) {
        guard let recorder else { return }
        let now = audioNow()
        recorder.noteVoice(text, from: now - seconds, to: now, cut: cut)
    }

    /// Stops it: the files are closed on the recorder's queue, whole.
    func stopRecording() {
        guard let recorder else { return }
        recording.withLock { $0 = nil }
        self.recorder = nil
        recorder.stop()
        onRecordingChanged?(false)
    }

    /// One line for the recording's events, if this call is recorded, and
    /// for `onMark`: `event` at `at` in the fed audio, or now (`audioNow`).
    /// Fixed words and numbers only, never words of the call.
    func mark(_ event: String, at: Double? = nil) {
        guard recorder != nil || onMark != nil else { return }
        let at = at ?? audioNow()
        recorder?.note(event, at: at)
        onMark?(event, at)
    }

    /// How loud the sound around words heard with the gate shut was, when
    /// they came over the voice or began after the gate's last close (a
    /// voice too quiet for it): once each time the turn has more words.
    /// Measured only, to choose the gate's levels from calls (2026-12-12:
    /// a guess with the gate shut stopped a reply, most likely someone
    /// else in the room). A guess's range is its whole stretch, silence and
    /// all, so its peak says more than its median.
    private func logShutLevel(start: Double, end: Double) {
        guard !talking else { return }
        let count = VoiceText.words(currentTurn).count
        guard count > timing.shutLevelWords, voiceAudible || timing.stoppedAtAudio.map({ start >= $0 }) ?? true else { return }
        timing.shutLevelWords = count
        guard let level = loudness.withLock({ $0.around(from: start, through: end) }) else { return }
        let voice = voiceAudible ? "on" : "off"
        mark("level shut \(level.description) voice=\(voice) words=\(count)")
        VoiceAudio.log.notice("level: words with the gate shut (voice \(voice, privacy: .public), \(count, privacy: .public) words), median \(Int(level.median.rounded()), privacy: .public) dBFS, peak \(Int(level.peak.rounded()), privacy: .public) dBFS over \(level.windows, privacy: .public) windows")
    }

    /// The turn handed on last was the user's, sent to the mind
    /// (`VoiceCall`): its loudness counts towards the user's level
    /// (`VoiceText.UserLevel`). A turn dropped as echo, muted, paused or with no
    /// words never comes here.
    func turnWasTheUsers() {
        guard let loudness = lastTurnLoudness else { return }
        lastTurnLoudness = nil
        let known = userLevel.add(loudness)
        guard let level = userLevel.level, let floor = userLevel.floor else { return }
        // Read on the audio thread by the gate, or watching, by the gate
        // beside it (`watchGate`).
        gateFloor.withLock { $0 = floor }
        guard known else { return }
        mark("level user known user=\(Int(level.rounded())) floor=\(Int(floor.rounded())) turns=\(userLevel.levels.count)")
        VoiceAudio.log.notice("level: the user's level is known, \(Int(level.rounded()), privacy: .public) dBFS over \(self.userLevel.levels.count, privacy: .public) turns; a sound must reach \(Int(floor.rounded()), privacy: .public) dBFS to open the gate\(Self.gateKnowsTheUser ? "" : " (not acted on)", privacy: .public)")
    }

    /// A sound loud enough for the gate's fixed level, kept out by the
    /// user's (`VoiceText.Gate.step`'s floor): one line, numbers only.
    private func keptOut(loudest: Float, at: Double, overVoice: Bool) {
        guard let level = userLevel.level else { return }
        let user = Int(level.rounded()), margin = Int(VoiceText.UserLevel.margin), peak = Int(loudest.rounded())
        let acted = Self.gateKnowsTheUser
        mark("level kept sound loudest=\(peak) user=\(user) margin=\(margin) voice=\(overVoice ? "on" : "off") acted=\(acted ? "yes" : "no")", at: at)
        VoiceAudio.log.notice("level: a sound \(acted ? "kept out" : "would have been kept out", privacy: .public), loudest \(peak, privacy: .public) dBFS, the user's level \(user, privacy: .public) dBFS, margin \(margin, privacy: .public) dB (over the voice: \(overVoice ? "yes" : "no", privacy: .public))")
    }

    /// Words heard with the gate shut, judged by how loud their sound was.
    ///
    /// Faint, for every recogniser and whether the voice plays or not
    /// (`VoiceText.FaintWords`): their loudest window, from
    /// `UserLevel.wordsSlack` before the result's range (recognition
    /// places a final's words late) to `UserLevel.wordsSlackAfter` after
    /// it, at or under the opening level that knows the user less 8 dB.
    /// They are nobody's at the Mac and are dropped, whatever
    /// `gateKnowsTheUser` says; only while paused, where the wake rule
    /// alone judges, are they kept (`keepsFaintWords`). No exception for
    /// words that ask the voice to stop: the voice's own echo saying one
    /// would stop it. A guess's range is its whole stretch, so a stretch
    /// with any of the user's own speech in it is never faint; a faint
    /// final still ends its stretch, its guess kept (`received`).
    ///
    /// Then, with the voice quiet (or come while it plays, for sound that
    /// was over before it began: the other voice's last word in that call
    /// came 0.6 s into a reply) and the user's level known, whether they
    /// are someone else's: the same windows would not have opened the
    /// gate at the user's opening level (`VoiceText.Levels.wouldOpen`),
    /// the gate's own test. Judged by their loudest window instead, the
    /// other voice's word at 264 s of the owner's second call (one window
    /// at -32, its loudest 0.1 s under -34) was let in after the gate had
    /// kept its sound out, and made a turn. Not while the voice plays: its
    /// echo is in the windows then, and would set the level the words are
    /// judged by. Words that ask the voice to stop, and words while
    /// paused, are kept (`keepsWordsFromAfar`), and they are only dropped
    /// while `gateKnowsTheUser`; otherwise marked as what it would do.
    ///
    /// Only when the kept windows reach back to the range's start.
    ///
    /// A faint guess (not `isFinal`) ends its stretch there
    /// (`endDroppedStretch`): left to run on, the stretch's later final
    /// brought the faint words back in front of the user's next ones.
    private func isFromAfar(_ text: String, start: Double, end: Double, isFinal: Bool) -> Bool {
        guard !text.isEmpty, !talking else { return false }
        let from = start - VoiceText.UserLevel.wordsSlack, through = end + VoiceText.UserLevel.wordsSlackAfter
        let floor = userLevel.floor
        let found = loudness.withLock { levels -> (VoiceText.Loudness, Bool?)? in
            guard levels.reaches(back: from), let level = levels.around(from: from, through: through) else { return nil }
            return (level, floor.map { levels.wouldOpen(from: from, through: through, floor: $0) })
        }
        guard let (level, opens) = found else { return false }
        let count = VoiceText.words(text).count
        // Over the voice: words come while it plays and their sound wasn't
        // over before it began.
        let beforeVoice = voiceAudibleAudio.map { through <= $0 } ?? false
        let overVoice = voiceAudible && !beforeVoice
        if VoiceText.FaintWords.isFaint(peak: level.peak, userLevel: userLevel.level, overVoice: overVoice),
           !(keepsFaintWords?() ?? false) {
            if lastFaintMark.map({ $0.start != start || $0.end != end || $0.words != count }) ?? true {
                lastFaintMark = (start, end, count)
                let highest = Int(VoiceText.FaintWords.highest(userLevel: userLevel.level, overVoice: overVoice).rounded())
                let peak = Int(level.peak.rounded()), voice = overVoice ? "on" : "off"
                let user = userLevel.level.map { String(Int($0.rounded())) } ?? "-"
                let stop = VoiceText.asksToStop(VoiceText.words(text)) ? "yes" : "no"
                mark(String(format: "level faint peak=%d highest=%d user=%@ voice=%@ words=%d stop=%@ from=%.3f to=%.3f", peak, highest,
                            user, voice, count, stop, start, end))
                VoiceAudio.log.notice("level: faint words with the gate shut dropped, peak \(peak, privacy: .public) dBFS, faint at \(highest, privacy: .public) dBFS or under, the user's level \(user, privacy: .public) dBFS, over the voice \(voice, privacy: .public) (\(count, privacy: .public) words)")
            }
            timing.faint += 1
            if !isFinal { endDroppedStretch("faint", stretch: start) }
            return true
        }
        // While the voice plays, only words whose sound was over before it
        // began: the windows of any later are the voice's echo's.
        guard !voiceAudible || beforeVoice, let user = userLevel.level, let opens else { return false }
        let far = !opens
        // What it would do, and whether it does (`gateKnowsTheUser`).
        let wouldKeep = far && !(keepsWordsFromAfar?(text) ?? false)
        let kept = wouldKeep && Self.gateKnowsTheUser
        if lastFarMark.map({ $0.start != start || $0.end != end || $0.words != count || $0.kept != wouldKeep }) ?? true {
            lastFarMark = (start, end, count, wouldKeep)
            let margin = Int(VoiceText.UserLevel.margin)
            let verdict = kept ? "out" : wouldKeep ? "would-out" : "in"
            mark(String(format: "level words peak=%d user=%d margin=%d words=%d from=%.3f to=%.3f %@", Int(level.peak.rounded()),
                        Int(user.rounded()), margin, count, start, end, verdict))
            if wouldKeep {
                VoiceAudio.log.notice("level: words with the gate shut \(kept ? "kept out" : "would have been kept out", privacy: .public), peak \(Int(level.peak.rounded()), privacy: .public) dBFS, the user's level \(Int(user.rounded()), privacy: .public) dBFS, margin \(margin, privacy: .public) dB (\(count, privacy: .public) words)")
            }
        }
        if kept { timing.keptFromAfar += 1 }
        return kept
    }

    /// The card showed the turn's first words: the last step of the wait.
    func noteShown() {
        if timing.shownAt == nil, timing.firstWordsAt != nil { timing.shownAt = Date() }
    }

    nonisolated static func ms(_ seconds: TimeInterval) -> String {
        "\(Int((seconds * 1000).rounded())) ms"
    }

    /// Where the time goes between someone starting to talk and their words
    /// on the card, and between them stopping and the turn being handed on.
    /// Logged once a turn, to find the wait the user sees (2026-12-11:
    /// "words take a while to appear").
    struct TurnTiming {
        /// The loudness gate opened: the first moment Wortel knows.
        var gateAt: Date?
        /// The first result with words, and how far behind the audio it was.
        var firstWordsAt: Date?
        var firstLag: TimeInterval?
        /// The card showed them (`noteShown`).
        var shownAt: Date?
        /// Words came while the gate was shut: a quiet voice.
        var wordsBeforeGate = false
        /// The first words came while the voice played: the card shows
        /// them only once they take the turn (`VoiceCall.wordsArrived`), so
        /// "words to card" is that wait, mostly recognition's next result
        /// about a second on, and not the card being slow.
        var firstWordsOverVoice = false
        /// The most words of the turn whose loudness was logged with the
        /// gate shut (`logShutLevel`).
        var shutLevelWords = 0
        /// The gate closed: the pause before the turn ends starts here.
        var stoppedAt: Date?
        /// The quiet the gate waited through before it closed, and the rest
        /// of the buffer it closed in: the user stopped this long before
        /// `stoppedAt`. Measured in the audio's own time, so it follows the
        /// device's rate and buffer length.
        var quietBeforeGate: TimeInterval?
        /// Where in the fed audio the gate closed: words whose audio begins
        /// after it aren't of that close.
        var stoppedAtAudio: Double?
        var lags: [TimeInterval] = []
        var lateDropped = 0
        /// Results that ran on from the last turn, kept from its end.
        var trimmed = 0
        var echoDrops = 0
        /// Results kept out as someone else's, far under the user's level
        /// (`isFromAfar`).
        var keptFromAfar = 0
        /// Results dropped as faint: nobody's at the Mac
        /// (`VoiceText.FaintWords`).
        var faint = 0
        /// How much audio had been fed since the gate's close when the last
        /// result that added words to the turn came, and how many such
        /// results started the pause again (`VoiceText.pauseAfterWords`).
        var lastWordsAfterClose: TimeInterval?
        var restarted = 0
        /// When the pause ran out, the wait for recognition to catch up:
        /// how long, how it ended, and whether it waited behind an earlier
        /// `finalize` still out. Nil when the turn didn't wait, or when the
        /// user went on and the wait was cut short.
        var catchUp: (waited: TimeInterval, end: CatchUpEnd, queued: Bool)?
        /// The last turn's words came after it was handed on, this long
        /// after, and joined it: this turn is that one again.
        var lateWords: TimeInterval?

        mutating func restart(talking: Bool) {
            let drops = echoDrops
            self = TurnTiming()
            echoDrops = drops
            if talking { gateAt = Date() }
        }

        func sinceGate() -> String {
            gateAt.map { VoiceListener.ms(Date().timeIntervalSince($0)) } ?? "(gate shut)"
        }

        func summary() -> String {
            var parts: [String] = []
            if let gate = gateAt, let words = firstWordsAt {
                parts.append("gate to first words \(VoiceListener.ms(words.timeIntervalSince(gate)))")
            } else if wordsBeforeGate {
                parts.append("first words before the gate opened")
            }
            if let lag = firstLag { parts.append("first words \(VoiceListener.ms(lag)) behind the audio") }
            if let words = firstWordsAt, let shown = shownAt {
                parts.append("words to card \(VoiceListener.ms(shown.timeIntervalSince(words)))\(firstWordsOverVoice ? " (over the voice: shown once they took the turn)" : "")")
            }
            if !lags.isEmpty {
                let average = lags.reduce(0, +) / Double(lags.count)
                parts.append("recognition behind the audio: average \(VoiceListener.ms(average)), worst \(VoiceListener.ms(lags.max() ?? 0)) over \(lags.count) results")
            }
            if let stopped = stoppedAt {
                parts.append("pause to turn end \(VoiceListener.ms(Date().timeIntervalSince(stopped)))")
            }
            parts.append("late results dropped \(lateDropped), trimmed \(trimmed), echo drops \(echoDrops), from afar \(keptFromAfar), faint \(faint)")
            parts.append("last words \(lastWordsAfterClose.map(VoiceListener.ms) ?? "-") after the close, pause restarted \(restarted)")
            if let wait = catchUp {
                parts.append("catch-up waited \(VoiceListener.ms(wait.waited)) (\(wait.end.rawValue)\(wait.queued ? ", queued" : ""))")
            } else {
                parts.append("catch-up -")
            }
            if let late = lateWords { parts.append("late words joined \(VoiceListener.ms(late)) after the last turn") }
            return parts.joined(separator: "; ")
        }
    }

    /// How a turn's wait for recognition ended (`caughtUp`): `finalize`
    /// returned and its results came, the wait reached
    /// `VoiceText.recognitionLag`, or `finalize` threw.
    enum CatchUpEnd: String {
        case caughtUp = "caught up"
        case limit
        case threw
    }

    /// Where in the audio the call last stopped hearing, or started again
    /// (`forgetHeard`), or ended a stretch whose words were dropped
    /// (`endDroppedStretch`): results that begin before it are dropped.
    private var heardFrom: Double?

    /// Muted, paused, or back from either by the card: nothing heard up to
    /// now is the call's. The turn under way is dropped, and every result
    /// whose audio begins before this point, late finals and guesses of a
    /// stretch still open, is dropped as it comes (`VoiceText.heardBefore`).
    /// `why` is a fixed word: mute, pause, unmute or resume.
    func forgetHeard(_ why: String) {
        // A turn ending for a mute ends here, with nothing handed on: its
        // caller hears back, once whatever forgot it has finished.
        if let ending = endingNow { DispatchQueue.main.async { ending(false) } }
        endingNow = nil
        endingDeadline?.cancel()
        mutedAt = nil
        let count = VoiceText.words(currentTurn).count
        mark("heard dropped why=\(why) words=\(count)")
        VoiceAudio.log.notice("turn: what was heard up to the \(why, privacy: .public) is dropped (\(count, privacy: .public) words)")
        timing.restart(talking: talking)
        endTimer?.cancel()
        stopHolding()
        heldWords = nil
        sentByUser = false
        stopCatchingUp()
        waitedForFinal = false
        pauseFrom = nil
        let fed = fedSeconds
        heardFrom = fed
        // Nemotron's stretch would otherwise run on across this point.
        recogniser?.forget(before: fed)
        _ = heard.handOn(fed: fed, through: fed, remember: false)
        letGo(through: fed)
        turnStart = nil
        turnWordsEnd = nil
        latestWords = nil
        undecidedWords = nil
        echoPrefix = nil
        forgetWhole()
        forgetJudging(soundStart: nil)
        _ = loudness.withLock { $0.takeOpen() }
    }

    /// Forget the words heard so far: they
    /// were the voice's own, heard back (`VoiceText.isEcho`).
    func discardHeard() {
        if let ending = endingNow { DispatchQueue.main.async { ending(false) } }
        endingNow = nil
        endingDeadline?.cancel()
        timing.echoDrops += 1
        mark("echo dropped words=\(VoiceText.words(currentTurn).count)")
        VoiceAudio.log.notice("timing: \(VoiceText.words(self.currentTurn).count, privacy: .public) words dropped as echo \(self.timing.sinceGate(), privacy: .public) after the gate opened")
        // The user's own words, if any, are timed from here.
        timing.restart(talking: talking)
        endTimer?.cancel()
        stopHolding()
        heldWords = nil
        sentByUser = false
        stopCatchingUp()
        waitedForFinal = false
        pauseFrom = nil
        let fed = fedSeconds
        _ = heard.handOn(fed: fed, through: fed, remember: false)
        letGo(through: fed)
        turnStart = nil
        turnWordsEnd = nil
        latestWords = nil
        undecidedWords = nil
        echoPrefix = nil
        forgetWhole()
        // Nothing of Smart Turn's judgements of the voice's echo is kept;
        // the user's own sound, if the gate is open, starts the turn.
        forgetJudging(soundStart: talking ? lastRunStart : nil)
        _ = loudness.withLock { $0.takeOpen() }
        endDroppedStretch("echo")
    }

    /// Words of the recogniser's open stretch were dropped with the gate
    /// shut, as the voice's echo or as faint (`why`, a fixed word: echo,
    /// faint, turn): the stretch ends here, so its later results can't
    /// bring them back. `stretch` is where it began, by default the
    /// stretch still open in `heard` (kept when a turn is handed on or
    /// dropped); nil when it is over already. As a mute does
    /// (`forgetHeard`): the recogniser forgets what was fed before now and
    /// starts afresh, and results that begin before now are dropped as
    /// they come (`heardFrom`). Once a stretch, only for a recogniser that
    /// starts afresh, never with the gate open
    /// (`VoiceText.endsDroppedStretch`). Left open, Nemotron's stretch ran
    /// on, and when the user spoke seconds later its final carried the
    /// voice's words in front of theirs (2026-12-16).
    ///
    /// The cost: what the recogniser had been given but not yet decoded
    /// (Nemotron holds back 0.4 s and decodes 0.16 s a step) and what was
    /// still in its feed is dropped with the stretch, so a word the user
    /// begins in the same half second as the drop is lost or misheard.
    func endDroppedStretch(_ why: String, stretch: Double? = nil) {
        let stretch = stretch ?? heard.open
        guard let recogniser,
              VoiceText.endsDroppedStretch(gateOpen: talking, startsAfresh: recogniser.kind.forgetEndsStretch,
                                           stretch: stretch, heardFrom: heardFrom),
              let stretch else { return }
        let fed = fedSeconds
        heardFrom = max(heardFrom ?? fed, fed)
        recogniser.forget(before: fed)
        mark(String(format: "stretch ended why=%@ from=%.3f at=%.3f", why, stretch, fed))
        VoiceAudio.log.notice("echo: the stretch with the dropped words ended (\(why, privacy: .public)), begun \(Self.ms(fed - stretch), privacy: .public) before; its later results are dropped")
    }

    /// The words heard up to `through` are let go of (`wordsLetGoAt`).
    private func letGo(through: Double) {
        wordsLetGoAt = max(wordsLetGoAt ?? through, through)
    }

    /// The turn's words are gone (handed on, or dropped as echo): nothing
    /// of them is looked at for `considerWhole` any more.
    private func forgetWhole() {
        wholeCheck?.cancel()
        wholeCheck = nil
        lastSoundAudio = nil
        lastFinalEnd = nil
    }

    /// Whether the turn's words look whole (`VoiceText.wordsLookWhole`):
    /// said with `onProbablyFinished` if they do, looked at again when the
    /// rule says, if nothing else asks first. Asked at the gate's close, at
    /// each result while it is shut, and by the call when the mind is free
    /// again (`VoiceBrain.onIdle`). Never once the turn is handed on: the
    /// pause no longer runs then.
    func considerWhole() {
        wholeCheck?.cancel()
        wholeCheck = nil
        guard onProbablyFinished != nil, let closedAt = gateClosedAt else { return }
        let words = currentTurn
        // Smart Turn's verdict on this close, only once it decides.
        let smart = Self.smartTurnActs ? judging.flatMap { $0.close == pauseFrom ? $0.policy?.why : nil } : nil
        // Its longer wait, when it is sure the user goes on: the reply's
        // early start moves as much later. Its answer is due within
        // milliseconds of being asked, and comes back here (`answered`).
        var waitsLonger: TimeInterval = 0
        if Self.smartTurnWaits, !Self.smartTurnActs, let judged = judging, judged.close == pauseFrom {
            if let asked = judged.asked, judged.answer == nil, judged.skipped == nil {
                let left = Self.smartTurnAnswerWait - Date().timeIntervalSince(asked)
                if left > 0 {
                    let work = DispatchWorkItem { [weak self] in
                        MainActor.assumeIsolated { self?.considerWhole() }
                    }
                    wholeCheck = work
                    DispatchQueue.main.asyncAfter(deadline: .now() + left + 0.005, execute: work)
                    return
                }
            }
            if let end = judged.callEnd, end.by == .smart, let rule = judged.rule { waitsLonger = end.seconds - rule }
        }
        let whole = VoiceText.wordsLookWhole(words, gateShut: !talking, pauseFromClose: pauseFrom != nil,
                                             pauseRestarted: restartedThrough != nil, stretchOpen: heard.open != nil,
                                             lastFinalEnd: lastFinalEnd, lastSound: lastSoundAudio,
                                             fedSinceClose: pauseFrom.map { fedSeconds - $0 } ?? 0, smartTurn: smart,
                                             waitsLonger: waitsLonger)
        switch whole {
        case .whole(let by):
            onProbablyFinished?(ProbablyFinished(words: words, by: by, closedAt: closedAt))
        case .checkAgain(let after):
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated { self?.considerWhole() }
            }
            wholeCheck = work
            // The audio it counts is fed a buffer at a time, so the look
            // may find a little still to come, and ask again.
            DispatchQueue.main.asyncAfter(deadline: .now() + after + 0.01, execute: work)
        case .notYet:
            break
        }
    }

    // MARK: Turns

    /// `run` is how long the loud or quiet run that changed the gate lasted,
    /// `heardAfter` how long before now it began (the run and the rest of
    /// the buffer it changed in), `at` where the change was in the fed
    /// audio, `loudest` the loudest window of the opening, and `overVoice`
    /// whether the voice was speaking then.
    private func talkingChanged(_ nowTalking: Bool, run: TimeInterval, heardAfter: TimeInterval, at: Double,
                                loudest: Float, overVoice: Bool) {
        mark(nowTalking ? String(format: "gate open run=%.3f voice=%@", run, overVoice ? "on" : "off")
                        : String(format: "gate close quiet=%.3f", run), at: at)
        talking = nowTalking
        gateClosedAt = nowTalking ? nil : Date()
        let runStart = at - run
        if nowTalking { lastRunStart = runStart }
        // In the audio's own time: where the sound began against where the
        // voice went quiet. It compared when the main thread heard of each,
        // and heard of an opening up to a buffer late.
        if nowTalking, !voiceAudible, let quiet = voiceQuietAudio,
           VoiceText.gateOpeningIsUsers(afterVoiceStopped: runStart - quiet) {
            if !gateOpenedSinceVoice { openingStart = runStart }
            gateOpenedSinceVoice = true
        }
        if nowTalking {
            if timing.gateAt == nil { timing.gateAt = Date() }
            timing.stoppedAt = nil
            timing.quietBeforeGate = nil
        } else {
            timing.stoppedAt = Date()
            timing.quietBeforeGate = heardAfter
            timing.stoppedAtAudio = at
            timing.lastWordsAfterClose = nil
            wordsSinceClose = VoiceText.words(currentTurn).count
        }
        onTalkingChanged?(nowTalking)
        // Muted with words in hand: the turn ends at the press, and sound
        // after it neither carries it on nor starts a pause.
        if endingNow != nil { return }
        if nowTalking {
            // Smart Turn hears the turn from its first sound; the pause it
            // judged is over, the user went on.
            if turnSoundStart == nil { turnSoundStart = runStart }
            wentOn()
            // The turn goes on: no pause, and no wait for recognition, and
            // a click to send it is undone by going on.
            endTimer?.cancel()
            stopHolding()
            sentByUser = false
            wholeCheck?.cancel()
            stopCatchingUp()
            waitedForFinal = false
            pauseFrom = nil
            restartedThrough = nil
            opening = (at, overVoice, wordResults)
        } else {
            // Before the pause is timed, which notes the policy's beside it.
            beginJudging(close: at)
            scheduleEndOfTurn(from: at)
            askSmartTurn()
            if let opened = opening { noteOpening(opened, closedAt: at, loudest: loudest) }
            opening = nil
            lastSoundAudio = at - run
            lastQuietAudio = at - run
            considerWhole()
        }
    }

    /// One line for a gate opening that no words came for, by the time
    /// they could have (`VoiceText.recognitionLag` after its close): what
    /// opened it was a sound and not speech, like typing or a cough, or a
    /// voice recognition didn't make out. Numbers only: how long it was
    /// open, its loudest window, and whether the voice was speaking. Words
    /// that come for any other sound in that time count too, so it can miss
    /// an opening; it never names one that had words.
    private func noteOpening(_ opened: (at: Double, overVoice: Bool, words: Int), closedAt: Double, loudest: Float) {
        let open = closedAt - opened.at
        DispatchQueue.main.asyncAfter(deadline: .now() + VoiceText.recognitionLag) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.wordResults == opened.words else { return }
                VoiceAudio.log.notice("timing: the gate was open \(Self.ms(open), privacy: .public) and no words came (loudest window \(Int(loudest.rounded()), privacy: .public) dBFS, over the voice: \(opened.overVoice ? "yes" : "no", privacy: .public))")
            }
        }
    }

    private func received(_ result: VoiceRecognised) {
        let full = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let start = result.start, end = result.end
        let fed = fedSeconds
        // Said before a mute, while muted or paused, or before an unmute
        // or a resume from the card: never the call's (`forgetHeard`).
        if let from = heardFrom, VoiceText.heardBefore(cutoff: from, start: start) {
            timing.lateDropped += 1
            return
        }
        // Said after mute was pressed with words in hand: never the call's,
        // in the turn being ended or after it.
        if let cut = mutedAt, VoiceText.pastMute(cut: cut, start: start, end: end) {
            timing.lateDropped += 1
            return
        }
        // Someone else's words, far under the user's level: not this turn's,
        // and no turn of their own (2026-12-12: words from across the room,
        // heard with the gate shut, went into the owner's turn).
        if isFromAfar(full, start: start, end: end, isFinal: result.isFinal) {
            // A final of such words still ends the stretch it is of: left
            // open, it kept the turn's end waiting for recognition. Its
            // guess stays as the turn's words, and nothing is judged
            // again, as the turn's words are as they were
            // (`Heard.endWithoutWords`).
            guard result.isFinal else { return }
            heard.endWithoutWords(from: start, to: end)
            if !talking, let wait = catchingUp, catchUpGrace != nil, heard.open == nil {
                caughtUp(id: wait.id, end: .caughtUp)
            }
            return
        }
        let said = full
        if !said.isEmpty { wordResults += 1 }
        // Nothing of this turn's own yet, but perhaps a guess of the stretch
        // this result ends.
        let nothingBefore = heard.parts.isEmpty
        let text: String
        var late = false
        switch heard.take(isFinal: result.isFinal, from: start, to: end, text: said, lateMayJoin: lateMayJoin) {
        case .late:
            // Late words for audio already handed on in a turn.
            timing.lateDropped += 1
            return
        case .words(let words, let trimmed):
            text = words
            if trimmed { timing.trimmed += 1 }
        case .lateWords(let words):
            text = words
            late = true
        }
        // How far behind the audio this result is: what was fed by now,
        // less where in the audio its last word ends.
        let lag = fed - end
        if !text.isEmpty, timing.firstWordsAt == nil, !talking, let closed = timing.stoppedAtAudio, start >= closed {
            // The turn's first words began after the gate last closed, and
            // the gate is shut: that open and close was a sound with no
            // words (a cough, a key), and these are a voice too quiet for
            // the gate. Timed from that sound, the turn's timing line
            // measured from a moment long before it. Not reset at the close
            // itself: a short answer's words often come after its own close.
            timing.restart(talking: false)
        }
        timing.lags.append(lag)
        if !text.isEmpty, timing.firstWordsAt == nil {
            timing.firstWordsAt = Date()
            timing.firstLag = lag
            timing.wordsBeforeGate = timing.gateAt == nil
            timing.firstWordsOverVoice = voiceAudible
        }
        if late, let last = lastHandOn {
            let after = Date().timeIntervalSince(last.at)
            timing.lateWords = after
            VoiceAudio.log.notice("timing: late words \(Self.ms(after), privacy: .public) after the hand-on, \(VoiceText.words(text).count, privacy: .public) words, joined to the turn handed on")
        }
        if !text.isEmpty {
            turnStart = min(turnStart ?? .infinity, start)
            turnWordsEnd = max(turnWordsEnd ?? -.infinity, end)
            latestWords = (start, result.isFinal)
        }
        if result.isFinal, !text.isEmpty { lastFinalEnd = max(lastFinalEnd ?? end, end) }
        lastVerdict = nil
        // As the echo test sees it: a drop clears it.
        let wordsStart = turnStart
        onWords?(currentTurn)
        logEchoResult(result, words: VoiceText.words(text).count, turnStart: wordsStart)
        if !text.isEmpty { logShutLevel(start: start, end: end) }
        guard !talking else { return }
        // Muted with words in hand: the turn ends at the press, whatever
        // comes; only its wait for recognition can end it.
        if endingNow != nil {
            if let wait = catchingUp, catchUpGrace != nil, result.isFinal, heard.open == nil {
                caughtUp(id: wait.id, end: .caughtUp)
            }
            return
        }
        if late, nothingBefore, heard.guess.isEmpty {
            // The last turn's own words, and nothing new: it ended already,
            // so it is handed on again at once, whole.
            stopCatchingUp()
            pauseFrom = nil
            handingOnAgain = true
            handOn()
            handingOnAgain = false
            return
        }
        if let from = pauseFrom {
            // The gate closed: words for audio before it may still be
            // coming, or someone may be going on too quietly for the gate.
            let count = VoiceText.words(currentTurn).count
            let added = count > wordsSinceClose
            wordsSinceClose = max(wordsSinceClose, count)
            if added { timing.lastWordsAfterClose = fed - from }
            switch VoiceText.pauseAfterWords(added: added, finalEnd: result.isFinal ? end : nil, closedAt: from,
                                             fedSinceClose: fed - from, caughtUp: settledThrough >= from) {
            case .retime:
                // Words from before the close, come late: the pause runs
                // from the close, as long as the words as they are now ask
                // for (a late "and" makes it longer). While the turn's end
                // waits for recognition, they are what it waits for.
                if catchingUp == nil { timeEndOfTurn() }
            case .restart:
                // Someone still talking: the pause starts again from now. The
                // close stays where it was, so a result that only revises
                // words re-times rather than restarting it again (until
                // 2026-12-11 every result after a restart restarted it), and
                // the turn's end still waits for recognition, now as far as
                // the audio these words came with.
                timing.restarted += 1
                stopCatchingUp()
                restartedThrough = fed
                pauseStartedAt = Date()
                timeEndOfTurn()
            }
        } else if waitedForFinal, catchingUp != nil {
            // The turn's end waits for its final (`endTurn`): the
            // `finalize`'s return or its limit ends it (`caughtUp`), not
            // the guesses on the way.
        } else {
            // Words with no close: a quiet voice the gate missed, or one
            // that went on after a close. The pause starts again from them,
            // as it always did, and the turn's end doesn't wait for
            // recognition.
            stopCatchingUp()
            scheduleEndOfTurn(from: nil)
        }
        // Waiting out the grace after `finalize` returned, and a final came
        // that leaves no stretch open: nothing more is coming.
        if let wait = catchingUp, catchUpGrace != nil, result.isFinal, heard.open == nil {
            caughtUp(id: wait.id, end: .caughtUp)
        }
        // Unless that handed the turn on.
        if pauseFrom != nil { considerWhole() }
        // The turn's first words, come after its close: Smart Turn may now
        // judge that close, on the audio up to it.
        askSmartTurn()
    }

    /// Whether a late final may still join the turn handed on last: within
    /// `VoiceText.recognitionLag` of the hand-on, and past that while the
    /// `finalize` it was handed on with is still out (younger than
    /// `VoiceText.finalizeLost`, and not taken as lost) or returned less than
    /// `VoiceText.finalizeGrace` ago. Measured from the hand-on alone, the
    /// window was shortest when recognition was slowest: a turn handed on at
    /// the limit had its last words come after it closed.
    private var lateMayJoin: Bool {
        guard let last = lastHandOn else { return false }
        if Date().timeIntervalSince(last.at) < VoiceText.recognitionLag { return true }
        if let id = last.finalize, let out = finalizing, out.id == id {
            return Date().timeIntervalSince(out.asked) < VoiceText.finalizeLost
        }
        return last.returned.map { Date().timeIntervalSince($0) < VoiceText.finalizeGrace } ?? false
    }

    /// The latest a late final may still join the turn handed on last
    /// (`lateMayJoin`), or nil when none may now. It can close sooner: a
    /// `finalize` that returns or is taken as lost ends it early, and
    /// `onLateJoinChanged` says so. For an acting tool of a reply started
    /// before its turn ended (`VoiceCall.mayAct`).
    var lateMayJoinUntil: Date? {
        guard lateMayJoin, let last = lastHandOn else { return nil }
        var until = last.at.addingTimeInterval(VoiceText.recognitionLag)
        if let id = last.finalize, let out = finalizing, out.id == id {
            until = max(until, out.asked.addingTimeInterval(VoiceText.finalizeLost))
        }
        if let returned = last.returned { until = max(until, returned.addingTimeInterval(VoiceText.finalizeGrace)) }
        return until
    }
    /// The late-join window may have closed early (`lateMayJoinUntil`).
    var onLateJoinChanged: (() -> Void)?

    /// The pause starts, now: from the gate's close at `from` in the fed
    /// audio, or (nil) from words that came with the gate shut.
    private func scheduleEndOfTurn(from: Double?) {
        pauseFrom = from
        restartedThrough = nil
        pauseStartedAt = Date()
        timeEndOfTurn()
    }

    /// The turn's end, timed from when the pause started, as long as the
    /// words as they are now ask for (`VoiceText.pauseToEndTurn`).
    private func timeEndOfTurn() {
        endTimer?.cancel()
        // A close with no words yet still runs its pause: a short answer's
        // words often come after its own close, and the turn's end waits
        // for them (`catchUp`).
        guard let started = pauseStartedAt, pauseFrom != nil || !currentTurn.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.endTurn() }
        }
        endTimer = work
        // Counted from when the gate says talking stopped, which is itself
        // a quarter second of quiet (`VoiceText.Gate.closeAfter`).
        let rule = VoiceText.pauseToEndTurn(after: currentTurn) * VoiceSettings.pause.scale
        // Smart Turn's policy is worked out beside it, and is the pause
        // only once it decides: by `VoiceText.smartTurnEnd`, the same sum
        // its watching lines report.
        let smart = notePolicy(started: started, rule: rule)
        // The call's pause: the word rule's, Smart Turn's longer wait when
        // it is sure the user goes on, or a hold (`callPauseEnd`).
        let call = Self.smartTurnActs ? nil : callPauseEnd()
        var pause = Self.smartTurnActs ? smart?.seconds ?? rule : call?.seconds ?? rule
        var by: VoiceText.TurnPauseBy = Self.smartTurnActs ? (pause > rule + 1e-6 ? .smart : .rule) : call?.by ?? .rule
        // A turn of fillers alone ("um", "so") is the start of something:
        // it waits longer than a held turn for the words after it, and is
        // dropped if none come (`VoiceCall.turnOfFillers`). Not over a
        // reply, where a filler is a backchannel (`mayHoldFillers`).
        (pause, by) = VoiceText.pauseForFillers(currentTurn, pause: pause, by: by, mayHold: mayHoldFillers?() ?? true)
        pauseBy = by
        if by == .smart { noteSmartWait(pause: pause, rule: rule) }
        // Only a hold (and fillers alone) waits on the card and may be
        // closed in words or by a click: Smart Turn's longer wait is 0.8 s
        // past the rule's (times the setting), and showing it would flicker.
        var holds = Self.smartTurnActs ? pause > rule + 1e-6 : by == .hold || by == .fillers
        // The way out of a hold for a turn that was finished: the words
        // after the held ones are only "that's it" (or the like). It goes
        // at once, without them (`handOn`).
        // Sent from the card: the wait for recognition the click starts
        // (`endTurn`, `caughtUp`) times the pause again, and it must not
        // hold again. Replayed 2026-12-12: the first click showed the line
        // again 0.2 s later, and only a second click sent the turn.
        if sentByUser {
            pause = 0
            holds = false
        } else if let held = heldWords, VoiceText.closesHeldTurn(currentTurn, heldWords: held) != nil {
            pause = 0
            holds = false
            mark("turn hold closed by=words")
            VoiceAudio.log.notice("turn: held, the user closed it in words, sent now")
        } else if holds {
            // The words it waits on now, which "that's it" must follow.
            heldWords = VoiceText.words(currentTurn).count
        }
        let elapsed = Date().timeIntervalSince(started)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, pause - elapsed), execute: work)
        // Said on the card once the rule's own pause is over, so a pause
        // the turn goes on from within it never shows.
        holdingWork?.cancel()
        holdingWork = nil
        if holds, pause > 0 {
            let show = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, !self.talking, self.endTimer === work, !work.isCancelled else { return }
                    self.isHolding = true
                }
            }
            holdingWork = show
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0, rule - elapsed), execute: show)
        } else {
            isHolding = false
        }
    }

    /// Muted with words in hand (`VoiceText.muteTurn`): the turn ends now,
    /// with no pause, hold or Smart Turn to wait for, once recognition has
    /// handed over everything fed up to this moment (`catchUp`, at most
    /// `VoiceText.recognitionLag`), so its last words are in it. `done`
    /// says whether a turn was handed on (`onTurn`), after it was.
    func endTurnNow(then done: @escaping (Bool) -> Void) {
        endingNow = done
        endTimer?.cancel()
        stopHolding()
        wholeCheck?.cancel()
        let fed = fedSeconds
        mutedAt = fed
        pauseFrom = fed
        endingDeadline?.cancel()
        let deadline = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.endingNow != nil else { return }
                VoiceAudio.log.notice("turn: the turn ending for a mute reached its deadline, handed on as it is")
                self.stopCatchingUp()
                self.handOn()
            }
        }
        endingDeadline = deadline
        DispatchQueue.main.asyncAfter(deadline: .now() + VoiceText.mutedTurnDeadline, execute: deadline)
        // A wait already under way hands on when it ends (`caughtUp`).
        guard catchingUp == nil else { return }
        if fed > settledThrough { catchUp(through: fed) } else { handOn() }
    }

    /// The pause has run out. The turn is handed on once recognition has
    /// handed over everything up to where the pause began (`catchUp`).
    private func endTurn() {
        // The microphone is switching: the pause starts again once it is
        // back (`carriedOn`).
        guard !talking, catchingUp == nil, !audioSwitching else { return }
        if let through = catchUpPoint, through > settledThrough {
            catchUp(through: through)
            return
        }
        // Its words still a guess over a voice that gave way: recognition
        // is asked to finish them (`catchUp`, at most `recognitionLag`),
        // once a turn, so the final says whether they were words at all.
        // A turn with no close otherwise ends on its guess.
        if !waitedForFinal, heard.open != nil, waitsForFinal?() == true {
            waitedForFinal = true
            VoiceAudio.log.notice("turn: its words still a guess over the voice, waiting for their final")
            catchUp(through: fedSeconds)
            return
        }
        handOn()
    }

    /// How far the turn's end waits for recognition: the close the pause
    /// runs from, or where the words that restarted it came.
    private var catchUpPoint: Double? {
        pauseFrom.map { max($0, restartedThrough ?? $0) }
    }

    /// Waits for recognition to hand over everything up to `through` (where
    /// the pause began) before the turn is handed on, and at most
    /// `VoiceText.recognitionLag`.
    ///
    /// The gate closed after 1.2 s of quiet until 2026-12-11, and the turn
    /// ended 0.7 s after that: recognition, which hands its words over in
    /// bursts about a second apart, had always caught up. With the gate
    /// closing in a quarter second the pause can run out first, and the
    /// last words would have come after their turn: dropped as late, or a
    /// turn of their own. A result after a silence needn't come at all
    /// (none did in the first call's silences), so there is nothing to wait
    /// for but an answer from the analyzer: `finalize(through:)`, which by
    /// its documentation returns once "input up to and including the given
    /// time will have been analyzed" and the modules "will have published
    /// the finalized results to their stream", and does nothing for a time
    /// already final. It waits for the analyzer to consume audio up to that
    /// time; the microphone feeds it all along, and `through` is never past
    /// what was fed.
    ///
    /// Asked only once the pause has run out, never when the gate closes:
    /// the gate closes in every quarter-second gap between phrases, and a
    /// finalize there would cut a sentence into separately finalized
    /// stretches, each recognised without the words after it. Here the
    /// turn ends anyway, which cuts it there too; if the user goes on
    /// during the wait, the turn goes on (it would have been handed on
    /// before), its words in two stretches. An earlier test program found
    /// `finalize(through:)` hanging (`voice-call.md`); it stopped feeding
    /// audio while it waited, and a time not yet consumed waits for more.
    /// Here audio keeps coming, and at `recognitionLag` the turn is handed
    /// on regardless, as it was before. Only one is asked for at a time: a
    /// turn ending while an earlier one is still out waits for it, as long
    /// and no longer, and asks for its own once it returns. It used not to
    /// wait at all then, so one `finalize` that never returned would have
    /// ended the waiting for every turn after it. And one that never returns
    /// would cost every later turn the whole limit, as each waited behind
    /// it: it is taken as lost once it is older than `recognitionLag`, or
    /// once a turn waiting behind it reaches its limit (`loseFinalize`).
    private func catchUp(through: Double) {
        guard let recogniser else {
            settledThrough = through
            handOn()
            return
        }
        catchUps += 1
        let id = catchUps
        if let out = finalizing, Date().timeIntervalSince(out.asked) >= VoiceText.recognitionLag {
            loseFinalize(why: "older than the limit")
        }
        let queued = finalizing != nil
        catchingUp = (id, through, Date(), queued)
        if !queued { finalize(through: through, on: recogniser) }
        let limit = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.reachedLimit(id: id) }
        }
        catchUpLimit = limit
        DispatchQueue.main.asyncAfter(deadline: .now() + VoiceText.recognitionLag, execute: limit)
    }

    /// The wait `id` reached `VoiceText.recognitionLag`. If it waited behind
    /// an earlier turn's `finalize`, that one is lost.
    private func reachedLimit(id: Int) {
        guard let wait = catchingUp, wait.id == id else { return }
        if wait.queued, let out = finalizing, out.through < wait.through - 1e-6 {
            loseFinalize(why: "a turn waited behind it to its limit")
        }
        caughtUp(id: id, end: .limit)
    }

    /// The `finalize` still out is taken as lost: said once, and its return,
    /// if it ever comes, ignored (`finalized`). The turns after it ask for
    /// their own.
    private func loseFinalize(why: String) {
        guard let out = finalizing else { return }
        finalizing = nil
        // The turn it was handed on with may no longer take late words.
        defer { onLateJoinChanged?() }
        VoiceAudio.log.notice("timing: finalize lost, no return \(Self.ms(Date().timeIntervalSince(out.asked)), privacy: .public) after it was asked (\(why, privacy: .public))")
    }

    private func finalize(through: Double, on recogniser: VoiceRecogniser) {
        finalizes += 1
        let id = finalizes
        finalizing = (id, through, Date())
        // A result after this point is of a new stretch (`VoiceText.Heard`).
        heard.finalizing(through: through)
        let finalsIn = recogniser.finalsBeforeReturn
        Task { [weak self] in
            let done: Bool
            do {
                try await recogniser.finalize(through: through)
                done = true
            } catch {
                done = false
            }
            self?.finalized(id: id, through: through, done: done, finalsIn: finalsIn)
        }
    }

    /// `finalize(through:)` returned (or threw: the analysis has ended).
    /// The results it published may not have reached the results loop yet:
    /// they come to the main thread by another way, in no promised order.
    /// So the turn waits `VoiceText.finalizeGrace` more, or until the first
    /// final after it comes (`received`). Always: a stretch with no guess
    /// can still have a final published by it (a lone "Yes."). One that
    /// comes later still joins the turn handed on (`VoiceText.Heard`,
    /// `lateMayJoin`). Unless its finals are in by the return
    /// (`finalsBeforeReturn`, Nemotron's): then nothing more is coming, and
    /// the turn is caught up at once. Waiting there too held every turn's
    /// end with Nemotron 0.1 s for a final it already had (the review of
    /// 2026-12-12).
    private func finalized(id: Int, through: Double, done: Bool, finalsIn: Bool) {
        // A finalize taken as lost: what it returns is of no wait now.
        guard finalizing?.id == id else { return }
        finalizing = nil
        if lastHandOn?.finalize == id {
            lastHandOn?.returned = Date()
            onLateJoinChanged?()
        }
        guard let wait = catchingUp, catchUpGrace == nil else { return }
        guard wait.through <= through + 1e-6 else {
            // It was an earlier turn's: this one's is asked for now.
            if let recogniser { finalize(through: wait.through, on: recogniser) }
            return
        }
        guard done else {
            caughtUp(id: wait.id, end: .threw)
            return
        }
        if finalsIn { return caughtUp(id: wait.id, end: .caughtUp) }
        let grace = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.caughtUp(id: wait.id, end: .caughtUp) }
        }
        catchUpGrace = grace
        DispatchQueue.main.asyncAfter(deadline: .now() + VoiceText.finalizeGrace, execute: grace)
    }

    /// The wait `id` is over: recognition caught up, or it gave up at
    /// `VoiceText.recognitionLag`, or `finalize` threw. The pause is timed
    /// again against the words as they are now, from when it started: a
    /// late "and" asks for the longer one.
    private func caughtUp(id: Int, end: CatchUpEnd) {
        guard let wait = catchingUp, wait.id == id else { return }
        catchingUp = nil
        catchUpLimit?.cancel()
        catchUpGrace?.cancel()
        catchUpGrace = nil
        settledThrough = max(settledThrough, wait.through)
        timing.catchUp = (Date().timeIntervalSince(wait.began), end, wait.queued)
        // Ended by a mute: no pause is timed again. Nor once the wait for
        // a guess's final is over, at its limit: it ends as it is.
        if endingNow != nil || (waitedForFinal && pauseFrom == nil) { return handOn() }
        timeEndOfTurn()
    }

    /// No turn waits for recognition any more: the user went on, or the
    /// words were dropped, or the call ended. A `finalize` asked for still
    /// runs to its end. What the wait measured goes too: the turn's line
    /// is about the wait that ended it.
    private func stopCatchingUp() {
        catchingUp = nil
        catchUpLimit?.cancel()
        catchUpGrace?.cancel()
        catchUpGrace = nil
        timing.catchUp = nil
    }

    private func handOn() {
        waitedForFinal = false
        let endedNow = endingNow
        endingNow = nil
        endingDeadline?.cancel()
        var turn = currentTurn
        stopHolding()
        // A held turn the user closed with "that's it": sent without those
        // words, and not as trailed off.
        var closed = sentByUser
        if let held = heldWords, let kept = VoiceText.closesHeldTurn(turn, heldWords: held) {
            turn = kept
            closed = true
        }
        heldWords = nil
        sentByUser = false
        guard !turn.isEmpty else {
            // A sound with no words, even once recognition caught up with
            // it (a cough, a key): nothing to hand on, and its close is done
            // with, so words after it start a pause of their own.
            pauseFrom = nil
            timing.catchUp = nil
            timing.lastWordsAfterClose = nil
            mark("turn end kind=empty words=0")
            // Not speech: the model was never asked, and the next sound
            // starts a turn of its own. Its loudness isn't the next turn's.
            forgetJudging(soundStart: nil)
            _ = loudness.withLock { $0.takeOpen() }
            lastTurnLoudness = nil
            endedNow?(false)
            return
        }
        // `wait=limit`: the wait for recognition ran to its limit (the
        // scorecard's `catchUpLimits`).
        let wait = timing.catchUp.map { $0.end == .limit ? "limit" : "done" } ?? "none"
        mark("turn end kind=\(timing.lateWords != nil ? "late" : "normal") words=\(VoiceText.words(turn).count) by=\(pauseBy.rawValue) wait=\(wait)")
        pauseBy = .rule
        VoiceAudio.log.notice("timing: turn \(self.timing.summary(), privacy: .public)")
        // How loud the turn's sound was while the gate was open: logged,
        // and kept until the call says whether the turn was the user's
        // (`turnWasTheUsers`). A turn handed on again for its late words
        // has no new sound of its own, and keeps the first hand-on's.
        let level = loudness.withLock { $0.takeOpen() }
        if !handingOnAgain { lastTurnLoudness = level }
        if let level {
            mark("level turn \(level.description)")
            VoiceAudio.log.notice("level: the turn's sound with the gate open, median \(Int(level.median.rounded()), privacy: .public) dBFS, 90th percentile \(Int((level.high ?? level.median).rounded()), privacy: .public) dBFS, peak \(Int(level.peak.rounded()), privacy: .public) dBFS over \(level.windows, privacy: .public) windows")
        } else {
            VoiceAudio.log.notice("level: the turn's sound never opened the gate")
        }
        // A hold kept it open for the user to go on, and ran out with the
        // words unfinished: they trailed off (`VoiceText.trailedOffNote`).
        let trailedOff = !handingOnAgain && !closed && Self.smartTurnHolds
            && judging.map { $0.heldTo != nil && pauseFrom == $0.close } == true
        if trailedOff { mark("turn trailed off") }
        // Handed on again for its late words: Smart Turn's lines were the
        // first hand-on's, and what it holds now (a pause, where a sound
        // began) is a sound's since, left to that sound's turn.
        if !handingOnAgain { logSmartTurn() }
        // A turn handed on again for its late words (`received`) has no
        // close of its own: it ended where it did the first time.
        let first = timing.lateWords != nil && timing.stoppedAt == nil ? lastHandOn?.end : nil
        var end = TurnEnd(gateClosedAt: first?.gateClosedAt ?? timing.stoppedAt,
                          quietBeforeGate: first?.quietBeforeGate ?? timing.quietBeforeGate, endedAt: Date())
        end.late = timing.lateWords != nil
        end.trailedOff = trailedOff
        // A turn ended for its late words on the normal path keeps whether
        // its first hand-on opened the gate: that took the loudness, so
        // `level` alone would say it never did (review of 8005b43b).
        end.openedGate = handingOnAgain || level != nil || (timing.lateWords != nil && lastHandOn?.end.openedGate == true)
        end.beganOverVoice = VoiceText.turnBeganOverVoice(wordsStart: VoiceText.wordsBegan(turnStart: turnStart, letGoAt: wordsLetGoAt),
                                                         voiceAudible: voiceAudible,
                                                         voiceWentQuietAt: voiceQuietAudio)
        if !end.openedGate { end.wordsPeak = turnWordsPeak }
        let fed = fedSeconds
        // Where its audio ends: as far as its end waited for, or now.
        let through = catchUpPoint ?? fed
        timing = TurnTiming()
        endTimer?.cancel()
        pauseFrom = nil
        restartedThrough = nil
        pauseStartedAt = nil
        forgetWhole()
        endedStretches = heard.stretches
        _ = heard.handOn(fed: fed, through: through, remember: true)
        letGo(through: through)
        // Handed on before the finalize for its end returned (at the limit):
        // its last words may come once it does.
        let out = finalizing.flatMap { $0.through >= through - 1e-6 ? $0.id : nil }
        lastHandOn = (Date(), end, out, nil)
        onTurn?(turn, end)
        // After the turn is handed on, as its echo test still needs where
        // its words began, and the wake test its stretches.
        turnStart = nil
        turnWordsEnd = nil
        latestWords = nil
        undecidedWords = nil
        echoPrefix = nil
        endedStretches = nil
        endedNow?(true)
    }

    // MARK: Smart Turn

    /// A gate close: a pause for Smart Turn to judge, if the call has it. A
    /// close made by a change of device (`cut`) isn't the user's pause.
    private func beginJudging(close: Double) {
        guard detector != nil else { return }
        judgings += 1
        judging = Judged(id: judgings, close: close, closedAt: gateClosedAt ?? Date())
        if cutting {
            judging?.skipped = "device change"
            judging?.switched = true
        }
    }

    /// Asks the model about the pause in progress, once: at its close if the
    /// turn has words by then, or when its first words come while the pause
    /// still runs from that close. Never before the turn has words: on a
    /// sound that isn't speech the model's answer means nothing; nor while
    /// they may still be the voice's own echo (`echoUndecided`, waiting for
    /// a final). It hears the turn from its first sound up to the close,
    /// the last 8 s of it, whenever it is asked
    /// (`VoiceTurnDetector.complete`), so a late ask hears what an ask at
    /// the close would have. That holds after words that restarted the
    /// pause too: the gate hasn't opened since the close (an opening ends
    /// the judging), so everything loud enough for it is before the close,
    /// and the sound the model hears is the same. Until 2026-12-12 a
    /// restarted pause was never asked about, and a turn of a filler alone
    /// whose words came 0.6 s after its close couldn't be held.
    private func askSmartTurn() {
        guard let detector, let judged = judging, judged.asked == nil, judged.skipped == nil, !talking,
              pauseFrom == judged.close, smartTurnLanguage, !echoUndecided,
              !VoiceText.words(currentTurn).isEmpty, let soundStart = turnSoundStart else { return }
        let rate = Double(VoiceTurnDetector.sampleRate)
        // The ring keeps 4 s more than the window: past that, the close's
        // window is partly gone.
        guard fedSeconds - judged.close < Double(VoiceTurnDetector.keptSamples - VoiceTurnDetector.windowSamples) / rate else {
            judging?.skipped = "too late"
            return
        }
        judging?.asked = Date()
        let from = Int(((soundStart - VoiceText.smartTurnPreRoll - detectorBase) * rate).rounded())
        let through = Int(((judged.close - detectorBase) * rate).rounded())
        let id = judged.id
        detector.complete(from: from, through: through) { [weak self] answer in self?.answered(id: id, answer) }
    }

    /// The model's answer for pause `id`, if that pause is still the one in
    /// progress (the user may have gone on first). Watching, it only notes
    /// what the policy would do; deciding, the pause is timed again with it
    /// and a "complete" may start a speculation (`considerWhole`). Either
    /// way through `notePolicy`, so what the log says deciding would do is
    /// what deciding does.
    private func answered(id: Int, _ answer: VoiceTurnDetector.Answer?) {
        guard judging?.id == id, let judged = judging else { return }
        guard let answer else {
            judging?.skipped = "no answer"
            // The reply's early start may have waited for it.
            if Self.smartTurnWaits { considerWhole() }
            return
        }
        let now = Date()
        judging?.answer = answer
        judging?.answeredAt = now
        smartTotals.judged += 1
        if smartTotals.took.count < SmartTotals.tookKept { smartTotals.took.append(answer.seconds) }
        if let started = pauseStartedAt {
            // Holding, the answer may make the pause longer: timed again,
            // as deciding does.
            if Self.smartTurnActs || Self.smartTurnHolds || Self.smartTurnWaits, catchingUp == nil {
                timeEndOfTurn()
            } else {
                _ = notePolicy(started: started, rule: VoiceText.pauseToEndTurn(after: currentTurn) * VoiceSettings.pause.scale)
            }
        }
        let asked = judged.asked.map { now.timeIntervalSince($0) } ?? 0
        let askedAfter = judged.asked.map { $0.timeIntervalSince(judged.closedAt) } ?? 0
        mark(String(format: "smart p=%d ms=%d wait=%d asked=%d heard=%.2f", VoiceText.perMille(answer.probability),
                    Self.whole(answer.seconds), Self.whole(asked), Self.whole(askedAfter), answer.heard),
             at: judged.close)
        if Self.smartTurnActs || Self.smartTurnWaits { considerWhole() }
    }

    /// What the policy makes of the pause in progress now, beside the word
    /// rule's `rule`, both from `started` (`timeEndOfTurn`), and when the
    /// pause runs out once it decides (`VoiceText.smartTurnEnd`, the answer's
    /// arrival counted): noted for the `smart-turn:` lines, and returned
    /// for when it decides. Nil when the pause doesn't run from the close
    /// being judged. After words that restarted the pause the close's
    /// answer still stands: the gate hasn't opened since, so the sound it
    /// judged is the turn's last (`askSmartTurn`). Until 2026-12-12 the
    /// answer was dropped there and the policy read "no answer": in the
    /// owner's second call two turns that stopped mid-sentence, their last
    /// words come 0.6 s after the close, weren't held (one a filler alone,
    /// after which the user went on 5.85 s after its last sound).
    private func notePolicy(started: Date, rule: TimeInterval) -> VoiceText.SmartTurnEnd? {
        guard let judged = judging, pauseFrom == judged.close else { return nil }
        let turn = currentTurn
        let unfinished = VoiceText.pauseToEndTurn(after: turn) > VoiceText.turnPause
        let pause = VoiceText.smartTurnPause(probability: judged.answer?.probability,
                                             wordsUnfinished: unfinished,
                                             speechHeard: !VoiceText.words(turn).isEmpty, languageHeard: smartTurnLanguage,
                                             scale: VoiceSettings.pause.scale)
        judging?.started = started
        judging?.rule = rule
        judging?.policy = pause
        judging?.scale = VoiceSettings.pause.scale
        // A hold goes by the words a sentence can't stop on, not every
        // word the long pause is for: "so" or "I guess" at the end hands
        // the turn over (2026-12-12, `VoiceText.endsMidSentence`).
        judging?.wordsUnfinished = VoiceText.endsMidSentence(turn)
        judging?.policyAt = Date()
        return judging?.ends?.end
    }

    /// When the pause in progress runs out in the call, as `notePolicy`
    /// just read it: Smart Turn's longer wait and the hold
    /// (`smartTurnWaits`, `VoiceText.turnPauseEnd`), or the hold alone
    /// (`smartTurnHolds`). Nil when the pause doesn't run from the close
    /// being judged, and the word rule's pause stands. Read again at each
    /// result that times the pause again and at the model's answer, with
    /// the words as they are then: words that come after the answer count,
    /// and so does a revision that leaves none.
    private func callPauseEnd() -> VoiceText.TurnPauseEnd? {
        guard let judged = judging, pauseFrom == judged.close, let rule = judged.rule else { return nil }
        if Self.smartTurnWaits { return judged.callEnd }
        guard Self.smartTurnHolds, let hold = judged.hold, hold.seconds > rule + 1e-6 else { return nil }
        return VoiceText.TurnPauseEnd(seconds: hold.seconds, by: .hold)
    }

    /// Smart Turn's longer wait, said once a pause: its answer, the wait
    /// and the rule's, from where the pause began.
    private func noteSmartWait(pause: TimeInterval, rule: TimeInterval) {
        guard let judged = judging, !judged.waitNoted, let answer = judged.answer else { return }
        judging?.waitNoted = true
        let p = VoiceText.perMille(answer.probability)
        VoiceAudio.log.notice("turn: Smart Turn is sure the user goes on (p=\(p, privacy: .public)), the pause waits \(Self.ms(pause), privacy: .public), the word rule's \(Self.ms(rule), privacy: .public)")
        mark(String(format: "smart wait p=%d pause=%.3f rule=%.3f", p, pause, rule), at: judged.close)
    }

    /// "1 pause", "3 pauses".
    private static func pauses(_ count: Int) -> String { count == 1 ? "1 pause" : "\(count) pauses" }

    /// Milliseconds, whole, for a recording's events.
    private static func whole(_ seconds: TimeInterval) -> Int { Int((seconds * 1000).rounded()) }

    /// A reason as one word, for a recording's events.
    private static func word(_ why: VoiceText.SmartTurnWhy?) -> String {
        (why?.rawValue ?? "-").replacingOccurrences(of: " ", with: "-")
    }

    /// One pause of the turn, over: its own short line, at `.notice`.
    /// The model's answer in thousandths, when it was asked (after the
    /// close) and how long its answer took to come (the prediction, and on
    /// a call's first turn perhaps the model's load), the prediction alone
    /// and how much of the turn it heard; or why there is none. Then the
    /// policy's pause and when the pause would run out once it decides,
    /// from the close, `answer late` when the answer came only after
    /// today's pause had run out; then what became of it (`outcome`).
    private func logPause(_ judged: Judged, _ outcome: String) {
        turnPauses += 1
        var line = "smart-turn: pause \(turnPauses)"
        if judged.switched {
            line += ": a device change held its end, not counted"
            VoiceAudio.log.notice("\(line, privacy: .public); \(outcome, privacy: .public)")
            return
        }
        if let answer = judged.answer, let asked = judged.asked, let answeredAt = judged.answeredAt {
            line += ": p=\(VoiceText.perMille(answer.probability)), asked \(Self.ms(asked.timeIntervalSince(judged.closedAt))) after the close, answered \(Self.ms(answeredAt.timeIntervalSince(asked))) later (prediction \(Self.ms(answer.seconds)), "
            line += String(format: "%.2f s heard)", answer.heard)
        } else {
            line += ": p=- (\(judged.skipped ?? (judged.asked != nil ? "not answered yet" : judged.policy?.why.rawValue ?? "not asked")))"
        }
        if let policy = judged.policy, let ends = judged.ends {
            line += "; policy \(Self.ms(policy.seconds)) \(policy.why.rawValue)"
            if let read = judged.policyAt { line += " (read \(Self.ms(read.timeIntervalSince(judged.closedAt))) after the close)" }
            line += ", deciding it would end \(Self.ms(ends.smart.timeIntervalSince(judged.closedAt))) after the close"
            if ends.end.late { line += " (answer late)" }
            if Self.smartTurnHolds, let held = judged.heldTo {
                line += "; held: the words unfinished and heard not complete, today's pause \(Self.ms(held)) after the close"
            } else if Self.smartTurnWaits, let end = judged.callEnd, end.by == .smart, let started = judged.started {
                line += "; waited: sure it goes on, today's pause \(Self.ms(started.timeIntervalSince(judged.closedAt) + end.seconds)) after the close"
            }
        }
        VoiceAudio.log.notice("\(line, privacy: .public); \(outcome, privacy: .public)")
    }

    /// The user went on (the gate opened) in the pause being judged: had
    /// the pause as deciding would have timed it run out by now, it would
    /// have handed the turn on and cut them off. When today's pause had run
    /// out too, today's turn was waiting for recognition to catch up, which
    /// kept it; deciding would have started that wait sooner, and may or
    /// may not have.
    private func wentOn() {
        guard let judged = judging else { return }
        judging = nil
        let now = Date()
        let after = now.timeIntervalSince(judged.closedAt)
        var outcome = "went on at \(Self.ms(after))"
        let cutOff: String
        if judged.switched {
            cutOff = "no"
        } else if let ends = judged.ends, let today = judged.today(waits: Self.smartTurnWaits, holding: Self.smartTurnHolds), ends.smart <= now, today > now {
            turnCutOffs += 1
            smartTotals.cutOffs += 1
            outcome += ": would have cut off"
            cutOff = "yes"
        } else if let ends = judged.ends, let today = judged.today(waits: Self.smartTurnWaits, holding: Self.smartTurnHolds), ends.smart <= now, ends.smart < today {
            smartTotals.maybeCutOffs += 1
            outcome += ": would perhaps have cut off (today's pause had run out too, recognition's catch-up kept it)"
            cutOff = "perhaps"
        } else {
            outcome += ": kept"
            cutOff = "no"
        }
        logPause(judged, outcome)
        mark(String(format: "smart pause wentOn=%.3f would=%.3f why=%@ late=%@ cutoff=%@", after,
                    judged.ends.map { $0.smart.timeIntervalSince(judged.closedAt) } ?? -1,
                    Self.word(judged.policy?.why), judged.ends?.end.late == true ? "yes" : "no", cutOff),
             at: judged.close)
    }

    /// The turn is handed on with words: its last pause's line, then one
    /// short line for the turn against what the word rule did. Times are
    /// from the last pause's close: when the turn ended (the pause and the
    /// wait for recognition after it), when today's pause ran out, and when
    /// it would have, deciding (`VoiceText.smartTurnEnd`); what it would
    /// have saved or cost is the difference, the wait for recognition taken
    /// to be the same.
    private func logSmartTurn() {
        defer { forgetJudging(soundStart: nil) }
        guard detector != nil, judging != nil || turnPauses > 0 else { return }
        var line: String
        if let judged = judging, judged.switched {
            logPause(judged, "turn ended")
            line = "smart-turn: turn of \(Self.pauses(turnPauses)) ended after a device change held its end: not counted"
        } else if let judged = judging, let ends = judged.ends, let policy = judged.policy {
            logPause(judged, "turn ended")
            let ended = Date().timeIntervalSince(judged.closedAt)
            // Today's pause: the word rule's, or a hold's (`smartTurnHolds`).
            let rule = (judged.today(waits: Self.smartTurnWaits, holding: Self.smartTurnHolds) ?? ends.rule).timeIntervalSince(judged.closedAt)
            let would = ends.smart.timeIntervalSince(judged.closedAt)
            let difference = rule - would
            let by = Self.smartTurnWaits ? judged.callEnd?.by ?? .rule : judged.heldTo != nil && Self.smartTurnHolds ? .hold : .rule
            line = "smart-turn: turn of \(Self.pauses(turnPauses)) ended \(Self.ms(ended)) after its last close; today's pause \(Self.ms(rule))\(by == .hold ? " (held)" : by == .smart ? " (waited)" : ""), deciding \(Self.ms(would)) (\(policy.why.rawValue)\(ends.end.late ? ", answer late" : "")): "
            if ends.end.late {
                smartTotals.late += 1
            }
            if difference >= 0.0005 {
                line += "would have saved \(Self.ms(difference))"
                smartTotals.saved += difference
            } else if difference <= -0.0005 {
                line += "would have kept the user waiting \(Self.ms(-difference)) longer"
                smartTotals.cost += -difference
            } else {
                line += "the same"
            }
            mark(String(format: "smart turn ended=%.3f rule=%.3f would=%.3f why=%@ late=%@ cutoffs=%d held=%@ by=%@", ended, rule, would,
                        Self.word(policy.why), ends.end.late ? "yes" : "no", turnCutOffs,
                        judged.heldTo != nil && Self.smartTurnHolds ? "yes" : "no", by.rawValue), at: judged.close)
        } else {
            if let judged = judging { logPause(judged, "turn ended") }
            line = "smart-turn: turn of \(Self.pauses(turnPauses)) ended with no pause of its own judged (words under the gate's threshold): the word rule's"
        }
        smartTotals.turns += 1
        line += "; would-be cut-offs \(turnCutOffs)"
        VoiceAudio.log.notice("\(line, privacy: .public)")
    }

    /// Smart Turn's view of the turn is over: handed on, dropped as echo,
    /// or a sound with no words. `soundStart` is where the next turn's
    /// sound began, if the gate is open on it.
    private func forgetJudging(soundStart: Double?) {
        judging = nil
        turnPauses = 0
        turnCutOffs = 0
        turnSoundStart = soundStart
    }

    /// The call's line, at its end: turns, pauses judged, would-be
    /// cut-offs, answers that came too late to change a turn's end, the
    /// time deciding would have saved and cost, and how long a judgement
    /// took (the median).
    private func logSmartTotals() {
        guard detector != nil, smartTotals.turns > 0 || smartTotals.judged > 0 else { return }
        let took = smartTotals.took.sorted()
        let median = took.isEmpty ? "-" : Self.ms(took.count % 2 == 1 ? took[took.count / 2]
                                                  : (took[took.count / 2 - 1] + took[took.count / 2]) / 2)
        let totals = smartTotals
        VoiceAudio.log.notice("smart-turn: the call, \(totals.turns, privacy: .public) turns, \(totals.judged, privacy: .public) pauses judged, would have cut off \(totals.cutOffs, privacy: .public) (perhaps \(totals.maybeCutOffs, privacy: .public) more), \(totals.late, privacy: .public) turns' answers late, would have saved \(Self.ms(totals.saved), privacy: .public) and kept the user waiting \(Self.ms(totals.cost), privacy: .public) longer, a judgement took \(median, privacy: .public) (median)")
        smartTotals = SmartTotals()
    }

    /// One line per recognition result while the voice is audible or for
    /// 3 s after, to measure the echo rule in a real call
    /// (`VoiceText.echoVerdict`): whether a result after a silence starts
    /// at the new speech. Numbers and fixed words only, never the words.
    /// Can go once the rule is settled.
    private func logEchoResult(_ result: VoiceRecognised, words: Int, turnStart: Double?) {
        guard voiceAudible || voiceQuietSince.map({ Date().timeIntervalSince($0) < 3 }) == true else { return }
        func at(_ seconds: Double?) -> String { seconds.map { String(format: "%.3f", $0) } ?? "-" }
        let line = [
            "final=\(result.isFinal ? 1 : 0)",
            "start=\(at(result.start))",
            "end=\(at(result.end))",
            "fed=\(at(fedSeconds))",
            "words=\(words)",
            "gate=\(talking ? "open" : "shut")",
            "voice=\(voiceAudible ? "on" : "off")",
            "quietAt=\(at(voiceQuietAudio))",
            "run=\(at(lastRunStart))",
            "opening=\(at(openingStart))",
            "duckRun=\(at(duckRunStart))",
            "turnStart=\(at(turnStart))",
            "rule=\(lastVerdict?.rawValue ?? "none")",
        ].joined(separator: " ")
        VoiceAudio.log.notice("echo-result: \(line, privacy: .public)")
    }

    // MARK: Audio thread

    /// A flag set on main and read on the audio thread.
    final class LockedFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var stored = false
        var value: Bool {
            get { lock.withLock { stored } }
            set { lock.withLock { stored = newValue } }
        }
    }

    /// Converts the microphone's buffers to what the analyzer wants and hands
    /// them on, and to the recording when there is one and to Smart Turn's
    /// ring when the call has it, exactly as the analyzer has them. Only
    /// ever used on the audio thread.
    private final class Feeder: @unchecked Sendable {
        private let target: AVAudioFormat
        /// The recogniser's way in (`VoiceRecogniserInput`), under a lock
        /// so the main thread can hand over another mid-call.
        private let sink: OSAllocatedUnfairLock<VoiceRecogniserInput?>
        private let fed: OSAllocatedUnfairLock<Fed>
        private let recording: OSAllocatedUnfairLock<VoiceRecorder?>
        private let detector: OSAllocatedUnfairLock<VoiceTurnDetector?>
        private var converter: AVAudioConverter?
        /// The buffers fed in the last `VoiceText.leadIn` and a little, by
        /// where each began, for a recogniser that takes over (`hand`).
        /// Read and changed only under `sink`'s lock, which is what makes
        /// the hand-over exact: a buffer is in here before any recogniser
        /// is given it. The buffers are the ones fed, kept a second longer;
        /// nothing is made for them.
        private var recent: [(buffer: AVAudioPCMBuffer, start: Double)] = []
        static let recentLimit = 256

        init(target: AVAudioFormat, sink: OSAllocatedUnfairLock<VoiceRecogniserInput?>, fed: OSAllocatedUnfairLock<Fed>,
             recording: OSAllocatedUnfairLock<VoiceRecorder?>, detector: OSAllocatedUnfairLock<VoiceTurnDetector?>) {
            self.target = target
            self.sink = sink
            self.fed = fed
            self.recording = recording
            self.detector = detector
            recent.reserveCapacity(Self.recentLimit)
        }

        /// Main: `next` hears from the next buffer on, given first the
        /// buffers fed since `leadFrom`, under the lock the audio thread
        /// takes to read the input, so none is missed or given twice.
        func hand(to next: VoiceRecogniserInput?, leadFrom: Double) {
            sink.withLockUnchecked { input in
                if let next {
                    for item in recent where item.start >= leadFrom - 1e-6 { next.take(item.buffer, fedStart: item.start) }
                }
                input = next
            }
        }

        /// Audio thread: `buffer`, which begins at `start` in the fed audio,
        /// to the recogniser, and kept a while for the next (`recent`).
        private func send(_ buffer: AVAudioPCMBuffer, start: Double) {
            let input = sink.withLockUnchecked { input -> VoiceRecogniserInput? in
                if recent.count >= Self.recentLimit { recent.removeFirst() }
                recent.append((buffer, start))
                while let first = recent.first, start - first.start > VoiceText.leadIn + 0.5 { recent.removeFirst() }
                return input
            }
            input?.take(buffer, fedStart: start)
        }

        /// Smart Turn's ring takes what the analyzer took: a copy under its
        /// own lock, no allocation. Appended inside this lock, so the main
        /// thread letting the detector go (`stop`) waits for the copy, and
        /// its last reference is never dropped here.
        private func judge(_ buffer: AVAudioPCMBuffer) {
            detector.withLockUnchecked { $0?.append(buffer) }
        }

        private func yield(_ buffer: AVAudioPCMBuffer) {
            // Where this buffer begins in the fed audio, before it is
            // counted: a recogniser's first buffer sets its base there.
            send(buffer, start: fed.withLock { $0.seconds })
            let seconds = Double(buffer.frameLength) / target.sampleRate
            let now = DispatchTime.now().uptimeNanoseconds
            let start = fed.withLock { fed -> Double in
                let start = fed.seconds
                fed.seconds += seconds
                fed.at = now
                return start
            }
            // Where this buffer begins in the fed audio: the recording's
            // events are timed against it.
            recording.withLock { $0 }?.take(buffer, fedStart: start)
            judge(buffer)
        }

        /// Silence for the time no audio came (a change of device, `cut`),
        /// fed before `buffer`, the first after it: from when the last
        /// buffer was fed to when this one began, as the clock says, up to
        /// `maxGap`, in buffers of `gapPiece`. Words then are lost either
        /// way; this keeps the fed audio's time with the clock, so
        /// `audioNow` never steps back (it runs up to 0.25 s past what was
        /// fed) and a recording's file stays one stretch of time. The
        /// converter starts afresh: the device's format may have changed,
        /// and the old one's filter holds the old device's last samples.
        func bridgeGap(before buffer: AVAudioPCMBuffer) {
            converter = nil
            let last = fed.withLock { $0.at }
            guard last > 0 else { return }
            let since = Double(DispatchTime.now().uptimeNanoseconds &- last) / 1e9
            let gap = min(Self.maxGap, since - Double(buffer.frameLength) / buffer.format.sampleRate)
            let total = AVAudioFrameCount(max(0, gap) * target.sampleRate)
            guard total > 0 else { return }
            // The fed time moves once, by the whole gap: moved a piece at a
            // time, `audioNow` read between two pieces would step back from
            // the 0.25 s past what was fed it reads in the gap.
            let now = DispatchTime.now().uptimeNanoseconds
            let start = fed.withLock { fed -> Double in
                let start = fed.seconds
                fed.seconds += Double(total) / target.sampleRate
                fed.at = now
                return start
            }
            let piece = AVAudioFrameCount(Self.gapPiece * target.sampleRate)
            var done: AVAudioFrameCount = 0
            while done < total {
                let n = min(total - done, piece)
                guard let silence = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: n) else { return }
                silence.frameLength = n
                for channel in UnsafeMutableAudioBufferListPointer(silence.mutableAudioBufferList) {
                    if let data = channel.mData { memset(data, 0, Int(channel.mDataByteSize)) }
                }
                send(silence, start: start + Double(done) / target.sampleRate)
                recording.withLock { $0 }?.take(silence, fedStart: start + Double(done) / target.sampleRate)
                // The ring too, so its samples keep counting with the fed audio.
                judge(silence)
                done += n
            }
        }
        static let maxGap: Double = 10
        static let gapPiece: Double = 0.1

        func feed(_ buffer: AVAudioPCMBuffer) {
            if buffer.format == target {
                yield(buffer)
                return
            }
            if converter == nil || converter?.inputFormat != buffer.format {
                converter = AVAudioConverter(from: buffer.format, to: target)
            }
            guard let converter else { return }
            let ratio = target.sampleRate / buffer.format.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 512
            guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            var given = false
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                if given {
                    status.pointee = .noDataNow
                    return nil
                }
                given = true
                status.pointee = .haveData
                return buffer
            }
            if error == nil, output.frameLength > 0 {
                yield(output)
            }
        }
    }
}

/// A failure of the call that is said to the user as it is.
struct VoiceCallError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}
