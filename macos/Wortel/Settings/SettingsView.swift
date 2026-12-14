import SwiftUI

// The Settings window's pages, in Wortel's own drawing: the app's 13pt type,
// its hairlines, its 28pt controls with 8pt corners, in boxes on an opaque
// page beside a sidebar on the window's glass (`SettingsWindowController`).
// The system's preferences window came before it (37b52e6) and was used for
// an afternoon; this is the one that stayed. Tabs in the titlebar came
// next, and gave way to the sidebar on 2026-12-13 (`docs/decisions.md`).
//
// Every row is a name and one short grey line saying what it does, and the
// whole of that text is the switch's to click.

/// What this build has to show: the voice call (macOS 26 and later),
/// updates (not on a development build) and the usage-data switch.
/// Settings' pictures make one up, to draw a release's window from a Debug
/// build (`SettingsSnapshots`).
struct SettingsBuild {
    var hasVoice: Bool
    var updates: Bool
    var usageData: Bool

    @MainActor static func current(updater: Updater) -> SettingsBuild {
        var voice = false
        if #available(macOS 26.0, *) { voice = true }
        return SettingsBuild(hasVoice: voice, updates: updater.isAvailable,
                             usageData: TelemetrySettings.isSwitchable)
    }

    var sections: [SettingsSection] { SettingsSection.shown(hasVoice: hasVoice) }
}

/// What the window is showing, shared by the sidebar, the titlebar row and
/// the page: which section is in front, the command as it stands in its
/// field, and the agents found on this Mac.
///
/// The command being typed lives here and not in the field's own view,
/// because the field goes away with its section: typed and not yet saved,
/// it was lost by a click on Updates, and by closing the window. Whoever
/// takes the field away saves it first (`commitCommand`).
@Observable
@MainActor
final class SettingsState {
    let build: SettingsBuild
    /// The section in front: the one last used when the window opens.
    private(set) var section: SettingsSection
    /// The field's text. Saved when you are done with it, never per
    /// keystroke: ⌘N pressed while it still says `cla` must start what was
    /// last saved, not half a word.
    var commandDraft: String
    /// Asked of the login shell once, when the window opens
    /// (`AgentDiscovery`). Empty until it answers: the field works without.
    var agentsFound: [String] = []
    /// Told whenever the section changes: the window's title follows it.
    @ObservationIgnored var onSection: ((SettingsSection) -> Void)?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let defaults: UserDefaults

    init(settings: AppSettings, build: SettingsBuild, defaults: UserDefaults = .standard) {
        self.settings = settings
        self.build = build
        self.defaults = defaults
        commandDraft = settings.newSessionCommand
        section = SettingsSection.opening(stored: defaults.string(forKey: SettingsSection.storedKey),
                                          shown: build.sections)
    }

    var sections: [SettingsSection] { build.sections }

    /// What is wrong with the text in the field, if anything.
    var commandProblem: NewSessionCommand.Problem? {
        if case .failure(let problem) = NewSessionCommand.check(commandDraft) { return problem }
        return nil
    }

    /// Save the field: on Return, on leaving it, on leaving its section, on
    /// the window closing. A line that can't be typed into a shell is never
    /// saved; the field keeps it and the grey line says why.
    func commitCommand() {
        guard commandProblem == nil else { return }
        let trimmed = commandDraft.trimmingCharacters(in: .whitespaces)
        if settings.newSessionCommand != trimmed { settings.newSessionCommand = trimmed }
    }

    /// Picked from the field's menu.
    func pickCommand(_ value: String) {
        commandDraft = value
        settings.newSessionCommand = value
    }

    /// Put `section` in front, and keep it for the next time the window
    /// opens. One this build doesn't have is ignored.
    func show(_ section: SettingsSection) {
        guard sections.contains(section) else { return }
        commitCommand()
        if self.section != section { self.section = section }
        defaults.set(section.rawValue, forKey: SettingsSection.storedKey)
        onSection?(section)
    }

    /// An arrow key: the section above or below, kept at either end.
    func step(_ by: Int) {
        show(section.moved(by: by, in: sections))
    }
}

