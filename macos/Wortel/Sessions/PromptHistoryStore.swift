import Foundation

/// Reads what the agents keep of the prompts typed to them, for ⌘Y.
///
/// The disk half of `PromptHistory`, and its whole job is to stay cheap,
/// because it runs while the terminal beside it is in use (Wortel's one
/// rule: cost follows what's on screen, not the size of what's on disk):
///
/// - **Only when asked.** Nothing is read until the panel opens, and nothing
///   is watched. `load()` blocks, so it is only ever called off the main
///   thread (`PromptHistoryModel`).
/// - **Bounded.** A history file is read from its end, `tailBytes` at most;
///   Pi, which keeps one file per conversation, has its newest
///   `piFileLimit` read, `piTailBytes` each and `piTotalBytes` in all (and
///   Grok, which keeps one per folder, the same); the
///   result is cut at `entryLimit`. Claude's history file is a few MB after a
///   year of daily use, so the tail is most of it, and the newest prompts are
///   the ones looked for.
/// - **Nothing written.** No index, no cache on disk (see `PromptHistory` on
///   why). What is kept, in memory, is each file's parse, keyed by its size
///   and modification date, so opening the panel a second time reads only
///   what changed.
///
/// **A value, not a shared object.** The memory above is plain stored
/// properties and `load` mutates them, so nothing here is shared between
/// threads and nothing is locked: the panel's model keeps the one copy that
/// lasts on the main actor (`PromptHistoryModel.store`), hands a copy to the
/// detached task that reads, and takes the updated copy back with the
/// result. Two panels opened at once each read with their own copy and the
/// later one's memory is kept, which costs at most a re-read.
struct PromptHistoryStore: Sendable {

    static let tailBytes = 4 << 20
    static let piFileLimit = 300
    static let piTailBytes = 1 << 20
    static let piTotalBytes = 16 << 20
    static let entryLimit = 5000
    /// Codex conversations whose directory is looked up per load. Each is a
    /// directory listing and one line read; the rest go without a project.
    static let codexLookupLimit = 200
    /// A paste from Claude's cache bigger than this stays its placeholder.
    static let pasteBytes = 256 << 10

    /// Where each agent keeps its files, as each agent resolves it: its
    /// variable if Wortel was started with one, else the default under home.
    /// Wortel itself is started by launchd and sees no shell's exports, so
    /// in practice this is the default unless the variable is set for the
    /// user's whole login session (`launchctl setenv`).
    struct Locations: Sendable {
        var claude: URL
        var codex: URL
        /// Pi's sessions folder, not its agent folder.
        var piSessions: URL
        /// OpenCode's database (`OpenCodeStore.database`).
        var opencode: URL
        /// Grok's own folder (`GROK_HOME`), which holds `sessions`.
        var grok: URL
        /// Antigravity CLI's folder, which has no variable.
        var antigravity: URL

        static func current(environment: [String: String] = ProcessInfo.processInfo.environment,
                            home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Locations {
            func folder(_ variable: String, _ fallback: String) -> URL {
                if let value = environment[variable], !value.isEmpty {
                    return URL(fileURLWithPath: (value as NSString).expandingTildeInPath, isDirectory: true)
                }
                return home.appendingPathComponent(fallback, isDirectory: true)
            }
            return Locations(claude: folder("CLAUDE_CONFIG_DIR", ".claude"),
                             codex: folder("CODEX_HOME", ".codex"),
                             piSessions: folder("PI_CODING_AGENT_DIR", ".pi/agent")
                                .appendingPathComponent("sessions", isDirectory: true),
                             opencode: OpenCodeStore.database(environment: environment, home: home),
                             grok: folder("GROK_HOME", ".grok"),
                             antigravity: home.appendingPathComponent(".gemini/antigravity-cli", isDirectory: true))
        }
    }

    private struct Parsed: Sendable {
        let size: UInt64
        let modified: Date
        let entries: [PromptHistory.Entry]
    }

    private var parsed: [String: Parsed] = [:]
    /// Directory → project (`PromptHistory.Entry.project`). A directory's
    /// repository doesn't change while the app runs, and asking is a walk up
    /// the tree with a `stat` per level.
    private var projects: [String: String] = [:]
    /// Codex conversation → its directory, nil once looked for and not found.
    private var codexDirectories: [String: String?] = [:]

