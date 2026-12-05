import XCTest

/// Who meets the welcome, which pages it shows, and the folders its last page
/// offers. A wrong answer hides the app from a new person, puts five pages in
/// front of someone who has used Wortel for a month, or asks macOS for access
/// to Documents in the middle of it.
final class WelcomeTests: XCTestCase {
    // ---- who meets it ----------------------------------------------------------

    func testANewInstallMeetsItAtFirstLaunch() {
        XCTAssertEqual(Welcome.decide(stored: nil, hasTraces: false, commandSet: false,
                                      ownDataFolder: false, forced: false), .firstRun)
    }

    /// Quit half way: the files a quit writes are traces, and must not turn a
    /// first run into "used Wortel before".
    func testAFirstRunQuitHalfWayComesBack() {
        XCTAssertEqual(Welcome.decide(stored: .firstRun, hasTraces: true, commandSet: false,
                                      ownDataFolder: false, forced: false), .firstRun)
    }

    func testAnInstallWithNoCommandMeetsItOnce() {
        XCTAssertEqual(Welcome.decide(stored: nil, hasTraces: true, commandSet: false,
                                      ownDataFolder: false, forced: false), .update)
        XCTAssertEqual(Welcome.decide(stored: .update, hasTraces: true, commandSet: false,
                                      ownDataFolder: false, forced: false), .update)
        XCTAssertNil(Welcome.decide(stored: .done, hasTraces: true, commandSet: false,
                                    ownDataFolder: false, forced: false))
    }

    /// Someone who set a command has found what the welcome is for.
    func testAnInstallWithACommandNeverMeetsIt() {
        XCTAssertNil(Welcome.decide(stored: nil, hasTraces: true, commandSet: true,
                                    ownDataFolder: false, forced: false))
        XCTAssertNil(Welcome.decide(stored: .update, hasTraces: true, commandSet: true,
                                    ownDataFolder: false, forced: false),
                     "a command set in Settings before the once-after-update welcome was shown")
        XCTAssertEqual(Welcome.stored(for: nil), .done)
    }

    /// Test copies and every script's copy never meet it unless asked to.
    func testACopyOnItsOwnFolderMeetsItOnlyWhenForced() {
        XCTAssertNil(Welcome.decide(stored: nil, hasTraces: false, commandSet: false,
                                    ownDataFolder: true, forced: false))
        XCTAssertEqual(Welcome.decide(stored: nil, hasTraces: false, commandSet: false,
                                      ownDataFolder: true, forced: true), .firstRun)
        XCTAssertNil(Welcome.decide(stored: .done, hasTraces: false, commandSet: false,
                                    ownDataFolder: true, forced: true),
                     "forced applies the rule, it does not repeat a welcome that ended")
    }

    // ---- which pages -----------------------------------------------------------

    func testAllFivePagesByDefault() {
        XCTAssertEqual(Welcome.pages(openedWithFolder: false, skillInstalled: false, terminalWithoutAgent: false),
                       Welcome.Page.allCases)
    }

    func testPagesLeftOut() {
        XCTAssertEqual(Welcome.pages(openedWithFolder: true, skillInstalled: false, terminalWithoutAgent: false),
                       [.welcome, .agent, .notifications, .skill])
        XCTAssertEqual(Welcome.pages(openedWithFolder: false, skillInstalled: true, terminalWithoutAgent: false),
                       [.welcome, .agent, .notifications, .folder])
        XCTAssertEqual(Welcome.pages(openedWithFolder: false, skillInstalled: false, terminalWithoutAgent: true),
                       [.welcome, .agent, .notifications, .folder])
    }

    func testResumesOnThePageLeft() {
        let all = Welcome.Page.allCases
        XCTAssertEqual(Welcome.resume(at: nil, in: all), .welcome)
        XCTAssertEqual(Welcome.resume(at: .notifications, in: all), .notifications)
        XCTAssertEqual(Welcome.resume(at: .skill, in: [.welcome, .agent, .notifications, .folder]), .folder,
                       "a page left out since is passed over")
        XCTAssertEqual(Welcome.resume(at: .folder, in: [.welcome, .agent, .notifications]), .notifications)
    }

    // ---- recent folders --------------------------------------------------------

    private let home = "/Users/a"
    private let chats = "/Users/a/Wortel"

    private func entry(_ directory: String?, _ agent: PromptHistory.Agent = .claude, _ age: TimeInterval) -> PromptHistory.Entry {
        PromptHistory.Entry(text: "x", agent: agent, directory: directory,
                            date: Date(timeIntervalSince1970: 1_000_000 - age))
    }

    private func pick(_ entries: [PromptHistory.Entry], preferring: PromptHistory.Agent? = nil,
                      resolve: (String) -> String? = { $0 }, asked: ((String) -> Void)? = nil) -> [String] {
        RecentFolders.pick(from: entries, preferring: preferring, home: home, chatRoot: chats, resolve: { path in
            asked?(path)
            return resolve(path)
        })
    }

