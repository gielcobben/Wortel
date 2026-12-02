import AppKit
import XCTest

/// The mark-up layer itself, its note bar and its session, over a preview
/// that answers as the test says, in a window that is never shown. Events
/// are handed to the layer as the mouse would hand them.
@MainActor
final class MarkupOverlayTests: XCTestCase {
    /// A preview whose content is where the test puts it. A mark is tied
    /// with its origin at `content`, and moving `content` is the page
    /// scrolling or moving things under the marks.
    private final class Page: MarkupSurface {
        let view: NSView?
        var content = CGPoint.zero
        var clip: CGRect
        var picks = 0
        /// A click lands on nothing that can be picked.
        var picksNothing = false
        var ties: [CGRect] = []
        /// Ties wait for `answer()`, as a page's do for its script.
        var holdsTies = false
        private var waiting: [() -> Void] = []
        private var tied: [Int: CGSize] = [:]

        init(view: NSView) {
            self.view = view
            clip = view.bounds
        }

        var picksThings: Bool { true }
        var scrollsInside: Bool { false }
        var readingColumn: CGRect? { nil }
        /// The layer marks are placed and tied through, as a file's
        /// adapter converts through it, and the one each tie went through.
        weak var attached: NSView?
        var tiedThrough: [ObjectIdentifier?] = []
        var isActive = false
        func attach(to layer: NSView) { attached = layer }
        func activate(moved: @escaping () -> Void) { isActive = true }
        func deactivate(forgetting: Bool) { isActive = false }
        func probe(at point: CGPoint, reply: @escaping (CGRect?) -> Void) { reply(nil) }
        func pick(_ number: Int, at point: CGPoint, unless picked: [Int], reply: @escaping (MarkPick?) -> Void) {
            picks += 1
            if picksNothing { return reply(nil) }
            tied[number] = CGSize(width: 40, height: 20)
            reply(.tied(MarkTie(placement: placement(of: number)!, name: "button", details: MarkDetails())))
        }
        func tie(_ number: Int, to box: CGRect, at point: CGPoint, reply: @escaping (MarkTie?) -> Void) {
            ties.append(box)
            tiedThrough.append(attached.map(ObjectIdentifier.init))
            let answer = { [self] in
                tied[number] = box.size
                reply(MarkTie(placement: placement(of: number)!, name: nil, details: MarkDetails()))
            }
            if holdsTies { waiting.append(answer) } else { answer() }
        }
        func answer() {
            let all = waiting
            waiting = []
            for reply in all { reply() }
        }
        func placement(of number: Int) -> MarkPlacement? {
            tied[number].map { MarkPlacement(origin: content, size: $0, scale: 1, clip: clip) }
        }
        func forget(_ number: Int) { tied[number] = nil }
        func reveal(_ mark: Mark, coveredBelow covered: CGFloat) {}
        func expectsMove(deltaX: CGFloat, deltaY: CGFloat) -> Bool { false }
        func capture(_ rect: CGRect, reply: @escaping (MarkCapture?) -> Void) { reply(nil) }
        func whole(_ marks: [Mark], reply: @escaping (MarkupWhole?) -> Void) { reply(nil) }
    }

    private var window: NSWindow!
    private var root: NSView!
    private var preview: NSView!
    private var page: Page!
    private var session: MarkupSession!
    private var folder: URL!

    override func setUpWithError() throws {
        _ = NSApplication.shared
        let size = NSSize(width: 600, height: 400)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        root = NSView(frame: NSRect(origin: .zero, size: size))
        window.contentView = root
        preview = NSView(frame: root.bounds)
        root.addSubview(preview)
        page = Page(view: preview)
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("wortel-markup-overlay-tests-\(UUID().uuidString)", isDirectory: true)
        session = MarkupSession()
        session.store = MarkupStore(root: folder)
        session.pasteboard = NSPasteboard(name: .init("wortel-markup-overlay-tests-\(UUID().uuidString)"))
        session.surface = page
        session.turnOn()
    }

    /// Windows of a test's own, beside the one every test has.
    private var others: [NSWindow] = []

    override func tearDown() async throws {
        MarkupSession.agentSession = { _ in nil }
        MarkupSession.agentPrompt = { _, _ in nil }
        MarkupSession.agentName = { _ in nil }
        window?.close()
        window = nil
        others.forEach { $0.close() }
        others = []
        session?.pasteboard.releaseGlobally()
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    /// A layer over the preview, mounted the way a page mounts it.
    private func mount() -> MarkupOverlayView {
        let overlay = MarkupOverlayView(session: session, surface: page)
        overlay.follow(preview)
        root.addSubview(overlay, positioned: .above, relativeTo: preview)
        settle()
        return overlay
    }

    private func settle() {
        root.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }

    private func event(_ type: NSEvent.EventType, _ point: CGPoint, on overlay: MarkupOverlayView) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: overlay.convert(point, to: nil), modifierFlags: [],
                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func drag(_ overlay: MarkupOverlayView, from start: CGPoint, to end: CGPoint, letGo: Bool = true) {
        overlay.mouseDown(with: event(.leftMouseDown, start, on: overlay))
        for step in 1...6 {
            let t = CGFloat(step) / 6
            let point = CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t)
            overlay.mouseDragged(with: event(.leftMouseDragged, point, on: overlay))
        }
        if letGo { overlay.mouseUp(with: event(.leftMouseUp, end, on: overlay)) }
    }

