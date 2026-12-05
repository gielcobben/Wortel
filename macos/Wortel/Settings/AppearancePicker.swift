import AppKit
import SwiftUI

// Settings ▸ Appearance: three pictures of a Wortel window, as the Mac's own
// System Settings ▸ Appearance offers Light, Dark and Auto. The choice is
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
}

/// The row: its name on the left, and the three pictures across the column
/// on the right, each with its name under it. A click on a picture or its
/// name picks it.
struct AppearanceRow: View {
    @Bindable var settings: AppSettings

    /// Between two pictures. The three fill the column edge to edge.
    private static let gap: CGFloat = 11

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text("Appearance")
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: .labelColor))
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .top, spacing: Self.gap) {
                ForEach(AppAppearance.allCases, id: \.self) { choice in
                    AppearanceOption(choice: choice, isSelected: settings.appearance == choice) {
                        settings.appearance = choice
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(width: SettingsMetrics.controlWidth)
            // One group of three, so VoiceOver says which of them is chosen
            // and not three unrelated buttons.
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Appearance")
        }
        .padding(.vertical, SettingRow.pictureRowPadding)
    }
}

private struct AppearanceOption: View {
    let choice: AppAppearance
    let isSelected: Bool
    let pick: () -> Void

    /// The picture's corners; the ring around it is drawn `ringGap` out from
    /// them, with corners to match.
    private static let radius: CGFloat = 7
    private static let ringGap: CGFloat = 3
    private static let ringWidth: CGFloat = 2.5

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 6) {
                AppearanceThumbnail(choice: choice)
                    .aspectRatio(1.6, contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: Self.radius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
                        .strokeBorder(Color(nsColor: Chrome.hairlineStrong), lineWidth: 0.5))
                    // The ring sits outside the picture, as System Settings
                    // draws it, so the pictures line up with the column's
                    // edges. It takes no room, so picking moves nothing.
                    .overlay {
                        if isSelected {
                            RoundedRectangle(cornerRadius: Self.radius + Self.ringGap + Self.ringWidth,
                                             style: .continuous)
                                .strokeBorder(Color.accentColor, lineWidth: Self.ringWidth)
                                .padding(-(Self.ringGap + Self.ringWidth))
                        }
                    }
                Text(choice.title)
                    .font(.system(size: 12, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(Color(nsColor: isSelected ? .labelColor : .secondaryLabelColor))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Appearance: \(choice.title)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A Wortel window, small, on a foggy lake: the sidebar on the glass with its
/// traffic lights and a selected session, and the terminal's page with a few
/// lines and the cursor. System is the light one with the dark one over its
/// right half, as the Mac draws Auto.
///
/// Drawn in fixed colours, not the app's dynamic ones: the Light picture is
/// light in a dark app, and the other way round.
private struct AppearanceThumbnail: View {
    let choice: AppAppearance

    var body: some View {
        switch choice {
        case .light: MiniWindowScene(palette: .light)
        case .dark: MiniWindowScene(palette: .dark)
        case .system:
            MiniWindowScene(palette: .light)
                .overlay {
                    MiniWindowScene(palette: .dark)
                        .mask(alignment: .trailing) {
                            GeometryReader { geo in
                                Rectangle().frame(width: geo.size.width / 2)
                                    .frame(maxWidth: .infinity, alignment: .trailing)
                            }
                        }
                }
        }
    }
}

/// One appearance's colours, from `Chrome` and the bundled themes, fixed.
/// The sidebar's picture stands on the same lake (`SidebarRowsPicture`).
struct MiniPalette {
    let skyTop: Color
    let skyBottom: Color
    let glass: Color
    let page: Color
    let edge: Color
    let text: Color
    let faint: Color
    let pill: Color
    /// The themes' cursor, DESIGN.md's `--accent` for the terminal.
    let cursor: Color

    static let light = MiniPalette(
        skyTop: Color(red: 0.86, green: 0.90, blue: 0.93),
        skyBottom: Color(red: 0.70, green: 0.77, blue: 0.83),
        glass: Color(white: 0.96).opacity(0.86),
        page: .white,
        edge: .black.opacity(0.14),
        text: .black.opacity(0.30),
        faint: .black.opacity(0.14),
        pill: .black.opacity(0.08),
        cursor: Color(red: 0x00 / 255, green: 0x70 / 255, blue: 0xF5 / 255))

    static let dark = MiniPalette(
        skyTop: Color(red: 0.24, green: 0.29, blue: 0.35),
        skyBottom: Color(red: 0.10, green: 0.13, blue: 0.17),
        glass: Color(white: 0.17).opacity(0.90),
        // Chrome.content's dark #1F1F1F.
        page: Color(red: 0.122, green: 0.122, blue: 0.122),
        edge: .white.opacity(0.16),
        text: .white.opacity(0.42),
        faint: .white.opacity(0.18),
        pill: .white.opacity(0.10),
        cursor: Color(red: 0x4A / 255, green: 0x9B / 255, blue: 0xFF / 255))
}

/// The lake and the window on it, the window's top left in from the
/// picture's and its other two edges cut off, as the Mac's pictures are.
private struct MiniWindowScene: View {
    let palette: MiniPalette

    var body: some View {
        GeometryReader { geo in
            let unit = geo.size.width / 94
            ZStack(alignment: .topLeading) {
                LinearGradient(colors: [palette.skyTop, palette.skyBottom],
                               startPoint: .top, endPoint: .bottom)
                MiniWindow(palette: palette, unit: unit)
                    .frame(width: geo.size.width, height: geo.size.height)
                    .offset(x: 12 * unit, y: 9 * unit)
            }
        }
    }
}

/// The window itself, drawn to a unit of a 94-point-wide picture so it
/// scales with the box.
private struct MiniWindow: View {
    let palette: MiniPalette
    let unit: CGFloat

    var body: some View {
        let corner = RoundedRectangle(cornerRadius: 5 * unit, style: .continuous)
        HStack(spacing: 0) {
            sidebar
                .frame(width: 26 * unit)
            page
                .padding(.top, 9 * unit)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.glass)
        .clipShape(corner)
        .overlay(corner.strokeBorder(palette.edge, lineWidth: 0.5))
        .shadow(color: .black.opacity(0.18), radius: 2 * unit, y: unit)
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3.5 * unit) {
            HStack(spacing: 2.2 * unit) {
                dot(Color(red: 1.0, green: 0.37, blue: 0.34))
                dot(Color(red: 1.0, green: 0.74, blue: 0.18))
                dot(Color(red: 0.16, green: 0.78, blue: 0.25))
            }
            .padding(.bottom, 2.5 * unit)
            // The selected session, then three more.
            bar(width: 14, color: palette.text)
                .padding(.horizontal, 2 * unit)
                .frame(width: 22 * unit, height: 5.5 * unit, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 1.8 * unit, style: .continuous).fill(palette.pill))
                .padding(.leading, -2 * unit)
            bar(width: 11, color: palette.faint)
            bar(width: 15, color: palette.faint)
            bar(width: 9, color: palette.faint)
        }
        .padding(.leading, 4.5 * unit)
        .padding(.top, 3.5 * unit)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 3.2 * unit) {
            bar(width: 30, color: palette.text)
            bar(width: 44, color: palette.faint)
            bar(width: 22, color: palette.faint)
            HStack(spacing: 1.5 * unit) {
                bar(width: 12, color: palette.text)
                // The cursor: the only colour in the app that isn't a state.
                RoundedRectangle(cornerRadius: 0.5 * unit)
                    .fill(palette.cursor)
                    .frame(width: 2.6 * unit, height: 4.5 * unit)
            }
        }
        .padding(.leading, 6 * unit)
        .padding(.top, 6 * unit)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(UnevenRoundedRectangle(topLeadingRadius: 3.5 * unit, style: .continuous)
            .fill(palette.page))
    }

    private func dot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 3.6 * unit, height: 3.6 * unit)
    }

    private func bar(width: CGFloat, color: Color) -> some View {
        Capsule().fill(color).frame(width: width * unit, height: 2.4 * unit)
    }
}
