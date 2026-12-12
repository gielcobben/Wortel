import SwiftUI

// The Settings window's page, in Wortel's own drawing: the app's 13pt type,
// its hairlines, its 28pt controls with 8pt corners, in boxes on an opaque
// page under a titlebar row (`SettingsWindowController`). The system's
// preferences window came before it (37b52e6) and was used for an afternoon;
// this is the one that stayed.
//
// Every row is a name and one short grey line saying what it does, and the
// whole of that text is the switch's to click.

/// The two tabs of the titlebar row.
enum SettingsTab: String, CaseIterable {
    case general = "General"
    #if DEBUG
    /// The voice call prototype's settings (`VoiceRows`): Debug builds on
    /// macOS 26 and later, as the call itself is.
    case voice = "Voice"
    #endif
    case updates = "Updates"

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .updates: return "arrow.down.circle"
        #if DEBUG
        case .voice: return "waveform"
        #endif
        }
    }

    /// The tabs this build and this Mac have.
    static var shown: [SettingsTab] {
        allCases.filter { tab in
            #if DEBUG
            if tab == .voice, #unavailable(macOS 26.0) { return false }
            #endif
            return true
        }
    }
}

/// What the window is showing, shared by the titlebar row and the page under
/// it: which tab is in front, the command as it stands in its field, and the
/// agents found on this Mac.
///
/// The command being typed lives here and not in the field's own view,
/// because the field goes away with its tab: typed and not yet saved, it was
/// lost by a click on Updates, and by closing the window. Whoever takes the
/// field away saves it first (`commitCommand`).
@Observable
@MainActor
final class SettingsTabState {
    var tab: SettingsTab = .general
    /// The field's text. Saved when you are done with it, never per
    /// keystroke: ⌘N pressed while it still says `cla` must start what was
    /// last saved, not half a word.
    var commandDraft: String
    /// Asked of the login shell once, when the window opens
    /// (`AgentDiscovery`). Empty until it answers: the field works without.
    var agentsFound: [String] = []

    @ObservationIgnored private let settings: AppSettings

    init(settings: AppSettings) {
        self.settings = settings
        commandDraft = settings.newSessionCommand
    }

    /// What is wrong with the text in the field, if anything.
    var commandProblem: NewSessionCommand.Problem? {
        if case .failure(let problem) = NewSessionCommand.check(commandDraft) { return problem }
        return nil
    }

    /// Save the field: on Return, on leaving it, on leaving its tab, on the
    /// window closing. A line that can't be typed into a shell is never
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

    func show(_ tab: SettingsTab) {
        commitCommand()
        self.tab = tab
    }
}

enum SettingsMetrics {
    /// The window's one width. It changes only its height between tabs. Wide
    /// enough for a row's name and line on the left and its control on the
    /// right, as System Settings lays its rows out. 520, so the sidebar's
    /// picture is a sidebar of the usual 244pt at 100% (480 left it 204).
    static let width: CGFloat = 520
    /// The column on the right every control shares, so the field, the
    /// appearance pictures, the sidebar's picture and the switches all end
    /// on one edge, and those that fill it start on one too.
    static let controlWidth: CGFloat = 280
    /// The page's inset from the window's edges, and the gap between boxes.
    static let inset: CGFloat = 16
    static let boxGap: CGFloat = 12
}

/// The page under the titlebar row: the rows of the tab in front, held to
/// the top of the page and clipped to it.
///
/// The rows are laid over the page, not laid out in it, so the page is
/// whatever size the window gives it and the rows keep their own. While the
/// window's height is still on its way to a taller tab's, the rows are simply
/// cut off at the bottom. Sized by the window instead, rows taller than the
/// page were centred on it, and their top ran up over the titlebar row for
/// the length of the animation.
struct SettingsPage: View {
    let state: SettingsTabState
    @Bindable var settings: AppSettings
    let updater: Updater
    /// The rows' height, whenever it changes: the window follows it.
    let onHeight: (CGFloat) -> Void

    var body: some View {
        Color.clear
            .overlay(alignment: .top) {
                SettingsRows(state: state, settings: settings, updater: updater)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: { onHeight($0) })
            }
            .clipped()
    }
}

/// The rows themselves, at the window's width and their own height: what the
/// window is measured from before it is first shown.
struct SettingsRows: View {
    let state: SettingsTabState
    @Bindable var settings: AppSettings
    let updater: Updater

