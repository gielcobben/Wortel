import AppKit
import SwiftUI

/// The welcome's frame: the words at the left, the page's photo at the
/// right with the real thing the page is about standing on it, and the
/// buttons and dots at the foot of the words. One page at a time, one idea
/// and one main button on each (`docs/decisions.md`, 2026-12-04). It looks
/// like the site, not like the rest of the app (`WelcomeStyle`).
///
/// Between pages only what changes moves, each part on its own
/// (`WelcomeMotion`). The dots and the row of buttons stay where they are:
/// the dots' pill glides to the next page and the buttons' words cross-fade.
/// The words leave quickly, softening as they fade, and the new heading,
/// its paragraph and what can be set under it come in one after another,
/// rising a few points out of a slight blur (dropping, going back). The
/// card on the photo settles in the same way, a little larger, and the
/// photo under it cross-fades, the new one settling from a hair larger.
/// Every key and click works from the first frame: no animation here
/// delays one. Reduce Motion keeps only the fades.
struct WelcomeView: View {
    @Bindable var model: WelcomeModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var motion: WelcomeMotion { WelcomeMotion(forward: model.forward, reduced: reduceMotion) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                part(.heading)
                part(.lead)
                    .padding(.top, 16)
                Spacer(minLength: 16)
                // What can be set sits at the foot, over the buttons, at the
                // same place on every page (the owner, 2026-12-16).
                part(.controls, alignment: .bottomLeading)
                    .padding(.bottom, 24)
                HStack(spacing: 8) {
                    part(.buttons, alignment: .leading)
                        .fixedSize()
                    Spacer(minLength: 8)
                    WelcomeDots(model: model)
                }
            }
            .padding(.top, WelcomeMetrics.headingTop)
            .padding(.bottom, WelcomeMetrics.footBottom)
            .padding(.leading, WelcomeMetrics.columnLeading)
            .padding(.trailing, WelcomeMetrics.columnTrailing)
            .frame(width: WelcomeMetrics.column, alignment: .leading)
            ZStack {
                ZStack {
                    // The photo takes no click. Filled and clipped, it still
                    // answered clicks over the words' column, about 80 points
                    // in: the voice page's download buttons (and the dots
                    // before them) never got theirs (measured 2026-12-16).
                    WelcomeStage(photo: model.page.photo)
                        .allowsHitTesting(false)
                        .id(model.page.photo)
                        .transition(motion.photo)
                }
                .clipShape(RoundedRectangle(cornerRadius: WelcomeMetrics.stageRadius, style: .continuous))
                part(.stage, alignment: .center)
            }
            .padding([.top, .bottom, .trailing], WelcomeMetrics.stageInset)
        }
        .frame(width: WelcomeMetrics.size.width, height: WelcomeMetrics.size.height)
        .background(WelcomeStyle.fog)
        .foregroundStyle(WelcomeStyle.ink)
        .tint(WelcomeStyle.accent)
        // The transaction the parts' own timings ride on.
        .animation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.5), value: model.page)
        // ⌘[ goes back, as it does in every Mac app with pages.
        .background(Button("Back") { model.back() }
            .keyboardShortcut("[", modifiers: .command)
            .opacity(0)
            .accessibilityHidden(true))
    }

    /// One part of the page, swapped on its own when the page changes.
    private func part(_ part: WelcomePart, alignment: Alignment = .topLeading) -> some View {
        ZStack(alignment: alignment) {
            page(model.page)
                .environment(\.welcomePart, part)
                .id(model.page)
                .transition(motion.transition(for: part))
        }
        .frame(maxWidth: .infinity, maxHeight: part == .stage ? .infinity : nil, alignment: alignment)
    }

    @ViewBuilder
    private func page(_ page: Welcome.Page) -> some View {
        switch page {
        case .welcome: WelcomeFirstPage(model: model)
        case .voice: WelcomeVoicePage(model: model)
        case .folder: WelcomeFolderPage(model: model)
        }
    }
}

