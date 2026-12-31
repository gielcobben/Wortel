import XCTest

/// The voice call's text rules. A miss here is heard: a pause in the middle of
/// a sentence, "asterisk" read out, or the voice repeating what was heard.
final class VoiceTextTests: XCTestCase {

    // MARK: - Pieces

    /// A sentence is a piece once the next one has begun; the unfinished one
    /// waits for more text.
    func testSentencesBecomePiecesAsTheyEnd() {
        let (pieces, rest) = VoiceText.pieces(from: "It's done. All tests pass. Want me to", isFirstOfReply: false)
        XCTAssertEqual(pieces, ["It's done.", "All tests pass."])
        XCTAssertEqual(rest, " Want me to")
    }

    /// A full stop with no space after it is part of a word: a file name or
    /// a number, not a sentence's end.
    func testFileNamesAndNumbersDoNotEndAPiece() {
        let (pieces, rest) = VoiceText.pieces(from: "I changed main.swift to use 3.5 seconds", isFirstOfReply: false)
        XCTAssertEqual(pieces, [])
        XCTAssertEqual(rest, "I changed main.swift to use 3.5 seconds")
    }

    /// "e.g. " is not a sentence's end.
    func testAbbreviationsDoNotEndAPiece() {
        let (pieces, _) = VoiceText.pieces(from: "Some files, e.g. the tests, changed. Then", isFirstOfReply: false)
        XCTAssertEqual(pieces, ["Some files, e.g. the tests, changed."])
    }

    /// The first piece of a reply may end at a comma once it has enough
    /// words, so the voice starts sooner; later pieces wait for the sentence.
    func testFirstPieceMayEndAtAComma() {
        let (first, rest) = VoiceText.pieces(from: "Sure, I'll ask Claude Code to look, and then", isFirstOfReply: true)
        XCTAssertEqual(first, ["Sure, I'll ask Claude Code to look,"])
        XCTAssertEqual(rest, " and then")
        let (later, _) = VoiceText.pieces(from: "Sure, I'll ask Claude Code to look, and then", isFirstOfReply: false)
        XCTAssertEqual(later, [])
    }

    /// A comma after one or two words is too soon for a first piece.
    func testFirstPieceNeedsEnoughWordsBeforeAComma() {
        let (pieces, _) = VoiceText.pieces(from: "Sure, that works", isFirstOfReply: true)
        XCTAssertEqual(pieces, [])
    }

    /// A closing quote or bracket after a sentence's mark is the
    /// sentence's: the next one starts after it.
    func testAClosingQuoteEndsWithItsSentence() {
        let (pieces, rest) = VoiceText.pieces(from: "He said \"stop.\" Then it ran. And", isFirstOfReply: false)
        XCTAssertEqual(pieces, ["He said \"stop.\"", "Then it ran."])
        XCTAssertEqual(rest, " And")
        let (curly, _) = VoiceText.pieces(from: "It asked \u{201C}why?\u{201D} Then it stopped. So", isFirstOfReply: false)
        XCTAssertEqual(curly, ["It asked \u{201C}why?\u{201D}", "Then it stopped."])
        let (bracket, _) = VoiceText.pieces(from: "It passed (all of it.) Then", isFirstOfReply: false)
        XCTAssertEqual(bracket, ["It passed (all of it.)"])
        // A quote with no space after it is still not an end.
        let (none, _) = VoiceText.pieces(from: "Run \"make.\"now please", isFirstOfReply: false)
        XCTAssertEqual(none, [])
    }

    /// "U.S." and "a.m." are one word, not a sentence's end.
    func testInitialismsDoNotEndAPiece() {
        let (pieces, _) = VoiceText.pieces(from: "The U.S. team starts at 9 a.m. tomorrow. Then", isFirstOfReply: false)
        XCTAssertEqual(pieces, ["The U.S. team starts at 9 a.m. tomorrow."])
        // A single letter is not an initialism.
        let (plan, _) = VoiceText.pieces(from: "Go with plan B. It is faster. And", isFirstOfReply: false)
        XCTAssertEqual(plan, ["Go with plan B.", "It is faster."])
    }

    func testALineBreakEndsAPiece() {
        let (pieces, rest) = VoiceText.pieces(from: "First line\nsecond", isFirstOfReply: false)
        XCTAssertEqual(pieces, ["First line"])
        XCTAssertEqual(rest, "second")
    }

    func testLastPieceIsWhatIsLeft() {
        XCTAssertEqual(VoiceText.lastPiece("  Done  "), "Done")
        XCTAssertNil(VoiceText.lastPiece("  \n "))
    }

    /// The sentence before a tool call ends the text with nothing after
    /// it, so it is held as unfinished: the call says it when the tool
    /// starts (`VoiceCall.speakWhatIsHeld`), as it does at a reply's end.
    func testTheSentenceBeforeAToolIsHeldUntilSaid() {
        let (pieces, rest) = VoiceText.pieces(from: "I'll ask Claude Code to run the tests.", isFirstOfReply: true)
        XCTAssertEqual(pieces, [])
        XCTAssertEqual(VoiceText.lastPiece(rest), "I'll ask Claude Code to run the tests.")
    }

    // MARK: - Speakable

    func testMarkdownIsTakenOut() {
        XCTAssertEqual(VoiceText.speakable("**Fixed** the `login` test"), "Fixed the login test")
        XCTAssertEqual(VoiceText.speakable("- First item"), "First item")
        XCTAssertEqual(VoiceText.speakable("## Summary"), "Summary")
        XCTAssertEqual(VoiceText.speakable("See [the docs](https://example.com/a) for more"), "See the docs for more")
        XCTAssertEqual(VoiceText.speakable("Open https://example.com now"), "Open now")
    }

    /// An HTML line break is never read out or shown. The mind wrote a
    /// reply of only `<br>` after a tool that acts (the owner's recorded call
    /// of 2026-12-15): alone it is no piece at all, and between sentences it
    /// ends a piece as a line does. One in a code span names the tag.
    func testLineBreakTagsAreNeitherSaidNorShown() {
        XCTAssertEqual(VoiceText.speakable("<br>"), "")
        XCTAssertEqual(VoiceText.speakable("<BR />"), "")
        XCTAssertEqual(VoiceText.speakable("Two of them<br/>both green."), "Two of them both green.")
        XCTAssertEqual(VoiceText.lineBreaks("It is the `<br>` tag."), "It is the `<br>` tag.")

        let (pieces, rest) = VoiceText.pieces(from: VoiceText.lineBreaks("I'll ask it now.<br>It is busy<br>"), isFirstOfReply: false)
        XCTAssertEqual(pieces, ["I'll ask it now.", "It is busy"])
        XCTAssertEqual(VoiceText.lastPiece(rest), nil)
        // A tag cut across two deltas is made whole by the next.
        let first = VoiceText.lineBreaks("Done.<b")
        XCTAssertEqual(first, "Done.<b")
        XCTAssertEqual(VoiceText.lineBreaks(first + "r>"), "Done.\n")
    }

    /// A dash between clauses is said as a pause, an arrow and a range as
    /// "to", and emoji not at all; a hyphen in a word stays.
    func testDashesArrowsAndEmojiAreSpeakable() {
        XCTAssertEqual(VoiceText.speakable("It passed \u{2014} all of it."), "It passed, all of it.")
        XCTAssertEqual(VoiceText.speakable("It passed\u{2014}all of it."), "It passed, all of it.")
        XCTAssertEqual(VoiceText.speakable("It passed \u{2013} all of it."), "It passed, all of it.")
        XCTAssertEqual(VoiceText.speakable("It passed - all of it."), "It passed, all of it.")
        XCTAssertEqual(VoiceText.speakable("Done \u{2014}."), "Done.")
        XCTAssertEqual(VoiceText.speakable("Pages 3\u{2013}5 changed"), "Pages 3 to 5 changed")
        XCTAssertEqual(VoiceText.speakable("main \u{2192} release"), "main to release")
        XCTAssertEqual(VoiceText.speakable("main -> release"), "main to release")
        XCTAssertEqual(VoiceText.speakable("All green \u{1F389}"), "All green")
        XCTAssertEqual(VoiceText.speakable("Shipped \u{1F680}."), "Shipped.")
        XCTAssertEqual(VoiceText.speakable("\u{2705} Tests pass"), "Tests pass")
        XCTAssertEqual(VoiceText.speakable("Nice \u{1F44D}\u{1F3FD}, and \u{2764}\u{FE0F} it"), "Nice, and it")
        XCTAssertEqual(VoiceText.speakable("A follow-up on the dry-run"), "A follow-up on the dry-run")
        XCTAssertEqual(VoiceText.speakable("Version 2 of 3, #4 and 5*2"), "Version 2 of 3, #4 and 52")
        // A dot that begins a word stays on it (review of 2026-12-12).
        XCTAssertEqual(VoiceText.speakable("Add .env to .gitignore"), "Add .env to .gitignore")
        XCTAssertEqual(VoiceText.speakable("It takes .5 s"), "It takes .5 s")
        XCTAssertEqual(VoiceText.speakable("Done , and dusted ."), "Done, and dusted.")
        // A range and an arrow in the call's language; elsewhere a hyphen
        // and a pause.
        XCTAssertEqual(VoiceText.speakable("Pages 3\u{2013}5 changed", language: "nl"), "Pages 3 tot 5 changed")
        XCTAssertEqual(VoiceText.speakable("main \u{2192} release", language: "nl"), "main naar release")
        XCTAssertEqual(VoiceText.speakable("Pages 3\u{2013}5 changed", language: "de"), "Pages 3-5 changed")
        XCTAssertEqual(VoiceText.speakable("main \u{2192} release", language: "de"), "main, release")
        // A dash with spaces between numbers is between clauses.
        XCTAssertEqual(VoiceText.speakable("Done in 2026 \u{2014} 5 more next year"), "Done in 2026, 5 more next year")
        XCTAssertEqual(VoiceText.speakable("Done in 2026 \u{2014} 5 more", language: "nl"), "Done in 2026, 5 more")
        XCTAssertEqual(VoiceText.speakable("On 2026-12-12"), "On 2026-12-12")
        XCTAssertEqual(VoiceText.speakable("Pages 3 \u{2013} 5 changed"), "Pages 3 to 5 changed")
        XCTAssertEqual(VoiceText.speakable("Pages 3 \u{2013} 5 changed", language: "nl"), "Pages 3 tot 5 changed")
    }

    // MARK: - Spelled out for Supertonic

    func testSpelledOutWritesWhatSupertonicMisreadsAsWords() {
        XCTAssertEqual(VoiceText.spelledOut("The meeting is at 9:30, and the build took 1,234 ms.", language: "en"),
                       "The meeting is at 9 30, and the build took one thousand two hundred thirty-four milliseconds.")
        XCTAssertEqual(VoiceText.spelledOut("De vergadering is om 9:30, en de build duurde 1.234 ms.", language: "nl"),
                       "De vergadering is om 9 uur 30, en de build duurde duizendtweehonderdvierendertig milliseconden.")
        XCTAssertEqual(VoiceText.spelledOut("Version 0.18.7 fixed it, e.g. the API.", language: "en"),
                       "Version 0 point 18 point 7 fixed it, for example the API.")
        XCTAssertEqual(VoiceText.spelledOut("Versie 0.18.7 loste het op, bijv. de API.", language: "nl"),
                       "Versie 0 punt 18 punt 7 loste het op, bijvoorbeeld de API.")
        XCTAssertEqual(VoiceText.spelledOut("Open main.swift and README.md at 10:00.", language: "en"),
                       "Open main dot swift and README dot md at 10 o'clock.")
        XCTAssertEqual(VoiceText.spelledOut("Om 10:00 in main.swift.", language: "nl"), "Om 10 uur in main punt swift.")
    }

    /// What reads right is left alone: decimals, sentence ends, a Dutch
    /// million, and every language without words here.
    func testSpelledOutLeavesWhatReadsRight() {
        for text in ["It took 2.5 seconds.", "Done. Next one.", "About 40% of 3 files.", "Run it at 12.", "Line 42 of 99."] {
            XCTAssertEqual(VoiceText.spelledOut(text, language: "en"), text)
        }
        XCTAssertEqual(VoiceText.spelledOut("Het duurde 2,5 seconde.", language: "nl"), "Het duurde 2,5 seconde.")
        XCTAssertEqual(VoiceText.spelledOut("Het waren 1.234.567 regels.", language: "nl"), "Het waren een miljoen tweehonderdvierendertigduizendvijfhonderdzevenenzestig regels.")
        XCTAssertEqual(VoiceText.spelledOut("It's 1.234 and 1,5.", language: "en"), "It's 1.234 and 1,5.")
        XCTAssertEqual(VoiceText.spelledOut("Um 9:30 in main.swift.", language: "de"), "Um 9:30 in main.swift.")        // Abbreviations of a letter or two a part, and digits glued to
        // letters (a name, a hash), are left to the voice (2026-12-12 review).
        for text in ["We're in the U.S. now.", "Meet at 9 a.m. tomorrow.", "She has a Ph.D. in math.",
                     "The hash is sha256, the target ES2022, the commit 7bfc9098."] {
            XCTAssertEqual(VoiceText.spelledOut(text, language: "en"), text)
        }
        XCTAssertEqual(VoiceText.spelledOut("In de v.d. map staat 7bfc9098.", language: "nl"), "In de v.d. map staat 7bfc9098.")
        XCTAssertEqual(VoiceText.spelledOut("Go to wortel.sh at 9 a.m.", language: "en"), "Go to wortel dot sh at 9 a.m.")
        XCTAssertEqual(VoiceText.spelledOut("The p95 is 120ms.", language: "en"), "The p95 is one hundred twenty milliseconds.")
    }

    // MARK: - Heard

    /// Cut back to the last whole word: a word cut in half counts as unheard.
    func testHeardEndsAtAWholeWord() {
        let piece = "The build passed and two tests were fixed."
        XCTAssertEqual(VoiceText.heard(piece, fraction: 0.5), "The build passed and")
        XCTAssertEqual(VoiceText.heard(piece, fraction: 0), "")
        XCTAssertEqual(VoiceText.heard(piece, fraction: 1), piece)
        XCTAssertEqual(VoiceText.heard(piece, fraction: 0.05), "")
    }

    func testInterruptionNoteSaysWhatWasAndWasNotSaid() {
        let note = VoiceText.interruptionNote(heard: "The build passed", unsaid: "and two tests were fixed.")
        XCTAssertTrue(note.contains("\"The build passed\""))
        XCTAssertTrue(note.contains("\"and two tests were fixed.\""))
        XCTAssertTrue(VoiceText.interruptionNote(heard: "", unsaid: "Hello").contains("before hearing any"))
        let long = VoiceText.interruptionNote(heard: "A", unsaid: String(repeating: "x", count: 1000), limit: 10)
        XCTAssertTrue(long.contains("xxxxxxxxxx\u{2026}"))
        XCTAssertFalse(long.contains(String(repeating: "x", count: 11)))
    }

    // MARK: - Taking a turn

    /// "Mm-hm" and "yeah" while the voice talks are listening, not a turn.
    func testBackchannelsDoNotTakeATurn() {
        for sound in ["mm-hm", "Yeah.", "okay", "uh huh", "", "  ", "hmm",
                      "Okay okay.", "Got it.", "I see.", "Oh.", "Right, right.", "Ja ja.", "Precies.",
                      "Oh, I see.", "Yeah, got it.", "Mm-hmm, makes sense", "Klopt.", "Ik snap het.", "Oké"] {
            XCTAssertFalse(VoiceText.takesTurn(sound), sound)
        }
        for turn in ["wait", "No, the other file", "yeah but what about the tests", "Oh no.",
                     "Yes please.", "Got it, now run them", "Right right right right", "I", "see"] {
            XCTAssertTrue(VoiceText.takesTurn(turn), turn)
        }
    }

    // MARK: - Claude Code's last message

    private func transcript(_ entries: [[String: Any]]) -> Data {
        entries.map { String(data: try! JSONSerialization.data(withJSONObject: $0), encoding: .utf8)! }
            .joined(separator: "\n").data(using: .utf8)!
    }

    private func assistant(_ blocks: [[String: Any]], sidechain: Bool = false) -> [String: Any] {
        ["type": "assistant", "isSidechain": sidechain, "message": ["content": blocks]]
    }

    /// The whole last message, not its first paragraph, and not a subagent's.
    func testLastMessageIsTheWholeOfIt() {
        let data = transcript([
            assistant([["type": "text", "text": "Earlier."]]),
            ["type": "user", "message": ["content": "do it"]],
            assistant([["type": "text", "text": "Fixed it.\n\nThe cause was a race in the keeper."]]),
            assistant([["type": "thinking", "thinking": ""]]),
            assistant([["type": "text", "text": "subagent words"]], sidechain: true),
        ])
        XCTAssertEqual(VoiceText.lastClaudeMessage(data), "Fixed it.\n\nThe cause was a race in the keeper.")
    }

    /// A question Claude Code is asking comes with its options.
    func testLastMessageCarriesAQuestionAndItsOptions() {
        let data = transcript([
            assistant([["type": "tool_use", "name": "AskUserQuestion", "input": [
                "questions": [["question": "Which branch?", "options": [["label": "main"], ["label": "dev"]]]],
            ]]]),
        ])
        XCTAssertEqual(VoiceText.lastClaudeMessage(data), "Claude Code asks: Which branch? Options: main; dev")
    }

    func testALongMessageIsCut() {
        let data = transcript([assistant([["type": "text", "text": String(repeating: "a", count: VoiceText.updateLimit + 50)]])])
        let message = VoiceText.lastClaudeMessage(data) ?? ""
        XCTAssertTrue(message.hasSuffix("(cut here: the rest is in the terminal)"))
        XCTAssertTrue(message.count < VoiceText.updateLimit + 60)
    }

    // MARK: - Echo and the end of a turn

    /// The voice's own sentence, heard back through the microphone, is echo;
    /// the user cutting in is not, even next to a few echoed words.
    func testTheVoiceHeardBackIsEcho() {
        let said = "Sure. The failing test checks how a session comes back after the keeper restarts."
        XCTAssertTrue(VoiceText.isEcho("the failing test checks how a session", of: said))
        XCTAssertTrue(VoiceText.isEcho("comes back after the keeper", of: said))
        XCTAssertFalse(VoiceText.isEcho("wait, stop", of: said))
        XCTAssertFalse(VoiceText.isEcho("keeper restarts no wait stop that", of: said))
        XCTAssertFalse(VoiceText.isEcho("anything", of: ""))
        XCTAssertFalse(VoiceText.isEcho("", of: said))
    }

    /// Words over the voice with the gate shut stop it only when they can't
    /// be its echo misheard: a short turn needs a word that stops and
    /// nothing the voice said; a longer one shares at most a third of its
    /// words with it, and no two in a row it said in a row.
    func testWordsStopTheVoiceWithoutTheGateOnlyWhenTheyAreNotItsEcho() {
        let said = "Sure. I'll ask Claude Code to run the tests now, and tell you when they pass."
        // The user's.
        XCTAssertEqual(VoiceText.ungatedStop("stop", said: said), .stops)
        // "No" could be the voice's "now" (`testAStopWordTheVoiceSaidAFormOfIsShared`).
        XCTAssertEqual(VoiceText.ungatedStop("No, wait.", said: said), .shared)
        XCTAssertEqual(VoiceText.ungatedStop("No, wait.", said: "Sure. I'll ask Claude Code to run the tests."), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("hold on", said: said), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("nee, wacht", said: said), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("actually don't do that please", said: said), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("no wait I meant the build", said: said), .stops)
        // A backchannel is listening, not a turn.
        XCTAssertEqual(VoiceText.ungatedStop("yeah", said: said), .backchannel)
        XCTAssertEqual(VoiceText.ungatedStop("okay", said: said), .backchannel)
        XCTAssertEqual(VoiceText.ungatedStop("", said: said), .backchannel)
        // One or two words without a word that stops: a misheard word of
        // the echo looks just like them.
        XCTAssertEqual(VoiceText.ungatedStop("tests", said: said), .short)
        XCTAssertEqual(VoiceText.ungatedStop("yellow", said: said), .short)
        XCTAssertEqual(VoiceText.ungatedStop("go ahead", said: said), .short)
        // A word that stops, but the voice said it: its echo.
        XCTAssertEqual(VoiceText.ungatedStop("wait", said: "Wait a moment, I'm checking."), .shared)
        XCTAssertEqual(VoiceText.ungatedStop("no tests", said: said), .shared)
        // The voice's words, a few changed by recognition.
        XCTAssertEqual(VoiceText.ungatedStop("ask cloud code to run the test", said: said), .shared)
        XCTAssertEqual(VoiceText.ungatedStop("tell you when they", said: said), .shared)
        // Few words shared, but two in a row it said in a row: a fragment.
        XCTAssertEqual(VoiceText.ungatedStop("hmm the tests okay then fine", said: said), .fragment)
        XCTAssertEqual(VoiceText.ungatedStop("keeper restarts no wait stop that",
                                             said: "The failing test checks how a session comes back after the keeper restarts."),
                       .fragment)
        // Nothing said lately: only the turn rules.
        XCTAssertEqual(VoiceText.ungatedStop("stop", said: ""), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("tests", said: ""), .short)
    }

    /// A turn of fillers alone waits 12 s for what comes after it, where a
    /// held turn waits 4; with a word of its own it keeps its pause, and
    /// over a reply a filler is a nod and waits nothing extra.
    func testATurnOfFillersAloneWaitsItsOwnLongerPause() {
        let alone = VoiceText.pauseForFillers("um so", pause: 4, by: .smart, mayHold: true)
        XCTAssertEqual(alone.seconds, 12)
        XCTAssertEqual(alone.by, .fillers)
        XCTAssertEqual(VoiceText.pauseForFillers("uh", pause: 0.8, by: .rule, mayHold: true).seconds, 12)
        // A longer pause than the fillers' is kept.
        XCTAssertEqual(VoiceText.pauseForFillers("um", pause: 15, by: .smart, mayHold: true).seconds, 15)
        // Words of its own: the pause it had.
        let words = VoiceText.pauseForFillers("um run the tests", pause: 4, by: .smart, mayHold: true)
        XCTAssertEqual(words.seconds, 4)
        XCTAssertEqual(words.by, .smart)
        // Over a reply.
        let nod = VoiceText.pauseForFillers("um", pause: 0.8, by: .rule, mayHold: false)
        XCTAssertEqual(nod.seconds, 0.8)
        XCTAssertEqual(nod.by, .rule)
    }

    /// A turn over the reply whose sound never opened the gate goes by
    /// the same test as words that would stop the voice with the gate
    /// shut: what couldn't stop it can't take the turn at its end. The
    /// owner's Studio Display call (2026-12-16): two words of the echo
    /// misheard, none of them the voice's, ended a turn on their guess.
    func testATurnThatNeverOpenedTheGateOverTheReplyIsEchoUnlessItWouldStopTheVoice() {
        let said = "I'll ask Claude Code to look at the failing test now."
        // The echo misheard: short, or the voice's own words.
        XCTAssertTrue(VoiceText.ungatedTurnIsEcho("clog c", said: said))
        XCTAssertTrue(VoiceText.ungatedTurnIsEcho("failing test", said: said))
        XCTAssertTrue(VoiceText.ungatedTurnIsEcho("ask cloud code to look at the", said: said))
        // The user's: a stop, or a longer turn of words of their own.
        XCTAssertFalse(VoiceText.ungatedTurnIsEcho("wait", said: said))
        XCTAssertFalse(VoiceText.ungatedTurnIsEcho("actually don't do that please", said: said))
        // A quiet "no" that shares the reply's words still asks it to stop.
        XCTAssertFalse(VoiceText.ungatedTurnIsEcho("no don't run the tests", said: "I'll run the tests now."))
        // A backchannel stays a nod, judged at the reply's end.
        XCTAssertFalse(VoiceText.ungatedTurnIsEcho("yeah", said: said))
    }

    /// Words with the gate shut over the reply, far under the user's
    /// level, are the voice's echo whatever their words. The owner's
    /// Studio Display call (2026-12-16): every echo hiccup peaked at -32
    /// to -40 dBFS, the user's own turns at -11 to -18; the garbled turn
    /// at 14:05:43 peaked at -39 and interrupted the reply.
    func testWordsFarUnderTheUsersLevelWithTheGateShutAreEcho() {
        func quiet(_ peak: Float, user: Float?, _ heard: String = "the alternative is a small switch") -> Bool {
            VoiceText.quietEchoUnderTheUser(peak: peak, userLevel: user, asksToStop: VoiceText.asksToStop(VoiceText.words(heard)))
        }
        // The garble at 14:05:43: -39, the user's level -13 (and -15, as
        // the log had it then).
        XCTAssertTrue(quiet(-39, user: -13))
        XCTAssertTrue(quiet(-39, user: -15))
        // The call's other echo turns: -36 at 14:05:13, -40 at 14:07:22.
        XCTAssertTrue(quiet(-36, user: -15))
        XCTAssertTrue(quiet(-40, user: -17))
        XCTAssertTrue(quiet(-36, user: -13))
        XCTAssertTrue(quiet(-40, user: -13))
        // The user's own turns, -11 to -18: never.
        for peak: Float in [-11, -12, -13, -14, -16, -18] {
            XCTAssertFalse(quiet(peak, user: -13), "\(peak)")
        }
        // A quiet "wait" or "stop" still stops the voice.
        XCTAssertFalse(quiet(-39, user: -13, "wait"))
        XCTAssertFalse(quiet(-39, user: -13, "no stop that"))
        // Before the user's level is known, nothing.
        XCTAssertFalse(quiet(-39, user: nil))
        XCTAssertFalse(quiet(-60, user: nil))
        // The margin: 17 dB under is echo, a hair less is not.
        XCTAssertEqual(VoiceText.UserLevel.margin, 17)
        XCTAssertTrue(quiet(-30, user: -13))
        XCTAssertFalse(quiet(-29.9, user: -13))
        XCTAssertFalse(quiet(-29, user: -13))
    }

    /// A turn whose words began while the voice was heard is judged as
    /// over the reply though it ends after the reply did. The owner's
    /// Studio Display call (2026-12-16): the echo's turns began at 254.590
    /// and 383.634 s, the voice went quiet at 260.168 and 385.209 s, and
    /// each turn ended 1.2 s after its reply, never having opened the gate.
    func testATurnBegunOverTheVoiceCountsAsOverTheReplyAfterItEnds() {
        XCTAssertTrue(VoiceText.turnBeganOverVoice(wordsStart: 254.590, voiceAudible: false, voiceWentQuietAt: 260.168))
        XCTAssertTrue(VoiceText.turnBeganOverVoice(wordsStart: 383.634, voiceAudible: false, voiceWentQuietAt: 385.209))
        // Still playing: over it.
        XCTAssertTrue(VoiceText.turnBeganOverVoice(wordsStart: 383.634, voiceAudible: true, voiceWentQuietAt: nil))
        // Begun after the voice went quiet (the turn at 14:05:35, 0.1 s
        // after): the user's, judged as before.
        XCTAssertFalse(VoiceText.turnBeganOverVoice(wordsStart: 278.505, voiceAudible: false, voiceWentQuietAt: 278.407))
        // No words placed, or the voice never played.
        XCTAssertFalse(VoiceText.turnBeganOverVoice(wordsStart: nil, voiceAudible: false, voiceWentQuietAt: 260.168))
        XCTAssertFalse(VoiceText.turnBeganOverVoice(wordsStart: 254.590, voiceAudible: false, voiceWentQuietAt: nil))
        XCTAssertFalse(VoiceText.turnBeganOverVoice(wordsStart: .nan, voiceAudible: true, voiceWentQuietAt: nil))
    }

    /// A stop word counts as said when the voice said a form of it, a word
    /// it begins, or a word recognition could make it of: its echo.
    /// With the gate shut, a guess stops the voice only with a word that
    /// asks for that; any other waits for its final, which stops it, or for
    /// the gate. In the owner's call of 2026-12-12 a guess of two words
    /// stopped a reply, and its final had none.
    func testAGuessWithTheGateShutStopsTheVoiceOnlyWhenItAsks() {
        let said = "Sure. I'll ask Claude Code to run the tests and tell you when they finish."
        // What it was made for: a quiet "no, stop" over an announcement.
        XCTAssertEqual(VoiceText.ungatedStop("no, stop", said: said, final: false), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("wait", said: said, final: false), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("hold on", said: said, final: false), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("hang on a second", said: said, final: false), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("nee, wacht", said: said, final: false), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("ho, stop", said: said, final: false), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("Claude, actually the build first", said: "Done. The tests all pass.",
                                             final: false), .stops)
        // No such word: the guess waits, its final stops it.
        XCTAssertEqual(VoiceText.ungatedStop("actually don't do that please", said: said, final: false), .guess)
        XCTAssertEqual(VoiceText.ungatedStop("actually don't do that please", said: said, final: true), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("sorry", said: "So that's done.", final: false), .guess)
        XCTAssertEqual(VoiceText.ungatedStop("sorry", said: "So that's done.", final: true), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("cancel", said: "I can do that.", final: false), .guess)
        // What didn't stop it before doesn't now.
        XCTAssertEqual(VoiceText.ungatedStop("tests", said: said, final: false), .short)
        XCTAssertEqual(VoiceText.ungatedStop("yeah", said: said, final: false), .backchannel)
        XCTAssertEqual(VoiceText.ungatedStop("no tests", said: said, final: false), .shared)
    }

    func testAStopWordTheVoiceSaidAFormOfIsShared() {
        let pairs: [(heard: String, said: String)] = [
            ("quiet", "That's quite a long test run."),
            ("no", "I know which test failed."),
            ("no", "It's running now."),
            ("stop", "The keeper stops the shell first."),
            ("stop", "It stopped at the second step."),
            ("stops", "Tell me if it should stop."),
            ("cancel", "The build was cancelled by the runner."),
            ("hold", "It's holding the lock."),
            ("pause", "The test runner paused on a breakpoint."),
            ("wait", "The weight of the bundle went up."),
            ("hold", "I'll run the whole suite."),
            ("nope", "No changes yet."),
        ]
        for (heard, said) in pairs {
            let words = VoiceText.words(heard)
            if words.count == 1, let word = words.first, VoiceText.hasStopWord(word) {
                XCTAssertNotEqual(VoiceText.ungatedStop(heard, said: said), .stops, "\(heard) over \(said)")
            }
            XCTAssertNotEqual(VoiceText.ungatedStop("\(heard) please", said: said), .stops, "\(heard) please over \(said)")
        }
        XCTAssertTrue(VoiceText.saidLike("quiet", "quite"))
        XCTAssertTrue(VoiceText.saidLike("no", "know"))
        XCTAssertTrue(VoiceText.saidLike("no", "now"))
        XCTAssertTrue(VoiceText.saidLike("stop", "stopped"))
        XCTAssertTrue(VoiceText.saidLike("cancel", "cancelled"))
        XCTAssertTrue(VoiceText.saidLike("hold", "holding"))
        XCTAssertTrue(VoiceText.saidLike("pause", "paused"))
        XCTAssertTrue(VoiceText.saidLike("wait", "weight"))
        XCTAssertTrue(VoiceText.saidLike("hold", "whole"))
        XCTAssertTrue(VoiceText.saidLike("nope", "no"))
        // Words that sound nothing like it.
        XCTAssertFalse(VoiceText.saidLike("stop", "tests"))
        XCTAssertFalse(VoiceText.saidLike("wait", "with"))
        XCTAssertFalse(VoiceText.saidLike("no", "on"))
        XCTAssertFalse(VoiceText.saidLike("quiet", "queue"))
        // Not a beginning, either way (review of 2026-12-12).
        for word in ["not", "nothing", "note", "node", "north", "nowhere"] {
            XCTAssertFalse(VoiceText.saidLike("no", word), word)
        }
        XCTAssertFalse(VoiceText.saidLike("cancel", "can"))
        XCTAssertFalse(VoiceText.saidLike("sorry", "so"))
        XCTAssertFalse(VoiceText.saidLike("enough", "en"))
        XCTAssertFalse(VoiceText.saidLike("stop", "stock-take"))
        XCTAssertFalse(VoiceText.saidLike("hold", "holder"))
        XCTAssertFalse(VoiceText.saidLike("no", "knowledge"))
        // Its forms, its pair, and the sound-alikes as words.
        for (stop, said) in [("stop", "stops"), ("stop", "stopping"), ("wait", "waited"), ("wait", "waiting"),
                             ("cancel", "canceled"), ("cancel", "cancels"), ("pause", "pausing"), ("pause", "pauses"),
                             ("hold", "held"), ("hang", "hung"), ("no", "nope"), ("quiet", "quit"),
                             ("wacht", "wachten"), ("stil", "still")] {
            XCTAssertTrue(VoiceText.saidLike(stop, said), "\(stop) \(said)")
        }
        // So a "no" over a reply that said "not" and "nothing" stops it.
        XCTAssertEqual(VoiceText.ungatedStop("no", said: "Nothing has changed, it's not done yet."), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("cancel", said: "I can do that."), .stops)
        XCTAssertEqual(VoiceText.ungatedStop("sorry", said: "So that's done."), .stops)
        // Over a reply with none of them, the user's stop still stops.
        let plain = "Sure, I'll ask Claude Code to run the tests."
        for heard in ["stop", "quiet", "no", "hold on", "wait", "cancel that", "pause"] {
            XCTAssertEqual(VoiceText.ungatedStop(heard, said: plain), .stops, heard)
        }
        // The log of dropped echo asks this.
        XCTAssertTrue(VoiceText.hasStopWord("no, wait"))
        XCTAssertFalse(VoiceText.hasStopWord("the build"))
    }

    /// A sound over the voice is looked at again when its words can no
    /// longer come, once the gate has shut, and every 0.3 s while it is
    /// open; never sooner than 50 ms.
    func testWhenASoundOverTheVoiceIsLookedAtAgain() {
        XCTAssertEqual(VoiceText.nextBargeInLook(wordsMayComeIn: nil), VoiceText.bargeInPoll)
        XCTAssertEqual(VoiceText.nextBargeInLook(wordsMayComeIn: 0.75), 0.75)
        XCTAssertEqual(VoiceText.nextBargeInLook(wordsMayComeIn: 0.01), 0.05)
        XCTAssertEqual(VoiceText.nextBargeInLook(wordsMayComeIn: -0.2), 0.05)
        // A cough: the gate open about 0.35 s, then shut; nothing said. The
        // voice comes back up a second after the close, where it used to
        // be on a grid of 0.8 s then every 0.3 s from the opening.
        let open = 0.35
        var at = 0.0
        while at < open { at += VoiceText.nextBargeInLook(wordsMayComeIn: nil) }
        at += VoiceText.nextBargeInLook(wordsMayComeIn: open + VoiceText.recognitionLag - at)
        XCTAssertEqual(at, open + VoiceText.recognitionLag, accuracy: 1e-9)
        var before = 0.8
        while before < open + VoiceText.recognitionLag { before += 0.3 }
        XCTAssertEqual(before, 1.4, accuracy: 1e-9)
        // The duck: a fifth, and paused once a sound has gone on half a
        // second; the fade to a pause is about the mixer's own.
        XCTAssertEqual(VoiceText.duckedVolume, 0.2)
        XCTAssertEqual(VoiceText.duckBeforePause, 0.5)
        XCTAssertEqual(VoiceText.fadeToPause, 0.03)
    }

