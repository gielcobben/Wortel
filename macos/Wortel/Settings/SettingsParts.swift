import AppKit
import SwiftUI

// The parts every Settings page is built from since 2026-12-14, when the
// owner asked for pages as finished as the Mac's own System Settings
// without a row more: a card at the top saying what the page is for, groups
// with a bold name over them and a grey footnote under them, and rows that
// go somewhere (a pane of System Settings, a page of wortel.sh) with a small
// coloured tile, the value in grey and a chevron. The rows that set
// something are unchanged (`SwitchRow`, `MenuRow`, the command's field).

/// Whether each page opens on its card. Not a setting: one switch in the
/// code, for the owner to see the pages both ways before deciding
/// (2026-12-14), and for Settings' pictures to draw both.
@MainActor
enum SettingsCards {
    static var shown = true
}

extension SettingsSection {
    /// The colour of its tile, in the sidebar and on its page's card, as
    /// System Settings gives each pane one, each from the app's palette or
    /// the Mac's. General and Updates the Mac's grey, as its own General and
    /// Software Update are; Appearance near-black, as its own Appearance is
    /// and as Wortel's icon is; Voice and its models the green of a call (the
    /// call card's incoming dot); Privacy the Mac's blue for Privacy &
    /// Security.
    var tint: Color {
        switch self {
        case .general, .updates: Color(nsColor: .systemGray)
        case .appearance: Color(nsColor: SettingsTile.ink)
        case .voice, .models: Color(nsColor: .systemGreen)
        case .privacy: Color(nsColor: .systemBlue)
        }
    }

    /// The one sentence under its name on the page's card. Privacy names
    /// the usage data only on a build that sends it.
    @MainActor
    func sentence(usageData: Bool = false) -> String {
        switch self {
        case .general: "Tabs, new sessions and agents."
        case .appearance: "Light or dark, and the sidebar\u{2019}s top rows."
        case .voice: "Talk with a session out loud, and hear what its agent did."
        case .models: "The models a call can download, and their size."
        case .privacy: usageData ? "What Wortel sends, and what macOS lets it do." : "What macOS lets Wortel do."
        case .updates: "New versions, and what to read about Wortel."
        }
    }
}

/// A page's tile: its glyph on its colour, at the same size everywhere it
/// is drawn.
struct SectionTile: View {
    let section: SettingsSection
    var size: CGFloat = 20

    var body: some View {
        SettingsTile(symbol: section.symbol, colour: section.tint, size: size)
    }
}

/// A glyph on a coloured rounded square, as System Settings draws its panes'
/// icons: 20pt in the sidebar and before a row, 56pt on a page's card. The
/// corners are a quarter of the side, the glyph white and a little more
/// than half of it.
struct SettingsTile: View {
    let symbol: String
    let colour: Color
    var size: CGFloat = 20

    /// Appearance's tile: near-black in light, as the Mac's is, and lifted
    /// in dark, where black would be a hole in the glass.
    static let ink = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(white: 0.30, alpha: 1) : NSColor(white: 0.16, alpha: 1)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 0.25, style: .continuous)
        shape
            .fill(colour)
            // A hairline round it, so a dark tile keeps its edge on the
            // dark glass and a light one on the white page.
            .overlay(shape.strokeBorder(Color(nsColor: Chrome.hairline)))
            .frame(width: size, height: size)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: size * 0.56, weight: .medium))
                    .foregroundStyle(.white)
            )
            .accessibilityHidden(true)
    }
}

/// The card at the top of a page, as System Settings opens its panes but
/// kept short, so the first group is in view in the window's 560pt: the
/// page's tile at the leading edge, its name beside it with one grey sentence
/// under, and anything else the page wants to say first (Voice: what a call
/// hears, speaks and thinks with) under both. A tag ("Beta") sits after the
/// name, and a link after the sentence.
struct SettingsHeader<Extra: View>: View {
    let section: SettingsSection
    let sentence: String
    var tag: String? = nil
    var link: (title: String, url: URL)? = nil
    @ViewBuilder var extra: Extra

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                SectionTile(section: section, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(section.title)
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Color(nsColor: .labelColor))
                            .accessibilityAddTraits(.isHeader)
                        if let tag { HeaderTag(text: tag) }
                    }
                    Text(sentence)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .fixedSize(horizontal: false, vertical: true)
                    if let link {
                        LinkText(title: link.title, url: link.url)
                            .font(.system(size: 13))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            extra
        }
        .frame(maxWidth: .infinity)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(Color(nsColor: Chrome.stripBand)))
        .accessibilityElement(children: .contain)
    }
}

extension SettingsHeader where Extra == EmptyView {
    init(section: SettingsSection, sentence: String, tag: String? = nil, link: (title: String, url: URL)? = nil) {
        self.init(section: section, sentence: sentence, tag: tag, link: link) { EmptyView() }
    }
}

