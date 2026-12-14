#if DEBUG
import Foundation

/// The voice call's decisions about its own state, as a value: the phase,
/// the quiet (mute, sleep, muted for a reply), the reply in progress and
/// its watchdog, the hang-up or mute a reply asked for, the call-back it
/// arms, session updates waiting to be told, and the end. Pure, so every
/// sequence of events can be run against it (`VoiceCallCoreTests`), and its
/// invariants checked after each one (`violations`).
///
/// **It decides the quiet** (the mute, the sleep, muted-for-reply and the
/// hang-up or mute a reply asks for): `VoiceCall` does what each event's
/// `step` says, and keeps no state of its own for it. The rest it still
/// decides itself, and the core shadows it (`docs/voice-call.md`, "The
/// call's core"), describing what the call is meant to do, so where
/// `VoiceCall` has a known defect (a state that never clears) the core does
/// the right thing, and a test named for the defect pins it.
///
/// It sees shapes, never words: a turn or a batch of words arrives already
/// judged by `VoiceText`'s rules, as counts and flags. Time is the `now`
/// passed in; a deadline is a time in the state (`deadlines`), and fires as
/// an event (`.deadline`) when the caller's clock reaches it. Every reply
/// has an id, given out here and carried by the effects that start it and
/// the events that report on it: an event about a reply that is no longer
/// the one in progress (a late result of an interrupted turn) is ignored.
///
/// Left out of the sketch it was built from, as no invariant or effect
/// needs them: whether the audio is switching (the device's events are
/// acted on as they come, and the speaker defers its own finish),
/// whether the call-back the mind arms is armed (the effects say so; the
/// tests track it; one armed before the call is `callBackFromBefore`),
/// hearing being lost and found again (the card's, changes no decision),
/// and separate arm and cancel effects for the deadlines (the caller reads
/// `deadlines` after each event).
struct VoiceCallCore: Equatable {

    // MARK: Limits

    /// No word from the mind or the voice about the reply in progress for
    /// this long: given up (S4, S5). A first value: the mind's first text
    /// comes in under a second and a tool's answer in a few; how long
    /// `claude -p` itself waits on a stalled request is not known (U1).
    static let replyLimit: Double = 30
    /// How long a sound may hold or duck the reply before it plays on
    /// (`VoiceCall.confirmBargeIn`'s `giveUpAt`).
    static let giveUpAfter: Double = 4
    /// How long the turn in hand at a mute may take to be handed on before
    /// the call is muted without it (`VoiceCall.muteAnsweringTurn`).
    /// A second after the listener's own backstop (`VoiceListener.endTurnNow`
    /// hands the turn on as it is at `mutedTurnDeadline`), so the backstop
    /// wins and the kept words are answered: measured from the press, this
    /// fired first, and the mute's forget cancelled the backstop's hand-on.
    static let keptTurnLimit: Double = VoiceText.mutedTurnDeadline + 1
    /// The soonest an update held back for words still on their way is
    /// looked at again (`VoiceCall.deliverUpdates`).
    static let retryAtLeast: Double = 0.05

    // MARK: State

    enum End: String, Equatable {
        /// The card's button, ⌃⌘T, the titlebar, End & Answer, or Decline.
        case hungUp
        /// The mind's `end_call`.
        case tool
        /// The goodbye of `call_back_when_done` was spoken.
        case callBack
        /// The call couldn't start or carry on (a device, the mind at start).
        case failed
        /// A ring that ran out or couldn't start.
        case missed
        /// Another card took this one's place.
        case replaced
    }

    enum Phase: Equatable {
        case ringing, starting, listening, thinking, speaking
        case quiet(VoiceText.Quiet)
        case ended(End)
    }

    /// A sound over the reply: held before any of it was heard, ducked (or
    /// paused, which is the speaker's own step further) while it plays.
    /// Either is judged by `giveUpAt` at the latest.
    enum GiveWay: Equatable {
        case held(giveUpAt: Double)
        case ducked(giveUpAt: Double)

        var giveUpAt: Double {
            switch self {
            case .held(let at), .ducked(let at): at
            }
        }
    }

    /// The call's own lines, said without the mind.
    enum OwnLine: Equatable { case here, stopped, error, tooSlow }

    struct Reply: Equatable {
        enum Kind: Equatable { case mind, ownLine(OwnLine) }
        let id: Int
        let kind: Kind
        /// Started on words that looked whole, before the turn ended: held,
        /// and nothing of it shows (`VoiceCall.speculate`).
        var speculative = false
        /// The mind's result came; an own line has no mind.
        var mindDone = false
        var givingWay: GiveWay?
        /// A backchannel was said over it: sent when it ends, if it was an
        /// answer to its closing question.
        var nod = false
        /// The voice became audible while the core still held it: the
        /// caller judged the sound first and played it, a moment before
        /// the core's own judgement (`confirm`) came to the same place.
        /// Speaking once that judgement plays it; never set when the core
        /// drives the voice, as a held reply plays only on its `release`
        /// (2026-12-13 call: the audible was dropped, and the core stayed
        /// thinking while the voice spoke).
        var audibleWhileHeld = false

        var isHeld: Bool {
            if case .held? = givingWay { return true }
            return false
        }
    }

    /// Muted with words in hand (`VoiceText.muteTurn`): the turn is ending
    /// at the mute, then its reply plays with the room ignored, then the
    /// call is muted as ever.
    enum MutedForReply: Equatable {
        case awaitingTurn
        /// `lateMayJoin`: the last turn taken was the kept one, so its late
        /// words are the call's too.
        case replying(lateMayJoin: Bool)
    }

    /// A hang-up or mute once the reply that asked for it has been spoken.
    /// Belongs to that reply: any other end of it drops this (S7).
    struct AfterSpeaking: Equatable {
        enum Action: Equatable { case callBack, sleep }
        var action: Action
        var reply: Int
    }

    enum Deadline: CaseIterable, Equatable {
        /// The reply's watchdog: re-armed at every word from the mind or
        /// the voice about it.
        case reply
        /// A sound's hold or duck is judged.
        case confirm
        /// A speculation not confirmed by its turn's end is thrown away.
        case speculation
        /// The turn in hand at a mute has not been handed on.
        case keptTurn
        /// An update held back for words still on their way.
        case updateRetry
    }

    struct Deadlines: Equatable {
        var reply: Double?
        var confirm: Double?
        var speculation: Double?
        var keptTurn: Double?
        var updateRetry: Double?

        subscript(_ deadline: Deadline) -> Double? {
            get {
                switch deadline {
                case .reply: reply
                case .confirm: confirm
                case .speculation: speculation
                case .keptTurn: keptTurn
                case .updateRetry: updateRetry
                }
            }
            set {
                switch deadline {
                case .reply: reply = newValue
                case .confirm: confirm = newValue
                case .speculation: speculation = newValue
                case .keptTurn: keptTurn = newValue
                case .updateRetry: updateRetry = newValue
                }
            }
        }

        /// The soonest, the first in `Deadline.allCases` on a tie.
        var next: (deadline: Deadline, at: Double)? {
            var found: (deadline: Deadline, at: Double)?
            for deadline in Deadline.allCases {
                guard let at = self[deadline] else { continue }
                if found.map({ at < $0.at }) ?? true { found = (deadline, at) }
            }
            return found
        }

        var isEmpty: Bool { next == nil }
    }

