import AppKit
import SwiftUI

// The welcome's three pages (`docs/decisions.md`, 2026-12-16). Each shows
// the real thing it is about, standing on its photo: the app's own icon,
// the call card over the app's window, the folders the agents worked in.

// MARK: - 1. Welcome

struct WelcomeFirstPage: View {
    @Bindable var model: WelcomeModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The first appearance: the icon settles in the middle of the photo.
    /// Nothing waits for it.
    @State private var shown = false

    var body: some View {
        WelcomePageLayout(model: model,
                          title: "Welcome to Wortel",
                          tone: "A terminal for your agents",
                          lead: "Each agent gets a row in the sidebar, and a dot tells you which one needs you. Pick the one you work with, and every new session starts\u{00A0}with\u{00A0}it.") {
            VStack(alignment: .leading, spacing: 20) {
                WelcomeAgentChooser(model: model)
                if model.showsUsageData || model.showsNotificationsSwitch {
                    VStack(alignment: .leading, spacing: 10) {
                        if model.showsUsageData { usageData }
                        if model.showsNotificationsSwitch { notifications }
                    }
                }
            }
        } stage: {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 144, height: 144)
                .shadow(color: .black.opacity(0.28), radius: 16, x: 0, y: 12)
                .scaleEffect(shown || reduceMotion ? 1 : 0.92)
                .offset(y: shown || reduceMotion ? 0 : 8)
                .opacity(shown ? 1 : 0)
                .accessibilityHidden(true)
        } buttons: {
            if let agent = installChoice {
                WelcomeMainButton(title: "Install \(agent.name)") { model.install(agent) }
            } else {
                WelcomeMainButton(title: "Continue", enabled: model.commandProblem == nil) { model.next() }
            }
            WelcomeQuietButton(title: "Skip") { model.skip() }
        }
        .onAppear {
            withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.6)) { shown = true }
        }
    }

    /// With no agent on the Mac, the agent picked to install.
    private var installChoice: AgentInstall.Agent? {
        guard model.agentsFound == [] else { return nil }
        return AgentInstall.offered.first { $0.command == model.trimmedCommand }
    }

    /// The usage-data notice: what the ⓘ popover says on any other first
    /// launch, with its switch.
    private var usageData: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Toggle("Share usage data", isOn: $model.sharesUsageData)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            (Text("Share which features are used, never your work. ")
                .foregroundStyle(WelcomeStyle.ink2)
             + Text("[What is sent](https://wortel.sh/privacy)"))
                .font(.system(size: 12))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Notifications, drawn as the usage-data line is: on until switched
    /// off, and macOS's own question put as the welcome ends
    /// (`WelcomeModel.asksForNotifications`). The words flip the switch too.
    private var notifications: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Toggle("Send notifications", isOn: $model.wantsNotifications)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            Text("Send a notification when an agent finishes or has a question, and you\u{2019}re in another\u{00A0}app.")
                .foregroundStyle(WelcomeStyle.ink2)
                .font(.system(size: 12))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
                .onTapGesture { model.wantsNotifications.toggle() }
                .accessibilityHidden(true)
        }
    }
}

/// What new sessions start with, on page 1: the agent chosen, in a pop-up,
/// or a command typed as Settings takes one (`claude --model opus` works).
/// With no agent on the Mac, the agents Wortel can install.
struct WelcomeAgentChooser: View {
    @Bindable var model: WelcomeModel
    @FocusState private var fieldFocused: Bool