/// The parts of a page that move on their own between pages.
enum WelcomePart {
    case heading, lead, controls, stage, buttons
}

private struct WelcomePartKey: EnvironmentKey {
    static let defaultValue = WelcomePart.heading
}

extension EnvironmentValues {
    /// Which part of its page a page view draws (`WelcomePageLayout`).
    var welcomePart: WelcomePart {
        get { self[WelcomePartKey.self] }
        set { self[WelcomePartKey.self] = newValue }
    }
}

/// How each part changes between pages. What leaves goes quickly and the
/// same way whichever way you go (it was drawn before the direction was
/// known); what arrives waits for it, then settles with the site's
/// `--ease-settle`, the words one after another.
struct WelcomeMotion {
    let forward: Bool
    let reduced: Bool

    /// The site's curve for things arriving: quick in, long to rest.
    private static func settle(_ duration: Double) -> Animation {
        .timingCurve(0.16, 1, 0.3, 1, duration: duration)
    }

    /// After the old has mostly gone, so two lines of words never sit on
    /// top of each other half-faded.
    private static let after = 0.1

    func transition(for part: WelcomePart) -> AnyTransition {
        let rise: CGFloat = forward ? 10 : -10
        switch part {
        case .heading: return words(rise: rise, delay: 0)
        case .lead: return words(rise: rise, delay: 0.05)
        case .controls: return words(rise: rise, delay: 0.1)
        case .stage:
            return reduced ? fade(delay: 0.05) : .asymmetric(
                insertion: .modifier(active: WelcomeChange(opacity: 0, blur: 8, y: rise * 1.6, scale: 0.96),
                                     identity: .rest)
                    .animation(Self.settle(0.6).delay(Self.after + 0.04)),
                removal: .modifier(active: WelcomeChange(opacity: 0, blur: 6, scale: 0.98, inert: true),
                                   identity: .rest)
                    .animation(.easeOut(duration: 0.16)))
        case .buttons:
            // Only the words on them change: no movement at the foot.
            return fade(delay: 0.04)
        }
    }

    /// The photo cross-fades; the new one settles from a hair larger.
    var photo: AnyTransition {
        .asymmetric(
            insertion: .modifier(active: WelcomeChange(opacity: 0, scale: reduced ? 1 : 1.05), identity: .rest)
                .animation(Self.settle(0.9)),
            removal: .modifier(active: WelcomeChange(opacity: 0), identity: .rest)
                .animation(.easeInOut(duration: 0.5)))
    }

    private func words(rise: CGFloat, delay: Double) -> AnyTransition {
        if reduced { return fade(delay: delay) }
        return .asymmetric(
            insertion: .modifier(active: WelcomeChange(opacity: 0, blur: 6, y: rise), identity: .rest)
                .animation(Self.settle(0.5).delay(Self.after + delay)),
            removal: .modifier(active: WelcomeChange(opacity: 0, blur: 6, inert: true), identity: .rest)
                .animation(.easeOut(duration: 0.14)))
    }

    private func fade(delay: Double) -> AnyTransition {
        .asymmetric(
            insertion: .modifier(active: WelcomeChange(opacity: 0), identity: .rest)
                .animation(.easeOut(duration: 0.2).delay(Self.after + delay)),
            removal: .modifier(active: WelcomeChange(opacity: 0, inert: true), identity: .rest)
                .animation(.easeOut(duration: 0.12)))
    }
}

/// One state of a part on its way in or out. A leaving part is `inert` at
/// once: its buttons stop answering, so Return during the change presses
/// the new page's button, never the old one's.
struct WelcomeChange: ViewModifier {
    var opacity: Double = 1
    var blur: CGFloat = 0
    var y: CGFloat = 0
    var scale: CGFloat = 1
    var inert = false

    static let rest = WelcomeChange()

    func body(content: Content) -> some View {
        content
            .disabled(inert)
            .scaleEffect(scale)
            // At rest the part is drawn as it is: even a blur of 0 can send
            // it through a filter, and its text came out soft (2026-12-16).
            .modifier(WelcomeBlur(radius: blur))
            .offset(y: y)
            .opacity(opacity)
    }
}

