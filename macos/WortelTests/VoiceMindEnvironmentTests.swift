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

    /// The settings file is found in `CLAUDE_CONFIG_DIR`, else in ~/.claude,
    /// and a missing or broken one gives nothing.
    func testSettingsFileIsFoundWhereClaudeCodeKeepsIt() throws {
        let home = FileManager.default.temporaryDirectory.appendingPathComponent("mind-env-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: home) }
        let claude = home.appendingPathComponent(".claude")
        let work = home.appendingPathComponent("work")
        try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        XCTAssertEqual(VoiceMindEnvironment.settingsRouting(environment: [:], home: home), [:])
        try Data(#"{"env": {"ANTHROPIC_BASE_URL": "https://a"}}"#.utf8).write(to: claude.appendingPathComponent("settings.json"))
        try Data(#"{"env": {"ANTHROPIC_BASE_URL": "https://b"}}"#.utf8).write(to: work.appendingPathComponent("settings.json"))
        XCTAssertEqual(VoiceMindEnvironment.settingsRouting(environment: [:], home: home), ["ANTHROPIC_BASE_URL": "https://a"])
        XCTAssertEqual(VoiceMindEnvironment.settingsRouting(environment: ["CLAUDE_CONFIG_DIR": work.path], home: home),
                       ["ANTHROPIC_BASE_URL": "https://b"])
        try Data("not json".utf8).write(to: claude.appendingPathComponent("settings.json"))
        XCTAssertEqual(VoiceMindEnvironment.settingsRouting(environment: [:], home: home), [:])
    }
}
