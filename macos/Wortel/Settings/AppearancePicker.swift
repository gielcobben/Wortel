import AppKit
import SwiftUI

// Settings ▸ Appearance: System, Light or Dark, chosen from three small
// pictures of the window, as the Mac's own System Settings ▸ Appearance has
// them. They came first on 2026-12-04 and went, because with the sidebar's
// picture right under them in one row they said the same thing twice; a
// switch took their place. Since 2026-12-13 Appearance is a page of its own
// and the sidebar's picture a group of its own under them, and the switch,
// on the controls' column beside a name that repeated the page's title, is
// gone. The choice is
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

/// Light, Dark and System as three pictures of a Wortel window on the lake,
/// each with its name under it, the chosen one ringed in the accent. A click
/// on one chooses it; with the keyboard, left and right move the choice, and
/// VoiceOver hears a radio group.
struct ThemePicker: View {
    @Binding var selection: AppAppearance

    private static let order: [AppAppearance] = [.system, .light, .dark]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Self.order, id: \.self) { mode in
                ThemeChoice(mode: mode, isChosen: selection == mode) { selection = mode }
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 16)
        .padding(.bottom, 12)
        .focusable()
        .onKeyPress(.leftArrow) { step(-1) }
        .onKeyPress(.rightArrow) { step(1) }
        .accessibilityRepresentation {
            Picker("Appearance", selection: $selection) {
                ForEach(Self.order, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.radioGroup)
        }
    }

    private func step(_ by: Int) -> KeyPress.Result {
        guard let at = Self.order.firstIndex(of: selection),
              Self.order.indices.contains(at + by) else { return .handled }
        selection = Self.order[at + by]
        return .handled
    }
}

private struct ThemeChoice: View {
    let mode: AppAppearance
    let isChosen: Bool
    let choose: () -> Void

    static let size = CGSize(width: 120, height: 76)
    private static let radius: CGFloat = 8
    /// The ring's width and the air between it and the picture.
    private static let ring: CGFloat = 3
    private static let gap: CGFloat = 1

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 6) {
                picture
                    .frame(width: Self.size.width, height: Self.size.height)
                    .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                        .strokeBorder(Color(nsColor: Chrome.hairlineStrong), lineWidth: 0.5))
                    .padding(Self.ring + Self.gap)
                    .overlay(RoundedRectangle(cornerRadius: Self.radius + Self.ring + Self.gap, style: .continuous)
                        .strokeBorder(isChosen ? Color(nsColor: .controlAccentColor) : .clear, lineWidth: Self.ring))
                Text(mode.title)
                    .font(.system(size: 12, weight: isChosen ? .medium : .regular))
                    .foregroundStyle(Color(nsColor: isChosen ? .labelColor : .secondaryLabelColor))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(mode == .system ? "Follows the Mac" : "")
    }

    @ViewBuilder private var picture: some View {
        switch mode {
        case .light: MiniWindow(dark: false)
        case .dark: MiniWindow(dark: true)
        // The Mac's own: light on the left, dark on the right.
        case .system:
            MiniWindow(dark: false)
                .overlay {
                    MiniWindow(dark: true)
                        .mask(HStack(spacing: 0) {
                            Color.clear
                            Color.black
                        })
                }
        }
    }
}

/// The top left of a Wortel window on the lake, at the size of a choice:
/// the traffic lights, the sidebar's glass with three rows and the first
/// one's pill, and the page beside it. In one appearance whatever the app's
/// is, so Light and Dark always look like themselves.
private struct MiniWindow: View {
    let dark: Bool

    var body: some View {
        let lake = dark ? Lake.dark : Lake.light
        let size = ThemeChoice.size
        let corner = UnevenRoundedRectangle(topLeadingRadius: 6, style: .continuous)
        ZStack(alignment: .topLeading) {
            LinearGradient(colors: [lake.top, lake.bottom], startPoint: .top, endPoint: .bottom)
            ZStack(alignment: .topLeading) {
                color(SidebarRowsPicture.glass)
                // The page, under the titlebar row, beside the sidebar.
                color(Chrome.content)
                    .overlay(alignment: .leading) { color(Chrome.hairline).frame(width: 0.5) }
                    .padding(.leading, 44)
                    .padding(.top, 16)
                HStack(spacing: 3.5) {
                    ForEach(0..<3, id: \.self) { _ in
                        Circle().fill(color(Chrome.hairlineStrong)).frame(width: 5, height: 5)
                    }
                }
                .offset(x: 7, y: 6)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(0..<3, id: \.self) { index in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(color(Chrome.textOnGlass).opacity(0.35))
                            .frame(width: index == 1 ? 18 : 24, height: 3)
                            .padding(.leading, 6)
                            .frame(width: 38, height: 8, alignment: .leading)
                            .background(index == 0
                                ? RoundedRectangle(cornerRadius: 3).fill(color(Chrome.raisedOnBand)) : nil)
                    }
                }
                .offset(x: 3, y: 22)
            }
            .clipShape(corner)
            .overlay(corner.strokeBorder(color(Chrome.hairlineStrong), lineWidth: 0.5))
            .frame(width: size.width - 14, height: size.height - 12)
            .offset(x: 14, y: 12)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    /// One of the app's colours as it is in this picture's appearance.
    private func color(_ dynamic: NSColor) -> Color {
        var fixed = dynamic
        NSAppearance(named: dark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            fixed = dynamic.usingColorSpace(.sRGB) ?? dynamic
        }
        return Color(nsColor: fixed)
    }
}