    // MARK: - Leaving

    /// Fading out after mark-up went off, the layer is still in its window
    /// for a moment. A click then goes to the page, and picks nothing.
    func testALayerFadingOutTakesNoClickAndMakesNoMark() throws {
        try XCTSkipIf(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, "no fade with Reduce Motion")
        let overlay = mount()
        let point = CGPoint(x: 300, y: 120)
        XCTAssertTrue(root.hitTest(point)?.isDescendant(of: overlay) == true, "the layer takes clicks while on")

        session.turnOff()
        overlay.leave()
        XCTAssertNotNil(overlay.superview, "the layer goes once it has faded")
        XCTAssertNil(overlay.hitTest(point))
        XCTAssertTrue(root.hitTest(point) === preview, "\(String(describing: root.hitTest(point)))")

        // And a press handed to it anyway is nothing.
        overlay.mouseDown(with: event(.leftMouseDown, point, on: overlay))
        overlay.mouseUp(with: event(.leftMouseUp, point, on: overlay))
        XCTAssertEqual(page.picks, 0)
        XCTAssertTrue(session.marks.isEmpty)
    }

    // MARK: - Carrying a drawing

    /// A drawing carried with the Move tool stays under the pointer when the
    /// marks are placed again mid-drag, by a page's report or by the content
    /// moving under it, and lands where it was let go.
    func testADrawingCarriedStaysUnderThePointerWhateverMovesUnderIt() throws {
        let overlay = mount()
        session.tool = .box
        drag(overlay, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160))
        let drawn = try XCTUnwrap(page.ties.first)
        let layer = try XCTUnwrap(overlay.markLayers[1])
        XCTAssertEqual(layer.frame.origin, page.clip.origin)

        session.tool = .move
        drag(overlay, from: CGPoint(x: 150, y: 130), to: CGPoint(x: 210, y: 170), letGo: false)
        let carried = CGPoint(x: page.clip.minX + 60, y: page.clip.minY + 40)
        XCTAssertEqual(layer.frame.origin, carried, "carried with the pointer")

        // Placed again with nothing moved: a report, the note growing a line.
        overlay.place()
        XCTAssertEqual(layer.frame.origin, carried, "placed again mid-drag")

        // The page scrolls under it.
        page.content.y -= 30
        overlay.place()
        XCTAssertEqual(layer.frame.origin, carried, "the content moved under it")

        // Let go: tied where it was drawn, 60 by 40 from where it was, not
        // where the content took it.
        page.holdsTies = true
        overlay.mouseUp(with: event(.leftMouseUp, CGPoint(x: 210, y: 170), on: overlay))
        let landed = try XCTUnwrap(page.ties.last)
        XCTAssertEqual(page.ties.count, 2)
        XCTAssertEqual(landed, drawn.offsetBy(dx: 60, dy: 40))

        // Until the page answers it stays there, whatever is placed.
        overlay.place()
        XCTAssertEqual(layer.frame.origin, carried, "let go, not yet tied")

