import XCTest

/// A call's scorecard, counted from its marks, and the replay's baseline.
/// A wrong count is a regression nobody sees.
final class VoiceScorecardTests: XCTestCase {
    private func card(_ marks: [(Double, String)]) -> VoiceScorecard {
        var card = VoiceScorecard()
        for (at, event) in marks { card.add(event, at: at) }
        return card
    }

    private func object(_ line: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
    }

    func testATurnIsAnsweredAndTheReplyTimedFromItsEnd() {
        let card = card([
            (1.0, "gate open run=0.200 voice=no"),
            (2.0, "gate close quiet=0.400"),
            (2.5, "turn end kind=normal words=4 by=rule wait=done"),
            (2.5, "reply kind=turn"),
            (3.7, "voice audible"),
            (5.0, "voice quiet"),
            // Words with no gate opening since the last turn: a phantom.
            (6.0, "turn end kind=normal words=2 by=rule wait=limit"),
            (6.0, "reply kind=turn"),
            (6.8, "voice audible"),
        ])
        XCTAssertEqual(card.turnsAnswered, 2)
        XCTAssertEqual(card.phantomTurns, 1)
        XCTAssertEqual(card.catchUpLimits, 1)
        XCTAssertEqual(card.replyLatencies.map { ($0 * 10).rounded() / 10 }, [1.2, 0.8])
    }

    /// A turn the mind answered with its silent pause tool: the call
    /// pauses, and the voice next heard is an update after the resume, no
    /// reply's wait (2026-12-13: 22.7 s and 16.9 s counted). The clock
    /// stops at the pause, and at a sleep in calls recorded before it.
    func testAPauseOrASleepStopsTheReplysClock() {
        for quiet in ["paused", "sleep"] {
            let card = card([
                (1.0, "gate open run=0.200 voice=no"),
                (2.0, "turn end kind=normal words=4 by=rule wait=done"),
                (2.0, "reply kind=turn"),
                (3.0, quiet),
                (20.0, "resumed by=click held=none"),
                (21.0, "reply kind=update"),
                (21.8, "voice audible"),
            ])
            XCTAssertEqual(card.turnsAnswered, 1, quiet)
            XCTAssertEqual(card.replyLatencies, [], quiet)
            XCTAssertEqual(card.pauses, 1, quiet)
            XCTAssertEqual(card.mutes, 0, quiet)
        }
    }

    /// Deliberately different since 2026-12-13: a mute is the microphone's,
    /// the voice talks on, so a reply's clock runs through it. The
    /// barge-in's own "pause" mark is no call pause.
    func testAMuteLeavesTheReplysClockRunning() {
        let card = card([
            (1.0, "gate open run=0.200 voice=no"),
            (2.0, "turn end kind=normal words=4 by=rule wait=done"),
            (2.0, "reply kind=turn"),
            (2.5, "mute"),
            (2.6, "pause"),
            // A turn heard while paused, under both its names: no pause.
            (2.7, "pause ignored words=2 greeting=no name=no"),
            (2.8, "paused ignored words=2 greeting=no name=no"),
            (3.2, "voice audible"),
        ])
        XCTAssertEqual(card.mutes, 1)
        XCTAssertEqual(card.pauses, 0)
        XCTAssertEqual(card.replyLatencies.map { ($0 * 10).rounded() / 10 }, [1.2])
    }

    func testEmptyAndFillerTurnsAreNotAnswered() {
        let card = card([
            (1.0, "gate open run=0.200 voice=no"),
            (2.0, "turn end kind=empty words=0"),
            (3.0, "gate open run=0.200 voice=no"),
            (4.0, "turn end kind=normal words=1 by=rule wait=done"),
            (4.0, "turn dropped fillers words=1"),
        ])
        XCTAssertEqual(card.turnsNoWords, 1)
        XCTAssertEqual(card.turnsFillers, 1)
        XCTAssertEqual(card.turnsAnswered, 0)
        XCTAssertEqual(card.phantomTurns, 0)
    }

    func testATakenBackReplyIsACutOffByWhatEndedTheTurn() {
        let card = card([
            (1.0, "gate open run=0.200 voice=no"),
            (2.0, "turn end kind=normal words=3 by=smart wait=done"),
            (2.0, "reply kind=turn"),
            (2.3, "reply taken back why=wentOn"),
            (2.5, "turn end kind=late words=5 by=rule wait=done"),
            (2.5, "reply kind=turn"),
            (3.0, "speculation thrown why=revised"),
            (9.0, "speculation thrown why=ended"),
        ])
        XCTAssertEqual(card.takenBack, ["wentOn": 1])
        XCTAssertEqual(card.speculationsThrown, ["revised": 1])
        XCTAssertEqual(card.cutOffs, ["smart": 1])
        XCTAssertEqual(card.turnsAnswered, 2)
    }

    func testStopsAreCountedByTheGate() {
        let card = card([
            (1.0, "stop gate=open"),
            (2.0, "stop gate=shut"),
            (3.0, "stop gate=shut"),
        ])
        XCTAssertEqual(card.stopsGateOpen, 1)
        XCTAssertEqual(card.stopsGateShut, 2)
    }

