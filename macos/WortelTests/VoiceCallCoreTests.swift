import XCTest

/// The voice call's core (`VoiceCallCore`): each event in each state, the
/// past bugs and the suspected ones each pinned by name, and random
/// sequences of events checked against the invariants after every event,
/// then left to settle. A failure here is a call stuck on Thinking, paused
/// for good, or hanging up when nobody asked: heard, not seen.
///
/// The long run: `TEST_RUNNER_VOICE_CORE_SEQUENCES=100000 xcodebuild ...
/// -only-testing:WortelTests/VoiceCallCoreTests/testRandomSequences test`
/// (`docs/voice-call.md`, "The call's core").
final class VoiceCallCoreTests: XCTestCase {

    typealias Core = VoiceCallCore
    typealias Event = VoiceCallCore.Event
    typealias Effect = VoiceCallCore.Effect
    typealias Turn = VoiceCallCore.Turn
    typealias Words = VoiceCallCore.Words

    // MARK: - A call driven by hand

    /// A core with a clock, the last event's effects, and every invariant
    /// broken so far (the state's, the effects', and the call-back armed
    /// only while its goodbye is pending).
    struct Call {
        var core: Core
        var now = 0.0
        var effects: [Effect] = []
        var problems: [Core.Invariant] = []
        var armed = false
        /// What the call does for the last event (`Core.step`), and every
        /// forbidden pair or misattributed effect so far.
        var step = Core.Step()
        var forbidden: [String] = []

        init(ringing: Bool = false, callBackArmed: Bool = false) {
            core = Core(ringing: ringing, callBackArmed: callBackArmed)
        }

        @discardableResult
        mutating func on(_ event: Event, after: Double = 0.01) -> [Effect] {
            now += after
            let before = core
            effects = core.handle(event, at: now)
            problems += core.violations() + Core.violations(before: before, event: event, effects: effects)
            for case .callback(let on) in effects { armed = on }
            if armed, !ended, !core.callBackOwed { problems.append(.callBackArmedWithoutGoodbye) }
            step = Core.step(before: before, event: event, effects: effects, after: core)
            if let wrong = VoiceCallCoreTests.forbidden(before: before, event: event, effects: effects, after: core)
                ?? VoiceCallCoreTests.misattributed(step, effects) {
                forbidden.append(wrong)
            }
            return effects
        }

        /// The deadline's time comes.
        mutating func fire(_ deadline: Core.Deadline) {
            guard let at = core.deadlines[deadline] else { return XCTFail("\(deadline) is not armed") }
            now = max(now, at)
            on(.deadline(deadline), after: 0)
        }

        /// The gate opens on `words`, and closes.
        mutating func hear(_ words: Int) {
            on(.gate(open: true))
            on(.words(Words(inHand: words)))
            on(.gate(open: false))
        }

        /// A copy, `change`d.
        func with(_ change: (inout Call) -> Void) -> Call {
            var copy = self
            change(&copy)
            return copy
        }

        var id: Int { core.reply?.id ?? -1 }
        var phase: Core.Phase { core.phase }
        var ended: Bool { if case .ended = core.phase { true } else { false } }
        func did(_ effect: Effect) -> Bool { effects.contains(effect) }
        var sent: Effect.Message? {
            for case .send(let message, _) in effects { return message }
            return nil
        }
        var announced: Core.OwnLine? {
            for case .voice(.announce(let line, _)) in effects { return line }
            return nil
        }
    }

    static func listening() -> Call {
        var call = Call()
        call.on(.connected)
        return call
    }

    static func thinking() -> Call {
        var call = listening()
        call.hear(3)
        call.on(.turn(Turn(words: 3)))
        return call
    }

    static func speaking() -> Call {
        var call = thinking()
        call.on(.mindText(reply: call.id))
        call.on(.voiceAudible(reply: call.id))
        return call
    }

    /// Paused with nothing held: the call was listening.
    static func paused() -> Call {
        var call = listening()
        call.on(.press(.pause))
        return call
    }

    /// Paused over a reply of the mind's being spoken: held, from the
    /// start of the sentence it was cut in.
    static func pausedHolding() -> Call {
        var call = speaking()
        call.on(.press(.pause))
        return call
    }

    /// Muted with nothing in hand: the microphone alone.
    static func muted() -> Call {
        var call = listening()
        call.on(.press(.mic))
        return call
    }

    /// Muted with words in hand: the turn is ending.
    static func awaitingTurn() -> Call {
        var call = listening()
        call.on(.gate(open: true))
        call.on(.words(Words(inHand: 5)))
        call.on(.press(.mic))
        return call
    }

    /// The kept turn was sent: its reply is being thought of.
    static func mutedReply() -> Call {
        var call = awaitingTurn()
        call.on(.turn(Turn(words: 5)))
        return call
    }

    static func mutedReplySpeaking() -> Call {
        var call = mutedReply()
        call.on(.mindText(reply: call.id))
        call.on(.voiceAudible(reply: call.id))
        return call
    }

    /// A call-back's goodbye being spoken.
    static func goodbye() -> Call {
        var call = speaking()
        call.on(.mindTool(.callBack, reply: call.id))
        return call
    }

    static func ended() -> Call {
        var call = listening()
        call.on(.hangUp)
        return call
    }

    /// The reply in progress is spoken to its end.
    static func finish(_ call: inout Call, nodAnswers: Bool = false) {
        let id = call.id
        call.on(.mindDone(reply: id))
        call.on(.voiceFinished(reply: id, nodAnswers: nodAnswers))
    }

    // MARK: - What the call does on the core's word

    /// Who does an effect, now that the core decides the quiet: the call on
    /// the core's word (`Core.Call`), the call by its own judgement (the
    /// core shadows it), or the call on the core's word only as part of a
    /// quiet step (a mute, a pause, a resume). Exhaustive: a new kind of
    /// effect doesn't compile until it is placed.
    enum Performer { case core, call, quietStep }

    static func performer(_ effect: Effect) -> Performer {
        switch effect {
        case .send, .count: return .call
        case .callback: return .core
        case .end(let how):
            switch how {
            case .callBack: return .core
            case .hungUp, .tool, .failed, .missed, .replaced: return .call
            }
        case .ears(let order):
            switch order {
            case .endTurnNow, .forget: return .core
            case .discard, .cut, .carryOn: return .call
            }
        case .mind(let order):
            switch order {
            case .interrupt, .withdraw, .turnDropped: return .quietStep
            case .dropReply, .cancel, .brokeIn: return .call
            }
        case .voice(let order):
            switch order {
            case .suspend, .unsuspend, .chime: return .core
            case .stop, .discard, .release, .resume: return .quietStep
            case .beginReply, .finishReply, .announce, .hold, .duck, .stopQuietly, .cut, .carryOn,
                 .considerBreakingIn: return .call
            }
        }
    }

    /// An effect the step gives to the wrong doer: done twice (by a call and
    /// by the call's own code), or by nobody.
    static func misattributed(_ step: Core.Step, _ effects: [Effect]) -> String? {
        var shadowed = step.shadowed
        let muting = step.calls.contains { if case .mute = $0 { true } else { false } }
        let pausing = step.calls.contains { if case .pause = $0 { true } else { false } }
        let resuming = step.calls.contains { if case .resume = $0 { true } else { false } }
        for effect in effects {
            let covered: Bool = switch performer(effect) {
            case .core: true
            case .call: false
            case .quietStep:
                switch effect {
                // A speculation thrown away, the turn in hand dropped.
                case .mind(.withdraw), .mind(.turnDropped), .voice(.discard): muting || pausing
                // A sound's hold or duck let go: nobody's, muted.
                case .voice(.release), .voice(.resume): muting
                // A line of the call's own stopped by a pause; a held reply
                // dropped by the wake phrase with more words.
                case .voice(.stop): pausing || resuming
                case .mind(.interrupt): resuming
                default: false
                }
            }
            if let index = shadowed.firstIndex(of: effect) {
                if covered { return "\(Sim.describe(effect)) done by a call and by the call's own code" }
                shadowed.remove(at: index)
            } else if !covered {
                return "\(Sim.describe(effect)) done by nobody"
            }
        }
        return shadowed.isEmpty ? nil : "a shadowed effect the core never made"
    }

    /// Whether `turn` is the call's to act on, said here apart from the
    /// core's own rule (`Core.hears`): muted, only the turn kept at the
    /// press; paused, only one with the wake phrase.
    static func heard(_ before: Core, _ turn: Turn) -> Bool {
        if let kept = before.keptTurn(late: turn.late) { return kept }
        if before.muted { return false }
        if before.paused { return turn.wakes || before.wokeThisTurn }
        return true
    }

    /// The pairs that must never happen, whatever the event: the voice told
    /// to play while paused; a mute that stops the voice or hangs up; the
    /// listener told to forget while the turn kept at a mute is still
    /// ending (its last words); a call-back disarmed by anything but its
    /// named events (talked over or taken back, another tool of the
    /// mind's, the reply's watchdog).
    static func forbidden(before: Core, event: Event, effects: [Effect], after: Core) -> String? {
        if after.paused {
            let plays = effects.contains { effect in
                switch effect {
                case .voice(.beginReply), .voice(.announce), .voice(.release), .voice(.resume), .voice(.unsuspend),
                     .voice(.chime): true
                default: false
                }
            }
            if plays { return "the voice told to play while paused" }
        }
        if case .press(.mic, _) = event {
            // The mute is the microphone's (2026-12-13): the reply playing
            // plays on. (News told at once, muted, may begin a reply of its
            // own, which a mind known gone replaces with its line.)
            let began = effects.contains { effect in
                switch effect {
                case .send, .voice(.beginReply), .voice(.announce): true
                default: false
                }
            }
            if !began, effects.contains(.voice(.stop)) || effects.contains(.mind(.interrupt)) {
                return "a mute stopped the voice"
            }
            if let playing = before.reply, !playing.speculative, !before.paused, !began, after.reply?.id != playing.id {
                return "a mute dropped the reply"
            }
            if effects.contains(where: { if case .end = $0 { true } else { false } }) { return "a mute hung up" }
        }
        if !before.muted, before.paused, effects.contains(where: { if case .send(.turn, _) = $0 { true } else { false } }) {
            return "a turn sent while paused"
        }
        if before.mutedTurn == .ending, !after.muted, after.mutedTurn == nil, effects.contains(.ears(.forget)) {
            return "forgot while the kept turn was ending"
        }
        if effects.contains(.callback(armed: false)), before.callBackTalkedOver == nil {
            switch event {
            case .voiceStopped, .mindTool: break
            // A turn that takes the turn from the goodbye as it ends, or
            // says not to call back.
            case .turn(let turn) where !turn.echo && heard(before, turn)
                && (turn.refusesCallBack || takesOverGoodbye(before, turn)): break
            default: return "the call-back disarmed by \(Sim.describe(event))"
            }
        }
        // Talked over, it is called off only by a turn that is not a
        // goodbye, or its words dropped with no turn.
        if case .turn(let turn) = event, turn.goodbye, !turn.refusesCallBack, !turn.echo, heard(before, turn),
           before.callBackTalkedOver != nil || takesOverGoodbye(before, turn),
           after.phase != .ended(.callBack) {
            return "a goodbye over the call-back's goodbye did not hang up keeping it"
        }
        // "Don't call me back" (a turn of the call's): nothing owed,
        // nothing to put back.
        let endedAfter: Bool = if case .ended = after.phase { true } else { false }
        if case .turn(let turn) = event, turn.refusesCallBack, !turn.echo, !endedAfter, heard(before, turn),
           after.callBackOwed || after.callBackNet != nil {
            return "a turn that refuses the call-back left it owed or netted"
        }
        // Muted, a turn said to the room is nobody's: nothing of the
        // call-back follows from it.
        if case .turn(let turn) = event, !heard(before, turn), before.muted,
           effects.contains(where: { if case .callback = $0 { true } else if case .end = $0 { true } else { false } }) {
            return "a turn said muted touched the call-back"
        }
        return nil
    }

    /// Whether `turn` ends over a call-back's goodbye still playing, no
    /// words of it taken before, and takes the turn from it (nil: any
    /// such turn could). Said here apart from the core's own rule.
    static func takesOverGoodbye(_ before: Core, _ turn: Turn?) -> Bool {
        guard before.callBackTalkedOver == nil, before.afterSpeaking?.action == .callBack,
              before.mutedTurn == nil, !before.muted, let reply = before.reply, reply.kind == .mind, !reply.speculative
        else { return false }
        guard let turn else { return true }
        return before.keptTurn(late: turn.late) == nil && !turn.echo && turn.words > 0 && turn.takesTurn && turn.overReply != false
    }

    /// One step for each thing the core now decides, with what the call
    /// does on its word and what it still does itself.
    func testEachQuietStepIsOneCall() {
        typealias C = Core.Call
        func check(_ name: String, _ call: Call, _ event: Event, _ calls: [C], shadowed: [Effect]? = nil,
                   line: UInt = #line) {
            var call = call
            call.on(event)
            XCTAssertEqual(call.step.calls, calls, name, line: line)
            if let shadowed { XCTAssertEqual(call.step.shadowed, shadowed, name, line: line) }
            XCTAssertEqual(call.forbidden, [], name, line: line)
        }
        check("mute", Self.listening(), .press(.mic), [.mute(keepingTurn: false)], shadowed: [])
        check("mute over the reply", Self.speaking(), .press(.mic), [.mute(keepingTurn: false)], shadowed: [])
        check("pause", Self.listening(), .press(.pause), [.pause(noted: false, holds: false)], shadowed: [])
        check("pause over the reply", Self.speaking(), .press(.pause), [.pause(noted: false, holds: true)],
              shadowed: [])
        check("pause while thinking", Self.thinking(), .toggle, [.pause(noted: false, holds: true)], shadowed: [])
        check("pause while muted", Self.muted(), .press(.pause), [.pause(noted: false, holds: false)], shadowed: [])
        check("unmuted by a click", Self.muted(), .press(.mic), [.unmute(forget: true)], shadowed: [])
        check("resumed by a click, nothing held", Self.paused(), .toggle, [.resume(how: .click, held: .none)],
              shadowed: [])
        check("resumed by a click, the reply held", Self.pausedHolding(), .press(.pause),
              [.resume(how: .click, held: .plays)], shadowed: [])
        var phrase = Self.pausedHolding()
        phrase.on(.gate(open: true))
        phrase.on(.words(Words(inHand: 2, wakes: true)))
        XCTAssertEqual(phrase.step.calls, [], "the phrase in a final waits for the turn's end")
        check("resumed by the phrase alone", phrase, .turn(Turn(words: 2, wakes: true, restAfterWake: false)),
              [.resume(how: .voice, held: .plays)], shadowed: [])
        check("resumed by the phrase and more", phrase, .turn(Turn(words: 4, wakes: true)),
              [.resume(how: .voice, held: .dropped)], shadowed: [.voice(.beginReply(2)), .send(.wakeTurn, reply: 2)])
        check("an update held while paused", Self.paused(), .update(news: true), [], shadowed: [])
        check("an update told while muted", Self.muted(), .update(news: true), [],
              shadowed: [.voice(.beginReply(1)), .send(.update, reply: 1)])
        check("muted with words in hand", Self.listening().with { $0.hear(4) }, .press(.mic), [.mute(keepingTurn: true)],
              shadowed: [])
        check("unmuted while the kept turn ends", Self.awaitingTurn(), .press(.mic), [.unmute(forget: false)],
              shadowed: [])
        check("the kept turn ends after the unmute", Self.awaitingTurn().with { $0.on(.press(.mic)) }, .keptTurnEnded,
              [.hearAgain], shadowed: [])
        check("unmuted during the kept turn's reply", Self.mutedReplySpeaking(), .press(.mic), [.unmute(forget: true)],
              shadowed: [])
        check("the kept turn not answered", Self.awaitingTurn(), .turn(Turn(words: 0)), [],
              shadowed: [.mind(.turnDropped)])
        var lost = Self.awaitingTurn()
        lost.fire(.keptTurn)
        XCTAssertEqual(lost.step.calls, [])
        XCTAssertEqual(lost.step.shadowed, [.count(.keptTurnLost)])
        let thinking = Self.thinking()
        check("the call-back asked for", thinking, .mindTool(.callBack, reply: thinking.id), [.armCallBack, .owe(.callBack)],
              shadowed: [])
        check("the pause asked for", thinking, .mindTool(.pause, reply: thinking.id), [.owe(.pause)], shadowed: [])
        let goodbye = Self.goodbye()
        // The core's own barge-in calls nothing off: the voice is the call's.
        let talked = goodbye.with { $0.on(.gate(open: true)) }
        check("the goodbye talked over, as the core judges", talked, .words(Words(inHand: 3, takesTurn: true)), [],
              shadowed: [.voice(.stop), .mind(.interrupt)])
        // Talked over with words in hand: the turn decides, as it ends.
        let stopped = talked.with {
            $0.on(.words(Words(inHand: 3, takesTurn: true)))
            $0.on(.voiceStopped(talkedOver: true))
            $0.on(.gate(open: false))
        }
        XCTAssertNotNil(stopped.core.callBackTalkedOver)
        check("the goodbye talked over by a request", stopped, .turn(Turn(words: 3)),
              [.callOff(.callBack, talkedOver: true), .disarmCallBack])
        check("the goodbye talked over by a goodbye", stopped, .turn(Turn(words: 2, goodbye: true)),
              [.hangUpForCallBack(by: .goodbyeOverGoodbye)], shadowed: [.mind(.turnDropped)])
        check("a pause during the goodbye", goodbye, .press(.pause), [.hangUpForCallBack(by: .pressForCallBack)],
              shadowed: [.voice(.stop)])
        check("a mute during the goodbye", goodbye, .press(.mic), [.mute(keepingTurn: false)], shadowed: [])
        check("the goodbye spoken", goodbye.with { $0.on(.mindDone(reply: $0.id)) },
              .voiceFinished(reply: goodbye.id, nodAnswers: false), [.hangUpForCallBack(by: .tool)], shadowed: [])
        var rest = Self.speaking()
        rest.on(.mindTool(.pause, reply: rest.id))
        rest.on(.mindDone(reply: rest.id))
        check("the pause asked for, carried out", rest, .voiceFinished(reply: rest.id, nodAnswers: false),
              [.pause(noted: true, holds: false)], shadowed: [])
        check("the pause asked for, pressed first", rest, .press(.pause),
              [.callOff(.pause, talkedOver: false), .pause(noted: false, holds: true)], shadowed: [])
        check("the kept turn's reply fails, said muted", Self.mutedReplySpeaking(),
              .mindError(reply: Self.mutedReplySpeaking().id), [],
              shadowed: [.voice(.stop), .voice(.announce(.error, reply: 2))])
        check("a turn while listening is the call's own", Self.listening(), .turn(Turn(words: 3)), [],
              shadowed: [.voice(.beginReply(1)), .send(.turn(mutedNote: false, trailedOff: false), reply: 1)])
    }

    /// Every kind of effect has its doer, in some step the core makes.
    func testEveryKindOfEffectIsPlaced() {
        var seen: Set<String> = []
        for seed in UInt64(1)...3000 {
            let run = Sim.run(Sim.script(seed: seed), kinds: true)
            XCTAssertNil(run.failure, "seed \(seed)")
            seen.formUnion(run.effectKinds)
        }
        for kind in ["send", "count", "callback", "end(callBack)", "end", "ears(endTurnNow)", "ears(forget)",
                     "ears(discard)", "ears(cut)", "ears(carryOn)", "mind(interrupt)", "mind(withdraw)",
                     "mind(turnDropped)", "mind(dropReply)", "mind(cancel)", "voice(stop)", "voice(discard)",
                     "voice(announce)", "voice(beginReply)", "voice(finishReply)", "voice(hold)", "voice(release)",
                     "voice(duck)", "voice(resume)", "voice(cut)", "voice(carryOn)", "voice(suspend)",
                     "voice(unsuspend)", "voice(chime)"] {
            XCTAssertTrue(seen.contains(kind), kind)
        }
    }

    func testFixturesAreInTheirStates() {
        XCTAssertEqual(Call(ringing: true).phase, .ringing)
        XCTAssertEqual(Call().phase, .starting)
        XCTAssertEqual(Self.listening().phase, .listening)
        XCTAssertEqual(Self.thinking().phase, .thinking)
        XCTAssertEqual(Self.speaking().phase, .speaking)
        XCTAssertEqual(Self.paused().phase, .paused)
        XCTAssertNil(Self.paused().core.reply)
        XCTAssertEqual(Self.pausedHolding().phase, .paused)
        XCTAssertNotNil(Self.pausedHolding().core.reply)
        XCTAssertEqual(Self.muted().phase, .listening)
        XCTAssertTrue(Self.muted().core.muted)
        XCTAssertEqual(Self.awaitingTurn().core.mutedTurn, .ending)
        XCTAssertEqual(Self.mutedReply().core.mutedTurn, .answering(lateMayJoin: true))
        XCTAssertEqual(Self.mutedReplySpeaking().phase, .speaking)
        XCTAssertEqual(Self.goodbye().core.afterSpeaking?.action, .callBack)
        XCTAssertEqual(Self.ended().phase, .ended(.hungUp))
        for call in [Self.listening(), Self.thinking(), Self.speaking(), Self.paused(), Self.pausedHolding(),
                     Self.muted(), Self.awaitingTurn(), Self.mutedReply(), Self.mutedReplySpeaking(), Self.goodbye(),
                     Self.ended()] {
            XCTAssertEqual(call.problems, [])
            XCTAssertEqual(call.forbidden, [])
        }
    }

    // MARK: - Each event in each state

    /// `cell` runs `event` on a copy of `call` and checks the phase after it
    /// and that no invariant broke; `check` looks at the rest.
    private func cell(_ name: String, _ call: Call, _ event: Event, phase: Core.Phase? = nil,
                      line: UInt = #line, _ check: (Call) -> Void = { _ in }) {
        var call = call
        call.on(event)
        if let phase { XCTAssertEqual(call.phase, phase, name, line: line) }
        XCTAssertEqual(call.problems, [], name, line: line)
        check(call)
    }

