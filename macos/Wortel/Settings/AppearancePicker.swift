import AppKit
import SwiftUI

// Settings ▸ Appearance: System, Light or Dark in a switch, over a picture of
// the window that shows the choice (`SidebarRowsPicture`). Three small
// pictures of a window to pick from came first, as the Mac's own System
// Settings ▸ Appearance has; with the sidebar's picture under them they said
// the same thing twice (2026-12-04). The choice is
// applied as `NSApp.appearance` and nothing else: the terminals, the keeper,
// the agents restarted to repaint and every layer already follow the app's
// appearance (`docs/appearance.md`), so a choice here reaches them by the same
// road a change of the Mac's does.

extension AppAppearance {
    /// `nil` hands the app back to the Mac.
    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }

    /// Make it the app's. Before the first window and before libghostty is
    /// started at launch, so the terminals and the keeper are told the right
    /// one from the start, and again at every choice.
    @MainActor
    func apply() {
        NSApp.appearance = nsAppearance
    }

    /// The glyph before its name in the switch: the Mac's half circle for
    /// following it, a sun, a moon.
    var symbol: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }
}

/// The row: its name and lines on the left, and on the column at the right
/// the switch with the picture under it. The switch is as wide as the
/// picture and a control's height, so the column reads field, switch,
/// picture on the same two edges.
struct AppearanceRow: View {
    @Bindable var settings: AppSettings

    /// A control's 28pt, less the switch's 2pt of padding either side.
    private static let partHeight = Chrome.controlSize - 4

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            // A line for each question: what System is, how the picture's
            // rows move, and whether a row turned off still has its key.
            RowLabel(title: "Appearance",
                     note: "System follows the Mac.\nDrag a row to move it.\nHide one, keep its shortcut.")
                // The name on the switch's centre line: a 28pt control
                // beside a 16pt line of text.
                .padding(.top, (Chrome.controlSize - 16) / 2)
            VStack(spacing: 8) {
                ModeSwitch(modes: AppAppearance.allCases, selection: $settings.appearance, title: \.title,
                           symbol: \.symbol, fillsWidth: true, partHeight: Self.partHeight)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("Appearance")
                SidebarRowsPicture(settings: settings)
            }
            .frame(width: SettingsMetrics.controlWidth)
        }
        .padding(.vertical, SettingRow.pictureRowPadding)
    }
}
