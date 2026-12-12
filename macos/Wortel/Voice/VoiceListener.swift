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
/// on belong to the turn that's gone, and are dropped (`consumedBefore`,
/// `handedOn`).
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

    /// Where a turn ended in time: the gate closing (nil when the turn ended
    /// on words alone, from a voice too quiet for the gate), how much quiet
    /// that took until the gate heard it, and the moment the turn was handed
    /// on: the pause ran out and recognition had caught up.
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
    /// Only ever stepped on the audio thread.
    nonisolated(unsafe) private var gate = VoiceText.Gate()
    nonisolated(unsafe) private var feeder: Feeder?
    /// The analyzer's sample rate, for the times `finalize` is given.
    private var analyzerRate: Double = 16_000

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
    /// The furthest any result has reached in the fed audio: a guess runs to
    /// all the audio analysed when it came, a final result to its last
    /// word's end. For the timing line: how far behind recognition was when
    /// a pause ran out.
    private var heardThrough: Double = 0
    /// Whether the voice is playing: its echo can be anywhere in the reply
    /// then, and only its last words once it is quiet (`VoiceText.isTailEcho`).
    private(set) var voiceAudible = false
    private var talking = false
    private var endTimer: DispatchWorkItem?
    /// When the gate last closed, while it is shut.
    private var gateClosedAt: Date?
    /// The pause that ends a turn: where in the fed audio it began, when it
    /// began at the gate's close (nil when words with the gate shut started
    /// it), and when it began. A turn's end waits for recognition to catch
    /// up with `pauseFrom`.
    private var pauseFrom: Double?
    private var pauseStartedAt: Date?
    /// A turn whose pause has run out, waiting for recognition to hand over
    /// everything up to where the pause began (`catchUp(through:)`): its
    /// number, that point, and when the wait began. Nil when none waits.
    private var catchingUp: (id: Int, through: Double, began: Date)?
    private var catchUps = 0
    private var catchUpLimit: DispatchWorkItem?
    /// A `finalize(through:)` asked for and not yet returned. One at a time:
    /// a turn ending while one is out doesn't wait.
    private var finalizing = false
    /// The furthest point in the fed audio a turn's end has finished
    /// waiting for, caught up or given up: a turn ending on the same pause
    /// doesn't wait again.
    private var settledThrough: Double = -1

    /// Seconds of audio handed to the analyzer so far, against which each
    /// result's place in the audio says how far behind recognition runs.
    /// Written on the audio thread.
    nonisolated let fedSeconds = OSAllocatedUnfairLock<Double>(initialState: 0)
    /// Where the time goes in the current turn, logged when it ends
    /// (`TurnTiming`, the `voice-call` log category).
    private var timing = TurnTiming()

    /// The voice started or stopped making sound (`VoiceSpeaker.isAudible`:
    /// its first sound, a gap in a reply, paused by someone talking over
    /// it, resumed, finished): raises the gate while it plays.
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

    /// Whether `heard` is the voice's own words heard back: anywhere in what
    /// it said while it plays; once it is quiet, its last words, unless the
    /// words began after the user opened the gate (`VoiceText.echoVerdict`).
    func isEcho(_ heard: String, of said: String) -> Bool {
        let verdict = VoiceText.echoVerdict(heard, of: said, voiceAudible: voiceAudible, gateOpenedSince: gateOpenedSinceVoice,
                                            wordsStart: turnStart, openingStart: openingStart, margin: VoiceText.openingMargin)
        lastVerdict = verdict
        return verdict == .droppedAny || verdict == .droppedTail
    }

    /// Whether the loudness gate says someone is talking now.
    var isTalking: Bool { talking }

    /// Whether words for the sound just heard may still be on their way:
    /// the gate is open, or closed less than `VoiceText.recognitionLag` ago.
    var wordsMayStillCome: Bool {
        talking || gateClosedAt.map { Date().timeIntervalSince($0) < VoiceText.recognitionLag } ?? false
    }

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
        self.analyzerRate = format.sampleRate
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
        feeder?.feed(buffer)
        guard !levels.isEmpty else { return }
        let overVoice = voiceIsSpeaking.value
        let window = Double(buffer.frameLength) / buffer.format.sampleRate / Double(levels.count)
        // This buffer was fed just now: the fed audio ends where it ends.
        let fed = fedSeconds.withLock { $0 }
        for index in levels.indices {
            guard let change = gate.step(level: levels[index], seconds: window, overVoice: overVoice) else { continue }
            // The rest of the buffer after the window that changed it: the
            // gate hears of the change only now, that much later.
            let after = Double(levels.count - 1 - index) * window
            let at = fed - after
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated {
                    self?.talkingChanged(change.talking, run: change.run, heardAfter: change.run + after, at: at)
                }
            }
        }
    }

    func stop() {
        endTimer?.cancel()
        stopCatchingUp()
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
        /// When the pause ran out: how far recognition's furthest result was
        /// behind where the pause began, how long the turn's end then waited
        /// for it to catch up, and whether it gave up at
        /// `VoiceText.recognitionLag` (or didn't wait, a `finalize` still
        /// being out).
        var behind: TimeInterval?
        var waited: TimeInterval?
        var gaveUp = false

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
            parts.append("catch-up behind \(behind.map(VoiceListener.ms) ?? "-"), waited \(waited.map(VoiceListener.ms) ?? "-"), gave up \(gaveUp ? 1 : 0)")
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
        stopCatchingUp()
        pauseFrom = nil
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
    /// `heardAfter` how long before now it began (the run and the rest of
    /// the buffer it changed in), and `at` where the change was in the fed
    /// audio.
    private func talkingChanged(_ nowTalking: Bool, run: TimeInterval, heardAfter: TimeInterval, at: Double) {
        talking = nowTalking
        gateClosedAt = nowTalking ? nil : Date()
        let runStart = at - run
        if nowTalking { lastRunStart = runStart }
        if nowTalking, !voiceAudible, let quiet = voiceQuietSince,
           VoiceText.gateOpeningIsUsers(afterVoiceStopped: Date().timeIntervalSince(quiet)) {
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
        }
        onTalkingChanged?(nowTalking)
        if nowTalking {
            // The turn goes on: no pause, and no wait for recognition.
            endTimer?.cancel()
            stopCatchingUp()
            pauseFrom = nil
        } else {
            scheduleEndOfTurn(from: at)
        }
    }

    private func received(_ result: SpeechTranscriber.Result) {
        let full = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
        if !result.isFinal, let open = openStretch, CMTimeCompare(result.range.start, open) != 0 {
            stretchEndedWithoutFinal(next: result.range.start)
        }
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
        heardThrough = max(heardThrough, result.range.end.seconds)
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
        guard !talking else { return }
        if let from = pauseFrom, from > settledThrough, result.range.start.seconds < from {
            // The gate closed and recognition hasn't caught up with it:
            // words for audio before the close, come late. They don't start
            // the pause again: it runs from the close, as long as the words
            // as they are now ask for (a late "and" makes it longer). While
            // the turn's end waits for recognition, they are what it waits
            // for (`caughtUp`).
            if catchingUp == nil { timeEndOfTurn() }
        } else {
            // Words of audio after the close (a new stretch, or anything
            // once recognition has caught up with the close), or with no
            // close at all: a quiet voice the gate missed. The pause starts
            // again from them, as it always did, and the turn's end doesn't
            // wait for recognition.
            stopCatchingUp()
            scheduleEndOfTurn(from: nil)
        }
    }

    /// A guess of a new stretch came while the last stretch was still open:
    /// the last one was made final without a final result of its own, which
    /// the analyzer may do when finalizing left its guess unchanged ("A
    /// module is not required to provide new, final results for audio
    /// ranges that it finalizes through if the previously-volatile result
    /// was unchanged by finalization", `SpeechModuleResult`'s
    /// `resultsFinalizationTime`). Asking it to finalize at a turn's end
    /// (`catchUp(through:)`) makes that likelier. Its guess is its final
    /// words. Without this they were lost: a stretch open when its turn was
    /// handed on had its words dropped by count from every later result
    /// until a final came (`handedOn`), and within a turn the new guess
    /// replaced the old. In the first call (2026-12-11) every stretch's
    /// final came before the next stretch's guesses, so this never happened
    /// there.
    private func stretchEndedWithoutFinal(next start: CMTime) {
        if handedOn != nil {
            // Its words went with the turn handed on.
            handedOn = nil
            consumedBefore = start
        } else if !volatileText.isEmpty {
            finalText = [finalText, volatileText].filter { !$0.isEmpty }.joined(separator: " ")
            volatileText = ""
        }
        openStretch = nil
        if CMTimeCompare(start, lastFinalEnd) > 0 { lastFinalEnd = start }
    }

    /// The pause starts, now: from the gate's close at `from` in the fed
    /// audio, or (nil) from words that came with the gate shut.
    private func scheduleEndOfTurn(from: Double?) {
        pauseFrom = from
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
        if let from = pauseFrom, from > settledThrough {
            catchUp(through: from)
            return
        }
        handOn()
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
    /// on regardless, as it was before. Only one is asked for at a time.
    private func catchUp(through: Double) {
        timing.behind = max(0, through - heardThrough)
        guard let analyzer, !finalizing else {
            // One is still out, or there is no analyzer: don't wait.
            timing.waited = 0
            timing.gaveUp = true
            settledThrough = through
            handOn()
            return
        }
        catchUps += 1
        let id = catchUps
        catchingUp = (id, through, Date())
        finalizing = true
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
            self?.finalized(id: id, done: done)
        }
        let limit = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.caughtUp(id: id, gaveUp: true) }
        }
        catchUpLimit = limit
        DispatchQueue.main.asyncAfter(deadline: .now() + VoiceText.recognitionLag, execute: limit)
    }

    /// `finalize(through:)` returned (or threw: the analysis has ended).
    /// The results it published are already queued on the main queue,
    /// where the results loop runs, ahead of this: they were handed to the
    /// loop before it returned. That ordering is argued, not documented; a
    /// result that still came after would show as late in the next turn's
    /// timing line.
    private func finalized(id: Int, done: Bool) {
        finalizing = false
        caughtUp(id: id, gaveUp: !done)
    }

    /// The wait `id` is over: recognition caught up, or it gave up at
    /// `VoiceText.recognitionLag`. The pause is timed again against the words
    /// as they are now, from when it started: a late "and" asks for the
    /// longer one.
    private func caughtUp(id: Int, gaveUp: Bool) {
        guard let wait = catchingUp, wait.id == id else { return }
        catchingUp = nil
        catchUpLimit?.cancel()
        settledThrough = max(settledThrough, wait.through)
        timing.waited = Date().timeIntervalSince(wait.began)
        timing.gaveUp = gaveUp
        timeEndOfTurn()
    }

    /// No turn waits for recognition any more: the user went on, or the
    /// words were dropped, or the call ended. A `finalize` asked for still
    /// runs to its end.
    private func stopCatchingUp() {
        catchingUp = nil
        catchUpLimit?.cancel()
    }

    private func handOn() {
        let turn = currentTurn
        guard !turn.isEmpty else {
            // A sound with no words, even once recognition caught up with
            // it (a cough, a key): nothing to hand on, and its close is done
            // with, so words after it start a pause of their own.
            pauseFrom = nil
            timing.behind = nil
            timing.waited = nil
            timing.gaveUp = false
            return
        }
        VoiceAudio.log.notice("timing: turn \(self.timing.summary(), privacy: .public)")
        let end = TurnEnd(gateClosedAt: timing.stoppedAt, quietBeforeGate: timing.quietBeforeGate, endedAt: Date())
        timing = TurnTiming()
        endTimer?.cancel()
        pauseFrom = nil
        pauseStartedAt = nil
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
