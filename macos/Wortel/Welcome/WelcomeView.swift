import AppKit
import SwiftUI

/// The welcome's frame: the words at the left, the page's photo at the
/// right with the real thing the page is about standing on it, and the
/// buttons and dots at the foot of the words. One page at a time, one idea
/// and one main button on each (`docs/decisions.md`, 2026-12-04). It looks
/// like the site, not like the rest of the app (`WelcomeStyle`).
///
/// Every key and click works from the first frame: no animation here delays
/// one. Pages move with the app's own motion (`Motion`): the words and the
/// card leave a little to the left and fade in the closing time, the next
/// come from the right in the opening time, going back is the mirror, and
/// the photo under them cross-fades. Reduce Motion keeps only the fades.
struct WelcomeView: View {
    @Bindable var model: WelcomeModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                Color.clear.frame(width: WelcomeMetrics.column)
                ZStack {
                    WelcomeStage(photo: model.page.photo)
                        .id(model.page.photo)
                        .transition(.opacity)
                }
                .padding([.top, .bottom, .trailing], WelcomeMetrics.stageInset)
                .animation(.timingCurve(0.23, 1, 0.32, 1, duration: Motion.opening), value: model.page.photo)
            }
            ZStack {
                page(model.page)
                    .id(model.page)
                    .transition(transition)
            }
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: Motion.opening), value: model.page)
        }
        .frame(width: WelcomeMetrics.size.width, height: WelcomeMetrics.size.height)
        .background(WelcomeStyle.fog)
        .foregroundStyle(WelcomeStyle.ink)
        .tint(WelcomeStyle.accent)
        // ⌘[ goes back, as it does in every Mac app with pages.
        .background(Button("Back") { model.back() }
            .keyboardShortcut("[", modifiers: .command)
            .opacity(0)
            .accessibilityHidden(true))
    }

    private var transition: AnyTransition {
        let insertion: AnyTransition = reduceMotion ? .opacity
            : .opacity.combined(with: .offset(x: model.forward ? 24 : -24))
        let removal: AnyTransition = reduceMotion ? .opacity
            : .opacity.combined(with: .offset(x: model.forward ? -16 : 16))
        return .asymmetric(insertion: insertion,
                           removal: removal.animation(.timingCurve(0.23, 1, 0.32, 1, duration: Motion.closing)))
    }

    @ViewBuilder
    private func page(_ page: Welcome.Page) -> some View {
        switch page {
        case .welcome: WelcomeFirstPage(model: model)
        case .agent: WelcomeAgentPage(model: model)
        case .notifications: WelcomeNotificationsPage(model: model)
        case .skill: WelcomeSkillPage(model: model)
        case .folder: WelcomeFolderPage(model: model)
        }
    }
}

extension Welcome.Page {
    /// The photo each page stands on. Neighbours never share one, as on the
    /// site; the first and the last are the lake.
    var photo: WelcomePhoto {
        switch self {
        case .welcome: return .lake
        case .agent: return .skye
        case .notifications: return .haze
        case .skill: return .hills
        case .folder: return .lake
        }
    }
}

enum WelcomeMetrics {
    /// The window's one size: every page is composed for it.
    static let size = CGSize(width: 880, height: 560)
    /// The words' column, the photo beside it. The same 48 to the
    /// window's edge, to the photo and to the foot, so the words sit in
    /// the middle of their column.
    static let column: CGFloat = 432
    static let columnLeading: CGFloat = 48
    static let columnTrailing: CGFloat = 48
    /// Where the heading starts: the same 48 as the sides and the foot,
    /// clear of the traffic lights.
    static let headingTop: CGFloat = 48
    static let footBottom: CGFloat = 48
    /// The photo's margin to the window's edges, and its corners.
    static let stageInset: CGFloat = 16
    static let stageRadius: CGFloat = 12
}

/// A page: a two-tone heading and a short paragraph at the left, what can be
/// set under it, and the buttons and dots at the foot; on the photo, the
/// card the page is about. The heading is the site's: the claim in ink, its
/// other half in grey on the line under it, light, never a full stop.
struct WelcomePageLayout<Controls: View, Stage: View, Buttons: View>: View {
    let model: WelcomeModel
    let title: String
    let tone: String
    let lead: LocalizedStringKey
    @ViewBuilder var controls: Controls
    @ViewBuilder var stage: Stage
    @ViewBuilder var buttons: Buttons

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).foregroundStyle(WelcomeStyle.ink)
                    Text(tone).foregroundStyle(WelcomeStyle.tone)
                }
                .font(WelcomeStyle.heading)
                .tracking(-0.5)
                .lineSpacing(2)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
                Text(lead)
                    .font(WelcomeStyle.lead)
                    .foregroundStyle(WelcomeStyle.ink2)
                    .lineSpacing(5)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 16)
                controls
                    .padding(.top, 24)
                Spacer(minLength: 16)
                HStack(spacing: 8) {
                    buttons
                    Spacer(minLength: 8)
                    WelcomeDots(model: model)
                }
            }
            .padding(.top, WelcomeMetrics.headingTop)
            .padding(.bottom, WelcomeMetrics.footBottom)
            .padding(.leading, WelcomeMetrics.columnLeading)
            .padding(.trailing, WelcomeMetrics.columnTrailing)
            .frame(width: WelcomeMetrics.column, alignment: .leading)
            stage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding([.top, .bottom, .trailing], WelcomeMetrics.stageInset)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// How far along: a dot a page, the current one a short pill in ink. A page already
/// reached is a click away, back or forward again: its dot darkens under
/// the pointer. One not reached yet is fainter and does nothing.
struct WelcomeDots: View {
    let model: WelcomeModel

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(model.pages.enumerated()), id: \.element) { index, page in
                WelcomeDot(current: page == model.page,
                           reachable: model.canJump(to: page)) {
                    model.jump(to: page)
                }
                .accessibilityLabel("Page \(index + 1) of \(model.pages.count)")
                .accessibilityAddTraits(page == model.page ? .isSelected : [])
            }
        }
        // The dots' own 8 between them is inside each one's 14pt target.
        .padding(.horizontal, -4)
    }
}

private struct WelcomeDot: View {
    let current: Bool
    let reachable: Bool
    let pick: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: pick) {
            // Where you are is a short pill, the rest are dots.
            Capsule()
                .fill(fill)
                .frame(width: current ? 16 : 6, height: 6)
                .frame(width: current ? 24 : 14, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Not `.disabled`: that greys the current page's pill too.
        .allowsHitTesting(reachable)
        .onHover { hovered = $0 && reachable }
        .animation(.easeOut(duration: 0.12), value: hovered)
        .animation(.timingCurve(0.23, 1, 0.32, 1, duration: Motion.opening), value: current)
    }

    private var fill: Color {
        if current || hovered { return WelcomeStyle.ink }
        return reachable ? WelcomeStyle.tone : WelcomeStyle.line2
    }
}

/// The page's main button: the ink pill, and what Return presses.
struct WelcomeMainButton: View {
    let title: String
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .buttonStyle(WelcomePillStyle(prominent: true))
            .keyboardShortcut(.defaultAction)
            .disabled(!enabled)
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
