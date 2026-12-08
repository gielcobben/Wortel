import XCTest

/// The inbox's rules. Each way they are wrong sends you to the wrong agent
/// after an answer, hides one that is blocked, or moves a row as you aim at
/// it, and nothing reports any of it.
final class InboxQueueTests: XCTestCase {
    private let a = UUID(), b = UUID(), c = UUID(), d = UUID()
    private let now = Date(timeIntervalSince1970: 10_000)
    private func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: 1_000 + seconds) }

    private func candidate(_ id: UUID, _ kind: AttentionKind?, since: Date? = nil,
                           message: String? = nil) -> InboxQueue.Candidate {
        .init(id: id, kind: kind, message: message, since: since)
    }

    private func entry(_ id: UUID, _ kind: AttentionKind, since: Date) -> InboxQueue.Entry {
        .init(id: id, kind: kind, message: nil, since: since)
    }

    func testLoudestFirstThenWaitingLongest() {
        let rows = InboxQueue.entries(from: [
            candidate(a, .turnDone, since: at(1)),
            candidate(b, .needsInput, since: at(5)),
            candidate(c, .failed, since: at(2)),
            candidate(d, .needsInput, since: at(3)),
        ], held: nil, now: now)
        XCTAssertEqual(rows.map(\.id), [d, b, c, a])
    }

    func testSidebarOrderBreaksATie() {
        let rows = InboxQueue.entries(from: [
            candidate(c, .needsInput, since: at(1)),
            candidate(a, .needsInput, since: at(1)),
        ], held: nil, now: now)
        XCTAssertEqual(rows.map(\.id), [c, a])
    }

    func testAPlainFinishedCommandIsNotListed() {
        let rows = InboxQueue.entries(from: [
            candidate(a, .finished, since: at(1)),
            candidate(b, nil),
            candidate(c, .turnDone, since: at(2)),
        ], held: nil, now: now)
        XCTAssertEqual(rows.map(\.id), [c])
    }

    func testTheHeldRowStaysAfterItsDotCleared() {
        let held = entry(a, .needsInput, since: at(1))
        let rows = InboxQueue.entries(from: [
            candidate(a, nil),
            candidate(b, .needsInput, since: at(2)),
        ], held: held, now: now)
        XCTAssertEqual(rows, [held, entry(b, .needsInput, since: at(2))])
    }

    func testAHeldSessionThatWantsYouAgainIsListedAsItIsNow() {
        let held = entry(a, .turnDone, since: at(1))
        let rows = InboxQueue.entries(from: [candidate(a, .needsInput, since: at(9))],
                                      held: held, now: now)
        XCTAssertEqual(rows, [entry(a, .needsInput, since: at(9))])
    }

    func testAHeldSessionThatClosedIsGone() {
        let rows = InboxQueue.entries(from: [candidate(b, .failed, since: at(2))],
                                      held: entry(a, .needsInput, since: at(1)), now: now)
        XCTAssertEqual(rows.map(\.id), [b])
    }

    func testTheCountIsOnlyWhatIsBlocked() {
        let rows = [entry(a, .needsInput, since: at(1)), entry(b, .failed, since: at(1)),
                    entry(c, .turnDone, since: at(1)), entry(d, .needsInput, since: at(2))]
        XCTAssertEqual(InboxQueue.waitingCount(rows), 2)
    }

    func testUnderThePointerRowsHoldTheirPlaceAndNewOnesWait() {
        let fresh = [entry(c, .needsInput, since: at(0)), entry(b, .needsInput, since: at(1)),
                     entry(a, .failed, since: at(1))]
        let shown = InboxQueue.shown(previous: [a, b, d], fresh: fresh, frozen: true)
        XCTAssertEqual(shown.map(\.id), [a, b], "a and b keep their places, d left, c waits")
    }

    func testWithoutThePointerTheOrderIsTheFreshOne() {
        let fresh = [entry(c, .needsInput, since: at(0)), entry(a, .failed, since: at(1))]
        XCTAssertEqual(InboxQueue.shown(previous: [a, b], fresh: fresh, frozen: false), fresh)
    }

    func testNextIsTheRowThatWasUnderIt() {
        let remaining = [entry(a, .needsInput, since: at(0)), entry(c, .needsInput, since: at(2))]
        XCTAssertEqual(InboxQueue.next(after: b, shown: [a, b, c], remaining: remaining), c)
    }

    func testNextFromTheLastRowIsTheFirstLeft() {
        let remaining = [entry(a, .needsInput, since: at(0)), entry(b, .failed, since: at(2))]
        XCTAssertEqual(InboxQueue.next(after: c, shown: [a, b, c], remaining: remaining), a)
    }

    func testNextSkipsARowThatLeftAtTheSameTime() {
        let remaining = [entry(a, .needsInput, since: at(0)), entry(d, .turnDone, since: at(3))]
        XCTAssertEqual(InboxQueue.next(after: b, shown: [a, b, c, d], remaining: remaining), d)
    }

    func testNothingIsNextWhenTheListEmptied() {
        XCTAssertNil(InboxQueue.next(after: a, shown: [a], remaining: []))
        XCTAssertNil(InboxQueue.next(after: a, shown: [a], remaining: [entry(a, .needsInput, since: at(0))]))
    }

    func testStepsAreHeldAtTheEnds() {
        XCTAssertEqual(InboxQueue.step(1, from: a, in: [a, b, c]), b)
        XCTAssertEqual(InboxQueue.step(1, from: c, in: [a, b, c]), c)
        XCTAssertEqual(InboxQueue.step(-1, from: a, in: [a, b, c]), a)
    }

    func testAStepFromOffTheListStartsAtAnEnd() {
        XCTAssertEqual(InboxQueue.step(1, from: d, in: [a, b, c]), a)
        XCTAssertEqual(InboxQueue.step(-1, from: nil, in: [a, b, c]), c)
        XCTAssertNil(InboxQueue.step(1, from: a, in: []))
    }
}
