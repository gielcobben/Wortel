#if DEBUG
import AVFAudio
import Foundation
import Observation

/// Which voice the call speaks with: the speaking engines, the one chosen
/// and its voice, and the download a voice may need, for the Voice tab's
/// Speaking section to show and change in a few lines. Debug only, as the
/// call is. Kept in the app's defaults under keys of its own.
///
/// Apple's voice is the default and needs nothing downloaded. Supertonic 3
/// may be chosen at any time; its model, about 220 MB, is fetched only when
/// the person asks for it (`download`, the Download button under the
/// engine, after its size and licence), and until it is down and prepared
/// the call speaks with Apple's voice. The defaults keys may be set from
/// the command line; the download is still asked for in Settings.
///
/// Main thread. The download runs in a task; its progress comes back to
/// main.
@available(macOS 26.0, *)
@MainActor
@Observable
final class VoiceSpeaking {
    static let shared = VoiceSpeaking()

    nonisolated static let apple = "apple"
    nonisolated static let supertonic = "supertonic-3"

    enum Key {
        /// The engine's id: "apple" or "supertonic-3".
        static let engine = "VoiceCallSpeakingEngine"
        /// The voice per engine, as `VoiceCallSpeakingVoice.<engine id>`.
        /// Apple's are chosen per language (`VoiceSettings.voice(for:)`);
        /// Supertonic's one voice speaks every language it has.
        static func voice(_ engine: String) -> String { "VoiceCallSpeakingVoice.\(engine)" }
    }

    /// A speaking engine, as a picker shows it.
    struct Engine: Identifiable, Equatable {
        let id: String
        let name: String
        /// One line, plain, no dash.
        let note: String
        /// What it downloads, or nil when it needs nothing.
        let downloadBytes: Int64?
        /// Whose it is and under what terms, for a line under the picker.
        let licence: String
        let licenceLink: URL?
    }

    static let engines: [Engine] = [
        Engine(id: apple, name: "Apple",
               note: "The voices on this Mac. Nothing to download.",
               downloadBytes: nil,
               licence: "Part of macOS.",
               licenceLink: nil),
        Engine(id: supertonic, name: "Supertonic 3",
               note: "Natural in Dutch and English. Made on this Mac.",
               downloadBytes: VoiceSupertonicModel.downloadBytes,
               licence: "Model by Supertone, converted by FluidInference. Its licence, OpenRAIL-M, rules out some uses.",
               licenceLink: URL(string: "https://huggingface.co/FluidInference/supertonic-3-coreml/blob/2b5b939dfa1bca362c5212dcafeb8aadde90b1bc/LICENSE")),
    ]

    /// A voice of an engine.
    struct Voice: Identifiable, Equatable {
        let id: String
        let name: String
    }

    /// Where a voice's download is.
    enum State: Equatable {
        case notDownloaded
        /// How far, 0 to 1, when known.
        case downloading(Double?)
        /// Down, and being loaded once so Core ML can compile it for this Mac.
        case preparing
        case ready
        /// Stopped, with why, to show. Trying again picks up where it was.
        case failed(String)
    }

    private(set) var supertonicState: State

    private var task: Task<Void, Never>?

    private init() {
        supertonicState = VoiceSupertonicModel.isReady ? .ready
            : VoiceSupertonicModel.isSlow ? .failed(VoiceModels.slowMessage) : .notDownloaded
    }

    // MARK: Choosing

    /// The engine the call speaks with: Apple's unless another was chosen.
    var chosenEngine: String {
        get {
            access(keyPath: \.chosenEngine)
            let id = UserDefaults.standard.string(forKey: Key.engine) ?? Self.apple
            return Self.engines.contains { $0.id == id } ? id : Self.apple
        }
        set {
            withMutation(keyPath: \.chosenEngine) {
                UserDefaults.standard.set(newValue, forKey: Key.engine)
            }
        }
    }

    /// Choose an engine. Leaving Supertonic stops its download, which
    /// would otherwise run on with its row gone; what came down stays.
    func choose(_ engine: String) {
        if engine != Self.supertonic { cancelDownload() }
        chosenEngine = engine
    }

    /// The chosen engine's entry.
    var engine: Engine { Self.engines.first { $0.id == chosenEngine } ?? Self.engines[0] }

    /// Supertonic's voice, F1 unless another was chosen: one for every
    /// language, as a person sounds the same in each.
    var supertonicVoice: String {
        get {
            access(keyPath: \.supertonicVoice)
            let id = UserDefaults.standard.string(forKey: Key.voice(Self.supertonic)) ?? ""
            return VoiceSupertonicModel.voices.contains(id) ? id : VoiceSupertonicModel.defaultVoice
        }
        set {
            withMutation(keyPath: \.supertonicVoice) {
                UserDefaults.standard.set(newValue, forKey: Key.voice(Self.supertonic))
            }
        }
    }

