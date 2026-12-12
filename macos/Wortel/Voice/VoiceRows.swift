#if DEBUG
import AVFoundation
import Speech
import SwiftUI

/// The Settings window's Voice tab: the voice call prototype's settings
/// (`VoiceSettings`), Debug-only as the call is. How it hears (the
/// recogniser, the language, the pause before it answers), how it speaks
/// (the voice, and whether it speaks up when Claude Code finishes), and what
/// it thinks with. It always thinks on the user's Claude subscription
/// (`VoiceBrain`). Interrupting it has no setting: it is meant to just work.
///
/// The language here is every session's default: a session keeps its own,
/// chosen on the call card's microphone (`VoiceCall.chooseLanguage`), and
/// that may be one only the other recogniser hears.
@available(macOS 26.0, *)
struct VoiceRows: View {
    @AppStorage(VoiceSettings.Key.model) private var model = VoiceSettings.defaultModel
    @AppStorage(VoiceSettings.Key.recogniser) private var recogniser = VoiceRecogniserKind.speech.rawValue
    @AppStorage(VoiceSettings.Key.locale) private var locale = ""
    @AppStorage(VoiceSettings.Key.pause) private var pause = VoiceSettings.Pause.normal.rawValue
    @AppStorage(VoiceSettings.Key.announcesTurns) private var announcesTurns = true
    /// Bumped when a voice is chosen: the choices live in one dictionary in
    /// the defaults (`VoiceSettings.voices`), which `@AppStorage` can't hold.
    @State private var voicesChanged = 0

