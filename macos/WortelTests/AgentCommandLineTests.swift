import XCTest

/// What a resume carries over from the line that started the agent. A slip
/// here is silent: a resumed agent that asks for permission at every step, on
/// another model, or a flag's value typed in as a prompt.
final class AgentCommandLineTests: XCTestCase {
    private let id = "80297191-7afb-4301-8566-909b3e04fdfc"

    private func resume(_ agent: String, _ argv: String?, id: String? = nil) -> String? {
        AgentResumeStore.resumeCommand(
            for: AgentMarker(agent: agent, model: nil, cwd: nil, argv: argv, shellPID: nil, startedAt: nil),
            knownConversationID: id)
    }

    func testPermissionModeAndModelComeBack() {
        XCTAssertEqual(
            resume("claude", "claude --dangerously-skip-permissions --model opus fix the build", id: id),
            "claude --resume \(id) --dangerously-skip-permissions --model opus")
        XCTAssertEqual(
            resume("claude", "claude --permission-mode=plan --resume 11111111-1111-1111-1111-111111111111", id: id),
            "claude --resume \(id) --permission-mode=plan")
    }

    func testTheConversationFlagsAndPromptsAreNotCarried() {
        XCTAssertEqual(resume("claude", "claude -c -p hello", id: id), "claude --resume \(id)")
        XCTAssertEqual(resume("pi", "pi --session abc --model sonnet", id: "def"),
                       "pi --session def --model sonnet")
    }

    func testAValueTheShellWouldHaveToReadIsDropped() {
        XCTAssertEqual(resume("claude", "claude --model \"$MODEL\" --dangerously-skip-permissions", id: id),
                       "claude --resume \(id) --dangerously-skip-permissions")
        // A flag followed by another flag has no value to carry.
        XCTAssertEqual(resume("claude", "claude --model --verbose", id: id), "claude --resume \(id) --verbose")
    }

    func testTheLauncherComesBack() {
        XCTAssertEqual(resume("claude", "CLAUDE_CONFIG_DIR=/Users/me/.work claude", id: id),
                       "CLAUDE_CONFIG_DIR=/Users/me/.work claude --resume \(id)")
        XCTAssertEqual(resume("pi", "devx pi --model x", id: "abc"), "devx pi --session abc --model x")
        XCTAssertEqual(resume("claude", "/opt/bin/claude", id: id), "/opt/bin/claude --resume \(id)")
        // `exec` would replace the shell the resume is typed into.
        XCTAssertEqual(resume("claude", "exec claude", id: id), "claude --resume \(id)")
        // Not named by a word of its own, or something in front needs a shell.
        XCTAssertEqual(resume("claude", "npx @anthropic-ai/claude-code", id: id), "claude --resume \(id)")
        XCTAssertEqual(resume("claude", "FOO=\"a b\" claude", id: id), "claude --resume \(id)")
    }

