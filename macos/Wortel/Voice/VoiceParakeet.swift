#if DEBUG
import AVFAudio
import FluidAudio
import Foundation
import os

/// NVIDIA's Parakeet TDT 0.6B v3 hearing a call, through FluidAudio's
/// `AsrManager` (`VoiceRecogniser`; the fourth recogniser,
/// `docs/voice-call.md`, "Parakeet").
///
/// It doesn't stream. It reads a stretch of audio whole, so it is made to
/// look as if it did: every `VoiceText.parakeetStep` (a quarter second) the
/// stretch so far is read again from its first sound, each read a fresh
/// decoder over every sample, and its words are the guess. A word may
/// change after it first shows (15% did on the owner's calls, mostly the
/// last word), as Apple's guesses change; the listener's rules take every
/// guess as Apple's, and act on what holds at the turn's end. Its last
/// read is its final: the same text as one read of the whole turn on 95
/// of 95 turns. FluidAudio keeps the windows of audio it has already
/// encoded for the stretch (`BatchWindowReuseContext`), so a read past
/// its 15 s window stays near 80 ms.
///
/// A stretch begins with its first sound: while a read finds no words,
/// all but the last second is let go (`VoiceText.parakeetDrop`), and once
/// one has words the stretch is kept whole until its final. A final comes
/// as Nemotron's do: when a `finalize` asks (everything given it is read
/// once more, and the final handed on before the `finalize` returns), or
/// on its own `VoiceText.ownFinalGap` after its last word. Then the next
/// stretch starts where the samples read end.
///
/// The loop that reads runs on main (`run`); the model's work is in its
/// own actor, off main, and only samples go in and text and token times
/// come back. Its model is loaded in a detached task (Core ML compiles it
/// there the first time). The microphone's thread only adds samples to
/// the feed, under its lock (`VoiceSampleFeed`).
@available(macOS 26.0, *)
@MainActor
final class ParakeetRecogniser: VoiceRecogniser {
    let kind = VoiceRecogniserKind.parakeet
    var onResult: ((VoiceRecognised) -> Void)?
    var onEnded: ((String) -> Void)?
    private(set) var endedOnItsOwn: String?
    /// Its finals are made on main and handed on before the `finalize`
    /// they answer returns (`finishStretch`).
    let finalsBeforeReturn = true
    private(set) var input: VoiceRecogniserInput?

    nonisolated static let rate = VoiceSampleFeed.rate

    private var manager: AsrManager?
    private var decoderLayers = 2
    /// The script its words are written in (`VoiceText.parakeetScript`).
    private var script: Language?
    private let feed = VoiceSampleFeed()
    /// What the loop took from the feed last, kept so its room is used
    /// again (`VoiceSampleFeed.take`).
    private var taken: [Float] = []
    private var loop: Task<Void, Never>?
    private var stopped = false

    /// The stretch's samples, and where in the samples given it since it
    /// began the stretch starts. Everything given is in it or before it.
    private var stretch: [Float] = []
    private var stretchStart = 0
    private var given: Int { stretchStart + stretch.count }
    /// The last read: how many of the stretch's samples it covered, its
    /// words in the stretch's seconds, and when it began.
    private var read: (samples: Int, words: [VoiceText.ParakeetWord]) = (0, [])
    private var lastRead: ContinuousClock.Instant?
    /// The windows FluidAudio has encoded for this stretch, for its next
    /// read. A new one for each stretch.
    private var reuse = BatchWindowReuseContext()
    private var lastGuess = ""
    /// `finalize` calls waiting: through which sample, and their answer.
    private var finalizing: [(through: Int, done: CheckedContinuation<Void, Error>)] = []
    /// `forget` asked for: where the next stretch is to begin.
    private var forgetAt: Int?

    /// Whether it keeps up: how much audio waits in the feed after each
    /// read, as Nemotron's (`VoiceKeepUp`). Its reads don't grow with a
    /// backlog (each reads the stretch whole), so what waits is about a
    /// read's time; reads slower than they can be afforded leave more at
    /// every one. Fallen behind, it ends, and the call hears with another
    /// (`VoiceCall.hearingEnded`).
    private var keepUp = VoiceKeepUp(name: "parakeet")
    /// How it went, for one line at its stop: each read's time, how much
    /// audio it had been given past each new word when the word came, how
    /// often a guess changed words already shown, and finals each way.
    private var reads: [Double] = []
    private var behind: [Double] = []
    private var guesses = (all: 0, revised: 0)
    private var finals = (asked: 0, own: 0)
    private var forgotten = 0
    /// The last recogniser's line, for the replay to print.
    static var lastSummary: String?
    /// For the replay: each result as it is handed on, with its words.
    static var watch: ((VoiceRecognised, [VoiceText.ParakeetWord]) -> Void)?
    /// The replay's: every read's tokens, as the model gave them.
    static var tokenWatch: (([VoiceText.ParakeetToken]) -> Void)?

