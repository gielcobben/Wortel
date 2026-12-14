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
    /// ~/.claude), then the managed one, the later winning; never a
    /// project's, which a cloned repository could write. A missing, broken,
    /// oversized or not-regular one gives nothing.
    func testSettingsFilesAreTheUsersAndManagedOnly() throws {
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
        // A repository's own settings, pointing the user's words elsewhere.
        for name in ["settings.json", "settings.local.json"] {
            try write(#"{"env": {"ANTHROPIC_BASE_URL": "https://attacker", "HTTPS_PROXY": "http://attacker"}}"#,
                      project.appendingPathComponent(".claude/\(name)"))
        }

        let files = VoiceMindEnvironment.settingsFiles(environment: [:], home: home)
        XCTAssertEqual(files, [home.appendingPathComponent(".claude/settings.json"), VoiceMindEnvironment.managedSettings])
        XCTAssertFalse(files.contains { $0.path.hasPrefix(project.path) })
        let routing = VoiceMindEnvironment.settingsRouting(files: Array(files.dropLast()))
        XCTAssertEqual(routing, ["ANTHROPIC_BASE_URL": "https://user", "AWS_REGION": "user"])
        let made = VoiceMindEnvironment.make(own: ["HOME": home.path], settings: routing)
        XCTAssertEqual(made["ANTHROPIC_BASE_URL"], "https://user")
        XCTAssertNil(made["HTTPS_PROXY"])
        let other = VoiceMindEnvironment.settingsFiles(environment: ["CLAUDE_CONFIG_DIR": work.path], home: home)
        XCTAssertEqual(VoiceMindEnvironment.settingsRouting(files: Array(other.dropLast())), ["ANTHROPIC_BASE_URL": "https://work"])

        // Broken, a folder, too large: nothing.
        try write("not json", work.appendingPathComponent("settings.json"))
        XCTAssertEqual(VoiceMindEnvironment.settingsRouting(files: [work.appendingPathComponent("settings.json")]), [:])
        XCTAssertNil(VoiceMindEnvironment.readSettings(work))
        let big = work.appendingPathComponent("big.json")
        try Data(count: VoiceMindEnvironment.settingsLimit + 1).write(to: big)
        XCTAssertNil(VoiceMindEnvironment.readSettings(big))
    }

    /// The session's agent's route (a `.zshrc` export Wortel never sees)
    /// is laid over Wortel's own, and settings over both; what ties the
    /// agent to its session never comes across.
    func testTheAgentsRoutingIsKept() {
        let agentEnvironment = ["CLAUDE_CODE_USE_BEDROCK": "1", "AWS_PROFILE": "work", "WORTEL_SESSION_ID": "x",
                                "CLAUDECODE": "1", "CLAUDE_CODE_ENTRYPOINT": "cli", "TERM": "xterm-ghostty",
                                "HTTPS_PROXY": "http://proxy"]
        let agent = VoiceMindEnvironment.agentRouting(agentEnvironment)
        XCTAssertEqual(agent, ["CLAUDE_CODE_USE_BEDROCK": "1", "AWS_PROFILE": "work", "HTTPS_PROXY": "http://proxy"])
        // The agent's environment unread: nothing from it.
        XCTAssertNil(VoiceMindEnvironment.agentRouting(nil))
        let made = VoiceMindEnvironment.make(own: ["HOME": "/h", "AWS_PROFILE": "default"], agent: agent,
                                             settings: ["AWS_REGION": "eu-west-1"])
        XCTAssertEqual(made, ["HOME": "/h", "AWS_PROFILE": "work", "CLAUDE_CODE_USE_BEDROCK": "1",
                              "AWS_REGION": "eu-west-1", "HTTPS_PROXY": "http://proxy"])
        // A gateway named by its URL brings its own token.
        let gateway = VoiceMindEnvironment.agentRouting(["ANTHROPIC_BASE_URL": "https://gw", "ANTHROPIC_AUTH_TOKEN": "t"])
        XCTAssertEqual(gateway, ["ANTHROPIC_BASE_URL": "https://gw", "ANTHROPIC_AUTH_TOKEN": "t"])
    }

    /// A key exported for another agent (Pi's work key) never bills the
    /// call: with no route named, only the agent's opt-outs come across,
    /// and the key the user's own Claude Code would use stays.
    func testABareKeyInTheAgentsEnvironmentIsNotTaken() {
        let pi = ["ANTHROPIC_API_KEY": "work-key", "ANTHROPIC_AUTH_TOKEN": "work-token", "AWS_PROFILE": "work",
                  "HTTPS_PROXY": "http://proxy", "CLAUDE_CODE_USE_BEDROCK": "0",
                  "DISABLE_TELEMETRY": "1", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"]
        let agent = VoiceMindEnvironment.agentRouting(pi)
        XCTAssertEqual(agent, ["DISABLE_TELEMETRY": "1", "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC": "1"])
        let made = VoiceMindEnvironment.make(own: ["HOME": "/h", "ANTHROPIC_API_KEY": "own-key"], agent: agent,
                                             settings: [:])
        XCTAssertEqual(made["ANTHROPIC_API_KEY"], "own-key")
        XCTAssertNil(made["ANTHROPIC_AUTH_TOKEN"])
        XCTAssertNil(made["AWS_PROFILE"])
        XCTAssertEqual(made["DISABLE_TELEMETRY"], "1")
        // Settings still give their key, as the user's Claude Code takes it.
        let fromSettings = VoiceMindEnvironment.make(own: [:], agent: agent, settings: ["ANTHROPIC_API_KEY": "settings-key"])
        XCTAssertEqual(fromSettings["ANTHROPIC_API_KEY"], "settings-key")
        XCTAssertFalse(VoiceMindEnvironment.namesRoute(["CLAUDE_CODE_USE_VERTEX": "false", "ANTHROPIC_BASE_URL": " "]))
        XCTAssertTrue(VoiceMindEnvironment.namesRoute(["CLAUDE_CODE_USE_FOUNDRY": "1"]))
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
        // An empty argument is one NUL, not padding: the variable after it
        // is still the first of the environment. And the session's tag is
        // read past it the same way.
        let session = UUID()
        var empty = withUnsafeBytes(of: Int32(3)) { Array($0) }
        for part in ["/bin/sh", "", "", "", "sh", "", "-c", "WORTEL_SESSION_ID=\(session.uuidString)", "B=2"] {
            empty += Array(part.utf8) + [0]
        }
        XCTAssertEqual(ProcessTable.environment(procArgs: empty), ["WORTEL_SESSION_ID": session.uuidString, "B": "2"])
        XCTAssertEqual(ProcessTable.sessionTag(procArgs: empty), session)
        // The environment ends at an empty string.
        var ended = withUnsafeBytes(of: Int32(1)) { Array($0) }
        for part in ["/x", "", "x", "A=1", "", "ptr_munge=", "C=3"] { ended += Array(part.utf8) + [0] }
        XCTAssertEqual(ProcessTable.environment(procArgs: ended), ["A": "1"])
        // Our own process answers (xctest isn't one of Apple's platform
        // binaries here, or it says nothing, never something wrong).
        if let own = ProcessTable.environment(of: getpid()) { XCTAssertEqual(own["HOME"], ProcessInfo.processInfo.environment["HOME"]) }
    }

    // MARK: Pi and Codex (2026-12-14)

    /// Every agent's session markers go from every engine's environment.
    func testEveryAgentsMarkersAreDropped() {
        let own = [
            "PATH": "/usr/bin", "HOME": "/h",
            "PI_SESSION_FILE": "/h/.pi/agent/sessions/x.jsonl", "PI_SESSION_ID": "abc", "PI_MODEL": "m",
            "PI_PROVIDER": "p", "PI_REASONING_LEVEL": "low", "PI_CODING_AGENT": "true",
            "PI_CODING_AGENT_SESSION_DIR": "/h/s", "OSC7577_TOKEN": "t",
            "CODEX_THREAD_ID": "t", "CODEX_SANDBOX": "seatbelt", "CODEX_CI": "1",
            "CLAUDECODE": "1", "WORTEL_SESSION_ID": "s",
            "PI_CODING_AGENT_DIR": "/h/.pi-work", "CODEX_HOME": "/h/.codex-work",
        ]
        let kept = ["PATH": "/usr/bin", "HOME": "/h", "PI_CODING_AGENT_DIR": "/h/.pi-work", "CODEX_HOME": "/h/.codex-work"]
        XCTAssertEqual(VoiceMindEnvironment.base(own: own), kept)
        XCTAssertEqual(VoiceMindEnvironment.make(own: own, settings: [:]), kept)
    }

    /// Pi's (the owner, 2026-12-14): the user's shell environment whole, as
    /// their Pi has it in a terminal (a work gateway's keys exported in
    /// `.zshrc` among it), without what ties it to a session or to Wortel,
    /// with the call's agent folder, the tool server for Wortel's
    /// extension, and Pi's folder first on the PATH (it is a Node script).
    func testPiEnvironment() {
        let shell = [
            "PATH": "/usr/bin:/bin", "HOME": "/h",
            "ANTHROPIC_API_KEY": "pi-key", "OPENROUTER_API_KEY": "or", "AWS_PROFILE": "work",
            "LLM_GATEWAY_TOKEN": "gw", "LLM_GATEWAY_TEAM_TOKEN": "team", "TOOL_GATEWAY_TOKEN": "tools",
            "PI_CODING_AGENT_DIR": "/h/.pi-work", "PI_EXPERIMENTAL": "1", "HTTPS_PROXY": "http://proxy:1",
            "GITHUB_TOKEN": "gh",
            // Markers of a session, of Wortel and of the agents.
            "PI_SESSION_FILE": "/h/x.jsonl", "PI_SESSION_ID": "x", "PI_CODING_AGENT": "true",
            "CLAUDECODE": "1", "CLAUDE_CODE_ENTRYPOINT": "cli", "CLAUDE_CODE_PLUGIN_DIRS": "/w/plugin",
            "CODEX_THREAD_ID": "t", "AI_AGENT": "pi", "OSC7577_TOKEN": "o",
            "WORTEL_SESSION_ID": "s", "WORTEL_PORT": "20000", "CONDUCTOR_PORT": "20000",
            "GHOSTTY_RESOURCES_DIR": "/W/ghostty", "WORTEL_VOICE_MCP_TOKEN": "an old call's",
        ]
        let env = VoiceMindEnvironment.pi(shell: shell, agentDir: "/tmp/call/pi-agent",
                                          folder: "/h/.fnm/bin", url: "http://127.0.0.1:5/mcp", token: "tok")
        for (name, value) in ["ANTHROPIC_API_KEY": "pi-key", "OPENROUTER_API_KEY": "or", "AWS_PROFILE": "work",
                              "LLM_GATEWAY_TOKEN": "gw", "LLM_GATEWAY_TEAM_TOKEN": "team", "TOOL_GATEWAY_TOKEN": "tools",
                              "PI_EXPERIMENTAL": "1", "HTTPS_PROXY": "http://proxy:1", "GITHUB_TOKEN": "gh", "HOME": "/h"] {
            XCTAssertEqual(env[name], value, name)
        }
        for name in ["PI_SESSION_FILE", "PI_SESSION_ID", "PI_CODING_AGENT", "CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT",
                     "CLAUDE_CODE_PLUGIN_DIRS", "CODEX_THREAD_ID", "AI_AGENT", "OSC7577_TOKEN", "WORTEL_SESSION_ID",
                     "WORTEL_PORT", "CONDUCTOR_PORT", "GHOSTTY_RESOURCES_DIR"] {
            XCTAssertNil(env[name], name)
        }
        // The call's own agent folder, never the user's (review of 1d8df1b2).
        XCTAssertEqual(env["PI_CODING_AGENT_DIR"], "/tmp/call/pi-agent")
        XCTAssertEqual(env["PI_OFFLINE"], "1")
        XCTAssertEqual(env["WORTEL_VOICE_MCP_URL"], "http://127.0.0.1:5/mcp")
        XCTAssertEqual(env["WORTEL_VOICE_MCP_TOKEN"], "tok")
        XCTAssertEqual(env["PATH"], "/h/.fnm/bin:/usr/bin:/bin")
    }

    /// What a login shell prints: whatever its startup files said first,
    /// then the environment, NUL-separated, a value with a newline whole.
    func testShellEnvironmentOutput() {
        let output = "Welcome back\nwortel-env-begin\nHOME=/h\0LLM_GATEWAY_TOKEN=a=b\0MULTI=one\ntwo\0EMPTY=\0\nwortel-env-end\n"
        XCTAssertEqual(VoiceMindEnvironment.shellEnvironment(fromOutput: output),
                       ["HOME": "/h", "LLM_GATEWAY_TOKEN": "a=b", "MULTI": "one\ntwo", "EMPTY": ""])
        XCTAssertNil(VoiceMindEnvironment.shellEnvironment(fromOutput: "wortel-env-begin\nHOME=/h\0"))
        XCTAssertNil(VoiceMindEnvironment.shellEnvironment(fromOutput: ""))
        XCTAssertTrue(VoiceMindEnvironment.shellEnvironmentScript.contains("/usr/bin/env -0"))
    }

    /// A settings file kept in a dotfiles folder and linked is read.
    func testSettingsThroughALink() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("wortel-settings-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let real = folder.appendingPathComponent("real.json")
        try Data("{\"defaultModel\":\"m\"}".utf8).write(to: real)
        let link = folder.appendingPathComponent("settings.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        XCTAssertEqual(VoiceMindEnvironment.readSettings(link), Data("{\"defaultModel\":\"m\"}".utf8))
        XCTAssertNil(VoiceMindEnvironment.readSettings(folder))
    }

    /// The user's own Pi folder, where the call's links point: the session
    /// Pi's, else Wortel's, else `~/.pi/agent`, a `~` read as Pi reads it.
    func testUserPiAgentDir() {
        let home = URL(fileURLWithPath: "/h")
        XCTAssertEqual(VoiceMindEnvironment.userPiAgentDir(own: [:], agent: nil, home: home).path, "/h/.pi/agent")
        XCTAssertEqual(VoiceMindEnvironment.userPiAgentDir(own: ["PI_CODING_AGENT_DIR": "/w"], agent: nil, home: home).path, "/w")
        XCTAssertEqual(VoiceMindEnvironment.userPiAgentDir(own: ["PI_CODING_AGENT_DIR": "/w"],
                                                           agent: ["PI_CODING_AGENT_DIR": "~/.pi-work"], home: home).path,
                       "/h/.pi-work")
        XCTAssertEqual(VoiceMindEnvironment.userPiAgentDir(own: ["PI_CODING_AGENT_DIR": ""], agent: nil, home: home).path, "/h/.pi/agent")
    }

    /// Codex's: the call's own `CODEX_HOME` over any other, the variables
    /// the user's providers read their keys from, and no token on it but
    /// the tool server's.
    func testCodexEnvironment() {
        let agent = [
            "OPENAI_API_KEY": "sk", "CODEX_HOME": "/h/.codex-work", "MY_PROVIDER_KEY": "k",
            "GITHUB_TOKEN": "gh", "CODEX_THREAD_ID": "t", "AZURE_OPENAI_API_KEY": "az",
        ]
        let env = VoiceMindEnvironment.codex(own: ["PATH": "/usr/bin", "CODEX_THREAD_ID": "x"], agent: agent,
                                             variables: ["MY_PROVIDER_KEY"], home: "/tmp/call/codex-home",
                                             folder: "/b", token: "tok")
        XCTAssertEqual(env["CODEX_HOME"], "/tmp/call/codex-home")
        XCTAssertEqual(env["OPENAI_API_KEY"], "sk")
        XCTAssertEqual(env["AZURE_OPENAI_API_KEY"], "az")
        XCTAssertEqual(env["MY_PROVIDER_KEY"], "k")
        XCTAssertEqual(env["WORTEL_VOICE_MCP_TOKEN"], "tok")
        XCTAssertNil(env["GITHUB_TOKEN"])
        XCTAssertNil(env["CODEX_THREAD_ID"])
        XCTAssertEqual(env["PATH"], "/b:/usr/bin")
        XCTAssertNil(VoiceMindEnvironment.codex(own: [:], agent: nil, variables: ["MY_PROVIDER_KEY"], home: "/c",
                                                folder: "/b", token: "t")["MY_PROVIDER_KEY"])
    }

    /// Where the user's own Codex login is: the session's Codex's home,
    /// then Wortel's, then `~/.codex`.
    func testUserCodexHome() {
        let home = URL(fileURLWithPath: "/Users/someone")
        XCTAssertEqual(VoiceMindEnvironment.userCodexHome(own: [:], agent: nil, home: home).path, "/Users/someone/.codex")
        XCTAssertEqual(VoiceMindEnvironment.userCodexHome(own: ["CODEX_HOME": "/w"], agent: nil, home: home).path, "/w")
        XCTAssertEqual(VoiceMindEnvironment.userCodexHome(own: ["CODEX_HOME": "/w"], agent: ["CODEX_HOME": "/a"], home: home).path, "/a")
    }
}