    /// Once a reply has stayed quiet, what it writes after isn't said
    /// (2026-12-12, the owner's call at 21:38).
    func testNothingIsSaidAfterStayingQuiet() {
        XCTAssertTrue(VoiceText.speaksAfter(tools: []))
        XCTAssertTrue(VoiceText.speaksAfter(tools: ["check_agent", "read_session"]))
        XCTAssertFalse(VoiceText.speaksAfter(tools: ["stay_quiet"]))
        XCTAssertFalse(VoiceText.speaksAfter(tools: ["read_session", "stay_quiet"]))
    }

    /// Only a word a sentence can't stop on holds a turn; a hand-over that
    /// sounds unfinished, or a word a sentence often ends on, doesn't
    /// (2026-12-12, the owner's call at 21:22).
    func testOnlyAWordASentenceCantStopOnHoldsATurn() {
        for turn in ["So I want to", "a note from the uh, I", "but when I'm um", "So I was thinking we could.",
                     "I said, I was thinking,", "and then", "Ik wil het in de", "En toen zei ik", "So I was"] {
            XCTAssertTrue(VoiceText.endsMidSentence(turn), turn)
        }
        for turn in ["I guess so", "for example when I say so", "where it actually comes from",
                     "What do you mean by that?", "I guess", "I think", "you know", "or something", "and stuff",
                     "anyway", "it is fine though", "right", "but", "or", "I guess so,", "Dat is het", "Dat denk ik",
                     "zeg maar", "of zo", "toch", "dus", "Is that right", ""] {
            XCTAssertFalse(VoiceText.endsMidSentence(turn), turn)
        }
        // The hand-overs still get the long pause, never the hold.
        XCTAssertEqual(VoiceText.pauseToEndTurn(after: "I guess so"), VoiceText.longTurnPause)
    }

    /// A turn that stops mid-sentence waits longer for the rest.
    func testATurnThatStopsMidSentenceWaitsLonger() {
        XCTAssertEqual(VoiceText.pauseToEndTurn(after: "Can you run the tests?"), 0.7)
        XCTAssertEqual(VoiceText.pauseToEndTurn(after: "So I want to"), 1.5)
        XCTAssertEqual(VoiceText.pauseToEndTurn(after: "and um"), 1.5)
        XCTAssertEqual(VoiceText.pauseToEndTurn(after: "first the tests,"), 1.5)
        // A word that can't end a sentence, whatever the punctuation
        // after it (2026-12-12), in English and Dutch.
        for turn in ["So I was thinking we could.", "Then I.", "Could you tell me about.", "En toen zei hij dat ik.",
                     "Het moet af zijn omdat."] {
            XCTAssertEqual(VoiceText.pauseToEndTurn(after: turn), 1.5, turn)
        }
        // The typographic apostrophe is the plain one (2026-12-12 review).
        XCTAssertEqual(VoiceText.words("It\u{2019}s done"), ["it's", "done"])
        XCTAssertEqual(VoiceText.pauseToEndTurn(after: "And then it\u{2019}s"), 1.5)
        for turn in ["Yes.", "Thank you.", "Dat kan.", "That's how it works."] {
            XCTAssertEqual(VoiceText.pauseToEndTurn(after: turn), 0.7, turn)
        }
    }

    // MARK: - The timing line

    /// One line a reply, in a fixed order, every time after the gate closed,
    /// and the total from the user stopping to the first sound.
    func testTheTimingLineIsFixedAndAddsUp() {
        let gate = Date(timeIntervalSince1970: 1_000)
        var timing = VoiceText.ReplyTiming(kind: "turn", gateClosedAt: gate, quietBeforeGate: 0.256,
                                           turnEndedAt: gate.addingTimeInterval(0.7),
                                           sentAt: gate.addingTimeInterval(0.701))
        timing.firstTextAt = gate.addingTimeInterval(1.4)
        timing.firstChunkAt = gate.addingTimeInterval(1.5)
        timing.firstSoundAt = gate.addingTimeInterval(1.55)
        timing.toolAt = gate.addingTimeInterval(1.62)
        timing.tools = 1
        timing.waited = 2.31
        XCTAssertEqual(VoiceText.timingLine(timing, outcome: "done"),
                       "kind=turn ref=gate quiet=256 end=700 sent=701 text=1400 made=1500 sound=1550 total=1806 tool=1620 tools=1 waited=2310 holds=0 spec=- specAt=- thrown=0 why=- gain=- outcome=done")
    }

    /// What didn't happen is a dash; with no gate close the turn's end is
    /// the origin, and an update's is its send.
    func testTheTimingLineWithoutAGateOrASound() {
        let end = Date(timeIntervalSince1970: 2_000)
        let quiet = VoiceText.ReplyTiming(kind: "turn", gateClosedAt: nil, quietBeforeGate: nil,
                                          turnEndedAt: end, sentAt: end)
        XCTAssertEqual(VoiceText.timingLine(quiet, outcome: "takenBack"),
                       "kind=turn ref=end quiet=- end=0 sent=0 text=- made=- sound=- total=- tool=- tools=0 waited=- holds=0 spec=- specAt=- thrown=0 why=- gain=- outcome=takenBack")
        var update = VoiceText.ReplyTiming(kind: "update", gateClosedAt: nil, quietBeforeGate: nil,
                                           turnEndedAt: nil, sentAt: end)
        update.firstTextAt = end.addingTimeInterval(0.9)
        update.holds = 1
        XCTAssertEqual(VoiceText.timingLine(update, outcome: "interrupted"),
                       "kind=update ref=sent quiet=- end=- sent=0 text=900 made=- sound=- total=- tool=- tools=0 waited=- holds=1 spec=- specAt=- thrown=0 why=- gain=- outcome=interrupted")
    }

    /// A kept speculation's line: sent before the turn ended, and the head
    /// start it gave the first sound: the head start itself when the audio
    /// was made after the commit, the time it took to make when it was
    /// ready before and waited for the commit.
    func testTheTimingLineOfASpeculation() {
        let gate = Date(timeIntervalSince1970: 3_000)
        var kept = VoiceText.ReplyTiming(kind: "turn", gateClosedAt: gate, quietBeforeGate: 0.3,
                                         turnEndedAt: gate.addingTimeInterval(0.85), sentAt: gate.addingTimeInterval(0.2))
        kept.speculative = true
        kept.speculatedAt = gate.addingTimeInterval(0.2)
        kept.firstTextAt = gate.addingTimeInterval(0.8)
        kept.firstChunkAt = gate.addingTimeInterval(1.1)
        kept.firstSoundAt = gate.addingTimeInterval(1.11)
        XCTAssertEqual(VoiceText.timingLine(kept, outcome: "done"),
                       "kind=turn ref=gate quiet=300 end=850 sent=200 text=800 made=1100 sound=1110 total=1410 tool=- tools=0 waited=- holds=0 spec=kept specAt=200 thrown=0 why=- gain=650 outcome=done")
        // Audio ready before the commit: the time it took to make, which a
        // reply sent at the turn's end would have taken after it.
        kept.firstChunkAt = gate.addingTimeInterval(0.7)
        XCTAssertTrue(VoiceText.timingLine(kept, outcome: "done").contains(" gain=500 "))
        kept.firstChunkAt = gate.addingTimeInterval(0.9)
        kept.turnEndedAt = gate.addingTimeInterval(1.5)
        XCTAssertTrue(VoiceText.timingLine(kept, outcome: "done").contains(" gain=700 "))
        // One thrown away, then one kept: the first one's start.
        kept.thrown = 1
        kept.thrownWhy = .revised
        kept.speculatedAt = gate.addingTimeInterval(0.1)
        XCTAssertTrue(VoiceText.timingLine(kept, outcome: "done").contains(" spec=kept specAt=100 thrown=1 why=revised gain=700 "))
        // All thrown away: sent at the turn's end, no gain.
        var lost = VoiceText.ReplyTiming(kind: "turn", gateClosedAt: gate, quietBeforeGate: 0.3,
                                         turnEndedAt: gate.addingTimeInterval(2), sentAt: gate.addingTimeInterval(2))
        lost.speculatedAt = gate.addingTimeInterval(0.2)
        lost.thrown = 2
        lost.thrownWhy = .wentOn
        XCTAssertTrue(VoiceText.timingLine(lost, outcome: "done").hasSuffix(" spec=lost specAt=200 thrown=2 why=wentOn gain=- outcome=done"))
    }

    // MARK: - Speculative replies

    /// The words look whole once a final runs to the last sound the gate
    /// heard, or once half a second of audio has passed the close without
    /// one; never with the gate open, a turn that sounds unfinished, or
    /// someone going on too quietly for the gate.
    func testWhenTheWordsLookWhole() {
        func look(_ turn: String = "Can you run the tests?", shut: Bool = true, fromClose: Bool = true,
                  restarted: Bool = false, open: Bool = false, finalEnd: Double? = 4.9, sound: Double? = 5.0,
                  fed: Double = 0.2) -> VoiceText.Wholeness {
            VoiceText.wordsLookWhole(turn, gateShut: shut, pauseFromClose: fromClose, pauseRestarted: restarted,
                                     stretchOpen: open, lastFinalEnd: finalEnd, lastSound: sound, fedSinceClose: fed)
        }
        // The common case: the stretch's final came about 0.2 s after the
        // close, its words running to the last sound.
        XCTAssertEqual(look(), .whole(.final))
        XCTAssertEqual(look(finalEnd: 5.08), .whole(.final))
        // A final that stops short of the last sound: a word is still to
        // come ("run the" before "tests"). Wait for the quiet rule.
        XCTAssertEqual(look(finalEnd: 4.7, fed: 0.2), .checkAgain(after: 0.3))
        // A guess still open: its final may yet change it.
        XCTAssertEqual(look(open: true, fed: 0.1), .checkAgain(after: 0.4))
        XCTAssertEqual(look(finalEnd: nil, fed: 0), .checkAgain(after: VoiceText.lateWordsBound))
        // Half a second of audio past the close: words after it would be the
        // user going on, by the pause's own rule.
        XCTAssertEqual(look(open: true, fed: 0.5), .whole(.quiet))
        XCTAssertEqual(look(finalEnd: nil, fed: 0.8), .whole(.quiet))
        // Never: the gate open, the pause from words with no close or
        // restarted by words after it, no words, no close heard.
        XCTAssertEqual(look(shut: false), .notYet)
        XCTAssertEqual(look(fromClose: false), .notYet)
        XCTAssertEqual(look(restarted: true), .notYet)
        XCTAssertEqual(look(""), .notYet)
        XCTAssertEqual(look("..."), .notYet)
        XCTAssertEqual(look(sound: nil), .notYet)
        // A turn that sounds unfinished gets the long pause, and no
        // speculation: the user likely goes on.
        XCTAssertEqual(look("So I want to"), .notYet)
        XCTAssertEqual(look("run the tests and"), .notYet)
        XCTAssertEqual(look("first the tests,", fed: 1), .notYet)
        XCTAssertEqual(look("and um", fed: 1), .notYet)
    }

    /// Once Smart Turn decides, its "complete" makes the words look whole
    /// at the close, before a final has come; its "not complete" holds a
    /// speculation off on that close. A final still says `final` first, and
    /// nothing it says overrides the rule's own refusals.
    func testSmartTurnInTheWordsLookingWhole() {
        func look(_ turn: String = "Can you run the tests?", shut: Bool = true, restarted: Bool = false,
                  open: Bool = true, finalEnd: Double? = nil, fed: Double = 0.01,
                  smart: VoiceText.SmartTurnWhy?) -> VoiceText.Wholeness {
            VoiceText.wordsLookWhole(turn, gateShut: shut, pauseFromClose: true, pauseRestarted: restarted,
                                     stretchOpen: open, lastFinalEnd: finalEnd, lastSound: 5.0, fedSinceClose: fed,
                                     smartTurn: smart)
        }
        // Without it, as before: a guess open just after the close waits.
        XCTAssertEqual(look(smart: nil), .checkAgain(after: VoiceText.lateWordsBound - 0.01))
        XCTAssertEqual(look(smart: .complete), .whole(.smart))
        XCTAssertEqual(look(open: false, finalEnd: 4.95, smart: .complete), .whole(.final))
        // Not complete: not on this close, even with half a second gone or
        // a final run to the last sound.
        XCTAssertEqual(look(fed: 0.8, smart: .incomplete), .notYet)
        XCTAssertEqual(look(open: false, finalEnd: 4.95, smart: .incomplete), .notYet)
        // The word rule's reasons leave it as without the model.
        XCTAssertEqual(look(smart: .noAnswer), .checkAgain(after: VoiceText.lateWordsBound - 0.01))
        XCTAssertEqual(look(smart: .unfinishedWords), .checkAgain(after: VoiceText.lateWordsBound - 0.01))
        // Never with the gate open, the pause restarted, words that sound
        // unfinished, or no words.
        XCTAssertEqual(look(shut: false, smart: .complete), .notYet)
        XCTAssertEqual(look(restarted: true, smart: .complete), .notYet)
        XCTAssertEqual(look("run the tests and", smart: .complete), .notYet)
        XCTAssertEqual(look("", smart: .complete), .notYet)
    }

    /// The call's pause from 2026-12-13 (`turnPauseEnd`), on the shapes of
    /// the 2026-12-12 recordings' pauses (p in thousandths as the events
    /// file has them, the answer 10 ms after the close as it came).
    func testSmartTurnWaitsLongerOnlyWhereItIsSureTheUserGoesOn() {
        func policy(_ p: Float?, unfinished: Bool = false, speech: Bool = true, language: Bool = true,
                    scale: Double = 1) -> VoiceText.SmartTurnPause {
            VoiceText.smartTurnPause(probability: p, wordsUnfinished: unfinished, speechHeard: speech,
                                     languageHeard: language, scale: scale)
        }
        func end(_ p: Float?, rule: TimeInterval = VoiceText.turnPause, unfinished: Bool = false, midSentence: Bool = false,
                 after: TimeInterval? = 0.010, speech: Bool = true, language: Bool = true,
                 scale: Double = 1) -> VoiceText.TurnPauseEnd {
            VoiceText.turnPauseEnd(rule: rule, policy: policy(p, unfinished: unfinished, speech: speech, language: language,
                                                              scale: scale),
                                   probability: p, wordsUnfinished: midSentence, answeredAfter: after, scale: scale)
        }
        let rule = VoiceText.TurnPauseEnd(seconds: VoiceText.turnPause, by: .rule)
        let wait = VoiceText.TurnPauseEnd(seconds: VoiceText.smartTurnUnsureWait, by: .smart)
        // The cut-offs it keeps: p 0.005 to 0.159, the owner going on 0.76
        // to 1.67 s after the close, inside 1.5 s and the wait for
        // recognition after it.
        for p: Float in [0.005, 0.008, 0.011, 0.016, 0.045, 0.126, 0.159] {
            XCTAssertEqual(end(p), wait, "\(p)")
        }
        // Unsure (0.2 to 0.5, five of the night's finished turns): the
        // word rule, as before.
        XCTAssertEqual(end(0.2), rule)
        XCTAssertEqual(end(0.346), rule)
        XCTAssertEqual(end(0.471), rule)
        // Complete is never sooner than the rule, nor later.
        XCTAssertEqual(end(0.551), rule)
        XCTAssertEqual(end(0.987), rule)
        // No answer, a failed or NaN one, an answer at or after the rule's
        // pause ran out: the word rule to the millisecond.
        XCTAssertEqual(end(nil, after: nil), rule)
        XCTAssertEqual(end(0.005, after: nil), rule)
        XCTAssertEqual(end(.nan), rule)
        XCTAssertEqual(end(0.005, after: VoiceText.turnPause), rule)
        XCTAssertEqual(end(0.005, after: 0.9), rule)
        // An answer that came late but in time (words after the close): the
        // wait, counted as the rule's is.
        XCTAssertEqual(end(0.005, after: 0.69), wait)
        // No words, another language: the rule.
        XCTAssertEqual(end(0.005, speech: false), rule)
        XCTAssertEqual(end(0.005, language: false), rule)
        // The long pause ("so", a comma) is already 1.5 s: the rule's.
        XCTAssertEqual(end(0.009, rule: VoiceText.longTurnPause, unfinished: true),
                       VoiceText.TurnPauseEnd(seconds: VoiceText.longTurnPause, by: .rule))
        // Words that can't end a sentence and not complete: the hold, 4 s.
        XCTAssertEqual(end(0.005, rule: VoiceText.longTurnPause, unfinished: true, midSentence: true),
                       VoiceText.TurnPauseEnd(seconds: VoiceText.smartTurnHoldWait, by: .hold))
        // The Settings pause scales the wait as it scales the rule.
        XCTAssertEqual(end(0.005, rule: VoiceText.turnPause * 1.5, scale: 1.5),
                       VoiceText.TurnPauseEnd(seconds: VoiceText.smartTurnUnsureWait * 1.5, by: .smart))
        // The bound: never more than 1.5 s times the setting unless a hold.
        XCTAssertEqual(VoiceText.smartTurnUnsureWait, 1.5)
        XCTAssertEqual(VoiceText.smartTurnUnsure, 0.2)
    }

    /// The reply's early start moves with Smart Turn's longer wait: as far
    /// ahead of the turn's end as before, not at the close.
    func testTheEarlyStartMovesWithTheLongerWait() {
        func look(open: Bool = true, finalEnd: Double? = nil, fed: Double, later: TimeInterval) -> VoiceText.Wholeness {
            VoiceText.wordsLookWhole("Can you run the tests?", gateShut: true, pauseFromClose: true, pauseRestarted: false,
                                     stretchOpen: open, lastFinalEnd: finalEnd, lastSound: 5.0, fedSinceClose: fed,
                                     waitsLonger: later)
        }
        let later = VoiceText.smartTurnUnsureWait - VoiceText.turnPause
        // Today's: a final at the close starts it there; the quiet rule at 0.5 s.
        XCTAssertEqual(look(open: false, finalEnd: 4.95, fed: 0.01, later: 0), .whole(.final))
        XCTAssertEqual(look(fed: 0.5, later: 0), .whole(.quiet))
        // Waiting 0.8 s longer: both 0.8 s later.
        XCTAssertEqual(look(open: false, finalEnd: 4.95, fed: 0.01, later: later), .checkAgain(after: later - 0.01))
        XCTAssertEqual(look(open: false, finalEnd: 4.95, fed: later, later: later), .whole(.final))
        guard case .checkAgain(let after) = look(fed: later, later: later) else { return XCTFail("quiet rule") }
        XCTAssertEqual(after, VoiceText.lateWordsBound, accuracy: 1e-9)
        XCTAssertEqual(look(fed: later + VoiceText.lateWordsBound, later: later), .whole(.quiet))
    }

    // MARK: - A change of device

    /// The loop of 2026-12-12 (23:55): each engine stopped 50 to 110 ms into
    /// its start with nothing changed. The first of those is answered by
    /// a new engine, the second by another, the third ends the switch,
    /// where it used to rebuild until 10 s ran out. Never the same engine
    /// started again (2026-12-13).
    func testAnEngineStoppingAtItsOwnStartIsRebuiltTwiceThenGivenUp() {
        XCTAssertTrue(VoiceText.ownStop(same: true, ranFor: 0.110))
        XCTAssertTrue(VoiceText.ownStop(same: true, ranFor: 0.150))
        // A real change, or one long after the start, is not its own.
        XCTAssertFalse(VoiceText.ownStop(same: false, ranFor: 0.110))
        XCTAssertFalse(VoiceText.ownStop(same: true, ranFor: 15.3))
        XCTAssertFalse(VoiceText.ownStop(same: true, ranFor: nil))

        // Nothing changed, the engine had run: the same one again, once.
        XCTAssertTrue(VoiceText.restartsInPlace(same: true, restarted: false, ownStops: 0, connected: true))
        XCTAssertFalse(VoiceText.restartsInPlace(same: true, restarted: true, ownStops: 0, connected: true))
        // Headphones plugged in: a new engine, as before.
        XCTAssertFalse(VoiceText.restartsInPlace(same: false, restarted: false, ownStops: 0, connected: true))
        // Built and not connected, headphones gone again before the next
        // try: starting it would take Wortel down (review of 2026-12-30).
        XCTAssertFalse(VoiceText.restartsInPlace(same: true, restarted: false, ownStops: 0, connected: false))
        // The call-back answered on Bluetooth headphones (2026-12-13): the
        // engine stopped 141 ms after a start that had struggled, nothing
        // changed by ids and formats. A new engine, never the same again.
        XCTAssertFalse(VoiceText.restartsInPlace(same: true, restarted: false, ownStops: 1, connected: true))
        XCTAssertFalse(VoiceText.restartsInPlace(same: true, restarted: false, ownStops: 2, connected: true))

        XCTAssertFalse(VoiceText.switchGivesUp(ownStops: 1))
        XCTAssertFalse(VoiceText.switchGivesUp(ownStops: 2))
        XCTAssertTrue(VoiceText.switchGivesUp(ownStops: 3))
    }

    // MARK: - Smart Turn

    /// The pause that ends a turn by Smart Turn's policy, each branch: the
    /// model's complete and not, and every way the word rule keeps it.
    func testSmartTurnPause() {
        func pause(_ p: Float?, unfinished: Bool = false, speech: Bool = true, language: Bool = true,
                   scale: Double = 1) -> VoiceText.SmartTurnPause {
            VoiceText.smartTurnPause(probability: p, wordsUnfinished: unfinished, speechHeard: speech,
                                     languageHeard: language, scale: scale)
        }
        func check(_ got: VoiceText.SmartTurnPause, _ seconds: TimeInterval, _ why: VoiceText.SmartTurnWhy,
                   line: UInt = #line) {
            XCTAssertEqual(got.seconds, seconds, accuracy: 1e-9, line: line)
            XCTAssertEqual(got.why, why, line: line)
        }
        // Complete: the grace, never under the floor, and never longer than
        // the word rule's own pause at that setting.
        check(pause(0.97), 0.5, .complete)
        check(pause(0.5), 0.5, .complete)
        check(pause(0.97, scale: 1.5), 0.5, .complete)
        check(pause(0.97, scale: 0.7), 0.49, .complete)
        check(pause(0.97, scale: 3), 0.75, .complete)
        XCTAssertTrue(pause(0.97).byModel)
        // Not complete: the long wait, whatever the words; a setting whose
        // word rule waits longer keeps that.
        check(pause(0.499), 3, .incomplete)
        check(pause(0.02, unfinished: true), 3, .incomplete)
        check(pause(0.02, unfinished: true, scale: 2.5), 3.75, .incomplete)
        XCTAssertTrue(pause(0.1).byModel)
        // Complete, but the words stop mid-sentence: the model alone
        // doesn't shorten it.
        check(pause(0.99, unfinished: true), 1.5, .unfinishedWords)
        check(pause(0.99, unfinished: true, scale: 0.7), 1.05, .unfinishedWords)
        XCTAssertFalse(pause(0.99, unfinished: true).byModel)
        // No words yet (a cough, typing, or words still to come): never the
        // model's, whatever it said.
        check(pause(0.99, speech: false), 0.7, .noWords)
        check(pause(0.01, speech: false), 0.7, .noWords)
        check(pause(nil, unfinished: true, speech: false), 1.5, .noWords)
        // No answer, or one that isn't a number.
        check(pause(nil), 0.7, .noAnswer)
        check(pause(nil, unfinished: true, scale: 1.5), 2.25, .noAnswer)
        check(pause(.nan), 0.7, .noAnswer)
        // A language it doesn't have, before anything else.
        check(pause(0.99, language: false), 0.7, .language)
        check(pause(0.01, speech: false, language: false), 0.7, .language)
        XCTAssertFalse(pause(0.99, language: false).byModel)
    }

    /// When the pause runs out once the model decides: never before its
    /// answer, and the rule's when the answer is missing or late.
    func testSmartTurnEnd() {
        let complete = VoiceText.SmartTurnPause(seconds: 0.5, why: .complete)
        let incomplete = VoiceText.SmartTurnPause(seconds: 3, why: .incomplete)
        let noAnswer = VoiceText.SmartTurnPause(seconds: 0.7, why: .noAnswer)
        func end(_ rule: TimeInterval, _ policy: VoiceText.SmartTurnPause?, _ after: TimeInterval?)
            -> VoiceText.SmartTurnEnd {
            VoiceText.smartTurnEnd(rule: rule, policy: policy, answeredAfter: after)
        }
        // In before the policy's pause ran out: the policy's.
        XCTAssertEqual(end(0.7, complete, 0.02), .init(seconds: 0.5, late: false))
        XCTAssertEqual(end(0.7, incomplete, 0.02), .init(seconds: 3, late: false))
        // In after the policy's pause, before the rule's: as it arrives.
        XCTAssertEqual(end(0.7, complete, 0.62), .init(seconds: 0.62, late: false))
        // Not complete, answered late in the rule's pause: still the wait.
        XCTAssertEqual(end(0.7, incomplete, 0.65), .init(seconds: 3, late: false))
        // At or after the rule's pause ran out: the rule's, whatever it said.
        XCTAssertEqual(end(0.7, complete, 0.7), .init(seconds: 0.7, late: true))
        XCTAssertEqual(end(0.7, complete, 1.1), .init(seconds: 0.7, late: true))
        XCTAssertEqual(end(0.7, incomplete, 1.1), .init(seconds: 0.7, late: true))
        XCTAssertEqual(end(1.5, complete, 1.1), .init(seconds: 1.1, late: false))
        // No answer, or no policy: the rule's.
        XCTAssertEqual(end(0.7, complete, nil), .init(seconds: 0.7, late: false))
        XCTAssertEqual(end(0.7, nil, 0.1), .init(seconds: 0.7, late: false))
        // A policy that is the rule's own pause stays that.
        XCTAssertEqual(end(0.7, noAnswer, 0.1), .init(seconds: 0.7, late: false))
    }

    /// Its languages by code, from the recogniser's identifiers.
    /// Watching, Smart Turn holds a turn open only where the words sound
    /// unfinished and it heard the turn not complete, in time; by the same
    /// sum as deciding. Everything else is the word rule's pause.
    func testSmartTurnHoldsOnlyWhereTheWordsAndTheModelAgree() {
        func pause(_ probability: Float?, unfinished: Bool) -> VoiceText.SmartTurnPause {
            VoiceText.smartTurnPause(probability: probability, wordsUnfinished: unfinished, speechHeard: true,
                                     languageHeard: true, scale: 1)
        }
        let long = VoiceText.longTurnPause, short = VoiceText.turnPause
        // The call's 10:13:37: unfinished words, p 0.005, answered at once.
        let held = VoiceText.smartTurnHold(rule: long, policy: pause(0.005, unfinished: true), wordsUnfinished: true,
                                           answeredAfter: 0.011)
        XCTAssertEqual(held, VoiceText.SmartTurnEnd(seconds: VoiceText.smartTurnHoldWait, late: false))
        // The policy's own long wait, what the watching lines report, stays.
        XCTAssertEqual(VoiceText.smartTurnEnd(rule: long, policy: pause(0.005, unfinished: true), answeredAfter: 0.011).seconds,
                       VoiceText.smartTurnWait)
        // Words that look whole: the rule's, whatever the model heard (the
        // call's finished sentences at p 0.019 and 0.236).
        XCTAssertEqual(VoiceText.smartTurnHold(rule: short, policy: pause(0.019, unfinished: false), wordsUnfinished: false,
                                               answeredAfter: 0.01).seconds, short)
        // Heard complete: the rule's, never shorter.
        XCTAssertEqual(VoiceText.smartTurnHold(rule: long, policy: pause(0.9, unfinished: true), wordsUnfinished: true,
                                               answeredAfter: 0.01).seconds, long)
        XCTAssertEqual(VoiceText.smartTurnHold(rule: short, policy: pause(0.9, unfinished: false), wordsUnfinished: false,
                                               answeredAfter: 0.01).seconds, short)
        // No answer, or one after the rule's pause ran out: the rule's.
        XCTAssertEqual(VoiceText.smartTurnHold(rule: long, policy: pause(nil, unfinished: true), wordsUnfinished: true,
                                               answeredAfter: nil).seconds, long)
        XCTAssertEqual(VoiceText.smartTurnHold(rule: long, policy: pause(0.005, unfinished: true), wordsUnfinished: true,
                                               answeredAfter: 1.6).seconds, long)
        // An answer that came late in the pause: never before it came.
        XCTAssertEqual(VoiceText.smartTurnHold(rule: long, policy: pause(0.005, unfinished: true), wordsUnfinished: true,
                                               answeredAfter: 1.4).seconds, VoiceText.smartTurnHoldWait)
    }

    /// The owner's second call of 2026-12-12, the four turn ends where they
    /// tried the hold on purpose, as the rule now has them. Times from each
    /// close, as the call's log gave them; the pause after unfinished words
    /// is the long one (1.5 s). A turn goes on when its next sound comes
    /// before the hold runs out, counted from where its pause began: the
    /// close, or the words that restarted it.
    func testAHeldTurnWaitsFourSecondsAndARestartedPauseKeepsItsAnswer() {
        XCTAssertEqual(VoiceText.smartTurnHoldWait, 4)
        let rule = VoiceText.longTurnPause
        func hold(_ probability: Float?, answeredAfterClose: TimeInterval?, pauseFrom: TimeInterval) -> TimeInterval {
            let policy = VoiceText.smartTurnPause(probability: probability, wordsUnfinished: true, speechHeard: true,
                                                  languageHeard: true, scale: 1)
            // The answer's time from where the pause began: before it, for an
            // answer at the close and a pause restarted after.
            let end = VoiceText.smartTurnHold(rule: rule, policy: policy, wordsUnfinished: true,
                                              answeredAfter: answeredAfterClose.map { $0 - pauseFrom })
            return pauseFrom + end.seconds
        }
        // 11:21:05, three unfinished words, p 0.057 answered 0.123 s after
        // the close: held 4 s (3 s in the call), then sent, trailed off.
        XCTAssertEqual(hold(0.057, answeredAfterClose: 0.123, pauseFrom: 0), 4, accuracy: 1e-9)
        // 11:21:21, three words, p 0.029 at 0.127 s; the next sound 3.49 s
        // after the close: inside the hold, the turn goes on (in the call,
        // 0.4 s too late, and the reply was taken back).
        XCTAssertLessThan(3.49, hold(0.029, answeredAfterClose: 0.127, pauseFrom: 0))
        // 11:21:25, a filler alone, its words 0.605 s after the close, which
        // restarted the pause: asked now (in the call: not asked, "no
        // answer", 2.1 s); the replay's model said p 0.006. Its next sound
        // came 5.59 s after its close: past a hold from the restart
        // (4.605 s), but a turn of fillers alone waits its own longer wait
        // (`fillersHoldWait`, from the restart too), and that keeps it.
        XCTAssertEqual(hold(0.006, answeredAfterClose: 0.62, pauseFrom: 0.605), 4.605, accuracy: 1e-9)
        let fillers = VoiceText.pauseForFillers("um", pause: 4, by: .smart, mayHold: true)
        XCTAssertEqual(fillers.by, .fillers)
        XCTAssertLessThan(5.59, 0.605 + fillers.seconds)
        // 11:21:32, four words ending in a filler, p 0.005 answered at the
        // close, its last words 0.625 s after it: the answer is kept (in
        // the call it was dropped, "no answer", 2.1 s), held to 4.625 s.
        // Nothing came for 12.8 s: sent then, trailed off.
        XCTAssertEqual(hold(0.005, answeredAfterClose: 0.011, pauseFrom: 0.625), 4.625, accuracy: 1e-9)
        // With no answer at all it is still the rule's: never a hold on the
        // words alone.
        XCTAssertEqual(hold(nil, answeredAfterClose: nil, pauseFrom: 0.625), 0.625 + rule, accuracy: 1e-9)
    }

    /// A turn of fillers alone waits for the words after them; one with a
    /// word of its own is a turn. Made-up turns of the call's shapes.
    func testFillersAloneAreNotATurn() {
        for turn in ["Um.", "Uh, so", "Ehm, nou.", "Hmm.", "Well,", "Uhm uh", "Hè?", "euh"] {
            XCTAssertTrue(VoiceText.onlyFillers(turn), turn)
        }
        for turn in ["Um, I want to", "So the tests", "Well done.", ".", "", "No.", "Yes, um"] {
            XCTAssertFalse(VoiceText.onlyFillers(turn), turn)
        }
        // They end on the long pause already; the hold is what makes them wait.
        XCTAssertEqual(VoiceText.pauseToEndTurn(after: "Um,"), VoiceText.longTurnPause)
        XCTAssertGreaterThan(VoiceText.smartTurnHoldWait, VoiceText.smartTurnWait)
        XCTAssertGreaterThan(VoiceText.fillersHoldWait, VoiceText.smartTurnHoldWait)
    }

    /// The holds of the owner's calls of 2026-12-15 and 16 (the log's
    /// `went on at`, seconds after the close): every pause they went on
    /// from by themselves is inside the hold, and the two finished turns
    /// they had to prod (7.3 and 9.1 s) are sent before they spoke again.
    func testTheHoldKeepsTheOwnersPausesAndEndsTheFinishedTurns() {
        let wentOn: [TimeInterval] = [0.096, 0.203, 0.299, 0.5, 0.799, 1.003, 1.206, 2.101, 2.901, 3.49]
        let prodded: [TimeInterval] = [4.2, 7.295, 9.099]
        let held = VoiceText.smartTurnHold(rule: VoiceText.longTurnPause,
                                           policy: VoiceText.smartTurnPause(probability: 0.01, wordsUnfinished: true, speechHeard: true,
                                                                            languageHeard: true, scale: 1),
                                           wordsUnfinished: true, answeredAfter: 0.01).seconds
        for pause in wentOn { XCTAssertLessThan(pause, held, "\(pause)") }
        for pause in prodded { XCTAssertLessThan(held, pause, "\(pause)") }
    }

