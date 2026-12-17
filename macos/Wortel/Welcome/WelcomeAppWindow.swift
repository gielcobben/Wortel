import AppKit
import SwiftUI

/// A line of the terminal in `WelcomeAppWindow`.
enum WelcomeTerminalLine {
    case prompt(place: String, command: String)
    case step(String)
    case good(String)
    // An agent's session, drawn as agents draw one, after no one agent in
    // particular (the owner, 2026-12-16): what you asked, its replies and
    // the tools it ran, each tool's result under it.
    case asked(String)
    case says(String)
    case tool(String, String)
    case result(String, good: Bool = false)
    case working(String)
    case blank
    /// A reply's next line, under its words.
    case more(String)
    /// Under a tool's result, in grey: what it printed.
    case printed(String)
    /// A line of an edit's diff: its number, `-` gone, `+` new, nil kept.
    case diff(Int, Character?, String)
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
    /// The sidebar hidden, as ⌃⌘S leaves it: the traffic lights and the
    /// sidebar's button move to the tabs' row (page 3).
    var hidesSidebar = false
    /// The session has scrolled: its newest lines fill the pane. No input
    /// box under them: the photo cuts the window off above its foot, where
    /// an agent draws one (the owner, 2026-12-16).
    var scrolled = false
    /// The terminal's type, the app's own (`Resources/wortel.conf`): 14pt,
    /// lines 19pt apart. Smaller read as not the app (2026-12-16). Regular,
    /// not the conf's Medium: SwiftUI draws Medium heavier than Ghostty
    /// does, and it read as blunt beside the app.
    private let fontSize: CGFloat = 14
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
            if !hidesSidebar {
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
            }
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
                if hidesSidebar { hiddenSidebarLights }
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
                // With the input box, the session sits at the pane's foot and
                // its older lines run off the top, as a session that has
                // scrolled does.
                ForEach(Array(shownLines.enumerated()), id: \.offset) { _, line in
                    text(line)
                        .font(.system(size: fontSize, weight: .regular, design: .monospaced))
                        .lineLimit(1)
                        .fixedSize()
                        .frame(height: 19)
                        // The pane's width whatever the line's: a longer
                        // one runs off the edge, never widens the window
                        // (without the 0, a 14pt line pushed the whole
                        // window out of its corner).
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                        .background(tint(line))
                }
            }
            .padding(.horizontal, 6)
            .padding(.top, 6)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .clipped()
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color(nsColor: Chrome.content))
        .overlay(alignment: .leading) {
            if !hidesSidebar {
                Rectangle().fill(Color(nsColor: Chrome.hairline)).frame(width: 1)
            }
        }
    }

    /// The traffic lights and the sidebar's button at the start of the tabs'
    /// row, where the window has them with its sidebar hidden.
    private var hiddenSidebarLights: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(Self.lightColours.enumerated()), id: \.offset) { index, colour in
                Circle()
                    .fill(colour)
                    .overlay(Circle().strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
                    .frame(width: 13, height: 13)
                    .position(x: 10.75 + 23 * CGFloat(index), y: 20)
            }
            Image(systemName: "sidebar.left")
                .font(.system(size: 15))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .position(x: 83.5, y: 20)
        }
        .frame(width: 104, height: 40, alignment: .topLeading)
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
        // As Claude Code prints them: `>` before what you asked, `⏺`
        // before a reply and a tool (green once it ran), `⎿` before what
        // the tool gave back.
        case .asked(let words):
            return Text("> " + words).foregroundStyle(Color(nsColor: .secondaryLabelColor))
        case .says(let words):
            return Text("\u{23FA} ").foregroundStyle(Color(nsColor: .labelColor))
                + Text(words).foregroundStyle(Color(nsColor: .labelColor))
        case .tool(let name, let argument):
            return Text("\u{23FA} ").foregroundStyle(Color(nsColor: .systemGreen))
                + Text(name).fontWeight(.bold).foregroundStyle(Color(nsColor: .labelColor))
                + Text("(" + argument + ")").foregroundStyle(Color(nsColor: .labelColor))
        case .result(let words, let good):
            return Text("  \u{23BF}  ").foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                + Text(words).foregroundStyle(good ? Color(nsColor: .systemGreen) : Color(nsColor: .secondaryLabelColor))
        case .working(let words):
            return Text("\u{273B} " + words).foregroundStyle(Self.claudeOrange)
                + Text(" (18s \u{00B7} esc to interrupt)").foregroundStyle(Color(nsColor: .tertiaryLabelColor))
        case .blank:
            return Text(" ")
        case .more(let words):
            return Text("  " + words).foregroundStyle(Color(nsColor: .labelColor))
        case .printed(let words):
            return Text("     " + words).foregroundStyle(Color(nsColor: .secondaryLabelColor))
        case .diff(let number, let sign, let code):
            let colour: Color = switch sign {
            case "-": Color(nsColor: .systemRed)
            case "+": Color(nsColor: .systemGreen)
            default: Color(nsColor: .secondaryLabelColor)
            }
            return Text("    " + String(format: "%4d ", number)).foregroundStyle(Color(nsColor: .tertiaryLabelColor))
                + Text((sign.map(String.init) ?? " ") + "  " + code).foregroundStyle(sign == nil ? Color(nsColor: .labelColor) : colour)
        }
    }

    /// A scrolled session's newest lines, as many as fill the pane as far
    /// as the photo shows it, whole rows from the top as a terminal draws
    /// them, the last one at the photo's edge.
    private var shownLines: [WelcomeTerminalLine] {
        guard scrolled else { return lines }
        let pane = WelcomeMetrics.size.height - 2 * WelcomeMetrics.stageInset - origin.y - 40
        let rows = Int((pane - 6) / 19)
        return Array(lines.suffix(max(rows, 0)))
    }

    /// The colour Claude Code works in.
    private static var claudeOrange: Color { Color(red: 0.84, green: 0.47, blue: 0.34) }

    /// A diff's line on the faint red or green it has in an agent.
    private func tint(_ line: WelcomeTerminalLine) -> Color {
        guard case .diff(_, let sign?, _) = line else { return .clear }
        return (sign == "-" ? Color(nsColor: .systemRed) : Color(nsColor: .systemGreen)).opacity(0.12)
    }
}

