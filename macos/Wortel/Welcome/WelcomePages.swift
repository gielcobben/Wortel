import AppKit
import SwiftUI

// The welcome's three pages (`docs/decisions.md`, 2026-12-16). Each shows
// the real thing it is about, standing on its photo: the app's window with
// the sessions in its sidebar, the call card over it, and a notification
// over a session's terminal. Where sessions start and what they start with
// are both on page 1, the folder first (the owner, 2026-12-16).

// MARK: - 1. Welcome

struct WelcomeFirstPage: View {
    @Bindable var model: WelcomeModel

    var body: some View {
        WelcomePageLayout(model: model,
                          title: "Welcome to Wortel",
                          tone: "A terminal for your agents",
                          lead: "Run your agents side by side, each with a row in the sidebar. Pick the folder you keep your projects in and the agent you work with, and every new session opens there\u{00A0}with\u{00A0}it.") {
            // One card at the foot, as every page has: the start folder,
            // then the first command.
            WelcomeAgentChooser(model: model)
        } stage: {
            // The app's window, its sidebar a row a session with a dot
            // when it needs you; the first session runs the first command
            // picked under the words (the owner moved this here from the
            // folder page, 2026-12-16).
            WelcomeSessionsPicture(model: model)
        } buttons: {
            if let agent = installChoice {
                WelcomeMainButton(title: "Install \(agent.name)") { model.install(agent) }
            } else {
                WelcomeMainButton(title: "Continue", enabled: model.commandProblem == nil) { model.next() }
            }
            WelcomeQuietButton(title: "Skip") { model.skip() }
        }
    }

    /// With no agent on the Mac, the agent picked to install.
    private var installChoice: AgentInstall.Agent? {
        guard model.agentsFound == [] else { return nil }
        return AgentInstall.offered.first { $0.command == model.trimmedCommand }
    }

}

/// What new sessions start with, on page 1, at the page's foot: the
/// command itself, in the pop-up the folder page has too, the whole box
/// opening the menu over it. Picking an agent puts its command in the box.
/// Custom Command… turns the box into a field the same size, its chevrons
/// still opening the menu over the whole of it (`claude --model opus`
/// works, as in Settings). With no agent on the Mac, the agents Wortel can
/// install.
struct WelcomeAgentChooser<More: View>: View {
    @Bindable var model: WelcomeModel
    /// The card's other rows, under the agent's.
    @ViewBuilder var more: More
    @FocusState private var fieldFocused: Bool

