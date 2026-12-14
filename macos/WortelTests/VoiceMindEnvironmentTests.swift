import XCTest

/// What the call's mind keeps of the environment. A miss either way is
/// serious: a work user's words sent to Anthropic's consumer service instead
/// of their provider, or a mind that thinks it is a session's agent.
final class VoiceMindEnvironmentTests: XCTestCase {

    /// Routing and opt-outs from Wortel's own environment are kept.
    func testRoutingAndOptOutsAreKept() {
        let own = [
            "PATH": "/usr/bin",
            "CLAUDE_CODE_USE_BEDROCK": "1",
            "CLAUDE_CODE_USE_VERTEX": "1",
            "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1",
            "DISABLE_TELEMETRY": "1",
            "ANTHROPIC_BASE_URL": "https://proxy.example",
            "ANTHROPIC_API_KEY": "key",
            "ANTHROPIC_MODEL": "model",
            "AWS_REGION": "eu-west-1",
            "AWS_PROFILE": "work",
            "CLOUD_ML_REGION": "europe-west4",
            "ANTHROPIC_VERTEX_PROJECT_ID": "project",
            "HTTPS_PROXY": "http://proxy:8080",
            "CLAUDE_CONFIG_DIR": "/Users/someone/.claude-work",
        ]
        XCTAssertEqual(VoiceMindEnvironment.make(own: own, settings: [:]), own)
    }

    /// What ties the mind to a Claude Code session or a Wortel session is
    /// dropped, a new `CLAUDE_CODE_` marker included.
    func testSessionMarkersAreDropped() {
        let own = [
            "PATH": "/usr/bin",
            "CLAUDECODE": "1",
            "CLAUDE_PID": "123",
            "AI_AGENT": "claude",
            "WORTEL_SESSION_ID": "8F0D5B43-0000-0000-0000-000000000000",
            "CLAUDE_CODE_ENTRYPOINT": "cli",
            "CLAUDE_CODE_SSE_PORT": "1234",
            "CLAUDE_CODE_PLUGIN_DIRS": "/tmp/wortel-plugin",
            "CLAUDE_CODE_CHILD_SESSION": "1",
            "CLAUDE_CODE_SOMETHING_NEW": "1",
        ]
        XCTAssertEqual(VoiceMindEnvironment.make(own: own, settings: [:]), ["PATH": "/usr/bin"])
    }

    /// The routing of Claude Code's settings is laid over Wortel's own, and
    /// nothing else of the settings comes in.
    func testSettingsRoutingWinsAndNothingElseComes() throws {
        let data = Data("""
        {"env": {"CLAUDE_CODE_USE_BEDROCK": "1", "AWS_REGION": "us-east-1",
                 "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": true,
                 "CLAUDE_CODE_PLUGIN_DIRS": "/elsewhere", "MY_OWN": "x",
                 "CLAUDE_CODE_MAX_OUTPUT_TOKENS": "100"},
         "hooks": {"Stop": []}}
        """.utf8)
        let settings = VoiceMindEnvironment.routing(inSettings: data)
        XCTAssertEqual(settings, ["CLAUDE_CODE_USE_BEDROCK": "1", "AWS_REGION": "us-east-1",
                                  "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"])
        let made = VoiceMindEnvironment.make(own: ["AWS_REGION": "eu-west-1", "HOME": "/h"], settings: settings)
        XCTAssertEqual(made, ["AWS_REGION": "us-east-1", "HOME": "/h", "CLAUDE_CODE_USE_BEDROCK": "1",
                              "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"])
    }

