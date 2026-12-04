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

/// What stands on the photo: a card in the page's fog, with the shadow the
/// site's windows have on the lake.
struct WelcomeCardBox<Content: View>: View {
    var width: CGFloat = 320
    @ViewBuilder var content: Content

    var body: some View {
        content
            .frame(width: width)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(WelcomeStyle.card))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(WelcomeStyle.line2, lineWidth: 0.5))
            .shadow(color: .black.opacity(0.22), radius: 24, x: 0, y: 16)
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

/// A row in a card that can be chosen: the accent's tint and a check on the
/// one chosen, the quiet grey under the pointer.
struct WelcomeChoiceRow<Label: View>: View {
    let selected: Bool
    let pick: () -> Void
    @ViewBuilder var label: Label
    @State private var hovered = false

    var body: some View {
        Button(action: pick) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(WelcomeStyle.accent)
                    .frame(width: 16)
                    .opacity(selected ? 1 : 0)
                label
            }
            .padding(.leading, 8)
            .padding(.trailing, 16)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? WelcomeStyle.accentSoft : (hovered ? WelcomeStyle.quiet : .clear)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
