import XCTest

/// The one voice call card there may be (`VoiceCardSlot`, which
/// `VoiceCallCard.open` takes). A miss here is the owner's screen of
/// 2026-12-12: a live card and two ended ones over it, each still saying
/// why its call ended.
@MainActor
final class VoiceCardSlotTests: XCTestCase {

    private final class Card {
        let name: String
        init(_ name: String) { self.name = name }
    }

    /// A first card opens on an empty slot and replaces nothing.
    func testTheFirstCardReplacesNothing() {
        let slot = VoiceCardSlot<Card>()
        let live = Card("live")
        XCTAssertNil(slot.open(live))
        XCTAssertTrue(slot.shown === live)
    }

    /// A failed call's card is left up, saying why. The next call (a click,
    /// a callback's ring, another session's) opens its card: the ended
    /// one is handed back to close, and the new one is the only card.
    func testANewCallTakesTheEndedCardsPlace() {
        let slot = VoiceCardSlot<Card>()
        let ended = Card("ended")
        _ = slot.open(ended)
        let next = Card("next")
        XCTAssertTrue(slot.open(next) === ended)
        XCTAssertTrue(slot.shown === next)
        // The ended card, closed after, doesn't empty the slot the new one holds.
        slot.closed(ended)
        XCTAssertTrue(slot.shown === next)
    }

    /// Two failures in a row: the second call's card took the first's
    /// place when it opened, so there is one ended card, the latest.
    func testOneEndedCardAtMost() {
        let slot = VoiceCardSlot<Card>()
        let first = Card("first")
        _ = slot.open(first)
        let second = Card("second")
        XCTAssertTrue(slot.open(second) === first)
        // The second fails and its card stays: still the one, and nothing
        // else is up to be closed.
        XCTAssertTrue(slot.shown === second)
        let third = Card("third")
        XCTAssertTrue(slot.open(third) === second)
        XCTAssertTrue(slot.shown === third)
    }

    /// A missed call's card handed on to the call that returns it (the
    /// same card, opened again or not) is never handed back against itself.
    func testTheSameCardIsNeverItsOwnReplacement() {
        let slot = VoiceCardSlot<Card>()
        let card = Card("missed")
        _ = slot.open(card)
        XCTAssertNil(slot.open(card))
        XCTAssertTrue(slot.shown === card)
    }

    /// Closed, the slot is empty: a call that ends normally leaves no card.
    func testAClosedCardLeavesNoCard() {
        let slot = VoiceCardSlot<Card>()
        let card = Card("call")
        _ = slot.open(card)
        slot.closed(card)
        XCTAssertNil(slot.shown)
        XCTAssertNil(slot.open(Card("later")))
    }

    /// The card's window is made in one place, `VoiceCallCard.open`, and
    /// only after that card has taken the slot, closing whatever card was
    /// up: no path (a click, a ring, a callback, a missed call) can put a
    /// second card on screen. Read from the source, as the card is AppKit
    /// and isn't compiled here.
    func testOnlyOpenMakesACardsWindowAndItTakesTheSlotFirst() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Wortel/Voice/VoiceCallCard.swift"), encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "CardPanel(contentRect:").count - 1, 1,
                       "a card's window is made somewhere other than open")
        XCTAssertEqual(source.components(separatedBy: "orderFrontRegardless()").count - 1, 3,
                       "a card's window is ordered in somewhere new: open, bringForward and grow are the three")
        let open = try XCTUnwrap(source.range(of: "func open(title: String, over area: NSView?) {"))
        let take = try XCTUnwrap(source.range(of: "Self.slot.open(self)", range: open.upperBound..<source.endIndex))
        let make = try XCTUnwrap(source.range(of: "CardPanel(contentRect:", range: open.upperBound..<source.endIndex))
        XCTAssertLessThan(take.lowerBound, make.lowerBound, "the window is made before the slot is taken")
        let close = try XCTUnwrap(source.range(of: "    func close() {"))
        let freed = try XCTUnwrap(source.range(of: "Self.slot.closed(self)", range: close.upperBound..<source.endIndex))
        XCTAssertLessThan(source.distance(from: close.upperBound, to: freed.lowerBound), 40, "close doesn't free the slot first")
    }
}
