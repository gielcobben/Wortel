import Foundation

/// The Settings window's six pages, in the sidebar's order and its groups:
/// what the window does and looks like; the voice call and the models it
/// downloads (on macOS 26 and later, as the call is); and privacy and
/// updates, which holds About as its last section. Foundation only, so which
/// a build shows, where the window opens and where an arrow goes are tested
/// (`SettingsSectionTests`).
///
/// The sidebar came on 2026-12-13, when the Voice tab's rows made the window
/// one of 17 rows in three tabs and a fourth section (Appearance) would not
/// fit the titlebar's tab strip. On 2026-12-14 the owner asked first for more,
/// smaller pages, nine of them, and the same day, after clicking through
/// them, for fewer: six, and a window about 560pt tall. No row was added
/// either time (`docs/decisions.md`).
enum SettingsSection: String, CaseIterable {
    case general
    case appearance
    case voice
    case models
    case privacy
    case updates

    /// The sidebar's name for it, and the window's title while it is in
    /// front, as Apple's guidance asks of a settings window's panes.
    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .voice: "Voice"
        case .models: "Speech Models"
        case .privacy: "Privacy"
        case .updates: "Updates"
        }
    }

    /// The glyph in its tile, in the sidebar and on its page's card: white
    /// on the section's colour (`tint`), filled where the symbol has a
    /// filled form, as the Mac's own tiles are.
    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .appearance: "circle.lefthalf.filled"
        case .voice: "waveform"
        case .models: "arrow.down.circle.fill"
        case .privacy: "hand.raised.fill"
        case .updates: "arrow.triangle.2.circlepath"
        }
    }

    /// Which of the sidebar's groups it is in: a small gap between groups,
    /// as System Settings spaces its own.
    var group: Int {
        switch self {
        case .general, .appearance: 0
        case .voice, .models: 1
        case .privacy, .updates: 2
        }
    }

    /// The page that now holds a page this build has taken away: Sessions and
    /// Agents are in General, About in Updates. A stored name of one of them
    /// opens its new home.
    static func replacement(for stored: String) -> SettingsSection? {
        switch stored {
        case "sessions", "agents": .general
        case "about": .updates
        default: nil
        }
    }

    /// The pages a build shows, in order. Voice and its models only where
    /// the call exists: a page that can do nothing is absent, not greyed.
    static func shown(hasVoice: Bool) -> [SettingsSection] {
        allCases.filter { ($0 != .voice && $0 != .models) || hasVoice }
    }

    /// Where the window opens: the page last used, as Apple's guidance
    /// asks, or General when there is none or this build doesn't have it
    /// (Voice, last seen before a move to an older macOS). A page that was
    /// folded into another opens the one that holds it now.
    static func opening(stored: String?, shown: [SettingsSection]) -> SettingsSection {
        if let stored {
            let section = SettingsSection(rawValue: stored) ?? replacement(for: stored)
            if let section, shown.contains(section) { return section }
        }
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
