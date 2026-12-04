import AppKit
import SwiftUI

/// The welcome's frame: the page on screen, its buttons, and the dots that
/// say how far along it is. One page at a time, one idea and one main button
/// on each (`docs/decisions.md`, 2026-12-04).
///
/// Every key and click works from the first frame: no animation here delays
/// one. Pages move with the app's own motion (`Motion`): the old one leaves
/// a little to the left and fades in the closing time, the new one comes
/// from the right in the opening time, and going back is the mirror. Reduce
/// Motion keeps the fades and drops the movement.
struct WelcomeView: View {
    @Bindable var model: WelcomeModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                page(model.page)
                    .id(model.page)
                    .transition(transition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: Motion.opening), value: model.page)
            dots
                .padding(.bottom, WelcomeMetrics.dotsBottom)
        }
        .frame(width: WelcomeMetrics.size.width, height: WelcomeMetrics.size.height)
        .background(Color(nsColor: Chrome.content))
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
            : .opacity.combined(with: .offset(x: model.forward ? -12 : 12))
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

    private var dots: some View {
        HStack(spacing: 8) {
            ForEach(model.pages, id: \.self) { page in
                Circle()
                    .fill(Color(nsColor: page == model.page ? .labelColor : .quaternaryLabelColor))
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(progressLabel)
    }

    private var progressLabel: String {
        let index = (model.pages.firstIndex(of: model.page) ?? 0) + 1
        return "Page \(index) of \(model.pages.count)"
    }
}

enum WelcomeMetrics {
    /// The window's one size: every page is composed for it.
    static let size = CGSize(width: 640, height: 560)
    /// Under the titlebar, where the traffic lights are.
    static let top: CGFloat = 56
    /// Where a page's title starts, on every page but the first.
    static let titleTop: CGFloat = 88
    static let side: CGFloat = 64
    static let dotsBottom: CGFloat = 24
    /// The width a line of text under a title wraps at.
    static let measure: CGFloat = 440
    /// The page's one large title, used only here (`DESIGN.md`, The welcome).
    static let title = Font.system(size: 28, weight: .semibold)
    /// The line under it.
    static let lead = Font.system(size: 15)
}

/// A page: what it shows on top, its title and the line under it, what it
/// holds, and its buttons at the foot, in the same places on every page.
struct WelcomePageLayout<Hero: View, Content: View, Buttons: View>: View {
    let title: String
    let lead: LocalizedStringKey
    /// The first page stands in the middle of the window. The others start
    /// at the same height, so their titles don't move from page to page.
    var centred = false
    @ViewBuilder var hero: Hero
    @ViewBuilder var content: Content
    @ViewBuilder var buttons: Buttons

    var body: some View {
        VStack(spacing: 0) {
            if centred { Spacer(minLength: WelcomeMetrics.top) } else { Spacer().frame(height: WelcomeMetrics.titleTop) }
            hero
            Text(title)
                .font(WelcomeMetrics.title)
                .multilineTextAlignment(.center)
                .padding(.top, 24)
                .accessibilityAddTraits(.isHeader)
            Text(lead)
                .font(WelcomeMetrics.lead)
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .multilineTextAlignment(.center)
                .lineSpacing(3)
                .frame(maxWidth: WelcomeMetrics.measure)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 8)
            content
                .padding(.top, 24)
            Spacer(minLength: 16)
            VStack(spacing: 8) { buttons }
                .padding(.bottom, 24)
        }
        .padding(.horizontal, WelcomeMetrics.side)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// The page's main button: the system's own, large and in the accent colour,
/// and what Return presses.
struct WelcomeMainButton: View {
    let title: String
    var enabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).frame(minWidth: 180)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .keyboardShortcut(.defaultAction)
        .disabled(!enabled)
    }
}

/// The quiet way past a page: Not Now, Skip.
struct WelcomeQuietButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 13))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .frame(height: Chrome.controlSize)
                .padding(.horizontal, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// A box on the page: the hairline and corners of Settings' boxes.
struct WelcomeBox<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: Chrome.stripBand)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(nsColor: Chrome.hairlineStrong), lineWidth: 0.5))
    }
}
