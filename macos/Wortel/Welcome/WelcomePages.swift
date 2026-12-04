import AppKit
import SwiftUI

// The welcome's five pages. Each shows the real thing it is about, never a
// picture of it: the app's own icon, the command field Settings has, sidebar
// rows with the dots the sidebar draws, the skill's own folders, the folders
// the agents worked in.

// MARK: - 1. Welcome

struct WelcomeFirstPage: View {
    @Bindable var model: WelcomeModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The first appearance: the icon settles, then the words rise, 60 ms
    /// apart. Under 0.6 s, and nothing waits for it.
    @State private var shown = false

    var body: some View {
        WelcomePageLayout(title: "Welcome to Wortel",
                    lead: "A terminal for your agents. Each one gets a row, and a dot says which one needs you.",
                    centred: true) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 128, height: 128)
                .scaleEffect(shown || reduceMotion ? 1 : 0.92)
                .opacity(shown ? 1 : 0)
                .accessibilityHidden(true)
        } content: {
            EmptyView()
        } buttons: {
            WelcomeMainButton(title: "Continue") { model.next() }
            WelcomeQuietButton(title: "Skip") { model.skip() }
            if model.showsUsageData {
                usageData.padding(.top, 8)
            }
        }
        .onAppear {
            withAnimation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.4)) { shown = true }
        }
    }

    /// The usage-data notice, at the foot: what the ⓘ popover says on any
    /// other first launch, with its switch.
    private var usageData: some View {
        HStack(spacing: 8) {
            Text("Wortel shares which features are used, never your work.")
                .font(.system(size: 11))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            Link("What is sent", destination: URL(string: "https://wortel.sh/privacy")!)
                .font(.system(size: 11))
            Toggle("Share usage data", isOn: $model.sharesUsageData)
                .toggleStyle(.switch)
                .controlSize(.mini)
                .labelsHidden()
        }
    }
}

// MARK: - 2. The agent

struct WelcomeAgentPage: View {
    @Bindable var model: WelcomeModel
    @FocusState private var fieldFocused: Bool

    private var noAgent: Bool { model.agentsFound == [] }

    var body: some View {
        WelcomePageLayout(title: noAgent ? "Wortel works beside an agent" : "Which agent do you use?",
                    lead: noAgent
                        ? "Pick one to install. Its own installer is typed into a terminal for you to read and run, and this page comes back when it is done."
                        : "⌘N opens a session and starts it for you. ⌃⌘N is always a plain terminal.") {
            EmptyView()
        } content: {
            VStack(spacing: 16) {
                if model.agentsFound == nil {
                    ProgressView().controlSize(.small).frame(height: 72)
                } else {
                    tiles
                }
                if !noAgent { field }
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

    private var tiles: some View {
        HStack(spacing: 12) {
            ForEach(choices, id: \.command) { choice in
                WelcomeTile(name: choice.name,
                            detail: choice.command.isEmpty ? "No command" : choice.command,
                            selected: isSelected(choice.command)) {
                    model.pick(choice.command)
                }
            }
        }
        .fixedSize()
    }

    private func isSelected(_ command: String) -> Bool {
        if command.isEmpty { return model.trimmedCommand.isEmpty }
        return model.trimmedCommand == command
            || (AgentCommands.agent(in: model.trimmedCommand) == command && !noAgent)
    }

    /// The command field, as Settings has it: what is typed into a new
    /// session's shell, as written. `claude --model opus` works.
    private var field: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("New sessions start with")
                .font(.system(size: 12))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            TextField("", text: $model.commandDraft, prompt: Text("Nothing: a terminal"))
                .textFieldStyle(.plain)
                .font(.system(size: 13, design: .monospaced))
                .focused($fieldFocused)
                .padding(.horizontal, 8)
                .frame(height: Chrome.controlSize)
                .background(RoundedRectangle(cornerRadius: Chrome.controlRadius, style: .continuous)
                    .fill(Color(nsColor: .textBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: Chrome.controlRadius, style: .continuous)
                    .strokeBorder(fieldFocused ? Color.accentColor.opacity(0.5)
                                  : Color(nsColor: Chrome.hairlineStrong)))
                .accessibilityLabel("New sessions start with")
            Text(problemText ?? "Change it any time in Settings.")
                .font(.system(size: 11))
                .foregroundStyle(Color(nsColor: problemText == nil ? .tertiaryLabelColor : .systemRed))
        }
        .frame(width: 360)
    }

    private var problemText: String? {
        switch model.commandProblem {
        case .controlCharacter: return "A key like Tab or Return can't be part of it."
        case .tooLong: return "That is longer than a shell takes as one line."
        case nil: return nil
        }
    }
}

/// One agent to pick: its name, and the command that starts it. The accent
/// ring around the one chosen, as Settings' Appearance draws it.
struct WelcomeTile: View {
    let name: String
    let detail: String
    let selected: Bool
    let pick: () -> Void

    private static let radius: CGFloat = 10
    private static let ringGap: CGFloat = 3
    private static let ringWidth: CGFloat = 2.5

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 4) {
                Text(name)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(nsColor: .labelColor))
                Text(detail)
                    .font(.system(size: 11, design: detail == "No command" ? .default : .monospaced))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            }
            .lineLimit(1)
            .frame(width: 88, height: 56)
            .background(RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                .fill(Color(nsColor: Chrome.stripBand)))
            .overlay(RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                .strokeBorder(Color(nsColor: Chrome.hairlineStrong), lineWidth: 0.5))
            .padding(Self.ringGap + Self.ringWidth)
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: Self.radius + Self.ringGap + Self.ringWidth, style: .continuous)
                        .strokeBorder(Color.accentColor, lineWidth: Self.ringWidth)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - 3. Notifications