    private var noAgent: Bool { model.agentsFound == [] }
    /// The quick look found nothing and the login shell hasn't answered.
    private var looking: Bool { model.agentsFound == nil && model.trimmedCommand.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            WelcomeGroup {
                if model.showsStartFolder {
                    WelcomeStartFolderRow(model: model)
                    WelcomeRowDivider()
                }
                if showsField {
                    field
                } else {
                    WelcomePopUp(model: model, menu: .agent, title: "First command", detail: Text(detail),
                                 titleFirst: true) {
                        if looking {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .controlSize(.mini)
                                Text("Looking")
                                    .font(.system(size: 14))
                                    .foregroundStyle(WelcomeStyle.tone)
                            }
                        } else {
                            WelcomeCommandText(command: model.trimmedCommand)
                        }
                    }
                }
                more
            }
            // Only while Continue is refused: it needs a reason.
            if let problemText {
                Text(problemText)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: .systemRed))
            }
        }
    }

    var choices: [(command: String, name: String)] {
        if noAgent {
            return AgentInstall.offered.map { ($0.command, $0.name) } + [("", "Terminal")]
        }
        let found = (model.agentsFound ?? []).prefix(5).map { ($0, WelcomeModel.displayName($0)) }
        return Array(found) + [("", "Terminal")]
    }

    func isSelected(_ command: String) -> Bool {
        if command.isEmpty { return model.trimmedCommand.isEmpty }
        return model.trimmedCommand == command
            || (AgentCommands.agent(in: model.trimmedCommand) == command && !noAgent)
    }

    /// A command typed by hand that is none of the choices, flags aside.
    private var customCommand: Bool {
        !noAgent && model.agentsFound != nil && !choices.contains { isSelected($0.command) }
    }

    private var showsField: Bool { !noAgent && (model.typesCommand || customCommand) }

    private var currentName: String {
        if let choice = choices.first(where: { isSelected($0.command) }) { return choice.name }
        return "Custom Command"
    }

    /// The menu: the agents, Terminal, and a command of your own. None
    /// while the agents are still being looked for. In the field only its
    /// chevrons open it (`clickWidth`); it opens over the whole box either
    /// way.
    var popUpMenu: WelcomeMenu? {
        guard !looking else { return nil }
        var items = choices.map { choice in
            WelcomeMenuItem(title: choice.name, selected: !showsField && isSelected(choice.command)) {
                model.typesCommand = false
                model.pick(choice.command)
            }
        }
        if !noAgent {
            items.append(.divider)
            items.append(WelcomeMenuItem(title: "Custom Command\u{2026}", selected: showsField) {
                model.focusesField = true
                model.typesCommand = true
            })
        }
        return WelcomeMenu(name: "New sessions start with", value: showsField ? "Custom Command" : currentName,
                           items: items, clickWidth: showsField ? Self.chevronsWidth : nil)
    }

    private static var chevronsWidth: CGFloat { 40 }

    /// The grey line under the row's name.
    private var detail: String {
        if looking { return "Looking on this Mac" }
        if noAgent { return "None on this Mac yet" }
        return "Runs when a session opens"
    }

    /// The command's row: its name, and a field filling the rest of it,
    /// with the menu's chevrons at its end.
    private var field: some View {
        WelcomeRow(title: "First command", detail: Text("Typed as written")) {
            HStack(spacing: 0) {
                TextField("", text: Binding(get: { model.commandDraft }, set: { model.typed($0) }),
                          prompt: Text("Plain terminal"))
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, design: .monospaced))
                    .foregroundStyle(WelcomeStyle.ink)
                    .focused($fieldFocused)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(WelcomeStyle.fog))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(fieldFocused ? WelcomeStyle.accent : WelcomeStyle.line2,
                                      lineWidth: fieldFocused ? 1.5 : 0.5))
                    .accessibilityLabel("New sessions start with")
                WelcomePopUpChevrons()
                    .frame(width: Self.chevronsWidth - WelcomeRow<EmptyView>.inset)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: 220)
        }
        .padding(.trailing, -4)
        .background(model.menuHovered == .agent ? WelcomeStyle.quiet : .clear)
        .animation(.easeOut(duration: 0.12), value: model.menuHovered)
        .welcomeMenuPlace(model, menu: .agent)
        .onAppear { takeFocus() }
        .onChange(of: model.focusesField) { _, _ in takeFocus() }
    }

    private func takeFocus() {
        guard model.focusesField else { return }
        model.focusesField = false
        fieldFocused = true
    }

    private var problemText: String? {
        switch model.commandProblem {
        case .controlCharacter: return "A command can\u{2019}t hold a Tab or a Return."
        case .tooLong: return "That is too long for one line in a shell."
        case nil: return nil
        }
    }
}

extension WelcomeAgentChooser where More == EmptyView {
    /// The chooser alone, for its menu (`WelcomeModel.menu`).
    init(model: WelcomeModel) {
        self.init(model: model) { EmptyView() }
    }
}

/// A command as the box on page 1 shows it, in the terminal's face: what
/// new sessions will type, or a plain terminal's word in grey.
struct WelcomeCommandText: View {
    let command: String

