import Foundation

/// The welcome: the pages a new install opens on (`docs/glossary.md`), and
/// the rule for who meets it (`docs/decisions.md`, 2026-12-04).
///
/// This half is pure, so the rule has tests: it is read once, in `main.swift`,
/// before the app delegate exists, and a wrong answer either hides the app
/// from a new person or puts three pages in front of someone who has used it
/// for a month.
///
/// **Who meets it.**
/// - A new install, at its first launch. The main window is held back until
///   the welcome ends or a session exists (`AppDelegate.holdsMainWindow`).
/// - An install that has used Wortel and never named a command for new
///   sessions: once, after the update that brings the welcome, over the app.
/// - Anyone, from Help ▸ Welcome to Wortel.
///
/// What it decided is written at once (`stateKey`), so later launches read
/// the key and never the files a launch leaves behind: a quit half way writes
/// `sessions.json` and `windows.json`, and must still come back to the
/// welcome.
///
/// Only on the real data folder. A test copy and every script's copy have a
/// folder of their own (`DataDirectory.custom`) and never meet it by itself;
/// `WORTEL_WELCOME=1` applies the rule to one anyway.
enum Welcome {
    /// The pages, in order: what Wortel is, with the start folder and the
    /// agent new sessions start; the voice; notifications and usage data
    /// (`docs/decisions.md`, 2026-12-16). The last is still `.folder`
    /// here, for the number a quit half way stores, and reports as
    /// `notify`. The numbers are what a quit half
    /// way stores (`pageKey`), kept from the five pages before: a page saved
    /// by an older build that is gone now (1 the agent, 3 the skill) reads
    /// as none, and the welcome opens on its first page.
    enum Page: Int, CaseIterable, Comparable {
        case welcome = 0
        case voice = 2
        case folder = 4

        static func < (a: Page, b: Page) -> Bool { a.rawValue < b.rawValue }

        var telemetry: WelcomePage {
            switch self {
            case .welcome: return .welcome
            case .voice: return .voice
            // The case keeps its name and number for a quit half way
            // (`pageKey`); what it shows is notifications and usage data.
            case .folder: return .notify
            }
        }
    }

    /// How it was opened.
    enum Mode: Equatable {
        /// A new install's first launch, main window held back.
        case firstRun
        /// Once, over the app, for an install with no command set.
        case update
        /// From the Help menu.
        case replay

        var telemetry: WelcomeMode {
            switch self {
            case .firstRun: return .firstRun
            case .update: return .update
            case .replay: return .replay
            }
        }
    }

    /// What is stored under `stateKey`.
    enum Stored: String {
        /// A first run that has not ended: the next launch opens it again.
        case firstRun = "first_run"
        /// The once-after-update welcome, not shown or not ended yet.
        case update
        /// Finished, skipped or closed. Never by itself again.
        case done
    }

    static let stateKey = "welcome.state"
    static let pageKey = "welcome.page"
    static let forceVariable = "WORTEL_WELCOME"

    /// What this launch does. `stored` is the key's value; `hasTraces` is
    /// whether anything of an earlier Wortel is on this Mac; `commandSet`
    /// whether new sessions start a command; `ownDataFolder` whether this copy
    /// runs on a data folder of its own; `forced` whether `WORTEL_WELCOME=1`.
    /// nil: no welcome.
    static func decide(stored: Stored?, hasTraces: Bool, commandSet: Bool,
                       ownDataFolder: Bool, forced: Bool) -> Mode? {
        guard !ownDataFolder || forced else { return nil }
        switch stored {
        case .firstRun: return .firstRun
        case .update: return commandSet ? nil : .update
        case .done: return nil
        case nil:
            if !hasTraces { return .firstRun }
            return commandSet ? nil : .update
        }
    }

    /// What to store for `decide`'s answer, when it changed: a launch that
    /// meets no welcome records that it never will.
    static func stored(for mode: Mode?) -> Stored {
        switch mode {
        case .firstRun: return .firstRun
        case .update: return .update
        case .replay, nil: return .done
        }
    }

