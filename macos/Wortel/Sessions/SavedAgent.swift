import Foundation

/// An agent across a quit: what a save records about a session's agent, and
/// what the next launch makes of what was saved.
///
/// The two halves of "your agents come back", taken out of `SessionManager`
/// so they can be tested (`docs/quality.md`, the plan's first item). The
/// clock, the process table and the agents' conversation records come in as
/// arguments, so a test can be any of the states an incident was. Two helpers
/// it calls still read for Claude: `AgentLiveness.locate` its process file
/// (`~/.claude/sessions`), to tell the agent from its helpers, and
/// `AgentResumeStore.resumeInput` its projects, when no conversation is known.
/// A test about Claude in either case gives it a conversation or another agent.
///
/// The incidents each rule answers are in `docs/incidents.md`, and
/// `SavedAgentTests` has one test per incident that fails without its rule.
enum SavedAgent {
    /// A session's agent, as a save sees it. Each field is the `Session`'s of
    /// the same name (`Session.savedAgentNow`).
    struct Now {
        var sleeping: SleepingAgent?
        var running: String?
        var runningModel: String?
        var runningCwd: String?
        var runningArgv: String?
        var runningShellPID: pid_t?
        var runningStartedAt: Date?
        var liveConversationID: String?
        var cwd: String?
        var owed: OwedResume?
        var ended: AgentConversation.EndedAgent?
    }

    /// The agent the next launch should bring back, and its conversation,
    /// resolved as one unit so a model or command can never outlive the agent
    /// it belongs to. In order:
    ///
    /// - an agent asleep or on its way there: the conversation it was ended
    ///   in. First, because while it is ending its marker may still be there,
    ///   and no table should talk this out of being saved.
    /// - the agent running now (2026-07-22: recorded at quit, before the
    ///   shell's last prompt can clear its marker). With a `table` (a quit),
    ///   only if the table still vouches for it: a marker outlives an agent
    ///   killed without its shell reaching a prompt, and resuming that would
    ///   reopen a conversation you had stopped. Unless the shell went too,
    ///   which nobody does on purpose: that one is owed.
    /// - a resume this session still owes (restored, or typed and not yet
    ///   answered), so it survives another quit instead of being dropped
    ///   (2026-10-10: a keeper lost twice).
    /// - an agent that ended moments ago with its shell: a logout ends the
    ///   keeper's shells, which clear their markers, and then quits the app.
    ///
    /// `shellIsGone` is asked only without a `table`.
    static func toSave(_ now: Now, at date: Date, table: [ProcessEntry]?,
                       shellIsGone: (pid_t) -> Bool = { kill($0, 0) != 0 })
        -> (marker: AgentMarker?, conversationID: String?) {
        if let asleep = now.sleeping {
            return (AgentMarker(agent: asleep.marker.agent, model: asleep.marker.model,
                                cwd: asleep.marker.cwd, argv: asleep.marker.argv,
                                shellPID: nil, startedAt: nil),
                    asleep.conversationID)
        }
        if let running = now.running {
            var counts = true
            if let table, case .gone = AgentLiveness.locate(
                agent: running, shellPID: now.runningShellPID, table: table) {
                counts = now.runningShellPID.map {
                    AgentLiveness.shellIsGone(shellPID: $0, table: table)
                } ?? false
            }
            if counts {
                // Only what this run was seen in: `lastConversationID` may
                // be another agent's, or another folder's.
                return (AgentMarker(agent: running, model: now.runningModel,
                                    cwd: now.runningCwd ?? now.cwd, argv: now.runningArgv,
                                    shellPID: nil, startedAt: now.runningStartedAt),
                        now.liveConversationID)
            }
        }
        if let owed = now.owed, owed.isOwed(at: date) {
            return (owed.agent, owed.conversationID)
        }
        if let ended = now.ended, AgentConversation.endedWithItsShell(
            ended, now: date, shellIsGone: { pid in
                table.map { AgentLiveness.shellIsGone(shellPID: pid, table: $0) } ?? shellIsGone(pid)
            }) {
            return (ended.marker, ended.conversationID)
        }
        return (nil, nil)
    }

    /// What the agents keep about their own conversations, which the restore
    /// reads. The real ones by default; a test gives its own.
    struct Records {
        /// `AgentConversation.observe`.
        var observe: (_ agent: String, _ livePID: pid_t?, _ cwd: String, _ argv: String?,
                      _ startedAt: Date?, _ guessing: Bool) -> String? = {
            AgentConversation.observe(agent: $0, livePID: $1, cwd: $2, argv: $3, startedAt: $4, guessing: $5)
        }
        /// `AgentConversation.exists`.
        var exists: (_ agent: String, _ id: String, _ cwd: String) -> Bool = {
            AgentConversation.exists(agent: $0, id: $1, cwd: $2)
        }
    }

    /// Where a session's first shell starts: where the agent it is to bring
    /// back ran, when it has one (a resume `owed` and not yet typed, or an
    /// agent `asleep`, woken into this shell later); else the session's
    /// folder. They differ after `cd ~/b && codex` in bash, which reports its
    /// folder only at a prompt: started in `cwd`, the resume would look for
    /// the conversation in the wrong folder, or work on the wrong files. A
    /// folder that is gone is no place to start.
    static func shellFolder(cwd: String?, owed: OwedResume?, asleep: SleepingAgent?,
                            isFolder: (String) -> Bool = SavedAgent.isFolder) -> String? {
        let agentFolder = owed.map { $0.agent.cwd } ?? asleep?.marker.cwd
        if let agentFolder, isFolder(agentFolder) { return agentFolder }
        return cwd
    }

