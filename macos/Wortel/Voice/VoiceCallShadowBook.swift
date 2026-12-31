import Foundation

// The pure half of running `VoiceCallCore` beside the call (shadow mode,
// `VoiceCallShadow`): what the two are compared on, where in `VoiceCall`
// each of the core's events comes from, and the bookkeeping that turns
// differences and broken invariants into a few fixed log lines. Tested
// (`VoiceCallShadowTests`); nothing here touches the call.

extension VoiceCallCore {

    // MARK: What both sides are compared on

    /// The call's state as both the core and `VoiceCall` can say it, in
    /// fixed words. `VoiceCall` gives its own (`VoiceCall.shadowView`); the
    /// core's is `view(callBackArmed:)`.
    struct Snapshot: Equatable {
        enum Phase: String { case ringing, starting, listening, thinking, speaking, paused, ended }
        enum Muted: String { case no, yes, turnEnding = "turn-ending", answering }
        enum Owed: String { case none, callBack = "call-back", pause }

        var phase: Phase
        /// The microphone muted, and the turn kept at the press: still
        /// ending, or its reply playing.
        var muted: Muted = .no
        /// The hang-up or pause a reply asked for, for once it is spoken.
        var owed: Owed = .none
        /// A reply open: thought of, spoken, given way or held for a pause,
        /// a speculation not counted.
        var reply = false
        var speculating = false
        /// Session updates held, not yet told.
        var updates = 0
        var callBackArmed = false
    }

    enum Field: String, CaseIterable {
        case phase, muted, owed = "after-speaking", reply, speculation, updates
        case callBack = "call-back"
    }

    /// One field the two disagree on, each side's value in fixed words.
    struct Difference: Equatable {
        var field: Field
        var core: String
        var call: String

        /// The kind: counted, and logged the first time in a call.
        var kind: String { "\(field.rawValue) core=\(core) call=\(call)" }
    }

    /// The core's side, with whether the mind's call-back is armed as its
    /// effects said last (the core keeps no such field), or one from
    /// before the call still is (`callBackFromBefore`).
    func view(callBackArmed: Bool) -> Snapshot {
        let phase: Snapshot.Phase = switch self.phase {
        case .ringing: .ringing
        case .starting: .starting
        case .listening: .listening
        case .thinking: .thinking
        case .speaking: .speaking
        case .paused: .paused
        case .ended: .ended
        }
        let muted: Snapshot.Muted = switch mutedTurn {
        case nil: self.muted ? .yes : .no
        case .ending?: .turnEnding
        case .answering?: .answering
        }
        // Talked over, the call-back is still owed until the turn decides,
        // as the call has it (its record's line stays until `callOff`).
        let owed: Snapshot.Owed = switch (afterSpeaking ?? callBackTalkedOver)?.action {
        case .callBack?: .callBack
        case .pause?: .pause
        case nil: .none
        }
        return Snapshot(phase: phase, muted: muted, owed: owed,
                        reply: reply.map { !$0.speculative } ?? false, speculating: reply?.speculative == true,
                        updates: pendingUpdates, callBackArmed: callBackArmed || callBackFromBefore)
    }

    /// Where the core and the call disagree, field by field. A count of
    /// updates is said as 0, 1, 2 or "3+", so its kinds stay few.
    static func differences(core: Snapshot, call: Snapshot) -> [Difference] {
        func count(_ n: Int) -> String { n >= 3 ? "3+" : String(n) }
        func yes(_ on: Bool) -> String { on ? "yes" : "no" }
        var found: [Difference] = []
        for field in Field.allCases {
            let (a, b): (String, String) = switch field {
            case .phase: (core.phase.rawValue, call.phase.rawValue)
            case .muted: (core.muted.rawValue, call.muted.rawValue)
            case .owed: (core.owed.rawValue, call.owed.rawValue)
            case .reply: (yes(core.reply), yes(call.reply))
            case .speculation: (yes(core.speculating), yes(call.speculating))
            case .updates: (count(core.updates), count(call.updates))
            case .callBack: (yes(core.callBackArmed), yes(call.callBackArmed))
            }
            if a != b { found.append(Difference(field: field, core: a, call: b)) }
        }
        return found
    }

