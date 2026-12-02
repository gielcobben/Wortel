import AppKit
import OSLog
@preconcurrency import ScreenCaptureKit

/// Mark-up anywhere on the screen. A prototype.
///
/// ⇧⌘M outside a preview lays a clear pane of glass over the screen under
/// the pointer, with the same layer, tools and note bar as over a preview
/// and an adapter for the screen (`ScreenMarkupSurface`). The screen goes on
/// working under it, and the glass takes the pointer as a preview's layer
/// does: the window under it is outlined, a click picks it, a drag draws.
/// **Use Apps**, a tool of its own in the bar, lets the pointer through to
/// the apps until a pen is taken up again. The note bar always takes it.
/// Return copies and Esc (or ⇧⌘M again) takes the glass away. ⌘Return types
/// the note into the agent of the session in front of Wortel's own window,
/// as it does from a preview, and brings Wortel to the front for you to
/// send it.
///
/// The glass is a panel that never makes Wortel the front app: the app
/// being marked up stays active, looks active in the pictures, and gets
/// its clicks as it always does. The note takes the keyboard when the
/// glass comes and when the bar is clicked.
///
/// It needs Screen Recording, for the pictures and a window's title, which
/// a terminal's programs share with it: a press without it opens the list
/// in System Settings with Wortel's icon to drag in (`PermissionDragHelp`).
@MainActor
final class ScreenMarkup {
    static let shared = ScreenMarkup()
    /// The prototype's steps, for `log stream --predicate 'category == "screen-markup"'`.
    nonisolated static let log = Logger(subsystem: "com.gielcobben.Wortel", category: "screen-markup")

    /// The main window a note's ⌘Return is for: the app's front one.
    var agentWindow: () -> NSWindow? = { nil }

    private var panel: ScreenMarkupPanel?
    private var session: MarkupSession?
    private var overlay: MarkupOverlayView?
    private var surface: ScreenMarkupSurface?
    private var timer: Timer?
    /// The glass is taking the pointer: a pen or Move is in hand, the
    /// pointer is over the bar, or a press began while it was.
    private var catches = false
    /// Where the pointer was at the last frame, in the glass's points.
    private var pointer: CGPoint?
    /// What a picture is taken through: the display, without the glass.
    private var filter: Task<SCContentFilter?, Never>?
    /// The display under the glass and its size, which a change of the
    /// screens is checked against.
    private var shown: (display: CGDirectDisplayID, frame: CGRect)?
    private var screensChanged: NSObjectProtocol?
    /// The mouse was down at the last frame, and whether that press began
    /// on the glass.
    private var wasPressing = false
    private var pressIsOurs = false
    /// The note went into an agent's prompt, so Wortel comes to the front.
    private var toAgent = false

    private init() {}

    var isOn: Bool { panel != nil }

    /// The glass is up over another app. AppKit calls Wortel active while
    /// its panel has the keyboard, so what asks whether Wortel is in front
    /// asks this too.
    var isBehindAnotherApp: Bool {
        panel != nil && NSWorkspace.shared.frontmostApplication?.processIdentifier
            != ProcessInfo.processInfo.processIdentifier
    }

    /// Whether this window is the glass: a note made there is for the
    /// agent of `agentWindow`.
    func owns(_ window: NSWindow?) -> Bool { window != nil && window === panel }

    func toggle() {
        if let session {
            session.turnOff()
        } else {
            start()
        }
    }

    // MARK: - On

    private func start() {
        guard panel == nil else { return }
        let allowed = CGPreflightScreenCaptureAccess()
        Self.log.notice("start: screen recording \(allowed ? "allowed" : "not allowed", privacy: .public)")
        guard allowed else { return Self.askForScreenRecording() }
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return }
        let display = CGDirectDisplayID(number.uint32Value)
        let bounds = CGDisplayBounds(display)
        let size = screen.frame.size
        let scale = screen.backingScaleFactor
        let colours = screen.colorSpace?.cgColorSpace?.name as String?