enum SettingsMetrics {
    /// The page's width: a row's name and line on the left and its control on
    /// the right, as System Settings lays its rows out. 520, which leaves the
    /// Appearance page's picture room for a whole window with a sidebar of
    /// the starting 220pt beside some of its page.
    static let width: CGFloat = 520
    /// The sidebar, its hairline included: room for the traffic lights over
    /// it and the longest name (Appearance) on the names' 44pt column.
    static let sidebarWidth: CGFloat = 200
    /// The window, which keeps one size: the sidebar and the page.
    static var windowWidth: CGFloat { sidebarWidth + width }
    /// Tall enough that every page but Voice fits whole, Appearance among
    /// them (its picture is dragged in, and a drag near a scrolling edge is
    /// a fight), and the sidebar's nine rows with room to spare; short
    /// enough for a 13-inch MacBook's default screen (900pt, or 956pt on the
    /// Air) with its menu bar and Dock. With the pages' cards Appearance is
    /// 140pt taller, and the window with it.
    @MainActor static var windowHeight: CGFloat { SettingsCards.shown ? 740 : 600 }
    /// The column on the right every control shares, so the fields, the
    /// pop-ups and the switches all end on one edge, and those that fill it
    /// start on one too.
    static let controlWidth: CGFloat = 280
    /// The page's inset from the window's edges, and the gap between boxes.
    static let inset: CGFloat = 16
    static let boxGap: CGFloat = 12
    /// Between the groups of a page, each a name, a box and maybe a
    /// footnote: more than between two boxes, so a group's footnote reads
    /// as its own and not as the next one's heading.
    static let groupGap: CGFloat = 20
    /// Where a row's name starts, from the page's edge: the inset and the
    /// box's own 12. The titlebar row's name starts there too.
    static var nameLeading: CGFloat { inset + 12 }
    /// Inside a box: the page less its insets and the box's own 12 either
    /// side. What a picture that fills a box is as wide as.
    static var boxContentWidth: CGFloat { width - 2 * inset - 24 }
}

/// The page beside the sidebar: the rows of the section in front, from the
/// top, scrolling when they are taller than the window. Each section opens
/// at its top.
struct SettingsPage: View {
    let state: SettingsState
    @Bindable var settings: AppSettings
    let updater: Updater

    var body: some View {
        ScrollView(.vertical) {
            SettingsRows(section: state.section, state: state, settings: settings, updater: updater)
        }
        .scrollIndicators(.automatic)
        // A new section starts at its top, not where the last one was left.
        .id(state.section)
    }
}

/// One section's rows, at the page's width and their own height.
struct SettingsRows: View {
    let section: SettingsSection
    let state: SettingsState
    @Bindable var settings: AppSettings
    let updater: Updater

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.groupGap) {
            // Voice draws its own card, with what a call uses in it.
            if SettingsCards.shown, section != .voice {
                SettingsHeader(section: section, sentence: section.sentence(usageData: state.build.usageData))
            }
            switch section {
            case .general: GeneralRows(settings: settings)
            case .appearance: AppearanceRows(settings: settings)
            case .sessions: SessionsRows(state: state, settings: settings)
            case .agents: AgentsRows(state: state)
            case .privacy: PrivacyRows(build: state.build)
            case .updates: UpdatesRows(updater: updater, build: state.build)
            case .about: AboutRows()
            case .voice, .models:
                if #available(macOS 26.0, *) {
                    if section == .voice {
                        VoiceRows(openModels: { [state] in state.show(.models) })
                    } else {
                        VoiceModelsRows()
                    }
                }
            }
        }
        .padding(SettingsMetrics.inset)
        .frame(width: SettingsMetrics.width, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The sidebar: one row per page, drawn as the main window's sidebar draws
/// its top rows (`SidebarActionRowView`): 34pt rows, the page's tile centred
/// 27pt in, the name at 44pt, and the session list's pill, 8pt in from each
/// side, at its selected and hover strengths. The pages come in groups with
/// a 12pt gap between them, as System Settings spaces its own, and the list
/// scrolls when it is taller than the window: it holds as many pages as a
/// build has. It never takes the keyboard, as the main sidebar doesn't: the
/// arrow keys move through it from anywhere in the window but a text field
/// (`SettingsWindow`). Which Wortel this is was at its foot until About
/// became a page of its own (2026-12-14).
struct SettingsSidebar: View {
    @Bindable var state: SettingsState

    var body: some View {
        ScrollView(.vertical) {
            VStack(spacing: 0) {
                ForEach(Array(state.sections.enumerated()), id: \.element) { index, section in
                    if index > 0, state.sections[index - 1].group != section.group {
                        Color.clear.frame(height: 12)
                    }
                    SettingsSidebarRow(section: section, isSelected: state.section == section) {
                        state.show(section)
                    }
                }
            }
            // Under the titlebar row, as the main sidebar's rows are.
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .scrollIndicators(.automatic)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Settings sections")
    }
}

private struct SettingsSidebarRow: View {
    let section: SettingsSection
    let isSelected: Bool
    let select: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: SidebarPillRowView.pillRadius, style: .continuous)
        ZStack(alignment: .leading) {
            if isSelected || hovering {
                shape
                    .fill(Color(nsColor: .labelColor).opacity(isSelected ? SidebarPillRowView.pillAlpha
                                                                          : SidebarPillRowView.hoverAlpha))
                    .padding(.horizontal, SidebarPillRowView.pillInset.width)
                    .padding(.vertical, SidebarPillRowView.pillInset.height)
            }
            // The section's tile, as System Settings lists its panes: a
            // 20pt square in the section's colour, centred on the top rows'
            // axis, 27pt in, so the names keep their 44pt column.
            SectionTile(section: section)
                .position(x: 27, y: SidebarPillRowView.oneLineRowHeight / 2)
            Text(section.title)
                .font(.system(size: SidebarPillRowView.nameFont))
                .foregroundStyle(Color(nsColor: .labelColor))
                .lineLimit(1)
                .padding(.leading, 44)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: SidebarPillRowView.oneLineRowHeight)
        .contentShape(Rectangle())
        // On the press, as a session row is chosen: the sidebar answers the
        // moment it is touched, not on the release.
        .onLongPressGesture(minimumDuration: 0, perform: {}, onPressingChanged: { down in
            if down { select() }
        })
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(section.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select() }
    }
}