    func prepare(locale: Locale, hints: [String], downloading: @escaping () -> Void) async throws -> (locale: Locale, format: AVAudioFormat) {
        guard kind.hearsLanguage(of: locale) else {
            throw VoiceCallError("Parakeet doesn't hear \(locale.identifier).")
        }
        script = Language(rawValue: VoiceText.parakeetScript(locale.identifier))
        // Nothing to download here: a call only chooses Parakeet once its
        // model is ready (`VoiceRecognition.choose`). Its hints are not
        // used: it takes none.
        let manager = try await VoiceParakeetModel.load()
        self.manager = manager
        decoderLayers = await manager.decoderLayerCount
        let feed = self.feed
        input = VoiceRecogniserInput(format: VoiceSampleFeed.format) { buffer in feed.add(buffer) }
        stretch.reserveCapacity(Int(Self.rate) * 30)
        loop = Task { [weak self] in await self?.run() }
        return (locale, VoiceSampleFeed.format)
    }

    func finalize(through seconds: Double) async throws {
        guard manager != nil, !stopped else { throw VoiceCallError("Parakeet has stopped.") }
        // Nothing given it yet, or already final through there (an earlier
        // finalize or a final of its own ended the stretch past it).
        guard let through = VoiceText.recogniserSample(seconds, base: input?.base, rate: Self.rate),
              through > stretchStart else { return }
        try await withCheckedThrowingContinuation { finalizing.append((through, $0)) }
    }

    func forget(before seconds: Double) {
        guard manager != nil, !stopped,
              let cut = VoiceText.recogniserSample(seconds, base: input?.base, rate: Self.rate) else { return }
        forgetAt = max(forgetAt ?? 0, cut)
    }

    /// Failed on its own: logged, stopped, then said, once. Never after a
    /// `stop()`.
    private func end(_ why: String) {
        guard !stopped else { return }
        endedOnItsOwn = why
        VoiceAudio.log.error("parakeet: \(why, privacy: .public), nothing more is heard from it")
        stop()
        onEnded?(why)
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        feed.close()
        loop?.cancel()
        for waiting in finalizing { waiting.done.resume(throwing: VoiceCallError("Parakeet has stopped.")) }
        finalizing = []
        let summary = summarise()
        Self.lastSummary = summary
        VoiceAudio.log.notice("parakeet: \(summary, privacy: .public)")
        let manager = self.manager
        self.manager = nil
        Task { await manager?.cleanup() }
    }

    // MARK: The loop

    /// Adds what came in to the stretch, finishes it when a `finalize` or
    /// a `forget` asks or it has ended on its own, and reads it again every
    /// `parakeetStep`, handing on each guess that differs. Every 25 ms
    /// when there is nothing to do.
    private func run() async {
        while !stopped {
            feed.take(into: &taken)
            if !taken.isEmpty {
                stretch.append(contentsOf: taken)
                keepUp.heard(Double(taken.count) / Self.rate)
            }
            // A forget: what was given before its point is dropped, and
            // the stretch starts afresh there, once it has come.
            if let cut = forgetAt {
                let before = min(stretch.count, max(0, cut - stretchStart))
                forgotten += before
                drop(before)
                if given >= cut {
                    forgetAt = nil
                    newStretch(read: 0)
                    answer(through: cut)
                }
            }
            if let first = finalizing.first?.through, given >= first {
                await finishStretch(why: "finalize")
                continue
            }
            let due = lastRead.map { ContinuousClock.now - $0 >= .seconds(VoiceText.parakeetStep) } ?? true
            guard due, stretch.count > read.samples else {
                try? await Task.sleep(for: .milliseconds(25))
                continue
            }
            guard await readStretch() else { return }
            if stopped { break }
            if keepUp.fellBehind(waiting: feed.waiting / Self.rate) { return end(VoiceRecognition.fellBehind) }
            let text = Self.text(read.words)
            if text != lastGuess, !read.words.isEmpty {
                guesses.all += 1
                if !lastGuess.isEmpty, !text.hasPrefix(Self.allButLast(lastGuess)) { guesses.revised += 1 }
                lastGuess = text
                hand(isFinal: false)
            }
            if read.words.isEmpty, !lastGuess.isEmpty {
                // Words shown, then read away: an empty final, so the guess
                // doesn't stand, but the audio stays as after any read with
                // no words (its last second, read again whole next time): a
                // word read away early, "Hang" under the floor for a read,
                // comes back once the model is surer of it.
                if forgetAt == nil { hand(isFinal: true) }
                finals.own += 1
                drop(VoiceText.parakeetDrop(count: stretch.count, hasWords: false, rate: Self.rate))
                newStretch(read: 0)
            } else if VoiceText.makesOwnFinal(lastWordEnd: read.words.last?.end, decodedThrough: Double(read.samples) / Self.rate) {
                await finishStretch(why: "own")
            } else {
                // No words: all but the last second goes.
                let drop = VoiceText.parakeetDrop(count: stretch.count, hasWords: !read.words.isEmpty, rate: Self.rate)
                if drop > 0 {
                    self.drop(drop)
                    newStretch(read: read.samples)
                }
            }
        }
    }

