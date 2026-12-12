#if DEBUG
import Foundation

/// The voice call's settings, kept in the app's defaults and set in the
/// Settings window's Voice tab (`VoiceRows`), which is Debug-only as the call
/// is. Each has a default that needs no setting; the tab is for trying the
/// prototype different ways, not something a release would carry as it is.
///
/// Read when a call starts, except the pause and the announcements, which
/// are read as they are needed, so a change reaches a call in progress.
/// The language is a default: a session keeps its own, chosen on the call's
/// microphone button (`sessionLanguages`), and the voice is chosen per
/// language (`voice(for:)`).
enum VoiceSettings {
    enum Key {
        static let model = "VoiceCallModel"
        static let voice = "VoiceCallVoice"
        static let locale = "VoiceCallLocale"
        static let pause = "VoiceCallPause"
        static let announcesTurns = "VoiceCallAnnouncesTurns"
        static let recogniser = "VoiceCallRecogniser"
        /// Each session's language, by session id (`sessionLanguages`).
        static let sessionLanguages = "VoiceCallSessionLanguages"
        /// The voice chosen for each language, by language code (`voice(for:)`).
        static let voices = "VoiceCallVoices"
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

    /// The one voice chosen in Settings before voices were chosen per
    /// language (`voice(for:)`), if any: an `AVSpeechSynthesisVoice`
    /// identifier. Still counts for its own language until one is chosen
    /// for it.
    static var voice: String? {
        UserDefaults.standard.string(forKey: Key.voice).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The default language a call listens for, if one is set; otherwise
    /// the Mac's. A session's own comes first (`language(for:)`).
    static var locale: Locale {
        UserDefaults.standard.string(forKey: Key.locale).flatMap { $0.isEmpty ? nil : Locale(identifier: $0) } ?? Locale.current
    }

    // MARK: Hearing

    /// The recogniser chosen in Settings: Apple's speech recognition unless
    /// set. A session in a language it doesn't hear is heard by the other
    /// (`VoiceRecognition.choose`).
    static var recogniser: VoiceRecogniserKind {
        UserDefaults.standard.string(forKey: Key.recogniser).flatMap(VoiceRecogniserKind.init(rawValue:)) ?? .speech
    }

    /// The language each session's calls hear, by session id, as chosen on
    /// the card's microphone menu: one dictionary in the app's defaults,
    /// not the session file. A session with none hears `locale`.
    static var sessionLanguages: [String: String] {
        UserDefaults.standard.dictionary(forKey: Key.sessionLanguages) as? [String: String] ?? [:]
    }

    static func sessionLanguage(_ id: UUID) -> Locale? {
        sessionLanguages[id.uuidString].map(Locale.init(identifier:))
    }

    /// Sets a session's language, and lets go of those of sessions that
    /// are no longer anywhere (`known`: every session and archived one).
    static func setSessionLanguage(_ identifier: String?, for id: UUID, known: Set<String>?) {
        let next = VoiceText.sessionLanguages(sessionLanguages, setting: id.uuidString, to: identifier, known: known)
        UserDefaults.standard.set(next, forKey: Key.sessionLanguages)
    }

    /// The language a call with session `id` hears: its own, or the default.
    static func language(for id: UUID?) -> Locale {
        id.flatMap(sessionLanguage) ?? locale
    }

    // MARK: Speaking

    /// The voice chosen for each language ("nl", "en"), by language code:
    /// a voice picked for Dutch stays Dutch's when a call goes back to
    /// English. The one voice of before (`Key.voice`) still counts for its
    /// own language until one is chosen for it.
    static func voice(for language: String) -> String? {
        let code = VoiceText.languageCode(language)
        if let chosen = (UserDefaults.standard.dictionary(forKey: Key.voices) as? [String: String])?[code] {
            return chosen.isEmpty ? nil : chosen
        }
        return voice
    }

    /// `nil` is "Best installed" for that language.
    static func setVoice(_ id: String?, for language: String) {
        var all = UserDefaults.standard.dictionary(forKey: Key.voices) as? [String: String] ?? [:]
        all[VoiceText.languageCode(language)] = id ?? ""
        UserDefaults.standard.set(all, forKey: Key.voices)
    }
}
#endif
