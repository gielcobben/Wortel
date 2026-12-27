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
        static let voice = "VoiceCallVoice"
        static let locale = "VoiceCallLocale"
        static let pause = "VoiceCallPause"
        static let announcesTurns = "VoiceCallAnnouncesTurns"
        static let showsUsed = "VoiceCallShowsUsed"
        static let recogniser = "VoiceCallRecogniser"
        /// Each session's language, by session id (`sessionLanguages`).
        static let sessionLanguages = "VoiceCallSessionLanguages"
        /// The voice chosen for each language, by language code (`voice(for:)`).
        static let voices = "VoiceCallVoices"
    }

    // MARK: The mind

    /// The agent every call thinks with, or nil for "Same as the session":
    /// the session's own agent, else the first of Claude Code, Pi, Codex, OpenCode and
    /// Gemini CLI that runs here (`VoiceMindEngine.choose`). One chosen that
    /// can't run here starts no call, never another (`VoiceMindEngine.pick`,
    /// 2026-12-15). Stored with its model in
    /// `VoiceMindStore`; the one explicit model of before agents were
    /// chosen becomes Claude Code with that model (2026-12-14).
    static var mindAgent: VoiceMindEngine? { VoiceMindStore.agent() }

    /// The chosen agent's model, or nil for the agent's own default: no
    /// model is passed. Always nil with no agent chosen.
    static var mindModel: String? { VoiceMindStore.model() }

    /// Nil goes back to "Same as the session". The model is cleared when
    /// the agent changes.
    static func setMindAgent(_ engine: VoiceMindEngine?) { VoiceMindStore.setAgent(engine) }

    /// Nil goes back to the agent's default.
    static func setMindModel(_ id: String?) { VoiceMindStore.setModel(id) }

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

    /// Whether a call that is over says what it used, its card staying a
    /// moment for it (`VoiceCallCard.over`). Off unless asked for.
    static var showsUsed: Bool { UserDefaults.standard.bool(forKey: Key.showsUsed) }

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

    /// The recogniser chosen in Settings, else the best one ready on this
    /// Mac: Nemotron once its model is down and checked at speed, Apple's
    /// speech recognition until then (`VoiceSetupRules.recogniser`,
    /// 2026-12-16). A choice made in Settings stays, Apple's too. A session
    /// in a language it doesn't hear is heard by another
    /// (`VoiceRecognition.choose`), and the Settings language stays as it is.
    static var recogniser: VoiceRecogniserKind {
        let nemotronReady: Bool
        if #available(macOS 26.0, *) { nemotronReady = VoiceNemotronModel.isReady } else { nemotronReady = false }
        return VoiceRecogniserKind(rawValue: VoiceSetupRules.recogniser(stored: storedRecogniser?.rawValue,
                                                                       nemotronReady: nemotronReady)) ?? .speech
    }

    /// The recogniser chosen in Settings, if one was.
    static var storedRecogniser: VoiceRecogniserKind? {
        UserDefaults.standard.string(forKey: Key.recogniser).flatMap(VoiceRecogniserKind.init(rawValue:))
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