    private var noAgent: Bool { model.agentsFound == [] }
    /// The quick look found nothing and the login shell hasn't answered.
    private var looking: Bool { model.agentsFound == nil && model.trimmedCommand.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsField {
                field
            } else {
                WelcomePopUp(model: model, page: .welcome) {
                    HStack(spacing: 10) {
                        if looking {
                            ProgressView()
                                .controlSize(.small)
                                .frame(width: 20)
                            Text("Looking for agents\u{2026}")
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(WelcomeStyle.ink2)
                                .lineLimit(1)
                        } else {
                            Image(systemName: model.trimmedCommand.isEmpty ? "terminal" : "sparkle")
                                .font(.system(size: 15))
                                .foregroundStyle(WelcomeStyle.ink2)
                                .frame(width: 20)
                            Text(currentName)
                                .font(.system(size: 15, weight: .medium))
                                .foregroundStyle(WelcomeStyle.ink)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Text(model.trimmedCommand)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(WelcomeStyle.tone)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
            }
            Text(problemText ?? hint)
                .font(.system(size: 12))
                .foregroundStyle(problemText == nil ? WelcomeStyle.tone : Color(nsColor: .systemRed))
        }
    }

    private var choices: [(command: String, name: String)] {
        if noAgent {
            return AgentInstall.offered.map { ($0.command, $0.name) } + [("", "Terminal")]
        }
        let found = (model.agentsFound ?? []).prefix(5).map { ($0, WelcomeModel.displayName($0)) }
        return Array(found) + [("", "Terminal")]
    }

    private func isSelected(_ command: String) -> Bool {
        if command.isEmpty { return model.trimmedCommand.isEmpty }
        return model.trimmedCommand == command
            || (AgentCommands.agent(in: model.trimmedCommand) == command && !noAgent)
    }

    private func pick(_ command: String) {
        model.typesCommand = false
        model.pick(command)
    }

    /// A command typed by hand that is none of the choices, flags aside.
    private var customCommand: Bool {
        !noAgent && model.agentsFound != nil && !choices.contains { isSelected($0.command) }
    }

    private var showsField: Bool { !noAgent && (model.typesCommand || customCommand) }

    private var currentName: String {
        if let choice = choices.first(where: { isSelected($0.command) }) { return choice.name }
        guard let first = model.trimmedCommand.split(separator: " ").first else { return "Terminal" }
        return WelcomeModel.displayName(String(first))
    }

    /// The pop-up's menu: the agents, Terminal, and a command of your own.
    /// None while the agents are still being looked for.
    var popUpMenu: WelcomeMenu? {
        guard !looking else { return nil }
        var items = choices.map { choice in
            WelcomeMenuItem(title: choice.name, symbol: choice.command.isEmpty ? "terminal" : "sparkle",
                            selected: !showsField && isSelected(choice.command)) { pick(choice.command) }
        }
        if !noAgent {
            items.append(.divider)
            items.append(WelcomeMenuItem(title: "Custom Command\u{2026}", selected: showsField) {
                model.focusesField = true
                model.typesCommand = true
            })
        }
        return WelcomeMenu(name: "New sessions start with",
                           value: showsField ? "Custom Command" : currentName, items: items)
    }

    private var hint: String {
        if noAgent { return "No agent on this Mac yet. Pick one to install\u{00A0}it." }
        if showsField { return "Typed into each new session, as written." }
        return "Change it any time in Settings."
    }

    /// The command field, the pop-up's size, with the menu at its end.
    private var field: some View {
        HStack(spacing: 0) {
            TextField("", text: Binding(get: { model.commandDraft }, set: { model.typed($0) }),
                      prompt: Text("Leave empty for a plain terminal"))
                .textFieldStyle(.plain)
                .font(.system(size: 15, design: .monospaced))
                .foregroundStyle(WelcomeStyle.ink)
                .focused($fieldFocused)
                .padding(.leading, 14)
                .frame(maxHeight: .infinity)
                .accessibilityLabel("New sessions start with")
            WelcomePopUpChevrons()
                .frame(width: 40)
                .frame(maxHeight: .infinity)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(model.menuHovered ? WelcomeStyle.quiet : .clear)
                    .padding(4))
                .welcomeMenuPlace(model, page: .welcome)
                .accessibilityHidden(true)
        }
        .onAppear {
            guard model.focusesField else { return }
            model.focusesField = false
            fieldFocused = true
        }
        .frame(height: WelcomePopUp<EmptyView>.height)
        .background(RoundedRectangle(cornerRadius: WelcomePopUp<EmptyView>.radius, style: .continuous)
            .fill(WelcomeStyle.quiet))
        .overlay(RoundedRectangle(cornerRadius: WelcomePopUp<EmptyView>.radius, style: .continuous)
            .strokeBorder(fieldFocused ? WelcomeStyle.accent : .clear, lineWidth: 1.5))
    }

    private var problemText: String? {
        switch model.commandProblem {
        case .controlCharacter: return "A command can\u{2019}t hold a Tab or a Return."
        case .tooLong: return "That is too long for one line in a shell."
        case nil: return nil
        }
    }
}

// MARK: - 2. The voice

struct WelcomeVoicePage: View {
    @Bindable var model: WelcomeModel

