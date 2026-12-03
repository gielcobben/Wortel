import XCTest

/// The orchestra's rules (`Orchestra`, `RelayDelivery`): who may start a
/// player, the line that starts it, what its conductor is told, and when.
///
/// Every failure here is quiet in use: a relay typed into a half-written
/// message sends the person's words with it, one never typed leaves a
/// conductor waiting for ever, and a start line that loses its quoting turns
/// a brief into a command.
final class OrchestraTests: XCTestCase {
    // MARK: - Who may play

    func testAReportingAgentMayConductAndPlay() {
        XCTAssertNil(Orchestra.refusal(callerIsPlayer: false, openPlayers: 0, conductorAgent: "claude",
                                       conductorReports: true, agent: nil))
        XCTAssertNil(Orchestra.refusal(callerIsPlayer: false, openPlayers: 7, conductorAgent: "claude",
                                       conductorReports: true, agent: "codex"))
    }

    func testRefusals() {
        XCTAssertEqual(Orchestra.refusal(callerIsPlayer: true, openPlayers: 0, conductorAgent: "claude",
                                         conductorReports: true, agent: nil), .fromPlayer)
        XCTAssertEqual(Orchestra.refusal(callerIsPlayer: false, openPlayers: Orchestra.maxPlayers,
                                         conductorAgent: "claude", conductorReports: true, agent: nil), .full)
        XCTAssertEqual(Orchestra.refusal(callerIsPlayer: false, openPlayers: 0, conductorAgent: nil,
                                         conductorReports: false, agent: "codex"), .conductorSilent(agent: nil))
        XCTAssertEqual(Orchestra.refusal(callerIsPlayer: false, openPlayers: 0, conductorAgent: "gemini",
                                         conductorReports: false, agent: "claude"),
                       .conductorSilent(agent: "gemini"))
        // Crush reports, but takes no first prompt in its interactive form.
        XCTAssertEqual(Orchestra.refusal(callerIsPlayer: false, openPlayers: 0, conductorAgent: "crush",
                                         conductorReports: true, agent: nil), .cannotPlay(agent: "crush"))
        XCTAssertEqual(Orchestra.refusal(callerIsPlayer: false, openPlayers: 0, conductorAgent: "claude",
                                         conductorReports: true, agent: "aider"), .cannotPlay(agent: "aider"))
    }

    /// A refusal is read by an agent, which copies what it is shown: plain
    /// words, no dashes.
    func testRefusalsHaveNoDashes() {
        let all: [Orchestra.Refusal] = [.fromPlayer, .full, .conductorSilent(agent: "x"), .conductorSilent(agent: nil),
                                        .cannotPlay(agent: "x")]
        for refusal in all {
            XCTAssertFalse(refusal.message.contains("\u{2014}") || refusal.message.contains("\u{2013}"), refusal.message)
        }
        XCTAssertFalse(Orchestra.brief(task: "x").contains("\u{2014}"))
    }

    // MARK: - The line that starts a player

    func testTheSameAgentStartsAsItsConductorDid() {
        let line = Orchestra.startLine(
            agent: "claude", conductorAgent: "claude",
            conductorArgv: "claude --dangerously-skip-permissions --model opus --resume abc",
            briefPath: "/c/Briefs/1.md")
        XCTAssertEqual(line, "claude --dangerously-skip-permissions --model opus \"$(cat '/c/Briefs/1.md')\"\n")
    }

    func testAnotherAgentStartsByItsName() {
        XCTAssertEqual(Orchestra.startLine(agent: "codex", conductorAgent: "claude",
                                           conductorArgv: "claude --model opus", briefPath: "/b.md"),
                       "codex \"$(cat '/b.md')\"\n")
        XCTAssertEqual(Orchestra.startLine(agent: "opencode", conductorAgent: "claude",
                                           conductorArgv: nil, briefPath: "/b.md"),
                       "opencode --prompt \"$(cat '/b.md')\"\n")
    }

