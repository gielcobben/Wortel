#if DEBUG
import Foundation

/// The voice call's settings, kept in the app's defaults and set in the
/// Settings window's Voice tab (`VoiceRows`), which is Debug-only as the call
/// is. Each has a default that needs no setting; the tab is for trying the
/// prototype different ways, not something a release would carry as it is.
///
/// Read when a call starts, except the pause and the announcements, which
/// are read as they are needed, so a change reaches a call in progress.
enum VoiceSettings {
    enum Key {
        static let model = "VoiceCallModel"
        static let voice = "VoiceCallVoice"
        static let locale = "VoiceCallLocale"
        static let pause = "VoiceCallPause"
        static let announcesTurns = "VoiceCallAnnouncesTurns"
    }

    // MARK: The model

    /// The models the voice can think with, fastest first.
    struct Model {
        let id: String
        let name: String
        let note: String
    }

    static let models = [
        Model(id: "claude-haiku-5-5", name: "Claude Haiku 5.5", note: "Fastest."),
        Model(id: "claude-sonnet-5-5", name: "Claude Sonnet 5.5", note: "Quick, and stronger than Haiku."),
        Model(id: "claude-opus-5-5", name: "Claude Opus 5.5", note: "The most capable, and the slowest to answer."),
    ]
    static let defaultModel = "claude-sonnet-5-5"

    /// The voice's model: Sonnet 5.5 unless another is set.
    static var model: String {
        UserDefaults.standard.string(forKey: Key.model).flatMap { $0.isEmpty ? nil : $0 } ?? defaultModel
    }

    static func modelName(_ id: String) -> String {
        models.first { $0.id == id }?.name ?? id
    }

    // MARK: Turn taking

    /// How long a pause ends the user's turn, against the normal one
    /// (`VoiceText.pauseToEndTurn`).
    enum Pause: String, CaseIterable {
        case short, normal, long

        var scale: Double {
            switch self {
            case .short: 0.7
            case .normal: 1
            case .long: 1.5
            }
        }

        var name: String {
            switch self {
            case .short: "Short"
            case .normal: "Normal"
            case .long: "Long"
            }
        }
    }

    static var pause: Pause {
        UserDefaults.standard.string(forKey: Key.pause).flatMap(Pause.init(rawValue:)) ?? .normal
    }

    /// Whether the voice speaks up when Claude Code finishes a turn. It
    /// always does when Claude Code needs the user or stops with an error.
    static var announcesTurns: Bool {
        UserDefaults.standard.object(forKey: Key.announcesTurns) as? Bool ?? true
    }

    /// The voice chosen in Settings, if any: an `AVSpeechSynthesisVoice`
    /// identifier.
    static var voice: String? {
        UserDefaults.standard.string(forKey: Key.voice).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The language the call listens for, if one is set; otherwise the Mac's.
    static var locale: Locale {
        UserDefaults.standard.string(forKey: Key.locale).flatMap { $0.isEmpty ? nil : Locale(identifier: $0) } ?? Locale.current
    }
}
#endif
