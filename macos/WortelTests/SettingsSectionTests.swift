import XCTest

/// Which sections the Settings window's sidebar shows on a build, where it
/// opens, and where an arrow key goes. Each is wrong without a sound: a
/// Voice row on a Mac without the call that opens an empty page, or a window that
/// forgets where it was.
final class SettingsSectionTests: XCTestCase {
    func testAMacWithoutTheCallShowsEveryPageButItsTwo() {
        XCTAssertEqual(SettingsSection.shown(hasVoice: false),
                       [.general, .appearance, .sessions, .agents, .privacy, .updates, .about])
    }

    func testABuildWithTheCallShowsVoiceAndItsModelsAfterAgents() {
        XCTAssertEqual(SettingsSection.shown(hasVoice: true),
                       [.general, .appearance, .sessions, .agents, .voice, .models, .privacy, .updates, .about])
    }

    func testThePagesComeInFourGroupsInOrder() {
        let groups = SettingsSection.shown(hasVoice: true).map(\.group)
        XCTAssertEqual(groups, groups.sorted())
        XCTAssertEqual(Set(groups), [0, 1, 2, 3])
        XCTAssertEqual(SettingsSection.voice.group, SettingsSection.models.group)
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
        XCTAssertEqual(SettingsSection.appearance.moved(by: 1, in: shown), .sessions)
        XCTAssertEqual(SettingsSection.about.moved(by: 1, in: shown), .about)
    }

    func testTheArrowsStepOverASectionTheBuildLacks() {
        XCTAssertEqual(SettingsSection.agents.moved(by: 1, in: SettingsSection.shown(hasVoice: true)), .voice)
        XCTAssertEqual(SettingsSection.agents.moved(by: 1, in: SettingsSection.shown(hasVoice: false)), .privacy)
    }

    func testEverySectionHasANameAndAGlyph() {
        for section in SettingsSection.allCases {
            XCTAssertFalse(section.title.isEmpty)
            XCTAssertFalse(section.symbol.isEmpty)
        }
    }
}
