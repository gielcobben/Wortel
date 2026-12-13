#if DEBUG
import Foundation

/// Picks up what Wortel's Stop hook leaves in `agent-hooks/` (`AgentHooks`)
/// and hands it to the voice call and an armed callback (`VoiceCallback`).
/// A file-system event source on the folder, on main: no timer.
///
/// A record is believed only for a session that exists, runs Claude Code,
/// and whose Claude Code is the process that wrote it: the pid in its name
/// is alive, carries this session's `WORTEL_SESSION_ID` in its environment
/// (`ProcessTable.sessionTag`, set at exec, so nothing can claim another
/// session's), has Claude Code's own process file, and is the session's own
/// Claude Code, nearest its shell (`AgentHooks.isOwnClaude`). Only the
/// fields used are decoded; every record is renamed aside, then read and
/// deleted, believed or not. Records left from before this launch are swept
/// unread: they are the state of a turn long told, never news.
///
/// The hook only makes news sooner: the transcript is heard as well
/// (`VoiceCallback.watchTranscripts`), and the call and the callback each
/// take an answer once, from whichever comes first. A record lost (cut at
/// 1 MB, refused, never written) then costs a moment, not the answer.
@available(macOS 26.0, *)
@MainActor
final class AgentHookInbox {
    static let shared = AgentHookInbox()

    private let launchedAt = Date()
    private var source: DispatchSourceFileSystemObject?
    private weak var manager: SessionManager?
    private var reading = false
    private var readAgain = false
    /// The Claude Code process each session's hook records came from, for
    /// the log: a session heard by its transcript says whether its Claude
    /// Code has given a hook record (`usesHook`).
    private var hookedPID: [Session.ID: pid_t] = [:]

    func start(manager: SessionManager, folder: URL = AgentHooks.recordsFolder) {
        self.manager = manager
        guard source == nil else { return }
        AgentHooks.sweep(folder: folder, before: launchedAt)
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else {
            VoiceAudio.log.notice("hooks: the records folder can't be watched")
            return
        }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: [.write], queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.read(folder: folder) }
        }
        source.setCancelHandler { close(descriptor) }
        self.source = source
        source.resume()
        read(folder: folder)
    }

    /// Whether `session`'s Claude Code reports its answers by the hook: a
    /// record came from it in this run of it (the pid still alive).
    func usesHook(_ session: Session) -> Bool {
        guard session.runningAgent == "claude", let pid = hookedPID[session.id] else { return false }
        if kill(pid, 0) == 0 || errno == EPERM { return true }
        hookedPID[session.id] = nil
        return false
    }

    private struct Found {
        let session: UUID
        let pid: pid_t
        let madeAt: Date?
        let stop: AgentHooks.Stop?
        let refusal: AgentHooks.Refusal?
    }

    /// Every record in the folder, read and deleted off main, one pass at a
    /// time; an event during a pass asks for one more after it.
    private func read(folder: URL) {
        guard !reading else {
            readAgain = true
            return
        }
        reading = true
        let launchedAt = launchedAt
        Task {
            let found: [Found] = await Task.detached(priority: .userInitiated) {
                let fm = FileManager.default
                var found: [Found] = []
                for name in ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() {
                    // A part being written, or anything else: not a record.
                    guard let parsed = AgentHooks.parseName(name) else { continue }
                    // Renamed aside first: the hook overwrites a record by
                    // its name at its next Stop, and that one, landing
                    // between the read and the delete, would go unread.
                    let url = folder.appendingPathComponent(AgentHooks.takenPrefix + name)
                    guard rename(folder.appendingPathComponent(name).path, url.path) == 0 else { continue }
                    let made = (try? fm.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
                    let data = try? Data(contentsOf: url)
                    try? fm.removeItem(at: url)
                    let news = AgentHooks.isNews(madeAt: made, launchedAt: launchedAt)
                    let stop = data.flatMap(AgentHooks.decodeStop)
                    let refusal = AgentHooks.refusal(
                        session: parsed.session, madeAt: made, launchedAt: launchedAt,
                        tag: news ? ProcessTable.sessionTag(of: parsed.pid) : nil,
                        isClaude: news && AgentResumeStore.claudeConversationID(pid: parsed.pid) != nil, stop: stop)
                    found.append(Found(session: parsed.session, pid: parsed.pid, madeAt: made, stop: stop, refusal: refusal))
                }
                return found
            }.value
            reading = false
            for record in found { take(record) }
            if readAgain {
                readAgain = false
                read(folder: folder)
            }
        }
    }

    private func take(_ record: Found) {
        // Every refusal is logged, at debug, by which check failed: a record
        // dropped is otherwise indistinguishable from one never written.
        func refuse(_ why: AgentHooks.Refusal) {
            VoiceAudio.log.debug("hooks: a record refused, \(why.rawValue, privacy: .public)")
        }
        if let refusal = record.refusal { return refuse(refusal) }
        guard let manager, let session = manager.sessions.first(where: { $0.id == record.session }) else {
            return refuse(.noSession)
        }
        guard session.runningAgent == "claude" else { return refuse(.otherAgent) }
        let located = AgentLiveness.locate(agent: "claude", shellPID: session.runningShellPID,
                                           table: GhosttyRuntime.recentProcessTable())
        guard AgentHooks.isOwnClaude(pid: record.pid, located: located) else { return refuse(.notOwnClaude) }
        guard let stop = record.stop else { return refuse(.unreadable) }
        hookedPID[session.id] = record.pid
        VoiceAudio.log.notice("hooks: an answer written, \(stop.running, privacy: .public) background pieces running, message \(stop.message == nil ? "none" : "read", privacy: .public)")
        VoiceCallback.shared.stopped(session, at: record.madeAt ?? Date(), message: stop.message,
                                     running: stop.running, manager: manager)
    }
}
#endif