    private(set) var phase: Phase
    private(set) var reply: Reply?
    private(set) var mutedForReply: MutedForReply?
    private(set) var afterSpeaking: AfterSpeaking?
    /// Session updates queued and not yet told; their texts stay in
    /// `VoiceCall`.
    private(set) var pendingUpdates = 0
    /// The turn in hand: nil for none, else its words so far (a cough's
    /// "." is a turn of none).
    private(set) var heard: Int?
    private(set) var gateOpen = false
    /// Words of the last sound may still be on their way until then
    /// (`VoiceText.recognitionLag` after the gate closed).
    private(set) var wordsMayComeUntil: Double = -.infinity
    /// The voice was stopped, or the reply taken back, for the turn in
    /// progress: a turn of no words then asks the mind to ask.
    private(set) var cutInThisTurn = false
    /// Woken by a wake phrase heard mid-turn: the turn, when it ends, is
    /// what came after the phrase.
    private(set) var wokeThisTurn = false
    /// The mind's process is running: a turn sent to one that isn't fails
    /// at once (`VoiceBrain.send`).
    private(set) var mindAlive = true
    private(set) var deadlines = Deadlines()
    /// A call-back, connected and waiting for its opening: updates held
    /// until it comes, and told with it in one message (`VoiceCall.connect`).
    private(set) var awaitingOpening: Bool
    /// The owner started this call on a session whose call-back was still
    /// armed (owner, 2026-12-13): it stays armed while the agent works,
    /// and is used up once the call tells the session's news (an update
    /// of `news`, sent to the mind). Untold at the end, it stays, and
    /// rings with it. The mind's own call-back takes its place.
    private(set) var callBackFromBefore: Bool
    /// The mind armed its own call-back over the one from before: called
    /// off (talked over, or another reply begun), the one from before is
    /// put back, unless the news was told since (2026-12-13,
    /// `VoiceText.callBackPutBack`).
    private(set) var callBackSetAside = false
    /// A call-back's goodbye talked over with words in hand: whether it is
    /// called off waits for the turn as it ends (the owner, 2026-12-13).
    /// A goodbye of the user's own (`Turn.goodbye`) keeps it and hangs up;
    /// any other turn calls it off. Still armed meanwhile, as owed.
    private(set) var callBackTalkedOver: AfterSpeaking?
    /// The safety net after a call-back was called off by talking over its
    /// goodbye: the mind's `end_call` in the reply to that turn (or, the
    /// call-back called off with no words in hand, to the next turn), or
    /// in the reply to a goodbye of the user's straight after, puts the
    /// call-back back and the call ends with it kept. Any other turn, an
    /// update told, a quiet or a new call-back clears it.
    private(set) var callBackNet: Net?
    enum Net: Equatable {
        /// The turn still to end: the reply begun for it.
        case nextTurn
        case reply(Int)
    }
    /// A call-back owed: a goodbye in progress, or one talked over whose
    /// turn is still to end.
    var callBackOwed: Bool { afterSpeaking?.action == .callBack || callBackTalkedOver != nil }
    /// A call-back in the balance: owed, talked over, or just called off
    /// with the net still out. Short refusals count only then
    /// (`VoiceText.refusesCallBack`).
    var callBackAtStake: Bool { callBackOwed || callBackNet != nil }
    /// Among the updates waiting: news of the call's own session.
    private(set) var newsPending = false
    /// Unmuted while the turn kept at the mute was still ending: hearing
    /// again once it has ended, so its last words are in it and what was
    /// said to the room meanwhile is not (`VoiceText.keptTurnEndHearsAgain`).
    /// Every way into a quiet sets it back, so a second mute can't keep it.
    private(set) var hearsAgainAtKeptTurnEnd = false
    private var nextReply = 1
    /// Whether the reply's watchdog gives the reply up (S4, S5). Off in the
    /// call: the call never had a watchdog, and the owner chooses its
    /// behaviour from real numbers first (2026-12-13). Off, it only counts
    /// (`.count(.replyWatchdog)`), and looks again 30 s on.
    var watchdogActs: Bool

    /// Ringing: a call-back Wortel rings (`VoiceCallback`); otherwise the
    /// call is starting. `callingBack`: it opens with what happened (rung,
    /// or a missed call returned), told as the first update.
    init(ringing: Bool = false, callingBack: Bool = false, callBackArmed: Bool = false, watchdogActs: Bool = false) {
        self.watchdogActs = watchdogActs
        phase = ringing ? .ringing : .starting
        awaitingOpening = callingBack
        callBackFromBefore = callBackArmed
    }

    /// Muted, asleep, or neither, as the card and `VoiceText`'s rules see it.
    var quiet: VoiceText.Quiet? {
        if case .quiet(let quiet) = phase { return quiet }
        return mutedForReply != nil ? .muted : nil
    }

    /// Where the call settles when the world goes quiet: listening with
    /// nothing in hand, waiting or pending, muted, asleep, or over.
    var isAtRest: Bool {
        switch phase {
        case .quiet, .ended: true
        case .listening:
            reply == nil && mutedForReply == nil && afterSpeaking == nil && callBackTalkedOver == nil
                && pendingUpdates == 0
                && heard == nil && deadlines.isEmpty
        case .ringing, .starting, .thinking, .speaking: false
        }
    }

    // MARK: Events

    /// A turn as the call's rules judged it (`VoiceCall.turnEnded`).
    struct Turn: Equatable {
        var words: Int
        var echo = false
        var fillersOnly = false
        var takesTurn = true
        /// Its last words came late (`TurnEnd.late`): the turn before, whole.
        var late = false
        /// Asleep or muted: it has a wake phrase that isn't the sleep line's
        /// echo.
        var wakes = false
        /// Woken mid-turn: words came after the phrase.
        var restAfterWake = true
        /// The words a speculation was started on (`speculationStep` says
        /// commit).
        var matchesSpeculation = false
        var trailedOff = false
        /// The call's own fact: its voice was in a reply, or giving way at
        /// one, as the turn ended. The kept turn's answer and a nod go by
        /// it, not by the core's reply (nil: the core's, for its tests).
        var overReply: Bool?
        /// The call's fact: the turn is itself a goodbye
        /// (`VoiceText.isGoodbye`), judged on its words as it ends.
        var goodbye = false
        /// The call's fact: the turn says not to call back
        /// (`VoiceText.refusesCallBack`). The call-back is called off and
        /// stays off: no safety net puts it back.
        var refusesCallBack = false
    }

    /// Words as they come (`VoiceCall.wordsArrived`).
    struct Words: Equatable {
        /// The turn in hand's words so far, these with them.
        var inHand: Int
        var echo = false
        var takesTurn = false
        /// They take back a reply held before any of it was heard
        /// (`VoiceText.takesTurnBack`, judged on the words without the
        /// voice's echo, as the call does); by default, any words in hand.
        var takesBack: Bool
        /// A final with a wake phrase.
        var wakes = false
        /// A speculation may go on with them (`speculationStep` keeps it).
        var keepsSpeculation = true
        /// Over the voice with the gate shut, they pass `ungatedStop`.
        var stopsUngated = false

        init(inHand: Int, echo: Bool = false, takesTurn: Bool = false, takesBack: Bool? = nil, wakes: Bool = false,
             keepsSpeculation: Bool = true, stopsUngated: Bool = false) {
            self.inHand = inHand
            self.echo = echo
            self.takesTurn = takesTurn
            self.takesBack = takesBack ?? (inHand > 0)
            self.wakes = wakes
            self.keepsSpeculation = keepsSpeculation
            self.stopsUngated = stopsUngated
        }
    }

    enum Tool: Equatable { case endCall, callBack, sleep, stayQuiet, other }
    enum Device: Equatable { case began, microphoneBack, cutAgain, done, failed }

    enum Event: Equatable {
        // The person.
        /// A press carries the call's fact: the words in its turn in hand
        /// (`listener.currentTurn`), which include words still undecided
        /// as echo, of which the core was never told (nil: the core's own
        /// count, for its tests).
        case press(VoiceText.QuietButton, wordsInHand: Int? = nil)
        case toggle, answer, hangUp, cardReplaced, ringRanOut
        // Hearing.
        case gate(open: Bool), words(Words), turn(Turn), keptTurnEnded
        /// The listener says the words look whole, and `VoiceCall`'s own
        /// start rule (fewer than the limit, not echo, the mind idle) passed.
        case speculate
        // The mind, about the reply it was sent as.
        case mindText(reply: Int), mindToolStarting(reply: Int), mindTool(Tool, reply: Int)
        case mindDone(reply: Int), mindError(reply: Int)
        /// The process exited (`VoiceBrain.exited`).
        case mindGone
        // The voice, about the reply it is saying.
        case voiceAudible(reply: Int), voicePlayed(reply: Int)
        /// `nodAnswers`: a backchannel kept from over it answered its closing
        /// question (`VoiceText.nodAnswers`), judged when it finished.
        case voiceFinished(reply: Int, nodAnswers: Bool)
        /// The call's fact: it stopped the voice it was playing, not at the
        /// reply's end: talked over or taken back (`talkedOver`), or another
        /// reply begun in its place. The only call-off of an owed hang-up
        /// or mute the room can cause; a call-back's, talked over with
        /// words in hand, waits for the turn (`callBackTalkedOver`).
        case voiceStopped(talkedOver: Bool)
        /// The sentence a break-in for an update waits for is ending.
        case breakPoint(reply: Int)
        // Audio.
        case device(Device)
        // Sessions and the call's edges. `news`: the update is the call's
        // own session's (its answer, a question, an error), not another
        // session's call waiting.
        case update(news: Bool), connected, startFailed
        // Time.
        case deadline(Deadline)
    }