/// The sessions on the welcome's pictures, as an agent prints them: a
/// question, the files it read, an edit, a test run, its answer.
enum WelcomeSession {
    /// Page 1's: an agent at work in the session just started.
    static let darkMode: [WelcomeTerminalLine] = [
        .asked("Add a dark mode switch to Settings, next to Font size."),
        .blank,
        .says("I'll find where the theme is set and how Settings"),
        .more("draws its rows."),
        .blank,
        .tool("Search", "pattern: \"theme\", path: \"src\""),
        .result("Found 3 files (ctrl+o to expand)"),
        .tool("Read", "src/settings/SettingsView.tsx"),
        .result("Read 212 lines (ctrl+o to expand)"),
        .tool("Read", "src/theme/index.ts"),
        .result("Read 48 lines (ctrl+o to expand)"),
        .blank,
        .says("The theme is read once at start. I'll keep it in"),
        .more("the store, so the switch changes it at once."),
        .blank,
        .tool("Update", "src/theme/index.ts"),
        .result("Updated src/theme/index.ts with 2 additions and 1 removal"),
        .diff(8, nil, "export const theme = {"),
        .diff(9, "-", "  mode: \"light\","),
        .diff(9, "+", "  mode: store.get(\"theme\") ?? \"system\","),
        .diff(10, "+", "  set: (mode) => store.set(\"theme\", mode),"),
        .diff(11, nil, "};"),
        .blank,
        .tool("Update", "src/settings/SettingsView.tsx"),
        .blank,
        .working("Adding the switch\u{2026}"),
    ]

    /// Pages 2 and 3: the login test, found, fixed and run.
    static let loginTest: [WelcomeTerminalLine] = [
        .asked("The login test fails on CI since the new server. Fix it?"),
        .blank,
        .says("I'll read the test and the CI setup first."),
        .blank,
        .tool("Read", "tests/login.test.ts"),
        .result("Read 84 lines (ctrl+o to expand)"),
        .tool("Search", "pattern: \"timeout\", path: \"tests\""),
        .result("Found 6 files (ctrl+o to expand)"),
        .blank,
        .says("The test waits 2 s for the session cookie, but the"),
        .more("new server takes about 3.5 s to start on CI."),
        .blank,
        .tool("Update", "tests/login.test.ts"),
        .result("Updated tests/login.test.ts with 1 addition and 1 removal"),
        .diff(12, nil, "describe(\"login\", () => {"),
        .diff(13, "-", "  jest.setTimeout(2000);"),
        .diff(13, "+", "  jest.setTimeout(10000);"),
        .diff(14, nil, "  it(\"signs in\", async () => {"),
        .blank,
        .tool("Bash", "npm test -- login"),
        .result("PASS tests/login.test.ts (4.2 s)", good: true),
        .printed("\u{2713} signs in with a valid password (3612 ms)"),
        .printed("\u{2713} rejects a wrong password (41 ms)"),
        .printed("\u{2026} +10 lines (ctrl+o to expand)"),
        .blank,
        .says("Done. The login test passes now: its timeout was"),
        .more("too short for the new server."),
    ]
}
