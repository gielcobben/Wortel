import AppKit
import ScreenCaptureKit

/// Mark-up anywhere on the screen. A prototype, on its own branch.
///
/// ⇧⌘M outside a preview takes a still of the screen under the pointer
/// and lays it over that screen, in a window of Wortel's above everything
/// else: the screen looks frozen. Over it is the same layer, tools and note
/// bar as over a preview, with an adapter for a still
/// (`ScreenMarkupSurface`). A click picks the window under it, a drag
/// draws. Return copies and Esc leaves, and either puts you back in the
/// app you were in. ⌘Return types the note into the agent of the session
/// in front of Wortel's window, as it does from a preview, and stays in
/// Wortel for you to send it.
///
/// It needs Screen Recording, which a terminal's programs share with it:
/// asked for at the first press.
@MainActor
final class ScreenMarkup {
    static let shared = ScreenMarkup()

    /// The main window a note's ⌘Return is for: the app's front one.
    var agentWindow: () -> NSWindow? = { nil }

    private var panel: ScreenMarkupWindow?
    private var session: MarkupSession?
    /// The app in front at the press, given the screen back afterwards.
    /// Nil when that was Wortel.
    private var previous: NSRunningApplication?
    private var starting = false
    /// The note went into an agent's prompt, so Wortel stays in front.
    private var toAgent = false
    private var resigned: NSObjectProtocol?
    /// Screen Recording was asked for once this launch: macOS asks only
    /// the first time, and after that the switch is in System Settings.
    private var asked = false

    private init() {}

    var isOn: Bool { panel != nil }

    /// Whether this window is the still's: a note made there is for the
    /// agent of `agentWindow`.
    func owns(_ window: NSWindow?) -> Bool { window != nil && window === panel }

    func toggle() {
        if let session {
            session.turnOff()
        } else {
            start()
        }
    }

    // MARK: - The still

    private func start() {
        guard !starting, panel == nil else { return }
        guard CGPreflightScreenCaptureAccess() else {
            if asked, let settings = URL(string:
                "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(settings)
            } else {
                asked = true
                CGRequestScreenCaptureAccess()
            }
            return
        }
        let pointer = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(pointer, $0.frame, false) }) ?? NSScreen.main,
              let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return }
        let display = CGDirectDisplayID(number.uint32Value)
        // At the press, as the still is: a window that opens a moment
        // later is not in the picture, and must not be picked.
        let windows = ScreenWindow.list(on: CGDisplayBounds(display))
        let front = NSWorkspace.shared.frontmostApplication
        previous = front == NSRunningApplication.current ? nil : front
        let scale = screen.backingScaleFactor
        let colours = screen.colorSpace?.cgColorSpace?.name as String?
        starting = true
        Task { @MainActor in
            let still = await Self.still(of: display, scale: scale, colours: colours)
            self.starting = false
            guard let still else { return NSSound.beep() }
            self.present(still.image, windows: windows, on: screen)
        }
    }

    private struct Still: @unchecked Sendable {
        let image: CGImage
    }

    /// The display as it is now, at its own pixels and in its own colours,
    /// so the still laid over it cannot be told from it. Without the
    /// pointer, which stays live over it.
    nonisolated private static func still(of display: CGDirectDisplayID, scale: CGFloat,
                                          colours: String?) async -> Still? {
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let shown = content.displays.first(where: { $0.displayID == display }) else { return nil }
            let filter = SCContentFilter(display: shown, excludingWindows: [])
            let config = SCStreamConfiguration()
            config.width = Int((CGFloat(shown.width) * scale).rounded())
            config.height = Int((CGFloat(shown.height) * scale).rounded())
            config.showsCursor = false
            config.captureResolution = .best
            if let colours { config.colorSpaceName = colours as CFString }
            return Still(image: try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config))
        } catch {
            return nil
        }
    }

    // MARK: - Over the screen

    private func present(_ still: CGImage, windows: [ScreenWindow], on screen: NSScreen) {
        let size = screen.frame.size
        let window = ScreenMarkupWindow(screen: screen)
        let content = NSView(frame: CGRect(origin: .zero, size: size))
        let imageView = NSImageView(frame: content.bounds)
        imageView.image = NSImage(cgImage: still, size: size)
        imageView.imageScaling = .scaleAxesIndependently
        imageView.autoresizingMask = [.width, .height]
        content.addSubview(imageView)

        let surface = ScreenMarkupSurface(still: still, size: size, windows: windows, imageView: imageView)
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

        let overlay = MarkupOverlayView(session: session, surface: surface)
        overlay.frame = content.bounds
        overlay.autoresizingMask = [.width, .height]
        content.addSubview(overlay)

        self.panel = window
        self.session = session
        toAgent = false
        // The layer gives the note the keyboard only if its window is key
        // when it appears, and Wortel coming to the front from another app
        // can finish a moment later.
        window.onKey = { [weak overlay] in overlay?.noteBar.focus() }
        window.contentView = content
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        // Another app taken to the front (⌘Tab, a click in the Dock) ends
        // it: the still would cover that app's windows.
        resigned = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.previous = nil
                self?.session?.turnOff()
            }
        }
    }

    /// Mark-up went off: the still fades into the live screen, and the
    /// app you were in is in front again, unless the note went to an agent.
    private func close() {
        guard let panel else { return }
        let session = session
        self.panel = nil
        self.session = nil
        if let resigned { NotificationCenter.default.removeObserver(resigned) }
        resigned = nil
        panel.ignoresMouseEvents = true
        if toAgent {
            agentWindow()?.makeKeyAndOrderFront(nil)
        } else if let previous {
            NSApp.yieldActivation(to: previous)
            previous.activate(options: .activateAllWindows)
        }
        previous = nil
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
                // A copy still being written lands on the clipboard first.
                if session?.isCopying == false { session?.end() }
            }
        })
    }
}

/// The window the still is shown in: over the whole of one screen, above
/// the menu bar and the Dock, on whichever Space is showing, full-screen
/// apps' too.
private final class ScreenMarkupWindow: NSWindow {
    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        setFrame(screen.frame, display: false)
        level = .screenSaver
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        isMovable = false
        acceptsMouseMovedEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    /// Became key: the keyboard goes to the note.
    var onKey: () -> Void = {}

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func becomeKey() {
        super.becomeKey()
        onKey()
    }
}