    enum Effect: Equatable {
        enum Message: Equatable {
            case turn(mutedNote: Bool, trailedOff: Bool), wakeTurn, noWords, trailedOff, nod, update
        }
        enum MindOrder: Equatable { case interrupt, dropReply, withdraw, cancel, turnDropped, brokeIn }
        enum VoiceOrder: Equatable {
            case beginReply(Int), finishReply(Int), announce(OwnLine, reply: Int)
            case hold, release, duck, resume, stop, stopQuietly, discard, cut, carryOn
            /// Break in for an update at the end of the sentence, if enough
            /// of the reply is left (`VoiceText.breaksIn`, judged outside).
            case considerBreakingIn
        }
        enum EarsOrder: Equatable {
            /// End the turn in hand now (a mute with words in hand).
            case endTurnNow
            /// Drop what was heard and all still to come of it.
            case forget
            /// Drop the turn in hand (echo).
            case discard
            case cut, carryOn
        }
        /// The core took the call's fact where its own model said otherwise.
        enum Fact: String, Equatable {
            case voiceFinished = "voice-finished", overReply = "over-reply", mindTool = "mind-tool"
            case mindError = "mind-error", wordsInHand = "words-in-hand"
        }
        enum Counter: Equatable { case replyWatchdog, keptTurnLost, adopted(Fact), callBackPutBack }

        /// Ask the mind, as reply `reply` (`VoiceBrain.userSaid` or
        /// `sessionUpdate`).
        case send(Message, reply: Int)
        case mind(MindOrder)
        case voice(VoiceOrder)
        case ears(EarsOrder)
        case callback(armed: Bool)
        /// Everything let go: the interpreter's whole teardown.
        case end(End)
        case count(Counter)
    }

    /// The state after `event` at `now`, and what the call must do. Takes
    /// any event in any state, and ignores what doesn't apply.
    mutating func handle(_ event: Event, at now: Double) -> [Effect] {
        var out: [Effect] = []
        if case .ended = phase { return out }
        switch event {
        case .press(let button, let words):
            guard isLive else { break }
            step(VoiceText.quietStep(button, quiet: quiet), wordsInHand: words, now, &out)
        case .toggle:
            guard isLive else { break }
            // A sleep, or back: neither reads the words in hand.
            step(VoiceText.toggleStep(quiet: quiet), wordsInHand: nil, now, &out)
        case .answer:
            if phase == .ringing { phase = .starting }
        case .hangUp:
            end(.hungUp, &out)
        case .cardReplaced:
            end(.replaced, &out)
        case .ringRanOut:
            if phase == .ringing { end(.missed, &out) }
        case .gate(let open):
            gate(open, now, &out)
        case .words(let words):
            self.words(words, now, &out)
        case .turn(let turn):
            self.turn(turn, now, &out)
        case .keptTurnEnded:
            guard isLive else { break }
            if VoiceText.keptTurnEndHearsAgain(unmutedWhileEnding: hearsAgainAtKeptTurnEnd,
                                               mutingNow: mutedForReply != nil) {
                out.append(.ears(.forget))
                heard = nil
            }
            hearsAgainAtKeptTurnEnd = false
            // Not sent after all (no words, echo, fillers, a nod), or never
            // handed on: muted as any mute.
            if mutedForReply == .awaitingTurn { goQuiet(.muted, now, &out) }
        case .speculate:
            speculate(now, &out)
        case .mindText(let id), .mindToolStarting(let id):
            if let reply, reply.id == id, reply.kind == .mind, !reply.mindDone { watch(now) }
        case .mindTool(let tool, let id):
            mindTool(tool, id, now, &out)
        case .mindDone(let id):
            mindDone(id, now, &out)
        case .mindError(let id):
            let ours = reply.map { $0.id == id && $0.kind == .mind && !$0.mindDone } ?? false
            if ours {
                mindFailed(.error, now, &out)
            } else if isLive, afterSpeaking != nil || mutedForReply != nil {
                // The call's fact: an error came while a hang-up or mute is
                // owed, or muted for a reply. It acts on it (`onError`), so
                // the core does, whatever its own reply says.
                out.append(.count(.adopted(.mindError)))
                mindFailed(.error, now, &out)
            }
        case .mindGone:
            mindAlive = false
            mindFailed(.stopped, now, &out)
        case .voiceAudible(let id):
            voiceAudible(id, now)
        case .voicePlayed(let id):
            if reply?.id == id { watch(now) }
        case .voiceFinished(let id, let nodAnswers):
            voiceFinished(id, nodAnswers: nodAnswers, now, &out)
        case .voiceStopped(let talkedOver):
            // The call stopped what it was playing: what that reply asked
            // for after it goes (S7). Its own reply model the core keeps.
            guard isLive else { break }
            if talkedOver, let after = afterSpeaking, after.action == .callBack {
                if (heard ?? 0) > 0 {
                    // Its fate is the turn's, as it ends.
                    afterSpeaking = nil
                    callBackTalkedOver = after
                } else {
                    dropAfterSpeaking(&out)
                    callBackNet = .nextTurn
                }
                break
            }
            dropAfterSpeaking(&out)
        case .breakPoint(let id):
            guard reply?.id == id, mayBreakIn(now) else { break }
            reply = nil
            phase = .listening
            out += [.voice(.stopQuietly), .mind(.brokeIn)]
        case .device(let device):
            self.device(device, now, &out)
        case .update(let news):
            update(news: news, now, &out)
        case .connected:
            guard phase == .starting else { break }
            // The mind stopped while the call prepared: `begin` throws.
            if mindAlive { phase = .listening } else { end(.failed, &out) }
        case .startFailed:
            switch phase {
            case .ringing: end(.missed, &out)
            case .starting: end(.failed, &out)
            case .listening, .thinking, .speaking, .quiet, .ended: break
            }
        case .deadline(let deadline):
            guard let at = deadlines[deadline], now >= at else { break }
            deadlines[deadline] = nil
            fired(deadline, now, &out)
        }
        settle(now, &out)
        return out
    }

    // MARK: The person

    fileprivate var isLive: Bool {
        switch phase {
        case .listening, .thinking, .speaking, .quiet: true
        case .ringing, .starting, .ended: false
        }
    }

    private mutating func step(_ step: VoiceText.QuietStep, wordsInHand fact: Int?, _ now: Double,
                               _ out: inout [Effect]) {
        // Mute or the moon while a call-back's goodbye is owed: the call
        // ends now, as it was about to, the call-back kept armed (the
        // owner, 2026-12-13; `VoiceCall.carryOut`). Words in hand too.
        // The call's count of the words in hand, not the core's: words
        // still undecided as echo were never told it.
        let words = fact ?? (heard ?? 0)
        // A goodbye talked over and a mute with words in hand: the kept
        // turn decides, as any turn would (a goodbye keeps the call-back).
        let turnDecides = callBackTalkedOver != nil && VoiceText.muteTurn(step, wordsInHand: words) == .answered
        let owed = afterSpeaking?.action == .callBack || (callBackTalkedOver != nil && !turnDecides)
        if VoiceText.pressHangsUpForCallBack(step, callBackOwed: owed) {
            if reply != nil { out.append(.voice(.stop)) }
            return end(.callBack, &out)
        }
        switch step {
        case .mute:
            if step == .mute, let fact, (fact > 0) != ((heard ?? 0) > 0) { out.append(.count(.adopted(.wordsInHand))) }
            if VoiceText.muteTurn(.mute, wordsInHand: words) == .answered {
                muteAnsweringTurn(now, &out)
            } else {
                goQuiet(.muted, now, &out)
            }
        case .sleep:
            // The moon while muted: the same quiet, the sleeping look.
            if case .quiet = phase { phase = .quiet(.asleep) } else { goQuiet(.asleep, now, &out) }
        case .unmute, .wake:
            comeBack(now, &out)
        }
    }

    /// The turn in hand ends now and is answered with the room ignored.
    /// A speculation on it is thrown away: the turn goes whole.
    private mutating func muteAnsweringTurn(_ now: Double, _ out: inout [Effect]) {
        if reply?.speculative == true { throwSpeculation(&out) }
        // A mute owed after the reply goes: this one replaces it. A
        // call-back stays (the owner, 2026-12-13): only talking over the
        // goodbye calls it off.
        if afterSpeaking?.action == .sleep { dropAfterSpeaking(&out) }
        mutedForReply = .awaitingTurn
        hearsAgainAtKeptTurnEnd = false
        deadlines.keptTurn = now + Self.keptTurnLimit
        out.append(.ears(.endTurnNow))
    }