    func testNewestFirstEachOnce() {
        let folders = pick([
            entry("/Users/a/Developer/site", .claude, 30),
            entry("/Users/a/Developer/app", .claude, 10),
            entry("/Users/a/Developer/site", .claude, 5),
        ])
        XCTAssertEqual(folders, ["/Users/a/Developer/site", "/Users/a/Developer/app"])
    }

    func testTheChosenAgentsFoldersFirst() {
        let folders = pick([
            entry("/Users/a/Developer/codex-one", .codex, 50),
            entry("/Users/a/Developer/claude-one", .claude, 1),
        ], preferring: .codex)
        XCTAssertEqual(folders.first, "/Users/a/Developer/codex-one")
    }

    /// A worktree or a subfolder is its repository, so one project is one
    /// row however many places an agent ran in it.
    func testWorktreesAndSubfoldersAreTheirRepository() {
        let folders = pick([
            entry("/Users/a/.wortel/worktrees/app/quiet-lake", .claude, 1),
            entry("/Users/a/Developer/app/web", .claude, 2),
        ], resolve: { _ in "/Users/a/Developer/app" })
        XCTAssertEqual(folders, ["/Users/a/Developer/app"])
    }

    func testNoPlaceToBeginIsLeftOut() {
        let folders = pick([
            entry("/Users/a", .claude, 1),
            entry("/Users", .claude, 2),
            entry("/Users/a/Wortel/2026-12-04/1", .claude, 3),
            entry("/private/tmp/x", .claude, 4),
            entry("/tmp", .claude, 5),
            entry(nil, .codex, 6),
            entry("/Users/a/Library/Mobile Documents/x", .claude, 7),
            entry("/Users/a/.config/rex", .claude, 8),
            entry("/Users/a/Developer/.hidden/x", .claude, 9),
        ])
        XCTAssertEqual(folders, [])
    }

    /// ~/Wortel is left out even when the chats are elsewhere (a copy's).
    func testWortelsOwnFolderIsLeftOutWhereverTheChatsAre() {
        let folders = RecentFolders.pick(from: [entry("/Users/a/Wortel/2026-12-04/1", .claude, 1)],
                                         preferring: nil, home: home, chatRoot: "/tmp/copy/chats",
                                         resolve: { $0 })
        XCTAssertEqual(folders, [])
    }

    func testAFolderThatIsGoneIsLeftOut() {
        XCTAssertEqual(pick([entry("/Users/a/Developer/gone", .claude, 1)], resolve: { _ in nil }), [])
    }

    /// Documents, Desktop and Downloads are listed without being looked at.
    func testGuardedFoldersAreNeverLookedAt() {
        var asked: [String] = []
        let folders = pick([
            entry("/Users/a/Documents/thesis", .claude, 1),
            entry("/Users/a/Desktop/demo", .claude, 2),
            entry("/Users/a/Downloads/x", .claude, 3),
            entry("/Users/a/Developer/app", .claude, 4),
        ], asked: { asked.append($0) })
        XCTAssertEqual(folders.count, 4)
        XCTAssertEqual(asked, ["/Users/a/Developer/app"])
    }

    func testAtMostFive() {
        let entries = (0..<9).map { entry("/Users/a/Developer/p\($0)", .claude, TimeInterval($0)) }
        XCTAssertEqual(pick(entries).count, 5)
    }

    func testAgentForACommand() {
        XCTAssertEqual(RecentFolders.agent(for: "claude --model opus"), .claude)
        XCTAssertEqual(RecentFolders.agent(for: "codex"), .codex)
        XCTAssertNil(RecentFolders.agent(for: "gemini"))
        XCTAssertNil(RecentFolders.agent(for: nil))
    }

    /// A worktree of a repository in Documents is told from its pointer, so
    /// reading the list never reaches into Documents.
    func testAGuardedRepositoryIsToldFromTheWorktreesPointer() {
        let home = "/Users/someone"
        let files = ["\(home)/.wortel/worktrees/app/x/.git": "gitdir: \(home)/Documents/app/.git/worktrees/x\n",
                     "\(home)/.wortel/worktrees/site/y/.git": "gitdir: \(home)/Developer/site/.git/worktrees/y\n"]
        func repository(_ path: String) -> String? {
            RecentFolders.guardedRepository(of: path, home: home, pointer: { files[$0] })
        }
        XCTAssertEqual(repository("\(home)/.wortel/worktrees/app/x"), "\(home)/Documents/app")
        XCTAssertEqual(repository("\(home)/.wortel/worktrees/app/x/src"), "\(home)/Documents/app")
        XCTAssertNil(repository("\(home)/.wortel/worktrees/site/y"))
        XCTAssertNil(repository("\(home)/Developer/plain"))
    }
}