    /// Muted, paused, or back by the card: a result whose audio begins
    /// before that point is dropped whole (a late final, a guess of a
    /// stretch still open); one that begins after it is heard, with a
    /// little slack for where recognition places a stretch's start.
    func testWordsFromBeforeAMuteOrAnUnmuteAreNeverHeard() {
        // The owner's call: a sentence from 70.9 s, unmuted at 76.4 s, its
        // final arriving after the click.
        XCTAssertTrue(VoiceText.heardBefore(cutoff: 76.4, start: 70.9))
        // A stretch begun just before the click and going on across it.
        XCTAssertTrue(VoiceText.heardBefore(cutoff: 76.4, start: 76.3))
        // Words begun at the click or after it.
        XCTAssertFalse(VoiceText.heardBefore(cutoff: 76.4, start: 76.4))
        XCTAssertFalse(VoiceText.heardBefore(cutoff: 76.4, start: 76.37))
        XCTAssertFalse(VoiceText.heardBefore(cutoff: 76.4, start: 78))
    }

    /// A held turn closed in words: "that's it" and the like, as the whole
    /// of what came after the held words, in English and Dutch, takes the
    /// phrase off and sends the rest; anywhere else it is just words.
    func testAHeldTurnClosedInWords() {
        // The held words' own full stop stays; a comma before the phrase goes.
        XCTAssertEqual(VoiceText.closesHeldTurn("I want to move the tests that's it", heldWords: 6), "I want to move the tests")
        XCTAssertEqual(VoiceText.closesHeldTurn("I want to move the tests. That\u{2019}s it.", heldWords: 6), "I want to move the tests.")
        XCTAssertEqual(VoiceText.closesHeldTurn("Rename the file, that's all", heldWords: 3), "Rename the file")
        XCTAssertEqual(VoiceText.closesHeldTurn("Rename the file. That is it", heldWords: 3), "Rename the file.")
        XCTAssertEqual(VoiceText.closesHeldTurn("Zet de tests in een map, dat is het.", heldWords: 6), "Zet de tests in een map")
        XCTAssertEqual(VoiceText.closesHeldTurn("Zet de tests in een map dat was het", heldWords: 6), "Zet de tests in een map")
        XCTAssertEqual(VoiceText.closesHeldTurn("Zet de tests in een map. Dat is alles.", heldWords: 6), "Zet de tests in een map.")
        // More words than the phrase after the held ones: they went on.
        XCTAssertNil(VoiceText.closesHeldTurn("I want to move the tests and that's it", heldWords: 6))
        XCTAssertNil(VoiceText.closesHeldTurn("I want to move the tests and that's it", heldWords: 3))
        // The phrase alone, or not at the end, or a word that only starts like it.
        XCTAssertNil(VoiceText.closesHeldTurn("That's it.", heldWords: 0))
        XCTAssertNil(VoiceText.closesHeldTurn("That's it, move the tests", heldWords: 2))
        XCTAssertNil(VoiceText.closesHeldTurn("I want to move the tests that's items", heldWords: 5))
        XCTAssertNil(VoiceText.closesHeldTurn("I want to move what's it called", heldWords: 3))
        // The phrase was already there when it was held: not a closing.
        XCTAssertNil(VoiceText.closesHeldTurn("Move the tests, that's it", heldWords: 5))
    }

    /// The prompt asks for short replies and a way to say nothing: the
    /// silent outcome in the timing line, `stay_quiet` waiting for nothing.
    func testASilentReply() {
        var timing = VoiceText.ReplyTiming(kind: "turn", gateClosedAt: nil, quietBeforeGate: nil, turnEndedAt: nil, sentAt: Date())
        XCTAssertTrue(VoiceText.timingLine(timing, outcome: "done").hasSuffix("outcome=done"))
        timing.silent = true
        XCTAssertTrue(VoiceText.timingLine(timing, outcome: "done").hasSuffix("outcome=silent"))
        // Interrupted stays what it was; words said make it a reply.
        XCTAssertTrue(VoiceText.timingLine(timing, outcome: "interrupted").hasSuffix("outcome=interrupted"))
        timing.firstTextAt = Date()
        XCTAssertTrue(VoiceText.timingLine(timing, outcome: "done").hasSuffix("outcome=done"))
        XCTAssertFalse(VoiceText.waitsToBeHeard("stay_quiet"))
        XCTAssertEqual(VoiceText.toolKind("stay_quiet"), .acting)
    }

    /// A call-back's goodbye said before `call_back_when_done`: nothing
    /// after the call is said, and its answer says the goodbye is done.
    /// The owner's call of 2026-12-15 heard "I'll call once there's
    /// something for you." twice, said again after the tool's answer.
    func testACallBackGoodbyeIsSaidOnce() {
        XCTAssertTrue(VoiceText.callBackGoodbyeSaid(before: "I'll call once there's something for you."))
        XCTAssertFalse(VoiceText.callBackGoodbyeSaid(before: ""))
        XCTAssertFalse(VoiceText.callBackGoodbyeSaid(before: " \n"))
        // As the mind wrote it: what says nothing is no goodbye, or the
        // call hangs up without a word (review, 2026-12-16).
        XCTAssertFalse(VoiceText.callBackGoodbyeSaid(before: "<br>"))
        XCTAssertFalse(VoiceText.callBackGoodbyeSaid(before: "\n<BR />\n"))
        XCTAssertFalse(VoiceText.callBackGoodbyeSaid(before: "\u{1F44B}"))
        XCTAssertTrue(VoiceText.callBackGoodbyeSaid(before: "I'll call you.<br>"))
        // Held only once the goodbye came before the call.
        XCTAssertTrue(VoiceText.speaksAfter(tools: ["ask_agent"]))
        XCTAssertFalse(VoiceText.speaksAfter(tools: ["call_back_when_done"]))
        XCTAssertFalse(VoiceText.speaksAfter(tools: ["stay_quiet"]))

        let said = VoiceText.callBackSet(goodbyeSaid: true, agent: "Claude Code")
        XCTAssertTrue(said.contains("Your goodbye has been said"))
        XCTAssertTrue(said.contains("write nothing more"))
        XCTAssertFalse(said.contains("Say your goodbye now"))
        let owed = VoiceText.callBackSet(goodbyeSaid: false, agent: "Claude Code")
        XCTAssertTrue(owed.contains("Say your goodbye now"))
        XCTAssertFalse(owed.contains("write nothing more"))
        for text in [said, owed] {
            XCTAssertTrue(text.contains("Claude Code in this session"))
            XCTAssertFalse(text.contains("\u{2014}") || text.contains("\u{2013}"), text)
        }
    }

    /// An update that comes while the voice speaks: it breaks in at a
    /// sentence's end only with more than two seconds left, and the note
    /// says it wasn't the user, what was heard and what wasn't, without a
    /// dash.
    func testTheVoiceBreaksInOnItselfForAnUpdate() {
        XCTAssertFalse(VoiceText.breaksIn(secondsLeft: 0))
        XCTAssertFalse(VoiceText.breaksIn(secondsLeft: 2))
        XCTAssertTrue(VoiceText.breaksIn(secondsLeft: 2.1))
        XCTAssertLessThan(VoiceText.breakInTail, 0.2)
        let note = VoiceText.breakInNote(heard: "I've asked it to run the tests.", unsaid: "I'll tell you when it's done.")
        XCTAssertTrue(note.contains("came while you were speaking"))
        XCTAssertTrue(note.contains("the user didn't interrupt"))
        XCTAssertTrue(note.contains("\"I've asked it to run the tests.\""))
        XCTAssertTrue(note.contains("\"I'll tell you when it's done.\""))
        XCTAssertFalse(note.contains("\u{2014}"))
        XCTAssertFalse(note.contains("\u{2013}"))
        XCTAssertFalse(note.lowercased().contains("cut you off"))
        let long = VoiceText.breakInNote(heard: "Yes.", unsaid: String(repeating: "a", count: 700))
        XCTAssertTrue(long.contains(String(repeating: "a", count: 600) + "\u{2026}"))
    }

    /// What the mind is told with a turn that trailed off: short, in
    /// brackets, without a dash.
    func testTheTrailedOffNote() {
        XCTAssertEqual(VoiceText.trailedOffNote, "(They may have stopped mid-sentence.)")
        XCTAssertFalse(VoiceText.trailedOffNote.contains("\u{2014}"))
        XCTAssertFalse(VoiceText.trailedOffNote.contains("\u{2013}"))
    }

    /// The gate with an opening floor: a sound under it is kept out and
    /// counted once, with its loudest window; one over it opens and still
    /// closes on the fixed level's quiet; over the voice the stricter
    /// level stands.
    func testTheGateKeepsOutASoundUnderTheUsersLevel() {
        func feed(_ gate: inout VoiceText.Gate, _ parts: [(level: Float, seconds: Double)], overVoice: Bool = false,
                  floor: Float) -> [VoiceText.Gate.Change] {
            var changes: [VoiceText.Gate.Change] = []
            for part in parts {
                for _ in 0..<Int((part.seconds / 0.02).rounded()) {
                    if let change = gate.step(level: part.level, seconds: 0.02, overVoice: overVoice, floor: floor) { changes.append(change) }
                }
            }
            return changes
        }
        // The far voice of the call: -36 to -32 dBFS windows, the floor -34
        // (the user at -20, margin 14).
        var gate = VoiceText.Gate()
        XCTAssertTrue(feed(&gate, [(-70, 0.2), (-36, 0.1), (-33, 0.06), (-36, 0.2), (-70, 0.4)], floor: -34).isEmpty)
        XCTAssertEqual(gate.keptOut, 1)
        XCTAssertEqual(gate.keptOutLoudest, -33)
        // Without the floor the same sound opens it, as it did in the call.
        gate = VoiceText.Gate()
        XCTAssertEqual(feed(&gate, [(-70, 0.2), (-36, 0.1), (-33, 0.06), (-36, 0.2), (-70, 0.4)], floor: -160).map(\.talking), [true, false])
        XCTAssertEqual(gate.keptOut, 0)
        // The user at -20 opens it, and their soft tail at -38 keeps it
        // open: it closes on the fixed level's quiet, as before.
        gate = VoiceText.Gate()
        let changes = feed(&gate, [(-70, 0.2), (-20, 0.3), (-38, 0.4), (-70, 0.4)], floor: -34)
        XCTAssertEqual(changes.map(\.talking), [true, false])
        XCTAssertEqual(changes.last!.at - changes.last!.run, 0.2 + 0.3 + 0.4, accuracy: 0.001)
        XCTAssertEqual(gate.keptOut, 0)
        // Over the voice the floor raises only past -32: -30 is let in under
        // a floor of -34, kept out under one of -28.
        gate = VoiceText.Gate()
        XCTAssertEqual(feed(&gate, [(-70, 0.2), (-30, 0.3), (-70, 0.4)], overVoice: true, floor: -34).map(\.talking), [true, false])
        gate = VoiceText.Gate()
        XCTAssertTrue(feed(&gate, [(-70, 0.2), (-30, 0.3), (-70, 0.4)], overVoice: true, floor: -28).isEmpty)
        XCTAssertEqual(gate.keptOut, 1)
        // A sound kept out that grows loud enough opens it after all, and
        // isn't counted.
        gate = VoiceText.Gate()
        XCTAssertEqual(feed(&gate, [(-70, 0.2), (-36, 0.2), (-20, 0.2), (-70, 0.4)], floor: -34).map(\.talking), [true, false])
        XCTAssertEqual(gate.keptOut, 0)
    }

    /// Words heard with the gate shut are judged by whether their sound
    /// would have opened the gate at the user's opening level: the gate's
    /// own test on the kept windows, not their loudest one.
    func testWordsAreJudgedByTheGatesOwnTest() {
        var levels = VoiceText.Levels()
        var time = 0.0
        func add(_ level: Float, _ seconds: Double) {
            for _ in 0..<Int((seconds / 0.02).rounded()) {
                time += 0.02
                levels.add(level, endingAt: time, gateOpen: false)
            }
        }
        // 0 to 1 s: the far voice of the call, -36 with one window at -32.
        add(-70, 0.2); add(-36, 0.1); add(-32, 0.02); add(-36, 0.18); add(-70, 0.5)
        // 1 to 2 s: a soft word of the user's, -30 for 0.12 s.
        add(-70, 0.3); add(-30, 0.12); add(-70, 0.58)
        XCTAssertFalse(levels.wouldOpen(from: 0, through: 1, floor: -34))
        XCTAssertEqual(levels.around(from: 0, through: 1)?.peak, -32)
        XCTAssertTrue(levels.wouldOpen(from: 0, through: 1, floor: -42))
        XCTAssertTrue(levels.wouldOpen(from: 1, through: 2, floor: -34))
        XCTAssertFalse(levels.wouldOpen(from: 1, through: 2, floor: -29))
        // Half a second before a final's range reaches its words' sound.
        XCTAssertFalse(levels.wouldOpen(from: 1.45, through: 2, floor: -34))
        XCTAssertTrue(levels.wouldOpen(from: 1.45 - VoiceText.UserLevel.wordsSlack, through: 2, floor: -34))
        // A range that ends 0.08 s into a loud run: the quarter second after
        // it reaches the rest of the run.
        add(-70, 0.3); add(-15, 0.08); add(-15, 0.2); add(-70, 0.42)
        XCTAssertFalse(levels.wouldOpen(from: 2, through: 2.36, floor: -34))
        XCTAssertTrue(levels.wouldOpen(from: 2, through: 2.36 + VoiceText.UserLevel.wordsSlackAfter, floor: -34))
    }

    /// The user's level: a high percentile of each sent turn's open
    /// windows, the median of the last five, nothing before three; the
    /// opening level under it by the margin, never above the ceiling.
    func testTheUsersLevel() {
        func turn(_ high: Float, windows: Int = 50) -> VoiceText.Loudness {
            VoiceText.Loudness(median: high - 10, peak: high + 4, windows: windows, high: high)
        }
        var user = VoiceText.UserLevel()
        XCTAssertFalse(user.add(turn(-16)))
        XCTAssertFalse(user.add(turn(-24)))
        // Too few windows say nothing.
        XCTAssertFalse(user.add(turn(-5, windows: 5)))
        XCTAssertNil(user.level)
        XCTAssertNil(user.floor)
        XCTAssertTrue(user.add(turn(-13)))
        XCTAssertEqual(user.level, -16)
        XCTAssertEqual(user.floor, -16 - VoiceText.UserLevel.margin)
        // One loud turn of someone else's moves it little.
        user.add(turn(-17))
        user.add(turn(-5))
        XCTAssertEqual(user.level, -16)
        // Only the last five count.
        for _ in 0..<5 { user.add(turn(-22)) }
        XCTAssertEqual(user.level, -22)
        user.reset()
        XCTAssertNil(user.level)
        for high: Float in [-20, -19, -21] { user.add(turn(high)) }
        XCTAssertEqual(user.floor, -37)
        // A user learned very loud never lifts the opening level past the
        // ceiling.
        user.reset()
        for _ in 0..<3 { user.add(turn(-6)) }
        XCTAssertEqual(user.floor, VoiceText.UserLevel.ceiling)
    }

    /// Faint words: at or under the opening level that knows the user
    /// (the watching gate's while `gateKnowsTheUser` is off), less 8 dB, the user's level known or not, the voice playing or not.
    func testFaintWords() {
        typealias Faint = VoiceText.FaintWords
        // Not known yet, the voice quiet: the fixed opening level, -42,
        // less 8.
        XCTAssertEqual(Faint.highest(userLevel: nil, overVoice: false), -50)
        XCTAssertTrue(Faint.isFaint(peak: -50, userLevel: nil, overVoice: false))
        XCTAssertFalse(Faint.isFaint(peak: -49, userLevel: nil, overVoice: false))
        // Known at -20: the gate that knows the user opens from -37, so
        // faint at -45 or under.
        XCTAssertEqual(Faint.highest(userLevel: -20, overVoice: false), -45)
        XCTAssertTrue(Faint.isFaint(peak: -45, userLevel: -20, overVoice: false))
        XCTAssertFalse(Faint.isFaint(peak: -44, userLevel: -20, overVoice: false))
        // The user's softest words with the gate shut, 3 dB under where it
        // opens, are never faint.
        XCTAssertFalse(Faint.isFaint(peak: -40, userLevel: -20, overVoice: false))
        // A loud user: the opening level stops at its ceiling, -30. A
        // quiet one: it never goes under the fixed -42.
        XCTAssertEqual(Faint.highest(userLevel: -8, overVoice: false), -38)
        XCTAssertEqual(Faint.highest(userLevel: -30, overVoice: false), -50)
        // Over the voice the gate opens from -32, known or not: faint at
        // -40 or under, so the echo's own loudness is.
        XCTAssertEqual(Faint.highest(userLevel: nil, overVoice: true), -40)
        XCTAssertEqual(Faint.highest(userLevel: -20, overVoice: true), -40)
        XCTAssertTrue(Faint.isFaint(peak: -41, userLevel: -20, overVoice: true))
        XCTAssertFalse(Faint.isFaint(peak: -41, userLevel: -20, overVoice: false))
        XCTAssertFalse(Faint.isFaint(peak: -33, userLevel: -20, overVoice: true))
        // A loud user's opening level is above the voice's.
        XCTAssertEqual(Faint.highest(userLevel: -8, overVoice: true), -38)
    }

    /// The card opens, and stays, whole on its screen: clear of the Dock
    /// and the menu bar, moved the least that does it.
    func testTheCardIsFittedIntoView() {
        // A 2560 by 1440 screen with a 90pt Dock and a 30pt menu bar.
        let visible = CGRect(x: 0, y: 90, width: 2560, height: 1320)
        // Left at the bottom of a screen with no Dock: its lower part is
        // under this one's Dock. It comes up to 16pt above it, and stays
        // where it was across.
        XCTAssertEqual(VoiceText.cardFitted(CGRect(x: 44, y: 31, width: 420, height: 134), in: visible, inset: 16),
                       CGPoint(x: 44, y: 106))
        // In view already: left alone, against an edge or not.
        XCTAssertEqual(VoiceText.cardFitted(CGRect(x: 0, y: 90, width: 420, height: 134), in: visible, inset: 16),
                       CGPoint(x: 0, y: 90))
        XCTAssertEqual(VoiceText.cardFitted(CGRect(x: 900, y: 600, width: 420, height: 134), in: visible, inset: 16),
                       CGPoint(x: 900, y: 600))
        // Past the right edge and up under the menu bar: in from both.
        XCTAssertEqual(VoiceText.cardFitted(CGRect(x: 2300, y: 1350, width: 420, height: 134), in: visible, inset: 16),
                       CGPoint(x: 2560 - 16 - 420, y: 1410 - 16 - 134))
        // Left of a screen that begins elsewhere.
        XCTAssertEqual(VoiceText.cardFitted(CGRect(x: -500, y: 300, width: 420, height: 134),
                                            in: CGRect(x: -400, y: 0, width: 800, height: 600), inset: 16).x, -384)
        // Barely room: the gap is what there is, shared. No room: from the low side.
        XCTAssertEqual(VoiceText.cardFitted(CGRect(x: -50, y: 0, width: 420, height: 100),
                                            in: CGRect(x: 0, y: 0, width: 430, height: 600), inset: 16).x, 5)
        XCTAssertEqual(VoiceText.cardFitted(CGRect(x: 50, y: 0, width: 420, height: 100),
                                            in: CGRect(x: 0, y: 0, width: 400, height: 600), inset: 16).x, 0)
    }

    /// The loudness measured for the log: the open windows' median and
    /// peak, taken once, and the windows around words by where they ended.
    func testLevelsMeasuredForTheLog() {
        var levels = VoiceText.Levels()
        XCTAssertNil(levels.takeOpen())
        for (index, level) in [-50, -40, -30, -20, -45].enumerated() {
            levels.add(Float(level), endingAt: Double(index + 1) * 0.02, gateOpen: index > 0)
        }
        XCTAssertEqual(levels.takeOpen(), VoiceText.Loudness(median: -40, peak: -20, windows: 4, high: -20))
        XCTAssertNil(levels.takeOpen())
        XCTAssertEqual(levels.around(from: 0.03, through: 0.06), VoiceText.Loudness(median: -30, peak: -20, windows: 3))
        XCTAssertNil(levels.around(from: 5, through: 6))
        XCTAssertTrue(levels.reaches(back: 0.03))
        XCTAssertFalse(levels.reaches(back: 0.01))
        // Silence counts at the floor.
        levels.add(-160, endingAt: 0.12, gateOpen: true)
        XCTAssertEqual(levels.takeOpen()?.median, VoiceText.Levels.lowest)
        XCTAssertEqual(VoiceText.Loudness(median: -31.4, peak: -18.6, windows: 7).description, "median=-31 peak=-19 windows=7")
        XCTAssertEqual(VoiceText.Loudness(median: -31, peak: -18, windows: 7, high: -20.4).description, "median=-31 peak=-18 windows=7 p90=-20")
        // The 90th percentile of twenty windows: the eighteenth from the
        // quietest.
        for level in -40 ... -21 { levels.add(Float(level), endingAt: 1, gateOpen: true) }
        XCTAssertEqual(levels.takeOpen()?.high, -23)
    }

    /// A turn of punctuation alone has no words, and what the mind is told
    /// for one that cut in says so plainly, without a dash.
    func testATurnOfNoWords() {
        XCTAssertTrue(VoiceText.words(".").isEmpty)
        XCTAssertTrue(VoiceText.words(" ... ").isEmpty)
        XCTAssertFalse(VoiceText.takesTurn("."))
        XCTAssertFalse(VoiceText.noWordsNote.contains("\u{2014}"))
        XCTAssertFalse(VoiceText.noWordsNote.contains("\u{2013}"))
    }

    func testSmartTurnLanguages() {
        for identifier in ["en-US", "en_GB", "nl-NL", "nl", "de-DE", "zh-Hans-CN", "nb-NO", "pt-BR"] {
            XCTAssertTrue(VoiceText.smartTurnHears(language: identifier), identifier)
        }
        for identifier in ["sv-SE", "he-IL", "", "eng"] {
            XCTAssertFalse(VoiceText.smartTurnHears(language: identifier), identifier)
        }
        XCTAssertEqual(VoiceText.perMille(0.9304), 930)
        XCTAssertEqual(VoiceText.perMille(0.0005), 1)
        XCTAssertEqual(VoiceText.perMille(1), 1000)
    }

    /// The same words are the same turn without case or punctuation; a
    /// word more, a word changed or a number written as digits is not.
    func testTheSameWords() {
        XCTAssertTrue(VoiceText.sameWords("run the tests", "Run the tests."))
        XCTAssertTrue(VoiceText.sameWords("Can you, please, run it?", "can you please run it"))
        XCTAssertTrue(VoiceText.sameWords("don\u{2019}t stop", "Don't stop."))
        XCTAssertFalse(VoiceText.sameWords("run the test", "run the tests"))
        XCTAssertFalse(VoiceText.sameWords("run the tests", "run the tests please"))
        XCTAssertFalse(VoiceText.sameWords("what is two plus two", "What is 2 + 2?"))
        XCTAssertFalse(VoiceText.sameWords("yes", ""))
        XCTAssertTrue(VoiceText.sameWords("", " "))
    }

    /// A speculation is kept through a sound and through the same words,
    /// committed when the turn ends with them, and thrown away when they
    /// change: the user going on once the gate opened, recognition revising
    /// them while it stayed shut.
    func testWhatBecomesOfASpeculation() {
        func step(_ event: VoiceText.SpeculationEvent, opened: Bool = false) -> VoiceText.SpeculationStep {
            VoiceText.speculationStep(event, spoken: "run the tests", gateOpenedSince: opened)
        }
        XCTAssertEqual(step(.sound), .keep)
        XCTAssertEqual(step(.sound, opened: true), .keep)
        XCTAssertEqual(step(.words("Run the tests.")), .keep)
        XCTAssertEqual(step(.words("Run the tests."), opened: true), .keep)
        XCTAssertEqual(step(.words("run the tests please")), .abort(.revised))
        XCTAssertEqual(step(.words("run the tests and")), .abort(.revised))
        XCTAssertEqual(step(.words("run the tests and the build"), opened: true), .abort(.wentOn))
        XCTAssertEqual(step(.words("")), .abort(.revised))
        XCTAssertEqual(step(.turnEnded("Run the tests.")), .commit)
        XCTAssertEqual(step(.turnEnded("Run the tests."), opened: true), .commit)
        XCTAssertEqual(step(.turnEnded("Run the test.")), .abort(.revised))
        XCTAssertEqual(step(.turnEnded("Run the tests, then the build."), opened: true), .abort(.wentOn))
    }

    /// After a speculation thrown away while the turn goes on, the next
    /// message is the whole turn; otherwise the message it answered is
    /// withdrawn. Neither has a dash, as the mind copies what it reads.
    func testTheNoteAfterASpeculation() {
        let goesOn = VoiceText.speculationNote(turnGoesOn: true)
        let withdrawn = VoiceText.speculationNote(turnGoesOn: false)
        XCTAssertTrue(goesOn.contains("never heard"))
        XCTAssertTrue(goesOn.contains("whole turn so far"))
        XCTAssertTrue(withdrawn.contains("never heard"))
        XCTAssertTrue(withdrawn.contains("withdrawn"))
        // The message it opens is the user's own, never the withdrawn one
        // (2026-12-12: a real turn read as withdrawn).
        XCTAssertTrue(withdrawn.contains("answer it"))
        XCTAssertFalse(withdrawn.contains("don't act on it"))
        for note in [goesOn, withdrawn] {
            XCTAssertFalse(note.contains("\u{2014}") || note.contains("\u{2013}"), note)
            XCTAssertTrue(note.hasPrefix("(") && note.hasSuffix(")"), note)
        }
        for why in [VoiceText.SpeculationEnd.revised, .wentOn, .timeout, .error] { XCTAssertTrue(why.turnGoesOn, why.rawValue) }
        for why in [VoiceText.SpeculationEnd.echo, .pressed, .ended, .failed] { XCTAssertFalse(why.turnGoesOn, why.rawValue) }
    }

    // MARK: - Withdrawn turns

    /// Reading tools are harmless and always run; anything else acts.
    func testWhichToolsOnlyRead() {
        for name in ["check_agent", "search_this_call", "read_agent_session"] {
            XCTAssertEqual(VoiceText.toolKind(name), .reading, name)
        }
        for name in ["ask_agent", "draft_for_agent", "end_call", "pause_call", "call_back_when_done",
                     "a_tool_nobody_listed", ""] {
            XCTAssertEqual(VoiceText.toolKind(name), .acting, name)
        }
    }

    /// An acting tool runs for the wanted, committed turn, waits while it
    /// isn't committed, and is refused once its turn is gone: taken back,
    /// interrupted or replaced by the next one.
    func testAWithdrawnTurnCannotAct() {
        func decide(_ kind: VoiceText.ToolKind, turn: Int, wanted: Int, committed: Bool = true) -> VoiceText.ToolDecision {
            VoiceText.toolDecision(kind, turn: turn, wantedTurn: wanted, committed: committed)
        }
        XCTAssertEqual(decide(.acting, turn: 3, wanted: 3), .run)
        XCTAssertEqual(decide(.acting, turn: 3, wanted: 3, committed: false), .wait)
        // Taken back or interrupted: nothing is wanted.
        XCTAssertEqual(decide(.acting, turn: 3, wanted: 0), .refuse)
        XCTAssertEqual(decide(.acting, turn: 3, wanted: 0, committed: false), .refuse)
        // The user's next turn was sent: the old one's tools are late.
        XCTAssertEqual(decide(.acting, turn: 3, wanted: 4), .refuse)
        XCTAssertEqual(decide(.acting, turn: 3, wanted: 4, committed: false), .refuse)
        // A call from no running turn.
        XCTAssertEqual(decide(.acting, turn: 0, wanted: 0), .refuse)
        // Reading runs whatever became of its turn.
        XCTAssertEqual(decide(.reading, turn: 3, wanted: 0), .run)
        XCTAssertEqual(decide(.reading, turn: 3, wanted: 3, committed: false), .run)
        XCTAssertEqual(decide(.reading, turn: 0, wanted: 0), .run)
    }

    /// A send waits for the words before it to be heard and the cancel
    /// window after; without words before it, it runs at once; stalled, it
    /// is refused. Not committed or withdrawn decides first, as before.
    func testAnActingToolWaitsToBeHeard() {
        func decide(_ announcement: VoiceText.Announcement, kind: VoiceText.ToolKind = .acting, wanted: Int = 3,
                    committed: Bool = true) -> VoiceText.ToolDecision {
            VoiceText.toolDecision(kind, turn: 3, wantedTurn: wanted, committed: committed, announcement: announcement)
        }
        XCTAssertEqual(decide(.none), .run)
        XCTAssertEqual(decide(.heard), .run)
        XCTAssertEqual(decide(.pending), .wait)
        XCTAssertEqual(decide(.stalled), .refuse)
        // Paused by a sound while it waits: the sound decides first.
        XCTAssertEqual(decide(.heard, committed: false), .wait)
        XCTAssertEqual(decide(.stalled, committed: false), .wait)
        // Talked over or taken back while it waits: refused.
        XCTAssertEqual(decide(.pending, wanted: 0), .refuse)
        XCTAssertEqual(decide(.heard, wanted: 4), .refuse)
        // Reading never waits.
        XCTAssertEqual(decide(.pending, kind: .reading), .run)
        XCTAssertEqual(decide(.stalled, kind: .reading), .run)
    }

    /// A kept speculation's acting tool with nothing said before it waits
    /// while its turn's late words may still join; with words before it,
    /// the cancel window decides; reading never waits.
    func testAKeptSpeculationsToolWaitsForLateWords() {
        func decide(_ announcement: VoiceText.Announcement, kind: VoiceText.ToolKind = .acting, wanted: Int = 3,
                    late: Bool) -> VoiceText.ToolDecision {
            VoiceText.toolDecision(kind, turn: 3, wantedTurn: wanted, committed: true, announcement: announcement,
                                   lateWordsMayJoin: late)
        }
        XCTAssertEqual(decide(.none, late: true), .wait)
        XCTAssertEqual(decide(.none, late: false), .run)
        XCTAssertEqual(decide(.heard, late: true), .run)
        XCTAssertEqual(decide(.pending, late: true), .wait)
        XCTAssertEqual(decide(.none, wanted: 0, late: true), .refuse)
        XCTAssertEqual(decide(.none, kind: .reading, late: true), .run)
    }

    func testTheAnnouncementIsHeardAfterTheCancelWindow() {
        let now = Date(timeIntervalSince1970: 5_000)
        func at(_ seconds: TimeInterval) -> Date { now.addingTimeInterval(seconds) }
        // Nothing said before the tool: nothing to wait for.
        XCTAssertEqual(VoiceText.announcement(said: false, overAt: nil, lastProgress: at(-10), now: now), .none)
        // Still playing, the voice moving.
        XCTAssertEqual(VoiceText.announcement(said: true, overAt: nil, lastProgress: at(-0.1), now: now), .pending)
        // Played, inside the window, and just past it.
        XCTAssertEqual(VoiceText.announcement(said: true, overAt: at(-0.69), lastProgress: at(-0.69), now: now), .pending)
        XCTAssertEqual(VoiceText.announcement(said: true, overAt: at(-0.7), lastProgress: at(-0.7), now: now), .heard)
        // Played long ago: no extra wait.
        XCTAssertEqual(VoiceText.announcement(said: true, overAt: at(-5), lastProgress: at(-5), now: now), .heard)
        // Not played, and no progress for the stall limit.
        XCTAssertEqual(VoiceText.announcement(said: true, overAt: nil, lastProgress: at(-2.9), now: now), .pending)
        XCTAssertEqual(VoiceText.announcement(said: true, overAt: nil, lastProgress: at(-3), now: now), .stalled)
        // When to look again: the window's end, or the stall limit.
        XCTAssertEqual(VoiceText.announcementWake(overAt: at(-0.2), lastProgress: at(-1)).timeIntervalSince(now), 0.5, accuracy: 0.001)
        XCTAssertEqual(VoiceText.announcementWake(overAt: nil, lastProgress: at(-1)).timeIntervalSince(now), 2, accuracy: 0.001)
    }

    /// A tool call that came before its own start in the stream waits for
    /// it, so the words before it are known, but not for ever.
    func testAToolCallWaitsForItsStreamToCatchUp() {
        XCTAssertFalse(VoiceText.streamCaughtUp(toolStarts: 0, ordinal: 1, waited: 0))
        XCTAssertTrue(VoiceText.streamCaughtUp(toolStarts: 1, ordinal: 1, waited: 0))
        // The second call of the turn, the stream on its first.
        XCTAssertFalse(VoiceText.streamCaughtUp(toolStarts: 1, ordinal: 2, waited: 0.49))
        XCTAssertTrue(VoiceText.streamCaughtUp(toolStarts: 2, ordinal: 2, waited: 0))
        // A stream that never says: on at the limit.
        XCTAssertTrue(VoiceText.streamCaughtUp(toolStarts: 0, ordinal: 1, waited: VoiceText.streamLeadLimit))
    }

    /// Typing into the session waits to be heard; hanging up, the pause and a
    /// callback already wait for the voice to finish; reading never waits;
    /// an unknown tool does.
    func testWhichToolsWaitToBeHeard() {
        for name in ["ask_agent", "draft_for_agent", "a_tool_nobody_listed"] {
            XCTAssertTrue(VoiceText.waitsToBeHeard(name), name)
        }
        for name in ["end_call", "pause_call", "call_back_when_done", "check_agent", "search_this_call",
                     "read_agent_session"] {
            XCTAssertFalse(VoiceText.waitsToBeHeard(name), name)
        }
    }

    func testAnyWordsTakeBackAReplyNotYetHeard() {
        // Held, or still being thought of: "yes" answers the question before.
        XCTAssertTrue(VoiceText.takesTurnBack("Yes.", replyHeard: false))
        XCTAssertTrue(VoiceText.takesTurnBack("mhm", replyHeard: false))
        XCTAssertTrue(VoiceText.takesTurnBack("no wait", replyHeard: false))
        // A sound with no words doesn't.
        XCTAssertFalse(VoiceText.takesTurnBack("", replyHeard: false))
        XCTAssertFalse(VoiceText.takesTurnBack(" ... ", replyHeard: false))
        // Over a reply being heard, "yes" is listening, as before.
        XCTAssertFalse(VoiceText.takesTurnBack("Yes.", replyHeard: true))
        XCTAssertFalse(VoiceText.takesTurnBack("mhm", replyHeard: true))
        XCTAssertTrue(VoiceText.takesTurnBack("no wait", replyHeard: true))
        XCTAssertEqual(VoiceText.takesTurnBack("Yes.", replyHeard: true), VoiceText.takesTurn("Yes."))
    }

    // MARK: - What Claude Code is doing now