    /// A single-quoted environment value is read back as written, so it comes
    /// back; one with a space in it, or anything a shell would expand, does not.
    func testASingleQuotedSettingComesBack() {
        let tabsOff = #"OPENCODE_CLI_CONFIG_CONTENT='{"tabs":{"mode":"off"}}'"#
        XCTAssertEqual(resume("opencode", "\(tabsOff) opencode"), "\(tabsOff) opencode --continue")
        XCTAssertEqual(resume("opencode", "\(tabsOff) opencode --auto", id: "ses_dc91bcb4effeyduKkGn8US6FFx"),
                       "\(tabsOff) opencode --session ses_dc91bcb4effeyduKkGn8US6FFx --auto")
        XCTAssertEqual(resume("opencode", #"X='{"a": 1}' opencode"#), "opencode --continue")
        XCTAssertEqual(resume("opencode", "X='$(rm)'\"x\" opencode"), "opencode --continue")
        XCTAssertTrue(AgentCommandLine.isLiteralAssignment("A_1='x y'"))
        XCTAssertFalse(AgentCommandLine.isLiteralAssignment("1A='x'"))
        XCTAssertFalse(AgentCommandLine.isLiteralAssignment("A='it's'"))
        XCTAssertFalse(AgentCommandLine.isLiteralAssignment("A=\"x\""))
        XCTAssertFalse(AgentCommandLine.isLiteralAssignment("--model='x'"))
        // One command, so it may sleep and move; what follows still counts.
        XCTAssertTrue(AgentCommandLine.isSimple("\(tabsOff) opencode --auto"))
        XCTAssertTrue(AgentCommandLine.isSimple("A='x y' B='$(z)' opencode"))
        XCTAssertFalse(AgentCommandLine.isSimple("\(tabsOff) opencode; rm -rf build"))
        XCTAssertFalse(AgentCommandLine.isSimple("A=\"{x}\" opencode"))
        XCTAssertFalse(AgentCommandLine.isSimple("opencode '{}'"))
    }

    /// OpenCode's own flags for how it runs and which server holds the
    /// conversation, never its conversation flags or its prompt.
    func testOpenCodeFlagsComeBack() {
        let a = "ses_dc91bcb4effeyduKkGn8US6FFx", b = "ses_dc900479dffeixciTpHXLlxqR0"
        XCTAssertEqual(resume("opencode", "opencode --auto --server http://127.0.0.1:4096 --prompt hello", id: a),
                       "opencode --session \(a) --auto --server http://127.0.0.1:4096")
        XCTAssertEqual(resume("opencode", "opencode -s \(a) --standalone", id: b),
                       "opencode --session \(b) --standalone")
        // No conversation it could be told by: the newest in the folder.
        XCTAssertEqual(resume("opencode", "opencode --auto", id: "ses_a"), "opencode --continue --auto")
    }

    /// A V2 installed beside a 1.x is started as `opencode2`, and has to be
    /// resumed as that, with what it was given.
    func testOpenCodeBySecondNameComesBackAsTyped() {
        let id = "ses_dc91bcb4effeyduKkGn8US6FFx"
        XCTAssertEqual(resume("opencode", "opencode2 --server http://127.0.0.1:4096", id: id),
                       "opencode2 --session \(id) --server http://127.0.0.1:4096")
        XCTAssertEqual(resume("opencode", "/opt/bin/opencode2", id: id), "/opt/bin/opencode2 --session \(id)")
    }

    /// The marker records the line from the agent to its end; what follows
    /// a separator belongs to another command.
    func testOnlyTheAgentsOwnCommandCounts() {
        XCTAssertEqual(resume("claude", "claude; codex --model gpt-5", id: id), "claude --resume \(id)")
        XCTAssertEqual(resume("claude", "claude --model opus && say done", id: id),
                       "claude --resume \(id) --model opus")
        XCTAssertEqual(AgentCommandLine.words("claude --verbose; ls"), ["claude", "--verbose"])
        XCTAssertNil(AgentResumeStore.claudeResumeTarget(argv: "claude | claude --resume \(id)"))
    }

    func testCodexTakesItsOptionsAfterResume() {
        XCTAssertEqual(resume("codex", "codex --full-auto -m o3", id: "abc"), "codex resume --full-auto -m o3 abc")
        XCTAssertEqual(resume("codex", "codex -m o3", id: nil), "codex resume -m o3 --last")
    }

    func testAnIdThatCantBeTypedIsNotUsed() {
        XCTAssertEqual(resume("pi", "pi", id: "abc; rm -rf ~"), "pi -c")
        XCTAssertEqual(resume("pi", "pi", id: "--evil"), "pi -c")
    }

    /// Re-run as typed only when it is one simple command; otherwise typed
    /// and left at the prompt, so `; rm -rf build` doesn't run again.
    func testACompoundLineIsNotRunAgain() {
        func input(_ argv: String) -> String? {
            AgentResumeStore.resumeInput(for: AgentMarker(agent: "ollama", model: nil, cwd: nil,
                                                          argv: argv, shellPID: nil, startedAt: nil))
        }
        XCTAssertEqual(input("ollama run llama3"), "ollama run llama3\n")
        XCTAssertEqual(input("ollama run x; rm -rf build"), "ollama run x; rm -rf build")
        XCTAssertEqual(input("ollama run x && git push -f"), "ollama run x && git push -f")
    }

    func testClaudeNamesItsConversationOnTheCommandLine() {
        XCTAssertEqual(AgentResumeStore.claudeResumeTarget(argv: "claude --session-id \(id)"), id)
        XCTAssertNil(AgentResumeStore.claudeResumeTarget(argv: "claude --resume \(id) --fork-session"))
    }

    /// Claude's folder for a project is the physical path, escaped per UTF-16
    /// unit. A wrong folder drops an exact conversation id as "not found".
    func testClaudeProjectFolderName() {
        XCTAssertEqual(AgentResumeStore.claudeProjectName(for: "/Users/me/Developer/wortel"),
                       "-Users-me-Developer-wortel")
        XCTAssertEqual(AgentResumeStore.claudeProjectName(for: "/a/é😀"), "-a----")
        XCTAssertEqual(AgentResumeStore.physicalPath("/tmp"), "/private/tmp")
        XCTAssertEqual(AgentConversation.resolved("/tmp"), "/private/tmp")
        XCTAssertEqual(AgentResumeStore.physicalPath("/no/such/place"), "/no/such/place")
    }

    /// The resume, then the carried flags; Codex's go between its `resume`
    /// and the conversation.
    func testTheResumeCommand() {
        XCTAssertEqual(
            AgentCommandLine.command(agent: "claude", argv: "claude --model opus",
                                     resume: ["--resume", "/Users/x/.claude/projects/-a/\(id).jsonl"]),
            "claude --resume /Users/x/.claude/projects/-a/\(id).jsonl --model opus")
        XCTAssertEqual(
            AgentCommandLine.command(agent: "codex", argv: "codex -m o3", resume: ["resume", id]),
            "codex resume -m o3 \(id)")
    }

    // MARK: - Gemini CLI's session id

    private let pinned = "f8f7aed0-7362-4264-a53a-a5f09d61abcc"

    private func pin(_ line: String) -> String {
        AgentCommandLine.pinningGeminiSession(line, version: "0.73.0", id: pinned)
    }

    /// A new Gemini CLI started by Wortel is given its conversation's id, so
    /// two in one folder resume apart.
    func testANewGeminiIsGivenItsSessionID() {
        XCTAssertEqual(pin("gemini\n"), "gemini --session-id \(pinned)\n")
        XCTAssertEqual(pin("gemini -y --model gemini-3-flash-preview\n"),
                       "gemini --session-id \(pinned) -y --model gemini-3-flash-preview\n")
        XCTAssertEqual(pin("exec gemini\n"), "exec gemini --session-id \(pinned)\n")
        XCTAssertEqual(pin("/opt/bin/gemini\n"), "/opt/bin/gemini --session-id \(pinned)\n")
        XCTAssertEqual(pin("CLI_TITLE='work' gemini"), "CLI_TITLE='work' gemini --session-id \(pinned)")
    }

    /// Anything that names a conversation, runs once, or is not a plain line
    /// is left as typed.
    func testAGeminiLineThatIsNotANewConversationIsLeftAlone() {
        for line in ["gemini --resume\n", "gemini -r latest\n", "gemini --resume=3\n", "gemini --session-id \(pinned)\n",
                     "gemini --session-file x.json\n", "gemini -p hello\n", "gemini --prompt=hello\n",
                     "gemini --version\n", "gemini mcp list\n", "gemini extensions list\n", "gemini --list-sessions\n",
                     "gemini -yd\n", "gemini --acp\n", "gemini; ls\n", "gemini | tee log\n", "devx gemini\n",
                     "claude\n", "\n"] {
            XCTAssertEqual(pin(line), line, line)
        }
    }

    /// A Gemini CLI without `--session-id` refuses it (yargs strict), so the
    /// line is left as typed unless the version is known to have it.
    func testGeminiIsPinnedOnlyWhenItsVersionTakesTheFlag() {
        func pin(_ version: String?) -> String {
            AgentCommandLine.pinningGeminiSession("gemini\n", version: version, id: pinned)
        }
        XCTAssertEqual(pin("0.41.0"), "gemini --session-id \(pinned)\n")
        XCTAssertEqual(pin("0.73.0"), "gemini --session-id \(pinned)\n")
        XCTAssertEqual(pin("0.75.0-nightly.20261214"), "gemini --session-id \(pinned)\n")
        XCTAssertEqual(pin("1.0.0"), "gemini --session-id \(pinned)\n")
        for old in ["0.40.1", "0.30.0", "0.9.0", nil, "latest"] {
            XCTAssertEqual(pin(old), "gemini\n", old ?? "nil")
        }
    }

    /// The version comes from the package the shell's `gemini` is in, the way
    /// a running one's does.
    func testTheVersionOfAnInstalledGeminiIsReadFromItsPackage() {
        let files = ["/n/lib/node_modules/@google/gemini-cli/package.json": #"{"name":"@google/gemini-cli","version":"0.73.0"}"#]
        XCTAssertEqual(
            AgentVersion.version(agent: "gemini", executable: "/n/lib/node_modules/@google/gemini-cli/bundle/gemini.js",
                                 arguments: [], resolve: { $0 }, read: { files[$0]?.data(using: .utf8) }),
            "0.73.0")
    }

    /// What was typed with the id on it resumes as it was started, without it.
    func testThePinnedLineIsNotCarriedToTheResume() {
        XCTAssertEqual(
            resume("gemini", "gemini --session-id \(pinned) -y", id: id),
            "gemini --resume \(id)")
    }

    /// Grok's and Antigravity CLI's own flags (1.0.112 and 1.5.32), and an
    /// exact resume in each one's words.
    func testGrokAndAntigravityFlagsComeBack() {
        let grok = "01a2845d-fdb3-7b70-a414-73832b9e72ae"
        XCTAssertEqual(resume("grok", "grok --always-approve -m grok-4.7 fix the build", id: grok),
                       "grok --resume \(grok) --always-approve -m grok-4.7")
        XCTAssertEqual(resume("grok", "grok -c --permission-mode plan"), "grok --continue --permission-mode plan")
        XCTAssertEqual(resume("agy", "agy --dangerously-skip-permissions --model gemini-3 -i hello", id: id),
                       "agy --conversation \(id) --dangerously-skip-permissions --model gemini-3")
        XCTAssertEqual(resume("agy", "agy --mode plan"), "agy --continue --mode plan")
    }
}
