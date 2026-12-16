import XCTest

/// What the welcome's voice page says and offers as the voice's download
/// goes. A wrong line is a page that says it is downloading when it stopped,
/// or a Download Voice that is still there once it started.
final class WelcomeVoiceTextTests: XCTestCase {
    private func progress(_ done: Int64, left: Double?, settingUp: Bool = false) -> VoiceSetupProgress {
        VoiceSetupProgress(model: .nemotron, settingUp: settingUp, bytesDone: done,
                           bytesTotal: 843_000_000, secondsLeft: left)
    }

    func testTheOfferSaysWhatItFetchesAndLinksTheLicence() {
        XCTAssertEqual(WelcomeVoiceText.offer(modelsLeft: 2, bytes: 843_000_000, licenceLink: "https://x/LICENSE"),
                       "Downloads two models, 843 MB, from Hugging Face. "
                       + "The voice\u{2019}s [licence](https://x/LICENSE) rules out some uses.")
        XCTAssertTrue(WelcomeVoiceText.offer(modelsLeft: 1, bytes: 621_000_000, licenceLink: "l")
            .hasPrefix("Downloads one more model, 621 MB,"),
                      "one model already here, from Settings")
    }

    func testTheLineWhileItComesDown() {
        XCTAssertEqual(WelcomeVoiceText.status(.downloading(progress(312_400_000, left: 130))),
                       "Downloading the voice, 312 of 843 MB, about\u{00A0}2\u{00A0}minutes\u{00A0}left")
        XCTAssertEqual(WelcomeVoiceText.status(.downloading(progress(4_000_000, left: nil))),
                       "Downloading the voice, 4 of 843 MB", "no rate yet: no time")
        XCTAssertEqual(WelcomeVoiceText.status(.downloading(progress(222_000_000, left: 70, settingUp: true))),
                       "Downloading the voice, 222 of 843 MB, about\u{00A0}1\u{00A0}minute\u{00A0}left",
                       "Supertonic set up while Nemotron is still to come")
        XCTAssertEqual(WelcomeVoiceText.status(.downloading(progress(843_000_000, left: 10, settingUp: true))),
                       "Setting up the voice for this Mac, less\u{00A0}than\u{00A0}a\u{00A0}minute\u{00A0}left")
        XCTAssertEqual(WelcomeVoiceText.status(.checkingSpace), "Checking the free space\u{2026}")
    }

    func testPausedFailedAndReadySayWhy() {
        XCTAssertEqual(WelcomeVoiceText.status(.paused(progress(500_000_000, left: nil))), VoiceModelText.waiting)
        XCTAssertEqual(WelcomeVoiceText.status(.failed(.filesGone)), VoiceModelFailure.filesGone.message)
        XCTAssertEqual(WelcomeVoiceText.status(.failed(.noSpace)), VoiceModelFailure.noSpace.message)
        XCTAssertEqual(WelcomeVoiceText.status(.ready), WelcomeVoiceText.ready)
        XCTAssertNil(WelcomeVoiceText.status(.notDownloaded), "the offer is shown")
    }

    func testTimeLeft() {
        func timeLeft(_ seconds: Double?) -> String? {
            WelcomeVoiceText.timeLeft(seconds)?.replacingOccurrences(of: "\u{00A0}", with: " ")
        }
        XCTAssertFalse(WelcomeVoiceText.timeLeft(130)!.contains(" "), "held together, so it never wraps inside")
        XCTAssertNil(WelcomeVoiceText.timeLeft(nil))
        XCTAssertNil(timeLeft(.infinity))
        XCTAssertEqual(timeLeft(0), "less than a minute left")
        XCTAssertEqual(timeLeft(59), "less than a minute left")
        XCTAssertEqual(timeLeft(60), "about 1 minute left")
        XCTAssertEqual(timeLeft(89), "about 1 minute left")
        XCTAssertEqual(timeLeft(91), "about 2 minutes left")
        XCTAssertEqual(timeLeft(59 * 60), "about 59 minutes left")
        XCTAssertEqual(timeLeft(3600), "about 1 hour left")
        XCTAssertEqual(timeLeft(3 * 3600), "about 3 hours left")
    }

