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
                    Text(noAgent ? "To install" : "On this Mac")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(WelcomeStyle.ink2)
                        .padding(.horizontal, 16)
                        .frame(height: 32, alignment: .bottom)
                        .padding(.bottom, 4)
                    if model.agentsFound == nil {
                        ProgressView().controlSize(.small)
                            .frame(maxWidth: .infinity)
                            .frame(height: 120)
                    } else {
                        ForEach(choices, id: \.command) { choice in
                            WelcomeChoiceRow(selected: isSelected(choice.command)) {
                                model.pick(choice.command)
                            } label: {
                                Text(choice.name)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(WelcomeStyle.ink)
                                Spacer(minLength: 8)
                                Text(choice.command.isEmpty ? "No command" : choice.command)
                                    .font(.system(size: 12, design: choice.command.isEmpty ? .default : .monospaced))
                                    .foregroundStyle(WelcomeStyle.ink2)
                            }
                            .accessibilityLabel(choice.name)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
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
            WelcomeCardBox(width: 288) {
                VStack(spacing: 0) {
                    WelcomeSidebarRow(name: "Fix the login test", status: .working)
                    WelcomeSidebarRow(name: "Update the readme", status: .attention(.needsInput), selected: true)
                    WelcomeSidebarRow(name: "Rename the API", status: .attention(.turnDone))
                }
                .padding(8)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Three sessions: one working, one waiting on you, one done.")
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

/// A row as the sidebar draws it, with the sidebar's own dots.
struct WelcomeSidebarRow: View {
    enum Status {
        case working
        case attention(AttentionKind)
    }

    let name: String
    let status: Status
    var selected = false

    var body: some View {
        HStack(spacing: 8) {
            Text(name)
                .font(.system(size: 13))
                .foregroundStyle(WelcomeStyle.ink)
                .lineLimit(1)
            Spacer(minLength: 8)
            Group {
                switch status {
                case .working:
                    WorkingIndicator()
                case .attention(let kind):
                    AttentionDot(color: SessionStatusIndicator.attentionColor(kind),
                                 motion: kind.pulses ? .pulse : .still)
                }
            }
            .frame(width: 20)
        }
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(selected ? WelcomeStyle.quiet : .clear))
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
                    HStack(spacing: 8) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 13))
                            .foregroundStyle(WelcomeStyle.ink2)
                        Text(verbatim: "wortel")
                            .font(.system(size: 13, weight: .medium, design: .monospaced))
                        Spacer(minLength: 8)
                        if model.skill == .installed {
                            Label("Installed", systemImage: "checkmark")
                                .labelStyle(.titleAndIcon)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(WelcomeStyle.accent)
                        }
                    }
                    .frame(height: 40)
                    Rectangle().fill(WelcomeStyle.line).frame(height: 1)
                    VStack(alignment: .leading, spacing: 0) {
                        ability("rectangle.split.2x1", "Open a terminal beside itself")
                        ability("plus.square.on.square", "Start another agent")
                        ability("bell", "Tell you it is done")
                    }
                    .padding(.vertical, 8)
                    Rectangle().fill(WelcomeStyle.line).frame(height: 1)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "~/.claude/skills/wortel")
                        Text(verbatim: "~/.agents/skills/wortel")
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(WelcomeStyle.tone)
                    .padding(.vertical, 16)
                }
                .padding(.horizontal, 16)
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

    private func ability(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .foregroundStyle(WelcomeStyle.ink2)
                .frame(width: 16)
            Text(text)
                .font(.system(size: 13))
                .foregroundStyle(WelcomeStyle.ink)
        }
        .frame(height: 32)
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
                    Text(caption)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(WelcomeStyle.ink2)
                        .padding(.horizontal, 16)
                        .frame(height: 32, alignment: .bottom)
                        .padding(.bottom, 4)
                    if model.folders == nil {
                        ProgressView().controlSize(.small)
                            .frame(maxWidth: .infinity)
                            .frame(height: 80)
                    } else {
                        ForEach(model.listedFolders, id: \.self) { path in
                            let place = WelcomeModel.place(path)
                            WelcomeChoiceRow(selected: path == model.selectedFolder) {
                                model.selectedFolder = path
                            } label: {
                                Text(place.name)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(WelcomeStyle.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 8)
                                Text(place.parent)
                                    .font(.system(size: 12))
                                    .foregroundStyle(WelcomeStyle.ink2)
                                    .lineLimit(1)
                                    .truncationMode(.head)
                            }
                            .accessibilityLabel(place.name)
                        }
                    }
                    Rectangle().fill(WelcomeStyle.line).frame(height: 1)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                    WelcomeChoiceRow(selected: false, pick: chooseFolder) {
                        Text("Open Folder\u{2026}")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(WelcomeStyle.ink)
                        Spacer(minLength: 0)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 8)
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
        if model.folders == nil { return "Looking in your agents' history" }
        if model.listedFolders.isEmpty { return "No folders in your agents' history yet" }
        if model.listedFolders.first == model.picked && model.picked != nil { return "Chosen, and recent" }
        return "Where your agents worked lately"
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
