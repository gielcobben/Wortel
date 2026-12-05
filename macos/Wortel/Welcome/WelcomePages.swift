import AppKit
import SwiftUI

// The welcome's five pages. Each shows the real thing it is about, standing
// on its photo: the app's own icon, the agents on this Mac, sidebar rows with
// the dots the sidebar draws, the skill and what it lets an agent do, the
// folders the agents worked in.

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
                          lead: "Each agent gets a row in the sidebar, and a dot tells you which one needs you. Answer a few questions and your agent is running in\u{00A0}your\u{00A0}folder.") {
            if model.showsUsageData { usageData }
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
            WelcomeMainButton(title: "Continue") { model.next() }
            WelcomeQuietButton(title: "Skip") { model.skip() }
        }
        .onAppear {
            withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.6)) { shown = true }
        }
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
}

// MARK: - 2. The agent

struct WelcomeAgentPage: View {
    @Bindable var model: WelcomeModel
    @FocusState private var fieldFocused: Bool
    /// The chosen row's pill, so it glides from one agent to the next.
    @Namespace private var pill

    private var noAgent: Bool { model.agentsFound == [] }

    var body: some View {
        WelcomePageLayout(model: model,
                          title: noAgent ? "First, an agent" : "Which agent do you use?",
                          tone: noAgent ? "Pick one to install" : "Every new session starts it",
                          lead: noAgent
                            ? "Pick one, and its own install command is typed into a terminal for you to read and run. This page comes back when it\u{00A0}is\u{00A0}done."
                            : "",
                          leadParts: noAgent ? nil : [
                            .words("Pick the agent you work with, and every new session opens with it already running."),
                            .keys(["\u{2318}", "N"], spoken: "Command N"),
                            .words("starts one, and"),
                            .keys(["\u{2303}", "\u{2318}", "N"], spoken: "Control Command N"),
                            .words("gives you a plain terminal\u{00A0}instead."),
                          ]) {
            chooser
        } stage: {
            WelcomeCardBox {
                VStack(alignment: .leading, spacing: 0) {
                    WelcomeSidebarHeader(title: noAgent ? "To install" : "On this Mac")
                    if model.agentsFound == nil {
                        ProgressView().controlSize(.small)
                            .frame(maxWidth: .infinity)
                            .frame(height: 120)
                    } else {
                        ForEach(choices, id: \.command) { choice in
                            WelcomeSidebarItem(symbol: choice.command.isEmpty ? "terminal" : "sparkle",
                                               title: choice.name,
                                               selected: isSelected(choice.command),
                                               pill: pill,
                                               pick: { pick(choice.command) }) {
                                WelcomeSidebarNote(text: choice.command.isEmpty ? "No command" : choice.command,
                                                   mono: !choice.command.isEmpty)
                            }
                        }
                    }
                }
            }
        } buttons: {
            if noAgent, let agent = installChoice {
                WelcomeMainButton(title: "Install \(agent.name)") { model.install(agent) }
            } else {
                WelcomeMainButton(title: "Continue", enabled: model.commandProblem == nil) { model.next() }
            }
            WelcomeQuietButton(title: "Not Now") { model.skipAgent() }
        }
    }

