import XCTest

/// The core run beside the call (`VoiceCallShadow`): the comparison as a
/// pure rule, the log's bookkeeping, the wiring table against
/// `VoiceCall.swift` and `voice-call-states.md`, and the adapter's ordering,
/// timers and odd moments.
@MainActor
final class VoiceCallShadowTests: XCTestCase {
    typealias Core = VoiceCallCore
    typealias Snapshot = VoiceCallCore.Snapshot

    // MARK: - The comparison

    func testTheCoresViewOfItsStates() {
        var core = Core()
        XCTAssertEqual(core.view(callBackArmed: false), Snapshot(phase: .starting))
        _ = core.handle(.connected, at: 0)
        XCTAssertEqual(core.view(callBackArmed: false), Snapshot(phase: .listening))
        _ = core.handle(.words(.init(inHand: 3)), at: 0.1)
        _ = core.handle(.turn(.init(words: 3)), at: 0.2)
        XCTAssertEqual(core.view(callBackArmed: false), Snapshot(phase: .thinking, reply: true))
        _ = core.handle(.mindTool(.callBack, reply: core.reply!.id), at: 0.3)
        XCTAssertEqual(core.view(callBackArmed: true),
                       Snapshot(phase: .thinking, owed: .callBack, reply: true, callBackArmed: true))
        var muted = Core()
        _ = muted.handle(.connected, at: 0)
        _ = muted.handle(.words(.init(inHand: 2)), at: 0.1)
        _ = muted.handle(.press(.mic), at: 0.2)
        XCTAssertEqual(muted.view(callBackArmed: false), Snapshot(phase: .listening, muted: .turnEnding))
        // Held while the kept turn ends; told once it is let go.
        _ = muted.handle(.update(news: true), at: 0.3)
        XCTAssertEqual(muted.view(callBackArmed: false), Snapshot(phase: .listening, muted: .turnEnding, updates: 1))
        _ = muted.handle(.deadline(.keptTurn), at: 5)
        XCTAssertEqual(muted.view(callBackArmed: false), Snapshot(phase: .thinking, muted: .yes, reply: true))
        var paused = Core()
        _ = paused.handle(.connected, at: 0)
        _ = paused.handle(.press(.pause), at: 0.1)
        _ = paused.handle(.update(news: true), at: 0.2)
        XCTAssertEqual(paused.view(callBackArmed: false), Snapshot(phase: .paused, updates: 1))
    }

    /// A kept turn's reply owes nothing now (it used to owe the mute, as a
    /// sleep): the call simply stays muted after it. A call-back the reply
    /// arms is owed as in any reply.
    func testAKeptTurnsReplyOwesNothing() {
        var core = Core()
        _ = core.handle(.connected, at: 0)
        _ = core.handle(.words(.init(inHand: 4)), at: 0.1)
        _ = core.handle(.press(.mic), at: 0.2)
        _ = core.handle(.turn(.init(words: 4)), at: 0.3)
        _ = core.handle(.keptTurnEnded, at: 0.31)
        XCTAssertEqual(core.view(callBackArmed: false), Snapshot(phase: .thinking, muted: .answering, reply: true))
        _ = core.handle(.mindTool(.callBack, reply: core.reply!.id), at: 0.4)
        XCTAssertEqual(core.view(callBackArmed: true).owed, .callBack)
    }

    func testDifferencesAreFieldByField() {
        let same = Snapshot(phase: .speaking, reply: true)
        XCTAssertEqual(Core.differences(core: same, call: same), [])
        let call = Snapshot(phase: .listening, muted: .answering, owed: .pause, reply: false, speculating: true,
                            updates: 7, callBackArmed: true)
        let found = Core.differences(core: same, call: call)
        XCTAssertEqual(found.map(\.field), Core.Field.allCases)
        XCTAssertEqual(found.map(\.kind), [
            "phase core=speaking call=listening",
            "muted core=no call=answering",
            "after-speaking core=none call=pause",
            "reply core=yes call=no",
            "speculation core=no call=yes",
            "updates core=0 call=3+",
            "call-back core=no call=yes",
        ])
    }

