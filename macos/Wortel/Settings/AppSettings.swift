import Foundation
import Observation

/// The few things that differ per person, and so have a row in the Settings
/// window (⌘,).
///
/// **The rule for what may live here.** Something decided once that truly
/// differs from one person to the next. What is flipped while working stays in
/// the View menu (Sort Unread First, which side the column is on). What the
/// app can know for itself gets no switch at all. Fonts, colours, keys and
/// scrollback are still decided once, in `wortel.conf`, and that file still
/// cannot grow keys. A new row here needs the same argument the first ones
/// had (`docs/decisions.md`, 2026-11-18).
///
/// Only what is plain `UserDefaults` is held here. Automatic updates are
/// Sparkle's own preference (`Updater.updatesAutomatically`) and usage data
/// is `TelemetrySettings`: each has one owner already, and a second copy
/// would be a second thing to keep in step.
///
/// Foundation only, so it can be tested without the app.
@Observable
@MainActor
final class AppSettings {
    static let shared = AppSettings()

    /// Light or dark for the whole app, or the Mac's (`AppAppearance`).
    /// Applied as `NSApp.appearance` by `AppAppearance.apply`, which is the
    /// one thing it changes: everything that is light or dark already follows
    /// the app's appearance (`docs/appearance.md`). System unless chosen.
    var appearance: AppAppearance {
        didSet {
            guard appearance != oldValue else { return }
            defaults.set(appearance.rawValue, forKey: Self.appearanceKey)
            onAppearanceChange?()
        }
    }

    /// Set by the app delegate, which owns `NSApp`; this file is Foundation
    /// only.
    @ObservationIgnored var onAppearanceChange: (() -> Void)?

    /// The commit message box under the changes in Source Control: the
    /// message, the button that drafts one, and Commit. Off for someone whose
    /// agent does the committing, who then reads the pane as a list of what
    /// changed. On unless turned off.
    var showsCommitBox: Bool {
        didSet { defaults.set(showsCommitBox, forKey: Self.commitBoxKey) }
    }

    /// Servers picked from the running-jobs popover, and a ⌘-clicked address
    /// on this Mac in a terminal (`localhost:3000`), open in the Mac's default
    /// browser instead of a tab. The same choice as the checkmark on a
    /// server's right-click menu. App-wide, because which browser you test in
    /// is a habit, not a property of a session. "+" and ⇧⌘B still make a tab;
    /// asking for one is asking for one.
    var opensServersInDefaultBrowser: Bool {
        didSet { defaults.set(opensServersInDefaultBrowser, forKey: Self.serversKey) }
    }

    /// The same choice the way Settings says it: "Open local servers in
    /// Wortel", on unless turned off. The key stays the browser one, so a
    /// choice made before the row was reworded carries over.
    var opensServersInApp: Bool {
        get { !opensServersInDefaultBrowser }
        set { opensServersInDefaultBrowser = !newValue }
    }

    /// The rows over the session list that are hidden (Settings ▸ Appearance).
    /// None unless hidden: someone who works from the keyboard has no use
    /// for a row that only repeats a key, someone coming from the Claude app
    /// looks there first. A hidden row's command and key stay where they
    /// were, in the menus.
    var hiddenSidebarRows: Set<SidebarTopRow> {
        didSet {
            guard hiddenSidebarRows != oldValue else { return }
            defaults.set(hiddenSidebarRows.map(\.rawValue).sorted(), forKey: Self.hiddenSidebarRowsKey)
        }
    }

    /// The order of the rows over the session list, hidden ones included,
    /// so a row shown again comes back where it was. Moved by dragging a row
    /// in the sidebar or in Settings ▸ Appearance's picture. Always all of
    /// them, each once (`SidebarTopRow.order(from:)`); the order they came in
    /// unless moved.
    var sidebarRowOrder: [SidebarTopRow] {
        didSet {
            let order = SidebarTopRow.order(from: sidebarRowOrder.map(\.rawValue))
            if order != sidebarRowOrder {
                sidebarRowOrder = order
                return
            }
            guard sidebarRowOrder != oldValue else { return }
            defaults.set(sidebarRowOrder.map(\.rawValue), forKey: Self.sidebarRowOrderKey)
        }
    }

    /// The rows the sidebar shows, in their order.
    var shownSidebarRows: [SidebarTopRow] {
        sidebarRowOrder.filter { !hiddenSidebarRows.contains($0) }
    }

    /// What a new session's shell is given to run, as written in Settings
    /// (New sessions start with): `claude`, `claude --model opus`, any
    /// command. Empty for a plain terminal, which is how it starts out. Kept
    /// trimmed; what can't be typed is never stored (`NewSessionCommand`).
    var newSessionCommand: String {
        didSet {
            let trimmed = newSessionCommand.trimmingCharacters(in: .whitespaces)
            if trimmed != newSessionCommand {
                newSessionCommand = trimmed
                return
            }
            // Against what was last saved, not `oldValue`: the trim above
            // comes through here a second time, with the untrimmed text as
            // its old value.
            guard newSessionCommand != savedCommand else { return }
            savedCommand = newSessionCommand
            defaults.set(newSessionCommand, forKey: Self.newSessionCommandKey)
            onNewSessionCommandChange?()
        }
    }

