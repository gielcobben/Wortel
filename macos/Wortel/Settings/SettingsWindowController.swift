import AppKit
import SwiftUI

/// The Settings window (Wortel ▸ Settings…, ⌘,), drawn as Wortel's own
/// windows are: one behind-window material under everything, a sidebar on
/// it listing the sections, and the section in front on an opaque page
/// beside it under a titlebar row that names it. The layers are the main
/// window's (`BackdropController`, `ChromePaneController`), and the sidebar's
/// rows are drawn to the main sidebar's numbers (`SettingsSidebar`).
///
/// One size, 720 by 600pt, whatever the section: a page taller than the
/// window scrolls. Not resizable, so zoom is dimmed, and minimise is too,
/// as Apple's guidance asks of a settings window: ⌘, brings it back. Its
/// title is the section in front, and it opens on the section last used.
///
/// The system's preferences window (icon tabs, a grouped form) was built and
/// used first, on 2026-11-18, and tabs in the titlebar came after it; the
/// sidebar replaced them on 2026-12-13. One at a time, made when asked for
/// and let go when closed, so nothing of it exists while it is off screen.
@MainActor
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    var onClose: (() -> Void)?

    private let state: SettingsState
    private var movability: WindowMovability?

    init(settings: AppSettings, updater: Updater, build: SettingsBuild? = nil) {
        let size = NSSize(width: SettingsMetrics.windowWidth, height: SettingsMetrics.windowHeight)
        let window = SettingsWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.tabbingMode = .disallowed
        // The main window's titlebar (AppDelegate): transparent so the rows
        // under it take the clicks, no title shown, no separator (the rows
        // draw their own hairline), and an empty compact toolbar for the one
        // thing only it does: the row's height, with the traffic lights
        // centred.
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        let toolbar = NSToolbar(identifier: "wortel.settings")
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
        window.toolbarStyle = .unifiedCompact
        // Where you are, and over a full-screen terminal rather than on the
        // space the app was launched in (as the preview windows are).
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .fullScreenNone]
        // Not state: a relaunch shouldn't reopen it.
        window.isRestorable = false

        state = SettingsState(settings: settings, build: build ?? .current(updater: updater))
        super.init(window: window)
        window.delegate = self
        window.onStep = { [state] in state.step($0) }

        let page = NSHostingController(rootView: SettingsPage(state: state, settings: settings, updater: updater))
        // The window's size is the window's business: left to the hosting
        // controllers, a root with no size of its own collapses it.
        page.sizingOptions = []
        let bar = SettingsBar(state: state)
        let pagePane = ChromePaneController(bar: bar, content: page, bodyColor: Chrome.content)

        let list = NSHostingController(rootView: SettingsSidebar(state: state))
        list.sizingOptions = []
        list.view.wantsLayer = true
        // The sidebar's own row over it: empty but for the traffic lights,
        // with no line under it (nothing scrolls there), as the main
        // sidebar's has none until its list scrolls.
        let sidebarBar = SettingsSidebarBar()
        sidebarBar.showsBottomLine = false
        let sidebarPane = ChromePaneController(bar: sidebarBar, content: list, bodyColor: Chrome.sidebar,
                                               colorsUnderBar: true)
        window.contentViewController = BackdropController(child: SettingsSplit(sidebar: sidebarPane, page: pagePane))
        movability = WindowMovability(window: window)

        state.onSection = { [weak window] section in window?.title = section.title }
        window.title = state.section.title

        // Once for the window, whichever section is in front and however
        // often they are switched: this runs the login shell.
        Task { [state] in state.agentsFound = await AgentDiscovery.find() }

        window.setContentSize(size)
        window.center()
        // After the first placement, so it comes back where it was left.
        // A name of its own: the tabs' window was 520pt wide and as tall as
        // its tab, and its saved frame would bring that size back.
        window.setFrameAutosaveName("settings.window")
        keepSize()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    func show() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        // Nothing focused as it opens: AppKit would put the caret in the
        // command field, the one text field here, as if it were asking to be
        // filled in.
        DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(nil) }
    }

    /// With `section` in front, as a click on it in the sidebar would put
    /// it: the call card's Voice Settings….
    func show(tab section: SettingsSection) {
        state.show(section)
        show()
    }

    func windowWillClose(_ notification: Notification) {
        // A command still being typed is saved before the window goes. Said
        // outright: ending the field's editing does it too, but only if the
        // view gets one more update, and a window on its way out may not.
        state.commitCommand()
        window?.makeFirstResponder(nil)
        // Its event monitor outlives it otherwise, one per window opened.
        movability?.invalidate()
        movability = nil
        onClose?()
    }

    /// The one size, wherever the saved frame put the window: its top edge
    /// stays where it was left.
    private func keepSize() {
        guard let window else { return }
        let size = window.frameRect(forContentRect: NSRect(origin: .zero, size: NSSize(
            width: SettingsMetrics.windowWidth, height: SettingsMetrics.windowHeight))).size
        guard window.frame.size != size else { return }
        var frame = window.frame
        frame.origin.y += frame.height - size.height
        frame.size = size
        window.setFrame(frame, display: true)
    }

    #if DEBUG
    /// Settings' pictures (`SettingsSnapshots`).
    var stateForSnapshots: SettingsState { state }
    #endif
}