    /// The pages this welcome shows, in order. The voice page only on a Mac
    /// that is offered the voice (`VoiceSetupRules.isOffered`: macOS 26 and
    /// Apple silicon). The last page, `.folder`, is notifications now: the
    /// start folder moved to page 1 (2026-12-16), whose row is left out when
    /// the app was opened with a folder. The case keeps its name for the
    /// telemetry it reports and the page saved half way.
    static func pages(voiceOffered: Bool) -> [Page] {
        Page.allCases.filter { $0 != .voice || voiceOffered }
    }

    /// The page to open on: the one left half way, if it is still shown,
    /// else the next one after it, else the first.
    static func resume(at saved: Page?, in pages: [Page]) -> Page {
        guard let saved, let first = pages.first else { return pages.first ?? .welcome }
        return pages.first { $0 >= saved } ?? pages.last ?? first
    }

    // ---- the launch ------------------------------------------------------------

    /// This launch's welcome, settled in `main.swift`. nil: none.
    nonisolated(unsafe) private(set) static var launchMode: Mode?

    /// The files an earlier Wortel leaves in its data folder.
    static let traceFiles = ["sessions.json", "archived-sessions.json", "windows.json"]
    /// The defaults keys an earlier Wortel leaves.
    static let traceKeys = [
        "WortelLastRunVersion", "TelemetryInstallID", "TelemetryNoticeShown", "WortelFolderRoots",
        "setup.agentSeen", "sessions.newSessionCommand", AgentSkill.Destination.claude.writtenKey,
    ]

    /// Read the rule for this launch, before the app delegate is made and
    /// before anything writes the files and keys it reads, and store what it
    /// decided. Must run before `InheritedEnvironment.apply()`, which clears
    /// `WORTEL_WELCOME`.
    static func settle(defaults: UserDefaults = .standard,
                       environment: [String: String] = ProcessInfo.processInfo.environment,
                       fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) {
        let forced = environment[forceVariable] == "1"
        let ownDataFolder = DataDirectory.custom != nil
        guard !ownDataFolder || forced else { return }
        let stored = defaults.string(forKey: stateKey).flatMap(Stored.init(rawValue:))
        let hasTraces = traceFiles.contains { fileExists(DataDirectory.file($0).path) }
            || traceKeys.contains { defaults.object(forKey: $0) != nil }
        let command = defaults.string(forKey: "sessions.newSessionCommand") ?? ""
        let commandSet = !command.trimmingCharacters(in: .whitespaces).isEmpty
        let mode = decide(stored: stored, hasTraces: hasTraces, commandSet: commandSet,
                          ownDataFolder: ownDataFolder, forced: forced)
        let now = Self.stored(for: mode)
        if now != stored { defaults.set(now.rawValue, forKey: stateKey) }
        if mode == .firstRun, defaults.object(forKey: AgentSkill.Destination.claude.allowedKey) == nil {
            // Offered in the Setup popover, so not written at launch before
            // the person has said yes there.
            defaults.set(false, forKey: AgentSkill.Destination.claude.allowedKey)
        }
        launchMode = mode
    }

    /// The welcome ended, by finishing or by being skipped or closed. Never
    /// again by itself.
    static func markDone(defaults: UserDefaults = .standard) {
        defaults.set(Stored.done.rawValue, forKey: stateKey)
        defaults.removeObject(forKey: pageKey)
        launchMode = nil
    }

    /// The page on screen, kept so a quit half way comes back to it.
    static func save(page: Page, defaults: UserDefaults = .standard) {
        defaults.set(page.rawValue, forKey: pageKey)
    }

    static func savedPage(defaults: UserDefaults = .standard) -> Page? {
        (defaults.object(forKey: pageKey) as? Int).flatMap(Page.init(rawValue:))
    }
}
