import AppKit
import Observation
import SwiftUI

/// Wortel's own titlebar: a flat band that each pane draws the top of, split
/// by the same hairlines as the panes below it.
///
/// This replaces the system toolbar, and the reason is the ChatGPT app, which is
/// what this is modelled on (measured from its bundle and its screen): a grey
/// band, white pages under it, hairlines between them, plain glyphs that fill
/// on hover, and the side column's tabs sitting in the band itself. The system
/// toolbar can't be that on macOS 26 and later: every item it holds, custom
/// views included, is set on a Liquid Glass capsule, and AppKit has no switch to
/// turn that off (SwiftUI's `sharedBackgroundVisibility` has no AppKit twin). So
/// the window keeps an *empty* toolbar, only for the height it gives the
/// titlebar and the centred traffic lights, makes the titlebar transparent so
/// clicks reach the views under it, and every pane draws its own row.
///
/// The rows are AppKit rather than SwiftUI for the same reasons the tab strip
/// is: they are mostly empty space that has to drag the window, and double-click
/// has to zoom it, which needs real events.
// The palette, metrics, motion and small building blocks the rows are made
// of live in Chrome.swift.

// MARK: - Pane motion

extension Motion {
    /// A pane opening or closing, with every terminal's resizing held until it
    /// lands (SurfaceView.holdResizes): one resize at the end instead of one a
    /// frame. `completion` runs as it lands, before the terminals resize, so a
    /// width it sets is the width they get.
    static func pane(opening: Bool, _ changes: () -> Void,
                     completion: @escaping @MainActor @Sendable () -> Void = {}) {
        SurfaceView.holdResizes()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = opening ? Self.opening : Self.closing
            context.timingFunction = curve
            context.allowsImplicitAnimation = true
            changes()
        } completionHandler: {
            MainActor.assumeIsolated {
                completion()
                DispatchQueue.main.async { SurfaceView.releaseResizes() }
            }
        }
    }
}

/// One pane's titlebar row: the band colour, a hairline along its bottom where
/// the page starts, and titlebar behaviour for whatever of it is empty: drag
/// moves the window, double-click does what the Mac is set to do.
@MainActor
class ChromeBarView: FilledView {
    private let bottomLine = FilledView(color: Chrome.hairline)

    init() {
        super.init(color: Chrome.band)
        bottomLine.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bottomLine)
        NSLayoutConstraint.activate([
            bottomLine.leadingAnchor.constraint(equalTo: leadingAnchor),
            bottomLine.trailingAnchor.constraint(equalTo: trailingAnchor),
            bottomLine.bottomAnchor.constraint(equalTo: bottomAnchor),
            bottomLine.heightAnchor.constraint(equalToConstant: 1),
        ])
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Whether the hairline along the bottom shows. Faded rather than cut,
    /// since the sidebar's comes and goes as its list scrolls.
    var showsBottomLine = true {
        didSet {
            guard showsBottomLine != oldValue else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                bottomLine.animator().alphaValue = showsBottomLine ? 1 : 0
            }
        }
    }

    /// Whether the row is in the titlebar, which is what a `ChromeBarView`
    /// is unless told otherwise. A split's row is one only while its split is
    /// along the top of the window (`SplitLeafView`); lower down it is a row
    /// on a page, with no line under it, that doesn't move the window.
    var isTitlebar = true {
        didSet {
            guard isTitlebar != oldValue else { return }
            bottomLine.isHidden = !isTitlebar
        }
    }

    /// A double-click on the empty part of a row that isn't in the titlebar.
    var onRowDoubleClick: () -> Void = {}

    override var mouseDownCanMoveWindow: Bool { false }

    // MARK: Moving the window

    /// The window server's own titlebar dragging is off (WindowMovability), so
    /// a press on empty row moves the window from here.
    ///
    /// Handled here rather than left to `mouseDownCanMoveWindow`, because a
    /// window-server drag never delivers the second click of a double-click.
    override func mouseDown(with event: NSEvent) {
        guard let window else { return }
        guard isTitlebar else {
            if event.clickCount == 2 { onRowDoubleClick() }
            return
        }
        if event.clickCount == 2 {
            switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
            case "Minimize": window.performMiniaturize(nil)
            case "None": break
            default: window.performZoom(nil)
            }
        } else {
            window.performDrag(with: event)
        }
    }
}

/// A pane of the main split: its titlebar row on top and its content below.
/// The row is see-through to the window's vibrancy; the content sits on
/// `bodyColor`, which is opaque for a page (the terminal, the side column) and a
/// light wash for the sidebar.
@MainActor
final class ChromePaneController: NSViewController {
    let bar: NSView
    let content: NSViewController
    private let bodyColor: NSColor
    /// The body's colour runs up behind the titlebar row too, so the pane is
    /// one surface to the top of the window (the sidebar, as ChatGPT's is).
    private let colorsUnderBar: Bool

