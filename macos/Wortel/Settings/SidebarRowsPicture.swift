import AppKit
import SwiftUI

// Settings ▸ Sidebar: a picture of the top of a Wortel window on the lake,
// where each of the rows over the session list is clicked to show or hide it.
// An eye stands where a row's "…" stands on hover; a hidden row is faint.
//
// Drawn from the sidebar's own numbers (`SidebarPillRowView`,
// `SidebarActionRowView`) and at its size, never scaled: it is the sidebar,
// not a drawing of one. 85% was tried first and read as zoomed out. The
// window runs off the right, with a sliver of the page past the sidebar, and
// off the bottom under the last row.
// Sketched off a screenshot of the real sidebar at 2x and approved as that
// (2026-12-04), then built from these numbers.

struct SidebarRowsPicture: View {
    @Bindable var settings: AppSettings

    /// The lake left of the window and above it.
    private static let lake: CGFloat = 20
    /// The page's sliver past the sidebar, enough to show the window goes on.
    private static let pageSliver: CGFloat = 16
    /// The sidebar: what the column leaves. 244pt at a 280pt column, the
    /// owner's sidebar, measured.
    private static var sidebarWidth: CGFloat { SettingsMetrics.controlWidth - lake - pageSliver }
    /// The titlebar row over the sidebar, and the air under it before the
    /// first row (`SidebarActions`).
    private static let titlebar: CGFloat = 40
    private static let firstRowTop: CGFloat = titlebar + 8
    /// Where the eye sits, as the slot of a row's "…" does: 24pt in from
    /// the sidebar's edge.
    private static var eyeX: CGFloat { sidebarWidth - 24 }

    var body: some View {
        let width = SettingsMetrics.controlWidth
        let height = Self.lake + Self.firstRowTop
            + CGFloat(SidebarTopRow.allCases.count) * SidebarActionRowView.height + 8
        scene(width: width, height: height)
            .frame(width: width, height: height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Sidebar rows")
    }

    @Environment(\.colorScheme) private var scheme

    private func scene(width: CGFloat, height: CGFloat) -> some View {
        let palette = scheme == .dark ? MiniPalette.dark : MiniPalette.light
        return ZStack(alignment: .topLeading) {
            LinearGradient(colors: [palette.skyTop, palette.skyBottom], startPoint: .top, endPoint: .bottom)
            window
                // Wider and taller than what is left, so its right and bottom
                // edges are never seen.
                .frame(width: width, height: height)
                .offset(x: Self.lake, y: Self.lake)
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }

    private var window: some View {
        let corner = UnevenRoundedRectangle(topLeadingRadius: 13, topTrailingRadius: 13, style: .continuous)
        return ZStack(alignment: .topLeading) {
            // The glass, the page past the sidebar, and its tab row's band.
            Color(nsColor: Self.glass)
            page
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.leading, Self.sidebarWidth)
            titlebarRow
            VStack(spacing: 0) {
                ForEach(SidebarTopRow.allCases, id: \.self) { row in
                    PictureRow(row: row, isShown: !settings.hiddenSidebarRows.contains(row), eyeX: Self.eyeX,
                               width: Self.sidebarWidth) {
                        if settings.hiddenSidebarRows.contains(row) {
                            settings.hiddenSidebarRows.remove(row)
                        } else {
                            settings.hiddenSidebarRows.insert(row)
                        }
                    }
                }
            }
            .padding(.top, Self.firstRowTop)
        }
        .clipShape(corner)
        .overlay(corner.strokeBorder(Color(nsColor: Chrome.hairlineStrong), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
    }

    /// The page beside the sidebar: its tab row's band with the hairline
    /// under it, and the terminal's page. Only a sliver shows.
    private var page: some View {
        VStack(spacing: 0) {
            Color(nsColor: Chrome.content)
                .overlay(Color.primary.opacity(0.09))
                .frame(height: Self.titlebar - 1)
            Color(nsColor: Chrome.hairlineStrong).frame(height: 1)
            Color(nsColor: Chrome.content)
        }
        .overlay(alignment: .leading) {
            Color(nsColor: Chrome.hairlineStrong).frame(width: 1)
        }
    }

    /// The traffic lights, the sidebar's button and back and forward, where
    /// the window has them.
    private var titlebarRow: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(Self.lights.enumerated()), id: \.offset) { index, colour in
                Circle()
                    .fill(colour)
                    .overlay(Circle().strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
                    .frame(width: 13, height: 13)
                    .position(x: 18.75 + 23 * CGFloat(index), y: 19.75)
            }
            glyph("sidebar.left", size: 15).position(x: 91.5, y: 19.75)
            // Back and forward keep their distance from the sidebar's edge.
            glyph("chevron.left", size: 15).position(x: Self.sidebarWidth - 55, y: 19.75)
            glyph("chevron.right", size: 15).opacity(0.4).position(x: Self.sidebarWidth - 22, y: 19.75)
        }
        .frame(width: Self.sidebarWidth, height: Self.titlebar, alignment: .topLeading)
    }

    private func glyph(_ name: String, size: CGFloat) -> some View {
        Image(systemName: name)
            .font(.system(size: size, weight: .regular))
            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
    }

    private static let lights = [
        Color(red: 1.0, green: 0.37, blue: 0.34),
        Color(red: 1.0, green: 0.74, blue: 0.18),
        Color(red: 0.16, green: 0.78, blue: 0.25),
    ]

    /// The sidebar's glass as it looks over the lake, fixed per appearance:
    /// the material itself shows the desktop, which this picture can't.
    /// Light measured off the owner's sidebar at 2x (2026-12-04).
    private static let glass = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.16, green: 0.16, blue: 0.17, alpha: 1)
            : NSColor(srgbRed: 239 / 255, green: 238 / 255, blue: 236 / 255, alpha: 1)
    }
}

