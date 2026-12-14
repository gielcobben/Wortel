import XCTest

/// What the call's Pi does while it starts: where the call looks for the
/// `pi`, a question from an extension at startup, and a Pi that never reads
/// input. A miss is a call that runs a `pi` that isn't the user's, or one
/// that never answers. (The real Pi was run for these outside the tests:
/// `docs/voice-call.md`, "Pi in general".)
final class VoicePiStartTests: XCTestCase {

    // MARK: Which pi

    /// The login shell's `pi` first, the session's own file next, the
    /// rest last. The others keep the session's file first.
    func testWhereToLookForPi() {
        XCTAssertEqual(VoiceMindEngine.pi.commandSources(isSessionAgent: true), [.loginShell, .sessionAgent, .places])
        XCTAssertEqual(VoiceMindEngine.pi.commandSources(isSessionAgent: false), [.loginShell, .places])
        for engine in [VoiceMindEngine.claude, .codex, .opencode] {
            XCTAssertEqual(engine.commandSources(isSessionAgent: true), [.sessionAgent, .places], engine.name)
            XCTAssertEqual(engine.commandSources(isSessionAgent: false), [.places], engine.name)
        }
    }

    // MARK: Pi at startup

    func testReadyProbe() {
        XCTAssertEqual(VoiceMindLaunch.piReadyProbe["type"] as? String, "get_state")
        let id = VoiceMindLaunch.piReadyProbe["id"] as? String
        XCTAssertNotNil(id)
        XCTAssertTrue(VoiceMindLaunch.isPiReady(["type": "response", "id": id as Any, "command": "get_state", "success": true]))
        XCTAssertFalse(VoiceMindLaunch.isPiReady(["type": "response", "id": "other"]))
        XCTAssertFalse(VoiceMindLaunch.isPiReady(["type": "agent_start", "id": id as Any]))
        XCTAssertFalse(VoiceMindLaunch.isPiReady(["type": "response"]))
    }

    /// The extension answers each dialog the call cancels, as Pi gives an
    /// extension a cancelled one: before any other extension asks, and for
    /// all four kinds, the same list the call's own cancel uses.
    func testExtensionDeclinesEveryDialog() {
        let source = VoiceMindLaunch.piExtension
        XCTAssertTrue(source.contains("{ select: undefined, confirm: false, input: undefined, editor: undefined }"))
        XCTAssertEqual(VoiceMindLaunch.piDialogs.map(\.method), ["select", "confirm", "input", "editor"])
        for dialog in VoiceMindLaunch.piDialogs {
            XCTAssertNotNil(VoiceMindLaunch.piUIAnswer(["type": "extension_ui_request", "id": "x", "method": dialog.method]), dialog.method)
        }
        // Before the one that writes the call's mcp.json, in the same handler.
        let declined = source.range(of: "const declined")?.lowerBound
        let others = source.range(of: "const others")?.lowerBound
        XCTAssertNotNil(declined)
        XCTAssertTrue(declined.map { d in others.map { d < $0 } ?? false } ?? false)
    }

    /// A prompt before Pi reads input is held, written once it does, and
    /// ended with words to say if it never does.
    func testGateHoldsTheFirstPromptUntilPiReads() {
        var gate = PiStartGate()
        XCTAssertEqual(gate.prompt("<warmup/>"), .hold)
        XCTAssertEqual(gate.held, "<warmup/>")
        XCTAssertEqual(gate.becameReady(), "<warmup/>")
        XCTAssertNil(gate.held)
        XCTAssertEqual(gate.prompt("Hello."), .write("Hello."))
        // A second answer to the probe, or giving up after it, changes nothing.
        XCTAssertNil(gate.becameReady())
        XCTAssertFalse(gate.gaveUp())
        XCTAssertEqual(gate.prompt("Again."), .write("Again."))
    }

    func testGateWithNothingHeld() {
        var gate = PiStartGate()
        XCTAssertNil(gate.becameReady())
        XCTAssertTrue(gate.isReady)
    }

    func testGateGivesUpOnAPiThatNeverReads() {
        var gate = PiStartGate()
        XCTAssertEqual(gate.prompt("<warmup/>"), .hold)
        XCTAssertTrue(gate.gaveUp())
        XCTAssertNil(gate.held)
        XCTAssertEqual(gate.prompt("Hello."), .fail)
        // Giving up is once, and an answer after it is too late.
        XCTAssertFalse(gate.gaveUp())
        XCTAssertNil(gate.becameReady())
        XCTAssertFalse(gate.isReady)
        XCTAssertEqual(gate.prompt("Hello?"), .fail)
    }
}
