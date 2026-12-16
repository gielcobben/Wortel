#if DEBUG
import XCTest

/// The voice's download as the call card and the Setup popover tell it
/// (`VoiceSetupLook`). A miss here is an offer made twice, one made while
/// the voice is already coming down, a percentage that says 100 before it
/// is there, or a Voice row with no way to try again.
final class VoiceSetupLookTests: XCTestCase {
    private let link = "https://example.com/LICENSE"

    private func progress(_ done: Int64, setUp: Bool = false, left: Double? = nil) -> VoiceSetupProgress {
        VoiceSetupProgress(model: .nemotron, settingUp: setUp, bytesDone: done, bytesTotal: 843_000_000, secondsLeft: left)
    }

    /// Whole megabytes as Settings rounds them, and a percentage that never
    /// rounds up to 100.
    func testNumbersRoundAsSettingsDoes() {
        XCTAssertEqual(VoiceSetupLook.megabytes(620_900_000), 621)
        XCTAssertEqual(VoiceSetupLook.megabytes(-5), 0)
        XCTAssertEqual(VoiceSetupLook.amount(progress(312_400_000)), "312 of 843 MB")
        XCTAssertEqual(VoiceSetupLook.percent(0.999), 99)
        XCTAssertEqual(VoiceSetupLook.percent(0.64), 64)
        XCTAssertEqual(VoiceSetupLook.percent(1), 100)
        XCTAssertEqual(VoiceSetupLook.percent(-1), 0)
        XCTAssertEqual(VoiceSetupLook.bytesToGet([(ready: false, bytes: 222), (ready: false, bytes: 621)]), 843)
        XCTAssertEqual(VoiceSetupLook.bytesToGet([(ready: true, bytes: 222), (ready: false, bytes: 621)]), 621)
    }

    /// As a person would say it, never to the second.
    func testTimeLeftIsSaidRoughly() {
        XCTAssertNil(VoiceSetupLook.timeLeft(nil))
        XCTAssertNil(VoiceSetupLook.timeLeft(.infinity))
        XCTAssertEqual(VoiceSetupLook.timeLeft(12), "less than a minute left")
        XCTAssertEqual(VoiceSetupLook.timeLeft(75), "about a minute left")
        XCTAssertEqual(VoiceSetupLook.timeLeft(130), "about 2 minutes left")
        XCTAssertEqual(VoiceSetupLook.timeLeft(59 * 60), "about 59 minutes left")
        XCTAssertEqual(VoiceSetupLook.timeLeft(3600), "about an hour left")
        XCTAssertEqual(VoiceSetupLook.timeLeft(3 * 3600), "about 3 hours left")
    }

    /// Offered once: where the voice is offered, not before (the welcome's
    /// page or an earlier call), and only with nothing under way, stopped
    /// or here.
    func testTheOfferIsMadeOnce() {
        XCTAssertTrue(VoiceSetupLook.offersDownload(offered: true, alreadyOffered: false, phase: .notDownloaded))
        XCTAssertFalse(VoiceSetupLook.offersDownload(offered: true, alreadyOffered: true, phase: .notDownloaded))
        XCTAssertFalse(VoiceSetupLook.offersDownload(offered: false, alreadyOffered: false, phase: .notDownloaded))
        for phase: VoiceSetupPhase in [.checkingSpace, .downloading(progress(1)), .paused(progress(1)), .failed(.noSpace), .ready] {
            XCTAssertFalse(VoiceSetupLook.offersDownload(offered: true, alreadyOffered: false, phase: phase))
        }
        XCTAssertEqual(VoiceSetupLook.offeredKey, "voice.downloadOffered")
    }