    var body: some View {
        let phase = model.voicePhase
        let buttons = WelcomeVoiceText.buttons(phase, supertonicReady: model.supertonicReady)
        WelcomePageLayout(model: model,
                          title: "Talk to your agents",
                          tone: "Hands off the keyboard",
                          lead: "",
                          leadParts: [
                            .words("Press"),
                            .keys(["\u{2303}", "\u{2318}", "T"], spoken: "Control Command T"),
                            .words("and talk. Your agent answers out loud. Speech is recognised on\u{00A0}this\u{00A0}Mac."),
                          ]) {
            WelcomeVoiceDownload(model: model, phase: phase)
        } stage: {
            WelcomeVoicePicture()
        } buttons: {
            WelcomeMainButton(title: buttons.main.title) {
                switch buttons.main {
                case .download: model.downloadVoice()
                case .continue: model.next()
                }
            }
            if buttons.quiet == .hearIt {
                WelcomeHearItButton(model: model)
            } else if let quiet = buttons.quiet {
                WelcomeQuietButton(title: quiet.title) {
                    if quiet == .notNow { model.declineVoice() } else { model.downloadVoice() }
                }
            }
        }
    }
}

/// Hear It: the quiet pill, with the speaker's glyph, whose waves run while
/// the sentence plays (still with Reduce Motion), and the small turning
/// ring in its place while the model loads to make it. A press meanwhile
/// does nothing.
private struct WelcomeHearItButton: View {
    let model: WelcomeModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let state = sampleState
        Button { model.hearVoice() } label: {
            HStack(spacing: 8) {
                if state == .making {
                    WelcomeSpinner(colour: WelcomeStyle.ink)
                        .frame(width: 16)
                } else {
                    Image(systemName: "speaker.wave.2.fill")
                        .font(.system(size: 12))
                        .symbolEffect(.variableColor.iterative, isActive: state == .playing && !reduceMotion)
                        .frame(width: 16)
                        .accessibilityHidden(true)
                }
                Text(WelcomeVoiceText.Quiet.hearIt.title)
            }
            .fixedSize()
        }
        .buttonStyle(WelcomePillStyle(prominent: false))
        .accessibilityValue(state == .idle ? "" : (state == .making ? "Loading" : "Playing"))
    }

    private var sampleState: WelcomeSampleState {
        guard #available(macOS 26.0, *) else { return .idle }
        switch WelcomeVoiceSample.shared.state {
        case .idle: return .idle
        case .making: return .making
        case .playing: return .playing
        }
    }
}

/// `WelcomeVoiceSample.State`, which is macOS 26 only, for the button.
private enum WelcomeSampleState {
    case idle, making, playing
}

/// What the voice's download is doing, in one place under the paragraph:
/// before it, what Download Voice fetches and the voice's licence; once
/// pressed, a thin bar with how far and how long under it; paused or
/// stopped, why, in the bar's place or under it; done, that it is ready.
/// The words change in place, so nothing on the page moves but the bar.
private struct WelcomeVoiceDownload: View {
    let model: WelcomeModel
    let phase: VoiceSetupPhase