    /// Supertonic's voices, Female 1 to 5 then Male 1 to 5, or none for a
    /// language code ("en", "nl") it doesn't speak: Apple's speaks that.
    static func supertonicVoices(for language: String) -> [Voice] {
        guard VoiceSupertonicModel.language(for: VoiceText.languageCode(language)) != nil else { return [] }
        return VoiceSupertonicModel.voices.map { Voice(id: $0, name: supertonicVoiceName($0)) }
    }

    /// "F1" is "Female 1", "M3" "Male 3": the model's ten presets have no
    /// names of their own.
    static func supertonicVoiceName(_ id: String) -> String {
        let number = id.dropFirst()
        return id.hasPrefix("M") ? "Male \(number)" : "Female \(number)"
    }

    // MARK: Downloading

    /// "222 MB", as Finder counts.
    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    /// Fetch what `engine` needs, then prepare it. Again after a failure,
    /// it goes on from where it stopped. Nothing for Apple's.
    func download(_ engine: String = VoiceSpeaking.supertonic) {
        guard engine == Self.supertonic, task == nil else { return }
        switch supertonicState {
        case .notDownloaded, .failed: break
        case .downloading, .preparing, .ready: return
        }
        supertonicState = .downloading(nil)
        VoiceAudio.log.notice("voice: \(Self.supertonic, privacy: .public) download started")
        let began = Date()
        task = Task { [weak self] in
            do {
                try await VoiceSupertonicModel.download { fraction in
                    Task { @MainActor in
                        guard let self, case .downloading = self.supertonicState else { return }
                        self.supertonicState = .downloading(fraction)
                    }
                }
                self?.supertonicState = .preparing
                let downloaded = Int(Date().timeIntervalSince(began))
                VoiceAudio.log.notice("voice: \(Self.supertonic, privacy: .public) downloaded in \(downloaded, privacy: .public) s, preparing")
                try await VoiceSupertonicModel.prepare()
                let took = Int(Date().timeIntervalSince(began))
                VoiceAudio.log.notice("voice: \(Self.supertonic, privacy: .public) ready, \(took, privacy: .public) s from the download's start")
                self?.supertonicState = .ready
            } catch {
                let reason = VoiceSupertonicModel.reason(error)
                VoiceAudio.log.error("voice: \(Self.supertonic, privacy: .public) download stopped (\(reason, privacy: .public))")
                self?.supertonicState = error is CancellationError || Task.isCancelled
                    ? .notDownloaded : .failed(Self.failureMessage(error))
            }
            self?.task = nil
        }
    }

    /// Stop a download under way. What came down stays, for the next try.
    func cancelDownload(_ engine: String = VoiceSpeaking.supertonic) {
        guard engine == Self.supertonic else { return }
        task?.cancel()
    }

    /// Put `engine`'s files in the Trash: chosen by the person, and kept
    /// there rather than deleted, as everything Wortel removes for them.
    /// Its voice goes back to Apple's if it was the chosen one.
    func remove(_ engine: String = VoiceSpeaking.supertonic) {
        guard engine == Self.supertonic else { return }
        task?.cancel()
        task = nil
        let folder = VoiceSupertonicModel.folder
        if FileManager.default.fileExists(atPath: folder.path) {
            do {
                try FileManager.default.trashItem(at: folder, resultingItemURL: nil)
            } catch {
                VoiceAudio.log.error("voice: \(Self.supertonic, privacy: .public) couldn't be put in the Trash")
                supertonicState = .failed("Its files couldn\u{2019}t be moved to the Trash.")
                return
            }
        }
        VoiceAudio.log.notice("voice: \(Self.supertonic, privacy: .public) removed")
        supertonicState = .notDownloaded
    }

    private static func failureMessage(_ error: Error) -> String {
        if case VoiceSupertonicModel.Failure.slow = error { return VoiceModels.slowMessage }
        if error is URLError || VoiceSupertonicModel.reason(error) == "download failed" {
            return "Check the connection, then try again."
        }
        return "It couldn\u{2019}t be set up on this Mac. Try again, or remove it."
    }

    // MARK: A call

    /// The engine a call starting now speaks with besides Apple's, loading
    /// off main as the call connects; nil when it is Apple's alone. Chosen
    /// and not downloaded, nothing is fetched: Apple's voice speaks, and
    /// the download waits for the person to ask for it in Settings.
    func engineForCall() -> VoiceSupertonicEngine? {
        guard chosenEngine == Self.supertonic else { return nil }
        switch supertonicState {
        case .ready:
            let engine = VoiceSupertonicEngine(voice: supertonicVoice)
            engine.load()
            return engine
        case .notDownloaded, .failed:
            VoiceAudio.log.notice("voice: \(Self.supertonic, privacy: .public) chosen and not downloaded, Apple's voice speaks this call")
            return nil
        case .downloading, .preparing:
            VoiceAudio.log.notice("voice: \(Self.supertonic, privacy: .public) still downloading, Apple's voice speaks this call")
            return nil
        }
    }
}
#endif