    // MARK: Where each event comes from

    /// An event without what it carries: what the wiring is checked on.
    enum EventKind: String, CaseIterable {
        case press, toggle, answer, hangUp = "hang-up", cardReplaced = "card-replaced", ringRanOut = "ring-ran-out"
        case gate, words, turn, keptTurnEnded = "kept-turn-ended", turnEmpty = "turn-empty", speculate
        case mindText = "mind-text", mindToolStarting = "mind-tool-starting", mindTool = "mind-tool"
        case mindDone = "mind-done", mindError = "mind-error", mindGone = "mind-gone"
        case voiceAudible = "voice-audible", voicePlayed = "voice-played", voiceFinished = "voice-finished"
        case voiceStopped = "voice-stopped"
        case breakPoint = "break-point", device, update, connected, startFailed = "start-failed", deadline
        case announcing

        /// Events that end the call: one coming to a core that has ended
        /// already is the same end told twice, not a stale core.
        var ends: Bool {
            switch self {
            case .hangUp, .cardReplaced, .ringRanOut, .startFailed: true
            case .press, .toggle, .answer, .gate, .words, .turn, .keptTurnEnded, .turnEmpty, .speculate, .mindText,
                 .mindToolStarting, .mindTool, .mindDone, .mindError, .mindGone, .voiceAudible, .voicePlayed,
                 .voiceFinished, .voiceStopped, .breakPoint, .device, .update, .connected, .deadline,
                 .announcing: false
            }
        }
    }

    /// The places in `VoiceCall` an event is fed from, named for the
    /// function (or the closure's owner) they are in. Each is wired once
    /// (`VoiceCallShadowTests` reads `VoiceCall.swift` to check), and
    /// `voice-call-states.md` lists them. Deadlines are fed by the
    /// shadow's own timer, from no site. The ways of ending are fed by
    /// `end(by:)` and `fail(_:by:)` themselves, from the site their
    /// `EndedBy` names.
    enum Site: String, CaseIterable {
        case toggleCommand = "VoiceCall.toggle"
        case menuBar = "MenuBarItem (End, Decline)"
        case answer = "answer"
        case answerFailed = "answer (connect threw)"
        case cardClosed = "init (panel.onClose)"
        case cardReplaced = "init (panel.onReplaced)"
        case endAndAnswer = "end (keepingWaiting: false)"
        case ringMissed = "endKeepingCard"
        case sessionClosed = "VoiceCall.sessionClosed"
        case startFailed = "start (begin threw)"
        case connect = "connect"
        case lineAfterTone = "sayLineAfterTone"
        case audioSwitched = "audioSwitched"
        case talkingChanged = "talkingChanged"
        case wordsArrived = "wordsArrived"
        case turnEnded = "turnEnded"
        case speculate = "speculate"
        case keptTurnEnded = "keptTurnEnded"
        case turnEmpty = "wire (listener.onTurnEmpty)"
        case mindText = "wire (brain.onText)"
        case mindToolStarting = "wire (brain.onToolStarting)"
        case mindTool = "tool"
        case mindDone = "replyDone"
        case mindError = "wire (brain.onError)"
        case voiceAudible = "wire (speaker.onFirstAudio)"
        case voicePlayed = "wire (speaker.onPlayed)"
        case voiceFinished = "wire (speaker.onFinished)"
        case voiceStopped = "tellVoiceStopped"
        case breakPoint = "wire (speaker.onBreakPoint)"
        case update = "queueUpdate"
        case press = "press"
        case togglePause = "togglePause"

