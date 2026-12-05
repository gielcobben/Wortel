import XCTest

/// The Settings window's stored rows. Small, but each default is a promise:
/// a key nobody has written must read as the behaviour before there was a
/// switch, or an update changes the app under someone who touched nothing.
@MainActor
final class AppSettingsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUp() {
        super.setUp()
        suite = "AppSettingsTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        defaults = nil
        super.tearDown()
    }

    func testEverySidebarRowShowsUntilHidden() {
        XCTAssertTrue(AppSettings(defaults: defaults).hiddenSidebarRows.isEmpty)
    }

    func testAHiddenSidebarRowStaysHiddenAndAnUnknownOneIsLeftOut() {
        let settings = AppSettings(defaults: defaults)
        settings.hiddenSidebarRows = [.openFolder, .settings]
        XCTAssertEqual(AppSettings(defaults: defaults).hiddenSidebarRows, [.openFolder, .settings])

        // A row some later build added, which this one doesn't have.
        defaults.set(["search", "projects"], forKey: AppSettings.hiddenSidebarRowsKey)
        XCTAssertEqual(AppSettings(defaults: defaults).hiddenSidebarRows, [.search])
    }

    func testNothingWrittenIsTheAppAsItWas() {
        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.showsCommitBox, "the commit box was always there")
        XCTAssertFalse(settings.opensServersInDefaultBrowser, "servers opened in a tab")
    }

    func testAChoiceIsRememberedByTheNextLaunch() {
        let settings = AppSettings(defaults: defaults)
        settings.showsCommitBox = false
        settings.opensServersInDefaultBrowser = true

        let relaunched = AppSettings(defaults: defaults)
        XCTAssertFalse(relaunched.showsCommitBox)
        XCTAssertTrue(relaunched.opensServersInDefaultBrowser)
    }

    func testTheServersSwitchIsOnUntilSomeoneChoosesTheBrowser() {
        let settings = AppSettings(defaults: defaults)
        XCTAssertTrue(settings.opensServersInApp, "nothing written is a tab in the app")

        settings.opensServersInApp = false
        XCTAssertTrue(settings.opensServersInDefaultBrowser)
        XCTAssertTrue(AppSettings(defaults: defaults).opensServersInDefaultBrowser)

        settings.opensServersInApp = true
        XCTAssertFalse(AppSettings(defaults: defaults).opensServersInDefaultBrowser)
    }

    func testTurningTheCommitBoxBackOnIsRememberedToo() {
        let settings = AppSettings(defaults: defaults)
        settings.showsCommitBox = false
        settings.showsCommitBox = true
        XCTAssertTrue(AppSettings(defaults: defaults).showsCommitBox)
    }

    func testAppearanceFollowsTheMacUntilChosen() {
        XCTAssertEqual(AppSettings(defaults: defaults).appearance, .system)
    }

    func testAnAppearanceChosenIsRememberedAndApplied() {
        let settings = AppSettings(defaults: defaults)
        var applied = 0
        settings.onAppearanceChange = { applied += 1 }
        settings.appearance = .dark
        settings.appearance = .dark
        XCTAssertEqual(applied, 1, "picking the one already chosen changes nothing")
        XCTAssertEqual(AppSettings(defaults: defaults).appearance, .dark)
    }

    /// A value a later build wrote, read by this one.
    func testAnAppearanceThisBuildDoesNotKnowIsTheMacs() {
        defaults.set("sepia", forKey: AppSettings.appearanceKey)
        XCTAssertEqual(AppSettings(defaults: defaults).appearance, .system)
    }

    /// The View menu's checkmark wrote this key before there was a window.
    func testTheServersChoiceMadeInTheOldMenuCarriesOver() {
        defaults.set(true, forKey: "browser.opensServersInDefaultBrowser")
        XCTAssertTrue(AppSettings(defaults: defaults).opensServersInDefaultBrowser)
    }

    // MARK: - New sessions start with

    func testNewSessionsStartAsATerminalUntilSomeoneSaysOtherwise() {
        let settings = AppSettings(defaults: defaults)
        XCTAssertEqual(settings.newSessionCommand, "")
        XCTAssertFalse(settings.startsSessionsWithCommand)
    }

    func testTheCommandIsKeptTrimmedAndRemembered() {
        let settings = AppSettings(defaults: defaults)
        settings.newSessionCommand = "  claude --model opus "
        XCTAssertEqual(settings.newSessionCommand, "claude --model opus")
        XCTAssertTrue(settings.startsSessionsWithCommand)
        XCTAssertEqual(AppSettings(defaults: defaults).newSessionCommand, "claude --model opus")
    }

    /// The Session menu's New Terminal comes and goes on this.
    func testTheMenuIsToldOncePerRealChange() {
        let settings = AppSettings(defaults: defaults)
        var told = 0
        settings.onNewSessionCommandChange = { told += 1 }
        settings.newSessionCommand = "claude"
        settings.newSessionCommand = "claude"
        settings.newSessionCommand = " claude "
        XCTAssertEqual(told, 1)
        settings.newSessionCommand = ""
        XCTAssertEqual(told, 2)
        XCTAssertFalse(settings.startsSessionsWithCommand)
    }

    // MARK: - Start folder

    func testSessionsStartAtHomeUntilSomeoneSaysOtherwise() {
        XCTAssertEqual(AppSettings(defaults: defaults).startFolder, "")
        XCTAssertNil(defaults.object(forKey: AppSettings.startFolderKey))
    }

    func testAStartFolderIsKeptTidyAndRemembered() {
        let settings = AppSettings(defaults: defaults)
        settings.setStartFolder("/Volumes/Work/code/")
        XCTAssertEqual(settings.startFolder, "/Volumes/Work/code")
        XCTAssertEqual(AppSettings(defaults: defaults).startFolder, "/Volumes/Work/code")
    }

    /// Back to Home leaves nothing behind, as if it was never set.
    func testHomeAgainRemovesTheKey() {
        let settings = AppSettings(defaults: defaults)
        settings.setStartFolder("/Volumes/Work/code")
        settings.setStartFolder(nil)
        XCTAssertEqual(settings.startFolder, "")
        XCTAssertNil(defaults.object(forKey: AppSettings.startFolderKey))

        settings.setStartFolder("/Volumes/Work/code")
        settings.setStartFolder(NSHomeDirectory())
        XCTAssertEqual(settings.startFolder, "", "choosing the home folder is choosing Home")
        XCTAssertNil(defaults.object(forKey: AppSettings.startFolderKey))
    }

    /// A value written by hand, or by a build that kept it differently.
    func testAStoredValueThatIsNoPathReadsAsHome() {
        defaults.set("Sites", forKey: AppSettings.startFolderKey)
        XCTAssertEqual(AppSettings(defaults: defaults).startFolder, "")
    }
}
