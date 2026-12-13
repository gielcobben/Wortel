#if DEBUG
import XCTest

/// What a downloaded model's row says in Settings ▸ Voice, and which models
/// On this Mac lists. Its first version named only the licence's owner
/// ("Downloaded", then NVIDIA's licence), and a model chosen away from was
/// on disk with no row anywhere: both are lines, not crashes.
final class VoiceModelTextTests: XCTestCase {
    private let link = "https://example.com/licence"
    private let bytes: Int64 = 620_878_103

    private func chosen(_ state: VoiceModelState, _ model: VoiceModel = .nemotron) -> VoiceModelRowText? {
        VoiceModelText.chosenRow(model, state: state, downloadBytes: bytes, licenceLink: link)
    }

    func testEveryRowIsTitledWithTheModelsName() {
        let states: [VoiceModelState] = [.notDownloaded, .downloading(nil), .downloading(0.5), .preparing,
                                         .failed("Why.")]
        for model in VoiceModel.allCases {
            for state in states {
                XCTAssertEqual(chosen(state, model)?.title, model.name)
            }
            for state in states + [.ready] {
                let row = VoiceModelText.storedRow(.init(model: model, state: state, bytes: 1_000, isChosen: false),
                                                   licenceLink: link)
                XCTAssertEqual(row.title, model.name)
            }
        }
        XCTAssertEqual(VoiceModel.supertonic.name, "Supertonic 3")
    }

    func testNotDownloadedSaysItsSizeAndLicenceAndOffersDownload() {
        let row = chosen(.notDownloaded)
        XCTAssertEqual(row?.note, "621 MB to download. NVIDIA\u{2019}s [licence](\(link)) allows any use.")
        XCTAssertEqual(row?.controls, [.download])
        XCTAssertEqual(chosen(.notDownloaded, .parakeet)?.note,
                       "621 MB to download. NVIDIA\u{2019}s [licence](\(link)) allows any use, with credit.")
        XCTAssertEqual(chosen(.notDownloaded, .supertonic)?.note,
                       "621 MB to download. Its [licence](\(link)) rules out some uses.")
    }

    func testADownloadSaysHowFarWithABarOnceThereIsACount() {
        XCTAssertEqual(chosen(.downloading(nil))?.note, "Starting the download.")
        XCTAssertEqual(chosen(.downloading(nil))?.controls, [.spinner, .cancel])
        let half = chosen(.downloading(0.5))
        XCTAssertEqual(half?.note, "310 MB of 621 MB.")
        XCTAssertEqual(half?.controls, [.progress(0.5), .cancel])
    }

    func testPreparingHasOnlyASpinner() {
        XCTAssertEqual(chosen(.preparing)?.note, "Setting it up for this Mac.")
        XCTAssertEqual(chosen(.preparing)?.controls, [.spinner])
    }

    func testAFailureSaysWhyAndOffersTheTrashAndTryingAgain() {
        let row = chosen(.failed("The download stopped."))
        XCTAssertEqual(row?.note, "The download stopped.")
        XCTAssertEqual(row?.controls, [.moveToTrash, .tryAgain])
        XCTAssertEqual(row?.isProblem, true)
    }

    func testATrashThatWasRefusedOffersOnlyTheTrashAgain() {
        XCTAssertEqual(chosen(.failed(VoiceModelText.trashRefused))?.controls, [.moveToTrash])
        let row = VoiceModelText.storedRow(.init(model: .parakeet, state: .failed(VoiceModelText.trashRefused),
                                                 bytes: 480, isChosen: false), licenceLink: link)
        XCTAssertEqual(row.controls, [.moveToTrash])
        XCTAssertEqual(chosen(.failed(VoiceModelText.connection))?.controls, [.moveToTrash, .tryAgain])
    }

    func testOnceReadyTheRowUnderThePickerGoes() {
        XCTAssertNil(chosen(.ready))
    }

    func testTheButtonsNameTheTrash() {
        XCTAssertEqual(VoiceModelControl.moveToTrash.title, "Move to Trash")
        XCTAssertEqual(VoiceModelControl.tryAgain.title, "Try Again")
        XCTAssertNil(VoiceModelControl.spinner.title)
    }

