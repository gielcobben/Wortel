import AppKit
import AVFoundation
import CoreAudio
import Intents
import os

/// A report from a session that the user asked to be called back about, as
/// it rings, waits or is missed.
@available(macOS 26.0, *)
struct VoiceIncoming {
    weak var session: Session?
    let sessionName: String
    /// The agent that reported, as the call names it
    /// (`VoiceText.agentName`).
    var agent = "the agent"
    var kind: AttentionKind
    var body: String
    /// A finished turn's start (`SessionManager.announceFinishedTurn`): the
    /// call reads no answer older than it.
    var turnSince: Date?

    /// What the ring says happened, in a few words.
    var headline: String {
        let agent = VoiceText.capitalised(agent)
        return switch kind {
        case .needsInput: "\(agent) needs you"
        case .failed: "\(agent) stopped with an error"
        case .turnDone, .finished: "\(agent) finished"
        }
    }
}

/// Calling the user back (`docs/voice-call.md`, "Call back"). The voice's
/// `call_back_when_done` tool arms a callback for the call's session and hangs
/// up; the session's next report (a finished turn, a question, an approval,
/// an error) rings: the voice card in an incoming state, Answer and Decline,
/// for 30 seconds (longer when it began with the display asleep or the
/// screen locked, `VoiceText.ringEnds`), then a missed call on the titlebar's phone until it is
/// returned. Apple's calling frameworks (CallKit, LiveCommunicationKit) are
/// not available to a Mac app (`API_UNAVAILABLE(macos)` in the macOS 27
/// SDK, checked 2026-12-11), so the ring is Wortel's own.
///
/// In memory only: a callback doesn't outlive Wortel, and runs out after two
/// hours (`VoiceText.callbackLasts`).
@available(macOS 26.0, *)
@MainActor
final class VoiceCallback {
    static let shared = VoiceCallback()

    private struct Armed {
        weak var session: Session?
        let since: Date
        /// When the request the call-back waits on reached the session
        /// (`ask_agent`'s send in the arming turn); nil when none went.
        var requestAt: Date?
        /// The end of the last answer a call told before the arming: never
        /// this call-back's answer. One told after it is (it comes into
        /// the call, or rings, as before).
        var toldBefore: Date?
    }
    /// The end of the last answer of a session told in a call: never a
    /// call-back's answer (`VoiceText.callbackAnswered`).
    private var toldEnd: [Session.ID: Date] = [:]