    private func turnTranscript(_ entries: [[String: Any]]) -> Data {
        let lines = entries.map { String(data: try! JSONSerialization.data(withJSONObject: $0), encoding: .utf8)! }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    private func assistant(_ blocks: [[String: Any]], at stamp: String) -> [String: Any] {
        ["type": "assistant", "timestamp": stamp, "message": ["role": "assistant", "content": blocks]]
    }

    /// Early in a turn the newest text in the transcript is the previous
    /// turn's summary. Handed over as "its last message", the voice said
    /// Claude Code was done while it was still working.
    func testActivityIgnoresThePreviousTurnsMessage() {
        let data = turnTranscript([
            ["type": "user", "message": ["role": "user", "content": "Fix the login test"]],
            assistant([["type": "text", "text": "Fixed. All tests pass."]], at: "2026-12-11T10:00:00.000Z"),
            ["type": "user", "message": ["role": "user", "content": "Now add timing logs"]],
            assistant([["type": "tool_use", "id": "1", "name": "Edit",
                        "input": ["file_path": "/Users/me/app/VoiceListener.swift"]]], at: "2026-12-11T10:01:00.500Z"),
            ["type": "user", "message": ["role": "user", "content": [["type": "tool_result", "tool_use_id": "1", "content": "ok"]]]],
        ])
        let activity = VoiceText.claudeActivity(data)
        XCTAssertNil(activity.messageThisTurn)
        XCTAssertEqual(activity.lastStep, "editing VoiceListener.swift")
        XCTAssertEqual(activity.lastEntryAt, ISO8601DateFormatter().date(from: "2026-12-11T10:01:00Z")?.addingTimeInterval(0.5))
    }

    func testActivityKeepsWhatWasSaidThisTurn() {
        let data = turnTranscript([
            ["type": "user", "message": ["role": "user", "content": "Run the tests"]],
            assistant([["type": "text", "text": "Running them now."],
                       ["type": "tool_use", "id": "2", "name": "Bash",
                        "input": ["command": "xcodebuild test", "description": "Run the unit tests"]]], at: "2026-12-11T10:02:00Z"),
        ])
        let activity = VoiceText.claudeActivity(data)
        XCTAssertEqual(activity.messageThisTurn, "Running them now.")
        XCTAssertEqual(activity.lastStep, "running: Run the unit tests")
    }

    /// A turn that ended with background agents still running reports
    /// `working`, not `done`; the transcript's `turn_duration` line says
    /// it is over and how many agents it left (2026-12-12, 21:22).
    func testActivityKnowsATurnEndedWithAgentsRunning() {
        let ended = turnTranscript([
            ["type": "user", "message": ["role": "user", "content": "Start two research agents"]],
            assistant([["type": "text", "text": "Both are running; I'll report back."]], at: "2026-12-12T02:20:03Z"),
            ["type": "system", "subtype": "turn_duration", "durationMs": 5027, "pendingBackgroundAgentCount": 2,
             "timestamp": "2026-12-13T02:20:04.000Z"],
            ["type": "attachment", "timestamp": "2026-12-13T02:20:04.100Z"],
        ])
        let activity = VoiceText.claudeActivity(ended)
        XCTAssertEqual(activity.ended?.agents, 2)
        XCTAssertEqual(activity.ended?.at, ISO8601DateFormatter().date(from: "2026-12-13T02:20:04Z"))
        XCTAssertEqual(activity.messageThisTurn, "Both are running; I'll report back.")

        // A turn begun after it (a background agent's news) is running.
        let again = turnTranscript([
            ["type": "system", "subtype": "turn_duration", "pendingBackgroundAgentCount": 1,
             "timestamp": "2026-12-13T02:20:04.000Z"],
            ["type": "user", "message": ["role": "user", "content": "<task-notification>done</task-notification>"]],
            assistant([["type": "tool_use", "id": "3", "name": "Read", "input": ["file_path": "/a/b.swift"]]],
                      at: "2026-12-13T02:21:00Z"),
        ])
        XCTAssertNil(VoiceText.claudeActivity(again).ended)
    }

    /// The wake rule (review of 2026-12-12, the cautious form): each
    /// phrase, wakes or not, and what is said after it.
    func testWakeRule() {
        let wakes: [(String, String)] = [
            ("hey Claude", ""),
            ("Hey Claude, what's the status?", "what's the status"),
            ("H\u{00E9} Claude", ""),
            ("Okay Claude", ""),
            ("Hi Claude, are the tests done", "are the tests done"),
            ("Yo Claude", ""),
            ("Hey there Claude", ""),
            ("Excuse me Claude, one thing", "one thing"),
            ("Hey cloud", ""),
            ("Hey Claud, are you there?", ""),
            ("Hey Claude's", ""),
            ("Uh, hey Claude, what's new", "what's new"),
            ("Yeah, hey Claude", ""),
            ("Hmm, I'm back", ""),
            ("Alright, wake up", ""),
            ("Okay, wake up.", ""),
            ("Wake up", ""),
            ("Are you there?", ""),
            ("I\u{2019}m back, where were we", "where were we"),
            ("Okay, hey wortel", ""),
            ("Wortel, wake up", ""),
            ("Claude", ""),
            ("Claude?", ""),
            ("Claude, wake up", ""),
            ("Claude wake up", ""),
            ("Claude, I'm back", ""),
            ("Claude, are you there", ""),
            ("Claude, what's the status", "what's the status"),
            ("Claude, I'm back. What did the tests say?", "What did the tests say"),
            ("Hello? Claude?", ""),
            ("See you later. Hey Claude, I'm back.", ""),
            // Dutch.
            ("Hoi Claude, wat is de status", "wat is de status"),
            ("H\u{00E9} Claude", ""),
            ("Ja, hoi Claude", ""),
            // "Ben je er" is a wake phrase, as "are you there" is (2026-12-12).
            ("Klaud, ben je er?", ""),
            ("Claude, ben je er?", ""),
            ("Tot straks! H\u{00E9} Claude, hoe staat het?", "hoe staat het"),
            // Digits, paths and hyphens after the phrase are kept as said
            // (2026-12-12 review).
            ("Hey Claude, what's 2 plus 2?", "what's 2 plus 2"),
            ("Claude, run the 3 failing tests", "run the 3 failing tests"),
            ("Hey Claude, open src/main.swift", "open src/main.swift"),
            ("Hey Claude, is the build-script done?", "is the build-script done"),
        ]
        for (turn, rest) in wakes {
            for agent in [nil, "pi", "codex"] { XCTAssertEqual(VoiceText.afterWake(turn, agent: agent), rest, "\(turn) \(agent ?? "")") }
        }
        let asleep = [
            "Cloud storage is cheap",
            "So cloud costs went up",
            "Claude Monet painted that",
            "Claude's done",
            "Claude's back, let's go",
            "Claude is great",
            "Claude said the tests pass",
            "Claude what's the status",
            "Yeah, Claude Code is slow",
            "Hey Claude Code is slow",
            "Claude Code, wake up",
            "I asked it. Claude said the tests pass.",
            "I told Claude to wake up the server",
            "Then I said hey Claude",
            "Tell them I'm back",
            "um uh oh wake up",
            "Clawed back the costs",
            "Claw, wake up",
            "I was talking to someone else",
            "",
            // Dutch.
            "Claude is klaar",
            "Claude zegt dat de tests slagen",
            "Ik heb Claude gevraagd om wakker te worden",
            "Nou, Claude Code is traag",
        ]
        for turn in asleep {
            for agent in [nil, "pi", "codex"] { XCTAssertNil(VoiceText.afterWake(turn, agent: agent), "\(turn) \(agent ?? "")") }
        }
    }

    /// Stretches: a later one may open with a greeting and the name or a
    /// wake phrase (late words of an ignored turn in front); the name alone
    /// wakes only opening the turn, with a pause after it.
    func testWakeInTheTurnsStretches() {
        XCTAssertEqual(VoiceText.afterWake("and then he left hey Claude what's the status",
                                           stretches: ["and then he left", "hey Claude what's the status"]),
                       "what's the status")
        XCTAssertEqual(VoiceText.afterWake("dus dat was het hoi Claude ben je er",
                                           stretches: ["dus dat was het", "hoi Claude ben je er"]), "")
        XCTAssertEqual(VoiceText.afterWake("and then he left wake up", stretches: ["and then he left", "wake up"]), "")
        // The name alone, then a pause: said to it.
        XCTAssertEqual(VoiceText.afterWake("Claude what's the status", stretches: ["Claude", "what's the status"]),
                       "what's the status")
        XCTAssertEqual(VoiceText.afterWake("uh Claude what's the status", stretches: ["uh Claude", "what's the status"]),
                       "what's the status")
        // The name alone opening a later stretch: talk about it.
        XCTAssertNil(VoiceText.afterWake("I told Claude to wake up the server",
                                         stretches: ["I told", "Claude to wake up the server"]))
        XCTAssertNil(VoiceText.afterWake("dus Claude zegt dat het klaar is", stretches: ["dus", "Claude zegt dat het klaar is"]))
        // In one stretch with the rest, no comma: asleep.
        XCTAssertNil(VoiceText.afterWake("Claude what's the status", stretches: ["Claude what's the status"]))
    }

    /// The pause line's echo doesn't resume it: by where the words' sound
    /// began against where the voice went quiet, and by the clock only
    /// when that isn't known. The owner's call of 2026-12-12: asleep, the
    /// voice quiet at 225.502 s, a final of two words from 226.670 to
    /// 227.810 (the gate open at 226.916, the voice off), 3 s after the
    /// sleep line: the user, and it wakes.
    func testThePauseLinesEchoDoesNotResumeIt() {
        let line = "Okay, I'll be quiet. Say hey Claude when you need me."
        let quiet = 225.502
        // The call's numbers: begun 1.2 s after the voice went quiet.
        XCTAssertFalse(VoiceText.wakeIsThePauseLine("hey Claude", line: line, wordsStart: 226.670, voiceQuietAt: quiet, after: 2.9))
        XCTAssertFalse(VoiceText.wakeIsThePauseLine("hey Claude", line: line, wordsStart: quiet + VoiceText.pauseEchoTail,
                                                     voiceQuietAt: quiet, after: 1))
        // Begun while the voice played, or in its tail: the line come back.
        XCTAssertTrue(VoiceText.wakeIsThePauseLine("hey Claude when you need me", line: line, wordsStart: 223.010,
                                                    voiceQuietAt: quiet, after: 1.5))
        XCTAssertTrue(VoiceText.wakeIsThePauseLine("hey Claude", line: line, wordsStart: quiet + VoiceText.pauseEchoTail - 0.01,
                                                    voiceQuietAt: quiet, after: 1))
        // The voice still playing: the echo test alone.
        XCTAssertTrue(VoiceText.wakeIsThePauseLine("hey Claude", line: line, wordsStart: 225.0, voiceQuietAt: nil, after: 0.5))
        // Other words, or no line: not the line.
        XCTAssertFalse(VoiceText.wakeIsThePauseLine("hey Claude, what's the status", line: line, wordsStart: 225.0,
                                                     voiceQuietAt: quiet, after: 2))
        XCTAssertFalse(VoiceText.wakeIsThePauseLine("hey Claude", line: "", wordsStart: 225.0, voiceQuietAt: quiet, after: 1))
        // No start: by the clock, as before.
        XCTAssertTrue(VoiceText.wakeIsThePauseLine("hey Claude", line: line, wordsStart: nil, voiceQuietAt: quiet, after: 4))
        XCTAssertFalse(VoiceText.wakeIsThePauseLine("hey Claude", line: line, wordsStart: nil, voiceQuietAt: quiet,
                                                     after: VoiceText.pauseEchoWindow))
        // The tail is the echo rule's own.
        XCTAssertEqual(VoiceText.pauseEchoTail, VoiceText.voiceTailGrace + VoiceText.openingMargin, accuracy: 1e-9)
    }

    /// After a greeting, a word that sounds like the name wakes it, and the
    /// greeting may be misheard too; a greeting and an ordinary word don't,
    /// and the name alone stays as strict as it was.
    func testAMisheardNameWakesItAfterAGreeting() {
        let wakes = [
            "Hay Claude", "Hei Claude", "He Claude", "Eh Claude", "A Claude", "Ay Claude", "H\u{00E9} clod",
            "Hello cloud", "Hallo Klaut", "Hey clawd", "Hey clawed", "Hey claw", "Hey clout", "Hey clot", "Hey cloth",
            "Hey Clyde", "Hey glowed", "A cloud", "Hey Claudes", "Hey Clode", "Hey klaude", "Uh, a cloud",
        ]
        for turn in wakes {
            for agent in [nil, "pi", "codex"] { XCTAssertEqual(VoiceText.afterWake(turn, agent: agent), "", "\(turn) \(agent ?? "")") }
        }
        XCTAssertEqual(VoiceText.afterWake("A cloud, what's the status?"), "what's the status")
        XCTAssertEqual(VoiceText.afterWake("So that was it. Hay clod, are the tests done?"), "are the tests done")
        XCTAssertEqual(VoiceText.afterWake("so that was it hey clyde are the tests done",
                                           stretches: ["so that was it", "hey clyde are the tests done"]), "are the tests done")
        let asleep = [
            "Hey there", "Hey, glad you're back", "Okay glad that's done", "Hey close the door", "Hello class",
            "A clock is ticking", "Hey Clay", "Hey, color me surprised", "Hello world", "Hey clue", "A lot of clouds",
            "Hey, can you hear me", "Eh, never mind",
            // A name-like word only after a greeting, and only at a start.
            "Cloud, wake up", "Clod?", "Clyde", "Glowed", "I said hey cloud", "The sky said a cloud",
        ]
        for turn in asleep {
            for agent in [nil, "pi", "codex"] { XCTAssertNil(VoiceText.afterWake(turn, agent: agent), "\(turn) \(agent ?? "")") }
        }
        XCTAssertTrue(VoiceText.soundsLikeTheName("claude's"))
        XCTAssertFalse(VoiceText.soundsLikeTheName("glad"))
        XCTAssertFalse(VoiceText.soundsLikeTheName("code"))
    }

    // MARK: The wake phrase follows the session's agent (2026-12-13)

    /// Each spelling the recognisers wrote for the agent's name, after a
    /// greeting, wakes a call in that agent's session, and only there:
    /// "pie" or "codex" heard in another session is no wake.
    func testTheAgentsNameAfterAGreetingWakesItsOwnSession() {
        for (agent, spellings) in VoiceText.wakeAgentSpellings {
            let other = agent == "pi" ? "codex" : "pi"
            for spelling in spellings {
                for greeting in ["hey", "hi", "okay", "he", "hoi", "oke", "high"] {
                    let turn = "\(greeting) \(spelling)"
                    XCTAssertEqual(VoiceText.afterWake(turn, agent: agent), "", turn)
                    XCTAssertNil(VoiceText.afterWake(turn, agent: other), "\(turn) in a \(other) session")
                    XCTAssertNil(VoiceText.afterWake(turn, agent: "claude"), "\(turn) in a Claude session")
                    XCTAssertNil(VoiceText.afterWake(turn), turn)
                }
                // Never the name alone, nor after "a".
                XCTAssertNil(VoiceText.afterWake(spelling, agent: agent), spelling)
                XCTAssertNil(VoiceText.afterWake("\(spelling), what's the status?", agent: agent), spelling)
                XCTAssertNil(VoiceText.afterWake("a \(spelling)", agent: agent), "a \(spelling)")
            }
        }
    }

    /// What the recognisers wrote for the phrases, as they wrote it
    /// (generated speech, 2026-12-13): each wakes the agent's session, with
    /// the rest of the turn after it.
    func testWhatTheRecognisersWroteWakes() {
        let pi = [
            "Hey Pie": "", "Okay, Pi": "", "Hi P.": "", "Hey Pi. Hey Pi": "Hey Pi", "Okay P Okay, P.": "Okay, P",
            "hey pie, what is the status?": "what is the status", "Hey Pai.": "", 
            "Okepi": "", "Hipi, hoe staat het?": "hoe staat het", "Voy P": "",
        ]
        for (turn, rest) in pi { XCTAssertEqual(VoiceText.afterWake(turn, agent: "pi"), rest, turn) }
        let codex = [
            "hey Kodex": "", "High Codex": "", "Okay, codics": "", "hi Kodak": "", "Hé Dex": "",
            "Hey Kodex, are you done?": "are you done", "Heekodex, ben je klaar?": "ben je klaar",
            "Hooi codex.": "", "Okay code. Okay codecs.": "", "Hey, Cordex, when you climb?": "when you climb",
        ]
        for (turn, rest) in codex { XCTAssertEqual(VoiceText.afterWake(turn, agent: "codex"), rest, turn) }
        // OpenCode's name as written, one word or two (not measured).
        let openCode = [
            "Hey OpenCode": "", "Hey, open code.": "", "Okay open code, are you done?": "are you done",
            "Hi OpenCode. Wake up": "", "uh, hey open code what's the status": "what's the status",
        ]
        for (turn, rest) in openCode { XCTAssertEqual(VoiceText.afterWake(turn, agent: "opencode"), rest, turn) }
        for turn in ["open code", "Open the code", "hey open", "hey there open code", "I'll open code review", "Hey, open the code."] {
            XCTAssertNil(VoiceText.afterWake(turn, agent: "opencode"), turn)
        }
        // Deliberate, and known: a greeting and the name's spelling wake
        // the agent's session whatever follows.
        XCTAssertEqual(VoiceText.afterWake("okay pie chart", agent: "pi"), "chart")
        XCTAssertEqual(VoiceText.afterWake("hey, codec", agent: "codex"), "")
        // "Hey Claude" still wakes either session.
        for agent in ["pi", "codex", "opencode"] {
            XCTAssertEqual(VoiceText.afterWake("Hey Claude.", agent: agent), "", agent)
            XCTAssertEqual(VoiceText.afterWake("Hey Klaw. Hey Claude.", agent: agent), "Hey Claude", agent)
            XCTAssertEqual(VoiceText.afterWake("Claude, what's the status?", agent: agent), "what's the status", agent)
        }
    }

    /// The near-misses, as the recognisers wrote them (2026-12-13): none
    /// wakes a Pi or a Codex session.
    func testTheNearMissesWakeNoAgentsSession() {
        let heard = [
            // "okay bye", "hey, by the way"
            "OK bye", "Okay, by", "Okay, boy", "Okay, buddy", "OK, Bobby", "Okay, Bah", "Hey, by the way", "Hey, B",
            "Hey, bam tv?", "Hey, Bay T", "hey by the way",
            // "happy", "pie chart", "pay"
            "Happy.", "Haby", "Pie chart.", "P chart.", "hi Chad", "hi John", "Hi chocolate. Pie chart.", "Okay. Pay. Hey.",
            "Pay.", "Hey. Hey,", "pie pie", "pie, chopped", "By charge",
            // "code", "codecs are fine", "the codex"
            "Code.", "Code? Could be. Code?", "Codecs are fine.", "Codex Arafin", "Codex of Codecs are fine.",
            "The Codex", "the code X", "De Kodex", "The codec The Codex", "Called the colour. Code.",
            // Said to the room.
            "hip replacement is booked", "okay, code looks fine", "a pie for dessert", "hey pa, look", "Hey Kai.",
            // People's names and words the names are in (review of 50838412).
            "hoi Piet", "Hé Piet", "hey Pete", "Hey Pete.", "hey Kobe", "okapi", "hippie", "Okapi, what's that?",
            // Two-word greetings, which a sentence goes on from.
            "hey there pie", "excuse me pi", "hey there codex", "excuse me, kodex",
        ]
        for turn in heard {
            for agent in ["pi", "codex"] { XCTAssertNil(VoiceText.afterWake(turn, agent: agent), "\(turn) in a \(agent) session") }
        }
    }

    /// The card names the agent's wake phrase in a Pi or Codex session, and
    /// the mind is told both.
    func testTheWakePhraseIsNamedForTheAgent() {
        XCTAssertEqual(VoiceText.quietStatus(.paused, agent: "pi"), "Paused. \u{201C}Hey Pi\u{201D} resumes")
        XCTAssertEqual(VoiceText.quietStatus(.paused, agent: "codex"), "Paused. \u{201C}Hey Codex\u{201D} resumes")
        XCTAssertEqual(VoiceText.quietStatus(.paused, agent: "claude"), "Paused. \u{201C}Hey Claude\u{201D} resumes")
        XCTAssertEqual(VoiceText.quietStatus(.paused, agent: "opencode"), "Paused. \u{201C}Hey OpenCode\u{201D} resumes")
        XCTAssertEqual(VoiceText.quietStatus(.paused, agent: "crush"), "Paused. \u{201C}Hey Claude\u{201D} resumes")
        XCTAssertEqual(VoiceText.wakeSaid(agent: "opencode"), "hey OpenCode or hey Claude")
        XCTAssertEqual(VoiceText.wakeShape("hey open code what's up", agent: "opencode").nameSecond, true)
        XCTAssertEqual(VoiceText.quietStatus(.paused, muted: true, agent: "pi"), "Paused and muted. Press play to resume")
        XCTAssertEqual(VoiceText.pausedHint(agent: "pi"), "Say \u{201C}Hey Pi\u{201D} or press play")
        XCTAssertEqual(VoiceText.pausedHint(agent: nil), "Say \u{201C}Hey Claude\u{201D} or press play")
        XCTAssertEqual(VoiceText.wakeCall(agent: "codex"), "Hey Codex")
        XCTAssertEqual(VoiceText.wakeSaid(agent: "pi"), "hey Pi or hey Claude")
        XCTAssertEqual(VoiceText.wakeSaid(agent: "claude"), "hey Claude")
        // The paused label's short forms still fit as before.
        XCTAssertEqual(VoiceText.labelForms(VoiceText.quietStatus(.paused, agent: "codex"))[1], "Paused")
        XCTAssertEqual(VoiceText.wakeShape("hey kodex what's up", agent: "codex").nameSecond, true)
        XCTAssertEqual(VoiceText.wakeShape("hey kodex what's up", agent: "pi").nameSecond, false)
    }

    /// The shape a turn heard paused is logged with: counts and yes or no.
    func testTheShapeOfATurnHeardPaused() {
        func shape(_ turn: String) -> [Int] {
            let found = VoiceText.wakeShape(turn)
            return [found.words, found.greeting ? 1 : 0, found.nameSecond ? 1 : 0]
        }
        XCTAssertEqual(shape("uh hey Clay what's up"), [5, 1, 0])
        XCTAssertEqual(shape("Hey Claude Code is slow"), [5, 1, 1])
        XCTAssertEqual(shape("excuse me clod"), [3, 1, 1])
        XCTAssertEqual(shape("The tests pass"), [3, 0, 0])
        XCTAssertEqual(shape(""), [0, 0, 0])
    }

    func testDroppingTheWordsATurnTook() {
        XCTAssertEqual(VoiceText.dropping(3, wordsFrom: "thanks for that now check it"), "now check it")
        XCTAssertEqual(VoiceText.dropping(0, wordsFrom: "hello there"), "hello there")
        XCTAssertEqual(VoiceText.dropping(5, wordsFrom: "only three words"), "")
    }

    func testDroppingHandedWordsFindsTheLastOne() {
        // As handed on.
        XCTAssertEqual(VoiceText.dropping(handed: ["thanks", "for", "that"], from: "Thanks for that, now check it"),
                       "now check it")
        // Two words became one: a count of three would take "now".
        XCTAssertEqual(VoiceText.dropping(handed: ["all", "right", "then"], from: "Alright then now please"),
                       "now please")
        // One became two: a count would leave "then" in.
        XCTAssertEqual(VoiceText.dropping(handed: ["alright", "then"], from: "All right then do it"), "do it")
        // The last word revised away: by count, as it still begins alike.
        XCTAssertEqual(VoiceText.dropping(handed: ["run", "the", "test"], from: "Run the tests and push"), "and push")
        // Neither the last word nor the first: new words only, all kept.
        XCTAssertEqual(VoiceText.dropping(handed: ["hello", "there"], from: "How are you"), "How are you")
        XCTAssertEqual(VoiceText.dropping(handed: [], from: "hello there"), "hello there")
        XCTAssertEqual(VoiceText.dropping(handed: ["one"], from: ""), "")
        // Far fewer words than were handed on: nothing new yet.
        XCTAssertEqual(VoiceText.dropping(handed: ["a", "b", "c", "d", "e", "f"], from: "a"), "")
    }

    /// The card stays out through a mute and a pause alike (2026-12-13):
    /// it used to shrink into the titlebar's button while asleep. It goes
    /// into the button only when the owner hides it, and stays there.
    func testTheCardGoesIntoTheButtonOnlyWhenHidden() {
        XCTAssertEqual(VoiceText.cardPlace(hidden: false), .out)
        XCTAssertEqual(VoiceText.cardPlace(hidden: true), .inButton)
    }

    /// The mic mutes and unmutes, pause pauses and resumes: each its own
    /// switch, whatever the other is. The titlebar's button and the menu
    /// bar pause and resume; only the mic unmutes.
    func testWhatTheMicAndPauseDo() {
        for paused in [false, true] {
            XCTAssertEqual(VoiceText.quietStep(.mic, muted: false, paused: paused), .mute)
            XCTAssertEqual(VoiceText.quietStep(.mic, muted: true, paused: paused), .unmute)
        }
        for muted in [false, true] {
            XCTAssertEqual(VoiceText.quietStep(.pause, muted: muted, paused: false), .pause)
            XCTAssertEqual(VoiceText.quietStep(.pause, muted: muted, paused: true), .resume)
        }
        XCTAssertEqual(VoiceText.toggleStep(paused: false), .pause)
        XCTAssertEqual(VoiceText.toggleStep(paused: true), .resume)
        XCTAssertNil(VoiceText.quietLook(muted: false, paused: false))
        XCTAssertEqual(VoiceText.quietLook(muted: true, paused: false), .muted)
        XCTAssertEqual(VoiceText.quietLook(muted: false, paused: true), .paused)
        XCTAssertEqual(VoiceText.quietLook(muted: true, paused: true), .paused, "the pause says more")
    }

    /// Each is lit while its own is on, and says what a press does.
    func testTheMicIsLitMutedAndPauseLitPaused() {
        XCTAssertFalse(VoiceText.isLit(.mic, muted: false, paused: true))
        XCTAssertTrue(VoiceText.isLit(.mic, muted: true, paused: false))
        XCTAssertTrue(VoiceText.isLit(.mic, muted: true, paused: true))
        XCTAssertFalse(VoiceText.isLit(.pause, muted: true, paused: false))
        XCTAssertTrue(VoiceText.isLit(.pause, muted: false, paused: true))
        XCTAssertEqual(VoiceText.quietButtonLabel(.mic, muted: false, paused: false), "Mute")
        XCTAssertEqual(VoiceText.quietButtonLabel(.mic, muted: true, paused: true), "Unmute")
        XCTAssertEqual(VoiceText.quietButtonLabel(.pause, muted: false, paused: false), "Pause")
        XCTAssertEqual(VoiceText.quietButtonLabel(.pause, muted: true, paused: true), "Resume")
        XCTAssertEqual(VoiceText.quietButtonSymbol(.mic, muted: false, paused: false), "microphone.fill")
        XCTAssertEqual(VoiceText.quietButtonSymbol(.mic, muted: true, paused: false), "microphone.slash.fill")
        XCTAssertEqual(VoiceText.quietButtonSymbol(.pause, muted: false, paused: false), "pause.fill")
        XCTAssertEqual(VoiceText.quietButtonSymbol(.pause, muted: false, paused: true), "play.fill")
    }

    /// Muted says the voice talks on, with no "Hey Claude"; paused says
    /// how to resume, and muted too, only play, as "Hey Claude" isn't
    /// heard. Each is the state's word when short of room. No string a
    /// person reads has a dash.
    func testMutedAndPausedAreSaidPlainly() {
        XCTAssertEqual(VoiceText.quietStatus(.muted), "Muted. You still hear Claude")
        XCTAssertEqual(VoiceText.quietStatus(.paused), "Paused. \u{201C}Hey Claude\u{201D} resumes")
        XCTAssertEqual(VoiceText.quietStatus(.paused, muted: true), "Paused and muted. Press play to resume")
        XCTAssertFalse(VoiceText.quietStatus(.muted).contains("Hey Claude"))
        XCTAssertEqual(VoiceText.labelForms(VoiceText.quietStatus(.muted))[1], "Muted")
        XCTAssertEqual(VoiceText.labelForms(VoiceText.quietStatus(.paused))[1], "Paused")
        XCTAssertEqual(VoiceText.labelForms(VoiceText.quietStatus(.paused, muted: true))[1], "Paused and muted")
        XCTAssertEqual(VoiceText.Quiet.muted.rawValue, "Muted")
        XCTAssertEqual(VoiceText.Quiet.paused.rawValue, "Paused")
        XCTAssertEqual(VoiceText.backStatus(from: .muted), "Unmuted")
        XCTAssertEqual(VoiceText.backStatus(from: .paused), "Resumed")
        XCTAssertEqual(VoiceText.quietAnnouncement(.paused), "Paused")
        XCTAssertEqual(VoiceText.backAnnouncement(from: .paused), "Resumed")
        XCTAssertTrue(VoiceText.quietDetail(.muted, recording: true, updateHeld: false).hasPrefix("Recording this call. "))
        XCTAssertNotEqual(VoiceText.quietDetail(.paused, recording: false, updateHeld: true),
                          VoiceText.quietDetail(.paused, recording: false, updateHeld: false))
        var said: [String] = [VoiceText.resumedNote, VoiceText.quietStatus(.paused, muted: true), VoiceText.pausedHint()]
        for agent in ["pi", "codex", "claude"] {
            said += [VoiceText.quietStatus(.paused, agent: agent), VoiceText.pausedHint(agent: agent),
                     VoiceText.wakeSaid(agent: agent)]
        }
        for quiet in [VoiceText.Quiet.muted, .paused] {
            said += [VoiceText.quietStatus(quiet), VoiceText.backStatus(from: quiet), VoiceText.quietAnnouncement(quiet)]
            for recording in [false, true] {
                for held in [false, true] { said.append(VoiceText.quietDetail(quiet, recording: recording, updateHeld: held)) }
            }
            for button in [VoiceText.QuietButton.mic, .pause] {
                for muted in [false, true] {
                    said.append(VoiceText.quietButtonLabel(button, muted: muted, paused: quiet == .paused))
                }
            }
        }
        said.append(VoiceText.quietAgain)
        for text in said { XCTAssertFalse(text.contains("\u{2014}") || text.contains("\u{2013}") || text.contains(" - "), text) }
    }

    /// Paused, a whole turn without the wake phrase nudges the person with
    /// how to resume; muted (paused or not), nothing does: the phrase
    /// wouldn't be heard.
    func testOnlyAPauseHintsHowToResume() {
        XCTAssertTrue(VoiceText.hintsWhenTalkedTo(paused: true, muted: false))
        XCTAssertFalse(VoiceText.hintsWhenTalkedTo(paused: true, muted: true))
        XCTAssertFalse(VoiceText.hintsWhenTalkedTo(paused: false, muted: true))
        XCTAssertFalse(VoiceText.hintsWhenTalkedTo(paused: false, muted: false))
    }

    func testOnceQuietOnlyTheVoicesLastWordsAreEcho() {
        let said = "I can run the tests now. Do you want me to push it?"
        // Its last words, still coming through.
        XCTAssertTrue(VoiceText.isTailEcho("me to push it", of: said))
        XCTAssertTrue(VoiceText.isTailEcho("push it", of: said))
        XCTAssertTrue(VoiceText.isTailEcho("want me to pull it", of: said))
        // The user's first word, in the reply but not at its end: kept.
        XCTAssertFalse(VoiceText.isTailEcho("do", of: said))
        XCTAssertFalse(VoiceText.isTailEcho("run", of: said))
        XCTAssertFalse(VoiceText.isTailEcho("can you", of: said))
        XCTAssertFalse(VoiceText.isTailEcho("", of: said))
        // While it plays, the looser rule still holds.
        XCTAssertTrue(VoiceText.isEcho("run", of: said))
    }

    /// Once the voice is quiet, the user answering opens the gate, and the
    /// echo of the voice's last words doesn't: the same words count as the
    /// user's with a new opening, and as echo without one.
    /// The echo rule with times: the voice went quiet at 10.0 s in the fed
    /// audio, and the user's opening's loud run began at 10.6 s.
    private func verdict(_ heard: String, of said: String, audible: Bool = false, opened: Bool = true,
                         start: Double? = 10.6, opening: Double? = 10.6, margin: Double = VoiceText.openingMargin) -> VoiceText.EchoVerdict {
        VoiceText.echoVerdict(heard, of: said, voiceAudible: audible, gateOpenedSince: opened,
                              wordsStart: start, openingStart: opening, margin: margin)
    }

    func testAShortAnswerAfterTheVoiceIsNotEcho() {
        let said = "I can run the tests again if you like. Do you want me to run it again?"
        for answer in ["yes run it again", "Yes, run it again.", "run it again", "again"] {
            // Said after the user opened the gate: theirs.
            XCTAssertEqual(verdict(answer, of: said), .skippedTail, answer)
            // No opening since the voice: its tail, as before.
            XCTAssertEqual(verdict(answer, of: said, opened: false), .droppedTail, answer)
        }
        let waiting = "Tell me when you want me to wait."
        XCTAssertEqual(verdict("wait", of: waiting), .skippedTail)
        XCTAssertEqual(verdict("wait", of: waiting, opened: false), .droppedTail)
        let stopping = "Say the word and I will stop."
        XCTAssertEqual(verdict("stop", of: stopping), .skippedTail)
        XCTAssertEqual(verdict("stop", of: stopping, opened: false), .droppedTail)
        // Not the tail at all: never echo once quiet.
        XCTAssertEqual(verdict("can you", of: said, opened: false), .kept)
        // While the voice is audible the rule is as it was, gate or times.
        XCTAssertEqual(verdict("run it again", of: said, audible: true), .droppedAny)
        XCTAssertEqual(verdict("the tests if you like", of: said, audible: true, opened: false), .droppedAny)
        XCTAssertEqual(verdict("wait stop that", of: said, audible: true, opened: false), .kept)
    }

    /// Words whose audio began before the user's opening are still tested
    /// as the tail: late results for the voice's last words, a cough
    /// opening the gate as they arrive.
    func testLateEchoAfterACoughIsStillTheTail() {
        let said = "The fix is ready. Do you want me to send it?"
        // Recognised late, placed at 9.4 s, in the voice; a cough at 10.6 s.
        XCTAssertEqual(verdict("send it", of: said, start: 9.4), .droppedTail)
        // The same words placed after the opening: the user's.
        XCTAssertEqual(verdict("send it", of: said, start: 10.7), .skippedTail)
        // The margin: up to two of the gate's windows early still counts,
        // more doesn't.
        XCTAssertEqual(verdict("send it", of: said, start: 10.58), .skippedTail)
        XCTAssertEqual(verdict("send it", of: said, start: 10.6 - VoiceText.openingMargin), .skippedTail)
        XCTAssertEqual(verdict("send it", of: said, start: 10.55), .droppedTail)
        XCTAssertEqual(verdict("send it", of: said, start: 10.5), .droppedTail)
        XCTAssertEqual(verdict("send it", of: said, start: 10.5, margin: 0.2), .skippedTail)
        // Any doubt means the tail test: no start, no opening's run.
        XCTAssertEqual(verdict("send it", of: said, start: nil), .droppedTail)
        XCTAssertEqual(verdict("send it", of: said, opening: nil), .droppedTail)
        // Words that aren't the tail are kept either way.
        XCTAssertEqual(verdict("no not yet", of: said, start: 9.4), .kept)
        // While the voice plays, times change nothing.
        XCTAssertEqual(verdict("send it", of: said, audible: true, start: 10.7), .droppedAny)
    }

    /// Ducked, words that began with the sound that ducked the voice are
    /// its echo only as a run of what it said since, in order: the user's
    /// short answer that repeats words of the question is theirs, the
    /// ducked voice's own echo isn't, and words that began before the
    /// sound get the any-word test as before. The sound's run began at
    /// 10.6 s; what the voice said since the duck, less `duckLookBack`.
    func testDuckedWordsAreEchoOnlyAsARunOfWhatItSaidSince() {
        let said = "I can run the unit tests or the whole build. Which one do you want?"
        func ducked(_ heard: String, since: String, start: Double? = 10.7) -> VoiceText.EchoVerdict {
            VoiceText.echoVerdict(heard, of: said, voiceAudible: true, gateOpenedSince: false,
                                  wordsStart: start, openingStart: nil, margin: VoiceText.openingMargin,
                                  ducked: (since: since, runStart: 10.6))
        }
        // "The build", said over "...or the whole build", and over the next
        // words: the user's. Under the any-word test it was the voice's.
        XCTAssertEqual(VoiceText.echoVerdict("the build", of: said, voiceAudible: true, gateOpenedSince: false,
                                             wordsStart: 10.7, openingStart: nil, margin: VoiceText.openingMargin),
                       .droppedAny)
        XCTAssertEqual(ducked("the build", since: "or the whole build."), .keptDucked)
        XCTAssertEqual(ducked("the build", since: "Which one do you want?"), .keptDucked)
        XCTAssertEqual(ducked("the unit tests", since: "Which one do you want?"), .keptDucked)
        // The ducked voice's own echo: what it played since, in order, a
        // word changed by recognition at most one in four.
        XCTAssertEqual(ducked("the whole build", since: "or the whole build."), .droppedDucked)
        XCTAssertEqual(ducked("which one do you want", since: "build. Which one do you want?"), .droppedDucked)
        XCTAssertEqual(ducked("which one did you want", since: "build. Which one do you want?"), .droppedDucked)
        XCTAssertEqual(ducked("one", since: "Which one do you want?"), .droppedDucked)
        // A cough ducked it, and recognition made words of what played
        // after it: dropped.
        XCTAssertEqual(ducked("do you want", since: "build. Which one do you want?", start: 11.0), .droppedDucked)
        // Words that began before the sound were spoken over the voice at
        // full volume: the any-word test.
        XCTAssertEqual(ducked("the build", since: "or the whole build.", start: 10.2), .droppedAny)
        XCTAssertEqual(ducked("stop that", since: "or the whole build.", start: 10.2), .kept)
        // The margin, as for an opening after the voice.
        XCTAssertEqual(ducked("the build", since: "or the whole build.", start: 10.6 - VoiceText.openingMargin), .keptDucked)
        // No start known: the any-word test, the safe side.
        XCTAssertEqual(ducked("the build", since: "or the whole build.", start: nil), .droppedAny)
        // Quiet (paused since the duck), the run rule still: a run of what
        // it played from the duck to the pause (2026-12-15).
        XCTAssertEqual(VoiceText.echoVerdict("whole build", of: said + " the whole build", voiceAudible: false, gateOpenedSince: false,
                                             wordsStart: 10.7, openingStart: nil, margin: VoiceText.openingMargin,
                                             ducked: (since: "the whole build", runStart: 10.6)),
                       .droppedDucked)
        XCTAssertFalse(VoiceText.isRunEcho("the build", of: "the"))
        XCTAssertFalse(VoiceText.isRunEcho("", of: "the build"))
    }

    /// Paused by the sound that ducked it, the voice's echo is a run of
    /// what it played since the duck, not its tail. The owner's call of
    /// 2026-12-15: a reply's first words opened the gate with their own
    /// echo (its run began at 19.279 s, the words at 19.332 s), the voice
    /// ducked and paused half a second later, and the words came after the
    /// pause. What it said reached a word past them ("goodbye"), so the
    /// tail test kept them as the user's and they stopped the reply.
    func testPausedAfterADuckItsEchoIsARunOfWhatItSaidSince() {
        let said = "You're right, I said the goodbye"
        let echo = "You're right. I said the"
        func paused(_ heard: String, start: Double? = 19.332, latest: (Double, Bool)?,
                    opened: Bool = false, opening: Double? = nil) -> VoiceText.EchoVerdict {
            VoiceText.echoVerdict(heard, of: said, voiceAudible: false, gateOpenedSince: opened,
                                  wordsStart: start, openingStart: opening, margin: VoiceText.openingMargin,
                                  ducked: (since: said, runStart: 19.279),
                                  latest: latest.map { (start: $0.0, isFinal: $0.1) })
        }
        // What the tail test alone made of it: the user's.
        XCTAssertEqual(VoiceText.echoVerdict(echo, of: said, voiceAudible: false, gateOpenedSince: false,
                                             wordsStart: 19.332, openingStart: nil, margin: VoiceText.openingMargin),
                       .kept)
        // Its guesses wait, and its final is dropped; at the turn's end too.
        XCTAssertEqual(paused("You're", latest: (19.332, false)), .undecidedDucked)
        XCTAssertEqual(paused(echo, latest: (19.332, false)), .undecidedDucked)
        XCTAssertEqual(paused(echo, latest: (19.332, true)), .droppedDucked)
        XCTAssertEqual(paused(echo, latest: nil), .droppedDucked)
        // The user talking over it: kept, guess or final.
        XCTAssertEqual(paused("wait, stop", latest: (19.4, false)), .keptDucked)
        XCTAssertEqual(paused("no that's fine", latest: (19.4, true)), .keptDucked)
        // A first word of theirs the voice also said waits for the rest,
        // rather than being thrown away as echo.
        XCTAssertEqual(paused("I", latest: (19.5, false)), .undecidedDucked)
        XCTAssertEqual(paused("I meant the other one", latest: (19.5, false)), .keptDucked)
        // Words after an opening since it went quiet are the user's.
        XCTAssertEqual(paused("you're right", start: 21.0, latest: (21.0, true), opened: true, opening: 21.0), .skippedTail)
        // Words that began before the duck's run: the any-word test.
        XCTAssertEqual(paused("you're right", start: 19.0, latest: (19.0, true)), .droppedAny)
        XCTAssertEqual(paused("hold on", start: 19.0, latest: (19.0, true)), .kept)
    }

    /// Ducked, as recognition really sends it: a guess whose start is
    /// where its stretch began, before the sound that ducked the voice,
    /// then the stretch's final with its words' own range. Judged by the
    /// turn's earliest start, the guess put the answer under the any-word
    /// test and it was dropped (review of 2026-12-12). A guess that only
    /// the any-word test would drop is undecided; the final decides by its
    /// own start, with the run rule. The sound's run began at 10.6 s.
    func testDuckedWordsWaitForTheirFinalToBeJudged() {
        let said = "I can run the unit tests or the whole build?"
        func verdict(_ heard: String, since: String, wordsStart: Double, latest: (Double, Bool)) -> VoiceText.EchoVerdict {
            VoiceText.echoVerdict(heard, of: said, voiceAudible: true, gateOpenedSince: false,
                                  wordsStart: wordsStart, openingStart: nil, margin: VoiceText.openingMargin,
                                  ducked: (since: since, runStart: 10.6), latest: (start: latest.0, isFinal: latest.1))
        }
        // "The build" over "...or the whole build?": guesses from 9.9 s,
        // then the final at 10.72 s. Kept: a turn, the voice stops.
        XCTAssertEqual(verdict("the", since: "or the whole build?", wordsStart: 9.9, latest: (9.9, false)), .undecidedDucked)
        XCTAssertEqual(verdict("the build", since: "or the whole build?", wordsStart: 9.9, latest: (9.9, false)), .undecidedDucked)
        XCTAssertEqual(verdict("the build", since: "or the whole build?", wordsStart: 9.9, latest: (10.72, true)), .keptDucked)
        XCTAssertTrue(VoiceText.takesTurn("the build"))
        // A real "stop" over "...should I stop the server?": the same.
        let stopSaid = "Should I stop the server?"
        XCTAssertEqual(VoiceText.echoVerdict("stop", of: stopSaid, voiceAudible: true, gateOpenedSince: false,
                                             wordsStart: 9.8, openingStart: nil, margin: VoiceText.openingMargin,
                                             ducked: (since: "the server?", runStart: 10.6), latest: (start: 9.8, isFinal: false)),
                       .undecidedDucked)
        XCTAssertEqual(VoiceText.echoVerdict("stop", of: stopSaid, voiceAudible: true, gateOpenedSince: false,
                                             wordsStart: 9.8, openingStart: nil, margin: VoiceText.openingMargin,
                                             ducked: (since: "the server?", runStart: 10.6), latest: (start: 10.65, isFinal: true)),
                       .keptDucked)
        // The voice's own echo, ducked: guessed from before, its final
        // after the run, a run of what it said since. Dropped.
        XCTAssertEqual(verdict("whole", since: "or the whole build?", wordsStart: 10.1, latest: (10.1, false)), .undecidedDucked)
        XCTAssertEqual(verdict("the whole build", since: "or the whole build?", wordsStart: 10.1, latest: (10.8, true)), .droppedDucked)
        // A cough ducked it (no words), then its echo: dropped the same way.
        XCTAssertEqual(verdict("whole build", since: "or the whole build?", wordsStart: 10.5, latest: (10.5, false)), .undecidedDucked)
        XCTAssertEqual(verdict("whole build", since: "or the whole build?", wordsStart: 10.5, latest: (10.9, true)), .droppedDucked)
        // A final that itself began before the run: words over the voice at
        // full volume, the any-word test, as before.
        XCTAssertEqual(verdict("the build", since: "or the whole build?", wordsStart: 9.9, latest: (10.0, true)), .droppedAny)
        // A guess the any-word test keeps is kept at once.
        XCTAssertEqual(verdict("no wait", since: "or the whole build?", wordsStart: 9.9, latest: (9.9, false)), .kept)
        // No result known: the any-word test, the safe side.
        XCTAssertEqual(VoiceText.echoVerdict("the build", of: said, voiceAudible: true, gateOpenedSince: false,
                                             wordsStart: 9.9, openingStart: nil, margin: VoiceText.openingMargin,
                                             ducked: (since: "or the whole build?", runStart: 10.6)),
                       .droppedAny)
    }

    /// Words held undecided, then the user's own in the same stretch: the
    /// added words are judged on their own, and kept when they take the
    /// turn and aren't a run of what the voice said since (review of
    /// 2026-12-12). A pure echo growing word by word stays echo.
    func testWordsAddedAfterUndecidedEchoAreJudgedOnTheirOwn() {
        let said = "I can run the unit tests or the whole build?"
        let since = "or the whole build?"
        func verdict(_ heard: String, undecided: String?, latest: (Double, Bool)) -> VoiceText.EchoVerdict {
            VoiceText.echoVerdict(heard, of: said, voiceAudible: true, gateOpenedSince: false,
                                  wordsStart: 10.1, openingStart: nil, margin: VoiceText.openingMargin,
                                  ducked: (since: since, runStart: 10.6), latest: (start: latest.0, isFinal: latest.1),
                                  undecided: undecided)
        }
        // "whole build" held, then "stop" in the same stretch: kept, at the
        // guess and at the final, and only "stop" is the user's.
        XCTAssertEqual(verdict("whole build", undecided: nil, latest: (10.1, false)), .undecidedDucked)
        XCTAssertEqual(verdict("whole build stop", undecided: "whole build", latest: (10.1, false)), .keptAdded)
        XCTAssertEqual(verdict("whole build stop", undecided: "whole build", latest: (10.8, true)), .keptAdded)
        XCTAssertEqual(verdict("whole build stop", undecided: "whole build", latest: (10.1, true)), .keptAdded)
        XCTAssertEqual(VoiceText.addedAfterUndecided("whole build stop", undecided: "whole build", since: since), "stop")
        // Without it, judged whole: dropped, the stop with it.
        XCTAssertEqual(verdict("whole build stop", undecided: nil, latest: (10.1, true)), .droppedAny)
        // "or the whole" held, then "no wait".
        XCTAssertEqual(verdict("or the whole no wait", undecided: "or the whole", latest: (10.1, false)), .keptAdded)
        XCTAssertEqual(VoiceText.addedAfterUndecided("or the whole no wait", undecided: "or the whole", since: since), "no wait")
        // A pure echo growing word by word: undecided, then dropped.
        XCTAssertEqual(verdict("or the", undecided: nil, latest: (10.1, false)), .undecidedDucked)
        XCTAssertEqual(verdict("or the whole", undecided: "or the", latest: (10.1, false)), .undecidedDucked)
        XCTAssertEqual(verdict("or the whole build", undecided: "or the whole", latest: (10.1, false)), .undecidedDucked)
        XCTAssertEqual(verdict("or the whole build", undecided: "or the whole", latest: (10.9, true)), .droppedDucked)
        // A backchannel added is not a turn: the echo still goes.
        XCTAssertEqual(verdict("whole build yeah", undecided: "whole build", latest: (10.1, true)), .droppedAny)
        // Words that don't begin with the held ones (recognition revised
        // them) are judged whole, as before.
        XCTAssertNil(VoiceText.addedAfterUndecided("hole bill stop", undecided: "whole build", since: since))
    }

    /// A turn that was only a backchannel, over the reply, is an answer
    /// only when the piece playing as its sound began asked something and
    /// was the reply's last, and the user isn't going on (review of
    /// 2026-12-12).
    func testABackchannelIsAnAnswerOnlyOverTheClosingQuestion() {
        XCTAssertTrue(VoiceText.asks("Shall I run the tests?"))
        XCTAssertTrue(VoiceText.asks("Did you mean \"the build?\""))
        XCTAssertTrue(VoiceText.asks("Zal ik de tests draaien? "))
        XCTAssertFalse(VoiceText.asks("The tests pass, and the build is green."))
        XCTAssertFalse(VoiceText.asks(""))
        let statement = (number: 7, text: "The build failed on the linker.")
        let question = (number: 8, text: "Want me to ask Claude Code to fix it?")
        // "Mm-hm" near the end of the statement, the turn ending while the
        // question plays: a nod, not "yes" to the question.
        XCTAssertFalse(VoiceText.nodAnswers(over: statement, lastPiece: 8, userGoingOn: false))
        // "Yes" over the question, the reply's last piece: sent.
        XCTAssertTrue(VoiceText.nodAnswers(over: question, lastPiece: 8, userGoingOn: false))
        // Over a question with more said after it: a nod.
        XCTAssertFalse(VoiceText.nodAnswers(over: question, lastPiece: 9, userGoingOn: false))
        // The user going on at the reply's end: that turn decides.
        XCTAssertFalse(VoiceText.nodAnswers(over: question, lastPiece: 8, userGoingOn: true))
        // No piece known: a nod.
        XCTAssertFalse(VoiceText.nodAnswers(over: nil, lastPiece: 8, userGoingOn: false))
        // A "yeah" in the middle of an explanation: a nod.
        XCTAssertFalse(VoiceText.nodAnswers(over: (3, "It reads the config first."), lastPiece: 6, userGoingOn: false))
        XCTAssertFalse(VoiceText.takesTurn("yes"))
        XCTAssertFalse(VoiceText.takesTurn("ja ja"))
    }

    /// A gate opening in the first moments after the voice goes quiet may be
    /// its own tail; later, it is the user.
    func testAGateOpeningRightAfterTheVoiceIsItsTail() {
        XCTAssertFalse(VoiceText.gateOpeningIsUsers(afterVoiceStopped: 0))
        XCTAssertFalse(VoiceText.gateOpeningIsUsers(afterVoiceStopped: 0.1))
        XCTAssertTrue(VoiceText.gateOpeningIsUsers(afterVoiceStopped: VoiceText.voiceTailGrace))
        XCTAssertTrue(VoiceText.gateOpeningIsUsers(afterVoiceStopped: 0.6))
    }

    // MARK: - The loudness gate

    /// Sound as stretches of steady loudness (seconds, dBFS), handed over
    /// in buffers of `frames` at 48 kHz, each cut into windows and measured
    /// as `VoiceAudio` does (RMS over the window, the buffer's length shared
    /// out evenly), stepped through the gate: its changes.
    private func gateChanges(_ sound: [(seconds: Double, level: Float)], frames: Int,
                             overVoice: Bool = false) -> [VoiceText.Gate.Change] {
        let rate = 48_000.0
        var power: [Float] = []
        for part in sound {
            power += Array(repeating: Float(pow(10, Double(part.level) / 10)), count: Int((part.seconds * rate).rounded()))
        }
        return gateChanges(power: power, frames: frames, rate: rate, overVoice: overVoice)
    }

    /// The same for sound given as its power sample by sample, at `rate`:
    /// each window's loudness as `VoiceAudio` measures it
    /// (`VoiceText.Gate.level(of:)`).
    private func gateChanges(power: [Float], frames: Int, rate: Double, overVoice: Bool = false) -> [VoiceText.Gate.Change] {
        let samples = power.map { $0.squareRoot() }
        var gate = VoiceText.Gate()
        var changes: [VoiceText.Gate.Change] = []
        samples.withUnsafeBufferPointer { all in
            var at = 0
            while at < all.count {
                let length = min(frames, all.count - at)
                let count = min(length, VoiceText.Gate.windows(in: Double(length) / rate))
                for window in 0..<count {
                    let start = at + length * window / count
                    let end = at + length * (window + 1) / count
                    let level = VoiceText.Gate.level(of: UnsafeBufferPointer(rebasing: all[start..<end]))
                    if let change = gate.step(level: level, seconds: Double(length) / rate / Double(count), overVoice: overVoice) {
                        changes.append(change)
                    }
                }
                at += length
            }
        }
        return changes
    }

    /// The microphone's real buffers (100 ms, measured 2026-12-11), the
    /// 1,024 frames the tap asks for (21 ms), and 10 ms.
    private let bufferSizes = [4_800, 1_024, 480]
    private let quiet: Float = -70
    private let speech: Float = -25

    func testABufferIsCutIntoWindowsOfAbout20ms() {
        XCTAssertEqual(VoiceText.Gate.windows(in: 0.1), 5)
        XCTAssertEqual(VoiceText.Gate.windows(in: 1_024 / 48_000), 1)
        XCTAssertEqual(VoiceText.Gate.windows(in: 0.01), 1)
        XCTAssertEqual(VoiceText.Gate.windows(in: 0), 1)
        XCTAssertEqual(VoiceText.Gate.windows(in: 0.5), 25)
        XCTAssertEqual(VoiceText.Gate.windows(in: 10), VoiceText.Gate.maxWindows)
    }

    /// A key click is too short to open it, alone, at a buffer's edge, or
    /// typed eight to a second.
    func testAClickDoesNotOpenTheGate() {
        for frames in bufferSizes {
            XCTAssertEqual(gateChanges([(0.5, quiet), (0.015, -10), (1, quiet)], frames: frames), [], "\(frames)")
            XCTAssertEqual(gateChanges([(0.495, quiet), (0.015, -10), (1, quiet)], frames: frames), [], "\(frames)")
            let typing = Array(repeating: [(0.015, Float(-10)), (0.11, quiet)], count: 8).flatMap { $0 }
            XCTAssertEqual(gateChanges([(0.3, quiet)] + typing + [(1, quiet)], frames: frames), [], "\(frames)")
        }
    }

    /// A cough is a sound: it opens 0.1 s in, and closes a quarter second
    /// after it ends. What it means is for the words to say.
    func testACoughOpensAndClosesTheGate() {
        for frames in bufferSizes {
            let changes = gateChanges([(0.5, quiet), (0.3, -20), (1, quiet)], frames: frames)
            XCTAssertEqual(changes.map(\.talking), [true, false], "\(frames)")
            guard changes.count == 2 else { continue }
            XCTAssertEqual(changes[0].runStart, 0.5, accuracy: 0.025, "\(frames)")
            XCTAssertEqual(changes[0].at, 0.6, accuracy: 0.025, "\(frames)")
            XCTAssertEqual(changes[1].runStart, 0.8, accuracy: 0.025, "\(frames)")
            XCTAssertEqual(changes[1].at, 1.05, accuracy: 0.025, "\(frames)")
        }
    }

    /// The closure of a stop (80 ms) inside a word, or the dip between
    /// syllables, doesn't close it.
    func testAStopInsideAWordDoesNotCloseTheGate() {
        for frames in bufferSizes {
            let word = gateChanges([(0.5, quiet), (0.2, speech), (0.08, quiet), (0.2, speech), (1, quiet)], frames: frames)
            XCTAssertEqual(word.map(\.talking), [true, false], "\(frames)")
            XCTAssertEqual(word.last?.runStart ?? 0, 0.98, accuracy: 0.025, "\(frames)")
            let syllables = gateChanges([(0.5, quiet), (0.15, speech), (0.03, -50), (0.15, speech), (0.05, -60),
                                         (0.2, speech), (1, quiet)], frames: frames)
            XCTAssertEqual(syllables.map(\.talking), [true, false], "\(frames)")
        }
    }

    /// Steady speech opens it once, 0.1 s in, and it stays open.
    func testSteadySpeechOpensTheGateOnce() {
        for frames in bufferSizes {
            let changes = gateChanges([(0.3, quiet), (2, speech)], frames: frames)
            XCTAssertEqual(changes.map(\.talking), [true], "\(frames)")
            XCTAssertEqual(changes.first?.at ?? 0, 0.4, accuracy: 0.025, "\(frames)")
            XCTAssertEqual(changes.first?.run ?? 0, 0.1, accuracy: 0.01, "\(frames)")
        }
    }

    /// After speech it closes once a quarter second is quiet, not before:
    /// a 0.24 s gap between phrases keeps it open. A window half sound and
    /// half quiet counts as quiet (its quieter half), so the quiet can
    /// start up to half a window before the sound ends: 5 ms with 21 ms
    /// windows here.
    func testTheGateClosesAfterAQuarterSecondOfQuiet() {
        for frames in bufferSizes {
            let changes = gateChanges([(0.2, quiet), (0.5, speech), (0.24, quiet), (0.5, speech), (0.6, quiet)],
                                      frames: frames)
            XCTAssertEqual(changes.map(\.talking), [true, false], "\(frames)")
            guard let close = changes.last, !close.talking else { continue }
            XCTAssertGreaterThanOrEqual(close.at - 1.44, VoiceText.Gate.closeAfter - 0.011, "\(frames)")
            XCTAssertLessThanOrEqual(close.at - 1.44, VoiceText.Gate.closeAfter + 0.045, "\(frames)")
            XCTAssertGreaterThanOrEqual(close.run, VoiceText.Gate.closeAfter - 1e-6, "\(frames)")
        }
    }

    /// 100 ms buffers and 21 ms ones give the same changes, within a window.
    func testTheBufferLengthDoesNotChangeTheAnswer() {
        let sounds: [[(seconds: Double, level: Float)]] = [
            [(0.5, quiet), (0.3, -20), (1, quiet)],
            [(0.3, quiet), (0.7, speech), (0.3, quiet), (0.4, speech), (0.9, quiet)],
            [(0.25, quiet), (0.12, speech), (0.6, quiet), (0.05, speech), (0.6, quiet)],
        ]
        for sound in sounds {
            let long = gateChanges(sound, frames: 4_800)
            let short = gateChanges(sound, frames: 1_024)
            XCTAssertEqual(long.map(\.talking), short.map(\.talking))
            for (a, b) in zip(long, short) {
                XCTAssertEqual(a.at, b.at, accuracy: 0.025)
                XCTAssertEqual(a.runStart, b.runStart, accuracy: 0.025)
            }
        }
    }

    /// Over the voice it takes -32 dBFS, not -42, so its own echo is less
    /// likely to pause it; 0.1 s of loud windows opens it, as in silence. A
    /// sound of exactly 0.1 s can fall short with 21 ms windows, whose edges
    /// don't meet its own, sooner over the voice, where less of an edge
    /// window's half is loud enough: 0.12 s always opens it.
    func testOverTheVoiceTheGateTakesLouder() {
        for frames in bufferSizes {
            XCTAssertEqual(gateChanges([(0.5, quiet), (0.12, speech), (1, quiet)], frames: frames, overVoice: true).map(\.talking),
                           [true, false], "\(frames)")
            XCTAssertEqual(gateChanges([(0.5, quiet), (0.1, speech), (1, quiet)], frames: frames).map(\.talking),
                           [true, false], "\(frames)")
            let longer = gateChanges([(0.5, quiet), (0.3, speech), (1, quiet)], frames: frames, overVoice: true)
            XCTAssertEqual(longer.map(\.talking), [true, false], "\(frames)")
            XCTAssertEqual(longer.first?.at ?? 0, 0.6, accuracy: 0.025, "\(frames)")
            XCTAssertEqual(gateChanges([(0.5, quiet), (1, -38), (1, quiet)], frames: frames, overVoice: true), [], "\(frames)")
            XCTAssertEqual(gateChanges([(0.5, quiet), (1, -38), (1, quiet)], frames: frames).map(\.talking),
                           [true, false], "\(frames)")
        }
    }

    /// A word as it sounds: stretches of (seconds, dB under its peak), nil
    /// for none of it (the room, or the voice's echo, `bed`). Each stretch
    /// is the word's sound and the bed added together.
    private func word(_ shape: [(Double, Float?)], peak: Float, bed: Float) -> [(seconds: Double, level: Float)] {
        shape.map { seconds, under in
            guard let under else { return (seconds, bed) }
            let power = pow(10, Double(peak + under) / 10) + pow(10, Double(bed) / 10)
            return (seconds, Float(10 * log10(power)))
        }
    }

    /// Onset, closure, vowel and decay, from the textbook shapes: an "s"
    /// 15 dB under the vowel, a stop's closure as silence, its burst, a
    /// nasal or a glide leading into the vowel.
    private let words: [String: [(Double, Float?)]] = [
        "stop": [(0.10, -15), (0.07, nil), (0.01, -6), (0.02, -6), (0.12, 0), (0.03, -6), (0.08, nil), (0.03, -16)],
        "no": [(0.06, -10), (0.04, -3), (0.14, 0), (0.06, -8), (0.04, -16)],
        "wait": [(0.06, -8), (0.04, -2), (0.12, 0), (0.04, -6), (0.06, nil), (0.02, -14)],
        "okay": [(0.03, -6), (0.09, 0), (0.07, nil), (0.015, -8), (0.04, -4), (0.12, -2), (0.06, -12)],
        "hey": [(0.06, -14), (0.02, -4), (0.16, 0), (0.06, -8), (0.04, -16)],
        "um": [(0.03, -6), (0.12, 0), (0.15, -6), (0.05, -14)],
    ]

    /// When the gate opens after the word begins, or nil, for each buffer
    /// length, half a second of bed before it.
    private func openings(_ sound: [(seconds: Double, level: Float)], bed: Float, overVoice: Bool) -> [Double?] {
        bufferSizes.map { frames in
            gateChanges([(0.5, bed)] + sound + [(1, bed)], frames: frames, overVoice: overVoice)
                .first(where: \.talking).map { $0.at - 0.5 }
        }
    }

    /// Words shaped as words open it, in silence and over the voice, at a
    /// normal and a soft voice, between these times after the word begins
    /// across the three buffer lengths. Over the voice, an unbroken run of
    /// 0.2 s (the rule until 2026-12-11) opened for "no" and "wait" at -22
    /// dBFS only, and for "stop" only with 100 ms buffers. "stop" opens on
    /// its "s" when that is loud enough, else on its vowel 0.2 s in: an "s"
    /// of exactly 0.1 s falls a window short with 21 ms windows, whose
    /// edges don't meet its own.
    func testShortWordsOpenTheGate() {
        // (word, peak, over the voice, when it opens after the word begins)
        let table: [(String, Float, Bool, ClosedRange<Double>?)] = [
            ("stop", -22, false, 0.1...0.27), ("stop", -28, false, 0.27...0.28), ("stop", -34, false, 0.27...0.29),
            ("no", -22, false, 0.1...0.1), ("no", -28, false, 0.1...0.12), ("no", -34, false, 0.16...0.16),
            ("wait", -22, false, 0.1...0.1), ("wait", -28, false, 0.1...0.12), ("wait", -34, false, 0.1...0.12),
            ("okay", -22, false, 0.1...0.1), ("okay", -28, false, 0.1...0.12), ("okay", -34, false, 0.1...0.12),
            ("hey", -22, false, 0.1...0.12), ("hey", -28, false, 0.1...0.12), ("hey", -34, false, 0.16...0.16),
            ("um", -22, false, 0.1...0.1), ("um", -28, false, 0.1...0.12), ("um", -34, false, 0.1...0.12),
            ("stop", -22, true, 0.27...0.29), ("stop", -28, true, 0.3...0.31), ("stop", -34, true, nil),
            ("no", -22, true, 0.1...0.12), ("no", -28, true, 0.16...0.18), ("no", -34, true, nil),
            ("wait", -22, true, 0.1...0.12), ("wait", -28, true, 0.16...0.16), ("wait", -34, true, nil),
            ("okay", -22, true, 0.1...0.12), ("okay", -28, true, 0.22...0.24), ("okay", -34, true, nil),
            ("hey", -22, true, 0.16...0.16), ("hey", -28, true, 0.16...0.18), ("hey", -34, true, nil),
            ("um", -22, true, 0.1...0.12), ("um", -28, true, 0.13...0.14), ("um", -34, true, nil),
        ]
        for (name, peak, overVoice, expected) in table {
            let bed: Float = overVoice ? -40 : quiet
            let opened = openings(word(words[name]!, peak: peak, bed: bed), bed: bed, overVoice: overVoice)
            for (frames, at) in zip(bufferSizes, opened) {
                let label = "\(name) at \(peak) \(overVoice ? "over the voice" : "in silence"), \(frames) frames"
                guard let expected else {
                    XCTAssertNil(at, label)
                    continue
                }
                guard let at else {
                    XCTFail("\(label): never opened")
                    continue
                }
                XCTAssertGreaterThanOrEqual(at, expected.lowerBound - 0.006, label)
                XCTAssertLessThanOrEqual(at, expected.upperBound + 0.006, label)
            }
        }
    }

    /// A dip of a window or two in the first 0.1 s of a word doesn't start
    /// the opening over: the loud time before it still counts. The core
    /// (0.08 s unbroken) does start again after it, so it opens 0.08 s
    /// after the dip, a window sooner than starting over.
    func testADipDoesNotStartTheOpeningAgain() {
        for frames in [4_800, 480] {
            let dipped = gateChanges([(0.5, quiet), (0.06, speech), (0.02, quiet), (0.2, speech), (1, quiet)], frames: frames)
            XCTAssertEqual(dipped.first?.at ?? 0, 0.66, accuracy: 0.015, "\(frames)")
            let twice = gateChanges([(0.5, quiet), (0.06, speech), (0.04, quiet), (0.2, speech), (1, quiet)], frames: frames,
                                    overVoice: true)
            XCTAssertEqual(twice.first?.at ?? 0, 0.68, accuracy: 0.015, "\(frames)")
        }
    }

    /// A cough opens it, over the voice too; a click doesn't; clicks every
    /// 80 to 125 ms don't, wherever they fall in the windows; the voice's
    /// echo just under the raised threshold never does.
    func testSoundsThatAreNotWords() {
        for overVoice in [false, true] {
            let bed: Float = overVoice ? -40 : quiet
            let cough: [(seconds: Double, level: Float)] = [(0.02, -24), (0.08, -18), (0.12, -22), (0.1, -30)]
            for at in openings(cough, bed: bed, overVoice: overVoice) {
                XCTAssertEqual(at ?? 0, 0.1, accuracy: 0.025)
            }
            XCTAssertEqual(openings([(0.015, -10)], bed: bed, overVoice: overVoice), [nil, nil, nil])
            for gap in [0.08, 0.09, 0.1, 0.11, 0.125] {
                for offset in [0, 0.003, 0.007, 0.011, 0.016] {
                    let typing = Array(repeating: [(0.015, Float(-10)), (gap - 0.015, bed)], count: 10).flatMap { $0 }
                    XCTAssertEqual(openings([(offset, bed)] + typing, bed: bed, overVoice: overVoice), [nil, nil, nil],
                                   "every \(gap) s, \(offset) s in, \(overVoice ? "over the voice" : "in silence")")
                }
            }
        }
        // Hovering at -36 to -33 dBFS, in 10 ms steps.
        let echo = (0..<200).map { step -> (seconds: Double, level: Float) in (0.01, -36 + Float(step * 7 % 4)) }
        XCTAssertEqual(openings(echo, bed: -40, overVoice: true), [nil, nil, nil])
    }

    /// Typing as a microphone hears it, as the second review of 2026-12-11
    /// described it: bursts of 3 to 5 keys at 6 to 10 a second, 0.2 to
    /// 0.5 s apart; each key a key-down click of 10 to 15 ms and a key-up
    /// click 6 dB softer 60 to 110 ms later; most pairs rolled, the next key
    /// 20 to 60 ms after the last; clicks up to 4 dB under `level`. Its
    /// power sample by sample at `rate`, on a bed. Pseudo-random from
    /// `seed`, so an opening can be found again. Synthetic: no recorded
    /// keyboard.
    private func typing(seed: UInt64, level: Float, bed: Float, seconds: Double, rate: Double) -> [Float] {
        var state = seed
        func random() -> Double {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(state >> 11) / Double(UInt64(1) << 53)
        }
        func power(_ db: Float) -> Float { Float(pow(10, Double(db) / 10)) }
        var sound = Array(repeating: power(bed), count: Int(seconds * rate))
        func click(_ at: Double, _ db: Float, _ length: Double) {
            let start = Int(at * rate), end = min(sound.count, start + Int(length * rate))
            guard start < end else { return }
            for index in start..<end { sound[index] += power(db) }
        }
        var at = 0.3 + random() * 0.02
        while at < seconds - 0.5 {
            let keys = 3 + Int(random() * 3)
            let perSecond = 6 + random() * 4
            for key in 0..<keys {
                let hold = 0.06 + random() * 0.05
                let loudness = level - Float(random() * 4)
                click(at, loudness, 0.01 + random() * 0.005)
                click(at + hold, loudness - 6, 0.008 + random() * 0.004)
                at += key % 2 == 0 && random() < 0.6 ? 0.02 + random() * 0.04 : 1 / perSecond
            }
            at += 0.2 + random() * 0.3
        }
        return sound
    }

    /// Fast typing keeps it shut, in silence and over the voice, at -20 to
    /// -30 dBFS. Judged whole windows by their RMS, with a 0.06 s core, the
    /// same typing opened it in about two runs of three in silence and over
    /// the voice at -20: a click made its whole window loud. Each window is
    /// now the quieter of its halves, and the core 0.08 s. One run here
    /// still opens it, in silence with 21 ms windows: in a sweep of 400
    /// seeds at 48 kHz, 2 of 7,200 runs opened it, both this one.
    func testTypingDoesNotOpenTheGate() {
        let rate = 16_000.0
        // 100 ms, 21 ms and 10 ms at this rate.
        let frameCounts = [1_600, 341, 160]
        var opened: [String] = []
        for overVoice in [false, true] {
            let bed: Float = overVoice ? -40 : quiet
            for level: Float in [-20, -25, -30] {
                for seed in 1...20 {
                    let sound = typing(seed: UInt64(seed), level: level, bed: bed, seconds: 3, rate: rate)
                    for frames in frameCounts where gateChanges(power: sound, frames: frames, rate: rate,
                                                                 overVoice: overVoice).contains(where: \.talking) {
                        opened.append("seed \(seed), \(frames) frames, \(Int(level)) dBFS, \(overVoice ? "over the voice" : "in silence")")
                    }
                }
            }
        }
        XCTAssertEqual(opened, ["seed 16, 341 frames, -20 dBFS, in silence", "seed 16, 341 frames, -25 dBFS, in silence"])
    }

    /// A window keeps its loudness, not its verdict: once the voice starts,
    /// sound just before it that only the lower threshold took for talking
    /// doesn't count towards opening over the voice; and the voice's echo,
    /// under the raised threshold while it played, doesn't count once it
    /// stops.
    func testWindowsAreJudgedAgainstTheThresholdNow() {
        var gate = VoiceText.Gate()
        for _ in 0..<3 { XCTAssertNil(gate.step(level: -36, seconds: 0.02, overVoice: false)) }
        // Verdicts kept, these 0.06 s and two windows would have opened it.
        for _ in 0..<4 { XCTAssertNil(gate.step(level: -25, seconds: 0.02, overVoice: true)) }
        XCTAssertEqual(gate.step(level: -25, seconds: 0.02, overVoice: true)?.talking, true)

        gate = VoiceText.Gate()
        for _ in 0..<6 { XCTAssertNil(gate.step(level: -34, seconds: 0.02, overVoice: true)) }
        for _ in 0..<4 { XCTAssertNil(gate.step(level: -30, seconds: 0.02, overVoice: false)) }
        XCTAssertEqual(gate.step(level: -30, seconds: 0.02, overVoice: false)?.talking, true)
    }

    /// A window is as loud as the quieter of its halves: a click in one half
    /// barely moves it, a steady sound is its own level.
    func testAWindowIsAsLoudAsItsQuieterHalf() {
        let steady = [Float](repeating: 0.1, count: 960)
        steady.withUnsafeBufferPointer { XCTAssertEqual(VoiceText.Gate.level(of: $0), -20, accuracy: 0.01) }
        var click = [Float](repeating: 0.001, count: 960)
        for index in 0..<480 { click[index] = 0.3 }
        click.withUnsafeBufferPointer { XCTAssertEqual(VoiceText.Gate.level(of: $0), -60, accuracy: 0.01) }
        let silence = [Float](repeating: 0, count: 960)
        silence.withUnsafeBufferPointer { XCTAssertEqual(VoiceText.Gate.level(of: $0), -160) }
        [Float]().withUnsafeBufferPointer { XCTAssertEqual(VoiceText.Gate.level(of: $0), -160) }
    }

    // MARK: - After the gate closes

    /// Words from before the close, come late, keep the pause from the
    /// close; words someone is still saying start it again.
    func testWordsAfterTheCloseRetimeOrRestartThePause() {
        func after(added: Bool = true, final end: Double? = nil, fed: Double, caughtUp: Bool = false) -> VoiceText.PauseAfterWords {
            VoiceText.pauseAfterWords(added: added, finalEnd: end, closedAt: 10, fedSinceClose: fed, caughtUp: caughtUp)
        }
        // A guess that adds nothing (revised), however late.
        XCTAssertEqual(after(added: false, fed: 2), .retime)
        // The last word of a sentence in a guess soon after the close.
        XCTAssertEqual(after(fed: 0.3), .retime)
        XCTAssertEqual(after(fed: VoiceText.lateWordsBound), .retime)
        // Words in a guess later than that: maybe someone trailing off under
        // the threshold, still talking.
        XCTAssertEqual(after(fed: 0.6), .restart)
        XCTAssertEqual(after(fed: 1.4), .restart)
        // Once recognition has handed over everything up to the close, new
        // words are after it.
        XCTAssertEqual(after(fed: 0.2, caughtUp: true), .restart)
        // A final says for itself: words ending before the close, however
        // late they come, and words after it.
        XCTAssertEqual(after(final: 9.7, fed: 0.9), .retime)
        XCTAssertEqual(after(final: 10.4, fed: 0.6), .restart)
        XCTAssertEqual(after(final: 10.2, fed: 0.3), .restart)
    }

    /// Results as recognition hands them over: a guess runs from where its
    /// stretch began, a final carries its words' own range.
    private struct Results {
        var heard = VoiceText.Heard()
        var joinable = true
        @discardableResult
        mutating func guess(_ start: Double, _ text: String) -> VoiceText.Heard.Taken {
            heard.take(isFinal: false, from: start, to: start + 1, text: text, lateMayJoin: joinable)
        }
        @discardableResult
        mutating func final(_ start: Double, _ end: Double, _ text: String) -> VoiceText.Heard.Taken {
            heard.take(isFinal: true, from: start, to: end, text: text, lateMayJoin: joinable)
        }
    }

    /// Words dropped as echo or faint with the gate shut end their stretch
    /// for a recogniser that starts afresh, once, and what begins before
    /// that point is dropped as it comes. The owner's Studio Display call
    /// (2026-12-16, 14:05): echo of a Nemotron stretch begun at 254.590 s
    /// dropped at 258.972 s (fed), and the stretch's final, 254.590 to
    /// 266.750 s, came 8 s later with the user's words behind the voice's.
    func testAStretchWhoseWordsWereDroppedWithTheGateShutEndsThere() {
        XCTAssertTrue(VoiceText.endsDroppedStretch(gateOpen: false, startsAfresh: true, stretch: 254.590, heardFrom: nil))
        // Its later final is dropped as it comes (the listener asks before
        // the stretch's words are taken).
        XCTAssertTrue(VoiceText.heardBefore(cutoff: 258.972, start: 254.590))
        // Once a stretch: the same one again (the turn dropped as echo
        // after its words were) is over already.
        XCTAssertFalse(VoiceText.endsDroppedStretch(gateOpen: false, startsAfresh: true, stretch: 254.590, heardFrom: 258.972))
        // The next stretch begins at the point or after: heard, and ended in
        // its turn if its words are dropped too.
        XCTAssertFalse(VoiceText.heardBefore(cutoff: 258.972, start: 258.972))
        XCTAssertTrue(VoiceText.endsDroppedStretch(gateOpen: false, startsAfresh: true, stretch: 259.4, heardFrom: 258.972))
        // Not with the gate open, not for Apple's recognisers, not for a
        // stretch over already.
        XCTAssertFalse(VoiceText.endsDroppedStretch(gateOpen: true, startsAfresh: true, stretch: 254.590, heardFrom: nil))
        XCTAssertFalse(VoiceText.endsDroppedStretch(gateOpen: false, startsAfresh: false, stretch: 254.590, heardFrom: nil))
        XCTAssertFalse(VoiceText.endsDroppedStretch(gateOpen: false, startsAfresh: true, stretch: nil, heardFrom: nil))

        // As the turn is put together. The voice's words, dropped as echo
        // (`discardHeard` hands them on), then the stretch's final with the
        // user's word after them, as the turn read at question 5 (the
        // handed words a reconstruction: the log has none). Left open,
        // the final brings the voice's words back past those handed on.
        var open = Results()
        open.guess(254.590, "the alternative is a small")
        _ = open.heard.handOn(fed: 258.972, through: 258.972, remember: false)
        XCTAssertEqual(open.final(254.590, 266.750, "the alternative is a small switch on the very definitely"),
                       .words("switch on the very definitely", trimmed: true))
        // Ended at the drop: that final never reaches the turn, and the
        // user's words come in a stretch of their own.
        var ended = Results()
        ended.guess(254.590, "the alternative is a small")
        _ = ended.heard.handOn(fed: 258.972, through: 258.972, remember: false)
        XCTAssertEqual(ended.guess(266.4, "definitely"), .words("definitely", trimmed: false))
        XCTAssertEqual(ended.final(266.4, 266.750, "definitely"), .words("definitely", trimmed: false))
        XCTAssertEqual(ended.heard.text, "definitely")
    }

    /// A faint final ends its stretch and takes no words out of the turn:
    /// the guess that stood for the stretch stays, and a stretch already
    /// over keeps its words (taken as a final of no words, it lost them).
    func testAFaintFinalEndsItsStretchAndKeepsTheGuess() {
        var r = Results()
        r.guess(0, "can you run the tests")
        r.heard.endWithoutWords(from: 1.6, to: 2.0)
        XCTAssertNil(r.heard.open)
        XCTAssertEqual(r.heard.text, "can you run the tests")
        // Over already, its guess moved into the turn: a faint final of it
        // changes nothing.
        r.guess(2.5, "and the build")
        r.guess(4.0, "please")
        r.heard.endWithoutWords(from: 3.0, to: 3.4)
        XCTAssertEqual(r.heard.text, "can you run the tests and the build please")
        XCTAssertEqual(r.heard.open, 4.0)
        // Taken as a final of no words, the stretch's words went.
        var old = Results()
        old.guess(0, "can you run the tests")
        old.guess(2.5, "and the build")
        old.final(1.6, 2.0, "")
        XCTAssertEqual(old.heard.text, "and the build")
    }

    /// A guess running past the faint final that ends its stretch is
    /// dropped: its later words come again in the next stretch's results,
    /// and kept, the turn held them twice, with the faint words.
    func testAFaintFinalDropsAGuessThatOutrunsIt() {
        var r = Results()
        _ = r.heard.take(isFinal: false, from: 1, to: 3, text: "mm can you run it", lateMayJoin: true)
        r.heard.endWithoutWords(from: 1, to: 2)
        XCTAssertNil(r.heard.open)
        XCTAssertEqual(r.heard.text, "")
        _ = r.heard.take(isFinal: false, from: 2, to: 3.2, text: "can you run it", lateMayJoin: true)
        _ = r.heard.take(isFinal: true, from: 2, to: 3.2, text: "Can you run it?", lateMayJoin: true)
        XCTAssertEqual(r.heard.text, "Can you run it?")
        // A guess that ends with the final (within recognition's slack)
        // stays, as before.
        var kept = Results()
        _ = kept.heard.take(isFinal: false, from: 1, to: 2.03, text: "can you run it", lateMayJoin: true)
        kept.heard.endWithoutWords(from: 1.5, to: 2)
        XCTAssertEqual(kept.heard.text, "can you run it")
    }

    /// The flow seen in the first call: guesses, the stretch's final, the
    /// next stretch's guesses from where it ended.
    func testHeardPutsStretchesTogether() {
        var r = Results()
        r.guess(0, "can you")
        r.guess(0, "can you run")
        r.final(0.2, 1.4, "Can you run")
        r.guess(1.4, "the tests")
        XCTAssertEqual(r.heard.text, "Can you run the tests")
        r.final(1.5, 2.1, "the tests.")
        XCTAssertEqual(r.heard.text, "Can you run the tests.")
    }

    /// A stretch's final that comes after the next stretch's first guess
    /// replaces the guess that stood for it, not adds its words again.
    func testALateFinalForAStretchAlreadyMovedIsNotDoubled() {
        var r = Results()
        r.guess(0, "hello there")
        r.guess(1.2, "how are")
        XCTAssertEqual(r.heard.text, "hello there how are")
        r.final(0.1, 1.0, "Hello there.")
        XCTAssertEqual(r.heard.text, "Hello there. how are")
        r.final(1.3, 2.0, "How are you?")
        XCTAssertEqual(r.heard.text, "Hello there. How are you?")
    }

    /// The turn ended while its stretch was open, and the stretch's final
    /// comes after: the words the turn took are left out of it.
    func testTheRestOfAStretchHandedOnIsTheNewTurns() {
        var r = Results()
        r.guess(0, "can you run the")
        XCTAssertEqual(r.heard.handOn(fed: 2, through: 1.8, remember: false), "can you run the")
        XCTAssertEqual(r.guess(0, "can you run the tests and"), .words("tests and", trimmed: true))
        r.final(0.1, 2.6, "Can you run the tests and")
        XCTAssertEqual(r.heard.text, "tests and")
    }

    /// After a finalize, the stretch that was open may end with no final of
    /// its own, and the next guess start where the finalize ran to (by the
    /// documentation) or at the stretch's start (not ruled out). Either
    /// way, no words are lost or doubled, in a turn or after a hand-on.
    func testAStretchFinalizedWithoutAFinal() {
        // In a turn, the user going on: the next guess at the finalize's time.
        var r = Results()
        r.guess(0, "hello there")
        r.heard.finalizing(through: 1.5)
        r.guess(1.5, "how are you")
        XCTAssertEqual(r.heard.text, "hello there how are you")
        // The same, the next guess back at the stretch's start, carrying on.
        r = Results()
        r.guess(0, "hello there")
        r.heard.finalizing(through: 1.5)
        r.guess(0, "hello there how are you")
        XCTAssertEqual(r.heard.text, "hello there how are you")
        // In a turn, the user's next words a final with no guess before it.
        r = Results()
        r.guess(0, "hello there")
        r.heard.finalizing(through: 1.5)
        r.final(1.8, 2.1, "Yes.")
        XCTAssertEqual(r.heard.text, "hello there Yes.")
        // After a hand-on: a guess at the finalize's time is all new.
        r = Results()
        r.guess(0, "can you run the tests")
        r.heard.finalizing(through: 1.5)
        _ = r.heard.handOn(fed: 1.7, through: 1.5, remember: false)
        XCTAssertEqual(r.guess(1.5, "yes"), .words("yes", trimmed: false))
        XCTAssertEqual(r.heard.text, "yes")
        // Or back at the stretch's start, the turn's words still in it.
        r = Results()
        r.guess(0, "can you run the tests")
        r.heard.finalizing(through: 1.5)
        _ = r.heard.handOn(fed: 1.7, through: 1.5, remember: false)
        r.guess(0, "can you run the tests yes")
        XCTAssertEqual(r.heard.text, "yes")
        // A short "yes" whose first result is a final: kept whole.
        r = Results()
        r.guess(0, "can you run the tests")
        r.heard.finalizing(through: 1.5)
        _ = r.heard.handOn(fed: 1.7, through: 1.5, remember: false)
        XCTAssertEqual(r.final(2.4, 2.7, "Yes."), .words("Yes.", trimmed: false))
        XCTAssertEqual(r.heard.text, "Yes.")
        // The same with no finalize asked: from the audio fed at the hand-on.
        r = Results()
        r.guess(0, "can you run the tests")
        _ = r.heard.handOn(fed: 1.7, through: 1.7, remember: false)
        r.final(2.4, 2.7, "Yes.")
        XCTAssertEqual(r.heard.text, "Yes.")
    }

    /// After a finalize the next guess may come back at the stretch's start
    /// with only the new words in it: the old words are then the stretch's,
    /// final with no final result, in a turn and after a hand-on. Until the
    /// second review of 2026-12-11 the new words replaced them in a turn and
    /// came twice once their final came, and after a hand-on the user's
    /// first words were dropped by the count of the old ones.
    func testANewStretchAtTheOldStart() {
        // In a turn.
        var r = Results()
        r.guess(0, "hello there")
        r.heard.finalizing(through: 1.5)
        r.guess(0, "how are")
        XCTAssertEqual(r.heard.text, "hello there how are")
        r.final(1.6, 2.2, "How are you?")
        XCTAssertEqual(r.heard.text, "hello there How are you?")
        // The old stretch's own final, if it still comes, takes its place.
        r.final(0.1, 1.0, "Hello there.")
        XCTAssertEqual(r.heard.text, "Hello there. How are you?")
        // The repeat form, to its final.
        r = Results()
        r.guess(0, "hello there")
        r.heard.finalizing(through: 1.5)
        r.guess(0, "hello there how are")
        r.final(0, 2.2, "Hello there, how are you?")
        XCTAssertEqual(r.heard.text, "Hello there, how are you?")
        // After a hand-on: the user's words, all of them.
        r = Results()
        r.guess(0, "can you run the tests")
        r.heard.finalizing(through: 1.5)
        _ = r.heard.handOn(fed: 1.7, through: 1.5, remember: false)
        XCTAssertEqual(r.guess(0, "yes please"), .words("yes please", trimmed: false))
        r.final(1.8, 2.4, "Yes please.")
        XCTAssertEqual(r.heard.text, "Yes please.")
        // The repeat form after a hand-on, to its final.
        r = Results()
        r.guess(0, "can you run the tests")
        r.heard.finalizing(through: 1.5)
        _ = r.heard.handOn(fed: 1.7, through: 1.5, remember: false)
        XCTAssertEqual(r.guess(0, "can you run the tests yes please"), .words("yes please", trimmed: true))
        r.final(0, 2.4, "Can you run the tests? Yes, please.")
        XCTAssertEqual(r.heard.text, "Yes, please.")
    }

    /// New words that begin with the stretch's first word ("the tests",
    /// then "the build") can't be told from a revision of it: the guess is
    /// held, and its final says by its own time. A word shown late, never
    /// lost or doubled. A one-word stretch is held the same way whatever
    /// follows: its revision changes its only word.
    func testNewWordsThatBeginAlikeWaitForTheirFinal() {
        var r = Results()
        r.guess(0, "the tests")
        r.heard.finalizing(through: 1.5)
        XCTAssertEqual(r.guess(0, "the build is"), .words("", trimmed: false))
        XCTAssertEqual(r.heard.text, "the tests")
        r.final(1.6, 2.4, "The build is green.")
        XCTAssertEqual(r.heard.text, "the tests The build is green.")
        r.final(0.1, 1.2, "The tests.")
        XCTAssertEqual(r.heard.text, "The tests. The build is green.")
        // A revision that begins alike: held, then its final.
        r = Results()
        r.guess(0, "the test")
        r.heard.finalizing(through: 1.5)
        r.guess(0, "the tests are")
        XCTAssertEqual(r.heard.text, "the test")
        r.final(0, 1.4, "The tests are.")
        XCTAssertEqual(r.heard.text, "The tests are.")
        // After a hand-on.
        r = Results()
        r.guess(0, "the tests")
        r.heard.finalizing(through: 1.5)
        _ = r.heard.handOn(fed: 1.7, through: 1.5, remember: false)
        XCTAssertEqual(r.guess(0, "the build"), .words("", trimmed: true))
        r.final(1.6, 2.4, "The build is green.")
        XCTAssertEqual(r.heard.text, "The build is green.")
        // One word.
        r = Results()
        r.guess(0, "no")
        r.heard.finalizing(through: 1.5)
        r.guess(0, "know")
        XCTAssertEqual(r.heard.text, "no")
        r.final(0, 0.6, "Know.")
        XCTAssertEqual(r.heard.text, "Know.")
    }

    /// An `ending` for no stretch goes once a stretch opens, and one for a
    /// stretch begun after it is let go: no stretch is ended at or before
    /// its own start, and nothing comes twice.
    func testAnEndingOutlivedIsLetGo() {
        // A finalize with nothing open, then a guess from before its time.
        var r = Results()
        r.final(0, 1.0, "Hello.")
        r.heard.finalizing(through: 1.2)
        r.guess(1.0, "how are")
        XCTAssertNil(r.heard.ending)
        r.guess(2.0, "and you")
        r.final(1.25, 1.9, "How are?")
        XCTAssertEqual(r.heard.text, "Hello. How are? and you")
        // A finalize asked while the open stretch began after its time.
        r = Results()
        r.final(0, 1.0, "Hello.")
        r.guess(2.0, "later")
        r.heard.finalizing(through: 1.5)
        r.guess(2.0, "later words")
        XCTAssertEqual(r.heard.parts.count, 1)
        XCTAssertEqual(r.heard.text, "Hello. later words")
        r.final(2.0, 2.8, "Later words.")
        XCTAssertEqual(r.heard.text, "Hello. Later words.")
    }

    /// A stretch taken as over whose final has no words: its guess goes.
    func testAnEmptyFinalTakesAMovedGuessAway() {
        var r = Results()
        r.guess(0, "uh")
        r.guess(1.2, "run it")
        XCTAssertEqual(r.heard.text, "uh run it")
        r.final(0.1, 0.9, "")
        XCTAssertEqual(r.heard.text, "run it")
    }

    func testWhetherAGuessGoesOnFromItsStretch() {
        XCTAssertEqual(VoiceText.continuation(of: ["hello", "there"], in: "hello there how"), .continues)
        XCTAssertEqual(VoiceText.continuation(of: ["hello", "there"], in: "yellow there"), .continues)
        XCTAssertEqual(VoiceText.continuation(of: ["hello", "there"], in: "how are"), .new)
        XCTAssertEqual(VoiceText.continuation(of: ["the", "tests"], in: "the build"), .unsure)
        XCTAssertEqual(VoiceText.continuation(of: ["no"], in: "okay go"), .unsure)
        XCTAssertEqual(VoiceText.continuation(of: [], in: "anything"), .continues)
        XCTAssertEqual(VoiceText.continuation(of: ["hello"], in: ""), .continues)
    }

    /// The stretch's own final after a finalize, as usual, adds nothing
    /// twice; a later stretch's final that starts after the finalize's time
    /// is its own, not a new stretch's.
    func testAFinalAfterAFinalizeIsItsStretchs() {
        var r = Results()
        r.guess(0, "hello there")
        r.heard.finalizing(through: 1.5)
        r.final(0.1, 1.0, "Hello there.")
        r.guess(1.0, "how")
        r.final(1.8, 2.2, "How?")
        XCTAssertEqual(r.heard.text, "Hello there. How?")
    }

    /// Results for audio of a turn already handed on, adding nothing, are
    /// dropped.
    func testResultsOfATurnHandedOnAreLate() {
        var r = Results()
        r.final(0.1, 1.0, "Hello there.")
        _ = r.heard.handOn(fed: 1.6, through: 1.5, remember: true)
        XCTAssertEqual(r.final(0.1, 1.0, "Hello there."), .late)
        XCTAssertEqual(r.heard.text, "")
    }

    /// The last word of a turn that came after it was handed on joins it:
    /// the turn is that one again, whole, not the word alone. Words after
    /// its end, or too late, are a new turn's.
    func testLateWordsJoinTheTurnHandedOn() {
        var r = Results()
        r.guess(0, "can you run the")
        _ = r.heard.handOn(fed: 2, through: 1.8, remember: true)
        XCTAssertEqual(r.final(0.1, 1.5, "Can you run the tests?"), .lateWords("tests?"))
        XCTAssertEqual(r.heard.text, "can you run the tests?")
        // The word in a guess first, then its final.
        r = Results()
        r.guess(0, "can you run the")
        _ = r.heard.handOn(fed: 2, through: 1.8, remember: true)
        r.guess(0, "can you run the tests")
        XCTAssertEqual(r.heard.text, "tests")
        XCTAssertEqual(r.final(0.1, 1.5, "Can you run the tests?"), .lateWords("tests?"))
        XCTAssertEqual(r.heard.text, "can you run the tests?")
        // A late stretch of its own, all before the turn's end.
        r = Results()
        r.final(0.1, 1.0, "Can you run")
        _ = r.heard.handOn(fed: 2, through: 1.8, remember: true)
        XCTAssertEqual(r.final(1.1, 1.5, "the tests?"), .lateWords("the tests?"))
        XCTAssertEqual(r.heard.text, "Can you run the tests?")
        // Words that end after the turn's end are the user going on.
        r = Results()
        r.guess(0, "can you run the")
        _ = r.heard.handOn(fed: 2, through: 1.8, remember: true)
        XCTAssertEqual(r.final(0.1, 2.4, "Can you run the tests please"), .words("tests please", trimmed: true))
        XCTAssertEqual(r.heard.text, "tests please")
        // Too long after the hand-on to join.
        r = Results()
        r.joinable = false
        r.guess(0, "can you run the")
        _ = r.heard.handOn(fed: 2, through: 1.8, remember: true)
        XCTAssertEqual(r.final(0.1, 1.5, "Can you run the tests?"), .words("tests?", trimmed: true))
        // Echo dropped isn't a turn to join.
        r = Results()
        r.guess(0, "do you want me to")
        _ = r.heard.handOn(fed: 2, through: 2, remember: false)
        XCTAssertEqual(r.final(0.1, 1.5, "Do you want me to run it?"), .words("run it?", trimmed: true))
    }

    func testHandedWordsLineUpWithTokens() {
        let handed = VoiceText.handedWords("check foo/bar now")
        XCTAssertEqual(handed.count, 3)
        XCTAssertEqual(VoiceText.dropping(handed: handed, from: "check foo/bar now and push"), "and push")
    }

    func testSearchCallFindsWhatWasSaidInOrder() {
        let start = Date(timeIntervalSince1970: 1_000_000)
        let entries: [VoiceText.CallEntry] = [
            .init(at: start, who: .user, text: "Could you hang up the call yourself when we're done?"),
            .init(at: start.addingTimeInterval(5), who: .voice, text: "Not yet, I can't end the call myself."),
            .init(at: start.addingTimeInterval(60), who: .user, text: "Let's look at the settings tab."),
            .init(at: start.addingTimeInterval(70), who: .sent, text: "Move the Voice tab between General and Updates."),
        ]
        let now = start.addingTimeInterval(300)
        let found = VoiceText.searchCall(entries, for: "did we talk about hanging up the call?", now: now)
        XCTAssertTrue(found.hasPrefix("1 of 4"), found)
        XCTAssertTrue(found.contains("5 min ago, the user said: Could you hang up"), found)

        let tab = VoiceText.searchCall(entries, for: "voice tab", now: now)
        XCTAssertTrue(tab.contains("you sent the session's agent: Move the Voice tab"), tab)
        XCTAssertTrue(tab.contains("the user said: Let's look at the settings tab."), tab)
        // Oldest first.
        XCTAssertLessThan(tab.range(of: "settings tab")!.lowerBound, tab.range(of: "Move the Voice")!.lowerBound)

        XCTAssertTrue(VoiceText.searchCall(entries, for: "pricing", now: now).hasPrefix("Nothing in this call"))
        XCTAssertTrue(VoiceText.searchCall(entries, for: "", now: now).hasPrefix("The latest of this call"))
        XCTAssertEqual(VoiceText.searchCall([], for: "x", now: now), "Nothing has been said in this call yet.")
    }

    func testStem() {
        XCTAssertEqual(VoiceText.stem("hanging"), "hang")
        XCTAssertEqual(VoiceText.stem("settings"), "setting")
        XCTAssertEqual(VoiceText.stem("stopped"), "stop")
        XCTAssertEqual(VoiceText.stem("tabs"), "tab")
        XCTAssertEqual(VoiceText.stem("bus"), "bus")
    }

    func testSearchCallCutsALongEntryRoundTheMatch() {
        let long = String(repeating: "filler words here ", count: 60) + "the shadow is done " + String(repeating: "more text ", count: 60)
        let found = VoiceText.searchCall([.init(at: Date(), who: .wortel, text: long)], for: "shadow", now: Date())
        XCTAssertTrue(found.contains("the shadow is done"), found)
        XCTAssertLessThan(found.count, 520)
    }

    func testSpokenDuration() {
        XCTAssertEqual(VoiceText.spokenDuration(4.4), "4 s")
        XCTAssertEqual(VoiceText.spokenDuration(120), "2 min")
        XCTAssertEqual(VoiceText.spokenDuration(130), "2 min 10 s")
        XCTAssertEqual(VoiceText.spokenDuration(3900), "1 h 5 min")
    }

    // MARK: An answer while background agents run

    /// Told like a finished turn, with its message, and that agents still
    /// run; the state says answered, not working (2026-12-12).
    func testAnAnswerWhileAgentsRunIsToldAsAnswered() {
        let update = VoiceText.heldAnswerUpdate(message: "The header is fixed.", agents: 2)
        XCTAssertEqual(update, """
            Claude Code answered. 2 background agents it started are still running, so it may add more. Its message:
            The header is fixed.
            """)
        XCTAssertEqual(VoiceText.heldAnswerUpdate(message: nil, agents: 1),
                       "Claude Code answered. 1 background agent it started is still running, so it may add more.")
        XCTAssertEqual(VoiceText.heldAnswerState(agents: 1, ago: 34),
                       "Claude Code has answered, 34 s ago. 1 background agent it started is still running, so it may add more when they finish.")
        // Heard only in a replay: when is not known.
        XCTAssertEqual(VoiceText.heldAnswerState(agents: 3, ago: nil),
                       "Claude Code has answered. 3 background agents it started are still running, so it may add more when they finish.")
        for text in [update, VoiceText.heldAnswerState(agents: 2, ago: 5)] {
            XCTAssertFalse(text.contains("\u{2014}") || text.contains("\u{2013}"), text)
            XCTAssertFalse(text.contains("working"), text)
        }
    }

    /// The mind is told the name of the agent running in the session,
    /// whichever it is, and "the agent" when none runs (2026-12-12).
    func testTheMindNamesTheSessionsAgent() {
        XCTAssertEqual(VoiceText.agentName("claude"), "Claude Code")
        XCTAssertEqual(VoiceText.agentName("codex"), "Codex")
        XCTAssertEqual(VoiceText.agentName("pi"), "Pi")
        XCTAssertEqual(VoiceText.agentName("gemini"), "Gemini CLI")
        XCTAssertEqual(VoiceText.agentName(nil), "the agent")
        XCTAssertEqual(VoiceText.capitalised("the agent"), "The agent")
        XCTAssertEqual(VoiceText.turnDoneUpdate(message: "Done.", toldWhileHeld: nil, agent: "Codex"),
                       "Codex finished its turn. Its last message:\nDone.")
        XCTAssertEqual(VoiceText.turnDoneUpdate(message: "Done.", toldWhileHeld: nil, agent: "the agent"),
                       "The agent finished its turn. Its last message:\nDone.")
        let messages = [VoiceText.SessionMessage(at: nil, fromUser: true, text: "Fix the build"),
                        VoiceText.SessionMessage(at: nil, fromUser: false, text: "Fixed it.")]
        let read = VoiceText.readSession(messages, query: "", last: 6, now: Date(), agent: "Pi")
        XCTAssertTrue(read.hasPrefix("The latest 2 of 2 messages in this Pi session"), read)
        XCTAssertTrue(read.contains("[2] Pi, earlier: Fixed it."), read)
        XCTAssertEqual(VoiceText.readSession([], query: "", last: 6, now: Date(), agent: "Codex"),
                       "Nothing has been said in this Codex session yet.")
        let unknown = VoiceText.unreportedState(agent: "Gemini CLI")
        XCTAssertTrue(unknown.hasPrefix("Gemini CLI is running"), unknown)
        XCTAssertTrue(unknown.contains("isn't known"), unknown)
        XCTAssertFalse(unknown.contains("idle"), unknown)
        XCTAssertEqual(VoiceText.readingTools, ["check_agent", "search_this_call", "read_agent_session"])
    }

    /// The turn's end after that: the message again only if it is new.
    func testATurnEndAfterAHeldAnswerTellsOnlyWhatIsNew() {
        XCTAssertEqual(VoiceText.turnDoneUpdate(message: "Done.", toldWhileHeld: nil),
                       "Claude Code finished its turn. Its last message:\nDone.")
        XCTAssertEqual(VoiceText.turnDoneUpdate(message: "Both agents agree.", toldWhileHeld: "Done."),
                       "Claude Code finished its turn. Its last message:\nBoth agents agree.")
        let nothingNew = VoiceText.turnDoneUpdate(message: "Done.", toldWhileHeld: "Done.")
        XCTAssertFalse(nothingNew.contains("Done."), nothingNew)
        XCTAssertTrue(nothingNew.contains("nothing new"), nothingNew)
    }

    // MARK: Calling back

    func testACallbackRingsOnlyWhenNothingElseTakesIt() {
        func route(armed: Bool = true, same: Bool = false, ringing: Bool = false,
                   other: Bool = false, mayNot: Bool = false) -> VoiceText.CallbackRoute {
            VoiceText.callbackRoute(armed: armed, callWithThisSession: same, ringing: ringing,
                                    onAnotherCall: other, mayNotRing: mayNot)
        }
        XCTAssertEqual(route(armed: false, other: true), .ignore)
        XCTAssertEqual(route(), .ring)
        // On a call with that very session, the call hears it as any update.
        XCTAssertEqual(route(same: true, other: true), .intoCall)
        // One ring at a time.
        XCTAssertEqual(route(ringing: true, other: true), .queue)
        XCTAssertEqual(route(other: true), .waiting)
        XCTAssertEqual(route(mayNot: true), .missed)
        XCTAssertEqual(route(other: true, mayNot: true), .waiting)
        // Saying goodbye to call back, the call would hang up before telling
        // it: it rings after (2026-12-12 review).
        XCTAssertEqual(VoiceText.callbackRoute(armed: true, callWithThisSession: true, ringing: false, onAnotherCall: true,
                                               mayNotRing: false, goodbyeToCallBack: true), .queue)
    }

    /// The owner, 2026-12-13: two call-backs were missed at once with the
    /// display asleep and the lock screen up, on a Mac kept awake that let
    /// the owner straight back in. Only another app on the microphone stops
    /// a ring.
    func testACallBackRingsWithTheDisplayAsleepOrTheScreenLocked() {
        for asleep in [false, true] {
            for locked in [false, true] {
                XCTAssertTrue(VoiceText.mayRing(displayAsleep: asleep, locked: locked, micInUse: false), "\(asleep) \(locked)")
                XCTAssertFalse(VoiceText.mayRing(displayAsleep: asleep, locked: locked, micInUse: true), "\(asleep) \(locked)")
            }
        }
        // Begun seen: the usual 30 s.
        let began = Date(timeIntervalSince1970: 1_000)
        func end(_ unseen: Bool, seen: TimeInterval?) -> TimeInterval {
            VoiceText.ringEnds(began: began, unseen: unseen, seenAt: seen.map { began.addingTimeInterval($0) })
                .timeIntervalSince(began)
        }
        XCTAssertEqual(end(false, seen: nil), 30)
        XCTAssertEqual(end(false, seen: 25), 30, "a ring begun seen is never lengthened")
        // Begun dark or locked: rings while unseen, up to 60 s.
        XCTAssertEqual(end(true, seen: nil), 60)
        // Seen early: never shorter than the usual 30 s.
        XCTAssertEqual(end(true, seen: 2), 30)
        // Seen late in it: 20 s more to unlock and answer.
        XCTAssertEqual(end(true, seen: 25), 45)
        XCTAssertEqual(end(true, seen: 55), 75)
        // Bounded: 80 s at most.
        XCTAssertEqual(end(true, seen: 70), 80)
    }

    // A call-back and the call with its session (owner, 2026-12-13):
    // `VoiceCallback.told`, `ended` and `disarm` decide by these.

    private static let beforeCall = Date(timeIntervalSince1970: 1_000)
    private static let newsCame = Date(timeIntervalSince1970: 1_060)
    private static let mindArmed = Date(timeIntervalSince1970: 1_120)

    /// Armed before the call, the agent still working: nothing came, it
    /// stays, and rings at the session's next report.
    func testACallBackFromBeforeStaysWhileTheAgentStillWorks() {
        XCTAssertEqual(VoiceText.callBackAtEnd(armedSince: Self.beforeCall, untoldNewsAt: nil), .stays)
    }

    /// Armed before the call, the news told in it: used up, nothing armed
    /// at the end.
    func testTheNewsToldInTheCallUsesUpTheCallBackFromBefore() {
        XCTAssertTrue(VoiceText.callBackUsedUp(armedSince: Self.beforeCall, newsQueuedAt: Self.newsCame))
        XCTAssertEqual(VoiceText.callBackAtEnd(armedSince: nil, untoldNewsAt: nil), .nothing)
    }

    /// Armed before the call, the news came and was never told (a mute
    /// held it, the call hung up first): it rings with that news.
    func testNewsUntoldAtTheEndRingsTheCallBackFromBefore() {
        XCTAssertEqual(VoiceText.callBackAtEnd(armedSince: Self.beforeCall, untoldNewsAt: Self.newsCame), .ringsWithNews)
    }

    /// The mind armed its own after news it then never told: its own waits
    /// for the next report (it was armed for work after that news).
    func testTheMindsOwnArmedAfterTheNewsStays() {
        XCTAssertFalse(VoiceText.callBackUsedUp(armedSince: Self.mindArmed, newsQueuedAt: Self.newsCame))
        XCTAssertEqual(VoiceText.callBackAtEnd(armedSince: Self.mindArmed, untoldNewsAt: Self.newsCame), .stays)
    }

    /// Nothing armed and news untold: nothing rings.
    func testNoCallBackRingsNothingAtTheEnd() {
        XCTAssertEqual(VoiceText.callBackAtEnd(armedSince: nil, untoldNewsAt: Self.newsCame), .nothing)
    }

    /// The mind's own call-back, armed over one from before, called off by
    /// the owner talking over the goodbye: the one from before comes back
    /// (decided 2026-12-13), not "nothing rings" while the agent works.
    func testCallingOffTheMindsCallBackPutsTheOneFromBeforeBack() {
        XCTAssertTrue(VoiceText.callBackPutBack(setAsideSince: Self.beforeCall, now: Self.mindArmed))
    }

    /// The news told since: the one set aside was used up with it
    /// (`told` drops it by `callBackUsedUp`), so nothing comes back.
    func testCallingOffAfterTheNewsWasToldPutsNothingBack() {
        XCTAssertTrue(VoiceText.callBackUsedUp(armedSince: Self.beforeCall, newsQueuedAt: Self.newsCame))
        XCTAssertFalse(VoiceText.callBackPutBack(setAsideSince: nil, now: Self.mindArmed))
    }

    /// None set aside, or one that has run out: nothing is armed after.
    func testCallingOffWithNothingLiveSetAsidePutsNothingBack() {
        XCTAssertFalse(VoiceText.callBackPutBack(setAsideSince: nil, now: Self.mindArmed))
        XCTAssertFalse(VoiceText.callBackPutBack(setAsideSince: Self.beforeCall,
                                                 now: Self.beforeCall.addingTimeInterval(VoiceText.callbackLasts)))
    }

    func testACallbackRunsOutAfterTwoHours() {
        let armed = Date(timeIntervalSince1970: 0)
        XCTAssertTrue(VoiceText.callbackArmed(since: armed, now: armed.addingTimeInterval(7_199)))
        XCTAssertFalse(VoiceText.callbackArmed(since: armed, now: armed.addingTimeInterval(7_200)))
    }

    /// What makes a callback or a call look in the transcript: the
    /// program's own `working`, repeats and words or none, and a record of a
    /// piece of its work opening or clearing; never a replay. And what a call is then told:
    /// an answer that landed during the call, with agents still running,
    /// once.
    func testAWorkingReportAsksForOneLook() {
        let root = ProgramStatusReport.status(ProgramStatus(state: .working))
        XCTAssertTrue(ReportedStatus.asksForALook(root, replayed: false))
        XCTAssertFalse(ReportedStatus.asksForALook(root, replayed: true))
        // A piece of its work opening or clearing: the turn may have ended
        // with no root report (one that never set words sends none).
        var piece = ProgramStatus(state: .working)
        piece.id = "b4112lxa5"
        XCTAssertTrue(ReportedStatus.asksForALook(.status(piece), replayed: false))
        XCTAssertTrue(ReportedStatus.asksForALook(.clearRecord("b4112lxa5"), replayed: false))
        XCTAssertFalse(ReportedStatus.asksForALook(.clearRecord("b4112lxa5"), replayed: true))
        XCTAssertFalse(ReportedStatus.asksForALook(.status(ProgramStatus(state: .done)), replayed: false))
        XCTAssertFalse(ReportedStatus.asksForALook(.clear, replayed: false))

        let began = Date(timeIntervalSince1970: 1_000_000)
        func tells(ended: TimeInterval?, agents: Int = 2, message: String? = "Done.", told: String? = nil) -> Bool {
            VoiceText.tellsAnswerFound(endedAt: ended.map { began.addingTimeInterval($0) }, agents: agents,
                                       callSince: began, message: message, told: told)
        }
        XCTAssertTrue(tells(ended: 30))
        XCTAssertFalse(tells(ended: nil))
        XCTAssertFalse(tells(ended: 30, agents: 0))
        XCTAssertFalse(tells(ended: -600))
        XCTAssertFalse(tells(ended: 30, told: "Done."))
        XCTAssertTrue(tells(ended: 30, message: "Both agree.", told: "Done."))
        XCTAssertEqual(VoiceText.callbackLooksAgainAfter, 0.3)
    }

    /// A Stop hook's answer is told in a call only while background work
    /// runs (with none, Claude Code's `done` tells it), and once.
    func testAHookAnswerIsToldOnceWhileWorkRuns() {
        XCTAssertTrue(VoiceText.tellsHookAnswer(running: 1, message: "Done.", told: nil))
        XCTAssertFalse(VoiceText.tellsHookAnswer(running: 0, message: "Done.", told: nil))
        XCTAssertFalse(VoiceText.tellsHookAnswer(running: 2, message: "Done.", told: "Done."))
        XCTAssertTrue(VoiceText.tellsHookAnswer(running: 2, message: "Both agree.", told: "Done."))
    }

    /// A transcript watch hears writes and ends when the file is replaced.
    func testATranscriptWatchEndsWhenTheFileIsReplaced() {
        XCTAssertFalse(VoiceTranscriptWatch.isReplaced([.write]))
        XCTAssertFalse(VoiceTranscriptWatch.isReplaced([.write, .extend]))
        XCTAssertTrue(VoiceTranscriptWatch.isReplaced([.rename]))
        XCTAssertTrue(VoiceTranscriptWatch.isReplaced([.extend, .delete]))
        XCTAssertTrue(VoiceTranscriptWatch.isReplaced([.revoke]))
    }

    /// A real file: an append is heard, a rename ends the watch.
    @MainActor
    func testATranscriptWatchHearsAWriteAndARename() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("t.jsonl")
        try Data("{}\n".utf8).write(to: file)
        let wrote = expectation(description: "wrote")
        wrote.assertForOverFulfill = false
        let replaced = expectation(description: "replaced")
        let watch = try XCTUnwrap(VoiceTranscriptWatch(url: file, wrote: { wrote.fulfill() }, replaced: { replaced.fulfill() }))
        let handle = try FileHandle(forWritingTo: file)
        handle.seekToEndOfFile()
        handle.write(Data("{\"type\":\"system\"}\n".utf8))
        try handle.close()
        wait(for: [wrote], timeout: 5)
        try FileManager.default.moveItem(at: file, to: dir.appendingPathComponent("u.jsonl"))
        wait(for: [replaced], timeout: 5)
        watch.cancel()
    }

