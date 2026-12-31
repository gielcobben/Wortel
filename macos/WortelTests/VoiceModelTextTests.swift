#if DEBUG
import XCTest

/// What a downloaded model's row says in Settings ▸ Voice, under its picker,
/// and in the list on Settings ▸ Speech Models. Its first version named only the licence's owner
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
                                         .waiting(0.2), .waiting(nil), .failed(.setUp)]
        for model in VoiceModel.allCases {
            for state in states {
                XCTAssertEqual(chosen(state, model)?.title, model.name)
            }
            for state in states + [.ready] {
                let row = VoiceModelText.listRow(.init(model: model, state: state, bytes: 1_000, downloadBytes: bytes,
                                                       isChosen: false), licenceLink: link)
                XCTAssertEqual(row.title, model.name)
                XCTAssertNotNil(row.tag)
            }
        }
        XCTAssertEqual(VoiceModel.supertonic.name, "Supertonic 3")
    }

    /// An Intel Mac is not offered 621 MB that would then be too slow
    /// (review of 2026-12-30); what is there can still go to the Trash.
    func testAnIntelMacIsOfferedNoDownload() {
        for state in [VoiceModelState.notDownloaded, .failed(.tooSlow), .waiting(0.5)] {
            let row = VoiceModelText.chosenRow(.nemotron, state: state, downloadBytes: bytes, licenceLink: link, runsHere: false)
            XCTAssertEqual(row?.note, "It needs a Mac with Apple silicon.")
            XCTAssertEqual(row?.controls, [])
            for (onDisk, controls) in [(Int64(0), []), (480, [VoiceModelControl.moveToTrash])] {
                let inList = VoiceModelText.listRow(.init(model: .nemotron, state: state, bytes: onDisk, downloadBytes: bytes,
                                                          isChosen: true, runsHere: false), licenceLink: link)
                XCTAssertEqual(inList.note, "For hearing. It needs a Mac with Apple silicon.")
                XCTAssertEqual(inList.controls, controls)
            }
        }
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
        let row = chosen(.failed(.filesGone))
        XCTAssertEqual(row?.note, "It can\u{2019}t be downloaded right now: its files aren\u{2019}t on Hugging Face any more.")
        XCTAssertEqual(row?.controls, [.moveToTrash, .tryAgain])
        XCTAssertEqual(row?.isProblem, true)
    }

    func testATrashThatWasRefusedOffersOnlyTheTrashAgain() {
        XCTAssertEqual(chosen(.failed(.trashRefused))?.controls, [.moveToTrash])
        let row = VoiceModelText.listRow(.init(model: .parakeet, state: .failed(.trashRefused),
                                               bytes: 480, downloadBytes: bytes, isChosen: false), licenceLink: link)
        XCTAssertEqual(row.controls, [.moveToTrash])
        XCTAssertEqual(chosen(.failed(.noSpace))?.controls, [.moveToTrash, .tryAgain])
    }

    /// Stopped by the network, it says it goes on by itself, keeps its bar
    /// where it was, and can be cancelled; no Try Again, as it tries.
    func testAWaitingDownloadSaysItGoesOnByItself() {
        let row = chosen(.waiting(0.5))
        XCTAssertEqual(row?.note, "The download paused: no connection. It continues when you\u{2019}re back online.")
        XCTAssertEqual(row?.controls, [.progress(0.5), .cancel])
        XCTAssertEqual(row?.isProblem, false)
        XCTAssertEqual(chosen(.waiting(nil))?.controls, [.cancel])
        let inList = VoiceModelText.listRow(listed(.waiting(0.5)), licenceLink: link)
        XCTAssertTrue(inList.note.hasPrefix("For hearing. The download paused"))
        XCTAssertEqual(inList.tag, "Paused")
    }

    /// Every reason has its own line, none with a dash.
    func testEveryFailureSaysWhyInItsOwnWords() {
        let all: [VoiceModelFailure] = [.noSpace, .filesGone, .tooSlow, .setUp, .trashRefused, .unreachable]
        XCTAssertEqual(Set(all.map(\.message)).count, all.count)
        for failure in all {
            XCTAssertFalse(failure.message.contains("\u{2014}"))
            XCTAssertFalse(failure.message.contains("\u{2013}"))
        }
        XCTAssertTrue(VoiceModelFailure.noSpace.message.contains("5 GB"))
    }

    func testOnceReadyTheRowUnderThePickerGoes() {
        XCTAssertNil(chosen(.ready))
    }

    func testTheButtonsNameTheTrash() {
        XCTAssertEqual(VoiceModelControl.moveToTrash.title, "Move to Trash")
        XCTAssertEqual(VoiceModelControl.tryAgain.title, "Try Again")
        XCTAssertNil(VoiceModelControl.spinner.title)
    }

    private func listed(_ state: VoiceModelState, model: VoiceModel = .nemotron, bytes onDisk: Int64 = 0,
                        chosen: Bool = false) -> VoiceModelText.Listed {
        .init(model: model, state: state, bytes: onDisk, downloadBytes: bytes, isChosen: chosen)
    }

    func testEveryStateHasItsWordAtAGlance() {
        XCTAssertEqual(VoiceModelText.standing(listed(.ready, chosen: true)), .inUse)
        XCTAssertEqual(VoiceModelText.standing(listed(.ready, chosen: false)), .downloaded)
        XCTAssertEqual(VoiceModelText.standing(listed(.notDownloaded, chosen: true)), .notDownloaded)
        XCTAssertEqual(VoiceModelText.standing(listed(.downloading(0.4))), .downloading)
        XCTAssertEqual(VoiceModelText.standing(listed(.preparing)), .settingUp)
        XCTAssertEqual(VoiceModelText.standing(listed(.failed(.setUp))), .stopped)
        XCTAssertEqual(VoiceModelText.standing(listed(.waiting(0.4))), .paused)
        XCTAssertEqual(VoiceModelText.Standing.paused.label, "Paused")
        XCTAssertEqual(VoiceModelText.Standing.inUse.label, "In use")
        XCTAssertEqual(VoiceModelText.Standing.downloaded.label, "Downloaded")
        XCTAssertEqual(VoiceModelText.Standing.notDownloaded.label, "Not downloaded")
    }

    func testAModelHereSaysWhatItIsForAndWhatItTakes() {
        let inUse = VoiceModelText.listRow(listed(.ready, bytes: 620_900_000, chosen: true), licenceLink: link)
        XCTAssertEqual(inUse.note, "For hearing. 621 MB on this Mac. NVIDIA\u{2019}s [licence](\(link)) allows any use.")
        XCTAssertEqual(inUse.tag, "In use")
        XCTAssertEqual(inUse.controls, [.moveToTrash])
        let spare = VoiceModelText.listRow(listed(.ready, model: .supertonic, bytes: 219_000_000), licenceLink: link)
        XCTAssertTrue(spare.note.hasPrefix("For speaking. 219 MB on this Mac. "))
        XCTAssertEqual(spare.tag, "Downloaded")
    }

    func testAModelNotHereOffersItsDownloadAndSaysWhenItIsChosen() {
        let row = VoiceModelText.listRow(listed(.notDownloaded), licenceLink: link)
        XCTAssertEqual(row.note, "For hearing. 621 MB to download. NVIDIA\u{2019}s [licence](\(link)) allows any use.")
        XCTAssertEqual(row.controls, [.download])
        let chosen = VoiceModelText.listRow(listed(.notDownloaded, chosen: true), licenceLink: link)
        XCTAssertTrue(chosen.note.contains("Chosen, and used once it is here."))
    }

    func testWhatAStoppedDownloadLeftCanGoToTheTrashWhenNotChosen() {
        let left = VoiceModelText.listRow(listed(.notDownloaded, bytes: 210_000_000), licenceLink: link)
        XCTAssertEqual(left.note, "For hearing. 210 MB of 621 MB came down.")
        XCTAssertEqual(left.controls, [.moveToTrash, .download])
        let chosen = VoiceModelText.listRow(listed(.notDownloaded, bytes: 210_000_000, chosen: true), licenceLink: link)
        XCTAssertEqual(chosen.controls, [.download])
    }

    func testADownloadInTheListHasItsBarAndCancel() {
        let half = VoiceModelText.listRow(listed(.downloading(0.5)), licenceLink: link)
        XCTAssertEqual(half.note, "For hearing. 310 MB of 621 MB.")
        XCTAssertEqual(half.controls, [.progress(0.5), .cancel])
        XCTAssertEqual(VoiceModelText.listRow(listed(.preparing), licenceLink: link).controls, [.spinner])
    }

    func testTheTotalIsWhatIsOnDisk() {
        XCTAssertEqual(VoiceModelText.total([listed(.ready, bytes: 600), listed(.notDownloaded, model: .parakeet, bytes: 0),
                                             listed(.notDownloaded, model: .supertonic, bytes: 200)]), 800)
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
            for state: VoiceModelState in [.ready, .notDownloaded, .downloading(0.3), .preparing] {
                for onDisk: Int64 in [0, 1_000_000] {
                    let row = VoiceModelText.listRow(.init(model: model, state: state, bytes: onDisk, downloadBytes: bytes,
                                                           isChosen: true), licenceLink: link)
                    lines.append(row.note)
                    lines.append(row.tag ?? "")
                }
            }
        }
        for line in lines {
            XCTAssertFalse(line.contains("\u{2014}") || line.contains(" \u{2013} "), line)
        }
    }
}
#endif
