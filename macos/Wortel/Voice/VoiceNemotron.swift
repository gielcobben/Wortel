#if DEBUG
import AVFAudio
import FluidAudio
import Foundation
import Observation
import os

/// NVIDIA's Nemotron-Labs-Unified-ASR 0.6B hearing a call, through
/// FluidAudio's `StreamingUnifiedAsrManager` (`VoiceRecogniser`; the
/// third recogniser, `docs/voice-call.md`, "Nemotron").
///
/// It streams: a guess about every 0.2 s, each the whole stretch so far,
/// and it never rewrote earlier words in the research (0 of 859 guesses).
/// It has no finals of its own and nothing like Apple's
/// `finalize(through:)`. A final is made here: the model is asked to
/// `finish()` (the rest of what it holds back is decoded, 35 to 43 ms) and
/// is then `reset()`, and the next audio starts a new stretch. So
/// `finalize(through:)` finishes the stretch once every sample fed through
/// that point has been given to the model, which is always by then: a
/// sample is in the feed before the fed audio counts it. What the model
/// had been given after that point is in the final too; the samples still
/// in the feed go to the next stretch. Nothing is given twice or dropped,
/// as the samples are counted here: a stretch's times, which the model
/// starts at 0 at each reset, are moved by where it began.
///
/// The loop that feeds the model and reads it back runs on main
/// (`run`); the model's work is in its own actor, off main, and only
/// samples go in and text and token times come back. The microphone's
/// thread only adds samples to the feed, under its lock (`Feed`).
@available(macOS 26.0, *)
@MainActor
final class NemotronRecogniser: VoiceRecogniser {
    let kind = VoiceRecogniserKind.nemotron
    var onResult: ((VoiceRecognised) -> Void)?
    var onEnded: ((String) -> Void)?
    private(set) var endedOnItsOwn: String?
    /// Its finals are made on main and handed on before the `finalize`
    /// they answer returns (`finishStretch`).
    let finalsBeforeReturn = true
    private(set) var input: VoiceRecogniserInput?

