import AppKit

// The chrome's vocabulary: the palette, the metrics every control shares, how
// things move, and the small views the titlebar rows and tab strips are built
// from. Kept apart from the rows themselves (TitleBars.swift), which know about
// sessions, git and running jobs; these know about nothing but drawing, which
// is also what lets the tab strip be tested on its own (TabStripTests).

@MainActor
enum Chrome {
    /// How tall the titlebar row is. Measured from the real window at launch
    /// (see AppDelegate), because it is the system's number, not ours: it is
    /// what centres the traffic lights, and our rows have to match it.
    static var titlebarHeight: CGFloat = 40
    /// Room kept clear at the window's leading edge for the traffic lights.
    static let trafficLightInset: CGFloat = 78

    // One set of numbers for every control in the rows, so a tab and a button
    // beside it are the same height, the same roundness and the same glyph:
    // the difference between a row that looks designed and one that looks
    // assembled is mostly that nothing in it is two points off anything else.

    /// The height of a tab, and the size of every glyph button beside one.
    static let controlSize: CGFloat = 28
    /// The corner radius of a tab, and of a button's hover and selected fill.
    static let controlRadius: CGFloat = 8
    /// Every glyph in the rows: tab icons and buttons alike. A point over the
    /// 13pt titles, so a glyph holds its own beside the text instead of
    /// reading as a bullet.
    static let glyph = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
    /// Glyphs in the rows' menus, sized to the menu's own 13pt text.
    static let menuGlyph = NSImage.SymbolConfiguration(pointSize: 13, weight: .regular)

    /// The titlebar band: the frame the pages sit in. Clear, so the window's
    /// vibrancy shows through it (see `BackdropController`).
    static let band = NSColor.clear
    /// The session list: the same vibrancy, washed a step lighter in light mode
    /// so the list reads as its own surface under the band, as ChatGPT's does.
    static let sidebar = NSColor(name: nil) { appearance in
        isDark(appearance) ? .white.withAlphaComponent(0.02) : .white.withAlphaComponent(0.35)
    }
    /// The pages: the terminal, and the side column's tabs.
    static let content = dynamic(light: 0xFFFFFF, dark: 0x1F1F1F)
    /// Behind a PDF's pages: a light grey in light mode, so white paper
    /// stands out from it (on the page's own white it did not); the page's
    /// colour in dark, where white paper stands out already.
    static let pageBackdrop = dynamic(light: 0xF2F2F2, dark: 0x1F1F1F)
    /// The tab in front: the page's own colour in light mode, lifted in dark,
    /// where "the same colour as the page" disappears into it.
    static let raised = dynamic(light: 0xFFFFFF, dark: 0x2E2E2E)
    /// The tab in front of a titlebar row, which sits on the window's
    /// vibrancy rather than on a page: the sidebar's selected pill (label
    /// colour at 8%, `SidebarOutlineView.pillAlpha`), so the wallpaper tints
    /// it the way it tints the rest of the band and the two selections match.
    /// An opaque tab there read as a hole in the glass.
    static let raisedOnBand = NSColor(name: nil) { appearance in
        isDark(appearance) ? .white.withAlphaComponent(0.08) : .black.withAlphaComponent(0.08)
    }
    /// The sidebar's section headers (folders, Pinned, Sessions): between the
    /// tertiary label grey, which was too faint to read on the glass (2.2:1
    /// in dark, 1.9:1 in light), and the secondary, which was too close to
    /// the rows under it. Chosen by eye on 2026-11-19.
    static let sectionHeader = NSColor(name: nil) { appearance in
        isDark(appearance) ? .white.withAlphaComponent(0.45) : .black.withAlphaComponent(0.38)
    }
    static let hairline = NSColor(name: nil) { appearance in
        isDark(appearance) ? .white.withAlphaComponent(0.08) : .black.withAlphaComponent(0.07)
    }
    static let hairlineStrong = NSColor(name: nil) { appearance in
        isDark(appearance) ? .white.withAlphaComponent(0.12) : .black.withAlphaComponent(0.10)
    }
    /// The bottom strip's tab row: a faint band on the page, so the tab in
    /// front can be raised off it.
    static let stripBand = NSColor(name: nil) { appearance in
        isDark(appearance) ? .white.withAlphaComponent(0.04) : .black.withAlphaComponent(0.03)
    }
    static let hoverFill = NSColor(name: nil) { appearance in
        isDark(appearance) ? .white.withAlphaComponent(0.07) : .black.withAlphaComponent(0.05)
    }
    static let selectedFill = NSColor(name: nil) { appearance in
        isDark(appearance) ? .white.withAlphaComponent(0.11) : .black.withAlphaComponent(0.07)
    }

    // Text and glyphs on a fill over the glass, at DESIGN.md's strengths
    // (`foreground`, `sidebar-accent-foreground`, `sidebar-primary-foreground`,
    // `sidebar-ring`). Not the system's label colours: inside the window's
    // glass a view's appearance is the vibrant one, where the secondary and
    // tertiary label colours are opaque greys made to be blended with the
    // glass (vibrant dark: 49% and 25% grey, measured 2026-11-29). Drawn
    // plainly on a fill, the tertiary came out darker than the fill under it
    // and could not be read: the keys in mark-up's note bar. A test window
    // with no glass draws them right, so a render there does not show it.
    static let textOnGlass = tone(dark: 0.90, light: 0.70)
    static let glyphOnGlass = tone(dark: 0.66, light: 0.55)
    static let faintOnGlass = tone(dark: 0.35, light: 0.275)
    static let disabledOnGlass = tone(dark: 0.18, light: 0.14)