    func testOnThisMacListsWhatIsReadyChosenOrNot() {
        let listed = VoiceModelText.stored([
            .init(model: .nemotron, state: .ready, bytes: 600, isChosen: false),
            .init(model: .parakeet, state: .notDownloaded, bytes: 0, isChosen: true),
            .init(model: .supertonic, state: .ready, bytes: 200, isChosen: true),
        ])
        XCTAssertEqual(listed.map(\.model), [.nemotron, .supertonic])
    }

    func testOnThisMacListsWhatAStoppedDownloadLeftOnlyWhenNotChosen() {
        let left = VoiceModelText.stored([
            .init(model: .nemotron, state: .notDownloaded, bytes: 210, isChosen: false),
            .init(model: .parakeet, state: .notDownloaded, bytes: 210, isChosen: true),
            .init(model: .supertonic, state: .failed("Why."), bytes: 100, isChosen: false),
        ])
        XCTAssertEqual(left.map(\.model), [.nemotron, .supertonic])
    }

    func testOnThisMacLeavesOutADownloadUnderWay() {
        let none = VoiceModelText.stored([
            .init(model: .nemotron, state: .downloading(0.2), bytes: 120, isChosen: false),
            .init(model: .parakeet, state: .preparing, bytes: 480, isChosen: true),
            .init(model: .supertonic, state: .notDownloaded, bytes: 0, isChosen: false),
        ])
        XCTAssertTrue(none.isEmpty)
    }

    func testAStoredRowSaysWhetherItIsInUseAndWhatItTakes() {
        let inUse = VoiceModelText.storedRow(.init(model: .nemotron, state: .ready, bytes: 620_900_000, isChosen: true),
                                             licenceLink: link)
        XCTAssertEqual(inUse.note, "In use. 621 MB.\nNVIDIA\u{2019}s [licence](\(link)) allows any use.")
        XCTAssertEqual(inUse.controls, [.moveToTrash])
        let spare = VoiceModelText.storedRow(.init(model: .nemotron, state: .ready, bytes: 620_900_000, isChosen: false),
                                             licenceLink: link)
        XCTAssertTrue(spare.note.hasPrefix("Not in use. 621 MB.\n"))
        let partial = VoiceModelText.storedRow(.init(model: .parakeet, state: .notDownloaded, bytes: 210_000_000,
                                                     isChosen: false), licenceLink: link)
        XCTAssertEqual(partial.note, "Partly downloaded. 210 MB.")
        XCTAssertEqual(partial.controls, [.moveToTrash])
    }

    func testSizesAreWholeMegabytes() {
        XCTAssertEqual(VoiceModelText.size(620_878_103), "621 MB")
        XCTAssertEqual(VoiceModelText.size(621_400_000), "621 MB")
        XCTAssertEqual(VoiceModelText.size(219_000_000), "219 MB")
        XCTAssertEqual(VoiceModelText.size(0), "0 MB")
    }

    func testADownloadsBarMovingIsNotANewPhase() {
        XCTAssertEqual(VoiceModelState.downloading(0.1).phase, VoiceModelState.downloading(0.9).phase)
        XCTAssertEqual(VoiceModelState.downloading(nil).phase, VoiceModelState.downloading(0.5).phase)
        XCTAssertNotEqual(VoiceModelState.downloading(1).phase, VoiceModelState.preparing.phase)
        XCTAssertNotEqual(VoiceModelState.ready.phase, VoiceModelState.notDownloaded.phase)
    }

    func testThePickersLineSaysWhatACallUsesMeanwhile() {
        XCTAssertEqual(VoiceModelText.untilHere(hears: "dictation"), "Until it is here, calls hear with dictation.")
        XCTAssertEqual(VoiceModelText.untilHere(speaks: "Apple\u{2019}s voice"),
                       "Until it is here, calls speak with Apple\u{2019}s voice.")
    }

    func testNothingTheRowsSayHasADash() {
        var lines: [String] = []
        for model in VoiceModel.allCases {
            for state: VoiceModelState in [.notDownloaded, .downloading(nil), .downloading(0.3), .preparing] {
                lines.append(chosen(state, model)?.note ?? "")
            }
            for state: VoiceModelState in [.ready, .notDownloaded] {
                lines.append(VoiceModelText.storedRow(.init(model: model, state: state, bytes: 1_000_000, isChosen: true),
                                                      licenceLink: link).note)
            }
        }
        for line in lines {
            XCTAssertFalse(line.contains("\u{2014}") || line.contains(" \u{2013} "), line)
        }
    }
}
#endif
