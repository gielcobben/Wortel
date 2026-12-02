import AppKit
import OSLog
@preconcurrency import ScreenCaptureKit

/// Mark-up anywhere on the screen. A prototype, on its own branch.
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
    /// The note went into an agent's prompt, so Wortel comes to the front.
    private var toAgent = false

    private init() {}

    var isOn: Bool { panel != nil }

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
        content.addSubview(overlay)

        self.panel = panel
        self.session = session
        self.overlay = overlay
        self.surface = surface
        toAgent = false
        catches = false
        pointer = nil
        panel.ignoresMouseEvents = true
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
        // A press on the glass is the glass's until it ends.
        let pressing = NSEvent.pressedMouseButtons != 0
        let wants = session.tool != .through || overBar || (pressing && catches)
        if wants != catches {
            catches = wants
            panel.ignoresMouseEvents = !wants
            if !wants { overlay.showHover(nil) }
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
            for attempt in 0..<10 {
                if attempt > 0 { try? await Task.sleep(nanoseconds: 100_000_000) }
                guard let content = try? await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true),
                      let shown = content.displays.first(where: { $0.displayID == display }) else { continue }
                let own = content.windows.filter { $0.windowID == glass }
                guard !own.isEmpty else { continue }
                return SCContentFilter(display: shown, excludingWindows: own)
            }
            log.error("the glass was not found among the windows: no pictures")
            return nil
        }
    }

    /// Part of the display as it is now, in its points from its top-left,
    /// at its own pixels and in its own colours, without the pointer.
    private func picture(_ rect: CGRect, scale: CGFloat, colours: String?, reply: @escaping (CGImage?) -> Void) {
        let filter = filter
        Task { @MainActor in
            guard let filter = await filter?.value else { return reply(nil) }
            let config = SCStreamConfiguration()
            config.sourceRect = rect
            config.width = max(Int((rect.width * scale).rounded()), 1)
            config.height = max(Int((rect.height * scale).rounded()), 1)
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
                config.width = max(Int((window.frame.width * scale).rounded()), 1)
                config.height = max(Int((window.frame.height * scale).rounded()), 1)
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
        panel.ignoresMouseEvents = true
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

    /// The note is over with the glass: its pictures are of other apps, and
    /// are not kept for a note that will not be opened again. A copy still
    /// being written lands on the clipboard first, so this waits for it;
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
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func becomeKey() {
        super.becomeKey()
        onKey()
    }
}
