import AVFAudio
import FluidAudio
import Foundation
import os

/// Supertonic 3, the call's second voice (`VoiceSpeechEngine`): one model
/// for 31 languages, Dutch and English among them, chosen by the owner by
/// ear over Apple's and three other local voices (2026-12-12). Run through
/// FluidAudio's Core ML port (`Supertonic3Manager`), pinned in project.yml,
/// with its model files pinned too (`VoiceSupertonicModel.revision`).
///
/// What it is like, measured on this Mac (2026-12-12): a piece takes 42 to
/// 100 ms to make, whole: no audio until all of it is made, no word marks.
/// Loading took 159 ms with a word said to warm it, in a harness whose
/// Core ML cache was warm (2.7 s in an earlier measurement, and about 7 s
/// the first time, while it is prepared after the download), and holds 92
/// to 133 MB while loaded. So it is loaded while a call connects and let
/// go when it ends, and until it is loaded, or for any piece it fails to
/// make, Apple's voice speaks (`VoiceSpeaker.makeNext`).
///
/// Main thread, except making a piece: `Supertonic3Manager` is an actor of
/// FluidAudio's, and what it makes is tightened (`VoiceSamples`) and handed
/// to the speaker's `VoicePieceOutput` on the task that awaited it. What
/// crosses: the piece's text and the language and voice in; samples out.
/// A `Piece` claimed once, under a lock, decides whether a piece's result,
/// its timeout or a cancel speaks for it, so the output hears one of them.
@available(macOS 26.0, *)
@MainActor
final class VoiceSupertonicEngine: VoiceSpeechEngine {
    let id = VoiceSpeaking.supertonic
    /// The voice it speaks with, "F1" to "M5" (`use`).
    private(set) var voice: String
    /// FluidAudio's language code, or nil when the model has none for the
    /// call's language: Apple's voice speaks the whole call then. Set by
    /// the speaker, once speech recognition has settled the language: the
    /// model, loaded before, speaks all of them.
    var language: String?
    private var manager: Supertonic3Manager?
    private var style: Supertonic3VoiceStyle?
    private var loading: Task<Void, Never>?
    private var current: Piece?

    /// Longer than this to make one piece, and Apple's voice says it: a
    /// piece of about 300 characters is three of the model's chunks, about
    /// 0.2 s. Never met; a hang there would otherwise be silence.
    static let timeout: TimeInterval = 2

    init(voice: String) {
        self.voice = voice
    }

    var isReady: Bool { manager != nil && style != nil && language != nil }

    /// Loads the model off main: called as a call starts, beside speech
    /// recognition and the mind, so it is ready for the call's first
    /// reply if its load allows. Does nothing unless it is downloaded and
    /// prepared (`VoiceSpeaking.state`).
    func load() {
        guard loading == nil, manager == nil, VoiceSupertonicModel.isReady else { return }
        let voice = self.voice
        loading = Task { [weak self] in
            let began = Date()
            do {
                let (manager, style) = try await VoiceSupertonicModel.load(voice: voice)
                guard let self, !Task.isCancelled else {
                    await manager.cleanup()
                    return
                }
                self.manager = manager
                self.style = style
                // Another voice was chosen while it loaded.
                if self.voice != voice {
                    let wanted = self.voice
                    self.voice = voice
                    self.use(voice: wanted)
                }
                let took = Int(Date().timeIntervalSince(began) * 1000)
                VoiceAudio.log.notice("voice: \(VoiceSpeaking.supertonic, privacy: .public) loaded in \(took, privacy: .public) ms, voice \(voice, privacy: .public)")
            } catch {
                VoiceAudio.log.error("voice: \(VoiceSpeaking.supertonic, privacy: .public) couldn't load (\(VoiceSupertonicModel.reason(error), privacy: .public)), Apple's voice speaks")
            }
        }
    }

    /// Speak with `voice` from the next piece on: its style is read off
    /// main and swapped in, the model stays loaded. Before the model has
    /// loaded, it is the voice it loads with.
    func use(voice: String) {
        guard voice != self.voice, VoiceSupertonicModel.voices.contains(voice) else { return }
        self.voice = voice
        guard manager != nil else { return }
        Task { [weak self] in
            let read = await Task.detached(priority: .userInitiated) {
                Result { try VoiceSupertonicModel.style(voice) }
            }.value
            guard let self, self.voice == voice, self.manager != nil else { return }
            switch read {
            case .success(let style):
                self.style = style
                VoiceAudio.log.notice("voice: \(self.id, privacy: .public) now voice \(voice, privacy: .public)")
            case .failure(let error):
                VoiceAudio.log.error("voice: \(self.id, privacy: .public) couldn't change voice (\(VoiceSupertonicModel.reason(error), privacy: .public))")
            }
        }
    }

    /// Lets the model go, at the call's end.
    func release() {
        loading?.cancel()
        loading = nil
        current?.claim()
        current = nil
        style = nil
        guard let manager else { return }
        self.manager = nil
        Task { await manager.cleanup() }
    }

