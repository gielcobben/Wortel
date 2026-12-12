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
/// (`onTurn`). Results that arrive late for audio already handed on belong to
/// the turn that's gone, and are dropped (`consumedBefore`, `handedOn`).
///
/// Phase 1 ends a turn on a pause alone. A model that hears whether a
/// sentence is finished (Smart Turn) comes next; this is the simplest thing
/// that works.
@available(macOS 26.0, *)
@MainActor
final class VoiceListener {
    /// Loudness, in dBFS after voice processing, that counts as talking.
    /// Higher while the voice is speaking, so what the echo cancellation
    /// leaves of it isn't taken for the user.
    nonisolated static let talkingLevel: Float = -42
    nonisolated static let talkingLevelOverVoice: Float = -32
    /// How many loud buffers in a row (about 21 ms each) start talking, and
    /// how many quiet ones end it. How long the quiet really lasted is
    /// measured from the buffers (`TurnTiming.quietBeforeGate`).
    nonisolated private static let buffersToStart = 4
    nonisolated private static let buffersToStop = 12

    /// Someone started talking (by loudness), or stopped.
    var onTalkingChanged: ((Bool) -> Void)?
    /// The turn so far, as words come in: final words and the current guess.
    var onWords: ((String) -> Void)?
    /// A whole turn, once it has ended, and when it ended (`TurnEnd`), for
    /// the reply's timing line.
    var onTurn: ((String, TurnEnd) -> Void)?

    /// Where a turn ended in time: the gate closing (nil when the turn ended
    /// on words alone, from a voice too quiet for the gate), how much quiet
    /// that took, and the moment the pause ran out and it was handed on.
    struct TurnEnd {
        let gateClosedAt: Date?
        let quietBeforeGate: TimeInterval?
        let endedAt: Date
    }

    /// Set while the voice is speaking: raises the loudness that counts as
    /// talking. Read on the audio thread, so a plain flag behind a lock.
    let voiceIsSpeaking = LockedFlag()

    private var transcriber: SpeechTranscriber?
    private var analyzer: SpeechAnalyzer?
    private var inputs: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private let gate = Gate()
    nonisolated(unsafe) private var feeder: Feeder?

    private var finalText = ""
    private var volatileText = ""
    /// A result that starts before this belongs to a turn already handed
    /// on, and is late.
    private var consumedBefore = CMTime.zero
    /// The stretch of audio speech recognition was still working on when a
    /// turn was handed on, and how many of its words went with that turn.
    /// Until that stretch is final, every result is of it: its first words
    /// are left out and the rest are the new turn's.
    ///
    /// Measured 2026-12-11: a guess (volatile result) carries one time, where
    /// its stretch began, not one per word, and the next stretch's guesses
    /// begin where the last one's final result ends. The boundary used to be
    /// the furthest end of any guess, which runs on into the silence after,
    /// past where the next stretch begins: the user's next words were taken
    /// for the last turn's and dropped until their stretch was final, 1 to
    /// 14 s at the start of a turn.
    private var handedOn: (start: CMTime, words: [String])?
    /// Where the stretch in progress began, from its latest guess; nil once
    /// it is final.
    private var openStretch: CMTime?
    private var lastFinalEnd = CMTime.zero
    /// Whether the voice is playing: its echo can be anywhere in the reply
    /// then, and only its last words once it is quiet (`VoiceText.isTailEcho`).
    private(set) var voiceAudible = false
    private var talking = false
    private var endTimer: DispatchWorkItem?

    /// Seconds of audio handed to the analyzer so far, against which each
    /// result's place in the audio says how far behind recognition runs.
    /// Written on the audio thread.
    nonisolated let fedSeconds = OSAllocatedUnfairLock<Double>(initialState: 0)
    /// Where the time goes in the current turn, logged when it ends
    /// (`TurnTiming`, the `voice-call` log category).
    private var timing = TurnTiming()

    /// The voice started or stopped playing (first sound, finished, paused
    /// by someone talking over it, resumed): raises the gate while it plays.
    func setVoiceAudible(_ audible: Bool) {
        voiceIsSpeaking.value = audible
        if audible {
            voiceQuietSince = nil
            voiceQuietAudio = nil
            gateOpenedSinceVoice = false
            openingStart = nil
        } else if voiceAudible {
            // Went quiet now. A gate already open (the voice's own tail, or
            // someone talking over it) doesn't count as opening since.
            voiceQuietSince = Date()
            voiceQuietAudio = fedSeconds.withLock { $0 }
            gateOpenedSinceVoice = false
            openingStart = nil
        }
        voiceAudible = audible
    }

    /// When the voice last went quiet, while it is; nil while it plays. And
    /// where that was in the fed audio, for the `echo-result` lines.
    private var voiceQuietSince: Date?
    private var voiceQuietAudio: Double?
    /// The gate has opened since the voice went quiet, later than its tail
    /// could have opened it (`VoiceText.gateOpeningIsUsers`): the user.
    private(set) var gateOpenedSinceVoice = false
    /// Where in the fed audio the loud run of that first opening began (the
    /// gate needs `buffersToStart` loud buffers, so the speech began before
    /// it said open), and the margin for it: `openingMarginBuffers` of that
    /// run's buffers.
    private var openingStart: Double?
    private var openingMargin: Double = 0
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

