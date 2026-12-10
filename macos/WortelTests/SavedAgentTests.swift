import XCTest

/// An agent across a quit (`SavedAgent`): what a save keeps of it, and what
/// the next launch makes of that. One test per incident in
/// `docs/incidents.md` that the rules answer, each named for it; each fails
/// with its rule taken out (`docs/quality.md` says how that was shown).
final class SavedAgentTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let shell: pid_t = 4100
    private let agentPID: pid_t = 4200

    private func marker(_ agent: String = "claude", shellPID: pid_t? = 4100, startedAt: Date? = nil,
                        argv: String? = "claude") -> AgentMarker {
        AgentMarker(agent: agent, model: nil, cwd: "/work/repo", argv: argv, shellPID: shellPID, startedAt: startedAt)
    }

    private func entry(_ pid: pid_t, parent: pid_t, name: String) -> ProcessEntry {
        ProcessEntry(pid: pid, ppid: parent, pgid: pid, uid: 501, name: name,
                     startedAt: now.addingTimeInterval(-60))
    }

    /// The table with the shell, and the agent under it when `agentRunning`.
    private func table(agentRunning: Bool, shellRunning: Bool = true) -> [ProcessEntry] {
        var rows = [entry(1, parent: 0, name: "launchd")]
        if shellRunning { rows.append(entry(shell, parent: 1, name: "zsh")) }
        if shellRunning, agentRunning { rows.append(entry(agentPID, parent: shell, name: "claude")) }
        return rows
    }

    private func running(conversation: String? = "c-live") -> SavedAgent.Now {
        SavedAgent.Now(running: "claude", runningArgv: "claude", runningShellPID: shell,
                       runningStartedAt: now.addingTimeInterval(-60), liveConversationID: conversation,
                       cwd: "/work/repo")
    }

    // MARK: The save

    /// 2026-07-22, resume that never resumed: on ⌘Q the shell's last prompt
    /// deleted the marker that said an agent was running. The running agent
    /// is recorded by the save at quit, whatever the marker does after.
    func testIncident20260722TheAgentRunningAtQuitIsSaved() {
        let saved = SavedAgent.toSave(running(), at: now, table: table(agentRunning: true))
        XCTAssertEqual(saved.marker?.agent, "claude")
        XCTAssertEqual(saved.conversationID, "c-live")
    }

    /// The marker outlives an agent killed without its shell reaching a
    /// prompt: the table says it is gone, its shell is still there, so you
    /// stopped it. Resuming it would reopen a conversation you ended.
    func testAnAgentYouStoppedIsNotSaved() {
        let saved = SavedAgent.toSave(running(), at: now, table: table(agentRunning: false))
        XCTAssertNil(saved.marker)
    }

    /// Unless its shell went too, which nobody does on purpose.
    func testAnAgentWhoseShellWentWithItIsSaved() {
        let saved = SavedAgent.toSave(running(), at: now, table: table(agentRunning: false, shellRunning: false))
        XCTAssertEqual(saved.marker?.agent, "claude")
    }

    /// An unreadable table claims nothing: the agent counts as running.
    func testAnUnreadableTableKeepsTheAgent() {
        XCTAssertEqual(SavedAgent.toSave(running(), at: now, table: []).marker?.agent, "claude")
    }

    /// 2026-10-08, the keeper killed while the app was open, and again on
    /// 2026-10-10: a resume typed into a shell that died before running it
    /// was dropped by the next save. A resume is owed until the agent is seen
    /// running, and a save keeps it.
    func testIncident20261010AnOwedResumeSurvivesTheNextSave() {
        var owed = OwedResume(agent: marker(), conversationID: "c-owed", input: "claude --resume c-owed\n")
        owed.typedAt = now.addingTimeInterval(-30)
        let state = SavedAgent.Now(cwd: "/work/repo", owed: owed)
        let saved = SavedAgent.toSave(state, at: now, table: table(agentRunning: false))
        XCTAssertEqual(saved.marker?.agent, "claude")
        XCTAssertEqual(saved.conversationID, "c-owed")
    }

    /// One typed longer ago than an agent takes to start failed, and stops
    /// being owed: it is not typed again at every launch for ever.
    func testAResumeThatNeverStartedStopsBeingOwed() {
        var owed = OwedResume(agent: marker(), conversationID: "c-owed", input: "claude --resume c-owed\n")
        owed.typedAt = now.addingTimeInterval(-(OwedResume.answerWithin + 1))
        let saved = SavedAgent.toSave(SavedAgent.Now(owed: owed), at: now, table: table(agentRunning: false))
        XCTAssertNil(saved.marker)
    }

    /// 2026-10-10, logout: the keeper's shells end and clear their markers,
    /// then the app quits. An agent that ended moments ago with its shell is
    /// still saved.
    func testIncident20261010AnAgentThatEndedWithItsShellIsSaved() {
        let ended = AgentConversation.EndedAgent(marker: marker(), conversationID: "c-ended",
                                                 at: now.addingTimeInterval(-3))
        let saved = SavedAgent.toSave(SavedAgent.Now(ended: ended), at: now,
                                      table: table(agentRunning: false, shellRunning: false))
        XCTAssertEqual(saved.conversationID, "c-ended")
    }

    /// The same, with the shell still there: you quit the agent at its prompt.
    func testAnAgentYouQuitAtItsPromptIsNotSaved() {
        let ended = AgentConversation.EndedAgent(marker: marker(), conversationID: "c-ended",
                                                 at: now.addingTimeInterval(-3))
        XCTAssertNil(SavedAgent.toSave(SavedAgent.Now(ended: ended), at: now,
                                       table: table(agentRunning: false)).marker)
    }

    /// Without a table (a save on the way, not a quit), the shell is asked.
    func testWithoutATableTheShellIsAskedDirectly() {
        let ended = AgentConversation.EndedAgent(marker: marker(), conversationID: "c-ended",
                                                 at: now.addingTimeInterval(-3))
        let gone = SavedAgent.toSave(SavedAgent.Now(ended: ended), at: now, table: nil, shellIsGone: { _ in true })
        let alive = SavedAgent.toSave(SavedAgent.Now(ended: ended), at: now, table: nil, shellIsGone: { _ in false })
        XCTAssertEqual(gone.conversationID, "c-ended")
        XCTAssertNil(alive.marker)
    }

    /// Without a table and without being told, the shell is asked of the
    /// kernel: this test process is a shell that is alive, a pid that was
    /// never given out is one that is gone.
    func testByDefaultTheKernelSaysWhetherTheShellIsGone() {
        let alive = AgentConversation.EndedAgent(marker: marker(shellPID: getpid()), conversationID: "c-alive",
                                                 at: now.addingTimeInterval(-3))
        let gone = AgentConversation.EndedAgent(marker: marker(shellPID: 99_999_999), conversationID: "c-gone",
                                                at: now.addingTimeInterval(-3))
        XCTAssertNil(SavedAgent.toSave(SavedAgent.Now(ended: alive), at: now, table: nil).marker)
        XCTAssertEqual(SavedAgent.toSave(SavedAgent.Now(ended: gone), at: now, table: nil).conversationID, "c-gone")
    }

    /// Asleep, or on its way: its conversation is saved even while its marker
    /// still says it runs, and no table talks it out of it.
    func testAnAgentAsleepIsSavedWithTheConversationItWasEndedIn() {
        var state = running(conversation: "c-other")
        state.sleeping = SleepingAgent(marker: marker(), conversationID: "c-slept",
                                       input: "claude --resume c-slept\n", waiting: false)
        let saved = SavedAgent.toSave(state, at: now, table: table(agentRunning: false))
        XCTAssertEqual(saved.conversationID, "c-slept")
        XCTAssertNil(saved.marker?.shellPID)
    }

    // MARK: The restore

    private func persisted(agent: String? = "claude", conversation: String? = "c-saved",
                           startedAt: Date? = nil, asleep: String? = nil,
                           runningCwd: String? = nil) -> PersistedSession {
        PersistedSession(id: UUID(), name: "s", title: "", cwd: "/work/repo", selected: false,
                         nameSource: "user", gitPanelVisible: nil,
                         runningAgent: agent, runningArgv: agent, runningConversationID: conversation,
                         runningStartedAt: startedAt, runningCwd: runningCwd,
                         // As the decoder fills it, so the entry is one the app could read.
                         lastConversationID: conversation, agentAsleep: asleep)
    }

    /// `said`: what a running agent's process says it is in. `named`: what
    /// its command line names. `guessed`: what a guess by start time finds,
    /// which can be another session's.
    private func records(on disk: Set<String>, said: String? = nil, named: String? = nil,
                         guessed: String? = nil) -> SavedAgent.Records {
        SavedAgent.Records(observe: { _, livePID, _, _, _, guessing in
                               livePID != nil ? said : (guessing ? guessed : named)
                           },
                           exists: { _, id, _ in disk.contains(id) })
    }

    /// A clean quit leaves no marker: the agent saved at quit is owed, in the
    /// conversation saved with it.
    func testAfterACleanQuitTheSavedAgentIsOwedItsConversation() {
        let restored = SavedAgent.restore(persisted(), marker: nil, locate: { _ in .gone },
                                          records: records(on: ["c-saved"]))
        XCTAssertFalse(restored.agentIsRunning)
        XCTAssertEqual(restored.conversationID, "c-saved")
        guard case .owed(let owed) = restored.resume else { return XCTFail("expected an owed resume") }
        XCTAssertTrue(owed.input.contains("c-saved"))
    }

    /// An agent that outlived the app in the keeper is owed nothing, and what
    /// its own process says it is in wins.
    func testAnAgentStillRunningIsOwedNothing() {
        let restored = SavedAgent.restore(persisted(), marker: marker(), locate: { _ in .running(4200) },
                                          records: records(on: ["c-saved", "c-said"], said: "c-said"))
        XCTAssertTrue(restored.agentIsRunning)
        XCTAssertEqual(restored.conversationID, "c-said")
        XCTAssertEqual(restored.resume, .none)
    }

    /// 2026-10-07, the wrong conversations: a crash can leave a marker for a
    /// run that began after the last save, and the saved id is then another
    /// run's. It is not taken as what the newer run said it was in, which
    /// would put it before everything else: the conversation the newer run's
    /// command line names comes first.
    func testIncident20261007ACrashesNewerRunDoesNotTakeTheSavedConversation() {
        let saved = persisted(startedAt: now.addingTimeInterval(-600))
        let newer = marker(startedAt: now.addingTimeInterval(-60), argv: "claude --resume c-named")
        let restored = SavedAgent.restore(saved, marker: newer, locate: { _ in .gone },
                                          records: records(on: ["c-saved", "c-named"], named: "c-named"))
        XCTAssertEqual(restored.conversationID, "c-named")
    }

    /// The same run (same start time) does take it.
    func testTheSameRunTakesTheSavedConversation() {
        let started = now.addingTimeInterval(-600)
        let restored = SavedAgent.restore(persisted(startedAt: started), marker: marker(startedAt: started),
                                          locate: { _ in .gone }, records: records(on: ["c-saved"]))
        XCTAssertEqual(restored.conversationID, "c-saved")
    }

    /// 2026-11-20, four sessions resumed into one: an agent that said it was
    /// in a conversation never written to disk had none, and starts afresh
    /// rather than falling through to a guess.
    func testAConversationNeverWrittenStartsAfresh() {
        let restored = SavedAgent.restore(persisted(conversation: "c-never-written"), marker: nil,
                                          locate: { _ in .gone },
                                          records: records(on: ["c-someone-else"], guessed: "c-someone-else"))
        XCTAssertNil(restored.conversationID)
        guard case .owed(let owed) = restored.resume else { return XCTFail("expected an owed resume") }
        XCTAssertFalse(owed.input.contains("c-someone-else"))
    }

    /// Saved asleep, no marker, its conversation on disk: asleep again, woken
    /// when the session is selected, not typed at launch with the rest.
    func testAnAgentSavedAsleepComesBackAsleep() {
        let restored = SavedAgent.restore(persisted(asleep: "waiting"), marker: nil, locate: { _ in .gone },
                                          records: records(on: ["c-saved"]), sleepAgents: ["claude"])
        guard case .asleep(let sleeper) = restored.resume else { return XCTFail("expected asleep") }
        XCTAssertEqual(sleeper.conversationID, "c-saved")
        XCTAssertTrue(sleeper.waiting)
    }

    /// With a marker left (a crash while it slept) it is an ordinary owed
    /// resume: what an older build makes of it too.
    func testAnAgentSavedAsleepWithAMarkerIsOwed() {
        let restored = SavedAgent.restore(persisted(asleep: "finished"), marker: marker(), locate: { _ in .gone },
                                          records: records(on: ["c-saved"]), sleepAgents: ["claude"])
        guard case .owed = restored.resume else { return XCTFail("expected an owed resume") }
    }

    /// An agent nobody can resume exactly (not Claude, Pi, Codex or
    /// OpenCode) running still reports its state.
    func testAnyRunningAgentReportsItsState() {
        let restored = SavedAgent.restore(persisted(agent: "crush", conversation: nil),
                                          marker: marker("crush", argv: "crush"),
                                          locate: { _ in .running(4200) }, records: records(on: []))
        XCTAssertTrue(restored.agentIsRunning)
        XCTAssertNil(restored.conversationID)
        XCTAssertNil(restored.heldUntilItReports)
        XCTAssertEqual(restored.resume, .none, "running, it is owed nothing")
    }

    /// OpenCode names its conversation only in its reports, and reports only
    /// when it works. Still running after a relaunch, the one saved for this
    /// run is held until it does.
    func testARunningOpenCodeHoldsItsSavedConversationUntilItReports() {
        let started = now.addingTimeInterval(-600)
        let saved = persisted(agent: "opencode", conversation: "ses_saved", startedAt: started)
        let restored = SavedAgent.restore(saved, marker: marker("opencode", startedAt: started, argv: "opencode"),
                                          locate: { _ in .running(4200) }, records: records(on: ["ses_saved"]))
        XCTAssertTrue(restored.agentIsRunning)
        XCTAssertEqual(restored.conversationID, "ses_saved")
        XCTAssertEqual(restored.heldUntilItReports, "ses_saved")
        XCTAssertEqual(restored.resume, .none)
    }

    /// Gone, it is owed its conversation like any other, and nothing is held.
    func testAnOpenCodeThatIsGoneHoldsNothing() {
        let restored = SavedAgent.restore(persisted(agent: "opencode", conversation: "ses_saved"), marker: nil,
                                          locate: { _ in .gone }, records: records(on: ["ses_saved"]))
        XCTAssertNil(restored.heldUntilItReports)
        XCTAssertEqual(restored.conversationID, "ses_saved")
    }

    /// A running Claude names its conversation itself: nothing is held.
    func testARunningClaudeHoldsNothing() {
        let restored = SavedAgent.restore(persisted(), marker: marker(), locate: { _ in .running(4200) },
                                          records: records(on: ["c-said"], said: "c-said"))
        XCTAssertNil(restored.heldUntilItReports)
    }

    // MARK: The agent's own folder

    /// `cd ~/b && codex` in bash, in a session at `~/a`: bash reports its
    /// folder only at a prompt, so the session's is still `~/a`. The agent's
    /// is what the save keeps.
    func testAnAgentStartedElsewhereIsSavedWithItsOwnFolder() {
        var now = running()
        now.runningCwd = "/work/b"
        let saved = SavedAgent.toSave(now, at: self.now, table: table(agentRunning: true))
        XCTAssertEqual(saved.marker?.cwd, "/work/b")
    }

    /// Found by the review of slice 1 (`docs/quality.md`): the restore looked
    /// for the conversation in the session's folder, found none, and Codex
    /// and Pi started afresh. It is looked for where the agent ran, and the
    /// resume is owed there.
    func testAnAgentStartedElsewhereIsResumedFromItsOwnFolder() {
        let saved = persisted(agent: "codex", conversation: "c-in-b", runningCwd: "/work/b")
        let onlyInB = SavedAgent.Records(observe: { _, _, _, _, _, _ in nil },
                                         exists: { _, id, cwd in id == "c-in-b" && cwd == "/work/b" })
        let restored = SavedAgent.restore(saved, marker: nil, locate: { _ in .gone }, records: onlyInB)
        XCTAssertEqual(restored.conversationID, "c-in-b")
        guard case .owed(let owed) = restored.resume else { return XCTFail("expected an owed resume") }
        XCTAssertEqual(owed.agent.cwd, "/work/b")
        XCTAssertTrue(owed.input.contains("c-in-b"))
    }

    /// A file from before the field was kept: the session's folder, as then.
    func testAFileWithoutTheAgentsFolderUsesTheSessions() {
        let restored = SavedAgent.restore(persisted(), marker: nil, locate: { _ in .gone },
                                          records: records(on: ["c-saved"]))
        guard case .owed(let owed) = restored.resume else { return XCTFail("expected an owed resume") }
        XCTAssertEqual(owed.agent.cwd, "/work/repo")
    }

    private func agentMarker(in folder: String?) -> AgentMarker {
        AgentMarker(agent: "codex", model: nil, cwd: folder, argv: "codex", shellPID: nil, startedAt: nil)
    }

    /// A shell that is to type a resume starts where the agent ran.
    func testAShellOwedAResumeStartsInTheAgentsFolder() {
        let owed = OwedResume(agent: agentMarker(in: "/work/b"), conversationID: "c", input: "codex resume c\n")
        XCTAssertEqual(SavedAgent.shellFolder(cwd: "/work/a", owed: owed, asleep: nil, isFolder: { _ in true }),
                       "/work/b")
    }

    /// So does one an agent asleep will be woken into.
    func testAShellWithAnAgentAsleepStartsInTheAgentsFolder() {
        let sleeper = SleepingAgent(marker: agentMarker(in: "/work/b"), conversationID: "c",
                                    input: "codex resume c\n", waiting: false)
        XCTAssertEqual(SavedAgent.shellFolder(cwd: "/work/a", owed: nil, asleep: sleeper, isFolder: { _ in true }),
                       "/work/b")
    }

    /// An owed resume that names no folder doesn't hide a sleeper's.
    func testAnOwedResumeWithNoFolderLeavesTheSleepersFolder() {
        let owed = OwedResume(agent: agentMarker(in: nil), conversationID: "c", input: "x\n")
        let sleeper = SleepingAgent(marker: agentMarker(in: "/work/b"), conversationID: "c",
                                    input: "codex resume c\n", waiting: false)
        XCTAssertEqual(SavedAgent.shellFolder(cwd: "/work/a", owed: owed, asleep: sleeper, isFolder: { _ in true }),
                       "/work/b")
    }

    /// The agent's folder gone, or none known, or no agent: the session's.
    func testOtherwiseAShellStartsInTheSessionsFolder() {
        let owed = OwedResume(agent: agentMarker(in: "/work/gone"), conversationID: "c", input: "x\n")
        XCTAssertEqual(SavedAgent.shellFolder(cwd: "/work/a", owed: owed, asleep: nil,
                                              isFolder: { $0 != "/work/gone" }), "/work/a")
        let nowhere = OwedResume(agent: agentMarker(in: nil), conversationID: "c", input: "x\n")
        XCTAssertEqual(SavedAgent.shellFolder(cwd: "/work/a", owed: nowhere, asleep: nil, isFolder: { _ in true }),
                       "/work/a")
        XCTAssertEqual(SavedAgent.shellFolder(cwd: "/work/a", owed: nil, asleep: nil, isFolder: { _ in true }),
                       "/work/a")
    }

    func testTheDefaultFolderCheckKnowsAFolderFromAFile() {
        XCTAssertTrue(SavedAgent.isFolder(NSTemporaryDirectory()))
        XCTAssertFalse(SavedAgent.isFolder("/etc/hosts"))
        XCTAssertFalse(SavedAgent.isFolder("/no/such/folder"))
    }

    /// No agent saved and no marker: nothing.
    func testNoAgentIsNothing() {
        let restored = SavedAgent.restore(persisted(agent: nil, conversation: nil), marker: nil,
                                          locate: { _ in .gone }, records: records(on: []))
        XCTAssertEqual(restored, SavedAgent.Restored(agentIsRunning: false, conversationID: nil, resume: .none))
    }
}