    func testDropsAndTheRestAreCounted() {
        let card = card([
            (1.0, "echo dropped words=3"),
            (2.0, "echo turn words=2"),
            (3.0, "level faint peak=-40 highest=-38 user=-20 voice=no words=2 stop=no from=1.000 to=2.000"),
            (3.1, "level faint peak=-40 highest=-38 user=-20 voice=no words=3 stop=no from=1.000 to=2.200"),
            (4.0, "level words peak=-40 user=-20 margin=12 words=2 from=3.000 to=4.000 out"),
            (4.1, "level words peak=-40 user=-20 margin=12 words=3 from=3.000 to=4.200 out"),
            (5.0, "level words peak=-40 user=-20 margin=12 words=2 from=3.000 to=4.000 would-out"),
            (6.0, "smart wait p=0.400 pause=0.6 rule=0.8"),
            (7.0, "callback armed"),
            (8.0, "mute"),
            (8.5, "heard kept why=mute words=3"),
            // A call recorded before the review: the same mute twice.
            (8.6, "heard kept why=mute words=1"),
            (8.6001, "mute"),
            (9.0, "mind error"),
            (10.0, "device change"),
            (11.0, "recogniser nemotron language=en-US"),
            (12.0, "recognition ended why=fell-behind"),
            (13.0, "recognition ended why=other"),
        ])
        XCTAssertEqual(card.echoDrops, 2)
        XCTAssertEqual(card.echoWords, 5)
        XCTAssertEqual(card.faintDrops, 1)
        XCTAssertEqual(card.afarDrops, 1)
        XCTAssertEqual(card.smartWaits, 1)
        XCTAssertEqual(card.callBacksArmed, 1)
        XCTAssertEqual(card.mutes, 3)
        XCTAssertEqual(card.keptTurns, 2)
        XCTAssertEqual(card.mindErrors, 1)
        XCTAssertEqual(card.deviceChanges, 1)
        XCTAssertEqual(card.recogniserStarts, 1)
        XCTAssertEqual(card.recogniserFellBehind, 1)
    }

    func testUpdatesAreToldWithTheLongestWait() {
        let card = card([
            (1.0, "update queued"),
            (2.0, "update queued"),
            (2.0, "update held"),
            (5.5, "reply kind=update"),
        ])
        XCTAssertEqual(card.updatesTold, 2)
        XCTAssertEqual(card.updatesHeld, 1)
        XCTAssertEqual(card.updateLongestWait, 4.5, accuracy: 0.001)
        XCTAssertEqual(card.turnsAnswered, 0)
    }

    func testTheCoresSummaryIsAddedUp() {
        let card = card([(9.0, "core: summary events=120 differs=[phase:2, quiet:1] breaks=[] odd=[late:3]")])
        XCTAssertEqual(card.shadowEvents, 120)
        XCTAssertEqual(card.shadowDiffers, 3)
        XCTAssertEqual(card.shadowBreaks, 0)
        XCTAssertEqual(card.shadowOdd, 3)
    }

    func testEveryWayACallEndsByItselfHasACode() {
        for asked in ["the card's button", "the menu bar", "the Start Voice Call command", "End & Answer",
                      "a press during the call-back's goodbye", "a tool", "its session closing"] {
            XCTAssertNil(VoiceScorecard.endedByItself(asked), asked)
        }
        XCTAssertEqual(VoiceScorecard.endedByItself("the ring running out"), "ringRanOut")
        XCTAssertEqual(VoiceScorecard.endedByItself("a start that failed"), "startFailed")
        XCTAssertEqual(VoiceScorecard.endedByItself("an answer that failed"), "answerFailed")
        XCTAssertEqual(VoiceScorecard.endedByItself("a device change that failed"), "deviceFailed")
        XCTAssertEqual(VoiceScorecard.endedByItself("an error while ringing"), "ringFailed")
        XCTAssertEqual(VoiceScorecard.endedByItself("an error while muted for a reply"), "errorBeforeCallBack")
        XCTAssertEqual(VoiceScorecard.endedByItself("another card opening"), "cardReplaced")
        XCTAssertEqual(VoiceScorecard.endedByItself("the call itself"), "unknown")
    }