    func testTheBarFromThePressUntilItStops() {
        XCTAssertNil(WelcomeVoiceText.bar(.notDownloaded))
        XCTAssertEqual(WelcomeVoiceText.bar(.checkingSpace), 0)
        XCTAssertEqual(WelcomeVoiceText.bar(.downloading(progress(421_500_000, left: nil)))!, 0.5, accuracy: 0.001)
        XCTAssertEqual(WelcomeVoiceText.bar(.paused(progress(421_500_000, left: nil)))!, 0.5, accuracy: 0.001)
        XCTAssertNil(WelcomeVoiceText.bar(.failed(.setUp)))
        XCTAssertNil(WelcomeVoiceText.bar(.ready))
        XCTAssertTrue(WelcomeVoiceText.barWaits(.paused(progress(1, left: nil))))
        XCTAssertFalse(WelcomeVoiceText.barWaits(.downloading(progress(1, left: nil))))
    }

    /// Continue from the moment Download Voice is pressed: people carry on
    /// while it comes down.
    func testTheButtons() {
        XCTAssertEqual(WelcomeVoiceText.buttons(.notDownloaded, supertonicReady: false).main, .download)
        XCTAssertEqual(WelcomeVoiceText.buttons(.notDownloaded, supertonicReady: false).quiet, .notNow)
        XCTAssertEqual(WelcomeVoiceText.buttons(.notDownloaded, supertonicReady: true).quiet, .notNow,
                       "the recogniser still to fetch: the offer comes first")
        for phase: VoiceSetupPhase in [.checkingSpace, .downloading(progress(1, left: nil)),
                                       .paused(progress(1, left: nil))] {
            XCTAssertEqual(WelcomeVoiceText.buttons(phase, supertonicReady: false).main, .continue, "\(phase)")
            XCTAssertNil(WelcomeVoiceText.buttons(phase, supertonicReady: false).quiet, "\(phase)")
        }
        XCTAssertEqual(WelcomeVoiceText.buttons(.failed(.filesGone), supertonicReady: false).main, .continue)
        XCTAssertEqual(WelcomeVoiceText.buttons(.failed(.filesGone), supertonicReady: true).quiet, .tryAgain)
        XCTAssertEqual(WelcomeVoiceText.Main.download.title, "Download Voice")
    }

    /// Supertonic comes down first: it can be heard while Nemotron still
    /// comes down, and once both are here.
    func testHearItOnceTheVoiceIsHere() {
        XCTAssertEqual(WelcomeVoiceText.buttons(.downloading(progress(400_000_000, left: 60)), supertonicReady: true).quiet,
                       .hearIt)
        XCTAssertEqual(WelcomeVoiceText.buttons(.paused(progress(400_000_000, left: nil)), supertonicReady: true).quiet,
                       .hearIt)
        XCTAssertEqual(WelcomeVoiceText.buttons(.ready, supertonicReady: true).main, .continue)
        XCTAssertEqual(WelcomeVoiceText.buttons(.ready, supertonicReady: true).quiet, .hearIt)
        XCTAssertEqual(WelcomeVoiceText.Quiet.hearIt.title, "Hear It")
    }

    /// No dash in anything the page says.
    func testNoDashes() {
        var lines = [WelcomeVoiceText.offer(modelsLeft: 2, bytes: 843_000_000, licenceLink: "l"), WelcomeVoiceText.ready]
        lines += [VoiceSetupPhase.checkingSpace, .downloading(progress(312_000_000, left: 130)),
                  .paused(progress(1, left: nil)), .failed(.tooSlow)].compactMap(WelcomeVoiceText.status)
        for line in lines {
            XCTAssertFalse(line.contains("\u{2014}") || line.contains("\u{2013}"), line)
        }
    }
}
