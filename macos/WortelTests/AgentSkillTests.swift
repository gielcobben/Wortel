import XCTest

/// When Wortel writes its skill into `~/.claude/skills` and `~/.agents/skills`. Every wrong answer
/// is Wortel writing over something the person changed, or bringing back
/// something they removed.
final class AgentSkillTests: XCTestCase {
    private let v1 = Data("version one".utf8)
    private let v2 = Data("version two".utf8)
    private var wroteV1: String { AgentSkill.digest(v1) }

    func testInstalledOnceWhenWanted() {
        XCTAssertEqual(AgentSkill.decide(wanted: true, onDisk: nil, bundled: v1, written: nil), .install)
        XCTAssertEqual(AgentSkill.decide(wanted: false, onDisk: nil, bundled: v1, written: nil), .leave)
    }

    func testDeletedStaysDeleted() {
        XCTAssertEqual(AgentSkill.decide(wanted: true, onDisk: nil, bundled: v2, written: wroteV1), .leave)
    }

    func testUntouchedIsKeptUpToDate() {
        XCTAssertEqual(AgentSkill.decide(wanted: true, onDisk: v1, bundled: v2, written: wroteV1), .update)
        XCTAssertEqual(AgentSkill.decide(wanted: true, onDisk: v1, bundled: v1, written: wroteV1), .leave)
    }

    /// The same file arriving another way (a synced `~/.claude`) is taken as
    /// Wortel's, so a later update still reaches it.
    func testTheSameFileUnrecordedIsAdopted() {
        XCTAssertEqual(AgentSkill.decide(wanted: true, onDisk: v1, bundled: v1, written: nil), .adopt)
        XCTAssertEqual(AgentSkill.decide(wanted: true, onDisk: v1, bundled: v1, written: "older"), .adopt)
    }

    func testEditedIsThePersonsAndLeftAlone() {
        let edited = Data("version one, with my own line".utf8)
        XCTAssertEqual(AgentSkill.decide(wanted: true, onDisk: edited, bundled: v2, written: wroteV1), .leave)
        XCTAssertEqual(AgentSkill.decide(wanted: true, onDisk: edited, bundled: v2, written: nil), .leave,
                       "a skill of the same name Wortel never wrote")
    }

    /// Before the welcome, Claude Code's copy went in unasked wherever
    /// `~/.claude` was. Never asked still means that for it, and only for it:
    /// the shared folder is written on a yes alone.
    func testNeverAskedIsAYesOnlyForClaudeCodesCopy() {
        XCTAssertTrue(AgentSkill.wanted(.claude, allowed: nil, rootExists: true))
        XCTAssertFalse(AgentSkill.wanted(.claude, allowed: nil, rootExists: false))
        XCTAssertFalse(AgentSkill.wanted(.agents, allowed: nil, rootExists: true))
    }

    /// An answer wins over what is on the Mac: a yes writes both copies even
    /// before an agent that reads them is installed, a no writes neither.
    func testAnAnswerWins() {
        for destination in AgentSkill.Destination.allCases {
            XCTAssertTrue(AgentSkill.wanted(destination, allowed: true, rootExists: false))
            XCTAssertFalse(AgentSkill.wanted(destination, allowed: false, rootExists: true))
        }
    }

    /// The record of Claude Code's copy keeps the key it always had, so an
    /// install from before the shared folder is not written over.
    /// A yes whose file could not be written is offered again; one written
    /// and then deleted stays deleted.
    func testAFailedWriteIsStillOffered() {
        let defaults = UserDefaults(suiteName: "skill-\(UUID().uuidString)")!
        let home = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        for destination in AgentSkill.Destination.allCases {
            defaults.set(true, forKey: destination.allowedKey)
        }
        guard AgentSkill.applies else { return }
        XCTAssertTrue(AgentSkill.isOffered(home: home, defaults: defaults))
        for destination in AgentSkill.Destination.allCases {
            defaults.set("digest", forKey: destination.writtenKey)
        }
        XCTAssertFalse(AgentSkill.isOffered(home: home, defaults: defaults))
    }

    func testClaudeCodesRecordKeepsItsKey() {
        XCTAssertEqual(AgentSkill.Destination.claude.writtenKey, "agentSkill.writtenDigest")
        XCTAssertNotEqual(AgentSkill.Destination.agents.writtenKey, AgentSkill.Destination.claude.writtenKey)
        XCTAssertEqual(AgentSkill.Destination.claude.path, ".claude/skills/wortel/SKILL.md")
        XCTAssertEqual(AgentSkill.Destination.agents.path, ".agents/skills/wortel/SKILL.md")
    }

    /// The bundled skill: a name and description every agent can read (the
    /// shared rules: the name is the folder's, the description under 1,024
    /// characters), the move it must offer, and no em-dashes (it is read by
    /// people too).
    func testTheBundledSkill() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources/wortel-skill.md")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.hasPrefix("---\nname: wortel\ndescription: "))
        let description = text.split(separator: "\n")[2].dropFirst("description: ".count)
        XCTAssertLessThan(description.count, 1024)
        XCTAssertTrue(text.contains("wortel cd"))
        XCTAssertTrue(text.contains("Only Claude Code can be moved"))
        XCTAssertFalse(text.contains("\u{2014}"))
        XCTAssertFalse(text.contains("\u{2013}"))
    }

    /// A Debug build's skill: the bundled one with the section on voice
    /// calls at its end, and a description that says when to read it, still
    /// one plain YAML line under the limit.
    func testTheSkillWithTheVoiceCall() throws {
        let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Resources")
        let skill = try String(contentsOf: resources.appendingPathComponent("wortel-skill.md"), encoding: .utf8)
        let section = try String(contentsOf: resources.appendingPathComponent("wortel-skill-voice.md"),
                                 encoding: .utf8)
        let text = AgentSkill.withVoiceCall(skill, section: section)
        XCTAssertTrue(text.hasPrefix("---\nname: wortel\ndescription: "))
        let lines = text.components(separatedBy: "\n")
        let description = lines[2].dropFirst("description: ".count)
        XCTAssertLessThan(description.count, 1024)
        XCTAssertTrue(description.hasSuffix("voice call is driving this session)."))
        XCTAssertFalse(description.contains(": "), "a colon and a space end a plain YAML value")
        XCTAssertFalse(description.contains(" #"))
        XCTAssertEqual(lines[3], "---")
        // Everything the skill had, then the section.
        let body = try XCTUnwrap(skill.range(of: "\n---\n")).upperBound
        XCTAssertTrue(text.contains(skill[body...].trimmingCharacters(in: .whitespacesAndNewlines) + "\n\n## When"))
        XCTAssertTrue(text.hasSuffix(section.trimmingCharacters(in: .whitespacesAndNewlines) + "\n"))
        XCTAssertTrue(text.contains("\n\n## When a voice call drives this session\n"))
        XCTAssertTrue(text.contains("From the voice call"))
        XCTAssertFalse(text.contains("\u{2014}"))
        XCTAssertFalse(text.contains("\u{2013}"))
        // Said twice, it is added once.
        XCTAssertEqual(AgentSkill.withVoiceCall(text, section: section).components(separatedBy: "\n")[2], lines[2])
    }
}
