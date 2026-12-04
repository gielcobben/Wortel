import PDFKit
import SwiftUI
import XCTest

/// A PDF: its preview (`PDFPreview`) and mark-up over it
/// (`PDFMarkupSurface`), against PDFKit's real view in a window that is
/// never shown, and PDFs drawn here with words and coloured squares at
/// known places.
@MainActor
final class MarkupPDFTests: XCTestCase {
    /// Counts from the top-left, as the mark-up layer does.
    private final class Layer: NSView {
        override var isFlipped: Bool { true }
    }

    private var window: NSWindow!
    private var layer: Layer!
    private let views = MarkupViews()
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("wortel-pdf-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        window?.close()
        window = nil
        layer = nil
        if let directory { try? FileManager.default.removeItem(at: directory) }
    }

    // MARK: - PDFs to read

    /// The colour of each page's square, in turn.
    private static let colours: [NSColor] = [.red, .green, .blue, .magenta, .cyan, .orange]

    /// A PDF of US-letter pages, 612 by 792 points. On each, `lines` lines
    /// of words from 72 points down, 20 points apart, and a square of the
    /// page's colour, 100 points a side, 400 points in and 600 down.
    /// `before` lines are put above the first on every page, as an edit
    /// above it would.
    private func pdfData(pages: Int, lines: Int = 20, before: [String] = [],
                         text: (Int, Int) -> String = { "Page \($0 + 1) line \($1 + 1) of the report" }) -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let consumer = CGDataConsumer(data: data as CFMutableData)!
        let context = CGContext(consumer: consumer, mediaBox: &box, nil)!
        for page in 0..<pages {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            let words = before + (0..<lines).map { text(page, $0) }
            for (index, line) in words.enumerated() {
                (line as NSString).draw(at: NSPoint(x: 72, y: 792 - 72 - 12 - CGFloat(index) * 20),
                                        withAttributes: [.font: NSFont.systemFont(ofSize: 12)])
            }
            Self.colours[page % Self.colours.count].setFill()
            NSRect(x: 400, y: 792 - 600 - 100, width: 100, height: 100).fill()
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        return data as Data
    }

    /// `lines` flowing over pages, 30 to a page, as a document set in type
    /// flows: a line pushed down past the last on a page is on the next.
    private func flowing(_ lines: [String]) throws -> PDFDocument {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let context = CGContext(consumer: CGDataConsumer(data: data as CFMutableData)!, mediaBox: &box, nil)!
        for start in stride(from: 0, to: lines.count, by: 30) {
            context.beginPDFPage(nil)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            for (index, line) in lines[start..<min(start + 30, lines.count)].enumerated() {
                (line as NSString).draw(at: NSPoint(x: 72, y: 792 - 72 - 12 - CGFloat(index) * 20),
                                        withAttributes: [.font: NSFont.systemFont(ofSize: 12)])
            }
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
        }
        context.closePDF()
        return try XCTUnwrap(PDFDocument(data: data as Data))
    }

    private func document(pages: Int, lines: Int = 20, before: [String] = []) throws -> PDFDocument {
        try XCTUnwrap(PDFDocument(data: pdfData(pages: pages, lines: lines, before: before)))
    }

    // MARK: - The view and the layer

    /// A `PDFView` filling a window that is never shown, at 1:1, the top
    /// of the first page at the top, and the layer over it.
    private func mount(_ pdf: PDFDocument, size: NSSize = NSSize(width: 700, height: 500)) -> PDFView {
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        window.contentView = root
        let view = PDFView(frame: root.bounds)
        view.displayMode = .singlePageContinuous
        view.autoScales = false
        view.document = pdf
        view.scaleFactor = 1
        root.addSubview(view)
        layer = Layer(frame: root.bounds)
        root.addSubview(layer)
        settle()
        view.go(to: pdf.page(at: 0)!)
        settle()
        views.sign(pdf: view)
        return view
    }

    private func settle() {
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
    }

    /// Held as `any MarkupSurface`, as the layer holds it.
    private func surface(moved: @escaping () -> Void = {}) -> any MarkupSurface {
        let surface: any MarkupSurface = PDFMarkupSurface(views: views)
        surface.attach(to: layer)
        surface.activate(moved: moved)
        return surface
    }

    private func tie(_ surface: any MarkupSurface, _ number: Int, to box: CGRect) -> MarkTie? {
        var answer: MarkTie?
        surface.tie(number, to: box, at: CGPoint(x: box.midX, y: box.midY)) { answer = $0 }
        return answer
    }

    private func pick(_ surface: any MarkupSurface, _ number: Int, at point: CGPoint, unless: [Int] = []) -> MarkPick? {
        var answer: MarkPick?
        surface.pick(number, at: point, unless: unless) { answer = $0 }
        return answer
    }

    /// Where a point of page `index`, counted from its top-left, is in the
    /// layer.
    private func point(_ x: CGFloat, _ y: CGFloat, page index: Int, in view: PDFView) -> CGPoint {
        let page = view.document!.page(at: index)!
        return layer.convert(view.convert(CGPoint(x: x, y: 792 - y), from: page), from: view)
    }

    private func scroll(_ view: PDFView, by y: CGFloat) {
        let scroll = view.documentView!.enclosingScrollView!
        let clip = scroll.contentView
        clip.scroll(to: CGPoint(x: clip.bounds.minX, y: clip.bounds.minY + y))
        scroll.reflectScrolledClipView(clip)
    }

    // MARK: - Marks