/// A blur only while there is one to draw.
private struct WelcomeBlur: ViewModifier {
    let radius: CGFloat

    @ViewBuilder func body(content: Content) -> some View {
        if radius > 0.01 { content.blur(radius: radius) } else { content }
    }
}

extension Welcome.Page {
    /// The photo each page stands on. Neighbours never share one, as on the
    /// site; the first and the last are the lake.
    var photo: WelcomePhoto {
        switch self {
        case .welcome: return .lake
        case .voice: return .haze
        case .folder: return .lake
        }
    }
}

enum WelcomeMetrics {
    /// The window's one size: every page is composed for it.
    static let size = CGSize(width: 880, height: 560)
    /// The words' column, the photo beside it. The same 40 to the
    /// window's edge, to the photo, to the top and to the foot, so the
    /// words sit in the middle of their column.
    static let column: CGFloat = 416
    static let columnLeading: CGFloat = 40
    static let columnTrailing: CGFloat = 40
    /// Where the heading starts: the same 40 as the sides and the foot,
    /// clear of the traffic lights.
    static let headingTop: CGFloat = 40
    static let footBottom: CGFloat = 40
    /// The photo's margin to the window's edges, and its corners.
    static let stageInset: CGFloat = 16
    static let stageRadius: CGFloat = 12
}

/// A page, as the parts `WelcomeView` moves one by one: a two-tone heading,
/// a short paragraph, what can be set under it, the buttons, and the card on
/// the photo. Each is drawn on its own, as `welcomePart` asks. The heading
/// is the site's: the claim in ink, its other half in grey on the line
/// under it, light, never a full stop.
struct WelcomePageLayout<Controls: View, Stage: View, Buttons: View>: View {
    let model: WelcomeModel
    let title: String
    let tone: String
    let lead: LocalizedStringKey
    /// Given, the paragraph in place of `lead`: one with keys in it.
    var leadParts: [WelcomeLeadPart]?
    /// Given, the paragraph in place of `lead`: one with a sentence in ink
    /// that must not be missed (the voice page's, that it stays on this Mac).
    var leadText: Text?
    @ViewBuilder var controls: Controls
    @ViewBuilder var stage: Stage
    @ViewBuilder var buttons: Buttons
    @Environment(\.welcomePart) private var part

    var body: some View {
        switch part {
        case .heading:
            VStack(alignment: .leading, spacing: 0) {
                Text(title).foregroundStyle(WelcomeStyle.ink)
                Text(tone).foregroundStyle(WelcomeStyle.tone)
            }
            .font(WelcomeStyle.heading)
            .tracking(-0.5)
            .lineSpacing(2)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
        case .lead:
            // No paragraph ends on one word of its own: each one's last
            // words are held together with no-break spaces where it is
            // written (`WelcomePages`). Evening out every line, as the
            // site's `text-wrap: balance`, was tried and was too much
            // (2026-12-05).
            if let leadParts {
                WelcomeFlowText(parts: leadParts)
            } else {
                (leadText ?? Text(lead))
                    .font(WelcomeStyle.lead)
                    .foregroundStyle(WelcomeStyle.ink2)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .controls:
            controls
        case .stage:
            stage
        case .buttons:
            HStack(spacing: 8) { buttons }
        }
    }
}

/// How far along: a dot a page, the current one a short pill in ink. Every
/// other page is a click away, back or ahead: its dot darkens under the
/// pointer.
struct WelcomeDots: View {
    let model: WelcomeModel

    var body: some View {
        let pages = model.pages
        HStack(spacing: 0) {
            ForEach(Array(pages.enumerated()), id: \.element) { index, page in
                WelcomeDot(current: page == model.page,
                           reachable: model.canJump(to: page),
                           hovered: model.hoveredDot == index) {
                    model.jump(to: page)
                }
                .accessibilityLabel("Page \(index + 1) of \(pages.count)")
                .accessibilityAddTraits(page == model.page ? .isSelected : [])
            }
        }
        // The dots' own 8 between them is inside each one's target.
        .padding(.horizontal, -4)
    }
}

struct WelcomeDot: View {
    static let width: CGFloat = 14
    static let currentWidth: CGFloat = 24