    /// Whether `heard` is the voice's own words heard back: anywhere in what
    /// it said while it plays; once it is quiet, its last words, unless the
    /// words began after the user opened the gate (`VoiceText.echoVerdict`).
    func isEcho(_ heard: String, of said: String) -> Bool {
        let verdict = VoiceText.echoVerdict(heard, of: said, voiceAudible: voiceAudible, gateOpenedSince: gateOpenedSinceVoice,
                                            wordsStart: turnStart, openingStart: openingStart, margin: openingMargin)
        lastVerdict = verdict
        return verdict == .droppedAny || verdict == .droppedTail
    }

    /// Whether the loudness gate says someone is talking now.
    var isTalking: Bool { talking }

    /// The words of the turn so far.
    var currentTurn: String {
        [finalText, volatileText].filter { !$0.isEmpty }.joined(separator: " ")
    }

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
        self.feeder = Feeder(target: format, inputs: continuation, fed: fedSeconds)
        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    self?.received(result)
                }
            } catch {}
        }
        return supported
    }

    /// The microphone's buffers, with their loudness. Audio thread.
    nonisolated func hear(_ buffer: AVAudioPCMBuffer, level: Float) {
        feeder?.feed(buffer)
        let threshold = voiceIsSpeaking.value ? Self.talkingLevelOverVoice : Self.talkingLevel
        let seconds = Double(buffer.frameLength) / buffer.format.sampleRate
        if let change = gate.step(loud: level > threshold, seconds: seconds,
                                  toStart: Self.buffersToStart, toStop: Self.buffersToStop) {
            // Where the run that changed it began in the fed audio: this
            // buffer was fed just now, so the run started its length back.
            let runStart = fedSeconds.withLock { $0 } - change.run
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.talkingChanged(change.talking, run: change.run, runStart: runStart) }
            }
        }
    }

    func stop() {
        endTimer?.cancel()
        inputs?.finish()
        resultsTask?.cancel()
        let analyzer = self.analyzer
        Task { await analyzer?.cancelAndFinishNow() }
        self.analyzer = nil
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
        /// The quiet the gate waited through before it closed: the user
        /// stopped this long before `stoppedAt`. The buffers' own length,
        /// so it follows the device's rate and `buffersToStop`.
        var quietBeforeGate: TimeInterval?
        /// Where in the fed audio the gate closed (`fedSeconds`): words
        /// whose audio begins after it aren't of that close.
        var stoppedAtAudio: Double?
        var lags: [TimeInterval] = []
        var lateDropped = 0
        /// Results that ran on from the last turn, kept from its end.
        var trimmed = 0
        var echoDrops = 0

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
            return parts.joined(separator: "; ")
        }
    }

    /// Forget the words heard so far: they
    /// were the voice's own, heard back (`VoiceText.isEcho`).
    func discardHeard() {
        timing.echoDrops += 1
        VoiceAudio.log.notice("timing: \(VoiceText.words(self.currentTurn).count, privacy: .public) words dropped as echo \(self.timing.sinceGate(), privacy: .public) after the gate opened")
        // The user's own words, if any, are timed from here.
        timing.restart(talking: talking)
        endTimer?.cancel()
        markConsumed()
        finalText = ""
        volatileText = ""
        turnStart = nil
    }

    /// Everything heard so far belongs to a turn that is gone (handed on, or
    /// the voice's own words heard back).
    private func markConsumed() {
        if let open = openStretch, !volatileText.isEmpty {
            // Its stretch isn't final yet: the next results are still of it.
            let before = handedOn.flatMap { $0.start == open ? $0.words : nil } ?? []
            handedOn = (open, before + VoiceText.handedWords(volatileText))
            consumedBefore = open
        } else {
            handedOn = nil
            consumedBefore = lastFinalEnd
        }
    }

    // MARK: Turns

    /// `run` is how long the loud or quiet run that changed the gate lasted,
    /// by the length of its buffers, and `runStart` where it began in the
    /// fed audio.
    private func talkingChanged(_ nowTalking: Bool, run: TimeInterval, runStart: Double) {
        talking = nowTalking
        if nowTalking { lastRunStart = runStart }
        if nowTalking, !voiceAudible, let quiet = voiceQuietSince,
           VoiceText.gateOpeningIsUsers(afterVoiceStopped: Date().timeIntervalSince(quiet)) {
            if !gateOpenedSinceVoice {
                openingStart = runStart
                openingMargin = VoiceText.openingMarginBuffers * run / Double(Self.buffersToStart)
            }
            gateOpenedSinceVoice = true
        }
        if nowTalking {
            if timing.gateAt == nil { timing.gateAt = Date() }
            timing.stoppedAt = nil
            timing.quietBeforeGate = nil
        } else {
            timing.stoppedAt = Date()
            timing.quietBeforeGate = run
            timing.stoppedAtAudio = fedSeconds.withLock { $0 }
        }
        onTalkingChanged?(nowTalking)
        if nowTalking {
            endTimer?.cancel()
        } else {
            scheduleEndOfTurn()
        }
    }

    private func received(_ result: SpeechTranscriber.Result) {
        let full = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        let text: String
        if let handed = handedOn {
            // Still the stretch a turn was handed on from: only the words
            // after those it took.
            text = VoiceText.dropping(handed: handed.words, from: full)
            timing.trimmed += 1
            if result.isFinal {
                handedOn = nil
                consumedBefore = result.range.end
            }
        } else if CMTimeCompare(result.range.start, consumedBefore) < 0 {
            // Late words for audio already handed on in a turn.
            timing.lateDropped += 1
            return
        } else {
            text = full
        }
        // How far behind the audio this result is: what was fed by now,
        // less where in the audio its last word ends.
        let lag = fedSeconds.withLock { $0 } - result.range.end.seconds
        if !text.isEmpty, timing.firstWordsAt == nil, !talking, let closed = timing.stoppedAtAudio,
           result.range.start.seconds >= closed {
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
        if result.isFinal {
            openStretch = nil
            if CMTimeCompare(result.range.end, lastFinalEnd) > 0 { lastFinalEnd = result.range.end }
        } else {
            openStretch = result.range.start
        }
        if result.isFinal {
            if !text.isEmpty { finalText = [finalText, text].filter { !$0.isEmpty }.joined(separator: " ") }
            volatileText = ""
        } else {
            volatileText = text
        }
        if !text.isEmpty { turnStart = min(turnStart ?? .infinity, result.range.start.seconds) }
        lastVerdict = nil
        // As the echo test sees it: a drop clears it.
        let wordsStart = turnStart
        onWords?(currentTurn)
        logEchoResult(result, words: VoiceText.words(text).count, turnStart: wordsStart)
        // Words that come after the pause, from a quiet voice the gate missed.
        if !talking { scheduleEndOfTurn() }
    }

    private func scheduleEndOfTurn() {
        endTimer?.cancel()
        guard !currentTurn.isEmpty else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.endTurn() }
        }
        endTimer = work
        // Counted from when the gate says talking stopped, which is itself
        // about a quarter second of quiet (`buffersToStop`).
        DispatchQueue.main.asyncAfter(deadline: .now() + VoiceText.pauseToEndTurn(after: currentTurn) * VoiceSettings.pause.scale, execute: work)
    }

    private func endTurn() {
        guard !talking else { return }
        let turn = currentTurn
        guard !turn.isEmpty else { return }
        VoiceAudio.log.notice("timing: turn \(self.timing.summary(), privacy: .public)")
        let end = TurnEnd(gateClosedAt: timing.stoppedAt, quietBeforeGate: timing.quietBeforeGate, endedAt: Date())
        timing = TurnTiming()
        markConsumed()
        finalText = ""
        volatileText = ""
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
            "fed=\(at(fedSeconds.withLock { $0 }))",
            "words=\(words)",
            "gate=\(talking ? "open" : "shut")",
            "voice=\(voiceAudible ? "on" : "off")",
            "quietAt=\(at(voiceQuietAudio))",
            "run=\(at(lastRunStart))",
            "opening=\(at(openingStart))",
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

    /// Loud or quiet, with a few buffers' patience either way. Only ever
    /// stepped on the audio thread.
    private final class Gate: @unchecked Sendable {
        private var talking = false
        private var run = 0
        /// How long the buffers of the run so far last, in seconds.
        private var runSeconds: TimeInterval = 0

        /// The new state when it changes, with how long the run that changed
        /// it lasted (the quiet before a stop, the sound before a start);
        /// else nil.
        func step(loud: Bool, seconds: TimeInterval, toStart: Int, toStop: Int) -> (talking: Bool, run: TimeInterval)? {
            if loud == talking {
                run = 0
                runSeconds = 0
                return nil
            }
            run += 1
            runSeconds += seconds
            guard run >= (talking ? toStop : toStart) else { return nil }
            talking.toggle()
            let lasted = runSeconds
            run = 0
            runSeconds = 0
            return (talking, lasted)
        }
    }

    /// Converts the microphone's buffers to what the analyzer wants and hands
    /// them on. Only ever used on the audio thread.
    private final class Feeder: @unchecked Sendable {
        private let target: AVAudioFormat
        private let inputs: AsyncStream<AnalyzerInput>.Continuation
        private let fed: OSAllocatedUnfairLock<Double>
        private var converter: AVAudioConverter?

        init(target: AVAudioFormat, inputs: AsyncStream<AnalyzerInput>.Continuation, fed: OSAllocatedUnfairLock<Double>) {
            self.target = target
            self.inputs = inputs
            self.fed = fed
        }

        private func yield(_ buffer: AVAudioPCMBuffer) {
            inputs.yield(AnalyzerInput(buffer: buffer))
            let seconds = Double(buffer.frameLength) / target.sampleRate
            fed.withLock { $0 += seconds }
        }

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