/// The window itself, for the arrow keys: up and down move through the
/// sidebar from anywhere in it but a text field, which keeps them for its
/// text, and a control that has the keyboard (Full Keyboard Access), which
/// gets them first.
@MainActor
final class SettingsWindow: NSWindow {
    var onStep: ((Int) -> Void)?

    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        if plain, !(firstResponder is NSText) {
            switch event.specialKey {
            case .upArrow?: onStep?(-1); return
            case .downArrow?: onStep?(1); return
            default: break
            }
        }
        super.keyDown(with: event)
    }
}

/// The sidebar and the page side by side, with the hairline between them
/// running the window's full height, through the titlebar rows, as the main
/// window's dividers do (`ChromeSplitView`). Fixed: nothing here is dragged.
@MainActor
private final class SettingsSplit: NSViewController {
    private let sidebar: NSViewController
    private let page: NSViewController

    init(sidebar: NSViewController, page: NSViewController) {
        self.sidebar = sidebar
        self.page = page
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func loadView() {
        let root = NSView()
        addChild(sidebar)
        addChild(page)
        let line = FilledView(color: Chrome.hairline)
        for view in [sidebar.view, page.view, line] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            sidebar.view.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.view.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.view.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebar.view.widthAnchor.constraint(equalToConstant: SettingsMetrics.sidebarWidth - 1),
            line.topAnchor.constraint(equalTo: root.topAnchor),
            line.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            line.leadingAnchor.constraint(equalTo: sidebar.view.trailingAnchor),
            line.widthAnchor.constraint(equalToConstant: 1),
            page.view.topAnchor.constraint(equalTo: root.topAnchor),
            page.view.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            page.view.leadingAnchor.constraint(equalTo: line.trailingAnchor),
            page.view.trailingAnchor.constraint(equalTo: root.trailingAnchor),
        ])
        view = root
    }
}

/// The row over the sidebar: the traffic lights, on the glass. A press on it
/// moves the window; a double-click does nothing, since the window neither
/// zooms nor minimises.
@MainActor
private final class SettingsSidebarBar: ChromeBarView {
    override func mouseDown(with event: NSEvent) {
        guard event.clickCount == 1 else { return }
        window?.performDrag(with: event)
    }
}

/// The page's titlebar row: the section's name where the row's names start
/// (`SettingsMetrics.nameLeading`), as System Settings names the pane in
/// front. Empty space moves the window.
@MainActor
private final class SettingsBar: ChromeBarView {
    private let label = NSTextField(labelWithString: "")
    private let state: SettingsState

    init(state: SettingsState) {
        self.state = state
        super.init()
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        label.textColor = .labelColor
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setAccessibilityRole(.staticText)
        addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: SettingsMetrics.nameLeading),
            label.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        follow()
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// The name of the section in front, now and whenever it changes.
    private func follow() {
        label.stringValue = withObservationTracking {
            state.section.title
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard event.clickCount == 1 else { return }
        window?.performDrag(with: event)
    }
}
