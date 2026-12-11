#if DEBUG
import AVFoundation
import Speech
import SwiftUI

/// The Settings window's Voice tab: the voice call prototype's settings
/// (`VoiceSettings`), Debug-only as the call is. What it thinks with, how it
/// sounds and listens, and when it speaks up. It always thinks on the
/// user's Claude subscription (`VoiceBrain`). Interrupting it has no
/// setting: it is meant to just work.
@available(macOS 26.0, *)
struct VoiceRows: View {
    @AppStorage(VoiceSettings.Key.model) private var model = VoiceSettings.defaultModel
    @AppStorage(VoiceSettings.Key.voice) private var voice = ""
    @AppStorage(VoiceSettings.Key.locale) private var locale = ""
    @AppStorage(VoiceSettings.Key.pause) private var pause = VoiceSettings.Pause.normal.rawValue
    @AppStorage(VoiceSettings.Key.announcesTurns) private var announcesTurns = true

    /// Asked of the speech recognizer when the tab is shown; empty until it
    /// answers, and the menu offers the Mac's own language meanwhile.
    @State private var locales: [Locale] = []

    var body: some View {
        SettingsBox {
            MenuRow(title: "Model", note: modelNote, value: modelValue) {
                VoiceSettings.models.map { option in
                    MenuRow.Choice(title: option.name, isOn: option.id == model) { model = option.id }
                }
            }
        }
        SettingsBox {
            MenuRow(title: "Voice", note: "More in System Settings, Accessibility, Spoken Content.",
                    value: voiceValue) { voiceChoices }
            Hairline()
            MenuRow(title: "Language", note: "What it listens for, and speaks.", value: localeValue) {
                localeChoices
            }
        }
        SettingsBox {
            MenuRow(title: "Pause before it answers", note: pauseNote,
                    value: VoiceSettings.Pause(rawValue: pause)?.name ?? "Normal") {
                VoiceSettings.Pause.allCases.map { option in
                    MenuRow.Choice(title: option.name, isOn: option.rawValue == pause) { pause = option.rawValue }
                }
            }
            Hairline()
            SwitchRow(title: "Say when Claude Code finishes",
                      note: "It always says when Claude Code needs you.",
                      isOn: $announcesTurns)
        }
        Text("The model, voice and language apply from the next call.")
            .font(.system(size: 12))
            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            .padding(.horizontal, 12)
            .task {
                let found = await SpeechTranscriber.supportedLocales
                locales = found.sorted { name($0) < name($1) }
            }
    }

    // MARK: Model

    private var modelValue: String { VoiceSettings.modelName(model) }

    private var modelNote: String {
        VoiceSettings.models.first { $0.id == model }?.note ?? "What the voice thinks with."
    }

    // MARK: Voice

    private var language: String {
        VoiceSettings.locale.language.languageCode?.identifier ?? "en"
    }

    private var voiceValue: String {
        if !voice.isEmpty, let chosen = AVSpeechSynthesisVoice(identifier: voice), chosen.language.hasPrefix(language) {
            return Self.label(chosen)
        }
        return "Best installed"
    }

    private var voiceChoices: [MenuRow.Choice] {
        let best = VoiceSpeaker.bestVoice(for: language)
        var choices = [MenuRow.Choice(title: "Best installed" + (best.map { " (\(Self.label($0)))" } ?? ""),
                                      isOn: voiceValue == "Best installed") { voice = "" }]
        let voices = VoiceSpeaker.voices(for: language)
        if !voices.isEmpty { choices.append(.separator) }
        for option in voices {
            choices.append(MenuRow.Choice(title: Self.label(option), isOn: option.identifier == voice) {
                voice = option.identifier
                Self.preview(option)
            })
        }
        return choices
    }

    /// "Ava, Premium" or "Daniel (United Kingdom), Enhanced": the region only
    /// when it isn't the one the menu is mostly in.
    private static func label(_ voice: AVSpeechSynthesisVoice) -> String {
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
    private static func preview(_ voice: AVSpeechSynthesisVoice) {
        previewer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: voice.language.hasPrefix("nl") ? "Hoi, zo klink ik." : "Hi, this is how I sound.")
        utterance.voice = voice
        previewer.speak(utterance)
    }

    // MARK: Language

    private func name(_ locale: Locale) -> String {
        Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }

    private var localeValue: String {
        locale.isEmpty ? "As the Mac (\(name(Locale.current)))" : name(Locale(identifier: locale))
    }

    private var localeChoices: [MenuRow.Choice] {
        var choices = [MenuRow.Choice(title: "As the Mac (\(name(Locale.current)))", isOn: locale.isEmpty) { locale = "" }]
        if !locales.isEmpty { choices.append(.separator) }
        for option in locales {
            let id = option.identifier
            choices.append(MenuRow.Choice(title: name(option), isOn: id == locale) {
                locale = id
                // A voice of another language would no longer be used.
                voice = ""
            })
        }
        return choices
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
#endif
