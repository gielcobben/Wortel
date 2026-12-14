import Foundation

/// The voice call's settings, kept in the app's defaults and set in the
/// Settings window's Voice tab (`VoiceRows`), on macOS 26 as the call is.
/// Each has a default that needs no setting; the tab is for trying the
/// call different ways, and ships with it in betas (2026-12-14).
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

    /// Where each engine's model is kept (`VoiceMindEngine`). Claude Code's
    /// is the key the one model of before was kept under, so a model the
    /// user chose then (a Claude id such as "claude-opus-5-5") is still
    /// theirs; one never chosen was never written, and is now Claude Code's
    /// own default rather than Sonnet (2026-12-14).
    static func modelKey(_ engine: VoiceMindEngine) -> String {
        engine == .claude ? Key.model : "\(Key.model).\(engine.rawValue)"
    }

    /// The model a call on `engine` asks for, or nil for the agent's own
    /// default: no model is passed.
    static func model(for engine: VoiceMindEngine) -> String? {
        UserDefaults.standard.string(forKey: modelKey(engine)).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// Nil goes back to the agent's default.
    static func setModel(_ id: String?, for engine: VoiceMindEngine) {
        if let id, !id.isEmpty {
            UserDefaults.standard.set(id, forKey: modelKey(engine))
        } else {
            UserDefaults.standard.removeObject(forKey: modelKey(engine))
        }
    }

    /// Every engine's model that is set.
    static var models: [VoiceMindEngine: String] {
        var all: [VoiceMindEngine: String] = [:]
        for engine in VoiceMindEngine.allCases { all[engine] = model(for: engine) }
        return all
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