    func testRinging() {
        let ringing = Call(ringing: true)
        cell("answer", ringing, .answer, phase: .starting)
        cell("decline", ringing, .hangUp, phase: .ended(.hungUp))
        cell("the ring runs out", ringing, .ringRanOut, phase: .ended(.missed))
        cell("the mind stops", ringing, .mindGone, phase: .ended(.missed))
        cell("it can't start", ringing, .startFailed, phase: .ended(.missed))
        for event: Event in [.press(.mic), .press(.pause), .toggle, .update(news: true), .connected, .gate(open: true),
                             .turn(Turn(words: 2)), .device(.began), .speculate] {
            cell("\(event) is nothing", ringing, event, phase: .ringing) { XCTAssertEqual($0.effects, []) }
        }
    }

    func testStarting() {
        let starting = Call()
        cell("connected", starting, .connected, phase: .listening)
        cell("it can't start", starting, .startFailed, phase: .ended(.failed))
        cell("hung up", starting, .hangUp, phase: .ended(.hungUp))
        cell("a press is nothing", starting, .press(.mic), phase: .starting) { XCTAssertEqual($0.effects, []) }
        cell("an update waits", starting, .update(news: true), phase: .starting) { XCTAssertEqual($0.core.pendingUpdates, 1) }
        var dead = starting
        dead.on(.mindGone)
        cell("the mind stopped while it prepared", dead, .connected, phase: .ended(.failed))
    }

    /// 2026-12-15: a line of the call's own said unprompted (which agent
    /// it thinks with, the session's own couldn't be used), told as it is
    /// said, after the ready tone. Said as any line of the call's own: an
    /// update waits behind it, words over it stop it and are answered,
    /// `connected` alone says nothing, and with a reply already in hand
    /// (the call moved on) it is nothing.
    func testAnnouncingSaysItsLineFirst() {
        var call = Call()
        call.on(.connected)
        call.on(.announcing(.thinkingInstead))
        XCTAssertEqual(call.phase, .listening)
        XCTAssertEqual(call.announced, .thinkingInstead)
        XCTAssertEqual(call.core.reply?.kind, .ownLine(.thinkingInstead))
        let line = call.id
        call.on(.update(news: true))
        XCTAssertNil(call.sent, "an update waits for the line")
        call.on(.voiceAudible(reply: line))
        XCTAssertEqual(call.phase, .speaking)
        call.on(.voiceFinished(reply: line, nodAnswers: false))
        XCTAssertEqual(call.sent, .update, "then the update is told")
        XCTAssertEqual(call.problems, [])
        XCTAssertEqual(call.forbidden, [])

        // An update waiting for the call is told at connect, first: the
        // line then finds a reply in hand and is nothing, as the call
        // leaves it out.
        var told = Call()
        told.on(.update(news: true))
        told.on(.connected)
        XCTAssertEqual(told.sent, .update)
        told.on(.announcing(.thinkingInstead))
        XCTAssertNil(told.announced)

        var plain = Call()
        plain.on(.connected)
        XCTAssertNil(plain.announced)
        XCTAssertNil(plain.core.reply)

        // Not live yet, or a turn already answered: nothing.
        var starting = Call()
        starting.on(.announcing(.thinkingInstead))
        XCTAssertNil(starting.announced)
        XCTAssertEqual(starting.phase, .starting)
        var busy = Self.thinking()
        let turn = busy.id
        busy.on(.announcing(.thinkingInstead))
        XCTAssertNil(busy.announced)
        XCTAssertEqual(busy.id, turn)

        // Talked over: the words take the turn, as over any line of its own.
        var over = Call()
        over.on(.connected)
        over.on(.announcing(.thinkingInstead))
        over.on(.voiceAudible(reply: over.id))
        over.hear(3)
        over.on(.turn(Turn(words: 3)))
        XCTAssertEqual(over.sent, .turn(mutedNote: false, trailedOff: false))
        XCTAssertEqual(over.core.reply?.kind, .mind)
        XCTAssertEqual(over.problems, [])
    }

    func testListening() {
        let listening = Self.listening()
        var inHand = listening
        inHand.hear(3)
        cell("a turn is sent", inHand, .turn(Turn(words: 3)), phase: .thinking) {
            XCTAssertEqual($0.sent, .turn(mutedNote: false, trailedOff: false))
            XCTAssertTrue($0.did(.voice(.beginReply($0.id))))
        }
        cell("a trailed-off turn says so", inHand, .turn(Turn(words: 3, trailedOff: true)), phase: .thinking) {
            XCTAssertEqual($0.sent, .turn(mutedNote: false, trailedOff: true))
        }
        cell("an echo turn is dropped", inHand, .turn(Turn(words: 3, echo: true)), phase: .listening) {
            XCTAssertNil($0.sent)
            XCTAssertTrue($0.did(.mind(.turnDropped)))
        }
        cell("fillers alone are dropped", inHand, .turn(Turn(words: 1, fillersOnly: true)), phase: .listening) {
            XCTAssertNil($0.sent)
        }
        cell("no words are dropped", inHand, .turn(Turn(words: 0)), phase: .listening) { XCTAssertNil($0.sent) }
        cell("echo words are discarded", listening, .words(Words(inHand: 2, echo: true)), phase: .listening) {
            XCTAssertTrue($0.did(.ears(.discard)))
            XCTAssertNil($0.core.heard)
        }
        cell("a sound is nothing", listening, .gate(open: true), phase: .listening) { XCTAssertEqual($0.effects, []) }
        cell("mic with nothing in hand mutes", listening, .press(.mic), phase: .listening) {
            XCTAssertTrue($0.core.muted)
            XCTAssertTrue($0.did(.ears(.forget)))
        }
        cell("mic with words in hand ends the turn", inHand, .press(.mic), phase: .listening) {
            XCTAssertTrue($0.core.muted)
            XCTAssertEqual($0.core.mutedTurn, .ending)
            XCTAssertTrue($0.did(.ears(.endTurnNow)))
            XCTAssertNotNil($0.core.deadlines.keptTurn)
        }
        cell("pause with words in hand drops them", inHand, .press(.pause), phase: .paused) {
            XCTAssertTrue($0.did(.ears(.forget)))
            XCTAssertNil($0.core.heard)
        }
        cell("pause pauses", listening, .press(.pause), phase: .paused) { XCTAssertFalse($0.core.muted) }
        cell("the toggle pauses", listening, .toggle, phase: .paused)
        cell("an update is told", listening, .update(news: true), phase: .thinking) { XCTAssertEqual($0.sent, .update) }
        cell("a speculation is held and sent", inHand, .speculate, phase: .listening) {
            XCTAssertEqual($0.core.reply?.speculative, true)
            XCTAssertTrue($0.did(.voice(.hold)))
            XCTAssertNotNil($0.sent)
        }
        cell("no speculation on nothing", listening, .speculate, phase: .listening) { XCTAssertNil($0.core.reply) }
        cell("the mind stopping is said", listening, .mindGone, phase: .listening) {
            XCTAssertEqual($0.announced, .stopped)
        }
        cell("a device change cuts", listening, .device(.began), phase: .listening) {
            XCTAssertTrue($0.did(.voice(.cut)))
            XCTAssertTrue($0.did(.ears(.cut)))
        }
        cell("the microphone back", listening, .device(.microphoneBack), phase: .listening) {
            XCTAssertTrue($0.did(.ears(.carryOn)))
        }
        cell("the device done", listening, .device(.done), phase: .listening) {
            XCTAssertTrue($0.did(.voice(.carryOn)))
        }
        cell("the device failed", listening, .device(.failed), phase: .ended(.failed))
        cell("hung up", listening, .hangUp, phase: .ended(.hungUp))
        cell("card replaced", listening, .cardReplaced, phase: .ended(.replaced))
        cell("a stale result is nothing", listening, .mindDone(reply: 99), phase: .listening) {
            XCTAssertEqual($0.effects, [])
        }
    }

    func testThinking() {
        let thinking = Self.thinking()
        let id = thinking.id
        cell("a sound holds the reply", thinking, .gate(open: true), phase: .thinking) {
            XCTAssertTrue($0.did(.voice(.hold)))
            XCTAssertNotNil($0.core.deadlines.confirm)
        }
        var held = thinking
        held.on(.gate(open: true))
        cell("words take a held reply back", held, .words(Words(inHand: 1)), phase: .listening) {
            XCTAssertTrue($0.did(.mind(.dropReply)))
            XCTAssertTrue($0.core.cutInThisTurn)
        }
        cell("a turn takes it back and goes", thinking, .turn(Turn(words: 2)), phase: .thinking) {
            XCTAssertTrue($0.did(.mind(.dropReply)))
            XCTAssertNotNil($0.sent)
            XCTAssertNotEqual($0.id, id)
        }
        cell("text re-arms the watchdog", thinking, .mindText(reply: id), phase: .thinking) {
            XCTAssertEqual($0.core.deadlines.reply, $0.now + Core.replyLimit)
        }
        cell("a tool starting re-arms it", thinking, .mindToolStarting(reply: id), phase: .thinking) {
            XCTAssertEqual($0.core.deadlines.reply, $0.now + Core.replyLimit)
        }
        cell("first audio speaks", thinking, .voiceAudible(reply: id), phase: .speaking)
        cell("the mind done finishes the voice", thinking, .mindDone(reply: id), phase: .thinking) {
            XCTAssertTrue($0.did(.voice(.finishReply(id))))
        }
        var done = thinking
        done.on(.mindDone(reply: id))
        cell("a reply with nothing said ends", done, .voiceFinished(reply: id, nodAnswers: false), phase: .listening)
        cell("an error is said", thinking, .mindError(reply: id), phase: .listening) {
            XCTAssertEqual($0.announced, .error)
            XCTAssertTrue($0.did(.voice(.stop)))
        }
        cell("the mind stopping is said", thinking, .mindGone, phase: .listening) {
            XCTAssertEqual($0.announced, .stopped)
        }
        cell("mic mutes, the reply goes on", thinking, .press(.mic), phase: .thinking) {
            XCTAssertTrue($0.core.muted)
            XCTAssertFalse($0.did(.mind(.interrupt)))
            XCTAssertFalse($0.did(.voice(.stop)))
            XCTAssertEqual($0.core.reply?.id, id)
        }
        cell("pause holds the reply, the mind writing on", thinking, .press(.pause), phase: .paused) {
            XCTAssertTrue($0.did(.voice(.suspend)))
            XCTAssertFalse($0.did(.mind(.interrupt)))
            XCTAssertFalse($0.did(.mind(.cancel)))
            XCTAssertEqual($0.core.reply?.id, id)
            XCTAssertNil($0.core.deadlines.reply)
        }
        cell("an update waits for the reply", thinking, .update(news: true), phase: .thinking) {
            XCTAssertEqual($0.core.pendingUpdates, 1)
            XCTAssertNil($0.sent)
        }
        cell("a device done doesn't duck", thinking, .device(.done), phase: .thinking) {
            XCTAssertFalse($0.did(.voice(.duck)))
        }
        cell("the pause tool waits for the end", thinking, .mindTool(.pause, reply: id), phase: .thinking) {
            XCTAssertEqual($0.core.afterSpeaking, .init(action: .pause, reply: id))
        }
        cell("call-back tool arms", thinking, .mindTool(.callBack, reply: id), phase: .thinking) {
            XCTAssertTrue($0.did(.callback(armed: true)))
        }
        cell("end_call hangs up at once", thinking, .mindTool(.endCall, reply: id), phase: .ended(.tool))
        cell("stay_quiet changes nothing", thinking, .mindTool(.stayQuiet, reply: id), phase: .thinking)
        cell("a stale tool is refused", thinking, .mindTool(.endCall, reply: id - 1), phase: .thinking)
        var late = thinking
        late.now += Core.replyLimit
        cell("the call's watchdog only counts", late, .deadline(.reply), phase: .thinking) {
            XCTAssertEqual($0.effects, [.count(.replyWatchdog)])
            XCTAssertEqual($0.core.deadlines[.reply] ?? 0, $0.now + Core.replyLimit, accuracy: 0.001)
        }
        late.core.watchdogActs = true
        cell("the watchdog, acting, gives up", late, .deadline(.reply), phase: .listening) {
            XCTAssertEqual($0.announced, .tooSlow)
            XCTAssertTrue($0.did(.mind(.cancel)))
            XCTAssertTrue($0.did(.count(.replyWatchdog)))
        }
    }

    /// Over a voice that gave way, a guess only keeps it down; a final
    /// stops it, and one that withdraws the words, or echo, lets it play on
    /// (2026-12-13: the cut-offs at 23:44:43 and 23:45:05, on the Mac's
    /// speakers).
    func testAGuessOverAVoiceThatGaveWayWaitsForItsFinal() {
        var ducked = Self.speaking()
        ducked.on(.gate(open: true))
        XCTAssertTrue(ducked.did(.voice(.duck)))
        var guessed = ducked
        guessed.on(.words(Words(inHand: 1, takesTurn: true, final: false)))
        XCTAssertEqual(guessed.phase, .speaking, "a one-word guess doesn't stop it")
        XCTAssertFalse(guessed.did(.mind(.interrupt)))
        XCTAssertNotNil(guessed.core.reply?.guessSince)
        guessed.on(.gate(open: false))

        // 23:44:43: the final withdraws the word.
        var withdrawn = guessed
        withdrawn.on(.words(Words(inHand: 0)), after: 1.5)
        XCTAssertNil(withdrawn.core.reply?.guessSince)
        withdrawn.fire(.confirm)
        XCTAssertEqual(withdrawn.phase, .speaking)
        XCTAssertTrue(withdrawn.did(.voice(.resume)), "plays on from where it gave way")
        XCTAssertFalse(withdrawn.did(.mind(.interrupt)))
        XCTAssertEqual(withdrawn.problems, [])

        // 23:45:05: the words turn out to be the voice's own echo.
        var echo = guessed
        echo.on(.words(Words(inHand: 4, echo: true)))
        echo.fire(.confirm)
        XCTAssertEqual(echo.phase, .speaking)
        XCTAssertTrue(echo.did(.voice(.resume)))
        XCTAssertEqual(echo.problems, [])

        // A real interruption: the final has the words, and stops it.
        var real = guessed
        real.on(.words(Words(inHand: 3, takesTurn: true)))
        XCTAssertEqual(real.phase, .listening)
        XCTAssertTrue(real.did(.mind(.interrupt)))
        XCTAssertNil(real.core.reply)
        real.on(.turn(Turn(words: 3)))
        XCTAssertEqual(real.phase, .thinking, "the turn goes to the mind")
        XCTAssertNotNil(real.sent)
        XCTAssertEqual(real.problems, [])

        // The turn ending on the words, its final in it: stopped and sent.
        var turn = guessed
        turn.on(.turn(Turn(words: 2)))
        XCTAssertTrue(turn.did(.mind(.interrupt)))
        XCTAssertNotNil(turn.sent)
        XCTAssertEqual(turn.problems, [])

        // The turn ends on the guess and is dropped as the voice's echo:
        // plays on, the core as the call (review of 897af25c).
        var echoTurn = guessed
        echoTurn.on(.turn(Turn(words: 1, echo: true)))
        XCTAssertNil(echoTurn.core.reply?.guessSince)
        echoTurn.fire(.confirm)
        XCTAssertEqual(echoTurn.phase, .speaking)
        XCTAssertTrue(echoTurn.did(.voice(.resume)))
        XCTAssertFalse(echoTurn.did(.mind(.interrupt)))
        XCTAssertEqual(echoTurn.problems, [])

        // A backchannel's final: plays on.
        var nod = guessed
        nod.on(.words(Words(inHand: 1)))
        nod.fire(.confirm)
        XCTAssertTrue(nod.did(.voice(.resume)))

        // Words that stand as a guess: down until `guessWaitsForFinal`,
        // then stopped.
        var stood = guessed
        stood.fire(.confirm)
        XCTAssertEqual(stood.phase, .speaking)
        let since = stood.core.reply?.guessSince ?? 0
        XCTAssertEqual(stood.core.deadlines[.confirm] ?? 0, since + VoiceText.guessWaitsForFinal, accuracy: 0.001)
        stood.fire(.confirm)
        XCTAssertEqual(stood.phase, .listening)
        XCTAssertTrue(stood.did(.mind(.interrupt)))
        XCTAssertEqual(stood.problems, [])
    }

    func testSpeaking() {
        let speaking = Self.speaking()
        let id = speaking.id
        cell("a sound ducks", speaking, .gate(open: true), phase: .speaking) { XCTAssertTrue($0.did(.voice(.duck))) }
        var ducked = speaking
        ducked.on(.gate(open: true))
        cell("words that take the turn stop it", ducked, .words(Words(inHand: 3, takesTurn: true)), phase: .listening) {
            XCTAssertTrue($0.did(.mind(.interrupt)))
            XCTAssertTrue($0.core.cutInThisTurn)
        }
        cell("a backchannel doesn't", ducked, .words(Words(inHand: 1)), phase: .speaking) {
            XCTAssertFalse($0.did(.voice(.stop)))
        }
        cell("gate shut, a stop that passes", speaking, .words(Words(inHand: 1, takesTurn: true, stopsUngated: true)),
             phase: .listening)
        cell("gate shut, one that doesn't", speaking, .words(Words(inHand: 2, takesTurn: true)), phase: .speaking)
        var inHand = speaking
        inHand.hear(4)
        cell("a turn over it interrupts and goes", inHand, .turn(Turn(words: 4)), phase: .thinking) {
            XCTAssertTrue($0.did(.mind(.interrupt)))
            XCTAssertNotNil($0.sent)
        }
        cell("a backchannel turn is a nod", inHand, .turn(Turn(words: 1, takesTurn: false)), phase: .speaking) {
            XCTAssertEqual($0.core.reply?.nod, true)
            XCTAssertTrue($0.did(.voice(.resume)))
        }
        // The speaker finishes only after the mind's done (`replyDone`
        // tells it to): a finish the core sees first is the call's fact,
        // its mind's done missed, and taken.
        cell("the voice finishing before the mind's done is taken", speaking,
             .voiceFinished(reply: id, nodAnswers: false), phase: .listening) {
            XCTAssertTrue($0.did(.count(.adopted(.voiceFinished))))
        }
        var done = speaking
        // Past the time a last sound's words could still come.
        done.now += 2
        done.on(.mindDone(reply: id))
        cell("spoken to the end", done, .voiceFinished(reply: id, nodAnswers: false), phase: .listening)
        cell("an update may break in", done, .update(news: true), phase: .speaking) {
            XCTAssertTrue($0.did(.voice(.considerBreakingIn)))
        }
        var breaking = done
        breaking.on(.update(news: true))
        cell("and does at the sentence's end", breaking, .breakPoint(reply: id), phase: .thinking) {
            XCTAssertTrue($0.did(.voice(.stopQuietly)))
            XCTAssertTrue($0.did(.mind(.brokeIn)))
            XCTAssertEqual($0.sent, .update)
        }
        var talking = speaking
        talking.on(.gate(open: true))
        talking.fire(.confirm)
        talking.on(.device(.began))
        cell("the user talking as the voice comes back ducks it", talking, .device(.done), phase: .speaking) {
            XCTAssertTrue($0.did(.voice(.duck)))
        }
        cell("mic mutes, the voice talks on", speaking, .press(.mic), phase: .speaking) {
            XCTAssertTrue($0.core.muted)
            XCTAssertFalse($0.did(.voice(.stop)))
        }
        cell("mic over a duck plays on", ducked, .press(.mic), phase: .speaking) {
            XCTAssertTrue($0.did(.voice(.resume)))
            XCTAssertNil($0.core.reply?.givingWay)
        }
        cell("pause holds it at once", speaking, .press(.pause), phase: .paused) {
            XCTAssertTrue($0.did(.voice(.suspend)))
            XCTAssertFalse($0.did(.voice(.stop)))
        }
        cell("pause over a duck holds it too", ducked, .press(.pause), phase: .paused) {
            XCTAssertTrue($0.did(.voice(.suspend)))
            XCTAssertNil($0.core.reply?.givingWay)
            XCTAssertNil($0.core.deadlines.confirm)
        }
        var quietAgain = ducked
        quietAgain.on(.gate(open: false))
        quietAgain.now += 1.5
        cell("quiet with nothing said resumes", quietAgain, .deadline(.confirm), phase: .speaking) {
            XCTAssertTrue($0.did(.voice(.resume)))
        }
    }