    func testADrawnMarkIsOnItsPageAndScrollsAndZoomsWithIt() throws {
        let view = mount(try document(pages: 4))
        var heard = 0
        let surface = surface { heard += 1 }
        // A box around page 1's square.
        let corner = point(400, 600, page: 0, in: view)
        let box = CGRect(x: corner.x - 10, y: corner.y - 10, width: 120, height: 120)
        let made = try XCTUnwrap(tie(surface, 1, to: box))
        XCTAssertEqual(made.details.page, 1)
        // Tied to the page: its corner, a point of the layer a point of it.
        let top = point(0, 0, page: 0, in: view)
        XCTAssertEqual(made.placement.origin.x, top.x, accuracy: 0.5)
        XCTAssertEqual(made.placement.origin.y, top.y, accuracy: 0.5)
        XCTAssertEqual(made.placement.scale, 1, accuracy: 0.001)

        // Scrolled 150 down: up the layer by as much, heard at once.
        scroll(view, by: 150)
        XCTAssertGreaterThan(heard, 0)
        XCTAssertEqual(try XCTUnwrap(surface.placement(of: 1)).origin.y, top.y - 150, accuracy: 0.5)

        // Zoomed to twice the size: the unit follows, and the page's corner
        // is where the page is now.
        view.scaleFactor = 2
        settle()
        let zoomed = try XCTUnwrap(surface.placement(of: 1))
        XCTAssertEqual(zoomed.scale, 2, accuracy: 0.001)
        let now = point(0, 0, page: 0, in: view)
        XCTAssertEqual(zoomed.origin.x, now.x, accuracy: 0.5)
        XCTAssertEqual(zoomed.origin.y, now.y, accuracy: 0.5)
    }

    func testADrawnMarkSaysTheWordsInsideIt() throws {
        let view = mount(try document(pages: 2))
        let surface = surface()
        // Around lines 2 and 3 of page 1: 92 and 112 points down, 12 tall.
        let from = point(60, 86, page: 0, in: view), to = point(500, 128, page: 0, in: view)
        let made = try XCTUnwrap(tie(surface, 1, to: CGRect(x: from.x, y: from.y, width: to.x - from.x, height: to.y - from.y)))
        let text = try XCTUnwrap(made.details.text)
        XCTAssertTrue(text.contains("Page 1 line 2 of the report"), text)
        XCTAssertTrue(text.contains("Page 1 line 3 of the report"), text)
        XCTAssertFalse(text.contains("line 5"), text)
    }

    func testAClickPicksTheLineUnderItAndOnlyWhereThereIsText() throws {
        let view = mount(try document(pages: 2))
        let surface = surface()
        // Line 4 of page 1 is 72 + 60 points down, its words from 72 in.
        let onLine = point(100, 72 + 60 + 6, page: 0, in: view)
        var outline: CGRect?
        surface.probe(at: onLine) { outline = $0 }
        XCTAssertTrue(try XCTUnwrap(outline).contains(onLine))

        guard case .tied(let made)? = pick(surface, 1, at: onLine) else { return XCTFail("nothing picked") }
        XCTAssertEqual(made.name, "line \"Page 1 line 4 of the report\"")
        XCTAssertEqual(made.details.kind, "line")
        XCTAssertEqual(made.details.page, 1)
        XCTAssertEqual(made.details.text, "Page 1 line 4 of the report")
        XCTAssertEqual(made.placement.box(of: .thing).midY, try XCTUnwrap(outline).midY, accuracy: 0.5)

        // The same line again is that mark.
        guard case .already(1)? = pick(surface, 2, at: onLine, unless: [1]) else { return XCTFail("picked twice") }
        // In the margin, and on the square: no words, nothing picked.
        XCTAssertNil(pick(surface, 2, at: point(20, 300, page: 0, in: view)))
        XCTAssertNil(pick(surface, 2, at: point(450, 650, page: 0, in: view)))
        surface.probe(at: point(20, 300, page: 0, in: view)) { outline = $0 }
        XCTAssertNil(outline)
    }

    /// A PDF built again with two lines added above: the picked line is
    /// where its words are now. Built again without it, it has no place.
    func testAPickedLineFindsItsWordsWhenThePDFIsMadeAgain() throws {
        let view = mount(try document(pages: 2))
        let surface = surface()
        guard case .tied? = pick(surface, 1, at: point(100, 72 + 60 + 6, page: 0, in: view)) else {
            return XCTFail("nothing picked")
        }
        let before = try XCTUnwrap(surface.placement(of: 1)).origin.y

        view.document = try document(pages: 2, before: ["A new first line", "And another"])
        // A new document opens a few points off where the last was scrolled
        // to: put the view where it was, to compare.
        view.go(to: view.document!.page(at: 0)!)
        settle()
        views.changed()
        XCTAssertEqual(try XCTUnwrap(surface.placement(of: 1)).origin.y, before + 40, accuracy: 0.5)

        // Its line gone: no place, and none guessed.
        view.document = try XCTUnwrap(PDFDocument(data: pdfData(pages: 2) { page, line in
            line == 3 ? "Something else entirely" : "Page \(page + 1) line \(line + 1) of the report"
        }))
        settle()
        views.changed()
        XCTAssertNil(surface.placement(of: 1))
    }

    /// Its line renamed, while another line starts with the same words: no
    /// place, not a place inside the other line.
    func testAPickedLineIsFoundOnlyAsAWholeLine() throws {
        func lines(_ heading: String) -> [String] {
            ["Introduction", heading, "Some words", "Results and discussion", "Grand Total"]
        }
        let view = mount(try flowing(lines("Results")))
        let surface = surface()
        guard case .tied? = pick(surface, 1, at: point(80, 72 + 20 + 6, page: 0, in: view)) else {
            return XCTFail("nothing picked")
        }
        view.document = try flowing(lines("Findings"))
        settle()
        views.changed()
        XCTAssertNil(surface.placement(of: 1))
    }