    private static func tone(dark: CGFloat, light: CGFloat) -> NSColor {
        NSColor(name: nil) { appearance in
            isDark(appearance) ? .white.withAlphaComponent(dark) : .black.withAlphaComponent(light)
        }
    }

    private static func isDark(_ appearance: NSAppearance) -> Bool {
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: nil) { appearance in
            let value = isDark(appearance) ? dark : light
            return NSColor(srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
                           green: CGFloat((value >> 8) & 0xFF) / 255,
                           blue: CGFloat(value & 0xFF) / 255, alpha: 1)
        }
    }
}

// MARK: - Motion

/// How panes move: one curve and two durations for everything that slides.
///
/// The curve is the ChatGPT app's (`cubic-bezier(.23, 1, .32, 1)`, a quick
/// ease-out): most of the distance early, then a long gentle settle, which
/// reads as responsive rather than as something you wait for. Opening takes a
/// little longer than closing, as in ChatGPT, where closing is instant: putting
/// something away shouldn't make you watch it go.
@MainActor
enum Motion {
    static let opening: TimeInterval = 0.26
    static let closing: TimeInterval = 0.18
    static let tabs: TimeInterval = 0.18
    static let curve = CAMediaTimingFunction(controlPoints: 0.23, 1, 0.32, 1)
}

// MARK: - Building blocks

/// A view filled with one (dynamic) colour, resolved against its own appearance
/// so it follows light and dark.
class FilledView: NSView {
    var color: NSColor {
        didSet { needsDisplay = true }
    }

    init(color: NSColor) {
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = color.cgColor
        }
    }
}

/// A borderless glyph button that fills lightly under the pointer, and stays
/// filled while it stands for something that's on (`isSelected`).
@MainActor
class HoverFillButton: NSButton {
    var isSelected = false {
        didSet { if isSelected != oldValue { needsDisplay = true } }
    }
    private var hovering = false {
        didSet { if hovering != oldValue { needsDisplay = true } }
    }
    private var trackingArea: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        imagePosition = .imageOnly
        contentTintColor = .secondaryLabelColor
        refusesFirstResponder = true
    }
    convenience init() { self.init(frame: .zero) }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// A glyph button for a titlebar row.
    static func glyph(_ symbol: String, _ description: String) -> HoverFillButton {
        let button = HoverFillButton()
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: description)?
            .withSymbolConfiguration(Chrome.glyph)
        button.toolTip = description
        button.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: Chrome.controlSize),
            button.heightAnchor.constraint(equalToConstant: Chrome.controlSize),
        ])
        return button
    }

    /// None. A borderless NSButton reports insets around its content, and Auto
    /// Layout sizes the rect *inside* them: a button constrained to 28pt came
    /// out 32pt tall, its fill four points taller than the tab beside it.
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateTrackingAreas()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, whenHovers, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
        dropStaleHover()
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    /// A button that moves out from under a pointer that is standing still
    /// is sent no `mouseExited`: its hover stayed lit until the pointer next
    /// crossed it. A row's Split Right does exactly that to itself (the
    /// click halves its split, and the row's end goes with it), which is
    /// how the owner found it: "the hover hangs, the background stays
    /// visible". So the hover is checked against where the pointer really
    /// is: after the button's own action, once what it changed has been
    /// laid out, and whenever its tracking areas are rebuilt.
    #if DEBUG
    /// For `SplitProbe`: light the hover as a pointer coming in would, and
    /// read it back, to check that a click which moves the button puts it
    /// out again.
    func probeEnter() { hovering = true }
    var probeHoverIsLit: Bool { hovering }
    #endif

    private func dropStaleHover() {
        guard hovering else { return }
        guard let window, !isHiddenOrHasHiddenAncestor,
              bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) else {
            hovering = false
            return
        }
    }

    override func sendAction(_ action: Selector?, to target: Any?) -> Bool {
        let sent = super.sendAction(action, to: target)
        // Now, a turn later (the rows follow the model a turn behind), and
        // after a slide (0.26s) would have landed.
        for delay in [0, 0.1, 0.4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.dropStaleHover() }
        }
        return sent
    }

    override func draw(_ dirtyRect: NSRect) {
        let fill: NSColor? = isHighlighted ? Chrome.selectedFill
            : isSelected ? Chrome.selectedFill
            : hovering ? Chrome.hoverFill : nil
        if let fill {
            fill.setFill()
            // A full-size button rounds like a tab; a small one (a tab's ×)
            // is a circle.
            let radius = bounds.height >= Chrome.controlSize ? Chrome.controlRadius : bounds.height / 2
            NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        }
        super.draw(dirtyRect)
    }

    override var mouseDownCanMoveWindow: Bool { false }
}

/// A label that takes no clicks, so a press on the session's name falls
/// through to the row and moves the window, as a title does.
final class PassthroughLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The hairline between groups of titlebar controls, as ChatGPT sets its panel
/// toggle apart from the conversation's own buttons.
@MainActor
final class ToolbarDivider: FilledView {
    init() {
        super.init(color: Chrome.hairlineStrong)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 1),
            heightAnchor.constraint(equalToConstant: 16),
        ])
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }
}

extension NSView {
    /// The view as it's drawn now: the ghost of a dragged tab, and the tab a
    /// preview window dragged back in would become (SideTabStrip.picture).
    func snapshot() -> NSImage? {
        guard let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        cacheDisplay(in: bounds, to: rep)
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
        return image
    }
}

extension NSView {
    /// When a button hears the pointer: with its app in front, or always on
    /// a panel that never makes its app the front one (the glass over the
    /// screen), where nothing lit.
    var whenHovers: NSTrackingArea.Options {
        window?.styleMask.contains(.nonactivatingPanel) == true ? .activeAlways : .activeInActiveApp
    }
}