        /// The kinds this site may feed: one each, but for the mind's
        /// error, which is the process gone when its message says it
        /// stopped (`VoiceBrain.stoppedMessage`).
        var kinds: Set<EventKind> {
            switch self {
            case .toggleCommand, .menuBar, .cardClosed, .endAndAnswer, .sessionClosed: [.hangUp]
            case .answer: [.answer]
            case .answerFailed, .startFailed: [.startFailed]
            case .cardReplaced: [.cardReplaced]
            case .ringMissed: [.ringRanOut]
            case .connect: [.connected]
            case .lineAfterTone: [.announcing]
            case .audioSwitched: [.device]
            case .talkingChanged: [.gate]
            case .wordsArrived: [.words]
            case .turnEnded: [.turn]
            case .speculate: [.speculate]
            case .keptTurnEnded: [.keptTurnEnded]
            case .turnEmpty: [.turnEmpty]
            case .mindText: [.mindText]
            case .mindToolStarting: [.mindToolStarting]
            case .mindTool: [.mindTool]
            case .mindDone: [.mindDone]
            case .mindError: [.mindError, .mindGone]
            case .voiceAudible: [.voiceAudible]
            case .voicePlayed: [.voicePlayed]
            case .voiceFinished: [.voiceFinished]
            case .voiceStopped: [.voiceStopped]
            case .breakPoint: [.breakPoint]
            case .update: [.update]
            case .press: [.press]
            case .togglePause: [.toggle]
            }
        }
    }

    /// Who or what ended the call (`VoiceCall.end(by:)`, `fail(_:by:)`),
    /// in fixed words for the log: each way of ending is decided here to be
    /// an event for the core, or the end of one it was fed already, so a
    /// new caller can't end the call without the core hearing of it (the
    /// menu bar's End and Decline once did: 2026-12-13 review).
    enum EndedBy: String, CaseIterable {
        case cardButton = "the card's button"
        case menuBar = "the menu bar"
        case command = "the Start Voice Call command"
        case cardReplaced = "another card opening"
        case endAndAnswer = "End & Answer"
        case ringRanOut = "the ring running out"
        case sessionClosed = "its session closing"
        case startFailed = "a start that failed"
        case answerFailed = "an answer that failed"
        case tool = "a tool"
        case pressForCallBack = "a press during the call-back's goodbye"
        case ringingError = "an error while ringing"
        case deviceFailed = "a device change that failed"
        case goodbyeOverGoodbye = "a goodbye said over the call-back's goodbye"

        /// The core's event for an end the call learns of there, and the
        /// site it is fed from; nil for an end that follows an event the
        /// core was fed already: the mind's end-call tool or its
        /// call-back's goodbye finishing (`mindTool`, `voiceFinished`), a
        /// press during that goodbye (`press`), the mind's error
        /// (`mindError`; ringing, the ring then ends as a ring running
        /// out), the device's failure (`device-failed`). The core not
        /// ended by those is a difference at the finish.
        var fed: (event: Event, site: Site)? {
            switch self {
            case .cardButton: (.hangUp, .cardClosed)
            case .menuBar: (.hangUp, .menuBar)
            case .command: (.hangUp, .toggleCommand)
            case .cardReplaced: (.cardReplaced, .cardReplaced)
            case .endAndAnswer: (.hangUp, .endAndAnswer)
            case .ringRanOut: (.ringRanOut, .ringMissed)
            case .sessionClosed: (.hangUp, .sessionClosed)
            case .startFailed: (.startFailed, .startFailed)
            case .answerFailed: (.startFailed, .answerFailed)
            case .tool, .pressForCallBack, .ringingError, .deviceFailed, .goodbyeOverGoodbye: nil
            }
        }
    }
}