    // MARK: - The log's bookkeeping

    func testADifferenceIsToldOnceItHasLasted() {
        var book = VoiceCallShadowBook()
        let phase = Core.Difference(field: .phase, core: "thinking", call: "listening")
        var result = book.compared([phase], at: 10, after: "turn")
        XCTAssertEqual(result.lines, [])
        XCTAssertEqual(result.lookAgainAt, 11)
        result = book.compared([phase], at: 10.5, after: "mind-text")
        XCTAssertEqual(result.lines, [])
        result = book.compared([phase], at: 11, after: "mind-text")
        XCTAssertEqual(result.lines, ["core: differs phase core=thinking call=listening after=turn"])
        XCTAssertNil(result.lookAgainAt)
        // Still the same stretch: not counted again.
        XCTAssertEqual(book.compared([phase], at: 12, after: "x").lines, [])
        // Gone and back: counted again, not told again.
        XCTAssertEqual(book.compared([], at: 13, after: "x").lines, [])
        _ = book.compared([phase], at: 14, after: "x")
        XCTAssertEqual(book.compared([phase], at: 15, after: "x").lines, [])
        XCTAssertEqual(book.differs["phase core=thinking call=listening"], 2)
        // A moment's difference that clears in time is never counted.
        _ = book.compared([Core.Difference(field: .updates, core: "1", call: "0")], at: 20, after: "update")
        _ = book.compared([], at: 20.4, after: "x")
        XCTAssertNil(book.differs["updates core=1 call=0"])
    }

    func testBreaksAndOddMomentsAreToldOnceAndCounted() {
        var book = VoiceCallShadowBook()
        XCTAssertEqual(book.broke(.replyWithoutWatchdog, after: "turn"), "core: breaks replyWithoutWatchdog after=turn")
        XCTAssertNil(book.broke(.replyWithoutWatchdog, after: "turn"))
        XCTAssertEqual(book.met(.staleEnded, after: "update"), "core: odd stale-ended after=update")
        XCTAssertNil(book.met(.staleEnded, after: "update"))
        book.count()
        book.count()
        XCTAssertEqual(book.ended([Core.Difference(field: .phase, core: "muted", call: "ended"),
                                   Core.Difference(field: .updates, core: "1", call: "0")], after: "press-mic"),
                       ["core: differs phase core=muted call=ended after=press-mic"])
        XCTAssertEqual(book.summary, "core: summary events=2 differs=[phase core=muted call=ended:1] "
                       + "breaks=[replyWithoutWatchdog:2] odd=[stale-ended:2]")
        XCTAssertEqual(VoiceCallShadowBook().summary, "core: summary events=0 differs=[none] breaks=[none] odd=[none]")
    }

    // MARK: - The wiring

    /// Every event the core takes comes from a site of the call's, or from
    /// the shadow's own timer (deadlines), and every site feeds one kind
    /// (the mind's error two: gone, or an error).
    func testEveryEventKindHasASite() {
        var fed = Set(Core.Site.allCases.flatMap(\.kinds))
        fed.insert(.deadline)
        XCTAssertEqual(fed, Set(Core.EventKind.allCases))
        for site in Core.Site.allCases where site != .mindError {
            XCTAssertEqual(site.kinds.count, 1, "\(site)")
        }
    }