    /// With no agent on the Mac, the agent picked to install.
    private var installChoice: AgentInstall.Agent? {
        AgentInstall.offered.first { $0.command == model.trimmedCommand }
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

    /// The pill on the photo glides to the one picked, from the card or
    /// from the pop-up.
    private func pick(_ command: String) {
        model.typesCommand = false
        withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.28)) { model.pick(command) }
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
    var popUpMenu: WelcomeMenu {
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

    /// What new sessions start with: the agent chosen, in a pop-up, or a
    /// command typed as Settings takes one (`claude --model opus` works).
    private var chooser: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsField {
                field
            } else {
                WelcomePopUp(model: model, page: .agent) {
                    HStack(spacing: 10) {
                        Image(systemName: model.trimmedCommand.isEmpty ? "terminal" : "sparkle")
                            .font(.system(size: 15))
                            .foregroundStyle(WelcomeStyle.ink2)
                            .frame(width: 20)
                        Text(currentName)
                            .font(.system(size: 15, weight: .medium))
                            .foregroundStyle(WelcomeStyle.ink)
                            .lineLimit(1)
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

    private var hint: String {
        if noAgent { return "Or pick Terminal, and add an agent later in Settings." }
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
                .welcomeMenuPlace(model, page: .agent)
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
        case .controlCharacter: return "A command can't hold a Tab or a Return."
        case .tooLong: return "That is too long for one line in a shell."
        case nil: return nil
        }
    }
}

// MARK: - 3. Notifications

struct WelcomeNotificationsPage: View {
    @Bindable var model: WelcomeModel

    var body: some View {
        WelcomePageLayout(model: model,
                          title: "Know when one needs you",
                          tone: "A dot, and then a banner",
                          lead: "When an agent finishes or has a question, its row gets a dot. If you are in another app, a notification tells you too. Never for an answer you have already\u{00A0}read.") {
            if let line = stateLine {
                Text(line)
                    .font(.system(size: 13))
                    .foregroundStyle(WelcomeStyle.ink)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
        } stage: {
            // The one waiting on you is not the one selected: Wortel sends
            // no banner for the session you are looking at.
            // Kept to what the page says, after five rows, three terminal
            // lines and Recents read as busy (2026-12-05): one with a
            // question, one that finished, and the one you are in.
            WelcomeAppWindow(origin: CGPoint(x: 40, y: 120),
                             tabSymbol: "sparkle", tabTitle: "Bump the version",
                             lines: [.prompt(place: "my-app", command: "claude")]) {
                VStack(alignment: .leading, spacing: 0) {
                    WelcomeSidebarHeader(title: "my-app", chevron: true)
                    WelcomeSidebarRow(name: "Update the readme", status: .attention(.needsInput))
                    WelcomeSidebarRow(name: "Rename the API", status: .attention(.turnDone))
                    WelcomeSidebarRow(name: "Bump the version", status: .idle, selected: true)
                }
            }
            .overlay(alignment: .topTrailing) {
                WelcomeBanner(model: model, title: "Update the readme",
                              message: "Should I also add the new flags to the changelog?")
                    .padding(12)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Wortel's window with three sessions, one waiting on you, and its notification.")
        } buttons: {
            switch model.notifications {
            case .notAsked, .unknown:
                WelcomeMainButton(title: "Allow Notifications", busy: model.askingNotifications) {
                    model.allowNotifications()
                }
                WelcomeQuietButton(title: "Not Now") { model.next() }
            case .granted:
                WelcomeMainButton(title: "Continue") { model.next() }
                WelcomeQuietButton(title: model.testSent ? "Send Another" : "Send a Test") { model.sendTest() }
            case .denied:
                WelcomeMainButton(title: "Continue") { model.next() }
                WelcomeQuietButton(title: "Open System Settings") { model.allowNotifications() }
            }
        }
    }

    private var stateLine: String? {
        switch model.notifications {
        case .granted:
            return model.testSent ? "That banner is what an agent waiting on you looks like."
                : "Notifications are on."
        case .denied:
            return "Notifications are off for Wortel in System Settings. The dots still show."
        case .notAsked, .unknown:
            return nil
        }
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

// MARK: - 4. The skill

struct WelcomeSkillPage: View {
    @Bindable var model: WelcomeModel

    var body: some View {
        WelcomePageLayout(model: model,
                          title: "Let your agent use Wortel",
                          tone: "One skill teaches it how",
                          lead: "Your agent can work Wortel by itself with the `wortel` command: open a terminal, start another agent, tell you when it is done. A skill is a short file that teaches\u{00A0}it\u{00A0}how.") {
            Text(detail)
                .font(.system(size: 13))
                .foregroundStyle(model.skill == .installed ? WelcomeStyle.ink : WelcomeStyle.ink2)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        } stage: {
            WelcomeCardBox {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 0) {
                        WelcomeSidebarHeader(title: "The wortel skill")
                        Spacer(minLength: 8)
                        if model.skill == .installed {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(WelcomeStyle.accent)
                                .padding(.trailing, 10)
                                .accessibilityLabel("Installed")
                        }
                    }
                    WelcomeSidebarItem(symbol: "rectangle.split.2x1", title: "Open a terminal beside itself") { EmptyView() }
                    WelcomeSidebarItem(symbol: "plus", title: "Start another agent") { EmptyView() }
                    WelcomeSidebarItem(symbol: "bell", title: "Tell you when it is done") { EmptyView() }
                    Rectangle().fill(Color(nsColor: Chrome.hairline)).frame(height: 1)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                    VStack(alignment: .leading, spacing: 4) {
                        WelcomeSidebarNote(text: "~/.claude/skills/wortel", mono: true)
                        WelcomeSidebarNote(text: "~/.agents/skills/wortel", mono: true)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                }
            }
        } buttons: {
            switch model.skill {
            case .offered, .claudeHasIt, .declined:
                WelcomeMainButton(title: "Install") { model.installSkill() }
                WelcomeQuietButton(title: "Not Now") {
                    model.answerSkill(false)
                    model.next()
                }
            case .installed, .failed:
                WelcomeMainButton(title: "Continue") { model.next() }
            }
        }
    }

    private var detail: String {
        switch model.skill {
        case .offered, .declined:
            return "Install writes it to two folders: the one Claude Code reads, and the one Codex, Pi, OpenCode and others\u{00A0}share."
        case .claudeHasIt:
            return "Claude Code has it already. Install adds it to the folder Codex, Pi, OpenCode and others\u{00A0}share."
        case .installed:
            return "Installed. It stays up to date until you edit it. After that it\u{00A0}is\u{00A0}yours."
        case .failed:
            return "It could not be written. The Setup section in the sidebar offers it again."
        }
    }
}

// MARK: - 5. The folder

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
            // from page 2. Under it a second folder with work going on, so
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

    /// The command chosen on page 2, as the session's row will name it.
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
