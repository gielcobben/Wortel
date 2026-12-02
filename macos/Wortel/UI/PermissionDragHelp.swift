import AppKit

/// A grant that only happens in a list in System Settings, made a drag:
/// System Settings is opened at the list, and a small card of Wortel's sits
/// under its window with a row like the list's own (Wortel's icon and name,
/// and a hand that says drag) to drag into it, as the ChatGPT app does for
/// its own. Without it, the way in is finding Wortel through the list's +
/// button. Used for Screen Recording (`ScreenMarkup`), which macOS asks
/// about once and never again.
///
/// The card is up at once, by the pointer's screen, because System Settings
/// can take seconds to open; it moves under the window when there is one,
/// and follows it. It goes when the grant is on, on its ×, or when System
/// Settings quits. A missing window is no reason to go: one being opened,
/// minimised or swapping panes is not there for a moment. Finding the
/// window takes no permission: the window server gives every window's frame
/// and owner to anyone, and only a title needs Screen Recording.
///
/// Built after PermissionFlow (MIT, github.com/jaywcjlove/PermissionFlow),
/// which found the two things that make the drop take: the drag carries
/// the app as Finder's would (a file URL, a filename list and the path),
/// and the card lets the pointer through while the drag is on, so a card
/// over the list does not swallow the drop.
@MainActor
final class PermissionDragHelp {
    static let shared = PermissionDragHelp()

    private var panel: PermissionDragPanel?
    private var timer: Timer?
    private var granted: () -> Bool = { false }
    /// When System Settings was asked to open: until a while after, its not
    /// running yet is no reason to go.
    private var opened = Date.distantPast

    private init() {}

    /// Opens `pane` and shows the card until `granted` says yes. Shown again
    /// while up, it opens the pane again.
    func show(pane: URL, permission: String, detail: String, granted: @escaping () -> Bool) {
        self.granted = granted
        opened = Date()
        NSWorkspace.shared.open(pane)
        guard panel == nil else { return }
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Wortel"
        let card = PermissionDragCard(
            title: "Drag \(name) to the list above to allow \(permission).",
            detail: detail, app: Bundle.main.bundleURL, name: name,
            close: { [weak self] in self?.close() })
        let panel = PermissionDragPanel(card: card)
        card.onDrag = { [weak panel] dragging in panel?.ignoresMouseEvents = dragging }
        self.panel = panel
        // Until the window is found: low in the middle of the pointer's screen.
        let mouse = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main {
            let visible = screen.visibleFrame
            panel.setFrameOrigin(CGPoint(x: visible.midX - panel.frame.width / 2, y: visible.minY + 96))
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : Motion.opening
            context.timingFunction = Motion.curve
            panel.animator().alphaValue = 1
        }
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    func close() {
        timer?.invalidate()
        timer = nil
        guard let panel else { return }
        self.panel = nil
        panel.orderOut(nil)
    }

    private func tick() {
        guard let panel else { return }
        if granted() { return close() }
        guard let app = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.systempreferences").first, !app.isTerminated else {
            // Quit, or not up yet: a cold start of System Settings has been
            // seen to take seconds.
            if Date().timeIntervalSince(opened) > 15 { close() }
            return
        }
        // Mid-drag the card stays put: moving it would move the drag's start.
        guard !panel.ignoresMouseEvents, let window = Self.window(of: app.processIdentifier) else { return }
        let size = panel.frame.size
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(window) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? window
        // Under the window, its middle on the window's; inside its bottom
        // edge when there is no room under it.
        var origin = CGPoint(x: window.midX - size.width / 2, y: window.minY - size.height - 12)
        if origin.y < visible.minY + 8 { origin.y = window.minY + 16 }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
    }

    /// System Settings' front window, in AppKit's coordinates.
    private static func window(of pid: pid_t) -> CGRect? {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                             kCGNullWindowID) as? [[String: Any]] ?? []
        for info in all {
            guard (info[kCGWindowOwnerPID as String] as? Int) == Int(pid),
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  rect.width > 200, rect.height > 200 else { continue }
            // The window server's y runs down from the top of the first screen.
            let top = NSScreen.screens.first?.frame.maxY ?? 0
            return CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
        }
        return nil
    }
}

