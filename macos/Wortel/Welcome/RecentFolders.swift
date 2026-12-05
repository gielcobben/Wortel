import Foundation

/// The folders the welcome's last page offers: where the person's agents have
/// been working lately, read from the agents' own histories
/// (`PromptHistoryStore`). Wortel never searches the disk for projects.
///
/// Pure, so the choice has tests. The disk is reached only through
/// `resolve`, and never for a folder in Documents, Desktop or Downloads:
/// macOS guards those three, and a `stat` there in the middle of the welcome
/// would put a "Wortel would like to access files in your Documents folder"
/// question up for each of them. Those are listed as the history has them,
/// and looked at when clicked.
enum RecentFolders {
    /// The folders macOS asks about, by their names in the home folder.
    static let guarded = ["Documents", "Desktop", "Downloads"]

    /// Whether `path` is in one of the guarded folders.
    static func isGuarded(_ path: String, home: String) -> Bool {
        guarded.contains { FolderRoot.root("\(home)/\($0)", contains: path) }
    }

    /// Whether `path` is no place to begin: the home folder or anything above
    /// it, the agents' own folders, a temporary folder, or the Library.
    static func isExcluded(_ path: String, home: String, chatRoot: String) -> Bool {
        if path == "/" || path == home || FolderRoot.root(path, contains: home) { return true }
        // The chat folders, and ~/Wortel always: a copy keeps its chats in
        // its own data folder, and a real ~/Wortel is still no project.
        if FolderRoot.root(chatRoot, contains: path) || FolderRoot.root("\(home)/Wortel", contains: path) {
            return true
        }
        for prefix in ["/tmp", "/private", "/var", "/Volumes", "\(home)/Library", "\(home)/.Trash"]
        where FolderRoot.root(prefix, contains: path) {
            return true
        }
        return false
    }

    /// Whether `path` is in a hidden folder under the home folder (a
    /// `~/.config/…`): settings, not work. Asked of the folder that would be
    /// listed, after `resolve`, so a worktree under `~/.wortel` still counts
    /// as its repository.
    static func isHidden(_ path: String, home: String) -> Bool {
        guard FolderRoot.root(home, contains: path), path != home else { return false }
        return path.dropFirst(home.count).split(separator: "/").contains { $0.hasPrefix(".") }
    }

    /// Up to `limit` folders, newest first, with `preferring`'s (the agent
    /// chosen on the agent page) ahead of the others. `resolve` turns a
    /// directory into the folder to open (a worktree or a subfolder into its
    /// repository), or nil when it is gone; it is never called for a guarded
    /// folder.
    static func pick(from entries: [PromptHistory.Entry], preferring: PromptHistory.Agent?,
                     home: String, chatRoot: String, resolve: (String) -> String?,
                     limit: Int = 5) -> [String] {
        let ordered = entries.enumerated().sorted { a, b in
            let aFirst = a.element.agent == preferring, bFirst = b.element.agent == preferring
            if aFirst != bFirst { return aFirst }
            if a.element.date != b.element.date { return a.element.date > b.element.date }
            return a.offset < b.offset
        }.map(\.element)
        var seen = Set<String>()
        var tried = Set<String>()
        var folders: [String] = []
        for entry in ordered {
            guard folders.count < limit, let directory = entry.directory else { continue }
            let path = (directory as NSString).standardizingPath
            guard tried.insert(path).inserted, !isExcluded(path, home: home, chatRoot: chatRoot) else { continue }
            let folder: String
            if isGuarded(path, home: home) {
                folder = path
            } else {
                guard let resolved = resolve(path) else { continue }
                folder = (resolved as NSString).standardizingPath
                if isExcluded(folder, home: home, chatRoot: chatRoot) { continue }
            }
            guard !isHidden(folder, home: home) else { continue }
            if seen.insert(folder).inserted { folders.append(folder) }
        }
        return folders
    }

    /// Which agent's history a command line belongs to, for `preferring`.
    static func agent(for command: String?) -> PromptHistory.Agent? {
        guard let command, let name = AgentCommands.agent(in: command) else { return nil }
        return PromptHistory.Agent(rawValue: name)
    }
}
