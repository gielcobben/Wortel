import AppKit

/// A grant that only happens in a list in System Settings, made a drag:
/// System Settings is opened at the list, and a small card of Wortel's sits
/// under its window with the app's icon to drag into it, as the ChatGPT app
/// does for its own. Without it, the way in is finding Wortel through the
/// list's + button. Used for Screen Recording (`ScreenMarkup`), which macOS
/// asks about once and never again.
///
/// The card follows the window while it moves and goes when the grant is
/// on, when its × is clicked, or when System Settings is closed. Finding the
/// window takes no permission: the window server gives every window's frame
/// and owner to anyone, and only a title needs Screen Recording.
@MainActor
final class PermissionDragHelp {
    static let shared = PermissionDragHelp()

    private var panel: NSPanel?
    private var timer: Timer?
    private var granted: () -> Bool = { false }
    /// When System Settings was asked to open: until a moment after, no
    /// window of it is no reason to go.
    private var opened = Date.distantPast

    private init() {}

    var isShowing: Bool { panel != nil }

    /// Opens `pane` and puts the card under System Settings' window until
    /// `granted` says yes. Shown again while up, it opens the pane again.
    func show(pane: URL, title: String, detail: String, granted: @escaping () -> Bool) {
        self.granted = granted
        opened = Date()
        NSWorkspace.shared.open(pane)
        guard panel == nil else { return }
        let panel = PermissionDragPanel(card: PermissionDragCard(title: title, detail: detail) { [weak self] in
            self?.close()
        })
        self.panel = panel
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
        guard let window = Self.settingsWindow() else {
            // Still opening, or closed: a card with nothing to drag into.
            if Date().timeIntervalSince(opened) > 5 { close() } else { panel.orderOut(nil) }
            return
        }
        let size = panel.frame.size
        let screen = NSScreen.screens.first(where: { $0.frame.intersects(window) }) ?? NSScreen.main
        let visible = screen?.visibleFrame ?? window
        // Under the window, its middle on the window's; inside its bottom
        // edge when there is no room under it.
        var origin = CGPoint(x: window.midX - size.width / 2, y: window.minY - size.height - 12)
        if origin.y < visible.minY { origin.y = window.minY + 16 }
        origin.x = min(max(origin.x, visible.minX + 8), visible.maxX - size.width - 8)
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
        if !panel.isVisible { panel.orderFrontRegardless() }
    }

    /// System Settings' front window, in AppKit's coordinates.
    private static func settingsWindow() -> CGRect? {
        guard let app = NSRunningApplication.runningApplications(
            withBundleIdentifier: "com.apple.systempreferences").first else { return nil }
        let pid = Int(app.processIdentifier)
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                             kCGNullWindowID) as? [[String: Any]] ?? []
        for info in all {
            guard (info[kCGWindowOwnerPID as String] as? Int) == pid,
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

/// The icon to drag, and what to do with it: the command palette's card (the
/// popover material, 16pt corners), as the note bar is.
private final class PermissionDragCard: NSView {
    private static let corner: CGFloat = 16

    init(title: String, detail: String, close: @escaping () -> Void) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Self.corner
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true

        let material = NSVisualEffectView()
        material.material = .popover
        material.blendingMode = .behindWindow
        material.state = .active
        material.translatesAutoresizingMaskIntoConstraints = false
        addSubview(material)

        let icon = AppIconDragSource()
        let heading = NSTextField(labelWithString: title)
        heading.font = .systemFont(ofSize: 13)
        heading.textColor = .labelColor
        let line = NSTextField(wrappingLabelWithString: detail)
        line.font = .systemFont(ofSize: 12)
        line.textColor = .secondaryLabelColor
        line.preferredMaxLayoutWidth = 240
        let words = NSStackView(views: [heading, line])
        words.orientation = .vertical
        words.alignment = .leading
        words.spacing = 2
        let shut = HoverFillButton.glyph("xmark", "Close")
        shut.target = self
        shut.action = #selector(closeClicked)
        self.close = close

        for view in [icon, words, shut] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            material.leadingAnchor.constraint(equalTo: leadingAnchor),
            material.trailingAnchor.constraint(equalTo: trailingAnchor),
            material.topAnchor.constraint(equalTo: topAnchor),
            material.bottomAnchor.constraint(equalTo: bottomAnchor),
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 48),
            icon.heightAnchor.constraint(equalToConstant: 48),
            words.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 12),
            words.centerYAnchor.constraint(equalTo: centerYAnchor),
            words.topAnchor.constraint(greaterThanOrEqualTo: topAnchor, constant: 14),
            words.widthAnchor.constraint(equalToConstant: 240),
            shut.leadingAnchor.constraint(equalTo: words.trailingAnchor, constant: 8),
            shut.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            shut.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 76),
        ])
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    private var close: () -> Void = {}
    @objc private func closeClicked() { close() }
}

/// Wortel's icon, dragged as the app itself: System Settings' list takes an
/// app dropped on it, as it takes one from Finder.
private final class AppIconDragSource: NSView, NSDraggingSource {
    override init(frame: NSRect) {
        super.init(frame: frame)
        toolTip = "Drag into the list"
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func draw(_ dirtyRect: NSRect) {
        NSApp.applicationIconImage.draw(in: bounds)
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDragged(with event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: Bundle.main.bundleURL as NSURL)
        item.setDraggingFrame(bounds, contents: NSApp.applicationIconImage)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession,
                         sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .link, .generic] : []
    }
}