    /// Every prompt, newest first, each once, with its project. Blocking.
    /// Without `resolvingProjects` no directory is looked at (the welcome's
    /// folder list: a `stat` under Documents makes macOS ask for access), and
    /// `project` is left nil.
    mutating func load(from locations: Locations = .current(),
                       resolvingProjects: Bool = true) -> [PromptHistory.Entry] {
        var lists: [[PromptHistory.Entry]] = []
        let claude = locations.claude
        lists.append(entries(of: claude.appendingPathComponent("history.jsonl"), maxBytes: Self.tailBytes) { line in
            PromptHistory.claudeEntry(line) { hash in Self.cachedPaste(hash, in: claude) }
        })
        lists.append(codexEntries(in: locations.codex))
        lists.append(piEntries(in: locations.piSessions))
        lists.append(opencodeEntries(in: locations.opencode))
        lists.append(grokEntries(in: locations.grok))
        lists.append(entries(of: locations.antigravity.appendingPathComponent("history.jsonl"),
                             maxBytes: Self.tailBytes, parse: PromptHistory.agyEntry))
        var merged = PromptHistory.merged(lists, limit: Self.entryLimit)
        guard resolvingProjects else { return merged }
        for index in merged.indices {
            if let directory = merged[index].directory { merged[index].project = project(of: directory) }
        }
        return merged
    }

    /// The project `directory` belongs to, as `Entry.project` names it.
    mutating func project(of directory: String) -> String {
        if let known = projects[directory] { return known }
        let standard = (directory as NSString).standardizingPath
        let project = GitWorktree.repositoryHome(containing: standard) ?? standard
        projects[directory] = project
        return project
    }

    // MARK: - Files

    /// A JSONL file's entries, from the last `maxBytes` of it, reusing the
    /// last parse when the file hasn't changed.
    private mutating func entries(of url: URL, maxBytes: Int,
                                  parse: (Data) -> PromptHistory.Entry?) -> [PromptHistory.Entry] {
        guard let stamp = Self.stamp(of: url) else { return [] }
        if let cached = parsed[url.path], cached.size == stamp.size, cached.modified == stamp.modified {
            return cached.entries
        }
        guard let tail = AgentFiles.tail(of: url, maxBytes: maxBytes) else { return [] }
        let entries = PromptHistory.lines(in: tail.data, fromMiddle: tail.fromMiddle).compactMap(parse)
        parsed[url.path] = Parsed(size: stamp.size, modified: stamp.modified, entries: entries)
        return entries
    }

    static func stamp(of url: URL) -> (size: UInt64, modified: Date)? {
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
              let size = (attributes[.size] as? NSNumber)?.uint64Value,
              let modified = attributes[.modificationDate] as? Date
        else { return nil }
        return (size, modified)
    }