        let panel = ScreenMarkupPanel(screen: screen)
        let content = NSView(frame: CGRect(origin: .zero, size: size))
        let desk = ScreenMarkupSurface.Desk(
            windows: { ScreenWindow.list(on: bounds) },
            frames: { ScreenWindow.frames(of: $0, on: bounds) },
            picture: { [weak self] rect, reply in self?.picture(rect, scale: scale, colours: colours, reply: reply) },
            window: { id, reply in Self.picture(of: id, scale: scale, colours: colours, reply: reply) })
        let surface = ScreenMarkupSurface(desk: desk, size: size, host: content)
        let session = MarkupSession()
        session.counts = false
        session.place = .image
        session.surface = surface
        session.subject = { [weak session, weak surface] in
            var apps: [String] = []
            for mark in session?.marks ?? [] {
                if let app = surface?.app(of: mark), !apps.contains(app) { apps.append(app) }
            }
            return .screen(apps: apps)
        }
        session.onCopied = { [weak self] intoPrompt in self?.toAgent = intoPrompt }
        session.onChange = { [weak self, weak session] in
            guard let self, let session, !session.isOn else { return }
            self.close()
        }
        session.turnOn()

        let overlay = MarkupOverlayView(session: session, surface: surface, overScreen: true)
        overlay.frame = content.bounds
        overlay.autoresizingMask = [.width, .height]
        overlay.hoverShape = { [weak surface] in surface?.outline(at: $0) }
        // Above the Dock where it is along the bottom: the bar cannot be
        // moved, and sat on its middle icons.
        overlay.barLift = max(screen.visibleFrame.minY - screen.frame.minY, 0)
        content.addSubview(overlay)