    func make(_ text: String, output: VoicePieceOutput) {
        guard let manager, let style, let language else {
            output.end("not loaded")
            return
        }
        let piece = Piece()
        current = piece
        // What it misreads, as words (`VoiceText.spelledOut`).
        let said = VoiceText.spelledOut(text, language: language)
        let timeout = DispatchWorkItem {
            if piece.claim() { output.end("timed out") }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.timeout, execute: timeout)
        Task.detached(priority: .userInitiated) {
            let samples: [Float]
            do {
                samples = try await manager.synthesize(text: said, language: language, style: style).samples
            } catch {
                timeout.cancel()
                if piece.claim() { output.end("failed") }
                return
            }
            timeout.cancel()
            // Cancelled, or timed out, meanwhile: nothing more of it.
            guard piece.claim() else { return }
            let kept = VoiceSamples.tightened(samples, rate: Double(Supertonic3Constants.sampleRate))
            guard !kept.isEmpty else { return output.end("no sound") }
            for buffer in VoiceSupertonicModel.buffers(of: kept) { output.audio(buffer) }
            output.end(nil)
        }
    }

    func cancel() {
        current?.claim()
        current = nil
    }

    /// One piece being made: its result, its timeout and a cancel each
    /// claim it, and only the first gets to.
    final class Piece: Sendable {
        private let claimed = OSAllocatedUnfairLock(initialState: false)
        @discardableResult
        func claim() -> Bool {
            claimed.withLock { taken in
                defer { taken = true }
                return !taken
            }
        }
    }
}

/// Supertonic 3's files: where they live, the pins, downloading them, and
/// loading them for a call. Off main, apart from what is said otherwise.
@available(macOS 26.0, *)
enum VoiceSupertonicModel: VoiceDownloadedModel {
    static let logName = "supertonic"
    /// The model's repository: FluidAudio's Core ML conversion of Supertone's
    /// Supertonic 3 (v1.7.3), and the commit of it this code was written
    /// against (2026-12-12, its last change 2026-10-12). FluidAudio itself
    /// follows `main`; the pin is laid over it (`ModelRegistry`), with
    /// Nemotron's in one place (`VoiceModels`), so a newer conversion is
    /// taken only by changing that.
    static let revision = VoiceModels.supertonic.revision
    /// The Vector Estimator build FluidAudio defaults to: 6-bit weights,
    /// fixed lengths that run on the Neural Engine, text in chunks of up to
    /// 110 characters.
    static let estimator = Supertonic3VectorEstimator.aneBucketed(.int6)
    static let variant = "ane-int6"
    /// Measured: the files this variant needs and the ten voices.
    static let downloadBytes: Int64 = 222_000_000

    /// `<data folder>/voice-models`: FluidAudio keeps the model in
    /// `supertonic-3` inside it, with its own note of the revision. In the
    /// data folder, as the call's recordings are, so a Debug build on
    /// `Wortel Dev` or a test copy has its own, and nothing goes to
    /// `~/.cache`, FluidAudio's default.
    static var root: URL { DataDirectory.file("voice-models") }
    static var folder: URL { root.appendingPathComponent(Repo.supertonic3.folderName) }
    /// What Move to Trash puts in the Trash: the model's folder.
    static var repositoryFolder: URL { folder }
    /// Written once the files are down and the model has loaded and spoken
    /// quickly enough (`prepare`), with the revision in it: the only sign
    /// that the folder may be used (`VoiceModels.Mark`). A download that
    /// stopped part way leaves no mark, and is gone over again file by file
    /// (FluidAudio resumes a partial file and fetches again any whose size
    /// isn't the published one).
    static var readyMark: URL { folder.appendingPathComponent("wortel-ready") }

    static var isReady: Bool { VoiceModels.mark(at: readyMark, revision: revision) == .ready }

    /// Down, and too slow on this Mac when it was last checked.
    static var isSlow: Bool { VoiceModels.mark(at: readyMark, revision: revision) == .slow }

    /// The model's voices: five female and five male presets. Not in
    /// FluidAudio's own list of what to fetch, so fetched beside it.
    static let voices = Supertonic3Voice.allCases.map(\.rawValue)
    /// Female 4, the owner's pick (2026-12-16): the voice of every call
    /// until another is chosen, and of the welcome's sample.
    static let defaultVoice = Supertonic3Voice.f4.rawValue

    /// FluidAudio's language code for the call's ("en", "nl"), or nil.
    static func language(for code: String) -> String? {
        let code = code.lowercased()
        return code != "na" && Supertonic3Constants.availableLanguages.contains(code) ? code : nil
    }

    /// Where FluidAudio fetches from, and which commits (`VoiceModels`).
    private static var configured: Void { VoiceModels.configured }