    func testPaused() {
        let paused = Self.paused()
        cell("a turn without the phrase is nothing", paused, .turn(Turn(words: 4)), phase: .paused) {
            XCTAssertNil($0.sent)
            XCTAssertEqual($0.effects, [])
        }
        cell("the phrase and more is sent", paused, .turn(Turn(words: 4, wakes: true)), phase: .thinking) {
            XCTAssertEqual($0.sent, .wakeTurn)
        }
        cell("the phrase alone plays the ready chime", paused, .turn(Turn(words: 2, wakes: true, restAfterWake: false)),
             phase: .listening) {
            XCTAssertTrue($0.did(.voice(.chime)))
            XCTAssertNil($0.announced)
        }
        cell("the phrase in a final waits for the turn's end", paused, .words(Words(inHand: 2, wakes: true)),
             phase: .paused) {
            XCTAssertTrue($0.core.wokeThisTurn)
        }
        var woke = paused
        woke.on(.words(Words(inHand: 2, wakes: true)))
        cell("a turn with the phrase heard before resumes", woke, .turn(Turn(words: 2, restAfterWake: false)),
             phase: .listening)
        cell("the phrase's echo resumes nothing", paused, .turn(Turn(words: 2, echo: true, wakes: true)),
             phase: .paused) { XCTAssertEqual($0.effects, []) }
        cell("pause resumes it, with the chime", paused, .press(.pause), phase: .listening) {
            XCTAssertTrue($0.did(.ears(.forget)))
            XCTAssertTrue($0.did(.voice(.chime)))
            XCTAssertNil($0.announced)
        }
        cell("the toggle resumes it", paused, .toggle, phase: .listening)
        cell("mic mutes it, still paused", paused, .press(.mic), phase: .paused) { XCTAssertTrue($0.core.muted) }
        cell("an update is held", paused, .update(news: true), phase: .paused) {
            XCTAssertEqual($0.core.pendingUpdates, 1)
            XCTAssertTrue($0.core.newsWaiting)
            XCTAssertNil($0.sent)
        }
        cell("another session's update is held, no news of this one's", paused, .update(news: false), phase: .paused) {
            XCTAssertEqual($0.core.pendingUpdates, 1)
            XCTAssertFalse($0.core.newsWaiting)
        }
        var news = paused
        news.on(.update(news: true))
        cell("held news is told on the resume", news, .press(.pause), phase: .thinking) {
            XCTAssertEqual($0.sent, .update)
            XCTAssertFalse($0.core.newsWaiting)
        }
        cell("the mind stopping is not said", paused, .mindGone, phase: .paused) { XCTAssertNil($0.announced) }
        cell("a sound is nothing", paused, .gate(open: true), phase: .paused) { XCTAssertEqual($0.effects, []) }
        cell("a speculation is not started", paused, .speculate, phase: .paused) { XCTAssertNil($0.core.reply) }
        cell("at rest", paused, .gate(open: false), phase: .paused) { XCTAssertTrue($0.core.isAtRest) }
    }

    func testPausedHoldingAReply() {
        let holding = Self.pausedHolding()
        let id = holding.id
        cell("the mind writes on", holding, .mindText(reply: id), phase: .paused) {
            XCTAssertEqual($0.effects, [])
            XCTAssertNil($0.core.deadlines.reply)
        }
        cell("its end is told the voice, which waits", holding, .mindDone(reply: id), phase: .paused) {
            XCTAssertTrue($0.did(.voice(.finishReply(id))))
        }
        cell("its tool waits for the resume", holding, .mindTool(.callBack, reply: id), phase: .paused) {
            XCTAssertEqual($0.effects, [])
            XCTAssertNil($0.core.afterSpeaking)
        }
        cell("an error ends it where it is, unsaid", holding, .mindError(reply: id), phase: .paused) {
            XCTAssertTrue($0.did(.voice(.finishReply(id))))
            XCTAssertNil($0.announced)
        }
        cell("a press plays it on from the cut sentence", holding, .press(.pause), phase: .thinking) {
            XCTAssertTrue($0.did(.voice(.unsuspend)))
            XCTAssertFalse($0.did(.voice(.chime)))
            XCTAssertEqual($0.core.deadlines.reply ?? 0, $0.now + Core.replyLimit, accuracy: 0.001)
        }
        var back = holding
        back.on(.press(.pause))
        cell("and speaks when it sounds", back, .voiceAudible(reply: id), phase: .speaking)
        cell("the phrase alone plays it on", holding, .turn(Turn(words: 2, wakes: true, restAfterWake: false)),
             phase: .thinking) {
            XCTAssertTrue($0.did(.voice(.unsuspend)))
            XCTAssertFalse($0.did(.ears(.forget)))
        }
        cell("the phrase and more drops it, telling the mind", holding, .turn(Turn(words: 5, wakes: true)),
             phase: .thinking) {
            XCTAssertTrue($0.did(.voice(.stop)))
            XCTAssertTrue($0.did(.mind(.interrupt)))
            XCTAssertEqual($0.sent, .wakeTurn)
            XCTAssertNotEqual($0.id, id)
        }
        cell("a stale finish is nothing", holding, .voiceFinished(reply: id, nodAnswers: false), phase: .paused) {
            XCTAssertEqual($0.effects, [])
        }
        cell("hung up", holding, .hangUp, phase: .ended(.hungUp)) { XCTAssertNil($0.core.reply) }
        cell("at rest", holding, .gate(open: false), phase: .paused) { XCTAssertTrue($0.core.isAtRest) }
    }

    func testMuted() {
        let muted = Self.muted()
        cell("a turn is nobody's", muted, .turn(Turn(words: 4)), phase: .listening) {
            XCTAssertNil($0.sent)
            XCTAssertEqual($0.effects, [])
        }
        cell("the phrase too", muted, .turn(Turn(words: 4, wakes: true)), phase: .listening) {
            XCTAssertNil($0.sent)
        }
        cell("words are nobody's", muted, .words(Words(inHand: 2, takesTurn: true, wakes: true)), phase: .listening) {
            XCTAssertEqual($0.effects, [])
            XCTAssertNil($0.core.heard)
        }
        cell("mic unmutes, saying nothing", muted, .press(.mic), phase: .listening) {
            XCTAssertFalse($0.core.muted)
            XCTAssertTrue($0.did(.ears(.forget)))
            XCTAssertNil($0.announced)
        }
        cell("the toggle pauses, still muted", muted, .toggle, phase: .paused) { XCTAssertTrue($0.core.muted) }
        cell("an update is told", muted, .update(news: true), phase: .thinking) { XCTAssertEqual($0.sent, .update) }
        var talking = muted
        talking.on(.gate(open: true))
        cell("an update is told over the room", talking, .update(news: true), phase: .thinking) {
            XCTAssertEqual($0.sent, .update)
        }
        cell("the mind stopping is said", muted, .mindGone, phase: .listening) { XCTAssertEqual($0.announced, .stopped) }
        cell("a speculation is not started", muted, .speculate, phase: .listening) { XCTAssertNil($0.core.reply) }
        cell("at rest", muted, .gate(open: false), phase: .listening) { XCTAssertTrue($0.core.isAtRest) }
        var pausedToo = muted
        pausedToo.on(.press(.pause))
        cell("muted and paused, the phrase resumes nothing", pausedToo, .turn(Turn(words: 2, wakes: true)),
             phase: .paused) { XCTAssertEqual($0.effects, []) }
        cell("muted and paused, a press resumes", pausedToo, .press(.pause), phase: .listening) {
            XCTAssertTrue($0.core.muted)
        }
    }

    func testMutedTurnEnding() {
        let awaiting = Self.awaitingTurn()
        cell("the kept turn is sent with the note", awaiting, .turn(Turn(words: 5)), phase: .thinking) {
            XCTAssertEqual($0.sent, .turn(mutedNote: true, trailedOff: false))
            XCTAssertEqual($0.core.mutedTurn, .answering(lateMayJoin: true))
        }
        cell("an echo kept turn is let go, still muted", awaiting, .turn(Turn(words: 5, echo: true)), phase: .listening) {
            XCTAssertNil($0.core.mutedTurn)
            XCTAssertTrue($0.core.muted)
        }
        cell("handed on with nothing, let go", awaiting, .keptTurnEnded, phase: .listening) {
            XCTAssertNil($0.core.mutedTurn)
            XCTAssertTrue($0.core.muted)
        }
        var late = awaiting
        late.now += Core.keptTurnLimit
        cell("never handed on, let go anyway", late, .deadline(.keptTurn), phase: .listening) {
            XCTAssertTrue($0.did(.count(.keptTurnLost)))
            XCTAssertNil($0.core.mutedTurn)
        }
        cell("a sound is ignored", awaiting, .gate(open: true), phase: .listening) { XCTAssertEqual($0.effects, []) }
        cell("words are ignored", awaiting, .words(Words(inHand: 9, takesTurn: true)), phase: .listening) {
            XCTAssertEqual($0.effects, [])
        }
        cell("an update waits for the kept turn", awaiting, .update(news: true), phase: .listening) {
            XCTAssertNil($0.sent)
        }
        cell("mic unmutes, the turn still ending", awaiting, .press(.mic), phase: .listening) {
            XCTAssertNil($0.core.mutedTurn)
            XCTAssertFalse($0.did(.ears(.forget)))
        }
        cell("pause drops the turn", awaiting, .press(.pause), phase: .paused) {
            XCTAssertNil($0.core.mutedTurn)
            XCTAssertTrue($0.did(.ears(.forget)))
        }
    }

    func testMutedTurnAnswering() {
        let replying = Self.mutedReplySpeaking()
        let id = replying.id
        cell("a sound doesn't duck it", replying, .gate(open: true), phase: .speaking) { XCTAssertEqual($0.effects, []) }
        cell("words don't stop it", replying, .words(Words(inHand: 3, takesTurn: true, stopsUngated: true)),
             phase: .speaking) { XCTAssertEqual($0.effects, []) }
        cell("a turn said meanwhile is nobody's", replying, .turn(Turn(words: 6)), phase: .speaking) {
            XCTAssertEqual($0.effects, [])
        }
        cell("the kept turn's late words go whole", replying, .turn(Turn(words: 7, late: true)), phase: .thinking) {
            XCTAssertTrue($0.did(.mind(.interrupt)))
            XCTAssertEqual($0.sent, .turn(mutedNote: true, trailedOff: false))
        }
        var done = replying
        done.on(.mindDone(reply: id))
        cell("spoken to its end, still muted", done, .voiceFinished(reply: id, nodAnswers: false), phase: .listening) {
            XCTAssertNil($0.core.mutedTurn)
            XCTAssertTrue($0.core.muted)
        }
        cell("an error is said, still muted", replying, .mindError(reply: id), phase: .listening) {
            XCTAssertEqual($0.announced, .error)
            XCTAssertNil($0.core.mutedTurn)
            XCTAssertTrue($0.core.muted)
        }
        cell("mic unmutes, the reply plays on", replying, .press(.mic), phase: .speaking) {
            XCTAssertNil($0.core.mutedTurn)
            XCTAssertTrue($0.did(.ears(.forget)))
            XCTAssertFalse($0.did(.voice(.stop)))
        }
        cell("pause holds the reply", replying, .press(.pause), phase: .paused) {
            XCTAssertTrue($0.did(.voice(.suspend)))
            XCTAssertNil($0.core.mutedTurn)
        }
        cell("an update waits for it", replying, .update(news: true), phase: .speaking) {
            XCTAssertFalse($0.did(.voice(.considerBreakingIn)))
        }
        cell("hung up", replying, .hangUp, phase: .ended(.hungUp)) {
            XCTAssertNil($0.core.mutedTurn)
            XCTAssertFalse($0.core.muted)
        }
    }

    func testEndedTakesNothing() {
        let ended = Self.ended()
        let events: [Event] = [.press(.mic), .press(.pause), .toggle, .answer, .hangUp, .cardReplaced, .ringRanOut,
                               .gate(open: true), .words(Words(inHand: 2, takesTurn: true)), .turn(Turn(words: 3)),
                               .keptTurnEnded, .turnEmpty, .speculate, .mindText(reply: 1), .mindToolStarting(reply: 1),
                               .mindTool(.endCall, reply: 1), .mindDone(reply: 1), .mindError(reply: 1), .mindGone,
                               .voiceAudible(reply: 1), .voicePlayed(reply: 1),
                               .voiceFinished(reply: 1, nodAnswers: true), .breakPoint(reply: 1), .device(.began),
                               .device(.failed), .update(news: true), .connected, .startFailed, .deadline(.reply)]
        for event in events {
            cell("\(event)", ended, event, phase: .ended(.hungUp)) { XCTAssertEqual($0.effects, []) }
        }
    }

    // MARK: - Past bugs, each by its commit

    /// 7ae06c61: a taken-back reply's `sleep` or `call_back_when_done`
    /// still muted or hung up.
    func testTakenBackReplyDoesNotHangUp_7ae06c61() {
        var call = Self.thinking()
        call.on(.mindTool(.callBack, reply: call.id))
        call.on(.gate(open: true))
        call.on(.words(Words(inHand: 2)))
        // Taken back by the call (`takeBack`), which says so; the turn,
        // not a goodbye, calls it off as it ends.
        call.on(.voiceStopped(talkedOver: true))
        XCTAssertEqual(call.phase, .listening)
        call.on(.gate(open: false))
        call.on(.turn(Turn(words: 2)))
        XCTAssertTrue(call.did(.callback(armed: false)))
        XCTAssertNil(call.core.afterSpeaking)
        XCTAssertNil(call.core.callBackTalkedOver)
        XCTAssertEqual(call.problems, [])
    }

    /// 7ae06c61: a cough while thinking dropped the reply for good.
    func testCoughWhileThinkingHoldsAndPlays_7ae06c61() {
        var call = Self.thinking()
        let id = call.id
        call.on(.gate(open: true))
        call.on(.gate(open: false))
        call.fire(.confirm)
        XCTAssertTrue(call.did(.voice(.release)))
        XCTAssertEqual(call.core.reply?.id, id)
        call.on(.mindText(reply: id))
        call.on(.voiceAudible(reply: id))
        Self.finish(&call)
        XCTAssertEqual(call.phase, .listening)
        XCTAssertEqual(call.problems, [])
    }

    /// 8a7a538b: a call-back called off by talking over its goodbye stayed
    /// armed.
    func testTalkedOverGoodbyeDisarms_8a7a538b() {
        var call = Self.speaking()
        call.on(.mindTool(.callBack, reply: call.id))
        call.on(.mindDone(reply: call.id))
        call.on(.gate(open: true))
        call.on(.words(Words(inHand: 3, takesTurn: true)))
        call.on(.voiceStopped(talkedOver: true))
        XCTAssertTrue(call.armed, "the turn decides")
        call.on(.gate(open: false))
        call.on(.turn(Turn(words: 3)))
        XCTAssertTrue(call.did(.callback(armed: false)))
        XCTAssertFalse(call.armed)
        XCTAssertEqual(call.problems, [])
    }

    /// 8a7a538b: a held reply with nothing to play ended its hold and hung
    /// up in the middle of the user's sound. The speaker never finishes
    /// while it gives way (`VoiceSpeaker.finishIfDone`): it finishes once
    /// released, and the core hangs up then.
    func testHeldReplyDoesNotHangUpMidSound_8a7a538b() {
        var call = Self.thinking()
        let id = call.id
        call.on(.mindTool(.callBack, reply: id))
        call.on(.mindDone(reply: id))
        call.on(.gate(open: true))
        XCTAssertEqual(call.phase, .thinking, "nothing is carried out while held")
        call.on(.gate(open: false))
        call.fire(.confirm)
        XCTAssertTrue(call.did(.voice(.release)))
        XCTAssertEqual(call.phase, .thinking)
        call.on(.voiceFinished(reply: id, nodAnswers: false))
        XCTAssertEqual(call.phase, .ended(.callBack))
        XCTAssertEqual(call.problems, [])
    }

    /// Review of 9256af3c, finding 1: "okay, bye" over a call-back's
    /// goodbye. The voice ducks, the goodbye finishes while ducked, the
    /// call resumes it on its own timer a moment before the core's confirm
    /// deadline, and its finish comes first: a finish proves the reply
    /// played on, so the call hangs up, the call-back armed.
    func testAGoodbyeFinishedWhileTheCoreStillDucksHangsUp() {
        var call = Self.speaking()
        let id = call.id
        call.on(.mindTool(.callBack, reply: id))
        call.on(.mindDone(reply: id))
        call.on(.gate(open: true))
        XCTAssertTrue(call.did(.voice(.duck)))
        XCTAssertNotNil(call.core.reply?.givingWay)
        call.on(.gate(open: false))
        call.on(.voiceFinished(reply: id, nodAnswers: false))
        XCTAssertEqual(call.phase, .ended(.callBack))
        XCTAssertTrue(call.armed, "the call-back rings as promised")
        XCTAssertTrue(call.did(.count(.adopted(.voiceFinished))))
        XCTAssertEqual(call.problems, [])
    }

    /// The same race over the pause tool's line and a kept turn's reply:
    /// the pause comes at the finish, not 30 s on.
    func testAPauseOrKeptTurnReplyFinishedWhileTheCoreStillDucksSettles() {
        var pause = Self.speaking()
        pause.on(.mindTool(.pause, reply: pause.id))
        pause.on(.mindDone(reply: pause.id))
        pause.on(.gate(open: true))
        pause.on(.voiceFinished(reply: pause.id, nodAnswers: false))
        XCTAssertEqual(pause.phase, .paused)
        XCTAssertEqual(pause.problems, [])

        var muted = Self.mutedReply()
        muted.on(.mindText(reply: muted.id))
        muted.on(.voiceAudible(reply: muted.id))
        muted.on(.mindDone(reply: muted.id))
        muted.on(.voiceFinished(reply: muted.id, nodAnswers: false))
        XCTAssertEqual(muted.phase, .listening)
        XCTAssertTrue(muted.core.muted)
        XCTAssertNil(muted.core.mutedTurn)
        XCTAssertEqual(muted.problems, [])
    }

    /// Finding 4: the core judges a barge-in over the goodbye that the
    /// call lets play. Nothing is called off until the call says it
    /// stopped its voice; its finish hangs up, the call-back intact.
    func testAGoodbyeTheCallLetsPlayThroughTheCoresBargeInHangsUp() {
        var call = Self.speaking()
        let id = call.id
        call.on(.mindTool(.callBack, reply: id))
        call.on(.mindDone(reply: id))
        call.on(.gate(open: true))
        call.on(.words(Words(inHand: 3, takesTurn: true)))
        XCTAssertNil(call.core.reply, "the core took it back")
        XCTAssertTrue(call.armed, "nothing called off on the core's own judgement")
        XCTAssertEqual(call.core.afterSpeaking?.action, .callBack)
        call.on(.voiceFinished(reply: id, nodAnswers: false))
        XCTAssertEqual(call.phase, .ended(.callBack))
        XCTAssertTrue(call.armed)
        XCTAssertEqual(call.problems, [])
    }

    /// A call-back's goodbye, talked over with words in hand (the owner's
    /// call, 2026-12-13, 21:04): the turn decides as it ends.
    static func goodbyeTalkedOver() -> Call {
        var call = speaking()
        call.on(.mindTool(.callBack, reply: call.id))
        call.on(.mindDone(reply: call.id))
        call.on(.gate(open: true))
        call.on(.words(Words(inHand: 3, takesTurn: true)))
        call.on(.voiceStopped(talkedOver: true))
        call.on(.gate(open: false))
        return call
    }

    /// The owner, 2026-12-13: "okay, bye" over a call-back's goodbye keeps
    /// the call-back and hangs up, as if the goodbye had played out.
    func testAGoodbyeOverTheCallBacksGoodbyeKeepsIt() {
        var call = Self.goodbyeTalkedOver()
        XCTAssertTrue(call.armed, "still owed while the turn is to end")
        XCTAssertNotNil(call.core.callBackTalkedOver)
        XCTAssertNil(call.core.afterSpeaking)
        call.on(.turn(Turn(words: 2, goodbye: true)))
        XCTAssertEqual(call.phase, .ended(.callBack))
        XCTAssertTrue(call.armed)
        XCTAssertNil(call.sent, "not sent to the mind")
        XCTAssertEqual(call.step.calls, [.hangUpForCallBack(by: .goodbyeOverGoodbye)])
        XCTAssertEqual(call.problems, [])
        XCTAssertEqual(call.forbidden, [])
        // No speculation while the turn decides (review of 9641b004):
        // sent early, the turn would go before the note that the call-back
        // is off, and the mind would hear of it a turn late.
        var spec = Self.goodbyeTalkedOver()
        spec.on(.speculate)
        XCTAssertNil(spec.core.reply, "no speculation on the deciding turn")
        spec.on(.turn(Turn(words: 3, goodbye: true)))
        XCTAssertEqual(spec.phase, .ended(.callBack))
        XCTAssertTrue(spec.armed)
        XCTAssertEqual(spec.problems, [])
        var request = Self.goodbyeTalkedOver()
        request.on(.speculate)
        request.on(.turn(Turn(words: 4)))
        XCTAssertEqual(request.step.calls.first, .callOff(.callBack, talkedOver: true))
        XCTAssertEqual(request.sent, .turn(mutedNote: false, trailedOff: false), "sent after the call-off, with its note")
        XCTAssertEqual(request.problems, [])
    }

    /// Review of 9641b004, the 21:04 shape: a quiet "okay bye" that takes
    /// the turn from the call-back's goodbye only as it ends (the gate
    /// shut, no words in hand before). It is decided as a turn talked over
    /// with words in hand: a goodbye keeps the call-back and hangs up.
    /// The call's `interrupt` after it changes nothing.
    func testAQuietGoodbyeAtTheGoodbyesEndKeepsTheCallBack() {
        func goodbye() -> Call {
            var call = Self.speaking()
            call.on(.mindTool(.callBack, reply: call.id))
            call.on(.mindDone(reply: call.id))
            return call
        }
        var call = goodbye()
        XCTAssertNil(call.core.callBackTalkedOver)
        call.on(.turn(Turn(words: 2, overReply: true, goodbye: true)))
        XCTAssertEqual(call.phase, .ended(.callBack))
        XCTAssertTrue(call.armed)
        XCTAssertNil(call.sent, "not sent to the mind")
        XCTAssertEqual(call.step.calls, [.hangUpForCallBack(by: .goodbyeOverGoodbye)])
        XCTAssertEqual(call.problems, [])
        XCTAssertEqual(call.forbidden, [])

        // Not a goodbye: called off at the turn, the turn sent after, the
        // net on its reply. The voice stopped after it leaves that be.
        var other = goodbye()
        other.on(.turn(Turn(words: 4, overReply: true)))
        XCTAssertFalse(other.armed)
        XCTAssertEqual(other.step.calls, [.callOff(.callBack, talkedOver: true), .disarmCallBack])
        XCTAssertNotNil(other.sent)
        let reply = other.id
        XCTAssertEqual(other.core.callBackNet, .reply(reply))
        other.on(.voiceStopped(talkedOver: true))
        XCTAssertEqual(other.core.callBackNet, .reply(reply), "not moved to the next turn")
        XCTAssertEqual(other.step.calls, [])
        other.on(.mindTool(.endCall, reply: reply))
        XCTAssertEqual(other.phase, .ended(.callBack))
        XCTAssertTrue(other.armed)
        XCTAssertEqual(other.problems, [])
        XCTAssertEqual(other.forbidden, [])

        // A nod ("okay") does not take the turn: the goodbye plays on and
        // ends the call as it was going to.
        var nod = goodbye()
        nod.on(.turn(Turn(words: 1, takesTurn: false, overReply: true)))
        XCTAssertEqual(nod.core.afterSpeaking?.action, .callBack)
        XCTAssertTrue(nod.armed)
        XCTAssertEqual(nod.problems, [])
    }