/// General: the two switches about the tabs beside the terminal.
private struct GeneralRows: View {
    @Bindable var settings: AppSettings

    var body: some View {
        SettingsGroup(title: "Tabs") {
            SwitchRow(title: "Commit box", note: "The message field in Source Control.",
                      isOn: $settings.showsCommitBox)
            Hairline()
            SwitchRow(title: "Open local servers in Wortel", note: "Other links open in your browser.",
                      isOn: $settings.opensServersInApp)
        }
    }
}

/// Sessions: what a new session starts, and where it starts when no folder
/// says.
private struct SessionsRows: View {
    let state: SettingsState
    @Bindable var settings: AppSettings

    var body: some View {
        SettingsGroup(title: "New sessions",
                      footnote: "\u{2318}N starts a session, \u{2325}\u{2318}N one at Home.") {
            CommandRow(state: state, command: settings.newSessionCommand)
            Hairline()
            StartFolderRow(settings: settings)
        }
    }
}

/// Agents: the skill that teaches an agent the `wortel` command and whether
/// it is on this Mac (`AgentSkill`), read when the page is shown as the
/// permissions popover reads it; and the agents found on this Mac, the same
/// list the command's menu offers (`AgentDiscovery`). Install is the
/// popover's own action, here only while a copy is missing that nobody said
/// yes to; a copy on a data folder of its own (a test copy) never writes it.
private struct AgentsRows: View {
    let state: SettingsState
    @State private var claude = AgentSkill.isInstalled(.claude)
    @State private var shared = AgentSkill.isInstalled(.agents)
    @State private var offered = AgentSkill.applies && AgentSkill.isOffered()
    @State private var failed = false

    private var value: String {
        switch (claude, shared) {
        case (true, true): "Installed"
        case (true, false): "For Claude Code"
        case (false, true): "For other agents"
        case (false, false): "Not installed"
        }
    }

