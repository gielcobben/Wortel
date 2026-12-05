import AppKit
import SwiftUI

/// The welcome's look: the site's, because the welcome is where the site
/// hands over to the app (`docs/brand.md`, The site). Fog whites and ink,
/// the cursor's blue as the one accent, light two-tone headings at the left
/// edge, pill buttons, and each page standing on one of the site's photos of
/// misty water. Values are the site's (`web/src/styles/site.css`), light by
/// day and the same lake at night. Used nowhere else in the app.
enum WelcomeStyle {
    static let fog = dynamic(light: 0xfbfaf7, dark: 0x0e0e0c)
    static let fogRaised = dynamic(light: 0xf3f2ed, dark: 0x151512)
    static let ink = dynamic(light: 0x1b1b17, dark: 0xecebe6)
    static let ink2 = dynamic(light: 0x6b6960, dark: 0x9e9b90)
    /// The grey half of a two-tone heading.
    static let tone = dynamic(light: 0x9c998e, dark: 0x6c6a61)
    static let line = dynamic(light: (0x1b1b17, 0.10), dark: (0xecebe6, 0.09))
    static let line2 = dynamic(light: (0x1b1b17, 0.16), dark: (0xecebe6, 0.15))
    /// The quiet button, a hovered row, a field.
    static let quiet = dynamic(light: (0x1b1b17, 0.06), dark: (0xecebe6, 0.08))
    static let accent = dynamic(light: 0x0070f5, dark: 0x4a9bff)
    static let accentSoft = dynamic(light: (0x0070f5, 0.12), dark: (0x4a9bff, 0.16))
    /// A card standing on the photo: the page's fog, opaque.
    static let card = dynamic(light: 0xfbfaf7, dark: 0x151512)
    /// Over the photo at night, so it sits back as the site's does.
    static let veil = dynamic(light: (0x0a0a09, 0), dark: (0x0a0a09, 0.5))

    /// The heading: the claim, light and large.
    static let heading = Font.system(size: 28, weight: .regular)
    static let lead = Font.system(size: 15)

    private static func dynamic(light: Int, dark: Int) -> Color {
        dynamic(light: (light, 1), dark: (dark, 1))
    }

    private static func dynamic(light: (Int, Double), dark: (Int, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let (hex, alpha) = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255,
                           green: CGFloat((hex >> 8) & 0xff) / 255,
                           blue: CGFloat(hex & 0xff) / 255,
                           alpha: alpha)
        })
    }
}

/// One of the site's four photos, cut to the stage. `x` and `y` say which
/// part of it shows, as the site's `--at` does.
enum WelcomePhoto: String {
    case lake, skye, haze, hills

    var focus: UnitPoint {
        switch self {
        case .lake: return UnitPoint(x: 0.62, y: 0.6)
        case .skye: return UnitPoint(x: 0.66, y: 0.5)
        case .haze: return UnitPoint(x: 0.22, y: 0.5)
        case .hills: return UnitPoint(x: 0.6, y: 0.5)
        }
    }

    @MainActor private static var loaded: [WelcomePhoto: NSImage] = [:]

    @MainActor var image: NSImage? {
        if let image = Self.loaded[self] { return image }
        guard let url = Bundle.main.url(forResource: "welcome-\(rawValue)", withExtension: "webp",
                                        subdirectory: "welcome"),
              let image = NSImage(contentsOf: url) else { return nil }
        Self.loaded[self] = image
        return image
    }
}

/// The photo filling the stage, at its focus, under the night's veil.
struct WelcomeStage: View {
    let photo: WelcomePhoto

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            if let image = photo.image {
                let scale = max(size.width / image.size.width, size.height / image.size.height)
                let shown = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: shown.width, height: shown.height)
                    .offset(x: -(shown.width - size.width) * photo.focus.x,
                            y: -(shown.height - size.height) * photo.focus.y)
            }
            WelcomeStyle.veil
        }
        .background(WelcomeStyle.fogRaised)
        .clipShape(RoundedRectangle(cornerRadius: WelcomeMetrics.stageRadius, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// What stands on the photo: a piece of the app's own sidebar, drawn as the
/// sidebar draws itself (`DESIGN.md`, Sidebar): the window's frosted glass
/// washed as the session list is (`Chrome.sidebar`), grey section headers,
/// 34pt rows with a 14pt glyph, and the neutral pill for the one chosen.
/// So what someone picks here already looks like where it will live.
struct WelcomeCardBox<Content: View>: View {
    var width: CGFloat = 272
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(width: width, alignment: .leading)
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
}

/// A section header, as the sidebar's folders are: 13pt in their own grey,
/// lined up with the glyphs of the rows under it.
struct WelcomeSidebarHeader: View {
    let title: String
    var chevron = false

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
            if chevron {
                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold))
            }
        }
        .font(.system(size: 13))
        .foregroundStyle(Color(nsColor: Chrome.sectionHeader))
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: 34, alignment: .leading)
    }
}

