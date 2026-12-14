import XCTest

/// Which sections the Settings window's sidebar shows on a build, where it
/// opens, and where an arrow key goes. Each is wrong without a sound: a
/// Voice row on a Mac without the call that opens an empty page, or a window that
/// forgets where it was.
final class SettingsSectionTests: XCTestCase {
    func testAMacWithoutTheCallShowsEveryPageButItsTwo() {
        XCTAssertEqual(SettingsSection.shown(hasVoice: false),
                       [.general, .appearance, .privacy, .updates])
    }

    func testABuildWithTheCallShowsVoiceAndItsModelsAfterAppearance() {
        XCTAssertEqual(SettingsSection.shown(hasVoice: true),
                       [.general, .appearance, .voice, .models, .privacy, .updates])
    }

    func testThePagesComeInThreeGroupsInOrder() {
        let groups = SettingsSection.shown(hasVoice: true).map(\.group)
        XCTAssertEqual(groups, groups.sorted())
        XCTAssertEqual(Set(groups), [0, 1, 2])
        XCTAssertEqual(SettingsSection.voice.group, SettingsSection.models.group)
    }

    func testAPageFoldedIntoAnotherOpensWhereItsRowsAreNow() {
        let shown = SettingsSection.shown(hasVoice: true)
        XCTAssertEqual(SettingsSection.opening(stored: "sessions", shown: shown), .general)
        XCTAssertEqual(SettingsSection.opening(stored: "agents", shown: shown), .general)
        XCTAssertEqual(SettingsSection.opening(stored: "about", shown: shown), .updates)
    }

    func testItOpensOnTheSectionLastUsed() {
        let shown = SettingsSection.shown(hasVoice: true)
        XCTAssertEqual(SettingsSection.opening(stored: "voice", shown: shown), .voice)
        XCTAssertEqual(SettingsSection.opening(stored: "updates", shown: shown), .updates)
    }

    func testWithNoneOrOneThisBuildLacksItOpensOnGeneral() {
        let older = SettingsSection.shown(hasVoice: false)
        XCTAssertEqual(SettingsSection.opening(stored: nil, shown: older), .general)
        XCTAssertEqual(SettingsSection.opening(stored: "voice", shown: older), .general)
        XCTAssertEqual(SettingsSection.opening(stored: "keyboard", shown: older), .general)
    }

    func testTheArrowsStopAtEitherEnd() {
        let shown = SettingsSection.shown(hasVoice: false)
        XCTAssertEqual(SettingsSection.general.moved(by: -1, in: shown), .general)
        XCTAssertEqual(SettingsSection.general.moved(by: 1, in: shown), .appearance)
        XCTAssertEqual(SettingsSection.appearance.moved(by: 1, in: shown), .privacy)
        XCTAssertEqual(SettingsSection.updates.moved(by: 1, in: shown), .updates)
    }

    func testTheArrowsStepOverASectionTheBuildLacks() {
        XCTAssertEqual(SettingsSection.appearance.moved(by: 1, in: SettingsSection.shown(hasVoice: true)), .voice)
        XCTAssertEqual(SettingsSection.appearance.moved(by: 1, in: SettingsSection.shown(hasVoice: false)), .privacy)
    }

    func testEverySectionHasANameAndAGlyph() {
        for section in SettingsSection.allCases {
            XCTAssertFalse(section.title.isEmpty)
            XCTAssertFalse(section.symbol.isEmpty)
        }
    }
}