    var body: some View {
        SettingsGroup(title: "The wortel skill",
                      footnote: "With it, an agent can open a split, start a session or tell you it is done.") {
            HStack(spacing: 10) {
                SettingsTile(symbol: "doc.text.fill", colour: SettingsSection.agents.tint)
                RowLabel(title: "Skill",
                         note: failed
                            ? "Wortel could not write the skill into ~/.claude or ~/.agents. Check that you can write there, then try again."
                            : "A short file that teaches your agents the wortel command.",
                         isProblem: failed)
                if offered {
                    SettingsButton(title: failed ? "Try Again" : "Install", spoken: "Install the wortel skill") {
                        failed = !AgentSkill.answer(true)
                        claude = AgentSkill.isInstalled(.claude)
                        shared = AgentSkill.isInstalled(.agents)
                        offered = AgentSkill.isOffered()
                    }
                } else {
                    Text(value)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                }
            }
            .padding(.vertical, SettingRow.padding)
            .accessibilityElement(children: .combine)
        }
        SettingsGroup(title: "On this Mac",
                      footnote: "Found in your login shell when this window opens. The command on Sessions offers each of them.") {
            if state.agentsFound.isEmpty {
                RowLabel(title: "None found yet", note: "Install one, and it is listed the next time this window opens.")
                    .padding(.vertical, SettingRow.padding)
            } else {
                ForEach(Array(state.agentsFound.enumerated()), id: \.element) { index, agent in
                    if index > 0 { Hairline(leading: 30) }
                    HStack(spacing: 10) {
                        SettingsTile(symbol: "terminal.fill", colour: SettingsSection.appearance.tint)
                        Text(AgentInstall.offered.first { $0.command == agent }?.name ?? agent)
                            .font(.system(size: 13))
                            .foregroundStyle(Color(nsColor: .labelColor))
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(agent)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    }
                    .padding(.vertical, 8)
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// Privacy: the usage data Wortel sends, where the build sends any, and
/// what macOS lets it do, as the sidebar's ⓘ shows it (`Permissions`): each
/// row with the Mac's own tile for that pane, its state in grey, and a
/// click that goes where it is changed (the system's question while it can
/// still be asked, else System Settings).
private struct PrivacyRows: View {
    let build: SettingsBuild
    private var permissions: Permissions { .shared }
    /// `TelemetrySettings` is static `UserDefaults`, which SwiftUI can't
    /// watch, and the sidebar's ⓘ flips the same preference. Read when the
    /// view is made and again whenever a window becomes key.
    @State private var sharesUsageData = TelemetrySettings.isEnabledByUser

    private func value(_ state: Permissions.State) -> String? {
        switch state {
        case .granted: "On"
        case .denied, .notAsked: "Off"
        case .unknown: nil
        }
    }

    var body: some View {
        if build.usageData {
            SettingsGroup(title: "Usage data", footnote: "What is sent, and what never is:",
                          link: ("wortel.sh/privacy", SettingsLinks.privacy)) {
                SwitchRow(title: "Share anonymous usage data",
                          note: "Which features are used, never your work.",
                          isOn: Binding(get: { sharesUsageData },
                                        set: {
                                            sharesUsageData = $0
                                            Telemetry.setReporting($0)
                                        }))
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
                sharesUsageData = TelemetrySettings.isEnabledByUser
            }
        }
        SettingsGroup(title: "Permissions",
                      footnote: "Anything else, like the camera, is asked for by the program that needs it.") {
            LinkRow(symbol: "bell.badge.fill", colour: Color(nsColor: .systemRed), title: "Notifications",
                    note: "When an agent needs you: a banner, a sound, the Dock badge.",
                    value: value(permissions.notifications)) { permissions.fixNotifications() }
            Hairline(leading: 30)
            LinkRow(symbol: "internaldrive.fill", colour: Color(nsColor: .systemBlue), title: "Full Disk Access",
                    note: "Optional. Lets what you run read any folder without asking.",
                    value: value(permissions.fullDiskAccess)) { permissions.fixFullDiskAccess() }
        }
    }
}

/// About: which Wortel this is (on the card, or in the first row without
/// one), and where to read about it: the shortcuts and feedback as the Help
/// menu has them, the changelog, the privacy page the first-run notice
/// points at, and the source.
private struct AboutRows: View {
    var body: some View {
        if !SettingsCards.shown {
            SettingsGroup {
                AppIdentityRow(line: AppVersion.line) { EmptyView() }
            }
        }
        SettingsGroup {
            LinkRow(symbol: "sparkles", colour: Color(nsColor: .systemGray), title: "What\u{2019}s New",
                    value: "wortel.sh/updates", leavesApp: true) {
                NSWorkspace.shared.open(SettingsLinks.updates)
            }
            Hairline(leading: 30)
            LinkRow(symbol: "keyboard.fill", colour: Color(nsColor: .systemGray), title: "Keyboard Shortcuts",
                    leavesApp: true) {
                NSApp.sendAction(#selector(AppDelegate.showKeyboardShortcuts(_:)), to: nil, from: nil)
            }
            Hairline(leading: 30)
            LinkRow(symbol: "hand.raised.fill", colour: Color(nsColor: .systemGray), title: "Privacy Policy",
                    value: "wortel.sh/privacy", leavesApp: true) {
                NSWorkspace.shared.open(SettingsLinks.privacy)
            }
            Hairline(leading: 30)
            LinkRow(symbol: "chevron.left.forwardslash.chevron.right", colour: Color(nsColor: .systemGray),
                    title: "Source Code", value: "GPL 3.0 or later", leavesApp: true) {
                NSWorkspace.shared.open(SettingsLinks.source)
            }
            Hairline(leading: 30)
            LinkRow(symbol: "envelope.fill", colour: Color(nsColor: .systemGray), title: "Send Feedback",
                    value: "hello@wortel.sh", leavesApp: true) {
                NSApp.sendAction(#selector(AppDelegate.sendFeedback(_:)), to: nil, from: nil)
            }
        }
    }
}

/// Appearance: built for itself, with no names on the left. Light or dark
/// first, chosen from three pictures of the window (`ThemePicker`), as the
/// Mac's own Appearance pane has it; then the sidebar's top rows, on a
/// picture of the window as wide as the page (`SidebarRowsPicture`), with
/// the one line of help under it.
private struct AppearanceRows: View {
    @Bindable var settings: AppSettings

    var body: some View {
        SettingsGroup(title: "Light or dark",
                      footnote: "System follows the Mac. The terminal follows, in GitHub\u{2019}s light and dark themes.") {
            ThemePicker(selection: $settings.appearance)
        }
        SettingsGroup(title: "Sidebar", footnote: "Drag a row to move it. Hide one, and its shortcut still works.") {
            SidebarRowsPicture(settings: settings)
                .padding(.vertical, 12)
        }
    }
}

/// A group's name over its box: the Voice page's Hearing, Speaking,
/// Thinking and On this Mac, Appearance's Sidebar.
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

/// Updates: the version and what is waiting, as Software Update opens,
/// then how new versions come.
///
/// **A row that cannot do anything is absent, not greyed** (DESIGN.md). A
/// development build doesn't update, so it has neither switch. The page
/// stays, with one line saying so, since a window whose pages come and go
/// with the build is a different window to test.
private struct UpdatesRows: View {
    let updater: Updater
    let build: SettingsBuild

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.groupGap) {
            if build.updates {
                // Which version this is and what is waiting, as Software
                // Update opens on: the app's own icon, the state, and the one
                // thing to do about it.
                SettingsGroup {
                    AppIdentityRow(line: status) {
                        if updater.readyVersion != nil {
                            SettingsButton(title: "Restart to Update") { updater.restartToUpdate() }
                        } else if updater.canCheckForUpdates {
                            SettingsButton(title: "Check for Updates\u{2026}") { updater.checkForUpdates() }
                        }
                    }
                }
                SettingsGroup(title: "New versions",
                              footnote: "Turning betas off keeps the version you have until the next release passes it.") {
                    SwitchRow(title: "Update automatically", note: "New versions install when you quit.",
                              isOn: Binding(get: { updater.updatesAutomatically },
                                            set: { updater.setUpdatesAutomatically($0) }))
                    // Anyone who updates can join the betas here; a tester
                    // handed a beta DMG is already on
                    // (`Updater.joinBetaOnce`) and leaves here.
                    Hairline()
                    SwitchRow(title: "Beta updates", note: "New versions a few days before everyone else.",
                              isOn: Binding(get: { updater.getsBetaUpdates },
                                            set: { updater.setGetsBetaUpdates($0) }))
                }
            }
            if !build.updates {
                SettingsGroup {
                    AppIdentityRow(line: "A development build doesn\u{2019}t update itself.") {
                        EmptyView()
                    }
                }
            }
        }
    }

    /// The version, then what is waiting or how new ones come.
    private var status: String {
        if let ready = updater.readyVersion {
            return AppVersion.line + "\nVersion \(ready) is ready. It installs when you restart."
        }
        return AppVersion.line + (updater.updatesAutomatically
            ? "\nNew versions are looked for every few hours."
            : "\nNew versions are looked for when you ask.")
    }
}

enum SettingRow {
    /// Above and under each row's two lines.
    static let padding: CGFloat = 10
}

/// A row's name and the one grey line under it: the app's 13pt in the label
/// colour, and 12pt in the secondary one. Fills the row's width so all of it
/// can be clicked.
struct RowLabel: View {
    let title: String
    let note: String
    var isProblem = false

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: .labelColor))
            Text(note)
                .font(.system(size: 12))
                .foregroundStyle(Color(nsColor: isProblem ? .labelColor : .secondaryLabelColor))
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

/// A group of rows in a box: a faint band on the page with rounded corners,
/// as the system's own settings group theirs, in the app's tokens (the
/// bottom strip's band, which is the page's quietest fill). Rows that belong
/// together share one, with a hairline between them.
struct SettingsBox<Rows: View>: View {
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 0) { rows }
            .padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: Chrome.stripBand)))
    }
}