    /// A callback rings for an answer no report announced: a turn that
    /// ended, or an answer held open, after it was armed, and not one that
    /// was already there.
    func testACallbackFindsAnAnswerNoReportAnnounced() {
        let armed = Date(timeIntervalSince1970: 1_000_000)
        func answered(ended: TimeInterval? = nil, held: Bool = false, heldSince: TimeInterval? = nil) -> Bool {
            VoiceText.callbackAnswered(armedSince: armed, turnEndedAt: ended.map { armed.addingTimeInterval($0) },
                                       held: held, heldSince: heldSince.map { armed.addingTimeInterval($0) })
        }
        // Nothing yet: the turn still runs.
        XCTAssertFalse(answered())
        // The owner's case: armed, and the turn ended 40 s later as `working`.
        XCTAssertTrue(answered(ended: 40))
        // Ended a moment before the goodbye: the state was a moment old.
        XCTAssertTrue(answered(ended: -4))
        // An answer that was there already is not what was asked for.
        XCTAssertFalse(answered(ended: -60))
        // Held open by work still going: when it landed after the arming.
        XCTAssertTrue(answered(held: true, heldSince: 12))
        XCTAssertFalse(answered(held: true, heldSince: -90))
        // Held, since when not known (heard in a replay): not taken as new.
        XCTAssertFalse(answered(held: true))
        // Not held: a stale time means nothing.
        XCTAssertFalse(answered(held: false, heldSince: 12))
    }