    static func isFolder(_ path: String) -> Bool {
        var folder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &folder) && folder.boolValue
    }

    /// What a launch makes of a saved session's agent.
    struct Restored: Equatable {
        enum Resume: Equatable {
            /// Nothing is owed: there was no agent, it is still running, or
            /// nothing can bring it back.
            case none
            /// Typed when the session's shell is ready (`Attachment.resumeIsOwed`).
            case owed(OwedResume)
            /// Asleep when it was saved: resumed when the session is selected.
            case asleep(SleepingAgent)
        }
        /// The marker's agent is still running (it outlived the app, in the
        /// keeper), so what it said about its state still holds.
        var agentIsRunning: Bool
        /// The conversation it is in, or comes back in.
        var conversationID: String?
        var resume: Resume
        /// For a running agent that names its conversation only in its
        /// reports (`AgentConversation.reported`): the one it is in, held
        /// until it next reports, which it does only when it next works.
        var heldUntilItReports: String? = nil
    }

    /// A saved session's agent, brought back. `marker` is the agent marker
    /// that outlived the last launch, if any: a surviving marker means the app
    /// died without cleaning up (a crash), and is the most direct evidence. A
    /// clean quit leaves none (killing the agent hands control back to the
    /// shell, whose last prompt clears it on the way down), so what was saved
    /// at quit stands in.
    ///
    /// Where to resume is `AgentConversation.resumePoint`, best evidence
    /// first: what the agent said it was in, from its process if it is still
    /// running, else as saved if the save was of this same run (a crash can
    /// leave a marker for a run that began after the last save); then what
    /// its command line names; then its start time; then the last one this
    /// session was seen in. An id only counts in the directory it belongs to.
    ///
    /// `locate` finds a marker's agent in the process table.
    static func restore(_ entry: PersistedSession, marker: AgentMarker?,
                        locate: (AgentMarker) -> AgentLiveness.Located,
                        records: Records = Records(),
                        sleepAgents: Set<String> = AgentSleep.enabledAgents) -> Restored {
        // No pid: the shell that ran it died with the last launch. Liveness
        // was already checked when this was recorded at quit.
        // Its own folder, which bash can leave other than the session's.
        let agent = marker ?? entry.runningAgent.map {
            AgentMarker(agent: $0, model: entry.runningModel,
                        cwd: entry.runningCwd ?? entry.cwd, argv: entry.runningArgv,
                        shellPID: nil, startedAt: nil)
        }
        // One look at the marker's agent, for both questions below.
        var located: AgentLiveness.Located?
        func markerAgentPID() -> pid_t? {
            guard let marker else { return nil }
            if located == nil { located = locate(marker) }
            if case .running(let pid) = located { return pid }
            return nil
        }
        var agentIsRunning = false
        var point = AgentConversation.ResumePoint.unknown
        if let agent, AgentConversation.exact.contains(agent.agent), let cwd = agent.cwd ?? entry.cwd {
            // A surviving marker is an agent still running (the snapshot
            // drops the rest), so whatever it can tell about itself counts.
            var said: String?
            if let marker, let pid = markerAgentPID() {
                agentIsRunning = true
                said = records.observe(marker.agent, pid, cwd, nil, nil, false)
            }
            point = AgentConversation.resumePoint(
                said: said ?? entry.savedConversation(forRunOf: marker),
                named: records.observe(agent.agent, nil, cwd, agent.argv, nil, false),
                guessed: records.observe(agent.agent, nil, cwd, agent.argv, agent.startedAt, true),
                last: entry.lastConversationID,
                exists: { records.exists(agent.agent, $0, cwd) })
        }
        let conversationID = point.conversationID
        // Any agent seen running, not only those whose conversations are
        // known above: crush reports its state too.
        let running = agentIsRunning || markerAgentPID() != nil

        // An agent still running is owed nothing: the marker mirrors onto the
        // session, and its own turns say which conversation it is in. Any
        // agent, not only one resumed exactly: a running crush was owed its
        // launch line, which the shell never typed (it was not idle) but
        // which a quit then saved as owed again (found by review 2026-12-10).
        // Anything less certain is owed, and the shell decides whether to
        // type it.
        var resume = Restored.Resume.none
        if let agent, !running,
           let input = AgentResumeStore.resumeInput(for: agent, at: point) {
            // It was asleep when this was saved: still asleep, and resumed
            // when the session is selected, not typed with the rest at
            // launch. Only with no marker (the agent really is gone) and its
            // exact conversation still on disk; anything less is an ordinary
            // owed resume, which is what an older build makes of it too.
            if entry.agentAsleep != nil, marker == nil, sleepAgents.contains(agent.agent),
               let conversationID, input.hasSuffix("\n"), input.contains(conversationID),
               let cwd = agent.cwd, records.exists(agent.agent, conversationID, cwd) {
                resume = .asleep(SleepingAgent(
                    marker: agent, conversationID: conversationID, input: input,
                    waiting: entry.agentAsleep == "waiting"))
            } else {
                resume = .owed(OwedResume(agent: agent, conversationID: conversationID, input: input))
            }
        }
        let held = agentIsRunning && agent.map { AgentConversation.reported.contains($0.agent) } == true
        return Restored(agentIsRunning: running, conversationID: conversationID, resume: resume,
                        heldUntilItReports: held ? conversationID : nil)
    }
}