    /// Muted or asleep at once, whatever the voice was doing.
    private mutating func goQuiet(_ quiet: VoiceText.Quiet, _ now: Double, _ out: inout [Effect]) {
        // A mute or the moon during a call-back's goodbye doesn't call the
        // call-back off (the owner, 2026-12-13): the goodbye is cut, and
        // the call ends and rings back as promised.
        if afterSpeaking?.action == .callBack {
            if reply != nil { out.append(.voice(.stop)) }
            return end(.callBack, &out)
        }
        // Talked over, and quiet without its turn (a kept turn lost): not
        // a goodbye of the user's, so called off, as before.
        if let over = callBackTalkedOver {
            callBackTalkedOver = nil
            afterSpeaking = over
        }
        callBackNet = nil
        mutedForReply = nil
        hearsAgainAtKeptTurnEnd = false
        dropAfterSpeaking(&out)
        if let reply {
            if reply.speculative {
                throwSpeculation(&out)
            } else {
                stop(reply, &out)
                // The mind is told what was heard of it (`interrupt`).
                if reply.kind == .mind { out.append(.mind(.interrupt)) }
            }
        }
        out += [.mind(.turnDropped), .ears(.forget)]
        heard = nil
        // Not carried into the first turn back (S6).
        cutInThisTurn = false
        wokeThisTurn = false
        phase = .quiet(quiet)
    }

    /// Back by a click, from a mute or a sleep, or unmuted while the reply
    /// to a mute's words goes on.
    private mutating func comeBack(_ now: Double, _ out: inout [Effect]) {
        if let muted = mutedForReply {
            // The reply plays on, and what it asked for after it (a
            // call-back) still happens: only the mute is called off.
            mutedForReply = nil
            // Unless the turn is still ending, what was said meanwhile is
            // dropped (0b5134f2); still ending, once it has.
            if muted == .awaitingTurn {
                hearsAgainAtKeptTurnEnd = true
            } else {
                out.append(.ears(.forget))
                heard = nil
            }
            return
        }
        guard case .quiet(let quiet) = phase else { return }
        out.append(.ears(.forget))
        heard = nil
        wake(byVoice: false)
        if VoiceText.saysImHere(comingBackFrom: quiet) { announce(.here, now, &out) }
    }

    private mutating func wake(byVoice: Bool) {
        phase = .listening
        wokeThisTurn = byVoice
        cutInThisTurn = false
    }

    // MARK: Hearing

    private mutating func gate(_ open: Bool, _ now: Double, _ out: inout [Effect]) {
        gateOpen = open
        if !open { wordsMayComeUntil = now + VoiceText.recognitionLag }
        // Muted for a reply, the room is ignored entirely (I5, S1).
        guard isLive, mutedForReply == nil, var reply, !reply.speculative else { return }
        defer { self.reply = reply }
        if let givingWay = reply.givingWay {
            // Judged once the words of the sound can no longer be on their
            // way, or at the latest when it gives up.
            deadlines.confirm = open ? givingWay.giveUpAt : min(givingWay.giveUpAt, wordsMayComeUntil)
            return
        }
        guard open else { return }
        switch phase {
        case .thinking:
            // A cough while thinking holds the reply; it doesn't drop it
            // (7ae06c61).
            reply.givingWay = .held(giveUpAt: now + Self.giveUpAfter)
            out.append(.voice(.hold))
            deadlines.confirm = now + Self.giveUpAfter
        case .speaking:
            reply.givingWay = .ducked(giveUpAt: now + Self.giveUpAfter)
            out.append(.voice(.duck))
            deadlines.confirm = now + Self.giveUpAfter
        case .listening, .quiet, .ringing, .starting, .ended:
            break
        }
    }

    private mutating func words(_ words: Words, _ now: Double, _ out: inout [Effect]) {
        guard isLive, mutedForReply == nil else { return }
        if words.echo {
            if reply?.speculative == true { throwSpeculation(&out) }
            heard = nil
            wokeThisTurn = false
            out += [.ears(.discard), .mind(.turnDropped)]
            return
        }
        heard = words.inHand
        if case .quiet = phase {
            if words.wakes { wake(byVoice: true) }
            return
        }
        guard let reply else { return }
        if reply.speculative {
            if !words.keepsSpeculation { throwSpeculation(&out) }
            return
        }
        if reply.isHeld {
            // Any words take back a reply nobody has heard yet.
            if words.takesBack { takeBack(&out) }
            return
        }
        guard words.takesTurn else { return }
        if reply.givingWay != nil || gateOpen { return interrupt(&out) }
        // The gate shut: only a reply of the mind's being spoken, and only
        // words that pass the stricter test.
        guard phase == .speaking, reply.kind == .mind, words.stopsUngated else { return }
        interrupt(&out)
    }

    private mutating func turn(_ turn: Turn, _ now: Double, _ out: inout [Effect]) {
        guard isLive else { return }
        heard = nil
        var answersMute = false
        switch keptTurn(late: turn.late) {
        case nil:
            break
        case true?:
            answersMute = true
        case false?:
            // Only the kept turn's late words are the call's; a turn said
            // meanwhile is nobody's, and the late words after it aren't
            // either.
            mutedForReply = .replying(lateMayJoin: false)
            cutInThisTurn = false
            return
        }
        // A call-back's goodbye talked over: the user's own goodbye keeps
        // it, and the call hangs up as if it had played out; any other
        // turn calls it off (the owner, 2026-12-13).
        let net = callBackNet
        callBackNet = nil
        var netsThisTurn = net == .nextTurn || (net != nil && turn.goodbye && !turn.refusesCallBack && !turn.echo)
        // A turn that takes the turn from the goodbye only as it ends (the
        // gate shut, or the stricter test still waiting): talked over all
        // the same, decided by this turn, as one with words in hand is.
        if !answersMute, takesOverCallBacksGoodbye(turn), let after = afterSpeaking {
            afterSpeaking = nil
            callBackTalkedOver = after
        }
        if let over = callBackTalkedOver, !turn.echo {
            callBackTalkedOver = nil
            if turn.goodbye, !turn.refusesCallBack {
                if let reply {
                    if reply.speculative { throwSpeculation(&out) } else { stop(reply, &out) }
                }
                out.append(.mind(.turnDropped))
                return end(.callBack, &out)
            }
            afterSpeaking = over
            dropAfterSpeaking(&out)
            netsThisTurn = true
        }
        // "Don't call me back": the call-back is off and stays off, and the
        // mind's `end_call` that follows hangs up plainly (no net). One
        // armed before the call goes too: the user said no to being called
        // back (the call cancels it, `Call.cancelCallBack`).
        if turn.refusesCallBack, !turn.echo {
            netsThisTurn = false
            callBackSetAside = false
            if afterSpeaking?.action == .callBack { dropAfterSpeaking(&out) }
            callBackFromBefore = false
        }
        let message = judge(turn, answersMute: answersMute, now, &out)
        cutInThisTurn = false
        if let message {
            if answersMute { mutedForReply = .replying(lateMayJoin: true) }
            beginMindReply(message, now, &out)
        } else if answersMute, mutedForReply == .awaitingTurn {
            goQuiet(.muted, now, &out)
        }
        if netsThisTurn, let reply, reply.kind == .mind, isLive, quietPhase == nil {
            callBackNet = .reply(reply.id)
        }
    }

    /// Muted for a reply, whether a turn that ends is the call's: the one in
    /// hand at the mute, or its late words handed on again while its reply
    /// is under way (`lateMayJoin`). Nil when not muted for one. The call
    /// asks this too (`VoiceCall.turnEnded`): one rule.
    func keptTurn(late: Bool) -> Bool? {
        switch mutedForReply {
        case nil: nil
        case .awaitingTurn?: true
        case .replying(let lateMayJoin)?: late && lateMayJoin
        }
    }

    /// Whether `turn`, ending over a call-back's goodbye still playing with
    /// no words of it in hand before (`callBackTalkedOver` unset), takes
    /// the turn from it: the call interrupts the goodbye for it
    /// (`VoiceCall.turnEnded`), so it is talked over, as at a barge-in.
    private func takesOverCallBacksGoodbye(_ turn: Turn) -> Bool {
        guard callBackTalkedOver == nil, afterSpeaking?.action == .callBack, let reply, reply.kind == .mind,
              !reply.speculative, !turn.echo, keptTurn(late: turn.late) == nil, turn.words > 0,
              turn.takesTurn else { return false }
        return turn.overReply ?? true
    }

