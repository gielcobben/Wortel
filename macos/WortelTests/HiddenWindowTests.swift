import AppKit
import XCTest

/// Closing the last main window hides it and the app keeps running, so a
/// main window that exists is not one the person can see. These pin down
/// the rules that have to tell the two apart (`HiddenWindow`).
final class HiddenWindowTests: XCTestCase {
    func testAMinimisedWindowIsNotAHiddenOne() {
        XCTAssertEqual(HiddenWindow.state(isVisible: true, isMiniaturized: false), .shown)
        // AppKit says a window in the Dock is not visible: it is still yours.
        XCTAssertEqual(HiddenWindow.state(isVisible: false, isMiniaturized: true), .minimised)
        XCTAssertEqual(HiddenWindow.state(isVisible: false, isMiniaturized: false), .hidden)
    }

    /// `wortel close` with a window hidden: the question waited where nobody
    /// could see it, and the close with it, for ever.
    func testAQuestionBringsAHiddenWindowBack() {
        XCTAssertEqual(HiddenWindow.question(on: .hidden), .bringBack)
        XCTAssertEqual(HiddenWindow.question(on: .shown), .onWindow)
        XCTAssertEqual(HiddenWindow.question(on: .minimised), .onWindow)
    }

    @MainActor
    func testAnOrderedOutWindowIsHidden() {
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 300, height: 200),
                              styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        XCTAssertEqual(HiddenWindow.state(of: window), .hidden, "never shown")
        window.orderFront(nil)
        XCTAssertEqual(HiddenWindow.state(of: window), .shown)
        window.orderOut(nil)
        XCTAssertEqual(HiddenWindow.state(of: window), .hidden, "closed last, so ordered out")
    }

    /// Two windows emptied in one turn were each told the other was open,
    /// and both closed: Wortel ran on with no window for the Dock to bring
    /// back.
    func testTheLastEmptiedWindowStays() {
        XCTAssertEqual(HiddenWindow.emptied(otherWindows: 1), .close)
        XCTAssertEqual(HiddenWindow.emptied(otherWindows: 0), .stay)
    }

    /// At a first launch the main window is held back behind the welcome. A
    /// Dock click brought it in front of the welcome, and ended the hold.
    func testADockClickDuringTheWelcomeBringsTheWelcome() {
        XCTAssertEqual(HiddenWindow.reopen(holdingForWelcome: true, windows: [.hidden], wasInFront: false),
                       .welcome)
        XCTAssertEqual(HiddenWindow.reopen(holdingForWelcome: true, windows: [.hidden], wasInFront: true),
                       .welcome)
    }

    func testADockClickBringsBackTheHiddenWindow() {
        XCTAssertEqual(HiddenWindow.reopen(holdingForWelcome: false, windows: [.hidden], wasInFront: false),
                       .showHidden)
        XCTAssertEqual(HiddenWindow.reopen(holdingForWelcome: false, windows: [.hidden], wasInFront: true),
                       .showHidden)
    }

    /// What the Dock click did before windows could hide (2026-12-10): one
    /// window, or a click from another app, is the Mac's; two or more while
    /// Wortel is in front show them side by side.
    func testADockClickWithAWindowShownIsAsBefore() {
        XCTAssertEqual(HiddenWindow.reopen(holdingForWelcome: false, windows: [.shown], wasInFront: true),
                       .system)
        XCTAssertEqual(HiddenWindow.reopen(holdingForWelcome: false, windows: [.shown, .shown], wasInFront: false),
                       .system)
        XCTAssertEqual(HiddenWindow.reopen(holdingForWelcome: false, windows: [.shown, .shown], wasInFront: true),
                       .overview)
        // A minimised window is the Mac's to bring out of the Dock.
        XCTAssertEqual(HiddenWindow.reopen(holdingForWelcome: false, windows: [.minimised], wasInFront: true),
                       .system)
        XCTAssertEqual(HiddenWindow.reopen(holdingForWelcome: false, windows: [.shown, .minimised], wasInFront: true),
                       .system)
        XCTAssertEqual(HiddenWindow.reopen(holdingForWelcome: false, windows: [], wasInFront: true), .system)
    }
}