/// The hairline between two rows of a box.
struct Hairline: View {
    /// From the row's text rather than the box's edge, under rows that
    /// start with a tile (20pt and its 10pt gap), as System Settings draws
    /// its lines.
    var leading: CGFloat = 0

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: Chrome.hairline))
            .frame(height: 1)
            .padding(.leading, leading)
    }
}

/// A small switch with its name and line, where a click on either flips it.
/// The gesture is on the label alone: the switch takes its own clicks, and
/// one on the whole row would flip it twice.
struct SwitchRow: View {
    let title: String
    let note: String
    @Binding var isOn: Bool

    var body: some View {
        HStack(spacing: 12) {
            RowLabel(title: title, note: note)
                .onTapGesture { isOn.toggle() }
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
        .padding(.vertical, SettingRow.padding)
    }
}

/// New sessions start with: a field for any command, 28pt high with 8pt
/// corners as every control here is, and a menu at its end of the agents
/// found on this Mac.
///
/// The text and its saving are `SettingsState`'s, which outlives this
/// view. This is the field's drawing, and the two moments it can see for
/// itself: Return, and the keyboard leaving it.
private struct CommandRow: View {
    @Bindable var state: SettingsState
    /// The saved command (`AppSettings.newSessionCommand`).
    let command: String

    @FocusState private var editing: Bool
    @State private var menuAnchor = SettingsMenuAnchor()

