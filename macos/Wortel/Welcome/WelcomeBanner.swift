import AppKit
import Observation
import SwiftUI

/// The notification on page 3, made the way a real one is: a small window
/// of its own, standing over the photo's top right. A banner drawn inside
/// the welcome could only sample the welcome's own pixels and had no shadow
/// of its own, and it never looked like the real thing. As a window it gets
/// the system's glass over what is behind it, the window server's shadow,
/// and text drawn by AppKit, sharp. The look Notification Center itself
/// uses ("subdued" glass) is private; this is the system's Regular glass.
///
/// In the page it is an empty box of the banner's size: where the window
/// goes. It comes in a moment after the page, as the real one follows the
/// dot, and goes as soon as the page changes. Clicks pass through it.
struct WelcomeBanner: NSViewRepresentable {
    let model: WelcomeModel
    let title: String
    let message: String

    func makeNSView(context: Context) -> WelcomeBannerAnchor {
        WelcomeBannerAnchor(model: model, title: title, message: message)
    }

    func updateNSView(_ view: WelcomeBannerAnchor, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: WelcomeBannerAnchor, context: Context) -> CGSize? {
        nsView.bannerSize
    }

    static func dismantleNSView(_ view: WelcomeBannerAnchor, coordinator: ()) {
        view.hide()
    }
}

