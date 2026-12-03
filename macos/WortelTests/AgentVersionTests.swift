import XCTest

/// Which version of an agent is running, from where it runs from. A wrong
/// answer tells someone with the latest version to update, or someone with an
/// old one nothing.
final class AgentVersionTests: XCTestCase {

    private func version(_ agent: String, _ executable: String, _ arguments: [String] = [],
                         links: [String: String] = [:], files: [String: String] = [:]) -> String? {
        AgentVersion.version(agent: agent, executable: executable, arguments: arguments,
                             resolve: { links[$0] ?? $0 },
                             read: { files[$0].map { Data($0.utf8) } })
    }

    // MARK: - Where it runs from

    func testClaudeCodesOwnInstallerNamesTheFileForItsVersion() {
        XCTAssertEqual(version("claude", "/Users/me/.local/share/claude/versions/2.1.335"), "2.1.335")
    }

    func testHomebrewNamesTheFolder() {
        XCTAssertEqual(version("crush", "/opt/homebrew/Cellar/crush/0.101.0/bin/crush"), "0.101.0")
        XCTAssertEqual(version("crush", "/opt/homebrew/Cellar/crush/0.100.0_1/bin/crush"), "0.100.0_1")
        XCTAssertEqual(version("codex", "/opt/homebrew/Caskroom/codex/0.170.0/codex-aarch64-apple-darwin"), "0.170.0")
        XCTAssertEqual(version("claude", "/opt/homebrew/Caskroom/claude-code@latest/2.1.335/claude"), "2.1.335")
    }

    func testAToolchainsVersionIsNotTheAgents() {
        XCTAssertNil(version("opencode", "/Users/me/.local/share/mise/installs/go/1.23.4/bin/opencode"))
        XCTAssertNil(version("crush", "/Users/me/.asdf/installs/golang/1.23.4/packages/bin/crush"))
        XCTAssertNil(version("pi", "/Users/me/.pyenv/versions/3.12.1/bin/python3.12",
                             ["python3", "python3", "/Users/me/.pyenv/versions/3.12.1/bin/pi"]))
    }

    func testANativeBinaryInsideAPackageIsThatPackagesVersion() {
        let root = "/opt/homebrew/lib/node_modules/@openai/codex-darwin-arm64"
        XCTAssertEqual(version("codex", root + "/vendor/aarch64-apple-darwin/codex/codex",
                               files: [root + "/package.json": #"{"name":"@openai/codex","version":"0.170.0"}"#]),
                       "0.170.0")
    }

    func testAScriptIsReadAndNotTheInterpreterThatRunsIt() {
        // Homebrew's node is in a folder named for node's version.
        let script = "/opt/homebrew/lib/node_modules/@earendil-works/pi-coding-agent/dist/cli.js"
        XCTAssertEqual(version("pi", "/opt/homebrew/Cellar/node/25.2.1/bin/node",
                               ["/opt/homebrew/bin/node", "node", "--no-warnings", "/opt/homebrew/bin/pi"],
                               links: ["/opt/homebrew/bin/pi": script],
                               files: ["/opt/homebrew/lib/node_modules/@earendil-works/pi-coding-agent/package.json":
                                       #"{"version":"1.5.2"}"#]),
                       "1.5.2")
    }

    func testAnOptionsValueIsNotTheScript() {
        let preload = "/x/node_modules/dotenv/config.js"
        let root = "/y/node_modules/@openai/codex"
        XCTAssertEqual(version("codex", "/usr/local/bin/node",
                               ["/usr/local/bin/node", "node", "-r", preload, root + "/bin/codex.js"],
                               files: ["/x/node_modules/dotenv/package.json": #"{"version":"0.1.0"}"#,
                                       root + "/package.json": #"{"version":"0.170.0"}"#]),
                       "0.170.0")
    }

    func testAnUnscopedPackageUnderPnpm() {
        let root = "/Users/me/.local/share/pnpm/global/5/.pnpm/opencode-ai@1.19.6/node_modules/opencode-ai"
        XCTAssertEqual(version("opencode", "/usr/local/bin/node", ["/usr/local/bin/node", "node", root + "/bin/opencode"],
                               files: [root + "/package.json": #"{"version":"1.19.6"}"#]),
                       "1.19.6")
    }

    func testNothingSaysSoIsNotKnown() {
        XCTAssertNil(version("crush", "/Users/me/go/bin/crush"))
        XCTAssertNil(version("codex", "/usr/local/bin/codex"))
        // A script in no package, and an interpreter given no script.
        XCTAssertNil(version("codex", "/usr/bin/python3", ["/usr/bin/python3", "python3", "-I", "/tmp/stand-in/agent.py"]))
        XCTAssertNil(version("codex", "/opt/homebrew/Cellar/node/25.2.1/bin/node", ["node", "node"]))
        // Framework Python, which runs as a capital-P `Python` in a folder
        // named for its own version.
        XCTAssertNil(version("codex", "/Library/Frameworks/Python.framework/Versions/3.14/Resources/Python.app/Contents/MacOS/Python",
                             ["/usr/local/bin/python3", "python3", "-I", "/tmp/stand-in/agent.py", "codex"]))
        // A package with no readable version.
        XCTAssertNil(version("codex", "/x/node_modules/@openai/codex/bin/codex",
                             files: ["/x/node_modules/@openai/codex/package.json": "{}"]))
        XCTAssertNil(version("codex", "/x/node_modules/@openai"))
    }

    // MARK: - Older or not

    func testOlderGoesByNumbersNotByText() {
        XCTAssertTrue(AgentVersion.isOlder("2.1.99", than: "2.1.295"))
        XCTAssertTrue(AgentVersion.isOlder("0.150.0", than: "0.164"))
        XCTAssertTrue(AgentVersion.isOlder("1.19.6", than: "2.0.29"))
        XCTAssertTrue(AgentVersion.isOlder("0.97.0_1", than: "0.98.0"))
        XCTAssertFalse(AgentVersion.isOlder("0.98.0_1", than: "0.98.0"))
        XCTAssertFalse(AgentVersion.isOlder("2.1.335", than: "2.1.295"))
        XCTAssertFalse(AgentVersion.isOlder("2.1.295", than: "2.1.295"))
        XCTAssertFalse(AgentVersion.isOlder("0.164.0", than: "0.164"))
        XCTAssertFalse(AgentVersion.isOlder("0.170.0", than: "0.164"))
        // A prerelease of the first version that reports counts as it.
        XCTAssertFalse(AgentVersion.isOlder("2.0.29-beta.1", than: "2.0.29"))
    }

    func testWhatCountsAsAVersion() {
        XCTAssertTrue(AgentVersion.isVersion("2.1.335"))
        XCTAssertTrue(AgentVersion.isVersion("0.164"))
        XCTAssertTrue(AgentVersion.isVersion("2.0.29-beta.1"))
        XCTAssertFalse(AgentVersion.isVersion("2"))
        XCTAssertFalse(AgentVersion.isVersion("v2.1"))
        XCTAssertFalse(AgentVersion.isVersion("2..1"))
        XCTAssertFalse(AgentVersion.isVersion("bin"))
        XCTAssertFalse(AgentVersion.isVersion("wortel-as.ab12"))
    }

    /// The one syscall, asked about this test's own process.
    func testTheRealExecutableIsFound() {
        let path = ProcessTable.executablePath(of: getpid())
        XCTAssertNotNil(path)
        XCTAssertTrue(path.map { FileManager.default.isExecutableFile(atPath: $0) } ?? false)
    }
}