    /// Review of 9641b004: "don't call me back, bye" over the goodbye is
    /// not a goodbye, so the call-back is called off; and it says not to
    /// call back, so no net is set, and the mind's `end_call` after it is a
    /// plain hang-up. Wortel never rings later.
    func testATurnRefusingTheCallBackKeepsItOff() {
        var call = Self.goodbyeTalkedOver()
        call.on(.turn(Turn(words: 6, refusesCallBack: true)))
        XCTAssertFalse(call.armed)
        XCTAssertNil(call.core.callBackTalkedOver)
        XCTAssertNil(call.core.callBackNet, "no net after a refusal")
        call.on(.mindTool(.endCall, reply: call.id))
        XCTAssertEqual(call.phase, .ended(.tool))
        XCTAssertFalse(call.armed)
        XCTAssertFalse(call.did(.count(.callBackPutBack)))
        XCTAssertEqual(call.problems, [])
        XCTAssertEqual(call.forbidden, [])

        // Said as the goodbye ends, no words in hand before: the same.
        var late = Self.speaking()
        late.on(.mindTool(.callBack, reply: late.id))
        late.on(.mindDone(reply: late.id))
        late.on(.turn(Turn(words: 5, overReply: true, refusesCallBack: true)))
        late.on(.voiceStopped(talkedOver: true))
        XCTAssertNil(late.core.callBackNet)
        late.on(.mindTool(.endCall, reply: late.id))
        XCTAssertEqual(late.phase, .ended(.tool))
        XCTAssertFalse(late.armed)
        XCTAssertEqual(late.problems, [])

        // Called off with no words in hand (the net on the next turn): a
        // refusal as that turn clears it.
        var next = Self.speaking()
        next.on(.mindTool(.callBack, reply: next.id))
        next.on(.mindDone(reply: next.id))
        next.on(.voiceStopped(talkedOver: true))
        XCTAssertEqual(next.core.callBackNet, .nextTurn)
        next.hear(4)
        next.on(.turn(Turn(words: 4, refusesCallBack: true)))
        XCTAssertNil(next.core.callBackNet)
        next.on(.mindTool(.endCall, reply: next.id))
        XCTAssertEqual(next.phase, .ended(.tool))
        XCTAssertEqual(next.problems, [])
    }

    /// The words that talked over it are dropped with no turn (echo):
    /// no goodbye of the user's, so the call-back is called off, as before.
    func testATalkedOverGoodbyeWhoseWordsAreDroppedIsCalledOff() {
        var call = Self.goodbyeTalkedOver()
        call.on(.turn(Turn(words: 3, echo: true)))
        XCTAssertNil(call.core.callBackTalkedOver)
        XCTAssertTrue(call.did(.callback(armed: false)))
        XCTAssertFalse(call.armed)
        XCTAssertEqual(call.step.calls, [.callOff(.callBack, talkedOver: true), .disarmCallBack])
        XCTAssertEqual(call.problems, [])
    }

    /// A sound over the goodbye, its words taken back by recognition: no
    /// turn ever came, and the call stayed open (review of 2026-12-30).
    /// Nobody said anything, so it ends as it was about to.
    func testATalkedOverGoodbyeWhoseTurnCameToNothingHangsUp() {
        var call = Self.goodbyeTalkedOver()
        call.on(.words(Words(inHand: 0)))
        XCTAssertNotNil(call.core.callBackTalkedOver)
        call.on(.turnEmpty)
        XCTAssertEqual(call.phase, .ended(.callBack))
        XCTAssertTrue(call.armed)
        XCTAssertEqual(call.step.calls, [.hangUpForCallBack(by: .tool)])
        XCTAssertEqual(call.problems, [])

        // With nothing owed, an empty turn is nothing.
        var listening = Self.listening()
        listening.on(.turnEmpty)
        XCTAssertEqual(listening.phase, .listening)
        XCTAssertEqual(listening.effects, [])
    }

    /// The safety net: the mind ends the call in its reply to the turn that
    /// called the call-back off, or to a goodbye of the user's straight
    /// after. The call-back is put back and the call ends with it kept.
    func testTheMindEndingTheCallRightAfterPutsTheCallBackBack() {
        var call = Self.goodbyeTalkedOver()
        call.on(.turn(Turn(words: 3)))
        XCTAssertFalse(call.armed)
        XCTAssertEqual(call.core.callBackNet, .reply(call.id))
        call.on(.mindTool(.endCall, reply: call.id))
        XCTAssertEqual(call.phase, .ended(.callBack))
        XCTAssertTrue(call.armed)
        XCTAssertTrue(call.did(.count(.callBackPutBack)))
        XCTAssertEqual(call.step.calls, [.putBackCallBack, .hangUpForCallBack(by: .tool)])
        XCTAssertEqual(call.problems, [])

        // The reply answered, then the user's own goodbye: still caught.
        var next = Self.goodbyeTalkedOver()
        next.on(.turn(Turn(words: 3)))
        next.on(.mindText(reply: next.id))
        next.on(.voiceAudible(reply: next.id))
        Self.finish(&next)
        next.hear(2)
        next.on(.turn(Turn(words: 2, goodbye: true)))
        XCTAssertEqual(next.core.callBackNet, .reply(next.id))
        next.on(.mindTool(.endCall, reply: next.id))
        XCTAssertEqual(next.phase, .ended(.callBack))
        XCTAssertTrue(next.armed)
        XCTAssertEqual(next.problems, [])

        // A new request between: the mind's end_call is a plain hang-up.
        var asked = Self.goodbyeTalkedOver()
        asked.on(.turn(Turn(words: 3)))
        asked.on(.mindText(reply: asked.id))
        asked.on(.voiceAudible(reply: asked.id))
        Self.finish(&asked)
        asked.hear(4)
        asked.on(.turn(Turn(words: 4)))
        XCTAssertNil(asked.core.callBackNet)
        asked.on(.mindTool(.endCall, reply: asked.id))
        XCTAssertEqual(asked.phase, .ended(.tool))
        XCTAssertFalse(asked.armed)
        XCTAssertEqual(asked.problems, [])
    }

    /// Second review of 6c508164: the owner talks over the voice, the
    /// words are still undecided as echo (the core was never told of
    /// them), and presses mute. The call's count is what the mute goes
    /// by: the turn is kept and answered, as before the handover.
    func testAMuteGoesByTheCallsWordsInHand() {
        var call = Self.speaking()
        call.on(.gate(open: true))
        XCTAssertNil(call.core.heard)
        call.on(.press(.mic, wordsInHand: 3))
        XCTAssertEqual(call.core.mutedTurn, .ending)
        XCTAssertTrue(call.did(.ears(.endTurnNow)))
        XCTAssertTrue(call.did(.count(.adopted(.wordsInHand))))
        // And the other way: the core's words were the call's echo after
        // all, none left in hand. A plain mute.
        var none = Self.speaking()
        none.on(.gate(open: true))
        none.on(.words(Words(inHand: 2)))
        none.on(.press(.mic, wordsInHand: 0))
        XCTAssertEqual(none.phase, .speaking)
        XCTAssertTrue(none.core.muted)
        XCTAssertNil(none.core.mutedTurn)
        // The pause drops words whatever their count.
        var moon = Self.speaking()
        moon.on(.press(.pause, wordsInHand: 4))
        XCTAssertEqual(moon.phase, .paused)
        XCTAssertFalse(moon.did(.count(.adopted(.wordsInHand))))
        XCTAssertEqual(call.problems + none.problems + moon.problems, [])
    }

    /// Finding 4: a kept turn the call does not send (its voice was not in
    /// a reply) is muted at its end, whatever the core's reply says.
    func testAKeptTurnGoesByTheCallsOwnOverReply() {
        var call = Self.speaking()
        call.on(.gate(open: true))
        call.on(.words(Words(inHand: 2, takesTurn: false)))
        call.on(.press(.mic))
        XCTAssertEqual(call.core.mutedTurn, .ending)
        call.on(.turn(Turn(words: 2, takesTurn: false, overReply: false)))
        guard case .answering = call.core.mutedTurn else { return XCTFail("answered, as the call sends it") }
        XCTAssertTrue(call.did(.count(.adopted(.overReply))))
        XCTAssertEqual(call.problems, [])
    }

    /// 8a7a538b: "yes" said while thinking, after an update, was dropped as
    /// a backchannel.
    func testYesWhileThinkingIsSent_8a7a538b() {
        var call = Self.listening()
        call.on(.update(news: true))
        XCTAssertEqual(call.phase, .thinking)
        call.on(.turn(Turn(words: 1, takesTurn: false)))
        XCTAssertTrue(call.did(.mind(.dropReply)))
        XCTAssertEqual(call.sent, .turn(mutedNote: false, trailedOff: false))
        XCTAssertEqual(call.problems, [])
    }

    /// 0e87c844: a mind that stopped while asleep was said aloud and woke
    /// the call. Paused, it still isn't; muted, it is said now, the voice
    /// being on (2026-12-13).
    func testErrorWhilePausedIsNotSaid_0e87c844() {
        var call = Self.paused()
        call.on(.mindGone)
        XCTAssertNil(call.announced)
        XCTAssertEqual(call.phase, .paused)
        XCTAssertEqual(call.problems, [])
        var muted = Self.muted()
        muted.on(.mindGone)
        XCTAssertEqual(muted.announced, .stopped)
        XCTAssertTrue(muted.core.muted)
        XCTAssertEqual(muted.problems, [])
    }

    /// 0e87c844: a report during a call-back's goodbye was lost. The core's
    /// part: the goodbye isn't broken in on, and the call ends as asked.
    func testUpdateDuringCallBackGoodbye_0e87c844() {
        var call = Self.speaking()
        let id = call.id
        call.on(.mindTool(.callBack, reply: id))
        call.on(.mindDone(reply: id))
        call.on(.update(news: true))
        XCTAssertFalse(call.did(.voice(.considerBreakingIn)))
        call.on(.voiceFinished(reply: id, nodAnswers: false))
        XCTAssertEqual(call.phase, .ended(.callBack))
        XCTAssertTrue(call.armed, "the call-back rings for the report")
        XCTAssertEqual(call.problems, [])
    }

    /// b52dc7b2: a turn sent to a process that had stopped waited for ever.
    func testTurnToAGoneMindDoesNotWait_b52dc7b2() {
        var call = Self.listening()
        call.on(.mindGone)
        call.on(.voiceFinished(reply: call.id, nodAnswers: false))
        call.hear(2)
        call.on(.turn(Turn(words: 2)))
        XCTAssertNil(call.sent)
        XCTAssertEqual(call.announced, .stopped)
        XCTAssertEqual(call.phase, .listening)
        XCTAssertEqual(call.problems, [])
    }

    /// b52dc7b2: put to sleep in a reply's gap, the mind wasn't told what
    /// was heard. A pause no longer interrupts the mind (2026-12-13): it
    /// writes on, held, and is told only if the reply is dropped.
    func testAPauseInAReplysGapLetsTheMindWriteOn() {
        var call = Self.speaking()
        call.on(.press(.pause))
        XCTAssertFalse(call.did(.mind(.interrupt)))
        XCTAssertTrue(call.did(.voice(.suspend)))
        call.on(.turn(Turn(words: 4, wakes: true)))
        XCTAssertTrue(call.did(.mind(.interrupt)), "told where it was cut, as talked over")
        XCTAssertEqual(call.problems, [])
    }

    /// b04500a3: a mute dropped the words in hand.
    func testMuteAnswersTheWordsInHand_b04500a3() {
        var call = Self.awaitingTurn()
        call.on(.turn(Turn(words: 5)))
        XCTAssertEqual(call.sent, .turn(mutedNote: true, trailedOff: false))
        call.on(.mindText(reply: call.id))
        call.on(.voiceAudible(reply: call.id))
        Self.finish(&call)
        XCTAssertEqual(call.phase, .listening)
        XCTAssertTrue(call.core.muted, "still muted: only a press unmutes")
        XCTAssertNil(call.core.mutedTurn)
        XCTAssertEqual(call.problems, [])
    }

    /// 9c92958d: a turn of no words was kept as a nod, and sent as its
    /// answer.
    func testNoWordsIsNeverANod_9c92958d() {
        var call = Self.speaking()
        call.hear(0)
        call.on(.turn(Turn(words: 0, takesTurn: false)))
        XCTAssertEqual(call.core.reply?.nod, false)
        Self.finish(&call, nodAnswers: true)
        XCTAssertNil(call.sent)
        XCTAssertEqual(call.phase, .listening)
        XCTAssertEqual(call.problems, [])
    }

    /// 0b5134f2: words said while muted were sent on the unmute.
    func testUnmuteAndResumeForget_0b5134f2() {
        var muted = Self.muted()
        muted.on(.words(Words(inHand: 4)))
        muted.on(.press(.mic))
        XCTAssertTrue(muted.did(.ears(.forget)))
        XCTAssertNil(muted.core.heard)
        var paused = Self.paused()
        paused.on(.press(.pause))
        XCTAssertTrue(paused.did(.ears(.forget)))
        var replying = Self.mutedReplySpeaking()
        replying.on(.press(.mic))
        XCTAssertTrue(replying.did(.ears(.forget)))
    }

    // MARK: - The five being fixed in VoiceCall

    /// Words said after a mute joined the kept turn: here a turn said while
    /// the muted reply plays is nobody's, and late words after it aren't
    /// the kept turn's either.
    func testWordsAfterAMuteDontJoinTheKeptTurn() {
        var call = Self.mutedReplySpeaking()
        call.on(.turn(Turn(words: 4)))
        XCTAssertNil(call.sent)
        call.on(.turn(Turn(words: 4, late: true)))
        XCTAssertNil(call.sent)
        XCTAssertEqual(call.core.mutedTurn, .answering(lateMayJoin: false))
        XCTAssertEqual(call.problems, [])
    }

    /// A mind error during the kept turn's reply left the call
    /// muted-for-reply with nothing to end it. Now the error is said, the
    /// voice being on, and the call stays muted (2026-12-13).
    func testMindErrorDuringTheKeptTurnsReplyIsSaid() {
        var call = Self.mutedReplySpeaking()
        call.on(.mindError(reply: call.id))
        XCTAssertEqual(call.phase, .listening)
        XCTAssertTrue(call.core.muted)
        XCTAssertNil(call.core.mutedTurn)
        XCTAssertEqual(call.announced, .error)
        XCTAssertEqual(call.problems, [])
    }

    /// The same with a dead mind, whose error comes inside the send, before
    /// anything after it is set.
    func testKeptTurnToADeadMindLetsItGo() {
        var call = Self.awaitingTurn()
        call.on(.mindGone)
        call.on(.turn(Turn(words: 5)))
        XCTAssertEqual(call.phase, .listening)
        XCTAssertTrue(call.core.muted)
        XCTAssertNil(call.core.mutedTurn)
        XCTAssertEqual(call.problems, [])
    }

    /// Unmuting during the muted reply called off the call-back it had
    /// asked for.
    func testUnmuteDuringTheMutedReplyKeepsItsCallBack() {
        var call = Self.mutedReplySpeaking()
        let id = call.id
        call.on(.mindTool(.callBack, reply: id))
        call.on(.press(.mic))
        XCTAssertFalse(call.did(.callback(armed: false)))
        XCTAssertEqual(call.core.afterSpeaking?.action, .callBack)
        Self.finish(&call)
        XCTAssertEqual(call.phase, .ended(.callBack))
        XCTAssertEqual(call.problems, [])
    }

    /// Unmuted while the kept turn ends: hearing again once it has ended,
    /// so what was said to the room meanwhile goes. A second mute before
    /// then is muted again, and the end of the first turn forgets nothing
    /// (the call kept the unmute's flag through a second mute).
    func testTheUnmuteWhileTheKeptTurnEndsHearsAgainOnceItHas() {
        var call = Self.awaitingTurn()
        call.on(.press(.mic))
        XCTAssertTrue(call.core.hearsAgainAtKeptTurnEnd)
        XCTAssertFalse(call.did(.ears(.forget)))
        call.on(.keptTurnEnded)
        XCTAssertTrue(call.did(.ears(.forget)))
        XCTAssertFalse(call.core.hearsAgainAtKeptTurnEnd)
        for again: Event in [.press(.mic), .press(.pause)] {
            var call = Self.awaitingTurn()
            call.on(.press(.mic))
            call.on(.words(Words(inHand: 3)))
            call.on(again)
            XCTAssertFalse(call.core.hearsAgainAtKeptTurnEnd, "\(again)")
            call.on(.keptTurnEnded)
            XCTAssertEqual(call.step.calls.contains(.hearAgain), false, "\(again)")
            XCTAssertEqual(call.problems, [], "\(again)")
        }
    }

    /// `end` and `fail` left `muting` set.
    func testEndAndFailClearTheMutedReply() {
        for event: Event in [.hangUp, .device(.failed), .cardReplaced, .mindTool(.endCall, reply: 0)] {
            var call = Self.mutedReplySpeaking()
            let event = event == .mindTool(.endCall, reply: 0) ? .mindTool(.endCall, reply: call.id) : event
            call.on(event)
            XCTAssertTrue(call.ended, "\(event)")
            XCTAssertNil(call.core.mutedTurn)
            XCTAssertFalse(call.core.muted)
            XCTAssertEqual(call.problems, [], "\(event)")
        }
    }

    /// A faint final dropped before the kept turn was taken: the turn is
    /// never handed on, and it is let go, the call still muted.
    func testKeptTurnNeverHandedOnIsLetGo() {
        var call = Self.awaitingTurn()
        call.fire(.keptTurn)
        XCTAssertNil(call.core.mutedTurn)
        XCTAssertTrue(call.core.muted)
        XCTAssertEqual(call.problems, [])
        var handedNothing = Self.awaitingTurn()
        handedNothing.on(.keptTurnEnded)
        XCTAssertNil(handedNothing.core.mutedTurn)
        XCTAssertTrue(handedNothing.core.muted)
    }

    // MARK: - The suspects (S1 to S7)

    /// S1: a device change during the muted reply ducked it, and could
    /// strand the call muted-for-reply.
    func testS1_DeviceChangeDoesNotTouchTheMutedReply() {
        var call = Self.mutedReplySpeaking()
        call.on(.gate(open: true))
        call.on(.device(.began))
        call.on(.device(.microphoneBack))
        call.on(.device(.done))
        XCTAssertFalse(call.did(.voice(.duck)))
        XCTAssertNil(call.core.reply?.givingWay)
        call.on(.words(Words(inHand: 6, takesTurn: true)))
        XCTAssertEqual(call.phase, .speaking)
        XCTAssertEqual(call.problems, [])
    }

    /// S2: an update that came with a turn in hand was never told once the
    /// turn was dropped.
    func testS2_UpdateIsToldAfterADroppedTurn() {
        var call = Self.listening()
        call.on(.gate(open: true))
        call.on(.words(Words(inHand: 0)))
        call.on(.update(news: true))
        XCTAssertNil(call.sent)
        call.on(.gate(open: false))
        call.on(.turn(Turn(words: 0)))
        XCTAssertNotNil(call.core.deadlines.updateRetry, "words may still come: looked at again")
        call.fire(.updateRetry)
        XCTAssertEqual(call.sent, .update)
        XCTAssertEqual(call.problems, [])
    }

    /// S3: an update that came while the call was starting waited for the
    /// first reply's end.
    func testS3_UpdateWhileStartingIsToldAtConnect() {
        var call = Call()
        call.on(.update(news: true))
        call.on(.connected)
        XCTAssertEqual(call.sent, .update)
        XCTAssertEqual(call.problems, [])
    }

    /// 9023e38e: a call-back tells an update that came while it started
    /// with its opening, in one message, not on its own first.
    func testCallBackTellsAnEarlyUpdateWithItsOpening_9023e38e() {
        var call = Call()
        call.core = Core(callingBack: true)
        call.on(.update(news: true))
        call.on(.connected)
        XCTAssertNil(call.sent)
        XCTAssertEqual(call.core.pendingUpdates, 1)
        call.on(.update(news: true))
        XCTAssertEqual(call.sent, .update)
        XCTAssertEqual(call.core.pendingUpdates, 0)
        // Its next update is an update as any.
        Self.finish(&call)
        call.on(.update(news: true))
        XCTAssertEqual(call.sent, .update)
        XCTAssertEqual(call.problems, [])
    }

    /// 9023e38e: a mind error while muted for a reply that had armed a
    /// call-back hung up at once with the call-back kept. Muted, the voice
    /// is on now (2026-12-13): the error is said, as unmuted, and the
    /// call-back is carried out at the line's end.
    func testMutedErrorWithACallBackIsSaidThenHangsUp() {
        var call = Self.mutedReplySpeaking()
        call.on(.mindTool(.callBack, reply: call.id))
        call.on(.mindError(reply: call.id))
        XCTAssertEqual(call.announced, .error)
        XCTAssertFalse(call.ended, "the error line first")
        XCTAssertFalse(call.did(.callback(armed: false)))
        let line = call.id
        call.on(.voiceAudible(reply: line))
        call.on(.voiceFinished(reply: line, nodAnswers: false))
        XCTAssertEqual(call.phase, .ended(.callBack))
        XCTAssertTrue(call.armed)
        XCTAssertEqual(call.problems, [])
    }

