import XCTest

/// The voice call card's language circle and the row's label beside it
/// (`VoiceText.languageBadge`, `VoiceText.labelForms`). A miss here is a card
/// that says the wrong language at a glance, or a label cut in the middle of
/// a word on the narrowest card.
final class VoiceCardLanguageTests: XCTestCase {

    /// The code in capitals, whatever the region.
    func testTheBadgeIsTheLanguagesCode() {
        XCTAssertEqual(VoiceText.languageBadge("en_US"), "EN")
        XCTAssertEqual(VoiceText.languageBadge("nl-NL"), "NL")
        XCTAssertEqual(VoiceText.languageBadge("nl"), "NL")
    }

    /// Never the region, even with two regions of one language on the Mac:
    /// "EN-US" was a capsule of its own, wider and louder than the mic
    /// beside it. The menu, the tooltip and VoiceOver tell them apart.
    func testTwoRegionsOfOneLanguageAreBothItsCode() {
        XCTAssertEqual(VoiceText.languageBadge("en_CA"), "EN")
        XCTAssertEqual(VoiceText.languageBadge("en-US"), "EN")
    }

    /// A code that isn't two letters is the code, never a name, and at most
    /// three letters, so it always fits the circle.
    func testAnUnfamiliarCodeIsTheCode() {
        XCTAssertEqual(VoiceText.languageBadge("yue_CN"), "YUE")
        XCTAssertEqual(VoiceText.languageBadge("fil_PH"), "FIL")
        XCTAssertEqual(VoiceText.languageBadge("zzzz"), "ZZZ")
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
