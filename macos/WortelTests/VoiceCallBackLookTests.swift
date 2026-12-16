#if DEBUG
import XCTest

/// The titlebar phone while a call-back waits (`VoiceCallBackLook`). A miss
/// here is a phone that hides a missed call under a calmer dot, or a
/// tooltip that names a session the click won't call.
final class VoiceCallBackLookTests: XCTestCase {

    /// A missed call (red) wins over a call-back waiting (blue), which
    /// wins over the plain phone. A call on or ringing is decided before.
    func testAMissedCallWinsOverACallBack() {
        XCTAssertEqual(VoiceCallBackLook.idle(missed: true, callBacks: 2), .missed)
        XCTAssertEqual(VoiceCallBackLook.idle(missed: true, callBacks: 0), .missed)
        XCTAssertEqual(VoiceCallBackLook.idle(missed: false, callBacks: 1), .callBack)
        XCTAssertEqual(VoiceCallBackLook.idle(missed: false, callBacks: 0), .plain)
    }

    /// One: named. More: the latest named, the rest counted. A click calls
    /// the session in front, whichever is waiting (2026-12-16). No dashes.
    func testTheTooltipNamesTheLatestAndAClickCallsTheSessionInFront() {
        XCTAssertEqual(VoiceCallBackLook.tooltip(sessions: ["docs"]),
                       "Calls you back about \u{201C}docs\u{201D} when it's done. Click to call the session you're in")
        XCTAssertEqual(VoiceCallBackLook.tooltip(sessions: ["docs", "web"]),
                       "Calls you back about \u{201C}docs\u{201D} and 1 more session when they're done. Click to call the session you're in")
        XCTAssertEqual(VoiceCallBackLook.tooltip(sessions: ["docs", "web", "api"]),
                       "Calls you back about \u{201C}docs\u{201D} and 2 more sessions when they're done. Click to call the session you're in")
        XCTAssertEqual(VoiceCallBackLook.tooltip(sessions: []), "")
        for text in [VoiceCallBackLook.tooltip(sessions: ["a", "b"]), VoiceCallBackLook.cancelTitle("a"), VoiceCallBackLook.cancelTitle(nil)] {
            XCTAssertFalse(text.contains("\u{2014}") || text.contains("\u{2013}"), text)
        }
    }

    /// The dot goes when a call-back runs out, not when one is next looked
    /// at: the next end still to come, the earliest of them.
    func testTheNextRunOutIsTheEarliestStillToCome() {
        let now = Date(timeIntervalSince1970: 10_000)
        let lasts: TimeInterval = 7200
        XCTAssertEqual(VoiceCallBackLook.nextRunOut(armedSince: [now.addingTimeInterval(-100), now.addingTimeInterval(-3000)],
                                                    lasts: lasts, now: now), now.addingTimeInterval(4200))
        XCTAssertEqual(VoiceCallBackLook.nextRunOut(armedSince: [now.addingTimeInterval(-8000), now],
                                                    lasts: lasts, now: now), now.addingTimeInterval(7200))
        XCTAssertNil(VoiceCallBackLook.nextRunOut(armedSince: [now.addingTimeInterval(-7200)], lasts: lasts, now: now))
        XCTAssertNil(VoiceCallBackLook.nextRunOut(armedSince: [], lasts: lasts, now: now))
    }

    /// A closed or archived session takes its call-back and its missed
    /// call with it, and leaves the others' (`VoiceCallback.forget`).
    func testClosingASessionTakesItsDotsWithIt() {
        let left = VoiceCallBackLook.afterClosing(1, armed: [1, 2], missed: 1)
        XCTAssertEqual(left.armed, [2])
        XCTAssertNil(left.missed)
        let other = VoiceCallBackLook.afterClosing(3, armed: [1, 2], missed: 1)
        XCTAssertEqual(other.armed, [1, 2])
        XCTAssertEqual(other.missed, 1)
        XCTAssertEqual(VoiceCallBackLook.afterClosing(1, armed: [1], missed: nil).armed, [])
    }

    /// Cancel Call-Back: the session in front when it has one, else the
    /// latest armed; none, greyed.
    func testCancelGoesToTheSessionInFrontFirst() {
        XCTAssertEqual(VoiceCallBackLook.cancelTarget(front: 2, waiting: [1, 2]), 2)
        XCTAssertEqual(VoiceCallBackLook.cancelTarget(front: 3, waiting: [1, 2]), 1)
        XCTAssertEqual(VoiceCallBackLook.cancelTarget(front: nil, waiting: [1, 2]), 1)
        XCTAssertNil(VoiceCallBackLook.cancelTarget(front: 1, waiting: [Int]()))
        XCTAssertEqual(VoiceCallBackLook.cancelTitle("docs"), "Cancel Call-Back About \u{201C}docs\u{201D}")
        XCTAssertEqual(VoiceCallBackLook.cancelTitle(nil), "Cancel Call-Back")
    }
}
#endif