    /// S4: a mind turn had no deadline.
    func testS4_StalledMindIsGivenUp() {
        var call = Self.thinking()
        call.core.watchdogActs = true
        call.fire(.reply)
        XCTAssertEqual(call.phase, .listening)
        XCTAssertEqual(call.announced, .tooSlow)
        XCTAssertTrue(call.did(.mind(.cancel)))
        XCTAssertEqual(call.problems, [])
        // Muted for a reply, it was a trap: only a press got out. Now it is
        // said, as unmuted, and the call stays muted.
        var muted = Self.mutedReply()
        muted.core.watchdogActs = true
        muted.fire(.reply)
        XCTAssertEqual(muted.phase, .listening)
        XCTAssertEqual(muted.announced, .tooSlow)
        XCTAssertTrue(muted.core.muted)
        XCTAssertNil(muted.core.mutedTurn)
        XCTAssertEqual(muted.problems, [])
    }

    /// Review of 9256af3c, finding 2: the call never had a watchdog, and a
    /// slow first token, a retry or a tool's long answer passes 30 s. In
    /// the call it only counts (and the shadow logs it): a muted reply's
    /// kept question is still answered, and a call-back it armed still
    /// hangs up after its goodbye.
    func testTheWatchdogOnlyCountsInTheCall() {
        var muted = Self.mutedReply()
        XCTAssertFalse(muted.core.watchdogActs)
        let id = muted.id
        muted.on(.mindTool(.callBack, reply: id))
        muted.fire(.reply)
        XCTAssertEqual(muted.effects, [.count(.replyWatchdog)])
        XCTAssertNotNil(muted.core.mutedTurn)
        XCTAssertTrue(muted.armed)
        muted.on(.mindText(reply: id))
        muted.on(.voiceAudible(reply: id))
        muted.on(.mindDone(reply: id))
        muted.on(.voiceFinished(reply: id, nodAnswers: false))
        XCTAssertEqual(muted.phase, .ended(.callBack))
        XCTAssertTrue(muted.armed)
        XCTAssertEqual(muted.problems, [])
    }

    /// S5: a piece the engine never ended kept the reply in progress.
    func testS5_VoiceThatNeverFinishesIsGivenUp() {
        var call = Self.speaking()
        call.core.watchdogActs = true
        call.on(.mindDone(reply: call.id))
        call.fire(.reply)
        XCTAssertEqual(call.phase, .listening)
        XCTAssertFalse(call.did(.mind(.cancel)), "the mind was done")
        XCTAssertEqual(call.problems, [])
    }

    /// S6: a mute that cut the reply left "you cut in" for the first turn
    /// back. A mute cuts nothing now; a pause still drops the cut-in.
    func testS6_MuteOrPauseDoesNotLeaveACutIn() {
        var call = Self.speaking()
        call.on(.press(.mic))
        XCTAssertFalse(call.core.cutInThisTurn)
        call.on(.press(.mic))
        call.hear(0)
        call.on(.turn(Turn(words: 0)))
        XCTAssertNil(call.sent, "a cough after the unmute is no turn")
        XCTAssertEqual(call.problems, [])
        // Cut in by words, then paused before the turn ended.
        var paused = Self.speaking()
        paused.on(.gate(open: true))
        paused.on(.words(Words(inHand: 2, takesTurn: true)))
        XCTAssertTrue(paused.core.cutInThisTurn)
        paused.on(.press(.pause))
        XCTAssertFalse(paused.core.cutInThisTurn)
        paused.on(.press(.pause))
        paused.hear(0)
        paused.on(.turn(Turn(words: 0)))
        XCTAssertNil(paused.sent)
        XCTAssertEqual(paused.problems, [])
    }

    /// S7: an error said aloud kept the reply's mute; talked over, it fired
    /// at the end of the next reply.
    func testS7_ErrorLineTalkedOverDropsTheMute() {
        var call = Self.speaking()
        call.on(.mindTool(.pause, reply: call.id))
        call.on(.mindError(reply: call.id))
        XCTAssertEqual(call.announced, .error)
        call.on(.voiceAudible(reply: call.id))
        call.hear(3)
        call.on(.voiceStopped(talkedOver: true))
        call.on(.turn(Turn(words: 3)))
        XCTAssertNil(call.core.afterSpeaking)
        call.on(.mindText(reply: call.id))
        Self.finish(&call)
        XCTAssertEqual(call.phase, .listening, "the next reply doesn't pause")
        XCTAssertEqual(call.problems, [])
    }

    /// The owner, 2026-12-13: an error line that cuts a goodbye and plays
    /// to its end still carries the hang-up out, as today.
    func testErrorLineLeftToPlayCarriesTheGoodbyeOut() {
        var call = Self.speaking()
        call.on(.mindTool(.callBack, reply: call.id))
        call.on(.mindError(reply: call.id))
        let line = call.id
        call.on(.voiceAudible(reply: line))
        call.on(.voiceFinished(reply: line, nodAnswers: false))
        XCTAssertEqual(call.phase, .ended(.callBack))
        XCTAssertEqual(call.problems, [])
    }

    /// The owner, 2026-12-13, as built in d14fce27: a press during a
    /// call-back's goodbye hangs up, the call-back kept armed
    /// (`VoiceText.pressHangsUpForCallBack`). The pause does it at once;
    /// the mute, being the microphone's alone now, lets the goodbye play
    /// out and hangs up at its end. Words in hand are dropped by both.
    func testAPressDuringAGoodbyeHangsUpForTheCallBack() {
        var pause = Self.goodbye()
        pause.on(.press(.pause))
        XCTAssertFalse(pause.did(.callback(armed: false)))
        XCTAssertTrue(pause.did(.voice(.stop)))
        XCTAssertEqual(pause.phase, .ended(.callBack))
        XCTAssertTrue(pause.armed)
        XCTAssertEqual(pause.problems, [])
        var toggle = Self.goodbye()
        toggle.on(.toggle)
        XCTAssertEqual(toggle.phase, .ended(.callBack))

        var mute = Self.goodbye()
        mute.on(.press(.mic))
        XCTAssertFalse(mute.did(.voice(.stop)))
        XCTAssertFalse(mute.did(.callback(armed: false)))
        XCTAssertEqual(mute.phase, .speaking, "the goodbye plays out")
        XCTAssertEqual(mute.core.afterSpeaking?.action, .callBack)
        Self.finish(&mute)
        XCTAssertEqual(mute.phase, .ended(.callBack))
        XCTAssertTrue(mute.armed)
        XCTAssertEqual(mute.problems, [])
        // Muted, the user saying "no, wait" to the room calls nothing off.
        var room = Self.goodbye()
        room.on(.press(.mic))
        room.on(.turn(Turn(words: 3, overReply: true, refusesCallBack: true)))
        XCTAssertTrue(room.armed)
        XCTAssertEqual(room.core.afterSpeaking?.action, .callBack)
        XCTAssertEqual(room.problems, [])

        for press: VoiceText.QuietButton in [.mic, .pause] {
            var inHand = Self.goodbye()
            inHand.on(.gate(open: true))
            inHand.on(.words(Words(inHand: 2, takesTurn: false)))
            inHand.on(.press(press))
            XCTAssertFalse(inHand.did(.ears(.endTurnNow)), "\(press)")
            XCTAssertNil(inHand.core.mutedTurn, "\(press)")
            if press == .mic { Self.finish(&inHand) }
            XCTAssertEqual(inHand.phase, .ended(.callBack), "\(press)")
            XCTAssertTrue(inHand.armed, "\(press)")
            XCTAssertEqual(inHand.problems, [], "\(press)")
        }
        // Talked over first, with words in hand: the mute keeps the turn,
        // which decides as it ends; not a goodbye, the call-back is called
        // off (8a7a538b) and the turn answered muted.
        var over = Self.goodbye()
        over.on(.gate(open: true))
        over.on(.words(Words(inHand: 4, takesTurn: true)))
        over.on(.voiceStopped(talkedOver: true))
        over.on(.press(.mic))
        XCTAssertEqual(over.core.mutedTurn, .ending)
        XCTAssertTrue(over.armed)
        over.on(.turn(Turn(words: 4)))
        XCTAssertFalse(over.armed)
        guard case .answering = over.core.mutedTurn else { return XCTFail("answered muted") }
        XCTAssertEqual(over.problems, [])
        // A goodbye as the kept turn: hung up, the call-back kept.
        var bye = Self.goodbye()
        bye.on(.gate(open: true))
        bye.on(.words(Words(inHand: 2, takesTurn: true)))
        bye.on(.voiceStopped(talkedOver: true))
        bye.on(.press(.mic))
        bye.on(.turn(Turn(words: 2, goodbye: true)))
        XCTAssertEqual(bye.phase, .ended(.callBack))
        XCTAssertTrue(bye.armed)
        XCTAssertEqual(bye.problems, [])
        // Talked over, then paused: hung up, the call-back kept.
        var overPaused = Self.goodbye()
        overPaused.on(.gate(open: true))
        overPaused.on(.words(Words(inHand: 4, takesTurn: true)))
        overPaused.on(.voiceStopped(talkedOver: true))
        overPaused.on(.press(.pause))
        XCTAssertEqual(overPaused.phase, .ended(.callBack))
        XCTAssertTrue(overPaused.armed)
        XCTAssertEqual(overPaused.problems, [])
    }

    /// a694232c: the turn kept at a mute that isn't one to answer (no
    /// words, fillers, a nod over the reply) starts no reply; it is let
    /// go, the call muted as by any mute.
    func testKeptTurnNotOneToAnswerStartsNoReply_a694232c() {
        for turn in [Turn(words: 0), Turn(words: 2, fillersOnly: true)] {
            var call = Self.awaitingTurn()
            call.on(.turn(turn))
            XCTAssertNil(call.sent, "\(turn)")
            XCTAssertEqual(call.phase, .listening, "\(turn)")
            XCTAssertNil(call.core.mutedTurn, "\(turn)")
            XCTAssertTrue(call.core.muted, "\(turn)")
            XCTAssertEqual(call.problems, [], "\(turn)")
        }
        var nod = Self.speaking()
        nod.on(.gate(open: true))
        nod.on(.words(Words(inHand: 1, takesTurn: false)))
        nod.on(.press(.mic))
        nod.on(.turn(Turn(words: 1, takesTurn: false)))
        XCTAssertNil(nod.sent)
        XCTAssertEqual(nod.phase, .speaking, "the reply nodded at plays on")
        XCTAssertNil(nod.core.mutedTurn)
        XCTAssertTrue(nod.core.muted)
        XCTAssertEqual(nod.problems, [])
    }

    /// a694232c: a mind error while the kept turn is still ending muted
    /// the call at once; it used to leave it thinking. The reply in
    /// progress is the one before the press now, still playing: its error
    /// is said, and the kept turn is still answered.
    func testErrorWhileTheTurnIsKeptIsSaidAndTheTurnAnswered_a694232c() {
        var call = Self.speaking()
        call.on(.gate(open: true))
        call.on(.words(Words(inHand: 2, takesTurn: false)))
        call.on(.press(.mic))
        XCTAssertEqual(call.core.mutedTurn, .ending)
        call.on(.mindError(reply: call.id))
        XCTAssertEqual(call.announced, .error)
        XCTAssertEqual(call.core.mutedTurn, .ending)
        call.on(.turn(Turn(words: 4)))
        XCTAssertEqual(call.sent, .turn(mutedNote: true, trailedOff: false))
        XCTAssertEqual(call.problems, [])
    }

    /// a694232c: the kept turn has its own deadline, so the call always
    /// hears back about it; a second after the listener's own backstop
    /// (review of 9256af3c, finding 3).
    func testKeptTurnHasItsOwnDeadline_a694232c() {
        let call = Self.awaitingTurn()
        XCTAssertEqual(Core.keptTurnLimit, VoiceText.mutedTurnDeadline + 1)
        XCTAssertEqual(call.core.deadlines[.keptTurn] ?? 0, call.now + VoiceText.mutedTurnDeadline + 1, accuracy: 0.001)
    }

    /// Finding 3: slow recognition. The listener's backstop hands the kept
    /// turn on as it is at `mutedTurnDeadline`, measured a moment after
    /// the press; the core's own deadline comes after it, so the kept
    /// words are answered, not dropped by a mute that forgets them.
    func testTheListenersBackstopComesBeforeTheCoresKeptTurnDeadline() {
        var call = Self.awaitingTurn()
        XCTAssertTrue(call.did(.ears(.endTurnNow)))
        let handedOn = call.now + 0.05 + VoiceText.mutedTurnDeadline
        XCTAssertLessThan(handedOn, call.core.deadlines[.keptTurn] ?? 0)
        call.now = handedOn
        call.on(.turn(Turn(words: 5)))
        call.on(.keptTurnEnded)
        guard case .answering = call.core.mutedTurn else { return XCTFail("the kept words are answered") }
        XCTAssertNil(call.core.deadlines[.keptTurn])
        XCTAssertFalse(call.did(.count(.keptTurnLost)))
        XCTAssertEqual(call.problems, [])
    }

    // MARK: - The call's controls, 2026-12-13: muted and paused

    /// Mute is the microphone's alone: the reply under way plays to its
    /// end, and a new one can start (here an update's), all while muted.
    func testMuteKeepsTheVoiceTalking() {
        var call = Self.speaking()
        call.on(.press(.mic))
        XCTAssertFalse(call.did(.voice(.stop)))
        XCTAssertFalse(call.did(.mind(.interrupt)))
        call.on(.mindText(reply: call.id))
        Self.finish(&call)
        XCTAssertEqual(call.phase, .listening)
        XCTAssertTrue(call.core.muted)
        call.on(.update(news: true))
        XCTAssertEqual(call.sent, .update, "news told aloud while muted")
        call.on(.mindText(reply: call.id))
        call.on(.voiceAudible(reply: call.id))
        XCTAssertEqual(call.phase, .speaking)
        Self.finish(&call)
        XCTAssertEqual(call.phase, .listening)
        XCTAssertTrue(call.core.muted)
        XCTAssertEqual(call.problems, [])
        XCTAssertEqual(call.forbidden, [])
    }

    /// Muted, the room can't break in on the voice: no duck, no hold, no
    /// barge-in, whatever is said.
    func testMutedTheRoomTouchesNothing() {
        var call = Self.speaking()
        call.on(.press(.mic))
        call.on(.gate(open: true))
        call.on(.words(Words(inHand: 4, takesTurn: true, stopsUngated: true)))
        call.on(.device(.began))
        call.on(.device(.done))
        call.on(.turn(Turn(words: 4)))
        XCTAssertEqual(call.phase, .speaking)
        XCTAssertNil(call.core.reply?.givingWay)
        XCTAssertNil(call.sent)
        XCTAssertEqual(call.problems, [])
    }

    /// Words said before the press are answered; nothing said after it
    /// reaches the mind (`mutedAt`, `pastMute`, the call's), and the
    /// call stays muted once they are.
    func testMuteAnswersWordsBeforeThePressOnly() {
        var call = Self.awaitingTurn()
        call.on(.words(Words(inHand: 9, takesTurn: true)))
        XCTAssertEqual(call.effects, [], "words after the press are nobody's")
        call.on(.turn(Turn(words: 5)))
        XCTAssertEqual(call.sent, .turn(mutedNote: true, trailedOff: false))
        call.on(.mindText(reply: call.id))
        call.on(.voiceAudible(reply: call.id))
        call.on(.turn(Turn(words: 3)))
        XCTAssertNil(call.sent)
        Self.finish(&call)
        XCTAssertEqual(call.phase, .listening)
        XCTAssertTrue(call.core.muted)
        XCTAssertNil(call.core.mutedTurn)
        XCTAssertEqual(call.problems, [])
    }

    /// Only a press (or a click) unmutes: not the wake phrase, not the
    /// toggle (which pauses), not the end of a reply.
    func testOnlyAPressUnmutes() {
        var call = Self.muted()
        call.on(.words(Words(inHand: 2, wakes: true)))
        call.on(.turn(Turn(words: 2, wakes: true, restAfterWake: false)))
        XCTAssertTrue(call.core.muted, "the wake phrase doesn't unmute")
        call.on(.toggle)
        XCTAssertTrue(call.core.muted)
        XCTAssertEqual(call.phase, .paused)
        call.on(.toggle)
        XCTAssertTrue(call.core.muted)
        XCTAssertEqual(call.phase, .listening)
        call.on(.press(.mic))
        XCTAssertFalse(call.core.muted)
        XCTAssertEqual(call.problems, [])
    }

    /// The pause stops the voice at once and keeps the reply; the mind is
    /// not interrupted and writes on, and the press plays it from the cut
    /// sentence (the speaker's `suspend`), the rest after it.
    func testPauseHoldsTheReplyAndTheMindWritesOn() {
        var call = Self.speaking()
        let id = call.id
        call.on(.press(.pause))
        XCTAssertEqual(call.effects.filter { if case .voice = $0 { true } else { false } }, [.voice(.suspend)])
        XCTAssertFalse(call.did(.mind(.interrupt)))
        XCTAssertFalse(call.did(.mind(.cancel)))
        call.on(.mindText(reply: id))
        call.on(.mindText(reply: id))
        call.on(.mindDone(reply: id))
        XCTAssertTrue(call.did(.voice(.finishReply(id))))
        XCTAssertEqual(call.phase, .paused)
        call.on(.press(.pause))
        XCTAssertTrue(call.did(.voice(.unsuspend)))
        XCTAssertEqual(call.step.calls, [.resume(how: .click, held: .plays)])
        call.on(.voiceAudible(reply: id))
        call.on(.voiceFinished(reply: id, nodAnswers: false))
        XCTAssertEqual(call.phase, .listening)
        XCTAssertEqual(call.problems, [])
        XCTAssertEqual(call.forbidden, [])
    }

    /// Paused, the microphone hears only the wake phrase: no turn, no
    /// speculation, no barge-in, no hold.
    func testPausedHearsOnlyTheWakePhrase() {
        var call = Self.pausedHolding()
        call.on(.gate(open: true))
        call.on(.words(Words(inHand: 5, takesTurn: true, stopsUngated: true)))
        call.on(.speculate)
        call.on(.turn(Turn(words: 5)))
        XCTAssertEqual(call.phase, .paused)
        XCTAssertNil(call.sent)
        XCTAssertFalse(call.core.reply?.speculative ?? false)
        XCTAssertEqual(call.problems, [])
    }

    /// "Hey Claude" alone resumes: a held reply plays on, or, nothing held,
    /// the ready chime. It no longer says "I'm here".
    func testHeyClaudeAloneResumes() {
        var held = Self.pausedHolding()
        held.on(.turn(Turn(words: 2, wakes: true, restAfterWake: false)))
        XCTAssertEqual(held.phase, .thinking)
        XCTAssertTrue(held.did(.voice(.unsuspend)))
        XCTAssertNil(held.sent)
        var none = Self.paused()
        none.on(.turn(Turn(words: 2, wakes: true, restAfterWake: false)))
        XCTAssertEqual(none.phase, .listening)
        XCTAssertTrue(none.did(.voice(.chime)))
        XCTAssertNil(none.announced, "no \"I'm here\"")
        XCTAssertNil(none.sent)
        XCTAssertEqual(held.problems + none.problems, [])
        XCTAssertEqual(held.forbidden + none.forbidden, [])
    }

    /// "Hey Claude" with more words is a new turn: the held reply is
    /// dropped and the mind told where it was cut, as when talked over.
    func testHeyClaudeWithMoreIsANewTurn() {
        var call = Self.pausedHolding()
        let held = call.id
        call.on(.turn(Turn(words: 6, wakes: true)))
        XCTAssertTrue(call.did(.voice(.stop)))
        XCTAssertTrue(call.did(.mind(.interrupt)))
        XCTAssertEqual(call.sent, .wakeTurn)
        XCTAssertNotEqual(call.id, held)
        XCTAssertEqual(call.step.calls, [.resume(how: .voice, held: .dropped)])
        XCTAssertEqual(call.problems, [])
        XCTAssertEqual(call.forbidden, [])
    }

    /// "Hey Claude, ..." with nothing held is a turn and nothing else: no
    /// interruption told to the mind (review of 35c9a012: the call told it
    /// one, of a reply of no words, ahead of the turn).
    func testHeyClaudeWithMoreAndNothingHeldIsATurnOnly() {
        var call = Self.paused()
        call.on(.turn(Turn(words: 6, wakes: true)))
        XCTAssertEqual(call.step.calls, [.resume(how: .voice, held: .turn)])
        XCTAssertFalse(call.did(.mind(.interrupt)))
        XCTAssertFalse(call.did(.voice(.chime)))
        XCTAssertEqual(call.sent, .wakeTurn)
        XCTAssertEqual(call.problems, [])
        XCTAssertEqual(call.forbidden, [])
    }

    /// The mind failing while paused over its reply: what it wrote is all
    /// of it, the voice is told so (`finishReply`, which the call now does
    /// for a reply it holds), and on the resume it plays and finishes.
    /// The call used to wait on `replyEntry`, nil for the whole reply, and
    /// stayed on Speaking (review of 35c9a012).
    func testAMindErrorWhilePausedFinishesTheHeldReplyOnTheResume() {
        var call = Self.pausedHolding()
        let id = call.id
        call.on(.mindError(reply: id))
        XCTAssertTrue(call.did(.voice(.finishReply(id))))
        XCTAssertNil(call.announced, "shown, not said")
        call.on(.press(.pause))
        XCTAssertEqual(call.step.calls, [.resume(how: .click, held: .plays)])
        call.on(.voiceAudible(reply: id))
        call.on(.voiceFinished(reply: id, nodAnswers: false))
        XCTAssertEqual(call.phase, .listening)
        XCTAssertNil(call.core.reply)
        XCTAssertEqual(call.problems, [])
    }