        self.panel = panel
        self.session = session
        self.overlay = overlay
        self.surface = surface
        toAgent = false
        catches = false
        pointer = nil
        wasPressing = false
        pressIsOurs = false
        panel.ignoresMouseEvents = true
        shown = (display, screen.frame)
        // A display unplugged or resized under the glass: its points are no
        // longer the screen's.
        screensChanged = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensDidChange() }
        }
        // The layer gives the note the keyboard only if its window is key
        // when it appears; the panel becomes key a moment later.
        panel.onKey = { [weak overlay] in overlay?.noteBar.focus() }
        panel.contentView = content
        panel.makeKeyAndOrderFront(nil)
        filter = Self.filter(for: display, without: CGWindowID(panel.windowNumber))

        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        Self.log.debug("glass on, \(Int(size.width))x\(Int(size.height)) at \(scale, privacy: .public)x")
    }

    private func screensDidChange() {
        guard let shown else { return }
        let still = NSScreen.screens.contains {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == shown.display
                && $0.frame == shown.frame
        }
        if !still { session?.turnOff() }
    }

    /// Screen Recording, by a drag into its list (`PermissionDragHelp`).
    /// Not macOS's own prompt, which is shown once ever: its Open System
    /// Settings button leaves you at the list to find Wortel in, and every
    /// press after it could only open the list again.
    private static func askForScreenRecording() {
        guard let pane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        else { return }
        PermissionDragHelp.shared.show(
            pane: pane,
            // The list's heading, as System Settings words it: macOS 15
            // put system audio in with the screen.
            list: ProcessInfo.processInfo.isOperatingSystemAtLeast(
                OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0))
                ? "Screen & System Audio Recording" : "Screen Recording",
            cost: "Programs run in Wortel's terminals can then record the screen too.",
            granted: { CGPreflightScreenCaptureAccess() })
    }

    /// Every frame while the glass is up: whether it takes the pointer,
    /// the outline of the window a click would pick, and where the marks'
    /// windows are now.
    ///
    /// A window takes the pointer all over or not at all. The glass takes
    /// it with a pen or Move in hand, as a preview's layer does, and lets
    /// it through to the apps with Use Apps; the note bar always takes it.
    /// The outline is drawn from here and not from the layer's own
    /// mouse-moved events: a panel of an app that is not in front is not
    /// reliably told the pointer moved.
    private func tick() {
        guard let panel, let overlay, let session, let surface else { return }
        let point = overlay.convert(panel.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        let overBar = overlay.noteBar.frame.contains(point)
        // A press that began on the glass is the glass's until it ends. One
        // that began in an app stays the app's, over the bar too, or a file
        // dragged across the bar could not be dropped.
        let pressing = NSEvent.pressedMouseButtons != 0
        if pressing, !wasPressing { pressIsOurs = catches }
        wasPressing = pressing
        let wants = session.tool != .through || (pressing ? pressIsOurs : overBar)
        if wants != catches {
            catches = wants
            panel.ignoresMouseEvents = !wants
            if !wants {
                overlay.showHover(nil)
                // The crosshair is the glass's, and the pointer is not now.
                NSCursor.arrow.set()
            }
        }
        if point != pointer, !pressing {
            pointer = point
            if catches, !overBar, session.tool.pen != nil {
                NSCursor.crosshair.set()
                overlay.showHover(path: surface.outline(at: point))
            } else {
                overlay.showHover(nil)
            }
        }
        surface.follow()
    }

    // MARK: - Pictures

    /// The display without the glass: the panel is found among the
    /// windows ScreenCaptureKit sees, which may be a moment after it is
    /// ordered in. Without it every picture would have the marks and the
    /// bar in it, so no picture is taken until it is found.
    private static func filter(for display: CGDirectDisplayID, without glass: CGWindowID) -> Task<SCContentFilter?, Never> {
        Task {
            var failed: Error?
            for attempt in 0..<10 {
                if attempt > 0 { try? await Task.sleep(nanoseconds: 100_000_000) }
                do {
                    let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                    guard let shown = content.displays.first(where: { $0.displayID == display }) else { continue }
                    let own = content.windows.filter { $0.windowID == glass }
                    guard !own.isEmpty else { continue }
                    return SCContentFilter(display: shown, excludingWindows: own)
                } catch {
                    failed = error
                }
            }
            log.error("the glass was not found among the windows: no pictures \(String(describing: failed), privacy: .public)")
            return nil
        }
    }

    /// Part of the display as it is now, in its points from its top-left,
    /// at its own pixels and in its own colours, without the pointer.
    private func picture(_ rect: CGRect, scale: CGFloat, colours: String?, reply: @escaping (CGImage?) -> Void) {
        let filter = filter, display = shown?.display, glass = panel.map { CGWindowID($0.windowNumber) }
        Task { @MainActor [weak self] in
            var found = await filter?.value
            // The first look failed: looked again for this picture, and kept
            // for the next, rather than a note with no pictures and no word.
            if found == nil, let display, let glass, self?.panel != nil {
                let again = Self.filter(for: display, without: glass)
                self?.filter = again
                found = await again.value
            }
            guard let filter = found else { return reply(nil) }
            let config = SCStreamConfiguration()
            config.sourceRect = rect
            (config.width, config.height) = Self.pixels(rect.size, scale: scale)
            config.showsCursor = false
            config.captureResolution = .best
            if let colours { config.colorSpaceName = colours as CFString }
            do {
                reply(try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config))
            } catch {
                Self.log.error("picture failed: \(String(describing: error), privacy: .public)")
                reply(nil)
            }
        }
    }

    /// How many pixels a picture of `size` points is: the display's own,
    /// and 4096 on its longer side at most, as every mark-up picture is.
    private static func pixels(_ size: CGSize, scale: CGFloat) -> (Int, Int) {
        let fit = min(scale, 4096 / max(size.width, size.height, 1))
        return (max(Int((size.width * fit).rounded()), 1), max(Int((size.height * fit).rounded()), 1))
    }

    /// One window alone, at the display's pixels and in its colours: what
    /// lies over it is not in it, and neither is its shadow. ScreenCaptureKit
    /// draws a window on its own, so a window half under another comes
    /// whole. Not the glass's filter: this one is the window's own.
    private static func picture(of id: CGWindowID, scale: CGFloat, colours: String?,
                                reply: @escaping (CGImage?) -> Void) {
        Task { @MainActor in
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let window = content.windows.first(where: { $0.windowID == id }) else { return reply(nil) }
                let config = SCStreamConfiguration()
                (config.width, config.height) = pixels(window.frame.size, scale: scale)
                config.showsCursor = false
                config.captureResolution = .best
                config.ignoreShadowsSingleWindow = true
                if let colours { config.colorSpaceName = colours as CFString }
                reply(try await SCScreenshotManager.captureImage(
                    contentFilter: SCContentFilter(desktopIndependentWindow: window), configuration: config))
            } catch {
                log.error("window picture failed: \(String(describing: error), privacy: .public)")
                reply(nil)
            }
        }
    }

    // MARK: - Off

    /// Mark-up went off: the glass fades out. Wortel comes to the front
    /// only when the note went into an agent's prompt.
    private func close() {
        guard let panel else { return }
        let session = session
        self.panel = nil
        self.session = nil
        overlay = nil
        surface = nil
        filter = nil
        timer?.invalidate()
        timer = nil
        shown = nil
        if let screensChanged { NotificationCenter.default.removeObserver(screensChanged) }
        screensChanged = nil
        panel.ignoresMouseEvents = true
        panel.isLeaving = true
        if toAgent {
            NSApp.activate(ignoringOtherApps: true)
            agentWindow()?.makeKeyAndOrderFront(nil)
        }
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = reduce ? 0 : Motion.closing
            context.timingFunction = Motion.curve
            panel.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                panel.orderOut(nil)
                // The layer leaves its window, and lets go of what it took.
                panel.contentView = nil
                Self.end(session)
            }
        })
        Self.log.debug("glass off")
    }

    /// The note is over with the glass: it is not opened again. Its
    /// pictures stay, for the paths already copied, until the sweep takes
    /// them as it does every note's. A copy still being written lands on the clipboard first, so this waits for it;
    /// nothing else would end the note (`finishCopy` finds it off).
    private static func end(_ session: MarkupSession?) {
        guard let session else { return }
        guard session.isCopying else { return session.end() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            MainActor.assumeIsolated { end(session) }
        }
    }
}