    var body: some View {
        let fraction = WelcomeVoiceText.bar(phase)
        VStack(alignment: .leading, spacing: 10) {
            if let fraction {
                WelcomeProgressBar(fraction: fraction, waits: WelcomeVoiceText.barWaits(phase))
                    .transition(.opacity)
            }
            Text(words)
                .font(.system(size: 13))
                .monospacedDigit()
                .foregroundStyle(strong ? WelcomeStyle.ink : WelcomeStyle.ink2)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .id(kind)
                .transition(.opacity)
        }
        .animation(.easeOut(duration: 0.2), value: kind)
    }

    /// The offer, or the line for where the download is: markdown, for the
    /// licence's link.
    private var words: AttributedString {
        let text = WelcomeVoiceText.status(phase)
            ?? WelcomeVoiceText.offer(modelsLeft: model.voiceLeft.models, bytes: model.voiceLeft.bytes,
                                      licenceLink: model.voiceLicenceLink)
        return (try? AttributedString(markdown: text)) ?? AttributedString(text)
    }

    /// A stop or the end is said in ink; how far, in grey.
    private var strong: Bool {
        switch phase {
        case .failed, .ready: return true
        case .notDownloaded, .checkingSpace, .downloading, .paused: return false
        }
    }

    /// Which kind of line it is: a change of kind cross-fades, a new count
    /// in the same line doesn't.
    private var kind: Int {
        switch phase {
        case .notDownloaded: return 0
        case .checkingSpace: return 1
        case .downloading: return 2
        case .paused: return 3
        case .failed: return 4
        case .ready: return 5
        }
    }
}

/// The download's bar: 4pt, the column's width, the accent filling a faint
/// track and gliding between counts; grey while it waits for the network.
struct WelcomeProgressBar: View {
    let fraction: Double
    let waits: Bool

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(WelcomeStyle.quiet)
                Capsule()
                    .fill(waits ? WelcomeStyle.tone : WelcomeStyle.accent)
                    .frame(width: fraction > 0 ? max(4, proxy.size.width * min(fraction, 1)) : 0)
            }
        }
        .frame(height: 4)
        .animation(.linear(duration: 0.5), value: fraction)
        .animation(.easeOut(duration: 0.2), value: waits)
        .accessibilityElement()
        .accessibilityLabel("Voice download")
        .accessibilityValue("\(Int((min(max(fraction, 0), 1) * 100).rounded())) percent")
    }
}

/// The voice page's picture: the app's window, a session in it, and over it
/// the card a call shows, at its own size, the agent answering. The card is
/// the call's own view (`VoiceCallCardView`) on a model of its own: no
/// call, no microphone, nothing to click.
private struct WelcomeVoicePicture: View {
    var body: some View {
        WelcomeAppWindow(origin: CGPoint(x: 40, y: 64),
                         tabSymbol: "sparkle", tabTitle: "Fix the login test",
                         lines: [.prompt(place: "my-app", command: "claude"),
                                 .step("Timeout raised"),
                                 .good("12 tests pass")]) {
            VStack(alignment: .leading, spacing: 0) {
                WelcomeSidebarHeader(title: "my-app", chevron: true)
                WelcomeSidebarRow(name: "Fix the login test", status: .idle, selected: true)
                WelcomeSidebarRow(name: "Update the readme", status: .working)
            }
        }
        .overlay(alignment: .bottom) {
            if #available(macOS 26.0, *) {
                WelcomeCallCardPicture()
                    .padding(.bottom, 32)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wortel\u{2019}s window, with a voice call\u{2019}s card over it: the agent answering out loud.")
    }
}

@available(macOS 26.0, *)
private struct WelcomeCallCardPicture: View {
    @State private var model = Self.made()

    var body: some View {
        // The card pads itself with its window's clear margin, for its
        // shadow, and sits at that frame's bottom left: given back here,
        // so it lines up as a card does.
        VoiceCallCardView(model: model)
            .frame(width: VoiceCallCardView.width + 2 * CardHostingView.margin, height: 260)
            .padding(-CardHostingView.margin)
            .allowsHitTesting(false)
    }