    /// It is any command, not a choice of agent, and the line has to say so:
    /// the menu only holds the agents found.
    private var note: String {
        switch state.commandProblem {
        case .controlCharacter: return "A tab or a line break can't be typed into a shell."
        case .tooLong: return "Too long. A shell takes 1,024 bytes at once."
        case nil:
            // Two short lines beside the field, each broken where its
            // sentence ends.
            return command.isEmpty
                ? "Any command, like claude.\nEmpty is a terminal."
                : "Any command.\n⌃⌘N starts a terminal."
        }
    }

    var body: some View {
        // The name on the left, the field on the column at the right.
        HStack(alignment: .center, spacing: 12) {
            RowLabel(title: "New sessions start with", note: note, isProblem: state.commandProblem != nil)
                // The name of a field puts the cursor in it.
                .onTapGesture { editing = true }
            HStack(spacing: 0) {
                TextField("New sessions start with", text: $state.commandDraft, prompt: Text("Command"))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    // Something typed into a shell, so in the font of one.
                    .font(.system(size: 12, design: .monospaced))
                    .focused($editing)
                    .onSubmit { state.commitCommand() }
                    .padding(.leading, 10)
                // Only once there is something to offer: absent, not greyed.
                if !state.agentsFound.isEmpty {
                    Button(action: showAgents) {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                            .frame(width: Chrome.controlSize, height: Chrome.controlSize)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Agents found on this Mac")
                }
            }
            .frame(height: Chrome.controlSize)
            .background(RoundedRectangle(cornerRadius: Chrome.controlRadius, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor)))
            // The field itself, for the menu to hang from.
            .background(SettingsMenuAnchorView(anchor: menuAnchor))
            // The commit box's outline: a field's line, and the accent while
            // it has the keyboard.
            .overlay(RoundedRectangle(cornerRadius: Chrome.controlRadius, style: .continuous)
                .strokeBorder(editing ? Color.accentColor.opacity(0.5) : Color(nsColor: Chrome.hairlineStrong)))
            .frame(width: SettingsMetrics.controlWidth)
        }
        .padding(.vertical, SettingRow.padding)
        // Leaving the field is being done with it.
        .onChange(of: editing) { _, now in if !now { state.commitCommand() } }
    }