    nonisolated static let rate = 16_000.0
    /// What it is fed: what Apple's recognisers take, so the call's feeder,
    /// Smart Turn and a recording are as they always were, and a change of
    /// recogniser mid-call needs no converter (`VoiceRecogniserInput`).
    static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: 1, interleaved: false)!

    private var manager: StreamingUnifiedAsrManager?
    private let feed = Feed()
    /// What the loop took from the feed last, kept so its room is used
    /// again (`Feed.take`).
    private var taken: [Float] = []
    private var loop: Task<Void, Never>?
    private var stopped = false

    /// Samples given to the model since this recogniser began, and where
    /// in them the stretch it is on began.
    private var given = 0
    private var stretchStart = 0
    /// The stretch's tokens so far, in the model's seconds, and the text
    /// of its last guess handed on.
    private var tokens: [VoiceText.NemotronToken] = []
    private var lastGuess = ""
    /// `finalize` calls waiting: through which sample, and their answer.
    private var finalizing: [(through: Int, done: CheckedContinuation<Void, Error>)] = []
    /// `forget` asked for: where the next stretch is to begin.
    private var forgetAt: Int?
    /// How it kept up, for one line at its stop: how much audio it had been
    /// given past each word when it gave the word back (its lag, as it is
    /// fed in real time), how long finishing a stretch took, and how many
    /// finals each way.
    private var behind: [Double] = []
    private var finishing: [Double] = []
    private var finals = (asked: 0, own: 0)
    /// Samples dropped by `forget`.
    private var forgotten = 0
    /// Whether it keeps up, checked after every step: how much audio is
    /// waiting in the feed once the model has decoded what it was given
    /// (`VoiceText.LagWatch`). More than two seconds at every step for five
    /// seconds, and it has fallen behind: it ends, and the call hears with
    /// another (`VoiceCall.hearingEnded`).
    private var lagWatch = VoiceText.LagWatch()
    private var lags: [Double] = []
    /// The time the model took over the audio it was given, for its line at
    /// the stop.
    private var worked: (took: Double, heard: Int) = (0, 0)
    /// `onEnded`'s words when it couldn't keep up.
    static let fellBehind = "fell behind"
    /// The last recogniser's line, for the replay to print.
    static var lastSummary: String?

    func prepare(locale: Locale, hints: [String], downloading: @escaping () -> Void) async throws -> (locale: Locale, format: AVAudioFormat) {
        let code = VoiceText.languageCode(locale.identifier)
        guard let language = NemotronUnifiedLanguage(rawValue: code), language != .auto else {
            throw VoiceCallError("Nemotron doesn't hear \(locale.identifier).")
        }
        // Nothing to download here: a call only chooses Nemotron once its
        // model is ready (`VoiceRecognition.choose`). Its hints are not
        // used: `docs/voice-call.md`, "Nemotron", says why.
        manager = try await VoiceNemotronModel.load(language: language)
        let feed = self.feed
        input = VoiceRecogniserInput(format: Self.format) { buffer in feed.add(buffer) }
        loop = Task { [weak self] in await self?.run() }
        return (locale, Self.format)
    }

    func finalize(through seconds: Double) async throws {
        guard manager != nil, !stopped else { throw VoiceCallError("Nemotron has stopped.") }
        // Nothing given it yet, or already final through there (an earlier
        // finalize or a final of its own ended the stretch past it).
        guard let through = VoiceText.nemotronSample(seconds, base: input?.base, rate: Self.rate),
              through > stretchStart else { return }
        try await withCheckedThrowingContinuation { finalizing.append((through, $0)) }
    }

    func forget(before seconds: Double) {
        guard manager != nil, !stopped,
              let cut = VoiceText.nemotronSample(seconds, base: input?.base, rate: Self.rate) else { return }
        forgetAt = max(forgetAt ?? 0, cut)
    }

    /// Failed on its own: logged, stopped, then said, once. Never after a
    /// `stop()`.
    private func end(_ why: String) {
        guard !stopped else { return }
        endedOnItsOwn = why
        VoiceAudio.log.error("nemotron: \(why, privacy: .public), nothing more is heard from it")
        stop()
        onEnded?(why)
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        feed.close()
        loop?.cancel()
        for waiting in finalizing { waiting.done.resume(throwing: VoiceCallError("Nemotron has stopped.")) }
        finalizing = []
        let summary = summarise()
        Self.lastSummary = summary
        VoiceAudio.log.notice("nemotron: \(summary, privacy: .public)")
        let manager = self.manager
        self.manager = nil
        Task { await manager?.cleanup() }
    }

    // MARK: The loop

    /// What the model has been given, in its seconds from the stretch's
    /// start, and how far it has decoded: it holds back its right context
    /// and a chunk (`UnifiedConfig.latencyMs`).
    private var givenInStretch: Double { Double(given - stretchStart) / Self.rate }

    /// Feeds the model what came in, finishes a stretch when a `finalize`
    /// or a `forget` asks or it has ended on its own, and hands on each
    /// guess. Every 25 ms when there is nothing to do.
    private func run() async {
        guard let manager else { return }
        let held = Double(VoiceNemotronModel.config(.en).latencyMs) / 1000
        while !stopped {
            feed.take(into: &taken)
            // A forget: what was fed before its point is dropped, and the
            // stretch starts afresh there.
            if let cut = forgetAt {
                let before = min(taken.count, max(0, cut - given))
                given += before
                forgotten += before
                taken.removeFirst(before)
                if given >= cut {
                    forgetAt = nil
                    do {
                        try await manager.reset()
                    } catch {
                        return end("reset failed")
                    }
                    newStretch()
                    answer(through: given, error: nil)
                }
            }
            let fresh = taken.count
            if fresh > 0, let buffer = Self.buffer(taken) {
                do {
                    try await manager.appendAudio(buffer)
                    given += fresh
                    worked.heard += fresh
                } catch {
                    return end("audio not taken")
                }
            }
            if stopped { break }
            if let first = finalizing.first?.through, given >= first {
                await finishStretch(why: "finalize")
                continue
            }
            let decoding = Date()
            do {
                try await manager.processBufferedAudio()
            } catch {
                return end("decoding failed")
            }
            worked.took += Date().timeIntervalSince(decoding)
            if stopped { break }
            let lag = feed.waiting / Self.rate
            lags.append(lag)
            if lagWatch.note(lag: lag, at: Date().timeIntervalSinceReferenceDate) {
                VoiceAudio.log.notice("nemotron: \(VoiceListener.ms(lag), privacy: .public) of audio waiting at every step for \(Int(VoiceText.behindFor), privacy: .public) s")
                return end(Self.fellBehind)
            }
            let new = await manager.consumeTokenTimings()
            take(new)
            for token in new where token.token.contains(where: { $0.isLetter || $0.isNumber }) {
                behind.append(givenInStretch - token.endTime)
            }
            let text = await manager.getPartialTranscript()
            if stopped { break }
            if text != lastGuess, let span = span() {
                lastGuess = text
                hand(isFinal: false, text: text, span: span)
            }
            if VoiceText.nemotronMakesFinal(lastWordEnd: span(inStretch: true)?.end, decodedThrough: givenInStretch - held) {
                await finishStretch(why: "own")
                continue
            }
            if fresh == 0 { try? await Task.sleep(for: .milliseconds(25)) }
        }
    }

    /// The model finishes what it has (`finish()`), its final is handed on
    /// if it has words, and it starts afresh (`reset()`) where the samples
    /// given it end. The `finalize` calls this covers return.
    private func finishStretch(why: String) async {
        guard let manager else { return }
        let began = Date()
        let text: String
        do {
            text = try await manager.finish()
        } catch {
            return end("finishing failed")
        }
        take(await manager.consumeTokenTimings())
        do {
            try await manager.reset()
        } catch {
            return end("reset failed")
        }
        guard !stopped else { return }
        // A forget asked for while it finished: its stretch is dropped.
        if forgetAt == nil, let span = span() {
            hand(isFinal: true, text: text, span: span)
        }
        worked.took += Date().timeIntervalSince(began)
        let took = Int((Date().timeIntervalSince(began) * 1000).rounded())
        finishing.append(Double(took))
        if why == "own" { finals.own += 1 } else { finals.asked += 1 }
        VoiceAudio.log.debug("nemotron: stretch final (\(why, privacy: .public)) in \(took, privacy: .public) ms")
        newStretch()
        answer(through: given, error: nil)
    }

    /// "N finals asked for, N of its own, finishing a stretch median N ms,
    /// max N ms; a word given back N s after its end, median, N s at the
    /// 90th, N s at most; N s forgotten; decoding took N% of the audio's
    /// time; audio waiting after a step N s, median, N s at the 90th, N s
    /// at most." The last is what ends it as fallen behind
    /// (`VoiceText.LagWatch`).
    private func summarise() -> String {
        func at(_ values: [Double], _ part: Double) -> Double {
            let sorted = values.sorted()
            return sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * part))]
        }
        return String(format: "%d finals asked for, %d of its own, finishing a stretch median %.0f ms, max %.0f ms; a word given back %.2f s after its end, median, %.2f s at the 90th, %.2f s at most; %.2f s forgotten; decoding took %.0f%% of the audio's time; audio waiting after a step %.2f s, median, %.2f s at the 90th, %.2f s at most",
                      finals.asked, finals.own, at(finishing, 0.5), finishing.max() ?? 0, at(behind, 0.5), at(behind, 0.9), behind.max() ?? 0,
                      Double(forgotten) / Self.rate,
                      worked.heard > 0 ? worked.took / (Double(worked.heard) / Self.rate) * 100 : 0,
                      at(lags, 0.5), at(lags, 0.9), lags.max() ?? 0)
    }

    private func newStretch() {
        stretchStart = given
        tokens = []
        lastGuess = ""
    }

    /// The `finalize` calls through `sample` or before return.
    private func answer(through sample: Int, error: Error?) {
        while let first = finalizing.first, first.through <= sample {
            finalizing.removeFirst()
            if let error { first.done.resume(throwing: error) } else { first.done.resume() }
        }
    }

    private func take(_ timings: [TokenTiming]) {
        tokens += timings.map { VoiceText.NemotronToken(text: $0.token, start: $0.startTime, end: $0.endTime) }
    }

    /// Where the stretch's words lie: in the model's own seconds
    /// (`inStretch`), or in the call's fed audio.
    private func span(inStretch: Bool = false) -> (start: Double, end: Double)? {
        guard let span = VoiceText.nemotronSpan(of: tokens, floor: 0) else { return nil }
        if inStretch { return span }
        let offset = (input?.base ?? 0) + Double(stretchStart) / Self.rate
        return (span.start + offset, span.end + offset)
    }

    private func hand(isFinal: Bool, text: String, span: (start: Double, end: Double)) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words.contains(where: { $0.isLetter || $0.isNumber }) else { return }
        onResult?(VoiceRecognised(isFinal: isFinal, text: words, start: span.start, end: span.end))
    }

    private static func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let into = buffer.floatChannelData else { return nil }
        samples.withUnsafeBufferPointer { into[0].update(from: $0.baseAddress!, count: samples.count) }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        return buffer
    }

    /// The samples come in on the microphone's thread and wait here, as
    /// floats, until the loop takes them on main. Made with room for a few
    /// seconds, so the audio thread seldom grows it; a take swaps it with
    /// the loop's own array, emptied first, so nothing is made or freed
    /// under the lock the audio thread takes. (Until 2026-12-12 a take
    /// copied it out and emptied it in place, which, the copy still
    /// holding it, made a new 256 KB array under the lock 40 times a
    /// second.)
    final class Feed: @unchecked Sendable {
        private struct Held {
            var samples: [Float] = []
            var closed = false
        }
        private let held: OSAllocatedUnfairLock<Held>

        init() {
            var start = Held()
            start.samples.reserveCapacity(Int(NemotronRecogniser.rate) * 4)
            held = OSAllocatedUnfairLock(initialState: start)
        }

        /// Audio thread: a buffer of 16-bit or float samples, one channel.
        func add(_ buffer: AVAudioPCMBuffer) {
            let count = Int(buffer.frameLength)
            guard count > 0 else { return }
            nonisolated(unsafe) let ints = buffer.int16ChannelData
            nonisolated(unsafe) let floats = buffer.floatChannelData
            held.withLock { held in
                guard !held.closed else { return }
                if let ints {
                    for index in 0..<count { held.samples.append(Float(ints[0][index]) / 32768) }
                } else if let floats {
                    held.samples.append(contentsOf: UnsafeBufferPointer(start: floats[0], count: count))
                }
            }
        }

        /// Main: how many samples are waiting for the next take.
        var waiting: Double { Double(held.withLock { $0.samples.count }) }

        /// Main: everything added since the last take, into `samples`,
        /// whose earlier contents go and whose room the feed takes over.
        func take(into samples: inout [Float]) {
            samples.removeAll(keepingCapacity: true)
            if samples.capacity == 0 { samples.reserveCapacity(Int(NemotronRecogniser.rate) * 4) }
            // Unchecked: the closure swaps in an array of main's, which it
            // never keeps, and doesn't escape.
            held.withLockUnchecked { swap(&$0.samples, &samples) }
        }

        func close() {
            held.withLock { $0.closed = true; $0.samples = [] }
        }
    }
}