/// One row of the picture: the sidebar's glyph and name where the sidebar
/// draws them, and the eye. A click anywhere on it shows or hides the row,
/// and the pointer over it lights it as the sidebar does.
private struct PictureRow: View {
    let row: SidebarTopRow
    let isShown: Bool
    let eyeX: CGFloat
    let width: CGFloat
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: toggle) {
            ZStack(alignment: .topLeading) {
                if hovering {
                    RoundedRectangle(cornerRadius: SidebarPillRowView.pillRadius, style: .continuous)
                        .fill(Color.primary.opacity(SidebarPillRowView.hoverAlpha))
                        .padding(.horizontal, SidebarPillRowView.pillInset.width)
                        .padding(.vertical, SidebarPillRowView.pillInset.height)
                }
                Group {
                    // The glyph centred on the rows' one axis, the name at
                    // 44 (`SidebarActionRowView.layout`).
                    Image(systemName: row.symbol)
                        .font(.system(size: 14, weight: .regular))
                        .position(x: SidebarPillRowView.textLeading + 9, y: SidebarActionRowView.height / 2)
                    Text(row.title)
                        .font(.system(size: SidebarPillRowView.nameFont))
                        .fixedSize()
                        .frame(width: 180, alignment: .leading)
                        .position(x: 44 + 90, y: SidebarActionRowView.height / 2)
                }
                // The sidebar's text on its glass measures 70% black, where
                // the label colour on an opaque page is 85%.
                .foregroundStyle(Color(nsColor: .labelColor).opacity(0.82))
                .opacity(isShown ? 1 : 0.32)
                Image(systemName: isShown ? "eye" : "eye.slash")
                    .font(.system(size: 13, weight: .regular))
                    .foregroundStyle(Color.primary.opacity(isShown ? 0.5 : 0.22))
                    .position(x: eyeX, y: SidebarActionRowView.height / 2)
            }
            .frame(width: width, height: SidebarActionRowView.height, alignment: .topLeading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(row.title)
        .accessibilityValue(isShown ? "Shown" : "Hidden")
        .accessibilityHint(isShown ? "Hides it in the sidebar" : "Shows it in the sidebar")
    }
}
