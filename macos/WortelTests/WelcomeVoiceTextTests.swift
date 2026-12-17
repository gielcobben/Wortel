import XCTest

/// What the welcome's voice page says and offers for each model as its
/// download goes. A wrong row is a page that says it is downloading when
/// it stopped, or a download button still there once it started.
final class WelcomeVoiceTextTests: XCTestCase {
    func testARowFollowsItsDownload() {
        XCTAssertEqual(WelcomeVoiceText.row(.notDownloaded, queued: false), .offered)
        XCTAssertEqual(WelcomeVoiceText.row(.notDownloaded, queued: true), .queued, "asked for, behind the other one")
        XCTAssertEqual(WelcomeVoiceText.row(.downloading(0.4), queued: false), .downloading(0.4))
        XCTAssertEqual(WelcomeVoiceText.row(.waiting(0.4), queued: false), .paused(0.4))
        XCTAssertEqual(WelcomeVoiceText.row(.preparing, queued: false), .settingUp)
        XCTAssertEqual(WelcomeVoiceText.row(.ready, queued: true), .ready)
        XCTAssertEqual(WelcomeVoiceText.row(.failed(.noSpace), queued: false), .failed(.noSpace))
        XCTAssertEqual(WelcomeVoiceText.row(.failed(.noSpace), queued: true), .queued,
                       "tried again: waiting its turn, not stopped")
    }

    /// The button shows before it is asked for and after it stopped, and
    /// never while it comes down.
    func testTheDownloadButton() {
        XCTAssertTrue(WelcomeVoiceText.Row.offered.offersDownload)
        XCTAssertTrue(WelcomeVoiceText.Row.failed(.filesGone).offersDownload)
        for row: WelcomeVoiceText.Row in [.queued, .downloading(nil), .downloading(0.5), .paused(0.5), .settingUp, .ready] {
            XCTAssertFalse(row.offersDownload, "\(row)")
        }
    }

    func testTheWordsAtARowsEnd() {
        let bytes: Int64 = 621_000_000
        XCTAssertEqual(WelcomeVoiceText.trailing(.offered, bytes: bytes), "621 MB")
        XCTAssertEqual(WelcomeVoiceText.trailing(.queued, bytes: bytes), "Waiting")
        XCTAssertEqual(WelcomeVoiceText.trailing(.downloading(nil), bytes: bytes), "Starting")
        XCTAssertEqual(WelcomeVoiceText.trailing(.downloading(0.5), bytes: bytes), "311 of 621 MB")
        XCTAssertEqual(WelcomeVoiceText.trailing(.downloading(1.4), bytes: bytes), "621 of 621 MB", "never past the whole")
        XCTAssertEqual(WelcomeVoiceText.trailing(.paused(0.5), bytes: bytes), "Paused")
        XCTAssertEqual(WelcomeVoiceText.trailing(.settingUp, bytes: bytes), "Setting up")
        XCTAssertEqual(WelcomeVoiceText.trailing(.ready, bytes: bytes), "Downloaded")
        XCTAssertEqual(WelcomeVoiceText.trailing(.failed(.setUp), bytes: bytes), "Stopped")
    }

    /// Counted as Settings counts the size, so "312 of 621 MB" never mixes
    /// two ways of rounding.
    func testMegabytesRoundAsTheSizeDoes() {
        XCTAssertEqual(WelcomeVoiceText.megabytes(311_500_000), "312")
        XCTAssertEqual(WelcomeVoiceText.megabytes(-5), "0")
        XCTAssertEqual(VoiceModelText.size(621_000_000), WelcomeVoiceText.megabytes(621_000_000) + " MB")
    }

    func testWhatEachModelDoes() {
        XCTAssertEqual(WelcomeVoiceText.detail(.supertonic), "Your agent\u{2019}s voice")
        XCTAssertEqual(WelcomeVoiceText.detail(.nemotron), "Hears you, on this Mac")
    }

    func testTheLineUnderTheRows() {
        let offer = WelcomeVoiceText.caption([.offered, .offered], licenceLink: "https://x/LICENSE")
        XCTAssertFalse(offer.problem)
        XCTAssertTrue(offer.text.hasPrefix("Recommended."))
        XCTAssertTrue(offer.text.contains("[licence](https://x/LICENSE)"), "the licence downloading agrees to")
        let stopped = WelcomeVoiceText.caption([.ready, .failed(.noSpace)], licenceLink: "l")
        XCTAssertEqual(stopped.text, VoiceModelFailure.noSpace.message)
        XCTAssertTrue(stopped.problem)
        XCTAssertEqual(WelcomeVoiceText.caption([.ready, .paused(0.3)], licenceLink: "l").text, VoiceModelText.waiting)
        XCTAssertTrue(WelcomeVoiceText.caption([.ready, .ready], licenceLink: "l").text.hasPrefix("Both are downloaded."))
        XCTAssertTrue(WelcomeVoiceText.caption([], licenceLink: "l").text.hasPrefix("Recommended."),
                      "no rows is not all ready")
    }

    /// No dash in anything the page says.
    func testNoDashes() {
        var lines: [String] = []
        for rows: [WelcomeVoiceText.Row] in [[.offered], [.ready, .ready], [.paused(nil)], [.failed(.tooSlow)]] {
            lines.append(WelcomeVoiceText.caption(rows, licenceLink: "l").text)
        }
        for row: WelcomeVoiceText.Row in [.offered, .queued, .downloading(0.2), .paused(nil), .settingUp, .ready, .failed(.setUp)] {
            lines.append(WelcomeVoiceText.trailing(row, bytes: 843_000_000))
        }
        lines += [WelcomeVoiceText.detail(.supertonic), WelcomeVoiceText.detail(.nemotron)]
        for line in lines {
            XCTAssertFalse(line.contains("\u{2014}") || line.contains("\u{2013}"), line)
        }
    }
}
