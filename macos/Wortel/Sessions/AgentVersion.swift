import Foundation

/// Which version of an agent is running, read from where it runs from.
///
/// Asked once, as soon as an agent that can report its state has its
/// interface up (`SessionManager.watchForSilence`), and by a voice call
/// starting on one that doesn't report (`VoiceCall.checkAgentVersion`):
/// silence alone is no proof of an old version. Claude Code 2.1.335 was told to update by the sidebar's triangle
/// while it was the latest there was, because a Claude Code that takes its
/// question for unanswered stays silent for its whole run however new it is
/// (`docs/agent-signals.md`). So "update" is said only of a version read and
/// found older than the one that reports (`ReportedStatus.Reporter.since`).
///
/// Nothing is run to ask: no `claude --version`, which would start a second
/// copy of the agent. The version is in the path for the ways these agents
/// are installed: Claude Code's own installer runs
/// `~/.local/share/claude/versions/2.1.335`, Homebrew a
/// `Cellar/crush/0.101.0/…` or `Caskroom/codex/0.170.0/…`, and npm, bun and
/// pnpm a file inside the package, whose `package.json` says.
enum AgentVersion {
    /// The version of the agent `agent` running under `shellPID`, or nil when
    /// it can't be found or where it runs from doesn't say.
    static func running(agent: String, shellPID: pid_t?, table: [ProcessEntry]? = nil) -> String? {
        guard case .running(let pid) = AgentLiveness.locate(agent: agent, shellPID: shellPID, table: table),
              let executable = ProcessTable.executablePath(of: pid) else { return nil }
        return version(agent: agent, executable: executable, arguments: ProcessTable.arguments(of: pid),
                       resolve: { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path },
                       read: { FileManager.default.contents(atPath: $0) })
    }

    /// The version of the `agent` the user's login shell runs, from where it
    /// is installed (nothing is run), nil when the shell gives none, no
    /// absolute path (an alias) or a path that doesn't say.
    static func installed(agent: String) async -> String? {
        let shell = ShellSpawn.loginShell()
        guard ShellSpawn.Shell(path: shell) != .other,
              let output = await LoginShell.ask([shell, "-l", "-i", "-c", "command -v \(agent)"]),
              let path = output.split(whereSeparator: \.isNewline).map(String.init)
                  .last(where: { $0.hasPrefix("/") }) else { return nil }
        return version(agent: agent, executable: URL(fileURLWithPath: path).resolvingSymlinksInPath().path, arguments: [],
                       resolve: { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path },
                       read: { FileManager.default.contents(atPath: $0) })
    }

    /// The version of `agent`, running as `executable` with `arguments`
    /// (`ProcessTable.arguments`: the executable as started, then argv). For
    /// an interpreter (`node cli.js`), the script it runs is what says, never
    /// the interpreter: Homebrew's node lives in `Cellar/node/25.2.1`. The
    /// script is the first path that names the agent, so that the value of an
    /// option (`node -r dotenv/config.js …`) is not taken for it.
    static func version(agent: String, executable: String, arguments: [String],
                        resolve: (String) -> String, read: (String) -> Data?) -> String? {
        var path = executable
        if isInterpreter((executable as NSString).lastPathComponent) {
            guard let script = arguments.dropFirst(2).first(where: {
                !$0.hasPrefix("-") && $0.contains("/") && AgentLiveness.argumentNames(agent, $0)
            }) else { return nil }
            path = resolve(script)
        }
        return version(of: agent, atPath: path, read: read)
    }

    /// The version a file's path says it is from: its package's
    /// `package.json` inside `node_modules`, else a version folder that is
    /// the agent's own, one named for it (`Cellar/crush/0.101.0`,
    /// `Caskroom/claude-code/2.1.335`) or its `versions` (`claude/versions/2.1.335`).
    /// Any other number in a path is somebody else's: a Go or Python
    /// toolchain the agent happens to be installed under.
    static func version(of agent: String, atPath path: String, read: (String) -> Data?) -> String? {
        let components = path.split(separator: "/").map(String.init)
        // The last `node_modules`, which is the one the file is in under
        // pnpm's `.pnpm/<name>@<version>/node_modules/<name>` too. The package
        // is the folder after it, or the two after it for a scoped one.
        if let index = components.lastIndex(of: "node_modules") {
            let length = components.indices.contains(index + 1) && components[index + 1].hasPrefix("@") ? 2 : 1
            guard index + length < components.count else { return nil }
            let root = "/" + components[...(index + length)].joined(separator: "/")
            guard let data = read(root + "/package.json"),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let version = object["version"] as? String, isVersion(version) else { return nil }
            return version
        }
        func isNamed(_ index: Int) -> Bool {
            guard index >= 0 else { return false }
            let name = components[index]
            return name == agent || name.hasPrefix(agent + "-") || name.hasPrefix(agent + "@")
        }
        return components.indices.reversed().first {
            isVersion(components[$0])
                && (isNamed($0 - 1) || ($0 > 0 && components[$0 - 1] == "versions" && isNamed($0 - 2)))
        }.map { components[$0] }
    }

    /// Whether `version` comes before `since`, by their numbers: `2.1.99` is
    /// older than `2.1.295`. Anything after a `-`, `+` or `_` is not counted,
    /// so a prerelease of the first version that reports counts as that
    /// version, and a Homebrew revision (`0.100.0_1`) as the one it revises.
    static func isOlder(_ version: String, than since: String) -> Bool {
        let a = numbers(version), b = numbers(since)
        for index in 0..<max(a.count, b.count) {
            let x = index < a.count ? a[index] : 0, y = index < b.count ? b[index] : 0
            if x != y { return x < y }
        }
        return false
    }

    /// `2.1.335`, `0.164`, `2.0.29-beta.1`: two or more numbers, dotted.
    static func isVersion(_ text: String) -> Bool {
        let core = self.core(text)
        let parts = core.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count >= 2 && parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }
    }

    private static func numbers(_ version: String) -> [Int] {
        core(version).split(separator: ".").map { Int($0) ?? 0 }
    }

    private static func core(_ version: String) -> Substring {
        version.prefix { !"-+_".contains($0) }
    }

    /// By the file's name, in any case: a framework Python runs as
    /// `Python.framework/Versions/3.14/…/Python.app/Contents/MacOS/Python`,
    /// and was read as version 3.14 before this ignored case.
    private static func isInterpreter(_ name: String) -> Bool {
        let name = name.lowercased()
        return ["node", "bun", "deno"].contains(name) || name.hasPrefix("python")
    }
}
