import XCTest

/// Which sections the Settings window's sidebar shows on a build, where it
/// opens, and where an arrow key goes. Each is wrong without a sound: a
/// Voice row in a release that opens an empty page, or a window that
/// forgets where it was.
final class SettingsSectionTests: XCTestCase {
    func testAReleaseShowsGeneralAppearanceAndUpdates() {
        XCTAssertEqual(SettingsSection.shown(hasVoice: false), [.general, .appearance, .updates])
    }

    func testABuildWithTheCallShowsVoiceBeforeUpdates() {
        XCTAssertEqual(SettingsSection.shown(hasVoice: true), [.general, .appearance, .voice, .updates])
    }

    func testItOpensOnTheSectionLastUsed() {
        let shown = SettingsSection.shown(hasVoice: true)
        XCTAssertEqual(SettingsSection.opening(stored: "voice", shown: shown), .voice)
        XCTAssertEqual(SettingsSection.opening(stored: "updates", shown: shown), .updates)
    }

    func testWithNoneOrOneThisBuildLacksItOpensOnGeneral() {
        let release = SettingsSection.shown(hasVoice: false)
        XCTAssertEqual(SettingsSection.opening(stored: nil, shown: release), .general)
        XCTAssertEqual(SettingsSection.opening(stored: "voice", shown: release), .general)
        XCTAssertEqual(SettingsSection.opening(stored: "keyboard", shown: release), .general)
    }

    func testTheArrowsStopAtEitherEnd() {
        let shown = SettingsSection.shown(hasVoice: false)
        XCTAssertEqual(SettingsSection.general.moved(by: -1, in: shown), .general)
        XCTAssertEqual(SettingsSection.general.moved(by: 1, in: shown), .appearance)
        XCTAssertEqual(SettingsSection.appearance.moved(by: 1, in: shown), .updates)
        XCTAssertEqual(SettingsSection.updates.moved(by: 1, in: shown), .updates)
    }

    func testTheArrowsStepOverASectionTheBuildLacks() {
        XCTAssertEqual(SettingsSection.appearance.moved(by: 1, in: SettingsSection.shown(hasVoice: true)), .voice)
        XCTAssertEqual(SettingsSection.appearance.moved(by: 1, in: SettingsSection.shown(hasVoice: false)), .updates)
    }

    func testEverySectionHasANameAndAGlyph() {
        for section in SettingsSection.allCases {
            XCTAssertFalse(section.title.isEmpty)
            XCTAssertFalse(section.symbol.isEmpty)
        }
    }
}