    /// Whether `turn`, as it ends, keeps the call-back and hangs up: a
    /// goodbye of the user's over the call-back's goodbye. The call asks
    /// before telling the turn, to keep the user's words in the record.
    func goodbyeKeepsCallBack(_ turn: Turn) -> Bool {
        guard isLive, turn.goodbye, !turn.refusesCallBack, !turn.echo else { return false }
        return callBackTalkedOver != nil || takesOverCallBacksGoodbye(turn)
    }

    /// Muted or asleep by the phase, not counting a mute for a reply.
    var quietPhase: VoiceText.Quiet? {
        if case .quiet(let quiet) = phase { return quiet }
        return nil
    }

    /// What a turn that ended asks of the mind, if anything, with what it
    /// does to the reply in progress on the way.
    private mutating func judge(_ turn: Turn, answersMute: Bool, _ now: Double,
                                _ out: inout [Effect]) -> Effect.Message? {
        if case .quiet = phase {
            guard turn.wakes else { return nil }
            wake(byVoice: true)
        }
        if let reply, reply.speculative {
            if !turn.echo, turn.matchesSpeculation {
                commit(&out)
                return nil
            }
            throwSpeculation(&out)
        }
        if turn.echo {
            wokeThisTurn = false
            out.append(.mind(.turnDropped))
            return nil
        }
        // The turn kept at a mute and not one to answer (no words, fillers,
        // a nod over the reply): no reply begins, the reply in progress is
        // left alone, and the call is muted as any mute
        // (`VoiceText.keptTurnAnswered`).
        // Over a reply by the call's own fact (`overReply`): the call sends
        // the turn or not by it, so the core answers it or mutes by it.
        let overReply = turn.overReply ?? (reply != nil)
        if let fact = turn.overReply, fact != (reply != nil) { out.append(.count(.adopted(.overReply))) }
        if answersMute, turn.words == 0 || turn.fillersOnly || (overReply && !turn.takesTurn) {
            out.append(.mind(.turnDropped))
            return nil
        }
        if wokeThisTurn {
            wokeThisTurn = false
            guard turn.restAfterWake else {
                if reply == nil { announce(.here, now, &out) }
                return nil
            }
            return .wakeTurn
        }
        if turn.words == 0 {
            // Never an answer or a nod (9c92958d).
            if cutInThisTurn, phase == .listening, reply == nil { return .noWords }
            out.append(.mind(.turnDropped))
            if var reply, reply.givingWay != nil {
                playOn(&reply, now, &out)
                self.reply = reply
            }
            return nil
        }
        // Said while it thought: the user went on, whatever the words, even
        // "yes" (8a7a538b).
        if phase == .thinking, reply?.kind == .mind { takeBack(&out) }
        if turn.fillersOnly, reply == nil {
            if cutInThisTurn, phase == .listening { return .trailedOff }
            out.append(.mind(.turnDropped))
            return nil
        }
        if var reply, overReply {
            guard turn.takesTurn else {
                reply.nod = true
                if reply.givingWay != nil { playOn(&reply, now, &out) }
                self.reply = reply
                return nil
            }
            interrupt(&out)
        }
        return .turn(mutedNote: answersMute, trailedOff: turn.trailedOff)
    }

    private mutating func speculate(_ now: Double, _ out: inout [Effect]) {
        // Not while a talked-over call-back waits for this turn: the turn
        // is sent once its fate is known, so the note that it was called
        // off goes with it.
        guard phase == .listening, reply == nil, afterSpeaking == nil, callBackTalkedOver == nil,
              mutedForReply == nil, !wokeThisTurn, mindAlive, (heard ?? 0) > 0 else { return }
        let id = newReply()
        reply = Reply(id: id, kind: .mind, speculative: true)
        deadlines.reply = now + Self.replyLimit
        deadlines.speculation = now + VoiceText.speculationLimit
        out += [.voice(.beginReply(id)), .voice(.hold), .send(.turn(mutedNote: false, trailedOff: false), reply: id)]
    }

    private mutating func commit(_ out: inout [Effect]) {
        guard var reply else { return }
        reply.speculative = false
        self.reply = reply
        deadlines.speculation = nil
        phase = .thinking
        out.append(.voice(.release))
    }

    private mutating func throwSpeculation(_ out: inout [Effect]) {
        reply = nil
        deadlines.speculation = nil
        out += [.mind(.withdraw), .voice(.discard)]
    }

    // MARK: The reply

    private mutating func newReply() -> Int {
        defer { nextReply += 1 }
        return nextReply
    }

    private mutating func watch(_ now: Double) {
        deadlines.reply = now + Self.replyLimit
    }

    private mutating func beginMindReply(_ message: Effect.Message, _ now: Double, _ out: inout [Effect]) {
        // A reply still going (an own line) gives way to it.
        if let reply { stop(reply, &out) }
        let id = newReply()
        reply = Reply(id: id, kind: .mind)
        phase = .thinking
        watch(now)
        out.append(.voice(.beginReply(id)))
        guard mindAlive else {
            // A turn for a process that has stopped fails at once, inside
            // the send (b52dc7b2): it never waits.
            return mindFailed(.stopped, now, &out)
        }
        out.append(.send(message, reply: id))
    }

    private mutating func announce(_ line: OwnLine, _ now: Double, _ out: inout [Effect]) {
        if let reply { stop(reply, &out) }
        let id = newReply()
        reply = Reply(id: id, kind: .ownLine(line), mindDone: true)
        watch(now)
        out.append(.voice(.announce(line, reply: id)))
    }

    /// The reply is over, not by its finish, as the core judges it: the
    /// voice stops. What it asked for after it stays owed until the call
    /// says what became of it (`voiceStopped`, `voiceFinished`): the call
    /// owns the voice, and may have let it play (2026-12-13 review).
    private mutating func stop(_ reply: Reply, _ out: inout [Effect]) {
        self.reply = nil
        out.append(.voice(.stop))
    }

    /// Talked over: the voice stops, and the mind is told what was heard.
    private mutating func interrupt(_ out: inout [Effect]) {
        guard let reply else { return }
        stop(reply, &out)
        phase = .listening
        // A line of the call's own: the mind never said it.
        guard reply.kind == .mind else { return }
        cutInThisTurn = true
        out.append(.mind(.interrupt))
    }

    /// The user went on before any of the reply was heard.
    private mutating func takeBack(_ out: inout [Effect]) {
        guard let reply else { return }
        stop(reply, &out)
        phase = .listening
        cutInThisTurn = true
        out.append(.mind(.dropReply))
    }

    /// The sound came to nothing: the reply plays on.
    private mutating func playOn(_ reply: inout Reply, _ now: Double, _ out: inout [Effect]) {
        guard let givingWay = reply.givingWay else { return }
        reply.givingWay = nil
        deadlines.confirm = nil
        switch givingWay {
        case .held:
            out.append(.voice(.release))
            // Already sounding (`audibleWhileHeld`): it is being spoken.
            if reply.audibleWhileHeld, phase == .thinking {
                reply.audibleWhileHeld = false
                phase = .speaking
                watch(now)
            }
        case .ducked: out.append(.voice(.resume))
        }
    }

    private mutating func dropAfterSpeaking(_ out: inout [Effect]) {
        guard let after = afterSpeaking else { return }
        afterSpeaking = nil
        switch after.action {
        case .callBack:
            out.append(.callback(armed: false))
            // The call-back from before, set aside for this one, is back.
            if callBackSetAside { callBackFromBefore = true }
            callBackSetAside = false
        case .sleep: break
        }
    }