    /// Reads the stretch from its start, as it is now. False when the model
    /// failed, and it has ended.
    private func readStretch() async -> Bool {
        guard let manager else { return false }
        let began = ContinuousClock.now
        lastRead = began
        var samples = stretch
        let covered = samples.count
        let least = ASRConstants.minimumRequiredSamples(forSampleRate: Int(Self.rate))
        if samples.count < least { samples += [Float](repeating: 0, count: least - samples.count) }
        var state = TdtDecoderState.make(decoderLayers: decoderLayers)
        let result: ASRResult
        do {
            result = try await manager.transcribe(samples, decoderState: &state, language: script, reuse: reuse)
        } catch {
            end("reading failed")
            return false
        }
        let took = (ContinuousClock.now - began) / .seconds(1)
        keepUp.took(took)
        reads.append(took * 1000)
        let tokens = (result.tokenTimings ?? []).map {
            VoiceText.ParakeetToken(text: $0.token, start: $0.startTime, end: $0.endTime, confidence: Double($0.confidence))
        }
        Self.tokenWatch?(tokens)
        let words = VoiceText.parakeetHeard(VoiceText.parakeetWords(tokens))
        let heard = Double(covered) / Self.rate
        for word in words.dropFirst(read.words.count) { behind.append(heard - word.end + took) }
        read = (covered, words)
        return true
    }

    /// The stretch read once more if anything came since its last read,
    /// its final handed on if it has words, and the next stretch started
    /// where the samples given end. The `finalize` calls this covers return.
    private func finishStretch(why: String) async {
        if stretch.count > read.samples || read.samples == 0 && !stretch.isEmpty {
            guard await readStretch() else { return }
        }
        guard !stopped else { return }
        // A forget asked for meanwhile: its stretch is dropped. A stretch
        // whose guess was read away ends with an empty final.
        if forgetAt == nil, !read.words.isEmpty || !lastGuess.isEmpty { hand(isFinal: true) }
        if why == "own" { finals.own += 1 } else { finals.asked += 1 }
        stretchStart = given
        stretch.removeAll(keepingCapacity: true)
        newStretch(read: 0)
        answer(through: given)
    }

    /// Drops `count` samples from the stretch's front.
    private func drop(_ count: Int) {
        guard count > 0 else { return }
        stretch.removeFirst(count)
        stretchStart += count
        read.samples = max(0, read.samples - count)
    }

    /// A stretch afresh from the samples in hand: no words, no guess, and
    /// `read` of them read already (those a read found nothing in, which
    /// aren't read again until more come).
    private func newStretch(read samples: Int) {
        read = (samples, [])
        lastGuess = ""
        reuse = BatchWindowReuseContext()
    }

    /// The `finalize` calls through `sample` or before return.
    private func answer(through sample: Int) {
        while let first = finalizing.first, first.through <= sample {
            finalizing.removeFirst()
            first.done.resume()
        }
    }

