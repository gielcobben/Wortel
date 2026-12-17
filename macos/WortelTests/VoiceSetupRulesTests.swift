#if DEBUG
import XCTest

/// The voice's setup (`VoiceSetupRules`): the phase two downloads add up
/// to, what an error does to a download, the room it needs, the time left,
/// and what a call uses when nothing was chosen. A miss here is a ring that
/// turns for ever, a download that gives up on a dropped Wi-Fi, or a call
/// on Apple's with the voice downloaded.
final class VoiceSetupRulesTests: XCTestCase {
    private let supertonic: Int64 = 222_000_000
    private let nemotron: Int64 = 620_878_103

    private func phase(_ s: VoiceModelState, _ n: VoiceModelState, checking: Bool = false,
                       left: Double? = nil) -> VoiceSetupPhase {
        VoiceSetupRules.phase(supertonic: s, nemotron: n, supertonicBytes: supertonic, nemotronBytes: nemotron,
                              checkingSpace: checking, secondsLeft: left)
    }

    // MARK: Defaults

    /// No choice stored: the best one ready. A choice stays, Apple's too.
    func testACallUsesTheBestReadyUnlessOneWasChosen() {
        XCTAssertEqual(VoiceSetupRules.recogniser(stored: nil, nemotronReady: false), "speech")
        XCTAssertEqual(VoiceSetupRules.recogniser(stored: nil, nemotronReady: true), "nemotron")
        XCTAssertEqual(VoiceSetupRules.recogniser(stored: "", nemotronReady: true), "nemotron")
        XCTAssertEqual(VoiceSetupRules.recogniser(stored: "speech", nemotronReady: true), "speech")
        XCTAssertEqual(VoiceSetupRules.recogniser(stored: "dictation", nemotronReady: true), "dictation")
        XCTAssertEqual(VoiceSetupRules.recogniser(stored: "parakeet", nemotronReady: false), "parakeet")
        XCTAssertEqual(VoiceSetupRules.engine(stored: nil, supertonicReady: false), "apple")
        XCTAssertEqual(VoiceSetupRules.engine(stored: nil, supertonicReady: true), "supertonic-3")
        XCTAssertEqual(VoiceSetupRules.engine(stored: "apple", supertonicReady: true), "apple")
        XCTAssertEqual(VoiceSetupRules.engine(stored: "supertonic-3", supertonicReady: false), "supertonic-3")
    }

    func testOfferedOnlyOnMacOS26WithAppleSilicon() {
        XCTAssertTrue(VoiceSetupRules.isOffered(macOS26: true, appleSilicon: true))
        XCTAssertFalse(VoiceSetupRules.isOffered(macOS26: true, appleSilicon: false))
        XCTAssertFalse(VoiceSetupRules.isOffered(macOS26: false, appleSilicon: true))
    }

    /// Supertonic first, being smaller: the welcome plays it while
    /// Nemotron comes down.
    func testSupertonicComesFirst() {
        XCTAssertEqual(VoiceSetupRules.models, [.supertonic, .nemotron])
    }

    // MARK: Room

    func testItNeedsFiveGigabytesFreeToStart() {
        XCTAssertTrue(VoiceSetupRules.hasRoom(available: 5_000_000_000))
        XCTAssertTrue(VoiceSetupRules.hasRoom(available: 80_000_000_000))
        XCTAssertFalse(VoiceSetupRules.hasRoom(available: 4_999_999_999))
        XCTAssertFalse(VoiceSetupRules.hasRoom(available: 0))
        // The volume wouldn't say: it starts, and a full disk is caught as
        // it comes down.
        XCTAssertTrue(VoiceSetupRules.hasRoom(available: nil))
    }

    // MARK: When a download stops

    func testTheNetworkWaitsAndGoesOn() {
        XCTAssertEqual(VoiceSetupRules.outcome(.offline), .waitForConnection)
        XCTAssertEqual(VoiceSetupRules.outcome(.network), .waitForConnection)
        for status in [408, 429, 500, 502, 503, 504] {
            XCTAssertEqual(VoiceSetupRules.outcome(.http(status)), .waitForConnection, "\(status)")
        }
    }

    /// Hugging Face no longer having the pinned files is said as that, not
    /// as a connection to wait for.
    func testFilesGoneUpstreamFail() {
        for status in [401, 403, 404, 410] {
            XCTAssertEqual(VoiceSetupRules.outcome(.http(status)), .failed(.filesGone), "\(status)")
        }
        XCTAssertEqual(VoiceSetupRules.outcome(.missingFiles), .failed(.filesGone))
    }