        page.answer()
        XCTAssertEqual(layer.affineTransform(), .identity)
        let mark = try XCTUnwrap(session.mark(1))
        XCTAssertEqual(try XCTUnwrap(page.placement(of: 1)).box(of: mark.shape), landed)
    }

    // MARK: - Space while drawing

    private func space(_ type: NSEvent.EventType, repeating: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [],
                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                         context: nil, characters: " ", charactersIgnoringModifiers: " ",
                         isARepeat: repeating, keyCode: MarkupOverlayView.spaceKey)!
    }

    /// Globe+Space switches the input source: it is the system's, not a carry.
    func testGlobeSpaceIsTheSystemsAndNotTaken() throws {
        let overlay = mount()
        session.tool = .box
        drag(overlay, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160), letGo: false)
        let globe = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .function,
                                     timestamp: ProcessInfo.processInfo.systemUptime,
                                     windowNumber: window.windowNumber, context: nil, characters: " ",
                                     charactersIgnoringModifiers: " ", isARepeat: false,
                                     keyCode: MarkupOverlayView.spaceKey)!
        XCTAssertNotNil(overlay.heard(globe))
        XCTAssertFalse(overlay.spaceDown)
    }

    private func move(_ overlay: MarkupOverlayView, to point: CGPoint) {
        overlay.mouseDragged(with: event(.leftMouseDragged, point, on: overlay))
    }

    /// Space held mid-drag carries the box at its size; let go, the drag
    /// sizes it again from where it was carried. Space is the layer's
    /// while it is down, its repeats too, even past the mouse-up.
    func testSpaceMidDragCarriesTheBoxAndThenItIsDrawnOn() throws {
        let overlay = mount()
        session.tool = .box
        drag(overlay, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160), letGo: false)

        XCTAssertNil(overlay.heard(space(.keyDown)), "taken, not typed into the note")
        move(overlay, to: CGPoint(x: 230, y: 180))
        move(overlay, to: CGPoint(x: 250, y: 200))
        XCTAssertNil(overlay.heard(space(.keyDown, repeating: true)))
        XCTAssertEqual(overlay.press?.first, CGPoint(x: 150, y: 140), "carried by (50, 40)")
        XCTAssertEqual(overlay.press?.last, CGPoint(x: 250, y: 200))

        XCTAssertNil(overlay.heard(space(.keyUp)))
        move(overlay, to: CGPoint(x: 270, y: 230))
        overlay.mouseUp(with: event(.leftMouseUp, CGPoint(x: 270, y: 230), on: overlay))
        let box = try XCTUnwrap(page.ties.first)
        XCTAssertEqual(box.minX, 150 - MarkStroke.room, accuracy: 4)
        XCTAssertEqual(box.maxX, 270 + MarkStroke.room, accuracy: 4)
        XCTAssertEqual(box.height, 90 + MarkStroke.room * 2, accuracy: 4)
        XCTAssertNil(overlay.spaceMonitor, "Space came up and the press ended")
    }

    /// A Space still down after the mouse-up is the layer's until it comes
    /// up. One held before the press began types no spaces while the press
    /// is on, nor after it until it comes up, and the press draws.
    func testSpaceOutlivesThePressAndOneHeldBeforeItIsNotTyped() throws {
        let overlay = mount()
        session.tool = .arrow
        drag(overlay, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160), letGo: false)
        XCTAssertNil(overlay.heard(space(.keyDown)))
        overlay.mouseUp(with: event(.leftMouseUp, CGPoint(x: 200, y: 160), on: overlay))
        XCTAssertNil(overlay.heard(space(.keyDown, repeating: true)), "a repeat after the mouse-up")
        XCTAssertNil(overlay.heard(space(.keyUp)))
        XCTAssertNil(overlay.spaceMonitor)

        drag(overlay, from: CGPoint(x: 100, y: 250), to: CGPoint(x: 120, y: 260), letGo: false)
        XCTAssertNil(overlay.heard(space(.keyDown, repeating: true)), "held from before the press, not typed")
        move(overlay, to: CGPoint(x: 160, y: 300))
        XCTAssertEqual(overlay.press?.first, CGPoint(x: 100, y: 250), "drawn on, not carried")
        XCTAssertEqual(overlay.press?.last, CGPoint(x: 160, y: 300))
        overlay.mouseUp(with: event(.leftMouseUp, CGPoint(x: 160, y: 300), on: overlay))
        XCTAssertNil(overlay.heard(space(.keyDown, repeating: true)), "nor after the mouse-up")
        XCTAssertNil(overlay.heard(space(.keyUp)))
        XCTAssertNil(overlay.spaceMonitor)
        XCTAssertNotNil(overlay.heard(space(.keyDown)), "a Space with no press is the note's")
    }

    /// A Space taken for a carry still reaches the note through the text
    /// input system, with that Space as the event being handled: the note
    /// lets no space in from it, and still takes the chip and other typing.
    func testATakenSpaceTypesNothingThroughTheTextInputSystem() throws {
        let overlay = mount()
        session.tool = .box
        drag(overlay, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160), letGo: false)
        let text = overlay.noteBar.textView
        overlay.noteBar.focus()

        // What the text input system does with a key: the monitor has
        // seen it first, and the key is the event being handled.
        func typed(_ key: NSEvent, as string: String = " ") -> NSEvent? {
            let passed = overlay.heard(key)
            text.eventBeingHandled = { key }
            text.insertText(string, replacementRange: text.selectedRange())
            return passed
        }

        XCTAssertNil(typed(space(.keyDown)))
        XCTAssertNil(typed(space(.keyDown, repeating: true)))
        XCTAssertNil(typed(space(.keyDown, repeating: true)))
        XCTAssertEqual(text.string, "", "the text input system's spaces are not let in")

        // Text that is not the Space's own space is the input method's.
        _ = typed(space(.keyDown, repeating: true), as: "´")
        XCTAssertEqual(text.string, "´")

        overlay.mouseUp(with: event(.leftMouseUp, CGPoint(x: 200, y: 160), on: overlay))
        XCTAssertNil(overlay.heard(space(.keyUp)))
        text.string = ""

        // The next Space, with no press, is the note's and types.
        XCTAssertNotNil(typed(space(.keyDown)))
        XCTAssertEqual(text.string, " ", "a Space the layer did not take types")
    }

    /// ⌘, ⌃, ⌥ and Globe with Space are the system's, repeats too.
    func testTheSystemsSpaceRepeatsAreNotTaken() throws {
        let overlay = mount()
        session.tool = .box
        drag(overlay, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160), letGo: false)
        for flags in [NSEvent.ModifierFlags.function, .option, .command, .control] {
            let key = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags,
                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: window.windowNumber, context: nil, characters: " ",
                                       charactersIgnoringModifiers: " ", isARepeat: true,
                                       keyCode: MarkupOverlayView.spaceKey)!
            XCTAssertNotNil(overlay.heard(key))
            XCTAssertFalse(overlay.spaceDown)
            XCTAssertFalse(overlay.took(key))
        }
    }

    /// The pen's line keeps its shape and stays inside the layer whole.
    func testACarriedPenLineStaysInsideTheLayer() throws {
        let overlay = mount()
        session.tool = .pen
        drag(overlay, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160), letGo: false)
        let drawn = try XCTUnwrap(overlay.press)
        XCTAssertNil(overlay.heard(space(.keyDown)))
        move(overlay, to: CGPoint(x: -400, y: 160))
        let carried = try XCTUnwrap(overlay.press)
        XCTAssertEqual(carried.count, drawn.count)
        XCTAssertEqual(carried.map(\.x).min(), overlay.bounds.minX)
        XCTAssertEqual(zip(carried, drawn).map { $0.x - $1.x }.max(), -100)
        XCTAssertEqual(carried.map(\.y), drawn.map(\.y))
    }

    /// A press that has not left its click is no stroke: Space does not
    /// move its point, so the click still picks where it was made.
    func testSpaceDuringAClickCarriesNothing() throws {
        let overlay = mount()
        session.tool = .box
        overlay.mouseDown(with: event(.leftMouseDown, CGPoint(x: 100, y: 100), on: overlay))
        XCTAssertNil(overlay.heard(space(.keyDown)))
        move(overlay, to: CGPoint(x: 101, y: 101))
        XCTAssertEqual(overlay.press?.first, CGPoint(x: 100, y: 100))
        overlay.mouseUp(with: event(.leftMouseUp, CGPoint(x: 101, y: 101), on: overlay))
        XCTAssertEqual(page.picks, 1)
        XCTAssertNil(overlay.heard(space(.keyUp)))
    }

    /// Through the app's own event loop, as a key reaches the layer: the
    /// monitor is there for a press, hears Space there, and is gone after
    /// it. That it takes the key from the note is `heard` returning nil,
    /// above; the window here is never key, so no key reaches a view.
    func testTheSpaceMonitorIsThereForAPressAndGoneAfterIt() throws {
        let overlay = mount()
        session.tool = .box
        XCTAssertNil(overlay.spaceMonitor, "none before a press")
        drag(overlay, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160), letGo: false)
        XCTAssertNotNil(overlay.spaceMonitor)

        NSApp.sendEvent(space(.keyDown))
        XCTAssertTrue(overlay.spaceDown, "heard through the app's own loop")
        move(overlay, to: CGPoint(x: 230, y: 180))
        XCTAssertEqual(overlay.press?.first, CGPoint(x: 130, y: 120))

        overlay.mouseUp(with: event(.leftMouseUp, CGPoint(x: 230, y: 180), on: overlay))
        XCTAssertNotNil(overlay.spaceMonitor, "Space is still down")
        NSApp.sendEvent(space(.keyUp))
        XCTAssertNil(overlay.spaceMonitor, "gone with the key")
        XCTAssertFalse(overlay.spaceDown)
    }

    /// A press that ends with no mouse-up the layer hears (it went off, or
    /// the window lost the keyboard) leaves no monitor behind.
    func testNoSpaceMonitorOutlivesALayerThatWentOff() throws {
        let overlay = mount()
        session.tool = .box
        drag(overlay, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160), letGo: false)
        _ = overlay.heard(space(.keyDown))
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: window)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        XCTAssertNil(overlay.spaceMonitor)
        XCTAssertFalse(overlay.spaceDown)
    }

    /// Held at the layer's edge and the pointer carried on past it, the
    /// stroke is where the pointer would have it as soon as it is back, not
    /// by as far as it overshot.
    func testACarriedStrokeAtTheEdgeDoesNotDriftFromThePointer() throws {
        let overlay = mount()
        session.tool = .box
        drag(overlay, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160), letGo: false)
        XCTAssertNil(overlay.heard(space(.keyDown)))
        let far = overlay.bounds.maxX + 100
        move(overlay, to: CGPoint(x: far, y: 160))
        XCTAssertEqual(overlay.press?.map(\.x).max(), overlay.bounds.maxX, "held at the edge")
        // 100 back from where it went out is still past the edge: no move.
        move(overlay, to: CGPoint(x: far - 100, y: 160))
        XCTAssertEqual(overlay.press?.map(\.x).max(), overlay.bounds.maxX)
        // Back by as much as the stroke was carried: where the pointer has it.
        move(overlay, to: CGPoint(x: 200 + 50, y: 160))
        XCTAssertEqual(overlay.press?.last, CGPoint(x: 250, y: 160))
        XCTAssertEqual(overlay.press?.first, CGPoint(x: 150, y: 100))
    }

    /// A Space still down when the next press begins is not typed into the
    /// note, and carries nothing: that stroke is drawn.
    func testASpaceStillDownIsNotTypedAndCarriesNothingInTheNextPress() throws {
        let overlay = mount()
        session.tool = .box
        drag(overlay, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160), letGo: false)
        XCTAssertNil(overlay.heard(space(.keyDown)))
        overlay.mouseUp(with: event(.leftMouseUp, CGPoint(x: 200, y: 160), on: overlay))

        drag(overlay, from: CGPoint(x: 100, y: 250), to: CGPoint(x: 140, y: 270), letGo: false)
        XCTAssertNil(overlay.heard(space(.keyDown, repeating: true)), "not typed")
        move(overlay, to: CGPoint(x: 180, y: 300))
        XCTAssertEqual(overlay.press?.first, CGPoint(x: 100, y: 250), "drawn on, not carried")
        XCTAssertEqual(overlay.press?.last, CGPoint(x: 180, y: 300))
        XCTAssertNil(overlay.heard(space(.keyUp)))
    }

    // MARK: - One note in two windows

    /// A layer on the same note in a window of its own, over a preview of
    /// its own, as a file shown in a second window has.
    private func mountElsewhere() -> MarkupOverlayView {
        let size = NSSize(width: 600, height: 400)
        let other = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                             backing: .buffered, defer: false)
        other.isReleasedWhenClosed = false
        others.append(other)
        let otherRoot = NSView(frame: NSRect(origin: .zero, size: size))
        other.contentView = otherRoot
        let otherPreview = NSView(frame: otherRoot.bounds)
        otherRoot.addSubview(otherPreview)
        let overlay = MarkupOverlayView(session: session, surface: page)
        overlay.follow(otherPreview)
        otherRoot.addSubview(overlay, positioned: .above, relativeTo: otherPreview)
        otherRoot.layoutSubtreeIfNeeded()
        settle()
        return overlay
    }

    /// The file in mark-up in two windows, and the newer one closed: the
    /// marks go to the one left. They were let go of, so the one left drew
    /// no new mark and its preview was no longer followed.
    func testWhenTheLayerWithTheMarksGoesTheOtherOnTheNoteTakesThem() throws {
        let first = mount()
        drag(first, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160))
        settle()
        let second = mountElsewhere()
        XCTAssertTrue(session.overlay === second)
        XCTAssertTrue(page.attached === second)
        XCTAssertTrue(second.hasMarks)
        XCTAssertNotNil(second.markLayers[1])
        XCTAssertFalse(first.hasMarks, "placed through the other window's preview")

        second.removeFromSuperview()
        settle()
        XCTAssertTrue(session.overlay === first)
        XCTAssertTrue(page.attached === first)
        XCTAssertTrue(page.isActive, "the layer left was let go of with the one that went")
        XCTAssertTrue(first.hasMarks)

        drag(first, from: CGPoint(x: 300, y: 100), to: CGPoint(x: 400, y: 160))
        settle()
        XCTAssertEqual(session.marks.map(\.number), [1, 2])
        XCTAssertNotNil(first.markLayers[2], "a new mark is drawn on the layer left")
    }

    /// The file in mark-up in two windows: a press in the one without the
    /// marks takes them, and what it draws is tied through its own preview.
    func testAPressOnTheOtherLayerOnTheNoteTiesThroughIt() throws {
        let first = mount()
        let second = mountElsewhere()
        XCTAssertTrue(session.overlay === second)

        drag(first, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160))
        settle()
        XCTAssertEqual(session.marks.map(\.number), [1])
        XCTAssertEqual(page.tiedThrough.last, ObjectIdentifier(first), "tied through the other window's layer")
        XCTAssertTrue(session.overlay === first)
        XCTAssertTrue(first.hasMarks)
        XCTAssertNotNil(first.markLayers[1])
        XCTAssertFalse(second.hasMarks)

        // The first going leaves the second with the marks.
        first.removeFromSuperview()
        settle()
        XCTAssertTrue(session.overlay === second)
        XCTAssertNotNil(second.markLayers[1])
        XCTAssertTrue(page.isActive)

        // And the last going lets the preview go.
        second.removeFromSuperview()
        settle()
        XCTAssertNil(session.overlay)
        XCTAssertFalse(page.isActive)
    }

    // MARK: - Pins

    /// A pin is pressed only while it is drawn. A mark whose content went
    /// is hidden, its pin with it, and a press where the pin was begins a
    /// drawing like any other.
    func testAPressWhereAHiddenMarksPinWasDrawsAMark() throws {
        let overlay = mount()
        session.tool = .box
        drag(overlay, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160))
        XCTAssertEqual(session.marks.map(\.number), [1])

        // Scrolled far below the mark: it leaves a pin at the top edge.
        page.content.y -= 1000
        overlay.place()
        let layer = try XCTUnwrap(overlay.markLayers[1])
        let pin = try XCTUnwrap(layer.pin, "a mark out of view leaves a pin")
        let at = CGPoint(x: pin.midX, y: pin.midY)
        XCTAssertEqual(overlay.pinned(at: at), 1)

        // What it was on is gone: the mark is hidden, and so is its pin.
        page.forget(1)
        overlay.place()
        XCTAssertTrue(layer.isHidden)
        XCTAssertNil(overlay.pinned(at: at))
        drag(overlay, from: at, to: CGPoint(x: at.x + 100, y: at.y + 60))
        XCTAssertEqual(session.marks.map(\.number), [1, 2], "the hidden pin took the press")
    }

    // MARK: - The note's undo

    /// A tab moving rows has a new layer before the old one is taken down,
    /// both on the same note. What was typed can still be undone after.
    func testUndoOutlivesTheBarALayerMadeAnewReplaces() throws {
        let old = mount()
        old.noteBar.textView.insertText("make it bigger", replacementRange: NSRange(location: 0, length: 0))
        settle()
        XCTAssertTrue(session.undo.canUndo)

        let new = mount()
        old.removeFromSuperview()
        settle()
        XCTAssertTrue(session.overlay === new)
        XCTAssertTrue(session.undo.canUndo, "the new bar's undo was cleared by the old one going")
        session.undo.undo()
        XCTAssertEqual(session.text.string, "")
        XCTAssertEqual(new.noteBar.textView.string, "")
        session.undo.redo()
        XCTAssertEqual(new.noteBar.textView.string, "make it bigger")

        // The last bar on the note going takes the stack with it.
        new.removeFromSuperview()
        settle()
        XCTAssertFalse(session.undo.canUndo)
    }

    /// A note longer than the bar's six lines scrolls, and the line being
    /// typed on stays in sight. The text view stayed the box's height once,
    /// its words ran on below the bar and nothing scrolled.
    func testALongNoteScrollsAndKeepsTheCaretInSight() throws {
        let overlay = mount()
        let text = overlay.noteBar.textView
        window.makeFirstResponder(text)
        for line in 1...12 {
            if line > 1 { text.insertNewlineIgnoringFieldEditor(nil) }
            text.insertText("line \(line)", replacementRange: text.selectedRange())
            settle()
        }
        let scroll = try XCTUnwrap(text.enclosingScrollView)
        let visible = scroll.contentView.bounds
        XCTAssertGreaterThan(text.frame.height, visible.height, "the text view grows past the box")
        XCTAssertGreaterThan(visible.minY, 0, "the note scrolled to its end")
        let caret = text.firstRect(forCharacterRange: text.selectedRange(), actualRange: nil)
        let inText = text.convert(window.convertFromScreen(caret), from: nil)
        XCTAssertTrue(visible.insetBy(dx: -1, dy: -1).contains(inText), "caret \(inText) out of \(visible)")
        // Its line whole, not cut by the bar's edge.
        XCTAssertEqual(visible.maxY, text.frame.height, accuracy: 1)
    }

    /// Lines typed into the note as a person types them, one Return apart.
    private func type(_ lines: [String], into overlay: MarkupOverlayView) {
        let text = overlay.noteBar.textView
        window.makeFirstResponder(text)
        for (index, line) in lines.enumerated() {
            if index > 0 { text.insertNewlineIgnoringFieldEditor(nil) }
            text.insertText(line, replacementRange: text.selectedRange())
            settle()
        }
    }

    /// Whether the line the caret is on is in the note's box.
    private func caretInSight(_ overlay: MarkupOverlayView) throws -> Bool {
        let text = overlay.noteBar.textView
        let layout = try XCTUnwrap(text.layoutManager)
        let end = NSMaxRange(text.selectedRange())
        let line = end < (text.string as NSString).length || layout.extraLineFragmentRect.isEmpty
            ? layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: max(end - 1, 0)),
                                      effectiveRange: nil)
            : layout.extraLineFragmentRect
        let box = try XCTUnwrap(text.enclosingScrollView).contentView.bounds
        return box.minY <= line.minY + 1 && line.maxY <= box.maxY + 1
    }

    /// A long note put back (its layer left the window and came back) opens
    /// at its caret, and not at its first lines.
    func testALongNoteComesBackAtItsCaret() throws {
        let overlay = mount()
        type((1...12).map { "line \($0)" }, into: overlay)
        overlay.removeFromSuperview()
        settle()
        root.addSubview(overlay, positioned: .above, relativeTo: preview)
        settle()
        let box = try XCTUnwrap(overlay.noteBar.textView.enclosingScrollView).contentView.bounds
        XCTAssertGreaterThan(box.minY, 0, "the note opened at its top")
        XCTAssertTrue(try caretInSight(overlay))
    }

    /// The preview made narrower wraps a long note onto more lines: the
    /// caret, in sight before, stays in sight. A note scrolled back to read
    /// stays where it was through a resize.
    func testAResizeKeepsTheCaretOrTheReadingPlace() throws {
        let overlay = mount()
        type((1...10).map { "line \($0), long enough to wrap when the preview is narrow" }, into: overlay)
        XCTAssertTrue(try caretInSight(overlay))

        preview.frame.size.width = 320
        settle()
        XCTAssertTrue(try caretInSight(overlay), "the caret went out of sight as the words wrapped")

        let text = overlay.noteBar.textView
        text.scroll(.zero)
        settle()
        XCTAssertFalse(try caretInSight(overlay))
        preview.frame.size.width = 600
        settle()
        let box = try XCTUnwrap(text.enclosingScrollView).contentView.bounds
        XCTAssertEqual(box.minY, 0, "a resize jumped the note back to its caret")
    }

    /// The note cleared as the trash button clears it: one edit of the text.
    private func clear(_ overlay: MarkupOverlayView) {
        let text = overlay.noteBar.textView
        text.breakUndoCoalescing()
        text.insertText("", replacementRange: NSRange(location: 0, length: session.text.length))
        text.breakUndoCoalescing()
        settle()
    }

    private func click(_ overlay: MarkupOverlayView, at point: CGPoint) {
        overlay.mouseDown(with: event(.leftMouseDown, point, on: overlay))
        overlay.mouseUp(with: event(.leftMouseUp, point, on: overlay))
        settle()
    }

    /// Two boxes drawn, each its own turn of the run loop, which is what
    /// closes an undo group: one group for both and ⌘Z took both out.
    private func drawTwo(_ overlay: MarkupOverlayView) {
        drag(overlay, from: CGPoint(x: 100, y: 100), to: CGPoint(x: 200, y: 160))
        settle()
        drag(overlay, from: CGPoint(x: 300, y: 100), to: CGPoint(x: 400, y: 160))
        settle()
    }

    /// Cleared, then a click on nothing: no mark was made, so nothing has
    /// started over, and ⌘Z still brings the note back. The count started
    /// over at the click, before the page had answered, and took the undo
    /// with it.
    func testAClickThatMakesNoMarkAfterClearingKeepsTheUndo() throws {
        let overlay = mount()
        drawTwo(overlay)
        XCTAssertEqual(session.marks.map(\.number), [1, 2])

        clear(overlay)
        XCTAssertTrue(session.marks.isEmpty)
        page.picksNothing = true
        click(overlay, at: CGPoint(x: 300, y: 300))
        XCTAssertEqual(page.picks, 1)
        XCTAssertTrue(session.marks.isEmpty)
        XCTAssertEqual(session.upcomingNumber, 1, "the next mark still counts from 1")

        XCTAssertTrue(session.undo.canUndo, "the click on nothing took the undo")
        session.undo.undo()
        XCTAssertEqual(session.marks.map(\.number), [1, 2])
        XCTAssertNotNil(page.placement(of: 1))
        XCTAssertNotNil(page.placement(of: 2))
        XCTAssertEqual(session.upcomingNumber, 3)
    }

    /// Cleared, then a mark made: it is 1, and the cleared marks are let go
    /// for good, on the page too. An undo takes the new chip out and
    /// brings none of the old ones back beside it.
    func testAMarkMadeAfterClearingStartsOverAndLetsTheClearedGo() throws {
        let overlay = mount()
        drawTwo(overlay)
        clear(overlay)

        click(overlay, at: CGPoint(x: 300, y: 300))
        XCTAssertEqual(session.marks.map(\.number), [1])
        XCTAssertEqual(session.mark(1)?.shape, .thing, "the new mark, not the cleared drawing")
        XCTAssertNil(page.placement(of: 2), "the cleared mark is still tied on the page")

        session.undo.undo()
        XCTAssertTrue(session.marks.isEmpty)
        XCTAssertFalse(session.undo.canUndo)
    }

    // MARK: - Copy, and the agent's prompt

    private func waitUntil(_ condition: () -> Bool, timeout: TimeInterval = 3) {
        let end = Date().addingTimeInterval(timeout)
        while !condition(), Date() < end { RunLoop.current.run(until: Date().addingTimeInterval(0.01)) }
    }

    /// A button in the bar, by the name it gives VoiceOver.
    private func button(in view: NSView, named test: (String) -> Bool) -> NSButton? {
        for sub in view.subviews {
            if let button = sub as? NSButton, let name = button.accessibilityLabel(), test(name) { return button }
            if let found = button(in: sub, named: test) { return found }
        }
        return nil
    }

    private func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: window.windowNumber, context: nil, characters: "\r",
                         charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: code)!
    }

    /// ⌘C a few words of the note, move the caret, ⌘V them there: through
    /// the window, as a key equivalent reaches the note in the app.
    func testWordsAreCopiedAndPastedWithinTheNote() throws {
        let overlay = mount()
        let text = overlay.noteBar.textView
        let clipboard = NSPasteboard(name: .init("wortel-note-paste-tests-\(UUID().uuidString)"))
        defer { clipboard.releaseGlobally() }
        text.pasteboard = clipboard
        window.makeFirstResponder(text)
        text.insertText("make it bigger", replacementRange: NSRange(location: 0, length: 0))
        text.setSelectedRange(NSRange(location: 8, length: 6))
        func command(_ letter: String, _ code: UInt16) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command], timestamp: 1,
                             windowNumber: window.windowNumber, context: nil, characters: letter,
                             charactersIgnoringModifiers: letter, isARepeat: false, keyCode: code)!
        }
        XCTAssertTrue(window.performKeyEquivalent(with: command("c", 8)))
        XCTAssertEqual(clipboard.string(forType: .string), "bigger")
        text.setSelectedRange(NSRange(location: 0, length: 0))
        XCTAssertTrue(window.performKeyEquivalent(with: command("v", 9)))
        XCTAssertEqual(session.text.string, "biggermake it bigger")
    }

    /// The buttons say a copy is under way the moment it starts. Nothing
    /// told the bar, so Copy stayed as it was for the second a page's
    /// picture takes, and its spinner never showed.
    func testTheBarSaysACopyHasStarted() throws {
        let overlay = mount()
        drawTwo(overlay)
        let copy = try XCTUnwrap(button(in: overlay.noteBar) { $0 == "Copy" })
        XCTAssertTrue(copy.isEnabled)
        session.copyNote()
        XCTAssertTrue(session.isCopying)
        XCTAssertFalse(copy.isEnabled, "the bar was not told the copy started")
        waitUntil { !session.isCopying }
        XCTAssertNotNil(session.pasteboard.string(forType: .string))
    }

    /// ⌘Return: the note goes to the agent's prompt, and the clipboard is
    /// left as it was. Mark-up goes off, as after a copy.
    func testCommandReturnPutsTheNoteInThePromptAndNotOnTheClipboard() throws {
        var typed: [String] = []
        MarkupSession.agentSession = { _ in UUID() }
        MarkupSession.agentPrompt = { _, _ in { typed.append($0) } }
        let overlay = mount()
        drawTwo(overlay)
        session.pasteboard.clearContents()
        session.pasteboard.setString("what was there", forType: .string)
        session.copyNote(intoPrompt: true)
        waitUntil { !session.isCopying }
        XCTAssertEqual(typed.count, 1)
        XCTAssertTrue(typed.first?.contains("box") == true, "not the note: \(typed)")
        XCTAssertEqual(session.pasteboard.string(forType: .string), "what was there")
        XCTAssertFalse(session.isOn)
        XCTAssertFalse(session.justCopied, "the header says Copied, and nothing was")
    }

    /// The note is for the session that was in front at the key. One
    /// switched to while the pictures were written is not asked about.
    func testTheNoteIsForTheSessionInFrontAtTheKey() throws {
        let first = UUID(), second = UUID()
        var asked: [UUID] = []
        MarkupSession.agentSession = { _ in first }
        MarkupSession.agentPrompt = { _, id in asked.append(id); return nil }
        let overlay = mount()
        drawTwo(overlay)
        session.copyNote(intoPrompt: true)
        MarkupSession.agentSession = { _ in second }
        waitUntil { !session.isCopying }
        XCTAssertEqual(asked, [first])
    }

    /// ⌘Return with no agent's button: the spinner is on Copy, not in the
    /// corner where the hidden button's empty frame put it.
    func testCommandReturnWithNoAgentSpinsOnCopy() throws {
        let overlay = mount()
        drawTwo(overlay)
        let bar = overlay.noteBar
        let copy = try XCTUnwrap(button(in: bar) { $0 == "Copy" })
        func spinner(in view: NSView) -> NSProgressIndicator? {
            for sub in view.subviews {
                if let found = sub as? NSProgressIndicator { return found }
                if let found = spinner(in: sub) { return found }
            }
            return nil
        }
        let spin = try XCTUnwrap(spinner(in: bar))
        session.copyNote(intoPrompt: true)
        bar.layoutSubtreeIfNeeded()
        let middle = bar.convert(NSPoint(x: spin.frame.midX, y: spin.frame.midY), from: spin.superview)
        XCTAssertTrue(bar.convert(copy.frame, from: copy.superview).contains(middle),
                      "spinner at \(middle), Copy at \(copy.frame)")
        waitUntil { !session.isCopying }
    }

    /// With nowhere to put it (no agent, asleep, asking, not reporting),
    /// ⌘Return copies, as Return does.
    func testCommandReturnCopiesWhenThereIsNoPromptToPutItIn() throws {
        MarkupSession.agentSession = { _ in UUID() }
        MarkupSession.agentPrompt = { _, _ in nil }
        let overlay = mount()
        drawTwo(overlay)
        session.pasteboard.clearContents()
        session.copyNote(intoPrompt: true)
        waitUntil { !session.isCopying }
        XCTAssertTrue(session.pasteboard.string(forType: .string)?.contains("box") == true)
    }

    /// ⌘Return in the note, from the main keys and the keypad's Enter (which
    /// carries `.numericPad`); Return alone is not taken as a key equivalent.
    func testCommandReturnInTheNoteIsTaken() throws {
        let overlay = mount()
        let text = overlay.noteBar.textView
        var pressed = 0
        text.onCommandReturn = { pressed += 1 }
        window.makeFirstResponder(text)
        XCTAssertTrue(text.performKeyEquivalent(with: key(36, [.command])))
        XCTAssertTrue(text.performKeyEquivalent(with: key(76, [.command, .numericPad])))
        XCTAssertFalse(text.performKeyEquivalent(with: key(36, [.command, .shift])))
        XCTAssertFalse(text.performKeyEquivalent(with: key(36, [])))
        XCTAssertEqual(pressed, 2)
    }

    /// The agent's button is there only with an agent to put the note in,
    /// and named after it.
    func testTheAgentsButtonIsThereOnlyWithAnAgent() throws {
        let overlay = mount()
        drawTwo(overlay)
        overlay.noteBar.update()
        let agent = { self.button(in: overlay.noteBar) { $0.hasPrefix("Put in") } }
        XCTAssertTrue(agent()?.isHidden ?? true, "a button with no agent beside the note")
        MarkupSession.agentName = { _ in "Codex" }
        overlay.noteBar.update()
        let shown = try XCTUnwrap(agent())
        XCTAssertFalse(shown.isHidden)
        XCTAssertEqual(shown.accessibilityLabel(), "Put in Codex\u{2019}s Prompt")
    }

    /// Esc while the pictures are written: the person has gone elsewhere.
    /// The note is copied, as Return's is then, and nothing is typed.
    func testCommandReturnThenEscTypesNothing() throws {
        var typed: [String] = []
        MarkupSession.agentSession = { _ in UUID() }
        MarkupSession.agentPrompt = { _, _ in { typed.append($0) } }
        let overlay = mount()
        drawTwo(overlay)
        session.pasteboard.clearContents()
        session.copyNote(intoPrompt: true)
        session.escape()
        waitUntil { !session.isCopying }
        XCTAssertTrue(typed.isEmpty, "typed after Esc: \(typed)")
        XCTAssertTrue(session.pasteboard.string(forType: .string)?.contains("box") == true)
    }

    /// A button left from before (its agent quit, or began asking): no
    /// session at the key, so the copy is a copy, and spins on Copy.
    func testALeftOverAgentsButtonSpinsOnCopy() throws {
        MarkupSession.agentName = { _ in "Claude" }
        MarkupSession.agentSession = { _ in nil }
        let overlay = mount()
        drawTwo(overlay)
        overlay.noteBar.update()
        session.copyNote(intoPrompt: true)
        XCTAssertFalse(session.copyIntoPrompt)
        waitUntil { !session.isCopying }
    }
}
