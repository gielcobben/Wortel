import AppKit
import XCTest

/// Mark-up over a still of the screen (`ScreenMarkupSurface`), with a still
/// made here: a screen 400 by 300 points at two pixels a point, an Ikoon
/// window in front and a Finder window behind it on the right half.
@MainActor
final class ScreenMarkupTests: XCTestCase {
    private let size = CGSize(width: 400, height: 300)
    private let ikoon = ScreenWindow(frame: CGRect(x: 50, y: 50, width: 100, height: 100),
                                     app: "Ikoon", title: "Untitled")
    private let finder = ScreenWindow(frame: CGRect(x: 200, y: 0, width: 200, height: 300),
                                      app: "Finder", title: nil)

    private func still() -> CGImage {
        let context = CGContext(data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(gray: 0.5, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
        return context.makeImage()!
    }

    private func surface() -> ScreenMarkupSurface {
        ScreenMarkupSurface(still: still(), size: size, windows: [ikoon, finder],
                            imageView: NSImageView(frame: CGRect(origin: .zero, size: size)))
    }

    private func pick(_ surface: ScreenMarkupSurface, _ number: Int, at point: CGPoint,
                      unless picked: [Int] = []) -> MarkPick? {
        var answer: MarkPick?
        surface.pick(number, at: point, unless: picked) { answer = $0 }
        return answer
    }

    func testAClickPicksTheWindowInFront() throws {
        let surface = surface()
        guard case .tied(let tie) = pick(surface, 1, at: CGPoint(x: 60, y: 60)) else { return XCTFail("no window") }
        XCTAssertEqual(tie.name, "Ikoon window \"Untitled\"")
        XCTAssertEqual(tie.details.kind, "window")
        XCTAssertEqual(tie.details.app, "Ikoon")
        XCTAssertEqual(tie.details.title, "Untitled")
        XCTAssertEqual(tie.placement.box(of: .thing), ikoon.frame)
        var probed: CGRect?
        surface.probe(at: CGPoint(x: 300, y: 10)) { probed = $0 }
        XCTAssertEqual(probed, finder.frame)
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

    func testADrawingNamesTheAppUnderItsMiddle() {
        let surface = surface()
        var tie: MarkTie?
        surface.tie(1, to: CGRect(x: 250, y: 100, width: 40, height: 20)) { tie = $0 }
        XCTAssertEqual(tie?.details.app, "Finder")
        XCTAssertNil(tie?.name)
        let mark = Mark(number: 1, shape: tie!.placement.shape(of: CGRect(x: 250, y: 100, width: 40, height: 20),
                                                                 ink: [CGPoint(x: 250, y: 100)]),
                        name: "box", picture: nil, details: tie!.details)
        XCTAssertEqual(surface.app(of: mark), "Finder")
    }

    func testAPictureIsCutFromTheStillsPixels() {
        var capture: MarkCapture?
        surface().capture(CGRect(x: 390, y: 290, width: 40, height: 40)) { capture = $0 }
        // Cut to the screen, at two pixels a point.
        XCTAssertEqual(capture?.showing, CGRect(x: 390, y: 290, width: 10, height: 10))
        XCTAssertEqual(capture?.image.width, 20)
        XCTAssertEqual(capture?.image.height, 20)
    }

    func testTheWholeIsTheWindowTheMarksAreOn() throws {
        let surface = surface()
        guard case .tied(let tie) = pick(surface, 1, at: CGPoint(x: 60, y: 60)) else { return XCTFail("no window") }
        let mark = Mark(number: 1, shape: .thing, name: tie.name!, picture: nil, details: tie.details)
        var whole: MarkupWhole?
        surface.whole([mark]) { whole = $0 }
        let made = try XCTUnwrap(whole)
        // The window and 16 points around it, not the 400 by 300 screen.
        XCTAssertEqual(made.size, CGSize(width: 132, height: 132))
        XCTAssertEqual(made.placements[1]?.box(of: .thing), CGRect(x: 16, y: 16, width: 100, height: 100))
    }

    func testWhatIsCopiedSaysWhichApps() {
        XCTAssertEqual(MarkupSubject.screen(apps: ["Ikoon", "Finder"]).line, "Screen: Ikoon, Finder")
        XCTAssertEqual(MarkupSubject.screen(apps: []).line, "Screen")
        let file = MarkupDetailsFile(subject: .screen(apps: ["Ikoon"]), whole: nil, marks: [])
        XCTAssertEqual(file.screen, ["Ikoon"])
        XCTAssertNil(file.page)
        XCTAssertEqual(ScreenWindow(frame: .zero, app: nil, title: nil).name, "window")
    }
}