/// Nemotron's model: where its files live, the pin, downloading them,
/// getting them ready, and loading them for a call. In the app's data
/// folder beside the speaking voice's (`voice-models`), so a Debug build on
/// `Wortel Dev` or a test copy has its own, and nothing goes to FluidAudio's
/// default folder.
@available(macOS 26.0, *)
enum VoiceNemotronModel {
    /// FluidInference's Core ML conversion of NVIDIA's model, and the
    /// commit of it this code was written and measured against
    /// (2026-12-12; its last change 2026-10-28), pinned with Supertonic's
    /// in one place (`VoiceModels`).
    static let repository = VoiceModels.nemotron.repository
    static let revision = VoiceModels.nemotron.revision
    static let licence = URL(string: "https://huggingface.co/FluidInference/nemotron-labs-unified-asr-0.6b-coreml/blob/bd13ddde81d3134719c520845346b3252daf3175/LICENSE.md")!

    /// The 0.56 s streaming context ([70, 2, 5] frames of 80 ms: 5.6 s
    /// heard before, 0.16 s decoded a step, 0.4 s held back), the one the
    /// research measured, with 8-bit encoder weights.
    static func config(_ language: NemotronUnifiedLanguage) -> UnifiedConfig {
        UnifiedConfig(leftFrames: 70, chunkFrames: 2, rightFrames: 5, family: .nemotronMultilingual(language))
    }
    static let precision = UnifiedEncoderPrecision.int8
    static var encoderFile: String {
        config(.en).family.streamingEncoderFile(precision: precision, contextSuffix: config(.en).contextSuffix)
    }

