import XCTest

/// Which agent a call's mind runs on, the Model menu, and the command line
/// and settings each engine starts with. A miss is a call that can't start
/// on a Mac that could take it, a model the user chose that a call doesn't
/// use, or a mind that reads the user's project, skills or tools.
final class VoiceMindEngineTests: XCTestCase {

    // MARK: Which engine

    func testSessionAgentThinksWhenItCan() {
        let all: (VoiceMindEngine) -> Bool = { _ in true }
        XCTAssertEqual(VoiceMindEngine.choose(agent: "pi", canRun: all), .pi)
        XCTAssertEqual(VoiceMindEngine.choose(agent: "codex", canRun: all), .codex)
        XCTAssertEqual(VoiceMindEngine.choose(agent: "claude", canRun: all), .claude)
    }

    /// Another agent, none, or the session's own not here: Claude Code,
    /// then Pi, then Codex.
    func testFallbackOrder() {
        XCTAssertEqual(VoiceMindEngine.choose(agent: "opencode", canRun: { _ in true }), .claude)
        XCTAssertEqual(VoiceMindEngine.choose(agent: nil, canRun: { _ in true }), .claude)
        XCTAssertEqual(VoiceMindEngine.choose(agent: "crush", canRun: { $0 != .claude }), .pi)
        XCTAssertEqual(VoiceMindEngine.choose(agent: "pi", canRun: { $0 == .codex }), .codex)
        XCTAssertEqual(VoiceMindEngine.choose(agent: "codex", canRun: { $0 != .codex }), .claude)
    }

    func testNoneMeansNoCall() {
        XCTAssertNil(VoiceMindEngine.choose(agent: "claude", canRun: { _ in false }))
        XCTAssertFalse(VoiceMindEngine.noneMessage.contains("\u{2014}"))
        XCTAssertFalse(VoiceMindEngine.noneMessage.contains("\u{2013}"))
    }

    func testVersions() {
        XCTAssertEqual(VoiceMindEngine.version(in: "1.10.0\n"), [1, 10, 0])
        XCTAssertEqual(VoiceMindEngine.version(in: "codex-cli 0.174.0"), [0, 174, 0])
        XCTAssertEqual(VoiceMindEngine.version(in: "2.1.346 (Claude Code)"), [2, 1, 346])
        XCTAssertNil(VoiceMindEngine.version(in: "command not found"))
        XCTAssertTrue(VoiceMindEngine.isNewEnough([1, 10, 0], minimum: [1, 10, 0]))
        XCTAssertTrue(VoiceMindEngine.isNewEnough([1, 11], minimum: [1, 10, 0]))
        // Pi 1.9 has no built-in MCP, so no way to Wortel's tools.
        XCTAssertFalse(VoiceMindEngine.isNewEnough([1, 9, 9], minimum: [1, 10, 0]))
        XCTAssertFalse(VoiceMindEngine.isNewEnough([0, 82, 1], minimum: [1, 10, 0]))
        XCTAssertFalse(VoiceMindEngine.isNewEnough([0, 173, 9], minimum: [0, 174, 0]))
    }

    // MARK: Models

    /// One group per engine that runs here, in the fallback order: its
    /// name, its default (checked when nothing is set), then its models.
    func testMenuGroupsByAgent() {
        let menu = VoiceMindModels.menu(engines: [.codex, .claude],
                                        lists: [.codex: [VoiceMindModel(id: "gpt-6", name: "GPT-6")]],
                                        stored: [:])
        XCTAssertEqual(menu.map { $0.first?.title }, ["Claude Code", "Codex"])
        XCTAssertEqual(menu[0].map(\.title), ["Claude Code", "Claude Code\u{2019}s default", "Haiku", "Sonnet", "Opus"])
        XCTAssertEqual(menu[0][1].isOn, true)
        XCTAssertNil(menu[0][1].id)
        XCTAssertEqual(menu[0][3].id, "sonnet")
        XCTAssertEqual(menu[1].map(\.title), ["Codex", "Codex\u{2019}s default", "GPT-6"])
        XCTAssertTrue(menu.allSatisfy { $0.first?.kind == .header })
        XCTAssertTrue(menu.flatMap { $0 }.allSatisfy { $0.engine != nil })
    }