    /// A file's first line, if it ends within `maxBytes`.
    static func firstLine(of url: URL, maxBytes: Int) -> Data? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: maxBytes), !data.isEmpty else { return nil }
        guard let newline = data.firstIndex(of: 0x0A) else { return data.count < maxBytes ? data : nil }
        return data[data.startIndex..<newline]
    }

    /// A paste Claude kept out of its history file, by hash.
    private static func cachedPaste(_ hash: String, in claude: URL) -> String? {
        guard hash.allSatisfy({ $0.isLetter || $0.isNumber }) else { return nil }
        let url = claude.appendingPathComponent("paste-cache/\(hash).txt")
        guard let stamp = stamp(of: url), stamp.size <= UInt64(pasteBytes),
              let data = FileManager.default.contents(atPath: url.path) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - Codex

    private mutating func codexEntries(in codex: URL) -> [PromptHistory.Entry] {
        var entries = self.entries(of: codex.appendingPathComponent("history.jsonl"), maxBytes: Self.tailBytes,
                                   parse: PromptHistory.codexEntry)
        var lookedUp = 0
        // Newest first, so the lookups are spent on what's shown first.
        for index in entries.indices.reversed() {
            guard let id = entries[index].conversation else { continue }
            if let known = codexDirectories[id] {
                entries[index].directory = known
                continue
            }
            guard lookedUp < Self.codexLookupLimit else { continue }
            lookedUp += 1
            let directory = Self.codexDirectory(of: id, around: entries[index].date, in: codex)
            codexDirectories[id] = .some(directory)
            entries[index].directory = directory
        }
        return entries
    }

    /// Where a Codex conversation ran, from its rollout's first line. The
    /// rollout is filed under the local date it started, which is the day of
    /// its first prompt or, for one that ran past midnight, a day either side.
    static func codexDirectory(of id: String, around date: Date, in codex: URL,
                               calendar: Calendar = .current) -> String? {
        let sessions = codex.appendingPathComponent("sessions", isDirectory: true)
        let suffix = "-\(id).jsonl"
        for offset in [0, -1, 1] {
            guard let day = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            let parts = calendar.dateComponents([.year, .month, .day], from: day)
            guard let year = parts.year, let month = parts.month, let dayOfMonth = parts.day else { continue }
            let folder = sessions.appendingPathComponent(
                String(format: "%04d/%02d/%02d", year, month, dayOfMonth), isDirectory: true)
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path),
                  let name = names.first(where: { $0.hasPrefix("rollout-") && $0.hasSuffix(suffix) }),
                  let header = firstLine(of: folder.appendingPathComponent(name), maxBytes: 1 << 20)
            else { continue }
            return PromptHistory.codexDirectory(fromRolloutHeader: header)
        }
        return nil
    }

    // MARK: - OpenCode

    /// OpenCode's prompts, from its database, newest `entryLimit`. Read
    /// again only when the database or its write-ahead log has changed,
    /// which is where OpenCode's writes land first.
    private mutating func opencodeEntries(in database: URL) -> [PromptHistory.Entry] {
        let log = URL(fileURLWithPath: database.path + "-wal")
        guard let stamp = Self.stamp(of: database) else { return [] }
        let logStamp = Self.stamp(of: log)
        // Each file's own stamp, never a sum: a checkpoint moves bytes from
        // the log into the database and can leave the sum where it was.
        if let cached = parsed[database.path], cached.size == stamp.size, cached.modified == stamp.modified,
           let cachedLog = parsed[log.path],
           cachedLog.size == logStamp?.size ?? 0, cachedLog.modified == logStamp?.modified ?? .distantPast {
            return cached.entries
        }
        let entries = OpenCodeStore.prompts(limit: Self.entryLimit, database: database).map {
            PromptHistory.Entry(text: $0.text, agent: .opencode, directory: $0.directory, date: $0.date)
        }
        parsed[database.path] = Parsed(size: stamp.size, modified: stamp.modified, entries: entries)
        parsed[log.path] = Parsed(size: logStamp?.size ?? 0, modified: logStamp?.modified ?? .distantPast,
                                  entries: [])
        return entries
    }

    // MARK: - Grok

    /// Each folder's `prompt_history.jsonl`, newest first, within Pi's
    /// bounds. The folder's name is the directory, percent-encoded.
    private mutating func grokEntries(in grok: URL) -> [PromptHistory.Entry] {
        let sessions = grok.appendingPathComponent("sessions", isDirectory: true)
        guard let folders = try? FileManager.default.contentsOfDirectory(
            at: sessions, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return [] }
        var files: [(url: URL, directory: String?, modified: Date)] = []
        for folder in folders {
            let url = folder.appendingPathComponent("prompt_history.jsonl")
            guard let stamp = Self.stamp(of: url) else { continue }
            files.append((url, folder.lastPathComponent.removingPercentEncoding, stamp.modified))
        }
        var budget = Self.piTotalBytes
        var entries: [PromptHistory.Entry] = []
        for file in files.sorted(by: { $0.modified > $1.modified }).prefix(Self.piFileLimit) {
            guard budget > 0, let stamp = Self.stamp(of: file.url) else { break }
            budget -= Int(min(stamp.size, UInt64(Self.piTailBytes)))
            entries += self.entries(of: file.url, maxBytes: Self.piTailBytes) {
                PromptHistory.grokEntry($0, directory: file.directory)
            }
        }
        return entries
    }

    // MARK: - Pi

    private mutating func piEntries(in sessions: URL) -> [PromptHistory.Entry] {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        guard let folders = try? FileManager.default.contentsOfDirectory(
            at: sessions, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return [] }
        var files: [(url: URL, modified: Date)] = []
        for folder in folders {
            guard let names = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { continue }
            for url in names where url.pathExtension == "jsonl" {
                let modified = (try? url.resourceValues(forKeys: Set(keys)))?.contentModificationDate ?? .distantPast
                files.append((url, modified))
            }
        }
        var budget = Self.piTotalBytes
        var entries: [PromptHistory.Entry] = []
        for file in files.sorted(by: { $0.modified > $1.modified }).prefix(Self.piFileLimit) {
            guard budget > 0, let stamp = Self.stamp(of: file.url) else { break }
            budget -= Int(min(stamp.size, UInt64(Self.piTailBytes)))
            // The header is the first line, which a tail of a long
            // conversation doesn't reach; it's small, read on its own, and
            // only when the file is parsed rather than taken from memory.
            var directory: String??
            entries += self.entries(of: file.url, maxBytes: Self.piTailBytes) { line in
                if directory == nil {
                    directory = .some(Self.firstLine(of: file.url, maxBytes: 64 << 10)
                        .flatMap(PromptHistory.piDirectory))
                }
                return PromptHistory.piEntry(line, directory: directory ?? nil)
            }
        }
        return entries
    }
}