    var body: some View {
        Text(command.isEmpty ? "Plain terminal" : command)
            .font(.system(size: 14, design: command.isEmpty ? .default : .monospaced))
            .foregroundStyle(command.isEmpty ? WelcomeStyle.ink2 : WelcomeStyle.ink)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

// MARK: - 2. The voice

struct WelcomeVoicePage: View {
    @Bindable var model: WelcomeModel

    var body: some View {
        WelcomePageLayout(model: model,
                          title: "Talk to your agents",
                          tone: "Hands off the keyboard",
                          lead: "",
                          // The owner's (2026-12-30): "Everything runs
                          // locally" left out that the words go to the
                          // agent's model, as Settings and the privacy page say.
                          leadText: Text("Talk instead of type. ")
                            + Text("Your speech is turned into words on your Mac,").foregroundColor(WelcomeStyle.ink).fontWeight(.medium)
                            + Text(" and no recording is kept. The words go to your agent\u{2019}s model, just as if you typed them. Your agent answers out loud, and calls you back once\u{00A0}the\u{00A0}work\u{00A0}is\u{00A0}done.")) {
            WelcomeVoiceModels(model: model)
        } stage: {
            WelcomeVoicePicture()
        } buttons: {
            WelcomeMainButton(title: "Continue") { model.next() }
            WelcomeQuietButton(title: "Skip") { model.skip() }
        }
    }
}

/// The voice's two models, in one box drawn as page 1's field is: each
/// on a line of its own with what it does, its size and a download button,
/// which turns into a ring as it comes down and a tick once it is here.
/// Nothing has to be pressed: Continue goes on either way, and a download
/// goes on after the page has gone. The line above the box recommends them,
/// or says why one stopped.
private struct WelcomeVoiceModels: View {
    let model: WelcomeModel

    var body: some View {
        let voices = model.voiceModels
        // One sentence over the box in place of a mark on each row (the
        // owner, 2026-12-16).
        VStack(alignment: .leading, spacing: 10) {
        Text("We recommend installing these two models locally.")
            .font(.system(size: 12))
            .foregroundStyle(WelcomeStyle.tone)
        WelcomeGroup {
            ForEach(Array(voices.enumerated()), id: \.element) { index, voice in
                if index > 0 { WelcomeRowDivider() }
                WelcomeVoiceModelRow(voice: voice, row: model.voiceRow(voice), bytes: model.voiceBytes(voice),
                                     licenceLink: voice == .supertonic ? model.voiceLicenceLink : nil) {
                    model.downloadVoice(voice)
                }
            }
        }
        }
    }
}

/// One model's row: its name and what it does (Supertonic's licence,
/// which downloading it agrees to, a link at the end of that line), then
/// the size or how far, and the button, the ring or the tick. Why a
/// download stopped or waits is the row's tooltip.
private struct WelcomeVoiceModelRow: View {
    let voice: VoiceModel
    let row: WelcomeVoiceText.Row
    let bytes: Int64
    var licenceLink: String?
    let download: () -> Void

    private var detail: Text {
        let what = Text(WelcomeVoiceText.detail(voice))
        guard let licenceLink, !licenceLink.isEmpty,
              let link = try? AttributedString(markdown: "[Licence](\(licenceLink))") else { return what }
        return what + Text("  ") + Text(link).foregroundColor(WelcomeStyle.accent)
    }

    var body: some View {
        WelcomeRow(title: voice.name, detail: detail) {
            HStack(spacing: 10) {
                Text(WelcomeVoiceText.trailing(row, bytes: bytes))
                    .font(.system(size: 12))
                    .monospacedDigit()
                    .foregroundStyle(problem ? WelcomeStyle.ink : WelcomeStyle.tone)
                    .lineLimit(1)
                    .contentTransition(.numericText())
                end
                    .frame(width: 22, height: 22)
            }
        }
        .help(why ?? "")
        .animation(.easeOut(duration: 0.2), value: row)
        .accessibilityElement(children: .contain)
    }

    private var problem: Bool {
        if case .failed = row { return true }
        return false
    }

    /// Why it stopped or waits, as the tooltip says it.
    private var why: String? {
        switch row {
        case .failed(let failure): return failure.message
        case .paused: return VoiceModelText.waiting
        default: return nil
        }
    }

    @ViewBuilder private var end: some View {
        switch row {
        case .offered, .failed:
            Button(action: download) {
                Image(systemName: row == .offered ? "arrow.down.circle" : "arrow.clockwise.circle")
                    .font(.system(size: 19, weight: .regular))
                    .foregroundStyle(WelcomeStyle.accent)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(row == .offered ? "Download \(voice.name)" : "Try Again")
            .accessibilityLabel(row == .offered ? "Download \(voice.name)" : "Try downloading \(voice.name) again")
        case .queued, .settingUp, .downloading(nil):
            WelcomeSpinner(colour: WelcomeStyle.tone)
        case .downloading(let done?):
            WelcomeDownloadRing(fraction: done, waits: false)
        case .paused(let done):
            WelcomeDownloadRing(fraction: done ?? 0, waits: true)
        case .ready:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 19))
                .foregroundStyle(WelcomeStyle.accent)
                .accessibilityLabel("Downloaded")
        }
    }
}

/// A model's download as a ring, the size of the button it took the place
/// of: the accent filling a faint track from 12 o'clock, gliding between
/// counts; grey while it waits for the network.
private struct WelcomeDownloadRing: View {
    let fraction: Double
    let waits: Bool

