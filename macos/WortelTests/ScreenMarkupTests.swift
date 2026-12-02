import AppKit
import XCTest

/// Mark-up on glass over the screen (`ScreenMarkupSurface`), with a desk
/// made here in place of the window server and the screen: a display 400 by
/// 300 points, an Ikoon window in front and a Finder window on the right.
@MainActor
final class ScreenMarkupTests: XCTestCase {
    private let size = CGSize(width: 400, height: 300)
    private var windows: [ScreenWindow] = []
    /// What the window server says about each window now: moved, or gone.
    private var frames: [CGWindowID: CGRect] = [:]
    private var pictured: [CGRect] = []
    /// The windows pictured on their own.
    private var alone: [CGWindowID] = []

    override func setUp() {
        windows = [
            ScreenWindow(id: 7, frame: CGRect(x: 50, y: 50, width: 100, height: 100), app: "Ikoon", title: "Untitled"),
            ScreenWindow(id: 9, frame: CGRect(x: 200, y: 0, width: 200, height: 300), app: "Finder", title: nil),
        ]
        frames = Dictionary(uniqueKeysWithValues: windows.map { ($0.id, $0.frame) })
        pictured = []
        alone = []
    }

    private func image(_ size: CGSize) -> CGImage? {
        CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2),
                  bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()
    }

    private func surface() -> ScreenMarkupSurface {
        let desk = ScreenMarkupSurface.Desk(
            windows: { [unowned self] in windows },
            frames: { [unowned self] ids in frames.filter { ids.contains($0.key) } },
            picture: { [unowned self] rect, reply in
                pictured.append(rect)
                reply(image(rect.size))
            },
            window: { [unowned self] id, reply in
                alone.append(id)
                reply(image(frames[id]?.size ?? .zero))
            })
        return ScreenMarkupSurface(desk: desk, size: size, host: NSView(frame: CGRect(origin: .zero, size: size)))
    }

    private func pick(_ surface: ScreenMarkupSurface, _ number: Int, at point: CGPoint,
                      unless picked: [Int] = []) -> MarkPick? {
        var answer: MarkPick?
        surface.pick(number, at: point, unless: picked) { answer = $0 }
        return answer
    }

    private func draw(_ surface: ScreenMarkupSurface, _ number: Int, _ box: CGRect, at point: CGPoint? = nil) -> Mark? {
        var tie: MarkTie?
        surface.tie(number, to: box, at: point ?? CGPoint(x: box.midX, y: box.midY)) { tie = $0 }
        guard let tie else { return nil }
        return Mark(number: number, shape: tie.placement.shape(of: box, ink: [box.origin]), name: "box",
                    picture: nil, details: tie.details)
    }

    func testAClickPicksTheWindowInFront() throws {
        let surface = surface()
        guard case .tied(let tie) = pick(surface, 1, at: CGPoint(x: 60, y: 60)) else { return XCTFail("no window") }
        XCTAssertEqual(tie.name, "Ikoon window \"Untitled\"")
        XCTAssertEqual(tie.details.kind, "window")
        XCTAssertEqual(tie.details.app, "Ikoon")
        XCTAssertEqual(tie.details.title, "Untitled")
        XCTAssertEqual(tie.placement.box(of: .thing), windows[0].frame)
        var probed: CGRect?
        surface.probe(at: CGPoint(x: 300, y: 10)) { probed = $0 }
        XCTAssertEqual(probed, windows[1].frame)
    }

    /// Only the part of a window that shows is lit: Finder behind Ikoon
    /// loses the part Ikoon covers.
    func testTheOutlineIsThePartOfTheWindowThatShows() throws {
        windows[1] = ScreenWindow(id: 9, frame: CGRect(x: 100, y: 0, width: 300, height: 300), app: "Finder", title: nil)
        let surface = surface()
        let finder = try XCTUnwrap(surface.outline(at: CGPoint(x: 300, y: 200)))
        XCTAssertFalse(finder.contains(CGPoint(x: 120, y: 100)), "under Ikoon")
        XCTAssertTrue(finder.contains(CGPoint(x: 160, y: 100)), "beside Ikoon")
        XCTAssertTrue(finder.contains(CGPoint(x: 120, y: 200)), "below Ikoon")
        let ikoon = try XCTUnwrap(surface.outline(at: CGPoint(x: 120, y: 100)))
        XCTAssertEqual(ikoon.boundingBoxOfPath, CGRect(x: 50, y: 50, width: 100, height: 100))
        XCTAssertNil(surface.outline(at: CGPoint(x: 10, y: 250)))
    }

    func testAWindowPickedTwiceIsTheSameMark() {
        let surface = surface()
        _ = pick(surface, 1, at: CGPoint(x: 60, y: 60))
        guard case .already(let number) = pick(surface, 2, at: CGPoint(x: 140, y: 140), unless: [1]) else {
            return XCTFail("picked again")
        }
        XCTAssertEqual(number, 1)
    }

    func testAClickOnTheDeskPicksNothing() {
        XCTAssertNil(pick(surface(), 1, at: CGPoint(x: 10, y: 250)))
    }

    /// A box drawn on Finder goes where Finder goes, as a sticker on its
    /// glass would, and the layer is told.
    func testADrawingMovesWithItsWindow() throws {
        let surface = surface()
        var moves = 0
        surface.activate { moves += 1 }
        let mark = try XCTUnwrap(draw(surface, 1, CGRect(x: 250, y: 100, width: 40, height: 20)))
        XCTAssertEqual(surface.app(of: mark), "Finder")
        surface.follow()
        XCTAssertEqual(moves, 0, "nothing moved")
        frames[9] = CGRect(x: 150, y: 30, width: 200, height: 300)
        surface.follow()
        XCTAssertEqual(moves, 1)
        XCTAssertEqual(surface.placement(of: 1)?.box(of: mark.shape), CGRect(x: 200, y: 130, width: 40, height: 20))
    }

    /// Minimised, closed or on another Space: the mark is not drawn, and is
    /// back where it belongs when its window is.
    func testAMarkOnAWindowThatLeftIsNotDrawn() throws {
        let surface = surface()
        let mark = try XCTUnwrap(draw(surface, 1, CGRect(x: 60, y: 60, width: 10, height: 10)))
        frames[7] = nil
        surface.follow()
        XCTAssertNil(surface.placement(of: 1))
        frames[7] = windows[0].frame
        surface.follow()
        XCTAssertEqual(surface.placement(of: 1)?.box(of: mark.shape), CGRect(x: 60, y: 60, width: 10, height: 10))
    }

    func testADrawingOnTheDeskStaysWhereItWasDrawn() throws {
        let surface = surface()
        let mark = try XCTUnwrap(draw(surface, 1, CGRect(x: 10, y: 240, width: 20, height: 20)))
        XCTAssertNil(surface.app(of: mark))
        surface.follow()
        XCTAssertEqual(surface.placement(of: 1)?.box(of: mark.shape), CGRect(x: 10, y: 240, width: 20, height: 20))
    }

    func testAPictureIsOfThePartOnTheScreen() {
        var capture: MarkCapture?
        surface().capture(CGRect(x: 390, y: 290, width: 40, height: 40)) { capture = $0 }
        XCTAssertEqual(pictured, [CGRect(x: 390, y: 290, width: 10, height: 10)])
        XCTAssertEqual(capture?.showing, CGRect(x: 390, y: 290, width: 10, height: 10))
    }

    func testTheWholeIsTheWindowTheMarksAreOn() throws {
        let surface = surface()
        guard case .tied(let tie) = pick(surface, 1, at: CGPoint(x: 60, y: 60)) else { return XCTFail("no window") }
        let mark = Mark(number: 1, shape: .thing, name: tie.name!, picture: nil, details: tie.details)
        var whole: MarkupWhole?
        surface.whole([mark]) { whole = $0 }
        let made = try XCTUnwrap(whole)
        // The window and 16 points around it, not the 400 by 300 screen.
        XCTAssertEqual(pictured.last, CGRect(x: 34, y: 34, width: 132, height: 132))
        XCTAssertEqual(made.size, CGSize(width: 132, height: 132))
        XCTAssertEqual(made.placements[1]?.box(of: .thing), CGRect(x: 16, y: 16, width: 100, height: 100))
    }

    /// A picked window's picture is that window alone, from the window
    /// server, not the part of the screen it covers: half under another,
    /// it still comes whole.
    func testAPickedWindowIsPicturedAlone() throws {
        let surface = surface()
        guard case .tied(let tie) = pick(surface, 1, at: CGPoint(x: 300, y: 10)) else { return XCTFail("no window") }
        var capture: MarkCapture?
        try XCTUnwrap(tie.picture)({ capture = $0 })
        XCTAssertEqual(alone, [9])
        XCTAssertEqual(pictured, [], "nothing cut from the screen")
        XCTAssertEqual(capture?.showing, windows[1].frame)
        XCTAssertEqual(capture?.image.width, 400)
    }

    /// An arrow is on the window it points at. Its middle here is over the
    /// desk, which tied it to nothing (the owner's run, 2026-12-01).
    func testAnArrowIsOnTheWindowItPointsAt() throws {
        let surface = surface()
        let box = CGRect(x: 160, y: 10, width: 60, height: 40)
        let arrow = try XCTUnwrap(draw(surface, 1, box, at: CGPoint(x: 210, y: 45)))
        XCTAssertEqual(surface.app(of: arrow), "Finder")
        let middle = try XCTUnwrap(draw(surface, 2, box))
        XCTAssertNil(surface.app(of: middle))
    }

    /// A box over a little of a big window brings in the box and some room
    /// around it, not the window: one line of a mail client is not the
    /// whole inbox.
    func testTheWholeOfADrawingIsTheDrawingWithRoom() throws {
        let surface = surface()
        let mark = try XCTUnwrap(draw(surface, 1, CGRect(x: 300, y: 100, width: 20, height: 10)))
        var whole: MarkupWhole?
        surface.whole([mark]) { whole = $0 }
        XCTAssertNotNil(whole)
        XCTAssertEqual(pictured.last, CGRect(x: 252, y: 52, width: 116, height: 106))
    }

    func testWhatIsCopiedSaysWhichApps() {
        XCTAssertEqual(MarkupSubject.screen(apps: ["Ikoon", "Finder"]).line, "Screen: Ikoon, Finder")
        XCTAssertEqual(MarkupSubject.screen(apps: []).line, "Screen")
        let file = MarkupDetailsFile(subject: .screen(apps: ["Ikoon"]), whole: nil, marks: [])
        XCTAssertEqual(file.screen, ["Ikoon"])
        XCTAssertNil(file.page)
        XCTAssertEqual(ScreenWindow(id: 1, frame: .zero, app: nil, title: nil).name, "window")
    }
}