    /// A set model is checked, and the default isn't; one kept from before
    /// the aliases, or one a list no longer has, is still there.
    func testMenuShowsStoredValues() {
        let menu = VoiceMindModels.menu(engines: [.claude, .pi], lists: [.pi: []],
                                        stored: [.claude: "claude-opus-5-5", .pi: "anthropic/claude-haiku-5-5"])
        XCTAssertEqual(menu[0].last?.title, "Opus 5.5")
        XCTAssertEqual(menu[0].last?.isOn, true)
        XCTAssertEqual(menu[0][1].isOn, false)
        // Pi's list unreadable: its default, and the model set.
        XCTAssertEqual(menu[1].map(\.title), ["Pi", "Pi\u{2019}s default", "anthropic/claude-haiku-5-5"])
        XCTAssertEqual(menu[1].last?.isOn, true)
    }

    func testMenuWithUnreadableListOffersOnlyTheDefault() {
        let menu = VoiceMindModels.menu(engines: [.pi, .codex], lists: [:], stored: [:])
        XCTAssertEqual(menu.map { $0.map(\.title) }, [["Pi", "Pi\u{2019}s default"], ["Codex", "Codex\u{2019}s default"]])
    }

    func testSummary() {
        XCTAssertEqual(VoiceMindModels.summary(engines: [.claude, .pi], stored: [:]), "Each agent\u{2019}s default")
        XCTAssertEqual(VoiceMindModels.summary(engines: [.claude, .pi], stored: [.claude: "opus"]), "Opus in Claude Code")
        XCTAssertEqual(VoiceMindModels.summary(engines: [.claude, .pi], stored: [.claude: "opus", .pi: "a/b"]), "Set per agent")
        // A model set for an agent that isn't here doesn't count.
        XCTAssertEqual(VoiceMindModels.summary(engines: [.pi], stored: [.claude: "opus"]), "Each agent\u{2019}s default")
        XCTAssertEqual(VoiceMindModels.describe(engine: .pi, model: nil), "Pi\u{2019}s default model")
        XCTAssertEqual(VoiceMindModels.describe(engine: .claude, model: "sonnet"), "Sonnet, through Claude Code")
    }

    func testNames() {
        XCTAssertEqual(VoiceMindModels.name(of: "haiku", engine: .claude), "Haiku")
        XCTAssertEqual(VoiceMindModels.name(of: "claude-sonnet-5-5", engine: .claude), "Sonnet 5.5")
        XCTAssertEqual(VoiceMindModels.name(of: "claude-opus-4-5-20251101", engine: .claude), "Opus 4.5")
        XCTAssertEqual(VoiceMindModels.name(of: "claude-sonnet-5-5", engine: .pi), "claude-sonnet-5-5")
        XCTAssertEqual(VoiceMindModels.name(of: "something-else", engine: .claude), "something-else")
    }

    /// `pi --offline --list-models`, as Pi 1.10.0 printed it (2026-12-14).
    func testPiModelList() {
        let output = """
            provider   model                      context  max-out  thinking  images
            anthropic  claude-haiku-5-5           1M       128K     yes       yes
            anthropic  claude-sonnet-5-5          1M       128K     yes       yes
            openai     gpt-6                      400K     128K     yes       yes

            """
        XCTAssertEqual(VoiceMindModels.pi(fromList: output).map(\.id),
                       ["anthropic/claude-haiku-5-5", "anthropic/claude-sonnet-5-5", "openai/gpt-6"])
        XCTAssertEqual(VoiceMindModels.pi(fromList: "No models available. Run pi auth login.\n").count, 0)
        XCTAssertEqual(VoiceMindModels.pi(fromList: "").count, 0)
    }