    func testEveryEventSaysItsKindInItsCode() {
        let events: [Core.Event] = [
            .press(.mic), .press(.pause), .toggle, .answer, .hangUp, .cardReplaced, .ringRanOut, .gate(open: true),
            .gate(open: false), .words(.init(inHand: 1)), .words(.init(inHand: 1, echo: true)), .turn(.init(words: 1)),
            .turn(.init(words: 1, late: true)), .keptTurnEnded, .turnEmpty, .speculate, .mindText(reply: 1),
            .mindToolStarting(reply: 1), .mindTool(.callBack, reply: 1), .mindDone(reply: 1), .mindError(reply: 1),
            .mindGone, .voiceAudible(reply: 1), .voicePlayed(reply: 1), .voiceFinished(reply: 1, nodAnswers: false),
            .breakPoint(reply: 1), .device(.done), .update(news: true), .connected, .startFailed, .deadline(.keptTurn),
            .voiceStopped(talkedOver: true), .announcing(.thinkingInstead),
        ]
        XCTAssertEqual(Set(events.map(\.kind)), Set(Core.EventKind.allCases))
        for event in events {
            XCTAssertTrue(event.code.hasPrefix(event.kind.rawValue), "\(event.code)")
            XCTAssertTrue(event.code.allSatisfy { $0.isLowercase || $0 == "-" }, "\(event.code)")
        }
    }

    private static func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// Each site is fed from exactly one place in `VoiceCall.swift`, or is
    /// the site of one way of ending (`EndedBy`, fed by `end` and `fail`
    /// themselves), so the table is the wiring.
    func testEachSiteIsWiredOnceInVoiceCall() throws {
        let source = try Self.source("Wortel/Voice/VoiceCall.swift")
        XCTAssertEqual(source.components(separatedBy: "if let fed = by.fed { shadow.feed(fed.event, from: fed.site) }").count - 1,
                       2, "end and fail each feed their way of ending")
        for site in Core.Site.allCases {
            let name = String(describing: site)
            let uses = source.components(separatedBy: "from: .\(name))").count - 1
                + source.components(separatedBy: "open(.\(name))").count - 1
                + Core.EndedBy.allCases.filter { $0.fed?.site == site }.count
            XCTAssertEqual(uses, 1, "\(name)")
        }
    }

    /// A missed call's card, handed on to the call that returns it, is told
    /// that call is starting: still saying "ended", its End closed the card
    /// alone and left the microphone on (review of 2026-12-30).
    func testAHandedOnCardIsToldTheCallStarts() throws {
        let source = try Self.source("Wortel/Voice/VoiceCall.swift")
        let handed = try XCTUnwrap(source.range(of: "if card != nil {"))
        let otherwise = try XCTUnwrap(source.range(of: "} else {", range: handed.upperBound..<source.endIndex))
        XCTAssertTrue(source[handed.upperBound..<otherwise.lowerBound].contains("panel.show(state: .starting)"))
    }

    /// Each way of ending that is an event feeds one its site may feed, and
    /// one that ends the call.
    func testEachWayOfEndingFeedsAnEndingEventFromItsSite() {
        for by in Core.EndedBy.allCases {
            guard let fed = by.fed else { continue }
            XCTAssertTrue(fed.site.kinds.contains(fed.event.kind), "\(by)")
            XCTAssertTrue(fed.event.kind.ends, "\(by)")
        }
    }