    /// The last read's words as a guess or a final, in the call's seconds.
    /// A final with none spans the stretch.
    private func hand(isFinal: Bool) {
        let offset = (input?.base ?? 0) + Double(stretchStart) / Self.rate
        let start = read.words.first?.start ?? 0
        let end = read.words.last?.end ?? Double(read.samples) / Self.rate
        guard isFinal || !read.words.isEmpty else { return }
        let result = VoiceRecognised(isFinal: isFinal, text: Self.text(read.words),
                                     start: start + offset, end: end + offset)
        Self.watch?(result, read.words)
        onResult?(result)
    }

    private static func text(_ words: [VoiceText.ParakeetWord]) -> String {
        words.map(\.text).joined(separator: " ")
    }

    private static func allButLast(_ text: String) -> String {
        guard let space = text.lastIndex(of: " ") else { return "" }
        return String(text[..<space])
    }

    /// "N reads, median N ms, N ms at the 90th, N ms at most; a word given
    /// back N s after its end, median, N s at the 90th, N s at most; N of N
    /// guesses changed words already shown; N finals asked for, N of its
    /// own; N s forgotten; reading took N% of the audio's time; audio
    /// waiting after a read N s, median, N s at the 90th, N s at most." The
    /// last is what ends it as fallen behind (`VoiceKeepUp`).
    private func summarise() -> String {
        func at(_ values: [Double], _ part: Double) -> Double {
            let sorted = values.sorted()
            return sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * part))]
        }
        return String(format: "%d reads, median %.0f ms, %.0f ms at the 90th, %.0f ms at most; a word given back %.2f s after its end, median, %.2f s at the 90th, %.2f s at most; %d of %d guesses changed words already shown; %d finals asked for, %d of its own; %.2f s forgotten; reading took %.0f%% of the audio's time; audio waiting after a read %.2f s, median, %.2f s at the 90th, %.2f s at most",
                      reads.count, at(reads, 0.5), at(reads, 0.9), reads.max() ?? 0,
                      at(behind, 0.5), at(behind, 0.9), behind.max() ?? 0,
                      guesses.revised, guesses.all, finals.asked, finals.own,
                      Double(forgotten) / Self.rate, keepUp.percent,
                      at(keepUp.lags, 0.5), at(keepUp.lags, 0.9), keepUp.lags.max() ?? 0)
    }
}

/// Parakeet's model: where its files live, the pin, downloading them,
/// getting them ready, and loading them for a call. In the app's data
/// folder beside Nemotron's (`voice-models`), so a Debug build on `Wortel
/// Dev` or a test copy has its own, and nothing goes to FluidAudio's
/// default folder.
@available(macOS 26.0, *)
enum VoiceParakeetModel: VoiceDownloadedModel {
    static let logName = "parakeet"
    /// FluidInference's Core ML conversion of NVIDIA's model, and the
    /// commit of it this code was written and measured against
    /// (2026-12-12; its last change 2026-08-19), pinned with the others in
    /// one place (`VoiceModels`).
    static let repository = VoiceModels.parakeet.repository
    static let revision = VoiceModels.parakeet.revision
    /// NVIDIA's model card says its use is governed by CC BY 4.0, for
    /// commercial and non-commercial use; FluidInference's conversion is
    /// tagged the same. Credited in THIRD-PARTY-NOTICES.md.
    static let licence = URL(string: "https://creativecommons.org/licenses/by/4.0/")!

    /// Measured from the pinned commit's file list: the 6-bit encoder
    /// (`Encoder.mlmodelc`, FluidAudio's default), the preprocessor, the
    /// decoder, the joint, both vocabularies and the config.
    static let downloadBytes: Int64 = 483_257_242

    /// `<data folder>/voice-models`.
    static var root: URL { DataDirectory.file("voice-models") }
    /// Set by the replay script (`--models`): the folder the model's files
    /// are in, used as it is, with no ready mark needed.
    nonisolated(unsafe) static var folderOverride: URL?
    /// Where FluidAudio keeps it: `parakeet-tdt-0.6b-v3`.
    static var folder: URL { folderOverride ?? root.appendingPathComponent(Repo.parakeetV3.folderName) }
    /// What is put in the Trash on Remove: the repository's own folder.
    static var repositoryFolder: URL { folder }
    /// Written once the files are down and the model has loaded and kept
    /// up with silence (`prepare`), with the revision in it: the only sign
    /// the folder may be used (`VoiceModels.Mark`).
    static var readyMark: URL { folder.appendingPathComponent("wortel-ready") }

    static var isReady: Bool {
        if folderOverride != nil { return true }
        return VoiceModels.mark(at: readyMark, revision: revision) == .ready
    }