    /// Muted with words in hand over the voice, which dipped for them: a
    /// kept turn that isn't answered plays the voice on, and while muted
    /// the room's sound holds it down no longer (review of 35c9a012).
    func testAKeptTurnNotAnsweredPlaysTheVoiceOn() {
        var call = Self.speaking()
        call.on(.gate(open: true))
        XCTAssertTrue(call.did(.voice(.duck)))
        call.on(.words(Words(inHand: 4)))
        call.on(.press(.mic))
        XCTAssertEqual(call.step.calls, [.mute(keepingTurn: true)])
        // Never handed on: let go.
        call.on(.keptTurnEnded)
        XCTAssertNil(call.core.mutedTurn)
        XCTAssertTrue(call.did(.voice(.resume)))
        XCTAssertNil(call.core.reply?.givingWay)
        XCTAssertEqual(call.problems, [])
        XCTAssertEqual(call.forbidden, [])

        // The room still loud at the giving-up time, the kept turn still
        // ending: the voice plays on, not held for the room.
        var loud = Self.speaking()
        loud.on(.gate(open: true))
        loud.on(.words(Words(inHand: 4)))
        loud.on(.press(.mic))
        loud.fire(.confirm)
        XCTAssertTrue(loud.did(.voice(.resume)))
        XCTAssertNil(loud.core.deadlines.confirm)
        XCTAssertEqual(loud.problems, [])
    }

    /// News while paused is held and shown waiting; told on the resume,
    /// after the held reply.
    func testNewsWhilePausedIsToldOnTheResumeAfterTheHeldReply() {
        var call = Self.pausedHolding()
        let id = call.id
        call.on(.update(news: true))
        call.on(.update(news: true))
        XCTAssertTrue(call.core.newsWaiting)
        XCTAssertNil(call.sent)
        call.on(.mindDone(reply: id))
        call.on(.press(.pause))
        XCTAssertNil(call.sent, "the held reply first")
        XCTAssertFalse(call.core.newsWaiting)
        call.on(.voiceAudible(reply: id))
        // Past the time the last turn's words could still come.
        call.now += 2
        call.on(.voiceFinished(reply: id, nodAnswers: false))
        XCTAssertEqual(call.sent, .update)
        XCTAssertEqual(call.core.pendingUpdates, 0)
        XCTAssertEqual(call.problems, [])
    }

    /// The pause tool: the call pauses once its reply has been spoken.
    func testThePauseToolPausesAfterItsReply() {
        var call = Self.speaking()
        call.on(.mindTool(.pause, reply: call.id))
        XCTAssertEqual(call.phase, .speaking)
        Self.finish(&call)
        XCTAssertEqual(call.phase, .paused)
        XCTAssertNil(call.core.reply)
        XCTAssertEqual(call.step.calls, [.pause(noted: true, holds: false)])
        call.on(.press(.pause))
        XCTAssertTrue(call.did(.voice(.chime)))
        XCTAssertEqual(call.problems, [])
    }

    /// Muted and paused at once: only a press resumes, and the call is
    /// still muted after.
    func testMutedAndPausedOnlyAPressResumes() {
        var call = Self.pausedHolding()
        call.on(.press(.mic))
        XCTAssertTrue(call.core.muted)
        call.on(.words(Words(inHand: 2, wakes: true)))
        call.on(.turn(Turn(words: 2, wakes: true, restAfterWake: false)))
        XCTAssertEqual(call.phase, .paused)
        call.on(.press(.pause))
        XCTAssertEqual(call.phase, .thinking)
        XCTAssertTrue(call.core.muted)
        XCTAssertEqual(call.problems, [])
    }

    // MARK: - The call that had trouble hanging up (2026-12-13, 23:04)

    /// The owner's call: a call-back asked for, an old answer of the
    /// session's found as the reply began, the goodbye said, and the mind
    /// looping on `stay_quiet` behind it. The first `stay_quiet` finishes
    /// the voice (the core's `finishReply`, as the call does), and its
    /// finish hangs up once, the call-back kept, the old answer untold in
    /// the call (the call hands it to the call-back: `untoldAtHangUp`),
    /// and no difference adopted.
    func testACallBacksGoodbyeHangsUpWithTheMindStillBusy() {
        var call = Self.listening()
        call.hear(4)
        call.on(.turn(Turn(words: 4)))
        let id = call.id
        call.on(.update(news: true))
        XCTAssertNil(call.sent, "held behind the reply")
        call.on(.mindText(reply: id))
        call.on(.mindTool(.callBack, reply: id))
        XCTAssertTrue(call.armed)
        call.on(.voiceAudible(reply: id))
        call.on(.mindTool(.stayQuiet, reply: id))
        XCTAssertTrue(call.did(.voice(.finishReply(id))))
        // A second in the same reply changes nothing.
        call.on(.mindTool(.stayQuiet, reply: id))
        XCTAssertEqual(call.effects, [])
        let saidAt = call.now + 1.2
        call.on(.voiceFinished(reply: id, nodAnswers: false), after: 1.2)
        XCTAssertEqual(call.phase, .ended(.callBack))
        XCTAssertEqual(call.now - saidAt, 0, accuracy: 0.001)
        XCTAssertTrue(call.armed)
        XCTAssertEqual(call.step.calls, [.hangUpForCallBack(by: .tool)])
        XCTAssertFalse(call.did(.count(.adopted(.voiceFinished))), "the mind still busy is no difference")
        XCTAssertFalse(call.effects.contains { if case .send = $0 { true } else { false } }, "not said into the goodbye")
        XCTAssertEqual(call.problems, [])
        XCTAssertEqual(call.forbidden, [])
    }

    /// A call-back's goodbye said whole, the mind still busy behind it, and
    /// words over it as it ends: set aside for the turn (`whole`), which
    /// decides as it ends.
    static func goodbyeHeardWholeTalkedOver(_ words: Int = 1) -> Call {
        var call = Self.listening()
        call.hear(4)
        call.on(.turn(Turn(words: 4)))
        call.on(.update(news: true))
        call.on(.mindText(reply: call.id))
        call.on(.mindTool(.callBack, reply: call.id))
        call.on(.voiceAudible(reply: call.id))
        call.on(.gate(open: true), after: 1.2)
        call.on(.words(Words(inHand: words, takesTurn: true)))
        call.on(.voiceStopped(talkedOver: true, whole: true))
        call.on(.gate(open: false), after: 0.4)
        return call
    }

    /// "Okay" as the goodbye ends (the 23:04 call, end to end): hung up at
    /// the turn's end, the call-back kept, once.
    func testAnAcknowledgementAfterAGoodbyeSaidWholeHangsUp() {
        var call = Self.goodbyeHeardWholeTalkedOver()
        XCTAssertTrue(call.armed, "set aside, not called off")
        XCTAssertFalse(call.ended, "not on the words: the turn decides")
        XCTAssertEqual(call.core.view(callBackArmed: call.armed).owed, .callBack)
        let spokeAt = call.now
        call.on(.turn(Turn(words: 1, takesTurn: false)), after: 0.6)
        XCTAssertEqual(call.phase, .ended(.callBack))
        XCTAssertLessThan(call.now - spokeAt, 1.5)
        XCTAssertTrue(call.armed)
        XCTAssertEqual(call.step.calls.filter { if case .hangUpForCallBack = $0 { true } else { false } }.count, 1)
        XCTAssertEqual(call.problems, [])
        XCTAssertEqual(call.forbidden, [])
        // A filler, or no words, the same.
        for turn in [Turn(words: 1, fillersOnly: true), Turn(words: 0)] {
            var other = Self.goodbyeHeardWholeTalkedOver()
            other.on(.turn(turn))
            XCTAssertEqual(other.phase, .ended(.callBack))
            XCTAssertTrue(other.armed)
        }
        // Its words dropped without a turn: it played out.
        var dropped = Self.goodbyeHeardWholeTalkedOver()
        dropped.on(.turn(Turn(words: 1, echo: true)))
        XCTAssertEqual(dropped.phase, .ended(.callBack))
        XCTAssertTrue(dropped.armed)
        XCTAssertEqual(dropped.problems, [])
    }

    func testAGoodbyeAfterAGoodbyeSaidWholeHangsUp() {
        var call = Self.goodbyeHeardWholeTalkedOver(2)
        call.on(.turn(Turn(words: 2, goodbye: true)))
        XCTAssertEqual(call.phase, .ended(.callBack))
        XCTAssertEqual(call.step.calls, [.hangUpForCallBack(by: .goodbyeOverGoodbye)])
        XCTAssertTrue(call.armed)
        XCTAssertEqual(call.problems, [])
    }

    /// "Wait, one more thing, what about X?": the call-back is called off
    /// and the call goes on with the question.
    func testAQuestionAfterAGoodbyeSaidWholeKeepsTheCall() {
        var call = Self.goodbyeHeardWholeTalkedOver(6)
        call.on(.turn(Turn(words: 6)))
        XCTAssertFalse(call.ended)
        XCTAssertFalse(call.armed)
        XCTAssertEqual(call.sent, .turn(mutedNote: false, trailedOff: false))
        XCTAssertTrue(call.step.calls.contains(.callOff(.callBack, talkedOver: true)))
        XCTAssertEqual(call.problems, [])
        XCTAssertEqual(call.forbidden, [])
    }

    /// "Actually, don't call me back": off for good, and the call stays.
    func testARefusalAfterAGoodbyeSaidWholeCancelsTheCallBack() {
        var call = Self.goodbyeHeardWholeTalkedOver(5)
        call.on(.turn(Turn(words: 5, refusesCallBack: true)))
        XCTAssertFalse(call.ended)
        XCTAssertFalse(call.armed)
        XCTAssertTrue(call.step.calls.contains(.cancelCallBack))
        XCTAssertNil(call.core.callBackNet, "no safety net")
        XCTAssertEqual(call.problems, [])
        // Not whole, a nod called it off as before.
        var notWhole = Self.goodbyeTalkedOver()
        notWhole.on(.turn(Turn(words: 1, takesTurn: false)))
        XCTAssertFalse(notWhole.ended)
        XCTAssertFalse(notWhole.armed)
        XCTAssertTrue(VoiceText.goodbyeHeardWhole(unsaid: "", unspoken: " ", callBackOwed: true))
        XCTAssertFalse(VoiceText.goodbyeHeardWhole(unsaid: "bye for now", unspoken: "", callBackOwed: true))
        XCTAssertFalse(VoiceText.goodbyeHeardWhole(unsaid: "", unspoken: "Talk soon.", callBackOwed: true))
        XCTAssertFalse(VoiceText.goodbyeHeardWhole(unsaid: "", unspoken: "", callBackOwed: false))
    }

    /// An answer queued long before the call-back was armed and untold at
    /// its hang-up rings with it: handed on as coming at the hang-up. As it
    /// was, it counted from when it was queued, and the call-back stayed
    /// waiting for a next answer.
    func testNewsUntoldAtTheCallBacksHangUpRingsWithIt() {
        let queued = Date(timeIntervalSince1970: 1000)
        let armed = queued.addingTimeInterval(VoiceText.callbackAnswerSlack + 5)
        let hangUp = armed.addingTimeInterval(3)
        XCTAssertEqual(VoiceText.callBackAtEnd(armedSince: armed, untoldNewsAt: queued), .stays, "the bug")
        let at = VoiceText.untoldNewsAtHangUp(armedSince: armed, hangUpAt: hangUp)
        XCTAssertEqual(at, hangUp)
        XCTAssertEqual(VoiceText.callBackAtEnd(armedSince: armed, untoldNewsAt: at), .ringsWithNews)
        XCTAssertNil(VoiceText.untoldNewsAtHangUp(armedSince: nil, hangUpAt: hangUp))
    }

    /// The mind asking for the call-back again in the same reply changes
    /// nothing: it disarmed and armed it at the same instant (23:04:09).
    func testTheSameReplyAskingForTheCallBackAgainChangesNothing() {
        var call = Self.goodbye()
        call.on(.mindTool(.callBack, reply: call.id))
        XCTAssertEqual(call.effects, [])
        XCTAssertEqual(call.step.calls, [])
        XCTAssertTrue(call.armed)
        XCTAssertEqual(call.problems, [])
    }

    /// Talked over, the call-back is still owed in the core's view until
    /// the turn decides, as in the call's (`core: differs after-speaking
    /// core=none call=call-back after=voice-stopped`).
    func testATalkedOverGoodbyeIsStillOwedInTheView() {
        let call = Self.goodbyeTalkedOver()
        XCTAssertNil(call.core.afterSpeaking)
        XCTAssertEqual(call.core.view(callBackArmed: call.armed).owed, .callBack)
    }

    // MARK: - Old behaviours now deliberately different (2026-12-13)

    /// Was: the mute stopped the voice and interrupted the mind.
    func testWasMuteStoppedTheVoice() {
        for start in [Self.thinking(), Self.speaking()] {
            var call = start
            call.on(.press(.mic))
            XCTAssertFalse(call.did(.voice(.stop)))
            XCTAssertFalse(call.did(.mind(.interrupt)))
            XCTAssertNotNil(call.core.reply)
            XCTAssertEqual(call.problems, [])
        }
    }

    /// Was: "Hey Claude" unmuted. Now only the pause listens for it.
    func testWasTheWakePhraseUnmuted() {
        var call = Self.muted()
        call.on(.words(Words(inHand: 2, wakes: true)))
        XCTAssertTrue(call.core.muted)
        XCTAssertFalse(call.core.wokeThisTurn)
    }

    /// Was: an update woke the sleeping call, and was held while muted.
    /// Now it is held while paused and told at once while muted.
    func testWasAnUpdateWokeTheCallOrWaitedOnTheMute() {
        var paused = Self.paused()
        paused.on(.update(news: true))
        XCTAssertEqual(paused.phase, .paused)
        XCTAssertNil(paused.sent)
        var muted = Self.muted()
        muted.on(.update(news: true))
        XCTAssertEqual(muted.sent, .update)
    }

    /// Was: waking said "I'm here". Now a resume with nothing held plays
    /// the ready chime, by press or by voice.
    func testWasWakingSaidImHere() {
        var press = Self.paused()
        press.on(.press(.pause))
        XCTAssertNil(press.announced)
        XCTAssertTrue(press.did(.voice(.chime)))
    }

    /// Was: the sleep tool muted the call after its reply. Now it pauses.
    func testWasTheSleepToolMuted() {
        var call = Self.speaking()
        call.on(.mindTool(.pause, reply: call.id))
        Self.finish(&call)
        XCTAssertEqual(call.phase, .paused)
        XCTAssertFalse(call.core.muted)
    }

    /// Was: the kept turn's reply ended in the quiet (muted for a reply,
    /// then muted). Now the call simply stays muted: there was no other
    /// state to go to.
    func testWasTheKeptTurnsReplyEndedInTheQuiet() {
        var call = Self.mutedReplySpeaking()
        Self.finish(&call)
        XCTAssertEqual(call.phase, .listening)
        XCTAssertTrue(call.core.muted)
        XCTAssertEqual(call.step.calls, [])
    }

    /// Was: the pause (the moon) dropped the reply and interrupted the
    /// mind. Now it holds it.
    func testWasThePauseDroppedTheReply() {
        var call = Self.speaking()
        call.on(.press(.pause))
        XCTAssertNotNil(call.core.reply)
        XCTAssertFalse(call.did(.mind(.interrupt)))
        XCTAssertFalse(call.did(.voice(.stop)))
    }

    // MARK: - Random sequences

    /// Random calls, each a script of the person's, the room's, the
    /// device's and the sessions' doings, played against a small world
    /// that answers the core's effects as the mind, the voice and the
    /// listener would: late results of interrupted turns included, a mind
    /// that hangs, a voice that never finishes, a kept turn never handed
    /// on. After every event the invariants are checked; after the script,
    /// the world goes quiet but for what it always delivers (results,
    /// finishes, deadlines) and the call must come to rest.
    // MARK: - A call-back armed before the call (owner, 2026-12-13)

    /// The owner starts a call on a session whose call-back is armed: it
    /// stays armed while the agent works, through the call's end.
    func testACallBackFromBeforeStaysWhileTheAgentWorks() {
        var call = Call(callBackArmed: true)
        call.on(.connected)
        call.hear(3)
        call.on(.turn(Turn(words: 3)))
        call.on(.hangUp)
        XCTAssertTrue(call.ended)
        XCTAssertTrue(call.core.callBackFromBefore)
        XCTAssertEqual(call.problems, [])
    }

    /// The call tells the session's news: the call-back is used up, and
    /// work the agent starts after it has none.
    func testACallBackFromBeforeIsUsedUpOnceItsNewsIsTold() {
        var call = Call(callBackArmed: true)
        call.on(.connected)
        call.on(.update(news: true))
        XCTAssertEqual(call.sent, .update)
        XCTAssertFalse(call.core.callBackFromBefore)
        call.on(.hangUp)
        XCTAssertFalse(call.core.callBackFromBefore)
    }

    /// The news came and was held (paused) when the call ended: untold, so
    /// the call-back stays and rings with it.
    func testNewsUntoldAtTheEndKeepsTheCallBack() {
        var call = Call(callBackArmed: true)
        call.on(.connected)
        call.on(.press(.pause))
        call.on(.update(news: true))
        XCTAssertNil(call.sent)
        call.on(.hangUp)
        XCTAssertTrue(call.core.callBackFromBefore)
        XCTAssertFalse(call.core.newsPending)
    }

    /// Another session's call waiting, told, isn't this session's news.
    func testAnotherSessionsUpdateLeavesTheCallBack() {
        var call = Call(callBackArmed: true)
        call.on(.connected)
        call.on(.update(news: false))
        XCTAssertEqual(call.sent, .update)
        XCTAssertTrue(call.core.callBackFromBefore)
    }

    /// The mind arms its own call-back over the one from before, and the
    /// owner talks over the goodbye: the one from before is armed again
    /// (decided 2026-12-13), not lost with the mind's.
    func testCallingOffTheMindsCallBackPutsBackTheOneFromBefore() {
        var call = Call(callBackArmed: true)
        call.on(.connected)
        call.hear(3)
        call.on(.turn(Turn(words: 3)))
        call.on(.mindText(reply: call.id))
        call.on(.voiceAudible(reply: call.id))
        call.on(.mindTool(.callBack, reply: call.id))
        XCTAssertFalse(call.core.callBackFromBefore)
        XCTAssertTrue(call.core.callBackSetAside)
        call.on(.mindDone(reply: call.id))
        call.on(.gate(open: true))
        call.on(.words(Words(inHand: 3, takesTurn: true)))
        call.on(.voiceStopped(talkedOver: true))
        call.on(.gate(open: false))
        call.on(.turn(Turn(words: 3)))
        XCTAssertTrue(call.did(.callback(armed: false)))
        XCTAssertTrue(call.core.callBackFromBefore)
        XCTAssertFalse(call.core.callBackSetAside)
        XCTAssertTrue(call.core.view(callBackArmed: call.armed).callBackArmed)
        call.on(.hangUp)
        XCTAssertTrue(call.core.callBackFromBefore)
        XCTAssertEqual(call.problems, [])
    }

    /// Second review of 609aadc6: "don't call me back" over the goodbye put
    /// back the call-back armed before the call, which then rang. A
    /// refusal cancels every call-back of the session, that one too.
    func testARefusalCancelsTheCallBackFromBeforeToo() {
        var call = Call(callBackArmed: true)
        call.on(.connected)
        call.hear(3)
        call.on(.turn(Turn(words: 3)))
        call.on(.mindText(reply: call.id))
        call.on(.voiceAudible(reply: call.id))
        call.on(.mindTool(.callBack, reply: call.id))
        call.on(.mindDone(reply: call.id))
        call.on(.gate(open: true))
        call.on(.words(Words(inHand: 3, takesTurn: true)))
        call.on(.voiceStopped(talkedOver: true))
        call.on(.gate(open: false))
        call.on(.turn(Turn(words: 2, refusesCallBack: true)))
        XCTAssertFalse(call.core.callBackFromBefore)
        XCTAssertFalse(call.core.callBackSetAside)
        XCTAssertNil(call.core.callBackNet)
        XCTAssertEqual(call.step.calls, [.callOff(.callBack, talkedOver: true), .disarmCallBack, .cancelCallBack])
        XCTAssertFalse(call.core.view(callBackArmed: false).callBackArmed)
        call.on(.mindTool(.endCall, reply: call.id))
        XCTAssertEqual(call.phase, .ended(.tool))
        XCTAssertFalse(call.core.callBackFromBefore)
        XCTAssertEqual(call.problems, [])
        XCTAssertEqual(call.forbidden, [])

        // Said with nothing at stake, before the call-back's goodbye: the
        // one from before goes all the same.
        var early = Call(callBackArmed: true)
        early.on(.connected)
        early.hear(5)
        early.on(.turn(Turn(words: 5, refusesCallBack: true)))
        XCTAssertFalse(early.core.callBackFromBefore)
        XCTAssertTrue(early.step.calls.contains(.cancelCallBack))
        XCTAssertEqual(early.problems, [])
    }

    /// The news came during the goodbye and the owner talked over it: the
    /// one from before is back, and then used up as the news is told.
    func testThePutBackCallBackIsUsedUpByTheNewsToldAfter() {
        var call = Call(callBackArmed: true)
        call.on(.connected)
        call.hear(3)
        call.on(.turn(Turn(words: 3)))
        call.on(.mindText(reply: call.id))
        call.on(.voiceAudible(reply: call.id))
        call.on(.mindTool(.callBack, reply: call.id))
        call.on(.update(news: true))
        XCTAssertNil(call.sent, "held over the goodbye")
        call.on(.gate(open: true))
        call.on(.words(Words(inHand: 3, takesTurn: true)))
        call.on(.voiceStopped(talkedOver: true))
        call.on(.gate(open: false))
        call.on(.turn(Turn(words: 3)))
        XCTAssertTrue(call.core.callBackFromBefore, "put back")
        call.on(.mindText(reply: call.id))
        call.on(.mindDone(reply: call.id))
        call.on(.voiceAudible(reply: call.id))
        call.on(.voiceFinished(reply: call.id, nodAnswers: false))
        // Told once words may no longer come.
        if call.core.deadlines.updateRetry != nil { call.fire(.updateRetry) }
        XCTAssertEqual(call.sent, .update)
        XCTAssertFalse(call.core.callBackFromBefore, "used up by the news told")
        XCTAssertEqual(call.problems, [])
    }