/// A sidebar row: its glyph, its name, and at its end something grey (a
/// command, a folder, a dot). The neutral pill under the one chosen, the
/// hover fill under the pointer, as in the sidebar.
struct WelcomeSidebarItem<Trailing: View>: View {
    let symbol: String
    let title: String
    var selected = false
    /// A session's branch glyph is small; a top row's is in the title's
    /// colour (`DESIGN.md`, Sidebar).
    var glyphSize: CGFloat = 14
    var strongGlyph = false
    /// Given, the chosen row's pill is one shape that glides between rows.
    var pill: Namespace.ID?
    var pick: (() -> Void)?
    @ViewBuilder var trailing: Trailing
    @State private var hovered = false

    var body: some View {
        if let pick {
            Button(action: pick) { row }
                .buttonStyle(.plain)
                .onHover { hovered = $0 }
                .welcomeClickable()
                .accessibilityLabel(title)
                .accessibilityAddTraits(selected ? .isSelected : [])
        } else {
            row
        }
    }

    private var row: some View {
        HStack(spacing: 8) {
            // The glyph centred 27pt in, the name at 44, as the sidebar has
            // them (8 to the pill, 10 into it).
            Image(systemName: symbol)
                .font(.system(size: glyphSize))
                .foregroundStyle(Color(nsColor: strongGlyph ? Chrome.textOnGlass : Chrome.glyphOnGlass))
                .frame(width: 18)
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: Chrome.textOnGlass))
                .lineLimit(1)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .background {
            let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
            if selected, let pill {
                shape.fill(Color(nsColor: Chrome.selectedFill))
                    .matchedGeometryEffect(id: "pill", in: pill)
            } else {
                shape.fill(Color(nsColor: selected ? Chrome.selectedFill : (hovered ? Chrome.hoverFill : .clear)))
            }
        }
        .contentShape(Rectangle())
    }
}

extension View {
    /// The pointing hand over something on the photo that can be clicked:
    /// the cards there look like the sidebar, and nobody saw that their
    /// rows could be picked (2026-12-04).
    @ViewBuilder
    func welcomeClickable() -> some View {
        if #available(macOS 15.0, *) {
            pointerStyle(.link)
        } else {
            self
        }
    }
}

/// The four rows over the session list: New, Open, Search and Settings
/// (`SidebarActions`), and the 14pt a section keeps under its last row.
struct WelcomeSidebarTopRows: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WelcomeSidebarItem(symbol: "plus", title: "New", strongGlyph: true) { EmptyView() }
            WelcomeSidebarItem(symbol: "folder", title: "Open", strongGlyph: true) { EmptyView() }
            WelcomeSidebarItem(symbol: "magnifyingglass", title: "Search", strongGlyph: true) { EmptyView() }
            WelcomeSidebarItem(symbol: "gearshape", title: "Settings", strongGlyph: true) { EmptyView() }
        }
        .padding(.bottom, 14)
    }
}

/// Recents, under the folders: the chats that belong to no folder, a name
/// each and no glyph.
struct WelcomeSidebarRecents: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            WelcomeSidebarHeader(title: "Recents", chevron: true)
            ForEach(["Explain this stack trace", "Draft the release note", "Compare two libraries",
                     "Ideas for the icon"], id: \.self) { name in
                Text(name)
                    .font(.system(size: 13))
                    .foregroundStyle(Color(nsColor: Chrome.textOnGlass))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .frame(height: 34, alignment: .leading)
            }
        }
        .padding(.top, 14)
    }
}

/// The grey at a row's end: a command, a folder's place, a shortcut.
struct WelcomeSidebarNote: View {
    let text: String
    var mono = false

    var body: some View {
        Text(text)
            .font(.system(size: mono ? 12 : 13, design: mono ? .monospaced : .default))
            .foregroundStyle(Color(nsColor: Chrome.faintOnGlass))
            .lineLimit(1)
            .truncationMode(.head)
    }
}

/// A piece of a paragraph that has keys in it.
enum WelcomeLeadPart {
    case words(String)
    /// One cap a key, and what VoiceOver says for them ("Command N").
    case keys([String], spoken: String)
}

/// A paragraph with shortcuts in it as keycaps. Laid out word by word, so
/// every line is the same distance from the next whether it has caps on it
/// or not: as pictures inside one `Text`, the caps pushed their lines apart
/// (2026-12-05). The words are the lead's own type, so it reads as the
/// other pages' paragraphs do.
struct WelcomeFlowText: View {
    let parts: [WelcomeLeadPart]
    @Environment(\.colorScheme) private var scheme

    private enum Token {
        case word(String)
        case keys([String])
    }

    private var tokens: [Token] {
        parts.flatMap { part -> [Token] in
            switch part {
            // A no-break space is no place to wrap: it stays inside its word.
            case .words(let words): return words.split(separator: " ").map { .word(String($0)) }
            case .keys(let keys, _): return [.keys(keys)]
            }
        }
    }