    /// Asked of each recogniser when the tab is shown: what it hears, and
    /// what of that is on this Mac. Empty until they answer, and the
    /// language menu offers the Mac's own language meanwhile.
    @State private var supported: [VoiceRecogniserKind: [String]] = [:]
    @State private var installed: [VoiceRecogniserKind: Set<String>] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "Hearing")
            SettingsBox {
                MenuRow(title: "Recogniser", note: kind.note, value: kind.name) {
                    VoiceRecogniserKind.allCases.map { option in
                        MenuRow.Choice(title: option.name, isOn: option == kind) { choose(option) }
                    }
                }
                Hairline()
                MenuRow(title: "Language", note: "What it listens for, and speaks.", value: localeValue) {
                    localeChoices
                }
                Hairline()
                MenuRow(title: "Pause before it answers", note: pauseNote,
                        value: VoiceSettings.Pause(rawValue: pause)?.name ?? "Normal") {
                    VoiceSettings.Pause.allCases.map { option in
                        MenuRow.Choice(title: option.name, isOn: option.rawValue == pause) { pause = option.rawValue }
                    }
                }
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "Speaking")
            SettingsBox {
                MenuRow(title: "Voice", note: "For \(name(language)). More in System Settings, Accessibility, Spoken Content.",
                        value: voiceValue) { voiceChoices }
                Hairline()
                SwitchRow(title: "Say when Claude Code finishes",
                          note: "It always says when Claude Code needs you.",
                          isOn: $announcesTurns)
            }
        }
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "Thinking")
            SettingsBox {
                MenuRow(title: "Model", note: modelNote, value: modelValue) {
                    VoiceSettings.models.map { option in
                        MenuRow.Choice(title: option.name, isOn: option.id == model) { model = option.id }
                    }
                }
            }
        }
        Text("These are the defaults. To give one session a language of its own, from any this Mac hears, right-click the microphone on its call\u{2019}s card. Changes here apply from the next call.")
            .font(.system(size: 12))
            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)
            .task {
                for option in VoiceRecogniserKind.allCases {
                    supported[option] = await option.supportedLocales().map(\.identifier)
                    installed[option] = Set(await option.installedLocales().map { VoiceText.localeKey($0.identifier) })
                }
            }
    }

    // MARK: Recogniser

    private var kind: VoiceRecogniserKind { VoiceRecogniserKind(rawValue: recogniser) ?? .speech }

    /// A recogniser that can't hear the default language moves it to the
    /// nearest it can (the same language elsewhere, the Mac's, English),
    /// shown at once in the Language row: a call never fails on it.
    private func choose(_ option: VoiceRecogniserKind) {
        recogniser = option.rawValue
        guard let list = supported[option], !list.isEmpty else { return }
        let wanted = locale.isEmpty ? Locale.current.identifier : locale
        if let same = VoiceText.nearestLocale(wanted, in: list, region: nil),
           VoiceText.localeKey(same) == VoiceText.localeKey(wanted) { return }
        if let nearest = VoiceText.fallbackLocale(wanted, in: list, mac: Locale.current.identifier) {
            locale = nearest
        }
    }

    // MARK: Voice

    /// The default language's code: what the voices are for.
    private var language: String {
        VoiceText.languageCode(locale.isEmpty ? Locale.current.identifier : locale)
    }

    private var chosenVoice: String? {
        _ = voicesChanged
        return VoiceSettings.voice(for: language)
    }

    private var voiceValue: String {
        if let id = chosenVoice, let chosen = AVSpeechSynthesisVoice(identifier: id), chosen.language.hasPrefix(language) {
            return Self.label(chosen)
        }
        return "Best installed"
    }

    private var voiceChoices: [MenuRow.Choice] {
        let language = self.language
        let best = VoiceSpeaker.bestVoice(for: language)
        var choices = [MenuRow.Choice(title: "Best installed" + (best.map { " (\(Self.label($0)))" } ?? ""),
                                      isOn: voiceValue == "Best installed") {
            VoiceSettings.setVoice(nil, for: language)
            voicesChanged += 1
        }]
        let voices = VoiceSpeaker.voices(for: language)
        if !voices.isEmpty { choices.append(.separator) }
        for option in voices {
            choices.append(MenuRow.Choice(title: Self.label(option), isOn: option.identifier == chosenVoice) {
                VoiceSettings.setVoice(option.identifier, for: language)
                voicesChanged += 1
                Self.preview(option)
            })
        }
        return choices
    }

    /// "Ava, Premium" or "Daniel (United Kingdom), Enhanced": the region only
    /// when it isn't the one the menu is mostly in.
    static func label(_ voice: AVSpeechSynthesisVoice) -> String {
        let quality: String
        switch voice.quality {
        case .premium: quality = "Premium"
        case .enhanced: quality = "Enhanced"
        default: quality = "Compact"
        }
        let region = Locale(identifier: voice.language).region
        let home = Locale.current.region
        let place = region.flatMap { $0 == home || $0.identifier == "US" ? nil : Locale.current.localizedString(forRegionCode: $0.identifier) }
        return "\(voice.name)\(place.map { " (\($0))" } ?? ""), \(quality)"
    }

    /// A short line in the voice just picked, so it can be heard.
    private static let previewer = AVSpeechSynthesizer()
    static func preview(_ voice: AVSpeechSynthesisVoice) {
        previewer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: voice.language.hasPrefix("nl") ? "Hoi, zo klink ik." : "Hi, this is how I sound.")
        utterance.voice = voice
        previewer.speak(utterance)
    }

    // MARK: Language

    private func name(_ identifier: String) -> String {
        Locale.current.localizedString(forIdentifier: identifier) ?? identifier
    }

    /// The chosen recogniser's languages, once known.
    private var list: [String] { supported[kind] ?? [] }

    /// The Mac's language as this recogniser hears it, if it does.
    private var macLocale: String? {
        list.isEmpty ? Locale.current.identifier : VoiceText.nearestLocale(Locale.current.identifier, in: list, region: nil)
    }

    private var localeValue: String {
        if locale.isEmpty { return "\(name(macLocale ?? Locale.current.identifier)), as the Mac" }
        return name(locale)
    }

    /// As the Mac (when this recogniser hears the Mac's language), then
    /// the languages on this Mac, then those it fetches at a call's start
    /// (the card says so while it does). Only languages it hears.
    private var localeChoices: [MenuRow.Choice] {
        var choices: [MenuRow.Choice] = []
        if macLocale != nil {
            choices.append(MenuRow.Choice(title: "\(name(macLocale ?? Locale.current.identifier)), as the Mac", isOn: locale.isEmpty) {
                locale = ""
            })
        }
        let here = installed[kind] ?? []
        let sorted = list.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
        let onMac = sorted.filter { here.contains(VoiceText.localeKey($0)) }
        let toFetch = sorted.filter { !here.contains(VoiceText.localeKey($0)) }
        func choice(_ id: String) -> MenuRow.Choice {
            MenuRow.Choice(title: name(id), isOn: VoiceText.localeKey(id) == VoiceText.localeKey(locale)) { locale = id }
        }
        if !onMac.isEmpty {
            if !choices.isEmpty { choices.append(.separator) }
            choices += onMac.map(choice)
        }
        if !toFetch.isEmpty {
            if !choices.isEmpty { choices.append(.separator) }
            choices.append(.header("Downloaded at the first call"))
            choices += toFetch.map(choice)
        }
        return choices
    }

    // MARK: Model

    private var modelValue: String { VoiceSettings.modelName(model) }

    private var modelNote: String {
        VoiceSettings.models.first { $0.id == model }?.note ?? "What the voice thinks with."
    }

    // MARK: Pause

    private var pauseNote: String {
        switch VoiceSettings.Pause(rawValue: pause) ?? .normal {
        case .short: "Answers sooner, and may cut in when you stop to think."
        case .normal: "Waits a moment after you stop talking."
        case .long: "Gives you time to think, and answers later."
        }
    }
}

/// A group's name over its box, as System Settings heads its groups: the
/// prototype's tab only, whose rows fall into what it hears, says and
/// thinks with.
@available(macOS 26.0, *)
private struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(Color(nsColor: .labelColor))
            .padding(.horizontal, 12)
            .accessibilityAddTraits(.isHeader)
    }
}

extension VoiceRecogniserKind {
    /// The Recogniser row's line for it: what it is good for.
    var note: String {
        switch self {
        case .speech: "Quick, and best with technical words. No Dutch."
        case .dictation: "More languages, Dutch among them. Weaker on technical words."
        }
    }
}
#endif