    var body: some View {
        ZStack {
            Circle().stroke(WelcomeStyle.line2, lineWidth: 2)
            Circle()
                .trim(from: 0, to: min(max(fraction, 0.02), 1))
                .stroke(waits ? WelcomeStyle.tone : WelcomeStyle.accent,
                        style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .padding(2)
        .animation(.linear(duration: 0.5), value: fraction)
        .accessibilityElement()
        .accessibilityLabel("Downloading")
        .accessibilityValue("\(Int((min(max(fraction, 0), 1) * 100).rounded())) percent")
    }
}

/// The voice page's picture: the app's window, a session in it, and over it
/// the card a call shows, at its own size, the agent answering. The card is
/// the call's own view (`VoiceCallCardView`) on a model of its own: no
/// call, no microphone, nothing to click.
private struct WelcomeVoicePicture: View {
    var body: some View {
        WelcomeAppWindow(origin: CGPoint(x: 40, y: 40),
                         tabSymbol: "sparkle", tabTitle: "Fix the login test",
                         lines: WelcomeSession.loginTest) {
            VStack(alignment: .leading, spacing: 0) {
                WelcomeSidebarHeader(title: "my-app", chevron: true)
                WelcomeSidebarRow(name: "Fix the login test", status: .idle, selected: true)
                WelcomeSidebarRow(name: "Update the readme", status: .working)
            }
        }
        .overlay(alignment: .bottom) {
            if #available(macOS 26.0, *) {
                // As far from the photo's foot as from its sides (the owner,
                // 2026-12-16).
                WelcomeCallCardPicture()
                    .padding(.bottom, 14)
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
            .task { await play() }
    }

    /// A call as it goes: the reply spoken for about as long as it takes to
    /// say, then the card listening, then the reply again. It stood on
    /// Speaking for as long as the page was up (the owner, 2026-12-16).
    private func play() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(4.5))
            model.endClaudeLine()
            model.state = .listening
            try? await Task.sleep(for: .seconds(3.5))
            guard !Task.isCancelled else { return }
            model = Self.made()
        }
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

/// Where sessions start, page 1's first row: the start folder (Settings ▸
/// Start folder), home unless changed, with a menu of home, the folders
/// chosen and Choose Folder…. No folders read from the agents' histories
/// and nothing opened as a project (the owner, 2026-12-16).
struct WelcomeStartFolderRow: View {
    @Bindable var model: WelcomeModel

    var body: some View {
        WelcomePopUp(model: model, menu: .folder, title: "Start folder",
                     detail: Text(model.startFolder ?? NSHomeDirectory())) {
            Text(folderName)
                .font(.system(size: 14))
                .foregroundStyle(WelcomeStyle.ink)
                .lineLimit(1)
        }
    }

    /// The folder's name in the box: "Home folder" for the home folder,
    /// whose own name is the account's and reads as nothing in particular.
    private var folderName: String {
        model.startFolder.map { ($0 as NSString).lastPathComponent } ?? "Home folder"
    }

    /// The menu: home, the folders chosen, and Choose Folder….
    var popUpMenu: WelcomeMenu? {
        var items = [WelcomeMenuItem(title: "Home folder", note: NSHomeDirectory(), selected: model.startFolder == nil) {
            model.chooseStartFolder(nil)
        }]
        for path in model.folderChoices {
            items.append(WelcomeMenuItem(title: (path as NSString).lastPathComponent,
                                         note: (path as NSString).deletingLastPathComponent,
                                         selected: path == model.startFolder) {
                model.chooseStartFolder(path)
            })
        }
        items.append(.divider)
        items.append(WelcomeMenuItem(title: "Choose Folder\u{2026}") { chooseFolder() })
        return WelcomeMenu(name: "Start folder", value: folderName, items: items)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.directoryURL = URL(fileURLWithPath: model.startFolder ?? NSHomeDirectory())
        guard let window = NSApp.keyWindow else {
            if panel.runModal() == .OK, let url = panel.url { model.pickFolder(url.path) }
            return
        }
        panel.beginSheetModal(for: window) { response in
            if response == .OK, let url = panel.url { model.pickFolder(url.path) }
        }
    }
}

// MARK: - 3. Notifications

/// Knowing when an agent is done: the dot in the sidebar, and a
/// notification when you are elsewhere. Its switch only while macOS hasn't
/// been asked; the question is put as the welcome ends.
struct WelcomeFolderPage: View {
    @Bindable var model: WelcomeModel
    private var permissions: Permissions { .shared }

    var body: some View {
        WelcomePageLayout(model: model,
                          title: "Know when it\u{2019}s done",
                          tone: "Get on with something else",
                          lead: "When an agent finishes or needs an answer, its row in the sidebar gets a dot. Busy in another app? A notification tells\u{00A0}you.") {
            // The last page's card: notifications, then usage data where a
            // release asks (moved here from page 1, the owner, 2026-12-16),
            // then git where it is missing.
            if !rows.isEmpty {
                WelcomeGroup {
                    ForEach(Array(rows.enumerated()), id: \.element) { index, row in
                        if index > 0 { WelcomeRowDivider() }
                        switch row {
                        case .notifications:
                            WelcomeSwitchRow(title: "Notifications", detail: Text("When agents need you"),
                                             isOn: $model.wantsNotifications)
                        case .usageData:
                            usageData
                        case .git:
                            git
                        }
                    }
                }
            }
        } stage: {
            // The app without its sidebar: a session's terminal in the start
            // folder, and the notification it raises when its agent is done,
            // over the window's corner (the owner, 2026-12-16).
            WelcomeNotificationPicture(place: placeName, command: model.trimmedCommand)
        } buttons: {
            WelcomeMainButton(title: "Get Started") { model.next() }
        }
    }

    /// The folder's name, as the prompt in the picture shows it.
    private var placeName: String {
        model.startFolder.map { ($0 as NSString).lastPathComponent } ?? "~"
    }

    private enum Row { case notifications, usageData, git }

    /// The card's rows, each only where it has something to ask.
    private var rows: [Row] {
        var rows: [Row] = []
        if model.showsNotificationsSwitch { rows.append(.notifications) }
        if model.showsUsageData { rows.append(.usageData) }
        if permissions.developerTools == .denied { rows.append(.git) }
        return rows
    }

    /// The usage-data notice: what the ⓘ popover says on any other first
    /// launch, with its switch.
    private var usageData: some View {
        WelcomeSwitchRow(title: "Share usage data",
                         detail: Text("Never your work. ") + Text("[What is sent](https://wortel.sh/privacy)")
                            .foregroundColor(WelcomeStyle.accent),
                         rowFlips: false, isOn: $model.sharesUsageData)
    }

    /// Only when git is missing: Changes, History and worktrees need it.
    private var git: some View {
        WelcomeRow(title: "Git", detail: Text("For Changes and worktrees")) {
            Button("Install") { permissions.fixDeveloperTools() }
                .buttonStyle(WelcomePillStyle(prominent: false))
                .controlSize(.small)
        }
    }
}

// MARK: - The pictures on the photo

/// The app's window as the welcome leaves it, on page 1: the first session,
/// running the first command, over the sessions a day of work leaves, one
/// of them working and one with the dot that says it needs you.
private struct WelcomeSessionsPicture: View {
    let model: WelcomeModel

    var body: some View {
        WelcomeAppWindow(origin: CGPoint(x: 40, y: 40),
                         tabSymbol: startingSymbol,
                         tabTitle: startingName,
                         lines: startsAgent ? WelcomeSession.darkMode : [.prompt(place: placeName, command: "")],
                         scrolled: startsAgent) {
            VStack(alignment: .leading, spacing: 0) {
                WelcomeSidebarItem(symbol: startingSymbol, title: startingName, selected: true) {
                    if startsAgent { WorkingIndicator().frame(width: 14) }
                }
                WelcomeSidebarRow(name: "Fix the login test", status: .working)
                WelcomeSidebarRow(name: "Update the readme", status: .attention(.turnDone))
                WelcomeSidebarRecents()
            }
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Wortel\u{2019}s window, its sidebar a row for each agent, with \(startingName) starting.")
    }

    private var startsAgent: Bool { !model.trimmedCommand.isEmpty }
    private var startingSymbol: String { startsAgent ? "sparkle" : "terminal" }
    private var startingName: String {
        guard let first = model.trimmedCommand.split(separator: " ").first else { return "Terminal" }
        return WelcomeModel.displayName(String(first))
    }
    /// The start folder's name, as a prompt shows it.
    private var placeName: String {
        model.startFolder.map { ($0 as NSString).lastPathComponent } ?? "~"
    }
}

/// Page 3's picture: the app with its sidebar hidden, a session's terminal
/// in the start folder, and over the window's corner the notification
/// Wortel posts when its agent is done: the session's name as the title,
/// the agent's words as the body, as `postAttentionNotification` writes
/// them. It drops in a moment after the page, as a banner does.
private struct WelcomeNotificationPicture: View {
    let place: String
    let command: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            WelcomeAppWindow(origin: CGPoint(x: 40, y: 40),
                             tabSymbol: "sparkle",
                             tabTitle: "Fix the login test",
                             lines: [.prompt(place: place, command: command.isEmpty ? "claude" : command), .blank]
                                + WelcomeSession.loginTest,
                             hidesSidebar: true, scrolled: true) { EmptyView() }
            // In the top right corner, as macOS shows one, over the window
            // (the owner, 2026-12-16), sliding in from the right edge.
            WelcomeNotificationBanner(title: "Fix the login test",
                                      message: "The login test passes now. Its timeout was too short for the new\u{00A0}server.")
                .frame(width: 344)
                .frame(maxWidth: .infinity, alignment: .topTrailing)
                .padding([.top, .trailing], 14)
                .offset(x: shown || reduceMotion ? 0 : 380)
                .opacity(shown || !reduceMotion ? 1 : 0)
        }
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("A notification from Wortel over a session\u{2019}s terminal: the login test passes now.")
        .task {
            try? await Task.sleep(for: .milliseconds(250))
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(duration: 0.5, bounce: 0.15)) { shown = true }
        }
    }
}

/// A notification banner as macOS draws one: the app's icon, the title in
/// bold with when at its end, and the body under it, on glass.
private struct WelcomeNotificationBanner: View {
    let title: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 36, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(Color(nsColor: .labelColor))
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text("now")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                }
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .lineSpacing(1)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .modifier(WelcomeGlass(shape: RoundedRectangle(cornerRadius: 18, style: .continuous)))
    }
}

/// The glass macOS 26 draws a notification on; the material before it.
private struct WelcomeGlass<S: InsettableShape>: ViewModifier {
    let shape: S

    @ViewBuilder func body(content: Content) -> some View {
        if #available(macOS 26.0, *) {
            // Frosted under the glass, as a notification is, so its words
            // read over the window under it.
            content
                .background(shape.fill(.regularMaterial))
                .glassEffect(.regular, in: shape)
                .shadow(color: .black.opacity(0.14), radius: 16, x: 0, y: 8)
        } else {
            content
                .background(shape.fill(.regularMaterial))
                .overlay(shape.strokeBorder(Color(nsColor: Chrome.hairlineStrong), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.18), radius: 18, x: 0, y: 10)
        }
    }
}