    private static func made() -> VoiceCallModel {
        let model = VoiceCallModel()
        model.title = "Fix the login test"
        model.state = .speaking
        model.shown = true
        model.claudeSaid("The login test passes now. Its timeout was too short for the new server.")
        return model
    }
}

/// A session's row as the sidebar draws it: the branch glyph a worktree
/// has, and the sidebar's own dots in the status slot.
struct WelcomeSidebarRow: View {
    enum Status {
        case idle
        case working
        case attention(AttentionKind)
    }

    let name: String
    let status: Status
    var selected = false

    var body: some View {
        WelcomeSidebarItem(symbol: "arrow.triangle.branch", title: name, selected: selected, glyphSize: 11) {
            Group {
                switch status {
                case .idle:
                    EmptyView()
                case .working:
                    WorkingIndicator()
                case .attention(let kind):
                    AttentionDot(color: SessionStatusIndicator.attentionColor(kind),
                                 motion: kind.pulses ? .pulse : .still)
                }
            }
            .frame(width: 14)
        }
    }
}

// MARK: - 3. The folder

struct WelcomeFolderPage: View {
    @Bindable var model: WelcomeModel
    private var permissions: Permissions { .shared }

    var body: some View {
        WelcomePageLayout(model: model,
                          title: "Where is your work?",
                          tone: "Pick a folder to start in",
                          lead: "Pick the folder your project is in. It gets its own place in the sidebar, and every session you start there opens in\u{00A0}that\u{00A0}folder.") {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 8) {
                    if !model.listedFolders.isEmpty { chooser }
                    Text(caption)
                        .font(.system(size: 12))
                        .foregroundStyle(WelcomeStyle.tone)
                }
                if let start = model.offeredStartFolder { startFolder(start) }
                if let missing = model.missingFolder {
                    Text("\(WelcomeModel.place(missing).name) is not there any more.")
                        .font(.system(size: 13))
                        .foregroundStyle(WelcomeStyle.ink)
                }
                if permissions.developerTools == .denied { git }
            }
        } stage: {
            // The app as Open leaves it: the folder at the top of the
            // sidebar, open on the session that starts in it with the agent
            // from page 1. Under it a second folder with work going on, so
            // the sidebar shows what it is for.
            WelcomeAppWindow(origin: CGPoint(x: 40, y: 64),
                             tabSymbol: chosen == nil ? "sparkle" : startingSymbol,
                             tabTitle: chosen == nil ? "Rename the API" : startingName,
                             lines: terminal) {
                VStack(alignment: .leading, spacing: 0) {
                    if let chosen {
                        VStack(alignment: .leading, spacing: 0) {
                            WelcomeSidebarHeader(title: chosen, chevron: true)
                            WelcomeSidebarItem(symbol: startingSymbol, title: startingName, selected: true) {
                                if startsAgent { WorkingIndicator().frame(width: 14) }
                            }
                        }
                        .id(chosen)
                        .transition(.opacity)
                        Spacer().frame(height: 14)
                    }
                    WelcomeSidebarHeader(title: chosen == "my-app" ? "site" : "my-app", chevron: true)
                    WelcomeSidebarRow(name: "Fix the login test", status: .working)
                    WelcomeSidebarRow(name: "Update the readme", status: .attention(.turnDone))
                    if chosen == nil {
                        WelcomeSidebarRow(name: "Rename the API", status: .idle, selected: true)
                    }
                    WelcomeSidebarRecents()
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(chosen.map { "Wortel's window, with \($0) in the sidebar and \(startingName) starting in it." }
                                ?? "Wortel's window, with a folder and its sessions in the sidebar.")
        } buttons: {
            if let selected = model.selectedFolder {
                WelcomeMainButton(title: "Open \(WelcomeModel.place(selected).name)") { model.openSelected() }
            } else {
                WelcomeMainButton(title: "Open Folder\u{2026}") { chooseFolder() }
            }
            WelcomeQuietButton(title: "Not Now") { model.notNow() }
        }
    }

    /// The start folder, offered beside the folder chosen: the folder it is
    /// kept in, with a switch, drawn as page 1's usage-data line is. Off
    /// until switched on. The words flip the switch too.
    private func startFolder(_ path: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Toggle("Make \(StartFolder.display(path)) your start folder", isOn: $model.makesStartFolder)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
            (Text("Make \(StartFolder.display(path)) your start folder. ")
                .foregroundStyle(WelcomeStyle.ink)
             + Text("Sessions you start outside a folder open there, not in your home\u{00A0}folder.")
                .foregroundStyle(WelcomeStyle.ink2))
                .font(.system(size: 12))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(Rectangle())
                .onTapGesture { model.makesStartFolder.toggle() }
        }
    }