    init(bar: NSView, content: NSViewController, bodyColor: NSColor, colorsUnderBar: Bool = false) {
        self.bar = bar
        self.content = content
        self.bodyColor = bodyColor
        self.colorsUnderBar = colorsUnderBar
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView()
        addChild(content)
        let page = FilledView(color: bodyColor)
        let body = content.view
        // The page first, so when it runs up behind the row it's under it.
        for view in [page, bar, body] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: root.topAnchor),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            bar.heightAnchor.constraint(equalToConstant: Chrome.titlebarHeight),
            page.topAnchor.constraint(equalTo: colorsUnderBar ? root.topAnchor : bar.bottomAnchor),
            page.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            page.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            body.topAnchor.constraint(equalTo: bar.bottomAnchor),
            body.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            body.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            body.bottomAnchor.constraint(equalTo: page.bottomAnchor),
        ])
        view = root
    }
}

/// The window's vibrancy: one behind-window material under everything, so the
/// band and the sidebar are translucent to the desktop and only the pages are
/// solid. That is the ChatGPT app's arrangement too (its window is a `menu`
/// vibrancy with opaque pages on top).
///
/// Cheap where it matters: the blur is the window server's, over a region that
/// only changes when what's *behind the window* does. The terminal is an
/// opaque page in front of it, so its redraws never touch the blur, which is
/// the compositor cost `background-blur` in wortel.conf would have paid on
/// every frame.
@MainActor
final class BackdropController: NSViewController {
    private let child: NSViewController
    /// Laid over the top of the window, the titlebar's height: the sidebar's
    /// controls, which belong to no one pane.
    private let overlay: NSView?

    init(child: NSViewController, overlay: NSView? = nil) {
        self.child = child
        self.overlay = overlay
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let backdrop = NSVisualEffectView()
        backdrop.material = .sidebar
        backdrop.blendingMode = .behindWindow
        backdrop.state = .followsWindowActiveState
        addChild(child)
        let content = child.view
        content.translatesAutoresizingMaskIntoConstraints = false
        backdrop.addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: backdrop.topAnchor),
            content.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: backdrop.bottomAnchor),
        ])
        if let overlay {
            overlay.translatesAutoresizingMaskIntoConstraints = false
            backdrop.addSubview(overlay, positioned: .above, relativeTo: content)
            NSLayoutConstraint.activate([
                overlay.topAnchor.constraint(equalTo: backdrop.topAnchor),
                overlay.leadingAnchor.constraint(equalTo: backdrop.leadingAnchor),
                overlay.trailingAnchor.constraint(equalTo: backdrop.trailingAnchor),
                overlay.heightAnchor.constraint(equalToConstant: Chrome.titlebarHeight),
            ])
        }
        view = backdrop
    }
}

/// The split view, with hairline dividers in the chrome's own colour, running
/// the full height of the window, through the titlebar band as well.
final class ChromeSplitView: NSSplitView {
    override var dividerColor: NSColor { Chrome.hairline }
    override var dividerThickness: CGFloat { 1 }
}

// MARK: - The three rows

