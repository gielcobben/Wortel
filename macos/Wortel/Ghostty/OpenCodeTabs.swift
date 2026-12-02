import Foundation

/// OpenCode V2 started in a Wortel shell opens without its own tabs, unless
/// the person set its tabs themselves.
///
/// A Wortel session is already a tab: OpenCode's tabs are a second row of
/// them inside it, and they break what OpenCode reports. In 2.4.3, opening a
/// tab while another works reports `idle`, so the turn is announced as
/// finished at once and its real end is never heard (`docs/agent-signals.md`,
/// "OpenCode's own tabs"). With tabs off there is one conversation per
/// session and every report is exact.
///
/// `OPENCODE_CLI_CONFIG_CONTENT` is laid over OpenCode's own `cli.json`, key
/// by key, never in place of it (read from 2.4.3 on 2026-12-02: the config
/// service deep-merges the file and then the variable). So the person's
/// other settings stand, and nothing is written to their file: OpenCode
/// writes only a setting they change. But on the same key the variable wins,
/// so it is left out when their `cli.json` says anything about `tabs`, when
/// that file can't be read as JSON, and when the variable is already in what
/// Wortel inherited. `XDG_CONFIG_HOME` is read from what Wortel inherited
/// too: one exported only in a shell's startup files is not seen, and a
/// `tabs` set in that other folder's `cli.json` is overridden. A prefix on the command line (a tester's
/// `OPENCODE_CLI_CONFIG_CONTENT='…' opencode`) replaces it for that run.
///
/// The same bargain as `ClaudeRenderer`: an environment variable for a shell
/// Wortel starts, not a change to an agent's files.
enum OpenCodeTabs {
    static let variable = "OPENCODE_CLI_CONFIG_CONTENT"
    static let tabsOff = #"{"tabs":{"mode":"off"}}"#

    /// What to add to a new shell's environment: the variable, or nothing.
    /// `cliConfig` is OpenCode's `cli.json`, nil when there is none.
    static func environment(cliConfig: Data?, inherited: [String: String]) -> [String: String] {
        if inherited[variable] != nil { return [:] }
        if let cliConfig {
            guard let object = jsonObject(cliConfig) else { return [:] }
            if object["tabs"] != nil { return [:] }
        }
        return [variable: tabsOff]
    }

    /// OpenCode reads `cli.json` allowing comments and trailing commas, so
    /// one that `JSONSerialization` refuses only for those is still read
    /// (`.json5Allowed`); anything else is left to OpenCode.
    private static func jsonObject(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data, options: [.json5Allowed])) as? [String: Any]
    }

    /// OpenCode's `cli.json`: in its config folder, under `XDG_CONFIG_HOME`
    /// when that is set, else `~/.config/opencode` (`opencode debug paths`).
    static func cliConfigURL(inherited: [String: String], home: String = NSHomeDirectory()) -> URL {
        let base: String
        if let xdg = inherited["XDG_CONFIG_HOME"], xdg.hasPrefix("/") {
            base = xdg
        } else {
            base = (home as NSString).appendingPathComponent(".config")
        }
        return URL(fileURLWithPath: base).appendingPathComponent("opencode/cli.json")
    }

    /// For a shell starting now. Read each time, so a setting made in one
    /// session holds for the next shell, and read again only when the file
    /// changed. A file that is there but can't be read is left to OpenCode.
    static func forNewShell(inherited: [String: String] = ProcessInfo.processInfo.environment)
        -> [String: String] {
        // The file a link points at, not the link: its size and date are
        // what change (stow, a dotfiles repository).
        switch cache.contents(of: cliConfigURL(inherited: inherited).resolvingSymlinksInPath()) {
        case .absent: return environment(cliConfig: nil, inherited: inherited)
        case .unreadable: return [:]
        case .read(let data): return environment(cliConfig: data, inherited: inherited)
        }
    }

    private static let cache = FileCache()

    /// A file's contents, read again only when its size or modification date
    /// changed. Main thread only, like every caller.
    private final class FileCache {
        enum Contents { case absent, unreadable, read(Data) }
        private var stamp: [FileAttributeKey: AnyHashable]?
        private var contents: Contents = .absent

        func contents(of url: URL) -> Contents {
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else {
                stamp = nil
                return .absent
            }
            var now: [FileAttributeKey: AnyHashable] = [:]
            now[.size] = attributes[.size] as? AnyHashable
            now[.modificationDate] = attributes[.modificationDate] as? AnyHashable
            if now != stamp {
                stamp = now
                contents = (try? Data(contentsOf: url)).map(Contents.read) ?? .unreadable
            }
            return contents
        }
    }
}