    private var spoken: String {
        parts.map { part in
            switch part {
            case .words(let words): return words
            case .keys(_, let spoken): return spoken
            }
        }.joined(separator: " ")
    }

    var body: some View {
        let font = NSFont.systemFont(ofSize: 15)
        WelcomeFlow(space: (" " as NSString).size(withAttributes: [.font: font]).width,
                    lineHeight: ceil(font.ascender - font.descender + font.leading),
                    lineSpacing: 5, ascent: font.ascender) {
            ForEach(Array(tokens.enumerated()), id: \.offset) { _, token in
                switch token {
                case .word(let word):
                    Text(word)
                        .font(WelcomeStyle.lead)
                        .foregroundStyle(WelcomeStyle.ink2)
                        .fixedSize()
                case .keys(let keys):
                    WelcomeKeycaps(keys: keys, dark: scheme == .dark)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}

/// Words in lines: each on the line's baseline, a space apart, wrapping at
/// the width given. Lines are `lineHeight` tall with `lineSpacing` between,
/// as a `Text` with that line spacing is, whatever stands on them.
struct WelcomeFlow: Layout {
    let space: CGFloat
    let lineHeight: CGFloat
    let lineSpacing: CGFloat
    let ascent: CGFloat

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [(x: CGFloat, line: Int)] {
        var x: CGFloat = 0
        var line = 0
        return subviews.map { subview in
            let wide = subview.sizeThatFits(.unspecified).width
            if x > 0, x + wide > width + 0.5 {
                line += 1
                x = 0
            }
            defer { x += wide + space }
            return (x, line)
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let placed = arrange(subviews, width: width)
        let lines = CGFloat((placed.last?.line ?? 0) + 1)
        let widest = zip(placed, subviews).map { $0.x + $1.sizeThatFits(.unspecified).width }.max() ?? 0
        return CGSize(width: width.isFinite ? width : widest,
                      height: lines * lineHeight + (lines - 1) * lineSpacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (place, subview) in zip(arrange(subviews, width: bounds.width), subviews) {
            let baseline = subview.dimensions(in: .unspecified)[VerticalAlignment.firstTextBaseline]
            let top = bounds.minY + CGFloat(place.line) * (lineHeight + lineSpacing)
            subview.place(at: CGPoint(x: bounds.minX + place.x, y: top + ascent - baseline),
                          anchor: .topLeading, proposal: .unspecified)
        }
    }
}

/// A shortcut as the site's `kbd`: a cap a key, a little under the site's
/// 23pt so it sits in a 15pt line (`web/src/styles/site.css`). 17pt caps
/// with 11pt type were too small (2026-12-05).
struct WelcomeKeycaps: View {
    let keys: [String]
    let dark: Bool

    var body: some View {
        // The site's `--cap-*` colours.
        let top = dark ? Self.grey(0x2e2e2a) : Self.grey(0xffffff)
        let bottom = dark ? Self.grey(0x242421) : Self.grey(0xf5f4f0)
        let ink = dark ? Self.grey(0xecebe6) : Self.grey(0x1b1b17)
        let ring = dark ? Self.grey(0xecebe6).opacity(0.10) : Self.grey(0x1b1b17).opacity(0.12)
        let edge = dark ? Color.black.opacity(0.6) : Self.grey(0x1b1b17).opacity(0.16)
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        HStack(spacing: 3) {
            ForEach(keys, id: \.self) { key in
                Text(key)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ink)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 21)
                    .frame(height: 21)
                    .background(shape.fill(LinearGradient(colors: [top, bottom], startPoint: .top, endPoint: .bottom)))
                    .overlay(shape.strokeBorder(ring, lineWidth: 0.5))
                    // The edge under a cap.
                    .background(shape.fill(edge).offset(y: 1))
            }
        }
        .padding(.bottom, 1)
        .padding(.horizontal, 1)
    }

    private static func grey(_ hex: Int) -> Color {
        Color(red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
              blue: Double(hex & 0xff) / 255)
    }
}

/// The site's button: a pill, ink on fog, or the quiet grey. Answers on
/// press, never waits for an animation.
struct WelcomePillStyle: ButtonStyle {
    var prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        WelcomePill(configuration: configuration, prominent: prominent)
    }

    private struct WelcomePill: View {
        let configuration: ButtonStyleConfiguration
        let prominent: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var hovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(prominent ? WelcomeStyle.fog : WelcomeStyle.ink)
                .padding(.horizontal, 16)
                .frame(height: 32)
                .background(Capsule().fill(prominent ? WelcomeStyle.ink
                                           : (hovered ? WelcomeStyle.line2 : WelcomeStyle.quiet)))
                .opacity(enabled ? (prominent && hovered ? 0.86 : 1) : 0.4)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.16), value: configuration.isPressed)
                .contentShape(Capsule())
                .onHover { hovered = $0 }
        }
    }
}
