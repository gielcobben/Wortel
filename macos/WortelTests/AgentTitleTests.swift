import XCTest

/// An agent's terminal title read as a session name. Every miss here is
/// silent: a marker glyph the parser doesn't know leaves a session on its
/// placeholder for good, and a state word it lets through names one "Working".
final class AgentTitleTests: XCTestCase {

    // MARK: - Claude Code

    /// The resting title, and the same title while working. The text is the
    /// name; the glyph only says whether the agent is busy.
    func testClaudeTitleAtRestAndWhileWorking() {
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "✳ Session naming improvement"),
                       "Session naming improvement")
        for frame in ["◐", "◑", "◒", "◓"] {
            XCTAssertEqual(AgentTitle.sessionName(fromTitle: "\(frame) Session naming improvement"),
                           "Session naming improvement", frame)
        }
    }

    /// Older builds animated a braille spinner, and older still the dingbat
    /// asterisks. A marker set that stops matching doesn't fail, it just hands
    /// every session back to the placeholder.
    func testEarlierSpinnerFramesStillCount() {
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "⠋ Fix quiesce race"), "Fix quiesce race")
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "✻ Fix quiesce race"), "Fix quiesce race")
        // U+2800 is the blank braille cell TUIs pad with, then a real frame.
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "\u{2800}⠙ Fix quiesce race"),
                       "Fix quiesce race")
    }

    /// Titles keep whatever /rename gave them, slashes included: the folder
    /// split happens later, on the name the manager builds.
    func testKeepsPunctuationInsideTheName() {
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "✳ 002 border-radius video corners"),
                       "002 border-radius video corners")
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "✳   Debug  Wortel   crash  "),
                       "Debug Wortel crash")
    }

    // MARK: - Not a name

    /// A shell's own title has no marker and is not an agent's.
    func testShellTitlesAreIgnored() {
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "me@mac: ~/Developer/wortel"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "npm run build"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: ""))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "✳"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "✳   "))
    }

    /// Gemini CLI and Codex put *state* after the glyph.
    func testStateTitlesAreIgnored() {
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "✦ Working"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "⏲ working"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "◇ Ready"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "✋ Action Required"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "✳ [ ! ] Action Required"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "✳ Claude Code"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "✳ claude"))
    }

    /// Gemini CLI 0.73 ends every title with the folder in brackets
    /// (`CLI_TITLE` when set), so "Ready" arrived as "Ready (wortel)" and an
    /// unnamed session was named that. A state with its context is a state.
    func testGeminiStateTitlesWithTheirFolderAreIgnored() {
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "\u{25C7}  Ready (wortel)", placeholder: "wortel"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "\u{23F2}  Working\u{2026} (wortel)", placeholder: "wortel"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "\u{2726}  Working... (my project)", placeholder: "my project"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "\u{270B}  Action Required (wortel)", placeholder: "wortel"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "\u{25C7}  Ready (a (b))", placeholder: "a (b)"))
        // At home the placeholder is "~", and Gemini says the folder's own name.
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "\u{25C7}  Ready (giel)", placeholder: "~", folder: "giel"))
        // Folder names compare without case.
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "\u{25C7}  Ready (Wortel)", placeholder: "wortel"))
    }

    /// A name with brackets after it, or that only begins with a state word,
    /// is still a name: only a state word is taken for one.
    func testNamesWithBracketsAreKept() {
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "\u{2733} Fix the parser (again)"), "Fix the parser (again)")
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "\u{2733} Ready to merge (wortel)"), "Ready to merge (wortel)")
        // A bracket that is not the session's folder is part of a name.
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "\u{25C7}  Ready (to ship)", placeholder: "wortel"), "Ready (to ship)")
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "\u{25C7}  Ready (to ship)"), "Ready (to ship)")
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "\u{25C7}  Ready(wortel)"), "Ready(wortel)")
    }

    /// Whole-word only: a name that merely starts with a state word is a name.
    func testStateWordsMatchWholeTitlesOnly() {
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "✳ Ready the release notes"),
                       "Ready the release notes")
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "✳ Working tree cleanup"),
                       "Working tree cleanup")
    }

    /// An agent that echoes the directory back has not named anything.
    func testPlaceholderEchoIsIgnored() {
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "✳ wortel", placeholder: "wortel"))
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "✳ wortel", placeholder: "other"), "wortel")
    }

    // MARK: - Grok

    /// Grok's title is its items joined by ` - ` (1.0.112): at rest the
    /// session's name, while working a spinner frame and what it is doing.
    func testGrokTitleAtRestIsTheName() {
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "Reply with pong, no tools - grok", agent: "grok"),
                       "Reply with pong, no tools")
        XCTAssertEqual(AgentTitle.sessionName(fromTitle: "Fix the login - redirect - grok", agent: "grok"),
                       "Fix the login - redirect")
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "grok", agent: "grok"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "Action required - Fix the login - grok", agent: "grok"))
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "app - grok", placeholder: "app", agent: "grok"))
        // Without the agent known, a title with no marker is a shell's.
        XCTAssertNil(AgentTitle.sessionName(fromTitle: "Reply with pong, no tools - grok"))
    }

    /// Its working titles lead with a spinner and say what it is doing,
    /// with or without the agent known: never a name.
    func testGrokWorkingTitlesAreIgnored() {
        for agent in ["grok", nil] as [String?] {
            for title in ["⠧ - Waiting for response… - grok", "⠸ - Responding - grok",
                          "⠋ - Running bash - Fix the login - grok"] {
                XCTAssertNil(AgentTitle.sessionName(fromTitle: title, agent: agent), title)
            }
        }
    }
}