    /// Measured from the pinned commit's file list: the encoder
    /// (595,030,607 bytes), the decoder (18,378,190), the joint
    /// (7,397,678), the vocabulary and the metadata (71,628).
    static let downloadBytes: Int64 = 620_878_103

    /// `<data folder>/voice-models`, or the folder a replay is given.
    static var root: URL { rootOverride ?? DataDirectory.file("voice-models") }
    /// Set by the replay script (`--models`): a folder with the model in,
    /// used as it is, with no ready mark needed.
    nonisolated(unsafe) static var rootOverride: URL?
    /// Where FluidAudio keeps it: `nemotron-labs-unified-asr/coreml`.
    static var folder: URL { root.appendingPathComponent(Repo.nemotronUnified.folderName) }
    /// What is put in the Trash on Remove: the repository's own folder.
    static var repositoryFolder: URL { folder.deletingLastPathComponent() }
    /// Written once the files are down and the model has loaded and kept
    /// up with silence (`prepare`), with the revision in it: the only sign
    /// the folder may be used (`VoiceModels.Mark`). A download stopped part
    /// way leaves none, and is gone over again file by file (FluidAudio
    /// resumes a partial file).
    static var readyMark: URL { folder.appendingPathComponent("wortel-ready") }

    static var isReady: Bool {
        if rootOverride != nil { return true }
        return VoiceModels.mark(at: readyMark, revision: revision) == .ready
    }