    /// A line printed from a browser, as PDFKit gives it: runs with no
    /// spaces in them, a space being the gap between two (the runs and
    /// their places are those of a real CV, measured 2026-11-29). One line
    /// as the eye reads it; a column far to the right stays its own.
    func testRunsOfOneRowAreReadAsOneLineWithItsSpaces() {
        func run(_ text: String, _ x: CGFloat, _ width: CGFloat, y: CGFloat = 731.7) -> PDFLines.Line {
            .init(text: text, box: CGRect(x: x, y: y, width: width, height: 9.6))
        }
        let runs = [
            run("he scenes u", 91.27, 54.83), run("Behind", 54.0, 31.43), run("t", 88.13, 3.14),
            run("n", 146.10, 5.67), run("t", 151.78, 3.14), run("i", 154.92, 2.32), run("l", 157.24, 2.32),
            run("i", 162.27, 2.32), run("t matt", 164.59, 25.92), run("ers.", 190.42, 16),
            // A column of its own, 150 points on.
            run("Toronto", 360, 35),
            // The next row down.
            run("Ten-plus years", 54.0, 70, y: 718.96),
        ]
        let lines = PDFLines.join(runs)
        XCTAssertEqual(lines.map(\.text), ["Behind the scenes until it matters.", "Toronto", "Ten-plus years"])
        // A row's next run is measured against its first: a row does not
        // take in the one below by growing.
        let stepped = PDFLines.join([
            .init(text: "Top", box: CGRect(x: 0, y: 100, width: 20, height: 10)),
            .init(text: "low", box: CGRect(x: 22, y: 95, width: 20, height: 10)),
            .init(text: "Below", box: CGRect(x: 44, y: 89, width: 20, height: 10)),
        ])
        XCTAssertEqual(stepped.map(\.text), ["Top low", "Below"])
        XCTAssertEqual(lines[0].box.minX, 54, accuracy: 0.01)
        XCTAssertEqual(lines[0].box.maxX, 206.42, accuracy: 0.01)
    }

    /// Lines added above push a picked line onto the next page: it is found
    /// there, and the details say that page, with its box on it.
    func testAPickedLinePushedOntoTheNextPageSaysItsNewPage() throws {
        let body = (1...40).map { "Line \($0) of the paper" }
        let view = mount(try flowing(body), size: NSSize(width: 700, height: 900))
        let surface = surface()
        // Line 29, the second last on page 1: 72 + 28 * 20 down.
        guard case .tied(let made)? = pick(surface, 1, at: point(100, 72 + 560 + 6, page: 0, in: view)) else {
            return XCTFail("nothing picked")
        }
        XCTAssertEqual(made.details.page, 1)
        view.document = try flowing(["New one", "New two", "New three"] + body)
        settle()
        views.changed()
        let mark = Mark(number: 1, shape: .thing, name: made.name ?? "", picture: nil, details: made.details)
        var answer: MarkupWhole?
        surface.whole([mark]) { answer = $0 }
        let own = try XCTUnwrap(answer?.own[1])
        XCTAssertEqual(own.page, 2)
        // Line 29 is the second line of page 2 now: 92 points down it.
        XCTAssertEqual(own.bounds.minY, 92, accuracy: 4)
    }

    func testADrawnMarkStaysOnItsPageWhenThePDFIsMadeAgainAndGoesWithIt() throws {
        let view = mount(try document(pages: 3))
        let surface = surface()
        view.go(to: view.document!.page(at: 2)!)
        settle()
        let corner = point(400, 600, page: 2, in: view)
        XCTAssertEqual(try XCTUnwrap(tie(surface, 1, to: CGRect(x: corner.x, y: corner.y, width: 100, height: 100))).details.page, 3)

        view.document = try document(pages: 4)
        settle()
        views.changed()
        let placed = try XCTUnwrap(surface.placement(of: 1))
        let top = point(0, 0, page: 2, in: view)
        XCTAssertEqual(placed.origin.y, top.y, accuracy: 0.5)

        // Two pages now: page 3 is gone, and the mark with it.
        view.document = try document(pages: 2)
        settle()
        views.changed()
        XCTAssertNil(surface.placement(of: 1))
    }

    // MARK: - Pictures

    func testAMarksPictureIsDrawnFromThePageAndSharperThanTheScreen() throws {
        let view = mount(try document(pages: 2))
        view.scaleFactor = 0.5
        settle()
        view.go(to: view.document!.page(at: 0)!)
        settle()
        let surface = surface()
        // The square, shown at half its size: 50 points of the layer.
        let corner = point(400, 600, page: 0, in: view)
        let rect = CGRect(x: corner.x - 10, y: corner.y - 10, width: 70, height: 70)
        var capture: MarkCapture?
        surface.capture(rect) { capture = $0 }
        let cut = try XCTUnwrap(capture)
        XCTAssertEqual(cut.showing, rect.integral)
        // Two pixels a point of the page: four a point of the layer.
        XCTAssertEqual(cut.image.width, 280)
        let pixels = try XCTUnwrap(Pixels(cut.image))
        // The square's middle is red; its corner's outside is the page.
        XCTAssertEqual(pixels.at(x: 140, y: 140), .init(r: 255, g: 0, b: 0))
        XCTAssertEqual(pixels.at(x: 20, y: 20), .init(r: 255, g: 255, b: 255))
    }

    /// A page's annotations are in its pictures, as the view draws them: a
    /// filled field or a highlight drawn without them is blank paper.
    func testAPicturesHaveThePagesAnnotations() throws {
        let pdf = try document(pages: 1)
        let page = try XCTUnwrap(pdf.page(at: 0))
        // A green box, 100 points in and 300 down, 80 a side.
        let note = PDFAnnotation(bounds: CGRect(x: 100, y: 792 - 300 - 80, width: 80, height: 80), forType: .square,
                                 withProperties: nil)
        note.color = .green
        note.interiorColor = .green
        page.addAnnotation(note)
        let view = mount(pdf, size: NSSize(width: 700, height: 900))
        let surface = surface()
        let corner = point(100, 300, page: 0, in: view)
        var capture: MarkCapture?
        surface.capture(CGRect(x: corner.x, y: corner.y, width: 80, height: 80)) { capture = $0 }
        let pixels = try XCTUnwrap(Pixels(try XCTUnwrap(capture?.image)))
        let middle = pixels.at(x: pixels.width / 2, y: pixels.height / 2)
        XCTAssertTrue(middle.g > 150 && middle.r < 100, "\(middle)")
    }

