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
        window.isMovableByWindowBackground = true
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
        window.contentView = backdrop
        window.setContentSize(size)

        model.onInstallFinished = { [weak self] in self?.comeBack() }
        model.onStepAside = { [weak self] agent in self?.stepAside(for: agent, beside: AppDelegate.mainWindow) }
    }

    /// On screen, centred, in front.
    func show() {
        if !window.isVisible { window.center() }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if card != nil { comeBack() }
    }

    /// Brought forward by the app (the hot key, the Dock) while it is up.
    func bringForward() {
        if card != nil { return card?.orderFront() ?? () }
        window.makeKeyAndOrderFront(nil)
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
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    // ---- the end -------------------------------------------------------------

    /// Fade out and close: the main window is already where it will be.
    func close(fading: Bool, then: @escaping () -> Void = {}) {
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
