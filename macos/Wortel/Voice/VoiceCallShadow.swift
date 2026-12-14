#if DEBUG
import Foundation

/// `VoiceCallCore` run beside the call (`docs/voice-call.md`, "The call's
/// core"). `VoiceCall` feeds it the same events it handles, at the place it
/// handles them (`VoiceCallCore.Site`). For the part the core decides, the
/// quiet and the hang-up or mute a reply asks for, each event's step
/// (`VoiceCallCore.step`) is handed to `perform`, which does its calls; the
/// rest of the core's effects are read for the ids and the call-back they
/// carry and otherwise dropped, the call doing that part itself (shadow
/// mode). After the events of one turn of the main loop the two are
/// compared (`VoiceCallCore.differences`): for the shadowed part, whether
/// the call decided as the core would; for the part the core decides,
/// whether the call shows what the core's phase implies. Differences,
/// broken invariants and odd moments go to the `voice-call` log, and the
/// recording's events when Record This Call is on, in fixed words only
/// (`VoiceCallShadowBook`). Nothing asserts, and a difference is only
/// counted.
///
/// Main thread only, as the call is. One timer feeds the core its own
/// deadlines; another looks again at a difference not yet settled. Both
/// do nothing else.
@MainActor
final class VoiceCallShadow {
    typealias Core = VoiceCallCore

    private(set) var core: Core
    private var book = VoiceCallShadowBook()
    private let origin = ProcessInfo.processInfo.systemUptime
    private var now: Double { ProcessInfo.processInfo.systemUptime - origin }

    /// The call's own view of the same things (`VoiceCall.shadowView`).
    var callView: (() -> Core.Snapshot)?
    /// A line for the recording's events (`VoiceListener.mark`).
    var mark: ((String) -> Void)?
    /// A line for the log.
    var log: ((String) -> Void)?
    /// Does one call of the core's (`VoiceCall.perform`), right after the
    /// event that made it is handled.
    var perform: ((Core.Call) -> Void)?

    /// The core's reply the mind is answering (the last one sent), and the
    /// one the voice is saying (the last begun or announced): the ids a
    /// mind or voice event of the call's is fed with.
    private var mindReply: Int?
    /// How many mind replies the core has begun (to a gone mind too, which
    /// fails at once): whether an event's handling answered a turn.
    private(set) var mindRepliesBegun = 0
    private var voiceReply: Int?
    /// Armed by the core's effects, which say when the call-back is.
    private var armed = false

    /// Sites open, nested: their events are fed in the order the sites
    /// opened, once the outermost has closed, so an event a handler causes
    /// inside itself (a send to a stopped mind erring at once) comes after
    /// the event that caused it.
    private var depth = 0
    private var pending: [(site: Core.Site?, event: (() -> Core.Event?)?)] = []
    private var lastEvent = "none"
    /// Events of a batch are being handled: an event a call's work causes
    /// is handled after the batch, in order.
    private var resolving = false
    /// Calls of the event being handled still to be done after this one.
    private var callsLeft = 0
    private var deadlineWork: DispatchWorkItem?
    private var deadlineAt: Double?
    private var compareQueued = false
    private var lookAgain: DispatchWorkItem?
    private var ending = false
    private var finished = false

    init(ringing: Bool, callingBack: Bool, callBackArmed: Bool = false) {
        core = Core(ringing: ringing, callingBack: callingBack, callBackArmed: callBackArmed)
    }

    /// An event at a site whose handler opens no other. The event is made
    /// when it is fed, so a reply's id is the one the events before it
    /// left (`mindID`, `voiceID`).
    func feed(_ event: @escaping @autoclosure () -> Core.Event, from site: Core.Site) {
        let slot = open(site)
        close(slot, event())
    }

    /// A site's handler begins: its event is told at `close`, once the
    /// handler has judged what it was (nil: nothing for the core).
    func open(_ site: Core.Site) -> Int { slot(site) }

    private func slot(_ site: Core.Site?) -> Int {
        depth += 1
        pending.append((site, nil))
        return pending.count - 1
    }

    func close(_ slot: Int, _ event: @escaping @autoclosure () -> Core.Event?) {
        if pending.indices.contains(slot) { pending[slot].event = event }
        depth -= 1
        guard depth == 0, !resolving else { return }
        resolving = true
        while !pending.isEmpty {
            let batch = pending
            pending = []
            for item in batch {
                guard let event = item.event?() else { continue }
                handle(event, from: item.site)
            }
        }
        resolving = false
        settle()
    }

