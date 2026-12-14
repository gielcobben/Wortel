import Foundation

/// The Settings window's pages, in the sidebar's order and its groups:
/// what the window does and looks like; how sessions start and what the
/// agents in them know; the voice call and the models it downloads (on
/// macOS 26 and later, as the call is); and privacy, updates and
/// which Wortel this is. Foundation only, so which a build shows, where the
/// window opens and where an arrow goes are tested (`SettingsSectionTests`).
///
/// The sidebar came on 2026-12-13, when the Voice tab's rows made the window
/// one of 17 rows in three tabs and a fourth section (Appearance) would not
/// fit the titlebar's tab strip. On 2026-12-14 the owner asked for more,
/// smaller pages, each about one thing, as System Settings has them: what
/// General, Voice and Updates held was divided by subject, and no row was
/// added (`docs/decisions.md`).
enum SettingsSection: String, CaseIterable {
    case general
    case appearance
    case sessions
    case agents
    case voice
    case models
    case privacy
    case updates
    case about

    /// The sidebar's name for it, and the window's title while it is in
    /// front, as Apple's guidance asks of a settings window's panes.
    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .sessions: "Sessions"
        case .agents: "Agents"
        case .voice: "Voice"
        case .models: "Speech Models"
        case .privacy: "Privacy"
        case .updates: "Updates"
        case .about: "About"
        }
    }

    /// The glyph in its tile, in the sidebar and on its page's card: white
    /// on the section's colour (`tint`), filled where the symbol has a
    /// filled form, as the Mac's own tiles are. About's tile is the app's
    /// icon instead.
    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .appearance: "circle.lefthalf.filled"
        case .sessions: "terminal.fill"
        case .agents: "sparkle"
        case .voice: "waveform"
        case .models: "arrow.down.circle.fill"
        case .privacy: "hand.raised.fill"
        case .updates: "arrow.triangle.2.circlepath"
        case .about: "info.circle.fill"
        }
    }

    /// Which of the sidebar's groups it is in: a small gap between groups,
    /// as System Settings spaces its own.
    var group: Int {
        switch self {
        case .general, .appearance: 0
        case .sessions, .agents: 1
        case .voice, .models: 2
        case .privacy, .updates, .about: 3
        }
    }

    /// The pages a build shows, in order. Voice and its models only where
    /// the call exists: a page that can do nothing is absent, not greyed.
    static func shown(hasVoice: Bool) -> [SettingsSection] {
        allCases.filter { ($0 != .voice && $0 != .models) || hasVoice }
    }

    /// Where the window opens: the page last used, as Apple's guidance
    /// asks, or General when there is none or this build doesn't have it
    /// (Voice, last seen before a move to an older macOS).
    static func opening(stored: String?, shown: [SettingsSection]) -> SettingsSection {
        if let stored, let section = SettingsSection(rawValue: stored), shown.contains(section) { return section }
        return shown.first ?? .general
    }

    /// The page `step` places along the sidebar from this one (an arrow
    /// key): kept at either end rather than wrapping round, as a list's
    /// selection is.
    func moved(by step: Int, in shown: [SettingsSection]) -> SettingsSection {
        guard let at = shown.firstIndex(of: self) else { return shown.first ?? self }
        return shown[min(max(at + step, 0), shown.count - 1)]
    }

    /// Where the page last used is kept, in the app's defaults. A place
    /// in a window, not a setting: nothing reads it but the window.
    static let storedKey = "settings.section"
}