    /// The brief's file is read inside single quotes; a path with one in it
    /// would end them. Wortel's own paths have none, and one that did is
    /// refused rather than typed.
    func testAPathWithAQuoteIsRefused() {
        XCTAssertNil(Orchestra.startLine(agent: "claude", conductorAgent: "claude", conductorArgv: nil,
                                         briefPath: "/it's/b.md"))
        XCTAssertNil(Orchestra.startLine(agent: "crush", conductorAgent: nil, conductorArgv: nil, briefPath: "/b.md"))
    }

    /// Short enough to type: a shell throws away a line past 1024 bytes.
    func testTheLineFitsInATypedLine() throws {
        let path = NSHomeDirectory() + "/Library/Caches/com.gielcobben.Wortel/Briefs/\(UUID().uuidString).md"
        let line = try XCTUnwrap(Orchestra.startLine(
            agent: "claude", conductorAgent: "claude",
            conductorArgv: "claude --dangerously-skip-permissions --model opus --effort high", briefPath: path))
        XCTAssertLessThan(line.utf8.count, WortelCommandParser.typedLineLimit)
    }

    func testTheBriefEndsWithTheTask() {
        let brief = Orchestra.brief(task: "Fix the flaky login test.")
        XCTAssertTrue(brief.hasSuffix("Task:\nFix the flaky login test."))
        XCTAssertTrue(brief.contains("Do not merge, push, or close"))
    }

    // MARK: - What a conductor is told

    private func relay(_ outcome: Orchestra.Relay.Outcome = .finished, answer: String? = "Done.",
                       spoke: Bool = false) -> Orchestra.Relay {
        Orchestra.Relay(outcome: outcome, answer: answer, personSpoke: spoke, at: Date(timeIntervalSince1970: 0))
    }

    func testOneRelayReadsCold() {
        let from = Orchestra.From(name: "flaky test", id: "3F2A91C0-0000-4000-8000-000000000001",
                                  branch: "worktree/flaky-test")
        XCTAssertEqual(Orchestra.message([(from, relay(answer: "Fixed it.\n\nTests pass."))]), """
            [From your players, through Wortel. Not from the person.]

            \u{201c}flaky test\u{201d} (3F2A91C0) finished. Branch worktree/flaky-test.
            Fixed it.

            Tests pass.
            Whole answer: wortel read 3F2A91C0 --answer
            """)
    }

    func testSeveralRelaysAreOneMessage() {
        let a = Orchestra.From(name: "a", id: "AAAAAAAA-1", branch: nil)
        let b = Orchestra.From(name: "b", id: "BBBBBBBB-2", branch: nil)
        let message = Orchestra.message([(a, relay()), (b, relay(.failed, answer: nil, spoke: true))])
        XCTAssertTrue(message.contains("\u{201c}a\u{201d} (AAAAAAAA) finished."))
        XCTAssertTrue(message.contains("\u{201c}b\u{201d} (BBBBBBBB) failed. The person spoke to this player"))
        XCTAssertTrue(message.contains("Its answer couldn't be read. Its screen: wortel read BBBBBBBB --lines 80"))
        XCTAssertEqual(message.components(separatedBy: "[From your players").count, 2)
    }

    /// What the player did, beside what it said: read from git.
    func testTheRelaySaysWhatTheBranchHolds() {
        var from = Orchestra.From(name: "a", id: "AAAAAAAA-1", branch: "flaky-test")
        from.work = Orchestra.Work(commits: 5, subjects: ["Fix the race", "Add a test", "Tidy"],
                                   changed: "3 files changed, 40 insertions(+), 12 deletions(-)", uncommitted: 1)
        let message = Orchestra.message([(from, relay())])
        let expected = "finished. Branch flaky-test.\n"
            + "Its branch: 5 commits on top of yours (\u{201c}Fix the race\u{201d}, \u{201c}Add a test\u{201d}, "
            + "\u{201c}Tidy\u{201d}, \u{2026}), 3 files changed, 40 insertions(+), 12 deletions(-). "
            + "1 file not committed.\nDone."
        XCTAssertTrue(message.contains(expected), message)
    }

