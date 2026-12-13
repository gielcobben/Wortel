import AVFoundation
import Speech
import SwiftUI

/// Settings ▸ Voice: the voice call prototype's settings (`VoiceSettings`),
/// on macOS 26 as the call is. One page, in four groups: how it hears (the
/// recogniser, the language, the pause before it answers), how it speaks
/// (the engine, the voice, and whether it speaks up when the agent
/// finishes), what it thinks with, and On this Mac: the models it has
/// downloaded, what each takes, and Move to Trash. It always thinks on the
/// user's Claude subscription (`VoiceBrain`). Interrupting it has no
/// setting: it is meant to just work.
///
/// The language here is every session's default: a session keeps its own,
/// chosen on the call card's language (`VoiceCall.chooseLanguage`), and
/// that may be one only another recogniser hears.
///
/// Nemotron, Parakeet and Supertonic 3 are downloads (`VoiceModelDownload`,
/// `VoiceSpeaking`): choosing one fetches nothing. While the one chosen is
/// not here, a row under its picker says what it costs and offers Download,
/// then how far it is; the picker's line says what a call uses meanwhile.
/// Once it is here it moves to On this Mac (`VoiceModelText`).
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
    private var storage: VoiceModelStorage { .shared }

    /// Asked of each recogniser when the page is shown: what it hears, and
    /// what of that is on this Mac. Empty until they answer, and the
    /// language menu offers the Mac's own language meanwhile.
    @State private var supported: [VoiceRecogniserKind: [String]] = [:]
    @State private var installed: [VoiceRecogniserKind: Set<String>] = [:]

    var body: some View {
        Group { rows }
            // A row coming or going (a download done, a model chosen or put
            // in the Trash) opens and closes as a pane does, by the app's
            // clock; a bar moving along is not a row coming or going.
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: Motion.opening), value: shape)
    }

    /// Which rows are on the page, and nothing that changes inside one.
    private var shape: [String] {
        var parts = [kind.rawValue, speaking.chosenEngine]
        if let chosen = VoiceModel.of(kind), chosenRow(chosen) != nil { parts.append("under-\(chosen.rawValue)") }
        if usesSupertonic, chosenRow(.supertonic) != nil { parts.append("under-supertonic") }
        parts += stored.map { "stored-\($0.model.rawValue)" }
        return parts
    }

    @ViewBuilder private var rows: some View {
        VStack(alignment: .leading, spacing: 6) {
            SectionTitle(text: "Hearing")
            SettingsBox {
                MenuRow(title: "Recogniser", note: recogniserNote, value: kind.name) {
                    VoiceRecogniserKind.allCases.map { option in
                        MenuRow.Choice(title: option.name, isOn: option == kind) { choose(option) }
                    }
                }
                // The chosen model's download, until it is here.
                if let chosen = VoiceModel.of(kind), let row = chosenRow(chosen) {
                    Hairline()
                    VoiceModelRow(model: chosen, text: row)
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
                MenuRow(title: "Engine", note: engineNote, value: speaking.engine.name) {
                    VoiceSpeaking.engines.map { option in
                        MenuRow.Choice(title: option.name, isOn: option.id == speaking.chosenEngine) {
                            speaking.choose(option.id)
                        }
                    }
                }
                // Supertonic's model, until it is here. Apple's needs nothing.
                if usesSupertonic, let row = chosenRow(.supertonic) {
                    Hairline()
                    VoiceModelRow(model: .supertonic, text: row)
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
            Text("These are the defaults. To give one session a language of its own, press the language on its call\u{2019}s card. Changes here apply from the next call.")
                .font(.system(size: 12))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.top, 2)
        }
        // What the downloads take, and the way to give it back. Absent
        // while nothing is here.
        if !stored.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                // Apart from the note above it, which is about the defaults.
                SectionTitle(text: "On this Mac")
                    .padding(.top, 8)
                SettingsBox {
                    ForEach(Array(stored.enumerated()), id: \.element.model) { index, entry in
                        if index > 0 { Hairline() }
                        VoiceModelRow(model: entry.model,
                                      text: VoiceModelText.storedRow(entry, licenceLink: entry.model.licenceLink))
                    }
                }
            }
        }
        Color.clear
            .frame(height: 0)
            .task {
                storage.measure()
                for option in VoiceRecogniserKind.allCases {
                    supported[option] = await option.supportedLocales().map(\.identifier)
                    installed[option] = Set(await option.installedLocales().map { VoiceText.localeKey($0.identifier) })
                }
            }
            // A model that came down, stopped or went to the Trash takes
            // something else on disk now. Not on every step of a download's
            // bar: its phase, not how far.
            .onChange(of: VoiceModel.allCases.map(\.state.phase)) { storage.measure() }
    }

    // MARK: Downloads

    /// The row under a picker for the model it chose, while it isn't here.
    private func chosenRow(_ model: VoiceModel) -> VoiceModelRowText? {
        VoiceModelText.chosenRow(model, state: model.state, downloadBytes: model.downloadBytes,
                                 licenceLink: model.licenceLink)
    }

    /// The models On this Mac lists.
    private var stored: [VoiceModelText.Stored] {
        VoiceModelText.stored(VoiceModel.allCases.map { model in
            let chosen = model == .supertonic ? usesSupertonic : model.recogniser == kind
            // Before the first measure, one that is ready is said at its
            // download's size rather than as nothing.
            let bytes = storage.bytes[model] ?? (model.state == .ready ? model.downloadBytes : 0)
            return VoiceModelText.Stored(model: model, state: model.state, bytes: bytes, isChosen: chosen)
        })
    }

    /// The recogniser's line, and while its model isn't here, what a call
    /// hears with instead: the first of Apple's two that hears the default
    /// language, as a call chooses (`VoiceRecognition.choose`).
    private var recogniserNote: String {
        guard let chosen = VoiceModel.of(kind), chosen.state != .ready else { return kind.note }
        let apple: [VoiceRecogniserKind] = [.speech, .dictation]
        let index = VoiceText.recogniser(for: locale.isEmpty ? Locale.current.identifier : locale, preferred: 0,
                                         supported: apple.map { supported[$0] ?? [] })
        let instead = apple.indices.contains(index) ? apple[index] : .speech
        return kind.note + " " + VoiceModelText.untilHere(hears: instead.inSentence)
    }

    /// The engine's line, and while Supertonic's model isn't here, that
    /// Apple's voice speaks meanwhile.
    private var engineNote: String {
        guard usesSupertonic, VoiceModel.supertonic.state != .ready else { return speaking.engine.note }
        return speaking.engine.note + " " + VoiceModelText.untilHere(speaks: "Apple\u{2019}s voice")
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

/// A model the call downloads, by its name: under the picker that chose
/// it while it isn't here, and under On this Mac once it is (or while what
/// came down of it is left). What it says in each state is
/// `VoiceModelText`'s; this draws it: the name and its lines on the left,
/// the licence a link, and on the controls' column a bar or a spinner and
/// buttons in the pop-ups' shape (28pt, 8pt corners, a field's fill and
/// line). A failure's reason is in the label colour.
@available(macOS 26.0, *)
struct VoiceModelRow: View {
    let model: VoiceModel
    let text: VoiceModelRowText

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(text.title)
                    .font(.system(size: 13))
                    .foregroundStyle(Color(nsColor: .labelColor))
                Text((try? AttributedString(markdown: text.note,
                                            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
                     ?? AttributedString(text.note))
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: text.isProblem ? .labelColor : .secondaryLabelColor))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            // On the controls' column, ending on its edge. A bar fills the
            // column; buttons alone take their own width, and the name's
            // lines have the rest, as a switch's row does.
            HStack(spacing: 8) {
                ForEach(Array(text.controls.enumerated()), id: \.offset) { _, control in
                    view(for: control)
                }
            }
            .frame(width: hasBar ? SettingsMetrics.controlWidth : nil, alignment: .trailing)
            .fixedSize(horizontal: !hasBar, vertical: false)
        }
        .padding(.vertical, SettingRow.padding)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(text.title)
    }

    private var hasBar: Bool {
        text.controls.contains { if case .progress = $0 { true } else { false } }
    }

    @ViewBuilder private func view(for control: VoiceModelControl) -> some View {
        switch control {
        case .progress(let done):
            ProgressView(value: done)
                .progressViewStyle(.linear)
                .controlSize(.small)
                .accessibilityLabel("Downloading \(model.name)")
        case .spinner:
            Spinner(label: text.controls.contains(.cancel) ? "Starting to download \(model.name)"
                                                            : "Setting up \(model.name)")
        case .download:
            RowButton(title: "Download", spoken: "Download \(model.name)") { model.download() }
        case .cancel:
            RowButton(title: "Cancel", spoken: "Cancel downloading \(model.name)") { model.cancelDownload() }
        case .tryAgain:
            RowButton(title: "Try Again", spoken: "Try downloading \(model.name) again") { model.download() }
        case .moveToTrash:
            RowButton(title: "Move to Trash", spoken: "Move \(model.name) to the Trash") { model.moveToTrash() }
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

/// A button in a row of the Voice page, the shape of the pop-ups beside it.
@available(macOS 26.0, *)
private struct RowButton: View {
    let title: String
    /// What VoiceOver says: the button's words with the model's name.
    var spoken: String? = nil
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
        .accessibilityLabel(spoken ?? title)
    }
}

/// A group's name over its box, as System Settings heads its groups: the
/// Voice page's, whose rows fall into what it hears, says and thinks with,
/// and what of it is on this Mac.
@available(macOS 26.0, *)
struct SectionTitle: View {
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
        case .nemotron: "Steady, and good with Dutch and 24 other languages."
        case .parakeet: "Hears Dutch and 24 other languages, telling them apart itself."
        }
    }
}
