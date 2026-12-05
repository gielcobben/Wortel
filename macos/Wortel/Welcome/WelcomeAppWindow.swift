import AppKit
import SwiftUI

/// A line of the terminal in `WelcomeAppWindow`.
enum WelcomeTerminalLine {
    case prompt(place: String, command: String)
    case step(String)
    case good(String)
}

/// The app's window standing on a photo, from its top-left corner: the
/// sidebar whole, and the terminal beside it running off the photo's right
/// and bottom edges, as a window does that is larger than what shows of it.
/// Pages 3 and 5 had the sidebar's piece alone on a card, and the owner
/// asked for "the rest of the app window to the right and bottom" of it
/// (2026-12-04).
///
/// Drawn at the app's own sizes (`DESIGN.md`, Sidebar), never scaled: the
/// titlebar row, the four rows over the list, then the caller's sections,
/// whose dots are the sidebar's real ones.
struct WelcomeAppWindow<Sidebar: View>: View {
    static var sidebarWidth: CGFloat { 240 }

    /// Where the window's corner stands on the photo.
    let origin: CGPoint
    let tabSymbol: String
    let tabTitle: String
    let lines: [WelcomeTerminalLine]
    @ViewBuilder var sidebar: Sidebar

    var body: some View {
        Color.clear
            .overlay(alignment: .topLeading) {
                window
                    // Larger than the photo, whatever the origin.
                    .frame(width: 640, height: 600)
                    .offset(x: origin.x, y: origin.y)
            }
            .clipShape(RoundedRectangle(cornerRadius: WelcomeMetrics.stageRadius, style: .continuous))
    }

    private var window: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                lights
                // 8pt under the titlebar row, then New, Open, Search and
                // Settings, then the list (`SidebarActions`).
                VStack(alignment: .leading, spacing: 0) {
                    WelcomeSidebarTopRows()
                    sidebar
                }
                .padding(.top, 8)
                .padding(.horizontal, 8)
                Spacer(minLength: 0)
            }
            .frame(width: Self.sidebarWidth)
            terminal
        }
        .background {
            ZStack {
                Rectangle().fill(.regularMaterial)
                Color(nsColor: Chrome.sidebar)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Color(nsColor: Chrome.hairlineStrong), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.22), radius: 24, x: 0, y: 16)
    }

    /// The titlebar row over the sidebar, where the window has its parts
    /// (`SidebarRowsPicture` has the same numbers): the traffic lights, the
    /// sidebar's button, and back and forward at the sidebar's far end.
    private var lights: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(Self.lightColours.enumerated()), id: \.offset) { index, colour in
                Circle()
                    .fill(colour)
                    .overlay(Circle().strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
                    .frame(width: 13, height: 13)
                    .position(x: 18.75 + 23 * CGFloat(index), y: 19.75)
            }
            Image(systemName: "sidebar.left")
                .font(.system(size: 15))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .position(x: 91.5, y: 19.75)
            Image(systemName: "chevron.left")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .position(x: Self.sidebarWidth - 56, y: 19.75)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                .position(x: Self.sidebarWidth - 22, y: 19.75)
        }
        .frame(width: Self.sidebarWidth, height: 40, alignment: .topLeading)
    }

    private static var lightColours: [Color] {
        [Color(red: 1.0, green: 0.37, blue: 0.34),
         Color(red: 1.0, green: 0.74, blue: 0.18),
         Color(red: 0.16, green: 0.78, blue: 0.25)]
    }

    /// The session's tab in the titlebar's row, and its terminal.
    private var terminal: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: tabSymbol)
                        .font(.system(size: 14))
                        .foregroundStyle(Color(nsColor: Chrome.glyphOnGlass))
                        .frame(width: 16)
                    Text(tabTitle)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(nsColor: Chrome.textOnGlass))
                        .lineLimit(1)
                        .fixedSize()
                }
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(nsColor: Chrome.selectedFill)))
                Image(systemName: "plus")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(nsColor: Chrome.glyphOnGlass))
                    .frame(width: 28, height: 28)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .frame(height: 40)
            .overlay(alignment: .bottom) {
                Rectangle().fill(Color(nsColor: Chrome.hairline)).frame(height: 1)
            }
            // The terminal's own type (`Resources/wortel.conf`, `DESIGN.md`):
            // 14pt medium, lines 19pt apart, 5pt in from the pane's edge.
            // 12pt read as smaller than the app (2026-12-05).
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    text(line)
                        .font(.system(size: 14, weight: .medium, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize()
                        .frame(height: 19)
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, 6)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: Chrome.content))
        .overlay(alignment: .leading) {
            Rectangle().fill(Color(nsColor: Chrome.hairline)).frame(width: 1)
        }
    }

    private func text(_ line: WelcomeTerminalLine) -> Text {
        switch line {
        case .prompt(let place, let command):
            return Text(place + " ").foregroundStyle(WelcomeStyle.accent)
                + Text("\u{276F} ").foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                + Text(command).foregroundStyle(Color(nsColor: .labelColor))
        case .step(let words):
            return Text("\u{25CF} ").foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                + Text(words).foregroundStyle(Color(nsColor: .secondaryLabelColor))
        case .good(let words):
            return Text("\u{2713} " + words).foregroundStyle(Color(nsColor: .systemGreen))
        }
    }
}