/// Over the sidebar: the traffic lights, and under the sidebar toggle and
/// Back and Forward, which are not this row's but `WindowControls`', laid
/// over every row. A new session is ⌘N, or the sidebar's New row.
@MainActor
final class SidebarBar: ChromeBarView {
    override init() {
        super.init()
        // No line under the row: the sidebar reads as one surface up to the
        // traffic lights. New Session and Search sit under it and stay put,
        // so rows never slide under this row; where they go under those two,
        // the list fades (`SidebarScrollView`). The line that came on while
        // the list was scrolled went with that (2026-12-04).
        showsBottomLine = false
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

/// The sidebar toggle and Back and Forward: one set, laid over the whole
/// titlebar rather than a copy in each row, so opening and closing the sidebar
/// moves them instead of swapping them.
///
/// There used to be three sets (the sidebar's row, and the main area's or the
/// column's once the sidebar was collapsed), shown and hidden by `isHidden`.
/// So the sidebar slid shut with its arrows clipped by its own edge, then the
/// next row's set popped in at the end. Now the toggle never moves, beside the
/// traffic lights in both states, and the arrows ride the sidebar's edge,
/// against the main area they change as a browser keeps its arrows by the page,
/// until the edge reaches the toggle and they stop beside it. The rows to the
/// right make room by `leadingClearance`, so the title is pushed along with
/// them rather than jumping.
///
/// Placed by MainSplitViewController on every layout pass and every resize of
/// the split, which a collapse animation makes every frame, so it moves in
/// step with the sidebar.
@MainActor
final class WindowControls: NSView {
    /// Carries one still dot while the sidebar is hidden and a session in
    /// this window is waiting (`waiting`), as a folded header does for its
    /// rows. Still, like the Running badge beside it; a click only shows the
    /// sidebar, and ⌘⌥] is what goes to the session.
    let toggle = SidebarToggle()
    let history = HistoryButtons()

    /// The loudest attention among this window's sessions
    /// (`SessionManager.attentionBehindSidebar`).
    var waiting: AttentionKind? {
        didSet { if waiting != oldValue { updateToggle() } }
    }
    private var sidebarHidden = false
    private var historyLeading: NSLayoutConstraint!

    // The trailing end: what the session is running, and the session's "…"
    // at the edge, where a "more" button usually is. "…" is the session
    // itself (rename, pin, close). Both are about the session, which is why
    // they are the window's and not a row's.
    //
    // For a few hours on 2026-11-26 Changes, History, Files and a browser
    // were buttons here, lit while open. The
    // owner: "no no no, i dont like it". They opened a thing in one place
    // only, when anything can be anywhere, and six buttons crowded the row
    // under them.
    //
    // They were on the main row, which was right while that row was the
    // window's fixed middle and put them in the middle of the window once
    // any split could sit beside any other. (A toggle for the side column
    // sat here for an hour: with every split movable there is no side
    // column to toggle.)
    //
    // The two split buttons sat here too until the evening of 2026-11-26.
    // They split "the split you're in", from the far corner; each row has
    // its own pair now, at its own end (`PaneBar`). What is left here is
    // about the session, not about a split.
    let running = RunningButton()
    let more = HoverFillButton.glyph("ellipsis", "Session")
    /// The voice call, macOS 26 and later: the session in front.
    let call = VoiceCallButton()
    private let trailing = NSStackView()

    /// How much of the titlebar's trailing end the session's controls take,
    /// for the row under them to clear (`LeafBar.trailingClearance`).
    ///
    /// Their width, the 8 points to the window's edge, and 4 more between
    /// them and the row's last button (its "+", a split button or the zoom
    /// button): the same 4 points the corner's own buttons keep.
    ///
    /// Measured once: the two buttons have fixed sizes and are never
    /// hidden, and this is asked after every layout of the tree, every step
    /// of a divider's drag among them, where a `fittingSize` is a solve of
    /// its own. Measure again if a button comes or goes.
    var trailingWidth: CGFloat {
        if let measuredTrailingWidth { return measuredTrailingWidth }
        let width = trailing.fittingSize.width + 12
        measuredTrailingWidth = width
        return width
    }
    private var measuredTrailingWidth: CGFloat?

    /// Where the arrows start when the sidebar is shut: past the toggle.
    private static let restingX = Chrome.trafficLightInset + Chrome.controlSize + 8

    init() {
        super.init(frame: .zero)
        toggle.action = #selector(AppDelegate.toggleSessionSidebar(_:))
        history.translatesAutoresizingMaskIntoConstraints = false
        addSubview(toggle)
        addSubview(history)
        if #available(macOS 26.0, *) { trailing.addArrangedSubview(call) }
        for button in [running, more] { trailing.addArrangedSubview(button) }
        trailing.spacing = 4
        trailing.translatesAutoresizingMaskIntoConstraints = false
        addSubview(trailing)
        historyLeading = history.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.restingX)
        NSLayoutConstraint.activate([
            toggle.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Chrome.trafficLightInset),
            toggle.centerYAnchor.constraint(equalTo: centerYAnchor),
            historyLeading,
            history.centerYAnchor.constraint(equalTo: centerYAnchor),
            trailing.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            trailing.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Follow the sidebar's right edge, `edge` points from this view's leading
    /// edge (0 when it's shut). Returns where the arrows end, in the same
    /// coordinates, for the rows to clear.
    @discardableResult
    func place(sidebarEdge edge: CGFloat, collapsed: Bool) -> CGFloat {
        // Measured, not restated: whatever HistoryButtons holds and spaces.
        let width = history.fittingSize.width
        let x = max(Self.restingX, edge - 8 - width)
        if abs(historyLeading.constant - x) > 0.01 { historyLeading.constant = x }
        if sidebarHidden != collapsed {
            sidebarHidden = collapsed
            // `place` runs inside a layout pass, and a dot swaps the
            // toggle's glyph and lays it out again: after the pass, not in it.
            DispatchQueue.main.async { [weak self] in self?.updateToggle() }
        }
        return x + width
    }

    /// The toggle's dot and words, from whether the sidebar is hidden and
    /// what is waiting. Only on a change: `place` runs every frame of a
    /// collapse.
    private func updateToggle() {
        let dot = sidebarHidden ? waiting : nil
        toggle.dotColor = dot.map(SessionStatusIndicator.attentionColor)
        let label = !sidebarHidden ? "Hide Sidebar (⌘B)"
            : dot.map { "Show Sidebar (⌘B), \(Self.says($0))" } ?? "Show Sidebar (⌘B)"
        if toggle.toolTip != label {
            toggle.toolTip = label
            toggle.setAccessibilityLabel(label)
        }
    }

    /// What the toggle's words add for its dot: the kind, not one word for
    /// all four, since a blue dot is news and not something waiting.
    private static func says(_ kind: AttentionKind) -> String {
        switch kind {
        case .needsInput: return "a session needs you"
        case .failed: return "a command failed"
        case .turnDone: return "an agent is done"
        case .finished: return "a command finished"
        }
    }

    /// Only the buttons take clicks: the rest is the rows' under it, which
    /// move the window and zoom it.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }

    override var mouseDownCanMoveWindow: Bool { false }
}

// MARK: - Back and Forward

/// The two arrows that step through the places you've been: a session and
/// the tab you had in front in it. Part of `WindowControls`.
@MainActor
final class HistoryButtons: NSStackView {
    let back = HoverFillButton.glyph("chevron.left", "Back (⌃⌘[)")
    let forward = HoverFillButton.glyph("chevron.right", "Forward (⌃⌘])")

    init() {
        super.init(frame: .zero)
        orientation = .horizontal
        spacing = 4
        back.action = #selector(AppDelegate.goBackSession(_:))
        forward.action = #selector(AppDelegate.goForwardSession(_:))
        addArrangedSubview(back)
        addArrangedSubview(forward)
        update(canGoBack: false, canGoForward: false)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Disabled arrows are drawn faint by hand: a set `contentTintColor` is
    /// used as is, enabled or not.
    func update(canGoBack: Bool, canGoForward: Bool) {
        for (button, enabled) in [(back, canGoBack), (forward, canGoForward)] {
            button.isEnabled = enabled
            button.contentTintColor = enabled ? .secondaryLabelColor : .tertiaryLabelColor
        }
    }

    override var mouseDownCanMoveWindow: Bool { false }
}

// MARK: - A badge on a glyph

/// A dot on a glyph's top-right corner, as SF Symbols draw their own badges
/// (`app.badge`): half out of the corner, with a ring of the glyph cut away
/// around it so it reads as a badge and not as a blot on the lines. Used where
/// no `.badge` variant of the symbol exists: the running list, the update icon,
/// the sidebar's toggle.
enum GlyphBadge {
    static let dotSize: CGFloat = 6
    static let gap: CGFloat = 1.5

    /// Where the dot's centre sits on a glyph of `size`, in the glyph's own
    /// (unflipped) coordinates: at one place in every button, the running
    /// list's top-right corner, whatever the glyph. A glyph is drawn centred
    /// in its button, so that place is found from how much larger or smaller
    /// than the list's this glyph is.
    ///
    /// It used to be each glyph's own top-right corner. Symbols differ in
    /// size (the list 17 by 12 points, the phone 16 by 15, the sidebar 20 by
    /// 15), so the dots sat at different heights, and the phone's floated in
    /// the empty corner above the handset (2026-12-11).
    static func dotCenter(in size: NSSize) -> NSPoint {
        let reference = referenceSize
        return NSPoint(x: reference.width - 1.5 - (reference.width - size.width) / 2,
                       y: reference.height - 1.5 - (reference.height - size.height) / 2)
    }

    /// The running list's glyph, whose corner the dot sits on, at the
    /// titlebar's glyph size (`Chrome.glyph`, which is main-actor only,
    /// and this is read while an image draws).
    private static let referenceSize: NSSize =
        NSImage(systemSymbolName: "list.bullet", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .regular))?.size
            ?? NSSize(width: 17, height: 12)

    /// The glyph with a ring cut out where the dot goes. Still a template, so
    /// it takes the button's tint in light and dark like any other glyph.
    static func cutOut(_ glyph: NSImage) -> NSImage {
        let size = glyph.size
        let image = NSImage(size: size, flipped: false) { rect in
            glyph.draw(in: rect)
            let center = dotCenter(in: size)
            let radius = dotSize / 2 + gap
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: center.x - radius, y: center.y - radius,
                                        width: radius * 2, height: radius * 2)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    /// The dot's frame in `button`, where the button actually draws `image`,
    /// so it lands in the gap however the cell centres it, flipped or not.
    @MainActor
    static func dotFrame(in button: NSButton, image: NSImage) -> NSRect {
        let bounds = button.bounds
        let imageRect = button.cell?.imageRect(forBounds: bounds)
            ?? NSRect(x: (bounds.width - image.size.width) / 2, y: (bounds.height - image.size.height) / 2,
                      width: image.size.width, height: image.size.height)
        let center = dotCenter(in: image.size)
        let x = imageRect.minX + center.x
        let y = button.isFlipped ? imageRect.minY + (image.size.height - center.y) : imageRect.minY + center.y
        let half = dotSize / 2
        return button.backingAlignedRect(NSRect(x: x - half, y: y - half, width: dotSize, height: dotSize),
                                         options: .alignAllEdgesNearest)
    }
}

/// A hover glyph button with an optional `GlyphBadge` dot: the glyph swaps to
/// its cut-out version while there's a dot to sit in the gap. One place for the
/// running list's dot and the update icon's.
@MainActor
class BadgedGlyphButton: HoverFillButton {
    private let dot = CALayer()
    private var plainGlyph: NSImage?
    private var badgedGlyph: NSImage?

    /// The dot's colour; nil for no dot (and the plain glyph).
    var dotColor: NSColor? {
        didSet { if dotColor != oldValue { applyBadge() } }
    }


    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        dot.cornerRadius = GlyphBadge.dotSize / 2
        dot.isHidden = true
        layer?.addSublayer(dot)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The glyph; its cut-out twin is made once, here, not on every redraw.
    func setGlyph(_ glyph: NSImage?) {
        plainGlyph = glyph
        badgedGlyph = glyph.map(GlyphBadge.cutOut)
        applyBadge()
    }

    private func applyBadge() {
        let wanted = dotColor == nil ? plainGlyph : badgedGlyph
        if image !== wanted { image = wanted }
        dot.isHidden = dotColor == nil
        needsLayout = true
        applyDotColor()
    }

    override func layout() {
        super.layout()
        guard dotColor != nil, let badgedGlyph else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dot.frame = GlyphBadge.dotFrame(in: self, image: badgedGlyph)
        CATransaction.commit()
    }

    /// A layer holds a fixed CGColor: resolve it for this view's appearance,
    /// and again whenever that changes.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyDotColor()
    }

    private func applyDotColor() {
        guard let dotColor else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        effectiveAppearance.performAsCurrentDrawingAppearance {
            dot.backgroundColor = dotColor.cgColor
        }
        CATransaction.commit()
    }
}

// MARK: - The sidebar's toggle

/// The sidebar's toggle, with room for `WindowControls`' dot: there is no
/// `sidebar.left.badge` to use.
@MainActor
final class SidebarToggle: BadgedGlyphButton {
    convenience init() {
        self.init(frame: .zero)
        setGlyph(NSImage(systemSymbolName: "sidebar.left", accessibilityDescription: "Sidebar")?
            .withSymbolConfiguration(Chrome.glyph))
        toolTip = "Hide Sidebar (⌘B)"
        setAccessibilityLabel(toolTip)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Chrome.controlSize),
            heightAnchor.constraint(equalToConstant: Chrome.controlSize),
        ])
    }
}