    func testTheWholeIsThePagesWithMarksOneUnderTheOther() throws {
        let view = mount(try document(pages: 4))
        let surface = surface()
        var marks: [Mark] = []
        for (number, page) in [(1, 0), (2, 2)] {
            view.go(to: view.document!.page(at: page)!)
            settle()
            let corner = point(400, 600, page: page, in: view)
            let area = CGRect(x: corner.x, y: corner.y, width: 100, height: 100)
            let made = try XCTUnwrap(tie(surface, number, to: area))
            marks.append(Mark(number: number, shape: made.placement.shape(of: area, ink: [area.origin]),
                              name: "box", picture: nil, details: made.details, pen: .box))
        }
        var answer: MarkupWhole?
        surface.whole(marks) { answer = $0 }
        let whole = try XCTUnwrap(answer)
        // Pages 1 and 3, in their own points, with room between them.
        XCTAssertEqual(whole.size.width, 612, accuracy: 0.5)
        XCTAssertEqual(whole.size.height, 792 * 2 + PDFPicture.between, accuracy: 0.5)
        let second = try XCTUnwrap(whole.placements[2])
        XCTAssertEqual(second.origin.y, 792 + PDFPicture.between, accuracy: 0.5)
        XCTAssertEqual(second.box(of: marks[1].shape).minY, 792 + PDFPicture.between + 600, accuracy: 1)
        // What the details say: each its page, and its box on that page.
        XCTAssertEqual(whole.own[2]?.page, 3)
        XCTAssertEqual(try XCTUnwrap(whole.own[2]).bounds.minY, 600, accuracy: 1)
        XCTAssertEqual(try XCTUnwrap(whole.own[1]).bounds.minY, 600, accuracy: 1)

        // Drawn: page 1's red square, then page 3's blue one, two pixels a
        // point.
        guard case .canvas(let canvas) = whole.source else { return XCTFail("not drawn") }
        let pixels = try XCTUnwrap(Pixels(try XCTUnwrap(canvas.context.makeImage())))
        XCTAssertEqual(pixels.at(x: 900, y: 1300), .init(r: 255, g: 0, b: 0))
        XCTAssertEqual(pixels.at(x: 900, y: 2 * Int(792 + PDFPicture.between) + 1300), .init(r: 0, g: 0, b: 255))
        XCTAssertEqual(pixels.at(x: 600, y: 1580), .init(r: 255, g: 255, b: 255))
    }

    // MARK: - Through the layer