struct WelcomeNotificationsPage: View {
    @Bindable var model: WelcomeModel

    var body: some View {
        WelcomePageLayout(title: "Know when one needs you",
                    lead: "A dot in the sidebar, and a notification when you are somewhere else. Never for an answer you have already read.") {
            EmptyView()
        } content: {
            VStack(spacing: 16) {
                rows
                if let line = stateLine {
                    Text(line)
                        .font(.system(size: 12))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .multilineTextAlignment(.center)
                }
            }
        } buttons: {
            switch model.notifications {
            case .notAsked, .unknown:
                WelcomeMainButton(title: "Allow Notifications") { model.allowNotifications() }
                WelcomeQuietButton(title: "Not Now") { model.next() }
            case .granted:
                WelcomeMainButton(title: "Continue") { model.next() }
                if !model.testSent {
                    WelcomeQuietButton(title: "Send a Test") { model.sendTest() }
                } else {
                    WelcomeQuietButton(title: "Send Another") { model.sendTest() }
                }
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

    /// Three rows as the sidebar draws them: one working, one that needs
    /// you, one done.
    private var rows: some View {
        WelcomeBox {
            VStack(spacing: 0) {
                WelcomeSidebarRow(name: "Fix the login test", status: .working)
                WelcomeSidebarRow(name: "Update the readme", status: .attention(.needsInput), selected: false)
                WelcomeSidebarRow(name: "Rename the API", status: .attention(.turnDone))
            }
            .padding(6)
        }
        .frame(width: 280)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Three sessions: one working, one waiting on you, one done.")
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
                .foregroundStyle(Color(nsColor: .labelColor))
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
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(selected ? Color(nsColor: Chrome.selectedFill) : .clear))
    }
}

// MARK: - 4. The skill

struct WelcomeSkillPage: View {
    @Bindable var model: WelcomeModel

    var body: some View {
        WelcomePageLayout(title: "Let your agent use Wortel",
                    lead: "With the `wortel` command an agent can open a terminal beside itself, start another agent, or tell you it is done. A skill tells it how.") {
            EmptyView()
        } content: {
            WelcomeBox {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 20))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("The Wortel skill")
                            .font(.system(size: 13, weight: .semibold))
                        Text(detail)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                            .fixedSize(horizontal: false, vertical: true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: "~/.claude/skills/wortel")
                            Text(verbatim: "~/.agents/skills/wortel")
                        }
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                        .padding(.top, 2)
                    }
                    Spacer(minLength: 0)
                    if model.skill == .installed {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color(nsColor: .systemGreen))
                            .accessibilityLabel("Installed")
                    }
                }
                .padding(14)
            }
            .frame(width: 400)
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
            return "One file, in the two folders agents read skills from: Claude Code's, and the one Codex, Pi, OpenCode and others share."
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
        WelcomePageLayout(title: "Where is your work?",
                    lead: "Pick a folder. It gets a place in the sidebar, and its sessions start there.") {
            EmptyView()
        } content: {
            VStack(spacing: 12) {
                if model.folders == nil {
                    ProgressView().controlSize(.small).frame(height: 72)
                } else if !model.listedFolders.isEmpty {
                    list
                }
                if let missing = model.missingFolder {
                    Text("\(WelcomeModel.place(missing).name) is not there any more.")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                }
                if permissions.developerTools == .denied { git }
            }
        } buttons: {
            if let selected = model.selectedFolder {
                WelcomeMainButton(title: "Open \(WelcomeModel.place(selected).name)") { model.openSelected() }
                HStack(spacing: 8) {
                    WelcomeQuietButton(title: "Open Folder…") { chooseFolder() }
                    WelcomeQuietButton(title: "Not Now") { model.notNow() }
                }
            } else {
                WelcomeMainButton(title: "Open Folder…") { chooseFolder() }
                WelcomeQuietButton(title: "Not Now") { model.notNow() }
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 6) {
            WelcomeBox {
                VStack(spacing: 0) {
                    ForEach(model.listedFolders, id: \.self) { path in
                        WelcomeFolderRow(path: path, selected: path == model.selectedFolder) {
                            model.selectedFolder = path
                        }
                    }
                }
                .padding(6)
            }
            Text(model.listedFolders.first == model.picked && model.picked != nil
                 ? "Chosen, and where your agents have worked lately."
                 : "Where your agents have worked lately, from their history on this Mac.")
                .font(.system(size: 11))
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                .padding(.leading, 4)
        }
        .frame(width: 400)
    }

    /// Only when git is missing: Changes, History and worktrees need it.
    private var git: some View {
        HStack(spacing: 8) {
            Text("Changes and worktrees need git, which comes with Apple's developer tools.")
                .font(.system(size: 12))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
            Button("Install") { permissions.fixDeveloperTools() }
                .controlSize(.small)
        }
        .frame(width: 400)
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

struct WelcomeFolderRow: View {
    let path: String
    let selected: Bool
    let pick: () -> Void

    var body: some View {
        let place = WelcomeModel.place(path)
        Button(action: pick) {
            HStack(spacing: 8) {
                Image(systemName: "folder")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                Text(place.name)
                    .font(.system(size: 13))
                    .foregroundStyle(Color(nsColor: .labelColor))
                    .lineLimit(1)
                Text(place.parent)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                    .lineLimit(1)
                    .truncationMode(.head)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? Color(nsColor: Chrome.selectedFill) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(place.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