    private mutating func mindTool(_ tool: Tool, _ id: Int, _ now: Double, _ out: inout [Effect]) {
        // An acting tool of a reply no longer wanted, or not yet committed,
        // is refused (`VoiceCall.mayAct`).
        // The call's fact: a tool of the turn it still wants (`wanted`, id
        // not 0) has gone ahead (`VoiceCall.mayAct`). Taken even where the
        // core's own reply says otherwise.
        let ours = reply.map { $0.id == id && $0.kind == .mind && !$0.speculative && !$0.mindDone } ?? false
        guard id != 0, isLive, quietPhase == nil, reply?.speculative != true else { return }
        if ours {
            watch(now)
        } else if tool == .callBack || tool == .sleep {
            out.append(.count(.adopted(.mindTool)))
        }
        let net = callBackNet
        if tool != .stayQuiet, tool != .other { callBackNet = nil }
        switch tool {
        case .endCall:
            dropAfterSpeaking(&out)
            if net == .reply(id) {
                // The safety net: the mind ends the call straight after its
                // goodbye was talked over. The call-back is put back, and
                // the call ends with it kept.
                callBackSetAside = callBackFromBefore
                callBackFromBefore = false
                out += [.callback(armed: true), .count(.callBackPutBack)]
                return end(.callBack, &out)
            }
            end(.tool, &out)
        case .callBack:
            dropAfterSpeaking(&out)
            // A new call-back takes the place of one talked over.
            callBackTalkedOver = nil
            callBackSetAside = callBackFromBefore
            callBackFromBefore = false
            afterSpeaking = AfterSpeaking(action: .callBack, reply: id)
            out.append(.callback(armed: true))
        case .sleep:
            dropAfterSpeaking(&out)
            afterSpeaking = AfterSpeaking(action: .sleep, reply: id)
        case .stayQuiet, .other:
            break
        }
    }

    private mutating func mindDone(_ id: Int, _ now: Double, _ out: inout [Effect]) {
        guard var reply, reply.id == id, reply.kind == .mind, !reply.mindDone else { return }
        reply.mindDone = true
        self.reply = reply
        watch(now)
        out.append(.voice(.finishReply(id)))
        considerBreakingIn(now, &out)
    }

    /// The mind answered with an error (`line` .error), or its process
    /// stopped (.stopped).
    private mutating func mindFailed(_ line: OwnLine, _ now: Double, _ out: inout [Effect]) {
        switch phase {
        case .ringing:
            // There is no call to say it in: a missed call.
            return end(.missed, &out)
        case .starting, .ended:
            // Starting, the mind isn't wired yet: `connected` finds it.
            return
        case .quiet:
            // Muted or asleep: shown, not said, and the call stays quiet
            // (0e87c844).
            return
        case .listening, .thinking, .speaking:
            break
        }
        if reply?.speculative == true { return throwSpeculation(&out) }
        let after = afterSpeaking
        afterSpeaking = nil
        if reply != nil {
            reply = nil
            out.append(.voice(.stop))
        }
        phase = .listening
        // Muted for a reply, the turn still ending or its reply playing:
        // not said, and the call is muted at once; it used to stay
        // muted-for-reply for good. A call-back the reply armed is carried
        // out, as the error line would have (below).
        guard mutedForReply == nil else {
            if after?.action == .callBack { return end(.callBack, &out) }
            return goQuiet(.muted, now, &out)
        }
        announce(line, now, &out)
        // A hang-up or mute the reply asked for is carried out after the
        // error line if it plays to its end (the owner, 2026-12-13, as
        // today); talked over, it is called off with the line (S7).
        if let after, let reply { afterSpeaking = AfterSpeaking(action: after.action, reply: reply.id) }
    }

    private mutating func voiceAudible(_ id: Int, _ now: Double) {
        guard var reply, reply.id == id, !reply.speculative else { return }
        if reply.isHeld {
            reply.audibleWhileHeld = true
            self.reply = reply
            return
        }
        switch phase {
        case .listening, .thinking:
            phase = .speaking
            watch(now)
        case .speaking:
            watch(now)
        case .quiet, .ringing, .starting, .ended:
            // Nothing plays while quiet: impossible here, not relied on.
            break
        }
    }

    /// The call's voice has said its reply to the end: the call's fact,
    /// which the core takes whatever its own model says (a sound it still
    /// takes to be holding or ducking it, the call having played on a
    /// moment before the core's own judgement; another reply it took to be
    /// in progress). A finish proves the reply played on.
    private mutating func voiceFinished(_ id: Int, nodAnswers: Bool, _ now: Double, _ out: inout [Effect]) {
        guard isLive, quietPhase == nil else { return }
        if let reply, reply.id == id, !reply.speculative {
            if reply.givingWay != nil || !reply.mindDone { out.append(.count(.adopted(.voiceFinished))) }
            deadlines.confirm = nil
            return finish(reply, nodAnswers: nodAnswers, now, &out)
        }
        guard afterSpeaking != nil || mutedForReply != nil else { return }
        // Owed, or muted for a reply, and the core took the reply for over
        // already (or another for in progress): the call's voice finishing
        // is what the owed action waits for.
        if case .awaitingTurn? = mutedForReply, afterSpeaking == nil { return }
        out.append(.count(.adopted(.voiceFinished)))
        if let reply, !reply.speculative { stop(reply, &out) }
        carryOut(now, &out)
    }

    /// The voice has said the whole reply.
    private mutating func finish(_ reply: Reply, nodAnswers: Bool, _ now: Double, _ out: inout [Effect]) {
        self.reply = nil
        phase = .listening
        if carryOut(now, &out) { return }
        if reply.nod, nodAnswers { beginMindReply(.nod, now, &out) }
    }

    /// What follows the call's voice finishing: the hang-up or mute owed,
    /// or the mute after a muted reply. True when the call ended or went
    /// quiet.
    @discardableResult
    private mutating func carryOut(_ now: Double, _ out: inout [Effect]) -> Bool {
        if phase != .listening { phase = .listening }
        let after = afterSpeaking
        afterSpeaking = nil
        switch after?.action {
        case .callBack?:
            // The call-back stays armed: it rings once the session reports.
            end(.callBack, &out)
            return true
        case .sleep?:
            goQuiet(.muted, now, &out)
            return true
        case nil:
            break
        }
        if case .replying = mutedForReply {
            goQuiet(.muted, now, &out)
            return true
        }
        return false
    }

    // MARK: Updates

    private mutating func update(news: Bool, _ now: Double, _ out: inout [Effect]) {
        switch phase {
        case .ringing, .ended: break
        default: newsPending = newsPending || news
        }
        switch phase {
        case .ringing, .ended:
            // Ringing, the card says the latest and the call opens with it.
            return
        case .starting:
            pendingUpdates += 1
        case .listening, .thinking:
            // The first update once a call-back is live is its opening.
            awaitingOpening = false
            pendingUpdates += 1
        case .speaking:
            awaitingOpening = false
            pendingUpdates += 1
            considerBreakingIn(now, &out)
        case .quiet(let quiet):
            awaitingOpening = false
            pendingUpdates += 1
            // Asleep, an update wakes the call to say it; muted, it is held.
            if VoiceText.updateWakes(quiet) {
                out.append(.ears(.forget))
                heard = nil
                wake(byVoice: false)
            }
        }
    }

    private func mayBreakIn(_ now: Double) -> Bool {
        guard pendingUpdates > 0, mutedForReply == nil, phase == .speaking, let reply, reply.kind == .mind,
              !reply.speculative, reply.mindDone, reply.givingWay == nil, !reply.nod, afterSpeaking == nil,
              !gateOpen, heard == nil, now >= wordsMayComeUntil else { return false }
        return true
    }

    private func considerBreakingIn(_ now: Double, _ out: inout [Effect]) {
        if mayBreakIn(now) { out.append(.voice(.considerBreakingIn)) }
    }

    // MARK: Audio

    private mutating func device(_ device: Device, _ now: Double, _ out: inout [Effect]) {
        guard isLive else { return }
        switch device {
        case .began:
            out += [.voice(.cut), .ears(.cut)]
            if reply != nil { watch(now) }
        case .microphoneBack:
            out.append(.ears(.carryOn))
        case .cutAgain:
            out.append(.ears(.cut))
        case .done:
            out.append(.voice(.carryOn))
            if reply != nil { watch(now) }
            // The user talking as the voice comes back: it comes back
            // ducked. Never over a muted reply, whose room is ignored (S1).
            guard phase == .speaking, gateOpen, mutedForReply == nil, var reply, !reply.speculative,
                  reply.givingWay == nil else { return }
            reply.givingWay = .ducked(giveUpAt: now + Self.giveUpAfter)
            self.reply = reply
            deadlines.confirm = now + Self.giveUpAfter
            out.append(.voice(.duck))
        case .failed:
            end(.failed, &out)
        }
    }

    // MARK: Time