    let current: Bool
    let reachable: Bool
    let hovered: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            // Where you are is a short pill, the rest are dots.
            Capsule()
                .fill(fill)
                .frame(width: current ? 16 : 6, height: 6)
                .frame(width: current ? Self.currentWidth : Self.width, height: 24)
        }
        .buttonStyle(.plain)
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.12), value: hovered)
        .animation(.timingCurve(0.23, 1, 0.32, 1, duration: Motion.opening), value: current)
    }

    private var fill: Color {
        if current || (hovered && reachable) { return WelcomeStyle.ink }
        return reachable ? WelcomeStyle.tone.opacity(0.6) : WelcomeStyle.line2
    }
}

/// The dots' one click target, an AppKit view the window controller lays
/// over the dot row, above everything SwiftUI draws: clicks never reached
/// the dots inside the SwiftUI page (2026-12-04, measured: clicks landed
/// on the row and not one reached a dot's button or a view inside it). A click picks the nearest dot that can be
/// reached, never the page you are on, on mouse-up over the dot pressed.
/// It never moves the window, and answers the first click.
final class WelcomeDotsClickView: NSView {
    var widths: [CGFloat] = []
    var reachable: [Bool] = []
    var pick: (Int) -> Void = { _ in }
    var hover: (Int?) -> Void = { _ in }
    private var pressed: Int?
    private var tracking: NSTrackingArea?

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// The nearest dot that can be reached, by how far its centre is.
    private func dot(at event: NSEvent) -> Int? {
        let x = convert(event.locationInWindow, from: nil).x
        var left: CGFloat = 0
        var best: (index: Int, distance: CGFloat)?
        for (index, width) in widths.enumerated() {
            defer { left += width }
            guard reachable.indices.contains(index), reachable[index] else { continue }
            let distance = abs(x - (left + width / 2))
            if best == nil || distance < best!.distance { best = (index, distance) }
        }
        return best?.index
    }

    override func mouseDown(with event: NSEvent) {
        pressed = dot(at: event)
    }

    override func mouseUp(with event: NSEvent) {
        let released = dot(at: event)
        if let released, released == pressed { pick(released) }
        pressed = nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) { hover(dot(at: event)) }
    override func mouseEntered(with event: NSEvent) { hover(dot(at: event)) }
    override func mouseExited(with event: NSEvent) { hover(nil) }
}

/// The page's main button: the ink pill, and what Return presses.
struct WelcomeMainButton: View {
    let title: String
    var enabled = true
    /// Waiting on something outside the welcome (the system's question):
    /// a small spinner before the title, and a second press does nothing.
    var busy = false
    let action: () -> Void

    var body: some View {
        Button {
            if !busy { action() }
        } label: {
            HStack(spacing: 8) {
                if busy { WelcomeSpinner() }
                Text(title)
            }
        }
        .buttonStyle(WelcomePillStyle(prominent: true))
        .keyboardShortcut(.defaultAction)
        .disabled(!enabled)
    }
}

/// The spinner on a pill: an open ring in the pill's own text colour
/// (fog on the ink pill, ink on the quiet one), turning.
struct WelcomeSpinner: View {
    var colour = WelcomeStyle.fog
    @State private var turning = false

    var body: some View {
        Circle()
            .trim(from: 0.2, to: 1)
            .stroke(colour, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
            .frame(width: 12, height: 12)
            .rotationEffect(.degrees(turning ? 360 : 0))
            .animation(.linear(duration: 0.8).repeatForever(autoreverses: false), value: turning)
            .onAppear { turning = true }
            .accessibilityLabel("Waiting")
    }
}

/// The quiet way past a page, or a second thing to do: the grey pill.
struct WelcomeQuietButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(WelcomePillStyle(prominent: false))
    }
}