    /// A click on a line and a box drawn around a square, by the mouse on
    /// the real layer, then Return: what is copied and what is written.
    func testAClickAndABoxOnAPDFAreCopiedWithTheirPageAndWords() throws {
        // Tall enough for the whole of page 1, square and all.
        let view = mount(try document(pages: 2), size: NSSize(width: 700, height: 900))
        let folder = directory.appendingPathComponent("notes", isDirectory: true)
        let session = MarkupSession()
        session.store = MarkupStore(root: folder)
        session.pasteboard = NSPasteboard(name: .init("wortel-markup-pdf-tests-\(UUID().uuidString)"))
        defer { session.pasteboard.releaseGlobally() }
        let surface = PDFMarkupSurface(views: views)
        session.surface = surface
        session.place = .pdf
        session.subject = { .file(path: "/work/report.pdf", view: nil) }
        session.turnOn()
        let overlay = MarkupOverlayView(session: session, surface: surface)
        overlay.follow(view)
        window.contentView?.addSubview(overlay, positioned: .above, relativeTo: view)
        settle()

        func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: overlay.convert(point, to: nil), modifierFlags: [],
                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let line = point(100, 72 + 60 + 6, page: 0, in: view)
        overlay.mouseDown(with: event(.leftMouseDown, line))
        overlay.mouseUp(with: event(.leftMouseUp, line))
        settle()
        let from = point(390, 590, page: 0, in: view), to = point(510, 710, page: 0, in: view)
        overlay.mouseDown(with: event(.leftMouseDown, from))
        for step in 1...6 {
            let t = CGFloat(step) / 6
            overlay.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t,
                                                                         y: from.y + (to.y - from.y) * t)))
        }
        overlay.mouseUp(with: event(.leftMouseUp, to))
        settle()
        XCTAssertEqual(session.marks.map(\.number), [1, 2])
        XCTAssertEqual(session.marks.first?.shape, .thing)

        session.copyNote()
        try wait("the copy") { !session.isCopying }
        let copied = try XCTUnwrap(session.pasteboard.string(forType: .string))
        XCTAssertTrue(copied.contains("line \"Page 1 line 4 of the report\" ("), copied)
        XCTAssertTrue(copied.contains("box 2 ("), copied)
        XCTAssertTrue(copied.contains("File: /work/report.pdf"), copied)
        XCTAssertTrue(copied.contains("All marks: "), copied)

        let detailsPath = try XCTUnwrap(copied.split(separator: "\n").first { $0.hasPrefix("Details: ") }?.dropFirst(9))
        let details = try JSONDecoder().decode(MarkupDetailsFile.self, from: Data(contentsOf: URL(fileURLWithPath: String(detailsPath))))
        XCTAssertEqual(details.file, "/work/report.pdf")
        XCTAssertEqual(details.marks.map(\.kind), ["line", "area"])
        XCTAssertEqual(details.marks.map(\.page), [1, 1])
        XCTAssertEqual(details.marks[0].text, "Page 1 line 4 of the report")
        // The box is in the page's points, in the picture of the page.
        let bounds = try XCTUnwrap(details.marks[1].bounds)
        XCTAssertEqual(bounds[0], 390, accuracy: 12)
        XCTAssertEqual(bounds[1], 590, accuracy: 12)
        for mark in details.marks {
            XCTAssertTrue(FileManager.default.fileExists(atPath: try XCTUnwrap(mark.picture)))
        }
        // The picture of the whole: the one page with marks, two pixels a point.
        let whole = try XCTUnwrap(details.whole)
        let image = try XCTUnwrap(NSImage(contentsOfFile: whole)?.representations.first)
        XCTAssertEqual(image.pixelsWide, 1224)
        XCTAssertEqual(image.pixelsHigh, 1584)
    }

    // MARK: - The preview

    private func writePDF(_ data: Data) throws -> URL {
        let url = directory.appendingPathComponent("report.pdf")
        try data.write(to: url, options: .atomic)
        return url
    }

    /// `PDFPreview` in a window, as a file tab shows it.
    private func preview(_ url: URL, document: PreviewDocument, find: PreviewFind,
                         size: NSSize = NSSize(width: 800, height: 600)) throws -> PreviewPDFView {
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: PDFPreview(document: document, find: find, markup: views))
        host.frame = NSRect(origin: .zero, size: size)
        window.contentView = host
        settle()
        let view = try XCTUnwrap(views.pdf as? PreviewPDFView)
        try wait("the PDF to load") { view.document != nil }
        settle()
        return view
    }

    private func wait(_ what: String, timeout: TimeInterval = 5, until done: () -> Bool) throws {
        let end = Date().addingTimeInterval(timeout)
        while !done() {
            guard Date() < end else { return XCTFail("timed out waiting for \(what)") }
            RunLoop.current.run(until: Date().addingTimeInterval(0.02))
        }
    }

    func testThePagesFitTheWidthButNeverMoreThanTwiceTheirSizeAndZoomWithTheText() throws {
        let url = try writePDF(pdfData(pages: 3))
        let document = PreviewDocument(url: url)
        let narrow = try preview(url, document: document, find: PreviewFind(), size: NSSize(width: 500, height: 600))
        // A letter page and its margins fitted to 500 points.
        XCTAssertLessThan(narrow.scaleFactor, 0.9)
        XCTAssertEqual(narrow.scaleFactor, narrow.scaleFactorForSizeToFit, accuracy: 0.01)
        window.close()

        let wide = try preview(url, document: document, find: PreviewFind(), size: NSSize(width: 2400, height: 600))
        XCTAssertEqual(wide.scaleFactor, PDFPreviewCoordinator.largest, accuracy: 0.001)
        window.close()

        // ⌘+ is a step past the fit, through the document, as the menu
        // reaches it.
        let zoomed = try preview(url, document: document, find: PreviewFind(),
                                 size: NSSize(width: 500, height: 600))
        PreviewSettings().zoom(by: 1, in: document)
        settle()
        XCTAssertEqual(zoomed.scaleFactor, zoomed.scaleFactorForSizeToFit * PictureZoomStep.factor, accuracy: 0.02)
    }

    /// One PDF in two windows: ⌘+ zooms the one on screen, not the one
    /// whose view was made last (found in review, 2026-11-30).
    func testTheKeysZoomThePDFOnScreenOfTwo() throws {
        let url = try writePDF(pdfData(pages: 2))
        let document = PreviewDocument(url: url)
        let shown = try preview(url, document: document, find: PreviewFind(), size: NSSize(width: 500, height: 600))
        let shownWindow = try XCTUnwrap(window)
        let other = try preview(url, document: document, find: PreviewFind(), size: NSSize(width: 500, height: 600))
        XCTAssertNotIdentical(shown, other)
        // On screen, and not to be seen.
        shownWindow.alphaValue = 0
        shownWindow.orderFront(nil)
        defer { shownWindow.orderOut(nil) }

        PreviewSettings().zoom(by: 1, in: document)
        settle()
        XCTAssertEqual(shown.scaleFactor, shown.scaleFactorForSizeToFit * PictureZoomStep.factor, accuracy: 0.02)
        XCTAssertEqual(other.scaleFactor, other.scaleFactorForSizeToFit, accuracy: 0.01)
    }

    /// A pinch is the zoom: a resize keeps it, ⌘+ steps on from it, and
    /// ⌘0 fits the pages again, which it did not when the zoom was the
    /// type size and that was at its default already.
    func testAPinchIsKeptAndTheKeysStepFromIt() throws {
        let url = try writePDF(pdfData(pages: 3))
        let document = PreviewDocument(url: url)
        let view = try preview(url, document: document, find: PreviewFind(), size: NSSize(width: 500, height: 600))
        let settings = PreviewSettings()
        let size = settings.fontSize
        let fit = view.scaleFactorForSizeToFit
        // What PDFKit does under a pinch.
        view.scaleFactor = fit * 2
        settle()

        window.setContentSize(NSSize(width: 600, height: 600))
        settle()
        XCTAssertEqual(view.scaleFactor, view.scaleFactorForSizeToFit * 2, accuracy: 0.02, "the pinch kept across a resize")

        let before = view.scaleFactor
        settings.zoom(by: 1, in: document)
        settle()
        XCTAssertEqual(view.scaleFactor, before * PictureZoomStep.factor, accuracy: 0.02)

        settings.zoom(by: 0, in: document)
        settle()
        XCTAssertEqual(view.scaleFactor, view.scaleFactorForSizeToFit, accuracy: 0.01)
        XCTAssertEqual(settings.fontSize, size, "the type size is not what moved")
    }

    /// A PDF built again while it is read: the same page and the same
    /// place on it, not page 1.
    func testAPDFMadeAgainOpensWhereItWasRead() throws {
        let url = try writePDF(pdfData(pages: 5))
        let document = PreviewDocument(url: url)
        try wait("the first read") { document.contentVersion > 0 }
        let view = try preview(url, document: document, find: PreviewFind())
        let page = view.document!.page(at: 3)!
        view.go(to: PDFDestination(page: page, at: CGPoint(x: 0, y: 792 - 200)))
        settle()
        XCTAssertEqual(document.visibleLine, 4)
        XCTAssertEqual(document.visibleOffset, 200, accuracy: 2)
        let old = view.document

        try pdfData(pages: 6).write(to: url, options: .atomic)
        try wait("the file read again") { view.document !== old && view.document?.pageCount == 6 }
        settle()
        XCTAssertEqual(document.visibleLine, 4)
        XCTAssertEqual(document.visibleOffset, 200, accuracy: 2)

        // Half a file, as a build caught mid-write leaves it: read, and the
        // last good one stays.
        let good = view.document
        let read = document.contentVersion
        let half = pdfData(pages: 6)
        try half.prefix(half.count / 3).write(to: url)
        try wait("the half file read") { document.contentVersion > read }
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        XCTAssertTrue(view.document === good)
        XCTAssertFalse(document.pdfUnreadable)
    }

    /// At the top of a PDF the gap over page 1 shows, and stays through a
    /// zoom, which puts the view back where it was: rounded to the page's
    /// top, it left the paper against the bar above (owner's report).
    func testTheGapOverTheFirstPageStaysThroughAZoom() throws {
        let url = try writePDF(pdfData(pages: 3))
        let document = PreviewDocument(url: url)
        let view = try preview(url, document: document, find: PreviewFind())
        func gap() throws -> CGFloat {
            let page = try XCTUnwrap(view.document?.page(at: 0))
            return view.bounds.maxY - view.convert(page.bounds(for: view.displayBox), from: page).maxY
        }
        let margin = view.pageBreakMargins.top * view.scaleFactor
        XCTAssertEqual(try gap(), margin, accuracy: 1, "opened with the paper against the top")
        let coordinator = try XCTUnwrap(view.delegate as? PDFPreviewCoordinator)
        XCTAssertLessThan(try XCTUnwrap(coordinator.place()).down, 0)
        for zoom: CGFloat in [1.3, 0.8, 1] {
            // As ⌘+ does: the view fitted again at the zoom, its place kept.
            coordinator.zoom = zoom
            coordinator.fit(keepingPlace: true)
            settle()
            XCTAssertEqual(try gap(), view.pageBreakMargins.top * view.scaleFactor, accuracy: 1, "at \(zoom)")
        }
    }

    /// Zoomed far out, the gap between pages stays wider on screen than a
    /// page's shadow reaches; in the gap under a page, a zoom keeps the
    /// view there, not at the page's foot; and a tab made again on a
    /// page's top shows the gap over it.
    func testTheGapsHoldWhenSmallAndAcrossAZoom() throws {
        let url = try writePDF(pdfData(pages: 4))
        let document = PreviewDocument(url: url)
        let view = try preview(url, document: document, find: PreviewFind(), size: NSSize(width: 220, height: 500))
        XCTAssertLessThan(view.scaleFactor, 0.5)
        XCTAssertGreaterThanOrEqual(view.pageBreakMargins.bottom * view.scaleFactor * 2, PageShadow.room)

        // The view's top in the gap under page 1.
        let page = try XCTUnwrap(view.document?.page(at: 0))
        let foot = view.convert(page.bounds(for: view.displayBox), from: page).minY
        let documentView = try XCTUnwrap(view.documentView)
        let scroll = try XCTUnwrap(documentView.enclosingScrollView)
        let clip = scroll.contentView
        // Halfway down the gap under page 1's foot, to the view's top. Not
        // two points under it, as this was: zooming in narrows the gap in
        // the page's points (`margins(at:)`), and a place that near its
        // edge is past it once zoomed, which only an open that was off its
        // fit had hidden (found 2026-11-30).
        let between = (view.pageBreakMargins.top + view.pageBreakMargins.bottom) * view.scaleFactor
        let want = documentView.convert(CGPoint(x: 0, y: foot - between / 2), from: view)
        let top = documentView.convert(CGPoint(x: 0, y: view.bounds.maxY), from: view)
        clip.scroll(to: CGPoint(x: clip.bounds.minX, y: clip.bounds.minY + want.y - top.y))
        scroll.reflectScrolledClipView(clip)
        settle()
        let coordinator = try XCTUnwrap(view.delegate as? PDFPreviewCoordinator)
        let place = try XCTUnwrap(coordinator.place())
        XCTAssertEqual(place.page, 1)
        XCTAssertLessThan(place.down, 0)
        coordinator.zoom = 1.2
        coordinator.fit(keepingPlace: true)
        settle()
        let after = try XCTUnwrap(coordinator.place())
        XCTAssertEqual(after.page, 1)
        XCTAssertEqual(after.down, place.down, accuracy: 0.5)
        window.close()

        // A tab made again on page 3's top.
        document.anchorLine = 3
        document.anchorOffset = 0
        let again = try preview(url, document: document, find: PreviewFind())
        let third = try XCTUnwrap(again.document?.page(at: 2))
        let gap = again.bounds.maxY - again.convert(third.bounds(for: again.displayBox), from: third).maxY
        XCTAssertEqual(gap, again.pageBreakMargins.top * again.scaleFactor, accuracy: 1)
    }

    /// Lines read with a space more or less (a rebuild kerned a little
    /// differently) are the same line.
    func testALineIsTheSameLineWithASpaceMoreOrLess() {
        XCTAssertTrue(PDFLines.same("Behind the scenes", "Behindthe scenes"))
        XCTAssertTrue(PDFLines.same("Behind the scenes", "Behind  the scenes"))
        XCTAssertFalse(PDFLines.same("Behind the scenes", "Behind the scene"))
    }

    /// The tab made again opens where it was read.
    func testAPreviewMadeAgainOpensWhereItWasRead() throws {
        let url = try writePDF(pdfData(pages: 5))
        let document = PreviewDocument(url: url)
        document.anchorLine = 3
        document.anchorOffset = 100
        let view = try preview(url, document: document, find: PreviewFind())
        try wait("its place") { document.visibleLine == 3 }
        XCTAssertEqual(document.visibleOffset, 100, accuracy: 2)
        XCTAssertNotNil(view.currentPage)
    }

    func testFindCountsAndStepsThroughThePDFsWords() throws {
        let url = try writePDF(pdfData(pages: 4))
        let document = PreviewDocument(url: url)
        let find = PreviewFind()
        let view = try preview(url, document: document, find: find)
        find.isPresented = true
        find.query = "LINE 7 of"
        XCTAssertEqual(find.summary, "", "said before the search answered")
        try wait("the matches") { find.matches.count == 4 }
        XCTAssertEqual(find.summary, "1 of 4")
        find.next()
        find.next()
        settle()
        // The third match is on page 3, selected and in view.
        let selection = try XCTUnwrap(view.currentSelection)
        XCTAssertEqual(selection.string, "line 7 of")
        XCTAssertEqual(selection.pages.first.map { view.document!.index(for: $0) }, 2)
        XCTAssertEqual(view.highlightedSelections?.count, 4)

        find.query = "nowhere in it"
        try wait("no matches") { find.summary == "No matches" }
        XCTAssertNil(view.highlightedSelections)
        find.dismiss()
        XCTAssertTrue(find.matches.isEmpty)
    }

    /// Found again after a rebuild, with the bar open: the matches are
    /// marked where they are now, and the reader stays where they were.
    func testAPDFMadeAgainWithFindOpenStaysWhereItWasRead() throws {
        let url = try writePDF(pdfData(pages: 5))
        let document = PreviewDocument(url: url)
        try wait("the first read") { document.contentVersion > 0 }
        let find = PreviewFind()
        let view = try preview(url, document: document, find: find)
        find.isPresented = true
        find.query = "line 3 of"
        try wait("the matches") { find.matches.count == 5 }
        settle()
        view.go(to: PDFDestination(page: view.document!.page(at: 3)!, at: CGPoint(x: 0, y: 792 - 100)))
        settle()
        XCTAssertEqual(document.visibleLine, 4)

        let old = view.document
        try pdfData(pages: 5).write(to: url, options: .atomic)
        try wait("the file read again") { view.document !== old }
        try wait("found again") { view.highlightedSelections?.count == 5 }
        settle()
        XCTAssertEqual(document.visibleLine, 4)
        XCTAssertEqual(document.visibleOffset, 100, accuracy: 3)
    }

    /// Zoomed wider than the view and read in its right half: a rebuild
    /// keeps it there, not at the page's left edge.
    func testAPDFMadeAgainKeepsItsPlaceAcross() throws {
        let url = try writePDF(pdfData(pages: 3))
        let document = PreviewDocument(url: url)
        try wait("the first read") { document.contentVersion > 0 }
        let view = try preview(url, document: document, find: PreviewFind(), size: NSSize(width: 400, height: 500))
        view.scaleFactor = 3
        settle()
        let scroll = try XCTUnwrap(view.documentView?.enclosingScrollView)
        let clip = scroll.contentView
        clip.scroll(to: CGPoint(x: 300, y: clip.bounds.minY))
        scroll.reflectScrolledClipView(clip)
        settle()
        let across = clip.bounds.minX
        XCTAssertGreaterThan(across, 100)

        let old = view.document
        try pdfData(pages: 3).write(to: url, options: .atomic)
        try wait("the file read again") { view.document !== old }
        settle()
        XCTAssertEqual(view.scaleFactor, 3, accuracy: 0.01, "the pinch was kept")
        XCTAssertEqual(view.documentView!.enclosingScrollView!.contentView.bounds.minX, across, accuracy: 4)
    }

    /// Every page is laid under its edge: corners rounded in the backdrop's
    /// colour, a round shadow round it and none on it, no click taken.
    func testPagesHaveRoundedCornersAndAShadowAndTakeNoClick() throws {
        let url = try writePDF(pdfData(pages: 2))
        let document = PreviewDocument(url: url)
        let view = try preview(url, document: document, find: PreviewFind())
        settle()
        func edges(in root: NSView) -> [PageEdge] {
            root.subviews.flatMap { ($0 as? PageEdge).map { [$0] } ?? edges(in: $0) }
        }
        let laid = edges(in: try XCTUnwrap(view.documentView))
        XCTAssertFalse(laid.isEmpty, "no page has its edge")
        XCTAssertFalse(view.pageShadowsEnabled)
        let edge = try XCTUnwrap(laid.first)
        XCTAssertNil(edge.hitTest(NSPoint(x: edge.bounds.midX, y: edge.bounds.midY)))
        // The shadow lies round the page, past its edge.
        let shade = try XCTUnwrap(edge.layer?.sublayers?.first { $0.contentsCenter == PageShadow.middle })
        XCTAssertNotNil(shade.contents)
        XCTAssertLessThan(shade.frame.minX, 0)
        XCTAssertGreaterThan(shade.frame.maxY, edge.bounds.maxY)

        // The corners, drawn on their own: the backdrop's grey at the very
        // corner, the page showing through everywhere else.
        let alone = PageEdge(frame: NSRect(x: 0, y: 0, width: 612, height: 792))
        alone.appearance = NSAppearance(named: .aqua)
        let rep = try XCTUnwrap(alone.bitmapImageRepForCachingDisplay(in: alone.bounds))
        alone.cacheDisplay(in: alone.bounds, to: rep)
        let image = try XCTUnwrap(rep.cgImage)
        let pixels = try XCTUnwrap(Pixels(image))
        let corner = pixels.at(x: 0, y: 0)
        XCTAssertTrue((236...247).contains(corner.r) && corner.r == corner.g && corner.g == corner.b && corner.a == 255,
                      "\(corner)")
        let (w, h) = (image.width, image.height)
        for (x, y, side) in [(w / 2, 0, "top"), (w / 2, h - 1, "bottom"), (0, h / 2, "left"), (w - 1, h / 2, "right")] {
            XCTAssertEqual(pixels.at(x: x, y: y).a, 0, "a line along the \(side)")
        }
        XCTAssertEqual(pixels.at(x: w / 2, y: h / 2).a, 0)

        // The shadow's picture at either density, whatever this Mac's
        // screen is: the page cut out on a pixel's edge, so its first pixel
        // in from each side has no shadow and the one outside it has. Cut in
        // the middle of a pixel (a reach of 11.5 points at 1x), the shadow
        // lay over every page's edge on a screen that is not Retina.
        for scale in [CGFloat(1), 2] {
            for dark in [false, true] {
                let picture = try XCTUnwrap(Pixels(try XCTUnwrap(PageShadow.image(dark: dark, pixels: scale))))
                let inner = Int(PageShadow.room * scale), outer = picture.width - 1 - inner, middle = picture.width / 2
                for (x, y, side) in [(inner, middle, "left"), (outer, middle, "right"),
                                     (middle, inner, "one end"), (middle, outer, "the other end")] {
                    XCTAssertEqual(picture.at(x: x, y: y).a, 0, "\(scale)x \(dark ? "dark" : "light"): shadow on the page at its \(side)")
                }
                XCTAssertGreaterThan(picture.at(x: inner - 1, y: middle).a, 0, "\(scale)x: no shadow past the page")
            }
        }

        // The shadow's picture: nothing inside the page's round, shadow past
        // its edge, darkest near it.
        let shadow = try XCTUnwrap(PageShadow.image(dark: false, pixels: 2))
        let drawn = try XCTUnwrap(Pixels(shadow))
        let middle = drawn.width / 2
        let edgeAt = Int(PageShadow.room * 2)
        XCTAssertEqual(drawn.at(x: middle, y: middle).a, 0, "shadow on the page")
        XCTAssertGreaterThan(drawn.at(x: middle, y: drawn.height - edgeAt + 1).a, drawn.at(x: middle, y: drawn.height - 2).a)
    }

    /// A first read caught mid-build waits for the build, and is not
    /// handed to Quick Look for good.
    func testAFirstReadMidWriteWaitsForTheRest() throws {
        let whole = pdfData(pages: 2)
        let url = try writePDF(whole.prefix(whole.count / 2))
        let document = PreviewDocument(url: url)
        try wait("the first read") { document.contentVersion > 0 }
        let host = NSHostingView(rootView: PDFPreview(document: document, find: PreviewFind(), markup: views))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.borderless],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        host.frame = window.contentLayoutRect
        window.contentView = host
        settle()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        XCTAssertFalse(document.pdfUnreadable)
        try whole.write(to: url, options: .atomic)
        let view = try XCTUnwrap(views.pdf)
        try wait("the whole PDF") { view.document?.pageCount == 2 }
        XCTAssertFalse(document.pdfUnreadable)
    }

    /// Not a PDF at all (a Git LFS pointer): Quick Look, and nothing to
    /// search or mark up there. Written again as one, it is shown.
    func testAFileNamedPDFThatIsNoneGoesToQuickLook() throws {
        let url = try writePDF(Data("version https://git-lfs.github.com/spec/v1\noid sha256:abc\nsize 12\n".utf8))
        let document = PreviewDocument(url: url)
        let find = PreviewFind()
        let host = NSHostingView(rootView: PDFPreview(document: document, find: find, markup: views))
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 600, height: 500), styleMask: [.borderless],
                          backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        host.frame = window.contentLayoutRect
        window.contentView = host
        try wait("Quick Look") { document.pdfUnreadable }
        XCTAssertNil(document.markupView)
        XCTAssertFalse(document.isSearchable)

        try pdfData(pages: 1).write(to: url, options: .atomic)
        try wait("the PDF") { !document.pdfUnreadable && (views.pdf?.document?.pageCount ?? 0) == 1 }
        XCTAssertEqual(document.markupView, .pdf)
    }

    /// The count stops at the most, and says so; the search stops there too.
    func testFindStopsCountingAtTheMostAndSaysSo() throws {
        let pdf = try document(pages: 120)
        let found = try XCTUnwrap(PDFPreviewCoordinator.matches(of: "report", in: pdf))
        XCTAssertEqual(found.count, PDFPreviewCoordinator.mostMatches)
        XCTAssertNil(PDFPreviewCoordinator.matches(of: "report", in: pdf) { false }, "an overtaken search went on")
        let find = PreviewFind()
        find.search(by: self) { _ in }
        find.query = "report"
        find.found(2000, for: "report", more: true)
        XCTAssertEqual(find.summary, "1 of 2000+")
        // Its view gone, the find is no longer its.
        find.stopSearching(by: NSObject())
        find.found(3, for: "report")
        XCTAssertEqual(find.matches.count, 3, "another owner let go of it")
        find.stopSearching(by: self)
        find.found(5, for: "report")
        XCTAssertEqual(find.matches.count, 3)
    }

    /// `report.pdf:3` ⌘-clicked over a PDF opened on its diff: page 3, the
    /// same view, and its mark-up note kept.
    func testAPageAskedForKeepsAPDFsView() throws {
        let url = try writePDF(pdfData(pages: 4))
        let document = PreviewDocument(url: url, diffSource: .workingTree(root: directory.path, path: "report.pdf",
                                                                          untracked: true), mode: .diff)
        document.reveal(line: 3)
        XCTAssertEqual(document.mode, .diff)
        XCTAssertEqual(document.lineReveal?.line, 3)
    }

    func testAPDFIsReadAsADocumentWhateverIsInIt() async throws {
        // An uncompressed PDF is text from end to end; it is still a PDF.
        let url = directory.appendingPathComponent("plain.pdf")
        try "%PDF-1.4\n1 0 obj << /Type /Catalog >> endobj\ntrailer << /Root 1 0 R >>\n%%EOF\n"
            .write(to: url, atomically: true, encoding: .utf8)
        guard case .binary = await PreviewDocument.read(url, ifNewerThan: nil, parseMarkdown: false) else {
            return XCTFail("read as lines")
        }
        let document = PreviewDocument(url: url, mode: .source)
        XCTAssertTrue(document.isPDF)
        XCTAssertTrue(document.isSearchable)
        XCTAssertEqual(document.markupView, .pdf)
        XCTAssertEqual(document.markupPlace, .pdf)
        let session = MarkupSession()
        XCTAssertTrue(session.prepare(for: document))
        XCTAssertTrue(session.surface is PDFMarkupSurface)
        XCTAssertEqual(session.subject(), .file(path: document.url.path, view: nil))
    }
}
