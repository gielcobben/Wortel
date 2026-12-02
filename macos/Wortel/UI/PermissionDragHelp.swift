import AppKit
import OSLog

/// A grant that only happens in a list in System Settings, made a drag:
/// System Settings is opened at the list, and a small card of Wortel's sits
/// at the foot of its window, the app's icon and "Drag Wortel into the top
/// list" over the heading of that list. The heading, because the pane can have more than one list (Screen
/// Recording's has a second, for audio only). The whole card is the
/// handle. Without it, the way in is finding Wortel through the list's +
/// button. Used for Screen Recording (`ScreenMarkup`), which macOS asks
/// about once and never again.
///
/// The card waits for System Settings' window (a cold start has been seen
/// to take seconds) and appears with it, under the list's column, then
/// follows the window. A card up before the window was a card about a list
/// that was not there (the owner, 2026-12-02). It goes when the grant is
/// on, on its ×, or when System Settings' window closes or the app quits:
/// closing the window does not quit System Settings, and a card left over
/// the desk was about nothing. Finding the window
/// takes no permission: the window server gives every window's frame and
/// owner to anyone, and only a title needs Screen Recording.
///
/// One press once showed no card (2026-12-02), with nothing kept to say
/// why. The likely case: System Settings still running with its window
/// closed, which a request for the pane does not always bring back. So a
/// pane with no window a moment after the request is asked for again, and
/// every step is logged at a level macOS keeps:
/// `log show --predicate 'category == "permission-card"'`.
///
/// The card says in words that programs in Wortel's terminals get the grant
/// too. It was only a tooltip for a day, and a panel of an app that is not
/// active shows none.
///
/// Built after PermissionFlow (MIT, github.com/jaywcjlove/PermissionFlow),
/// which found the two things that make the drop take: the drag carries
/// the app as Finder's would (a file URL, a filename list and the path),
/// and the card lets the pointer through while the drag is on, so a card
/// over the list does not swallow the drop.
@MainActor
final class PermissionDragHelp {
    static let shared = PermissionDragHelp()
    private static let log = Logger(subsystem: "com.gielcobben.Wortel", category: "permission-card")

    private var panel: PermissionDragPanel?
    private var timer: Timer?
    private var granted: () -> Bool = { false }
    /// When System Settings was asked to open.
    private var opened = Date.distantPast
    /// Its window was found: from then on, the window going ends it.
    private var seen = false
    /// When the window was last missing since it was seen, which a moment
    /// of is not its closing.
    private var missing: Date?
    private var pane: URL?
    /// The pane was asked for again, once, for want of a window.
    private var askedAgain = false

    private init() {}

    /// Opens `pane` and shows the card with its window until `granted` says
    /// yes. `list` is the heading over the list to drag into, as System
    /// Settings words it; `cost` is the card's last line: what else the grant
    /// gives. Shown again while up, it opens the pane again.
    func show(pane: URL, list: String, cost: String, granted: @escaping () -> Bool) {
        self.granted = granted
        self.pane = pane
        opened = Date()
        askedAgain = false
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences")
            .contains { !$0.isTerminated }
        Self.log.notice("asked for the pane, System Settings \(running ? "running" : "not running", privacy: .public), card \(self.panel == nil ? "new" : "already up", privacy: .public)")
        NSWorkspace.shared.open(pane)
        guard panel == nil else { return }
        let name = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Wortel"
        let card = PermissionDragCard(app: Bundle.main.bundleURL, name: name, list: list, cost: cost,
                                      close: { [weak self] in self?.close(because: "×") })
        let panel = PermissionDragPanel(card: card)
        card.onDrag = { [weak panel] dragging in panel?.ignoresMouseEvents = dragging }
        // A drop the list took is the grant given: System Settings then asks
        // to quit and reopen Wortel, and until it is, Wortel cannot see the
        // grant, so the card would wait over that question for nothing.
        card.onDropped = { [weak self] point in
            // Taken by something else (the Desktop copies the app, a
            // terminal types its path): the grant is still to be given.
            guard let app = Self.settings, Self.window(of: app.processIdentifier)?.contains(point) == true
            else { return }
            self?.close(because: "dropped in the list")
        }
        card.onClick = { [weak self] in self?.bringSettingsForward() }
        self.panel = panel
        seen = false
        missing = nil
        let timer = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick()
    }

