import XCTest

/// Settings ▸ Start folder: where a session at Home starts. A wrong answer
/// here is every new session in the wrong place, or a setting that looks
/// lost because a disk was away.
final class StartFolderTests: XCTestCase {
    private let home = "/Users/someone"

    private func there(_ folders: String...) -> (String) -> Bool {
        { folders.contains($0) }
    }

    // MARK: - What is stored

    func testAFolderIsStoredTidy() {
        XCTAssertEqual(StartFolder.stored(for: home + "/Sites", home: home), home + "/Sites")
        XCTAssertEqual(StartFolder.stored(for: home + "/Sites/", home: home), home + "/Sites")
        XCTAssertEqual(StartFolder.stored(for: home + "/Sites/shop/..", home: home), home + "/Sites")
        XCTAssertEqual(StartFolder.stored(for: "  /Volumes/Work/code\n", home: home), "/Volumes/Work/code")
    }

    func testTheHomeFolderItselfIsNothingStored() {
        XCTAssertEqual(StartFolder.stored(for: home, home: home), "")
        XCTAssertEqual(StartFolder.stored(for: home + "/", home: home), "")
        XCTAssertEqual(StartFolder.stored(for: "", home: home), "")
    }

    func testWhatIsNoAbsolutePathIsNothingStored() {
        XCTAssertEqual(StartFolder.stored(for: "Sites", home: home), "")
        XCTAssertEqual(StartFolder.stored(for: "./Sites", home: home), "")
    }

    func testATildeIsTheRealHomeFolder() {
        XCTAssertEqual(StartFolder.stored(for: "~/Sites"), NSHomeDirectory() + "/Sites")
        XCTAssertEqual(StartFolder.stored(for: "~"), "")
    }

    // MARK: - What is in effect

    func testLeftAloneItIsHome() {
        XCTAssertNil(StartFolder.custom(stored: "", home: home, isDirectory: there()))
        XCTAssertFalse(StartFolder.isMissing(stored: "", home: home, isDirectory: there()))
    }

    func testAFolderThatIsThereIsTheStartFolder() {
        let sites = home + "/Sites"
        XCTAssertEqual(StartFolder.custom(stored: sites, home: home, isDirectory: there(sites)), sites)
        XCTAssertFalse(StartFolder.isMissing(stored: sites, home: home, isDirectory: there(sites)))
    }

    /// An unmounted disk, a renamed folder: home meanwhile, and Settings
    /// says so. The choice is kept for when it is back.
    func testAFolderThatIsGoneFallsBackToHomeAndIsSaidToBeMissing() {
        let work = "/Volumes/Work/code"
        XCTAssertNil(StartFolder.custom(stored: work, home: home, isDirectory: there()))
        XCTAssertTrue(StartFolder.isMissing(stored: work, home: home, isDirectory: there()))
    }

    func testAFileIsNoStartFolder() throws {
        let file = NSTemporaryDirectory() + "startfolder-\(UUID().uuidString)"
        try "x".write(toFile: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(atPath: file) }
        XCTAssertNil(StartFolder.custom(stored: file, home: home))
        XCTAssertTrue(StartFolder.isMissing(stored: file, home: home))
    }

    // MARK: - Beside another session

    func testLeftAtHomeASessionStartsWhereTheOneBesideItWasBorn() {
        XCTAssertNil(StartFolder.standingIn(for: nil, custom: nil, home: home))
        XCTAssertEqual(StartFolder.standingIn(for: home, custom: nil, home: home), home)
        XCTAssertEqual(StartFolder.standingIn(for: home + "/Sites/shop", custom: nil, home: home),
                       home + "/Sites/shop")
    }

    /// The session from before the setting was born at home. ⌘N beside it
    /// must not look as if the setting did nothing.
    func testWithAStartFolderNothingAndHomeGiveWayToIt() {
        let sites = home + "/Sites"
        XCTAssertEqual(StartFolder.standingIn(for: nil, custom: sites, home: home), sites)
        XCTAssertEqual(StartFolder.standingIn(for: home, custom: sites, home: home), sites)
        XCTAssertEqual(StartFolder.standingIn(for: home + "/", custom: sites, home: home), sites)
    }

    func testWithAStartFolderAnyOtherPlaceIsKept() {
        let sites = home + "/Sites"
        XCTAssertEqual(StartFolder.standingIn(for: home + "/Developer/app", custom: sites, home: home),
                       home + "/Developer/app")
        XCTAssertEqual(StartFolder.standingIn(for: sites + "/shop", custom: sites, home: home), sites + "/shop")
    }