    /// Every place in the app that ends a call says how, as an `EndedBy`
    /// (the menu bar's End and Decline were once missed: 2026-12-13
    /// review), and every way of ending is used.
    func testEveryCallerOfEndSaysHowItEnded() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Wortel")
        let pattern = try NSRegularExpression(
            pattern: #"(?:\bend\((?:keepingWaiting: [a-z]+, )?|\bfail\([^\n]*?|hangUpKeepingCallBack\()by: ([^)\n]+)\)"#)
        var used: Set<String> = []
        var callers = 0
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)!
        for case let url as URL in files where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                let argument = String(text[Range(match.range(at: 1), in: text)!])
                // Passed on (`hangUpKeepingCallBack`), or the declaration.
                if argument == "by" || argument.hasSuffix(".EndedBy") { continue }
                callers += 1
                XCTAssertTrue(argument.hasPrefix("."), "\(url.lastPathComponent): by: \(argument)")
                used.insert(String(argument.dropFirst()))
            }
        }
        XCTAssertEqual(used, Set(Core.EndedBy.allCases.map { String(describing: $0) }))
        XCTAssertGreaterThanOrEqual(callers, Core.EndedBy.allCases.count + 1)
    }

    /// `voice-call-states.md` lists every site with its function and kinds.
    func testTheStatesDocListsEverySite() throws {
        let doc = try Self.source("docs/voice-call-states.md")
        for site in Core.Site.allCases {
            let kinds = site.kinds.map(\.rawValue).sorted().map { "`\($0)`" }.joined(separator: ", ")
            XCTAssertTrue(doc.contains("| `\(site.rawValue)` | \(kinds) |"), "\(site.rawValue): \(kinds)")
        }
    }

    // MARK: - The adapter

    private var lines: [String] = []
    private var callView = Snapshot(phase: .listening)

    private func shadow(ringing: Bool = false) -> VoiceCallShadow {
        let shadow = VoiceCallShadow(ringing: ringing, callingBack: false)
        shadow.log = { [unowned self] in self.lines.append($0) }
        shadow.callView = { [unowned self] in self.callView }
        return shadow
    }

    private func spin(_ seconds: Double) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// A send to a stopped mind errs inside the turn's handler: the error
    /// is fed after the turn, with the id of the reply the turn began.
    func testAnEventInsideAnotherComesAfterIt() {
        let shadow = shadow()
        shadow.feed(.connected, from: .connect)
        let slot = shadow.open(.turnEnded)
        shadow.feed(.mindError(reply: shadow.mindID), from: .mindError)
        shadow.close(slot, .turn(.init(words: 3)))
        XCTAssertEqual(shadow.core.reply?.kind, .ownLine(.error))
        XCTAssertEqual(lines.filter { $0.contains("breaks") || $0.contains("odd") }, [])
    }

    /// For the quiet, the core's word is done: each event's calls are
    /// handed over as it is handled, in order, and an event driven from a
    /// call's work comes after the one that caused it.
    func testTheCoresCallsAreDoneAsEachEventIsHandled() {
        let shadow = shadow()
        var calls: [Core.Call] = []
        shadow.perform = { calls.append($0) }
        shadow.feed(.connected, from: .connect)
        shadow.drive(.press(.mic), from: .press)
        XCTAssertEqual(calls, [.mute(keepingTurn: false)])
        shadow.drive(.press(.pause), from: .press)
        shadow.drive(.toggle, from: .togglePause)
        shadow.drive(.press(.mic), from: .press)
        XCTAssertEqual(calls, [.mute(keepingTurn: false), .pause(noted: false, holds: false),
                               .resume(how: .click, held: .none), .unmute(forget: true)])
        // Words in hand at a mute: the kept turn ends inside the call's
        // work, and its event comes after the press.
        calls = []
        shadow.drive(.words(.init(inHand: 4)), from: .wordsArrived)
        shadow.perform = { [unowned shadow] call in
            calls.append(call)
            if call == .mute(keepingTurn: true) { shadow.drive(.turn(.init(words: 4)), from: .turnEnded) }
        }
        shadow.drive(.press(.mic), from: .press)
        XCTAssertEqual(calls, [.mute(keepingTurn: true)])
        XCTAssertEqual(shadow.core.mutedTurn, .answering(lateMayJoin: true))
        XCTAssertEqual(lines.filter { $0.contains("odd") || $0.contains("breaks") }, [])
    }

    /// Driven inside another site's handler, an event is handled at once,
    /// out of order, and said once.
    func testAnEventDrivenInsideAHandlerIsOdd() {
        let shadow = shadow()
        shadow.feed(.connected, from: .connect)
        let slot = shadow.open(.wordsArrived)
        shadow.drive(.press(.mic), from: .press)
        XCTAssertTrue(shadow.core.muted)
        shadow.close(slot, .words(.init(inHand: 1)))
        XCTAssertEqual(lines, ["core: odd driven-inside after=press-mic"])
    }

    /// Review of 9256af3c, nit 5: a drive between another event's calls
    /// is out of order (the later calls were decided before it) and said.
    func testADriveBetweenAnEventsCallsIsOdd() {
        let shadow = shadow()
        shadow.feed(.connected, from: .connect)
        shadow.feed(.words(.init(inHand: 3)), from: .wordsArrived)
        shadow.feed(.turn(.init(words: 3)), from: .turnEnded)
        shadow.feed(.mindTool(.callBack, reply: shadow.mindID), from: .mindTool)
        var calls: [Core.Call] = []
        shadow.perform = { [unowned shadow] call in
            calls.append(call)
            if case .callOff = call { shadow.drive(.update(news: false), from: .update) }
        }
        shadow.drive(.voiceStopped(talkedOver: true), from: .voiceStopped)
        XCTAssertEqual(calls, [.callOff(.callBack, talkedOver: true), .disarmCallBack])
        XCTAssertEqual(lines.filter { $0.contains("odd") }, ["core: odd driven-inside after=update"])
    }

    /// Review of 9256af3c, nit 5: a kept turn answered into a mind known
    /// gone begins a reply that fails at once, and the call stays muted;
    /// the call reads that it was answered (`mindRepliesBegun`) to show why.
    func testAKeptTurnAnsweredIntoAGoneMindIsSeen() {
        let shadow = shadow()
        shadow.feed(.connected, from: .connect)
        shadow.feed(.mindGone, from: .mindError)
        shadow.feed(.words(.init(inHand: 3)), from: .wordsArrived)
        shadow.drive(.press(.mic), from: .press)
        XCTAssertEqual(shadow.core.mutedTurn, .ending)
        let begun = shadow.mindRepliesBegun
        shadow.drive(.turn(.init(words: 3)), from: .turnEnded)
        XCTAssertEqual(shadow.mindRepliesBegun, begun + 1)
        XCTAssertTrue(shadow.core.muted)
        XCTAssertNil(shadow.core.mutedTurn)
        let unanswered = shadow.mindRepliesBegun
        shadow.drive(.words(.init(inHand: 0)), from: .wordsArrived)
        XCTAssertEqual(shadow.mindRepliesBegun, unanswered)
    }

    /// Second review of 6c508164: the watchdog, not acting, looks every
    /// 30 s for as long as the core holds a reply the call has finished.
    /// Said once a reply; every look counted in the summary.
    func testTheWatchdogIsSaidOnceAReply() {
        var book = VoiceCallShadowBook()
        XCTAssertNotNil(book.counted(.replyWatchdog, reply: 1, after: "mind-text"))
        XCTAssertNil(book.counted(.replyWatchdog, reply: 1, after: "deadline-reply"))
        XCTAssertNil(book.counted(.replyWatchdog, reply: 1, after: "deadline-reply"))
        XCTAssertNotNil(book.counted(.replyWatchdog, reply: 2, after: "turn"))
        XCTAssertEqual(book.odd["watchdog"], 4)
        XCTAssertTrue(book.summary.contains("watchdog:4"), book.summary)
    }

    func testAnEventFromTheWrongSiteIsOdd() {
        let shadow = shadow()
        shadow.feed(.update(news: true), from: .press)
        XCTAssertEqual(lines, ["core: odd site-mismatch after=update"])
    }

    func testACoreEndedWhileTheCallGoesOnIsStale() {
        let shadow = shadow()
        shadow.feed(.connected, from: .connect)
        shadow.feed(.hangUp, from: .cardClosed)
        shadow.feed(.hangUp, from: .cardClosed)
        XCTAssertEqual(lines, [], "an end told twice is not stale")
        shadow.feed(.update(news: true), from: .update)
        shadow.feed(.update(news: true), from: .update)
        XCTAssertEqual(lines, ["core: odd stale-ended after=update"])
        callView.phase = .ended
        shadow.finish()
        XCTAssertEqual(lines.last, "core: summary events=2 differs=[none] breaks=[none] odd=[stale-ended:2]")
    }

    func testAMindEventWithNoReplyIsOdd() {
        let shadow = shadow()
        shadow.feed(.connected, from: .connect)
        shadow.feed(.mindText(reply: shadow.mindID), from: .mindText)
        XCTAssertEqual(lines, ["core: odd mind-without-reply after=connected"])
    }

    /// The core's own deadline fires from the shadow's timer, and a
    /// difference that lasts is told, with the event it began after.
    func testDeadlinesFireAndALastingDifferenceIsTold() {
        let shadow = shadow()
        shadow.feed(.connected, from: .connect)
        shadow.feed(.words(.init(inHand: 2)), from: .wordsArrived)
        shadow.feed(.press(.mic), from: .press)
        XCTAssertEqual(shadow.core.mutedTurn, .ending)
        // The call, say, never took the turn in hand.
        spin(Core.keptTurnLimit + 0.3)
        XCTAssertNil(shadow.core.mutedTurn)
        XCTAssertTrue(shadow.core.muted)
        XCTAssertTrue(lines.contains("core: differs muted core=turn-ending call=no after=press-mic"), "\(lines)")
        callView.phase = .ended
        shadow.feed(.hangUp, from: .cardClosed)
        shadow.finish()
        XCTAssertTrue(lines.last?.hasPrefix("core: summary events=5 ") == true, "\(lines)")
    }

    /// What feeding costs a handler: the event made, the core's step, its
    /// invariants, the ids read off its effects, and the timer looked at.
    /// Printed; bounded loosely, as Debug builds are slow and machines vary.
    func testFeedingCostsMicroseconds() {
        let shadow = shadow()
        shadow.feed(.connected, from: .connect)
        let count = 20_000
        let began = ProcessInfo.processInfo.systemUptime
        for index in 0..<count {
            let slot = shadow.open(.wordsArrived)
            shadow.close(slot, .words(.init(inHand: index % 5)))
            shadow.feed(.gate(open: index % 2 == 0), from: .talkingChanged)
        }
        let each = (ProcessInfo.processInfo.systemUptime - began) / Double(count * 2) * 1_000_000
        print("voice shadow: \(String(format: "%.1f", each)) µs an event")
        XCTAssertLessThan(each, 100)
    }

    /// The finish inside a handler waits for the handler's event.
    func testTheFinishWaitsForTheHandlerItIsIn() {
        let shadow = shadow()
        shadow.feed(.connected, from: .connect)
        let slot = shadow.open(.press)
        callView.phase = .ended
        shadow.finish()
        XCTAssertEqual(lines, [])
        shadow.close(slot, .press(.mic))
        XCTAssertTrue(lines.last?.hasPrefix("core: summary events=2 ") == true, "\(lines)")
    }

    /// The recording closes after the core's last lines are in it, the
    /// finish put off by a handler or not (2026-12-13 review: the summary
    /// was marked after the recorder had gone).
    func testTheRecordingClosesAfterTheSummary() {
        for inHandler in [false, true] {
            lines = []
            let shadow = shadow()
            var closed: [Int] = []
            shadow.feed(.connected, from: .connect)
            let slot = inHandler ? shadow.open(.press) : nil
            callView.phase = .ended
            shadow.finish { closed.append(self.lines.count) }
            if let slot {
                XCTAssertEqual(closed, [], "not before the handler's events")
                shadow.close(slot, .press(.mic))
            }
            XCTAssertEqual(closed.count, 1, "inHandler=\(inHandler)")
            XCTAssertEqual(closed.first, lines.count, "after every line, inHandler=\(inHandler)")
            XCTAssertTrue(lines.last?.hasPrefix("core: summary ") == true)
        }
    }
}