/// The card's window: over System Settings without taking the front from
/// it, so the list stays where the drag goes.
private final class PermissionDragPanel: NSPanel {
    init(card: PermissionDragCard) {
        card.layoutSubtreeIfNeeded()
        let size = card.fittingSize
        super.init(contentRect: CGRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .floating
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        contentView = card
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// What to do, the row to drag, and what it costs: on the command palette's
/// card (the popover material, 16pt corners), as the note bar is.
private final class PermissionDragCard: NSView {
    private static let corner: CGFloat = 16
    private static let width: CGFloat = 360

    /// A drag of the row began (true) or ended.
    var onDrag: (Bool) -> Void = { _ in }
    private let close: () -> Void

    init(title: String, detail: String, app: URL, name: String, close: @escaping () -> Void) {
        self.close = close
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Self.corner
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        let material = NSVisualEffectView()
        material.material = .popover
        material.blendingMode = .behindWindow
        material.state = .active

        let arrow = NSImageView(image: NSImage(systemSymbolName: "arrow.up", accessibilityDescription: nil)?
            .withSymbolConfiguration(Chrome.glyph) ?? NSImage())
        arrow.contentTintColor = .secondaryLabelColor
        let heading = NSTextField(wrappingLabelWithString: title)
        heading.font = .systemFont(ofSize: 13)
        heading.textColor = .labelColor
        let shut = HoverFillButton.glyph("xmark", "Close")
        shut.target = self
        shut.action = #selector(closeClicked)

        let row = AppDragRow(app: app, name: name)
        row.onDrag = { [weak self] in self?.onDrag($0) }

        let line = NSTextField(wrappingLabelWithString: detail)
        line.font = .systemFont(ofSize: 12)
        line.textColor = .secondaryLabelColor

        for view in [material, arrow, heading, shut, row, line] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        heading.setContentCompressionResistancePriority(.required, for: .vertical)
        line.setContentCompressionResistancePriority(.required, for: .vertical)
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.width),
            material.leadingAnchor.constraint(equalTo: leadingAnchor),
            material.trailingAnchor.constraint(equalTo: trailingAnchor),
            material.topAnchor.constraint(equalTo: topAnchor),
            material.bottomAnchor.constraint(equalTo: bottomAnchor),

            arrow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            arrow.widthAnchor.constraint(equalToConstant: 16),
            arrow.firstBaselineAnchor.constraint(equalTo: heading.firstBaselineAnchor),
            heading.leadingAnchor.constraint(equalTo: arrow.trailingAnchor, constant: 6),
            heading.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            heading.trailingAnchor.constraint(equalTo: shut.leadingAnchor, constant: -8),
            shut.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            shut.topAnchor.constraint(equalTo: topAnchor, constant: 8),

            row.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            row.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 10),
            row.heightAnchor.constraint(equalToConstant: 48),

            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            line.topAnchor.constraint(equalTo: row.bottomAnchor, constant: 10),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -14),
        ])
        heading.preferredMaxLayoutWidth = Self.width - 14 - 14 - 6 - 8 - 28 - 8
        line.preferredMaxLayoutWidth = Self.width - 28
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    @objc private func closeClicked() { close() }
}

/// The app as a row like the ones in System Settings' list, its icon and
/// name, with a hand on the right that says it is to be dragged. The whole
/// row is the handle, and the drag carries the app itself.
private final class AppDragRow: NSView, NSDraggingSource {
    var onDrag: (Bool) -> Void = { _ in }
    private let app: URL
    private var down: CGPoint?
    private var hovering = false { didSet { needsDisplay = true } }

    init(app: URL, name: String) {
        self.app = app
        super.init(frame: .zero)
        let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: app.path))
        icon.imageScaling = .scaleProportionallyUpOrDown
        let label = NSTextField(labelWithString: name)
        label.font = .systemFont(ofSize: 13)
        label.textColor = .labelColor
        let hand = NSImageView(image: NSImage(systemSymbolName: "hand.draw", accessibilityDescription: nil)?
            .withSymbolConfiguration(Chrome.glyph) ?? NSImage())
        hand.contentTintColor = .secondaryLabelColor
        let drag = NSTextField(labelWithString: "Drag")
        drag.font = .systemFont(ofSize: 11)
        drag.textColor = .secondaryLabelColor
        for view in [icon, label, hand, drag] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 32),
            icon.heightAnchor.constraint(equalToConstant: 32),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
            drag.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            drag.centerYAnchor.constraint(equalTo: centerYAnchor),
            hand.trailingAnchor.constraint(equalTo: drag.leadingAnchor, constant: -4),
            hand.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        toolTip = "Drag \(name) to the list above"
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    // A list row's look: a lighter ground with a hairline, lifted on hover.
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        NSColor.textBackgroundColor.withAlphaComponent(hovering ? 0.9 : 0.6).setFill()
        shape.fill()
        Chrome.hairlineStrong.setStroke()
        shape.lineWidth = 1
        shape.stroke()
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func mouseDown(with event: NSEvent) {
        down = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = down else { return }
        let point = convert(event.locationInWindow, from: nil)
        guard hypot(point.x - start.x, point.y - start.y) > 4 else { return }
        down = nil
        let item = NSDraggingItem(pasteboardWriter: FinderLikeApp(url: app))
        let icon = NSWorkspace.shared.icon(forFile: app.path)
        icon.size = NSSize(width: 56, height: 56)
        item.setDraggingFrame(NSRect(x: point.x - 28, y: point.y - 28, width: 56, height: 56), contents: icon)
        let session = beginDraggingSession(with: [item], event: event, source: self)
        session.animatesToStartingPositionsOnCancelOrFail = true
        session.draggingFormation = .none
    }

    override func mouseUp(with event: NSEvent) { down = nil }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }
    func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) { onDrag(true) }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onDrag(false)
        hovering = false
    }
}

/// The app on the pasteboard the way a drag out of Finder puts it, which
/// System Settings' list takes more readily than a bare URL (PermissionFlow).
private final class FinderLikeApp: NSObject, NSPasteboardWriting {
    private let url: URL
    init(url: URL) { self.url = url }

    func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
        [.fileURL, .URL, NSPasteboard.PasteboardType("NSFilenamesPboardType"), .string]
    }

    func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
        switch type {
        case .fileURL, .URL: url.absoluteString
        case NSPasteboard.PasteboardType("NSFilenamesPboardType"): [url.path]
        case .string: url.path
        default: nil
        }
    }
}
