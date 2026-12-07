import Foundation

/// The start folder (Settings ▸ Start folder): where a session at Home
/// starts. Left alone it is the Mac's home folder, as it always was. Set, it
/// stands in for home everywhere a session has no folder to inherit: the
/// session made at launch, New and ⌥⌘N (New Session at Home), their plain
/// terminals, a new window, and a terminal opened beside an agent in its
/// folder under `~/Wortel`.
///
/// **⌘N in a folder is untouched.** A session started from a folder in the
/// sidebar, or beside a session with a directory of its own, still starts
/// there. This only answers "where, when nothing else says".
///
/// **An agent starts in it too, and gets no folder of its own.** The folders
/// under `~/Wortel` exist because Claude Code never remembers its trust
/// answer for the home folder (`ChatFolder`). Any other folder keeps the
/// answer, so a start folder is asked about once and an agent runs in it as
/// in any project. It is still called for its agent ("Claude"), since every
/// session there shares the folder's name.
///
/// **A folder that is gone is not forgotten.** An unmounted disk or a renamed
/// folder falls back to home for as long as it is away (`custom` is nil), and
/// Settings says so. Clearing the setting would make a mounting problem look
/// like a lost choice, as with a folder's root (`SessionManager`).
///
/// Foundation only, so the rules have tests.
enum StartFolder {
    /// What is stored for a folder someone chose: its path, tidied, or empty
    /// for the home folder itself (choosing home is choosing nothing) and for
    /// anything that is no absolute path.
    static func stored(for path: String, home: String = NSHomeDirectory()) -> String {
        let expanded = (path.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/"), let tidy = FolderRoot.normalize(expanded) else { return "" }
        return real(tidy) == real(home) ? "" : tidy
    }

    /// The start folder in effect: the stored one while it is set and a
    /// folder on disk, else nil, which is home.
    static func custom(stored: String, home: String = NSHomeDirectory(),
                       isDirectory: (String) -> Bool = isDirectory) -> String? {
        let path = self.stored(for: stored, home: home)
        guard !path.isEmpty, isDirectory(path) else { return nil }
        return path
    }

    /// Where a session started beside one born in `directory` starts when
    /// nothing else says (no folder's directory, no path): `directory`
    /// itself, except that nothing and the home folder give way to the start
    /// folder. With one set, ⌘N beside a session that was born at home (the
    /// one from before the setting, say) starts where the person said they
    /// start, or the row would look as if it did nothing. `custom` is the
    /// start folder in effect, nil for home.
    static func standingIn(for directory: String?, custom: String?,
                           home: String = NSHomeDirectory()) -> String? {
        guard let custom else { return directory }
        guard let directory else { return custom }
        return real(directory) == real(home) ? custom : directory
    }

    /// Whether a session born in `origin` was born at home, where the shell's
    /// own directory is the better answer and no project is meant: the home
    /// folder, or the start folder, which stands in for it. `custom` is the
    /// start folder in effect, nil for home.
    static func isHome(_ origin: String, custom: String?, home: String = NSHomeDirectory()) -> Bool {
        let path = real(origin)
        return path == real(home) || custom.map { path == real($0) } ?? false
    }

    /// The directories that may vote for a sidebar folder's root: those that
    /// are not the start folder itself. A session started there says where
    /// it started from, not what the folder holds, as one at home never has
    /// (`FolderRoot.derived` leaves out the home folder the same way). One
    /// inside it votes.
    static func voting(_ cwds: [String], custom: String?) -> [String] {
        guard let custom else { return cwds }
        let start = real(custom)
        return cwds.filter { real($0) != start }
    }

    /// Whether a folder is set and not there now: Settings says so, and
    /// sessions start at home meanwhile.
    static func isMissing(stored: String, home: String = NSHomeDirectory(),
                          isDirectory: (String) -> Bool = isDirectory) -> Bool {
        let path = self.stored(for: stored, home: home)
        return !path.isEmpty && !isDirectory(path)
    }

    /// The start folder the welcome offers beside a folder to begin in: that
    /// folder's parent, where projects are usually kept together (`~/Sites`
    /// for `~/Sites/shop`). nil when the parent is no place to start: the
    /// home folder (already where sessions start) or anything above it, a
    /// folder macOS asks about (Documents, Desktop, Downloads: every new
    /// session would stand in it), a temporary or hidden one, another disk,
    /// or the agents' own folders.
    static func offer(forProject path: String, home: String = NSHomeDirectory(),
                      chatRoot: String) -> String? {
        guard let project = FolderRoot.normalize(path), project != "/" else { return nil }
        let parent = (project as NSString).deletingLastPathComponent
        guard !parent.isEmpty,
              !RecentFolders.isExcluded(parent, home: home, chatRoot: chatRoot),
              !RecentFolders.isGuarded(parent, home: home),
              !RecentFolders.isHidden(parent, home: home) else { return nil }
        return parent
    }

    /// A path as Settings shows it: the folder's name, and "Home" for none.
    static func name(stored: String) -> String {
        stored.isEmpty ? "Home" : (stored as NSString).lastPathComponent
    }

    /// A path as a person reads it: under home, with `~`.
    static func display(_ path: String, home: String = NSHomeDirectory()) -> String {
        if path == home { return "~" }
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    static func isDirectory(_ path: String) -> Bool {
        var isDirectory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    private static func real(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
    }
}

extension StartFolder {
    /// The start folder in effect now, or nil for home.
    @MainActor static var current: String? { custom(stored: AppSettings.shared.startFolder) }

    /// Where a session at Home starts now: the start folder, else the Mac's
    /// home folder.
    @MainActor static var home: String { current ?? NSHomeDirectory() }
}