    private mutating func fired(_ deadline: Deadline, _ now: Double, _ out: inout [Effect]) {
        switch deadline {
        case .reply:
            guard let reply else { return }
            out.append(.count(.replyWatchdog))
            // Counted, and looked at again: the call has no watchdog.
            guard watchdogActs else { return watch(now) }
            if reply.speculative { return throwSpeculation(&out) }
            stop(reply, &out)
            if reply.kind == .mind, !reply.mindDone { out.append(.mind(.cancel)) }
            phase = .listening
            // A reply of the mind's that went quiet says so; a muted one is
            // muted as ever (`settle`); a line of the call's own just stops.
            if mutedForReply == nil, reply.kind == .mind { announce(.tooSlow, now, &out) }
        case .confirm:
            guard var reply, let givingWay = reply.givingWay else { return }
            if gateOpen, now < givingWay.giveUpAt {
                deadlines.confirm = givingWay.giveUpAt
                return
            }
            playOn(&reply, now, &out)
            self.reply = reply
            considerBreakingIn(now, &out)
        case .speculation:
            if reply?.speculative == true { throwSpeculation(&out) }
        case .keptTurn:
            guard mutedForReply == .awaitingTurn else { return }
            out.append(.count(.keptTurnLost))
            goQuiet(.muted, now, &out)
        case .updateRetry:
            // `settle` looks again.
            break
        }
    }

    // MARK: After every event

    /// What follows from the state whatever the event was: a muted reply
    /// that is over mutes the call, deadlines without a reason go, and
    /// updates are told as soon as nothing is in the way (S2, S3).
    private mutating func settle(_ now: Double, _ out: inout [Effect]) {
        guard isLive else { return }
        if case .replying = mutedForReply, reply == nil {
            goQuiet(.muted, now, &out)
        }
        // The talked-over words dropped without a turn (echo, a discard):
        // no goodbye of the user's, so the call-back is called off.
        if let over = callBackTalkedOver, heard == nil, mutedForReply != .awaitingTurn {
            callBackTalkedOver = nil
            afterSpeaking = over
            dropAfterSpeaking(&out)
        }
        if reply == nil { deadlines.reply = nil }
        if reply?.givingWay == nil { deadlines.confirm = nil }
        if reply?.speculative != true { deadlines.speculation = nil }
        if mutedForReply != .awaitingTurn { deadlines.keptTurn = nil }
        guard pendingUpdates > 0, phase == .listening, reply == nil, mutedForReply == nil, heard == nil,
              !awaitingOpening else {
            deadlines.updateRetry = nil
            return
        }
        if gateOpen || now < wordsMayComeUntil {
            deadlines.updateRetry = gateOpen ? now + VoiceText.recognitionLag
                : max(wordsMayComeUntil, now + Self.retryAtLeast)
            return
        }
        deadlines.updateRetry = nil
        pendingUpdates = 0
        // The session's news told: the call-back from before is used up.
        // Not to a mind that is gone: the call says it stopped instead.
        if newsPending, mindAlive {
            callBackFromBefore = false
            callBackSetAside = false
        }
        newsPending = false
        callBackNet = nil
        beginMindReply(.update, now, &out)
    }

    private mutating func end(_ how: End, _ out: inout [Effect]) {
        if case .ended = phase { return }
        out.append(.end(how))
        phase = .ended(how)
        reply = nil
        mutedForReply = nil
        hearsAgainAtKeptTurnEnd = false
        afterSpeaking = nil
        callBackTalkedOver = nil
        callBackNet = nil
        // A call-back the mind armed stays, in place of the one it set
        // aside (`VoiceCallback.ended`).
        callBackSetAside = false
        pendingUpdates = 0
        newsPending = false
        heard = nil
        gateOpen = false
        cutInThisTurn = false
        wokeThisTurn = false
        deadlines = Deadlines()
    }

    // MARK: Invariants

    enum Invariant: String, Equatable, CaseIterable {
        /// I1, I2: thinking or speaking with no reply of the mind's (or an
        /// own line) in flight.
        case busyWithNothingInFlight
        /// I1, I2, S4, S5: a reply nothing bounds.
        case replyWithoutWatchdog
        /// A reply in a phase that can't have one, or the wrong kind for it.
        case replyOutOfPlace
        /// I3: listening, idle, an update untold, and no look again planned.
        case updateUntoldWhileIdle
        /// I4: muted for a reply with no turn coming or no reply playing.
        case mutedForReplyGoingNowhere
        /// I5: a sound, words or a device touched the muted reply.
        case roomTouchedMutedReply
        /// I6, I7: a hang-up or mute still owed in a quiet. (It may outlive
        /// the core's own reply: it waits for the call's word on its voice.)
        case afterSpeakingWithoutReply
        /// I8: a call-back armed during the call with no goodbye pending
        /// (checked from the effects by the tests).
        case callBackArmedWithoutGoodbye
        /// I9: quiet with a reply or muted for one too.
        case quietNotOneThing
        /// I10: held or ducked with no judgement coming.
        case givingWayUnjudged
        /// I11: a speculation outside listening, or not short-lived.
        case speculationShowing
        /// I15: an ended call holding something live.
        case endedHoldingSomething
        /// I15: an ended call did something.
        case actedAfterEnd
        /// I16: "you cut in" carried into a quiet call.
        case staleCutIn
        /// I17: something said while quiet went to the mind.
        case quietHeardByMind
        /// A deadline whose reason is gone.
        case strayDeadline
    }

    /// The safety invariants the state alone can show, for the tests after
    /// every event (and later the app's shadow check after every handler).
    func violations() -> [Invariant] {
        var found: [Invariant] = []
        switch phase {
        case .thinking, .speaking:
            if reply == nil || reply?.speculative == true { found.append(.busyWithNothingInFlight) }
        case .ringing, .starting, .listening, .quiet, .ended:
            break
        }
        if reply != nil, deadlines.reply == nil { found.append(.replyWithoutWatchdog) }
        if let reply {
            let fits: Bool = switch phase {
            case .listening: reply.speculative || reply.kind != .mind
            case .thinking: !reply.speculative
            case .speaking: !reply.speculative && !reply.isHeld
            case .ringing, .starting, .quiet, .ended: false
            }
            if !fits { found.append(.replyOutOfPlace) }
            if reply.givingWay != nil, deadlines.confirm == nil { found.append(.givingWayUnjudged) }
            if reply.speculative, phase != .listening || afterSpeaking != nil || mutedForReply != nil
                || deadlines.speculation == nil { found.append(.speculationShowing) }
        }
        if phase == .listening, mutedForReply == nil, reply == nil, heard == nil, pendingUpdates > 0,
           !awaitingOpening, deadlines.updateRetry == nil { found.append(.updateUntoldWhileIdle) }
        switch mutedForReply {
        case nil:
            break
        case .awaitingTurn?:
            if deadlines.keptTurn == nil { found.append(.mutedForReplyGoingNowhere) }
        case .replying?:
            if reply == nil || reply?.kind != .mind || reply?.speculative == true {
                found.append(.mutedForReplyGoingNowhere)
            }
        }
        // Owed until the call says what became of its reply, but never
        // into a quiet: every way into one carries it out or drops it.
        if afterSpeaking != nil, quietPhase != nil { found.append(.afterSpeakingWithoutReply) }
        if case .quiet = phase {
            if mutedForReply != nil || reply != nil { found.append(.quietNotOneThing) }
            if cutInThisTurn { found.append(.staleCutIn) }
        }
        if case .ended = phase, reply != nil || mutedForReply != nil || afterSpeaking != nil || !deadlines.isEmpty {
            found.append(.endedHoldingSomething)
        }
        let stray = (deadlines.reply != nil && reply == nil)
            || (deadlines.confirm != nil && reply?.givingWay == nil)
            || (deadlines.speculation != nil && reply?.speculative != true)
            || (deadlines.keptTurn != nil && mutedForReply != .awaitingTurn)
            || (deadlines.updateRetry != nil && pendingUpdates == 0)
        if stray { found.append(.strayDeadline) }
        return found
    }