    private var caption: String {
        if model.folders == nil { return "Looking in your agents' history\u{2026}" }
        if model.folders == [] { return "No folders in your agents' history yet." }
        return "From your agents' history on this Mac."
    }

    /// The chosen folder's name, as its place in the sidebar is headed.
    private var chosen: String? { model.selectedFolder.map { WelcomeModel.place($0).name } }

    /// The folder to start in: the one chosen, large, and the others in a
    /// menu, with Open Folder… at its end.
    var popUpMenu: WelcomeMenu? {
        guard !model.listedFolders.isEmpty else { return nil }
        var items = model.listedFolders.map { path in
            let listed = WelcomeModel.place(path)
            return WelcomeMenuItem(title: listed.name, note: listed.parent, symbol: "folder",
                                   selected: path == model.selectedFolder) {
                withAnimation(.easeOut(duration: 0.2)) { model.selectedFolder = path }
            }
        }
        items.append(.divider)
        items.append(WelcomeMenuItem(title: "Open Folder\u{2026}", symbol: "folder.badge.plus") { chooseFolder() })
        return WelcomeMenu(name: "Folder", value: chosen ?? "None", items: items)
    }

    private var chooser: some View {
        let place = model.selectedFolder.map { WelcomeModel.place($0) }
        return WelcomePopUp(model: model, page: .folder) {
            HStack(spacing: 10) {
                Image(systemName: "folder")
                    .font(.system(size: 15))
                    .foregroundStyle(WelcomeStyle.ink2)
                    .frame(width: 20)
                Text(place?.name ?? "Choose a Folder")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(place == nil ? WelcomeStyle.ink2 : WelcomeStyle.ink)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(place?.parent ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(WelcomeStyle.tone)
                    .lineLimit(1)
                    .truncationMode(.head)
            }
        }
    }

    /// The terminal beside the sidebar: the agent starting in the folder.
    private var terminal: [WelcomeTerminalLine] {
        guard let chosen else {
            return [.prompt(place: "my-app", command: "claude"),
                    .step("Renamed fetchUser in 6 files"),
                    .good("42 tests pass")]
        }
        return [.prompt(place: chosen, command: model.trimmedCommand)]
    }

    /// The command chosen on page 1, as the session's row will name it.
    private var startsAgent: Bool { !model.trimmedCommand.isEmpty }
    private var startingSymbol: String { startsAgent ? "sparkle" : "terminal" }
    private var startingName: String {
        guard let first = model.trimmedCommand.split(separator: " ").first else { return "Terminal" }
        return WelcomeModel.displayName(String(first))
    }

    /// Only when git is missing: Changes, History and worktrees need it.
    private var git: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Changes and worktrees need git, which comes with Apple's developer tools.")
                .font(.system(size: 13))
                .foregroundStyle(WelcomeStyle.ink2)
                .fixedSize(horizontal: false, vertical: true)
            WelcomeQuietButton(title: "Install Git") { permissions.fixDeveloperTools() }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.directoryURL = URL(fileURLWithPath: NSHomeDirectory())
        guard let window = NSApp.keyWindow else {
            if panel.runModal() == .OK, let url = panel.url { model.pickFolder(url.path) }
            return
        }
        panel.beginSheetModal(for: window) { response in
            if response == .OK, let url = panel.url { model.pickFolder(url.path) }
        }
    }
}