    func testTheRingIsSoftAndEndsInQuiet() {
        let rate = 8_000.0
        let samples = VoiceText.ringSamples(rate: rate)
        XCTAssertEqual(samples.count, Int(VoiceText.ringCycle * rate))
        let peak = samples.map(abs).max() ?? 0
        XCTAssertEqual(peak, VoiceText.ringPeak, accuracy: 0.001)
        // The last second of each cycle is the pause between rings.
        let tail = samples.suffix(Int(rate)).map(abs).max() ?? 1
        XCTAssertLessThan(tail, 0.01)
        // Thirty seconds of ringing is a whole number of cycles.
        XCTAssertEqual(VoiceText.ringsFor.truncatingRemainder(dividingBy: VoiceText.ringCycle), 0)
    }

    /// The call's two tones (2026-12-13): about half a second (0.29 s and
    /// -18 dBFS went unheard on Bluetooth headphones), under the ring,
    /// never clipped, from silence to silence, the first rising and the
    /// second falling.
    func testTheCallTonesAreHalfASecondUnderTheRingAndEndInSilence() {
        for rate in [16_000.0, 44_100.0, 48_000.0] {
            for tone in [VoiceText.CallTone.ready, .hangUp] {
                let samples = VoiceText.callToneSamples(tone, rate: rate)
                XCTAssertEqual(Double(samples.count) / rate, VoiceText.callToneLength, accuracy: 1 / rate)
                XCTAssertEqual(VoiceText.callToneLength, 0.52, accuracy: 0.001)
                let peak = samples.map(abs).max() ?? 0
                XCTAssertEqual(peak, VoiceText.callTonePeak, accuracy: 0.0001)
                // Quieter than the voice and the ring: about -14 dBFS.
                XCTAssertEqual(20 * log10(peak), -14, accuracy: 0.1)
                XCTAssertLessThan(VoiceText.callTonePeak, VoiceText.ringPeak)
                XCTAssertFalse(samples.contains { !$0.isFinite || abs($0) >= 1 })
                // From silence and back to it: no click at either end.
                XCTAssertEqual(samples.first ?? 1, 0, accuracy: 0.0001)
                XCTAssertLessThan(abs(samples.last ?? 1), 0.001)
                XCTAssertLessThan(samples.prefix(Int(0.002 * rate)).map(abs).max() ?? 1, VoiceText.callTonePeak / 3)
                // No step between samples bigger than the notes themselves make.
                let steps = zip(samples, samples.dropFirst()).map { abs($1 - $0) }
                XCTAssertLessThan(steps.max() ?? 1, Float(2 * .pi * 1046.5 * 1.4 / rate) * VoiceText.callTonePeak * 1.5)
            }
        }
        // Rising, then falling: the first note's pitch, by its zero crossings.
        func firstNoteHz(_ tone: VoiceText.CallTone) -> Double {
            let rate = 48_000.0
            let note = VoiceText.callToneSamples(tone, rate: rate).prefix(Int(0.1 * rate))
            let crossings = zip(note, note.dropFirst()).filter { $0 <= 0 && $1 > 0 }.count
            return Double(crossings) / 0.1
        }
        XCTAssertEqual(firstNoteHz(.ready), 784, accuracy: 30)
        // A little sustain: the first note, just before the second comes,
        // still at a good part of its strike.
        let ready = VoiceText.callToneSamples(.ready, rate: 48_000)
        let strike = ready.prefix(Int(0.03 * 48_000)).map(abs).max() ?? 0
        let held = ready[Int(0.15 * 48_000)..<Int(0.17 * 48_000)].map(abs).max() ?? 0
        XCTAssertGreaterThan(held, strike * 0.4)
        XCTAssertEqual(firstNoteHz(.hangUp), 1046.5, accuracy: 30)
        // As a wave for the hang-up's player, 16-bit and unclipped.
        let wave = VoiceText.wav(VoiceText.callToneSamples(.hangUp, rate: 44_100))
        XCTAssertEqual(wave.count, 44 + 2 * VoiceText.callToneSamples(.hangUp, rate: 44_100).count)
    }