// MARK: - Running jobs

/// What the session on screen is serving: a plain glyph, like the ChatGPT
/// app's Outputs button, with a green dot while something holds a port. Always
/// there, so the row never shifts when a server starts; the list it opens says
/// when nothing is. The servers are in the tooltip. Work that serves nothing
/// gets no dot: it was a grey one until 2026-12-16, lit for every build and
/// every agent's git daemon (`RunningJobsSnapshot.servers`).
@MainActor
final class RunningButton: BadgedGlyphButton {
    convenience init() {
        self.init(frame: .zero)
        // The badge (`GlyphBadge`): there is no `list.bullet.badge` to use.
        setGlyph(NSImage(systemSymbolName: "list.bullet", accessibilityDescription: "Servers")?
            .withSymbolConfiguration(Chrome.glyph))
        toolTip = "Servers in this session"
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Chrome.controlSize),
            heightAnchor.constraint(equalToConstant: Chrome.controlSize),
        ])
    }

    func show(_ snapshot: RunningJobsSnapshot) {
        let status = snapshot.status
        dotColor = status.isServing ? .systemGreen : nil
        toolTip = status.isServing ? "Serving: \(([status.title] + status.ports).joined(separator: " "))"
            : "No servers running in this session"
        setAccessibilityLabel(toolTip)
    }
}

