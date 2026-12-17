import AppKit
import SwiftUI

/// The welcome's window: one size, centred, not resizable, dragged by its
/// background, as a Mac app's welcome window is. A window of its own rather
/// than a page over the main window (`docs/decisions.md`, 2026-12-04): it is
/// composed for one size, nothing has to be switched off while it is up, and
/// a replay never covers a running terminal.
///
/// Closing it is Skip. While an agent's installer runs, it steps aside for a
/// small card (`WelcomeCard`) and comes back by itself when the installer is
/// done.
///
/// One at a time, made when asked for and let go when closed, as Settings is
/// (`AppDelegate.welcomeWindow`).
@MainActor
final class WelcomeWindowController: NSObject, NSWindowDelegate {
    let model: WelcomeModel
    let window: NSWindow
    var onClose: (() -> Void)?

    private var card: WelcomeCard?
    /// Closed by the welcome's own end (`close(fading:)`), not by the person:
    /// not a Skip.
    private var closingItself = false
    /// Inside `windowShouldClose`: the window is closing already, and must
    /// not be closed again from in there.
    private var closingFromButton = false
    /// ← and → between pages (`arrow(_:)`).
    private var keyMonitor: Any?
    private let dotsClicks = WelcomeDotsClickView()
    /// Over each pop-up, where there is one (`placeMenus()`).
    private let menuClicks: [WelcomeMenuID: WelcomeMenuAreaView] =
        Dictionary(uniqueKeysWithValues: WelcomeMenuID.allCases.map { ($0, WelcomeMenuAreaView()) })

    init(model: WelcomeModel) {
        self.model = model
        let size = WelcomeMetrics.size
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        // Not movable by its background: the page's plain-style rows (and
        // the dots before them) count as background, so a click on one
        // dragged the window and never reached it (2026-12-04). It moves by
        // its top edge, as any window does.
        window.isMovableByWindowBackground = false
        window.isRestorable = false
        // Where you are, and over a full-screen terminal on a replay.
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        // Read by the Window menu, Mission Control and VoiceOver.
        window.title = "Welcome to Wortel"
        window.standardWindowButton(.miniaturizeButton)?.isHidden = true
        window.standardWindowButton(.zoomButton)?.isHidden = true
        self.window = window
        super.init()
        window.delegate = self

        let backdrop = FilledView(color: Chrome.content)
        // At its size before the page goes in: grown from zero, it would
        // grow the page by its whole size again (autoresizing adds the change).
        backdrop.frame = NSRect(origin: .zero, size: size)
        let hosting = NSHostingView(rootView: WelcomeView(model: model))
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        hosting.translatesAutoresizingMaskIntoConstraints = true
        hosting.autoresizingMask = [.width, .height]
        hosting.frame = NSRect(origin: .zero, size: size)
        backdrop.addSubview(hosting)
        // Over the page, where the dots are (`WelcomeDotsClickView`).
        backdrop.addSubview(dotsClicks)
        // And where the pop-ups are (`WelcomeMenuAreaView`).
        for id in WelcomeMenuID.allCases { backdrop.addSubview(menuClicks[id]!) }
        window.contentView = backdrop
        window.setContentSize(size)

        // Not `self?.arrow(event) ?? event`: that turns arrow's nil (taken)
        // back into the event, which then reached nothing and every press
        // played the system's error sound (2026-12-04).
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            return self.arrow(event)
        }
        dotsClicks.pick = { [weak self] index in
            guard let self, self.model.pages.indices.contains(index) else { return }
            self.model.jump(to: self.model.pages[index])
        }
        dotsClicks.hover = { [weak self] index in self?.model.hoveredDot = index }
        placeDots()
        for (id, area) in menuClicks {
            area.provide = { [weak self] in self?.model.menu(id) }
            area.hover = { [weak self] over in
                guard let self else { return }
                if over { self.model.menuHovered = id } else if self.model.menuHovered == id { self.model.menuHovered = nil }
            }
        }
        placeMenus()
        model.onInstallFinished = { [weak self] in self?.comeBack() }
        model.onStepAside = { [weak self] agent in self?.stepAside(for: agent, beside: AppDelegate.mainWindow) }
    }

    /// On screen, centred, in front.
    func show() {
        if !window.isVisible { centre() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if card != nil { comeBack() }
    }

    /// In the middle of the screen, both ways. `NSWindow.center()` puts a
    /// window above the middle (131 down on a 982pt screen where the middle
    /// is 211), and the owner asked for the centre (2026-12-05). The screen
    /// is the one the main window is on, or the one with the menu bar.
    private func centre() {
        guard let screen = AppDelegate.mainWindow?.screen ?? NSScreen.main ?? NSScreen.screens.first else {
            return window.center()
        }
        let area = screen.visibleFrame
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: (area.midX - size.width / 2).rounded(),
                                      y: (area.midY - size.height / 2).rounded()))
    }

    /// Brought forward by the app (the hot key, the Dock) while it is up.
    func bringForward() {
        if card != nil { return card?.orderFront() ?? () }
        window.makeKeyAndOrderFront(nil)
    }

    /// ← goes back a page, → on to the next, with no modifier. Not while
    /// someone is typing in the command field (the arrows move its caret
    /// there), and not under the Open Folder sheet.
    private func arrow(_ event: NSEvent) -> NSEvent? {
        guard event.window === window, window.isKeyWindow, window.attachedSheet == nil,
              !(window.firstResponder is NSText) else { return event }
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            .subtracting([.function, .numericPad])
        guard modifiers.isEmpty else { return event }
        switch event.keyCode {
        case 123: model.back()
        case 124: model.stepForward()
        default: return event
        }
        return nil
    }

    /// The dots' click area over the dot row, kept to the pages there are
    /// and the one you are on. The row is where `WelcomeView` puts it: its
    /// right edge 4 past the column's margin (the dots' own spacing), its
    /// middle on the buttons' row, 16 above the foot's margin.
    private func placeDots() {
        let pages = model.pages
        let widths = pages.map { $0 == model.page ? WelcomeDot.currentWidth : WelcomeDot.width }
        let total = widths.reduce(0, +)
        let right = WelcomeMetrics.column - WelcomeMetrics.columnTrailing + 4
        let middle = WelcomeMetrics.footBottom + 16
        dotsClicks.frame = NSRect(x: right - total, y: middle - 12, width: total, height: 24)
        dotsClicks.widths = widths
        dotsClicks.reachable = pages.map { model.canJump(to: $0) }
        withObservationTracking {
            _ = model.pages
            _ = model.page
            _ = model.commandProblem
        } onChange: { [weak self] in
            Task { @MainActor in self?.placeDots() }
        }
    }

    /// Each pop-up's click area over it, the whole box: where the page
    /// says it is (`welcomeMenuPlace`), turned to this view's coordinates,
    /// which count from the bottom. Gone where there is none.
    private func placeMenus() {
        withObservationTracking {
            for (id, area) in menuClicks {
                if let place = model.menuPlaces[id], model.menu(id) != nil {
                    let height = area.superview?.bounds.height ?? WelcomeMetrics.size.height
                    area.frame = NSRect(x: place.minX, y: height - place.maxY,
                                        width: place.width, height: place.height)
                    area.isHidden = false
                    // The part that takes the click is the page's own.
                    area.updateTrackingAreas()
                } else {
                    area.isHidden = true
                }
            }
        } onChange: { [weak self] in
            Task { @MainActor in self?.placeMenus() }
        }
        if let hovered = model.menuHovered, menuClicks[hovered]?.isHidden != false { model.menuHovered = nil }
    }

    // ---- stepping aside -------------------------------------------------------

    /// An installer was typed into a terminal: the welcome goes, a card stays
    /// on top saying what to do, and the terminal has the keyboard.
    func stepAside(for agent: AgentInstall.Agent, beside main: NSWindow?) {
        window.orderOut(nil)
        let card = WelcomeCard(agent: agent) { [weak self] in
            self?.model.installFinished(found: false)
        }
        self.card = card
        card.show(beside: main)
    }

    private func comeBack() {
        card?.close()
        card = nil
        centre()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // ---- the end -------------------------------------------------------------

    /// Fade out and close: the main window is already where it will be.
    func close(fading: Bool, then: @escaping @MainActor @Sendable () -> Void = {}) {
        closingItself = true
        card?.close()
        card = nil
        if closingFromButton { return then() }
        guard fading, window.isVisible, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            window.close()
            then()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.opening
            context.timingFunction = Motion.curve
            window.animator().alphaValue = 0
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                self?.window.close()
                then()
            }
        }
    }

    // MARK: NSWindowDelegate

    /// The close button and ⌘W: Skip. Asked before the window goes, so the
    /// main window is on screen before the app could find itself with none.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if !closingItself, !model.hasEnded {
            closingFromButton = true
            model.skip()
            closingFromButton = false
        }
        return true
    }

    func windowWillClose(_ notification: Notification) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        card?.close()
        card = nil
        onClose?()
    }
}