    /// A file that came down wrong is tried once more, then given up; online
    /// waits that get no further give up after `onlineWaitsAllowed`, so a
    /// download never turns for ever without a Try Again.
    func testAWaitThatGetsNowhereGivesUp() {
        XCTAssertEqual(VoiceSetupRules.outcome(.badFile), .waitForConnection)
        XCTAssertFalse(VoiceSetupRules.givesUp(badFiles: 1, onlineWaits: 1))
        XCTAssertTrue(VoiceSetupRules.givesUp(badFiles: 2, onlineWaits: 0))
        XCTAssertFalse(VoiceSetupRules.givesUp(badFiles: 0, onlineWaits: VoiceSetupRules.onlineWaitsAllowed))
        XCTAssertTrue(VoiceSetupRules.givesUp(badFiles: 0, onlineWaits: VoiceSetupRules.onlineWaitsAllowed + 1))
    }

    func testTheRestFailWithTheirOwnReason() {
        XCTAssertEqual(VoiceSetupRules.outcome(.cancelled), .stopped)
        XCTAssertEqual(VoiceSetupRules.outcome(.outOfSpace), .failed(.noSpace))
        XCTAssertEqual(VoiceSetupRules.outcome(.slow), .failed(.tooSlow))
        XCTAssertEqual(VoiceSetupRules.outcome(.setUp), .failed(.setUp))
        XCTAssertEqual(VoiceSetupRules.outcome(.http(302)), .failed(.setUp))
    }

    /// Offline, it waits for the Mac to be back online; online, a while,
    /// longer each time, never more than five minutes.
    func testHowLongAWaitingDownloadWaits() {
        XCTAssertNil(VoiceSetupRules.retryDelay(attempt: 1, online: false))
        XCTAssertNil(VoiceSetupRules.retryDelay(attempt: 9, online: false))
        XCTAssertEqual(VoiceSetupRules.retryDelay(attempt: 1, online: true), 5)
        XCTAssertEqual(VoiceSetupRules.retryDelay(attempt: 2, online: true), 10)
        XCTAssertEqual(VoiceSetupRules.retryDelay(attempt: 4, online: true), 40)
        XCTAssertEqual(VoiceSetupRules.retryDelay(attempt: 7, online: true), 300)
        XCTAssertEqual(VoiceSetupRules.retryDelay(attempt: 40, online: true), 300)
        XCTAssertEqual(VoiceSetupRules.retryDelay(attempt: 0, online: true), 5)
    }

    // MARK: The phase

    func testNothingStartedIsNotDownloaded() {
        XCTAssertEqual(phase(.notDownloaded, .notDownloaded), .notDownloaded)
        // One here, the other not: still to download, and Supertonic can
        // be heard meanwhile (`VoiceSetup.supertonicReady`).
        XCTAssertEqual(phase(.ready, .notDownloaded), .notDownloaded)
    }

    func testBothHereIsReadyWhateverElse() {
        XCTAssertEqual(phase(.ready, .ready), .ready)
        XCTAssertEqual(phase(.ready, .ready, checking: true), .ready)
    }

    func testReadingTheSpaceComesFirst() {
        XCTAssertEqual(phase(.notDownloaded, .notDownloaded, checking: true), .checkingSpace)
        XCTAssertEqual(phase(.failed(.filesGone), .notDownloaded, checking: true), .checkingSpace)
    }

    /// The bytes are over both: a model here counts whole, one coming down
    /// how far it is.
    func testADownloadCountsOverBothModels() {
        guard case .downloading(let progress) = phase(.downloading(0.5), .notDownloaded, left: 42) else {
            return XCTFail("not downloading")
        }
        XCTAssertEqual(progress.model, .supertonic)
        XCTAssertFalse(progress.settingUp)
        XCTAssertEqual(progress.bytesDone, 111_000_000)
        XCTAssertEqual(progress.bytesTotal, supertonic + nemotron)
        XCTAssertEqual(progress.secondsLeft, 42)
        guard case .downloading(let later) = phase(.ready, .downloading(0.5)) else { return XCTFail("not downloading") }
        XCTAssertEqual(later.model, .nemotron)
        XCTAssertEqual(later.bytesDone, supertonic + nemotron / 2)
        XCTAssertEqual(later.fraction, Double(supertonic + nemotron / 2) / Double(supertonic + nemotron), accuracy: 0.0001)
        guard case .downloading(let settingUp) = phase(.preparing, .notDownloaded) else { return XCTFail("not set up") }
        XCTAssertTrue(settingUp.settingUp)
        XCTAssertEqual(settingUp.bytesDone, supertonic)
    }