extension VoiceCallCore.Event {
    var kind: VoiceCallCore.EventKind {
        switch self {
        case .press: .press
        case .toggle: .toggle
        case .answer: .answer
        case .hangUp: .hangUp
        case .cardReplaced: .cardReplaced
        case .ringRanOut: .ringRanOut
        case .gate: .gate
        case .words: .words
        case .turn: .turn
        case .keptTurnEnded: .keptTurnEnded
        case .turnEmpty: .turnEmpty
        case .speculate: .speculate
        case .mindText: .mindText
        case .mindToolStarting: .mindToolStarting
        case .mindTool: .mindTool
        case .mindDone: .mindDone
        case .mindError: .mindError
        case .mindGone: .mindGone
        case .voiceAudible: .voiceAudible
        case .voicePlayed: .voicePlayed
        case .voiceFinished: .voiceFinished
        case .voiceStopped: .voiceStopped
        case .breakPoint: .breakPoint
        case .device: .device
        case .update: .update
        case .connected: .connected
        case .announcing: .announcing
        case .startFailed: .startFailed
        case .deadline: .deadline
        }
    }

    /// The event in fixed words for the log: its kind and what it carries
    /// that isn't an id or a count. Never a word of the call.
    var code: String {
        switch self {
        case .press(let button, _): "press-\(button == .mic ? "mic" : "pause")"
        case .gate(let open): "gate-\(open ? "open" : "shut")"
        case .words(let words): words.echo ? "words-echo" : "words"
        case .turn(let turn): turn.echo ? "turn-echo" : turn.late ? "turn-late" : "turn"
        case .mindTool(let tool, _):
            switch tool {
            case .endCall: "mind-tool-end-call"
            case .callBack: "mind-tool-call-back"
            case .pause: "mind-tool-pause"
            case .stayQuiet: "mind-tool-stay-quiet"
            case .other: "mind-tool-other"
            }
        case .device(let device):
            switch device {
            case .began: "device-began"
            case .microphoneBack: "device-microphone-back"
            case .cutAgain: "device-cut-again"
            case .done: "device-done"
            case .failed: "device-failed"
            }
        case .deadline(let deadline):
            switch deadline {
            case .reply: "deadline-reply"
            case .confirm: "deadline-confirm"
            case .speculation: "deadline-speculation"
            case .keptTurn: "deadline-kept-turn"
            case .updateRetry: "deadline-update-retry"
            }
        case .toggle, .answer, .hangUp, .cardReplaced, .ringRanOut, .keptTurnEnded, .turnEmpty, .speculate, .mindText,
             .mindToolStarting, .mindDone, .mindError, .mindGone, .voiceAudible, .voicePlayed, .voiceFinished,
             .voiceStopped, .breakPoint, .update, .connected, .startFailed:
            kind.rawValue
        case .announcing(let line):
            switch line {
            case .stopped: "announcing-stopped"
            case .error: "announcing-error"
            case .tooSlow: "announcing-too-slow"
            case .thinkingInstead: "announcing-thinking-instead"
            }
        }
    }
}

/// The shadow's bookkeeping for one call: every event fed, and what the
/// log is told of the differences, broken invariants and odd moments it
/// met. Each kind is logged the first time only, with the event after
/// which it began, and counted; the call's end gives one summary line.
///
/// A difference counts once it has lasted `settleAfter`: the core decides
/// at once what the call decides after a timer of its own (a sound's
/// judgement, an update's look again), and the two may be a moment apart
/// on the way to the same place.
struct VoiceCallShadowBook {
    typealias Difference = VoiceCallCore.Difference
    typealias Field = VoiceCallCore.Field

    static let settleAfter: Double = 1

    /// The odd moments: the core ended while the call goes on and events
    /// keep coming, a site feeding an event it isn't wired for, a mind or
    /// voice event with no reply of the core's to belong to, and the call's
    /// state unreadable.
    enum Odd: String { case staleEnded = "stale-ended", siteMismatch = "site-mismatch"
        case mindWithoutReply = "mind-without-reply", voiceWithoutReply = "voice-without-reply"
        case noView = "no-view"
        /// An event the call needs decided at once came inside another
        /// site's handler: handled before that site's event, out of order.
        case drivenInside = "driven-inside" }