    /// An event the call needs decided before it goes on (a press, a turn's
    /// end, the voice finishing, an error, an update): handled now, its
    /// calls done before this returns. Inside another site's handler that
    /// is out of order, and said once.
    func drive(_ event: Core.Event, from site: Core.Site) {
        // Out of order: inside a site still open, inside a batch, or
        // between an event's calls, whose later calls were decided before
        // it. After the last (the kept turn ending inside `muteForReply`)
        // it is in order.
        if depth > 0 || resolving || callsLeft > 0 {
            say(book.met(.drivenInside, after: event.code))
            handle(event, from: site)
            return
        }
        handle(event, from: site)
        settle()
    }

    /// The core's id for a mind event: the reply last sent. A mind event
    /// with none is fed as no reply's (0, never an id), and said once.
    var mindID: Int {
        if let mindReply { return mindReply }
        say(book.met(.mindWithoutReply, after: lastEvent))
        return 0
    }

    var voiceID: Int {
        if let voiceReply { return voiceReply }
        say(book.met(.voiceWithoutReply, after: lastEvent))
        return 0
    }

    /// Whether the core still takes the mind for running: a second word
    /// that it stopped is an error of the reply then (`VoiceBrain.send`
    /// says so to every turn).
    var mindAlive: Bool { core.mindAlive }

    /// The call has ended: one last comparison, told at once, and the
    /// summary, then `then` (the recording closing). Inside a handler,
    /// once its events are in.
    func finish(then: (() -> Void)? = nil) {
        if let then { afterFinish.append(then) }
        guard !finished else { return runAfterFinish() }
        guard depth == 0 else {
            ending = true
            return
        }
        finished = true
        deadlineWork?.cancel()
        lookAgain?.cancel()
        if let call = callView?() {
            let found = Core.differences(core: core.view(callBackArmed: armed), call: call)
            for line in book.ended(found, after: lastEvent) { say(line) }
        }
        say(book.summary)
        runAfterFinish()
    }

    private var afterFinish: [() -> Void] = []

    private func runAfterFinish() {
        let work = afterFinish
        afterFinish = []
        for item in work { item() }
    }

    // MARK: Feeding

    private func handle(_ event: Core.Event, from site: Core.Site?) {
        guard !finished else { return }
        if let site, !site.kinds.contains(event.kind) { say(book.met(.siteMismatch, after: event.code)) }
        if case .ended = core.phase {
            // The core has ended and the call goes on: it is stale.
            if !event.kind.ends, let call = callView?(), call.phase != .ended {
                say(book.met(.staleEnded, after: event.code))
            }
            return
        }
        let before = core
        let effects = core.handle(event, at: now)
        book.count()
        lastEvent = event.code
        for effect in effects {
            switch effect {
            case .send(_, let id): mindReply = id
            case .voice(.beginReply(let id)):
                voiceReply = id
                mindRepliesBegun += 1
            case .voice(.announce(_, let id)): voiceReply = id
            case .callback(let on): armed = on
            case .count(let counter): say(book.counted(counter, reply: core.reply?.id, after: event.code))
            case .voice, .mind, .ears, .end: break
            }
        }
        var broken = core.violations() + Core.violations(before: before, event: event, effects: effects)
        if armed, core.afterSpeaking?.action != .callBack {
            if case .ended = core.phase {} else { broken.append(.callBackArmedWithoutGoodbye) }
        }
        for invariant in broken { say(book.broke(invariant, after: event.code)) }
        let calls = Core.step(before: before, event: event, effects: effects, after: core).calls
        let outer = callsLeft
        for (index, call) in calls.enumerated() {
            callsLeft = outer + calls.count - 1 - index
            perform?(call)
        }
        callsLeft = outer
    }

    /// After a batch: the core's next deadline armed, and a comparison
    /// queued for once the main loop's turn is over.
    private func settle() {
        if ending { return finish() }
        let next = core.deadlines.next
        if next?.at != deadlineAt {
            deadlineWork?.cancel()
            deadlineWork = nil
            deadlineAt = next?.at
            if let next {
                let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.fire(next.deadline) } }
                deadlineWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + max(0, next.at - now), execute: work)
            }
        }
        guard !compareQueued else { return }
        compareQueued = true
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.compare() } }
    }

    private func fire(_ deadline: Core.Deadline) {
        deadlineAt = nil
        // The shadow's own timer: from no site of the call's.
        close(slot(nil), .deadline(deadline))
    }

    // MARK: Comparing

    private func compare() {
        compareQueued = false
        guard !finished else { return }
        guard let call = callView?() else {
            say(book.met(.noView, after: lastEvent))
            return
        }
        let found = Core.differences(core: core.view(callBackArmed: armed), call: call)
        let (lines, again) = book.compared(found, at: now, after: lastEvent)
        for line in lines { say(line) }
        lookAgain?.cancel()
        lookAgain = nil
        if let again {
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.compare() } }
            lookAgain = work
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.01, again - now), execute: work)
        }
    }

    private func say(_ line: String?) {
        guard let line else { return }
        log?(line)
        mark?(line)
    }
}
#endif