    /// A click on the card, not a drag: System Settings to the front, at
    /// the pane, when other windows have come over it (the card floats over
    /// them all). Through the pane's URL and not `activate`: Wortel is not
    /// the active app, and since macOS 14 an app that is not may not hand
    /// the front to another.
    private func bringSettingsForward() {
        guard let pane else { return }
        Self.log.notice("card clicked, System Settings brought forward")
        NSWorkspace.shared.open(pane)
    }

    func close() { close(because: "closed") }

    private func close(because reason: String) {
        if panel != nil { Self.log.notice("card gone: \(reason, privacy: .public)") }
        timer?.invalidate()
        timer = nil
        guard let panel else { return }
        self.panel = nil
        panel.orderOut(nil)
    }

    private func tick() {
        guard let panel else { return }
        if granted() { return close(because: "granted") }
        guard let app = Self.settings else {
            // Quit, or still starting.
            if seen { close(because: "System Settings quit") }
            else if Date().timeIntervalSince(opened) > 20 { close(because: "System Settings never started") }
            return
        }
        // Mid-drag the card stays put: moving it would move the drag's start.
        guard !panel.ignoresMouseEvents else { return }
        // Hidden with ⌘H is not closed: the card waits out of sight.
        if app.isHidden {
            panel.orderOut(nil)
            return
        }
        guard let window = Self.window(of: app.processIdentifier) else {
            guard seen else {
                let waited = Date().timeIntervalSince(opened)
                if waited > 20 { return close(because: "no window came") }
                // Running and windowless: asked again, once.
                if waited > 1.5, !askedAgain, let pane {
                    askedAgain = true
                    Self.log.notice("no window yet, asking for the pane again")
                    NSWorkspace.shared.open(pane)
                }
                return
            }
            let since = missing ?? Date()
            missing = since
            if Date().timeIntervalSince(since) > 0.5 { close(because: "window closed") }
            return
        }
        missing = nil
        let size = panel.frame.size
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(window) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? window
        // Centred on the column right of System Settings' sidebar, where the
        // list is: under the window, or inside its foot when the screen
        // has no room under it.
        let list = window.minX + min(240, window.width * 0.32)
        var origin = CGPoint(x: (list + window.maxX) / 2 - size.width / 2, y: window.minY - size.height - 10)
        if origin.y < visible.minY + 8 { origin.y = window.minY + 20 }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
        guard !panel.isVisible else { return }
        let first = !seen
        seen = true
        if first {
            Self.log.notice("card shown after \(Date().timeIntervalSince(self.opened), format: .fixed(precision: 1), privacy: .public)s")
        }
        panel.alphaValue = first ? 0 : 1
        panel.orderFrontRegardless()
        guard first else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : Motion.opening
            context.timingFunction = Motion.curve
            panel.animator().alphaValue = 1
        }
    }

    private static var settings: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences")
            .first { !$0.isTerminated }
    }

    /// System Settings' main window, in AppKit's coordinates: its largest.
    /// Not its front one: the "Quit & Reopen" alert after a grant is a
    /// window of its own over the main one, and the card sat on it.
    private static func window(of pid: pid_t) -> CGRect? {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                             kCGNullWindowID) as? [[String: Any]] ?? []
        var largest: CGRect?
        for info in all {
            guard (info[kCGWindowOwnerPID as String] as? Int) == Int(pid),
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = info[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  rect.width > 200, rect.height > 200 else { continue }
            if let largest, largest.width * largest.height >= rect.width * rect.height { continue }
            largest = rect
        }
        guard let rect = largest else { return nil }
        // The window server's y runs down from the top of the first screen.
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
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
        // Up while Wortel is hidden, and showing it must not unhide the rest.
        canHide = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        contentView = card
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// The app's icon, "Drag Wortel into the top list" over "under Screen &
/// System Audio Recording", ×, and below them what else the grant gives. On the command palette's material, with the
/// corners of System Settings' own list boxes. The whole card but the × is
/// the handle, and the drag carries the app itself.
private final class PermissionDragCard: NSView, NSDraggingSource {
    /// A drag began (true) or ended.
    var onDrag: (Bool) -> Void = { _ in }
    /// Pressed and let go without a drag.
    var onClick: () -> Void = {}
    /// A drag ended on something that took it.
    var onDropped: (CGPoint) -> Void = { _ in }
    private let app: URL
    private let close: () -> Void
    private let shut = HoverFillButton.glyph("xmark", "Close")
    private var down: CGPoint?

    init(app: URL, name: String, list: String, cost: String, close: @escaping () -> Void) {
        self.app = app
        self.close = close
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        let material = NSVisualEffectView()
        material.material = .popover
        material.blendingMode = .behindWindow
        material.state = .active
        let icon = NSImageView(image: NSWorkspace.shared.icon(forFile: app.path))
        icon.imageScaling = .scaleProportionallyUpOrDown
        let heading = NSTextField(labelWithString: "Drag \(name) into the top list")
        heading.font = .systemFont(ofSize: 13)
        heading.textColor = .labelColor
        let line = NSTextField(labelWithString: "under \(list)")
        line.font = .systemFont(ofSize: 12)
        line.textColor = .secondaryLabelColor
        let also = NSTextField(wrappingLabelWithString: cost)
        also.font = .systemFont(ofSize: 11)
        also.textColor = .secondaryLabelColor
        also.preferredMaxLayoutWidth = 280
        also.setContentCompressionResistancePriority(.required, for: .vertical)
        also.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        shut.target = self
        shut.action = #selector(closeClicked)

        for view in [material, icon, heading, line, also, shut] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            material.leadingAnchor.constraint(equalTo: leadingAnchor),
            material.trailingAnchor.constraint(equalTo: trailingAnchor),
            material.topAnchor.constraint(equalTo: topAnchor),
            material.bottomAnchor.constraint(equalTo: bottomAnchor),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            icon.centerYAnchor.constraint(equalTo: topAnchor, constant: 30),
            icon.widthAnchor.constraint(equalToConstant: 36),
            icon.heightAnchor.constraint(equalToConstant: 36),
            heading.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 10),
            heading.bottomAnchor.constraint(equalTo: topAnchor, constant: 31),
            line.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            line.topAnchor.constraint(equalTo: topAnchor, constant: 32),
            also.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            also.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            also.topAnchor.constraint(equalTo: line.bottomAnchor, constant: 6),
            also.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
            shut.leadingAnchor.constraint(greaterThanOrEqualTo: heading.trailingAnchor, constant: 12),
            shut.leadingAnchor.constraint(greaterThanOrEqualTo: line.trailingAnchor, constant: 12),
            shut.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),
            shut.centerYAnchor.constraint(equalTo: topAnchor, constant: 30),
        ])
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    @objc private func closeClicked() { close() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard frame.contains(point) else { return nil }
        return shut.frame.contains(convert(point, from: superview)) ? shut : self
    }
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
        addCursorRect(shut.frame, cursor: .arrow)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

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

    override func mouseUp(with event: NSEvent) {
        // `down` is cleared when a drag begins: still set, it was a click.
        if down != nil { onClick() }
        down = nil
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }
    func ignoreModifierKeys(for session: NSDraggingSession) -> Bool { true }
    func draggingSession(_ session: NSDraggingSession, willBeginAt screenPoint: NSPoint) { onDrag(true) }
    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        onDrag(false)
        if !operation.isEmpty { onDropped(screenPoint) }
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