    private(set) var fed = 0
    private(set) var differs: [String: Int] = [:]
    private(set) var breaks: [String: Int] = [:]
    private(set) var odd: [String: Int] = [:]
    /// The replies whose watchdog look was said.
    private var watchdogSaid: Set<Int> = []
    /// Each field differing now: how, since when, after which event, and
    /// whether this stretch of it has been counted.
    private var open: [Field: (difference: Difference, since: Double, after: String, counted: Bool)] = [:]

    mutating func count() { fed += 1 }

    /// A broken invariant: the line to log, the first time of its kind.
    mutating func broke(_ invariant: VoiceCallCore.Invariant, after event: String) -> String? {
        let kind = invariant.rawValue
        breaks[kind, default: 0] += 1
        return breaks[kind] == 1 ? "core: breaks \(kind) after=\(event)" : nil
    }

    /// The core taking the call's fact where its own model said otherwise
    /// (`VoiceCallCore.Effect.Fact`): a difference, said the first time,
    /// counted. The watchdog's look, which does nothing: said once a
    /// reply, every look counted in the summary.
    mutating func counted(_ counter: VoiceCallCore.Effect.Counter, reply: Int?, after event: String) -> String? {
        switch counter {
        case .adopted(let fact):
            odd["adopted-" + fact.rawValue, default: 0] += 1
            return odd["adopted-" + fact.rawValue] == 1 ? "core: differs adopted=\(fact.rawValue) after=\(event)" : nil
        case .replyWatchdog:
            odd["watchdog", default: 0] += 1
            guard watchdogSaid.insert(reply ?? 0).inserted else { return nil }
            return "core: watchdog, no word of the reply for 30 s, not acted on, after=\(event)"
        case .callBackPutBack:
            odd["call-back-put-back", default: 0] += 1
            return "core: call-back put back, the mind ended the call after its goodbye was talked over, after=\(event)"
        case .keptTurnLost:
            return nil
        }
    }

    mutating func met(_ what: Odd, after event: String) -> String? {
        odd[what.rawValue, default: 0] += 1
        return odd[what.rawValue] == 1 ? "core: odd \(what.rawValue) after=\(event)" : nil
    }

    /// The differences found at `now`, the last event fed `after`: the
    /// lines to log, and when to look again for one not yet settled.
    mutating func compared(_ found: [Difference], at now: Double, after event: String)
        -> (lines: [String], lookAgainAt: Double?) {
        var lines: [String] = []
        var again: Double?
        for field in Field.allCases where !found.contains(where: { $0.field == field }) {
            open[field] = nil
        }
        for difference in found {
            if open[difference.field]?.difference != difference {
                open[difference.field] = (difference, now, event, false)
            }
            guard var entry = open[difference.field], !entry.counted else { continue }
            guard now - entry.since >= Self.settleAfter else {
                let at = entry.since + Self.settleAfter
                again = min(again ?? at, at)
                continue
            }
            entry.counted = true
            open[difference.field] = entry
            differs[difference.kind, default: 0] += 1
            if differs[difference.kind] == 1 {
                lines.append("core: differs \(difference.field.rawValue) core=\(difference.core) call=\(difference.call) after=\(entry.after)")
            }
        }
        return (lines, again)
    }

    /// At the call's end: one ending differently is told at once, with no
    /// time to settle left.
    mutating func ended(_ found: [Difference], after event: String) -> [String] {
        var lines: [String] = []
        for difference in found where difference.field == .phase {
            differs[difference.kind, default: 0] += 1
            if differs[difference.kind] == 1 {
                lines.append("core: differs \(difference.field.rawValue) core=\(difference.core) call=\(difference.call) after=\(event)")
            }
        }
        return lines
    }

    /// The call's one closing line: events fed, and each kind with its
    /// count, in a fixed order.
    var summary: String {
        func list(_ counts: [String: Int]) -> String {
            counts.isEmpty ? "none" : counts.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ", ")
        }
        return "core: summary events=\(fed) differs=[\(list(differs))] breaks=[\(list(breaks))] odd=[\(list(odd))]"
    }
}