    /// A call told the mind `session`'s answer that ended at `endedAt`:
    /// a call-back armed after it never takes it for its own.
    func answerTold(_ session: Session, endedAt: Date) {
        toldEnd[session.id] = max(toldEnd[session.id] ?? .distantPast, endedAt)
    }
    private var armed: [Session.ID: Armed] = [:] {
        didSet { armedChanged() }
    }
    /// The call-backs waiting, the latest armed first, their sessions still
    /// open and not run out: the titlebar phone's blue dot and Session ▸
    /// Cancel Call-Back's (`VoiceCallBackLook`).
    var waiting: [Session] {
        armed.values.filter { VoiceText.callbackArmed(since: $0.since, now: Date()) }
            .sorted { $0.since > $1.since }.compactMap(\.session)
    }
    private var armedNoticeDue = false
    /// Every change of `armed` (armed, put back, disarmed, cancelled, used
    /// up, rung, run out) is told once, after the change is whole, so the
    /// phone and the menus follow; and so is a call-back running out
    /// (`runOutTimer`), which `waiting` then leaves out.
    private func armedChanged() {
        guard !armedNoticeDue else { return }
        armedNoticeDue = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.armedNoticeDue = false
            NotificationCenter.default.post(name: VoiceCallNotice.changed, object: nil)
            self.timeRunOut()
        }
    }
    /// Fires as the next call-back waiting runs out: the phone loses its
    /// dot then, not when the call-back is next looked at.
    private var runOutTimer: Timer?
    private func timeRunOut() {
        runOutTimer?.invalidate()
        runOutTimer = nil
        guard let at = VoiceCallBackLook.nextRunOut(armedSince: armed.values.map(\.since),
                                                    lasts: VoiceText.callbackLasts, now: Date()) else { return }
        let timer = Timer(fire: at.addingTimeInterval(0.1), interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.runOut() }
        }
        RunLoop.main.add(timer, forMode: .common)
        runOutTimer = timer
    }
    /// The call-backs run out are let go of now, as `look` would later, so
    /// their transcripts stop being watched; `didSet` tells the phone.
    private func runOut() {
        let now = Date()
        let live = armed.filter { VoiceText.callbackArmed(since: $0.value.since, now: now) }
        guard live.count != armed.count else { return armedChanged() }
        VoiceAudio.log.notice("callback: ran out, let go of")
        armed = live
        watchTranscripts()
    }
    /// A session's news that came into a call with it while its call-back
    /// was armed: the call-back stays armed until the call tells it
    /// (`told`), and rings with it if the call ends first (owner,
    /// 2026-12-13).
    private var newsInCall: [Session.ID: (incoming: VoiceIncoming, at: Date)] = [:]
    /// A call-back armed before a call, which the mind's own took the
    /// place of during it (`arm`): put back if the mind's is called off
    /// (`disarm`), unless the call told the news since (`told`);
    /// forgotten when the call ends (2026-12-13).
    private var setAside: [Session.ID: Armed] = [:]
    /// The call-back the call last called off, as it was: the safety net
    /// puts it back (`putBack`) with its own arming and request, not as a
    /// new one. Forgotten when the call ends, or a new one is armed.
    private var calledOff: [Session.ID: Armed] = [:]
    /// The call ringing now, and when it stops being answerable.
    private weak var ringing: VoiceCall?
    private var ringTimer: Timer?
    /// The ring on now: when it began, whether the display was asleep or
    /// the screen locked then, and when it was first seen since (the
    /// display woke or the screen unlocked): how long it rings
    /// (`VoiceText.ringEnds`).
    private var ringSpan: (began: Date, unseen: Bool, seenAt: Date?)?
    private var player: VoiceTonePlayer?
    /// The missed call's card, staying where the call card is until it is
    /// called back (when it turns into the call) or closed.
    private var missedCard: VoiceCallCard?
    /// The Dock icon bouncing while it rings.
    private var attention: Int?
    /// A ring that ran out is ending its call (`ringMissed`): the next ring
    /// waits until its card is the missed call.
    private var handingOn = false
    /// Reports that came while another session's call was ringing: each
    /// rings after it, or is told in the call it opens.
    private var queue: [VoiceIncoming] = []
    /// A call nobody answered, on the titlebar's phone until it is returned
    /// or its session closes.
    private(set) var missed: VoiceIncoming? {
        didSet { NotificationCenter.default.post(name: VoiceCallNotice.changed, object: nil) }
    }
    private weak var manager: SessionManager?
    /// The sessions whose transcript is being read for an answer no report
    /// announces (`look`), and those asked for one more look meanwhile.
    private var looking: Set<Session.ID> = []
    private var lookAgain: Set<Session.ID> = []
    /// The transcripts heard being written (`VoiceTranscriptWatch`), one per
    /// session with a callback armed or a call on, while its agent is
    /// Claude Code (`watchTranscripts`).
    private var watches: [Session.ID: VoiceTranscriptWatch] = [:]
    private var resolving: Set<Session.ID> = []
    /// Each session's last answer by the hook (`stopped`), so a callback
    /// armed a moment after it still has its answer.
    private var lastStop: [Session.ID: (at: Date, message: String?)] = [:]
    private var screensAsleep = false
    private var observers: [NSObjectProtocol] = []

    private init() {
        let center = NSWorkspace.shared.notificationCenter
        observers = [
            center.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screensAsleep = true }
            },
            center.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.screensAsleep = false
                    self?.ringSeen("the display woke")
                }
            },
            DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.ringSeen("the screen unlocked") }
            },
            // A call starting, ending or changing state: which transcripts
            // are heard follows it.
            NotificationCenter.default.addObserver(forName: VoiceCallNotice.changed, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.watchTranscripts() }
            },
        ]
    }

    // MARK: Arming

    /// "Call me back": the next report from `session` rings, or its answer
    /// found in its transcript when a report says nothing (`look`). One
    /// look now too: the turn may have ended a moment before.
    func arm(_ session: Session, manager: SessionManager? = nil, requestAt: Date? = nil) {
        if let manager { self.manager = manager }
        calledOff[session.id] = nil
        VoiceAudio.log.notice("callback: armed\(requestAt == nil ? "" : ", for the request sent this turn", privacy: .public)")
        install(Armed(session: session, since: Date(), requestAt: requestAt, toldBefore: toldEnd[session.id]), for: session)
    }

    /// The call-back the call called off a moment ago, put back by the
    /// safety net (`VoiceCallCore.callBackNet`): as it was armed, with its
    /// request and what was told before it. None kept (or run out): armed
    /// anew.
    func putBack(_ session: Session, manager: SessionManager? = nil) {
        guard let entry = calledOff.removeValue(forKey: session.id),
              VoiceText.callbackArmed(since: entry.since, now: Date()) else { return arm(session, manager: manager) }
        if let manager { self.manager = manager }
        VoiceAudio.log.notice("callback: put back as it was armed")
        install(entry, for: session)
    }

    private func install(_ entry: Armed, for session: Session) {
        // Armed by the mind over one from before the call: kept aside, to
        // come back if this one is called off.
        if let earlier = armed[session.id] { setAside[session.id] = earlier }
        armed[session.id] = entry
        // An answer the hook told of a moment before counts; the look below
        // then finds the callback used up.
        if let stop = lastStop[session.id], let manager,
           VoiceText.callbackAnswered(armedSince: entry.since, requestAt: entry.requestAt,
                                      toldEndedAt: entry.toldBefore, turnEndedAt: stop.at, held: false,
                                      heldSince: nil) {
            VoiceAudio.log.notice("callback: an answer the hook told of a moment before")
            reported(session, kind: .turnDone, body: stop.message.flatMap { AgentAnswer.summary(ofMarkdown: $0) } ?? "",
                     manager: manager)
        }
        look(session, retry: false)
        watchTranscripts()
    }

    /// Whether a call-back is armed for `session`: read by the voice call's
    /// shadow core only (`VoiceCallShadow`).
    func isArmed(_ session: Session) -> Bool { armed[session.id] != nil }

    /// "Call me back" called off: the user talked over the goodbye, and the
    /// call stays open. Nothing rings for `session` when it later ends,
    /// unless a call-back armed before the call was set aside for this one
    /// (`VoiceText.callBackPutBack`): that one is armed again.
    func disarm(_ session: Session) {
        // A report queued while the goodbye was said is heard in the call
        // that goes on instead (`VoiceCall.reported`).
        queue.removeAll { $0.session === session }
        let removedEntry = armed.removeValue(forKey: session.id)
        let removed = removedEntry != nil
        if let removedEntry { calledOff[session.id] = removedEntry }
        let earlier = setAside.removeValue(forKey: session.id)
        if let earlier, VoiceText.callBackPutBack(setAsideSince: earlier.since, now: Date()) {
            armed[session.id] = earlier
            VoiceAudio.log.notice("callback: the hang-up was called off, the call-back from before is back")
            return watchTranscripts()
        }
        guard removed else { return }
        VoiceAudio.log.notice("callback: disarmed, the hang-up was called off")
        watchTranscripts()
    }

    /// The call hung up for `session`'s call-back with its news still
    /// untold (`VoiceCall.hangUpKeepingCallBack`): the call-back rings
    /// with it once the end is over, as with news that came into the call
    /// (`newsInCall`, `ended`), whenever it came. An answer from before
    /// `call_back_when_done` was lost at the hang-up, and the ring waited
    /// for an answer that might never come (review of 2d723518).
    func untoldAtHangUp(_ session: Session, kind: AttentionKind, body: String, now: Date = Date()) {
        guard let since = armed[session.id]?.since,
              let at = VoiceText.untoldNewsAtHangUp(armedSince: since, hangUpAt: now) else { return }
        VoiceAudio.log.notice("callback: hung up with the session's news untold, it rings with it")
        // Noted as it came in, with a call-back armed before the call: it
        // is that news, only its time is from before this arming, which
        // kept it from ringing (review of 2026-12-30).
        if let noted = newsInCall[session.id] {
            newsInCall[session.id] = (noted.incoming, at)
            return
        }
        let incoming = VoiceIncoming(session: session, sessionName: session.name,
                                     agent: VoiceText.agentName(session.runningAgent), kind: kind, body: body)
        newsInCall[session.id] = (incoming, at)
    }

    /// The user said not to call back (`VoiceCallCore.Call.cancelCallBack`):
    /// nothing rings for `session` after this call, neither the mind's
    /// call-back nor one armed before the call, nor news queued for it.
    func cancel(_ session: Session, why: String = "the user said not to call back") {
        queue.removeAll { $0.session === session }
        let had = armed.removeValue(forKey: session.id) != nil
            || setAside.removeValue(forKey: session.id) != nil
            || newsInCall[session.id] != nil
        setAside[session.id] = nil
        calledOff[session.id] = nil
        newsInCall[session.id] = nil
        if had { VoiceAudio.log.notice("callback: cancelled, \(why, privacy: .public)") }
        watchTranscripts()
    }

    /// A session closed or archived: nothing of it is kept, rings or shows,
    /// neither its call-back (armed, set aside, called off) nor its news
    /// queued or held for a ring, nor its missed call, nor a call with it
    /// that rings or goes on (`VoiceCall.sessionClosed`). Its blue or red dot
    /// stayed, naming a session that was gone, and once it was freed a
    /// click called the session in front (review of 8120dcb5).
    func forget(_ session: Session) {
        let id = session.id
        let left = VoiceCallBackLook.afterClosing(id, armed: Set(armed.keys), missed: missed?.session?.id)
        let missedHere = missed != nil && left.missed == nil
        let had = armed[id] != nil || setAside[id] != nil || newsInCall[id] != nil || missedHere
            || queue.contains { $0.session === session }
        queue.removeAll { $0.session === session }
        armed = armed.filter { left.armed.contains($0.key) }
        setAside[id] = nil
        calledOff[id] = nil
        newsInCall[id] = nil
        if missedHere {
            closeMissedCard()
            missed = nil
        }
        if had { VoiceAudio.log.notice("callback: its session was closed, forgotten") }
        // Last: nothing of the session's is left for the end to ring with.
        VoiceCall.sessionClosed(session)
        watchTranscripts()
    }

    // MARK: An answer no report announces

    /// Claude Code ends a turn that leaves a background agent running by
    /// reporting itself `working`, not `done` (measured 2026-12-12: a root
    /// `working` without words, 3 to 8 ms after the transcript's
    /// `turn_duration` line), or its `done` is held open by a record of
    /// work still going (`SessionManager.answeredWhileHeld`). Neither
    /// reaches `reported`, and a callback armed for that turn never rang:
    /// the owner was told "I'll call you back", the answer landed 40
    /// seconds later, and nothing happened (2026-12-12, 22:38).
    ///
    /// So the report is the trigger and the transcript confirms: each root
    /// `working`, and each record of a piece of work opening or clearing,
    /// from a session with a callback armed or a call on
    /// (`ReportedStatus.asksForALook`) reads the tail of its transcript
    /// once, off main. The root report comes only when its state or words
    /// change: a turn that never had words ends with none, and the records,
    /// which keep coming while the background work runs, narrow that gap
    /// without closing it. No timer: a `working` in the middle of a turn costs
    /// one small read and rings nothing. Claude Code only: Codex and Pi say
    /// `done` at every turn's end.
    func reportedWorking(_ session: Session, manager: SessionManager) {
        self.manager = manager
        let call = VoiceCall.current.flatMap { $0.state == .ended || $0.state == .ringing ? nil : $0 }
        guard armed[session.id] != nil || call?.sessionIs(session) == true else { return }
        look(session, retry: true)
        // The agent may have just started, or moved to another
        // conversation: the transcript to hear follows it.
        watchTranscripts()
    }

    // MARK: Hearing the transcript

    /// The sessions whose transcript is heard: those with a callback armed
    /// and the one a call is on with, while Claude Code runs there. Every
    /// other watch ends. Each burst of writes asks for one look
    /// (`VoiceTranscriptWatch`), which closes the gap the reports leave: a
    /// turn that never had words ends with no report at all.
    private func watchTranscripts() {
        let call = VoiceCall.current.flatMap { $0.state == .ended || $0.state == .ringing ? nil : $0 }
        var wanted: [Session.ID: Session] = [:]
        for entry in armed.values {
            if let session = entry.session { wanted[session.id] = session }
        }
        if let session = call?.session { wanted[session.id] = session }
        // Heard also when its Claude Code has the hook: the hook is only
        // sooner, and a record lost (cut, refused, never written) would
        // otherwise lose the answer. Each answer is taken once, from
        // whichever comes first (`VoiceCall.heldAnswerTold`, the callback
        // used up).
        wanted = wanted.filter { $0.value.runningAgent == "claude" }
        for id in Array(watches.keys) where wanted[id] == nil {
            watches.removeValue(forKey: id)?.cancel()
        }
        for (id, session) in wanted where !resolving.contains(id) {
            guard let conversation = session.liveConversationID,
                  let cwd = session.runningCwd ?? session.cwd else {
                watches.removeValue(forKey: id)?.cancel()
                continue
            }
            resolving.insert(id)
            Task {
                let url = await Task.detached(priority: .utility) {
                    AgentResumeStore.claudeTranscript(id: conversation, cwd: cwd)
                }.value
                resolving.remove(id)
                hear(session, at: url)
            }
        }
    }

    /// Hear `session`'s transcript at `url`, unless it already is, or it is
    /// no longer wanted.
    private func hear(_ session: Session, at url: URL?) {
        let id = session.id
        let call = VoiceCall.current.flatMap { $0.state == .ended || $0.state == .ringing ? nil : $0 }
        let wanted = (armed[id] != nil || call?.sessionIs(session) == true) && session.runningAgent == "claude"
        guard wanted, let url else {
            watches.removeValue(forKey: id)?.cancel()
            return
        }
        if watches[id]?.url == url { return }
        watches.removeValue(forKey: id)?.cancel()
        watches[id] = VoiceTranscriptWatch(url: url, wrote: { [weak self, weak session] in
            guard let self, let session else { return }
            self.look(session, retry: false)
        }, replaced: { [weak self] in
            guard let self else { return }
            self.watches[id] = nil
            self.watchTranscripts()
        })
        // Said, so a hook that never answered (an rc file's own
        // CLAUDE_CODE_PLUGIN_DIRS, a shell opened before the hook) shows.
        let hooked = AgentHookInbox.shared.usesHook(session)
        VoiceAudio.log.notice("callback: hearing the transcript of \(self.watches.count, privacy: .public) sessions, \(hooked ? "with hook records" : "no hook record", privacy: .public) from this one's Claude Code")
    }

    /// The answer has landed while work it started goes on: a held `done`
    /// (`ReportedStatus.answersWhileHeld`). That is the answer the callback
    /// was asked for, if it landed after the arming; the file is read only
    /// for its words.
    func answeredWhileHeld(_ session: Session, manager: SessionManager) {
        self.manager = manager
        guard let entry = armed[session.id], VoiceText.callbackArmed(since: entry.since, now: Date()),
              VoiceText.callbackAnswered(armedSince: entry.since, requestAt: entry.requestAt,
                                         toldEndedAt: entry.toldBefore, turnEndedAt: nil, held: true,
                                         heldSince: manager.answeredWhileHeld(session)?.since ?? Date())
        else { return }
        let since = entry.since
        Task {
            let message = await Self.read(session).message
            guard armed[session.id]?.since == since, let session = entry.session else { return }
            VoiceAudio.log.notice("callback: answered while work goes on, from its report")
            reported(session, kind: .turnDone, body: message.flatMap { AgentAnswer.summary(ofMarkdown: $0) } ?? "",
                     manager: manager)
        }
    }

    /// One read of `session`'s transcript: does the callback have its
    /// answer, and is a call with it owed one? A look asked for while one
    /// runs is one more after it. `retry`: a look that finds the turn still
    /// running looks once more `callbackLooksAgainAfter` later, since the
    /// report can beat the file by a few milliseconds.
    private func look(_ session: Session, retry: Bool) {
        let id = session.id
        guard session.runningAgent == "claude" else { return }
        if let entry = armed[id], !VoiceText.callbackArmed(since: entry.since, now: Date()) {
            armed[id] = nil
            watchTranscripts()
        }
        guard !looking.contains(id) else {
            lookAgain.insert(id)
            return
        }
        looking.insert(id)
        Task {
            let found = await Self.read(session)
            looking.remove(id)
            defer {
                if lookAgain.remove(id) != nil { look(session, retry: false) }
            }
            let ended = found.ended
            let since = armed[id]?.since
            let requestAt = armed[id]?.requestAt
            let toldBefore = armed[id]?.toldBefore
            let held = manager?.answeredWhileHeld(session)
            if let call = VoiceCall.current, call.sessionIs(session), let ended {
                call.answeredInTranscript(session, endedAt: ended.at, agents: ended.agents, message: found.message)
            }
            if retry, ended == nil {
                try? await Task.sleep(for: .seconds(VoiceText.callbackLooksAgainAfter))
                look(session, retry: false)
                return
            }
            guard let since, armed[id]?.since == since, let manager,
                  VoiceText.callbackAnswered(armedSince: since, requestAt: requestAt, toldEndedAt: toldBefore,
                                             turnEndedAt: ended?.at, held: held != nil, heldSince: held?.since)
            else { return }
            VoiceAudio.log.notice("callback: an answer no report announced, found in the transcript")
            let body = found.message.flatMap { AgentAnswer.summary(ofMarkdown: $0) } ?? ""
            reported(session, kind: .turnDone, body: body, manager: manager)
        }
    }

    /// Claude Code's Stop hook said an answer is written (`AgentHookInbox`),
    /// background work running or not: the signal meant for this moment.
    /// A callback armed before it rings; a call on with the session is
    /// told, once (`VoiceCall.answeredByHook`). A turn Claude carried on
    /// with by itself counts too: "call me back when it's done" said over
    /// an answer already given means that work.
    func stopped(_ session: Session, at: Date, message: String?, running: Int, manager: SessionManager) {
        self.manager = manager
        lastStop[session.id] = (at, message)
        if let call = VoiceCall.current, call.sessionIs(session) {
            call.answeredByHook(session, message: message, running: running)
        }
        guard let entry = armed[session.id], VoiceText.callbackArmed(since: entry.since, now: Date()),
              VoiceText.callbackAnswered(armedSince: entry.since, requestAt: entry.requestAt,
                                         toldEndedAt: entry.toldBefore, turnEndedAt: at, held: false, heldSince: nil)
        else { return }
        VoiceAudio.log.notice("callback: an answer the hook told of")
        reported(session, kind: .turnDone, body: message.flatMap { AgentAnswer.summary(ofMarkdown: $0) } ?? "",
                 manager: manager)
    }

    /// The transcript's turn end and last message, read off main.
    private static func read(_ session: Session) async -> (ended: (at: Date?, agents: Int)?, message: String?) {
        guard let conversation = session.liveConversationID,
              let cwd = session.runningCwd ?? session.cwd else { return (nil, nil) }
        return await Task.detached(priority: .utility) {
            guard let url = AgentResumeStore.claudeTranscript(id: conversation, cwd: cwd),
                  let data = ClaudeTranscriptTail.readTail(of: url) else { return (nil, nil) }
            // Mid-turn, as most writes are, the message isn't needed.
            guard let ended = VoiceText.claudeActivity(data).ended else { return (nil, nil) }
            return (ended, VoiceText.lastClaudeMessage(data))
        }.value
    }

    /// The call with `session` told the mind its news (`VoiceCall.deliverUpdates`),
    /// the first of it queued at `queuedAt`: a call-back armed before then
    /// is used up (owner, 2026-12-13), as the call said what it would
    /// have rung for. One armed after it, the mind's own, stays.
    func told(_ session: Session, queuedAt: Date) {
        newsInCall[session.id] = nil
        if let earlier = setAside[session.id], VoiceText.callBackUsedUp(armedSince: earlier.since, newsQueuedAt: queuedAt) {
            setAside[session.id] = nil
        }
        guard let entry = armed[session.id], VoiceText.callBackUsedUp(armedSince: entry.since, newsQueuedAt: queuedAt)
        else { return }
        armed[session.id] = nil
        VoiceAudio.log.notice("callback: used up, the call told the news")
        watchTranscripts()
    }

    /// A call with `session` started by the user: its missed call is answered.
    /// Its call-back, if one is armed, stays armed (`told`, `ended`).
    /// The missed call's card is closed (a call starting takes its place;
    /// the phone keeps the red dot for another session's).
    func calling(_ session: Session) {
        defer { watchTranscripts() }
        closeMissedCard()
        if missed?.session === session { missed = nil }
    }

    private func closeMissedCard() {
        missedCard?.close()
        missedCard = nil
    }

    /// The missed call, if its session is still open.
    var missedCall: VoiceIncoming? {
        guard let missed, missed.session != nil else { return nil }
        return missed
    }

    // MARK: Reports

    /// Every report a session makes (`SessionManager.raiseReported`), whether
    /// or not anything was armed for it.
    func reported(_ session: Session, kind: AttentionKind, body: String, turnSince: Date? = nil,
                  manager: SessionManager) {
        guard kind != .finished else { return }
        self.manager = manager
        let since = armed[session.id]?.since
        let isArmed = since.map { VoiceText.callbackArmed(since: $0, now: Date()) } ?? false
        if since != nil, !isArmed {
            armed[session.id] = nil
            watchTranscripts()
        }
        let call = VoiceCall.current.flatMap { $0.state == .ended ? nil : $0 }
        let route = VoiceText.callbackRoute(
            armed: isArmed,
            callWithThisSession: call?.sessionIs(session) == true,
            ringing: call?.state == .ringing,
            onAnotherCall: call != nil,
            mayNotRing: isArmed && mayNotRing(),
            goodbyeToCallBack: call?.hangsUpToCallBack == true)
        guard route != .ignore else { return }
        let incoming = VoiceIncoming(session: session, sessionName: session.name,
                                     agent: VoiceText.agentName(session.runningAgent), kind: kind, body: body,
                                     turnSince: turnSince)
        VoiceAudio.log.notice("callback: \(String(describing: route), privacy: .public)")
        if route == .intoCall {
            // Still armed: used up once the call tells it, or rung with
            // when the call ends before it does.
            newsInCall[session.id] = (incoming, Date())
            return
        }
        armed[session.id] = nil
        watchTranscripts()
        switch route {
        case .ignore, .intoCall:
            break
        case .queue:
            queue.append(incoming)
        case .waiting:
            call?.callWaiting(incoming)
        case .missed:
            showMissed(incoming)
        case .ring:
            ring(incoming)
        }
    }

    /// The microphone taken by another app: a call or a meeting going on,
    /// which a ring would talk over. The display asleep or the screen
    /// locked ring all the same (`VoiceText.mayRing`).
    private func mayNotRing() -> Bool {
        !VoiceText.mayRing(displayAsleep: screensAsleep, locked: Self.screenLocked(), micInUse: Self.microphoneInUse())
    }

    // MARK: The ring

    private func ring(_ incoming: VoiceIncoming) {
        guard let manager else { return }
        // One card on screen: a missed call's gives way (its red dot stays).
        closeMissedCard()
        guard let call = VoiceCall.ring(incoming, manager: manager) else { return }
        ringing = call
        attention = NSApp.requestUserAttention(.criticalRequest)
        // Aloud with the display asleep or the lock screen up too: the
        // sound goes to the output as ever, and the card waits behind the
        // lock, there to answer once the owner is in.
        if Self.mayRingAloud() { playRing() }
        let unseen = screensAsleep || Self.screenLocked()
        ringSpan = (Date(), unseen, nil)
        if unseen { VoiceAudio.log.notice("callback: rings with the display asleep or the screen locked") }
        scheduleRingEnd()
    }

    /// The ring's timer, set for when it runs out (`VoiceText.ringEnds`).
    private func scheduleRingEnd() {
        guard let span = ringSpan else { return }
        let end = VoiceText.ringEnds(began: span.began, unseen: span.unseen, seenAt: span.seenAt)
        ringTimer?.invalidate()
        let timer = Timer(timeInterval: max(0, end.timeIntervalSinceNow), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.ringRanOut() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ringTimer = timer
    }

    /// A ring begun unseen is seen: the display woke, or the screen
    /// unlocked. It rings on a little longer, for the owner to get in and
    /// answer.
    private func ringSeen(_ how: String) {
        guard ringing != nil, var span = ringSpan, span.unseen, span.seenAt == nil else { return }
        span.seenAt = Date()
        ringSpan = span
        VoiceAudio.log.notice("callback: \(how, privacy: .public) while it rang")
        scheduleRingEnd()
    }

    /// No answer in its time (`VoiceText.ringEnds`): a missed call.
    private func ringRanOut() {
        guard let call = ringing, call.state == .ringing else { return }
        ringMissed(call)
    }

    /// The ring went unanswered, or its call couldn't start: the call ends,
    /// and its card stays, as the missed call.
    ///
    /// In this order: this ring's sound, timer and Dock bounce stop; the
    /// call ends without the next ring starting from inside it (`ended`,
    /// `handingOn`); its card becomes the missed call while it is still the
    /// one on screen; and only then does a report queued behind it ring.
    /// The next ring used to start inside the call's end: its card took
    /// the slot and closed this one, the `stopRing` after it silenced the
    /// new ring and its timer, so that card sat in "Incoming call" for
    /// good, and the closed card was kept as the missed call, whose Call
    /// Back made a live call with no card (2026-12-13 review).
    func ringMissed(_ call: VoiceCall) {
        guard call === ringing else { return }
        VoiceAudio.log.notice("callback: missed")
        let incoming = call.incoming
        ringing = nil
        stopRing()
        handingOn = true
        let card = call.endKeepingCard()
        handingOn = false
        if let incoming { showMissed(incoming, card: card) } else { card.close() }
        ringNext()
    }

    /// The ringing call was answered: the ring stops, and what came in the
    /// meantime is told in the call.
    func answered(_ call: VoiceCall) {
        guard call === ringing else { return }
        ringing = nil
        stopRing()
        if let incoming = call.incoming, missed?.session === incoming.session { missed = nil }
        let waiting = queue
        queue = []
        for incoming in waiting where incoming.session != nil { call.callWaiting(incoming) }
    }

    /// A call ended: declined while ringing, or hung up with a call still
    /// waiting, which is then a missed call.
    func ended(_ call: VoiceCall, waiting: VoiceIncoming?) {
        if let waiting, waiting.session != nil { missed = waiting }
        // News that came into the call and wasn't told: the call-back
        // still armed for it rings with it, once this end is over (End &
        // Answer starts the next call first: it is a call waiting then).
        if let session = call.session {
            setAside[session.id] = nil
            calledOff[session.id] = nil
        }
        if call !== ringing, let session = call.session, let news = newsInCall.removeValue(forKey: session.id),
           VoiceText.callBackAtEnd(armedSince: armed[session.id]?.since, untoldNewsAt: news.at) == .ringsWithNews,
           let manager {
            VoiceAudio.log.notice("callback: the call ended with the news untold, it rings")
            DispatchQueue.main.async { [weak self, weak session] in
                guard let self, let session else { return }
                self.reported(session, kind: news.incoming.kind, body: news.incoming.body,
                              turnSince: news.incoming.turnSince, manager: manager)
            }
        }
        guard call === ringing else {
            // A report that came while this call said goodbye to call back
            // (`CallbackRoute.queue`) rings now; not while a ring that ran
            // out is ending, which rings the next itself (`ringMissed`).
            if ringing == nil, !handingOn { ringNext() }
            return
        }
        VoiceAudio.log.notice("callback: declined")
        ringing = nil
        stopRing()
        ringNext()
    }

    private func ringNext() {
        while !queue.isEmpty {
            let next = queue.removeFirst()
            guard next.session != nil else { continue }
            if mayNotRing() { showMissed(next) } else { return ring(next) }
        }
    }

    /// A missed call: the card says so and stays, with Call Back and Close,
    /// and the titlebar's phone keeps a red dot. `card` is the ring's own,
    /// handed on; with none (nothing rang: the microphone taken), a card
    /// opens where the call card goes.
    private func showMissed(_ incoming: VoiceIncoming, card: VoiceCallCard? = nil) {
        missed = incoming
        // A handed-on card that is no longer the one on screen isn't kept
        // (Call Back would turn it into a call nobody sees): the phone's
        // red dot says there is a missed call.
        if card != nil, VoiceCallCard.stillShown(card) == nil { return }
        if let card, card !== missedCard { closeMissedCard() }
        let shown = card ?? missedCard ?? VoiceCallCard()
        shown.onCallBack = { [weak self] in self?.returnMissed() }
        shown.onDismiss = { [weak self] in
            self?.closeMissedCard()
            self?.missed = nil
        }
        // Another card took its place (`VoiceCallCard.open`): it is gone,
        // and the phone's red dot says there is a missed call.
        shown.onReplaced = { [weak self, weak shown] in
            if let self, self.missedCard === shown { self.missedCard = nil }
        }
        shown.incoming(session: incoming.sessionName, headline: incoming.headline, detail: incoming.body)
        shown.missed()
        if card == nil, missedCard == nil { shown.open(title: incoming.sessionName, over: nil) }
        missedCard = shown
    }

    private func stopRing() {
        if let attention { NSApp.cancelUserAttentionRequest(attention) }
        attention = nil
        ringTimer?.invalidate()
        ringTimer = nil
        ringSpan = nil
        // Stopped and let go here, before the answered call's audio starts,
        // which waits for its sound to let go of the speakers
        // (`VoiceAudio.waitForLetGo`).
        if let player {
            player.stop()
            self.player = nil
            VoiceAudio.soundPlayed("the ring")
        }
    }

    private func playRing() {
        // Until the ring stops (`stopRing`): a ring begun unseen can last
        // longer than `ringsFor`. Its own small engine, which lets the
        // speakers go as soon as it stops (`VoiceTonePlayer`).
        player = VoiceTonePlayer(samples: VoiceText.ringSamples(), rate: 44_100, loops: true)
    }

    // MARK: Returning a call

    /// The phone clicked with a missed call on it: a call with that session,
    /// answered at once, that opens with what happened.
    @discardableResult
    func returnMissed() -> Bool {
        guard let incoming = missedCall, let manager else {
            missed = nil
            closeMissedCard()
            return false
        }
        missed = nil
        // The missed card turns into the call, where it is.
        let card = missedCard
        missedCard = nil
        VoiceCall.callBack(incoming, manager: manager, card: card)
        return true
    }

    /// End & Answer on a call waiting: this call ends, and the other opens.
    func switchTo(_ incoming: VoiceIncoming, from call: VoiceCall) {
        call.end(keepingWaiting: false, by: .endAndAnswer)
        guard incoming.session != nil, let manager else { return }
        VoiceCall.callBack(incoming, manager: manager)
    }

    /// Later on a call waiting: a missed call, to return when the user wants.
    func later(_ incoming: VoiceIncoming) {
        if incoming.session != nil { missed = incoming }
    }

    // MARK: The Mac's state

    private static func screenLocked() -> Bool {
        guard let info = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return info["CGSSessionScreenIsLocked"] as? Bool == true
    }

    /// Another app recording: Core Audio's processes with input running,
    /// other than Wortel, that are apps (a browser's helper is one, a system
    /// daemon is not). Measured 2026-12-11 during a call: Wortel was the only
    /// one listed. The whole device's "running somewhere" flag would not do:
    /// it can't tell whose it is.
    private static func microphoneInUse() -> Bool {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return false }
        var processes = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &processes) == noErr else { return false }
        let me = ProcessInfo.processInfo.processIdentifier
        return processes.contains { process in
            var input: UInt32 = 0
            var pid: pid_t = -1
            var inputSize = UInt32(MemoryLayout<UInt32>.size)
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            var inputAddress = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningInput,
                mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var pidAddress = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyPID,
                mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            guard AudioObjectGetPropertyData(process, &inputAddress, 0, nil, &inputSize, &input) == noErr, input != 0,
                  AudioObjectGetPropertyData(process, &pidAddress, 0, nil, &pidSize, &pid) == noErr,
                  pid != me else { return false }
            return NSRunningApplication(processIdentifier: pid) != nil
        }
    }

    /// Whether the ring may make a sound. With the Communication
    /// Notifications entitlement (a signed build, not yet), only when no
    /// Focus is on. Without it Wortel can't tell: the Focus always reads as
    /// off (developer.apple.com/forums/thread/856012), and its file needs
    /// Full Disk Access (checked 2026-12-11). It rang silently then, and the
    /// owner missed the first callback: it rings aloud, Focus or not, until
    /// a build can tell.
    private static func mayRingAloud() -> Bool {
        guard hasFocusEntitlement else { return true }
        let center = INFocusStatusCenter.default
        return center.authorizationStatus == .authorized && center.focusStatus.isFocused == false
    }

    private static let hasFocusEntitlement: Bool = {
        guard let task = SecTaskCreateFromSelf(nil) else { return false }
        let value = SecTaskCopyValueForEntitlement(
            task, "com.apple.developer.usernotifications.communication" as CFString, nil)
        return (value as? Bool) == true
    }()
}
