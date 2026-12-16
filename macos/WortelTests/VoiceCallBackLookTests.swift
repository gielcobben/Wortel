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

    // MARK: The voice's download (2026-12-16)

    private func progress(_ done: Int64, setUp: Bool = false, left: Double? = nil) -> VoiceSetupProgress {
        VoiceSetupProgress(model: .nemotron, settingUp: setUp, bytesDone: done, bytesTotal: 843_000_000, secondsLeft: left)
    }

    /// A ring while it comes down (turning with no count), fainter while
    /// it waits, a "!" when it stopped, nothing otherwise, and nothing at
    /// all on a Mac that isn't offered the voice. A refused Trash isn't the
    /// download's: no "!".
    func testTheDownloadIsARingThenAMark() {
        let half = progress(421_500_000)
        XCTAssertEqual(VoiceCallBackLook.download(.checkingSpace, offered: true), .ring(nil))
        XCTAssertEqual(VoiceCallBackLook.download(.downloading(half), offered: true), .ring(0.5))
        XCTAssertEqual(VoiceCallBackLook.download(.paused(half), offered: true), .paused(0.5))
        XCTAssertEqual(VoiceCallBackLook.download(.failed(.filesGone), offered: true), .failed)
        XCTAssertEqual(VoiceCallBackLook.download(.failed(.noSpace), offered: true), .failed)
        XCTAssertEqual(VoiceCallBackLook.download(.failed(.trashRefused), offered: true), .none)
        XCTAssertEqual(VoiceCallBackLook.download(.notDownloaded, offered: true), .none)
        XCTAssertEqual(VoiceCallBackLook.download(.ready, offered: true), .none)
        XCTAssertEqual(VoiceCallBackLook.download(.downloading(half), offered: false), .none)
        XCTAssertEqual(VoiceCallBackLook.download(.failed(.filesGone), offered: false), .none)
    }

    /// Beside the plain phone and a call-back's blue dot; a call on (or
    /// ringing) and a missed call keep their looks.
    func testTheDownloadShowsOnlyWithNoCallAndNoMissedCall() {
        XCTAssertTrue(VoiceCallBackLook.wearsDownload(callOn: false, idle: .plain))
        XCTAssertTrue(VoiceCallBackLook.wearsDownload(callOn: false, idle: .callBack))
        XCTAssertFalse(VoiceCallBackLook.wearsDownload(callOn: false, idle: .missed))
        XCTAssertFalse(VoiceCallBackLook.wearsDownload(callOn: true, idle: .plain))
        XCTAssertFalse(VoiceCallBackLook.wearsDownload(callOn: true, idle: .callBack))
    }

    /// The tooltip says what is coming down and how far, then what a click
    /// does, which is unchanged. No dashes.
    func testTheTooltipSaysWhatIsDownloading() {
        XCTAssertEqual(VoiceCallBackLook.downloadTip(.downloading(progress(312_000_000)), offered: true),
                       "Downloading the voice: 312 of 843 MB")
        XCTAssertEqual(VoiceCallBackLook.downloadTip(.downloading(progress(312_000_000, left: 130)), offered: true),
                       "Downloading the voice: 312 of 843 MB, about 2 minutes left")
        XCTAssertEqual(VoiceCallBackLook.downloadTip(.downloading(progress(843_000_000, setUp: true, left: 10)), offered: true),
                       "Setting up the voice for this Mac")
        // Supertonic set up with Nemotron still to come: still downloading.
        XCTAssertEqual(VoiceCallBackLook.downloadTip(.downloading(progress(222_000_000, setUp: true)), offered: true),
                       "Downloading the voice: 222 of 843 MB")
        XCTAssertEqual(VoiceCallBackLook.downloadTip(.paused(progress(312_000_000)), offered: true),
                       "The voice\u{2019}s download paused at 312 of 843 MB. It goes on by itself once it can connect")
        XCTAssertEqual(VoiceCallBackLook.downloadTip(.failed(.filesGone), offered: true),
                       "The voice isn\u{2019}t ready. \(VoiceModelText.filesGone) Settings \u{25B8} Speech Models has Try Again")
        XCTAssertNil(VoiceCallBackLook.downloadTip(.ready, offered: true))
        XCTAssertNil(VoiceCallBackLook.downloadTip(.notDownloaded, offered: true))
        XCTAssertNil(VoiceCallBackLook.downloadTip(.failed(.trashRefused), offered: true))
        XCTAssertNil(VoiceCallBackLook.downloadTip(.downloading(progress(1)), offered: false))

        let both = VoiceCallBackLook.withDownload("Downloading the voice: 312 of 843 MB", look: "Start Voice Call (\u{2303}\u{2318}T)")
        XCTAssertEqual(both.tooltip, "Downloading the voice: 312 of 843 MB\nStart Voice Call (\u{2303}\u{2318}T)")
        XCTAssertEqual(both.spoken, "Downloading the voice: 312 of 843 MB. Start Voice Call (\u{2303}\u{2318}T)")
        XCTAssertEqual(VoiceCallBackLook.withDownload(nil, look: "Start").tooltip, "Start")

        let phases: [VoiceSetupPhase] = [.checkingSpace, .downloading(progress(5, left: 4000)), .paused(progress(5)),
                                         .failed(.noSpace), .failed(.tooSlow), .failed(.setUp), .failed(.filesGone)]
        for phase in phases {
            let text = VoiceCallBackLook.downloadTip(phase, offered: true) ?? ""
            XCTAssertFalse(text.isEmpty)
            XCTAssertFalse(text.contains("\u{2014}") || text.contains("\u{2013}"), text)
        }
    }
}
#endif