final class WelcomeBannerAnchor: NSView {
    // Measured from real macOS banners on 2026-12-04: 345pt wide, the icon
    // 32pt inset 14, title and message black 13pt, about 14 above and 13
    // below, corners about 20.
    private static let width: CGFloat = 345
    private static let radius: CGFloat = 20
    private static let frost = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor.black.withAlphaComponent(0.2)
            : NSColor.white.withAlphaComponent(0.3)
    }

    let bannerSize: CGSize
    private let model: WelcomeModel
    private let panel: NSPanel
    /// The layer that frosts the glass, coloured for the window's light or
    /// dark when the banner shows (a layer's colour does not follow it).
    private let frosted: NSView
    /// The hairline round the banner, coloured with the frost.
    private let edge: NSView
    private static let margin: CGFloat = 40
    private var pending: DispatchWorkItem?
    private var showing = false

    init(model: WelcomeModel, title: String, message: String) {
        self.model = model
        let content = WelcomeBannerAnchor.content(title: title, message: message)
        bannerSize = content.frame.size

        let host: NSView
        if #available(macOS 26.0, *) {
            let glass = NSGlassEffectView(frame: content.frame)
            glass.cornerRadius = WelcomeBannerAnchor.radius
            glass.style = .regular
            // Frosted, as a real banner is, by a light layer under the text,
            // not a tint: tinted, the glass itself went milky and grey, its
            // edge soft. Untinted it was clear, the photo's own colour.
            content.wantsLayer = true
            content.layer?.cornerRadius = WelcomeBannerAnchor.radius
            content.layer?.cornerCurve = .continuous
            glass.contentView = content
            host = glass
            frosted = content
        } else {
            let blur = NSVisualEffectView(frame: content.frame)
            blur.material = .popover
            blur.blendingMode = .behindWindow
            blur.state = .active
            let frost = NSView(frame: blur.bounds)
            frost.autoresizingMask = [.width, .height]
            frost.wantsLayer = true
            blur.addSubview(frost)
            frosted = frost
            blur.wantsLayer = true
            blur.layer?.cornerRadius = WelcomeBannerAnchor.radius
            blur.layer?.cornerCurve = .continuous
            blur.layer?.masksToBounds = true
            blur.addSubview(content)
            host = blur
        }

        // The card's edge and shadow (`WelcomeCardBox`), so the two on the
        // photo look made of the same stuff: a 0.5pt hairline, not the dark
        // outline the system draws with a borderless window's shadow, and a
        // soft shadow below, drawn in a margin of clear window around it.
        let margin = WelcomeBannerAnchor.margin
        let banner = NSRect(x: margin, y: margin, width: bannerSize.width, height: bannerSize.height)
        let container = NSView(frame: banner.insetBy(dx: -margin, dy: -margin))
        // A layer the view hosts rather than one AppKit backs it with:
        // AppKit resets a backing layer's shadow, and the shadow never showed.
        let shadowLayer = CALayer()
        shadowLayer.shadowPath = CGPath(roundedRect: CGRect(origin: .zero, size: banner.size),
                                        cornerWidth: WelcomeBannerAnchor.radius,
                                        cornerHeight: WelcomeBannerAnchor.radius, transform: nil)
        shadowLayer.shadowColor = NSColor.black.cgColor
        shadowLayer.shadowOpacity = 0.22
        shadowLayer.shadowRadius = 12
        shadowLayer.shadowOffset = CGSize(width: 0, height: -16)
        let shadow = NSView(frame: banner)
        shadow.layer = shadowLayer
        shadow.wantsLayer = true
        host.frame = banner
        let edge = NSView(frame: banner)
        edge.wantsLayer = true
        edge.layer?.cornerRadius = WelcomeBannerAnchor.radius
        edge.layer?.cornerCurve = .continuous
        edge.layer?.borderWidth = 0.5
        container.addSubview(shadow)
        container.addSubview(host)
        container.addSubview(edge)
        self.edge = edge

        panel = NSPanel(contentRect: container.frame,
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.alphaValue = 0
        panel.contentView = container
        super.init(frame: NSRect(origin: .zero, size: bannerSize))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// The icon, the title, the message, laid out at the banner's size.
    private static func content(title: String, message: String) -> NSView {
        let left: CGFloat = 14, icon: CGFloat = 32, gap: CGFloat = 12, right: CGFloat = 16
        let textWidth = width - left - icon - gap - right

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .boldSystemFont(ofSize: 13)
        titleLabel.textColor = .labelColor
        titleLabel.lineBreakMode = .byTruncatingTail
        let messageLabel = NSTextField(wrappingLabelWithString: message)
        messageLabel.font = .systemFont(ofSize: 13)
        messageLabel.textColor = .labelColor
        messageLabel.maximumNumberOfLines = 3
        messageLabel.preferredMaxLayoutWidth = textWidth
        messageLabel.isSelectable = false

        let titleHeight = ceil(titleLabel.fittingSize.height)
        let messageHeight = ceil(messageLabel.fittingSize.height)
        let top: CGFloat = 14, bottom: CGFloat = 13
        let height = top + titleHeight + messageHeight + bottom

        let view = FlippedBannerView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        let iconView = NSImageView(image: NSApp.applicationIconImage)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.frame = NSRect(x: left, y: top + 1, width: icon, height: icon)
        titleLabel.frame = NSRect(x: left + icon + gap, y: top, width: textWidth, height: titleHeight)
        messageLabel.frame = NSRect(x: left + icon + gap, y: top + titleHeight, width: textWidth, height: messageHeight)
        view.addSubview(iconView)
        view.addSubview(titleLabel)
        view.addSubview(messageLabel)
        return view
    }

    // ---- coming and going -----------------------------------------------------

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return hide() }
        guard model.page == .notifications, !showing, pending == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.show() }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
        watchPage()
    }

    override func layout() {
        super.layout()
        if showing { panel.setFrame(screenFrame, display: true) }
    }

    private var screenFrame: NSRect {
        guard let window else { return .zero }
        let margin = WelcomeBannerAnchor.margin
        return window.convertToScreen(convert(bounds, to: nil)).insetBy(dx: -margin, dy: -margin)
    }

    private func show() {
        pending = nil
        guard let parent = window, parent.isVisible, model.page == .notifications else { return }
        showing = true
        let frame = screenFrame
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        panel.appearance = parent.effectiveAppearance
        parent.effectiveAppearance.performAsCurrentDrawingAppearance {
            frosted.layer?.backgroundColor = WelcomeBannerAnchor.frost.cgColor
            edge.layer?.borderColor = Chrome.hairlineStrong.cgColor
        }
        panel.setFrame(reduced ? frame : frame.offsetBy(dx: 24, dy: 0), display: false)
        parent.addChildWindow(panel, ordered: .above)
        panel.orderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.5
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.16, 1, 0.3, 1)
            panel.animator().alphaValue = 1
            if !reduced { panel.animator().setFrame(frame, display: true) }
        }
    }

    /// Gone the moment the page changes, not when SwiftUI is done with
    /// the page's view.
    private func watchPage() {
        withObservationTracking { _ = model.page } onChange: { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                if self.model.page == .notifications { self.watchPage() } else { self.hide() }
            }
        }
    }

    func hide() {
        pending?.cancel()
        pending = nil
        guard showing else { return }
        showing = false
        let panel = self.panel
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14
            panel.animator().alphaValue = 0
        } completionHandler: {
            MainActor.assumeIsolated {
                panel.parent?.removeChildWindow(panel)
                panel.orderOut(nil)
            }
        }
    }
}

private final class FlippedBannerView: NSView {
    override var isFlipped: Bool { true }
}
