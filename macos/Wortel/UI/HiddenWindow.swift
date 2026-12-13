import AppKit

/// Closing the last main window hides it and the app keeps running
/// (`docs/decisions.md`, 2026-12-11). So a main window that exists is not
/// one the person can see, and the rules that ask "is there a window" have
/// to ask "can the person find it". Those rules, kept here so they can be
/// tested without a window.
enum HiddenWindow {
    /// What the person has of a window.
    enum State: Equatable {
        /// On screen (perhaps behind another window or app).
        case shown
        /// In the Dock: still a window of yours, a click away.
        case minimised
        /// Ordered out: the last window closed, or one held back at a
        /// first launch. Nothing of it is anywhere to be seen.
        case hidden
    }

    static func state(isVisible: Bool, isMiniaturized: Bool) -> State {
        if isMiniaturized { return .minimised }
        return isVisible ? .shown : .hidden
    }

    static func state(of window: NSWindow) -> State {
        state(isVisible: window.isVisible, isMiniaturized: window.isMiniaturized)
    }

    // MARK: A question

    /// What a sheet that wants an answer does with the window it goes on.
    enum Question: Equatable {
        /// Asked there, as it always was: the window is where you left it.
        case onWindow
        /// The window comes back first, without taking the keyboard, and the
        /// person is told: on a hidden window the question would wait with
        /// nothing to say so (`wortel close` waited for ever).
        case bringBack
    }

    static func question(on state: State) -> Question {
        state == .hidden ? .bringBack : .onWindow
    }

    // MARK: An emptied window

    /// A window whose last session went while another window was open
    /// (`SessionManager.onWindowEmptied`), a turn later.
    enum Emptied: Equatable {
        /// It goes, as an empty Terminal window does.
        case close
        /// It is the last window after all (another emptied in the same
        /// turn and went first): it stays, on its empty page, as the one
        /// window does when its last session closes.
        case stay
    }

    static func emptied(otherWindows: Int) -> Emptied {
        otherWindows > 0 ? .close : .stay
    }

    // MARK: A click on the Dock icon

    enum Reopen: Equatable {
        /// A first launch: the main window is held back behind the welcome,
        /// so the welcome comes forward and the window stays held.
        case welcome
        /// Every main window is hidden: back as they were.
        case showHidden
        /// Two or more shown while Wortel was already in front: the Mac's
        /// App Exposé of them (`DockOverview`).
        case overview
        /// Whatever the Mac does (bring the app forward, a minimised
        /// window out of the Dock).
        case system
    }

    /// - Parameters:
    ///   - holdingForWelcome: the main window is held back and the welcome
    ///     is open (`holdsMainWindow`).
    ///   - windows: each main window's state.
    ///   - wasInFront: Wortel was in front before the click.
    static func reopen(holdingForWelcome: Bool, windows: [State], wasInFront: Bool) -> Reopen {
        if holdingForWelcome { return .welcome }
        if !windows.isEmpty, windows.allSatisfy({ $0 == .hidden }) { return .showHidden }
        if windows.filter({ $0 == .shown }).count >= 2, wasInFront { return .overview }
        return .system
    }
}