// MARK: - The voice call

/// The titlebar's call button (macOS 26): a voice's wave (`waveform`; a
/// phone until 2026-12-16) that starts a voice call with the session in
/// front, the same wave with a green dot during one, and
/// pause with an orange dot while the call is paused, the mic still on and
/// listening for the wake phrase (orange, as the Mac's own mic-in-use dot).
/// The dot is the running list's (`BadgedGlyphButton`), still, as every dot
/// in the titlebar is: it breathed for a build, and looked unlike the rest
/// (2026-12-11). Muted (the card's mic), a struck-through mic with the same
/// orange dot. During a call a click hides the card into this button and
/// shows it again (`VoiceCallCard.toggleHidden`), the call going on: the
/// glyph and its dot stay as they are, so a call with its card hidden still
/// reads as one going on. It paused and resumed the call until 2026-12-13;
/// that is the card's pause and ⌃⌘P now. The card's red pill and ⌃⌘T end it.
/// With no call on and no missed call, it wears the voice's download: a
/// thin ring while it comes down, a small "!" when it stopped
/// (`VoiceDownloadRing`, 2026-12-16), the click unchanged.
@MainActor
final class VoiceCallButton: BadgedGlyphButton {
    private enum Look: Equatable {
        case idle, ringing(String), missed(String)
        /// In a call, muted, paused: and whether the card is hidden.
        case inCall(hidden: Bool), muted(hidden: Bool), paused(muted: Bool, hidden: Bool, wake: String)
        /// No call on, and a call-back waiting: its tooltip
        /// (`VoiceCallBackLook`).
        case callBack(String)
    }
    private var observer: NSObjectProtocol?
    /// The voice's download as the phone wears it (`VoiceCallBackLook.Download`,
    /// 2026-12-16): a ring while it comes down, an "!" when it stopped,
    /// beside the plain phone and a call-back's dot. The click is the same.
    /// Only on a Mac the voice is offered on.
    private var ring: VoiceDownloadRing?
    /// Whether this Mac is offered the voice (`VoiceSetupRules.isOffered`),
    /// read once: nowhere else does the phone show the download.
    private static let offered = VoiceSetupRules.isOffered