/// The glass: a clear panel over the whole of one screen, above the menu
/// bar and the Dock, on whichever Space is showing, full-screen apps' too.
/// It never makes Wortel the active app (`nonactivatingPanel`), and takes
/// the pointer only while `ScreenMarkup.tick` says so.
private final class ScreenMarkupPanel: NSPanel {
    /// Became key: the keyboard goes to the note.
    var onKey: () -> Void = {}
    /// Fading out: it keeps nothing.
    var isLeaving = false

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        // Over the menu bar and the Dock, and no higher: the bar's tooltips
        // are windows of their own at a level of theirs, and under a glass
        // at the screen saver's they showed cut off by the bar. Above the
        // levels `ScreenWindow.list` takes, so it leaves the glass out. Not
        // `isFloatingPanel`: setting it puts the level back to floating,
        // and the glass, screen-sized and in front, took every outline.
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isMovable = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        // Hiding Wortel must not take the glass, and a note unseen, with it.
        canHide = false
        // Wortel may be in a dialog of its own when ⇧⌘M is pressed elsewhere.
        worksWhenModal = true
    }

    /// The note's own keys, and then no more: no shortcut of Wortel's runs
    /// from here (`GlassKey`).
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        switch GlassKey(flags: flags, keyCode: event.keyCode, characters: event.charactersIgnoringModifiers) {
        case .typing:
            return false
        case .note:
            firstResponder?.keyDown(with: event)
            return true
        case .swallowed:
            return true
        }
    }

    /// Wortel's own windows are brought forward by its command and by what
    /// agents ask of it, and that must not take the keyboard mid-sentence:
    /// Return would land in another window. A click elsewhere is the
    /// person's, and is left to take it, as is another app.
    override func resignKey() {
        // A tap on a trackpad is up again by now: a mouse event just
        // handled says so too.
        let mouse: [NSEvent.EventType] = [.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp]
        let event = NSApp.currentEvent
        let clicked = NSEvent.pressedMouseButtons != 0
            || event.map { mouse.contains($0.type) && ProcessInfo.processInfo.systemUptime - $0.timestamp < 0.3 } == true
        super.resignKey()
        guard !clicked else { return }
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isVisible, !self.isLeaving, !self.isKeyWindow,
                      NSApp.keyWindow != nil else { return }
                self.makeKey()
            }
        }
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func becomeKey() {
        super.becomeKey()
        onKey()
    }
}
