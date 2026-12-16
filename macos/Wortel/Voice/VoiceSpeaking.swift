import AVFAudio
import Foundation
import Observation

/// Which voice the call speaks with: the speaking engines, the one chosen
/// and its voice, and the download a voice may need, for the Voice tab's
/// Speaking section to show and change in a few lines. Kept in the app's defaults under keys of its own.
///
/// With no engine chosen, a call speaks with the best one ready on this
/// Mac: Supertonic 3 once its model is down and checked at speed, Apple's
/// until then (`VoiceSetupRules.engine`, 2026-12-16). A choice made in
/// Settings stays, Apple's too. Supertonic's model, about 220 MB, is
/// fetched only when the person asks for it (the welcome's Download Voice,
/// or the Download button under the engine, after its size and licence),
/// and until it is down and prepared the call speaks with Apple's voice.
/// The defaults keys may be set from the command line; the download is
/// still asked for.
///
/// Main thread. The download is `VoiceModelDownload.supertonic`'s.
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

    /// Where a voice's download is: the recognisers' states too
    /// (`VoiceModelText`).
    typealias State = VoiceModelState

    var supertonicState: State { VoiceModelDownload.supertonic.state }

    private init() {}

    // MARK: Choosing

    /// The engine the call speaks with: the one chosen, else the best one
    /// ready here (`VoiceSetupRules.engine`).
    var chosenEngine: String {
        get {
            access(keyPath: \.chosenEngine)
            let stored = UserDefaults.standard.string(forKey: Key.engine).flatMap { id in
                Self.engines.contains { $0.id == id } ? id : nil
            }
            return VoiceSetupRules.engine(stored: stored, supertonicReady: supertonicState == .ready)
        }
        set {
            withMutation(keyPath: \.chosenEngine) {
                UserDefaults.standard.set(newValue, forKey: Key.engine)
            }
        }
    }

    /// Choose an engine. A download under way goes on: Speech Models
    /// shows it, and the voice's setup may be fetching it.
    func choose(_ engine: String) {
        chosenEngine = engine
    }

    /// The chosen engine's entry.
    var engine: Engine { Self.engines.first { $0.id == chosenEngine } ?? Self.engines[0] }

    /// Supertonic's voice, F4 unless another was chosen: one for every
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
        case .downloading, .waiting, .preparing:
            VoiceAudio.log.notice("voice: \(Self.supertonic, privacy: .public) still downloading, Apple's voice speaks this call")
            return nil
        }
    }
}