    /// The mind's call-back with none from before: called off, nothing is
    /// armed, as ever.
    func testCallingOffWithNoneFromBeforeLeavesNone() {
        var call = Self.speaking()
        call.on(.mindTool(.callBack, reply: call.id))
        XCTAssertFalse(call.core.callBackSetAside)
        call.on(.mindDone(reply: call.id))
        call.on(.gate(open: true))
        call.on(.words(Words(inHand: 3, takesTurn: true)))
        call.on(.voiceStopped(talkedOver: true))
        call.on(.gate(open: false))
        call.on(.turn(Turn(words: 3)))
        XCTAssertFalse(call.core.callBackFromBefore)
        XCTAssertFalse(call.core.view(callBackArmed: call.armed).callBackArmed)
    }

    /// Words heard while a reply is held take it back as the call judges
    /// them, on the words without the voice's echo
    /// (`VoiceText.takesTurnBack`): words in hand that were all echo don't
    /// (2026-12-13 review: the core took any words in hand).
    func testOnlyWordsTheCallTakesBackTakeAHeldReplyBack() {
        var held = Self.thinking()
        held.on(.gate(open: true))
        var echo = held
        echo.on(.words(Words(inHand: 2, takesBack: false)))
        XCTAssertEqual(echo.phase, .thinking)
        XCTAssertFalse(echo.did(.mind(.dropReply)))
        held.on(.words(Words(inHand: 2, takesBack: true)))
        XCTAssertEqual(held.phase, .listening)
        XCTAssertTrue(held.did(.mind(.dropReply)))
    }

    /// 2026-12-13 call: the call's own judgement played a held reply a few
    /// milliseconds before the core's confirm deadline. The voice's audible
    /// came while the core still held it and was dropped, and the core
    /// stayed thinking while the voice spoke. Kept, it speaks once the
    /// core's judgement plays it.
    func testAnAudibleBeforeTheCoresConfirmSpeaksWhenItPlays() {
        var call = Self.thinking()
        let id = call.id
        call.on(.mindText(reply: id))
        call.on(.mindDone(reply: id))
        call.on(.gate(open: true))
        call.on(.gate(open: false))
        XCTAssertTrue(call.core.reply?.isHeld == true)
        call.on(.voiceAudible(reply: id))
        XCTAssertEqual(call.phase, .thinking, "held: not yet")
        call.fire(.confirm)
        XCTAssertTrue(call.did(.voice(.release)))
        XCTAssertEqual(call.phase, .speaking)
        XCTAssertNotNil(call.core.deadlines.reply)
        call.on(.voiceFinished(reply: id, nodAnswers: false))
        XCTAssertEqual(call.phase, .listening)
        XCTAssertEqual(call.problems, [])
    }

    /// Words take the held reply back though it had sounded: the core
    /// stops it, and a call that played it on differs, as it should.
    func testAnAudibleWhileHeldDoesNotOutlastATakeBack() {
        var call = Self.thinking()
        let id = call.id
        call.on(.gate(open: true))
        call.on(.voiceAudible(reply: id))
        call.on(.words(Words(inHand: 2)))
        XCTAssertEqual(call.phase, .listening)
        XCTAssertTrue(call.did(.mind(.dropReply)))
        XCTAssertEqual(call.problems, [])
    }

    func testRandomSequences() {
        let environment = ProcessInfo.processInfo.environment
        if let one = environment["VOICE_CORE_SEED"].flatMap(UInt64.init) {
            let run = Sim.run(Sim.script(seed: one), trace: true)
            print(run.trace.joined(separator: "\n"))
            if let failure = run.failure { XCTFail("seed \(one): \(failure)") }
            return
        }
        let count = environment["VOICE_CORE_SEQUENCES"].flatMap(Int.init) ?? 20_000
        let first = environment["VOICE_CORE_FIRST_SEED"].flatMap(UInt64.init) ?? 1
        let started = Date()
        var stats = Sim.Stats()
        for seed in first..<first + UInt64(count) {
            let script = Sim.script(seed: seed)
            let run = Sim.run(script)
            stats.add(run)
            guard let failure = run.failure else { continue }
            let shrunk = Sim.shrink(script, failure: failure)
            let replay = Sim.run(shrunk, trace: true)
            print("voice core: seed \(seed) failed: \(failure)")
            print("voice core: shrunk to \(shrunk.acts.count) of \(script.acts.count) acts:")
            print(replay.trace.joined(separator: "\n"))
            return XCTFail("seed \(seed): \(failure), \(shrunk.acts.count) acts after shrinking (VOICE_CORE_SEED=\(seed) replays it)")
        }
        print("voice core: \(count) sequences from seed \(first) in \(String(format: "%.2f", Date().timeIntervalSince(started))) s, \(stats)")
        // The controls' situations are reached, each by some sequences, and
        // the call comes to rest paused as well as muted.
        guard count >= 10_000 else { return }
        for situation in ["muted over a reply", "muted and paused", "paused holding a reply",
                          "resumed, the held reply plays", "resumed by the phrase, the held reply dropped",
                          "resumed, the chime", "news waiting while paused", "the pause tool carried out",
                          "a pause during the call-back's goodbye", "a mute during the call-back's goodbye",
                          "a guess that stood stopped the voice", "a guess's final stopped the voice",
                          "the voice played on after a guess"] {
            XCTAssertGreaterThan(stats.reached[situation] ?? 0, 0, situation)
        }
        XCTAssertGreaterThan(stats.ends["paused"] ?? 0, 0)
    }

    /// The random sequences' world, and the shrinking.
    enum Sim {
        struct Rng {
            var state: UInt64
            init(_ seed: UInt64) { state = seed }
            mutating func next() -> UInt64 {
                state &+= 0x9E37_79B9_7F4A_7C15
                var z = state
                z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
                z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
                return z ^ (z >> 31)
            }
            mutating func unit() -> Double { Double(next() >> 11) / Double(UInt64(1) << 53) }
            mutating func between(_ low: Double, _ high: Double) -> Double { low + (high - low) * unit() }
            mutating func chance(_ p: Double) -> Bool { unit() < p }
            mutating func int(_ range: ClosedRange<Int>) -> Int {
                range.lowerBound + Int(next() % UInt64(range.count))
            }
        }

        /// What the script can do: the person, the room, a device, the
        /// sessions, the mind's process. Everything else is the world's
        /// answer to the core.
        enum Act: Equatable {
            case press(VoiceText.QuietButton), toggle, answer, hangUp, cardReplaced
            case gate(open: Bool)
            case words(add: Int, echo: Bool, takesTurn: Bool, wakes: Bool, keeps: Bool, ungated: Bool, final: Bool)
            case turn(Turn)
            case speculate
            case device(fails: Bool)
            case update(news: Bool)
            case mindGone
        }

        struct Timed: Equatable {
            var at: Double
            var act: Act
        }

        struct Script: Equatable {
            var seed: UInt64
            var ringing: Bool
            var acts: [Timed]
        }

        static let maxActs = 40
        /// The script's part of a sequence ends at this many events, the
        /// world's answers counted.
        static let activeEvents = 60
        /// How long the world is left to settle.
        static let drain = 180.0

        static func script(seed: UInt64) -> Script {
            var rng = Rng(seed)
            let ringing = rng.chance(0.25)
            let count = rng.int(1...maxActs)
            let pace = rng.between(0.1, 1.5)
            var at = 0.0
            var acts: [Timed] = []
            for _ in 0..<count {
                at += -log(1 - rng.unit()) * pace
                acts.append(Timed(at: at, act: act(&rng)))
            }
            return Script(seed: seed, ringing: ringing, acts: acts)
        }

        static func act(_ rng: inout Rng) -> Act {
            let r = rng.unit()
            switch r {
            case ..<0.14: return .gate(open: true)
            case ..<0.27: return .gate(open: false)
            case ..<0.46:
                return .words(add: rng.int(0...4), echo: rng.chance(0.1), takesTurn: rng.chance(0.5),
                              wakes: rng.chance(0.15), keeps: rng.chance(0.7), ungated: rng.chance(0.2),
                              final: rng.chance(0.6))
            case ..<0.60:
                return .turn(Turn(words: 0, echo: rng.chance(0.08), fillersOnly: rng.chance(0.1),
                                  takesTurn: rng.chance(0.7), late: rng.chance(0.15), wakes: rng.chance(0.25),
                                  restAfterWake: rng.chance(0.6), matchesSpeculation: rng.chance(0.5),
                                  trailedOff: rng.chance(0.05)))
            case ..<0.65: return .speculate
            case ..<0.71: return .press(.mic)
            case ..<0.745: return .press(.pause)
            case ..<0.765: return .toggle
            case ..<0.772: return .hangUp
            case ..<0.80: return .answer
            case ..<0.803: return .cardReplaced
            case ..<0.83: return .device(fails: rng.chance(0.15))
            case ..<0.90: return .update(news: rng.chance(0.8))
            case ..<0.906: return .mindGone
            default: return .gate(open: rng.chance(0.5))
            }
        }

        enum Failure: Equatable, CustomStringConvertible {
            case violation(Core.Invariant, after: String)
            case stuck(String)
            case livelock
            /// The call-back from before the call went with no news told
            /// and no call-back of the mind's in its place.
            case callBackLost(after: String)
            /// A pair that must never happen, or an effect done twice or by
            /// nobody (`forbidden`, `misattributed`).
            case forbidden(String, after: String)

            /// What must stay the same while shrinking.
            var kind: String {
                switch self {
                case .violation(let invariant, _): "violation \(invariant.rawValue)"
                case .stuck(let phase): "stuck \(phase)"
                case .livelock: "livelock"
                case .callBackLost: "call-back lost"
                case .forbidden(let what, _): "forbidden \(what)"
                }
            }

            var description: String {
                switch self {
                case .violation(let invariant, let after): "\(invariant.rawValue) after \(after)"
                case .stuck(let state): "not at rest after the world went quiet: \(state)"
                case .livelock: "more than 5000 events"
                case .callBackLost(let after): "the call-back from before went untold after \(after)"
                case .forbidden(let what, let after): "\(what) after \(after)"
                }
            }
        }

        struct Run {
            var failure: Failure?
            var trace: [String] = []
            var events = 0
            var activeEvents = 0
            var watchdogs = 0
            var keptTurnsLost = 0
            var end: String = ""
            /// How often each situation worth reaching was reached.
            var reached: [String: Int] = [:]
            /// The kinds of effect made (`Sim.kind`), when asked for.
            var effectKinds: Set<String> = []
        }

        struct Stats: CustomStringConvertible {
            var sequences = 0, events = 0, mostActive = 0, active = 0, watchdogs = 0, keptTurnsLost = 0
            var ends: [String: Int] = [:]
            var reached: [String: Int] = [:]

            mutating func add(_ run: Run) {
                sequences += 1
                events += run.events
                active += run.activeEvents
                mostActive = max(mostActive, run.activeEvents)
                watchdogs += run.watchdogs
                keptTurnsLost += run.keptTurnsLost
                ends[run.end, default: 0] += 1
                for (what, count) in run.reached where count > 0 { reached[what, default: 0] += 1 }
            }

            var description: String {
                let ends = self.ends.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
                let reached = self.reached.sorted { $0.key < $1.key }.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
                return "\(events) events (\(active / max(sequences, 1)) a sequence before the drain, at most \(mostActive)), \(watchdogs) reply watchdogs, \(keptTurnsLost) kept turns lost; came to rest: \(ends); sequences that reached: \(reached)"
            }
        }

        /// The world beside the core: the listener's turn in hand, the
        /// mind's answers to each send, the voice's reply, a device's
        /// switch, the call-back's arming.
        struct World {
            var core: Core
            let seed: UInt64
            var now = 0.0
            var queue: [(at: Double, serial: Int, event: Event)] = []
            var serial = 0
            var inHand: Int?
            var gateOpen = false
            var mindAlive = true
            var switching = false
            var switches = 0
            var keptTurns = 0
            var armed = false
            struct Voice {
                var id: Int
                var held = false
                var ducked = false
                var textCame = false
                var finishRequested = false
                var audibleScheduled = false
                var finishScheduled = false
                var stuck = false
                /// Held by the call's pause (`VoiceSpeaker.suspend`): says
                /// nothing until the resume, and starts its sound again.
                var suspended = false
                /// Played on through a barge-in the core honoured (the call
                /// let it play), with a call-back owed.
                var playedThrough = false
            }
            /// The call lets the voice play through the core's stop in this
            /// event (a barge-in it judges otherwise).
            var ignoringStop = false
            /// The mind's turn the call still wants (`VoiceBrain.wantedTurn`):
            /// a tool of another goes to the core as of none (0).
            var wanted: Int?
            var voice: Voice?
            var run = Run()
            var tracing = false
            var collectingKinds = false

            init(_ script: Script) {
                // A third of the calls the owner starts are on a session
                // whose call-back is still armed.
                // Half the calls with the watchdog acting, as the core can;
                // half as the call has it, counting only.
                core = Core(ringing: script.ringing, callBackArmed: !script.ringing && script.seed % 3 == 0,
                            watchdogActs: script.seed % 2 == 0)
                seed = script.seed
            }

            /// A generator of its own for each reply, kept turn and switch,
            /// so a shrunk script keeps each one's choices.
            func rng(_ salt: UInt64, _ n: Int) -> Rng {
                Rng(seed &* 0x2545_F491_4F6C_DD1D ^ salt &* 0x9E37_79B9_7F4A_7C15 ^ UInt64(n) &* 0xD1B5_4A32_D192_ED03)
            }

            mutating func schedule(_ event: Event, in delay: Double) {
                serial += 1
                queue.append((now + delay, serial, event))
            }

            /// The script's act, as the world turns it into an event; nil
            /// when it can't happen now (a turn with nothing in hand).
            mutating func event(for act: Act) -> Event? {
                switch act {
                case .press(let button):
                    // The call's count of the turn in hand: now and then
                    // words still undecided as echo the core never heard.
                    var rng = rng(14, run.events)
                    let untold = !core.muted && !core.paused && rng.chance(0.15) ? Int(rng.between(1, 5)) : 0
                    let words = (inHand ?? 0) + untold
                    if untold > 0 {
                        inHand = words
                        run.reached["words the core never heard at a press", default: 0] += 1
                    }
                    return .press(button, wordsInHand: words)
                case .toggle: return .toggle
                case .answer: return .answer
                case .hangUp: return .hangUp
                case .cardReplaced: return .cardReplaced
                case .gate(let open):
                    guard open != gateOpen else { return nil }
                    return .gate(open: open)
                case .words(let add, let echo, let takesTurn, let wakes, let keeps, let ungated, let final):
                    return .words(Words(inHand: (inHand ?? 0) + add, echo: echo, takesTurn: takesTurn,
                                        wakes: wakes, keepsSpeculation: keeps, stopsUngated: ungated, final: final))
                case .turn(var turn):
                    guard let inHand else { return nil }
                    turn.words = inHand
                    if inHand == 0 { turn.fillersOnly = false }
                    turn.overReply = overReply()
                    return .turn(turn)
                case .speculate:
                    guard (inHand ?? 0) > 0 else { return nil }
                    return .speculate
                case .device(let fails):
                    guard !switching else { return nil }
                    switching = true
                    switches += 1
                    var rng = rng(3, switches)
                    let back = rng.between(0.2, 1.5)
                    schedule(.device(.microphoneBack), in: back)
                    if rng.chance(0.2) { schedule(.device(.cutAgain), in: back + 0.1) }
                    schedule(fails ? .device(.failed) : .device(.done), in: back + rng.between(0.1, fails ? 8 : 1.5))
                    return .device(.began)
                case .update(let news): return .update(news: news)
                case .mindGone:
                    guard mindAlive else { return nil }
                    return .mindGone
                }
            }

            /// Whether a scheduled event still can happen: a voice that was
            /// stopped says nothing more, a process that exited nothing.
            func stillHappens(_ event: Event) -> Bool {
                switch event {
                case .voiceAudible(let id):
                    return voice.map { $0.id == id && !$0.held && !$0.suspended } ?? false
                case .voicePlayed(let id), .breakPoint(let id):
                    return voice.map { $0.id == id && !$0.suspended } ?? false
                case .voiceFinished(let id, _):
                    return voice.map { $0.id == id && !$0.held && !$0.ducked && !$0.suspended } ?? false
                case .mindText, .mindToolStarting, .mindTool, .mindDone, .mindError:
                    return mindAlive
                case .voiceStopped:
                    return true
                case .press, .toggle, .answer, .hangUp, .cardReplaced, .ringRanOut, .gate, .words, .turn,
                     .keptTurnEnded, .turnEmpty, .speculate, .mindGone, .device, .update, .connected, .announcing,
                     .startFailed, .deadline:
                    return true
                }
            }

            /// A voice event that couldn't happen (held, ducked) is made again
            /// at the release or the resume.
            mutating func dropped(_ event: Event) {
                switch event {
                case .voiceFinished(let id, _): if voice?.id == id { voice?.finishScheduled = false }
                case .voiceAudible(let id): if voice?.id == id { voice?.audibleScheduled = false }
                default: break
                }
            }

            mutating func deliver(_ event: Event) {
                var event = event
                if case .turn(var turn) = event, turn.overReply == nil {
                    turn.overReply = overReply()
                    // Now and then a goodbye; often, over a goodbye talked over.
                    var rng = rng(15, run.events)
                    let atGoodbye = core.callBackTalkedOver != nil || core.afterSpeaking?.action == .callBack
                    turn.goodbye = turn.words > 0 && rng.chance(atGoodbye ? 0.4 : 0.03)
                    // Now and then "don't call me back", never with a goodbye.
                    let netted = atGoodbye || core.callBackNet != nil
                    turn.refusesCallBack = !turn.goodbye && turn.words > 0 && rng.chance(netted ? 0.15 : 0.01)
                    event = .turn(turn)
                }
                if case .mindTool(let tool, let id) = event, id != wanted { event = .mindTool(tool, reply: 0) }
                switch event {
                case .gate(let open): gateOpen = open
                case .words(let words): inHand = words.inHand
                case .turn: inHand = nil
                case .mindGone:
                    mindAlive = false
                    queue.removeAll {
                        switch $0.event {
                        case .mindText, .mindToolStarting, .mindTool, .mindDone, .mindError: true
                        default: false
                        }
                    }
                case .device(.done), .device(.failed): switching = false
                case .voiceFinished(let id, _):
                    if voice?.id == id { voice?.finishScheduled = false }
                default: break
                }
                var playedThrough = false
                if case .voiceFinished(let id, _) = event, voice?.id == id {
                    playedThrough = voice?.playedThrough == true
                    if voice?.held == true || voice?.ducked == true || core.reply?.givingWay != nil {
                        run.reached["finished while the core gave way", default: 0] += 1
                    }
                    voice = nil
                }
                let before = core
                let effects = core.handle(event, at: now)
                run.events += 1
                note(before, event, effects)
                if before.reply?.guessSince != nil {
                    if effects.contains(.mind(.interrupt)) {
                        run.reached[event == .deadline(.confirm) ? "a guess that stood stopped the voice"
                                    : "a guess's final stopped the voice", default: 0] += 1
                    } else if effects.contains(.voice(.resume)) {
                        run.reached["the voice played on after a guess", default: 0] += 1
                    }
                }
                for case .callback(let on) in effects { armed = on }
                if tracing {
                    run.trace.append(String(format: "t=%7.2f ", now) + Sim.describe(event) + "  -> " + Sim.describe(core)
                                     + (effects.isEmpty ? "" : "  [" + effects.map(Sim.describe).joined(separator: ", ") + "]"))
                }
                var problems = core.violations() + Core.violations(before: before, event: event, effects: effects)
                if armed, !ended, !core.callBackOwed { problems.append(.callBackArmedWithoutGoodbye) }
                if let first = problems.first, run.failure == nil {
                    run.failure = .violation(first, after: Sim.describe(event))
                }
                let step = Core.step(before: before, event: event, effects: effects, after: core)
                if run.failure == nil,
                   let wrong = VoiceCallCoreTests.forbidden(before: before, event: event, effects: effects, after: core)
                    ?? VoiceCallCoreTests.misattributed(step, effects) {
                    run.failure = .forbidden(wrong, after: Sim.describe(event))
                }
                if collectingKinds { for effect in effects { run.effectKinds.insert(Sim.kind(effect)) } }
                // "Don't call me back": every call-back goes, by the user.
                let refused = step.calls.contains(.cancelCallBack)
                if refused {
                    run.reached["call-back cancelled by a refusal", default: 0] += 1
                    if !ended, core.callBackFromBefore || core.callBackSetAside || core.callBackOwed, run.failure == nil {
                        run.failure = .forbidden("refused, a call-back left", after: Sim.describe(event))
                    }
                }
                if before.callBackFromBefore, !core.callBackFromBefore, !refused {
                    let told = effects.contains { if case .send(.update, _) = $0 { true } else { false } }
                    if told {
                        run.reached["call-back from before used up", default: 0] += 1
                    } else if !effects.contains(.callback(armed: true)), run.failure == nil {
                        run.failure = .callBackLost(after: Sim.describe(event))
                    }
                }
                // The mind's own called off puts the one it set aside back,
                // unless the news is told in the same event, which uses it up.
                if before.callBackSetAside, effects.contains(.callback(armed: false)), !refused {
                    let told = effects.contains { if case .send(.update, _) = $0 { true } else { false } }
                    if core.callBackFromBefore || told {
                        run.reached["call-back from before put back", default: 0] += 1
                    } else if run.failure == nil {
                        run.failure = .callBackLost(after: Sim.describe(event))
                    }
                }
                if ended, core.callBackFromBefore, before.phase != core.phase {
                    run.reached["call-back from before kept at the end", default: 0] += 1
                }
                if case .mindText(let id) = event, voice?.id == id, mindAlive {
                    voice?.textCame = true
                    scheduleAudible()
                }
                if before.phase == .ringing, core.phase == .starting { connect() }
                // "Don't call me back": off, and no net to put it back.
                if case .turn(let turn) = event, run.failure == nil, turn.refusesCallBack, !turn.echo,
                   VoiceCallCoreTests.heard(before, turn), before.callBackOwed || before.callBackNet != nil {
                    if core.phase != .ended(.callBack), ended || (!core.callBackOwed && core.callBackNet == nil) {
                        run.reached["call-back refused, kept off", default: 0] += 1
                    } else {
                        run.failure = .forbidden("refused, still owed", after: Sim.describe(event))
                    }
                }
                // A turn that takes the turn from the goodbye only as it
                // ends: decided as one with words in hand is.
                if case .turn(let turn) = event, run.failure == nil, before.callBackTalkedOver == nil,
                   VoiceCallCoreTests.takesOverGoodbye(before, turn) {
                    if turn.goodbye, !turn.refusesCallBack {
                        if core.phase == .ended(.callBack), armed {
                            run.reached["goodbye at the goodbye's end, call-back kept", default: 0] += 1
                        } else {
                            run.failure = .forbidden("goodbye at the goodbye's end not kept", after: Sim.describe(event))
                        }
                    } else if !core.callBackOwed, !ended {
                        run.reached["call-back called off at the goodbye's end", default: 0] += 1
                    } else if !ended {
                        run.failure = .forbidden("taken over at the goodbye's end, still owed", after: Sim.describe(event))
                    }
                }
                // The goodbye the call let play through a barge-in the core
                // would honour: its end hangs up, the call-back intact.
                if before.callBackTalkedOver != nil, case .turn(let turn) = event, run.failure == nil,
                   VoiceCallCoreTests.heard(before, turn) {
                    if turn.goodbye, !turn.refusesCallBack, !turn.echo {
                        if core.phase == .ended(.callBack), armed {
                            run.reached["goodbye over the goodbye, call-back kept", default: 0] += 1
                        } else {
                            run.failure = .forbidden("goodbye over goodbye not kept", after: Sim.describe(event))
                        }
                    } else if core.callBackTalkedOver == nil, !ended {
                        run.reached["talked-over call-back called off at the turn", default: 0] += 1
                    }
                }
                if effects.contains(.count(.callBackPutBack)), run.failure == nil {
                    if core.phase == .ended(.callBack), armed {
                        run.reached["call-back put back by the net", default: 0] += 1
                    } else {
                        run.failure = .forbidden("put back, not kept", after: Sim.describe(event))
                    }
                }
                if playedThrough, let owed = before.afterSpeaking?.action, run.failure == nil {
                    let carried = owed == .callBack ? core.phase == .ended(.callBack) && armed : core.phase == .paused
                    if carried {
                        run.reached["\(owed) played through a barge-in", default: 0] += 1
                    } else {
                        run.failure = .forbidden("\(owed) played through, not carried out", after: Sim.describe(event))
                    }
                }
                for case .count(.adopted(let fact)) in effects { run.reached["adopted \(fact.rawValue)", default: 0] += 1 }
                // The call's own speaker: its mind done, it finishes, whatever
                // the core's reply (`VoiceCall.replyDone`).
                if case .mindDone(let id) = event, voice?.id == id {
                    voice?.textCame = true
                    voice?.finishRequested = true
                    scheduleFinish()
                }
                var rng = rng(10, run.events)
                ignoringStop = before.afterSpeaking != nil && rng.chance(0.5)
                    && { if case .words = event { true } else if case .turn = event { true } else { false } }()
                    && !effects.contains { if case .voice(.beginReply) = $0 { true } else if case .voice(.announce) = $0 { true } else { false } }
                for effect in effects { react(effect) }
                ignoringStop = false
            }

