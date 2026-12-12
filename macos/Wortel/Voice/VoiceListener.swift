#if DEBUG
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
/// Phase 1 ends a turn on a pause alone. A model that hears whether a
/// sentence is finished (Smart Turn) comes next; this is the simplest thing
/// that works.
@available(macOS 26.0, *)
@MainActor
final class VoiceListener {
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
    }

    /// Set while the voice is speaking: raises the loudness that counts as
    /// talking. Read on the audio thread, so a plain flag behind a lock.
    let voiceIsSpeaking = LockedFlag()

    private var transcriber: SpeechTranscriber?
    private var analyzer: SpeechAnalyzer?
    private var inputs: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    /// Only ever stepped on the audio thread.
    nonisolated(unsafe) private var gate = VoiceText.Gate()
    nonisolated(unsafe) private var feeder: Feeder?
    /// The analyzer's sample rate, for the times `finalize` is given.
    private var analyzerRate: Double = 16_000
    /// The analyzer's format and language, for a recording (`startRecording`).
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
    private var catchUps = 0
    private var catchUpLimit: DispatchWorkItem?
    /// The short wait after `finalize` returned (`VoiceText.finalizeGrace`).
    private var catchUpGrace: DispatchWorkItem?
    /// Where in the fed audio the last sound before the gate's close ended
    /// (its quiet run's start), and where the latest final with words of
    /// this turn ends: the turn looks whole once a final runs to that sound
    /// (`considerWhole`). And the look again `wordsLookWhole` asked for.
    private var lastSoundAudio: Double?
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
    /// What the echo rule last decided, for the `echo-result` line of the
    /// result that asked it.
    private var lastVerdict: VoiceText.EchoVerdict?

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
    /// words began after the user opened the gate; ducked (`duckedSince`,
    /// what it said since the duck, nil when not ducked), a run of what it
    /// said since, for words that began with the sound that ducked it
    /// (`VoiceText.echoVerdict`).
    func isEcho(_ heard: String, of said: String, duckedSince: String? = nil) -> Bool {
        let ducked = duckedSince.flatMap { since in duckRunStart.map { (since: since, runStart: $0) } }
        let verdict = VoiceText.echoVerdict(heard, of: said, voiceAudible: voiceAudible, gateOpenedSince: gateOpenedSinceVoice,
                                            wordsStart: turnStart, openingStart: openingStart, margin: VoiceText.openingMargin,
                                            ducked: ducked)
        lastVerdict = verdict
        return verdict == .droppedAny || verdict == .droppedTail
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

    /// Prepares transcription for `locale`, downloading its model if it isn't
    /// on this Mac yet. Returns the locale used.
    func prepare(locale: Locale, hints: [String]) async throws -> Locale {
        let began = Date()
        var downloaded: TimeInterval?
        defer {
            let total = Date().timeIntervalSince(began)
            VoiceAudio.log.notice("timing: speech recognition ready in \(Self.ms(total), privacy: .public) (model download \(downloaded.map(Self.ms) ?? "not needed", privacy: .public))")
        }
        let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale)
            ?? Locale(identifier: "en-US")
        let transcriber = SpeechTranscriber(locale: supported, transcriptionOptions: [],
                                            reportingOptions: [.volatileResults, .fastResults],
                                            attributeOptions: [])
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            let start = Date()
            try await request.downloadAndInstall()
            downloaded = Date().timeIntervalSince(start)
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw VoiceCallError("Speech recognition has no audio format for \(supported.identifier).")
        }
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        let context = AnalysisContext()
        context.contextualStrings[.general] = hints
        let analyzer = SpeechAnalyzer(inputSequence: stream, modules: [transcriber], analysisContext: context)
        self.transcriber = transcriber
        self.analyzer = analyzer
        self.inputs = continuation
        self.feeder = Feeder(target: format, inputs: continuation, fed: fedAudio, recording: recording)
        self.analyzerRate = format.sampleRate
        self.analyzerFormat = format
        self.language = supported.identifier
        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    self?.received(result)
                }
            } catch {}
        }
        return supported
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
            feeder?.bridgeGap(before: buffer)
        }
        feeder?.feed(buffer)
        guard !levels.isEmpty else { return }
        let overVoice = voiceIsSpeaking.value
        let window = Double(buffer.frameLength) / buffer.format.sampleRate / Double(levels.count)
        // This buffer was fed just now: the fed audio ends where it ends.
        let fed = fedSeconds
        for index in levels.indices {
            guard let change = gate.step(level: levels[index], seconds: window, overVoice: overVoice) else { continue }
            // The rest of the buffer after the window that changed it: the
            // gate hears of the change only now, that much later.
            let after = Double(levels.count - 1 - index) * window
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
    func cut() {
        mark("device change")
        afterCut.value = true
        guard talking else { return }
        VoiceAudio.log.notice("audio: the gate was open at the change, closed there")
        // Not a sound without words: its words were cut off. Closed where
        // the last audio fed ends, so the turn's wait for recognition asks
        // for nothing past what was fed (`catchUp`).
        opening = nil
        talkingChanged(false, run: 0, heardAfter: 0, at: fedSeconds, loudest: -160, overVoice: voiceIsSpeaking.value)
    }

    /// The new engine is up and its microphone heard.
    func carriedOn() {
        mark("device ready")
    }

    func stop() {
        stopRecording()
        endTimer?.cancel()
        wholeCheck?.cancel()
        stopCatchingUp()
        inputs?.finish()
        resultsTask?.cancel()
        let analyzer = self.analyzer
        Task { await analyzer?.cancelAndFinishNow() }
        self.analyzer = nil
    }

    // MARK: Recording (Debug's Record This Call)

    var isRecording: Bool { recorder != nil }

    /// Starts recording what the analyzer is fed, from the next buffer on
    /// (`VoiceRecorder`). Only once recognition is running.
    func startRecording() throws {
        guard recorder == nil else { return }
        guard let format = analyzerFormat, feeder != nil, analyzer != nil else {
            throw VoiceCallError("Speech recognition isn't running.")
        }
        let setup = String(format: "rate=%d pause=%@ scale=%.2f language=%@", Int(format.sampleRate),
                           VoiceSettings.pause.rawValue, VoiceSettings.pause.scale, language)
        let recorder = try VoiceRecorder(folder: VoiceRecorder.folder, format: format, startFed: fedSeconds, setup: setup)
        self.recorder = recorder
        recording.withLock { $0 = recorder }
        onRecordingChanged?(true)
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
                parts.append("words to card \(VoiceListener.ms(shown.timeIntervalSince(words)))")
            }
            if !lags.isEmpty {
                let average = lags.reduce(0, +) / Double(lags.count)
                parts.append("recognition behind the audio: average \(VoiceListener.ms(average)), worst \(VoiceListener.ms(lags.max() ?? 0)) over \(lags.count) results")
            }
            if let stopped = stoppedAt {
                parts.append("pause to turn end \(VoiceListener.ms(Date().timeIntervalSince(stopped)))")
            }
            parts.append("late results dropped \(lateDropped), trimmed \(trimmed), echo drops \(echoDrops)")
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

    /// Forget the words heard so far: they
    /// were the voice's own, heard back (`VoiceText.isEcho`).
    func discardHeard() {
        timing.echoDrops += 1
        mark("echo dropped words=\(VoiceText.words(currentTurn).count)")
        VoiceAudio.log.notice("timing: \(VoiceText.words(self.currentTurn).count, privacy: .public) words dropped as echo \(self.timing.sinceGate(), privacy: .public) after the gate opened")
        // The user's own words, if any, are timed from here.
        timing.restart(talking: talking)
        endTimer?.cancel()
        stopCatchingUp()
        pauseFrom = nil
        let fed = fedSeconds
        _ = heard.handOn(fed: fed, through: fed, remember: false)
        turnStart = nil
        forgetWhole()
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
        let whole = VoiceText.wordsLookWhole(words, gateShut: !talking, pauseFromClose: pauseFrom != nil,
                                             pauseRestarted: restartedThrough != nil, stretchOpen: heard.open != nil,
                                             lastFinalEnd: lastFinalEnd, lastSound: lastSoundAudio,
                                             fedSinceClose: pauseFrom.map { fedSeconds - $0 } ?? 0)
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
        if nowTalking {
            // The turn goes on: no pause, and no wait for recognition.
            endTimer?.cancel()
            wholeCheck?.cancel()
            stopCatchingUp()
            pauseFrom = nil
            restartedThrough = nil
            opening = (at, overVoice, wordResults)
        } else {
            scheduleEndOfTurn(from: at)
            if let opened = opening { noteOpening(opened, closedAt: at, loudest: loudest) }
            opening = nil
            lastSoundAudio = at - run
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

    private func received(_ result: SpeechTranscriber.Result) {
        let full = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        let start = result.range.start.seconds, end = result.range.end.seconds
        let fed = fedSeconds
        if !full.isEmpty { wordResults += 1 }
        // Nothing of this turn's own yet, but perhaps a guess of the stretch
        // this result ends.
        let nothingBefore = heard.parts.isEmpty
        let text: String
        var late = false
        switch heard.take(isFinal: result.isFinal, from: start, to: end, text: full, lateMayJoin: lateMayJoin) {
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
        }
        if late, let last = lastHandOn {
            let after = Date().timeIntervalSince(last.at)
            timing.lateWords = after
            VoiceAudio.log.notice("timing: late words \(Self.ms(after), privacy: .public) after the hand-on, \(VoiceText.words(text).count, privacy: .public) words, joined to the turn handed on")
        }
        if !text.isEmpty { turnStart = min(turnStart ?? .infinity, start) }
        if result.isFinal, !text.isEmpty { lastFinalEnd = max(lastFinalEnd ?? end, end) }
        lastVerdict = nil
        // As the echo test sees it: a drop clears it.
        let wordsStart = turnStart
        onWords?(currentTurn)
        logEchoResult(result, words: VoiceText.words(text).count, turnStart: wordsStart)
        guard !talking else { return }
        if late, nothingBefore, heard.guess.isEmpty {
            // The last turn's own words, and nothing new: it ended already,
            // so it is handed on again at once, whole.
            stopCatchingUp()
            pauseFrom = nil
            handOn()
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
        let pause = VoiceText.pauseToEndTurn(after: currentTurn) * VoiceSettings.pause.scale
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, pause - Date().timeIntervalSince(started)), execute: work)
    }

    /// The pause has run out. The turn is handed on once recognition has
    /// handed over everything up to where the pause began (`catchUp`).
    private func endTurn() {
        guard !talking, catchingUp == nil else { return }
        if let through = catchUpPoint, through > settledThrough {
            catchUp(through: through)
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
        guard let analyzer else {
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
        if !queued { finalize(through: through, on: analyzer) }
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

    private func finalize(through: Double, on analyzer: SpeechAnalyzer) {
        finalizes += 1
        let id = finalizes
        finalizing = (id, through, Date())
        // A result after this point is of a new stretch (`VoiceText.Heard`).
        heard.finalizing(through: through)
        // Whole frames, rounded down, so never past what was fed.
        let time = CMTime(value: CMTimeValue((through * analyzerRate).rounded(.down)), timescale: CMTimeScale(analyzerRate))
        Task { [weak self] in
            let done: Bool
            do {
                try await analyzer.finalize(through: time)
                done = true
            } catch {
                done = false
            }
            self?.finalized(id: id, through: through, done: done)
        }
    }

    /// `finalize(through:)` returned (or threw: the analysis has ended).
    /// The results it published may not have reached the results loop yet:
    /// they come to the main thread by another way, in no promised order.
    /// So the turn waits `VoiceText.finalizeGrace` more, or until the first
    /// final after it comes (`received`). Always: a stretch with no guess
    /// can still have a final published by it (a lone "Yes."). One that
    /// comes later still joins the turn handed on (`VoiceText.Heard`,
    /// `lateMayJoin`).
    private func finalized(id: Int, through: Double, done: Bool) {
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
            if let analyzer { finalize(through: wait.through, on: analyzer) }
            return
        }
        guard done else {
            caughtUp(id: wait.id, end: .threw)
            return
        }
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
        let turn = currentTurn
        guard !turn.isEmpty else {
            // A sound with no words, even once recognition caught up with
            // it (a cough, a key): nothing to hand on, and its close is done
            // with, so words after it start a pause of their own.
            pauseFrom = nil
            timing.catchUp = nil
            timing.lastWordsAfterClose = nil
            mark("turn end kind=empty words=0")
            return
        }
        mark("turn end kind=\(timing.lateWords != nil ? "late" : "normal") words=\(VoiceText.words(turn).count)")
        VoiceAudio.log.notice("timing: turn \(self.timing.summary(), privacy: .public)")
        // A turn handed on again for its late words (`received`) has no
        // close of its own: it ended where it did the first time.
        let first = timing.lateWords != nil && timing.stoppedAt == nil ? lastHandOn?.end : nil
        var end = TurnEnd(gateClosedAt: first?.gateClosedAt ?? timing.stoppedAt,
                          quietBeforeGate: first?.quietBeforeGate ?? timing.quietBeforeGate, endedAt: Date())
        end.late = timing.lateWords != nil
        let fed = fedSeconds
        // Where its audio ends: as far as its end waited for, or now.
        let through = catchUpPoint ?? fed
        timing = TurnTiming()
        endTimer?.cancel()
        pauseFrom = nil
        restartedThrough = nil
        pauseStartedAt = nil
        forgetWhole()
        _ = heard.handOn(fed: fed, through: through, remember: true)
        // Handed on before the finalize for its end returned (at the limit):
        // its last words may come once it does.
        let out = finalizing.flatMap { $0.through >= through - 1e-6 ? $0.id : nil }
        lastHandOn = (Date(), end, out, nil)
        onTurn?(turn, end)
        // After the turn is handed on, as its echo test still needs where
        // its words began.
        turnStart = nil
    }

    /// One line per recognition result while the voice is audible or for
    /// 3 s after, to measure the echo rule in a real call
    /// (`VoiceText.echoVerdict`): whether a result after a silence starts
    /// at the new speech. Numbers and fixed words only, never the words.
    /// Can go once the rule is settled.
    private func logEchoResult(_ result: SpeechTranscriber.Result, words: Int, turnStart: Double?) {
        guard voiceAudible || voiceQuietSince.map({ Date().timeIntervalSince($0) < 3 }) == true else { return }
        func at(_ seconds: Double?) -> String { seconds.map { String(format: "%.3f", $0) } ?? "-" }
        let line = [
            "final=\(result.isFinal ? 1 : 0)",
            "start=\(at(result.range.start.seconds))",
            "end=\(at(result.range.end.seconds))",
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
    /// them on, and to the recording when there is one, exactly as the
    /// analyzer has them. Only ever used on the audio thread.
    private final class Feeder: @unchecked Sendable {
        private let target: AVAudioFormat
        private let inputs: AsyncStream<AnalyzerInput>.Continuation
        private let fed: OSAllocatedUnfairLock<Fed>
        private let recording: OSAllocatedUnfairLock<VoiceRecorder?>
        private var converter: AVAudioConverter?

        init(target: AVAudioFormat, inputs: AsyncStream<AnalyzerInput>.Continuation, fed: OSAllocatedUnfairLock<Fed>,
             recording: OSAllocatedUnfairLock<VoiceRecorder?>) {
            self.target = target
            self.inputs = inputs
            self.fed = fed
            self.recording = recording
        }

        private func yield(_ buffer: AVAudioPCMBuffer) {
            inputs.yield(AnalyzerInput(buffer: buffer))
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
                inputs.yield(AnalyzerInput(buffer: silence))
                recording.withLock { $0 }?.take(silence, fedStart: start + Double(done) / target.sampleRate)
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
#endif
