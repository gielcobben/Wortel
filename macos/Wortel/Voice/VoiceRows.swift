import AVFoundation
import Speech
import SwiftUI

/// Settings ▸ Voice: the voice call prototype's settings (`VoiceSettings`),
/// on macOS 26 as the call is. One page, in four groups: how it hears (the
/// recogniser, the language, the pause before it answers), how it speaks
/// (the engine, the voice, and whether it speaks up when the agent
/// finishes), what it thinks with, and On this Mac: the models it has
/// downloaded, what each takes, and Move to Trash. It thinks with the agent
/// chosen, and no other; else the session's agent, or the first of Claude
/// Code, Pi, Codex, OpenCode and Gemini CLI here (`VoiceMinds.choose`), on
/// the user's own login; the one Model row holds
/// a model for each, the agent's own default unless one is chosen.
/// Interrupting it has no setting: it is meant to just work.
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
    /// The engines that can think here, once looked for, and a bump when
    /// the agent or its model is chosen: the choices are two keys read
    /// through `VoiceMindStore`, which `@AppStorage` can't hold (the model's
    /// meaning depends on the agent).
    @State private var mindEngines: [VoiceMindEngine]?
    @State private var modelsChanged = 0
    /// Empty when none was chosen: a call then hears with the best one
    /// ready here (`VoiceRows.kind`).
    @AppStorage(VoiceSettings.Key.recogniser) private var recogniser = ""
    @AppStorage(VoiceSettings.Key.locale) private var locale = ""
    @AppStorage(VoiceSettings.Key.pause) private var pause = VoiceSettings.Pause.normal.rawValue
    @AppStorage(VoiceSettings.Key.announcesTurns) private var announcesTurns = true
    @AppStorage(VoiceSettings.Key.showsUsed) private var showsUsed = false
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
    /// Speech Models in front: the row at the page's foot.
    var openModels: () -> Void = {}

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
        return parts
    }

    @ViewBuilder private var rows: some View {
        // What the page is for, and what a call uses now, before any row is
        // read; then where the words go. The call ships in a beta first.
        if SettingsCards.shown {
            VStack(alignment: .leading, spacing: 6) {
                SettingsHeader(section: .voice, sentence: SettingsSection.voice.sentence(), tag: "Beta") {
                    VoiceCallSummary(parts: summary)
                        .padding(.top, 12)
                }
                Footnote(text: Self.whereWordsGo, link: ("wortel.sh/privacy", SettingsLinks.privacy))
            }
        }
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
                MenuRow(title: "Agent", note: agentNote, value: agentValue) { agentChoices }
                Hairline()
                MenuRow(title: "Model", note: modelNote, value: modelValue) { modelChoices }
                Hairline()
                SwitchRow(title: "Show what a call used",
                          note: "Tokens and estimated cost, when it ends. Claude Code only.",
                          isOn: $showsUsed)
            }
            Text("These are the defaults. To give one session a language of its own, press the language on its call\u{2019}s card. Changes here apply from the next call.")
                .font(.system(size: 12))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.top, 2)
            // Without the card, where the words go is said here, under
            // Thinking, which is where they go.
            if !SettingsCards.shown {
                Footnote(text: Self.whereWordsGo, link: ("wortel.sh/privacy", SettingsLinks.privacy))
            }
        }
        // The downloads are managed on a page of their own; the pickers
        // above choose among them.
        SettingsGroup(title: "Downloads") {
            LinkRow(symbol: SettingsSection.models.symbol, colour: SettingsSection.models.tint,
                    title: SettingsSection.models.title, note: "Every model a call can download, and what each takes.",
                    value: totalOnMac.map { "\(VoiceModelText.size($0)) on this Mac" }) { openModels() }
        }
        Color.clear
            .frame(height: 0)
            .task {
                mindEngines = await VoiceMinds.refreshModels()
            }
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

    // MARK: The card

    /// Which recogniser a call hears with now: the chosen one once it is
    /// here, else the one of Apple's that hears the language, as a call
    /// chooses (`VoiceRecognition.choose`).
    private var hearsWith: VoiceRecogniserKind {
        guard let chosen = VoiceModel.of(kind), chosen.state != .ready else { return kind }
        let apple: [VoiceRecogniserKind] = [.speech, .dictation]
        let index = VoiceText.recogniser(for: locale.isEmpty ? Locale.current.identifier : locale, preferred: 0,
                                         supported: apple.map { supported[$0] ?? [] })
        return apple.indices.contains(index) ? apple[index] : .speech
    }

    /// What a call hears, speaks and thinks with now, and, while a model
    /// chosen isn't here, what it waits for.
    private var summary: [VoiceCallSummary.Part] {
        let supertonicHere = usesSupertonic && VoiceModel.supertonic.state == .ready
        let voice = supertonicHere ? "Supertonic 3"
            : voiceValue == "Best installed" ? "Apple\u{2019}s voice" : voiceValue.components(separatedBy: ",")[0]
        let heard = hearsWith
        return [
            .init(does: "Hears with", what: heard.name,
                  until: heard != kind ? "Until \(kind.name) is here" : nil),
            .init(does: "Speaks with", what: voice,
                  until: usesSupertonic && !supertonicHere ? "Until Supertonic 3 is here" : nil),
            .init(does: "Thinks with", what: modelValue, until: nil),
        ]
    }

    // MARK: Downloads

    /// The row under a picker for the model it chose, while it isn't here.
    private func chosenRow(_ model: VoiceModel) -> VoiceModelRowText? {
        VoiceModelText.chosenRow(model, state: model.state, downloadBytes: model.downloadBytes,
                                 licenceLink: model.licenceLink)
    }

    /// What the downloaded models take on this Mac, once measured and when
    /// there is any.
    private var totalOnMac: Int64? {
        let total = storage.bytes.values.reduce(0) { $0 + max($1, 0) }
        return total > 0 ? total : nil
    }

    /// Where the words of a call go, said once on the page.
    static let whereWordsGo = "Speech is recognised on your Mac. What you say and what the call reads from the agent go to the model of the agent the call thinks with, through your own Claude Code, Pi, Codex, OpenCode or Gemini CLI."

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

    private var kind: VoiceRecogniserKind { Self.kind(stored: recogniser) }

    /// A recogniser that can't hear the default language at all moves it
    /// to the nearest it can (the Mac's, English), shown at once in the
    /// Language row: a call never fails on it. One that hears the language,
    /// in any region, leaves it alone, "as the Mac" too
    /// (`VoiceText.settingsLocale`).
    private func choose(_ option: VoiceRecogniserKind) {
        recogniser = option.rawValue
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

    /// The chosen recogniser's languages, once known. With none chosen, a
    /// call hears a language the best one ready doesn't with one of Apple's
    /// (`VoiceRecognition.choose`), so theirs are offered too, and a
    /// language only they hear stays as it is.
    private var list: [String] {
        guard VoiceRecogniserKind(rawValue: recogniser) == nil else { return supported[kind] ?? [] }
        var seen = Set<String>()
        return ([kind, .speech, .dictation].flatMap { supported[$0] ?? [] }).filter { seen.insert(VoiceText.localeKey($0)).inserted }
    }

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
        var here = kind.isDownloaded ? Set((supported[kind] ?? []).map(VoiceText.localeKey)) : installed[kind] ?? []
        if VoiceRecogniserKind(rawValue: recogniser) == nil {
            here.formUnion(installed[.speech] ?? [])
            here.formUnion(installed[.dictation] ?? [])
        }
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

    private var agentValue: String {
        _ = modelsChanged
        return VoiceMindModels.agentValue(chosen: VoiceSettings.mindAgent)
    }

    private var agentNote: String {
        _ = modelsChanged
        let chosen = VoiceSettings.mindAgent
        return VoiceMindModels.agentNote(engines: mindEngines, chosen: chosen,
                                         problem: chosen.flatMap { VoiceMinds.problems[$0] })
    }

    /// "Same as the session", then each agent that can think here
    /// (`VoiceMindModels.agentMenu`).
    private var agentChoices: [MenuRow.Choice] {
        _ = modelsChanged
        return VoiceMindModels.agentMenu(engines: mindEngines ?? [], chosen: VoiceSettings.mindAgent).map { choice in
            MenuRow.Choice(title: choice.title, isOn: choice.isOn) {
                guard !choice.isOn else { return }
                VoiceSettings.setMindAgent(choice.id.flatMap(VoiceMindEngine.init(rawValue:)))
                // A mind kept from a call thinks with the old one: the
                // next call starts afresh (`VoiceCall.endKeptMinds`).
                VoiceCall.endKeptMinds()
                modelsChanged += 1
            }
        }
    }

    private var modelValue: String {
        _ = modelsChanged
        return VoiceMindModels.modelValue(chosen: VoiceSettings.mindAgent, stored: VoiceSettings.mindModel)
    }

    private var modelNote: String {
        _ = modelsChanged
        return VoiceSettings.mindAgent == nil ? "Each agent uses its own default model."
            : "The model the chosen agent thinks on."
    }

    /// The chosen agent's default, then its models
    /// (`VoiceMindModels.modelMenu`); with "Same as the session" only the
    /// agent's default.
    private var modelChoices: [MenuRow.Choice] {
        _ = modelsChanged
        return VoiceMindModels.modelMenu(chosen: VoiceSettings.mindAgent, lists: VoiceMinds.models,
                                         stored: VoiceSettings.mindModel).map { choice in
            MenuRow.Choice(title: choice.title, isOn: choice.isOn) {
                guard !choice.isOn else { return }
                VoiceSettings.setMindModel(choice.id)
                VoiceCall.endKeptMinds()
                modelsChanged += 1
            }
        }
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

/// Settings ▸ Speech Models: every model a call can download, here or not,
/// in one list: what each is for, its state on a tag beside its name (In
/// use unmistakable: white on the accent), its size or how far, and the
/// button that fits. The total on this Mac beside the list's name.
///
/// A page of its own rather than the foot of Voice: the Voice page is
/// already the longest, and choosing how a call hears and speaks is a
/// different errand from freeing a gigabyte. The pickers on Voice keep
/// their place and their download row while a chosen model is not here;
/// this is where all of them are seen and managed together.
@available(macOS 26.0, *)
struct VoiceModelsRows: View {
    @AppStorage(VoiceSettings.Key.recogniser) private var recogniser = ""
    private var speaking: VoiceSpeaking { .shared }
    private var storage: VoiceModelStorage { .shared }

    private var kind: VoiceRecogniserKind { VoiceRows.kind(stored: recogniser) }

    private var listed: [VoiceModelText.Listed] {
        VoiceModel.allCases.map { model in
            let chosen = model == .supertonic ? speaking.chosenEngine == VoiceSpeaking.supertonic
                : model.recogniser == kind
            // Before the first measure, one that is ready is said at its
            // download's size rather than as nothing.
            let bytes = storage.bytes[model] ?? (model.state == .ready ? model.downloadBytes : 0)
            return VoiceModelText.Listed(model: model, state: model.state, bytes: bytes,
                                         downloadBytes: model.downloadBytes, isChosen: chosen)
        }
    }

    var body: some View {
        let listed = self.listed
        let total = VoiceModelText.total(listed)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(text: "Models")
                Spacer(minLength: 8)
                Text(total > 0 ? "\(VoiceModelText.size(total)) on this Mac" : "Nothing on this Mac yet")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .padding(.trailing, 12)
            }
            SettingsBox {
                ForEach(Array(listed.enumerated()), id: \.element.model) { index, entry in
                    if index > 0 { Hairline(leading: 30) }
                    VoiceModelRow(model: entry.model,
                                  text: VoiceModelText.listRow(entry, licenceLink: entry.model.licenceLink),
                                  tile: true)
                }
            }
            Footnote(text: "Apple\u{2019}s speech recognition, dictation and voices come with macOS, and Smart Turn, which hears when you have finished, comes with Wortel. Choose which a call uses on the Voice page.")
        }
        .animation(.timingCurve(0.23, 1, 0.32, 1, duration: Motion.opening), value: listed.map(\.state.phase))
        Color.clear
            .frame(height: 0)
            .task { storage.measure() }
            // A model that came down, stopped or went to the Trash takes
            // something else on disk now.
            .onChange(of: VoiceModel.allCases.map(\.state.phase)) { storage.measure() }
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
    /// A tile before the name, saying what it is for: an ear for hearing,
    /// a waveform for speaking. In the Speech Models list.
    var tile = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            if tile {
                SettingsTile(symbol: model == .supertonic ? "waveform" : "ear.fill",
                             colour: SettingsSection.voice.tint)
                    .padding(.trailing, -2)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(text.title)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(nsColor: .labelColor))
                    if let tag = text.tag { StateTag(text: tag) }
                }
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
        // The name, its tag and its line are read once, by the combined
        // element above; the container only holds it and the buttons.
        .accessibilityElement(children: .contain)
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

/// A model's state beside its name in the Speech Models list. In use is
/// the one to find at a glance, so it is the loud one: the accent, because
/// it marks the chosen one, as the ring on Appearance's picture does, with
/// its words white or black by what can be read on it (`AccentInk`). Stopped is in the failed red on a wash of it; the rest
/// are quiet, grey on the label colour at 7%.
@available(macOS 26.0, *)
private struct StateTag: View {
    let text: String

    private var isInUse: Bool { text == VoiceModelText.Standing.inUse.label }
    private var isStopped: Bool { text == VoiceModelText.Standing.stopped.label }

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: isInUse ? .semibold : .medium))
            .foregroundStyle(isInUse ? Color(nsColor: AccentInk.onControlAccent)
                             : isStopped ? Color(nsColor: .systemRed) : Color(nsColor: .secondaryLabelColor))
            .padding(.horizontal, 6)
            .frame(height: 16)
            .background(Capsule().fill(isInUse ? Color(nsColor: .controlAccentColor)
                                       : isStopped ? Color(nsColor: .systemRed).opacity(0.12)
                                       : Color(nsColor: .labelColor).opacity(0.07)))
            .fixedSize()
    }
}