            /// The call's own fact for a turn: its voice in a reply, now and
            /// then judged otherwise than the core's (a turn it doesn't send).
            func overReply() -> Bool {
                var rng = rng(11, run.events)
                return (voice != nil) != rng.chance(0.1)
            }

            var ended: Bool { if case .ended = core.phase { true } else { false } }

            mutating func note(_ before: Core, _ event: Event, _ effects: [Effect]) {
                if case .answering = before.mutedTurn {
                    run.reached["muted reply", default: 0] += 1
                    if case .device(.done) = event, before.gateOpen { run.reached["device done over a muted reply", default: 0] += 1 }
                    if case .mindError = event { run.reached["error in a muted reply", default: 0] += 1 }
                    if case .turn(let turn) = event, turn.late { run.reached["late words of a muted turn", default: 0] += 1 }
                }
                if before.mutedTurn == .ending { run.reached["muted, turn ending", default: 0] += 1 }
                if case .press(let button, _) = event {
                    if button == .mic, !before.muted, before.reply != nil, !before.paused {
                        run.reached["muted over a reply", default: 0] += 1
                    }
                    if before.afterSpeaking?.action == .callBack {
                        run.reached[button == .mic ? "a mute during the call-back's goodbye" : "a pause during the call-back's goodbye", default: 0] += 1
                    }
                }
                if core.muted, core.paused { run.reached["muted and paused", default: 0] += 1 }
                if effects.contains(.voice(.suspend)) { run.reached["paused holding a reply", default: 0] += 1 }
                if effects.contains(.voice(.unsuspend)) { run.reached["resumed, the held reply plays", default: 0] += 1 }
                if effects.contains(.voice(.chime)) { run.reached["resumed, the chime", default: 0] += 1 }
                if before.paused, !core.paused, effects.contains(.mind(.interrupt)) {
                    run.reached["resumed by the phrase, the held reply dropped", default: 0] += 1
                }
                if core.newsWaiting { run.reached["news waiting while paused", default: 0] += 1 }
                if before.afterSpeaking?.action == .pause, core.paused, !before.paused {
                    run.reached["the pause tool carried out", default: 0] += 1
                }
                if before.afterSpeaking?.action == .callBack { run.reached["call-back goodbye", default: 0] += 1 }
                if effects.contains(.mind(.dropReply)) { run.reached["taken back", default: 0] += 1 }
                if effects.contains(.mind(.interrupt)) { run.reached["interrupted", default: 0] += 1 }
                if effects.contains(.voice(.stopQuietly)) { run.reached["broke in", default: 0] += 1 }
                if effects.contains(.voice(.release)), before.reply?.speculative == true { run.reached["speculation kept", default: 0] += 1 }
                if effects.contains(.mind(.withdraw)) { run.reached["speculation thrown", default: 0] += 1 }
                if case .send(.update, _)? = effects.first(where: { if case .send = $0 { true } else { false } }) {
                    run.reached["update told", default: 0] += 1
                }
                for case .voice(.announce(let line, _)) in effects { run.reached["line \(line)", default: 0] += 1 }
                if case .send(.noWords, _)? = effects.last { run.reached["no words sent", default: 0] += 1 }
                if !before.mindAlive, effects.contains(where: { if case .voice(.beginReply) = $0 { true } else { false } }) {
                    run.reached["turn to a gone mind", default: 0] += 1
                }
            }

            /// The call's start: it connects, or fails.
            mutating func connect() {
                var rng = rng(4, 0)
                schedule(rng.chance(0.03) ? .startFailed : .connected, in: rng.between(0.3, 2.5))
            }

            mutating func react(_ effect: Effect) {
                switch effect {
                case .send(_, let id):
                    wanted = id
                    guard mindAlive else { return }
                    answer(id)
                case .mind(let order):
                    // A turn stopped still sends what was on its way: late
                    // events of an interrupted turn reach the core, its
                    // tools as of no turn. A goodbye played through is
                    // not stopped at all.
                    switch order {
                    case .interrupt, .dropReply, .withdraw, .cancel, .turnDropped:
                        if !ignoringStop { wanted = nil }
                    case .brokeIn:
                        break
                    }
                case .voice(let order):
                    react(order)
                case .ears(.endTurnNow):
                    keptTurns += 1
                    var rng = rng(5, keptTurns)
                    // Never handed on: the gate kept open, or the turn
                    // forgotten under it.
                    guard !rng.chance(0.05) else { return }
                    if let inHand {
                        let turn = Turn(words: inHand, echo: rng.chance(0.05),
                                        fillersOnly: inHand > 0 && rng.chance(0.1), takesTurn: rng.chance(0.8))
                        let delay = rng.between(0.05, 1)
                        schedule(.turn(turn), in: delay)
                        schedule(.keptTurnEnded, in: delay + 0.01)
                    } else {
                        schedule(.keptTurnEnded, in: 0.05)
                    }
                case .ears(.forget), .ears(.discard):
                    inHand = nil
                    // A turn ending now is dropped with what was heard, and
                    // its end never said (`VoiceListener.forgetHeard`).
                    queue.removeAll {
                        switch $0.event {
                        case .turn, .keptTurnEnded: true
                        default: false
                        }
                    }
                case .ears(.cut), .ears(.carryOn):
                    break
                case .callback, .end, .count:
                    break
                }
                if case .count(.replyWatchdog) = effect { run.watchdogs += 1 }
                if case .count(.keptTurnLost) = effect { run.keptTurnsLost += 1 }
            }

            /// What the mind does with a message: text, maybe a tool, then
            /// its result or an error; now and then nothing at all.
            mutating func answer(_ id: Int) {
                var rng = rng(1, id)
                // Now and then nothing at all; with the watchdog only
                // counting, a long silence instead, which the call waits out.
                let silent = rng.chance(0.02)
                if silent, core.watchdogActs { return }
                var at = silent ? rng.between(35, 80) : rng.between(0.2, 1.5)
                if !rng.chance(0.1) { schedule(.mindText(reply: id), in: at) }
                // Inside the net, the mind often ends the call on hearing
                // the user's goodbye.
                let netted = core.callBackNet == .reply(id)
                let pick = netted && rng.chance(0.5) ? 0.09 : rng.unit()
                let tool: Core.Tool? = pick < 0.04 ? .pause : pick < 0.08 ? .callBack : pick < 0.10 ? .endCall
                    : pick < 0.13 ? .stayQuiet : pick < 0.25 ? .other : nil
                if let tool {
                    at += rng.between(0.1, 1.5)
                    schedule(.mindToolStarting(reply: id), in: at)
                    schedule(.mindTool(tool, reply: id), in: at + 0.05)
                    if rng.chance(0.5) {
                        at += 0.3
                        schedule(.mindText(reply: id), in: at)
                    }
                }
                at += rng.between(0.2, 2.5)
                schedule(rng.chance(0.05) ? .mindError(reply: id) : .mindDone(reply: id), in: at)
            }

            mutating func react(_ order: Effect.VoiceOrder) {
                switch order {
                case .beginReply(let id):
                    if voice != nil { schedule(.voiceStopped(talkedOver: false), in: 0) }
                    voice = Voice(id: id, stuck: stuck(id))
                case .announce(_, let id):
                    if voice != nil { schedule(.voiceStopped(talkedOver: false), in: 0) }
                    voice = Voice(id: id, textCame: true, finishRequested: true, stuck: stuck(id))
                    scheduleAudible()
                    scheduleFinish()
                case .finishReply(let id):
                    guard voice?.id == id else { return }
                    voice?.finishRequested = true
                    scheduleFinish()
                case .hold:
                    // Now and then the call plays on before the core's
                    // judgement (its own timer): not for a speculation.
                    var rng = rng(12, run.events)
                    if core.reply?.speculative == true || !rng.chance(0.3) { voice?.held = true }
                case .release:
                    voice?.held = false
                    scheduleAudible()
                    scheduleFinish()
                case .duck:
                    var rng = rng(13, run.events)
                    if !rng.chance(0.3) { voice?.ducked = true }
                case .resume:
                    voice?.ducked = false
                    scheduleFinish()
                case .stop:
                    guard voice != nil else { return }
                    if ignoringStop {
                        // Played on: the call resumes or releases it on its
                        // own timer.
                        voice?.playedThrough = true
                        voice?.held = false
                        voice?.ducked = false
                        scheduleAudible()
                        scheduleFinish()
                        return
                    }
                    // A call-back's goodbye all written, now and then said
                    // whole as it is talked over (`VoiceText.goodbyeHeardWhole`).
                    var wholeRng = rng(16, run.events)
                    let whole = voice?.finishRequested == true && core.afterSpeaking?.action == .callBack
                        && wholeRng.chance(0.5)
                    if whole { run.reached["a call-back's goodbye said whole, talked over", default: 0] += 1 }
                    voice = nil
                    schedule(.voiceStopped(talkedOver: true, whole: whole), in: 0)
                case .stopQuietly, .discard:
                    voice = nil
                case .cut, .carryOn, .chime:
                    break
                case .suspend:
                    // Held where it is: what was on its way is said again
                    // from the cut sentence, at the resume.
                    voice?.suspended = true
                    voice?.held = false
                    voice?.ducked = false
                    voice?.audibleScheduled = false
                    voice?.finishScheduled = false
                case .unsuspend:
                    voice?.suspended = false
                    scheduleAudible()
                    scheduleFinish()
                case .considerBreakingIn:
                    guard let id = voice?.id else { return }
                    var rng = rng(6, id)
                    if rng.chance(0.6) { schedule(.breakPoint(reply: id), in: rng.between(0.2, 1.5)) }
                }
            }

            /// A voice that never finishes this reply (S5).
            func stuck(_ id: Int) -> Bool {
                var rng = rng(2, id)
                return rng.chance(0.02) && core.watchdogActs
            }

            mutating func scheduleAudible() {
                guard let voice, voice.textCame, !voice.held, !voice.suspended, !voice.audibleScheduled else { return }
                self.voice?.audibleScheduled = true
                var rng = rng(7, voice.id)
                schedule(.voiceAudible(reply: voice.id), in: rng.between(0.1, 0.4))
            }

            mutating func scheduleFinish() {
                guard let voice, voice.finishRequested, !voice.held, !voice.ducked, !voice.stuck, !voice.suspended,
                      !voice.finishScheduled else { return }
                self.voice?.finishScheduled = true
                var rng = rng(8, voice.id &+ run.events)
                var length = voice.textCame ? rng.between(0.5, 6) : 0.05
                // A voice that stalls, with the watchdog only counting: it
                // comes back late, and the call waits.
                var stall = self.rng(2, voice.id)
                if !core.watchdogActs, stall.chance(0.02) { length += stall.between(35, 80) }
                schedule(.voicePlayed(reply: voice.id), in: length / 2)
                schedule(.voiceFinished(reply: voice.id, nodAnswers: rng.chance(0.3)), in: length)
            }

            /// The room falls silent: an open gate closes, and a turn in
            /// hand ends, as the listener always ends one.
            mutating func silence() {
                if gateOpen { schedule(.gate(open: false), in: 0.2) }
                if let inHand {
                    var rng = rng(9, 0)
                    schedule(.turn(Turn(words: inHand, fillersOnly: inHand > 0 && rng.chance(0.1),
                                        takesTurn: rng.chance(0.8))), in: 0.8)
                }
            }
        }

        static func run(_ script: Script, trace: Bool = false, kinds: Bool = false) -> Run {
            var world = World(script)
            world.tracing = trace
            world.collectingKinds = kinds
            if script.ringing {
                world.schedule(.ringRanOut, in: 30)
            } else {
                world.connect()
            }
            var next = 0
            var silenced = false
            var endAt = Double.infinity
            while world.run.failure == nil {
                if !silenced, next >= script.acts.count || world.run.events >= activeEvents {
                    silenced = true
                    world.run.activeEvents = world.run.events
                    world.silence()
                    endAt = world.now + drain
                }
                let act = silenced ? nil : script.acts[next]
                let queued = world.queue.indices.min { (world.queue[$0].at, world.queue[$0].serial) < (world.queue[$1].at, world.queue[$1].serial) }
                let deadline = world.core.deadlines.next
                var at = Double.infinity
                var pick = 0
                if let deadline, deadline.at < at { at = deadline.at; pick = 1 }
                if let queued, world.queue[queued].at < at { at = world.queue[queued].at; pick = 2 }
                if let act, act.at < at { at = act.at; pick = 3 }
                guard pick != 0, at <= endAt else { break }
                world.now = max(world.now, at)
                switch pick {
                case 1:
                    world.deliver(.deadline(deadline!.deadline))
                case 2:
                    let event = world.queue.remove(at: queued!).event
                    if world.stillHappens(event) { world.deliver(event) } else { world.dropped(event) }
                default:
                    next += 1
                    if let event = world.event(for: act!.act) { world.deliver(event) }
                }
                if world.run.events > 5000 { world.run.failure = .livelock }
            }
            if world.run.failure == nil, !world.core.isAtRest { world.run.failure = .stuck(describe(world.core)) }
            world.run.end = endWord(world.core.phase)
            return world.run
        }

        /// Takes acts away while the same failure still happens: halves,
        /// then quarters, down to one at a time.
        static func shrink(_ script: Script, failure: Failure) -> Script {
            var script = script
            var chunk = max(script.acts.count / 2, 1)
            while true {
                var start = 0
                var removed = false
                while start < script.acts.count {
                    var candidate = script
                    candidate.acts.removeSubrange(start..<min(start + chunk, script.acts.count))
                    if run(candidate).failure?.kind == failure.kind {
                        script = candidate
                        removed = true
                    } else {
                        start += chunk
                    }
                }
                if chunk == 1, !removed { break }
                if !removed { chunk = max(chunk / 2, 1) }
            }
            return script
        }

        static func endWord(_ phase: Core.Phase) -> String {
            switch phase {
            case .ended(let how): "ended \(how.rawValue)"
            case .paused: "paused"
            case .listening: "listening"
            case .ringing: "ringing"
            case .starting: "starting"
            case .thinking: "thinking"
            case .speaking: "speaking"
            }
        }

        static func describe(_ core: Core) -> String {
            var parts = ["phase=\(endWord(core.phase))"]
            if let reply = core.reply {
                var flags: [String] = []
                switch reply.kind {
                case .mind: flags.append("mind")
                case .ownLine(let line): flags.append("line \(line)")
                }
                if reply.speculative { flags.append("speculative") }
                if reply.mindDone { flags.append("done") }
                if reply.givingWay != nil { flags.append(reply.isHeld ? "held" : "ducked") }
                if reply.nod { flags.append("nod") }
                parts.append("reply=\(reply.id)(\(flags.joined(separator: ",")))")
            }
            if core.muted { parts.append("muted") }
            if let turn = core.mutedTurn { parts.append("mutedTurn=\(turn)") }
            if let after = core.afterSpeaking { parts.append("after=\(after.action)@\(after.reply)") }
            if core.pendingUpdates > 0 { parts.append("updates=\(core.pendingUpdates)") }
            if let heard = core.heard { parts.append("heard=\(heard)") }
            if core.gateOpen { parts.append("gate") }
            if core.cutInThisTurn { parts.append("cutIn") }
            if !core.mindAlive { parts.append("mindGone") }
            let armed = Core.Deadline.allCases.compactMap { deadline in
                core.deadlines[deadline].map { "\(deadline)@" + String(format: "%.2f", $0) }
            }
            if !armed.isEmpty { parts.append("deadlines=" + armed.joined(separator: ",")) }
            return parts.joined(separator: " ")
        }

        static func describe(_ event: Event) -> String {
            switch event {
            case .words(let words):
                let flags = [words.echo ? "echo" : nil, words.takesTurn ? "takes" : nil, words.wakes ? "wakes" : nil,
                             words.keepsSpeculation ? nil : "differs", words.stopsUngated ? "ungated" : nil,
                             words.final ? nil : "guess"]
                return "words(\(words.inHand)\(flags.compactMap { $0 }.map { " " + $0 }.joined()))"
            case .turn(let turn):
                let flags = [turn.echo ? "echo" : nil, turn.fillersOnly ? "fillers" : nil, turn.takesTurn ? nil : "nod",
                             turn.late ? "late" : nil, turn.wakes ? (turn.restAfterWake ? "wakes+" : "wakes") : nil,
                             turn.matchesSpeculation ? "matches" : nil, turn.trailedOff ? "trailed" : nil]
                return "turn(\(turn.words)\(flags.compactMap { $0 }.map { " " + $0 }.joined()))"
            case .press(let button, let words): return "press(\(button)\(words.map { " \($0)" } ?? ""))"
            case .deadline(let deadline): return "deadline(\(deadline))"
            default:
                return "\(event)"
            }
        }

        /// An effect's kind, without its ids.
        static func kind(_ effect: Effect) -> String {
            switch effect {
            case .send: "send"
            case .count: "count"
            case .callback: "callback"
            case .end(.callBack): "end(callBack)"
            case .end: "end"
            case .ears(let order): "ears(\(order))"
            case .mind(let order): "mind(\(order))"
            case .voice(.beginReply): "voice(beginReply)"
            case .voice(.finishReply): "voice(finishReply)"
            case .voice(.announce): "voice(announce)"
            case .voice(let order): "voice(\(order))"
            }
        }

        static func describe(_ effect: Effect) -> String {
            switch effect {
            case .send(let message, let id): "send \(message) as \(id)"
            case .mind(let order): "mind \(order)"
            case .voice(let order): "voice \(order)"
            case .ears(let order): "ears \(order)"
            case .callback(let armed): armed ? "arm call-back" : "disarm call-back"
            case .end(let how): "end \(how.rawValue)"
            case .count(let counter): "count \(counter)"
            }
        }
    }
}