    /// Fetches what isn't there yet, the model and the voices, reporting
    /// how far it is (0 to 1, by bytes, from FluidAudio's own count).
    static func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        _ = configured
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // The model is most of it: 0 to 0.97, the voices the rest. FluidAudio
        // counts its download as the first half of a load, the second being
        // a compile it doesn't do here.
        try await ModelHub.download(.supertonic3, to: root, variant: variant, progressHandler: { report in
            progress(min(0.97, report.fractionCompleted * 2 * 0.97))
        })
        try Task.checkCancellation()
        try await ModelHub.download(.supertonic3, subdirectory: "voice_styles", to: folder, progressHandler: { report in
            progress(0.97 + 0.03 * report.fractionCompleted)
        })
        try Task.checkCancellation()
    }

    /// The first load after a download: Core ML compiles the model for
    /// this Mac (7 s measured, kept by the system), and a sentence is made,
    /// timed, to see that it speaks, and quickly enough: marked ready when
    /// it took no more than half as long as the sound it made, else made
    /// again, up to `VoiceText.readyCheckTries` in all, and marked slow and
    /// said so only when every one was (`VoiceText.runsTooSlowly`), as
    /// Nemotron's is.
    /// Returns the fastest time taken.
    @discardableResult
    static func prepare() async throws -> Double {
        _ = configured
        let (manager, style) = try await load(voice: defaultVoice, ready: false)
        defer { Task { await manager.cleanup() } }
        let rate = Double(Supertonic3Constants.sampleRate)
        var took = Double.infinity, sound = 0.0
        for attempt in 1...VoiceText.readyCheckTries {
            if attempt > 1 { try await Task.sleep(for: .seconds(VoiceText.readyCheckPause)) }
            let began = Date()
            let samples = try await manager.synthesize(text: checkSentence, language: "en", style: style).samples
            took = min(took, Date().timeIntervalSince(began))
            guard !VoiceSamples.tightened(samples, rate: rate).isEmpty else { throw Failure.silent }
            sound = Double(samples.count) / rate
            let slow = VoiceText.runsTooSlowly(took: took, audio: sound)
            VoiceAudio.log.notice("voice: supertonic made \(Int((sound * 1000).rounded()), privacy: .public) ms of sound in \(Int((took * 1000).rounded()), privacy: .public) ms\(slow ? ", too slow" : "", privacy: .public) (check \(attempt, privacy: .public))")
            if !slow { break }
        }
        let slow = VoiceText.runsTooSlowly(took: took, audio: sound)
        try VoiceModels.write(slow ? .slow : .ready, at: readyMark, revision: revision)
        if slow { throw Failure.slow }
        return took
    }

    /// A sentence of the length a reply's piece usually is.
    static let checkSentence = "I can look at that now, and tell you what I find."

    /// The model loaded, and `voice`'s style: for a call. Never fetches
    /// anything: every file is there once `isReady`.
    static func load(voice: String, ready: Bool = true) async throws -> (Supertonic3Manager, Supertonic3VoiceStyle) {
        _ = configured
        if ready, !isReady { throw Failure.notReady }
        let style = try style(voice)
        let manager = Supertonic3Manager(directory: root, computeUnits: .cpuAndNeuralEngine, vectorEstimator: estimator)
        try await manager.initialize()
        // The first piece after a load is slower than the rest; made here,
        // it doesn't hold up the call's first reply.
        _ = try await manager.synthesize(text: "Ok.", language: "en", style: style)
        return (manager, style)
    }

    /// A voice's style: a small file read from the model's folder, so a
    /// voice can be changed mid-call without loading the model again.
    static func style(_ voice: String) throws -> Supertonic3VoiceStyle {
        let file = folder.appendingPathComponent(Supertonic3Voice(name: voice)?.fileName ?? Supertonic3Voice.f1.fileName)
        return try Supertonic3VoiceStyle.load(from: file)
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
            case .silent: return "made no sound"
            case .slow: return "too slow on this Mac"
            }
        }
        if let error = error as? Supertonic3Error {
            switch error {
            case .notInitialized: return "not loaded"
            case .modelFileNotFound: return "a model file is missing"
            case .corruptedModel: return "a model file wouldn't load"
            case .downloadFailed: return "download failed"
            case .unsupportedLanguage: return "language not supported"
            case .voiceStyleLoadFailed, .voiceStyleShapeMismatch: return "the voice file wouldn't load"
            case .unicodeIndexerLoadFailed, .configLoadFailed: return "a settings file wouldn't load"
            case .textTooLong: return "text too long"
            case .inferenceFailed, .invalidTensorShape: return "the model failed"
            case .emptyText: return "nothing to say"
            }
        }
        if error is URLError { return "network error" }
        return "error"
    }

    /// The samples as 100 ms buffers in the model's own format (44.1 kHz
    /// mono float), so the speaker's chunker gathers and converts them as
    /// it does Apple's.
    static func buffers(of samples: [Float]) -> [AVAudioPCMBuffer] {
        let rate = Double(Supertonic3Constants.sampleRate)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return [] }
        let size = Int(rate / 10)
        return stride(from: 0, to: samples.count, by: size).compactMap { start in
            let count = min(size, samples.count - start)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)),
                  let into = buffer.floatChannelData else { return nil }
            samples.withUnsafeBufferPointer { from in
                into[0].update(from: from.baseAddress! + start, count: count)
            }
            buffer.frameLength = AVAudioFrameCount(count)
            return buffer
        }
    }
}
