import XCTest

/// The voice call card's language pull-down and the row's label beside it
/// (`VoiceText.languageBadge`, `VoiceText.labelForms`). A miss here is a card
/// that says the wrong language at a glance, or a label cut in the middle of
/// a word on the narrowest card.
final class VoiceCardLanguageTests: XCTestCase {

    private let names = ["yue": "Cantonese", "fil": "Filipino", "haw": "Hawaiian", "zzz": "A Language With A Long Name"]
    private func short(_ id: String) -> String { names[VoiceText.languageCode(id)] ?? id }

    /// Two letters, whatever the region, while the menu has only one region
    /// of that language.
    func testTheBadgeIsTheLanguagesCode() {
        XCTAssertEqual(VoiceText.languageBadge("en_US", among: ["en_US", "nl_NL"], shortName: short), "EN")
        XCTAssertEqual(VoiceText.languageBadge("nl-NL", among: ["en_US", "nl_NL"], shortName: short), "NL")
        XCTAssertEqual(VoiceText.languageBadge("nl", among: [], shortName: short), "NL")
    }

    /// English (Canada) and English (United States) both offered: each says
    /// its region, as "EN" alone would be either.
    func testTwoRegionsOfOneLanguageSayTheirRegion() {
        let offered = ["en_CA", "en_US", "nl_NL"]
        XCTAssertEqual(VoiceText.languageBadge("en_CA", among: offered, shortName: short), "EN-CA")
        XCTAssertEqual(VoiceText.languageBadge("en-US", among: offered, shortName: short), "EN-US")
        XCTAssertEqual(VoiceText.languageBadge("nl_NL", among: offered, shortName: short), "NL")
        // A language with no region of its own says no region.
        XCTAssertEqual(VoiceText.languageBadge("en", among: offered, shortName: short), "EN")
    }

    /// A code that isn't two letters is the language's name when that is
    /// short, and the code when the name is long.
    func testAnUnfamiliarCodeIsTheShortName() {
        XCTAssertEqual(VoiceText.languageBadge("yue_CN", among: ["yue_CN"], shortName: short), "Cantonese")
        XCTAssertEqual(VoiceText.languageBadge("fil_PH", among: [], shortName: short), "Filipino")
        XCTAssertEqual(VoiceText.languageBadge("zzz", among: [], shortName: short), "ZZZ")
    }

    /// Longest first, the first sentence next, then a word fewer at a time,
    /// never ending on a word that only leads on, and never a word cut.
    func testLabelFormsGiveWayAWordAtATime() {
        XCTAssertEqual(VoiceText.labelForms("Muted. Say \u{201C}Hey Claude\u{201D} to unmute"),
                       ["Muted. Say \u{201C}Hey Claude\u{201D} to unmute", "Muted"])
        XCTAssertEqual(VoiceText.labelForms("Preparing speech recognition\u{2026}"),
                       ["Preparing speech recognition\u{2026}", "Preparing speech\u{2026}", "Preparing\u{2026}"])
        XCTAssertEqual(VoiceText.labelForms("Couldn\u{2019}t switch to Dutch"),
                       ["Couldn\u{2019}t switch to Dutch", "Couldn\u{2019}t switch\u{2026}", "Couldn\u{2019}t\u{2026}"])
        XCTAssertEqual(VoiceText.labelForms("Listening"), ["Listening"])
        for text in ["Muted. Say \u{201C}Hey Claude\u{201D} to unmute", "Waiting for you to go on", "Sending to Claude Code"] {
            let words = Set(text.replacingOccurrences(of: ".", with: "").split(separator: " ").map(String.init))
            for form in VoiceText.labelForms(text) {
                for word in form.replacingOccurrences(of: "\u{2026}", with: "").replacingOccurrences(of: ".", with: "")
                    .split(separator: " ") {
                    XCTAssertTrue(words.contains(String(word)), "\(form) cuts a word of \(text)")
                }
            }
        }
    }
}
