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

    // MARK: - Model and effort

    /// Asked for, they replace what the conductor's line carried, in each
    /// agent's own words.
    func testAModelAndEffortReplaceTheInheritedOnes() {
        XCTAssertEqual(Orchestra.startLine(
            agent: "claude", conductorAgent: "claude",
            conductorArgv: "claude --dangerously-skip-permissions --model opus --effort=high",
            briefPath: "/b.md", tuning: .init(model: "sonnet", effort: "low")),
            "claude --dangerously-skip-permissions --model sonnet --effort low \"$(cat '/b.md')\"\n")
        XCTAssertEqual(Orchestra.startLine(
            agent: "codex", conductorAgent: "codex",
            conductorArgv: "codex -m gpt-6 -c model_reasoning_effort=high -c sandbox_mode=workspace-write",
            briefPath: "/b.md", tuning: .init(model: nil, effort: "minimal")),
            "codex -m gpt-6 -c sandbox_mode=workspace-write -c model_reasoning_effort=minimal \"$(cat '/b.md')\"\n")
        XCTAssertEqual(Orchestra.startLine(
            agent: "pi", conductorAgent: "claude", conductorArgv: "claude --model opus",
            briefPath: "/b.md", tuning: .init(model: "anthropic/claude-haiku-5-5", effort: "off")),
            "pi --model anthropic/claude-haiku-5-5 --thinking off \"$(cat '/b.md')\"\n")
    }

    /// Only the one that was asked for goes: an effort alone keeps the model.
    func testOnlyWhatIsAskedForIsReplaced() {
        XCTAssertEqual(Orchestra.withoutTuning(["--model", "opus", "--effort", "high", "--verbose"], agent: "claude",
                                               model: false, effort: true),
                       ["--model", "opus", "--verbose"])
        XCTAssertEqual(Orchestra.withoutTuning(["--provider", "anthropic", "--model", "x", "--thinking", "high"],
                                               agent: "pi", model: true, effort: false),
                       ["--thinking", "high"])
        XCTAssertEqual(Orchestra.withoutTuning(["-c", "model=gpt-6", "--config=model_reasoning_effort=high"],
                                               agent: "codex", model: true, effort: true), [])
    }

    func testTheCommandLineSaysWhatItRuns() {
        XCTAssertEqual(Orchestra.tuning(agent: "claude", argv: "claude --verbose --model opus --effort xhigh"),
                       .init(model: "opus", effort: "xhigh"))
        XCTAssertEqual(Orchestra.tuning(agent: "codex", argv: "codex --full-auto -m gpt-6 -c model_reasoning_effort=low"),
                       .init(model: "gpt-6", effort: "low"))
        XCTAssertEqual(Orchestra.tuning(agent: "pi", argv: "pi --provider anthropic --model claude-opus-4-8 --thinking high"),
                       .init(model: "claude-opus-4-8", effort: "high"))
        XCTAssertEqual(Orchestra.tuning(agent: "claude", argv: "claude"), .init())
    }

    func testWhatCantBeTunedIsRefused() {
        func refusal(_ agent: String, _ tuning: Orchestra.Tuning) -> Orchestra.Refusal? {
            Orchestra.refusal(callerIsPlayer: false, openPlayers: 0, conductorAgent: "claude", conductorReports: true,
                              agent: agent, tuning: tuning)
        }
        XCTAssertNil(refusal("claude", .init(model: "claude-sonnet-5-5", effort: "max")))
        XCTAssertNil(refusal("opencode", .init()))
        XCTAssertEqual(refusal("opencode", .init(model: "x", effort: nil)), .cannotTune(agent: "opencode"))
        XCTAssertEqual(refusal("codex", .init(model: nil, effort: "max")), .unknownEffort(agent: "codex", effort: "max"))
        XCTAssertEqual(refusal("claude", .init(model: "opus; rm -rf ~", effort: nil)), .unsafeValue("opus; rm -rf ~"))
        XCTAssertTrue(Orchestra.Refusal.unknownEffort(agent: "codex", effort: "max").message
            .contains("none, minimal, low, medium, high, xhigh"))
    }

    /// A value read from a file is passed on only if a line can carry it and
    /// the agent takes it; otherwise the player gets the agent's default.
    func testAReadValueThatCantBePassedOnIsLeftOut() {
        XCTAssertEqual(Orchestra.Tuning(model: "claude-opus-5-5", effort: "auto").passable(for: "claude"),
                       .init(model: "claude-opus-5-5", effort: nil))
        XCTAssertEqual(Orchestra.Tuning(model: "a b", effort: "high").passable(for: "claude"),
                       .init(model: nil, effort: "high"))
    }

    // MARK: - What an agent runs, from its own files

    private func jsonLines(_ objects: [[String: Any]]) -> Data {
        Data(objects.map { String(decoding: try! JSONSerialization.data(withJSONObject: $0), as: UTF8.self) }
            .joined(separator: "\n").utf8)
    }

    /// Shapes from real files, 2026-12-03.
    func testClaudeNamesTheModelOnEachAnswer() {
        XCTAssertEqual(Orchestra.Tuning.claude(jsonLines([
            ["type": "assistant", "effort": "high", "message": ["role": "assistant", "model": "claude-opus-5-5"]],
            ["type": "user", "message": ["role": "user", "content": "/model sonnet"]],
            ["type": "assistant", "effort": "medium", "message": ["role": "assistant", "model": "claude-sonnet-5-5"]],
            ["type": "assistant", "message": ["role": "assistant", "model": "<synthetic>"]],
            ["type": "system", "subtype": "turn_duration"],
        ])), .init(model: "claude-sonnet-5-5", effort: "medium"))
        XCTAssertNil(Orchestra.Tuning.claude(jsonLines([["type": "user", "message": ["content": "hi"]]])))
    }

    func testCodexNamesItAtEveryTurn() {
        XCTAssertEqual(Orchestra.Tuning.codex(jsonLines([
            ["type": "turn_context", "payload": ["model": "gpt-6", "effort": "high"]],
            ["type": "turn_context", "payload": [
                "model": "gpt-6-luna",
                "collaboration_mode": ["mode": "default", "settings": ["model": "gpt-6-luna",
                                                                       "reasoning_effort": "medium"]]]],
            ["type": "event_msg", "payload": ["type": "task_complete"]],
        ])), .init(model: "gpt-6-luna", effort: "medium"))
        XCTAssertEqual(Orchestra.Tuning.codex(jsonLines([
            ["type": "turn_context", "payload": ["model": "gpt-6-luna",
                                                 "collaboration_mode": ["settings": ["reasoning_effort": NSNull()]]]],
        ])), .init(model: "gpt-6-luna", effort: nil))
    }

    func testPiNamesItWhenItChanges() {
        XCTAssertEqual(Orchestra.Tuning.pi(jsonLines([
            ["type": "session", "version": "3"],
            ["type": "model_change", "provider": "anthropic", "modelId": "claude-opus-4-8"],
            ["type": "thinking_level_change", "thinkingLevel": "medium"],
            ["type": "message", "message": ["role": "assistant", "provider": "anthropic", "model": "claude-opus-4-8"]],
            ["type": "thinking_level_change", "thinkingLevel": "high"],
        ])), .init(model: "anthropic/claude-opus-4-8", effort: "high"))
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