    /// The pointer came to rest on the phone: the call's audio is made
    /// ready a moment later, unless it moved on (`VoiceAudio.makeReady`).
    private var restWork: DispatchWorkItem?
    private var restArea: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let restArea { removeTrackingArea(restArea) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        addTrackingArea(area)
        restArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        guard #available(macOS 26.0, *), Self.offered, VoiceCall.current == nil else { return }
        // Asked again as it fires: a click in the meantime started a call,
        // whose own engine this would take voice processing from (review
        // of ab523842).
        let work = DispatchWorkItem {
            guard VoiceCall.current == nil else { return }
            VoiceAudio.makeReady()
        }
        restWork = work
        // A pointer passing over on its way elsewhere makes nothing.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: work)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        restWork?.cancel()
        restWork = nil
    }

    override func mouseDown(with event: NSEvent) {
        // The click starts the call, which makes its own engine ready.
        restWork?.cancel()
        restWork = nil
        super.mouseDown(with: event)
    }

    convenience init() {
        self.init(frame: .zero)
        action = #selector(AppDelegate.voiceCallButton(_:))
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Chrome.controlSize),
            heightAnchor.constraint(equalToConstant: Chrome.controlSize),
        ])
        observer = NotificationCenter.default.addObserver(
            forName: VoiceCallNotice.changed, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        if #available(macOS 26.0, *), Self.offered, let layer {
            ring = VoiceDownloadRing(in: layer)
            observeVoiceSetup()
        }
        update()
    }

    /// Follows the voice's download: each change of its phase, a count
    /// among them, updates the look a turn later.
    @available(macOS 26.0, *)
    private func observeVoiceSetup() {
        withObservationTracking {
            _ = VoiceSetup.shared.phase
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.update()
                self?.observeVoiceSetup()
            }
        }
    }

    override func layout() {
        super.layout()
        // The ring around the glyph, with a gap cut for the dot if one shows.
        let dot = dotColor == nil ? nil : image.map { GlyphBadge.dotFrame(in: self, image: $0) }
        ring?.layout(bounds: bounds, flipped: isFlipped, dot: dot)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        ring?.colour(effectiveAppearance)
    }

    private func update() {
        var now = Look.idle
        var callOn = false
        var idle = VoiceCallBackLook.Idle.plain
        var nextDownload = VoiceCallBackLook.Download.none
        var downloadTip: String?
        var finished = false
        if #available(macOS 26.0, *) {
            if let call = VoiceCall.current, call.state != .ended {
                callOn = true
                // Hidden, or out and unable to hide (a call waiting,
                // hearing stopped): a click shows it either way.
                let card = VoiceCallCard.onScreen
                let hidden = card.map { $0.hidden || !$0.hidable } ?? false
                now = switch call.state {
                case .paused: .paused(muted: call.muted, hidden: hidden, wake: call.wakeCall)
                case .ringing: .ringing(call.incoming?.sessionName ?? "a session")
                default: call.muted ? .muted(hidden: hidden) : .inCall(hidden: hidden)
                }
            } else {
                // A missed call (red) before a call-back waiting (blue,
                // the owner, 2026-12-13), before the plain phone.
                let missed = VoiceCallback.shared.missedCall
                let waiting = VoiceCallback.shared.waiting
                idle = VoiceCallBackLook.idle(missed: missed != nil, callBacks: waiting.count)
                switch idle {
                case .missed: now = .missed(missed?.sessionName ?? "a session")
                case .callBack: now = .callBack(VoiceCallBackLook.tooltip(sessions: waiting.map(\.name)))
                case .plain: break
                }
            }
            if ring != nil, VoiceCallBackLook.wearsDownload(callOn: callOn, idle: idle) {
                let phase = VoiceSetup.shared.phase
                nextDownload = Self.rounded(VoiceCallBackLook.download(phase, offered: true))
                downloadTip = VoiceCallBackLook.downloadTip(phase, offered: true)
                finished = phase == .ready
            }
        }
        ring?.show(nextDownload, finished: finished, appearance: effectiveAppearance)
        func click(_ hidden: Bool) -> String { hidden ? "Click to show the call" : "Click to hide the call" }
        let (symbol, dot, lookTip): (String, NSColor?, String) = switch now {
        // A voice's wave, not a phone (the owner, 2026-12-16): the button
        // is talking to the agent, and a phone read as calling someone.
        case .idle: ("waveform", nil, "Start Voice Call (\u{2303}\u{2318}T)")
        // A call-back waiting: the plain wave, a steady blue dot, and a
        // click calls the latest now.
        case .callBack(let tip): ("waveform", .systemBlue, tip)
        case .inCall(let hidden): ("waveform", .systemGreen, "In a voice call. \(click(hidden))")
        // Muted: Claude talks on and can't hear you; the card's mic unmutes.
        case .muted(let hidden): ("microphone.slash.fill", .systemOrange, "Muted, Claude can't hear you. \(click(hidden))")
        // Paused, the mic hears only the wake phrase; paused and muted, it
        // hears nothing, and only play or ⌃⌘P resumes.
        case .paused(let muted, let hidden, let wake): ("pause.fill", .systemOrange, muted
                                              ? "Paused and muted, the mic hears nothing. \(click(hidden))"
                                              : "Paused, the mic is on and listening for \u{201C}\(wake)\u{201D}. \(click(hidden))")
        case .ringing(let name): ("phone.arrow.down.left", .systemGreen, "Incoming call about \(name). Click to answer")
        case .missed(let name): ("phone.arrow.down.left", .systemRed, "Missed call about \(name). Click to call back")
        }
        let text = VoiceCallBackLook.withDownload(downloadTip, look: lookTip)
        // The download's "!" on the plain phone, with a call-back's dot or
        // not; made again only when the glyph changes, not with each count.
        let glyph = nextDownload == .failed ? "!" : symbol
        if glyph != shownGlyph {
            shownGlyph = glyph
            setGlyph(nextDownload == .failed ? VoiceDownloadRing.failedGlyph
                     : NSImage(systemSymbolName: symbol, accessibilityDescription: lookTip)?.withSymbolConfiguration(Chrome.glyph))
            needsLayout = true
        }
        if dotColor != dot {
            dotColor = dot
            needsLayout = true
        }
        if toolTip != text.tooltip {
            toolTip = text.tooltip
            setAccessibilityLabel(text.spoken)
        }
    }
    /// The symbol the glyph was last made from ("!" for the download's).
    private var shownGlyph = ""

    /// A count rounded to half a percent: the ring moves on that, not on
    /// every byte FluidAudio reports.
    private static func rounded(_ download: VoiceCallBackLook.Download) -> VoiceCallBackLook.Download {
        func half(_ fraction: Double) -> Double { (fraction * 200).rounded(.down) / 200 }
        return switch download {
        case .ring(let fraction?): .ring(half(fraction))
        case .paused(let fraction): .paused(half(fraction))
        case .ring(nil), .none, .failed: download
        }
    }
}