    func testABranchWithNothingCommittedSaysSo() {
        XCTAssertEqual(Orchestra.line(.init(commits: 0, subjects: [], changed: nil, uncommitted: 0)),
                       "Nothing committed on its branch yet.")
        XCTAssertEqual(Orchestra.line(.init(commits: 0, subjects: [], changed: nil, uncommitted: 4)),
                       "Nothing committed on its branch yet. 4 files not committed.")
        XCTAssertEqual(Orchestra.line(.init(commits: 1, subjects: ["Fix it"], changed: "1 file changed, 2 insertions(+)",
                                            uncommitted: 0)),
                       "Its branch: 1 commit on top of yours (\u{201c}Fix it\u{201d}), 1 file changed, 2 insertions(+).")
    }

    func testALongAnswerIsCut() {
        let long = String(repeating: "word ", count: 2_000)
        let message = Orchestra.message([(Orchestra.From(name: "a", id: "A", branch: nil), relay(answer: long))])
        XCTAssertLessThan(message.count, Orchestra.relayAnswerLimit + 400)
        XCTAssertTrue(message.contains("[cut at \(Orchestra.relayAnswerLimit) characters]"))
    }

    func testRelaysSurviveASave() throws {
        let owed = [relay(), relay(.failed, answer: nil, spoke: true)]
        let data = try JSONEncoder().encode(owed)
        XCTAssertEqual(try JSONDecoder().decode([Orchestra.Relay].self, from: data), owed)
    }

    // MARK: - When

    private func inputs(_ change: (inout RelayDelivery.Inputs) -> Void = { _ in }) -> RelayDelivery.Inputs {
        var inputs = RelayDelivery.Inputs(agentPresent: true, comingBack: false, asleep: false, reports: true,
                                          working: false, asking: false, draft: false, inARow: 0)
        change(&inputs)
        return inputs
    }

    func testAConductorAtRestIsTold() {
        XCTAssertEqual(RelayDelivery.decide(inputs()), .deliver)
    }

    func testItWaitsForTheConductorAndThePerson() {
        XCTAssertEqual(RelayDelivery.decide(inputs { $0.working = true }), .wait(.working))
        XCTAssertEqual(RelayDelivery.decide(inputs { $0.asking = true }), .wait(.asking))
        XCTAssertEqual(RelayDelivery.decide(inputs { $0.draft = true }), .wait(.draft))
        XCTAssertEqual(RelayDelivery.decide(inputs { $0.reports = false }), .wait(.starting))
        XCTAssertEqual(RelayDelivery.decide(inputs { $0.inARow = Orchestra.brakeAfter }), .wait(.brake))
        XCTAssertEqual(RelayDelivery.decide(inputs { $0.inARow = Orchestra.brakeAfter - 1 }), .deliver)
    }

    /// A question the conductor is asking wins over everything but its
    /// absence: typed into, a relay could answer it.
    func testAskingWinsOverADraft() {
        XCTAssertEqual(RelayDelivery.decide(inputs { $0.asking = true; $0.draft = true }), .wait(.asking))
    }

    func testAnAgentAsleepIsWokenAndOneGoneIsDropped() {
        XCTAssertEqual(RelayDelivery.decide(inputs { $0.asleep = true }), .wake)
        XCTAssertEqual(RelayDelivery.decide(inputs { $0.agentPresent = false }), .drop)
        // Just after a launch, the resumed agent's marker may not be back.
        XCTAssertEqual(RelayDelivery.decide(inputs { $0.agentPresent = false; $0.comingBack = true }),
                       .wait(.starting))
    }
}