    // MARK: - A place to start from, not a project

    /// A session born in the start folder follows its shell for a worktree,
    /// as one born at home does (`SessionManager.branchSource`).
    func testTheStartFolderIsBornAtHomeLikeHomeIs() {
        let sites = home + "/Sites"
        XCTAssertTrue(StartFolder.isHome(home, custom: nil, home: home))
        XCTAssertTrue(StartFolder.isHome(home, custom: sites, home: home))
        XCTAssertTrue(StartFolder.isHome(sites, custom: sites, home: home))
        XCTAssertFalse(StartFolder.isHome(sites, custom: nil, home: home), "no start folder set: a project")
        XCTAssertFalse(StartFolder.isHome(sites + "/shop", custom: sites, home: home), "inside it is a project")
    }

    /// Where a bare folder's root is guessed from: the start folder says
    /// nothing, what is inside it does.
    func testTheStartFolderItselfDoesNotVoteForAFolderRoot() {
        let sites = home + "/Sites"
        XCTAssertEqual(StartFolder.voting([sites, sites], custom: sites), [])
        XCTAssertEqual(StartFolder.voting([sites, sites + "/shop"], custom: sites), [sites + "/shop"])
        XCTAssertEqual(StartFolder.voting([sites, sites + "/shop"], custom: nil), [sites, sites + "/shop"])
    }

    // MARK: - What the welcome offers

    func testTheWelcomeOffersTheFolderTheProjectIsKeptIn() {
        XCTAssertEqual(StartFolder.offer(forProject: home + "/Sites/shop", home: home, chatRoot: home + "/Wortel"),
                       home + "/Sites")
        XCTAssertEqual(StartFolder.offer(forProject: home + "/Developer/work/api/", home: home,
                                         chatRoot: home + "/Wortel"),
                       home + "/Developer/work")
    }

    /// A project kept in the home folder: sessions start there already.
    func testAProjectInTheHomeFolderOffersNothing() {
        XCTAssertNil(StartFolder.offer(forProject: home + "/shop", home: home, chatRoot: home + "/Wortel"))
        XCTAssertNil(StartFolder.offer(forProject: home, home: home, chatRoot: home + "/Wortel"))
        XCTAssertNil(StartFolder.offer(forProject: "/Users/shared-project", home: home, chatRoot: home + "/Wortel"))
        XCTAssertNil(StartFolder.offer(forProject: "/", home: home, chatRoot: home + "/Wortel"))
    }

    /// Every new session would stand in a folder macOS asks about.
    func testAFolderMacOSGuardsIsNeverOffered() {
        for guarded in ["Documents", "Desktop", "Downloads"] {
            XCTAssertNil(StartFolder.offer(forProject: "\(home)/\(guarded)/shop", home: home,
                                           chatRoot: home + "/Wortel"), guarded)
            XCTAssertNil(StartFolder.offer(forProject: "\(home)/\(guarded)/Projects/shop", home: home,
                                           chatRoot: home + "/Wortel"), guarded)
        }
    }

    func testNoPlaceToStartIsNeverOffered() {
        let chats = home + "/Wortel"
        XCTAssertNil(StartFolder.offer(forProject: chats + "/2026-12-05", home: home, chatRoot: chats),
                     "the agents' own folders")
        XCTAssertNil(StartFolder.offer(forProject: home + "/.config/nvim", home: home, chatRoot: chats),
                     "a hidden folder")
        XCTAssertNil(StartFolder.offer(forProject: "/tmp/scratch/shop", home: home, chatRoot: chats),
                     "a temporary folder")
        XCTAssertNil(StartFolder.offer(forProject: "/Volumes/Work/shop", home: home, chatRoot: chats),
                     "another disk, which may be away tomorrow")
    }

    // MARK: - Words

    func testItIsShownByItsNameAndHomeByThatWord() {
        XCTAssertEqual(StartFolder.name(stored: ""), "Home")
        XCTAssertEqual(StartFolder.name(stored: home + "/Sites"), "Sites")
    }

    func testAPathIsShownUnderTheTilde() {
        XCTAssertEqual(StartFolder.display(home + "/Sites", home: home), "~/Sites")
        XCTAssertEqual(StartFolder.display(home, home: home), "~")
        XCTAssertEqual(StartFolder.display("/Volumes/Work", home: home), "/Volumes/Work")
        XCTAssertEqual(StartFolder.display(home + "-old/Sites", home: home), home + "-old/Sites")
    }
}