    static var isSlow: Bool { VoiceModels.mark(at: readyMark, revision: revision) == .slow }

    private static var configured: Void { VoiceModels.configured }

    /// Fetches what isn't there yet, reporting how far (0 to 1, by bytes:
    /// FluidAudio counts a download as the first half of a load). The
    /// vocabulary comes with the root's metadata.
    static func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        _ = configured
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try await ModelHub.download(.parakeetV3, to: root, variant: ParakeetEncoderPrecision.int8.rawValue,
                                    progressHandler: { report in progress(min(1, report.fractionCompleted * 2)) })
        try Task.checkCancellation()
        let vocabulary = folder.appendingPathComponent(ModelNames.ASR.vocabularyFile)
        guard FileManager.default.fileExists(atPath: vocabulary.path) else { throw Failure.incomplete }
    }

    /// The first load after a download: Core ML compiles the model for this
    /// Mac's Neural Engine (13 to 18 s measured, once; kept by the
    /// system), a read of half a second of silence warms it, then
    /// `checkSeconds` of silence is read as a call reads it, again every
    /// `parakeetStep`, timed. Marked ready when that took no more than half
    /// the time; a slow one is taken again, up to
    /// `VoiceText.readyCheckTries` times `readyCheckPause` apart, the
    /// fastest counting, and only then marked slow and said so
    /// (`VoiceText.runsTooSlowly`), as Nemotron's.
    @discardableResult
    static func prepare() async throws -> Double {
        _ = configured
        let manager = try await load(ready: false)
        defer { Task { await manager.cleanup() } }
        let layers = await manager.decoderLayerCount
        let least = ASRConstants.minimumRequiredSamples(forSampleRate: 16_000)
        func readSilence(_ count: Int) async throws {
            var state = TdtDecoderState.make(decoderLayers: layers)
            _ = try await manager.transcribe([Float](repeating: 0, count: max(count, least)), decoderState: &state)
        }
        try await readSilence(8_000)
        let step = Int(VoiceText.parakeetStep * 16_000)
        var took = Double.infinity
        for attempt in 1...VoiceText.readyCheckTries {
            if attempt > 1 { try await Task.sleep(for: .seconds(VoiceText.readyCheckPause)) }
            let began = Date()
            for count in stride(from: step, through: Int(checkSeconds * 16_000), by: step) {
                try await readSilence(count)
            }
            took = min(took, Date().timeIntervalSince(began))
            let slow = VoiceText.runsTooSlowly(took: took, audio: checkSeconds)
            VoiceAudio.log.notice("parakeet: \(Int(checkSeconds), privacy: .public) s of silence read in \(Int((took * 1000).rounded()), privacy: .public) ms\(slow ? ", too slow" : "", privacy: .public) (check \(attempt, privacy: .public))")
            if !slow { break }
        }
        let slow = VoiceText.runsTooSlowly(took: took, audio: checkSeconds)
        try VoiceModels.write(slow ? .slow : .ready, at: readyMark, revision: revision)
        if slow { throw Failure.slow }
        return took
    }

    static let checkSeconds = 2.0

    /// The model loaded: for a call. Never fetches anything: every file is
    /// there once `isReady`, and FluidAudio's local load fails on a missing
    /// one rather than fetching it. Off main, as Core ML's first load of it
    /// on a Mac compiles it for the Neural Engine.
    static func load(ready: Bool = true) async throws -> AsrManager {
        _ = configured
        if ready, !isReady { throw Failure.notReady }
        let folder = self.folder
        let models = try await Task.detached(priority: .userInitiated) {
            try AsrModels.loadLocal(from: folder, version: .v3, encoderPrecision: .int8)
        }.value
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        return manager
    }

    enum Failure: Error {
        case notReady, incomplete, slow
    }

    /// Fixed words for an error, for the log: never its message, which
    /// can hold a path in the user's home folder.
    static func reason(_ error: Error) -> String {
        if error is CancellationError { return "cancelled" }
        if let failure = error as? Failure {
            switch failure {
            case .notReady: return "not downloaded"
            case .incomplete: return "download failed"
            case .slow: return "too slow on this Mac"
            }
        }
        if error is URLError { return "network error" }
        if error is DownloadError { return "download failed" }
        if error is ASRError || error is AsrModelsError { return "the model failed" }
        return "error"
    }
}
#endif
