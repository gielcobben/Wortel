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

    /// A call that thinks with the session's own Claude Code is on that
    /// one's folder, and so its login: a work account's was dropped, and
    /// the call went to the one in ~/.claude (review of 2026-12-30).
    func testTheSessionsClaudeFolderIsTheCalls() {
        let work = ["CLAUDE_CONFIG_DIR": "/Users/someone/.claude-work", "ANTHROPIC_API_KEY": "key"]
        let own = VoiceMindEnvironment.withClaudeFolder(own: ["HOME": "/h"], agent: work)
        // The folder, and still no bare key (`agentRouting`).
        XCTAssertEqual(own, ["HOME": "/h", "CLAUDE_CONFIG_DIR": "/Users/someone/.claude-work"])
        XCTAssertEqual(VoiceMindEnvironment.make(own: own, agent: VoiceMindEnvironment.agentRouting(work), settings: [:]), own)
        XCTAssertEqual(VoiceMindEnvironment.settingsFiles(environment: own, home: URL(fileURLWithPath: "/h")).first?.path,
                       "/Users/someone/.claude-work/settings.json")
        // The session's has none: nor has the call, whatever Wortel's says.
        let wortels = ["CLAUDE_CONFIG_DIR": "/elsewhere"]
        XCTAssertEqual(VoiceMindEnvironment.withClaudeFolder(own: wortels, agent: ["PATH": "/bin"]), [:])
        // Not read: Wortel's stays.
        XCTAssertEqual(VoiceMindEnvironment.withClaudeFolder(own: wortels, agent: nil), wortels)
    }

    /// A mind kept from a call on one account doesn't answer for another.
    func testAKeptMindIsOnTheSameClaudeFolder() {
        let work = ["CLAUDE_CONFIG_DIR": "/w"]
        XCTAssertTrue(VoiceMindEnvironment.sameClaudeFolder("/w", agent: work))
        XCTAssertFalse(VoiceMindEnvironment.sameClaudeFolder(nil, agent: work))
        XCTAssertFalse(VoiceMindEnvironment.sameClaudeFolder("/w", agent: [:]))
        XCTAssertTrue(VoiceMindEnvironment.sameClaudeFolder(nil, agent: ["CLAUDE_CONFIG_DIR": ""]))
        XCTAssertTrue(VoiceMindEnvironment.sameClaudeFolder("/w", agent: nil))
    }

    /// The folders of this run are known until removed, so a quit can take
    /// them along.
    @MainActor func testAQuitTakesTheCallsFoldersAlong() throws {
        let folder = VoiceCallFolders.new("wortel-voice-models-")
        XCTAssertTrue(VoiceCallFolders.isOurs(folder.lastPathComponent))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssertTrue(VoiceCallFolders.open.contains(folder))
        VoiceCallFolders.removeAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
        XCTAssertTrue(VoiceCallFolders.open.isEmpty)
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

    // MARK: OpenCode (2026-12-14)

    /// OpenCode's: a home of the call's own, the user's database where it
    /// is, the call's config, nothing of a project's, the routing of the
    /// OpenCode in the session and nothing else of it, and no session of
    /// its own carried over.
    func testOpenCodeEnvironment() {
        let own = ["PATH": "/usr/bin", "HOME": "/h", "OPENCODE_SESSION_ID": "ses_x", "OPENCODE_SERVER_PASSWORD": "theirs",
                   "XDG_CONFIG_HOME": "/h/.cfg", "OPENCODE_CONFIG": "/h/mine.json", "OPENCODE_API_KEY": "own-key"]
        let agent = ["ANTHROPIC_API_KEY": "oc-key", "OPENCODE_DB": "/h/other.db", "GITHUB_TOKEN": "gh",
                     "OPENCODE_SESSION_ID": "ses_y", "HTTPS_PROXY": "http://proxy:1"]
        let env = VoiceMindEnvironment.openCode(own: own, agent: agent, home: "/tmp/call/opencode", database: "/h/.local/share/opencode/opencode.db",
                                                config: "/tmp/call/opencode/opencode.json", password: "pw", folder: "/b", token: "tok")
        XCTAssertEqual(env["XDG_CONFIG_HOME"], "/tmp/call/opencode/config")
        XCTAssertEqual(env["XDG_DATA_HOME"], "/tmp/call/opencode/data")
        XCTAssertEqual(env["XDG_STATE_HOME"], "/tmp/call/opencode/state")
        XCTAssertEqual(env["XDG_CACHE_HOME"], "/tmp/call/opencode/cache")
        // OpenCode's own idea of home (`~/.agents`, `~/.claude`) is the
        // call's; the process's `HOME` stays the user's.
        XCTAssertEqual(env["OPENCODE_TEST_HOME"], "/tmp/call/opencode")
        XCTAssertEqual(env["HOME"], "/h")
        XCTAssertEqual(env["OPENCODE_DB"], "/h/.local/share/opencode/opencode.db")
        XCTAssertEqual(env["OPENCODE_CONFIG"], "/tmp/call/opencode/opencode.json")
        XCTAssertEqual(env["OPENCODE_DISABLE_PROJECT_CONFIG"], "1")
        XCTAssertEqual(env["OPENCODE_DISABLE_CLAUDE_CODE"], "1")
        XCTAssertEqual(env["OPENCODE_SERVER_PASSWORD"], "pw")
        XCTAssertEqual(env["WORTEL_VOICE_MCP_TOKEN"], "tok")
        XCTAssertEqual(env["ANTHROPIC_API_KEY"], "oc-key")
        XCTAssertEqual(env["OPENCODE_API_KEY"], "own-key")
        XCTAssertEqual(env["HTTPS_PROXY"], "http://proxy:1")
        XCTAssertNil(env["GITHUB_TOKEN"])
        XCTAssertNil(env["OPENCODE_SESSION_ID"])
        XCTAssertEqual(env["PATH"], "/b:/usr/bin")
        // Another agent's environment never reaches it.
        let alone = VoiceMindEnvironment.openCode(own: ["PATH": "/usr/bin"], agent: nil, home: "/c", database: "/d", config: nil,
                                                  password: "pw", folder: "/b", token: "t")
        XCTAssertNil(alone["ANTHROPIC_API_KEY"])
        XCTAssertNil(alone["OPENCODE_CONFIG"])
    }

    // MARK: Gemini CLI (2026-12-14)

    /// Gemini CLI's: Wortel's environment without a session's markers, the
    /// routing of the user's shell (their key, Vertex AI and cloud settings,
    /// proxies), a home and system prompt of the call's, no second process,
    /// and never its sandbox or what ties it to an editor.
    func testGeminiEnvironment() {
        let own = ["PATH": "/usr/bin", "HOME": "/h", "GEMINI_CLI_HOME": "/h/mine", "GEMINI_SANDBOX": "docker",
                   "GEMINI_CLI_IDE_SERVER_PORT": "1234", "GEMINI_SYSTEM_MD": "/h/theirs.md", "OPENCODE_SESSION_ID": "ses_x"]
        let shell = ["PATH": "/shell/bin", "GEMINI_API_KEY": "key", "GOOGLE_CLOUD_PROJECT": "proj", "GOOGLE_GENAI_USE_VERTEXAI": "true",
                     "HTTPS_PROXY": "http://proxy:1", "GEMINI_MODEL": "gemini-3.8-flash", "GEMINI_SANDBOX": "docker",
                     "GITHUB_TOKEN": "gh", "ANTHROPIC_API_KEY": "claude-key", "GEMINI_CLI_HOME": "/h/other",
                     "GEMINI_SYSTEM_MD": "/h/other.md"]
        let env = VoiceMindEnvironment.gemini(own: own, shell: shell, home: "/tmp/call/gemini-home", system: "/tmp/call/system.md", folder: "/b")
        XCTAssertEqual(env["GEMINI_API_KEY"], "key")
        XCTAssertEqual(env["GOOGLE_CLOUD_PROJECT"], "proj")
        XCTAssertEqual(env["GOOGLE_GENAI_USE_VERTEXAI"], "true")
        XCTAssertEqual(env["HTTPS_PROXY"], "http://proxy:1")
        XCTAssertEqual(env["GEMINI_MODEL"], "gemini-3.8-flash")
        XCTAssertEqual(env["GEMINI_CLI_HOME"], "/tmp/call/gemini-home")
        XCTAssertEqual(env["GEMINI_SYSTEM_MD"], "/tmp/call/system.md")
        XCTAssertEqual(env["GEMINI_CLI_NO_RELAUNCH"], "1")
        XCTAssertEqual(env["PATH"], "/b:/usr/bin")
        XCTAssertNil(env["GEMINI_SANDBOX"])
        XCTAssertNil(env["GEMINI_CLI_IDE_SERVER_PORT"])
        XCTAssertNil(env["GITHUB_TOKEN"])
        XCTAssertNil(env["OPENCODE_SESSION_ID"])
        XCTAssertNil(env["ANTHROPIC_API_KEY"])
        XCTAssertEqual(env["HOME"], "/h")
        // The tool server's token is not in the environment: it goes on stdin.
        XCTAssertFalse(env.values.contains("tok"))
        XCTAssertTrue(VoiceMindEnvironment.isGeminiRouting("GOOGLE_API_KEY"))
        XCTAssertTrue(VoiceMindEnvironment.isGeminiRouting("GOOGLE_APPLICATION_CREDENTIALS"))
        XCTAssertFalse(VoiceMindEnvironment.isGeminiRouting("GEMINI_SANDBOX"))
        XCTAssertFalse(VoiceMindEnvironment.isGeminiRouting("GEMINI_SYSTEM_MD"))
    }

    /// A key in `~/.gemini/.env` is a login: its names are seen, never its
    /// values, and the shell's own wins.
    func testGeminiEnvFileShowsWhatIsSetNotWhatItIs() {
        let text = """
        # a comment
        export GEMINI_API_KEY="abc123 # not a comment"
        GOOGLE_GENAI_USE_VERTEXAI=true
        GOOGLE_CLOUD_PROJECT = 'p'
        GEMINI_SANDBOX=docker
        HTTPS_PROXY=http://proxy:3128 # corporate
        EMPTY=
        GOOGLE_CLOUD_LOCATION=
        """
        let seen = VoiceMindEnvironment.geminiEnvFile(text, over: ["GOOGLE_CLOUD_PROJECT": "mine"])
        XCTAssertEqual(seen["GEMINI_API_KEY"], "set")
        XCTAssertEqual(seen["GOOGLE_GENAI_USE_VERTEXAI"], "true")
        XCTAssertEqual(seen["GOOGLE_CLOUD_PROJECT"], "mine")
        XCTAssertEqual(seen["HTTPS_PROXY"], "set")
        XCTAssertNil(seen["GEMINI_SANDBOX"])
        XCTAssertNil(seen["EMPTY"])
        XCTAssertNil(seen["GOOGLE_CLOUD_LOCATION"])
        XCTAssertFalse(seen.values.contains { $0.contains("abc123") })
        XCTAssertEqual(VoiceMindLaunch.geminiAuthType(settings: nil, environment: seen), "vertex-ai")
        let key = VoiceMindEnvironment.geminiEnvFile("GEMINI_API_KEY=x", over: [:])
        XCTAssertEqual(VoiceMindLaunch.geminiAuthType(settings: nil, environment: key), "gemini-api-key")
        XCTAssertTrue(VoiceMindLaunch.geminiSignedIn(authType: "gemini-api-key", environment: key, hasCredentials: false))
    }

    /// A call's folders a crash left are swept after a day, by their own
    /// names alone, never a link, a file or what a call may still be using.
    func testStaleCallFoldersAreSwept() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("sweep-test-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let id = UUID().uuidString
        let names = ["wortel-voice-\(id)", "wortel-voice-home-\(id)", "wortel-voice-models-\(id)",
                     "wortel-voice-opencode-x", "wortel-voice-harness-\(id)", "wortel-voice-\(id)-x", "other-\(id)"]
        for name in names { try fm.createDirectory(at: root.appendingPathComponent(name), withIntermediateDirectories: false) }
        let keep = "wortel-voice-\(UUID().uuidString)"
        try fm.createDirectory(at: root.appendingPathComponent(keep), withIntermediateDirectories: false)
        let file = "wortel-voice-\(UUID().uuidString)"
        fm.createFile(atPath: root.appendingPathComponent(file).path, contents: Data())
        let target = root.appendingPathComponent("target")
        try fm.createDirectory(at: target, withIntermediateDirectories: false)
        let link = "wortel-voice-\(UUID().uuidString)"
        try fm.createSymbolicLink(at: root.appendingPathComponent(link), withDestinationURL: target)

        // Nothing is a day old yet.
        XCTAssertEqual(VoiceCallFolders.sweep(in: root), 0)
        let later = Date().addingTimeInterval(VoiceCallFolders.staleAfter + 60)
        XCTAssertEqual(VoiceCallFolders.sweep(in: root, now: later, keeping: root.appendingPathComponent(keep)), 3)
        let left = Set(try fm.contentsOfDirectory(atPath: root.path))
        XCTAssertEqual(left, Set(["wortel-voice-opencode-x", "wortel-voice-harness-\(id)", "wortel-voice-\(id)-x",
                                  "other-\(id)", keep, file, link, "target"]))
    }

    /// Where the user's own `.gemini` is: the home their shell (or the app)
    /// names for it, else the home folder.
    func testUserGeminiFolder() {
        let home = URL(fileURLWithPath: "/h")
        XCTAssertEqual(VoiceMindEnvironment.userGeminiFolder(shell: nil, own: [:], home: home).path, "/h/.gemini")
        XCTAssertEqual(VoiceMindEnvironment.userGeminiFolder(shell: ["GEMINI_CLI_HOME": "/w"], own: [:], home: home).path, "/w/.gemini")
        XCTAssertEqual(VoiceMindEnvironment.userGeminiFolder(shell: [:], own: ["GEMINI_CLI_HOME": "/o"], home: home).path, "/o/.gemini")
        XCTAssertEqual(VoiceMindEnvironment.userGeminiFolder(shell: ["GEMINI_CLI_HOME": ""], own: [:], home: home).path, "/h/.gemini")
    }

    /// Where the user's login is, as OpenCode 2.4.3 finds its database.
    func testUserOpenCodeDatabase() {
        let home = URL(fileURLWithPath: "/h")
        XCTAssertEqual(VoiceMindEnvironment.userOpenCodeDatabase(own: [:], agent: nil, home: home)?.path,
                       "/h/.local/share/opencode/opencode.db")
        XCTAssertEqual(VoiceMindEnvironment.userOpenCodeDatabase(own: ["XDG_DATA_HOME": "/d"], agent: nil, home: home)?.path,
                       "/d/opencode/opencode.db")
        XCTAssertEqual(VoiceMindEnvironment.userOpenCodeDatabase(own: ["XDG_DATA_HOME": "/d"], agent: ["OPENCODE_DB": "/x.db"],
                                                                 home: home)?.path, "/x.db")
        XCTAssertEqual(VoiceMindEnvironment.userOpenCodeDatabase(own: [:], agent: ["OPENCODE_DB": "beta.db"], home: home)?.path,
                       "/h/.local/share/opencode/beta.db")
        XCTAssertNil(VoiceMindEnvironment.userOpenCodeDatabase(own: ["OPENCODE_DB": ":memory:"], agent: nil, home: home))
        XCTAssertEqual(VoiceMindEnvironment.userOpenCodeConfigs(own: [:], home: home).map(\.path),
                       ["/h/.config/opencode/config.json", "/h/.config/opencode/opencode.json", "/h/.config/opencode/opencode.jsonc"])
        // Wortel's own XDG_CONFIG_HOME is the user's. A session's is never
        // asked (the function takes none): its `OPENCODE_CONFIG` or
        // `XDG_CONFIG_HOME` can be a project's `.envrc`, and a provider
        // there can name a package OpenCode runs (review of 8a348ba9).
        XCTAssertEqual(VoiceMindEnvironment.userOpenCodeConfigs(own: ["XDG_CONFIG_HOME": "/c"], home: home).first?.path,
                       "/c/opencode/config.json")
    }

    /// A shell that is slower than the limit is given up on at the limit,
    /// whatever `runTool` does; one that answers in time is read whole. A
    /// program left in the background doesn't hold the read (measured
    /// here, 2026-12-14: `(sleep 20 &); echo started` answered at once).
    func testLoginShellAnswerHasALimitThatHolds() async {
        let start = Date()
        let late = await LoginShell.ask(["/bin/sh", "-c", "sleep 3; echo late"], limit: .seconds(1))
        XCTAssertNil(late)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2.5)
        let background = await LoginShell.ask(["/bin/sh", "-c", "(sleep 20 &); echo started"], limit: .seconds(10))
        XCTAssertEqual(background?.trimmingCharacters(in: .whitespacesAndNewlines), "started")
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
        let plain = await LoginShell.ask(["/bin/sh", "-c", "echo hello"], limit: .seconds(10))
        XCTAssertEqual(plain?.trimmingCharacters(in: .whitespacesAndNewlines), "hello")
    }

    /// A call's Pi has the login shell's environment, as `pi` typed in a
    /// new terminal does, not the session Pi's: a wrapper made that one
    /// for the Pi behind it, and on the work laptop it lacked a folder the
    /// wrapper needs (2026-12-15). The session Pi's only when the shell
    /// didn't answer, then Wortel's.
    func testACallsPiHasTheLoginShellsEnvironment() {
        let shell = ["PATH": "/usr/bin:/tools/the/zshrc/adds"]
        let session = ["PATH": "/only/the/wrapper/made/this", "ONLY_THE_SESSION_PI_HAS_THIS": "1"]
        let own = ["PATH": "/usr/bin"]
        XCTAssertEqual(VoiceMindEnvironment.piShell(shell, agent: session, own: own), shell)
        XCTAssertEqual(VoiceMindEnvironment.piShell(nil, agent: session, own: own), session)
        XCTAssertEqual(VoiceMindEnvironment.piShell(nil, agent: nil, own: own), own)
    }

    /// `--version` runs where the command would: a wrapper `pi` gets the
    /// login shell's PATH and exports (from a bare PATH it printed no
    /// version, and Pi was left out, 2026-12-15), offline; another engine
    /// gets Wortel's. Both have the command's folder first and no session
    /// markers.
    func testVersionCheckEnvironment() {
        let shell = ["PATH": "/usr/bin:/tools/the/zshrc/adds", "A_KEY_THE_ZSHRC_EXPORTS": "1", "WORTEL_SESSION_ID": "s"]
        let own = ["PATH": "/usr/bin:/bin", "WORTEL_SESSION_ID": "s"]
        let pi = VoiceMindEnvironment.version(shell: shell, own: own, folder: "/opt/pi/bin", engine: .pi)
        XCTAssertEqual(pi["PATH"], "/opt/pi/bin:/usr/bin:/tools/the/zshrc/adds")
        XCTAssertEqual(pi["A_KEY_THE_ZSHRC_EXPORTS"], "1")
        XCTAssertEqual(pi["PI_OFFLINE"], "1")
        XCTAssertEqual(pi["PI_SKIP_VERSION_CHECK"], "1")
        XCTAssertNil(pi["WORTEL_SESSION_ID"])
        let piWithoutShell = VoiceMindEnvironment.version(shell: nil, own: own, folder: "/opt/pi/bin", engine: .pi)
        XCTAssertEqual(piWithoutShell["PATH"], "/opt/pi/bin:/usr/bin:/bin")
        XCTAssertNil(piWithoutShell["A_KEY_THE_ZSHRC_EXPORTS"])
        let codex = VoiceMindEnvironment.version(shell: nil, own: own, folder: "/opt/codex/bin", engine: .codex)
        XCTAssertEqual(codex["PATH"], "/opt/codex/bin:/usr/bin:/bin")
        XCTAssertNil(codex["PI_OFFLINE"])
        XCTAssertNil(codex["WORTEL_SESSION_ID"])
    }
}