    func testTheRecordHasEveryKeyAndNoWords() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let card = card([
            (1.0, "gate open run=0.200 voice=no"),
            (2.0, "turn end kind=normal words=4 by=rule wait=done"),
            (2.0, "reply kind=turn"),
            (3.0, "voice audible"),
        ])
        let line = card.record(.init(started: Date(timeIntervalSince1970: 0), seconds: 61.23456, recogniser: "nemotron",
                                     language: "en-US", endedBy: "the ring running out", callBack: true), calendar: calendar)
        XCTAssertFalse(line.contains("\n"))
        let json = try object(line)
        XCTAssertEqual(json["started"] as? String, "1970-01-01T00:00:00")
        XCTAssertEqual(json["seconds"] as? Double, 61.235)
        XCTAssertEqual(json["endedByItself"] as? String, "ringRanOut")
        XCTAssertEqual(json["callBack"] as? Bool, true)
        XCTAssertEqual(json["turnsAnswered"] as? Int, 1)
        XCTAssertEqual(json["replyLatencyMedian"] as? Double, 1)
        XCTAssertTrue(json["updateLongestWait"] is NSNull)
        // The contract in `docs/voice-call.md`, "The scorecard".
        XCTAssertEqual(Set(json.keys), [
            "started", "seconds", "recogniser", "language", "endedBy", "endedByItself", "callBack",
            "turnsAnswered", "turnsNoWords", "turnsFillers", "phantomTurns", "echoDrops", "echoWords",
            "faintDrops", "afarDrops", "takenBack", "speculationsThrown", "stopsGateOpen", "stopsGateShut",
            "cutOffs", "smartWaits", "updatesTold", "updatesHeld", "updateLongestWait", "callBacksArmed",
            "replyLatencyMedian", "replyLatencyP90", "replyLatencyMost", "catchUpLimits",
            "recogniserFellBehind", "recogniserStarts", "deviceChanges", "mutes", "pauses", "keptTurns",
            "mindErrors",
            "shadowEvents", "shadowDiffers", "shadowBreaks", "shadowOdd",
        ])
    }

    func testTheFileDropsItsOlderHalfAtItsCap() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("scorecards-\(UUID().uuidString).jsonl")
        defer { try? FileManager.default.removeItem(at: url) }
        for index in 0..<10 {
            VoiceScorecard.append("{\"n\":\(index)}", to: url, limit: 60)
        }
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
        XCTAssertLessThan(lines.count, 10)
        XCTAssertEqual(lines.last, "{\"n\":9}")
        XCTAssertLessThan(try Data(contentsOf: url).count, 60)
    }

    func testWordsHeardAreMatchedAgainstWhatTheVoiceSaid() {
        XCTAssertEqual(VoiceScorecard.wordsInVoice(heard: "the build is green", said: ["The build is done.", "Next"]), 3)
        XCTAssertEqual(VoiceScorecard.wordsInVoice(heard: "stop", said: ["The build is done."]), 0)
    }

    func testAReplayIsMeasured() {
        let gate: [(at: Double, open: Bool, run: Double)] = [(1, true, 0.2), (2, false, 0.5), (10, true, 0.2), (11, false, 0.4)]
        let metrics = VoiceReplayScore.measure(
            turns: [.init(at: 2.5, words: 4), .init(at: 6, words: 2), .init(at: 8, words: 0), .init(at: 11.5, words: 3)],
            gate: gate, voiceAudible: { from, _ in from > 2 && from < 7 }, faintDrops: 1,
            verdicts: [(4, "stops"), (4.5, "stops"), (7, "stops (gate open)"), (9, "nod")], speculationsKept: 2)
        XCTAssertEqual(metrics["userTurns"], 2)
        XCTAssertEqual(metrics["phantomVoice"], 1)
        XCTAssertEqual(metrics["phantomQuiet"], 0)
        XCTAssertEqual(metrics["emptyTurns"], 1)
        XCTAssertEqual(metrics["stopsGateShut"], 1)
        XCTAssertEqual(metrics["stopsGateOpen"], 1)
        XCTAssertEqual(metrics["turnEndMedian"]!, 0.95, accuracy: 0.001)
        XCTAssertEqual(metrics["faintDrops"], 1)
    }

    func testTheBaselineJudgesOnlyWhatGotWorseBeyondItsSpread() {
        let runs: [[String: Double]] = [
            ["userTurns": 10, "stopsGateShut": 1, "turnEndMedian": 1.0],
            ["userTurns": 11, "stopsGateShut": 3, "turnEndMedian": 1.1],
            ["userTurns": 10, "stopsGateShut": 2, "turnEndMedian": 1.05],
        ]
        let entry = VoiceReplayScore.entry(recogniser: "speech", runs: runs)
        XCTAssertEqual(entry.median["stopsGateShut"], 2)
        XCTAssertEqual(entry.tolerance["stopsGateShut"], 2)
        XCTAssertEqual(entry.tolerance["userTurns"], 1)
        XCTAssertEqual(entry.tolerance["turnEndMedian"]!, 0.1, accuracy: 0.0001)
        XCTAssertEqual(VoiceReplayScore.worse(["userTurns": 9, "stopsGateShut": 4, "turnEndMedian": 1.15], than: entry), [])
        XCTAssertEqual(VoiceReplayScore.worse(["userTurns": 8, "stopsGateShut": 5, "turnEndMedian": 1.3], than: entry), [
            "userTurns 8.00 (baseline 10.00 ± 1.00)",
            "stopsGateShut 5.00 (baseline 2.00 ± 2.00)",
            "turnEndMedian 1.30 (baseline 1.05 ± 0.10)",
        ])
        // Fewer stops is better, never worse.
        XCTAssertEqual(VoiceReplayScore.worse(["stopsGateShut": 0], than: entry), [])
    }
}