    func testCodexModelList() {
        let result: [String: Any] = ["data": [
            ["id": "gpt-6-luna", "model": "gpt-6-luna", "displayName": "GPT-6-Luna", "isDefault": true, "hidden": false],
            ["id": "secret", "model": "secret", "displayName": "Hidden", "hidden": true],
            ["id": "gpt-5.6-luna", "model": "gpt-5.6-luna", "displayName": "", "hidden": false],
        ]]
        XCTAssertEqual(VoiceMindModels.codex(fromList: result),
                       [VoiceMindModel(id: "gpt-6-luna", name: "GPT-6-Luna"), VoiceMindModel(id: "gpt-5.6-luna", name: "gpt-5.6-luna")])
        XCTAssertEqual(VoiceMindModels.codex(fromList: [:]), [])
    }

    // MARK: Command lines

    func testClaudeArguments() {
        let tools = ["ask_agent", "check_agent"]
        let plain = VoiceMindLaunch.claude(system: "S", mcpConfig: "{}", tools: tools, model: nil)
        // The agent's own default: no model passed (until 2026-12-14, Sonnet was).
        XCTAssertFalse(plain.contains("--model"))
        XCTAssertEqual(value(after: "--tools", in: plain), "")
        XCTAssertEqual(value(after: "--setting-sources", in: plain), "")
        XCTAssertTrue(plain.contains("--strict-mcp-config"))
        XCTAssertTrue(plain.contains("--no-session-persistence"))
        XCTAssertEqual(value(after: "--allowedTools", in: plain), "mcp__wortel__ask_agent,mcp__wortel__check_agent")
        XCTAssertEqual(value(after: "--system-prompt", in: plain), "S")
        let chosen = VoiceMindLaunch.claude(system: "S", mcpConfig: "{}", tools: tools, model: "opus")
        XCTAssertEqual(value(after: "--model", in: chosen), "opus")
    }

    func testPiArguments() {
        let plain = VoiceMindLaunch.pi(system: "S", extensionPath: "/tmp/x/wortel-voice.ts", model: nil)
        XCTAssertEqual(value(after: "--mode", in: plain), "rpc")
        // Print mode waits for ever on an inherited stdin pipe.
        XCTAssertFalse(plain.contains("-p"))
        XCTAssertFalse(plain.contains("--print"))
        for flag in ["--no-session", "--offline", "--no-extensions", "--no-skills", "--no-context-files",
                     "--no-prompt-templates", "--no-themes", "--no-approve"] {
            XCTAssertTrue(plain.contains(flag), flag)
        }
        // Only Wortel's tools: Pi's own coding tools and the user's MCP servers' are off.
        XCTAssertEqual(value(after: "--tools", in: plain), "mcp__wortel__*")
        XCTAssertEqual(plain.indices.filter { plain[$0] == "-e" }.map { plain[$0 + 1] },
                       ["builtin:mcp", "/tmp/x/wortel-voice.ts"])
        XCTAssertFalse(plain.contains("--model"))
        XCTAssertEqual(value(after: "--system-prompt", in: plain), "S")
        XCTAssertEqual(value(after: "--model", in: VoiceMindLaunch.pi(system: "S", extensionPath: "e", model: "openai/gpt-6")),
                       "openai/gpt-6")
    }

    /// The extension reads the URL and token from the environment, and
    /// declares the tools directly: behind codemode the model can't see them.
    func testPiExtension() {
        let source = VoiceMindLaunch.piExtension
        XCTAssertTrue(source.contains("registerMcpServer(\"wortel\""))
        XCTAssertTrue(source.contains("process.env.WORTEL_VOICE_MCP_URL"))
        XCTAssertTrue(source.contains("process.env.WORTEL_VOICE_MCP_TOKEN"))
        XCTAssertTrue(source.contains("exposure: \"direct\""))
    }

