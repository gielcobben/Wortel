import AppKit
import XCTest

/// The words on the Speech Models list's In use tag are read on whatever
/// accent the Mac is set to: white on the blue it ships with, black on a
/// yellow.
final class AccentInkTests: XCTestCase {
    private func ink(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat) -> NSColor {
        AccentInk.on(CGColor(srgbRed: red, green: green, blue: blue, alpha: 1))
    }

    func testTheMacsBlueKeepsWhiteWords() {
        XCTAssertEqual(ink(0, 0.439, 0.961), .white)
    }

    func testRedPurpleAndPinkKeepWhiteWords() {
        XCTAssertEqual(ink(1, 0.231, 0.188), .white)
        XCTAssertEqual(ink(0.686, 0.322, 0.871), .white)
        XCTAssertEqual(ink(1, 0.216, 0.373), .white)
    }

    func testYellowOrangeAndGreenGetBlackWords() {
        for colour in [ink(1, 0.8, 0), ink(1, 0.584, 0), ink(0.157, 0.804, 0.255)] {
            XCTAssertNotEqual(colour, .white)
            XCTAssertEqual(colour.usingColorSpace(.sRGB)?.redComponent ?? 1, 0, accuracy: 0.001)
        }
    }
}