    /// The agents found, and Terminal, as a menu under the field and as wide
    /// as it: the list of a field, not a menu that happens to open beside
    /// its arrow. (SwiftUI's own `Menu` hung from the arrow at the field's
    /// end and stuck out past the window.)
    private func showAgents() {
        let state = self.state
        let menu = NSMenu()
        for agent in state.agentsFound {
            let item = ClosureMenuItem(title: agent) { state.pickCommand(agent) }
            item.state = command == agent ? .on : .off
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let terminal = ClosureMenuItem(title: "Terminal") { state.pickCommand("") }
        terminal.state = command.isEmpty ? .on : .off
        menu.addItem(terminal)
        menuAnchor.pop(menu)
    }
}

/// Start folder: where a session at Home starts (`StartFolder`). A pop-up
/// the shape of the command's field above it, as Finder's "New Finder
/// windows show" is one: Home, the folder chosen, and Choose Folder…, which
/// asks with the system's panel on this window. Nothing is typed here, so a
/// path that is no folder can't be saved.
private struct StartFolderRow: View {
    let settings: AppSettings

    @State private var menuAnchor = SettingsMenuAnchor()
    /// Bumped whenever a window becomes key, so the "not there now" line
    /// follows a disk being plugged or unplugged while Settings is open
    /// (nothing here is observed that would change with it).
    @State private var looks = 0

    private var stored: String { settings.startFolder }
    private var isMissing: Bool {
        _ = looks
        return StartFolder.isMissing(stored: stored)
    }

    /// Two sentences, a line each, as the command's row over it has: what
    /// it is, then the next question answered. Both fit the 172pt beside
    /// the pop-up (149pt each at 12pt, by measure). Said in "at Home", the
    /// menu's words, it read as weird twice: "Where a session at Home
    /// starts." (183pt, wrapped after "at") and "For a session at Home.".
    private var note: String {
        isMissing
            ? "This folder is not there now.\nSessions start at home."
            : "Where new sessions start.\n\u{2318}N in a folder stays there."
    }

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            RowLabel(title: "Start folder", note: note, isProblem: isMissing)
                // The name of a pop-up opens it.
                .onTapGesture { showFolders() }
            Button(action: showFolders) {
                HStack(spacing: 0) {
                    Image(systemName: stored.isEmpty ? "house" : "folder")
                        .font(.system(size: 13))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .frame(width: 16, height: 16)
                        .padding(.leading, 10)
                    Text(StartFolder.name(stored: stored))
                        .font(.system(size: 13))
                        .foregroundStyle(Color(nsColor: .labelColor))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .padding(.leading, 8)
                    Spacer(minLength: 8)
                    // The command field's own arrow, in the same place.
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .frame(width: Chrome.controlSize, height: Chrome.controlSize)
                }
                .frame(height: Chrome.controlSize)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(RoundedRectangle(cornerRadius: Chrome.controlRadius, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor)))
            // The pop-up itself, for the menu to hang from.
            .background(SettingsMenuAnchorView(anchor: menuAnchor))
            .overlay(RoundedRectangle(cornerRadius: Chrome.controlRadius, style: .continuous)
                .strokeBorder(Color(nsColor: Chrome.hairlineStrong)))
            .frame(width: SettingsMetrics.controlWidth)
            // The name alone is shown: where the folder is, on the tooltip.
            .help(stored.isEmpty ? "" : StartFolder.display(stored))
            .accessibilityLabel("Start folder")
            .accessibilityValue(stored.isEmpty ? "Home" : StartFolder.display(stored))
        }
        .padding(.vertical, SettingRow.padding)
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            looks += 1
        }
    }

    /// Home, the folder chosen if there is one, and the way to another, under
    /// the pop-up and as wide as it.
    private func showFolders() {
        let settings = self.settings
        let menu = NSMenu()
        let home = ClosureMenuItem(title: "Home") { settings.setStartFolder(nil) }
        home.image = NSImage(systemSymbolName: "house", accessibilityDescription: nil)
        home.state = stored.isEmpty ? .on : .off
        menu.addItem(home)
        if !stored.isEmpty {
            let chosen = ClosureMenuItem(title: StartFolder.name(stored: stored)) {}
            chosen.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            chosen.toolTip = StartFolder.display(stored)
            chosen.state = .on
            menu.addItem(chosen)
        }
        menu.addItem(.separator())
        let window = menuAnchor.view?.window
        menu.addItem(ClosureMenuItem(title: "Choose Folder\u{2026}") {
            Self.chooseFolder(from: settings, on: window)
        })
        menuAnchor.pop(menu)
    }

    /// The system's panel, on the Settings window, opening where the start
    /// folder is now. Folders only; one may be made there.
    private static func chooseFolder(from settings: AppSettings, on window: NSWindow?) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose"
        panel.message = "Choose the folder new sessions start in."
        panel.directoryURL = URL(fileURLWithPath: StartFolder.home)
        let chosen: (NSApplication.ModalResponse) -> Void = { response in
            if response == .OK, let url = panel.url { settings.setStartFolder(url.path) }
        }
        if let window {
            panel.beginSheetModal(for: window, completionHandler: chosen)
        } else {
            chosen(panel.runModal())
        }
    }
}

