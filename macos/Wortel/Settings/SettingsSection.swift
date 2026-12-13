import Foundation

/// The Settings window's sections, in the sidebar's order: what a new session
/// starts and how it works, how the window looks, the voice call (Debug
/// builds on macOS 26 and later, as the call is), and keeping the app
/// current. Foundation only, so which a build shows and where the window
/// opens are tested (`SettingsSectionTests`).
///
/// The sidebar came on 2026-12-13, when the Voice tab's rows made the window
/// one of 17 rows in three tabs and a fourth section (Appearance) would not
/// fit the titlebar's tab strip (`docs/decisions.md`).
enum SettingsSection: String, CaseIterable {
    case general
    case appearance
    case voice
    case updates

    /// The sidebar's name for it, and the window's title while it is in
    /// front, as Apple's guidance asks of a settings window's panes.
    var title: String {
        switch self {
        case .general: "General"
        case .appearance: "Appearance"
        case .voice: "Voice"
        case .updates: "Updates"
        }
    }

    /// The glyph before its name, as the sidebar's top rows have one.
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .appearance: "circle.lefthalf.filled"
        case .voice: "waveform"
        case .updates: "arrow.down.circle"
        }
    }

    /// The sections a build shows, in order. Voice only where the call
    /// exists: a section that can do nothing is absent, not greyed.
    static func shown(hasVoice: Bool) -> [SettingsSection] {
        allCases.filter { $0 != .voice || hasVoice }
    }

    /// Where the window opens: the section last used, as Apple's guidance
    /// asks, or General when there is none or this build doesn't have it
    /// (Voice, last seen in a Debug build).
    static func opening(stored: String?, shown: [SettingsSection]) -> SettingsSection {
        if let stored, let section = SettingsSection(rawValue: stored), shown.contains(section) { return section }
        return shown.first ?? .general
    }

    /// The section `step` places along the sidebar from this one (an arrow
    /// key): kept at either end rather than wrapping round, as a list's
    /// selection is.
    func moved(by step: Int, in shown: [SettingsSection]) -> SettingsSection {
        guard let at = shown.firstIndex(of: self) else { return shown.first ?? self }
        return shown[min(max(at + step, 0), shown.count - 1)]
    }

    /// Where the section last used is kept, in the app's defaults. A place
    /// in a window, not a setting: nothing reads it but the window.
    static let storedKey = "settings.section"
}