    func testANetworkWaitIsPausedWhileNothingElseMoves() {
        guard case .paused(let progress) = phase(.ready, .waiting(0.25)) else { return XCTFail("not paused") }
        XCTAssertEqual(progress.model, .nemotron)
        XCTAssertEqual(progress.bytesDone, supertonic + Int64(0.25 * Double(nemotron)))
        // One waiting beside one coming down is still downloading.
        if case .downloading = phase(.waiting(0.5), .downloading(0.1)) {} else { XCTFail("not downloading") }
    }

    /// Under way wins over a failure, so the ring turns while Nemotron
    /// comes down after Supertonic stopped; then the failure shows.
    func testAFailureShowsOnceNothingIsUnderWay() {
        if case .downloading = phase(.failed(.filesGone), .downloading(0.3)) {} else { XCTFail("not downloading") }
        XCTAssertEqual(phase(.failed(.filesGone), .ready), .failed(.filesGone))
        XCTAssertEqual(phase(.ready, .failed(.tooSlow)), .failed(.tooSlow))
        XCTAssertEqual(phase(.failed(.noSpace), .failed(.noSpace)), .failed(.noSpace))
    }

    func testBytesDoneByState() {
        XCTAssertEqual(VoiceSetupRules.bytesDone(.ready, of: 100), 100)
        XCTAssertEqual(VoiceSetupRules.bytesDone(.preparing, of: 100), 100)
        XCTAssertEqual(VoiceSetupRules.bytesDone(.downloading(0.4), of: 100), 40)
        XCTAssertEqual(VoiceSetupRules.bytesDone(.waiting(0.4), of: 100), 40)
        XCTAssertEqual(VoiceSetupRules.bytesDone(.downloading(nil), of: 100), 0)
        XCTAssertEqual(VoiceSetupRules.bytesDone(.downloading(1.7), of: 100), 100)
        XCTAssertEqual(VoiceSetupRules.bytesDone(.failed(.setUp), of: 100), 0)
        XCTAssertEqual(VoiceSetupRules.bytesDone(.notDownloaded, of: 100), 0)
    }

    // MARK: Time left

    func testTheRateNeedsTwoSecondsThatMoved() {
        var rate = VoiceSetupRules.Rate()
        rate.add(time: 0, bytes: 0)
        rate.add(time: 1, bytes: 10_000_000)
        XCTAssertNil(rate.bytesPerSecond)
        rate.add(time: 2, bytes: 20_000_000)
        XCTAssertEqual(rate.bytesPerSecond ?? 0, 10_000_000, accuracy: 1)
        var still = VoiceSetupRules.Rate()
        still.add(time: 0, bytes: 5)
        still.add(time: 5, bytes: 5)
        XCTAssertNil(still.bytesPerSecond)
    }

    /// Over the last eight seconds only, so a slow start doesn't hold the
    /// estimate down; a count that goes back starts over.
    func testTheRateIsRecentAndStartsOver() {
        var rate = VoiceSetupRules.Rate()
        for second in 0...10 { rate.add(time: Double(second), bytes: Int64(second) * 1_000_000) }
        for second in 11...20 { rate.add(time: Double(second), bytes: 10_000_000 + Int64(second - 10) * 5_000_000) }
        XCTAssertEqual(rate.bytesPerSecond ?? 0, 5_000_000, accuracy: 1)
        rate.add(time: 21, bytes: 3)
        XCTAssertNil(rate.bytesPerSecond)
        XCTAssertEqual(rate.samples.count, 1)
        rate.reset()
        XCTAssertTrue(rate.samples.isEmpty)
    }

    func testTimeLeftIsTheBytesAtTheRateAndTheSetUps() {
        XCTAssertEqual(VoiceSetupRules.secondsLeft(bytesLeft: 100_000_000, bytesPerSecond: 10_000_000, setUpsLeft: 2), 30)
        XCTAssertNil(VoiceSetupRules.secondsLeft(bytesLeft: 100, bytesPerSecond: nil, setUpsLeft: 1))
        XCTAssertNil(VoiceSetupRules.secondsLeft(bytesLeft: 100, bytesPerSecond: 0, setUpsLeft: 1))
        XCTAssertEqual(VoiceSetupRules.secondsLeft(bytesLeft: 0, bytesPerSecond: nil, setUpsLeft: 1), 10)
    }
}
#endif
