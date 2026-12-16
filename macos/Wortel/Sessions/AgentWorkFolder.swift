import Foundation

/// The repository an agent is working in, read from the end of its own
/// conversation file, for the git panes of a session that isn't in one: an
/// agent started in `~/Developer` and busy in `~/Developer/wortel` leaves
/// "Not a git repository" in Changes, and the pane offers that repository
/// by name (`GitPanelModel.suggestedFolder`). Observation only, like
/// `ClaudeTranscriptTail`: the file Claude Code already writes, read when the
/// pane asks, never a watch.
///
/// Claude Code only for now. Its transcript names the paths each tool call
/// was given (`file_path`, `notebook_path`, `path`) and, on every entry, the
/// folder its shell was in (`cwd`, which follows a `cd`). Verified against
/// Claude Code transcripts on 2026-12-15.
///
/// Foundation only, so the rules have tests.
enum AgentWorkFolder {
    /// The absolute paths a Claude transcript's tail names, newest first,
    /// each once: a tool call's paths before the shell folder of the entry
    /// that made it. At most `limit`, which is far past where an answer is
    /// usually found (the newest path in a repository).
    static func claudePaths(_ data: Data, limit: Int = 200) -> [String] {
        var paths: [String] = []
        var seen = Set<String>()
        func add(_ value: Any?) {
            guard let path = value as? String, path.hasPrefix("/"), seen.insert(path).inserted else { return }
            paths.append(path)
        }
        for entry in AgentAnswer.entries(data) {
            if entry["type"] as? String == "assistant",
               let blocks = (entry["message"] as? [String: Any])?["content"] as? [[String: Any]] {
                for block in blocks.reversed() where block["type"] as? String == "tool_use" {
                    let input = block["input"] as? [String: Any]
                    for key in ["file_path", "notebook_path", "path"] { add(input?[key]) }
                }
            }
            add(entry["cwd"])
            if paths.count >= limit { break }
        }
        return paths
    }

    /// The checkout the first of `paths` that is in one belongs to: its work
    /// tree's root (`checkoutRoot`). nil when none of them is in a
    /// repository. A repository that holds `own`, the session's folder, is
    /// passed over: a dotfiles repository at `~` takes in every note an
    /// agent writes under `~/.claude`, and it is not the project. Each
    /// folder is looked up once; `checkout` is the lookup, passed in by the
    /// tests.
    static func repository(among paths: [String], passingOverOneHolding own: String? = nil,
                           checkout: (String) -> String? = checkoutRoot(containing:)) -> String? {
        let own = own.map { ($0 as NSString).standardizingPath }
        var asked = Set<String>()
        for path in paths {
            let standard = (path as NSString).standardizingPath
            guard asked.insert(standard).inserted, let root = checkout(standard) else { continue }
            if let own, own == root || own.hasPrefix(root.hasSuffix("/") ? root : root + "/") { continue }
            return root
        }
        return nil
    }

    /// The root of the work tree `path` is in, off the disk with no git: a
    /// linked worktree's own folder, else the nearest folder above holding a
    /// `.git`. nil outside any repository.
    static func checkoutRoot(containing path: String) -> String? {
        GitWorktree.linked(containing: path)?.root ?? GitWorktree.repositoryHome(containing: path)
    }

    /// What a folder is called on the button that opens it: its own name
    /// ("wortel"), the full path being in the button's tooltip; a linked
    /// worktree by its repository and its own name ("wortel/brave-river"),
    /// as a worktree's name alone says little; the home folder as "Home".
    static func title(of path: String, home: String = NSHomeDirectory(),
                      repositoryOfWorktree: (String) -> String? = { GitWorktree.linked(containing: $0)?.repoHome })
        -> String {
        let standard = (path as NSString).standardizingPath
        if standard == (home as NSString).standardizingPath { return "Home" }
        let name = (standard as NSString).lastPathComponent
        guard let repository = repositoryOfWorktree(standard) else { return name }
        return "\((repository as NSString).lastPathComponent)/\(name)"
    }
}