/// The Voice card's summary, in its calm form: three columns under the
/// sentence, each what it does in grey over the one a call uses now, and
/// while a chosen model is on its way, what it waits for.
@available(macOS 26.0, *)
struct VoiceCallSummary: View {
    struct Part {
        let does: String
        let what: String
        let until: String?
    }

    let parts: [Part]

    var body: some View {
        VStack(spacing: 14) {
            Hairline()
            HStack(alignment: .top, spacing: 12) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    VStack(spacing: 2) {
                        Text(part.does)
                            .font(.system(size: 11))
                            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        Text(part.what)
                            .font(.system(size: 13))
                            .foregroundStyle(Color(nsColor: .labelColor))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if let until = part.until {
                            Text(until)
                                .font(.system(size: 11))
                                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                                .lineLimit(1)
                        }
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                }
            }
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

@available(macOS 26.0, *)
extension VoiceRows {
    /// The recogniser a call hears with, as the pages show it: the one
    /// stored, else the best one ready here, followed as Nemotron's
    /// download ends (`VoiceSetupRules.recogniser`).
    @MainActor static func kind(stored: String) -> VoiceRecogniserKind {
        let stored = VoiceRecogniserKind(rawValue: stored)?.rawValue
        return VoiceRecogniserKind(rawValue: VoiceSetupRules.recogniser(
            stored: stored, nemotronReady: VoiceModelDownload.nemotron.state == .ready)) ?? .speech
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