    var body: some View {
        VStack(alignment: .leading, spacing: SettingsMetrics.boxGap) {
            switch state.tab {
            case .general: GeneralRows(state: state, settings: settings)
            case .updates: UpdatesRows(updater: updater)
            #if DEBUG
            case .voice:
                if #available(macOS 26.0, *) { VoiceRows() }
            #endif
            }
        }
        .padding(SettingsMetrics.inset)
        .frame(width: SettingsMetrics.width, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// The titlebar row's tabs, drawn as every tab in the app is
/// (`SideTabStrip`): 28pt high with 8pt corners, a glyph and the name, the
/// one in front on the band's own selection fill with a hairline, the other
/// quiet until the pointer is over it. No close button, so the name has the
/// same 10pt after it as before the glyph.
struct SettingsTabStrip: View {
    @Bindable var state: SettingsTabState

    var body: some View {
        HStack(spacing: 4) {
            ForEach(SettingsTab.shown, id: \.self) { tab in
                SettingsTabButton(tab: tab, isActive: state.tab == tab) { state.show(tab) }
            }
        }
    }
}

private struct SettingsTabButton: View {
    let tab: SettingsTab
    let isActive: Bool
    let select: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: select) {
            HStack(spacing: 8) {
                Image(systemName: tab.symbol)
                    .font(.system(size: 14))
                    .frame(width: 16, height: 16)
                Text(tab.rawValue)
                    .font(.system(size: 13))
            }
            .foregroundStyle(Color(nsColor: isActive ? .labelColor : .secondaryLabelColor))
            .padding(.horizontal, 10)
            .frame(height: Chrome.controlSize)
            .background {
                let shape = RoundedRectangle(cornerRadius: Chrome.controlRadius, style: .continuous)
                if isActive {
                    shape.fill(Color(nsColor: Chrome.raisedOnBand))
                        .overlay(shape.strokeBorder(Color(nsColor: Chrome.hairlineStrong), lineWidth: 0.5))
                        .shadow(color: .black.opacity(0.06), radius: 1.5, y: 1)
                } else if hovering {
                    shape.fill(Color(nsColor: Chrome.hoverFill))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

/// General: what a new session starts, what the window looks like (light
/// or dark, the rows over the sidebar's list), and the rest.
private struct GeneralRows: View {
    let state: SettingsTabState
    @Bindable var settings: AppSettings

    var body: some View {
        // What a new session starts, and where it starts when no folder says.
        SettingsBox {
            CommandRow(state: state, command: settings.newSessionCommand)
            Hairline()
            StartFolderRow(settings: settings)
        }
        // Light or dark, and the rows over the sidebar's list: one row, one
        // picture of the window (`AppearanceRow`).
        SettingsBox {
            AppearanceRow(settings: settings)
        }
        SettingsBox {
            SwitchRow(title: "Commit box", note: "The message field in Source Control.",
                      isOn: $settings.showsCommitBox)
            Hairline()
            SwitchRow(title: "Open local servers in Wortel", note: "Other links open in your browser.",
                      isOn: $settings.opensServersInApp)
        }
    }
}

/// Updates: keeping the app current, and what it reports.
///
/// **A row that cannot do anything is absent, not greyed** (DESIGN.md). A
/// development build doesn't update and doesn't report, so it has neither
/// row. The tab stays, with one line saying so, since a window whose tabs
/// come and go with the build is a different window to test.
private struct UpdatesRows: View {
    let updater: Updater
    /// `TelemetrySettings` is static `UserDefaults`, which SwiftUI can't
    /// watch, and the sidebar's ⓘ flips the same preference. Read when the
    /// view is made and again whenever a window becomes key.
    @State private var sharesUsageData = TelemetrySettings.isEnabledByUser

    var body: some View {
        SettingsBox {
            if updater.isAvailable {
                SwitchRow(title: "Update automatically", note: "New versions install when you quit.",
                          isOn: Binding(get: { updater.updatesAutomatically },
                                        set: { updater.setUpdatesAutomatically($0) }))
                // Anyone who updates can join the betas here; a tester handed
                // a beta DMG is already on (`Updater.joinBetaOnce`) and leaves
                // here.
                Hairline()
                SwitchRow(title: "Beta updates", note: "New versions a few days before everyone else.",
                          isOn: Binding(get: { updater.getsBetaUpdates },
                                        set: { updater.setGetsBetaUpdates($0) }))
            }
            if updater.isAvailable, TelemetrySettings.isSwitchable { Hairline() }
            if TelemetrySettings.isSwitchable {
                SwitchRow(title: "Share anonymous usage data",
                          note: "Which features are used, never your work.",
                          isOn: Binding(get: { sharesUsageData },
                                        set: {
                                            sharesUsageData = $0
                                            Telemetry.setReporting($0)
                                        }))
            }
            if !updater.isAvailable, !TelemetrySettings.isSwitchable {
                RowLabel(title: "Nothing to set in this build",
                         note: "A development build doesn't update itself and reports nothing.")
                    .padding(.vertical, SettingRow.padding)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { _ in
            sharesUsageData = TelemetrySettings.isEnabledByUser
        }
    }
}

enum SettingRow {
    /// Above and under each row's two lines.
    static let padding: CGFloat = 10
    /// Above and under a row whose control is a picture.
    static let pictureRowPadding: CGFloat = 12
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
    var body: some View {
        Rectangle()
            .fill(Color(nsColor: Chrome.hairline))
            .frame(height: 1)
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
/// The text and its saving are `SettingsTabState`'s, which outlives this
/// view. This is the field's drawing, and the two moments it can see for
/// itself: Return, and the keyboard leaving it.
private struct CommandRow: View {
    @Bindable var state: SettingsTabState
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