    /// The ready tone plays only once the call can hear the user, later on
    /// Bluetooth, once (2026-12-13).
    func testTheReadyTonePlaysOnlyWhenTheCallCanHear() {
        func step(opensSpeaking: Bool = false, listening: Bool = true, switching: Bool = false, heard: Bool = true,
                  bluetooth: Bool = false, rendered: TimeInterval = 0.2, since: TimeInterval? = 0.2) -> VoiceText.ReadyToneStep {
            VoiceText.readyTone(opensSpeaking: opensSpeaking, listening: listening, switching: switching, microphoneHeard: heard,
                                bluetooth: bluetooth, outputRendered: rendered, sinceStart: since)
        }
        // Built-in or wired: as soon as the microphone is heard.
        XCTAssertEqual(step(), .play)
        XCTAssertEqual(step(heard: false), .wait)
        XCTAssertEqual(step(since: nil), .wait)
        // Bluetooth: once half a second has gone out.
        XCTAssertEqual(step(bluetooth: true, rendered: 0.3), .wait)
        XCTAssertEqual(step(bluetooth: true, rendered: 0.5, since: 0.6), .play)
        // Never during a switch (a failed start's retry is one); after it,
        // timed from its engine.
        XCTAssertEqual(step(switching: true), .wait)
        XCTAssertEqual(step(switching: true, since: 5), .wait)
        // A limit from the engine's latest start.
        XCTAssertEqual(step(heard: false, since: 2), .skip(.tooLate))
        XCTAssertEqual(step(bluetooth: true, rendered: 0.1, since: 2.1), .skip(.tooLate))
        // A call that opens speaking, or no longer listens: never.
        XCTAssertEqual(step(opensSpeaking: true), .skip(.opensSpeaking))
        XCTAssertEqual(step(listening: false), .skip(.notListening))
    }

    func testTheRingIsAPlayableWave() {
        let data = VoiceText.wav([0, 0.5, -0.5, 1], rate: 8_000)
        XCTAssertEqual(data.count, 44 + 8)
        XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF")
        XCTAssertEqual(String(decoding: data[8..<12], as: UTF8.self), "WAVE")
        XCTAssertEqual(data[44 + 6], 0xFF)
        XCTAssertEqual(data[44 + 7], 0x7F)
    }

    // MARK: Claude Code's whole conversation

    func testTheSessionReadsAsTheConversationWithoutTools() {
        let data = transcript([
            ["type": "user", "timestamp": "2026-12-11T10:00:00Z", "message": ["content": "Fix the login test"]],
            ["type": "assistant", "message": ["content": [["type": "text", "text": "Looking at it."],
                                                          ["type": "tool_use", "name": "Bash", "input": [:]]]]],
            ["type": "user", "message": ["content": [["type": "tool_result", "content": "ok"]]]],
            ["type": "assistant", "message": ["content": [["type": "text", "text": "Fixed: a stale token."]]]],
            ["type": "user", "message": ["content": "<local-command-stdout>hi</local-command-stdout>"]],
            ["type": "assistant", "isSidechain": true, "message": ["content": [["type": "text", "text": "subagent"]]]],
            ["type": "user", "message": ["content": "Thanks"]],
        ])
        let messages = VoiceText.sessionMessages(data)
        XCTAssertEqual(messages.map(\.text), ["Fix the login test", "Looking at it.\n\nFixed: a stale token.", "Thanks"])
        XCTAssertEqual(messages.map(\.fromUser), [true, false, true])
        XCTAssertNotNil(messages[0].at)
    }

    func testReadingTheSessionFindsOrTakesTheLatest() {
        let messages = (1...10).map { VoiceText.SessionMessage(at: nil, fromUser: $0 % 2 == 1, text: "message \($0)") }
            + [VoiceText.SessionMessage(at: nil, fromUser: false, text: "The migration failed on the users table")]
        let latest = VoiceText.readSession(messages, query: "", last: 2, now: Date())
        XCTAssertTrue(latest.contains("message 10"))
        XCTAssertTrue(latest.contains("migration"))
        XCTAssertFalse(latest.contains("message 9"))
        let found = VoiceText.readSession(messages, query: "what did it say about the migrations", last: 5, now: Date())
        XCTAssertTrue(found.hasPrefix("1 of 11"))
        XCTAssertTrue(found.contains("[11] Claude Code"))
        XCTAssertTrue(VoiceText.readSession(messages, query: "kubernetes", last: 5, now: Date()).hasPrefix("Nothing"))
    }

    func testAVeryLongSessionKeepsTheNewest() {
        let messages = (1...40).map { VoiceText.SessionMessage(at: nil, fromUser: false, text: "m\($0) " + String(repeating: "x", count: 1400)) }
        let read = VoiceText.readSession(messages, query: "", last: 40, now: Date())
        XCTAssertLessThanOrEqual(read.count, VoiceText.updateLimit + 200)
        XCTAssertTrue(read.contains("m40 "))
        XCTAssertFalse(read.contains("m1 "))
        XCTAssertTrue(read.contains("left out for length"))
    }

    // MARK: - The card's words

    /// The same word whatever its case or the punctuation round it.
    func testTheSameWordOnTheCard() {
        XCTAssertTrue(VoiceText.sameWord("Tests.", "tests"))
        XCTAssertTrue(VoiceText.sameWord("\"run\"", "Run,"))
        XCTAssertFalse(VoiceText.sameWord("test", "tests"))
        XCTAssertFalse(VoiceText.sameWord("it's", "its"))
    }

    private func merge(_ old: String, _ new: String) -> VoiceText.WordsMerge {
        VoiceText.mergeWords(old.split(separator: " ").map(String.init), new.split(separator: " ").map(String.init))
    }

    /// A guess that grows keeps every word shown, and only the words past
    /// its end come in as new.
    func testAGrowingGuessOnlyAddsWords() {
        XCTAssertEqual(merge("can you run", "Can you run the tests"), .init(kept: 3, keptAtEnd: 0, revised: [false, false]))
        XCTAssertEqual(merge("", "yes"), .init(kept: 0, keptAtEnd: 0, revised: [false]))
        XCTAssertEqual(merge("run the tests", "Run the tests."), .init(kept: 3, keptAtEnd: 0, revised: []))
    }

    /// A word put in early keeps the words after it: only it is a revision,
    /// swapped in place, not the whole sentence come in again.
    func testAWordPutInEarlyKeepsTheRest() {
        XCTAssertEqual(merge("run tests now", "run the tests now"), .init(kept: 1, keptAtEnd: 2, revised: [true]))
        XCTAssertEqual(merge("can you run the build", "can you run the tests"), .init(kept: 4, keptAtEnd: 0, revised: [true]))
        // Changed in its place and grown past the end: the first a
        // revision, the rest new.
        XCTAssertEqual(merge("run the test", "run the tests and the build"),
                       .init(kept: 2, keptAtEnd: 0, revised: [true, false, false, false]))
        // Words taken out: nothing comes in.
        XCTAssertEqual(merge("run all of the tests", "run the tests"), .init(kept: 1, keptAtEnd: 2, revised: []))
    }

    /// Words come in a word gap apart, after the word before them, and
    /// never more than `wordsMostBehind` behind what was heard.
    func testWordsArePacedAndNeverFarBehind() {
        let now = Date(timeIntervalSinceReferenceDate: 1000)
        func offsets(_ times: [Date]) -> [Double] { times.map { ($0.timeIntervalSince(now) * 1000).rounded() / 1000 } }
        XCTAssertEqual(VoiceText.pacedWords(0, after: nil, now: now), [])
        XCTAssertEqual(offsets(VoiceText.pacedWords(3, after: nil, now: now)), [0, 0.12, 0.24])
        // After a word still to come, a gap after it.
        XCTAssertEqual(offsets(VoiceText.pacedWords(2, after: now.addingTimeInterval(0.1), now: now)), [0.22, 0.34])
        // A batch of six: 0.12 apart would end at 0.6, the most behind.
        XCTAssertEqual(offsets(VoiceText.pacedWords(6, after: nil, now: now)), [0, 0.12, 0.24, 0.36, 0.48, 0.6])
        // Eleven: closer together, all within 0.6 s.
        let eleven = offsets(VoiceText.pacedWords(11, after: nil, now: now))
        XCTAssertEqual(eleven.last ?? 0, 0.6, accuracy: 0.001)
        XCTAssertEqual(eleven[1], 0.06, accuracy: 0.001)
        // Far behind already: they come in at the quickest, from the limit.
        XCTAssertEqual(offsets(VoiceText.pacedWords(3, after: now.addingTimeInterval(2), now: now)), [0.6, 0.64, 0.68])
        // A new turn waits for the last to slide away (`earliest`).
        XCTAssertEqual(offsets(VoiceText.pacedWords(2, after: nil, now: now, from: now.addingTimeInterval(0.12))), [0.12, 0.24])
    }

    // MARK: - Languages

    /// The nearest language a recogniser hears: the same one, the same
    /// language in the Mac's region, in the United States, or the first.
    func testNearestLocaleFindsTheSameLanguage() {
        let speech = ["en_AU", "en_CA", "en_GB", "en_US", "de_DE", "fr_FR"]
        let dictation = ["en_CA", "en_US", "nl_BE", "nl_NL"]
        XCTAssertEqual(VoiceText.nearestLocale("en-CA", in: speech, region: "CA"), "en_CA")
        XCTAssertEqual(VoiceText.nearestLocale("nl", in: dictation, region: "CA"), "nl_NL")
        XCTAssertEqual(VoiceText.nearestLocale("nl_BE", in: dictation, region: nil), "nl_BE")
        XCTAssertEqual(VoiceText.nearestLocale("en_NZ", in: dictation, region: "CA"), "en_CA")
        XCTAssertEqual(VoiceText.nearestLocale("en_NZ", in: dictation, region: nil), "en_US")
        XCTAssertNil(VoiceText.nearestLocale("nl_NL", in: speech, region: "CA"))
    }

    /// A Settings default the new recogniser can't hear falls to the
    /// nearest it can, then the Mac's own language, then English: never
    /// to nothing.
    func testFallbackLocaleNeverFails() {
        let speech = ["en_AU", "en_CA", "en_US", "de_DE"]
        XCTAssertEqual(VoiceText.fallbackLocale("nl_NL", in: speech, mac: "en_CA"), "en_CA")
        XCTAssertEqual(VoiceText.fallbackLocale("nl_NL", in: speech, mac: "nl_NL"), "en_US")
        XCTAssertEqual(VoiceText.fallbackLocale("de_AT", in: speech, mac: "en_CA"), "de_DE")
        XCTAssertEqual(VoiceText.fallbackLocale("nl_NL", in: ["fr_FR"], mac: "nl_NL"), "fr_FR")
        XCTAssertNil(VoiceText.fallbackLocale("nl_NL", in: [], mac: "nl_NL"))
    }

    /// A session in a language only the other recogniser hears is heard by
    /// it; one both hear goes to the one chosen in Settings.
    func testTheRecogniserFollowsTheLanguage() {
        let lists = [["en_CA", "en_US", "de_DE"], ["en_CA", "en_US", "nl_NL"]]
        XCTAssertEqual(VoiceText.recogniser(for: "nl_NL", preferred: 0, supported: lists), 1)
        XCTAssertEqual(VoiceText.recogniser(for: "nl-NL", preferred: 0, supported: lists), 1)
        XCTAssertEqual(VoiceText.recogniser(for: "en_CA", preferred: 0, supported: lists), 0)
        XCTAssertEqual(VoiceText.recogniser(for: "en_CA", preferred: 1, supported: lists), 1)
        XCTAssertEqual(VoiceText.recogniser(for: "de_AT", preferred: 1, supported: lists), 0)
        // Heard by neither: the chosen one, which hears its nearest.
        XCTAssertEqual(VoiceText.recogniser(for: "sw_KE", preferred: 1, supported: lists), 1)
    }

    /// The card's menu: each installed language once, and the one in use.
    func testMenuLanguagesAreEachOnce() {
        let languages = VoiceText.menuLanguages(installed: [["en_CA", "en_US"], ["en_CA", "nl_NL"]], current: "nl-NL",
                                                name: { $0 })
        XCTAssertEqual(languages, ["en_CA", "en_US", "nl_NL"])
        XCTAssertEqual(VoiceText.menuLanguages(installed: [["en_CA"]], current: "fr_FR", name: { $0 }), ["en_CA", "fr_FR"])
    }

    /// A session's language is kept by its id; sessions that are gone lose
    /// theirs when one is set, and nothing is pruned when nothing is known.
    func testSessionLanguagesArePruned() {
        let stored = ["a": "nl_NL", "b": "en_CA", "gone": "nl_NL"]
        XCTAssertEqual(VoiceText.sessionLanguages(stored, setting: "c", to: "nl_NL", known: ["a", "b", "c"]),
                       ["a": "nl_NL", "b": "en_CA", "c": "nl_NL"])
        XCTAssertEqual(VoiceText.sessionLanguages(stored, setting: "a", to: nil, known: nil),
                       ["b": "en_CA", "gone": "nl_NL"])
        XCTAssertEqual(VoiceText.sessionLanguages(stored, setting: "a", to: "en_US", known: []),
                       ["a": "en_US", "b": "en_CA", "gone": "nl_NL"])
    }

    /// What Wortel says itself has a Dutch form, with no dash in either.
    /// A call the mind kept from starting says why aloud as well as on the
    /// card (2026-12-15); a permission is only shown, and a ringing call
    /// is a missed call.
    func testWhichStartFailuresAreSaid() {
        XCTAssertTrue(VoiceText.saysStartFailure(.mind, ringing: false, voiceOver: false))
        XCTAssertFalse(VoiceText.saysStartFailure(.mind, ringing: true, voiceOver: false))
        XCTAssertFalse(VoiceText.saysStartFailure(.permission, ringing: false, voiceOver: false))
        XCTAssertFalse(VoiceText.saysStartFailure(.other, ringing: false, voiceOver: false))
        // VoiceOver reads the card's announcement: one voice, not two.
        XCTAssertFalse(VoiceText.saysStartFailure(.mind, ringing: false, voiceOver: true))
        XCTAssertEqual(VoiceText.startFailureSpeechLimit, 10)
    }

    func testOwnLinesInDutch() {
        XCTAssertTrue(VoiceText.ownLine(.stopped, language: "nl").hasPrefix("De agent achter het gesprek"))
        for line in [VoiceText.OwnLine.stopped] {
            for language in ["en_US", "nl_NL"] {
                let text = VoiceText.ownLine(line, language: language)
                XCTAssertFalse(text.contains("\u{2014}") || text.contains("\u{2013}") || text.contains(" - "), text)
            }
        }
        XCTAssertFalse(VoiceText.languageNote("Dutch", changed: true).contains("\u{2014}"))
    }

    /// Dutch as dictation wrote it on generated speech (2026-12-12): the
    /// wake phrases, "hou op", and a closing phrase that ends on "het".
    func testDutchWordsAsDictationWritesThem() {
        XCTAssertEqual(VoiceText.afterWake("Claude wordt wakker"), "")
        XCTAssertEqual(VoiceText.afterWake("ben je daar"), "")
        XCTAssertEqual(VoiceText.afterWake("ik ben terug"), "")
        XCTAssertNotNil(VoiceText.afterWake("hallo Claude ben je er nog?"))
        XCTAssertTrue(VoiceText.asksToStop(VoiceText.words("Hou op")))
        XCTAssertFalse(VoiceText.asksToStop(VoiceText.words("ik hou van koffie")))
        XCTAssertEqual(VoiceText.pauseToEndTurn(after: "wat staat er in de laatste Commit dat is het"), VoiceText.turnPause)
        XCTAssertEqual(VoiceText.pauseToEndTurn(after: "Ik wil dat je naar de"), VoiceText.longTurnPause)
        XCTAssertEqual(VoiceText.pauseToEndTurn(after: "ik denk dat het"), VoiceText.longTurnPause)
    }

    // MARK: Nemotron

    /// Its words lie from the first token with a letter to the last, moved
    /// earlier by how late it places them, and never before its stretch.
    func testNemotronSpan() {
        typealias T = VoiceText.NemotronToken
        let tokens = [T(text: " Run", start: 1.20, end: 1.28), T(text: " the", start: 1.52, end: 1.60),
                      T(text: " tests", start: 1.84, end: 1.92), T(text: ".", start: 2.00, end: 2.08)]
        let span = VoiceText.nemotronSpan(of: tokens, floor: 0)
        XCTAssertEqual(span?.start ?? 0, 1.20 - VoiceText.nemotronStartsLate, accuracy: 1e-9)
        XCTAssertEqual(span?.end ?? 0, 1.92 - VoiceText.nemotronEndsLate, accuracy: 1e-9)
        // A word just after a reset is not placed before it.
        XCTAssertEqual(VoiceText.nemotronSpan(of: [T(text: " Yes", start: 0.10, end: 0.18)], floor: 0)?.start, 0)
        // Punctuation alone is no words.
        XCTAssertNil(VoiceText.nemotronSpan(of: [T(text: ".", start: 1, end: 1.08)], floor: 0))
        XCTAssertNil(VoiceText.nemotronSpan(of: [], floor: 0))
    }

    /// A final of its own only once it has gone well past its last word:
    /// never within a pause a turn can end on, and never with no words.
    func testNemotronMakesAFinalOfItsOwnOnlyAfterALongQuiet() {
        XCTAssertFalse(VoiceText.makesOwnFinal(lastWordEnd: nil, decodedThrough: 60))
        XCTAssertFalse(VoiceText.makesOwnFinal(lastWordEnd: 10, decodedThrough: 10 + VoiceText.longTurnPause + 0.25))
        XCTAssertTrue(VoiceText.makesOwnFinal(lastWordEnd: 10, decodedThrough: 10 + VoiceText.ownFinalGap))
        XCTAssertGreaterThan(VoiceText.ownFinalGap, VoiceText.longTurnPause + VoiceText.Gate.closeAfter)
    }

    /// Its 25 languages are listed as Apple's recognisers list theirs, so
    /// the card's menu shows each once, and a session's own region is kept.
    func testNemotronLanguages() {
        XCTAssertEqual(VoiceText.nemotronLanguages.count, 25)
        XCTAssertEqual(Set(VoiceText.nemotronLanguages.map(VoiceText.languageCode)).count, 25)
        XCTAssertEqual(VoiceText.nearestLocale("nl", in: VoiceText.nemotronLanguages, region: nil), "nl_NL")
        XCTAssertEqual(VoiceText.nearestLocale("en_GB", in: VoiceText.nemotronLanguages, region: nil), "en_US")
        XCTAssertNil(VoiceText.nearestLocale("ja_JP", in: VoiceText.nemotronLanguages, region: nil))
        let menu = VoiceText.menuLanguages(installed: [["en_US", "nl_NL"], VoiceText.nemotronLanguages], current: "nl_NL") { $0 }
        XCTAssertEqual(menu.filter { VoiceText.languageCode($0) == "nl" }, ["nl_NL"])
        // Speech recognition first, then dictation, then Nemotron, when the
        // one chosen doesn't hear the language.
        let lists = [["en_US"], ["en_US", "nl_NL"], VoiceText.nemotronLanguages]
        XCTAssertEqual(VoiceText.recogniser(for: "nl_NL", preferred: 0, supported: lists), 1)
        XCTAssertEqual(VoiceText.recogniser(for: "nl_NL", preferred: 2, supported: lists), 2)
        XCTAssertEqual(VoiceText.recogniser(for: "mt_MT", preferred: 0, supported: lists), 2)
        XCTAssertEqual(VoiceText.recogniser(for: "nl_NL", preferred: 2, supported: [["en_US"], ["en_US", "nl_NL"], []]), 1)
    }

    /// Hearing that ends on its own is started again with the same
    /// recogniser once, then with the other that hears the language once,
    /// then not at all.
    func testRecogniserAfterAnEnd() {
        XCTAssertEqual(VoiceText.recogniserAfterEnd(ended: "speech", tried: [], fallback: "dictation"), "speech")
        XCTAssertEqual(VoiceText.recogniserAfterEnd(ended: "speech", tried: ["speech"], fallback: "dictation"), "dictation")
        XCTAssertNil(VoiceText.recogniserAfterEnd(ended: "speech", tried: ["speech", "dictation"], fallback: "dictation"))
        // No other recogniser hears the language: once, then none.
        XCTAssertNil(VoiceText.recogniserAfterEnd(ended: "nemotron", tried: ["nemotron"], fallback: nil))
        XCTAssertNil(VoiceText.recogniserAfterEnd(ended: "speech", tried: ["speech"], fallback: "speech"))
        // The fallback itself ended: its own try first, then none left.
        XCTAssertEqual(VoiceText.recogniserAfterEnd(ended: "dictation", tried: ["speech"], fallback: "speech"), "dictation")
        XCTAssertNil(VoiceText.recogniserAfterEnd(ended: "dictation", tried: ["speech", "dictation"], fallback: "speech"))
        // Nemotron fell behind: not again, straight to the fallback, and
        // none when there is no other.
        XCTAssertEqual(VoiceText.recogniserAfterEnd(ended: "nemotron", tried: [], fallback: "speech", again: false), "speech")
        XCTAssertNil(VoiceText.recogniserAfterEnd(ended: "nemotron", tried: ["speech"], fallback: "speech", again: false))
        XCTAssertNil(VoiceText.recogniserAfterEnd(ended: "nemotron", tried: [], fallback: nil, again: false))
    }