/// While an agent's installer runs in a terminal: a small card over the app,
/// never taking the keyboard from that terminal. "Press Return to install
/// Claude Code", and a way back. The panel is set up as the Screen Recording
/// card is (`PermissionDragHelp`).
@MainActor
final class WelcomeCard {
    private let panel: NSPanel

    init(agent: AgentInstall.Agent, back: @escaping () -> Void) {
        let view = NSHostingView(rootView: WelcomeCardView(agent: agent, back: back))
        view.safeAreaRegions = []
        let size = view.fittingSize
        let panel = WelcomeCardPanel(contentRect: NSRect(origin: .zero, size: size),
                                     styleMask: [.borderless, .nonactivatingPanel],
                                     backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.fullScreenAuxiliary, .ignoresCycle]
        panel.contentView = view
        self.panel = panel
    }

    /// At the top of `main`'s window, a little in from its right edge: near
    /// the terminal, not over the line it says to run.
    func show(beside main: NSWindow?) {
        let size = panel.frame.size
        if let frame = main?.frame {
            panel.setFrameOrigin(NSPoint(x: frame.maxX - size.width - 24, y: frame.maxY - size.height - 64))
        } else {
            panel.center()
        }
        panel.alphaValue = 0
        panel.orderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.opening
            context.timingFunction = Motion.curve
            panel.animator().alphaValue = 1
        }
    }

    func orderFront() { panel.orderFront(nil) }

    #if DEBUG
    var panelForSnapshots: NSPanel { panel }
    #endif

    func close() { panel.close() }
}

private final class WelcomeCardPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct WelcomeCardView: View {
    let agent: AgentInstall.Agent
    let back: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 40, height: 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Press Return to install \(agent.name)")
                    .fixedSize()
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(WelcomeStyle.ink)
                Text("The welcome comes back when it is done.")
                    .fixedSize()
                    .font(.system(size: 12))
                    .foregroundStyle(WelcomeStyle.ink2)
            }
            Spacer(minLength: 8)
            Button("Back to Welcome", action: back)
                .buttonStyle(WelcomePillStyle(prominent: false))
        }
        .padding(.leading, 16)
        .padding(.trailing, 16)
        .frame(height: 72)
        .fixedSize()
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(WelcomeStyle.fog))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(WelcomeStyle.line2, lineWidth: 0.5))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
