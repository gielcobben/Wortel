#if DEBUG
import AVFoundation
import Speech
import SwiftUI

/// The Settings window's Voice tab: the voice call prototype's settings
/// (`VoiceSettings`), Debug-only as the call is. How it hears (the
/// recogniser, the language, the pause before it answers), how it speaks
/// (the voice, and whether it speaks up when Claude Code finishes), and what
/// it thinks with. How it speaks starts with which engine makes the voice
/// (`VoiceSpeaking`): Apple's, or Supertonic 3 once its model is fetched,
/// which the row under it offers and shows (`VoiceModelRow`). It always
/// thinks on the user's Claude subscription
/// (`VoiceBrain`). Interrupting it has no setting: it is meant to just work.
///
/// The language here is every session's default: a session keeps its own,
/// chosen on the call card's microphone (`VoiceCall.chooseLanguage`), and
/// that may be one only another recogniser hears.
///
/// Nemotron and Parakeet are downloads (`VoiceModelDownload`): choosing
/// one fetches nothing. The row under the Recogniser, while one is chosen,
/// shows its size and licence and a Download button, then how far it is
/// (`VoiceModelRow`, the same row as Supertonic's).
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
    /// The engine, Supertonic's voice and its model's download.
    private var speaking: VoiceSpeaking { .shared }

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
                // A downloaded recogniser's model: what it costs, then
                // getting it, then having it, as Supertonic's under Engine.
                if let download = VoiceModelDownload.of(kind) {
                    Hairline()
                    VoiceModelRow(recogniser: kind, download: download)
                }
                Hairline()
                MenuRow(title: "Language", note: languageNote, value: localeValue) {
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
                MenuRow(title: "Engine", note: speaking.engine.note, value: speaking.engine.name) {
                    VoiceSpeaking.engines.map { option in
                        MenuRow.Choice(title: option.name, isOn: option.id == speaking.chosenEngine) {
                            speaking.choose(option.id)
                        }
                    }
                }
                // Supertonic's model: what it costs, then getting it, then
                // having it. Absent for Apple's, which needs nothing.
                if usesSupertonic {
                    Hairline()
                    VoiceModelRow(speaking: speaking)
                }
                Hairline()
                if usesSupertonic, !supertonicVoices.isEmpty {
                    MenuRow(title: "Voice", note: "The same voice in every language.",
                            value: VoiceSpeaking.supertonicVoiceName(speaking.supertonicVoice)) { supertonicChoices }
                } else {
                    MenuRow(title: "Voice", note: appleVoiceNote, value: voiceValue) { voiceChoices }
                }
                Hairline()
                SwitchRow(title: "Say when the agent finishes",
                          note: "It always says when the agent needs you.",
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

    /// A recogniser that can't hear the default language at all moves it
    /// to the nearest it can (the Mac's, English), shown at once in the
    /// Language row: a call never fails on it. One that hears the language,
    /// in any region, leaves it alone, "as the Mac" too
    /// (`VoiceText.settingsLocale`).
    private func choose(_ option: VoiceRecogniserKind) {
        recogniser = option.rawValue
        for other in VoiceRecogniserKind.allCases where other != option { VoiceModelDownload.of(other)?.cancelDownload() }
        let kept = VoiceText.settingsLocale(locale, supported: supported[option] ?? [], mac: Locale.current.identifier)
        if kept != locale { locale = kept }
    }

    // MARK: Voice

    private var usesSupertonic: Bool { speaking.chosenEngine == VoiceSpeaking.supertonic }

    private var supertonicVoices: [VoiceSpeaking.Voice] { VoiceSpeaking.supertonicVoices(for: language) }

    /// Female 1 to 5, then Male 1 to 5. No sample is played on a pick, as
    /// Apple's voices do: that would load the model for one line.
    private var supertonicChoices: [MenuRow.Choice] {
        var choices: [MenuRow.Choice] = []
        for voice in supertonicVoices {
            if voice.id.hasPrefix("M"), choices.last.map({ !$0.title.hasPrefix("Male") }) ?? false {
                choices.append(.separator)
            }
            choices.append(MenuRow.Choice(title: voice.name, isOn: voice.id == speaking.supertonicVoice) {
                speaking.supertonicVoice = voice.id
            })
        }
        return choices
    }

    /// Apple's voices are for one language each. With Supertonic chosen
    /// and no voice of its for this language, Apple's speaks it.
    private var appleVoiceNote: String {
        if usesSupertonic { return "Supertonic has no \(name(language)), so Apple\u{2019}s voice speaks it." }
        return "For \(name(language)). More in System Settings, Accessibility, Spoken Content."
    }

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
        list.isEmpty ? Locale.current.identifier
            : VoiceText.heardAs(Locale.current.identifier, in: list, anyRegion: kind.isDownloaded)
    }

    /// Parakeet hears whichever of its languages is spoken: the one chosen
    /// says what the voice speaks (`VoiceText.parakeetScript`).
    private var languageNote: String {
        kind == .parakeet ? "What it speaks. It hears any of these, as you speak them." : "What it listens for, and speaks."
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
        // A downloaded recogniser's languages all come with its one model,
        // shown in its own row: none is fetched at a call.
        let here = kind.isDownloaded ? Set(list.map(VoiceText.localeKey)) : installed[kind] ?? []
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

/// A model the call downloads, under the row that chose it while it is the
/// one chosen: Supertonic 3's under Engine, Nemotron's or Parakeet's under
/// Recogniser.
/// Its size and licence before anything is fetched, and Download; then how
/// far it is, with Cancel; Preparing while Core ML sets it up for this Mac;
/// then Remove, which puts it in the Trash. A failure says why in the
/// line and offers Try Again, which goes on from what came down. Until it
/// is ready, a call uses Apple's. Buttons in the pop-ups' shape: 28pt, 8pt
/// corners, a field's fill and line.
@available(macOS 26.0, *)
struct VoiceModelRow: View {
    /// For VoiceOver: "Downloading Supertonic 3".
    let name: String
    let state: VoiceSpeaking.State
    let bytes: Int64
    /// One sentence on its licence, with the link in Markdown: shown before
    /// the download, and once it is here.
    let licence: String
    let download: () -> Void
    let cancel: () -> Void
    let remove: () -> Void

    init(speaking: VoiceSpeaking) {
        let link = VoiceSpeaking.engines.first { $0.id == VoiceSpeaking.supertonic }?.licenceLink
        self.init(name: "Supertonic 3", state: speaking.supertonicState, bytes: VoiceSupertonicModel.downloadBytes,
                  licence: link.map { "Its [licence](\($0.absoluteString)) rules out some uses." } ?? "",
                  download: { speaking.download() }, cancel: { speaking.cancelDownload() }, remove: { speaking.remove() })
    }

    init(recogniser kind: VoiceRecogniserKind, download: VoiceModelDownload) {
        let link = download.model.licence.absoluteString
        // Nemotron's licence allows any use; Parakeet's (CC BY 4.0) any
        // use that credits NVIDIA, which THIRD-PARTY-NOTICES.md does.
        let licence = kind == .parakeet ? "NVIDIA\u{2019}s [licence](\(link)) allows any use, with credit."
            : "NVIDIA\u{2019}s [licence](\(link)) allows any use."
        self.init(name: kind.name, state: download.state, bytes: download.model.downloadBytes, licence: licence,
                  download: { download.download() }, cancel: { download.cancelDownload() }, remove: { download.remove() })
    }

    init(name: String, state: VoiceSpeaking.State, bytes: Int64, licence: String,
         download: @escaping () -> Void, cancel: @escaping () -> Void, remove: @escaping () -> Void) {
        self.name = name
        self.state = state
        self.bytes = bytes
        self.licence = licence
        self.download = download
        self.cancel = cancel
        self.remove = remove
    }

    private var size: String { VoiceSpeaking.size(bytes) }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            label
            HStack(spacing: 8) { control }
                .frame(width: SettingsMetrics.controlWidth, alignment: .trailing)
        }
        .padding(.vertical, SettingRow.padding)
    }

    private var title: String {
        switch state {
        case .notDownloaded: "Not downloaded"
        case .downloading: "Downloading"
        case .preparing: "Preparing"
        case .ready: "Downloaded"
        case .failed: "Stopped"
        }
    }

    /// One or two short lines, the licence a link where it is shown: before
    /// the download, and once it is here.
    private var note: AttributedString {
        let text: String
        switch state {
        case .notDownloaded: text = "\(size). " + licence
        case .downloading(let done):
            text = done.map { "\(VoiceSpeaking.size(Int64($0 * Double(bytes)))) of \(size)." } ?? "Starting."
        case .preparing: text = "Setting it up for this Mac."
        case .ready: text = "\(size), on this Mac. " + licence
        case .failed(let why): text = why
        }
        return (try? AttributedString(markdown: text)) ?? AttributedString(text)
    }

    private var label: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: .labelColor))
            Text(note)
                .font(.system(size: 12))
                .foregroundStyle(Color(nsColor: isFailed ? .labelColor : .secondaryLabelColor))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var isFailed: Bool {
        if case .failed = state { return true }
        return false
    }

    @ViewBuilder private var control: some View {
        switch state {
        case .notDownloaded:
            RowButton(title: "Download", action: download)
        case .downloading(let done):
            // A bar once there is a count; a spinner, as for preparing,
            // until then: an empty bar that doesn't move reads as stuck.
            if let done {
                ProgressView(value: done)
                    .progressViewStyle(.linear)
                    .controlSize(.small)
                    .accessibilityLabel("Downloading \(name)")
            } else {
                Spinner(label: "Starting the download")
            }
            RowButton(title: "Cancel", action: cancel)
        case .preparing:
            Spinner(label: "Preparing \(name)")
        case .ready:
            RowButton(title: "Remove", action: remove)
        case .failed:
            RowButton(title: "Remove", action: remove)
            RowButton(title: "Try Again", action: download)
        }
    }
}

/// The system's small spinner, for a step with no count, at the column's end.
@available(macOS 26.0, *)
private struct Spinner: View {
    let label: String

    var body: some View {
        ProgressView()
            .progressViewStyle(.circular)
            .controlSize(.small)
            .frame(height: Chrome.controlSize)
            .accessibilityLabel(label)
    }
}

/// A button in a row of the Voice tab, the shape of the pop-ups beside it.
@available(macOS 26.0, *)
private struct RowButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: .labelColor))
                .padding(.horizontal, 12)
                .frame(minWidth: 80)
                .frame(height: Chrome.controlSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(RoundedRectangle(cornerRadius: Chrome.controlRadius, style: .continuous)
            .fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: Chrome.controlRadius, style: .continuous)
            .strokeBorder(Color(nsColor: Chrome.hairlineStrong)))
        .fixedSize()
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
        case .nemotron: "Steady, and good with Dutch and 24 other languages. Downloaded once."
        case .parakeet: "Hears Dutch and 24 other languages, telling them apart itself. Downloaded once."
        }
    }
}
#endif
