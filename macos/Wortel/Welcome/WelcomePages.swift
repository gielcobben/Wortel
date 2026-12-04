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
    /// The first appearance: the icon settles onto the lake. Nothing waits
    /// for it.
    @State private var shown = false

    var body: some View {
        WelcomePageLayout(model: model,
                          title: "Welcome to Wortel",
                          tone: "A terminal for your agents",
                          lead: "Each agent gets a row in the sidebar, and a dot says which one needs you. A few questions, and your agent is running in your folder.") {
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
                // In the sky over the lake, not on the hills.
                .frame(maxHeight: .infinity, alignment: .top)
                .padding(.top, 112)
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

    private var noAgent: Bool { model.agentsFound == [] }

    var body: some View {
        WelcomePageLayout(model: model,
                          title: noAgent ? "First, an agent" : "Which agent do you use?",
                          tone: noAgent ? "Pick one to install" : "Every new session starts it",
                          lead: noAgent
                            ? "Its own installer is typed into a terminal for you to read and run. This page comes back when it is done."
                            : "⌘N opens a session with it running. ⌃⌘N is always a plain terminal.") {
            if !noAgent { field }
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
                                               pick: { model.pick(choice.command) }) {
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
            WelcomeQuietButton(title: "Not Now") {
                if noAgent { model.pick("") }
                model.next()
            }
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

    /// The command field, as Settings has it: what is typed into a new
    /// session's shell, as written. `claude --model opus` works.
    private var field: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("New sessions start with")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(WelcomeStyle.ink2)
            TextField("", text: $model.commandDraft, prompt: Text("Nothing: a plain terminal"))
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .foregroundStyle(WelcomeStyle.ink)
                .focused($fieldFocused)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(WelcomeStyle.quiet))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(fieldFocused ? WelcomeStyle.accent : .clear, lineWidth: 1.5))
                .accessibilityLabel("New sessions start with")
            Text(problemText ?? "Change it any time in Settings.")
                .font(.system(size: 12))
                .foregroundStyle(problemText == nil ? WelcomeStyle.tone : Color(nsColor: .systemRed))
        }
    }

    private var problemText: String? {
        switch model.commandProblem {
        case .controlCharacter: return "A key like Tab or Return can't be part of it."
        case .tooLong: return "That is longer than a shell takes as one line."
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
                          lead: "A dot in the sidebar, and a notification when you are somewhere else. Never for an answer you have already read.") {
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
            WelcomeCardBox {
                VStack(alignment: .leading, spacing: 0) {
                    WelcomeSidebarHeader(title: "my-app", chevron: true)
                    WelcomeSidebarRow(name: "Fix the login test", status: .working)
                    WelcomeSidebarRow(name: "Update the readme", status: .attention(.needsInput))
                    WelcomeSidebarRow(name: "Rename the API", status: .attention(.turnDone))
                    WelcomeSidebarRow(name: "Add dark mode", status: .working)
                    WelcomeSidebarRow(name: "Bump the version", status: .idle, selected: true)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                WelcomeBanner(title: "Update the readme",
                              message: "Should I also add the new flags to the changelog?")
                    .padding(12)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Five sessions, one waiting on you, and its notification.")
        } buttons: {
            switch model.notifications {
            case .notAsked, .unknown:
                WelcomeMainButton(title: "Allow Notifications") { model.allowNotifications() }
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
        WelcomeSidebarItem(symbol: "arrow.triangle.branch", title: name, selected: selected) {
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

/// A notification as macOS shows one, at the photo's top right: the app's
/// icon, the session's name, the start of the agent's answer. It comes in
/// a moment after the page, as the real one follows the dot.
struct WelcomeBanner: View {
    let title: String
    let message: String
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.primary)
                    Spacer(minLength: 8)
                    Text("now")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(width: 304, alignment: .leading)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(Color(nsColor: Chrome.hairlineStrong), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 16, x: 0, y: 8)
        .opacity(shown ? 1 : 0)
        .offset(x: shown || reduceMotion ? 0 : 24)
        .onAppear {
            withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.5).delay(0.8)) { shown = true }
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
                          lead: "Agents can drive Wortel with the `wortel` command. A skill is a short file that tells them how.") {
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
                    WelcomeSidebarItem(symbol: "bell", title: "Tell you it is done") { EmptyView() }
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
            return "Written to the folder Claude Code reads, and the one Codex, Pi, OpenCode and others share."
        case .claudeHasIt:
            return "Claude Code has it already. Install adds it to the folder Codex, Pi, OpenCode and others share."
        case .installed:
            return "Installed. Wortel keeps it up to date while it is unchanged. Edit it and it is yours."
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
                          lead: "It gets a place in the sidebar, and its sessions start there.") {
            VStack(alignment: .leading, spacing: 16) {
                Text(caption)
                    .font(.system(size: 13))
                    .foregroundStyle(WelcomeStyle.tone)
                if let missing = model.missingFolder {
                    Text("\(WelcomeModel.place(missing).name) is not there any more.")
                        .font(.system(size: 13))
                        .foregroundStyle(WelcomeStyle.ink)
                }
                if permissions.developerTools == .denied { git }
            }
        } stage: {
            WelcomeCardBox {
                VStack(alignment: .leading, spacing: 0) {
                    if model.folders == nil {
                        ProgressView().controlSize(.small)
                            .frame(maxWidth: .infinity)
                            .frame(height: 80)
                    } else {
                        // Each folder as the sidebar shows one: a header,
                        // folded. The chosen one opens on the session that
                        // Open starts in it, with the agent from page 2.
                        ForEach(model.listedFolders, id: \.self) { path in
                            let place = WelcomeModel.place(path)
                            let open = path == model.selectedFolder
                            WelcomeSidebarFolder(name: place.name, place: place.parent, open: open) {
                                withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.35)) {
                                    model.selectedFolder = path
                                }
                            }
                            if open {
                                WelcomeSidebarItem(symbol: startsAgent ? "sparkle" : "terminal",
                                                   title: startingName, selected: true) {
                                    if startsAgent { WorkingIndicator() }
                                }
                                .transition(.opacity.combined(with: .offset(y: -6)))
                            }
                        }
                    }
                    if !model.listedFolders.isEmpty {
                        Rectangle().fill(Color(nsColor: Chrome.hairline)).frame(height: 1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                    }
                    WelcomeSidebarItem(symbol: "folder.badge.plus", title: "Open Folder\u{2026}",
                                       pick: chooseFolder) { EmptyView() }
                }
            }
        } buttons: {
            if let selected = model.selectedFolder {
                WelcomeMainButton(title: "Open \(WelcomeModel.place(selected).name)") { model.openSelected() }
            } else {
                WelcomeMainButton(title: "Open Folder\u{2026}") { chooseFolder() }
            }
            WelcomeQuietButton(title: "Not Now") { model.notNow() }
        }
    }

    private var caption: String {
        if model.folders == nil { return "Looking in your agents' history\u{2026}" }
        if model.listedFolders.isEmpty { return "No folders in your agents' history yet." }
        if model.listedFolders.first == model.picked && model.picked != nil { return "Chosen, and where your agents worked lately." }
        return "Where your agents worked lately."
    }

    /// The command chosen on page 2, as the session's row will name it.
    private var startsAgent: Bool { !model.trimmedCommand.isEmpty }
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