// MARK: - Keeping the rows current

/// Keeps the three rows in step with the models: the session's name, the side
/// column's tabs, what the session is running. The rows only draw; this is
/// where they learn what to draw and what their clicks mean.
@MainActor
final class TitleBarController: NSObject, NSPopoverDelegate {
    let sidebarBar = SidebarBar()
    /// The main row's and the side column's rows: a split's row like any
    /// other (`PaneBar`), wired where the tree is built (`MainAreaController`).
    let mainBar = PaneBar(region: .main)
    let sideBar = PaneBar(region: .side)
    /// The sidebar toggle and the arrows at one end of the titlebar, the
    /// session's controls at the other, over every row.
    let windowControls = WindowControls()

    private let manager: SessionManager
    /// The window these rows are in: its session's name, tabs and jobs.
    private let home: SessionWindow
    private let git: GitPanelModel
    private let processes: ProcessMonitor
    private var runningPopover: NSPopover?

    init(manager: SessionManager, home: SessionWindow, git: GitPanelModel, processes: ProcessMonitor) {
        self.manager = manager
        self.home = home
        self.git = git
        self.processes = processes
        super.init()

        windowControls.running.target = self
        windowControls.running.action = #selector(openRunningJobs(_:))
        windowControls.more.target = self
        windowControls.more.action = #selector(presentSessionMenu(_:))
    }

    func start() {
        observeColumn()
        observeProcesses()
        observeHistory()
        observeWaiting()
    }

    // MARK: The sidebar's toggle