    /// Down, and too slow on this Mac when it was last checked.
    static var isSlow: Bool { VoiceModels.mark(at: readyMark, revision: revision) == .slow }

    private static var configured: Void { VoiceModels.configured }

    /// Fetches what isn't there yet, reporting how far (0 to 1, by bytes:
    /// FluidAudio counts a download as the first half of a load).
    static func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        _ = configured
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try await ModelHub.download(.nemotronUnified, to: root, additionalModelNames: [encoderFile],
                                    progressHandler: { report in progress(min(1, report.fractionCompleted * 2)) })
        try Task.checkCancellation()
    }

    /// The first load after a download: Core ML compiles the encoder for
    /// this Mac's Neural Engine (7 s measured, once; kept by the system),
    /// and silence is decoded, half a second to warm it, then `checkSeconds`
    /// timed. Marked ready when it took no more than half that time, else
    /// timed again, up to `VoiceText.readyCheckTries` in all, and marked
    /// slow and said so only when every one was (`VoiceText.runsTooSlowly`):
    /// a Mac whose Neural Engine Core ML won't use (a full disk did that)
    /// runs it on the CPU, where it falls seconds behind a call. Returns
    /// the fastest time taken.
    @discardableResult
    static func prepare() async throws -> Double {
        _ = configured
        let manager = try await load(language: .en, ready: false)
        defer { Task { await manager.cleanup() } }
        try await decodeSilence(manager, seconds: 0.5)
        var took = Double.infinity
        for attempt in 1...VoiceText.readyCheckTries {
            if attempt > 1 { try await Task.sleep(for: .seconds(VoiceText.readyCheckPause)) }
            try await manager.reset()
            let began = Date()
            try await decodeSilence(manager, seconds: checkSeconds)
            took = min(took, Date().timeIntervalSince(began))
            let slow = VoiceText.runsTooSlowly(took: took, audio: checkSeconds)
            VoiceAudio.log.notice("nemotron: \(Int(checkSeconds), privacy: .public) s of silence decoded in \(Int((took * 1000).rounded()), privacy: .public) ms\(slow ? ", too slow" : "", privacy: .public) (check \(attempt, privacy: .public))")
            if !slow { break }
        }
        let slow = VoiceText.runsTooSlowly(took: took, audio: checkSeconds)
        try VoiceModels.write(slow ? .slow : .ready, at: readyMark, revision: revision)
        if slow { throw Failure.slow }
        return took
    }

    static let checkSeconds = 2.0

    /// `seconds` of silence (zeroed: a new buffer's samples are whatever
    /// was in its memory) given to the model, decoded and finished.
    private static func decodeSilence(_ manager: StreamingUnifiedAsrManager, seconds: Double) async throws {
        let count = AVAudioFrameCount(seconds * 16_000)
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count),
              let samples = silence.floatChannelData else { throw Failure.silent }
        samples[0].initialize(repeating: 0, count: Int(count))
        silence.frameLength = count
        try await manager.appendAudio(silence)
        try await manager.processBufferedAudio()
        _ = try await manager.finish()
    }

    /// The model loaded for `language`: for a call. Never fetches
    /// anything (every file is there once `isReady`).
    static func load(language: NemotronUnifiedLanguage, ready: Bool = true) async throws -> StreamingUnifiedAsrManager {
        _ = configured
        if ready, !isReady { throw Failure.notReady }
        let manager = StreamingUnifiedAsrManager(config: config(language), encoderPrecision: precision)
        try await manager.loadModels(from: folder)
        return manager
    }

    enum Failure: Error {
        case notReady, silent, slow
    }

    /// Fixed words for an error, for the log: never its message, which
    /// can hold a path in the user's home folder.
    static func reason(_ error: Error) -> String {
        if error is CancellationError { return "cancelled" }
        if let failure = error as? Failure {
            switch failure {
            case .notReady: return "not downloaded"
            case .silent: return "no audio buffer"
            case .slow: return "too slow on this Mac"
            }
        }
        if error is URLError { return "network error" }
        if error is DownloadError { return "download failed" }
        if error is ASRError { return "the model failed" }
        return "error"
    }
}
#endif