    /// The invariants only an event and its effects can show: nothing done
    /// after the end (I15), the room never touching a muted reply (I5), and
    /// nothing heard while quiet going to the mind (I17).
    static func violations(before: VoiceCallCore, event: Event, effects: [Effect]) -> [Invariant] {
        var found: [Invariant] = []
        if case .ended = before.phase, !effects.isEmpty { found.append(.actedAfterEnd) }
        let hearing: Bool
        var keptTurn = false
        switch event {
        case .gate, .words, .device:
            hearing = true
        case .turn(let turn):
            hearing = true
            keptTurn = before.keptTurn(late: turn.late) ?? false
        case .press, .toggle, .answer, .hangUp, .cardReplaced, .ringRanOut, .keptTurnEnded, .speculate,
             .mindText, .mindToolStarting, .mindTool, .mindDone, .mindError, .mindGone, .voiceAudible,
             .voicePlayed, .voiceFinished, .voiceStopped, .breakPoint, .update, .connected, .startFailed, .deadline:
            hearing = false
        }
        guard hearing else { return found }
        if before.mutedForReply != nil, !keptTurn {
            let touched = effects.contains { effect in
                switch effect {
                case .voice(let order): [.duck, .hold, .stop, .discard, .stopQuietly].contains(order)
                case .mind(let order): order == .interrupt || order == .dropReply
                case .send: true
                case .ears, .callback, .end, .count: false
                }
            }
            if touched { found.append(.roomTouchedMutedReply) }
        }
        if case .quiet = before.phase {
            // The user's words, that is: a wake turn is what came after the
            // phrase, and an update is the session's.
            let sent = effects.contains { effect in
                guard case .send(let message, _) = effect else { return false }
                switch message {
                case .turn, .noWords, .trailedOff, .nod: return true
                case .wakeTurn, .update: return false
                }
            }
            if sent { found.append(.quietHeardByMind) }
        }
        return found
    }
}

// MARK: What the call does on the core's word

extension VoiceCallCore {
    /// How the call came back from a mute or a sleep.
    enum Back: String, Equatable, CaseIterable { case click, voice, update }

    /// One thing the call does on the core's word, for the part of the call
    /// the core decides (`docs/voice-call.md`, "The call's core"): the quiet
    /// (mute, sleep, muted for a reply with its kept turn) and the hang-up or
    /// mute a reply asks for, with the call-back it arms. Each is done by one
    /// function of `VoiceCall`'s (`perform`), and nothing else there does it.
    enum Call: Equatable {
        /// Muted with words in hand: the turn ends now (`.ears(.endTurnNow)`),
        /// a speculation on it is thrown away, the card shows the mute.
        case muteForReply
        /// Unmuted while the kept turn's reply goes on: hearing again, from
        /// now when `forget`, else from the kept turn's end (`hearAgain`).
        case unmuteDuringReply(forget: Bool)
        /// Muted or asleep at once: the reply in progress stopped and the
        /// mind told, the turn in hand dropped, the card quiet. `noted`: a
        /// mute the reply asked for, whose line the record has already.
        case goQuiet(VoiceText.Quiet, noted: Bool)
        /// The moon while muted: the same quiet, the sleeping look.
        case muteBecomesSleep
        /// Back from `from`. By a click, the voice says "I'm here." when
        /// `saysHere`; by voice, the turn says the rest (`turnEnded`).
        case comeBack(from: VoiceText.Quiet, how: Back, saysHere: Bool)
        /// The kept turn ended after an unmute: what was said since goes.
        case hearAgain
        /// A reply asked for a hang-up (`callBack`) or a mute once spoken.
        case owe(AfterSpeaking.Action)
        /// That reply ended another way: called off, and the record loses
        /// its line. `talkedOver`: by the user, which the card says.
        case callOff(AfterSpeaking.Action, talkedOver: Bool)
        case armCallBack, disarmCallBack
        /// The call-back called off a moment ago, put back by the safety
        /// net (`callBackNet`) as it was armed.
        case putBackCallBack
        /// The user said not to call back (`Turn.refusesCallBack`): every
        /// call-back of the session goes, one armed before the call too.
        case cancelCallBack
        /// The call ends with the call-back armed, `by` how.
        case hangUpForCallBack(by: EndedBy)
    }

    /// One event's work for the call: what it does on the core's word, and
    /// the effects it still decides and does itself, which the core only
    /// shadows.
    struct Step: Equatable {
        var calls: [Call] = []
        var shadowed: [Effect] = []
    }

    /// The step for `event`, which took the core from `before` to `after`
    /// with `effects`. Pure: a transition of the quiet or of the owed
    /// action becomes its call, and so do the effects only those
    /// transitions make; every other effect is the call's own.
    static func step(before: VoiceCallCore, event: Event, effects: [Effect], after: VoiceCallCore) -> Step {
        var step = Step()
        let ended: Bool = if case .ended = after.phase { true } else { false }
        let was = before.quietPhase, now = after.quietPhase
        let kind = event.kind
        let hearing: Set<EventKind> = [.gate, .words, .turn]
        var covered = [Bool](repeating: false, count: effects.count)
        func cover(_ match: (Effect) -> Bool) {
            for (index, effect) in effects.enumerated() where match(effect) { covered[index] = true }
        }

        // The owed action called off, unless carried out (the call ended,
        // or went quiet at its reply's end) or moved to the error line said
        // in its reply's place (`mindFailed`).
        var owed: Call?
        if before.afterSpeaking != after.afterSpeaking {
            if let old = before.afterSpeaking {
                let carriedOut = ended || (kind == .voiceFinished && now != nil)
                let moved = after.afterSpeaking?.action == old.action && (kind == .mindError || kind == .mindGone)
                let talkedOver = if case .voiceStopped(true) = event { true } else { hearing.contains(kind) }
                // Set aside for the turn to decide (`callBackTalkedOver`):
                // not called off yet.
                let aside = after.callBackTalkedOver != nil && before.callBackTalkedOver == nil
                if !carriedOut, !moved, !aside { step.calls.append(.callOff(old.action, talkedOver: talkedOver)) }
            }
            if let new = after.afterSpeaking, new.action != before.afterSpeaking?.action || kind == .mindTool {
                owed = .owe(new.action)
            }
        }

        // The talked-over call-back called off as its turn ended (or its
        // words were dropped), not kept by a goodbye of the user's.
        if before.callBackTalkedOver != nil, after.callBackTalkedOver == nil, !ended {
            step.calls.append(.callOff(.callBack, talkedOver: true))
        }

        let endedBy: EndedBy = switch kind {
        case .press, .toggle: .pressForCallBack
        case .turn: .goodbyeOverGoodbye
        case .mindError, .mindGone: .mutedError
        default: .tool
        }
        var muteForReply = false
        for (index, effect) in effects.enumerated() {
            switch effect {
            case .callback(let on):
                let putBack = effects.contains(.count(.callBackPutBack))
                step.calls.append(on ? (putBack ? .putBackCallBack : .armCallBack) : .disarmCallBack)
            case .end(.callBack):
                step.calls.append(.hangUpForCallBack(by: endedBy))
            case .ears(.endTurnNow):
                step.calls.append(.muteForReply)
                muteForReply = true
            case .ears(.forget):
                // With the transition it belongs to, below, or alone.
                break
            default:
                continue
            }
            covered[index] = true
        }
        if muteForReply {
            // The speculation on the kept turn, thrown away.
            cover { $0 == .mind(.withdraw) || $0 == .voice(.discard) }
        }

        // A turn of the call's that says not to call back: after any
        // disarm above, which may have put one from before back.
        if case .turn(let turn) = event, turn.refusesCallBack, !turn.echo, before.isLive,
           before.keptTurn(late: turn.late) != false {
            step.calls.append(.cancelCallBack)
        }

        let forgets = effects.contains(.ears(.forget))
        var transition = false
        if !ended {
            if was == nil, let now {
                step.calls.append(.goQuiet(now, noted: kind == .voiceFinished && before.afterSpeaking?.action == .sleep))
                transition = true
                cover {
                    [.voice(.stop), .voice(.discard), .mind(.interrupt), .mind(.withdraw), .mind(.turnDropped)]
                        .contains($0)
                }
            } else if was == .muted, now == .asleep {
                step.calls.append(.muteBecomesSleep)
            } else if let was, now == nil {
                let how: Back = switch kind {
                case .words, .turn: .voice
                case .update: .update
                default: .click
                }
                let here = effects.contains { if case .voice(.announce(.here, _)) = $0 { true } else { false } }
                step.calls.append(.comeBack(from: was, how: how, saysHere: how == .click && here))
                transition = true
                if how == .click {
                    cover { if case .voice(.announce(.here, _)) = $0 { true } else { false } }
                }
            } else if was == nil, now == nil, before.mutedForReply != nil, after.mutedForReply == nil,
                      kind == .press || kind == .toggle {
                step.calls.append(.unmuteDuringReply(forget: forgets))
                transition = true
            }
        }
        if forgets, !transition, !ended { step.calls.append(.hearAgain) }
        if let owed { step.calls.append(owed) }
        step.shadowed = zip(effects, covered).filter { !$0.1 }.map(\.0)
        return step
    }
}
#endif