    /// Where a session at Home starts, as chosen in Settings (Start folder):
    /// a folder's path, or empty for the Mac's home folder, which is how it
    /// starts out. Read through `StartFolder`, which also answers for a
    /// folder that has gone. Set with `setStartFolder`, so what is kept is
    /// always a tidy path, and choosing the home folder itself keeps nothing.
    private(set) var startFolder: String

    /// Choose the start folder: a path, or nil (or the home folder) for home.
    func setStartFolder(_ path: String?) {
        let stored = path.map { StartFolder.stored(for: $0) } ?? ""
        guard stored != startFolder else { return }
        startFolder = stored
        if stored.isEmpty {
            defaults.removeObject(forKey: Self.startFolderKey)
        } else {
            defaults.set(stored, forKey: Self.startFolderKey)
        }
    }

    /// Whether new sessions start with a command at all, which is when New
    /// Terminal exists.
    var startsSessionsWithCommand: Bool { NewSessionCommand.line(for: newSessionCommand) != nil }

    /// Set by the menu, so its New Terminal item comes and goes with the
    /// command without being asked about on every keypress.
    @ObservationIgnored var onNewSessionCommandChange: (() -> Void)?
    @ObservationIgnored private var savedCommand = ""

    @ObservationIgnored private let defaults: UserDefaults

    static let commitBoxKey = "git.showsCommitBox"
    /// The key the View menu's checkmark wrote before there was a window, so
    /// the choice made there carries over.
    static let serversKey = "browser.opensServersInDefaultBrowser"
    static let newSessionCommandKey = "sessions.newSessionCommand"
    static let startFolderKey = "sessions.startFolder"
    static let appearanceKey = "app.appearance"
    static let hiddenSidebarRowsKey = "sidebar.hiddenTopRows"
    static let sidebarRowOrderKey = "sidebar.topRowOrder"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Absent means on: `bool(forKey:)` would read a key nobody has
        // written as off.
        showsCommitBox = defaults.object(forKey: Self.commitBoxKey) as? Bool ?? true
        opensServersInDefaultBrowser = defaults.bool(forKey: Self.serversKey)
        // Absent, or a value some later build wrote and this one doesn't
        // know, is the Mac's.
        appearance = defaults.string(forKey: Self.appearanceKey).flatMap(AppAppearance.init(rawValue:)) ?? .system
        // A name some later build wrote and this one doesn't know is left
        // out, as if shown.
        hiddenSidebarRows = Set((defaults.stringArray(forKey: Self.hiddenSidebarRowsKey) ?? [])
            .compactMap(SidebarTopRow.init(rawValue:)))
        sidebarRowOrder = SidebarTopRow.order(from: defaults.stringArray(forKey: Self.sidebarRowOrderKey) ?? [])
        let command = (defaults.string(forKey: Self.newSessionCommandKey) ?? "")
            .trimmingCharacters(in: .whitespaces)
        savedCommand = command
        newSessionCommand = command
        startFolder = StartFolder.stored(for: defaults.string(forKey: Self.startFolderKey) ?? "")
    }
}

/// Settings ▸ Appearance: the Mac's light or dark, or one of them always.
enum AppAppearance: String, CaseIterable {
    case system
    case light
    case dark

    /// What the picture under it says. "System" rather than the Mac's own
    /// "Auto": that one names its own schedule, and this follows the Mac
    /// whatever it is set to.
    var title: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

/// The rows over the session list (`SidebarActions`), in the order they come
/// in until someone moves them (`AppSettings.sidebarRowOrder`). Each is a
/// menu command that exists already; Settings ▸ Appearance or the row's
/// right-click can hide any of them.
enum SidebarTopRow: String, CaseIterable {
    case newSession
    case openFolder
    case search
    case inbox
    case settings

    /// The row's name, as the sidebar says it.
    var title: String {
        switch self {
        case .newSession: return "New"
        case .openFolder: return "Open"
        case .search: return "Search"
        case .inbox: return "Inbox"
        case .settings: return "Settings"
        }
    }

    /// Its glyph, the sidebar's.
    var symbol: String {
        switch self {
        case .newSession: return "plus"
        case .openFolder: return "folder"
        case .search: return "magnifyingglass"
        case .inbox: return "tray"
        case .settings: return "gearshape"
        }
    }

    /// An order as stored, made whole: names this build doesn't know (a
    /// later build's rows) are left out, a name twice counts once, and a row
    /// the list doesn't have (one added since it was written) goes in after
    /// the row it follows in `allCases`, or first if it follows none. Nothing
    /// stored is `allCases`.
    static func order(from stored: [String]) -> [SidebarTopRow] {
        var order: [SidebarTopRow] = []
        for name in stored {
            if let row = SidebarTopRow(rawValue: name), !order.contains(row) { order.append(row) }
        }
        for (index, row) in allCases.enumerated() where !order.contains(row) {
            let before = allCases[..<index].last(where: order.contains)
            let at = before.flatMap { order.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            order.insert(row, at: at)
        }
        return order
    }

    /// `order` with the shown rows put in the order `shown` has them, after a
    /// drag among them in the sidebar. A hidden row keeps its place in the
    /// list, so it comes back where it was when shown again. A row in `shown`
    /// that `order` lacks is ignored.
    static func order(_ order: [SidebarTopRow], withShown shown: [SidebarTopRow]) -> [SidebarTopRow] {
        let kept = shown.filter(order.contains)
        let moved = Set(kept)
        var next = kept.makeIterator()
        return order.map { moved.contains($0) ? (next.next() ?? $0) : $0 }
    }
}