    func testCodexArguments() {
        let arguments = VoiceMindLaunch.codex(url: "http://127.0.0.1:5/mcp", tools: ["ask_agent", "end_call"])
        XCTAssertEqual(arguments.first, "app-server")
        let settings = arguments.indices.filter { arguments[$0] == "-c" }.map { arguments[$0 + 1] }
        XCTAssertTrue(settings.contains("mcp_servers.wortel.url=\"http://127.0.0.1:5/mcp\""))
        XCTAssertTrue(settings.contains("mcp_servers.wortel.bearer_token_env_var=\"WORTEL_VOICE_MCP_TOKEN\""))
        // Without it every call of one of Wortel's tools fails.
        XCTAssertTrue(settings.contains("mcp_servers.wortel.default_tools_approval_mode=\"approve\""))
        XCTAssertTrue(settings.contains("mcp_servers.wortel.enabled_tools=[\"ask_agent\",\"end_call\"]"))
        XCTAssertTrue(settings.contains("features.shell_tool=false"))
        XCTAssertTrue(settings.contains("features.unified_exec=false"))
        XCTAssertTrue(settings.contains("web_search=\"disabled\""))
        XCTAssertTrue(settings.contains("skills.include_instructions=false"))
        // Off, Wortel's tools vanished (2026-12-14).
        XCTAssertFalse(settings.contains { $0.hasPrefix("features.code_mode_host") })
        // The token goes by its variable's name, never on the command line.
        XCTAssertFalse(arguments.joined().contains("Bearer"))
    }

    func testCodexThreadAndTurn() {
        let thread = VoiceMindLaunch.codexThread(system: "S", folder: "/tmp/w", model: nil)
        XCTAssertEqual(thread["ephemeral"] as? Bool, true)
        XCTAssertEqual(thread["sandbox"] as? String, "read-only")
        XCTAssertEqual(thread["approvalPolicy"] as? String, "never")
        XCTAssertEqual(thread["developerInstructions"] as? String, "S")
        XCTAssertEqual(thread["cwd"] as? String, "/tmp/w")
        XCTAssertNil(thread["model"])
        XCTAssertEqual(VoiceMindLaunch.codexThread(system: "S", folder: "/tmp/w", model: "gpt-6")["model"] as? String, "gpt-6")
        let turn = VoiceMindLaunch.codexTurn(thread: "t", text: "hi")
        XCTAssertEqual(turn["threadId"] as? String, "t")
        XCTAssertEqual((turn["input"] as? [[String: Any]])?.first?["text"] as? String, "hi")
    }

    /// Only how Codex reaches its model comes from the user's config: no
    /// MCP server, plugin, hook, project or profile of theirs.
    func testCodexRoutingTakesOnlyRouting() {
        let config = """
            model = "gpt-6" # the one I like
            model_provider = "azure"
            approval_policy = "on-request"
            notify = ["say", "done"]
            openai_base_url = "https://proxy.example/v1"

            [model_providers.azure]
            name = "Azure"
            base_url = "https://work.openai.azure.com/openai"
            env_key = "AZURE_OPENAI_API_KEY"
            query_params = { api-version = "2025-04-01-preview" }

            [model_providers.azure.http_headers]
            X-Team = "voice"

            [mcp_servers.node_repl]
            command = "node"

            [plugins."pdf@openai"]
            enabled = true

            [projects."/Users/someone/work"]
            trust_level = "trusted"

            [hooks.state]
            model = "not this one"
            """
        let routing = VoiceMindLaunch.codexRouting(userConfig: config)
        XCTAssertEqual(routing.variables, ["AZURE_OPENAI_API_KEY"])
        XCTAssertEqual(routing.config, """
            model = "gpt-6"
            model_provider = "azure"
            openai_base_url = "https://proxy.example/v1"

            [model_providers.azure]
            name = "Azure"
            base_url = "https://work.openai.azure.com/openai"
            env_key = "AZURE_OPENAI_API_KEY"
            query_params = { api-version = "2025-04-01-preview" }

            [model_providers.azure.http_headers]
            X-Team = "voice"

            """)
        XCTAssertEqual(VoiceMindLaunch.codexRouting(userConfig: "").config, "")
        // A value that isn't one simple line is left out, not half copied.
        XCTAssertEqual(VoiceMindLaunch.codexRouting(userConfig: "model = \"\"\"\ngpt\n\"\"\"\n").config, "")
    }

    private func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }
}