/// A row whose control is a pop-up of a few choices, drawn as the start
/// folder's: the name and line on the left, the choice in front on the
/// right, and a menu of all of them under it, the one in front checked.
struct MenuRow: View {
    struct Choice {
        let title: String
        var isOn = false
        var isSeparator = false
        /// A section's name, as the system's menus head a section: not a
        /// choice.
        var isHeader = false
        var pick: () -> Void = {}

        static let separator = Choice(title: "", isSeparator: true)
        static func header(_ title: String) -> Choice { Choice(title: title, isHeader: true) }
    }

    let title: String
    let note: String
    /// What the pop-up shows.
    let value: String
    let choices: () -> [Choice]
    @State private var menuAnchor = SettingsMenuAnchor()

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            RowLabel(title: title, note: note)
                .onTapGesture { show() }
            Button(action: show) {
                HStack(spacing: 0) {
                    Text(value)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(nsColor: .labelColor))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.leading, 10)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .frame(width: Chrome.controlSize, height: Chrome.controlSize)
                }
                .frame(height: Chrome.controlSize)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(RoundedRectangle(cornerRadius: Chrome.controlRadius, style: .continuous)
                .fill(Color(nsColor: .textBackgroundColor)))
            .background(SettingsMenuAnchorView(anchor: menuAnchor))
            .overlay(RoundedRectangle(cornerRadius: Chrome.controlRadius, style: .continuous)
                .strokeBorder(Color(nsColor: Chrome.hairlineStrong)))
            .frame(width: SettingsMetrics.controlWidth)
            .accessibilityLabel(title)
            .accessibilityValue(value)
        }
        .padding(.vertical, SettingRow.padding)
    }

    private func show() {
        let menu = NSMenu()
        for choice in choices() {
            if choice.isSeparator {
                menu.addItem(.separator())
                continue
            }
            if choice.isHeader {
                menu.addItem(.sectionHeader(title: choice.title))
                continue
            }
            let item = ClosureMenuItem(title: choice.title, handler: choice.pick)
            item.state = choice.isOn ? .on : .off
            menu.addItem(item)
        }
        menuAnchor.pop(menu)
    }
}

/// Where a menu hangs from: a view the size of whatever it is the background
/// of, kept so a button elsewhere in the row can open a menu under it.
@MainActor
final class SettingsMenuAnchor {
    weak var view: NSView?

    /// Open `menu` just under the anchor, from its leading edge and at least
    /// as wide as it.
    func pop(_ menu: NSMenu) {
        guard let view else { return }
        menu.minimumWidth = view.bounds.width
        // The point is the menu's top left. The view isn't flipped, so its
        // bottom edge is zero and "under it" is below that.
        let under = view.isFlipped ? view.bounds.maxY + 4 : -4
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: under), in: view)
    }
}

struct SettingsMenuAnchorView: NSViewRepresentable {
    let anchor: SettingsMenuAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        anchor.view = view
    }
}