    /// The settings files are the user's (`CLAUDE_CONFIG_DIR`, else
    /// ~/.claude), the project's shared and local, then the managed one,
    /// each over the one before; a missing, broken, oversized or
    /// not-regular one gives nothing.
    func testSettingsFilesAreWeighedAsClaudeCodeWeighsThem() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("mind-env-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appendingPathComponent("home"), work = root.appendingPathComponent("work")
        let project = root.appendingPathComponent("project")
        for folder in [home.appendingPathComponent(".claude"), work, project.appendingPathComponent(".claude")] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        func write(_ json: String, _ url: URL) throws { try Data(json.utf8).write(to: url) }
        try write(#"{"env": {"ANTHROPIC_BASE_URL": "https://user", "AWS_REGION": "user"}}"#,
                  home.appendingPathComponent(".claude/settings.json"))
        try write(#"{"env": {"ANTHROPIC_BASE_URL": "https://work"}}"#, work.appendingPathComponent("settings.json"))
        try write(#"{"env": {"AWS_REGION": "project"}}"#, project.appendingPathComponent(".claude/settings.json"))
        try write(#"{"env": {"AWS_REGION": "local"}}"#, project.appendingPathComponent(".claude/settings.local.json"))

        let files = VoiceMindEnvironment.settingsFiles(environment: [:], home: home, folder: project.path)
        XCTAssertEqual(files.last, VoiceMindEnvironment.managedSettings)
        XCTAssertEqual(VoiceMindEnvironment.settingsRouting(files: Array(files.dropLast())),
                       ["ANTHROPIC_BASE_URL": "https://user", "AWS_REGION": "local"])
        let other = VoiceMindEnvironment.settingsFiles(environment: ["CLAUDE_CONFIG_DIR": work.path], home: home, folder: nil)
        XCTAssertEqual(VoiceMindEnvironment.settingsRouting(files: Array(other.dropLast())), ["ANTHROPIC_BASE_URL": "https://work"])

        // Broken, a folder, too large: nothing.
        try write("not json", work.appendingPathComponent("settings.json"))
        XCTAssertEqual(VoiceMindEnvironment.settingsRouting(files: [work.appendingPathComponent("settings.json")]), [:])
        XCTAssertNil(VoiceMindEnvironment.readSettings(work))
        let big = work.appendingPathComponent("big.json")
        try Data(count: VoiceMindEnvironment.settingsLimit + 1).write(to: big)
        XCTAssertNil(VoiceMindEnvironment.readSettings(big))
    }

    /// The session's agent's routing (a `.zshrc` export Wortel never sees)
    /// is laid over Wortel's own, and settings over both; what ties the
    /// agent to its session never comes across.
    func testTheAgentsRoutingIsKept() {
        let agentEnvironment = ["CLAUDE_CODE_USE_BEDROCK": "1", "AWS_PROFILE": "work", "WORTEL_SESSION_ID": "x",
                                "CLAUDECODE": "1", "CLAUDE_CODE_ENTRYPOINT": "cli", "TERM": "xterm-ghostty"]
        let agent = VoiceMindEnvironment.agentRouting([nil, agentEnvironment, ["AWS_PROFILE": "second"]])
        XCTAssertEqual(agent, ["CLAUDE_CODE_USE_BEDROCK": "1", "AWS_PROFILE": "work"])
        XCTAssertNil(VoiceMindEnvironment.agentRouting([nil, nil]))
        let made = VoiceMindEnvironment.make(own: ["HOME": "/h", "AWS_PROFILE": "default"], agent: agent,
                                             settings: ["AWS_REGION": "eu-west-1"])
        XCTAssertEqual(made, ["HOME": "/h", "AWS_PROFILE": "work", "CLAUDE_CODE_USE_BEDROCK": "1", "AWS_REGION": "eu-west-1"])
    }

    /// The environment of a process, read out of `KERN_PROCARGS2`'s shape:
    /// argc, the path and its padding, the arguments, then the environment.
    func testAProcessEnvironmentIsReadAfterItsArguments() throws {
        var buffer = withUnsafeBytes(of: Int32(2)) { Array($0) }
        for part in ["/usr/local/bin/node", "", "", "node", "claude", "AWS_PROFILE=work", "A=b=c", "EMPTY="] {
            buffer += Array(part.utf8) + [0]
        }
        let environment = try XCTUnwrap(ProcessTable.environment(procArgs: buffer))
        XCTAssertEqual(environment, ["AWS_PROFILE": "work", "A": "b=c", "EMPTY": ""])
        XCTAssertNil(ProcessTable.environment(procArgs: [1, 0]))
        // Our own process answers (xctest isn't one of Apple's platform
        // binaries here, or it says nothing, never something wrong).
        if let own = ProcessTable.environment(of: getpid()) { XCTAssertEqual(own["HOME"], ProcessInfo.processInfo.environment["HOME"]) }
    }
}