    /// The card: the offer while it is open and nothing is under way, one
    /// quiet line while the voice comes down, why it stopped only for the
    /// person who pressed Download on this card, nothing once it is here.
    func testTheCardSaysOneQuietLine() {
        func line(_ phase: VoiceSetupPhase, open: Bool = false, pressed: Bool = false, offered: Bool = true) -> VoiceSetupLook.CardLine? {
            VoiceSetupLook.cardLine(phase, offered: offered, offerOpen: open, pressedHere: pressed, bytesToGet: 843_000_000)
        }
        XCTAssertEqual(line(.notDownloaded, open: true), .offer(bytes: 843_000_000))
        XCTAssertNil(line(.notDownloaded))
        XCTAssertNil(line(.notDownloaded, open: true, offered: false))
        XCTAssertEqual(line(.checkingSpace, open: true), .text("Better voice downloading"))
        XCTAssertEqual(line(.downloading(progress(539_520_000))), .text("Better voice downloading, 64%"))
        XCTAssertEqual(line(.downloading(progress(843_000_000, setUp: true))), .text("Better voice setting up"))
        XCTAssertEqual(line(.paused(progress(539_520_000))), .text("Better voice paused at 64%"))
        XCTAssertNil(line(.failed(.filesGone)))
        XCTAssertEqual(line(.failed(.noSpace), pressed: true), .text("Better voice not ready. \(VoiceModelText.noSpace)"))
        XCTAssertNil(line(.failed(.trashRefused), pressed: true))
        XCTAssertNil(line(.ready, open: true, pressed: true))
        XCTAssertNil(line(.downloading(progress(1)), offered: false))

        XCTAssertEqual(VoiceSetupLook.offerTitle(bytes: 843_000_000), "Get the better voice (843 MB)")
        XCTAssertEqual(VoiceSetupLook.offerTitle(bytes: 620_900_000), "Get the better voice (621 MB)")
        // Supertonic's licence is shown before it is downloaded.
        XCTAssertTrue(VoiceSetupLook.offerNote(licenceLink: link).contains("[licence](\(link))"))
    }

    /// The Setup popover's Voice row: Download with its size and licence,
    /// how far with the time left, a spinner where there is no count, Try
    /// Again after a failure, a checkmark once it is here.
    func testTheSetupRowHasAControlInEveryPhase() {
        let none = VoiceSetupLook.setupRow(.notDownloaded, bytesToGet: 621_000_000, licenceLink: link)
        XCTAssertEqual(none.control, .download)
        XCTAssertTrue(none.detail.contains("621 MB"))
        XCTAssertTrue(none.detail.contains("[licence](\(link))"))
        XCTAssertEqual(VoiceSetupLook.setupRow(.checkingSpace, bytesToGet: 0, licenceLink: link).control, .spinner)
        let down = VoiceSetupLook.setupRow(.downloading(progress(421_500_000, left: 130)), bytesToGet: 0, licenceLink: link)
        XCTAssertEqual(down, .init(detail: "422 of 843 MB, about 2 minutes left.", control: .progress(0.5, paused: false)))
        XCTAssertEqual(VoiceSetupLook.setupRow(.downloading(progress(421_500_000)), bytesToGet: 0, licenceLink: link).detail,
                       "422 of 843 MB.")
        XCTAssertEqual(VoiceSetupLook.setupRow(.downloading(progress(843_000_000, setUp: true)), bytesToGet: 0, licenceLink: link).control,
                       .spinner)
        XCTAssertEqual(VoiceSetupLook.setupRow(.paused(progress(421_500_000)), bytesToGet: 0, licenceLink: link),
                       .init(detail: VoiceModelText.waiting, control: .progress(0.5, paused: true)))
        XCTAssertEqual(VoiceSetupLook.setupRow(.failed(.filesGone), bytesToGet: 0, licenceLink: link),
                       .init(detail: VoiceModelText.filesGone, control: .tryAgain))
        XCTAssertEqual(VoiceSetupLook.setupRow(.failed(.trashRefused), bytesToGet: 0, licenceLink: link).control, .download)
        XCTAssertEqual(VoiceSetupLook.setupRow(.ready, bytesToGet: 0, licenceLink: link).control, .done)
    }

    /// No dashes in anything a person reads here.
    func testNoDashes() {
        var texts = [VoiceSetupLook.offerTitle(bytes: 843_000_000), VoiceSetupLook.offerNote(licenceLink: link)]
        let phases: [VoiceSetupPhase] = [.notDownloaded, .checkingSpace, .downloading(progress(5, left: 99)), .paused(progress(5)),
                                         .failed(.noSpace), .failed(.tooSlow), .failed(.setUp), .failed(.filesGone), .ready]
        for phase in phases {
            texts.append(VoiceSetupLook.setupRow(phase, bytesToGet: 843_000_000, licenceLink: link).detail)
            if case .text(let text)? = VoiceSetupLook.cardLine(phase, offered: true, offerOpen: true, pressedHere: true,
                                                               bytesToGet: 843_000_000) {
                texts.append(text)
            }
        }
        for text in texts {
            XCTAssertFalse(text.contains("\u{2014}") || text.contains("\u{2013}"), text)
        }
    }
}
#endif