    /// A model that takes more than half the time of its sound is too slow
    /// to use; one at a fifth (the Neural Engine) is not.
    func testAModelTooSlowToUse() {
        XCTAssertFalse(VoiceText.runsTooSlowly(took: 0.2, audio: 1))
        XCTAssertFalse(VoiceText.runsTooSlowly(took: 0.5, audio: 1))
        XCTAssertTrue(VoiceText.runsTooSlowly(took: 0.51, audio: 1))
        XCTAssertTrue(VoiceText.runsTooSlowly(took: 2, audio: 2))
        XCTAssertFalse(VoiceText.runsTooSlowly(took: 1, audio: 0))
    }

    /// Parakeet's tokens made into words: a leading space or "\u{2581}"
    /// begins one, the rest join it, a word ends with its last letter (a
    /// full stop's end runs to the end of the audio), its confidence is its
    /// least sure token's, and a lone mark is no word.
    func testParakeetWordsFromItsTokens() {
        func token(_ text: String, _ start: Double, _ end: Double, _ confidence: Double = 0.9) -> VoiceText.ParakeetToken {
            VoiceText.ParakeetToken(text: text, start: start, end: end, confidence: confidence)
        }
        let words = VoiceText.parakeetWords([
            token("\u{2581}Run", 0.32, 0.48), token("\u{2581}the", 0.56, 0.64), token("\u{2581}test", 0.72, 0.88, 0.6),
            token("s", 0.88, 0.96, 0.8), token(".", 0.96, 4.8), token("\u{2581}?", 4.8, 4.8),
        ])
        XCTAssertEqual(words.map(\.text), ["Run", "the", "tests."])
        XCTAssertEqual(words.last?.start, 0.72)
        XCTAssertEqual(words.last?.end, 0.96)
        XCTAssertEqual(words.last?.confidence, 0.6)
        // The first token begins a word even with no space.
        XCTAssertEqual(VoiceText.parakeetWords([token("Yeah", 0.1, 0.3), token(".", 0.3, 2.0)]).map(\.text), ["Yeah."])
        XCTAssertEqual(VoiceText.parakeetWords([token("Yeah", 0.1, 0.3), token(".", 0.3, 2.0)]).first?.end, 0.3)
        XCTAssertTrue(VoiceText.parakeetWords([]).isEmpty)
        XCTAssertTrue(VoiceText.parakeetWords([token(".", 0, 1)]).isEmpty)
        // A mark less sure than its word doesn't make the word unsure: a
        // "Stop." whose full stop the model doubts still counts.
        let stop = VoiceText.parakeetWords([token("\u{2581}Stop", 0.2, 0.5, 0.92), token(".", 0.5, 2.0, 0.31)])
        XCTAssertEqual(stop.map(\.text), ["Stop."])
        XCTAssertEqual(stop.first?.confidence, 0.92)
        XCTAssertEqual(VoiceText.parakeetHeard(stop).count, 1)
        XCTAssertEqual(VoiceText.parakeetWords([token("\u{2581}\u{BF}", 0.1, 0.2, 0.2), token("Qu\u{E9}", 0.2, 0.4, 0.7)]).first?.confidence, 0.7)
    }

    /// Parakeet is told the script of the call's language: plain Latin for
    /// every Latin-script language, French, Czech and Slovak too (their own
    /// would take out words), and Cyrillic or Greek for theirs.
    func testParakeetIsToldTheScriptOnly() {
        XCTAssertEqual(VoiceText.parakeetScript("en_US"), "en")
        XCTAssertEqual(VoiceText.parakeetScript("nl_NL"), "en")
        XCTAssertEqual(VoiceText.parakeetScript("fr_FR"), "en")
        XCTAssertEqual(VoiceText.parakeetScript("cs_CZ"), "en")
        XCTAssertEqual(VoiceText.parakeetScript("ru_RU"), "ru")
        XCTAssertEqual(VoiceText.parakeetScript("uk"), "uk")
        XCTAssertEqual(VoiceText.parakeetScript("bg_BG"), "bg")
        XCTAssertEqual(VoiceText.parakeetScript("el_GR"), "el")
        XCTAssertEqual(VoiceText.parakeetLanguages, VoiceText.nemotronLanguages)
    }

    /// A mute from the card with the user's words in hand answers them;
    /// with none, the voice speaking or not, it is as it always was. A
    /// pause drops them, words or not. Back from either keeps nothing.
    func testAMuteWithWordsInHandAnswersThem() {
        XCTAssertEqual(VoiceText.muteTurn(.mute, wordsInHand: 42), .answered)
        XCTAssertEqual(VoiceText.muteTurn(.mute, wordsInHand: 1), .answered)
        XCTAssertEqual(VoiceText.muteTurn(.mute, wordsInHand: 0), .dropped)
        XCTAssertEqual(VoiceText.muteTurn(.pause, wordsInHand: 12), .dropped)
        XCTAssertEqual(VoiceText.muteTurn(.pause, wordsInHand: 0), .dropped)
        XCTAssertEqual(VoiceText.muteTurn(.unmute, wordsInHand: 5), .dropped)
        XCTAssertEqual(VoiceText.muteTurn(.resume, wordsInHand: 5), .dropped)
        // The mic is the only way to it.
        XCTAssertEqual(VoiceText.quietStep(.mic, muted: false, paused: false), .mute)
        XCTAssertEqual(VoiceText.quietStep(.mic, muted: true, paused: false), .unmute)
        // The mind's note: one sentence, no dash, saying not to ask.
        let note = VoiceText.mutedTurnNote
        XCTAssertFalse(note.contains("\u{2014}") || note.contains("\u{2013}") || note.contains(" - "))
        XCTAssertTrue(note.hasPrefix("(") && note.hasSuffix(".)"))
        XCTAssertEqual(note.filter { $0 == "." }.count, 1)
        XCTAssertTrue(note.contains("don't ask"))
    }

    /// Muted with words in hand at 10.0 s of the fed audio: nothing whose
    /// sound began at the press or after, or runs on past it, is the
    /// call's, whatever arrives when.
    func testNothingSaidAfterTheMuteIsTheCalls() {
        // The turn's own words, guess or final, and its late final.
        XCTAssertFalse(VoiceText.pastMute(cut: 10, start: 4, end: 9.6))
        XCTAssertFalse(VoiceText.pastMute(cut: 10, start: 4, end: 10))
        // The final the wait asks for, placed a hair past the press.
        XCTAssertFalse(VoiceText.pastMute(cut: 10, start: 4, end: 10.04))
        // Room talk after the press, in a stretch of its own: a guess
        // during the wait, a final after it, late, during the reply.
        XCTAssertTrue(VoiceText.pastMute(cut: 10, start: 10.2, end: 11))
        XCTAssertTrue(VoiceText.pastMute(cut: 10, start: 10, end: 10.3))
        XCTAssertTrue(VoiceText.pastMute(cut: 10, start: 30, end: 32))
        // A guess of the turn's stretch read during the wait: it runs on
        // into what was said after the press.
        XCTAssertTrue(VoiceText.pastMute(cut: 10, start: 4, end: 10.6))
        // Begun just before the press, by recognition's placing: past it.
        XCTAssertTrue(VoiceText.pastMute(cut: 10, start: 9.97, end: 10.5))
    }

    /// The turn kept at a mute is answered only when it is one: words, not
    /// fillers alone, and over a reply not a backchannel.
    func testAKeptTurnIsAnsweredOnlyWhenItIsOne() {
        XCTAssertTrue(VoiceText.keptTurnAnswered("Can you check the build first", overReply: false))
        XCTAssertTrue(VoiceText.keptTurnAnswered("Can you check the build first", overReply: true))
        XCTAssertFalse(VoiceText.keptTurnAnswered("", overReply: false))
        XCTAssertFalse(VoiceText.keptTurnAnswered(".", overReply: false))
        XCTAssertFalse(VoiceText.keptTurnAnswered("Um, so", overReply: false))
        XCTAssertFalse(VoiceText.keptTurnAnswered("Yeah.", overReply: true))
        XCTAssertTrue(VoiceText.keptTurnAnswered("Yeah.", overReply: false))
    }

    /// Mute with words in hand, unmute during the wait, mute again: the
    /// second kept turn's end hears nothing again, as the call is muted.
    func testTheKeptTurnsEndHearsAgainOnlyWhenStillUnmuted() {
        XCTAssertTrue(VoiceText.keptTurnEndHearsAgain(unmutedWhileEnding: true, mutingNow: false))
        XCTAssertFalse(VoiceText.keptTurnEndHearsAgain(unmutedWhileEnding: true, mutingNow: true))
        XCTAssertFalse(VoiceText.keptTurnEndHearsAgain(unmutedWhileEnding: false, mutingNow: false))
        XCTAssertFalse(VoiceText.keptTurnEndHearsAgain(unmutedWhileEnding: false, mutingNow: true))
    }

    /// A result with no real time is never let through a cutoff.
    func testAResultWithNoRealTimeIsCutOff() {
        XCTAssertTrue(VoiceText.pastMute(cut: 10, start: .nan, end: 9))
        XCTAssertTrue(VoiceText.pastMute(cut: 10, start: 4, end: .nan))
        XCTAssertTrue(VoiceText.pastMute(cut: 10, start: 4, end: .infinity))
        XCTAssertTrue(VoiceText.heardBefore(cutoff: 10, start: .nan))
        XCTAssertFalse(VoiceText.heardBefore(cutoff: 10, start: 12))
    }

    /// A pause during a call-back's goodbye hangs up at once, the
    /// call-back kept; a mute lets the goodbye play out (the core hangs up
    /// at its end). With no call-back owed, a press does what it always did.
    func testAPauseDuringTheCallBacksGoodbyeHangsUp() {
        XCTAssertTrue(VoiceText.pressHangsUpForCallBack(.pause, callBackOwed: true))
        XCTAssertFalse(VoiceText.pressHangsUpForCallBack(.mute, callBackOwed: true))
        XCTAssertFalse(VoiceText.pressHangsUpForCallBack(.unmute, callBackOwed: true))
        XCTAssertFalse(VoiceText.pressHangsUpForCallBack(.resume, callBackOwed: true))
        XCTAssertFalse(VoiceText.pressHangsUpForCallBack(.mute, callBackOwed: false))
        XCTAssertFalse(VoiceText.pressHangsUpForCallBack(.pause, callBackOwed: false))
    }

    /// The turn kept at a mute is handed on by its own deadline, past the
    /// longest wait for recognition, so the call always hears back.
    func testTheKeptTurnHasADeadlinePastRecognitionsWait() {
        XCTAssertGreaterThan(VoiceText.mutedTurnDeadline, VoiceText.recognitionLag)
        XCTAssertLessThanOrEqual(VoiceText.mutedTurnDeadline, 2)
    }

    /// A read of a word or two Parakeet isn't sure of is taken for sound
    /// (the voice's echo, a quiet room); a sure one, or a longer read,
    /// stands.
    func testParakeetTakesAnUnsureWordOrTwoForSound() {
        func word(_ text: String, _ confidence: Double) -> VoiceText.ParakeetWord {
            VoiceText.ParakeetWord(text: text, start: 0, end: 0.3, confidence: confidence)
        }
        XCTAssertEqual(VoiceText.parakeetHeard([word("Yeah.", 0.25)]), [])
        XCTAssertEqual(VoiceText.parakeetHeard([word("Okay,", 0.3), word("so", 0.39)]), [])
        XCTAssertEqual(VoiceText.parakeetHeard([word("Yes.", 0.68)]), [word("Yes.", 0.68)])
        XCTAssertEqual(VoiceText.parakeetHeard([word("Okay,", 0.2), word("stop.", 0.8)]).count, 2)
        let three = [word("I", 0.2), word("think", 0.3), word("so", 0.3)]
        XCTAssertEqual(VoiceText.parakeetHeard(three), three)
        XCTAssertEqual(VoiceText.parakeetHeard([]), [])
    }

    /// A stretch Parakeet found no words in keeps its last second; one with
    /// words is kept whole.
    func testParakeetLetsGoOfQuietBeforeWords() {
        XCTAssertEqual(VoiceText.parakeetDrop(count: 40_000, hasWords: false), 24_000)
        XCTAssertEqual(VoiceText.parakeetDrop(count: 12_000, hasWords: false), 0)
        XCTAssertEqual(VoiceText.parakeetDrop(count: 400_000, hasWords: true), 0)
    }

    /// In a call a recogniser has fallen behind only when more than two
    /// seconds of audio have waited at every step for five seconds: a model
    /// at half the audio's time, or a stall it catches up from, never is;
    /// one slower than the audio is, within seconds.
    func testARecogniserFallsBehindOnlyWhenItsWordsStayLate() {
        // Keeping up: a step's worth waiting, whatever its share.
        var watch = VoiceText.LagWatch()
        for step in 0..<600 { XCTAssertFalse(watch.note(lag: 0.12, at: Double(step) * 0.1)) }
        // A stall of 3 s, then caught up at half the audio's time.
        var stalled = VoiceText.LagWatch()
        let lags = [0.1, 3.0, 1.5, 0.75, 0.4, 0.2, 0.1]
        var now = 0.0
        for lag in lags {
            XCTAssertFalse(stalled.note(lag: lag, at: now))
            now += max(0.1, lag * 0.5)
        }
        XCTAssertNil(stalled.overSince)
        // Over the line, but back under it before five seconds: not behind.
        var under = VoiceText.LagWatch()
        XCTAssertFalse(under.note(lag: 2.5, at: 0))
        XCTAssertFalse(under.note(lag: 2.5, at: 4.9))
        XCTAssertFalse(under.note(lag: 1.0, at: 5.0))
        XCTAssertFalse(under.note(lag: 2.5, at: 5.1))
        XCTAssertFalse(under.note(lag: 2.5, at: 10.0))
        XCTAssertTrue(under.note(lag: 2.5, at: 10.1))
        // Slower than the audio: the backlog grows by (1 - 1/r) a second.
        for ratio in [1.2, 2.0] {
            var slow = VoiceText.LagWatch()
            var backlog = 0.1, clock = 0.0, endedAt: Double?
            while clock < 60, endedAt == nil {
                let step = max(0.1, backlog * ratio)
                clock += step
                backlog = step
                if slow.note(lag: backlog, at: clock) { endedAt = clock }
            }
            let bound = VoiceText.behindLag / (1 - 1 / ratio) + VoiceText.behindFor
            XCTAssertNotNil(endedAt, "ratio \(ratio)")
            // Checked at the end of a step, so up to one step later.
            XCTAssertLessThanOrEqual(endedAt ?? 99, bound + backlog, "ratio \(ratio)")
        }
    }

    /// A recogniser taking over is given the last second, but nothing of
    /// the sound before the last quiet.
    func testTheLeadInOfARecogniserTakingOver() {
        XCTAssertEqual(VoiceText.leadInStart(now: 90, lastQuiet: nil), 89)
        XCTAssertEqual(VoiceText.leadInStart(now: 90, lastQuiet: 80), 89)
        XCTAssertEqual(VoiceText.leadInStart(now: 90, lastQuiet: 89.5), 89.65, accuracy: 1e-9)
        XCTAssertEqual(VoiceText.leadInStart(now: 0.4, lastQuiet: nil), 0)
        // Nor what a mute dropped.
        XCTAssertEqual(VoiceText.leadInStart(now: 90, lastQuiet: 80, heardFrom: 89.8), 89.8)
    }

    /// Nothing given to Nemotron yet: no sample to finish or forget
    /// through, however long the call has run. Once given, counted from
    /// where its first buffer began.
    func testNemotronSampleBeforeItsFirstBuffer() {
        XCTAssertNil(VoiceText.recogniserSample(90, base: nil))
        XCTAssertEqual(VoiceText.recogniserSample(90.5, base: 90), 8000)
        XCTAssertEqual(VoiceText.recogniserSample(1, base: 0), 16000)
        XCTAssertEqual(VoiceText.recogniserSample(89.9, base: 90), -1600)
    }

    /// Choosing a recogniser leaves the default language alone when it
    /// hears that language in any region, "as the Mac" too; only one that
    /// can't hear it at all moves it, to the nearest it hears.
    func testTheSettingsLanguageAfterChoosingARecogniser() {
        let apple = ["en_AU", "en_CA", "en_GB", "en_US"]
        let dictation = apple + ["nl_BE", "nl_NL"]
        let nemotron = VoiceText.nemotronLanguages
        // The owner's Mac: en_CA, as the Mac, back and forth.
        for list in [apple, dictation, nemotron, apple, nemotron, dictation] {
            XCTAssertEqual(VoiceText.settingsLocale("", supported: list, mac: "en_CA"), "")
        }
        // English with the Netherlands region, and Dutch in Belgium.
        XCTAssertEqual(VoiceText.settingsLocale("", supported: apple, mac: "en_NL"), "")
        XCTAssertEqual(VoiceText.settingsLocale("", supported: nemotron, mac: "en_NL"), "")
        XCTAssertEqual(VoiceText.settingsLocale("", supported: nemotron, mac: "nl_BE"), "")
        XCTAssertEqual(VoiceText.settingsLocale("nl_BE", supported: nemotron, mac: "en_CA"), "nl_BE")
        // Not heard at all: the nearest it hears, the Mac's language first.
        XCTAssertEqual(VoiceText.settingsLocale("nl_BE", supported: apple, mac: "en_CA"), "en_CA")
        XCTAssertEqual(VoiceText.settingsLocale("", supported: apple, mac: "nl_NL"), "en_US")
        XCTAssertEqual(VoiceText.settingsLocale("ja_JP", supported: nemotron, mac: "en_CA"), "en_US")
        // Not known yet: left alone.
        XCTAssertEqual(VoiceText.settingsLocale("", supported: [], mac: "nl_NL"), "")
        // What "as the Mac" reads as.
        XCTAssertEqual(VoiceText.heardAs("en_CA", in: nemotron, anyRegion: true), "en_CA")
        XCTAssertEqual(VoiceText.heardAs("en_NL", in: apple, anyRegion: false), "en_US")
        XCTAssertNil(VoiceText.heardAs("ja_JP", in: nemotron, anyRegion: true))
    }

    /// The owner, 2026-12-13: a goodbye said over a call-back's goodbye
    /// keeps the call-back. Short closing words only.
    func testAGoodbyeIsShortClosingWordsOnly() {
        for text in ["bye", "Okay, bye.", "thanks, bye", "Thank you, bye bye!", "bye-bye", "see you", "talk to you later",
                     "okay great, see you tomorrow", "alright, cheers", "goodbye", "have a good day, bye"] {
            XCTAssertTrue(VoiceText.isGoodbye(text, language: "en-US"), text)
        }
        for text in ["doei", "oké doei", "bedankt, doei", "dag", "dank je wel, dag", "tot zo", "tot straks!", "oké, bye",
                     "prima, tot ziens", "fijne avond", "doei doei"] {
            XCTAssertTrue(VoiceText.isGoodbye(text, language: "nl-NL"), text)
        }
        for text in ["bye, but first one more thing", "wait", "one more thing", "no", "no, bye", "bye?", "okay",
                     "thanks", "can you check the tests, bye", "wait, bye", "hold on", "what", "okay so", "see what happens",
                     "bye bye bye bye bye bye bye bye bye", ""] {
            XCTAssertFalse(VoiceText.isGoodbye(text, language: "en-US"), text)
        }
        for text in ["wacht", "nog één ding", "nee", "doei, maar eerst", "kun je nog even kijken, doei", "oké", "bedankt",
                     "tot?"] {
            XCTAssertFalse(VoiceText.isGoodbye(text, language: "nl-NL"), text)
        }
        // Dutch closings are not English ones.
        XCTAssertFalse(VoiceText.isGoodbye("doei", language: "en-US"))
        // "Dag" closes at the turn's edge, or beside another closing word;
        // "een dag" is a day and "ja dag" is "yeah right".
        for text in ["dag dan", "oké dag", "dag, tot zo", "doei, een dag"] {
            XCTAssertTrue(VoiceText.isGoodbye(text, language: "nl-NL"), text)
        }
        for text in ["een dag", "ja dag", "ja, dag", "nog een dag"] {
            XCTAssertFalse(VoiceText.isGoodbye(text, language: "nl-NL"), text)
        }
    }

    /// Review of 9641b004: "don't call me back, bye" over a call-back's
    /// goodbye is no goodbye, and it says not to call back: the call-back
    /// stays off, with no safety net to put it back.
    func testATurnThatSaysNotToCallBack() {
        for text in ["Don't call me back, bye.", "don't call me back", "No need to call me back.", "Do not call back",
                     "you don't need to ring me", "please don't call back", "no callback, thanks", "Don\u{2019}t call me."] {
            XCTAssertTrue(VoiceText.refusesCallBack(text, language: "en-US"), text)
        }
        for text in ["bel me niet terug, doei", "Je hoeft me niet terug te bellen.", "niet terugbellen", "bel me maar niet",
                     "geen terugbelletje nodig", "nee, bel me niet", "don't call me back"] {
            XCTAssertTrue(VoiceText.refusesCallBack(text, language: "nl-NL"), text)
        }
        for text in ["call me back", "No, call me back.", "don't forget to call me back", "call me back if it's not done",
                     "not now, call me later", "I don't know, call me back", "never mind, bye", "bye", "don't go back",
                     "don't hesitate to call", "don't call that function", "never call this method twice", "Don't call.",
                     "no need, bye",
                     // No comma heard: two sentences, not a refusal.
                     "no call me back", "not now call me back later", "don't hang up call me back",
                     "no wait call me back", "i'm not sure call me back", ""] {
            XCTAssertFalse(VoiceText.refusesCallBack(text, language: "en-US"), text)
        }
        for text in ["bel me terug", "bel me terug als het niet lukt", "niet vergeten terug te bellen", "doei",
                     "je hoeft me alleen te bellen als het af is", "nee, bel me terug",
                     // "Don't forget": the turner just before the negation.
                     "vergeet niet terug te bellen", "vergeet niet me te bellen", "laat maar, doei",
                     "niet nu bel me terug"] {
            XCTAssertFalse(VoiceText.refusesCallBack(text, language: "nl-NL"), text)
        }
        // Dutch words are not English ones.
        XCTAssertFalse(VoiceText.refusesCallBack("bel me niet", language: "en-US"))
    }

    /// Second review of 609aadc6: short ways of saying no ("no need,
    /// bye", "laat maar") count with a call-back at stake (its goodbye
    /// talked over, owed or just called off), and only then.
    func testAShortNoRefusesOnlyWithACallBackAtStake() {
        func refuses(_ text: String, _ language: String = "en-US") -> Bool {
            VoiceText.refusesCallBack(text, language: language, callBackAtStake: true)
        }
        for text in ["no need, bye", "never mind, bye", "forget the call back", "skip the call back", "Don\u{2019}t call.",
                     "never mind the callback",
                     "no need", "nah, never mind", "forget it, thanks, bye"] {
            XCTAssertTrue(refuses(text), text)
            if text != "Don\u{2019}t call." {
                XCTAssertFalse(VoiceText.refusesCallBack(text, language: "en-US"), "not at stake: \(text)")
            }
        }
        for text in ["niet nodig, doei", "hoeft niet", "laat maar, doei", "nee, bellen is niet nodig", "laat maar zitten",
                     "no need, bye"] {
            XCTAssertTrue(refuses(text, "nl-NL"), text)
        }
        for text in ["okay, bye", "no, call me back", "never mind the tests, run them", "no need to run the tests",
                     "wait", "skip the tests", "forget the second file, call me back", "never mind, call me back",
                     "no thanks, call me back", "forget it, call me back", "no need, just call me back please",
                     "never mind, the call back is fine", ""] {
            XCTAssertFalse(refuses(text), text)
        }
        for text in ["oké, doei", "laat maar zien", "niet nodig om te testen", "hoeft niet, bel me terug als het af is",
                     "nee hoor, terugbellen is goed"] {
            XCTAssertFalse(refuses(text, "nl-NL"), text)
        }
    }

    /// Review of 9641b004: an answer queued for the mind is not told until
    /// it is sent. It came while the mind replied, the owner asked for a
    /// call-back in that turn, and the goodbye ended the call with it still
    /// queued: counted told at the queueing, the call-back took it for an
    /// answer told before it was armed and never rang.
    func testAQueuedAnswerIsToldOnlyWhenSent() {
        let answer = Date(timeIntervalSince1970: 1_000)
        let armed = answer.addingTimeInterval(1)
        var queue = VoiceText.UpdateQueue()
        queue.add("The session finished.", news: true, answerEndedAt: answer, at: answer)
        XCTAssertEqual(queue.count, 1)
        // The arming while it waits sees nothing told before it, so the
        // answer is the call-back's own once it rings or is looked at.
        let toldBefore: Date? = nil
        XCTAssertTrue(VoiceText.callbackAnswered(armedSince: armed, toldEndedAt: toldBefore, turnEndedAt: answer,
                                                 held: false, heldSince: nil))
        // Sent: everything queued goes as one message, with what it tells.
        queue.add("A question.", news: true, answerEndedAt: answer.addingTimeInterval(-3), at: armed)
        queue.add("Other news.", news: false, at: armed)
        let taken = queue.take()
        XCTAssertEqual(taken?.text, "The session finished.\n\nA question.\n\nOther news.")
        XCTAssertEqual(taken?.newsQueuedAt, answer)
        XCTAssertEqual(taken?.answerEndedAt, answer, "the latest answer among them")
        XCTAssertTrue(queue.isEmpty)
        XCTAssertNil(queue.take(), "nothing told twice")
        // Never sent (the call ended with it held): nothing to tell.
        var held = VoiceText.UpdateQueue()
        held.add("Other news.", news: false, at: armed)
        XCTAssertNil(held.take()?.answerEndedAt)
    }

    /// The owner's call, 2026-12-13, 21:16: the session's answer was told
    /// (21:16:17.076), `ask_agent` sent a new request (19.690), the
    /// call-back was armed (19.899), and the transcript scanned 6 ms later
    /// still ended with the answer told. It is not the call-back's answer:
    /// that must be newer than the request, and never one already told.
    func testACallBacksAnswerIsNewerThanItsRequest() {
        let told = Date(timeIntervalSince1970: 1_000)
        let request = told.addingTimeInterval(2.614)
        let armed = told.addingTimeInterval(2.823)
        XCTAssertFalse(VoiceText.callbackAnswered(armedSince: armed, requestAt: request, toldEndedAt: told,
                                                  turnEndedAt: told, held: false, heldSince: nil))
        // Before the fix: inside the 5 s slack of the arming.
        XCTAssertTrue(VoiceText.callbackAnswered(armedSince: armed, turnEndedAt: told, held: false, heldSince: nil))
        // Not by the request alone: the answer told is never one, either.
        XCTAssertFalse(VoiceText.callbackAnswered(armedSince: armed, toldEndedAt: told, turnEndedAt: told,
                                                  held: false, heldSince: nil))
        XCTAssertFalse(VoiceText.callbackAnswered(armedSince: armed, requestAt: request, toldEndedAt: told,
                                                  turnEndedAt: nil, held: true, heldSince: told))
        // The real answer, after the request: taken, held open or not.
        let answer = request.addingTimeInterval(40)
        XCTAssertTrue(VoiceText.callbackAnswered(armedSince: armed, requestAt: request, toldEndedAt: told,
                                                 turnEndedAt: answer, held: false, heldSince: nil))
        XCTAssertTrue(VoiceText.callbackAnswered(armedSince: armed, requestAt: request, toldEndedAt: told,
                                                 turnEndedAt: nil, held: true, heldSince: answer))
        // No request this turn, nothing told: a moment-old answer still counts.
        XCTAssertTrue(VoiceText.callbackAnswered(armedSince: armed, turnEndedAt: armed.addingTimeInterval(-2),
                                                 held: false, heldSince: nil))
    }

    // MARK: - Typing into the session

    /// The call never types into an agent that waits on the user: text and a
    /// Return there would answer a permission prompt for them. It never
    /// types into one that can report and isn't, and for one with no
    /// reporting it types only as a bracketed paste, and never presses
    /// Return.
    func testNothingIsTypedWhileTheAgentWaitsOnTheUser() {
        func typing(here: Bool = true, reports: Bool = true, canReport: Bool = true, pasted: Bool = true,
                    attention: AttentionKind? = nil, outcome: AttentionKind? = nil, asks: Bool = false) -> VoiceText.Typing {
            VoiceText.typing(agentHere: here, reports: reports, canReport: canReport, bracketedPaste: pasted,
                             attention: attention, outcome: outcome, asksForAction: asks)
        }
        // The agent quit or was stopped while the user talked on: the shell
        // takes a bracketed paste too, and a stopped agent's report stands.
        XCTAssertEqual(typing(here: false), .refuse(.gone))
        XCTAssertEqual(typing(here: false, reports: false, canReport: false), .refuse(.gone))
        // A prompt in the session in front: showing it cleared the dot, and
        // the turn's outcome still says it waits.
        XCTAssertEqual(typing(attention: nil, outcome: .needsInput), .refuse(.waiting))
        // The block it reports, whatever the dot and the outcome say.
        XCTAssertEqual(typing(asks: true), .refuse(.waiting))
        // The dot, when it is up, reporting or not.
        XCTAssertEqual(typing(attention: .needsInput), .refuse(.waiting))
        XCTAssertEqual(typing(reports: false, canReport: false, attention: .needsInput), .refuse(.waiting))
        // It resumed work: the outcome was cleared at the busy edge, no block.
        XCTAssertEqual(typing(), .send)
        for kind: AttentionKind in [.failed, .turnDone, .finished] {
            XCTAssertEqual(typing(attention: kind, outcome: kind), .send, "\(kind)")
        }
        // An agent that can report and isn't (an old version, its first
        // seconds, started before Wortel): nothing, with paste or without.
        XCTAssertEqual(typing(reports: false), .refuse(.silent))
        XCTAssertEqual(typing(reports: false, pasted: false), .refuse(.silent))
        // No reporting at all: typed as a bracketed paste, Return the
        // user's; with no bracketed paste (a y/n prompt, or never seen),
        // nothing.
        XCTAssertEqual(typing(reports: false, canReport: false), .typeOnly)
        XCTAssertEqual(typing(reports: false, canReport: false, attention: .turnDone), .typeOnly)
        XCTAssertEqual(typing(reports: false, canReport: false, pasted: false), .refuse(.noPaste))
        var answers = [VoiceText.typedForTheUser(agent: "Codex"), VoiceText.typedPromptCameUp(agent: "Pi"),
                       VoiceText.typedAgentGone(agent: "Claude Code")]
        for why: VoiceText.Refusal in [.gone, .waiting, .silent, .noPaste] {
            let answer = VoiceText.refusal(why, agent: "Claude Code")
            XCTAssertTrue(answer.hasPrefix("Nothing was typed"), answer)
            answers.append(answer)
        }
        for answer in answers {
            XCTAssertFalse(answer.contains("\u{2014}") || answer.contains("\u{2013}"), "no dashes in what the voice is told")
        }
        XCTAssertTrue(VoiceText.typedForTheUser(agent: "Codex").contains("Return is the user's"))
        // Unsent text left there: nothing more until the user has typed
        // in that terminal since.
        let typedAt = Date(timeIntervalSince1970: 1_000)
        XCTAssertTrue(VoiceText.typesOntoUnsent(typedAt: typedAt, userInputAt: nil))
        XCTAssertTrue(VoiceText.typesOntoUnsent(typedAt: typedAt, userInputAt: typedAt.addingTimeInterval(-5)))
        XCTAssertFalse(VoiceText.typesOntoUnsent(typedAt: typedAt, userInputAt: typedAt.addingTimeInterval(2)))
        for answer in [VoiceText.unsentStillThere(agent: "Pi"), VoiceText.typedForTheUser(agent: "Pi")] {
            XCTAssertFalse(answer.contains("\u{2014}") || answer.contains("\u{2013}"), "no dashes in what the voice is told")
        }
    }

    /// What the voice types can't act as a key: a newline can't press
    /// Return, an escape can't drive the program or end a bracketed paste.
    func testTypedTextCarriesNoKeys() {
        XCTAssertEqual(VoiceText.typeable("fix the tests"), "fix the tests")
        XCTAssertEqual(VoiceText.typeable("one\ntwo\r\nthree\rfour"), "one two  three four")
        XCTAssertEqual(VoiceText.typeable("a\u{2028}b\u{2029}c\u{85}d\te"), "a b c d e")
        XCTAssertEqual(VoiceText.typeable("x\u{1B}[201~y\u{1B}[200~z"), "xyz")
        XCTAssertEqual(VoiceText.typeable("go\u{1B}[1;5Ax"), "gox")
        XCTAssertEqual(VoiceText.typeable("t\u{1B}]0;title\u{07}u\u{1B}]52;c;Zm9v\u{1B}\\v"), "tuv")
        XCTAssertEqual(VoiceText.typeable("k\u{1B}Ol\u{1B}(Bm"), "klm")
        XCTAssertEqual(VoiceText.typeable("c1\u{9B}31mx\u{9D}0;t\u{9C}y"), "c1xy")
        XCTAssertEqual(VoiceText.typeable("\u{03}\u{04}\u{08}\u{15}\u{7F}\u{1A}y\u{1B}"), "y")
        XCTAssertEqual(VoiceText.typeable("café ✓ 日本"), "café ✓ 日本")
        for scalar in VoiceText.typeable((0...0x9F).map { String(UnicodeScalar(UInt8($0))) }.joined()).unicodeScalars {
            XCTAssertFalse(scalar.value < 0x20 || (0x7F...0x9F).contains(scalar.value), "\(scalar.value)")
        }
    }

    /// An engine let go is destroyed only once its unit has said nothing for
    /// a while since the later of its shutdown and its last notification.
    func testAnEngineLetGoWaitsForItsUnitToGoQuiet() {
        let shut = Date(timeIntervalSinceReferenceDate: 1000)
        let quiet = VoiceText.engineQuiet
        func isQuiet(heard: Date, after: TimeInterval) -> Bool {
            VoiceText.engineIsQuiet(shut: shut, heard: heard, now: shut.addingTimeInterval(after))
        }
        XCTAssertFalse(isQuiet(heard: .distantPast, after: quiet - 0.01))
        XCTAssertTrue(isQuiet(heard: .distantPast, after: quiet + 0.01))
        XCTAssertFalse(isQuiet(heard: shut.addingTimeInterval(0.2), after: quiet + 0.01), "it spoke since")
        XCTAssertTrue(isQuiet(heard: shut.addingTimeInterval(0.2), after: quiet + 0.21))
    }
}