    private func observeWaiting() {
        withObservationTracking {
            windowControls.waiting = manager.attentionBehindSidebar(of: home)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeWaiting() }
        }
    }

    // MARK: Back and Forward

    private func observeHistory() {
        withObservationTracking {
            let back = manager.canGoBack, forward = manager.canGoForward
            windowControls.history.update(canGoBack: back, canGoForward: forward)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeHistory() }
        }
    }

    // MARK: Side column

    private func observeColumn() {
        withObservationTracking {
            syncColumn()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeColumn() }
        }
    }

    private func syncColumn() {
        let session = home.selected
        func item(_ tab: SideTab) -> SideTabStrip.Item { Self.stripItem(for: tab, in: session) }
        sideBar.strip.update(items: git.tabs.map(item), active: git.activeTab)
        mainBar.strip.update(items: git.mainTabs.map(item), active: git.activeMainTab ?? .session)
    }

    /// A tab as a row shows it: its title and glyph.
    static func stripItem(for tab: SideTab, in session: Session?) -> SideTabStrip.Item {
        switch tab {
        case .pane(let pane):
            return .init(tab: tab, title: pane.title, symbol: pane.symbol)
        case .terminal(let id):
            let raw = session?.sideTerminalTitles[id]
            return .init(tab: tab, title: terminalTitle(raw), symbol: "apple.terminal",
                         detail: terminalDetail(raw))
        case .file(let path):
            let url = URL(fileURLWithPath: path)
            let symbol = ["md", "markdown"].contains(url.pathExtension.lowercased())
                ? "doc.richtext" : "doc.text"
            return .init(tab: tab, title: url.lastPathComponent, symbol: symbol,
                         detail: (path as NSString).abbreviatingWithTildeInPath,
                         isPreview: session?.peekTab == tab)
        case .browser(let id):
            // The page's title once it has one, where it is until then.
            let page = BrowserTabs.shared.existingPage(for: id)
            let address = page?.location ?? session?.browserAddresses[id].flatMap(URL.init(string:))
            // A page not made yet (a restored tab never shown): a file by
            // its name, as its page will call it.
            let title = page?.tabTitle
                ?? address.map { $0.isFileURL ? $0.lastPathComponent : BrowserAddress.short($0) }
                ?? "New Tab"
            return .init(tab: tab, title: title, symbol: "globe",
                         detail: address?.absoluteString)
        case .blank:
            return .init(tab: tab, title: "New Tab", symbol: "plus.square.dashed")
        case .session:
            // The session's own terminal, by the session's name.
            let name = session.map { SessionName.leaf(of: $0.name) } ?? "Terminal"
            return .init(tab: tab, title: name, symbol: "terminal", pinned: true,
                         detail: session?.cwd.map { ($0 as NSString).abbreviatingWithTildeInPath })
        }
    }

    /// What a tab's hover card shows of it: a terminal's last lines, the top of
    /// a file, a page as it last looked. Read now, when the card opens.
    static func preview(for tab: SideTab, in session: Session?) -> TabPreview? {
        switch tab {
        case .terminal(let id):
            return .terminal(session?.sideSurfaces[id]?.activeScreenTail(maxBytes: 4096))
        case .session:
            return .terminal(session?.surfaceView?.activeScreenTail(maxBytes: 4096))
        case .file(let path):
            return .file(at: path)
        case .browser(let id):
            return BrowserTabs.shared.existingPage(for: id)?.previewSnapshot().map(TabPreview.image)
        case .pane, .blank:
            return nil
        }
    }

    /// What a hover card says about a terminal: its folder in full, or the
    /// program it's running, when that's what the tab shortened.
    static func terminalDetail(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
        if let colon = raw.lastIndex(of: ":"), raw[..<colon].contains("@") {
            return String(raw[raw.index(after: colon)...])
        }
        return raw == terminalTitle(raw) ? nil : raw
    }

    /// What a shell titled itself, trimmed to what fits on a tab. Shells title a
    /// terminal `user@host:path`, and the path's last component is the part
    /// that tells two terminals apart.
    static func terminalTitle(_ raw: String?) -> String {
        guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else {
            return "Terminal"
        }
        if let colon = raw.lastIndex(of: ":"), raw[..<colon].contains("@") {
            let path = String(raw[raw.index(after: colon)...])
            let leaf = (path as NSString).lastPathComponent
            return leaf.isEmpty ? path : leaf
        }
        return raw
    }

    /// The session's "…": its own actions, as ChatGPT's menu is the
    /// conversation's. It is the sidebar row's menu (SessionActions), so the
    /// two always agree, and it is here for when the sidebar is hidden.
    @objc private func presentSessionMenu(_ sender: NSView) {
        guard let session = home.selected else { return }
        let menu = NSMenu()
        menu.autoenablesItems = false

        // The session's own menu, the one its sidebar row has, and nothing
        // else: what opens in a split is in that split's "+", and a new
        // split is the two buttons beside this one.
        let actions = SessionActions.menu(for: session, manager: manager)
        for item in actions.items {
            actions.removeItem(item)
            menu.addItem(item)
        }

        let x = sender.bounds.width - menu.size.width
        menu.popUp(positioning: nil, at: NSPoint(x: x, y: sender.bounds.height + 4), in: sender)
    }

    private static func setGlyph(_ symbol: String, on item: NSMenuItem) {
        item.setGlyph(symbol)
    }

    // MARK: Running jobs

    /// What the selected session is running, and anything it started that has
    /// already left. Leftovers nobody owns are not in it: they would put the
    /// pill in every session, which is the thing this scoping exists to stop.
    private var runningSnapshot: RunningJobsSnapshot {
        guard let id = home.selectedID else { return .empty }
        return processes.snapshot.scoped(to: id)
    }

    private func observeProcesses() {
        withObservationTracking {
            windowControls.running.show(runningSnapshot)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.processes.updateActivityAssertion()
                self.observeProcesses()
            }
        }
    }

    @objc private func openRunningJobs(_ sender: NSButton) {
        guard runningPopover == nil, let session = home.selectedID else { return }
        // Scan before showing, not after: NSPopover sizes itself to the content
        // it is handed at presentation.
        processes.refresh()
        Telemetry.capture(.processesShown(
            jobs: CountBucket(processes.snapshot.work.count),
            orphans: CountBucket(processes.snapshot.orphans.count)))
        let popover = NSPopover()
        popover.behavior = .transient
        let list = RunningJobsList(
            monitor: processes, session: session,
            openInTab: { [weak self] url in
                self?.git.showInBrowser(url, elsewhere: NSApp.currentEvent?.modifierFlags.contains(.option) ?? false)
            },
            dismiss: { [weak self] in self?.runningPopover?.performClose(nil) })
        let host = NSHostingController(rootView: list)
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.delegate = self
        runningPopover = popover
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .maxY)
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        Task { @MainActor in
            self.runningPopover = nil
            self.windowControls.running.show(self.runningSnapshot)
        }
    }
}