/// "Beta" after a page's name: small capitals in white on the accent, which
/// reads in light and in dark (accent type on the dark page was too faint to
/// read).
private struct HeaderTag: View {
    let text: String

    var body: some View {
        Text(text.uppercased())
            .font(.system(size: 9, weight: .semibold))
            .tracking(0.4)
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(height: 15)
            .background(Capsule().fill(Color.accentColor))
            .fixedSize()
            .accessibilityLabel(text)
    }
}

/// Words that open a page, in the accent, as the Mac's "Learn more…" are.
struct LinkText: View {
    let title: String
    let url: URL

    var body: some View {
        Button(title) { NSWorkspace.shared.open(url) }
            .buttonStyle(.link)
            .help(url.absoluteString)
    }
}

/// A group: its name over the box in 13pt semibold (`SectionTitle`), and
/// under it, when there is one, a footnote: a grey line or two about the
/// group as a whole, which may end in a link.
struct SettingsGroup<Rows: View>: View {
    var title: String? = nil
    var footnote: String? = nil
    var link: (title: String, url: URL)? = nil
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title { SectionTitle(text: title) }
            SettingsBox { rows }
            if footnote != nil || link != nil {
                Footnote(text: footnote ?? "", link: link)
            }
        }
    }
}

/// The grey line under a group, and its link run on after it.
struct Footnote: View {
    let text: String
    var link: (title: String, url: URL)? = nil

    var body: some View {
        Group {
            if let link {
                Text(text.isEmpty ? "" : text + " ") + Text(.init("[\(link.title)](\(link.url.absoluteString))"))
            } else {
                Text(text)
            }
        }
        .font(.system(size: 12))
        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
        .tint(Color.accentColor)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.top, 2)
    }
}

/// A row that goes somewhere rather than sets something, as System
/// Settings' rows with a chevron do: a tile, the name and a grey line under
/// it, the value in grey at the end, then the chevron. The whole row is the
/// button. A row that opens a web page has an arrow out instead, as the
/// Mac marks a link that leaves the app.
struct LinkRow: View {
    let symbol: String
    let colour: Color
    let title: String
    var note: String? = nil
    var value: String? = nil
    var leavesApp = false
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                SettingsTile(symbol: symbol, colour: colour)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(nsColor: .labelColor))
                    if let note {
                        Text(note)
                            .font(.system(size: 12))
                            .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let value {
                    Text(value)
                        .font(.system(size: 13))
                        .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                        .lineLimit(1)
                }
                Image(systemName: leavesApp ? "arrow.up.right" : "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(nsColor: hovering ? .secondaryLabelColor : .tertiaryLabelColor))
                    .frame(width: 12)
            }
            .padding(.vertical, note == nil ? 8 : SettingRow.padding)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(value ?? "")
        .accessibilityHint(note ?? "")
    }
}

/// A button in a row, in the pop-ups' shape: 28pt, 8pt corners, a field's
/// fill and line.
struct SettingsButton: View {
    let title: String
    var spoken: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: .labelColor))
                .padding(.horizontal, 12)
                .frame(minWidth: 80)
                .frame(height: Chrome.controlSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(RoundedRectangle(cornerRadius: Chrome.controlRadius, style: .continuous)
            .fill(Color(nsColor: .textBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: Chrome.controlRadius, style: .continuous)
            .strokeBorder(Color(nsColor: Chrome.hairlineStrong)))
        .fixedSize()
        .accessibilityLabel(spoken ?? title)
    }
}

/// The app as it names itself: the icon, the name and the version, at the
/// top of Updates. The icon is the app's own (`NSApp
/// .applicationIconImage`), never drawn.
struct AppIdentityRow<Trailing: View>: View {
    let line: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(AppName.shown)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Color(nsColor: .labelColor))
                Text(line)
                    .font(.system(size: 12))
                    .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            trailing
        }
        .padding(.vertical, SettingRow.padding)
        .accessibilityElement(children: .combine)
    }
}

/// Which Wortel this is, read from the bundle.
@MainActor
enum AppVersion {
    /// "2026.50.2", or nil on a development build, whose 0.0.0 says nothing.
    static var shown: String? {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
            .flatMap { $0.hasPrefix("0.0") ? nil : $0 }
    }

    /// The build number Sparkle compares, a whole number on a release.
    static var build: String? {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
            .flatMap { $0.hasPrefix("0.0") ? nil : $0 }
    }

    /// "Version 2026.50.2 (412)", "Version 2026.51.1b1 (415), a beta", or
    /// what a development build is.
    static var line: String {
        guard let shown else { return "A development build." }
        let beta = Updater.isBetaBuild ? ", a beta" : ""
        return "Version \(shown)" + (build.map { " (\($0))" } ?? "") + beta
    }
}

/// Addresses the pages link to, in one place.
enum SettingsLinks {
    static let updates = URL(string: "https://wortel.sh/updates")!
    static let privacy = URL(string: "https://wortel.sh/privacy")!
    static let source = URL(string: "https://github.com/gielcobben/Wortel")!
}
