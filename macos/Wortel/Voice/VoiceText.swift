import Foundation

/// The text side of a voice call (`VoiceCall`), pure so its rules are pinned by
/// `VoiceTextTests`: where a streamed reply is cut into pieces to speak, what
/// is taken out before a piece is spoken, how much of a piece was heard when
/// it was interrupted, and what of Claude Code's last message is passed on.
///
/// Every failure here is heard, not seen: a piece cut in the wrong place is a
/// pause mid-sentence, Markdown left in is read out ("asterisk asterisk"),
/// and a wrong guess at what was heard has the voice repeat itself or skip.
enum VoiceText {

    // MARK: - Cutting a streamed reply into pieces

    /// How many words the first piece of a reply needs before it may end at a
    /// comma: soon enough that the voice starts early, long enough that the
    /// first piece doesn't sound clipped.
    static let firstPieceMinimumWords = 4

    /// The pieces of `buffer` that are ready to speak, and what is left to wait
    /// for more text. A piece ends at a sentence's end (`.`, `!`, `?` or a
    /// line break, followed by more text). The first piece of a reply may
    /// also end at a comma, colon or semicolon once it has
    /// `firstPieceMinimumWords`, so the voice starts sooner.
    ///
    /// A full stop with no space after it is not an end: `main.swift`, `3.5`.
    /// Closing quotes and brackets after the mark belong to the sentence it
    /// ends: `He said "stop." Then` ends after the quote (2026-12-12: it was
    /// one piece with the next sentence, as the quote isn't a space).
    static func pieces(from buffer: String, isFirstOfReply: Bool) -> (pieces: [String], rest: String) {
        var pieces: [String] = []
        var start = buffer.startIndex
        var index = buffer.startIndex
        var first = isFirstOfReply
        while index < buffer.endIndex {
            let character = buffer[index]
            var next = buffer.index(after: index)
            var followedBySpace = next < buffer.endIndex && buffer[next].isWhitespace
            var ends = false
            if character == "\n" {
                ends = true
            } else if ".!?".contains(character) {
                var after = next
                while after < buffer.endIndex, closers.contains(buffer[after]) { after = buffer.index(after: after) }
                followedBySpace = after < buffer.endIndex && buffer[after].isWhitespace
                if followedBySpace, !endsInAbbreviation(buffer[start..<next]) {
                    ends = true
                    next = after
                }
            } else if first, ",;:".contains(character), followedBySpace {
                ends = wordCount(buffer[start..<index]) >= firstPieceMinimumWords
            }
            if ends {
                let piece = buffer[start..<next].trimmingCharacters(in: .whitespacesAndNewlines)
                if !piece.isEmpty {
                    pieces.append(piece)
                    first = false
                }
                start = next
            }
            index = next
        }
        return (pieces, String(buffer[start...]))
    }

    /// What is left of a reply once it has finished streaming, as a last
    /// piece, or nil when it is only whitespace.
    static func lastPiece(_ rest: String) -> String? {
        let piece = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        return piece.isEmpty ? nil : piece
    }

    /// "e.g. ", "i.e. ", "etc. " and the like: a full stop that is not a
    /// sentence's end.
    private static let abbreviations: Set<String> = ["e.g.", "i.e.", "etc.", "vs.", "mr.", "mrs.", "ms.", "dr."]

    /// What may close a sentence after its full stop, question or
    /// exclamation mark: quotes and brackets.
    private static let closers: Set<Character> = ["\"", "\u{201D}", "'", "\u{2019}", ")", "]", "\u{00BB}"]

    /// A known abbreviation, or letters each with a full stop ("U.S.",
    /// "a.m."): an initialism's last full stop is rarely a sentence's end,
    /// and cut there "the U.S. team" was two pieces (2026-12-12). One that
    /// does end a sentence only makes the piece longer.
    private static func endsInAbbreviation(_ text: Substring) -> Bool {
        guard let last = text.split(whereSeparator: \.isWhitespace).last else { return false }
        if abbreviations.contains(last.lowercased()) { return true }
        let word = last.drop { "\"\u{201C}'\u{2018}([".contains($0) }
        return word.count >= 4 && word.enumerated().allSatisfy { $0.offset % 2 == 0 ? $0.element.isLetter : $0.element == "." }
    }

    private static func wordCount(_ text: Substring) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    // MARK: - Making a piece speakable

    /// `text` with each HTML line break (`<br>`, `<br/>`, `<br />`, any case)
    /// made the line break it stands for. Not one in a code span (`` `<br>` ``),
    /// which names the tag.
    ///
    /// The mind wrote a reply of nothing but `<br>` after a tool that acts,
    /// where it is told to stop with no more words: the card showed `<br>`
    /// as a line of the voice's, and it was "said" (twice in the owner's
    /// recorded call of 2026-12-15, each right after "I'll put that to it
    /// now"). Made a line break, a tag alone is an empty piece and nothing,
    /// and one between sentences ends a piece there as a line does.
    static func lineBreaks(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?<!`)<br\s*/?>(?!`)"#, with: "\n", options: [.regularExpression, .caseInsensitive])
    }

    /// `piece` with what a voice would read out wrongly taken out: Markdown's
    /// emphasis, headings, list markers and code marks, a link's address (its
    /// words stay), a bare address altogether, and an HTML line break
    /// (`lineBreaks`, a space here). A dash between clauses
    /// becomes a comma, one between numbers with no space a range in the
    /// call's `language` ("to", "tot"), an arrow "to" ("naar"), and emoji
    /// go. The model is asked not to write any of it; this is for what gets
    /// through, and the card shows what is spoken.
    static func speakable(_ piece: String, language: String = "en") -> String {
        var text = lineBreaks(piece)
        // A link keeps its words: [the docs](https://…) is "the docs".
        text = text.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"https?://\S+"#, with: "", options: .regularExpression)
        // Headings and list markers at the start of the piece.
        text = text.replacingOccurrences(of: #"^\s*(#{1,6}|[-*+]|\d+[.)])\s+"#, with: "", options: .regularExpression)
        for mark in ["**", "__", "`", "*"] {
            text = text.replacingOccurrences(of: mark, with: "")
        }
        // An arrow, and a dash between numbers with no space ("3\u{2013}5"),
        // in the call's language: English "to" went into a Dutch reply
        // (2026-12-12). In a language without words here, an arrow is a
        // pause and a range keeps a plain hyphen, which the voice reads
        // its own way (not checked). An em dash with spaces ("in 2026
        // \u{2014} 5 more") is between clauses, below.
        let words = rangeWords[language]
        text = text.replacingOccurrences(of: #"\s*(->|=>|[\x{2192}\x{21D2}\x{27F6}\x{27F9}])\s*"#,
                                         with: words.map { " \($0.arrow) " } ?? ", ", options: .regularExpression)
        // An en dash with spaces between numbers ("3 \u{2013} 5") is a range
        // too, as typeset; an em dash with spaces is between clauses.
        text = text.replacingOccurrences(of: #"(\d)(?:[\x{2013}\x{2014}]|\s+\x{2013}\s+)(\d)"#,
                                         with: words.map { "$1 \($0.range) $2" } ?? "$1-$2", options: .regularExpression)
        // A dash between clauses: an em or en dash, or a hyphen with a space
        // on both sides. Not a hyphen inside a word ("follow-up").
        text = text.replacingOccurrences(of: #"\s*[\x{2013}\x{2014}]+\s*|\s+-{1,2}\s+"#, with: ", ", options: .regularExpression)
        text = String(text.filter { !isEmoji($0) })
        text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // What a dash or an emoji left: a comma next to other punctuation,
        // a space before it, or a comma at either end. Punctuation only
        // where a space or the end follows: ".env" and ".5" are words, and
        // "Add .env" was "Add.env" (2026-12-12).
        text = text.replacingOccurrences(of: #",\s*([,.!?;:])(?=\s|$)"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\s+([,.!?;:])(?=\s|$)"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"^[,\s]+|[,\s]+$"#, with: "", options: .regularExpression)
        return text
    }

    /// `piece` with what Supertonic 3 reads out wrongly written as words, in
    /// English and Dutch: a time ("9:30"), thousands ("1,234", Dutch
    /// "1.234"), a version ("0.18.7"), "ms" after a number, the dot of a
    /// file name ("main.swift") and a few abbreviations ("e.g.", "bijv.").
    /// Apple's voice reads all of these right, so only the Supertonic engine
    /// runs this, on what it is given to say; the piece's text, which the
    /// captions and what was heard count in, stays as it was. Each was
    /// heard wrong in its samples (2026-12-12, read back with Parakeet): a
    /// version came out as "19.7", "1,234 ms" as "two ones and thirty-four
    /// Miz", "9:30" in Dutch as "39". Other languages pass unchanged.
    static func spelledOut(_ piece: String, language: String) -> String {
        guard let words = spelledWords[language] else { return piece }
        var text = piece
        for (short, long) in words.abbreviations {
            text = text.replacingOccurrences(of: #"(?<![\p{L}.])"# + NSRegularExpression.escapedPattern(for: short) + #"(?=\s|$|,)"#,
                                             with: long, options: [.regularExpression, .caseInsensitive])
        }
        // A version, before a decimal or thousands: three or more numbers
        // with dots, unless it is a Dutch number in thousands ("1.234.567").
        for match in Spoken.matches(Spoken.version, in: text).reversed() {
            guard let range = Range(match.range, in: text) else { continue }
            let groups = text[range].split(separator: ".")
            if words.thousands == ".", groups.dropFirst().allSatisfy({ $0.count == 3 }) { continue }
            text.replaceSubrange(range, with: groups.joined(separator: " \(words.point) "))
        }
        // Thousands: the language's separator between groups of three.
        let thousands = NSRegularExpression.escapedPattern(for: words.thousands)
        while let range = text.range(of: #"(?<![\d.,])\d{1,3}(?:"# + thousands + #"\d{3})+(?![\d]|[.,]\d)"#, options: .regularExpression) {
            text.replaceSubrange(range, with: text[range].replacingOccurrences(of: words.thousands, with: ""))
        }
        text = text.replacingOccurrences(of: #"(\d)\s?ms\b"#, with: "$1 \(words.milliseconds)", options: .regularExpression)
        // A number of three digits or more, in words: the model drops and
        // changes digits in them ("1234" was heard as "134" and "24",
        // "123" as "133"). Dutch is written as one word, with soft hyphens
        // that are taken out.
        let spell = NumberFormatter()
        spell.numberStyle = .spellOut
        spell.locale = Locale(identifier: language)
        // Not digits glued to letters, which are a name: "sha256",
        // "ES2022" and a commit "7bfc9098" were spelled in the middle
        // ("shatwo hundred fifty-six", 2026-12-12 review).
        for match in Spoken.matches(Spoken.long, in: text).reversed() {
            guard let range = Range(match.range, in: text), let number = Int(text[range]),
                  let spelled = spell.string(from: NSNumber(value: number)) else { continue }
            text.replaceSubrange(range, with: spelled.replacingOccurrences(of: "\u{00AD}", with: ""))
        }
        // A time: "9:30" is "9 30" ("9 uur 30"), "9:00" "9 o'clock" ("9 uur").
        text = text.replacingOccurrences(of: #"\b(\d{1,2}):00\b"#, with: "$1 \(words.oclock)", options: .regularExpression)
        text = text.replacingOccurrences(of: #"\b(\d{1,2}):([0-5]\d)\b"#, with: words.time, options: .regularExpression)
        // A file name's dot, between letters ("main.swift", "README.md"),
        // and a domain's ("wortel.sh"). Not the dots of an abbreviation of
        // one or two letters a part ("U.S.", "a.m.", "Ph.D.", "v.d."),
        // which were read "U dot S" (2026-12-12 review).
        let kept = Spoken.matches(Spoken.abbreviations, in: text).map(\.range)
        for match in Spoken.matches(Spoken.dot, in: text).reversed()
        where !kept.contains(where: { NSLocationInRange(match.range.location, $0) }) {
            guard let range = Range(match.range, in: text) else { continue }
            text.replaceSubrange(range, with: " \(words.dot) ")
        }
        return text
    }

    /// The words `spelledOut` uses, by the call's language code.
    private static let spelledWords: [String: (point: String, dot: String, thousands: String, time: String, oclock: String,
                                               milliseconds: String, abbreviations: [(String, String)])] = [
        "en": ("point", "dot", ",", "$1 $2", "o'clock", "milliseconds",
               [("e.g.", "for example"), ("i.e.", "that is"), ("etc.", "et cetera"), ("vs.", "versus")]),
        "nl": ("punt", "punt", ".", "$1 uur $2", "uur", "milliseconden",
               [("bijv.", "bijvoorbeeld"), ("bv.", "bijvoorbeeld"), ("o.a.", "onder andere"), ("d.w.z.", "dat wil zeggen"),
                ("m.a.w.", "met andere woorden"), ("enz.", "enzovoort"), ("etc.", "enzovoort"), ("i.p.v.", "in plaats van")]),
    ]

    /// How a range and an arrow are read, by the call's language code.
    private static let rangeWords: [String: (range: String, arrow: String)] = [
        "en": ("to", "to"),
        "nl": ("tot", "naar"),
    ]

    /// A picture character: one shown as an emoji by default, or made one by
    /// its variation selector. Not a digit, "#" or "*", which are emoji only
    /// as a keycap.
    private static func isEmoji(_ character: Character) -> Bool {
        character.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }
    }

    // MARK: - What was heard

    /// The start of `piece` a listener heard when it was stopped `fraction` of
    /// the way through (0...1), cut back to the end of the last whole word.
    /// A word cut in half counts as not heard: the model is told what wasn't
    /// said, and a half word is better said again than skipped.
    static func heard(_ piece: String, fraction: Double) -> String {
        guard fraction > 0 else { return "" }
        guard fraction < 1 else { return piece }
        let count = Int((Double(piece.count) * fraction).rounded(.down))
        guard count > 0 else { return "" }
        let cut = piece.index(piece.startIndex, offsetBy: min(count, piece.count))
        // A cut that lands on a space is at a word's end already.
        if cut < piece.endIndex, piece[cut].isWhitespace {
            return String(piece[..<cut]).trimmingCharacters(in: .whitespaces)
        }
        let before = piece[..<cut]
        guard let space = before.lastIndex(where: \.isWhitespace) else { return "" }
        return String(piece[..<space]).trimmingCharacters(in: .whitespaces)
    }

    /// Where each word of a piece likely starts, in frames from the piece's
    /// start, with where it ends in the piece: for a piece made whole by an
    /// engine that gives no word marks (Supertonic 3), so what was heard
    /// (`VoiceSpeaker.stop`, a word counted from 0.15 s in) and the
    /// captions go word by word as with marks, rather than by the share of
    /// characters, which counted a word only once its end was passed.
    ///
    /// The piece's frames are exact once it is whole; only the spread is a
    /// guess. Its speech is all of it but the quiet kept before and after
    /// (`VoiceSamples.lead`, `tail`: an engine's piece is tightened to
    /// them, and Apple's end with about as much), shared out by characters,
    /// a word's punctuation inside the piece counting `pauseWeight` more
    /// for the pause the voice makes there (65 to 205 ms measured in
    /// Supertonic's, about two characters at its pace).
    static func estimatedWordStarts(_ piece: String, frames: Int64, rate: Double) -> [(offset: Int64, end: String.Index)] {
        var words: [(start: Int, end: String.Index)] = []
        var weight = 0
        var index = piece.startIndex
        while index < piece.endIndex {
            guard !piece[index].isWhitespace else {
                weight += 1
                index = piece.index(after: index)
                continue
            }
            let start = weight
            var end = index
            while end < piece.endIndex, !piece[end].isWhitespace {
                weight += 1
                end = piece.index(after: end)
            }
            words.append((start, end))
            if end < piece.endIndex, let last = piece[..<end].last, ",;:.?!".contains(last) {
                weight += pauseWeight
            }
            index = end
        }
        guard weight > 0 else { return [] }
        let lead = Double(VoiceSamples.lead * rate)
        let speech = max(1, Double(frames) - lead - Double(VoiceSamples.tail * rate))
        return words.map { (Int64(lead + speech * Double($0.start) / Double(weight)), $0.end) }
    }

    /// What a pause at a comma or a sentence's end inside a piece counts
    /// for, in characters (`estimatedWordStarts`).
    static let pauseWeight = 2

    /// The note that opens the next message after the voice was interrupted,
    /// so the model knows what was said and what wasn't. Long unsaid text is
    /// cut: it is there for the model to pick up a thread, not to repeat.
    static func interruptionNote(heard: String, unsaid: String, limit: Int = 600) -> String {
        let unsaid = unsaid.count > limit ? String(unsaid.prefix(limit)) + "\u{2026}" : unsaid
        if heard.isEmpty {
            return "(The user spoke before hearing any of your reply. You were going to say: \"\(unsaid)\")"
        }
        if unsaid.isEmpty {
            return "(The user spoke as you were finishing, after hearing all of your reply.)"
        }
        return "(The user cut you off, having heard up to: \"\(heard)\". You didn't get to say: \"\(unsaid)\")"
    }

    /// A session update came while the voice was speaking a reply
    /// (`VoiceCall.considerBreakingIn`): it stops at the end of the
    /// sentence in play and the update is told at once, unless what is left
    /// would take this long or less, when the reply finishes first, as
    /// every update waited before (2026-12-12: the voice was still saying
    /// it would report back when Claude Code had finished, and it had).
    static let breakInLeast: TimeInterval = 2

    /// Whether the voice breaks in on itself for an update with
    /// `secondsLeft` of its reply still to say.
    static func breaksIn(secondsLeft: TimeInterval) -> Bool {
        secondsLeft > breakInLeast
    }

    /// How far before the end of the sentence in play the voice is stopped
    /// to break in: inside the quiet the synthesizer ends every piece with
    /// (200 to 220 ms after the last sound, measured 2026-12-12 on five
    /// sentences with the Premium English voice; none had quiet before its
    /// first sound), so nothing of the next sentence plays and nothing of
    /// this one is cut.
    static let breakInTail: TimeInterval = 0.12

    /// The note an update opens with when the voice broke in on itself for
    /// it: not the user interrupting, and what was said and what wasn't,
    /// so the mind can open on the news, drop what it makes stale and pick
    /// up the rest only if it still matters. Long unsaid text is cut, as
    /// in `interruptionNote`.
    static func breakInNote(heard: String, unsaid: String, limit: Int = 600) -> String {
        let unsaid = unsaid.count > limit ? String(unsaid.prefix(limit)) + "\u{2026}" : unsaid
        return "(This came while you were speaking, and Wortel stopped you at the end of a sentence to tell you; the user didn't interrupt. They heard up to: \"\(heard)\". You didn't get to say: \"\(unsaid)\")"
    }

    /// What the mind is sent as the user's turn when they cut in and none
    /// of their words were made out (`VoiceCall.turnOfNoWords`), after the
    /// note that it was cut off: plainly that, so it asks rather than
    /// guesses. It was sent ".", recognition's whole text, in the owner's
    /// call of 2026-12-12.
    static let noWordsNote = "(The user cut in, but none of their words were made out. Ask them what they said, briefly. Don't guess.)"

    // MARK: - Backchannels

    /// What a listener says to show they are listening, not to take a turn,
    /// in English and Dutch: a word, or a few words said together ("got
    /// it", "ik snap het"). Until 2026-12-12 only one or two words from a
    /// short list, and "okay okay", "got it", "I see", "oh", "right, right",
    /// "ja ja" and "precies" all stopped the voice.
    private static let backchannels: Set<String> = [
        "mm", "mmm", "mhm", "mm-hm", "mm-hmm", "mmhm", "mhmm", "hm", "hmm", "hmm-hmm", "uh-huh", "uhuh",
        "yeah", "yea", "yep", "yup", "yes", "ya", "ok", "okay", "right", "sure", "alright", "cool",
        "nice", "great", "fine", "true", "exactly", "indeed", "totally", "gotcha", "oh", "ah", "aha",
        "ooh", "wow", "ja", "jaja", "jawel", "oke", "oké", "precies", "klopt", "prima", "top", "goed",
        "juist", "inderdaad", "zeker", "mooi", "helder", "nou",
        "got it", "i see", "uh huh", "all right", "of course", "makes sense", "fair enough",
        "i got it", "that makes sense", "dat klopt", "is goed", "snap ik", "ik snap het",
    ]

    /// The most words a backchannel has: more is someone saying something.
    static let backchannelWords = 3

    /// Whether a turn is itself a goodbye, said over a call-back's goodbye
    /// (the owner, 2026-12-13): then the call-back is kept and the call
    /// hangs up, as if the goodbye had played out. Short closing words
    /// only: every word a closing word or a soft one around it ("okay",
    /// "thanks"), at least one that closes ("bye", "doei", "see you", "tot
    /// zo"), no more than `goodbyeWords`, and no question. "Bye, but
    /// first", "wait", "no", "one more thing" or any request is not one.
    /// In Dutch, English closings count too ("oké bye").
    static func isGoodbye(_ text: String, language: String) -> Bool {
        guard !text.contains("?") else { return false }
        let heard = words(text)
        guard !heard.isEmpty, heard.count <= goodbyeWords else { return false }
        let dutch = languageCode(language) == "nl"
        let closing = dutch ? englishClosing.union(dutchClosing) : englishClosing
        let soft = dutch ? englishSoft.union(dutchSoft) : englishSoft
        guard heard.allSatisfy({ closing.contains($0) || soft.contains($0) }) else { return false }
        // "Dag" closes only opening the turn or ending it ("dag dan",
        // "dank je wel, dag"), and not after a word that makes it something
        // else: "een dag" is a day, and "ja dag" means "yeah right". Beside
        // another closing word it doesn't need to.
        let closers = heard.enumerated().filter { index, word in
            guard closing.contains(word) else { return false }
            guard dutchDayWords.contains(word) else { return true }
            let edge = index == 0 || index == heard.count - 1
            return edge && (index == 0 || !dutchDayTurners.contains(heard[index - 1]))
        }
        if !closers.isEmpty { return true }
        let said = " " + heard.joined(separator: " ") + " "
        let phrases = dutch ? englishClosingPhrases + dutchClosingPhrases : englishClosingPhrases
        return phrases.contains { said.contains(" " + $0 + " ") }
    }

    /// Told the mind with the turn that talked over its goodbye and was not
    /// a goodbye itself: the call-back it set is off, so it can set it
    /// again if the user still wants one.
    static let callBackCalledOffNote = "(The user talked over your goodbye, so the call-back you set is off and the call stays open. Set it again only if they ask.)"

    /// Whether a turn says not to call back. Anywhere in a call: a
    /// negation and a word for calling someone back in the same clause, a
    /// few words apart ("don't call me back", "no callback", "bel me niet
    /// terug", "je hoeft me niet terug te bellen"), with nothing between
    /// them, or just before the negation, that turns it round ("don't
    /// forget to call", "vergeet niet terug te bellen"), and no condition in
    /// the clause ("call me back if it's not done", "bel terug als het niet
    /// lukt"). The calling must name the user or "back" ("me", "back",
    /// "terug", "callback"): "don't call that function" is about code.
    ///
    /// With a call-back at stake (`callBackAtStake`: its goodbye talked
    /// over, owed, or just called off), short ways of saying no count too:
    /// "no need, bye", "never mind", "laat maar, doei", "skip the call
    /// back", a short turn of such a phrase and closing words only. Said
    /// anywhere else they mean something else, so only there.
    ///
    /// Then the session's call-back is off for good, one armed before the
    /// call too, and the safety net that puts one back when the mind hangs
    /// up straight after is not set (`VoiceCallCore.callBackNet`). In
    /// Dutch, English counts too.
    static func refusesCallBack(_ text: String, language: String, callBackAtStake: Bool = false) -> Bool {
        let dutch = languageCode(language) == "nl"
        if callBackAtStake, declinesShortly(text, dutch: dutch) { return true }
        let negations = dutch ? englishNegations.union(dutchNegations) : englishNegations
        let calling = dutch ? englishCalling.union(dutchCalling) : englishCalling
        let named = dutch ? englishCalledBack.union(dutchCalledBack) : englishCalledBack
        let turners = dutch ? englishTurners.union(dutchTurners) : englishTurners
        let between = dutch ? englishBetween.union(dutchBetween) : englishBetween
        let conditions = dutch ? englishConditions.union(dutchConditions) : englishConditions
        let clauses = text.replacingOccurrences(of: "\u{2019}", with: "'")
            .split(whereSeparator: { ",.;:!?\n".contains($0) })
        for clause in clauses {
            let heard = words(String(clause))
            // A condition is not a refusal: "call me back if it's not done".
            guard !heard.contains(where: conditions.contains) else { continue }
            for (at, word) in heard.enumerated() where calling.contains(word) {
                let reach = refusalReach
                // Calling someone back: the word itself ("callback",
                // "terugbellen"), or "me", "back", "terug" beside it.
                let near = heard[max(0, at - reach)..<min(heard.count, at + 1 + reach)]
                guard word.hasPrefix("callback") || word.hasPrefix("call-back") || word.hasPrefix("terug")
                        || near.contains(where: named.contains) else { continue }
                // English says it before the verb ("don't call"); Dutch
                // after it too ("bel me niet").
                let before = heard[max(0, at - reach)..<at]
                let after = dutch ? heard[(at + 1)..<min(heard.count, at + 1 + reach)] : []
                // Only the refusal's own words between the negation and the
                // calling ("don't need you to call", "bel me maar niet"):
                // with no comma heard, "not now call me back" and "niet nu
                // bel me terug" are two sentences. And nothing just before
                // the negation that turns it round ("vergeet niet").
                func refuses(_ negation: Int, _ range: Range<Int>) -> Bool {
                    guard heard[range].allSatisfy(between.contains),
                          !(negation > 0 && turners.contains(heard[negation - 1])) else { return false }
                    // "No" alone is an answer ("no call me back" is "no,
                    // call me back"): only "no need", "no callback".
                    guard heard[negation] == "no" else { return true }
                    return range.isEmpty ? word.hasPrefix("callback") || word.hasPrefix("call-back")
                        : heard[negation + 1] == "need"
                }
                if let found = before.lastIndex(where: negations.contains), refuses(found, (found + 1)..<at) {
                    return true
                }
                if let found = after.firstIndex(where: negations.contains), refuses(found, (at + 1)..<found) {
                    return true
                }
            }
        }
        return false
    }

    /// A short turn that says no to the call-back in a phrase ("no need",
    /// "never mind", "laat maar") with nothing but closing words, soft
    /// words or the call-back's own words around it.
    private static func declinesShortly(_ text: String, dutch: Bool) -> Bool {
        let text = text.replacingOccurrences(of: "\u{2019}", with: "'")
        let heard = words(text)
        guard !heard.isEmpty, heard.count <= goodbyeWords else { return false }
        let phrases = dutch ? englishShortRefusals + dutchShortRefusals : englishShortRefusals
        // A phrase never runs over a comma: "never mind, the call back is
        // fine" is not "never mind the call back".
        let clauses = text.split(whereSeparator: { ",.;:!?\n".contains($0) })
            .map { words(String($0)).joined(separator: " ") }
        var said = " " + clauses.joined(separator: " | ") + " "
        var found = false
        for phrase in phrases.sorted(by: { $0.count > $1.count }) where said.contains(" " + phrase + " ") {
            said = said.replacingOccurrences(of: " " + phrase + " ", with: " ")
            found = true
        }
        guard found else { return false }
        let around = dutch
            ? englishClosing.union(englishSoft).union(dutchClosing).union(dutchSoft).union(refusalFiller)
            : englishClosing.union(englishSoft).union(refusalFiller)
        return said.split(separator: " ").allSatisfy { $0 == "|" || around.contains(String($0)) }
    }

    /// The most words between a negation and the calling it refuses: "don't
    /// need you to call" is three.
    static let refusalReach = 4
    /// "No" refuses only as "no need" or "no call": alone it is an answer
    /// ("no, call me back"), and a clause break comes after it.
    private static let englishNegations: Set<String> = [
        "don't", "dont", "not", "never", "won't", "wont", "needn't", "no",
    ]
    private static let englishCalling: Set<String> = [
        "call", "calls", "calling", "callback", "callbacks", "call-back", "ring", "ringing", "phone",
    ]
    private static let englishCalledBack: Set<String> = ["me", "us", "back"]
    private static let englishTurners: Set<String> = ["forget", "hesitate", "fail", "know", "mind", "worry", "but"]
    /// The words a refusal has between its negation and its calling.
    private static let englishBetween: Set<String> = [
        "need", "needs", "have", "to", "you", "want", "bother", "me", "us", "really", "even", "ever", "please",
        "just",
    ]
    private static let dutchBetween: Set<String> = ["hoeft", "hoef", "je", "jij", "u", "te", "me", "mij", "ons", "maar", "terug", "meer"]
    private static let englishConditions: Set<String> = ["if", "when", "unless", "until", "once"]
    private static let dutchNegations: Set<String> = ["niet", "geen", "nooit"]
    private static let dutchCalling: Set<String> = [
        "bel", "bellen", "belt", "belletje", "terugbellen", "terugbelt", "terugbel", "terugbelletje",
        "opbellen", "opbelt",
    ]
    private static let dutchCalledBack: Set<String> = ["me", "mij", "ons", "terug"]
    private static let dutchTurners: Set<String> = ["vergeten", "vergeet", "weet"]
    private static let dutchConditions: Set<String> = ["als", "wanneer", "zodra", "tenzij", "totdat", "indien"]
    /// Short ways of saying no, counted only with a call-back at stake
    /// (`declinesShortly`).
    private static let englishShortRefusals = [
        "no need", "not needed", "never mind the call back", "never mind the callback", "never mind",
        "nevermind", "forget it", "forget the call back",
        "forget the callback", "forget about it", "skip the call back", "skip the callback", "skip it",
        "don't bother", "don't call", "do not call", "no thanks", "no thank you",
    ]
    private static let dutchShortRefusals = [
        "niet nodig", "is niet nodig", "hoeft niet", "hoeft niet meer", "laat maar", "laat maar zitten",
        "laat maar gaan", "vergeet het maar", "vergeet het", "bel maar niet", "niet bellen", "niet terugbellen",
        "hoef niet", "nee hoor", "nee dank je",
    ]
    /// Words that may go with a short refusal. Not "me", "back" or
    /// "terug": "never mind, call me back" asks for one.
    private static let refusalFiller: Set<String> = [
        "the", "call", "please", "just", "about", "that", "it",
        "bellen", "dat", "het", "maar", "meer", "hoor", "toch", "is", "nah", "nope", "nee",
    ]
    /// "Dag" and its long form: a closing word only at the turn's edge,
    /// and not after one of `dutchDayTurners` (`isGoodbye`).
    private static let dutchDayWords: Set<String> = ["dag", "daag"]
    private static let dutchDayTurners: Set<String> = ["een", "ja"]

    /// The longest goodbye: "okay thanks, talk to you later then, bye" is
    /// eight.
    static let goodbyeWords = 8
    private static let englishClosing: Set<String> = [
        "bye", "goodbye", "bye-bye", "byebye", "ciao", "cheers", "later", "laters", "goodnight", "night",
    ]
    private static let englishSoft: Set<String> = [
        "okay", "ok", "oke", "alright", "right", "all", "thanks", "thank", "you", "thx", "ta", "great", "perfect",
        "cool", "good", "nice", "lovely", "awesome", "fine", "yes", "yeah", "yep", "sure", "then", "so", "well", "oh",
        "ah", "see", "talk", "speak", "to", "soon", "tomorrow", "for", "now", "have", "a", "day", "evening", "much",
        "very", "and", "one",
    ]
    private static let englishClosingPhrases = ["see you", "talk soon", "speak soon", "talk to you", "have a good"]
    private static let dutchClosing: Set<String> = [
        "doei", "doeg", "doei-doei", "doeidoei", "dag", "daag", "dagdag", "ajuus", "houdoe", "welterusten",
    ]
    private static let dutchSoft: Set<String> = [
        "oké", "okee", "prima", "top", "mooi", "goed", "bedankt", "dank", "dankje", "dankjewel", "danku", "je", "jij",
        "u", "wel", "super", "fijn", "fijne", "nou", "ja", "hè", "he", "een", "avond", "middag", "tot", "ziens", "zo",
        "straks", "morgen", "dan", "hoor", "lekker", "goede", "nacht", "en", "alvast", "nog",
    ]
    private static let dutchClosingPhrases = [
        "tot ziens", "tot zo", "tot straks", "tot later", "tot morgen", "fijne dag", "fijne avond", "goede nacht",
    ]

    /// Whether `text`, heard while the voice was talking, is someone taking a
    /// turn rather than a backchannel or nothing at all: a backchannel is up
    /// to `backchannelWords` words, every one of them in `backchannels`,
    /// alone or in one of its phrases.
    static func takesTurn(_ text: String) -> Bool {
        let words = text.lowercased()
            .components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "-")).inverted)
            .filter { !$0.isEmpty }
        guard !words.isEmpty else { return false }
        guard words.count <= backchannelWords else { return true }
        var index = 0
        while index < words.count {
            // The longest phrase from here first: "i see" before "i".
            guard let length = stride(from: min(3, words.count - index), through: 1, by: -1).first(where: {
                backchannels.contains(words[index..<index + $0].joined(separator: " "))
            }) else { return true }
            index += length
        }
        return false
    }

    /// Whether a turn that was only a backchannel, said over the reply or
    /// as it gave way, is sent once the reply ends: it was an answer, not a
    /// nod. Only when the piece playing as the user's sound began (`over`,
    /// its number and words) asked something (`asks`) and was the reply's
    /// last (`lastPiece`), and the user isn't going on at the reply's end
    /// (`userGoingOn`: talking, or words in the turn). "Yes" over the end
    /// of "Shall I run the tests?" was dropped as a nod and never sent
    /// (review of 2026-12-12). Read when the turn ended, the piece was
    /// often the next sentence's, and an "mm-hm" over "The build failed on
    /// the linker." went as "yes" to the "Want me to fix it?" after it; a
    /// rule that sent a nod when the reply ended within a second did the
    /// same with any statement's end (review of the same day). A "yeah" in
    /// the middle of an explanation is a nod: dropped, as before.
    static func nodAnswers(over: (number: Int, text: String)?, lastPiece: Int, userGoingOn: Bool) -> Bool {
        guard let over, !userGoingOn else { return false }
        return over.number == lastPiece && asks(over.text)
    }

    /// Whether `piece` asks something: it ends in a question mark, before
    /// any closing quote or bracket.
    static func asks(_ piece: String) -> Bool {
        let end = piece.trimmingCharacters(in: .whitespacesAndNewlines).reversed().drop { closers.contains($0) }
        return end.first == "?" || end.first == "\u{FF1F}"
    }

    /// Whether `text`, heard over a reply, takes the turn back from it. Over
    /// a reply being heard (`replyHeard`), only words that take a turn: "yes"
    /// is listening. Over one held or still being thought of, none of it has
    /// been heard, so any words do: "yes" then answers what was said before
    /// (a question, with a session update told as the user answers it), and
    /// taken for a backchannel it was never sent (2026-12-11).
    static func takesTurnBack(_ text: String, replyHeard: Bool) -> Bool {
        replyHeard ? takesTurn(text) : !words(text).isEmpty
    }

    /// The words of `text`, lowercased, without punctuation.
    /// The typographic apostrophe is folded to the plain one first, as
    /// `wakeWords` does: neither recogniser wrote it in the day's replays
    /// (2026-12-12, both Apple ones), but the voice's own text, which the
    /// echo test reads through this, may have it, and "it\u{2019}s" was "it"
    /// and "s".
    static func words(_ text: String) -> [String] {
        text.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .components(separatedBy: CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "'-")).inverted)
            .filter { !$0.isEmpty }
    }

    /// Whether `heard` is the voice's own words coming back through the
    /// microphone: most of what was heard is in what the voice has `said`.
    /// Echo cancellation leaves a little of the voice in the microphone, and
    /// speech recognition makes words of it; taken for the user's, they ended
    /// the voice's own reply and it answered itself. The user's own words
    /// rarely come mostly from what the voice just said; "stop" or "wait"
    /// don't.
    static func isEcho(_ heard: String, of said: String) -> Bool {
        let heardWords = words(heard)
        guard !heardWords.isEmpty else { return false }
        let saidWords = Set(words(said))
        guard !saidWords.isEmpty else { return false }
        let echoed = heardWords.filter { saidWords.contains($0) }.count
        return Double(echoed) >= Double(heardWords.count) * 0.6
    }

    /// Words a sentence goes on after: a turn that ends on one of them is
    /// a pause for thought, not the end, whatever the punctuation
    /// recognition put after it ("we could." is as unfinished as "we
    /// could").
    ///
    /// The second group (2026-12-12): English modals, a few more
    /// prepositions and conjunctions, "I" and "we", the contractions that
    /// open a clause, and Dutch words that can't close one. In the owner's
    /// fifth call "...we could." went through as finished while Smart Turn
    /// heard it unfinished (p 0.008), so it wasn't held. Over the six
    /// recordings of that day (77 turns with words, replayed) the group
    /// newly calls 2 turn ends unfinished, both really unfinished ("...we
    /// could." and "...from the uh, I..."), and the model called both
    /// incomplete, so both are now held. Dutch modals stay out: a Dutch
    /// sentence often ends on one ("dat kan", "dat zou kunnen"). The cost
    /// is an English answer cut short to its modal ("yes, I can"): the
    /// long pause, 0.8 s more, and held only if the model also hears it
    /// unfinished.
    private static let continuing: Set<String> = [
        "and", "but", "so", "or", "because", "then", "the", "a", "an", "to", "of", "for",
        "with", "in", "on", "at", "from", "that", "which", "if", "is", "are", "was", "my",
        "your", "this", "um", "uh", "uhm", "like", "maybe", "also", "en", "maar", "dus",
        "de", "het", "een", "van", "met", "dat", "die", "eh", "ehm",

        "could", "would", "should", "can", "will", "must", "might", "may", "shall", "about",
        "into", "by", "as", "than", "without", "between", "onto", "when", "while", "although",
        "unless", "until", "whether", "nor", "cause", "i", "we", "i'm", "we're", "it's",
        "that's", "there's", "they're", "you're", "let's", "gonna", "wanna", "ik", "wij",
        "te", "omdat", "want", "zodat", "als", "toen",
    ]

    /// Of `continuing`, the words a sentence truly can't stop on: an
    /// article or a possessive, "to", a conjunction that needs its clause,
    /// a modal or "was" with nothing after, "I" and "we", a contraction
    /// that opens a clause, a thinking sound. Only these hold a turn for
    /// the user to go on (`smartTurnHold`, `endsMidSentence`).
    ///
    /// Left out, though a turn on them still gets the long pause: the ways
    /// people hand a turn over sounding unfinished ("so", "but", "or",
    /// "then", "like", "maybe", "also", "maar", "dus", "of"), and words a
    /// finished sentence ends on often ("that", "this", "which", "het",
    /// "dat", "die", a preposition left at the end: "where it comes
    /// from", "what do you mean by that"). In the owner's call of
    /// 2026-12-12 at 21:22 every hold the owner had to talk again to end,
    /// or that ran its 12 s, ended on one of those ("I guess so", "when I
    /// say so", "where it comes from", "what do you mean by that?"), while
    /// over the day's recordings every hold that the user went on from by
    /// themselves ended on one of these, a comma, or fillers alone.
    private static let cannotEnd: Set<String> = [
        "and", "because", "the", "a", "an", "to", "if", "is", "are", "was", "my", "your",
        "um", "uh", "uhm", "eh", "ehm", "en", "de", "een", "van", "met",
        "could", "would", "should", "can", "will", "must", "might", "may", "shall", "than",
        "although", "unless", "until", "whether", "nor", "cause", "i", "we", "i'm", "we're",
        "it's", "that's", "there's", "they're", "you're", "let's", "gonna", "wanna", "ik",
        "wij", "te", "omdat", "want", "zodat", "als", "toen",
    ]

    /// Dutch verbs "ik" closes a hand-over with: "denk ik", "vind ik".
    private static let closingVerbsBeforeIk: Set<String> = ["denk", "vind", "weet", "geloof", "hoop", "zeg", "bedoel"]

    /// Whether `turn` stops where a sentence can't: on a word of
    /// `cannotEnd`, after "and then" ("en dan"), or on a comma not after a
    /// hand-over ("I guess so," is over). What a hold goes by, with Smart
    /// Turn hearing it incomplete: "so" or "I guess" at the end is the
    /// user handing the turn over, and the turn ends at the word rule's
    /// pause, 1.5 s for "so", without the note that they trailed off.
    static func endsMidSentence(_ turn: String) -> Bool {
        let trimmed = turn.trimmingCharacters(in: .whitespacesAndNewlines)
        let heard = words(trimmed)
        guard let last = heard.last else { return false }
        let before = heard.count > 1 ? heard[heard.count - 2] : ""
        if last == "ik", closingVerbsBeforeIk.contains(before) { return false }
        if ["then", "dan"].contains(last), ["and", "en"].contains(before) { return true }
        if cannotEnd.contains(last) { return true }
        return trimmed.hasSuffix(",") && !continuing.contains(last)
    }

    // MARK: - Giving way

    /// How loud the voice plays while a sound over it is judged: a fifth
    /// (-14 dB). It gives way at once, and a cough costs a dip rather than
    /// a gap (`VoiceSpeaker.duck`).
    static let duckedVolume: Float = 0.2

    /// How long the gate must stay open after the voice ducked for it to
    /// pause as well: someone talking, not a cough. The gate opens about
    /// 0.1 s into a sound and shuts 0.25 s after it, so a cough or a knock
    /// of up to about a third of a second only dips the voice; a sentence
    /// pauses it about 0.6 s after it began, if its words haven't stopped
    /// the voice by then.
    static let duckBeforePause: TimeInterval = 0.5

    /// How long words that take the turn may stand as a guess over a voice
    /// that gave way (ducked or paused) before they stop it anyway, from
    /// the first such guess. Until then only a final stops it, and a final
    /// that withdraws them, or turns out to be echo, lets the reply play
    /// on: twice on 2026-12-13, on the Mac's speakers, a one-word guess
    /// stopped a reply for good and its final then had no words. The
    /// turn's end waits for its final over such a voice too
    /// (`VoiceListener.waitsForFinal`, at most `recognitionLag`), so this
    /// is for someone who goes on talking: of that day's 42 stops over the
    /// voice, 23 saw no final before their turn ended, 1.4 to 27 s later,
    /// and the card shows nothing of their words until the stop. Both
    /// cut-offs would have been settled within 3 s of their guess (the
    /// turn's end asking for the final, an echo drop); a person talking
    /// for 4 s is taken as one. The same as a sound's `giveUpAfter`.
    static let guessWaitsForFinal: TimeInterval = 4

    /// How long a fade to silence takes before the player is paused. The
    /// mixer fades every volume change itself, at a fixed pace: 1 to 0.2 in
    /// about 20 ms and 0 to 1 in about 25 ms, measured 2026-12-11 on an
    /// engine with a player only, rendering 5 to 100 ms at a time, with no
    /// step between two samples larger than the voice's own. Paused at full
    /// volume, the sound stopped mid-swing: a jump of 0.3 to 0.6 of full
    /// scale between two samples, a click.
    static let fadeToPause: TimeInterval = 0.03

    /// How often a sound over the voice (or over a held reply) is looked at
    /// again while the gate is open, since nothing says when it shuts.
    static let bargeInPoll: TimeInterval = 0.3

    /// When to look again at a sound over the voice or a held reply
    /// (`VoiceCall.confirmBargeIn`): with the gate shut, when words for it
    /// can no longer come (`wordsMayComeIn`, the rest of `recognitionLag`
    /// after its close), as words that do come stop the voice by
    /// themselves; with it open, in `bargeInPoll`. The first look used to be
    /// a fixed 0.8 s, set before recognition's lag was measured, and then
    /// every 0.3 s, so a cough held the voice down up to 0.3 s past the
    /// moment its words could have come.
    static func nextBargeInLook(wordsMayComeIn: TimeInterval?) -> TimeInterval {
        guard let wordsMayComeIn else { return bargeInPoll }
        return max(0.05, wordsMayComeIn)
    }

    /// Words a short turn needs one of to stop the voice without the gate
    /// (`ungatedStop`), in English and Dutch.
    private static let stopWords: Set<String> = [
        "stop", "wait", "no", "nope", "hold", "hang", "pause", "cancel", "enough", "quiet", "sorry",
        "nee", "wacht", "stil", "ho", "hou", "houd", "genoeg",
    ]

    /// Words recognition makes of a stop word's sound, or the voice of it,
    /// that aren't a form of it: what the voice said that could come back
    /// as the stop word (`saidLike`).
    private static let soundAlikes: [String: Set<String>] = [
        "quiet": ["quite", "quit"],
        "no": ["know", "knew", "known", "now"],
        "nope": ["know", "nobe"],
        "wait": ["weight", "weighed", "way", "weigh"],
        "hold": ["whole", "hole", "holed", "old"],
        "pause": ["paws", "pose", "pours"],
        "stop": ["stomp", "stock"],
        "cancel": ["council", "counsel"],
        "hang": ["hung"],
        "enough": ["stuff"],
        "sorry": ["sore", "sari"],
        "nee": ["nay", "neigh"],
        "wacht": ["wat", "want"],
        "stil": ["still", "steel"],
        "ho": ["oh", "hoe"],
    ]

    /// Other words that are the same stop word: "no" and "nope", and the
    /// forms no ending makes ("held").
    private static let stopPairs: [String: Set<String>] = [
        "no": ["nope"],
        "nope": ["no"],
        "hold": ["held"],
        "wacht": ["wachten", "wachtte"],
        "stop": ["stoppen", "stopte"],
    ]

    /// Whether the voice saying `said` could come back as the stop word
    /// `stop`: the word itself, a form of it ("stops", "stopped",
    /// "holding", "cancelled", "paused"), its pair ("nope" for "no"), or a
    /// word that sounds like it ("quite", "know", "weight", "whole"). The
    /// shared count of `ungatedStop`, for stop words: compared as they
    /// were written, "stop" over "it stopped" was a stop word the voice
    /// never said. Only those: matched as a beginning either way, "not",
    /// "nothing", "note" and "north" were "no", "can" was "cancel", "so"
    /// "sorry" and "en" "enough", and a real stop was taken for echo
    /// (2026-12-12).
    static func saidLike(_ stop: String, _ said: String) -> Bool {
        if said == stop || forms(of: stop).contains(said) { return true }
        if stopPairs[stop]?.contains(said) ?? false { return true }
        return soundAlikes[stop]?.contains(said) ?? false
    }

    /// A word with "s", "ed" and "ing": as written ("holds", "holding"),
    /// with its last letter doubled ("stopped", "cancelled") or its "e"
    /// dropped ("paused", "pausing").
    private static func forms(of word: String) -> Set<String> {
        if word.hasSuffix("e") { return [word + "s", word + "d", word.dropLast() + "ing"] }
        let doubled = word + String(word.suffix(1))
        return Set([word, doubled].flatMap { stem in ["s", "ed", "ing"].map { stem + $0 } })
    }

    /// Whether `text` has a word that stops the voice without the gate
    /// (`ungatedStop`), for the log of words dropped as echo.
    static func hasStopWord(_ text: String) -> Bool {
        words(text).contains(where: stopWords.contains)
    }

    /// Words that ask the voice to stop, in English and Dutch, as one word
    /// or two ("hold on", "hang on"), or the name: what a guess heard with
    /// the gate shut must hold to stop the voice before its final
    /// (`ungatedStop`). Fewer than `stopWords`: "sorry", "quiet", "pause"
    /// or "cancel" in a guess wait for the final.
    private static let askingWords: Set<String> = ["stop", "wait", "no", "nope", "wacht", "nee", "ho"]
    /// "Hou op" as "hold on": Dutch for stop it.
    private static let askingPairs = [["hold", "on"], ["hang", "on"], ["hou", "op"], ["houd", "op"]]

    /// Whether `heard` asks the voice to stop (`askingWords`, `askingPairs`,
    /// or the name as `bareNames` spells it).
    static func asksToStop(_ heard: [String]) -> Bool {
        if heard.contains(where: { askingWords.contains($0) || bareNames.contains($0) }) { return true }
        return zip(heard, heard.dropFirst()).contains { pair in askingPairs.contains([pair.0, pair.1]) }
    }

    /// Why words heard over the voice with the gate shut do or don't stop
    /// it (`ungatedStop`): fixed words for the log.
    enum UngatedStop: String {
        case stops
        /// No words, or a backchannel ("yeah", "okay"): not a turn.
        case backchannel
        /// One or two words, none of them a word that stops ("stop", "no",
        /// "wait"): one misheard word of the voice's echo would do the same.
        case short
        /// Too many of the words are in what the voice said lately.
        case shared
        /// Two words in a row that the voice said in a row: a fragment of
        /// its echo.
        case fragment
        /// A guess that would stop it, without a word that asks for that
        /// (`asksToStop`): it waits for its final, or for the gate.
        case guess
    }

    /// Whether words heard over the voice while the gate is shut stop it.
    /// The gate needs -32 dBFS over the voice, to keep its echo out, so a
    /// user speaking under that was acted on only when their turn ended,
    /// and a quiet "no, stop" in the cancel window before a send came after
    /// the send. Words that passed the echo test (`isEcho`) already, so this
    /// asks more, as the gate isn't there to say the sound was the user's:
    /// they take a turn; one or two words have a word that stops in them
    /// and nothing the voice said lately; longer ones share at most a third
    /// of their words with it, and no two in a row with two it said in a
    /// row. Echo misheard is mostly the voice's own words, a few changed,
    /// and those fail; the cost is a real "no, don't run the tests" that
    /// shares "run the tests" with what it said, which waits for the gate
    /// or the turn's end, where it is kept (`ungatedTurnIsEcho`).
    ///
    /// `final`: whether these words are a stretch's final, or a guess. A
    /// guess stops the voice only when it asks for that (`asksToStop`:
    /// "stop", "wait", "no", "hold on", the name); any other waits for its
    /// final, still there, or for the gate (`guess`). In the owner's call
    /// of 2026-12-12 a guess of two words with the gate shut stopped a
    /// reply, and its final had none: someone else talking in the room,
    /// most likely. A quiet "no, stop" over an announcement, what this was
    /// made for, still stops at its first guess.
    static func ungatedStop(_ heard: String, said: String, final: Bool = true) -> UngatedStop {
        let heardWords = words(heard)
        guard takesTurn(heard) else { return .backchannel }
        let saidWords = words(said)
        let saidSet = Set(saidWords)
        // A stop word counts as said when anything the voice said could
        // come back as it (`saidLike`).
        let shared = heardWords.filter { word in
            saidSet.contains(word) || (stopWords.contains(word) && saidSet.contains { saidLike(word, $0) })
        }.count
        let verdict: UngatedStop
        if heardWords.count <= 2 {
            if !heardWords.contains(where: stopWords.contains) {
                verdict = .short
            } else {
                verdict = shared == 0 ? .stops : .shared
            }
        } else if shared * 3 > heardWords.count {
            verdict = .shared
        } else {
            let pairs = Set(zip(saidWords, saidWords.dropFirst()).map { "\($0) \($1)" })
            let fragment = zip(heardWords, heardWords.dropFirst()).contains { pairs.contains("\($0) \($1)") }
            verdict = fragment ? .fragment : .stops
        }
        guard verdict == .stops, !final, !asksToStop(heardWords) else { return verdict }
        return .guess
    }

    /// Whether a turn whose sound never opened the gate, ended over the
    /// voice's reply (`VoiceSpeaker.isInReply`, a tool's gap included),
    /// is taken for the voice's echo: its words, judged whole, wouldn't
    /// have stopped the voice as they came (`ungatedStop`: short, shared,
    /// a fragment). What can't stop the voice can't take the turn at its
    /// end either. A backchannel isn't: it is kept as a nod, as before.
    ///
    /// In the owner's call on a Studio Display (2026-12-16, 13:39) a
    /// guess of two words that weren't in what the voice said, its echo
    /// misheard, came with the gate shut; the voice carried on (`short`),
    /// and 1.4 s later the turn ended on that guess, before the final
    /// came, stopped the reply and refused the tool it waited to run. The
    /// final, 2.3 s after, was the voice's own words and was dropped as
    /// echo, too late.
    static func ungatedTurnIsEcho(_ turn: String, said: String) -> Bool {
        switch ungatedStop(turn, said: said) {
        case .short: true
        // Three words or more that ask the voice to stop are the user's,
        // however many it said too: a quiet "no, don't run the tests" over
        // "I'll run the tests now" (review of 8005b43b). The quiet-level
        // rule spares them the same way (`quietEchoUnderTheUser`). One or
        // two words it said lately stay echo: "no" and "wait" are its words
        // too.
        case .shared, .fragment: !asksToStop(words(turn))
        case .stops, .backchannel, .guess: false
        }
    }

    /// Whether a turn's words began while the voice could be heard: their
    /// start in the fed audio (`VoiceListener`'s `turnStart`, the earliest
    /// start of the results they came from) before where the voice last
    /// went quiet, or the voice still plays. A turn that never opened the
    /// gate and began so is judged as over the reply
    /// (`ungatedTurnIsEcho`) even when it ends after the reply did.
    ///
    /// In the owner's call on a Studio Display (2026-12-16, 14:05:17 and
    /// 14:07:22) the voice's echo, with the gate shut, made a turn whose
    /// words began at 254.59 s and 383.63 s, the voice went quiet at
    /// 260.17 s and 385.21 s, and the turn ended 1.2 s after the reply
    /// did: not over the reply any more, so its echo went to the mind as
    /// the user's turn. The voice answered the first; the mind answered
    /// the second with silence, and the user's next words took that back.
    ///
    /// No earlier bound: the voice also goes quiet for a moment when its
    /// player runs dry inside a piece, so where it last began to play can
    /// be after the echo's words began. Words begun before the reply
    /// that never opened the gate and run on past its end would count too,
    /// which a turn ending on a pause doesn't do.
    static func turnBeganOverVoice(wordsStart: Double?, voiceAudible: Bool, voiceWentQuietAt: Double?) -> Bool {
        guard let wordsStart, wordsStart.isFinite else { return false }
        if voiceAudible { return true }
        guard let quiet = voiceWentQuietAt else { return false }
        return wordsStart < quiet
    }

    /// Whether words heard with the gate shut over the voice's reply (or a
    /// turn of them begun over it) are taken for its echo by how quiet
    /// they were: their loudest 20 ms window, judged as faint words are
    /// (`Levels.around` from `UserLevel.wordsSlack` before them to
    /// `wordsSlackAfter` after), `UserLevel.margin` or more under the
    /// user's level. Nothing before the user's level is known, and never
    /// words that ask the voice to stop (`asksToStop`): a quiet "wait"
    /// still stops it. The callers hold the rest: the gate never opened,
    /// and the voice was playing a reply (`VoiceCall.wordsArrived`,
    /// `VoiceCall.turnEnded`). The voice's echo only makes the windows
    /// louder, so it keeps more, never less.
    ///
    /// In the owner's call on a Studio Display (2026-12-16, 14:05:43) a
    /// garbled turn of nine words, the voice's echo misheard, came with
    /// the gate shut while the voice played, its peak -39 dBFS, the
    /// user's level -15. The words passed the text test (`ungatedStop`
    /// said `stops`: three words or more, few shared, no fragment), the
    /// turn interrupted the reply and the mind answered it. Every echo
    /// hiccup of that call peaked at -32 to -40 dBFS; the user's own turns
    /// at -11 to -18. The cost: a whispered aside that far under the
    /// user's level can't cut into a reply unless it says "wait" or
    /// "stop".
    static func quietEchoUnderTheUser(peak: Float, userLevel: Float?, asksToStop: Bool) -> Bool {
        guard let userLevel, !asksToStop else { return false }
        return peak <= userLevel - UserLevel.margin
    }

    // MARK: - The wake phrase

    /// What resumes a paused call (the card's pause, the `pause_call` tool),
    /// as the user would say
    /// it, besides the name after a greeting (`wakeGreetings`,
    /// `soundsLikeTheName`) or alone (`bareNames`). "Wortel" is easily
    /// misheard, so it isn't the only one.
    /// In Dutch too: "word wakker" (which dictation wrote "wordt wakker"),
    /// "ben je er", "ben je daar", "ik ben terug": none of them woke a call
    /// when Dutch dictation heard them on 2026-12-12
    /// (`scripts/replay-voice-turns.sh --rules`, generated speech).
    static let wakePhrases = ["wake up", "are you there", "hey wortel", "wortel wake up", "i'm back", "im back",
                              "word wakker", "wordt wakker", "wakker worden", "ben je er", "ben je daar", "ik ben terug"]
    /// "Hey" and the like, before the name, accents taken off ("hé" is
    /// "he"), and the two-word ones (`wakeGreetingPairs`). With what
    /// recognition may make of "hey" ("hay", "hei", "he", "eh", "a", "ay"):
    /// in the owner's call of 2026-12-12 a "hey Claude" heard asleep (as a
    /// pause was called then), misheard, left it asleep.
    static let wakeGreetings: Set<String> = [
        "hey", "hi", "hello", "okay", "ok", "oke", "he", "hee", "hoi", "hallo", "hay", "hei", "hej", "yo", "eh", "a", "ay",
    ]
    static let wakeGreetingPairs = [["hey", "there"], ["excuse", "me"]]
    /// The name alone, spelled as the name: the near-misses ("cloud",
    /// "claw", "clawed", "clod") are ordinary words, and wake only after a
    /// greeting.
    static let bareNames: Set<String> = ["claude", "claud", "klaud", "klaude"]

    /// The vowels and endings of `soundsLikeTheName`, longest first.
    private static let nameVowels = ["au", "aw", "ou", "ow", "oa", "a", "o", "y"]
    private static let nameEndings: Set<String> = ["", "d", "de", "des", "ds", "ed", "t", "te", "th", "dy"]

    /// Whether a word after a greeting is the name as recognition may write
    /// it, said in English or with a Dutch accent: "c", "k" or "g", then
    /// "l", then a vowel ("a", "au", "aw", "o", "ou", "ow", "oa", "y"), then
    /// nothing or "d", "de", "des", "ds", "ed", "t", "te", "th", "dy", a
    /// possessive "'s" taken off first. So "claude", "claud", "clawd",
    /// "clawed", "claw", "cloud", "clout", "clod", "clot", "cloth",
    /// "clyde", "klaut", "glowed". A list missed the next mishearing each
    /// time ("hey cloud", "hey Claud", 2026-12-12). "Glad" fits and is an
    /// ordinary word after "okay" or "hey", so it is left out.
    static func soundsLikeTheName(_ word: String) -> Bool {
        var word = Substring(word)
        if word.hasSuffix("'s") { word = word.dropLast(2) }
        guard word != "glad", let first = word.first, "ckg".contains(first), word.dropFirst().first == "l" else { return false }
        let rest = word.dropFirst(2)
        return nameVowels.contains { vowel in rest.hasPrefix(vowel) && nameEndings.contains(String(rest.dropFirst(vowel.count))) }
    }
    /// The session's agent a paused call answers to as well, by name after
    /// a greeting, never alone (the owner, 2026-12-13): "Hey Pi" in a Pi
    /// session, "Hey Codex" in a Codex one. "Hey Claude" wakes it in every
    /// session: the voice is Claude. Each name with what the recognisers a
    /// call uses wrote for it, measured, not guessed (`wakeAgentSpellings`).
    static let wakeAgents: [String: String] = ["pi": "Pi", "codex": "Codex", "opencode": "OpenCode", "gemini": "Gemini"]

    /// The agent's name as the recognisers wrote it after "hey", "hi",
    /// "okay", "hé", "hoi" and "oké": generated speech (`say`, six English
    /// and two Dutch voices) through Apple's speech and dictation,
    /// Nemotron and Parakeet (`scripts/replay-voice-turns.sh --results`,
    /// 2026-12-13). Pi came back "pie", "pi", "p", "pai", "pae", and from
    /// the Dutch voices "piet" and "pete"; Codex "codex", "kodex", "codix",
    /// "codics", "cordex", "codec", "codecs", "kodak", "kobe", "dex".
    /// Left out on purpose, though heard: people's names, "piet", "pete"
    /// and "kobe" ("hoi Piet" in the room; one voice made each, review of
    /// 50838412), "bye", "by", "buddy" (dictation
    /// wrote "okay Pi" as "OK bye", and "okay bye" came back "okay buddy",
    /// a goodbye either way), "b" ("hey, by the way" came back "hey, B"),
    /// "pay" (said alone, it came back "okay. pay."), "pa" (Dutch for dad),
    /// "party", "paris", "code" and "co" ("okay, code looks fine"), and the
    /// two-word ones ("code x", "called x").
    ///
    /// OpenCode's are its name as it is written, one word or two
    /// ("opencode", "open code"), and Gemini's "gemini", not measured
    /// (2026-12-14): a spelling a
    /// recogniser makes of it wakes nothing until it is, and "Hey Claude"
    /// still does. A spelling of two words is matched word for word.
    static let wakeAgentSpellings: [String: Set<String>] = [
        "pi": ["pi", "pie", "p", "pai", "pae"],
        "codex": ["codex", "kodex", "codix", "codics", "cordex", "codec", "codecs", "kodak", "dex"],
        "opencode": ["opencode", "open code"],
        "gemini": ["gemini"],
    ]

    /// The greetings an agent's name may follow: `wakeGreetings` without
    /// the ones that are an ordinary word before it ("a pie", "a codex"),
    /// and with what the recognisers made of "hi" and "hoi" before it
    /// ("high codex" six times, "hooi codex", "voy p").
    private static let wakeAgentGreetings = wakeGreetings.subtracting(["a", "eh", "ay"])
        .union(["high", "hooi", "voi", "voy"])

    /// A greeting and the agent's name written as one word ("Okepi",
    /// "Hipi", "Heekodex": Nemotron and Parakeet, 2026-12-13): the name's
    /// part at least two letters, so "hip" is never "hi P".
    private static func greetsAgent(_ word: String, _ spellings: Set<String>) -> Bool {
        wakeAgentGreetings.contains { greeting in
            word.hasPrefix(greeting) && word.count - greeting.count >= 2
                && spellings.contains(String(word.dropFirst(greeting.count)))
        }
    }

    /// The agent's name as the card says it, for a Pi, Codex, OpenCode or Gemini CLI session; nil
    /// for any other, whose wake phrase is Claude's alone.
    static func wakeAgentName(_ agent: String?) -> String? {
        agent.flatMap { wakeAgents[$0] }
    }

    /// The wake phrase the card names (`quietStatus`, `pausedHint`, the
    /// title bar): "Hey Pi" in a Pi session, "Hey Claude" elsewhere.
    static func wakeCall(agent: String?) -> String {
        "Hey \(wakeAgentName(agent) ?? "Claude")"
    }

    /// The wake phrase as the mind is told it, in words to say: "hey Pi or
    /// hey Claude" in a Pi session, "hey Claude" elsewhere.
    static func wakeSaid(agent: String?) -> String {
        wakeAgentName(agent).map { "hey \($0) or hey Claude" } ?? "hey Claude"
    }

    /// Sounds a turn may open with before the wake phrase ("uh, hey
    /// Claude", "okay, wake up", "yeah, I'm back"), at most two of them.
    private static let wakeLeadIns: Set<String> = [
        "um", "uh", "uhm", "eh", "ehm", "oh", "ah", "so", "well", "okay", "ok", "oke", "hey", "hi", "hello", "hoi",
        "hallo", "he", "nou", "hmm", "hm", "mm", "mmm", "yeah", "yes", "alright", "right", "ja",
    ]

    /// Whether a turn heard while paused has the wake phrase, and if so what
    /// was said after the wake phrase (empty when nothing was): nil when it
    /// doesn't wake it. After at most two sounds like "uh":
    /// - a greeting and the name ("hey Claude", "hé Claude", "excuse me
    ///   Claude"), or a wake phrase ("wake up", "are you there", "I'm
    ///   back"), opening the turn, a later sentence in it (after
    ///   recognition's full stop, question or exclamation mark), or one of
    ///   its later `stretches` (recognition's results, split where the
    ///   speaker paused: late words of a turn ignored before can be in
    ///   front);
    /// - the name alone (`bareNames`) only opening the turn, and only when
    ///   nothing follows, a wake phrase follows ("Claude, wake up"), or it
    ///   is said to someone: a comma, question or exclamation mark after it
    ///   ("Claude, what's the status"), or a pause (its stretch is the name
    ///   alone).
    /// "Claude Code" is never the name. A wake phrase right after the name
    /// is part of the wake ("Claude, wake up" resumes the call, nothing more).
    ///
    /// Found anywhere, "I told Claude to wake up the server" woke the call
    /// (2026-12-12); only at the turn's start, "Claude, wake up" and "yeah,
    /// hey Claude" didn't. Loosened to the name alone at any start, the
    /// owner talking about the tool ("Claude's done", "Yeah, Claude Code is
    /// slow", "I asked it. Claude said the tests pass.") and ordinary words
    /// ("Cloud storage is cheap") woke it, and a call woken by mistake
    /// listens to the room and may act (review of 2026-12-12). A false
    /// wake costs more than a phrase said again, so this is the cautious
    /// side: "Claude what's the status" said in one breath, with no comma
    /// from recognition, stays paused.
    ///
    /// `agent`: the session's (`Session.runningAgent`). In a Pi, Codex,
    /// OpenCode or Gemini CLI session its name after a greeting wakes the call too
    /// (`wakeAgentSpellings`), never alone.
    static func afterWake(_ turn: String, stretches: [String] = [], agent: String? = nil) -> String? {
        // The name alone with a pause after it: its stretch has nothing
        // else but sounds before it.
        let pausedAfterName = stretches.count > 1 && stretches.first.map { first in
            let words = wakeWords(first)
            guard let name = words.last, bareNames.contains(name) else { return false }
            return words.dropLast().count <= 2 && words.dropLast().allSatisfy(wakeLeadIns.contains)
        } == true
        let spellings = agent.flatMap { wakeAgentSpellings[$0] } ?? []
        if let after = wakeAt(turn, turnStart: true, pausedAfterName: pausedAfterName, agent: spellings) { return after }
        var candidates: [String] = []
        // Every sentence after the first, to the turn's end.
        var rest = Substring(turn)
        while let stop = rest.firstIndex(where: { ".?!".contains($0) }) {
            rest = rest[rest.index(after: stop)...]
            if rest.contains(where: \.isLetter) { candidates.append(String(rest)) }
        }
        // Every stretch after the first, with the ones after it.
        for index in stretches.indices.dropFirst() {
            candidates.append(stretches[index...].joined(separator: " "))
        }
        for candidate in candidates {
            if let after = wakeAt(candidate, turnStart: false, pausedAfterName: false, agent: spellings) { return after }
        }
        return nil
    }

    /// The words `afterWake` matches: lowercased, accents and punctuation
    /// off, the curly apostrophe made straight.
    private static func wakeWords(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted)
            .filter { !$0.isEmpty }
    }

    /// Where each of `wakeWords(text)` ends in `text`: the same runs of
    /// letters and apostrophes (a mark on a letter stays with it), or nil
    /// if they don't come to `count`, so the rest is never cut in the
    /// wrong place.
    private static func wakeWordEnds(_ text: String, count: Int) -> [String.Index]? {
        let inWord = CharacterSet.letters.union(.nonBaseCharacters).union(CharacterSet(charactersIn: "'\u{2019}"))
        var ends: [String.Index] = []
        var within = false
        let scalars = text.unicodeScalars
        for index in scalars.indices {
            let wordy = inWord.contains(scalars[index])
            if within, !wordy { ends.append(index) }
            within = wordy
        }
        if within { ends.append(scalars.endIndex) }
        return ends.count == count ? ends : nil
    }

    /// `afterWake` for a phrase that opens `text`.
    private static func wakeAt(_ text: String, turnStart: Bool, pausedAfterName: Bool, agent: Set<String>) -> String? {
        let spoken = wakeWords(text)
        let original = text.split(whereSeparator: \.isWhitespace)
        let aligned = original.count == spoken.count
        let ends = wakeWordEnds(text, count: spoken.count)
        let phrases = wakePhrases.map { $0.split(separator: " ").map(String.init) }
        func phrase(at index: Int) -> Int? {
            phrases.first { index + $0.count <= spoken.count && Array(spoken[index..<index + $0.count]) == $0 }?.count
        }
        /// The name at `index`, not "Claude Code": after a greeting
        /// anything that sounds like it (`soundsLikeTheName`), alone only
        /// the name as it is spelled (`bareNames`).
        func name(at index: Int, greeted: Bool) -> Bool {
            guard index < spoken.count else { return false }
            let word = spoken[index]
            let named = greeted ? soundsLikeTheName(word) : bareNames.contains(word)
            return named && (index + 1 >= spoken.count || spoken[index + 1] != "code")
        }
        /// The session's agent by name at `index`, its words counted (a
        /// spelling may be two, "open code"), after a one-word greeting
        /// that isn't an ordinary word before it (`wakeAgentGreetings`):
        /// not after "hey there" or "excuse me", which a sentence goes on
        /// from.
        let agentWords = agent.map { $0.split(separator: " ").map(String.init) }.sorted { $0.count > $1.count }
        func agentName(at index: Int, greetingAt start: Int) -> Int? {
            guard index - start == 1, start < spoken.count, wakeAgentGreetings.contains(spoken[start]),
                  let words = agentWords.first(where: { index + $0.count <= spoken.count && Array(spoken[index..<index + $0.count]) == $0 })
            else { return nil }
            return words.count
        }
        /// A greeting only the agent's name may follow (`wakeAgentGreetings`).
        func agentGreeting(at index: Int) -> Bool {
            index < spoken.count && !agent.isEmpty && wakeAgentGreetings.contains(spoken[index])
        }
        func greeting(at index: Int) -> Int? {
            if let pair = wakeGreetingPairs.first(where: { index + 2 <= spoken.count && Array(spoken[index..<index + 2]) == $0 }) {
                return pair.count
            }
            return index < spoken.count && wakeGreetings.contains(spoken[index]) ? 1 : nil
        }
        for start in 0...min(2, spoken.count) {
            if start > 0, !wakeLeadIns.contains(spoken[start - 1]) { break }
            var length: Int?
            var agentNamed = false
            if let greeted = greeting(at: start), name(at: start + greeted, greeted: true) {
                length = greeted + 1
            } else if let greeted = greeting(at: start), let named = agentName(at: start + greeted, greetingAt: start) {
                length = greeted + named
                agentNamed = true
            } else if agentGreeting(at: start), let named = agentName(at: start + 1, greetingAt: start) {
                // "High codex": a greeting for the agent's name alone.
                length = 1 + named
                agentNamed = true
            } else if start < spoken.count, greetsAgent(spoken[start], agent) {
                length = 1
            } else if let words = phrase(at: start) {
                length = words
            } else if turnStart, name(at: start, greeted: false) {
                // Said to someone, or it isn't the name being called.
                let next = start + 1
                // Marked off: a comma, a question mark or a bang straight
                // after the name.
                let marked: Bool
                if let ends {
                    let scalars = text.unicodeScalars
                    marked = ends[start] < scalars.endIndex && ",?!".unicodeScalars.contains(scalars[ends[start]])
                } else {
                    marked = aligned && original[start].last.map { ",?!".contains($0) } == true
                }
                if next == spoken.count || phrase(at: next) != nil || marked || pausedAfterName { length = 1 }
            }
            guard var length else { continue }
            // "Claude, wake up": the phrase after the name is the wake too.
            if let more = phrase(at: start + length), start + length > 0,
               agentNamed || soundsLikeTheName(spoken[start + length - 1]) || bareNames.contains(spoken[start + length - 1])
                || agent.contains(spoken[start + length - 1]) {
                length += more
            }
            // The rest, as said: cut from the text after the phrase's last
            // word, digits, paths and hyphens kept. `wakeWords` drops those,
            // so lining the words up by whitespace lost them ("what's 2
            // plus 2" came out "what's plus", 2026-12-12 review).
            let after = start + length
            let trim = CharacterSet.punctuationCharacters.union(.whitespaces)
            if let ends {
                return String(text.unicodeScalars[ends[after - 1]...]).trimmingCharacters(in: trim)
            }
            guard aligned else {
                return spoken[after...].joined(separator: " ")
            }
            return original[after...].joined(separator: " ").trimmingCharacters(in: trim)
        }
        return nil
    }

    /// How long after the call paused words that are its pause line's
    /// echo don't resume it (`wakeIsThePauseLine`), when where their
    /// sound began isn't known: the 3 s the echo test keeps what was said
    /// (`VoiceSpeaker.recentlySaid`), and room.
    static let pauseEchoWindow: TimeInterval = 5

    /// How long after the voice went quiet a sound can still be its own:
    /// the tail the echo rule already allows it (`voiceTailGrace`: the
    /// microphone a buffer behind the speaker, and the room's ring), and
    /// the slack recognition's start times are given against the gate
    /// (`openingMargin`). Words whose sound began later are the user's.
    static let pauseEchoTail: TimeInterval = voiceTailGrace + openingMargin

    /// Whether words that would resume the call are its own pause line come
    /// back: mostly words of that line (`isEcho`), whose sound began
    /// (`wordsStart`, the latest result's own start, in the fed audio)
    /// while the voice could be heard or within `pauseEchoTail` of its going
    /// quiet (`voiceQuietAt`, nil while it is audible). A pause reply
    /// whose last sentence opened with the name, guessed in part, failed
    /// the tail test and woke the call (review of 2026-12-12).
    ///
    /// By the clock, for `pauseEchoWindow` after the pause, the owner's
    /// "hey Claude" 3 s after the pause line (a sleep line then), its sound begun 1.2 s after
    /// the voice went quiet, was taken for the line (call of 2026-12-12).
    /// The clock stays only for words with no start, which the listener
    /// always has.
    static func wakeIsThePauseLine(_ words: String, line: String, wordsStart: Double?, voiceQuietAt: Double?,
                                   after: TimeInterval) -> Bool {
        if let wordsStart {
            if let voiceQuietAt, wordsStart >= voiceQuietAt + pauseEchoTail { return false }
        } else if after >= pauseEchoWindow {
            return false
        }
        return isEcho(words, of: line)
    }

    /// The shape of a turn heard paused that didn't resume the call, for the
    /// log: how many words, whether it opens with a greeting
    /// (`wakeGreetings`, after at most two lead-ins), and whether the word
    /// after it sounds like the name (`soundsLikeTheName`). No words of it.
    static func wakeShape(_ turn: String, agent: String? = nil) -> (words: Int, greeting: Bool, nameSecond: Bool) {
        // A spelling of two words ("open code") by its first.
        let spellings = Set((agent.flatMap { wakeAgentSpellings[$0] } ?? []).compactMap { $0.split(separator: " ").first.map(String.init) })
        let spoken = wakeWords(turn)
        var start = 0
        while start < min(2, spoken.count), wakeLeadIns.contains(spoken[start]), !wakeGreetings.contains(spoken[start]) {
            start += 1
        }
        let pair = wakeGreetingPairs.first { start + 2 <= spoken.count && Array(spoken[start..<start + 2]) == $0 }
        let greeted = pair?.count ?? (start < spoken.count && wakeGreetings.contains(spoken[start]) ? 1 : 0)
        let next = start + greeted
        return (spoken.count, greeted > 0,
                greeted > 0 && next < spoken.count && (soundsLikeTheName(spoken[next]) || spellings.contains(spoken[next])))
    }

    // MARK: - Searching the call

    /// One thing said in a call, for `search_this_call`: by the user, by the
    /// voice (as far as it was heard), by Wortel (a session update), or sent
    /// to Claude Code. Kept in memory for the call and gone with it.
    struct CallEntry: Equatable {
        enum Who: Equatable { case user, voice, wortel, sent }
        let at: Date
        let who: Who
        var text: String
    }

    /// The answer to `search_this_call`: the entries that have the most of
    /// the query's words, in the order they were said, each with how long
    /// ago; or, with no query, the latest of the call.
    static func searchCall(_ entries: [CallEntry], for query: String, now: Date, limit: Int = 10) -> String {
        guard !entries.isEmpty else { return "Nothing has been said in this call yet." }
        let terms = Set(words(query.lowercased()).filter { $0.count > 2 && !searchFiller.contains($0) }.map(stem))
        guard !terms.isEmpty else {
            let latest = entries.suffix(limit)
            return "The latest of this call, oldest first:\n" + latest.map { describe($0, now: now, around: nil) }.joined(separator: "\n")
        }
        let scored = entries.enumerated().compactMap { index, entry -> (index: Int, score: Int)? in
            let text = entry.text.lowercased()
            let score = terms.filter { text.contains($0) }.count
            return score > 0 ? (index, score) : nil
        }
        guard !scored.isEmpty else {
            return "Nothing in this call so far mentions \(terms.sorted().joined(separator: ", ")). Earlier calls are not kept, except one this call carried on from."
        }
        let best = scored.sorted { $0.score != $1.score ? $0.score > $1.score : $0.index > $1.index }
            .prefix(limit).map(\.index).sorted()
        let lines = best.map { describe(entries[$0], now: now, around: terms) }
        return "\(best.count) of \(entries.count) things said in this call match, oldest first:\n" + lines.joined(separator: "\n")
    }

    /// A word without its ending, so "hanging" finds "hang up" and
    /// "settings" finds "setting": -ing, -ed, -es, -s, and a doubled last
    /// letter left behind ("stopped" to "stop"). Never shorter than three.
    static func stem(_ word: String) -> String {
        var word = word
        for suffix in ["ing", "ed", "es", "s"] where word.hasSuffix(suffix) && word.count - suffix.count >= 3 {
            word.removeLast(suffix.count)
            break
        }
        if word.count > 3, let last = word.last, word.dropLast().last == last { word.removeLast() }
        return word
    }

    /// Words a question about the call is full of that find nothing.
    private static let searchFiller: Set<String> = [
        "the", "and", "did", "talk", "talked", "about", "said", "say", "says", "mention", "mentioned", "what",
        "was", "were", "you", "your", "this", "that", "call", "earlier", "before", "with", "for", "have",
        "has", "had", "anything", "something", "any", "whether",
    ]

    private static func describe(_ entry: CallEntry, now: Date, around terms: Set<String>?) -> String {
        let ago = max(0, now.timeIntervalSince(entry.at))
        let when = ago < 30 ? "just now" : "\(spokenDuration(ago)) ago"
        let who: String
        switch entry.who {
        case .user: who = "the user said"
        case .voice: who = "you said"
        case .wortel: who = "Wortel told you"
        case .sent: who = "you sent the session's agent"
        }
        return "- \(when), \(who): \(excerpt(entry.text, around: terms))"
    }

    /// A long entry (Claude Code's last message) cut to 400 characters round
    /// the first word searched for.
    private static func excerpt(_ text: String, around terms: Set<String>?) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        guard flat.count > 400 else { return flat }
        let lower = flat.lowercased()
        let hit = terms?.compactMap { lower.range(of: $0)?.lowerBound }.min()
        let offset = hit.map { lower.distance(from: lower.startIndex, to: $0) } ?? 0
        let start = flat.index(flat.startIndex, offsetBy: max(0, min(offset - 150, flat.count - 400)))
        let end = flat.index(start, offsetBy: 400)
        return (start > flat.startIndex ? "\u{2026}" : "") + flat[start..<end] + (end < flat.endIndex ? "\u{2026}" : "")
    }

    /// `text` without its first `count` words: what is left of a guess
    /// once the words a turn already took are left out (`VoiceListener`).
    static func dropping(_ count: Int, wordsFrom text: String) -> String {
        guard count > 0 else { return text }
        return text.split(whereSeparator: \.isWhitespace).dropFirst(count).joined(separator: " ")
    }

    /// `text` without the words a turn already took (`handed`, one for each
    /// of its whitespace-separated words, as `handedWords` gives them): up to
    /// where the last of them is found, near its place, or by count when it
    /// isn't. Recognition revises a stretch as it goes,
    /// now and then making one word of two ("all right" to "alright") or two
    /// of one, and a count alone then took the user's next first word too.
    /// The words a turn took from a guess, for `dropping(handed:from:)`: one
    /// per whitespace-separated word, so they line up with its tokens even
    /// where `words` would make two of one ("foo/bar").
    static func handedWords(_ text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(token)
    }

    private static func token(_ word: Substring) -> String {
        words(String(word)).joined()
    }

    ///
    /// When the last of them isn't found and `text` doesn't begin with the
    /// first of them either, nothing is left out: it isn't the stretch they
    /// came from going on, but new words (`continuation`). Dropped by count,
    /// the first of the user's words were lost (review of 2026-12-11).
    static func dropping(handed: [String], from text: String) -> String {
        guard !handed.isEmpty else { return text }
        let tokens = text.split(whereSeparator: \.isWhitespace)
        guard !tokens.isEmpty else { return "" }
        if let end = lastHanded(handed, in: tokens) {
            return tokens.dropFirst(end + 1).joined(separator: " ")
        }
        guard token(tokens[0]) == handed[0] else { return text }
        return dropping(handed.count, wordsFrom: text)
    }

    /// Where in `tokens` the last of `handed` is, near its place, if it is.
    private static func lastHanded(_ handed: [String], in tokens: [Substring]) -> Int? {
        guard let last = handed.last else { return nil }
        let place = handed.count - 1
        let low = max(0, place - 3), high = min(tokens.count - 1, place + 2)
        guard low <= high else { return nil }
        let nearestFirst = (low...high).sorted { abs($0 - place) < abs($1 - place) }
        return nearestFirst.first { token(tokens[$0]) == last }
    }

    /// Whether a guess of a stretch's start, `text`, goes on from the words
    /// the stretch had (`before`): the last of them is in it near its place
    /// (`continues`); it begins with another word (`new`); or it begins
    /// with the same word and the last isn't found, which a revision and
    /// new words that happen to begin alike ("the tests", then "the build")
    /// both look like (`unsure`). A stretch of one word is never `new`: a
    /// revision of it ("no" heard again as "know") changes its first word
    /// and its last at once.
    enum Continuation: Equatable { case continues, new, unsure }

    static func continuation(of before: [String], in text: String) -> Continuation {
        let tokens = text.split(whereSeparator: \.isWhitespace)
        guard let first = before.first, let head = tokens.first else { return .continues }
        if lastHanded(before, in: tokens) != nil { return .continues }
        return token(head) == first || before.count == 1 ? .unsure : .new
    }

    // MARK: - Muted and paused

    /// The call's two quiets (the owner, 2026-12-13), either, both or
    /// neither. Muted: the microphone alone, the voice talking on (a reply
    /// plays to its end, a new one can start, session news is told), and
    /// nothing said after the press reaching the mind; only a press
    /// unmutes. Paused: the voice stopped mid-sentence, the reply it was
    /// saying kept, and the microphone listening for "Hey Claude" alone.
    /// The raw value is the state's word on the card and in the menu bar,
    /// a pause's before a mute's (`quietLook`).
    enum Quiet: String, Equatable { case muted = "Muted", paused = "Paused" }

    /// The word the card and the menu bar show for the quiet, if any: the
    /// pause's, which says more, when both.
    static func quietLook(muted: Bool, paused: Bool) -> Quiet? {
        paused ? .paused : muted ? .muted : nil
    }

    /// The card's two buttons beside the red pill: the mic, and pause or
    /// play.
    enum QuietButton: Equatable { case mic, pause }

    /// What a press does.
    enum QuietStep: Equatable { case mute, unmute, pause, resume }

    /// Whether a press ends the call at once: only pause, and only while a
    /// call-back's goodbye is owed (`call_back_when_done`), when the call
    /// was about to end and ring back anyway. The goodbye stops and the
    /// call-back stays armed (the owner, 2026-12-13). A mute lets the
    /// goodbye play out: the voice is not the mute's.
    static func pressHangsUpForCallBack(_ step: QuietStep, callBackOwed: Bool) -> Bool {
        callBackOwed && step == .pause
    }

    /// Whether words over a call-back's goodbye come after all of it was
    /// said: nothing of it unsaid, nothing written still to be said. Then
    /// the goodbye played out, and the call hangs up with the call-back
    /// kept, as at its end. Talking over it is for calling it off while it
    /// is still being said (the owner, 2026-12-13: a goodbye said whole,
    /// the mind still busy behind it, was called off by "okay" after it).
    static func goodbyeHeardWhole(unsaid: String, unspoken: String, callBackOwed: Bool) -> Bool {
        callBackOwed && unsaid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && unspoken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// `stay_quiet` called again in the reply that already stayed quiet. Its
    /// first answer told the mind to write nothing more, and a mind took
    /// that as a reason to call it again, 15 times in 13 s (2026-12-13):
    /// this one says what ends the loop.
    static let quietAgain = "You already stayed quiet, and that is done. End your turn now: write nothing and call no tool."

    /// Whether the end of the turn kept at a mute starts hearing again
    /// (`VoiceListener.forgetHeard`): only when the call was unmuted while
    /// it ended and is still unmuted. Muted again meanwhile, it is the
    /// second mute's turn that ends, and forgetting would let go of where
    /// that mute was pressed (2026-12-13 review).
    static func keptTurnEndHearsAgain(unmutedWhileEnding: Bool, mutingNow: Bool) -> Bool {
        unmutedWhileEnding && !mutingNow
    }

    /// What a press of the card's mic or pause does: the mic mutes and
    /// unmutes, pause pauses and resumes. Each is its own switch.
    static func quietStep(_ button: QuietButton, muted: Bool, paused: Bool) -> QuietStep {
        switch button {
        case .mic: muted ? .unmute : .mute
        case .pause: paused ? .resume : .pause
        }
    }

    /// What a mute does with the user's words in hand: a turn begun and not
    /// yet ended. Words said just before pressing mute are kept and
    /// answered (the owner, 2026-12-13: a mute dropped 42 words said while
    /// a pause was waited out). The turn ends at the mute, with no wait for
    /// a pause, a hold or Smart Turn, and goes to the mind as any turn
    /// would, with `mutedTurnNote`; its reply is spoken as any is, the
    /// microphone muted. A mute with no words in hand is as it always was;
    /// a pause drops words whatever their count: it means "not now".
    enum MuteTurn: String { case dropped, answered }

    static func muteTurn(_ step: QuietStep, wordsInHand: Int) -> MuteTurn {
        step == .mute && wordsInHand > 0 ? .answered : .dropped
    }

    /// Told with a turn said with the wake phrase while paused: the reply
    /// that was held is dropped (the mind is told where it was cut, as when
    /// talked over), and this turn is the user's.
    static let resumedNote = "(The user paused the call and just resumed it with this.) "

    /// Told with a turn the user muted the call after: the reply is heard,
    /// but nothing they say until they unmute is, so a question would wait
    /// for an answer that can't come.
    static let mutedTurnNote = "(The user muted the call after saying this: they hear your reply, but you can't hear them until they unmute, so don't ask them anything now.)"

    /// Muted with words in hand: whether a result is past the press of mute
    /// (`cut`, in the fed audio) and so never the call's. It is when its
    /// audio began at the press or after, or when it runs on past the
    /// press: a guess read during the wait for the turn's last words covers
    /// the stretch from its start to then, words said after the press
    /// included, and the final the wait asks for (`finalize(through:)`
    /// at the press) ends at it. `heardSlack` either way, for
    /// recognition's own placing. From the press until the call is
    /// unmuted, paused or muted again (`VoiceListener.forgetHeard`),
    /// whatever arrives when: so nothing said after the press reaches the
    /// mind, in the turn kept or as its late words. A result with no real
    /// time is taken for one past it: it can't be placed before.
    static func pastMute(cut: Double, start: Double, end: Double) -> Bool {
        guard start.isFinite, end.isFinite else { return true }
        return start >= cut - heardSlack || end > cut + heardSlack
    }

    /// The latest a turn ending for a mute is handed on: its wait for
    /// recognition ends by `recognitionLag`, and this is the call's own
    /// promise past it, so the caller always hears back (a change of
    /// device, say, could end the wait without a word).
    static let mutedTurnDeadline: TimeInterval = recognitionLag + 0.5

    /// Whether the turn in hand at a mute is one to answer: words, not only
    /// fillers, and over a reply not a backchannel (`takesTurn`). One that
    /// isn't begins no reply and tells the mind nothing; the call stays
    /// muted (`VoiceCall.keptTurnEnded`).
    static func keptTurnAnswered(_ turn: String, overReply: Bool) -> Bool {
        guard !words(turn).isEmpty, !onlyFillers(turn) else { return false }
        return !overReply || takesTurn(turn)
    }

    /// The titlebar's call button and the menu bar's item: pause, or
    /// resume. A mute is the card's mic alone.
    static func toggleStep(paused: Bool) -> QuietStep { paused ? .resume : .pause }

    /// Lit, on a stronger fill: the mic while muted, pause while paused.
    static func isLit(_ button: QuietButton, muted: Bool, paused: Bool) -> Bool {
        switch button {
        case .mic: muted
        case .pause: paused
        }
    }

    /// The button's tooltip and VoiceOver label: what a press does.
    static func quietButtonLabel(_ button: QuietButton, muted: Bool, paused: Bool) -> String {
        switch quietStep(button, muted: muted, paused: paused) {
        case .mute: "Mute"
        case .unmute: "Unmute"
        case .pause: "Pause"
        case .resume: "Resume"
        }
    }

    /// The button's symbol: the mic struck through while muted, play while
    /// paused (a press resumes). `microphone` is the newer name of `mic`
    /// (SF Symbols, 2024).
    static func quietButtonSymbol(_ button: QuietButton, muted: Bool, paused: Bool) -> String {
        switch button {
        case .mic: muted ? "microphone.slash.fill" : "microphone.fill"
        case .pause: paused ? "play.fill" : "pause.fill"
        }
    }

    /// The row's label while quiet: which, and how to come back. Muted, the
    /// voice talks on and "Hey Claude" unmutes nothing. Paused and muted,
    /// "Hey Claude" isn't heard: only play resumes. `agent`: the session's
    /// (`Session.runningAgent`), whose name the wake phrase is in a Pi or
    /// Codex session (`wakeCall`).
    static func quietStatus(_ quiet: Quiet, muted: Bool = false, agent: String? = nil) -> String {
        switch quiet {
        case .muted: "Muted. You still hear Claude"
        case .paused: muted ? "Paused and muted. Press play to resume" : "Paused. \u{201C}\(wakeCall(agent: agent))\u{201D} resumes"
        }
    }

    /// How a paused call comes back, when talked to without the wake
    /// phrase (`VoiceCallCard.hintPaused`). The label's own is shorter, to
    /// fit beside the buttons at the card's 420 (rendered 2026-12-13).
    static func pausedHint(agent: String? = nil) -> String {
        "Say \u{201C}\(wakeCall(agent: agent))\u{201D} or press play"
    }

    /// The label's tooltip while quiet: what else brings it back, and
    /// whether news waits.
    static func quietDetail(_ quiet: Quiet, recording: Bool, updateHeld: Bool) -> String {
        let rest = switch quiet {
        case .muted: "Claude can't hear you until you unmute. It still talks, and tells you what the session reports."
        case .paused: updateHeld
            ? "The session has news, told when you resume."
            : "What the session reports meanwhile is told when you resume."
        }
        return recording ? "Recording this call. " + rest : rest
    }

    /// The label for two seconds once the call is back.
    static func backStatus(from quiet: Quiet) -> String {
        switch quiet {
        case .muted: "Unmuted"
        case .paused: "Resumed"
        }
    }

    /// What VoiceOver announces as the call goes quiet, and as it comes back.
    static func quietAnnouncement(_ quiet: Quiet) -> String { quiet.rawValue }
    static func backAnnouncement(from quiet: Quiet) -> String { backStatus(from: quiet) }

    /// Whether the card reminds the person how to resume, with a soft
    /// pulse, when a whole turn is heard paused without the wake phrase.
    static func hintsWhenTalkedTo(paused: Bool, muted: Bool) -> Bool { paused && !muted }

    /// Where a call's card is: out, as it is, or shrunk into the titlebar's
    /// call button.
    enum CardPlace: Equatable { case out, inButton }

    /// Where the card goes so that all of it is in view: `card` moved the
    /// least that puts it inside `visible`, the screen clear of the menu
    /// bar and the Dock. An edge that was out of view comes `inset` in
    /// from that side, so a card brought back doesn't sit against the
    /// Dock; one already in view is left where it is, against an edge or
    /// not. Where the card doesn't fit at all, it starts at the low side.
    ///
    /// The card used to open wherever its top-left corner had last been,
    /// checked only for that corner: a place left at the bottom of a
    /// screen with no Dock opened behind the Dock of another (2026-12-12),
    /// the card's window being under the Dock's.
    static func cardFitted(_ card: CGRect, in visible: CGRect, inset: CGFloat) -> CGPoint {
        func fit(_ at: CGFloat, _ length: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            guard length <= high - low else { return low }
            let gap = min(inset, (high - low - length) / 2)
            if at < low { return low + gap }
            if at + length > high { return high - gap - length }
            return at
        }
        return CGPoint(x: fit(card.minX, card.width, visible.minX, visible.maxX),
                       y: fit(card.minY, card.height, visible.minY, visible.maxY))
    }

    /// The card stays out, at its size and where it was, through a mute
    /// and a pause alike (2026-12-13): it says "Paused", with a play
    /// button. Hiding it is the titlebar's call button's (and Session ▸
    /// Hide Call), and a card the owner hid stays in the button with Wortel
    /// behind too (the owner, 2026-12-13): hiding is their choice, the
    /// Mac's own mic indicator still shows the mic is live, and the button
    /// shows the card again. The card comes out by itself only when the
    /// call needs them (`VoiceCallCard.comeOut`). Asleep, the app put the
    /// card away itself, and it came back out whenever the button couldn't
    /// be seen. A small pill stood in for it for an hour (2026-12-11) and
    /// was taken out: the owner wants the card as it is.
    static func cardPlace(hidden: Bool) -> CardPlace {
        hidden ? .inButton : .out
    }

    /// Whether `heard` is the voice's echo once the voice is quiet
    /// (finished; paused by the sound that ducked it, the run rule holds
    /// instead, `echoVerdict`): what recognition
    /// still makes of its last words, so the last words of what it `said`,
    /// in order, three in four matching. Not `isEcho`, which asks only
    /// whether each word is somewhere in the reply: a first word heard alone
    /// ("do", "can", "run") usually is, and the user's first word was
    /// dropped as echo for 3 s after every reply (2026-12-11). Nor where in
    /// the audio the words end, tried the same day: a guess runs on into
    /// the silence after it, so the voice's own tail got through.
    static func isTailEcho(_ heard: String, of said: String) -> Bool {
        let heardWords = words(heard)
        let saidWords = words(said)
        guard !heardWords.isEmpty, heardWords.count <= saidWords.count else { return false }
        let tail = saidWords.suffix(heardWords.count)
        let matching = zip(heardWords, tail).filter { $0 == $1 }.count
        return matching * 4 >= heardWords.count * 3
    }

    /// Whether `heard` is a run of what the voice `said`, in order, three
    /// in four matching: its echo while ducked (`echoVerdict`), wherever in
    /// what it said since the duck the run falls. Longer than what it said,
    /// it isn't.
    static func isRunEcho(_ heard: String, of said: String) -> Bool {
        let heardWords = words(heard)
        let saidWords = words(said)
        guard !heardWords.isEmpty, heardWords.count <= saidWords.count else { return false }
        for start in 0...(saidWords.count - heardWords.count) {
            let run = saidWords[start..<(start + heardWords.count)]
            let matching = zip(heardWords, run).filter { $0 == $1 }.count
            if matching * 4 >= heardWords.count * 3 { return true }
        }
        return false
    }

    /// The words of `heard` after the ones held undecided (`undecided`, the
    /// turn as it stood then), when they take the turn and aren't a run of
    /// what the voice said since the duck (`since`): the user's, said in
    /// the same stretch as the echo. Nil otherwise, and when `heard`
    /// doesn't begin with the undecided words. Judged with them, "whole
    /// build stop" was two words in three the voice's and the "stop" went
    /// with the echo (review of 2026-12-12). An echo growing word by word
    /// adds words that are a run of what it said, and stays echo.
    static func addedAfterUndecided(_ heard: String, undecided: String, since: String) -> String? {
        let held = handedWords(undecided)
        guard !held.isEmpty else { return nil }
        let added = dropping(handed: held, from: heard)
        guard words(added).count < words(heard).count, takesTurn(added), !isRunEcho(added, of: since) else { return nil }
        return added
    }

    /// How far before the duck what the voice said counts as said since
    /// it, for the ducked echo test (`echoVerdict`): the voice ducks about
    /// 0.2 s after the loud run that ducked it began (0.1 s of sound for
    /// the gate, and up to a buffer late), and played at full volume until
    /// then. 0.5 s covers that and a word that straddles it.
    static let duckLookBack: TimeInterval = 0.5

    /// What the echo rule made of some words (`echoVerdict`): kept as the
    /// user's, dropped as echo while the voice was audible (`isEcho`) or
    /// once it was quiet (`isTailEcho`), or kept because their audio began
    /// after the user opened the gate, without the tail test. While ducked,
    /// or paused since, kept or dropped by the run rule, or `undecidedDucked`: neither yet.
    /// `keptAdded`: words held undecided were joined by words that take
    /// the turn and aren't the voice's (`addedAfterUndecided`).
    enum EchoVerdict: String { case kept, droppedAny, droppedTail, skippedTail, keptDucked, droppedDucked, undecidedDucked, keptAdded }

    /// Whether `heard` is the voice's own words coming back. While the voice
    /// is audible, `isEcho`, as always. Once it is quiet, its tail
    /// (`isTailEcho`), skipped only when both hold:
    /// - the loudness gate opened since the voice went quiet, after
    ///   `voiceTailGrace` (`gateOpenedSince`), and
    /// - the words' audio begins (`wordsStart`, where in the fed audio
    ///   recognition places them) at or after where that opening's loud run
    ///   began (`openingStart`), less `margin`.
    ///
    /// "Yes, run it again" after "Do you want me to run it again?" was
    /// dropped as echo for 3 s (2026-12-11). A new opening alone was tried
    /// the same day and is not enough: recognition runs 0.3 to 1 s behind
    /// the audio, so words for the voice's last second arrive after it went
    /// quiet, and a cough opening the gate would have let them through as
    /// the user's ("send it", taken for consent). Echo taken as consent is
    /// the failure this must never allow; a short answer dropped is only
    /// said again.
    ///
    /// The cautious form, not measured in a call yet. It rests on the note
    /// of 2026-12-11 that a guess carries one time, where its stretch began.
    /// Whether a result after a silence starts at the new speech or at the
    /// end of the result before it is not known: if earlier, the words get
    /// the tail test, as before, which is the safe side. Any doubt (no
    /// opening, no start, no run) also means the tail test.
    ///
    /// Ducked (`ducked`: what the voice said from `duckLookBack` before the
    /// duck on, and where the loud run that ducked it began), words that
    /// begin with or after that run are the voice's echo only if they are
    /// a run of what it said since, in order (`isRunEcho`). Under the
    /// any-word test, "the build" over "...unit tests or the whole build?"
    /// was the voice's, and the voice came back up over the user's answer.
    /// The voice's own echo at a fifth still goes: it is what plays then,
    /// in order. Words that begin before the run were spoken over the voice
    /// at full volume and get the any-word test, as always. Not the tail
    /// test: the ducked voice plays on, so by the time its echo's words
    /// come, up to a second late, its tail has moved past them.
    ///
    /// Where the words begin is the turn's earliest result (`wordsStart`),
    /// or the latest result (`latest`) once it is a stretch's final: a
    /// guess starts where recognition's stretch began, often before the
    /// run, and a final carries its own words' time. Judged by the turn's
    /// earliest alone, the first guess put almost every answer under the
    /// any-word test, and "the build" was dropped as echo (review of
    /// 2026-12-12). So a guess that only the any-word test would drop is
    /// `undecidedDucked`: neither dropped nor taken as a turn, until its
    /// final says where it began. `latest` with `isFinal` is also how the
    /// end of a turn is judged, its words as final as they will be.
    /// `undecided`, the turn as it stood when last undecided: words added
    /// to it since are judged on their own too (`addedAfterUndecided`).
    ///
    /// Paused by the sound that ducked it (quiet, `ducked` still given:
    /// `VoiceSpeaker.saidSinceDuck`), the same, with what played from the
    /// duck to the pause as what it said since: the words of its echo come
    /// up to a second after the sound, so most come once it has paused,
    /// and they are a run of what it played, not its tail (the voice is cut
    /// mid-sentence, and what it said reaches a little past the pause). The
    /// tail test kept the echo of a reply's first words as the user's and
    /// stopped the reply (2026-12-15). Paused, a run is dropped only by a
    /// final; a guess that is one is `undecidedDucked`, so a first word of
    /// the user's that the voice happened to say isn't thrown away before
    /// the rest comes. An opening since it went quiet still counts first
    /// (`skippedTail`): words after it are the user's.
    static func echoVerdict(_ heard: String, of said: String, voiceAudible: Bool, gateOpenedSince: Bool,
                            wordsStart: Double?, openingStart: Double?, margin: Double,
                            ducked: (since: String, runStart: Double)? = nil,
                            latest: (start: Double, isFinal: Bool)? = nil,
                            undecided: String? = nil) -> EchoVerdict {
        let afterOpening = !voiceAudible && gateOpenedSince
            && wordsStart.flatMap { start in openingStart.map { start >= $0 - margin } } == true
        if let ducked, !afterOpening {
            let afterRun = { (start: Double?) in start.map { $0 >= ducked.runStart - margin } ?? false }
            let verdict: EchoVerdict
            if afterRun(wordsStart) || (latest?.isFinal == true && afterRun(latest?.start)) {
                if !isRunEcho(heard, of: ducked.since) {
                    verdict = .keptDucked
                } else {
                    verdict = !voiceAudible && latest?.isFinal == false ? .undecidedDucked : .droppedDucked
                }
            } else if !isEcho(heard, of: said) {
                verdict = .kept
            } else {
                verdict = latest?.isFinal == false ? .undecidedDucked : .droppedAny
            }
            // Words held undecided, then more: the added ones on their
            // own decide, and when they are the user's, the held ones
            // are left out (`keptAdded`), whatever the whole would be.
            guard let undecided, addedAfterUndecided(heard, undecided: undecided, since: ducked.since) != nil
            else { return verdict }
            return .keptAdded
        }
        if voiceAudible {
            return isEcho(heard, of: said) ? .droppedAny : .kept
        }
        if afterOpening {
            return .skippedTail
        }
        return isTailEcho(heard, of: said) ? .droppedTail : .kept
    }

    /// How far before the start of the loud run that opened the gate words
    /// may begin and still be counted after it: two of the gate's windows.
    /// Recognition may place the words' start a frame early, and the first
    /// window of speech may be just under the threshold, so the run starts
    /// a window late. It was two buffers (`openingMarginBuffers`), meant as
    /// 43 ms; with the microphone's real 100 ms buffers it was 0.2 s
    /// (2026-12-11). Words that begin earlier than this get the tail test,
    /// the safe side; far less than the 0.2 s grace between the voice going
    /// quiet and an opening that counts, so the voice's own words can't fall
    /// inside it.
    static let openingMargin: TimeInterval = 0.04

    /// How soon after the voice's last sound a gate opening may still be
    /// the voice itself. Once it is quiet the gate's threshold drops from
    /// -32 to -42 dBFS, and the microphone's buffers run a little behind
    /// the speaker (up to a buffer, 100 ms, before the gate hears them), so
    /// the last of the voice and the room's ring after it can open the gate
    /// in the first moments: 0.1 s of sound is enough (`Gate.openAfter`).
    /// The user answering takes longer: about 0.2 s to start, then 0.1 s of
    /// sound to open the gate.
    /// Still needed with the start test in `echoVerdict`: an opening made by
    /// the voice's own last sound, heard late through the microphone, has a
    /// loud run that begins inside that sound, and its words could count as
    /// after it. Not measured in a call yet.
    static let voiceTailGrace: TimeInterval = 0.2

    /// Whether a recognition result whose audio begins at `start` is from
    /// before `cutoff`, where the call stopped hearing or started again: a
    /// mute, a pause, an unmute or a resume from the card
    /// (`VoiceListener.forgetHeard`). Such words are dropped, whole: in the
    /// owner's call of 2026-12-12 a sentence said while muted was sent to
    /// the mind once the card unmuted, as the turn it was in was still open.
    /// A guess's range is its whole stretch, so a stretch that began before
    /// the cutoff is dropped until recognition ends it, even if the user
    /// talks on across it: what was said muted never gets through, at the
    /// cost of the words said straight after an unmute without a pause.
    /// `heardSlack` for where recognition places a stretch's start. A
    /// result with no real time (NaN, infinite) is dropped too: it can't
    /// be placed after the cutoff.
    static func heardBefore(cutoff: Double, start: Double) -> Bool {
        !start.isFinite || start < cutoff - heardSlack
    }
    static let heardSlack: Double = 0.05

    /// Whether the recogniser's stretch ends where words of it were
    /// dropped with the gate shut, as the voice's echo or as faint
    /// (`VoiceListener.endDroppedStretch`): it is asked to `forget(before:)`
    /// the audio fed by then, and every result that begins before that is
    /// dropped as it comes (`heardBefore`), as after a mute. `stretch` is
    /// where the stretch the dropped words are of began, nil when it is
    /// over already (the drop was of its final). Once a stretch: one that
    /// began before the last such point (`heardFrom`) has been ended.
    ///
    /// Only for a recogniser that starts afresh at a forget
    /// (`startsAfresh`: Nemotron, Parakeet). Apple's end a stretch on their
    /// own after a pause, and their guesses carry the stretch's start, so
    /// dropping what begins before the point would drop the user's words
    /// said in the same stretch. Not with the gate open: the user may be
    /// talking in it.
    ///
    /// In the owner's call on a Studio Display (2026-12-16, 14:05) echo
    /// with the gate shut was dropped from a Nemotron stretch that began
    /// at 254.590 s, but the stretch ran on; the user spoke 8 s later, and
    /// its final (254.590 to 266.750 s) brought the voice's words in front
    /// of theirs, past the 3 s `recentlySaid` holds them for. At 14:06:15
    /// faint echo was dropped the same way, and the turn's first words
    /// were 3.6 s behind the audio.
    static func endsDroppedStretch(gateOpen: Bool, startsAfresh: Bool, stretch: Double?, heardFrom: Double?) -> Bool {
        guard !gateOpen, startsAfresh, let stretch, stretch.isFinite else { return false }
        guard let heardFrom else { return true }
        return !heardBefore(cutoff: heardFrom, start: stretch)
    }

    /// Whether a gate opening `seconds` after the voice went quiet counts
    /// as the user starting to talk, for `echoVerdict`.
    static func gateOpeningIsUsers(afterVoiceStopped seconds: TimeInterval) -> Bool {
        seconds >= voiceTailGrace
    }

    // MARK: - A change of device

    /// A change notification this soon after the call's engine started,
    /// with the default devices, their rates and the engine's formats as
    /// before, is the engine answering its own start, not a new device
    /// (`ownStop`). On 2026-12-12 a finished call's voice processing,
    /// still alive, made each new engine stop 50 ms into its start, the
    /// notification 150 ms later, and every rebuild was answered the same
    /// way until the switch gave up 10 s later.
    static let ownStart: TimeInterval = 0.5
    /// How many of those a switch takes before it fails at once, rather
    /// than build again into the same answer (`switchGivesUp`): the change
    /// itself and two new engines.
    static let ownStopsLimit = 3

    /// How long the voice-processing unit of an engine let go must have
    /// said nothing before the engine is destroyed (`VoiceEngineLeaving`).
    /// Its last notifications came within 8 ms of its shutdown (2026-12-31).
    static let engineQuiet: TimeInterval = 0.3

    /// Nothing heard from it for `engineQuiet`, counted from its shutdown at
    /// the earliest.
    static func engineIsQuiet(shut: Date, heard: Date, now: Date) -> Bool {
        now.timeIntervalSince(max(shut, heard)) >= engineQuiet
    }

    /// Whether a change is the engine stopping at its own start: nothing
    /// changed (`same`), and it had run (`ranFor`, nil: never started)
    /// less than `ownStart`.
    static func ownStop(same: Bool, ranFor: TimeInterval?) -> Bool {
        guard same, let ranFor else { return false }
        return ranFor < ownStart
    }

    /// Whether a switch's next try starts the same engine again rather
    /// than build a new one (`VoiceAudio.restart`): only when nothing
    /// changed, once a switch, so a restart that doesn't hold is followed
    /// by a new engine, and never when the engine stopped at its own start
    /// (`ownStops`): a start that didn't hold may have set voice processing
    /// up on a device still changing under it (a call-back answered on
    /// Bluetooth headphones, 2026-12-13: restarted in place, its microphone
    /// was dead for the rest of the call).
    ///
    /// Never one not `connected`: a rebuild that failed (headphones still
    /// coming up) leaves a new engine without its player, and the device
    /// going back makes nothing changed since the last start. A tap on a
    /// player no engine has raises an Objective-C exception, which takes
    /// Wortel down (measured 2026-12-30: "NULL != engine").
    static func restartsInPlace(same: Bool, restarted: Bool, ownStops: Int, connected: Bool) -> Bool {
        same && !restarted && ownStops == 0 && connected
    }

    /// Whether a switch fails now: the engine has stopped at its own
    /// start `ownStopsLimit` times.
    static func switchGivesUp(ownStops: Int) -> Bool {
        ownStops >= ownStopsLimit
    }

    /// How long a pause after `turn` ends it: the normal pause, or a longer
    /// one when the turn stops in the middle of a sentence ("so I want to",
    /// "and um,"), so a moment to think isn't taken for the end.
    static func pauseToEndTurn(after turn: String) -> TimeInterval {
        let trimmed = turn.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = words(trimmed).last else { return turnPause }
        // "Dat is het" ends on "het", which mid-sentence is a word that
        // goes on: a turn that ends on a closing phrase is over.
        if trimmed.range(of: closingPhrase, options: .regularExpression) != nil { return turnPause }
        if trimmed.hasSuffix(",") || continuing.contains(last) { return longTurnPause }
        return turnPause
    }

    /// The pause after a turn that sounds finished, and the longer one after
    /// one that stops mid-sentence (`pauseToEndTurn`).
    static let turnPause: TimeInterval = 0.7
    static let longTurnPause: TimeInterval = 1.5

    // MARK: - Smart Turn

    /// The languages Smart Turn v3.2 was trained on, by language code (its
    /// README: Arabic, Bengali, Chinese, Danish, Dutch, German, English,
    /// Finnish, French, Hindi, Indonesian, Italian, Japanese, Korean,
    /// Marathi, Norwegian, Polish, Portuguese, Russian, Spanish, Turkish,
    /// Ukrainian, Vietnamese). In any other the word rule decides.
    static let smartTurnLanguages: Set<String> = [
        "ar", "bn", "zh", "da", "nl", "de", "en", "fi", "fr", "hi", "id", "it", "ja", "ko", "mr",
        "no", "nb", "nn", "pl", "pt", "ru", "es", "tr", "uk", "vi",
    ]

    /// Whether Smart Turn hears `identifier`'s language ("nl-NL", "en_US").
    static func smartTurnHears(language identifier: String) -> Bool {
        let code = identifier.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map { $0.lowercased() } ?? ""
        return smartTurnLanguages.contains(code)
    }

    /// The model's own line between complete and not.
    static let smartTurnComplete: Float = 0.5
    /// The pause after a turn the model hears as complete, times the
    /// Settings pause (the plan's value, a first one).
    static let smartTurnGrace: TimeInterval = 0.25
    /// The shortest pause "complete" gives, whatever the setting: half a
    /// second of audio after the close is when a result bringing new words
    /// stops being taken for words from before it, come late, and is taken
    /// for the user going on (`lateWordsBound`, `pauseAfterWords`); a turn
    /// ended sooner is handed on before recognition could show someone
    /// going on under the gate's threshold. It also keeps a mid-thought
    /// pause of up to about 0.75 s from being cut off when the model takes
    /// a clause cut with a falling tone for a finished one, which it did on
    /// synthetic speech (0.82 to 0.99, 2026-12-12). With the Settings pause
    /// as it is (0.7 to 1.5) the floor, not the grace, decides.
    static let smartTurnFloor: TimeInterval = lateWordsBound
    /// The pause after a turn the model hears as not complete: it waits
    /// this long for the user to go on, and asks again at the next pause.
    static let smartTurnWait: TimeInterval = 3
    /// What the model hears before the turn's first sound, as Smart Turn's
    /// own recording example keeps (`record_and_predict.py`, 200 ms).
    static let smartTurnPreRoll: TimeInterval = 0.2

    /// Why the pause is what it is (`smartTurnPause`).
    enum SmartTurnWhy: String {
        /// The model heard the turn complete, and the words don't sound
        /// unfinished: the short pause.
        case complete
        /// The model heard it not complete: the long wait.
        case incomplete
        /// The model heard it complete, but the words stop mid-sentence
        /// ("and", a comma): the word rule's long pause.
        case unfinishedWords = "unfinished words"
        /// No words in the turn yet: the model means nothing on a sound
        /// that isn't speech (a cough, typing), so it isn't asked.
        case noWords = "no words"
        /// Not asked, not answered yet, or it failed.
        case noAnswer = "no answer"
        /// The call's language isn't one of the model's.
        case language
    }

    /// A pause that ends a turn: how long, counted from where it began
    /// (the gate's close), and why.
    struct SmartTurnPause: Equatable {
        let seconds: TimeInterval
        let why: SmartTurnWhy
        /// Whether the model's judgement decided it, not the word rule.
        var byModel: Bool { why == .complete || why == .incomplete }
    }

    /// The pause that ends a turn, from Smart Turn's `probability` that it
    /// is complete (nil: no answer), what the words so far say
    /// (`wordsUnfinished`: `pauseToEndTurn` gives the long pause;
    /// `speechHeard`: the turn has words), whether the model has the call's
    /// language, and the Settings pause's `scale`.
    /// - Complete: `smartTurnGrace` times the setting, never under
    ///   `smartTurnFloor`, and never longer than the word rule's own pause:
    ///   the model hearing it finished never makes the wait longer.
    /// - Not complete: `smartTurnWait`, and asked again at the next pause.
    /// - The word rule (`pauseToEndTurn`, times the setting), as before
    ///   Smart Turn: no words yet, no answer, a language it doesn't have,
    ///   and a "complete" whose words sound unfinished, which the model
    ///   alone doesn't shorten.
    static func smartTurnPause(probability: Float?, wordsUnfinished: Bool, speechHeard: Bool, languageHeard: Bool,
                               scale: Double) -> SmartTurnPause {
        let rule = (wordsUnfinished ? longTurnPause : turnPause) * scale
        guard languageHeard else { return SmartTurnPause(seconds: rule, why: .language) }
        guard speechHeard else { return SmartTurnPause(seconds: rule, why: .noWords) }
        guard let probability, probability.isFinite else { return SmartTurnPause(seconds: rule, why: .noAnswer) }
        guard probability >= smartTurnComplete else {
            return SmartTurnPause(seconds: max(smartTurnWait, rule), why: .incomplete)
        }
        guard !wordsUnfinished else { return SmartTurnPause(seconds: rule, why: .unfinishedWords) }
        return SmartTurnPause(seconds: min(rule, max(smartTurnGrace * scale, smartTurnFloor)), why: .complete)
    }

    /// When the pause runs out once Smart Turn decides it, from where it
    /// began: the one sum both the deciding listener and its watching log
    /// use, so what the log says it would have done is what it does.
    ///
    /// The pause is the word rule's (`rule`) until the answer is in: the
    /// model is asked only once the turn has words, which a short answer's
    /// often bring 0.5 to 1 s after the close, and its answer takes the
    /// prediction, and on a call's first turn perhaps the model's load.
    /// - No answer by the time the pause ends (`answeredAfter` nil): the
    ///   rule's.
    /// - An answer at or after the rule's pause ran out (`late`): the rule's.
    ///   The turn's end had begun by then (the wait for recognition, or the
    ///   hand-on), and the answer changes nothing.
    /// - An answer before it: the policy's pause, but never before the
    ///   answer came (`policy`'s own pause may have passed while it was on
    ///   its way, and the pause ends as it arrives).
    struct SmartTurnEnd: Equatable {
        let seconds: TimeInterval
        let late: Bool
    }

    static func smartTurnEnd(rule: TimeInterval, policy: SmartTurnPause?,
                             answeredAfter: TimeInterval?) -> SmartTurnEnd {
        guard let answeredAfter, let policy else { return SmartTurnEnd(seconds: rule, late: false) }
        guard answeredAfter < rule else { return SmartTurnEnd(seconds: rule, late: true) }
        return SmartTurnEnd(seconds: max(policy.seconds, answeredAfter), late: false)
    }

    /// When the pause runs out while Smart Turn only watches but may hold a
    /// turn open (`VoiceListener.smartTurnHolds`): the word rule's pause
    /// (`rule`), unless the words sound unfinished (`wordsUnfinished`: the
    /// rule's long pause, after "and" or a comma) and the model heard the
    /// turn not complete (`policy` incomplete), in time: then the policy's
    /// long wait, by the same sum as deciding (`smartTurnEnd`). Only where
    /// the words and the model agree the user isn't done does it wait
    /// longer; it never ends a turn sooner.
    ///
    /// In the owner's call of 2026-12-12 the model called finished
    /// sentences unfinished too (p 0.019 and 0.236, and 0.047 on a replay
    /// where the call had 0.754): acting on its "incomplete" alone would
    /// have cost those turns 2.3 s of silence. With the words also
    /// unfinished, of that call's turn ends only one is held: one whose
    /// words stopped mid-sentence (p 0.005), where the owner went on about
    /// 2.3 s after the close and became a take-back.
    ///
    /// The hold is `smartTurnHoldWait`, not the policy's own `smartTurnWait`.
    /// In the owner's second call of 2026-12-12 they tried it on purpose,
    /// three words and a long pause, twice: held 3 s each time, then sent,
    /// and the second time they went on 3.5 s after the close, 0.4 s too
    /// late, and the reply was taken back. The policy's 3 s stays what the
    /// watching lines report.
    static func smartTurnHold(rule: TimeInterval, policy: SmartTurnPause?, wordsUnfinished: Bool,
                              answeredAfter: TimeInterval?) -> SmartTurnEnd {
        guard wordsUnfinished, let policy, policy.why == .incomplete else { return SmartTurnEnd(seconds: rule, late: false) }
        let held = SmartTurnPause(seconds: max(smartTurnHoldWait, policy.seconds), why: .incomplete)
        return smartTurnEnd(rule: rule, policy: held, answeredAfter: answeredAfter)
    }

    /// How long a held turn waits for the user to go on
    /// (`smartTurnHold`), counted from where its pause began.
    /// 6 s held the owner's own mid-sentence test in their third call
    /// (2026-12-12), and it was 12 s from that day to 2026-12-16, with the
    /// card saying it waits (`VoiceCall`) and a way out (`closesHeldTurn`,
    /// or a click). 12 s left finished turns listening: of the 51 holds in
    /// the log of 2026-12-15 and 16 the owner went on within 1.2 s in 47,
    /// at 2.1 and 2.9 s in two more, and in the last two (7.3 and 9.1 s)
    /// they had finished and spoke again to get an answer; on 2026-12-12
    /// four more were prodded 4.2 to 7.4 s after the close. The longest
    /// pause the owner went on from by themselves in a recording was 3.5 s,
    /// one at 9.7 s aside. Others cap such a wait at 2.5 to 8 s (Pipecat's
    /// Smart Turn 3 s, LiveKit 2.5 to 3 s, Deepgram Flux 5 s, OpenAI's
    /// semantic VAD 2 to 8 s). 4 s keeps every pause but the 9.7 s one,
    /// and the take-back still catches words that come while the mind
    /// thinks, about 2.5 s more (`docs/voice-call.md`, "Four seconds").
    static let smartTurnHoldWait: TimeInterval = 4

    /// How long a turn of fillers alone ("um", "so") waits for the words
    /// after it (`onlyFillers`, `VoiceListener`): the 12 s a hold was until
    /// 2026-12-16. Nothing is sent if none come (`VoiceCall.turnOfFillers`),
    /// so the long wait keeps no one waiting for an answer.
    static let fillersHoldWait: TimeInterval = 12

    /// Below this probability that the turn is complete, Smart Turn's
    /// "not complete" is sure enough to wait longer than the word rule
    /// (`turnPauseEnd`).
    static let smartTurnUnsure: Float = 0.2
    /// How long a pause the model is sure is mid-thought waits, times the
    /// Settings pause, counted as the word rule's is (`turnPauseEnd`).
    static let smartTurnUnsureWait: TimeInterval = 1.5

    /// What ended a turn's pause: the word rule's own, Smart Turn's longer
    /// wait (`turnPauseEnd`), a hold (`smartTurnHold`), or a turn of
    /// fillers alone waiting for more words.
    enum TurnPauseBy: String {
        case rule
        case smart
        case hold
        case fillers
    }

    /// When the pause runs out in a call, from where it began, and what
    /// decided it (`TurnPauseBy`).
    struct TurnPauseEnd: Equatable {
        let seconds: TimeInterval
        let by: TurnPauseBy
    }

    /// The call's pause, from 2026-12-13: a hold where the words stop
    /// mid-sentence and the model hears the turn not complete
    /// (`smartTurnHold`, unchanged); otherwise, where the model is sure the
    /// turn isn't complete (`probability` under `smartTurnUnsure`, `policy`
    /// incomplete) and answered before the word rule's pause ran out
    /// (`answeredAfter`), `smartTurnUnsureWait` times the setting (`scale`),
    /// never less than the rule's; otherwise the word rule's, to the
    /// millisecond: no answer, a late one, a "complete", a "not complete"
    /// it is unsure of, no words, another language.
    ///
    /// Chosen on the owner's 15 recordings of 2026-12-12 (369 pauses, 155
    /// turn ends): it keeps 7 of the 9 turns the 0.7 s rule ended while the
    /// model heard them not complete and the owner went on within 3 s,
    /// and makes 17 replies 0.8 s later. A complete turn is never ended
    /// sooner than the rule ends it: Smart Turn's own policy (0.5 s on
    /// complete, 3 s on not) would have cut off 14 pauses the rule kept
    /// and made 24 replies 2.3 s later (`docs/voice-call.md`, "Smart Turn
    /// decides the unsure pauses").
    static func turnPauseEnd(rule: TimeInterval, policy: SmartTurnPause?, probability: Float?,
                             wordsUnfinished: Bool, answeredAfter: TimeInterval?, scale: Double) -> TurnPauseEnd {
        let hold = smartTurnHold(rule: rule, policy: policy, wordsUnfinished: wordsUnfinished, answeredAfter: answeredAfter)
        if hold.seconds > rule + 1e-6 { return TurnPauseEnd(seconds: hold.seconds, by: .hold) }
        guard let policy, policy.why == .incomplete, let probability, probability.isFinite,
              probability < smartTurnUnsure, let answeredAfter, answeredAfter < rule
        else { return TurnPauseEnd(seconds: rule, by: .rule) }
        let wait = max(smartTurnUnsureWait * scale, answeredAfter)
        guard wait > rule + 1e-6 else { return TurnPauseEnd(seconds: rule, by: .rule) }
        return TurnPauseEnd(seconds: wait, by: .smart)
    }

    /// What the user says to send a held turn at once, in English and
    /// Dutch: "that's it", "that's all", "dat is het", "dat was het", "dat
    /// is alles" (and "that is it", "that was it", "that is all").
    private static let closingPhrase =
        #"(?i)(?:^|[\s,;:.!?])(that['\x{2019}]?s it|that['\x{2019}]?s all|that is it|that is all|that was it|dat is het|dat was het|dat is alles)[\s.,!?]*$"#

    /// A held turn the user closes: `turn` ends with a closing phrase
    /// (`closingPhrase`), and it is the whole of what came after the
    /// `heldWords` the turn had when it was held. The turn without it, to
    /// send at once without the note that they trailed off; nil when it
    /// isn't that (the phrase in the middle of more words, or with nothing
    /// before it).
    static func closesHeldTurn(_ turn: String, heldWords: Int) -> String? {
        guard let range = turn.range(of: closingPhrase, options: .regularExpression) else { return nil }
        let before = String(turn[..<range.lowerBound]).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",;:")))
        let kept = words(before).count
        // Something before it, nothing more than was held, and the phrase
        // itself new since the hold.
        guard kept > 0, kept <= heldWords, words(turn).count > heldWords else { return nil }
        return before
    }

    /// Words that fill a pause and say nothing yet, in English and Dutch.
    /// A turn of these alone isn't sent: it waits as a held turn does for
    /// the words after them (`VoiceListener.timeEndOfTurn`), and is dropped
    /// if none come (`VoiceCall.turnOfFillers`). In the owner's second call
    /// of 2026-12-12 a filler alone, said while they thought, went to the
    /// mind as a turn of its own.
    private static let fillers: Set<String> = [
        "um", "umm", "uh", "uhh", "uhm", "er", "erm", "eh", "ehm", "hmm", "hm", "so", "well",
        "euh", "nou", "dus", "hè", "tja", "eeh",
    ]

    /// The pause a turn waits before it is sent, with fillers taken in: a
    /// turn of fillers alone ("um", "so") is the start of something, so it
    /// waits `fillersHoldWait` from where the pause began, longer than a
    /// hold, for the words after it, and is dropped if none come
    /// (`VoiceCall.turnOfFillers`). Not when `mayHold` is false (over a
    /// reply, where a filler is a backchannel), and never shorter than
    /// the pause it had.
    static func pauseForFillers(_ turn: String, pause: TimeInterval, by: TurnPauseBy,
                                mayHold: Bool) -> (seconds: TimeInterval, by: TurnPauseBy) {
        guard onlyFillers(turn), mayHold else { return (pause, by) }
        return (max(pause, fillersHoldWait), .fillers)
    }

    /// Whether `turn` has words and every one of them is a filler.
    static func onlyFillers(_ turn: String) -> Bool {
        let heard = words(turn)
        return !heard.isEmpty && heard.allSatisfy { fillers.contains($0) }
    }

    /// Said with a turn that a hold kept open and that ended with its words
    /// still unfinished (`VoiceListener.TurnEnd.trailedOff`): the user
    /// stopped mid-sentence and didn't go on, or so the words and Smart
    /// Turn heard it: most turns held as long as a hold lasts were finished
    /// (`smartTurnHoldWait`). The system prompt says what to do with it:
    /// answer what can be answered, else one short prompt to go on.
    static let trailedOffNote = "(They may have stopped mid-sentence.)"

    /// A probability as the log and a recording's events write it: whole
    /// thousandths.
    static func perMille(_ probability: Float) -> Int {
        Int((probability * 1000).rounded())
    }

    /// How long after the audio speech recognition may still hand over its
    /// words: a first value. In the owner's first call (2026-12-11) guesses
    /// came in bursts about a second apart, each reaching the audio fed by
    /// then, and a turn's first words came up to 1 s after the gate opened.
    /// The gate used to take 1.2 s to close, which hid this; it now closes
    /// in a quarter second, so what waited on that slowness waits on this.
    /// The end of a turn waits at most this long for recognition to catch up
    /// (`VoiceListener`), so a stuck recogniser costs a turn no more than the
    /// slow gate always did. A sound over the voice is judged no sooner than
    /// this after the gate closed (`VoiceCall.confirmBargeIn`), and a session
    /// update isn't told in that time (`VoiceCall.deliverUpdates`). Words of
    /// a turn already handed on that come within this of the hand-on join
    /// it (`Heard`), or later while its `finalize` is still out
    /// (`VoiceListener.lateMayJoin`). A `finalize` older than this is taken
    /// as lost when the next turn needs one (`VoiceListener.catchUp`).
    static let recognitionLag: TimeInterval = 1.0

    /// How long a `finalize(through:)` still out keeps the last turn open
    /// to its late words (`VoiceListener.lateMayJoin`): one out this long
    /// is stuck, not slow. A first value, three times `recognitionLag`.
    static let finalizeLost: TimeInterval = 3.0

    /// How long after `finalize(through:)` returns its results are given to
    /// reach the results loop before the turn is handed on, unless a final
    /// that leaves no stretch open comes first. By its documentation they "will have
    /// been published" at the return, "but the application may not have
    /// consumed them": the return and the results come to the main thread
    /// by different ways, in no promised order. A first value.
    static let finalizeGrace: TimeInterval = 0.1

    /// How soon after the gate's close a guess that adds words is taken for
    /// words spoken before it, come late (`pauseAfterWords`). Guesses came
    /// about a second apart in the first call, and finals about 0.5 s after
    /// their last word, so words from before the close mostly come within
    /// half a second; later ones may be someone still talking, too quietly
    /// for the gate. A first value.
    static let lateWordsBound: TimeInterval = 0.5

    /// What a result with the gate shut does to the pause that ends a turn
    /// (`VoiceListener.received`).
    enum PauseAfterWords: Equatable {
        /// Words from before the gate's close, come late: the pause runs
        /// from the close, as long as the words now ask for.
        case retime
        /// Words someone is still saying: the pause starts again from now.
        case restart
    }

    /// Whether a result that came after the gate closed at `closedAt` (in
    /// the fed audio) re-times the pause from the close or starts it again.
    /// `added` is whether it gave the turn more words than it has had since
    /// the close; `finalEnd`, for a final result, where its last word ends;
    /// `fedSinceClose`, how much audio had been fed since the close when it
    /// came; `caughtUp`, whether recognition had already handed over
    /// everything up to the close (`finalize(through:)` returned).
    ///
    /// A result that adds nothing (a guess revised) re-times. A final's
    /// words carry their own time, so it says for itself. A guess carries
    /// only where its stretch began, which for every guess after a close
    /// is before it, so that can't say: until 2026-12-11 every guess
    /// re-timed, and someone trailing off under the gate's threshold had
    /// the turn ended while still talking. Words in a guess re-time only
    /// within `lateWordsBound` of the close, and never once recognition has
    /// caught up with it. Never cutting someone off comes first. The cost:
    /// the close is itself a quarter second after the last sound
    /// (`Gate.closeAfter`), so a guess that brings words more than about
    /// 0.75 s after the last word restarts the pause, and the turn ends
    /// later by the time from the close to that guess: half a second at
    /// least, and with guesses about a second apart often a second or more,
    /// and the wait for recognition then runs as far as that guess's audio
    /// (`VoiceListener.received`).
    static func pauseAfterWords(added: Bool, finalEnd: Double?, closedAt: Double, fedSinceClose: Double,
                                caughtUp: Bool) -> PauseAfterWords {
        guard added else { return .retime }
        if let finalEnd { return finalEnd <= closedAt ? .retime : .restart }
        if caughtUp { return .restart }
        return fedSinceClose <= lateWordsBound ? .retime : .restart
    }

    /// The words of the turn so far, put together from speech recognition's
    /// results (`VoiceListener.received`), and what each result adds once
    /// the words of a turn already handed on are left out. Times are
    /// seconds in the fed audio.
    ///
    /// Recognition works in stretches. A guess (volatile result) carries
    /// one time, where its stretch began, which is where the last final
    /// ended (measured 2026-12-11), and its words are the whole stretch so
    /// far. A final carries its words' own range. In the first call each
    /// stretch's final came before the next stretch's first guess; nothing
    /// promises that, and a stretch may also end with no final of its own:
    /// "A module is not required to provide new, final results for audio
    /// ranges that it finalizes through if the previously-volatile result
    /// was unchanged by finalization" (`resultsFinalizationTime`).
    ///
    /// So a stretch also ends when a result shows a newer one has begun:
    /// - a guess with a later start; or
    /// - a result at or after where the stretch was finalized (`ending`):
    ///   the time given to `finalize(through:)`, or the audio fed when its
    ///   turn was handed on. A guess there always; a final only while the
    ///   stretch it ended is the one open, as a later stretch's own final
    ///   can begin after that time too. "`volatileRange` will post-date
    ///   the given time" after a finalize, by its documentation; or
    /// - a guess back at the finalized stretch's own start whose words
    ///   don't go on from the stretch's (`continuation`): the old words
    ///   made final with no final result, and only the new ones in it.
    ///   Whether the next guess after a finalize starts after its time, at
    ///   the stretch's start repeating its words, or there with only the
    ///   new ones, is not known; all three are handled. When such a guess
    ///   begins with the stretch's first word but doesn't go on from its
    ///   last ("the tests", then "the build"), it can't be told from a
    ///   revision, and is held until its final, which carries its words'
    ///   own time, says: a word shown late, never lost or doubled.
    ///
    /// The stretch's guess is then its final words (`moved`), and a final
    /// for it that still comes later replaces them rather than adding them
    /// again (or takes them away, empty). A stretch is never ended at or
    /// before its own start: an `ending` for a stretch begun after it, or
    /// one with no stretch outlived by a new one, is let go. A stretch open
    /// when its turn was handed on has the words that went with that turn
    /// left out of every result until it ends (`handed`).
    struct Heard {
        /// A stretch of the turn that is over: its words, and the audio from
        /// where it began to where it ended. `moved` while its words are
        /// its last guess, no final of its own come yet.
        struct Part: Equatable {
            var from: Double
            var to: Double
            var text: String
            var moved: Bool
        }

        /// What a result did.
        enum Taken: Equatable {
            /// Its words, as they now stand in the turn (`trimmed` when the
            /// words of a turn handed on were left out of them).
            case words(String, trimmed: Bool)
            /// Of a turn already handed on, adding nothing: dropped.
            case late
            /// The last words of the turn handed on, come after it: that
            /// turn is now the start of this one, these added to it.
            case lateWords(String)
        }

        private(set) var parts: [Part] = []
        /// The open stretch's guess, less any words handed on.
        private(set) var guess = ""
        /// Where in the audio the open stretch's latest guess ends.
        private var guessEnd: Double = 0
        /// Where the stretch in progress began; nil once it is over. Kept
        /// when its turn is handed on: its later results are still of it.
        private(set) var open: Double?
        /// The open stretch's words in its latest guess, all of them, for
        /// `continuation`.
        private var openWords: [String] = []
        /// The stretch open when a turn was handed on, and the words of it
        /// that went with that turn.
        private var handed: (from: Double, words: [String])?
        /// A result that starts before this, and isn't of `handed`, is of a
        /// turn already handed on.
        private var consumedBefore: Double = 0
        private var lastFinalEnd: Double = 0
        /// Where a stretch was finalized, or handed on, and which stretch
        /// was open then (nil for none).
        private(set) var ending: (at: Double, stretch: Double?)?
        /// The turn handed on last, and the audio it ran to, for its last
        /// words if they come late.
        private var previous: (text: String, through: Double)?

        /// Seconds within which two times from recognition are the same.
        private static let sameTime = 0.001

        var text: String { stretches.joined(separator: " ") }

        /// The words of each stretch, in order, the open one's guess last.
        var stretches: [String] { (parts.map(\.text) + [guess]).filter { !$0.isEmpty } }

        /// `finalize(through:)` was asked for: a result after `time` is of
        /// a new stretch.
        mutating func finalizing(through time: Double) {
            ending = (time, open)
        }

        /// The turn is handed on (`remember`) or dropped as echo: what it
        /// said, everything heard so far now belongs to it. `fed` is the
        /// audio fed by now.
        mutating func handOn(fed: Double, through: Double, remember: Bool) -> String {
            let text = self.text
            if let open, !guess.isEmpty || handed?.from == open {
                // Its stretch isn't over: the next results are still of it.
                let before = handed.flatMap { $0.from == open ? $0.words : nil } ?? []
                handed = (open, before + VoiceText.handedWords(guess))
                consumedBefore = open
            } else {
                handed = nil
                consumedBefore = lastFinalEnd
            }
            // A finalize asked for this turn's end already says where; else
            // anything from the audio after the hand-on is new.
            if ending?.stretch != open || ending == nil { ending = (fed, open) }
            parts = []
            guess = ""
            previous = remember && !text.isEmpty ? (text, through) : nil
            return text
        }

        /// A result: final or a guess, its range, its words. `lateMayJoin`
        /// while the turn handed on is recent enough for its late words to
        /// join it (`VoiceText.recognitionLag`, `VoiceListener`).
        mutating func take(isFinal: Bool, from start: Double, to end: Double, text full: String,
                           lateMayJoin: Bool) -> Taken {
            if let ended = ending {
                if let open, open >= ended.at - Self.sameTime {
                    // The open stretch began at or after that point: it
                    // says nothing about it.
                    ending = nil
                } else if start >= ended.at - Self.sameTime, !isFinal || open == ended.stretch {
                    endStretch(at: ended.at, next: ended.at)
                    ending = nil
                } else if !isFinal, let open, ended.stretch == open, abs(start - open) < Self.sameTime {
                    switch VoiceText.continuation(of: openWords, in: full) {
                    case .continues:
                        break
                    case .new:
                        endStretch(at: ended.at, next: start)
                        ending = nil
                    case .unsure:
                        // Its final will say, by its own time.
                        return .words("", trimmed: handed != nil)
                    }
                }
            }
            if !isFinal, let open, start > open + Self.sameTime {
                endStretch(at: start, next: start)
                if ending?.stretch == open { ending = nil }
            }
            if !isFinal, open == nil, let ended = ending, ended.stretch == nil {
                // A new stretch with no stretch to end: that point is done.
                ending = nil
            }
            var text: String
            var trimmed = false
            if let handed {
                // Still the stretch a turn was handed on from: only the
                // words after those it took.
                text = VoiceText.dropping(handed: handed.words, from: full)
                trimmed = true
                if isFinal {
                    self.handed = nil
                    consumedBefore = end
                }
            } else if start < consumedBefore - Self.sameTime {
                return .late
            } else {
                text = full
            }
            if isFinal, let index = parts.lastIndex(where: { $0.moved && start >= $0.from - Self.sameTime && start < $0.to }) {
                // The final of a stretch already taken as over: it replaces
                // the guess that stood for it, or, with no words, takes it
                // away.
                if text.isEmpty {
                    parts.remove(at: index)
                } else {
                    parts[index].text = text
                    parts[index].moved = false
                }
                return .words(text, trimmed: trimmed)
            }
            var late = false
            if isFinal, !text.isEmpty, lateMayJoin, let previous, end <= previous.through + Self.sameTime {
                // Words spoken before the last turn was handed on: its own.
                parts.insert(Part(from: 0, to: end, text: previous.text, moved: false), at: 0)
                self.previous = nil
                late = true
            }
            if isFinal {
                if !text.isEmpty { parts.append(Part(from: open ?? start, to: end, text: text, moved: false)) }
                if ending?.stretch == open, open != nil { ending = nil }
                guess = ""
                open = nil
                openWords = []
                lastFinalEnd = max(lastFinalEnd, end)
            } else {
                guess = text
                guessEnd = end
                open = start
                openWords = VoiceText.handedWords(full)
            }
            return late ? .lateWords(text) : .words(text, trimmed: trimmed)
        }

        /// A final of words that were nobody's (`VoiceListener.isFromAfar`,
        /// faint or from afar), from `start` to `end`: the stretch it is of
        /// is over. The guess that stood for it stays as its words when it
        /// ends by the final's end (`VoiceText.heardSlack`), as a guess's
        /// range is its whole stretch, and that one held the user's own
        /// speech. A guess running past it is dropped: its later words
        /// come again in the next stretch's results (a recogniser whose
        /// guess outruns its final), and kept, the turn would hold them
        /// twice, and the faint words with them. A stretch already over
        /// keeps its words. Either way nothing is judged again (the
        /// listener tells no one). Taken as a final of no words instead
        /// (a694232c), the final took the stretch's words out of the turn
        /// even when over, and the turn left was judged again over the
        /// voice: replayed, it stopped the voice where no build before had.
        mutating func endWithoutWords(from start: Double, to end: Double) {
            guard let open, start >= open - Self.sameTime else { return }
            if ending?.stretch == open { ending = nil }
            guard guessEnd > end + VoiceText.heardSlack else { return endStretch(at: end, next: end) }
            guess = ""
            endStretch(at: end, next: end)
        }

        /// The stretch in progress is over without a final of its own: its
        /// words ran to `boundary`, and the next stretch begins at `next`.
        /// Its guess is its final words, or, if it was handed on, the rest of
        /// it is the last turn's.
        private mutating func endStretch(at boundary: Double, next: Double) {
            if handed != nil {
                handed = nil
                consumedBefore = max(consumedBefore, next)
            } else if let open, !guess.isEmpty {
                parts.append(Part(from: open, to: boundary, text: guess, moved: true))
            }
            guess = ""
            open = nil
            openWords = []
            lastFinalEnd = max(lastFinalEnd, next)
        }
    }

    // MARK: - The loudness gate

    /// Says when someone starts and stops talking, from the microphone's
    /// loudness alone, sooner than words can (`VoiceListener`). Stepped once
    /// a window of about 20 ms (`windows(in:)`, measured on the audio
    /// thread by `VoiceAudio`) with the window's loudness and length, so it
    /// counts time, not buffers, whatever length the device hands over.
    ///
    /// It counted buffers until 2026-12-11: four loud to open and twelve
    /// quiet to close, written for 1,024-frame buffers (21 ms). The
    /// microphone hands over 100 ms whatever size is asked for, so it took
    /// 0.4 s to open and 1.2 s to close (`quiet=1200` in every reply of the
    /// owner's first call), and a turn ended 1.9 s after the user stopped.
    ///
    /// "Loud" is each window on its own against the threshold. Not a running
    /// mean: a mean would spread a key click over its length, and keep the
    /// last syllable in it and close every turn later by its length. A
    /// window's loudness is the quieter of its two 10 ms halves
    /// (`level(of:)`): a voiced sound fills both (10 ms holds a whole pitch
    /// period of a voice at 100 Hz or higher), a key click (10 to 15 ms,
    /// most of it in its first milliseconds) seldom does. Each window's
    /// loudness is kept and judged against the stricter of the threshold of
    /// its moment and the one now, so a soft sound just before the voice
    /// starts doesn't count towards opening over it, and the voice's echo
    /// doesn't count once it stops.
    ///
    /// It opens on enough loud time within a short span, with one unbroken
    /// stretch of it about as long as a vowel's core (`openSpan`,
    /// `openAfter`, `openCore`). Until 2026-12-11 it took an unbroken run
    /// (0.1 s, over the voice 0.2 s), and one window the other way started
    /// it again. Speech isn't steady: a word is an onset, a closure, a
    /// vowel and a decay, and against syllable-shaped envelopes
    /// (`VoiceTextTests`) the run over the voice opened for "no" and "wait"
    /// at -22 dBFS only, and for "stop" only with 100 ms buffers: barge-in
    /// waited for the words. A span counts the vowel through a dip of a
    /// window or two. The first span rule judged whole windows by their
    /// RMS, and fast typing (key-down and key-up clicks, rolled keys 20 to
    /// 60 ms apart, 6 to 10 keys a second) opened it in about two runs of
    /// three, in silence and over the voice: a click made its whole window
    /// loud, and a few made an unbroken core. With the halves and a 0.08 s
    /// core, 2 of 7,200 four-second runs of synthetic typing opened it (at
    /// -20, -25 and -30 dBFS, in silence and over the voice), both in
    /// silence with 21 ms windows; a longer core alone (0.1 s) still let
    /// about one run in five through.
    ///
    /// It closes on an unbroken run of quiet, as before: the closure of a
    /// stop (up to about 0.1 s) and the dip between syllables are far
    /// short of the 0.25 s it takes, and one loud window in it starts the
    /// close again. The envelopes showed no reason to change it. A window
    /// half sound and half quiet is quiet, so the run can begin up to half
    /// a window (10 ms) before the sound ends.
    ///
    /// The thresholds were set against the 100 ms buffers' loudness; a
    /// vowel's 20 ms is louder than that and a consonant's quieter, so a
    /// voice near -42 dBFS may open a little later than it did. Every value
    /// here is a first value, to be set from recorded turns; the typing and
    /// the words are synthetic.
    struct Gate {
        /// Loudness, in dBFS after voice processing, that counts as talking.
        /// Higher while the voice is speaking, so what the echo cancellation
        /// leaves of it isn't taken for the user.
        static let talkingLevel: Float = -42
        static let talkingLevelOverVoice: Float = -32
        /// It opens once the last `openSpan` holds `openAfter` of loud
        /// windows, `openCore` of them unbroken: 0.1 s within 0.16 s in
        /// silence, 0.1 s within 0.24 s over the voice, where only the
        /// louder threshold is the cautious side (0.12 s there kept "um" at
        /// -28 dBFS shut once a window is judged by its quieter half).
        /// Against the envelopes, over the voice: "no", "wait", "okay" and
        /// "um" open 0.1 to 0.12 s into the word at -22 dBFS, "hey" 0.16 s,
        /// "stop" 0.27 to 0.29 s (its vowel comes 0.2 s in); at -28 dBFS
        /// 0.13 to 0.31 s in; nothing at -34, under the threshold. In
        /// silence all six open 0.1 to 0.12 s in at -22 and -28 dBFS, "stop"
        /// up to 0.28 s (on its vowel, when its "s" falls short), and at -34
        /// 0.1 to 0.16 s in, "stop" 0.29 s.
        static let openAfter: TimeInterval = 0.1
        static let openSpan: TimeInterval = 0.16
        static let openAfterOverVoice: TimeInterval = 0.1
        static let openSpanOverVoice: TimeInterval = 0.24
        static let openCore: TimeInterval = 0.08
        /// How long a run of quiet windows closes it.
        static let closeAfter: TimeInterval = 0.25
        /// About how long a window is, and the most windows a buffer is cut
        /// into (a longer buffer gets longer windows, still right).
        static let window: TimeInterval = 0.02
        static let maxWindows = 64
        /// How many of the latest windows are kept for the span: 128, so
        /// 0.24 s fits in windows down to 2 ms (128-frame buffers at 48 kHz).
        /// Shorter windows see a shorter span, and open later, never sooner.
        static let kept = 128

        /// How many windows a buffer of `seconds` is cut into: as near 20 ms
        /// each as whole windows allow, at least one. 100 ms is five, a
        /// 1,024-frame buffer at 48 kHz (21 ms) one.
        static func windows(in seconds: TimeInterval) -> Int {
            min(maxWindows, max(1, Int((seconds / window).rounded())))
        }

        /// A window's loudness in dBFS: the RMS of the quieter of its two
        /// halves, -160 for silence. On the audio thread: no allocation.
        static func level(of samples: UnsafeBufferPointer<Float>) -> Float {
            guard !samples.isEmpty else { return -160 }
            let half = samples.count >= 2 ? samples.count / 2 : samples.count
            var first: Float = 0, second: Float = 0
            for index in 0..<half { first += samples[index] * samples[index] }
            for index in half..<samples.count { second += samples[index] * samples[index] }
            let firstPower = first / Float(half)
            let power = half < samples.count ? min(firstPower, second / Float(samples.count - half)) : firstPower
            return power > 0 ? 10 * log10(power) : -160
        }

        /// The gate opened or closed: `run` is how long before the change
        /// the sound began (the first loud window in the span that opened
        /// it) or the quiet did (before a close), `at` where it changed, in
        /// seconds stepped through, and `loudest` the loudest window (in the
        /// span that opened it, or while it was open).
        struct Change: Equatable {
            let talking: Bool
            let run: TimeInterval
            let at: TimeInterval
            var loudest: Float = -160
            /// Where that run began.
            var runStart: TimeInterval { at - run }
        }

        private(set) var talking = false
        /// Seconds stepped through so far.
        private(set) var elapsed: TimeInterval = 0
        /// The quiet run towards a close.
        private var run: TimeInterval = 0
        /// The loudest window since it opened.
        private var loudest: Float = -160
        /// Sounds that would have opened the gate at its fixed level but
        /// stayed under `step`'s `floor` (the user's level less a margin,
        /// `UserLevel`): how many so far, and the last one's loudest window
        /// and where its quiet closed it, as the gate would have closed.
        /// Counted once a sound, at that close. The listener compares the
        /// count after each step (`VoiceListener.hear`).
        private(set) var keptOut = 0
        private(set) var keptOutLoudest: Float = -160
        private(set) var keptOutAt: TimeInterval = 0
        /// The sound being kept out, while it lasts: its quiet run and its
        /// loudest window.
        private var shadow = false
        private var shadowRun: TimeInterval = 0
        private var shadowLoudest: Float = -160
        /// The latest windows, newest at `newest`: their lengths, loudness,
        /// and whether the voice was speaking then. Made once; stepping
        /// writes in place, so the audio thread allocates nothing.
        private var lengths = [TimeInterval](repeating: 0, count: Gate.kept)
        private var levels = [Float](repeating: -160, count: Gate.kept)
        private var raised = [Bool](repeating: false, count: Gate.kept)
        private var newest = 0

        /// One window: its loudness in dBFS (`level(of:)`), its length, and
        /// whether the voice is speaking. The change it makes, if any.
        /// `floor`, once the call knows how loud the user is (`UserLevel`),
        /// raises the level a sound must reach to open the gate, never what
        /// closes it: the opening level is the higher of the fixed one and
        /// `floor`, while a turn still ends on the fixed level's quiet, so
        /// a user's turn ends where it did without it.
        mutating func step(level: Float, seconds: TimeInterval, overVoice: Bool, floor: Float = -160) -> Change? {
            elapsed += seconds
            let threshold = overVoice ? Self.talkingLevelOverVoice : Self.talkingLevel
            newest = (newest + 1) % Self.kept
            lengths[newest] = seconds
            levels[newest] = level
            raised[newest] = overVoice
            // A hair under, so five windows of 20 ms make 0.1 s whatever
            // the rounding.
            let hair = 1e-6
            if talking {
                loudest = max(loudest, level)
                guard level <= threshold else {
                    run = 0
                    return nil
                }
                run += seconds
                guard run >= Self.closeAfter - hair else { return nil }
                talking = false
                let change = Change(talking: false, run: run, at: elapsed, loudest: loudest)
                run = 0
                return change
            }
            // A sound being kept out ends as the gate would have closed on
            // it: a quarter second of the fixed level's quiet.
            if shadow {
                shadowLoudest = max(shadowLoudest, level)
                if level <= threshold {
                    shadowRun += seconds
                    if shadowRun >= Self.closeAfter - hair {
                        shadow = false
                        keptOut += 1
                        keptOutLoudest = shadowLoudest
                        keptOutAt = elapsed
                    }
                } else {
                    shadowRun = 0
                }
            }
            // Only a loud window adds loud time to the span.
            guard level > threshold else { return nil }
            let opening = max(threshold, floor)
            let (span, needed) = overVoice ? (Self.openSpanOverVoice, Self.openAfterOverVoice) : (Self.openSpan, Self.openAfter)
            // The span twice in one pass: against the opening level, and,
            // when `floor` raises it, against the fixed one, to tell a sound
            // kept out by the user's level from one too quiet for the gate.
            var covered: TimeInterval = 0
            var loudTime: TimeInterval = 0, firstLoud: TimeInterval = 0, unbroken: TimeInterval = 0, core: TimeInterval = 0
            var fixedTime: TimeInterval = 0, fixedUnbroken: TimeInterval = 0, fixedCore: TimeInterval = 0
            var spanLoudest: Float = -160
            var index = newest
            for _ in 0..<Self.kept {
                let length = lengths[index]
                // The newest window always counts, however long.
                guard length > 0, covered == 0 || covered + length <= span + hair else { break }
                covered += length
                // The stricter of its own moment's threshold and now's.
                let own = max(raised[index] ? Self.talkingLevelOverVoice : Self.talkingLevel, threshold)
                if levels[index] > max(own, opening) {
                    loudTime += length
                    firstLoud = covered
                    unbroken += length
                    core = max(core, unbroken)
                } else {
                    unbroken = 0
                }
                if levels[index] > own {
                    fixedTime += length
                    fixedUnbroken += length
                    fixedCore = max(fixedCore, fixedUnbroken)
                    spanLoudest = max(spanLoudest, levels[index])
                } else {
                    fixedUnbroken = 0
                }
                index = (index + Self.kept - 1) % Self.kept
            }
            guard level > opening, loudTime >= needed - hair, core >= Self.openCore - hair else {
                if !shadow, fixedTime >= needed - hair, fixedCore >= Self.openCore - hair {
                    // It would have opened without the floor: kept out.
                    shadow = true
                    shadowRun = 0
                    shadowLoudest = spanLoudest
                }
                return nil
            }
            talking = true
            run = 0
            shadow = false
            loudest = spanLoudest
            return Change(talking: true, run: firstLoud, at: elapsed, loudest: spanLoudest)
        }
    }

    /// How loud the microphone's windows were, measured only, to choose
    /// the gate's levels from calls rather than guess them (2026-12-12):
    /// the windows the gate was open for since the last turn (`open`, a
    /// count per whole dBFS from -100 to 0, for a median without keeping
    /// them), and the latest windows, where in the fed audio each ended
    /// and how loud, for the level around words heard with the gate shut.
    /// Made once; stepping writes in place, so the audio thread allocates
    /// nothing.
    struct Levels {
        static let lowest: Float = -100
        static let kept = 512
        private var open = [Int](repeating: 0, count: 101)
        private var openCount = 0
        private var openPeak: Float = -160
        private var ends = [Double](repeating: -1, count: kept)
        private var levels = [Float](repeating: -160, count: kept)
        private var newest = 0

        /// One window: where it ended in the fed audio, how loud, and
        /// whether the gate was open after it.
        mutating func add(_ level: Float, endingAt end: Double, gateOpen: Bool) {
            newest = (newest + 1) % Self.kept
            ends[newest] = end
            levels[newest] = level
            guard gateOpen else { return }
            open[Self.bin(level)] += 1
            openCount += 1
            openPeak = max(openPeak, level)
        }

        private static func bin(_ level: Float) -> Int {
            Int((min(0, max(lowest, level)) - lowest).rounded())
        }

        /// The open windows' median, `UserLevel.percentile` and peak, and
        /// how many, then none.
        mutating func takeOpen() -> Loudness? {
            defer {
                for index in open.indices { open[index] = 0 }
                openCount = 0
                openPeak = -160
            }
            guard openCount > 0 else { return nil }
            var seen = 0
            var median: Float?, high: Float?
            for (index, count) in open.enumerated() {
                seen += count
                if median == nil, seen * 2 >= openCount { median = Float(index) + Self.lowest }
                if Double(seen) >= Double(openCount) * UserLevel.percentile {
                    high = Float(index) + Self.lowest
                    break
                }
            }
            return Loudness(median: median ?? Self.lowest, peak: openPeak, windows: openCount, high: high)
        }

        /// Whether the kept windows reach back to `time` in the fed audio:
        /// the oldest kept ended at or before it.
        func reaches(back time: Double) -> Bool {
            var oldest = Double.infinity
            for end in ends where end >= 0 { oldest = min(oldest, end) }
            return oldest <= time
        }

        /// Whether the kept windows that ended in `from...through` would
        /// have opened the gate with `floor` as its opening level: a fresh
        /// gate stepped through them in order, as in silence, each taken as
        /// `Gate.window` long. The same test as the gate's own, so words
        /// are judged as their sound would have been: a far voice's single
        /// window over the floor doesn't count, its loudest 0.1 s does. On
        /// main; allocates there.
        func wouldOpen(from: Double, through: Double, floor: Float) -> Bool {
            var picked: [(end: Double, level: Float)] = []
            for index in 0..<Self.kept where ends[index] >= from && ends[index] <= through + Gate.window {
                picked.append((ends[index], levels[index]))
            }
            picked.sort { $0.end < $1.end }
            var gate = Gate()
            for window in picked where gate.step(level: window.level, seconds: Gate.window, overVoice: false, floor: floor)?.talking == true {
                return true
            }
            return false
        }

        /// The kept windows that ended in `from...through` of the fed
        /// audio (and the one they began in): median and peak. Nil when
        /// none are kept there, the range older than `kept` windows. On
        /// main; allocates there.
        func around(from: Double, through: Double) -> Loudness? {
            var picked: [Float] = []
            for index in 0..<Self.kept where ends[index] >= from && ends[index] <= through + Gate.window {
                picked.append(levels[index])
            }
            guard let peak = picked.max() else { return nil }
            picked.sort()
            return Loudness(median: picked[(picked.count - 1) / 2], peak: peak, windows: picked.count)
        }
    }

    /// A stretch of sound's loudness: the median and peak window, in dBFS,
    /// over how many windows.
    struct Loudness: Equatable {
        let median: Float
        let peak: Float
        let windows: Int
        /// The `UserLevel.percentile` window, for a turn's open windows.
        var high: Float?

        /// For a log line or an event: whole dBFS.
        var description: String {
            "median=\(Int(median.rounded())) peak=\(Int(peak.rounded())) windows=\(windows)"
                + (high.map { " p\(Int(UserLevel.percentile * 100))=\(Int($0.rounded()))" } ?? "")
        }
    }

    /// How loud the user is in this call, learned from their turns, so the
    /// gate can tell them from a voice further off (2026-12-12: someone
    /// else talking in the room opened the gate and made a turn, and their
    /// words with the gate shut went into the owner's turn). Measured on
    /// the owner's second recorded call: the owner at the Mac -17 to -30
    /// dBFS in 200 ms RMS, the other voice -37 to -48, about 15 dB apart,
    /// with the input's automatic gain control on.
    ///
    /// A turn's level is a high percentile of its windows with the gate
    /// open (`percentile`), not their median or peak. The median moves with
    /// how much of the turn is the quiet ends of words and pauses the gate
    /// stays open through: -25 to -42 dBFS for the same speaker in that
    /// call, while the peak stayed within 9 dB. The peak is one window, and
    /// one plosive or a knock sets it. The 90th percentile is the turn's
    /// vowels, which is what a voice's loudness is, and is steady.
    ///
    /// The user's level is the median of the latest `kept` turns' levels,
    /// so one turn of someone else's, a shout or a mumble moves it little,
    /// and it follows a user who moves back or nearer over a few turns.
    /// Nothing is known until `needed` turns are in. Only turns sent to the
    /// mind count (`VoiceListener.turnWasTheUsers`), and only those with
    /// `fewest` open windows or more. Kept in memory only, for the call,
    /// and begun again on a change of device (`VoiceListener.cut`).
    struct UserLevel {
        static let percentile = 0.9
        static let kept = 5
        static let needed = 3
        /// About 0.2 s of open windows: a turn shorter than that says
        /// little about how loud its speaker is.
        static let fewest = 10
        /// How far under the user's level a sound may be and still open
        /// the gate as theirs, and words with the gate shut still join
        /// their turn. From the owner's two recorded calls of 2026-12-12
        /// (`docs/voice-call.md`, "The gate knows the user"): at 14 the
        /// other voice's loudest stretch was kept out with 0 dB to spare
        /// and the owner's softest turns opened it with 1 dB, too thin
        /// both ways, and shutting the user out is the worse mistake. At
        /// 17 their turns have 4 dB, the words the other voice got into a
        /// turn are still dropped (they never opened the gate at any
        /// level), and what is given up is that its loudest stretch opens
        /// the gate again: in the call a turn of no words.
        static let margin: Float = 17
        /// How far before a result's range its loudness is read, for words
        /// with the gate shut (`VoiceListener.isFromAfar`): a final's range
        /// can begin after its words' sound. On the owner's first recorded
        /// call a final of the user's last two words began 0.03 s after
        /// the last window louder than -38 dBFS, its peak -34, and the
        /// words would have been dropped as someone else's.
        static let wordsSlack: Double = 0.5
        /// And how far after: a range can end before its sound has run the
        /// 0.1 s the gate needs. On the first call a final of two of the
        /// user's words ended 0.08 s into a run at -13 to -21 dBFS, which
        /// went on for 0.2 s more.
        static let wordsSlackAfter: Double = 0.25
        /// The opening level never climbs above this, whatever the turns
        /// say: a user's own speech always has windows well above it.
        static let ceiling: Float = -30

        private(set) var levels: [Float] = []

        /// The user's level: the median of the turns kept, once there are
        /// `needed`.
        var level: Float? {
            guard levels.count >= Self.needed else { return nil }
            let sorted = levels.sorted()
            return sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
        }

        /// The opening level the gate takes from it (`Gate.step`'s
        /// `floor`): the user's level less the margin, never above
        /// `ceiling`; nil while unknown.
        var floor: Float? { level.map { min(Self.ceiling, $0 - Self.margin) } }

        /// A turn sent to the mind: its open windows' level counts, if it
        /// had enough of them. Whether that made the level known.
        @discardableResult
        mutating func add(_ loudness: Loudness) -> Bool {
            guard let high = loudness.high, loudness.windows >= Self.fewest else { return false }
            let before = level == nil
            levels.append(high)
            if levels.count > Self.kept { levels.removeFirst(levels.count - Self.kept) }
            return before && level != nil
        }

        mutating func reset() { levels = [] }

    }

    /// Words heard with the gate shut whose sound sits far under the
    /// user's speech: nobody's at the Mac, whatever a recogniser made of
    /// it. They open no turn, join none, hold no reply and stop no voice
    /// (`VoiceListener.isFromAfar`), for every recogniser, and they are
    /// dropped whether `gateKnowsTheUser` acts or not. 2026-12-13:
    /// Parakeet wrote fillers and whole made-up English phrases under a
    /// Dutch call's voice, from its echo and the room; turns of them with
    /// no gate opening stopped the voice. Nemotron and Whisper wrote
    /// nothing there.
    ///
    /// "Far under" is the opening level that knows the user, less `under`:
    /// with the voice quiet `Gate.talkingLevel`, or the user's level less
    /// `UserLevel.margin` once known (never under -42 or over -30); over
    /// the voice the higher of that and `Gate.talkingLevelOverVoice`. It is
    /// the gate's own while `VoiceListener.gateKnowsTheUser` acts; while it
    /// only watches (since 2026-12-12) the gate opens at its fixed levels
    /// and this is the watching gate's, still learned from the user's
    /// turns. It is judged on the loudest 20 ms
    /// window from `UserLevel.wordsSlack` before the words to
    /// `wordsSlackAfter` after them (`Levels.around`), not the gate's test,
    /// so words with any of the user's speech near them are never faint.
    /// While the voice plays, its echo is in those windows and can only
    /// make the words look louder: it keeps more, never less
    /// (`docs/voice-call.md`, "Faint words").
    enum FaintWords {
        /// From nine recorded calls of the owner's, replayed with Parakeet
        /// (`docs/voice-call.md`, "Faint words"): in the first Dutch call
        /// every word made of the echo or the room was 8 dB or more under
        /// the opening level and none of the owner's ~330 words under -37;
        /// in the second the made-up phrases over the voice were -40 to
        /// -49, the echo's own loudness, under the -32 the gate needs over
        /// the voice. No result of the user's inside a turn of theirs, in
        /// all nine, was faint.
        static let under: Float = 8

        /// The opening level that knows the user, as `Gate.step` would
        /// take it as its floor.
        static func opening(userLevel: Float?, overVoice: Bool) -> Float {
            let quiet = userLevel.map { max(Gate.talkingLevel, min(UserLevel.ceiling, $0 - UserLevel.margin)) } ?? Gate.talkingLevel
            return overVoice ? max(Gate.talkingLevelOverVoice, quiet) : quiet
        }

        /// The loudest window at or below which words are faint.
        static func highest(userLevel: Float?, overVoice: Bool) -> Float {
            opening(userLevel: userLevel, overVoice: overVoice) - under
        }

        static func isFaint(peak: Float, userLevel: Float?, overVoice: Bool) -> Bool {
            peak <= highest(userLevel: userLevel, overVoice: overVoice)
        }
    }

    // MARK: - Tools and withdrawn turns

    /// A tool of the mind's either only reads (harmless whenever it runs) or
    /// acts on the world: types into Claude Code, hangs up, pauses,
    /// arms a callback.
    enum ToolKind: Equatable { case reading, acting }

    /// What a tool call does now: runs, waits until its turn is committed,
    /// or is refused because its turn is gone.
    enum ToolDecision: Equatable { case run, wait, refuse }

    /// The tools that only read. Every other name acts, so a tool added or
    /// renamed without being listed here gets the stricter rule, never the
    /// looser one.
    static let readingTools: Set<String> = ["check_agent", "search_this_call", "read_agent_session"]

    static func toolKind(_ name: String) -> ToolKind {
        readingTools.contains(name) ? .reading : .acting
    }

    /// Whether a tool call from the mind's turn `turn` may go ahead.
    /// `wantedTurn` is the turn whose reply is still wanted (0 when none
    /// is: it was interrupted, taken back, cancelled or is done), and
    /// `committed` whether that reply is sure to be the one the user hears.
    /// Reading tools always run. Acting ones run only for the wanted turn,
    /// and only once it is committed; until then they wait. A turn the
    /// user took back could otherwise still type into Claude Code and press
    /// Return, or hang up (2026-12-11).
    ///
    /// `announcement` is whether the words the reply said before the call
    /// have been heard (`announcement(said:overAt:lastProgress:now:)`): an
    /// acting tool waits for them and for the cancel window after, so the
    /// user can stop it. In the owner's call of 2026-12-11 the voice said
    /// "I'll ask Claude Code to say hello back" and the message was sent
    /// before any of the sentence had been heard: the "no, stop" came too
    /// late. Stalled, it is refused: the user never heard what it would do.
    ///
    /// `lateWordsMayJoin`: the reply was started before its turn ended (a
    /// speculation, kept) and the turn's late words may still join it
    /// (`VoiceListener.lateMayJoinUntil`). With nothing said before it, an
    /// acting tool of such a reply could otherwise run the moment it is
    /// kept, on a turn whose last words are still to come, and the turn is
    /// then sent again whole. With words before it, the cancel window after
    /// them is the longer wait.
    static func toolDecision(_ kind: ToolKind, turn: Int, wantedTurn: Int, committed: Bool,
                             announcement: Announcement = .none, lateWordsMayJoin: Bool = false) -> ToolDecision {
        guard kind == .acting else { return .run }
        guard turn > 0, turn == wantedTurn else { return .refuse }
        guard committed else { return .wait }
        switch announcement {
        case .none: return lateWordsMayJoin ? .wait : .run
        case .heard: return .run
        case .pending: return .wait
        case .stalled: return .refuse
        }
    }

    /// Where the words before an acting tool call stand: nothing was said
    /// before it (it runs at once, as before), still being made or played
    /// or in the cancel window after (it waits), heard and the window
    /// passed (it runs), or the voice made no progress for `stallLimit`
    /// while it waited (refused, so it can never wait for ever).
    enum Announcement: Equatable { case none, pending, heard, stalled }

    /// How long after the words before an acting tool have been played the
    /// tool still waits, for the user to stop it: a first value, to be set
    /// from real calls. A person needs about 0.3 s to react to what they
    /// hear; the loudness gate then opens after 0.1 s of sound at the quiet
    /// threshold (`Gate.openAfter`: in the gap nothing plays, so the voice
    /// no longer counts as audible), heard up to a microphone buffer, 0.1 s,
    /// late. The opening pauses the reply and makes the tool wait for the
    /// verdict. That is 0.5 s; 0.7 s leaves 0.2 s for a slower reaction or a
    /// first sound under the threshold. It was 0.5 s, with no margin.
    static let cancelWindow: TimeInterval = 0.7

    /// How long the voice may make no progress (no audio made or played,
    /// and not paused or held) while an acting tool waits to be heard
    /// before the tool is refused: a stalled synthesizer or audio device
    /// must not hold a tool for ever. Healthy speech makes progress every
    /// 0.1 s (a chunk); 3 s is far past any of that.
    static let stallLimit: TimeInterval = 3

    /// `said`: the reply had words before the tool call. `overAt`: when the
    /// last of them finished playing (or was dropped), nil while they are
    /// still to come. `lastProgress`: when the voice last made or played
    /// audio, or was paused, resumed, held or released.
    static func announcement(said: Bool, overAt: Date?, lastProgress: Date, now: Date) -> Announcement {
        guard said else { return .none }
        if let overAt { return now.timeIntervalSince(overAt) >= cancelWindow ? .heard : .pending }
        return now.timeIntervalSince(lastProgress) >= stallLimit ? .stalled : .pending
    }

    /// How long an acting tool whose call came over the tool server before
    /// its own start in the stream (`VoiceBrain.toolStarts`) waits for it.
    /// The stream led by 37 to 430 ms in the calls measured; the other way
    /// round the words before the call may not have come yet, and the tool
    /// would go before them. At the limit it goes on with the words come
    /// by then, so a stream that never says a tool starts costs each send
    /// this much and no more.
    static let streamLeadLimit: TimeInterval = 0.5

    /// The longest an acting tool call without an id waits for the answer
    /// of an identical call that claimed its block (`VoiceBrain`): what
    /// ask_agent takes to type and send, with room. Past it, it is
    /// refused, as before.
    static let identicalAnswerLimit: TimeInterval = 30

    /// Whether the stream has caught up with an acting tool's call, the
    /// `ordinal`th of its turn: it said that many tools were starting, or
    /// `streamLeadLimit` has passed. Only then are the words before it
    /// known (`announcement`).
    static func streamCaughtUp(toolStarts: Int, ordinal: Int, waited: TimeInterval) -> Bool {
        toolStarts >= ordinal || waited >= streamLeadLimit
    }

    /// When a tool waiting on its announcement should look again, if
    /// nothing else wakes it first: the end of the cancel window, or the
    /// stall limit.
    static func announcementWake(overAt: Date?, lastProgress: Date) -> Date {
        overAt.map { $0.addingTimeInterval(cancelWindow) } ?? lastProgress.addingTimeInterval(stallLimit)
    }

    /// Acting tools that don't wait for the words before them to be heard.
    /// A pause and a callback already wait for the voice to finish
    /// (`VoiceCall.afterSpeaking`): they act once their line has been
    /// spoken, and talking over it calls them off, so the announcement's
    /// wait would be the same wait twice. Hanging up has nothing to wait
    /// for: it ends the call at once, in silence (2026-12-12). And staying
    /// quiet has no words before it to hear and does nothing but end the
    /// reply in silence (2026-12-12).
    static let actsOnceSpoken: Set<String> = ["end_call", "pause_call", "call_back_when_done", "stay_quiet"]

    /// Whether the reply's words after its tool calls `tools` (in order)
    /// are spoken: not once it has stayed quiet. The tool says the reply
    /// ends there, and the mind once went on anyway: in the owner's call
    /// of 2026-12-12 at 21:38 it called `stay_quiet`, the call logged a
    /// silent answer, and 3.5 s later it said a line after all.
    ///
    /// Nor once `call_back_when_done` has come after its goodbye: `tools`
    /// holds it only then (`callBackGoodbyeSaid`). The mind said the
    /// goodbye, called the tool, and said the same line again after its
    /// result, both of the owner's call-backs of 2026-12-15 (the recording
    /// of 23:16: "I'll call once there's something for you." twice, back
    /// to back).
    static func speaksAfter(tools: [String]) -> Bool {
        !tools.contains("stay_quiet") && !tools.contains("call_back_when_done")
    }

    /// Whether the reply had said its goodbye by the time it called
    /// `call_back_when_done`: any words of it before the call. Then
    /// nothing after the call is said (`speaksAfter`), and the tool's
    /// answer says so. With none, the goodbye is still to come, after it.
    ///
    /// `before` is the reply as the mind wrote it, so it counts only what
    /// the voice would say of it (`speakable`): a lone `<br>`, which the
    /// mind writes where it has nothing to say, or an emoji, is no
    /// goodbye. Counted as one, the call hung up without a word and the
    /// mind was told its goodbye had been said (review, 2026-12-16).
    static func callBackGoodbyeSaid(before: String) -> Bool {
        !speakable(before).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// `call_back_when_done`'s answer. It used to say "the call ends once
    /// your goodbye has been spoken" whether or not it had been, and the
    /// mind took that as its cue to say it (again).
    static func callBackSet(goodbyeSaid: Bool, agent: String) -> String {
        let after = goodbyeSaid
            ? "Your goodbye has been said, and the call ends once it has played. Your reply ends here: nothing you write after this is spoken, so write nothing more."
            : "Say your goodbye now, in a few words that say you'll call; the call ends once it has been spoken."
        return """
            Done. Wortel rings the user when \(agent) in this session finishes its turn, asks a question, \
            needs an approval or stops with an error. \(after) If the user talks over the goodbye, what they \
            say decides: a goodbye of theirs ends the call with the call-back kept; anything else calls it \
            off and the call stays open.
            """
    }

    /// Whether an acting tool waits for the words before it to be heard:
    /// every acting tool but those that act once the voice has finished
    /// anyway. A name nobody listed waits.
    static func waitsToBeHeard(_ name: String) -> Bool {
        toolKind(name) == .acting && !actsOnceSpoken.contains(name)
    }

    // MARK: - Speculative replies

    /// How the turn's words came to look whole (`wordsLookWhole`): a final
    /// result ran to the turn's last sound, the audio after the gate's
    /// close passed `lateWordsBound` without one, or Smart Turn heard the
    /// turn complete (only once it decides the pause,
    /// `VoiceListener.smartTurnActs`).
    enum WholeBy: String { case final, quiet, smart }

    /// What `wordsLookWhole` makes of the turn so far.
    enum Wholeness: Equatable {
        /// Worth starting the reply on now.
        case whole(WholeBy)
        /// Not yet; ask again after this many seconds if nothing else does.
        case checkAgain(after: TimeInterval)
        /// Not on this close: the gate is open, the turn sounds unfinished,
        /// or someone went on too quietly for the gate. A new close or a
        /// new result asks again.
        case notYet
    }

    /// How close to the turn's last sound a final result's words must end
    /// for the turn to look whole by it: recognition's times are within
    /// about 50 ms of the loud run in the first call's finals, and a word
    /// shorter than this is rare. A first value.
    static let wholeFinalMargin: TimeInterval = 0.1

    /// Whether the turn's words look whole, so the reply can be started on
    /// them before the pause has confirmed the turn (`VoiceCall`'s
    /// speculation). Thrown away, a speculation costs a `claude` turn on the
    /// user's subscription and a note in the mind's memory, and gains
    /// nothing, so it waits until the words are probably all there:
    /// - the gate is shut and the pause runs from its close, not restarted
    ///   by words after it (someone going on too quietly for the gate);
    /// - the turn doesn't sound unfinished (`pauseToEndTurn` gives the
    ///   short pause: no comma, no "and", "so" or "um" at its end); and
    /// - either no stretch is open and the last final's words end within
    ///   `wholeFinalMargin` of the last sound the gate heard (`lastSound`,
    ///   in the fed audio), or `lateWordsBound` of audio has been fed since
    ///   the close (`fedSinceClose`): words after that are taken for the
    ///   user going on anyway (`pauseAfterWords`), so only a revision of
    ///   the open guess is left to come.
    ///
    /// When the gate closes, 0.25 to 0.35 s after the user stops, the turn's
    /// last word has often not come yet: a stretch's final came about 0.5 s
    /// after its last word in the first call (2026-12-11), and guesses came
    /// up to a second apart. Started at the close, a speculation on "run the"
    /// would be thrown away when "tests" came. The final rule waits for
    /// that final, about 0.2 s after the close; the quiet rule is for a
    /// stretch whose final doesn't come on its own.
    ///
    /// `smartTurn` is Smart Turn's verdict on this close (`smartTurnPause`'s
    /// reason), given only while it decides the pause
    /// (`VoiceListener.smartTurnActs`): heard complete, the words look
    /// whole at once (`smart`), as the plan has it, a final or not; heard
    /// not complete, not on this close, as the user likely goes on and the
    /// pause waits `smartTurnWait` for it.
    ///
    /// `waitsLonger` is how much longer than the word rule the call's pause
    /// waits on this close (`turnPauseEnd`, Smart Turn sure the turn isn't
    /// complete): both rules move that much later, so the reply starts as
    /// far ahead of the turn's end as before.
    static func wordsLookWhole(_ turn: String, gateShut: Bool, pauseFromClose: Bool, pauseRestarted: Bool,
                               stretchOpen: Bool, lastFinalEnd: Double?, lastSound: Double?,
                               fedSinceClose: Double, smartTurn: SmartTurnWhy? = nil,
                               waitsLonger: TimeInterval = 0) -> Wholeness {
        guard gateShut, pauseFromClose, !pauseRestarted, let lastSound, !words(turn).isEmpty else { return .notYet }
        guard pauseToEndTurn(after: turn) <= turnPause else { return .notYet }
        if smartTurn == .incomplete { return .notYet }
        // The pause runs `waitsLonger` past the word rule's (Smart Turn
        // sure it isn't complete, `turnPauseEnd`): the reply starts as
        // long before its end as it would have before the rule's, not
        // at the close, where the user is likely to go on.
        let shift = max(0, waitsLonger)
        if shift > 0, fedSinceClose < shift - 1e-6 { return .checkAgain(after: shift - fedSinceClose) }
        if !stretchOpen, let end = lastFinalEnd, end >= lastSound - wholeFinalMargin { return .whole(.final) }
        if smartTurn == .complete { return .whole(.smart) }
        let left = lateWordsBound + shift - fedSinceClose
        return left <= 1e-6 ? .whole(.quiet) : .checkAgain(after: left)
    }

    /// Speculations a turn may have, the first and one more: after a
    /// revision that leaves the words whole again, or after the user went
    /// on and stopped again. A user who keeps pausing mid-thought costs at
    /// most this many thrown away a turn.
    static let speculationsPerTurn = 2

    /// How long a speculation may wait for its turn to end before it is
    /// thrown away. Its turn ends at most about 1.5 s after it starts (the
    /// rest of the pause, and `recognitionLag` for recognition to catch up);
    /// a sound that keeps the gate open (typing) holds the turn's end off,
    /// and with it a reply held and its acting tools waiting. Thrown away,
    /// the turn is sent when it ends, as without a speculation.
    static let speculationLimit: TimeInterval = 4

    /// Whether two versions of a turn are the same words: without case or
    /// punctuation (`words`), as the card compares them
    /// (`sameWord`), with a curly apostrophe as a straight one.
    /// A speculation is kept only for the same words: "2 + 2" for "two
    /// plus two" is not, and throws it away.
    static func sameWords(_ a: String, _ b: String) -> Bool {
        func plain(_ text: String) -> [String] { words(text.replacingOccurrences(of: "\u{2019}", with: "'")) }
        return plain(a) == plain(b)
    }

    /// Why a speculation was thrown away: fixed words, for the log.
    enum SpeculationEnd: String {
        /// Recognition changed the words with the gate shut since it began:
        /// a late word, a revised guess, the catch-up's final.
        case revised
        /// The gate opened since it began, and the words changed: the user
        /// went on (a trailing "and" gives the long pause, and no restart).
        case wentOn
        /// The turn was the voice's own words, heard back.
        case echo
        /// Its turn didn't end within `speculationLimit`.
        case timeout
        /// The mind answered with an error, or its process stopped.
        case error
        /// A press of mute or pause.
        case pressed
        /// Hung up, or switched to a call waiting.
        case ended
        case failed

        /// Whether the user's turn goes on to be sent after it, so the next
        /// message holds their whole turn (`speculationNote`).
        var turnGoesOn: Bool {
            switch self {
            case .revised, .wentOn, .timeout, .error: return true
            case .echo, .pressed, .ended, .failed: return false
            }
        }
    }

    /// What happens to a speculation that is running.
    enum SpeculationEvent: Equatable {
        /// The gate opened: a sound, perhaps with no words.
        case sound
        /// The turn's words so far, as recognition now has them.
        case words(String)
        /// The pause ran out and recognition caught up: the turn, whole.
        case turnEnded(String)
    }

    enum SpeculationStep: Equatable {
        case keep
        /// The turn ended with the words it was started on: it plays.
        case commit
        case abort(SpeculationEnd)
    }

    /// A speculation started on `spoken`: kept while the words stay the
    /// same, committed when the turn ends with them, thrown away when they
    /// change. A sound alone never throws it away: a cough starts the pause
    /// again, and it waits. `gateOpenedSince` tells the user going on from
    /// recognition revising the words. Thrown away while the turn goes on,
    /// it may start again once the words look whole (`wordsLookWhole`), up
    /// to `speculationsPerTurn`; thrown away at the turn's end, the turn is
    /// sent as it is.
    static func speculationStep(_ event: SpeculationEvent, spoken: String, gateOpenedSince: Bool) -> SpeculationStep {
        let changed: SpeculationEnd = gateOpenedSince ? .wentOn : .revised
        switch event {
        case .sound: return .keep
        case .words(let heard): return sameWords(heard, spoken) ? .keep : .abort(changed)
        case .turnEnded(let turn): return sameWords(turn, spoken) ? .commit : .abort(changed)
        }
    }

    /// The note that opens the next message after a speculation was thrown
    /// away. `claude` keeps the conversation and can't be rewritten, so its
    /// reply stays in the mind's memory, unheard. When the user's turn goes
    /// on (`turnGoesOn`), the next message is their whole turn so far, not
    /// what came after, and the mind answers it as one. Measured
    /// 2026-12-11 (`claude` 2.1.346, Sonnet 5.5): after "What is two plus"
    /// answered in full and "...two times" cut off, "...two times three?"
    /// with this note was answered "Eight" with no word of the replies
    /// before. Otherwise (echo, a press, the call ending) the message it
    /// answered was never the user's to answer. That note says outright
    /// that what follows it is new: on 2026-12-12 it read "...was
    /// withdrawn: don't act on it or mention it." in front of the next
    /// words the user said (a turn of no words, recognition having lost
    /// them, had withdrawn the speculation before). That message was a
    /// speculation, thrown away in turn; the turn then went with the "whole
    /// turn so far" note, and the owner heard the reply treat their words
    /// as withdrawn. The mind keeps no transcript, so which note it went
    /// by is not known; this one no longer reads as about what follows.
    static func speculationNote(turnGoesOn: Bool) -> String {
        turnGoesOn
            ? "(The user hadn't finished: your last reply was never heard, so don't refer to it. Their whole turn so far is this message: answer it as one.)"
            : "(Your last reply was never heard, and the message it answered was withdrawn: set that one aside and don't mention it. What follows here is new and stands on its own: answer it.)"
    }

    // MARK: - The timing line

    /// The moments of one reply, from the user stopping to its first sound
    /// (`VoiceCall.logReply`): the loudness gate closing and how much quiet
    /// that took, the turn's end, the send to the mind, its first text, the
    /// first chunk of audio made, the first sound played, and when its first
    /// tool call began in the stream.
    struct ReplyTiming {
        var kind: String
        var gateClosedAt: Date?
        var quietBeforeGate: TimeInterval?
        var turnEndedAt: Date?
        var sentAt: Date
        var firstTextAt: Date?
        var firstChunkAt: Date?
        var firstSoundAt: Date?
        /// The mind began its first tool call: after `firstTextAt` when it
        /// spoke before the tool, as the prompt asks.
        var toolAt: Date?
        var tools = 0
        /// The longest an acting tool of the reply waited for the words
        /// before it to be heard and the cancel window after.
        var waited: TimeInterval?
        /// Times a sound held the reply while it was being thought of.
        var holds = 0
        /// The reply was a speculation, kept: `sentAt` is its send, before
        /// the turn ended (`turnEndedAt`, the commit).
        var speculative = false
        /// When the turn's first speculation was sent, kept or not.
        var speculatedAt: Date?
        /// The turn's speculations thrown away before this reply, and why
        /// the last one was.
        var thrown = 0
        var thrownWhy: SpeculationEnd?
        /// The mind answered with `stay_quiet` (2026-12-12): with nothing
        /// said, the reply's outcome is `silent` (`outcome`).
        var silent = false

        /// What the timing line says became of the reply: `done` is
        /// `silent` for one the mind answered with silence and said
        /// nothing in.
        func outcome(_ outcome: String) -> String {
            outcome == "done" && silent && firstTextAt == nil ? "silent" : outcome
        }
    }

    /// One reply as one line of `key=value`, always in this order:
    /// `kind ref quiet end sent text made sound total tool tools waited holds
    /// spec specAt thrown why gain outcome`. Every
    /// time is whole milliseconds after `ref`: the gate closing (`gate`), or
    /// with no gate close the turn's end (`end`), or for a session update the
    /// send (`sent`). `quiet` is the quiet the gate waited through, and the
    /// rest of the buffer it closed in (the gate hears of a buffer only once
    /// it is whole), so `total` (quiet plus sound) runs from the user
    /// stopping to the first sound. `-` for what didn't happen. Times and counts only: the line
    /// never carries what was said.
    ///
    /// `spec` is `kept` for a speculation that played (`sent` is then before
    /// `end`), `lost` when the turn had speculations and all were thrown
    /// away (this reply was sent at the turn's end), `-` for none; `specAt`
    /// when the turn's first speculation was sent, `thrown` how many were
    /// thrown away and `why` the last one's reason. `gain` is the head start
    /// a kept one gave the first sound: the reply would otherwise have been
    /// sent at `end` and taken as long to make its first audio, so it is the
    /// head start (`end` less `sent`) when the audio was made after the
    /// commit, and the time it took to make (`made` less `sent`) when it was
    /// ready before and waited: whichever is less.
    static func timingLine(_ timing: ReplyTiming, outcome: String) -> String {
        let ref: String
        let origin: Date
        if let gate = timing.gateClosedAt {
            (ref, origin) = ("gate", gate)
        } else if let end = timing.turnEndedAt {
            (ref, origin) = ("end", end)
        } else {
            (ref, origin) = ("sent", timing.sentAt)
        }
        func ms(_ seconds: TimeInterval?) -> String {
            seconds.map { String(Int(($0 * 1000).rounded())) } ?? "-"
        }
        func at(_ date: Date?) -> String { ms(date.map { $0.timeIntervalSince(origin) }) }
        var total: TimeInterval?
        if ref == "gate", let quiet = timing.quietBeforeGate, let sound = timing.firstSoundAt {
            total = quiet + sound.timeIntervalSince(origin)
        }
        let spec = timing.speculative ? "kept" : timing.thrown > 0 ? "lost" : "-"
        var gain: TimeInterval?
        if timing.speculative, let end = timing.turnEndedAt {
            gain = min(timing.firstChunkAt ?? end, end).timeIntervalSince(timing.sentAt)
        }
        return [
            "kind=\(timing.kind)", "ref=\(ref)", "quiet=\(ms(timing.quietBeforeGate))",
            "end=\(at(timing.turnEndedAt))", "sent=\(at(timing.sentAt))", "text=\(at(timing.firstTextAt))",
            "made=\(at(timing.firstChunkAt))", "sound=\(at(timing.firstSoundAt))", "total=\(ms(total))",
            "tool=\(at(timing.toolAt))", "tools=\(timing.tools)", "waited=\(ms(timing.waited))", "holds=\(timing.holds)",
            "spec=\(spec)", "specAt=\(at(timing.speculatedAt))", "thrown=\(timing.thrown)",
            "why=\(timing.thrownWhy?.rawValue ?? "-")", "gain=\(ms(gain))", "outcome=\(timing.outcome(outcome))",
        ].joined(separator: " ")
    }

    // MARK: - Claude Code's last message

    /// How much of Claude Code's last message is passed to the voice. Enough
    /// for a long summary; a message longer than this is mostly detail the
    /// voice would leave out anyway.
    static let updateLimit = 6000

    /// The last thing Claude Code said in the transcript `data` (its tail, one
    /// JSON object a line): the text of its last message, or the question it
    /// is asking (`AskUserQuestion`, with its options), or the plan it wants
    /// approved (`ExitPlanMode`). Unlike `ClaudeTranscriptTail.lastAnswer`,
    /// which quotes a first paragraph for a banner, this is the whole message,
    /// cut to `updateLimit`.
    static func lastClaudeMessage(_ data: Data) -> String? {
        for entry in AgentAnswer.entries(data) {
            guard entry["type"] as? String == "assistant" else { continue }
            if entry["isSidechain"] as? Bool == true || entry["isMeta"] as? Bool == true { continue }
            if entry["isApiErrorMessage"] as? Bool == true { continue }
            let blocks = (entry["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? []
            if let call = blocks.last(where: { $0["type"] as? String == "tool_use" }) {
                let input = call["input"] as? [String: Any]
                switch call["name"] as? String {
                case "AskUserQuestion":
                    let questions = input?["questions"] as? [[String: Any]] ?? []
                    let asked = questions.compactMap { question -> String? in
                        guard let text = question["question"] as? String else { return nil }
                        let options = (question["options"] as? [[String: Any]] ?? [])
                            .compactMap { $0["label"] as? String }
                        return options.isEmpty ? text : text + " Options: " + options.joined(separator: "; ")
                    }
                    if !asked.isEmpty { return cut("Claude Code asks: " + asked.joined(separator: "\n")) }
                case "ExitPlanMode":
                    if let plan = input?["plan"] as? String { return cut("Claude Code wants this plan approved:\n" + plan) }
                default:
                    break
                }
            }
            let text = blocks.filter { $0["type"] as? String == "text" }
                .compactMap { $0["text"] as? String }
                .joined(separator: "\n\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            return cut(text)
        }
        return nil
    }

    // MARK: - Claude Code's whole conversation

    /// One message of the conversation in a Claude Code session: the user's,
    /// or Claude Code's text (a turn's pieces joined), without tool calls.
    struct SessionMessage: Equatable {
        let at: Date?
        let fromUser: Bool
        let text: String
    }

    /// The conversation in the transcript `data`, oldest first. The user's
    /// typed messages (not tool results, not Claude Code's own notes such as
    /// a command's output) and what Claude Code wrote; its tool calls and
    /// subagents left out.
    static func sessionMessages(_ data: Data) -> [SessionMessage] {
        var messages: [SessionMessage] = []
        for entry in Array(AgentAnswer.entries(data)).reversed() {
            if entry["isSidechain"] as? Bool == true || entry["isMeta"] as? Bool == true { continue }
            if entry["isApiErrorMessage"] as? Bool == true { continue }
            let at = (entry["timestamp"] as? String).flatMap(date)
            let content = (entry["message"] as? [String: Any])?["content"]
            switch entry["type"] as? String {
            case "user":
                let text: String
                if let plain = content as? String {
                    text = plain
                } else {
                    text = (content as? [[String: Any]] ?? [])
                        .filter { $0["type"] as? String == "text" }
                        .compactMap { $0["text"] as? String }
                        .joined(separator: "\n")
                }
                let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                // Claude Code's own notes ride as user entries in tags.
                guard !trimmed.isEmpty, !trimmed.hasPrefix("<") else { continue }
                messages.append(SessionMessage(at: at, fromUser: true, text: trimmed))
            case "assistant":
                let text = (content as? [[String: Any]] ?? [])
                    .filter { $0["type"] as? String == "text" }
                    .compactMap { $0["text"] as? String }
                    .joined(separator: "\n\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                if let last = messages.last, !last.fromUser {
                    messages[messages.count - 1] = SessionMessage(at: at ?? last.at, fromUser: false,
                                                                  text: last.text + "\n\n" + text)
                } else {
                    messages.append(SessionMessage(at: at, fromUser: false, text: text))
                }
            default:
                continue
            }
        }
        return messages
    }

    /// What `read_agent_session` answers: the messages matching
    /// `query`, or with none the latest `last`, oldest first, each cut to
    /// `perMessage` and the whole to `updateLimit`.
    static func readSession(_ messages: [SessionMessage], query: String, last: Int, now: Date,
                            agent: String = "Claude Code", perMessage: Int = 1500) -> String {
        guard !messages.isEmpty else { return "Nothing has been said in this \(agent) session yet." }
        let terms = Set(words(query.lowercased()).filter { $0.count > 2 && !searchFiller.contains($0) }.map(stem))
        var picked: [Int]
        var heading: String
        if terms.isEmpty {
            let count = min(max(last, 1), 50)
            picked = Array(messages.indices.suffix(count))
            heading = "The latest \(picked.count) of \(messages.count) messages in this \(agent) session, oldest first:"
        } else {
            let scored = messages.enumerated().compactMap { index, message -> (index: Int, score: Int)? in
                let text = message.text.lowercased()
                let score = terms.filter { text.contains($0) }.count
                return score > 0 ? (index, score) : nil
            }
            guard !scored.isEmpty else {
                return "Nothing in this \(agent) session mentions \(terms.sorted().joined(separator: ", ")) (\(messages.count) messages searched)."
            }
            picked = scored.sorted { $0.score != $1.score ? $0.score > $1.score : $0.index > $1.index }
                .prefix(min(max(last, 1), 20)).map(\.index).sorted()
            heading = "\(picked.count) of \(messages.count) messages in this \(agent) session match, oldest first:"
        }
        // Newest first into the budget, so what is cut is the oldest.
        var budget = updateLimit
        var lines: [String] = []
        for index in picked.reversed() {
            let message = messages[index]
            let when = message.at.map { "\(spokenDuration(max(0, now.timeIntervalSince($0)))) ago" } ?? "earlier"
            var text = message.text
            if text.count > perMessage { text = String(text.prefix(perMessage)) + " (cut)" }
            let line = "[\(index + 1)] \(message.fromUser ? "The user" : agent), \(when): \(text)"
            guard line.count <= budget else { break }
            budget -= line.count
            lines.insert(line, at: 0)
        }
        if lines.count < picked.count { heading += " (the oldest \(picked.count - lines.count) left out for length)" }
        return heading + "\n" + lines.joined(separator: "\n")
    }

    // MARK: - What Claude Code is doing now

    /// What the transcript says Claude Code is doing in its current turn: the
    /// last tool it called, when the transcript last moved, and what it has
    /// said since the user's last message. `messageThisTurn` is nil when it
    /// hasn't said anything yet this turn: the voice used to be handed the
    /// previous turn's summary as "its last message" and read it as done.
    struct ClaudeActivity: Equatable {
        var lastStep: String?
        var lastEntryAt: Date?
        var messageThisTurn: String?
        /// The turn is over, and when it ended and how many background
        /// agents it left running: the transcript's newest entry of the
        /// conversation is Claude Code's own `turn_duration` line, which
        /// carries `pendingBackgroundAgentCount`. Nil while a turn runs.
        /// Claude Code ends a turn that leaves a background agent running
        /// by reporting its root `working`, not `done` (seen 2026-12-12 at
        /// 21:20 and 22:08, and at 22:11 with no relaunch), so the status
        /// alone reads as a turn in progress.
        var ended: (at: Date?, agents: Int)?

        static func == (lhs: ClaudeActivity, rhs: ClaudeActivity) -> Bool {
            lhs.lastStep == rhs.lastStep && lhs.lastEntryAt == rhs.lastEntryAt
                && lhs.messageThisTurn == rhs.messageThisTurn
                && lhs.ended?.at == rhs.ended?.at && lhs.ended?.agents == rhs.ended?.agents
        }
    }

    /// The current turn of the transcript tail `data`, read back to the
    /// user's last message (a prompt, not a tool result).
    static func claudeActivity(_ data: Data) -> ClaudeActivity {
        var activity = ClaudeActivity()
        var seenConversation = false
        for entry in AgentAnswer.entries(data) {
            if entry["isSidechain"] as? Bool == true || entry["isMeta"] as? Bool == true { continue }
            let type = entry["type"] as? String
            if type == "system", entry["subtype"] as? String == "turn_duration", !seenConversation,
               activity.ended == nil {
                activity.ended = ((entry["timestamp"] as? String).flatMap(date),
                                  entry["pendingBackgroundAgentCount"] as? Int ?? 0)
                continue
            }
            guard type == "assistant" || type == "user" else { continue }
            seenConversation = true
            if activity.lastEntryAt == nil, let stamp = entry["timestamp"] as? String {
                activity.lastEntryAt = date(stamp)
            }
            let content = (entry["message"] as? [String: Any])?["content"]
            if type == "user" {
                // A prompt starts the turn; a tool's result is part of it.
                let blocks = content as? [[String: Any]] ?? []
                if content is String || !blocks.contains(where: { $0["type"] as? String == "tool_result" }) { break }
                continue
            }
            let blocks = content as? [[String: Any]] ?? []
            if activity.lastStep == nil, let call = blocks.last(where: { $0["type"] as? String == "tool_use" }) {
                activity.lastStep = describeStep(call)
            }
            if activity.messageThisTurn == nil {
                let text = blocks.filter { $0["type"] as? String == "text" }
                    .compactMap { $0["text"] as? String }
                    .joined(separator: "\n\n")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { activity.messageThisTurn = cut(text) }
            }
        }
        return activity
    }

    /// A tool call said the way a person would: "editing VoiceCall.swift",
    /// "running: Build the app". File names, not paths.
    static func describeStep(_ call: [String: Any]) -> String {
        let name = call["name"] as? String ?? "a tool"
        let input = call["input"] as? [String: Any] ?? [:]
        func file(_ key: String) -> String? {
            (input[key] as? String).map { ($0 as NSString).lastPathComponent }
        }
        func short(_ text: String) -> String {
            let line = text.split(separator: "\n").first.map(String.init) ?? text
            return line.count > 80 ? String(line.prefix(80)) + "\u{2026}" : line
        }
        switch name {
        case "Edit", "MultiEdit", "Write", "NotebookEdit":
            return "editing " + (file("file_path") ?? file("notebook_path") ?? "a file")
        case "Read":
            return "reading " + (file("file_path") ?? "a file")
        case "Bash":
            if let description = input["description"] as? String { return "running: " + short(description) }
            return "running a command" + ((input["command"] as? String).map { ": " + short($0) } ?? "")
        case "Grep", "Glob":
            return "searching the code" + ((input["pattern"] as? String).map { " for " + short($0) } ?? "")
        case "Agent", "Task":
            return "running a helper agent" + ((input["description"] as? String).map { ": " + short($0) } ?? "")
        case "WebSearch":
            return "searching the web" + ((input["query"] as? String).map { " for " + short($0) } ?? "")
        case "WebFetch":
            return "reading a web page"
        case "AskUserQuestion":
            return "asking the user a question"
        default:
            return "using " + name
        }
    }

    /// A duration as it is said: "45 s", "2 min 10 s", "1 h 5 min".
    static func spokenDuration(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        if total < 60 { return "\(total) s" }
        if total < 3600 {
            let s = total % 60
            return s == 0 ? "\(total / 60) min" : "\(total / 60) min \(s) s"
        }
        let m = (total % 3600) / 60
        return m == 0 ? "\(total / 3600) h" : "\(total / 3600) h \(m) min"
    }

    // MARK: - An answer while background agents run

    /// "1 background agent it started is still running", or the plural.
    private static func backgroundAgents(_ count: Int) -> String {
        count == 1 ? "1 background agent it started is still running"
            : "\(count) background agents it started are still running"
    }

    /// The update for Claude Code answering while its background agents
    /// still hold the turn open (`ProgramRecords.answeredWhileHeld`): told
    /// like a finished turn, with its message (nil: it couldn't be read).
    static func heldAnswerUpdate(message: String?, agents: Int) -> String {
        var text = "Claude Code answered. " + backgroundAgents(agents) + ", so it may add more."
        if let message { text += " Its message:\n" + message }
        return text
    }

    /// Whether a live call is told an answer the transcript shows, found on
    /// a report that announces nothing (`VoiceCall.answeredInTranscript`):
    /// the turn ended with background agents still running, during this
    /// call, and the message isn't the one already told.
    static func tellsAnswerFound(endedAt: Date?, agents: Int, callSince: Date, message: String?, told: String?) -> Bool {
        guard agents > 0, let endedAt, endedAt >= callSince.addingTimeInterval(-callbackAnswerSlack) else { return false }
        return message == nil || message != told
    }

    /// Whether a live call is told an answer Claude Code's Stop hook gave:
    /// only while background work still runs (with none, its `done` tells
    /// it), and never the message already told.
    static func tellsHookAnswer(running: Int, message: String?, told: String?) -> Bool {
        guard running > 0 else { return false }
        return message == nil || message != told
    }

    /// The `<session_state>` line while it is so, in place of "working":
    /// `ago` is how long since it answered, nil when not known (heard only
    /// in a replay).
    static func heldAnswerState(agents: Int, ago: TimeInterval?) -> String {
        var line = "Claude Code has answered"
        if let ago { line += ", " + spokenDuration(ago) + " ago" }
        return line + ". " + backgroundAgents(agents) + ", so it may add more when they finish."
    }

    /// The update for a finished turn. `toldWhileHeld` is the message
    /// already passed on when it answered while its background agents ran
    /// (`heldAnswerUpdate`); a turn that ends with that same message has
    /// nothing new to tell, so it is one short line, not the message again.
    static func turnDoneUpdate(message: String, toldWhileHeld: String?, agent: String = "Claude Code") -> String {
        if let toldWhileHeld, toldWhileHeld == message {
            return "\(agent)'s background agents have finished, and it has said nothing new since the answer you were told."
        }
        return "\(capitalised(agent)) finished its turn. Its last message:\n\(message)"
    }

    // MARK: The session's agent

    /// What the mind calls the agent running in the session: "Claude
    /// Code", "Codex", "Pi", the name Wortel gives any other
    /// (`AgentNames.displayName`), or "the agent" when none runs. Read
    /// afresh each time: the user can quit one and start another during
    /// a call.
    static func agentName(_ command: String?) -> String {
        guard let command, !command.isEmpty else { return "the agent" }
        return AgentNames.displayName(command)
    }

    /// The `<session_state>` line for an agent that doesn't report its
    /// state and shows no sign of working: not "idle", which nothing says.
    static func unreportedState(agent: String) -> String {
        "\(capitalised(agent)) is running, but it doesn't report its state, so whether it is working or waiting for a message isn't known."
    }

    /// `name` to open a sentence with: "the agent" as "The agent".
    static func capitalised(_ name: String) -> String {
        name.prefix(1).uppercased() + name.dropFirst()
    }

    // MARK: Typing into the session

    /// What the call may do with the session's agent's input box: type
    /// and press Return, type and leave Return to the user, or nothing.
    enum Typing: Equatable {
        case send, typeOnly
        case refuse(Refusal)
    }

    /// Why nothing is typed.
    enum Refusal: Equatable {
        /// No agent has the terminal: it quit, or is stopped with ^Z. Typed
        /// there, the text would be the shell's, and run as a command.
        case gone
        /// It waits on the user: a reported block, a needs-input outcome,
        /// the dot.
        case waiting
        /// An agent that can report (`ReportedStatus.knownReporters`) and
        /// isn't: an old version, its first seconds, one started before
        /// Wortel. It could be showing a prompt nothing told Wortel of.
        case silent
        /// No reporting, and the program hasn't asked for bracketed paste:
        /// the text would reach it as keystrokes, and a program reading
        /// single keys could take a letter as an answer.
        case noPaste
    }

    /// Never anything while the agent waits on the user (a permission
    /// prompt, a question with choices): text and a Return typed there
    /// answer it, and only the person may. The system prompt asked the mind
    /// not to; this holds whatever it does (2026-12-14). Asked before the
    /// wait for the terminal, again just before the text goes in, and again
    /// just before Return (`SessionManager.typing`).
    ///
    /// Judged by the program's own state, which looking doesn't clear: the
    /// block it reports (OSC 7501, `asksForAction`) and how its last
    /// stretch of work ended (`outcome`, cleared when it starts working
    /// again or answers). Not by the sidebar's dot alone: `attention` is
    /// cleared the moment the session is shown, and in a call it usually
    /// is (the first version of this rule, the same day, let a prompt in
    /// the session in front be answered). The dot still counts when it is
    /// up.
    ///
    /// Return only for a program that `reports`. One that can and isn't
    /// (`canReport`) is refused outright: it could be showing a prompt
    /// nothing told Wortel of. One with no reporting at all gets the text
    /// and never Return, which is what guards a prompt there: a dialog
    /// answers on Return, or on a key the text can't hold, since it is one
    /// line with no controls (`typeable`). Bracketed paste (`?2004`, as
    /// Wortel last saw it; not seen is off) is asked for besides, so the
    /// text arrives as a paste and not as keystrokes; it is no proof that
    /// no prompt is up, as terminal interfaces (Ink, crossterm) keep it on
    /// through their approval dialogs. (The reviews of 2026-12-14; the
    /// version before let any agent that didn't report be sent to.)
    ///
    /// Before all of it, whether the agent is there at all (`agentHere`,
    /// `ProcessTable.agentHasTerminal`): it can quit while the text waits
    /// for the user to stop talking, and the shell takes a bracketed paste
    /// too (review of 2026-12-30).
    static func typing(agentHere: Bool, reports: Bool, canReport: Bool, bracketedPaste: Bool, attention: AttentionKind?,
                       outcome: AttentionKind?, asksForAction: Bool) -> Typing {
        guard agentHere else { return .refuse(.gone) }
        if asksForAction || outcome == .needsInput || attention == .needsInput { return .refuse(.waiting) }
        if reports { return .send }
        if canReport { return .refuse(.silent) }
        return bracketedPaste ? .typeOnly : .refuse(.noPaste)
    }

    /// The tool's answer when `typing` refuses.
    static func refusal(_ refusal: Refusal, agent: String) -> String {
        switch refusal {
        case .gone:
            return "Nothing was typed: no agent has this session's terminal right now. It has quit or is stopped, and typed into the shell the message would run as a command. Ask the user to start one there, such as Claude Code, Codex or Pi, or to bring a stopped one back with fg."
        case .waiting:
            return "Nothing was typed: \(agent) is waiting on the user, such as a permission prompt or a question, and only the user answers it, on the keyboard. Tell the user it is waiting for them."
        case .silent:
            return "Nothing was typed: \(agent) isn't saying what it is doing right now, so a permission prompt there can't be ruled out. Ask the user to type it, or to update \(agent) if it is an old version."
        case .noPaste:
            return "Nothing was typed: Wortel can't tell whether \(agent) is waiting on a prompt, and its input isn't taking pasted text right now, so a single letter could answer one. Ask the user to type it."
        }
    }

    /// `text` as it may be typed into an agent: one line, with nothing
    /// that acts as a key. Escape sequences go whole (CSI, OSC and the
    /// other strings, the bracketed paste's `ESC[200~`/`ESC[201~` among
    /// them), and so does every other C0 and C1 control and DEL; line
    /// breaks (CR, LF, NEL, U+2028, U+2029) and tabs become a space, so
    /// an embedded newline can't press Return. Ghostty's paste turns ESC
    /// and some C0 into spaces too, but sends a newline as Return when the
    /// program has no bracketed paste; this holds whatever the terminal
    /// does (2026-12-14).
    static func typeable(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var out = String.UnicodeScalarView()
        var index = 0
        func isFinal(_ v: UInt32) -> Bool { (0x40...0x7E).contains(v) }
        // A control string (OSC, DCS, SOS, PM, APC): to BEL or ST, or the end.
        func skipString() {
            while index < scalars.count {
                let v = scalars[index].value
                if v == 0x07 || v == 0x9C { index += 1; return }
                if v == 0x1B, index + 1 < scalars.count, scalars[index + 1] == "\\" { index += 2; return }
                index += 1
            }
        }
        // A CSI's parameters, intermediates and final byte.
        func skipCSI() {
            while index < scalars.count {
                let v = scalars[index].value
                index += 1
                if isFinal(v) || !(0x20...0x3F).contains(v) { return }
            }
        }
        while index < scalars.count {
            let scalar = scalars[index]
            let v = scalar.value
            index += 1
            switch v {
            case 0x1B:
                guard index < scalars.count else { continue }
                let next = scalars[index].value
                index += 1
                switch next {
                case 0x5B: skipCSI()                          // ESC [
                case 0x5D, 0x50, 0x58, 0x5E, 0x5F: skipString() // ESC ] P X ^ _
                case 0x20...0x2F:                             // ESC, intermediates, final
                    while index < scalars.count, (0x20...0x2F).contains(scalars[index].value) { index += 1 }
                    if index < scalars.count { index += 1 }
                default: break                                // ESC and one more
                }
            case 0x9B: skipCSI()
            case 0x9D, 0x90, 0x98, 0x9E, 0x9F: skipString()
            case 0x09, 0x0A, 0x0D, 0x85, 0x2028, 0x2029:
                out.append(" ")
            case 0x00...0x1F, 0x7F, 0x80...0x9F:
                continue
            default:
                out.append(scalar)
            }
        }
        return String(out)
    }

    /// The tool's answer when the agent went between the text and Return:
    /// the text may be at the shell's prompt, where Return would run it.
    static func typedAgentGone(agent: String) -> String {
        "Not sent: \(agent) quit or was stopped just as the message was typed, so Return wasn't pressed. The text may be left at the shell's prompt. Tell the user to clear it there and not press Return, as the shell would run it as a command."
    }

    /// The tool's answer when the text went in and Return is the user's,
    /// as `typeOnly` has it.
    static func typedForTheUser(agent: String) -> String {
        "Typed into \(agent)'s input box and not sent: Wortel can't tell whether \(agent) is waiting on a prompt, so Return is the user's. Tell the user it is typed and waits for them to press Return. Don't type anything more to \(agent) until they have sent it: it would join this text."
    }

    /// Whether text typed now would land on what the call left unsent
    /// (`typeOnly`) at `typedAt`: so until the user has typed in that
    /// terminal since, a Return or an edit of theirs.
    static func typesOntoUnsent(typedAt: Date, userInputAt: Date?) -> Bool {
        (userInputAt ?? .distantPast) < typedAt
    }

    /// The tool's answer while `typesOntoUnsent`.
    static func unsentStillThere(agent: String) -> String {
        "Nothing was typed: the text typed before is still in \(agent)'s input box, waiting for the user's Return, and more would join it. Tell the user it is waiting for them to send it."
    }

    /// The tool's answer when a prompt came up between the text going in
    /// and Return.
    static func typedPromptCameUp(agent: String) -> String {
        "Typed into \(agent)'s input box and not sent: \(agent) may be waiting on the user now, such as a permission prompt, so Return is the user's. Tell the user it is typed, and that \(agent) may be asking them something first."
    }

    // MARK: Calling back

    /// What a report does for a callback the user asked for
    /// (`VoiceCallback`), given what is going on when it comes.
    enum CallbackRoute: Equatable {
        /// No callback asked for this session, or it has run out.
        case ignore
        /// A call with this session is on already: it hears the report, as
        /// any call does. The callback is done once the call has told it
        /// (`VoiceCallback.told`), and rings with it if the call ends
        /// first (owner, 2026-12-13).
        case intoCall
        /// Another session's call is ringing: this one rings after it. Or
        /// the call with this session is saying goodbye to call back: it
        /// rings once that call has ended.
        case queue
        /// On a call with another session: the voice says so, and the card
        /// offers End & Answer.
        case waiting
        /// Ringing would be in the way (the microphone in use by another
        /// app, a meeting): a missed call (`mayRing`).
        case missed
        case ring
    }

    /// `goodbyeToCallBack`: the call with this session is saying the
    /// goodbye of `call_back_when_done`, and hangs up once it is said. The
    /// report used to go into that call, which hung up before telling it,
    /// and it was lost (2026-12-12 review).
    static func callbackRoute(armed: Bool, callWithThisSession: Bool, ringing: Bool,
                              onAnotherCall: Bool, mayNotRing: Bool, goodbyeToCallBack: Bool = false) -> CallbackRoute {
        guard armed else { return .ignore }
        if callWithThisSession { return goodbyeToCallBack ? .queue : .intoCall }
        if ringing { return .queue }
        if onAnotherCall { return .waiting }
        return mayNotRing ? .missed : .ring
    }

    /// A call with the session told the mind its news, the first of it
    /// queued at `newsQueuedAt` (`VoiceCallback.told`): a call-back armed
    /// before then is used up, as the call said what it would have rung
    /// for (owner, 2026-12-13). One armed after it, the mind's own, stays.
    static func callBackUsedUp(armedSince: Date, newsQueuedAt: Date) -> Bool {
        armedSince <= newsQueuedAt
    }

    /// What a call's end does with its session's call-back
    /// (`VoiceCallback.ended`).
    enum CallBackAtEnd: Equatable {
        /// None is armed: used up by news the call told, or never armed.
        case nothing
        /// It stays armed and rings at the session's next report: the
        /// agent still works, or it is the mind's own, armed after the
        /// news that came.
        case stays
        /// News came into the call and wasn't told (held by a mute, the
        /// call hung up first), and the call-back was armed before it: it
        /// rings with that news once the end is over.
        case ringsWithNews
    }

    /// `armedSince`: the call-back still armed as the call ends, if any.
    /// `untoldNewsAt`: when the session's news came into the call, if it
    /// did and the call never told it (`VoiceCallback.told` clears it).
    /// News untold as a call hangs up for its call-back counts as coming
    /// then (`VoiceCallback.untoldAtHangUp`), after the arming, so it rings
    /// with it (`callBackAtEnd`), however long before it was queued. Nil
    /// with no call-back armed.
    static func untoldNewsAtHangUp(armedSince: Date?, hangUpAt: Date) -> Date? {
        guard let armedSince else { return nil }
        return max(armedSince, hangUpAt)
    }

    static func callBackAtEnd(armedSince: Date?, untoldNewsAt: Date?) -> CallBackAtEnd {
        guard let armedSince else { return .nothing }
        guard let untoldNewsAt, armedSince <= untoldNewsAt else { return .stays }
        return .ringsWithNews
    }

    /// The goodbye's call-back called off (the user talked over it, or
    /// another reply began: `VoiceCall.dropAfterSpeaking`): the call-back
    /// it took the place of, one armed before the call, is put back, if
    /// the call hasn't told the news since (`told` drops it then, by
    /// `callBackUsedUp`) and it hasn't run out (decided 2026-12-13). With
    /// none set aside, nothing is armed after it, as before.
    static func callBackPutBack(setAsideSince: Date?, now: Date) -> Bool {
        guard let setAsideSince else { return false }
        return callbackArmed(since: setAsideSince, now: now)
    }

    /// How long a callback waits for its session, and how long a ring goes
    /// unanswered before it is a missed call.
    static let callbackLasts: TimeInterval = 2 * 3600
    static let ringsFor: TimeInterval = 30

    /// Whether a call-back may ring now (the owner, 2026-12-13). Only
    /// another app on the microphone (a call or a meeting, which a ring
    /// would talk over) stops it. The display asleep or the lock screen up
    /// do not: with the Mac kept awake, macOS raises the lock screen as
    /// the display sleeps and lets the owner back in without a password
    /// for a while, so neither means away, and two call-backs were missed
    /// that way. A Mac that is asleep runs nothing to ring. The two are
    /// still asked for, so a caller says it knows them and a test can show
    /// they don't count.
    static func mayRing(displayAsleep _: Bool, locked _: Bool, micInUse: Bool) -> Bool {
        !micInUse
    }

    /// A ring begun with the display asleep or the screen locked rings
    /// until the screen is seen and a little after, so there is time to
    /// wake it and unlock: while unseen, up to `ringsUnseenFor`; once the
    /// display wakes or the screen unlocks, `ringsAfterSeen` more, never
    /// less than the usual `ringsFor` and never past `ringsUnseenFor` and
    /// `ringsAfterSeen` together.
    static let ringsUnseenFor: TimeInterval = 60
    static let ringsAfterSeen: TimeInterval = 20

    /// When a ring begun at `began` runs out: `ringsFor` later, unless it
    /// began unseen (`ringsUnseenFor`, `ringsAfterSeen`); `seenAt` is when
    /// the display woke or the screen unlocked since, if it has.
    static func ringEnds(began: Date, unseen: Bool, seenAt: Date?) -> Date {
        let usual = began.addingTimeInterval(ringsFor)
        guard unseen else { return usual }
        guard let seenAt else { return began.addingTimeInterval(ringsUnseenFor) }
        let latest = began.addingTimeInterval(ringsUnseenFor + ringsAfterSeen)
        return min(max(usual, seenAt.addingTimeInterval(ringsAfterSeen)), latest)
    }

    static func callbackArmed(since: Date, now: Date) -> Bool {
        now.timeIntervalSince(since) < callbackLasts
    }

    /// The session updates waiting to be told the mind (`VoiceCall.queueUpdate`),
    /// with what telling them uses up. Queued is not told: a call can end
    /// with them held (muted, or the goodbye said first), and then nothing
    /// of them counts as told. Taken, they are.
    struct UpdateQueue: Equatable {
        private(set) var texts: [String] = []
        /// When the first of the session's own news among them was queued.
        private(set) var newsQueuedAt: Date?
        /// The end of the latest of the session's answers among them: once
        /// sent, an answer a call-back armed after it never takes for its
        /// own (`VoiceCallback.answerTold`).
        private(set) var answerEndedAt: Date?

        var isEmpty: Bool { texts.isEmpty }
        var count: Int { texts.count }

        mutating func add(_ text: String, news: Bool, answerEndedAt: Date? = nil, at now: Date) {
            texts.append(text)
            if news { newsQueuedAt = newsQueuedAt ?? now }
            if let answerEndedAt { self.answerEndedAt = max(self.answerEndedAt ?? answerEndedAt, answerEndedAt) }
        }

        /// All of them, as one message to send, and what sending it tells.
        mutating func take() -> (text: String, newsQueuedAt: Date?, answerEndedAt: Date?)? {
            guard !texts.isEmpty else { return nil }
            defer { self = UpdateQueue() }
            return (texts.joined(separator: "\n\n"), newsQueuedAt, answerEndedAt)
        }
    }

    /// A report can come a few milliseconds before the transcript line it
    /// stands for: a look that finds the turn still running looks once more
    /// this much later, then stops (`VoiceCallback.look`).
    static let callbackLooksAgainAfter: TimeInterval = 0.3
    /// A turn that ended this long before the arming still counts: the
    /// voice said "I'll call you back" on a state a moment old.
    static let callbackAnswerSlack: TimeInterval = 5

    /// Whether a callback armed at `armedSince` has its answer, with no
    /// report having said so: the transcript's turn ended after the arming
    /// (`ClaudeActivity.ended`), or the answer is held open by work still
    /// going and landed after it. Asked when a report comes that rings
    /// nothing by itself (`VoiceCallback.look`). An answer that was already there when
    /// the callback was asked for is not it: "call me back when it's done"
    /// said over a finished answer means the work still running, and that
    /// ends in a turn of its own.
    ///
    /// The answer must be newer than the request it waits on (the owner,
    /// 2026-12-13: a call-back armed 0.2 s after `ask_agent` sent took the
    /// answer before, already told, for its own): written after the
    /// request reached the session (`requestAt`, `ask_agent`'s send in the
    /// arming turn), or, with no request that turn, after the arming less
    /// the slack; and never one already told (`toldEndedAt`).
    static func callbackAnswered(armedSince: Date, requestAt: Date? = nil, toldEndedAt: Date? = nil,
                                 turnEndedAt: Date?, held: Bool, heldSince: Date?) -> Bool {
        let from = requestAt ?? armedSince.addingTimeInterval(-callbackAnswerSlack)
        func newer(_ at: Date) -> Bool { at >= from && toldEndedAt.map { at > $0 } ?? true }
        if let turnEndedAt, newer(turnEndedAt) { return true }
        if held, let heldSince, newer(heldSince) { return true }
        return false
    }

    /// One cycle of the ring, 3 seconds: two soft two-note chimes close
    /// together, then quiet, as a phone's ring and pause. Mono samples at
    /// `rate`, never above `ringPeak`.
    static let ringCycle: TimeInterval = 3
    static let ringPeak: Float = 0.35

    static func ringSamples(rate: Double = 44_100) -> [Float] {
        let count = Int(ringCycle * rate)
        var samples = [Float](repeating: 0, count: count)
        // A high E and the B below it, twice.
        let strikes: [(at: Double, hz: Double)] = [(0, 1318.5), (0.15, 987.8), (0.5, 1318.5), (0.65, 987.8)]
        for strike in strikes {
            let start = Int(strike.at * rate)
            let length = Int(0.9 * rate)
            for i in 0..<min(length, count - start) {
                let t = Double(i) / rate
                let attack = min(1, t / 0.005)
                let envelope = attack * exp(-t / 0.22)
                let tone = sin(2 * .pi * strike.hz * t) + 0.3 * sin(4 * .pi * strike.hz * t)
                samples[start + i] += Float(envelope * tone / 1.3)
            }
        }
        let scale = ringPeak / max(samples.map(abs).max() ?? 1, .ulpOfOne)
        return samples.map { $0 * scale }
    }

    /// The two sounds a call makes of its own (2026-12-13): a soft pair of
    /// notes rising once the microphone is really listening (`ready`), and
    /// the same pair falling once it has closed (`hangUp`). No word: the
    /// call still opens without one (`docs/decisions.md`, 2026-12-12).
    enum CallTone {
        case ready
        case hangUp
    }

    /// The tones' loudest sample, about -14 dBFS: under the voice, which
    /// comes near full scale, and under the ring's `ringPeak`. Until
    /// 2026-12-13 it was 0.125 and the whole 0.29 s, and on Bluetooth
    /// headphones the owner never heard the ready tone (below, `readyTone`).
    static let callTonePeak: Float = 0.2
    /// Each note's length, and where the second one starts: the whole is
    /// `callToneLength`, 0.52 s. The first note's release is the overlap,
    /// so the second takes over from it.
    static let callToneNote: TimeInterval = 0.32
    static let callToneSecond: TimeInterval = 0.2
    static let callToneAttack: TimeInterval = 0.015
    static let callToneRelease: TimeInterval = 0.12
    /// How much of a note holds after its strike fades: a little sustain.
    static let callToneSustain = 0.55
    static var callToneLength: TimeInterval { callToneSecond + callToneNote }

    /// A tone's mono samples at `rate`: G5 then C6 rising, C6 then G5
    /// falling (the hang-up tone shares this, so it is lengthened the same
    /// way), each a sine with a little of its octave, a soft attack
    /// (`callToneAttack`), a decay to a sustain (`callToneSustain`), and a
    /// raised-cosine release to exactly 0 (`callToneRelease`), so neither
    /// end clicks. Never above `callTonePeak`.
    static func callToneSamples(_ tone: CallTone, rate: Double = 48_000) -> [Float] {
        let low = 783.99, high = 1046.50
        let notes: [(at: Double, hz: Double)] = tone == .ready
            ? [(0, low), (callToneSecond, high)]
            : [(0, high), (callToneSecond, low)]
        let count = Int((callToneLength * rate).rounded(.up))
        var samples = [Float](repeating: 0, count: count)
        let length = Int(callToneNote * rate)
        let release = callToneRelease * rate
        for note in notes {
            let start = Int(note.at * rate)
            for i in 0..<min(length, count - start) {
                let t = Double(i) / rate
                let attack = min(1, t / callToneAttack)
                let left = Double(length - i)
                let tail = left < release ? 0.5 - 0.5 * cos(.pi * left / release) : 1
                let envelope = attack * (callToneSustain + (1 - callToneSustain) * exp(-t / 0.08)) * tail
                let tone = sin(2 * .pi * note.hz * t) + 0.2 * sin(4 * .pi * note.hz * t)
                samples[start + i] += Float(envelope * tone)
            }
        }
        let scale = callTonePeak / max(samples.map(abs).max() ?? 1, .ulpOfOne)
        return samples.map { $0 * scale }
    }

    /// What the ready tone does now (`VoiceCall.readyTone`, asked every
    /// 20 ms from the call's start): play, wait, or give up its one chance.
    enum ReadyToneStep: Equatable {
        case play, wait
        case skip(ReadyToneSkip)
    }
    enum ReadyToneSkip: String, Equatable {
        /// A call Wortel rang or that opens with what happened: it opens
        /// speaking, which says the same.
        case opensSpeaking = "the call opens speaking"
        /// Not listening any more (a turn, an update, the end).
        case notListening = "the call was no longer listening"
        /// Nothing ready within `readyToneWaitsFor` of the engine's last
        /// start.
        case tooLate = "nothing ready in time"
    }
    /// How long the ready tone may wait, from the engine's latest start:
    /// a switch's new engine starts it again.
    static let readyToneWaitsFor: TimeInterval = 2
    /// On Bluetooth, how much sound must have gone out before the tone:
    /// headphones moved to their call profile as the microphone opens drop
    /// the first moments of what they are sent (the owner heard no ready
    /// tone on them all day, 2026-12-13). Not measured: the time the
    /// output has rendered is the nearest signal there is, the half second
    /// a reading of how long the move takes.
    static let readyToneBluetoothAfter: TimeInterval = 0.5

    /// Whether the ready tone plays now. Only once the call can hear the
    /// user: listening, the microphone heard on the engine that runs now,
    /// no switch under way (`switching` covers a failed start's retry too:
    /// it is one: the tone waits it out, then times its limit from the
    /// switch's engine); on Bluetooth only once `readyToneBluetoothAfter` of
    /// output has rendered. `sinceStart`: since the engine's latest start;
    /// nil before one.
    static func readyTone(opensSpeaking: Bool, listening: Bool, switching: Bool, microphoneHeard: Bool,
                          bluetooth: Bool, outputRendered: TimeInterval, sinceStart: TimeInterval?) -> ReadyToneStep {
        if opensSpeaking { return .skip(.opensSpeaking) }
        if !listening { return .skip(.notListening) }
        // A switch has limits of its own, and ends the call at them.
        if switching { return .wait }
        if let sinceStart, sinceStart >= readyToneWaitsFor { return .skip(.tooLate) }
        guard sinceStart != nil, microphoneHeard else { return .wait }
        if bluetooth, outputRendered < readyToneBluetoothAfter { return .wait }
        return .play
    }

    /// 16-bit mono PCM samples as a WAV file, for `AVAudioPlayer(data:)`.
    static func wav(_ samples: [Float], rate: Int = 44_100) -> Data {
        var data = Data()
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = samples.count * 2
        data.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + bytes))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(UInt32(bytes))
        for sample in samples { put(Int16(max(-1, min(1, sample)) * Float(Int16.max))) }
        return data
    }

    private static func date(_ stamp: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: stamp) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: stamp)
    }

    static func cut(_ text: String) -> String {
        text.count > updateLimit ? String(text.prefix(updateLimit)) + "\n(cut here: the rest is in the terminal)" : text
    }
}

// MARK: - The card's words (`VoiceCallModel`)

extension VoiceText {
    /// Words come in one at a time, at least this far apart, as a voice
    /// reads them out.
    static let wordGap: TimeInterval = 0.12
    /// The furthest the words shown may fall behind those heard: past it,
    /// they come in faster, down to `quickestWordGap`, so the card never lags.
    static let wordsMostBehind: TimeInterval = 0.6
    static let quickestWordGap: TimeInterval = 0.04

    /// When each of `count` new words starts coming in: after the word
    /// before them (`previous`, which may itself still be to come), one at
    /// a time, `wordGap` apart, and all within `wordsMostBehind` of now.
    ///
    /// Speech recognition hands over the user's words three to six at a
    /// time; 45 ms apart and all within 0.4 s, as at first (2026-12-11),
    /// each word's 0.4 s fade overlapped the next and a batch came in as a
    /// clump, while Claude's, arriving as the voice says them, came in one
    /// by one. Claude's still do: spoken a quarter second apart, they are
    /// never held back.
    static func pacedWords(_ count: Int, after previous: Date?, now: Date, from earliest: Date? = nil) -> [Date] {
        guard count > 0 else { return [] }
        let limit = now.addingTimeInterval(wordsMostBehind)
        var start = max(earliest ?? now, now)
        if let previous { start = max(start, previous.addingTimeInterval(wordGap)) }
        start = min(start, limit)
        guard count > 1 else { return [start] }
        let gap = max(quickestWordGap, min(wordGap, limit.timeIntervalSince(start) / Double(count - 1)))
        return (0..<count).map { start.addingTimeInterval(Double($0) * gap) }
    }

    /// The same word, but for its case and the punctuation round it.
    static func sameWord(_ a: String, _ b: String) -> Bool {
        func bare(_ word: String) -> String {
            word.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.symbols))
        }
        return bare(a) == bare(b)
    }

    /// A new guess at a turn's words against the words shown: how many the
    /// two share at their start (`kept`) and at their end (`keptAtEnd`),
    /// compared by `sameWord`, and for each word between them in the new
    /// guess whether it is a revision (in a place already shown, or put in
    /// before words that stay: swapped quietly, now) or new (past the end
    /// of what was shown: it comes in, paced after the words before it).
    struct WordsMerge: Equatable {
        let kept: Int
        let keptAtEnd: Int
        let revised: [Bool]
    }

    /// Speech recognition revises its guess as it hears more: a word's
    /// capital or full stop changes, a word is put in or taken out early in
    /// the sentence. Matched by place alone (until 2026-12-11), one word put
    /// in early made every word after it new, and the whole sentence came in
    /// again. Now the words the old and new guesses share at their start
    /// and at their end are kept, and only the words between them change.
    static func mergeWords(_ old: [String], _ new: [String]) -> WordsMerge {
        var prefix = 0
        while prefix < old.count, prefix < new.count, sameWord(old[prefix], new[prefix]) { prefix += 1 }
        var suffix = 0
        while suffix < old.count - prefix, suffix < new.count - prefix,
              sameWord(old[old.count - 1 - suffix], new[new.count - 1 - suffix]) { suffix += 1 }
        let oldMiddle = old.count - prefix - suffix
        let changed = new.count - prefix - suffix
        return WordsMerge(kept: prefix, keptAtEnd: suffix, revised: (0..<changed).map { $0 < oldMiddle || suffix > 0 })
    }

    // MARK: - Languages

    /// A locale identifier as the recognisers write theirs ("nl_NL"):
    /// "nl-NL" and "nl_NL" are the same language.
    static func localeKey(_ identifier: String) -> String {
        identifier.replacingOccurrences(of: "-", with: "_")
    }

    /// The language code of an identifier ("nl" of "nl_NL").
    static func languageCode(_ identifier: String) -> String {
        String(localeKey(identifier).split(separator: "_").first ?? "").lowercased()
    }

    /// The one of `supported` nearest to `wanted`: the same identifier, or
    /// the same language in the region `region` (the Mac's), or in the
    /// United States, or in the first region listed; nil when `supported`
    /// has none of its language. "nl" is "nl_NL" here, "en_CA" falls to
    /// "en_US" where there is no Canada.
    static func nearestLocale(_ wanted: String, in supported: [String], region: String?) -> String? {
        let key = localeKey(wanted)
        if let same = supported.first(where: { localeKey($0) == key }) { return same }
        let code = languageCode(key)
        let sameLanguage = supported.filter { languageCode($0) == code }
        let wantedRegion = key.split(separator: "_").dropFirst().first.map(String.init)
        for place in [wantedRegion, region, code == "en" ? "US" : nil, code.uppercased()].compactMap({ $0 }) {
            if let found = sameLanguage.first(where: { localeKey($0).hasSuffix("_" + place) }) { return found }
        }
        return sameLanguage.sorted().first
    }

    /// The language a Settings default falls to when the chosen recogniser
    /// can't hear the one set (`VoiceRows`): the nearest it has, else the
    /// Mac's own language, else English, else its first. Never nil while it
    /// hears anything.
    static func fallbackLocale(_ wanted: String, in supported: [String], mac: String) -> String? {
        let region = localeKey(mac).split(separator: "_").dropFirst().first.map(String.init)
        return nearestLocale(wanted, in: supported, region: region)
            ?? nearestLocale(mac, in: supported, region: region)
            ?? nearestLocale("en_US", in: supported, region: region)
            ?? supported.sorted().first
    }

    /// The Settings default language once the recogniser that hears
    /// `supported` is chosen (`VoiceRows`): `stored` as it is ("" is as the
    /// Mac, `mac`) whenever that recogniser hears its language in any
    /// region, as a call then does (Apple's in the nearest region they
    /// have, Nemotron's in none); else the nearest it hears
    /// (`fallbackLocale`). So switching recognisers back and forth leaves
    /// the default alone unless one can't hear its language at all. Until
    /// 2026-12-12 only the very locale counted: a Mac in English with the
    /// Netherlands region (en_NL), or any Mac but en_US with Nemotron,
    /// had "as the Mac" made a fixed en_US.
    static func settingsLocale(_ stored: String, supported: [String], mac: String) -> String {
        let wanted = stored.isEmpty ? mac : stored
        let code = languageCode(wanted)
        if supported.isEmpty || supported.contains(where: { languageCode($0) == code }) { return stored }
        return fallbackLocale(wanted, in: supported, mac: mac) ?? stored
    }

    /// The language a recogniser that hears `supported` hears `wanted` as:
    /// `wanted` itself for one that knows no regions (`anyRegion`,
    /// Nemotron) and has its language, else the nearest it lists.
    static func heardAs(_ wanted: String, in supported: [String], anyRegion: Bool) -> String? {
        if anyRegion { return supported.contains { languageCode($0) == languageCode(wanted) } ? wanted : nil }
        return nearestLocale(wanted, in: supported, region: nil)
    }

    /// Which recogniser hears `language` (an index into `supported`, one
    /// list a recogniser): the preferred one when it has the language, else
    /// the first that does, else the preferred one, which then hears its
    /// nearest. A session in Dutch with Settings on the recogniser that has
    /// no Dutch is heard by the one that has.
    static func recogniser(for language: String, preferred: Int, supported: [[String]]) -> Int {
        func hears(_ index: Int) -> Bool { nearestLocale(language, in: supported[index], region: nil) != nil }
        if supported.indices.contains(preferred), hears(preferred) { return preferred }
        return supported.indices.first(where: hears) ?? preferred
    }

    /// The languages the card's menu offers: every installed language of
    /// every recogniser, each once (by `localeKey`), and the one in use
    /// even if it isn't installed, sorted by `name`.
    static func menuLanguages(installed: [[String]], current: String, name: (String) -> String) -> [String] {
        var seen = Set<String>()
        var all: [String] = []
        for id in installed.flatMap({ $0 }) + [current] where seen.insert(localeKey(id)).inserted {
            all.append(localeKey(id))
        }
        return all.sorted { name($0).localizedStandardCompare(name($1)) == .orderedAscending }
    }

    /// What the card's language circle says (`VoiceCallCard.language`):
    /// the language's code in capitals, "EN" or "NL", and nothing else.
    /// Never the region: "EN-US" in a capsule of its own was loud and wider
    /// than the mic beside it (the owner, 2026-12-12); English (Canada) and
    /// English (United States) are told apart by the menu, the tooltip and
    /// VoiceOver, which say the full name. Never a name either: a code that
    /// isn't two letters is the code, at most three ("YUE"), which the
    /// circle draws a step smaller.
    static func languageBadge(_ identifier: String) -> String {
        String(languageCode(localeKey(identifier)).prefix(3)).uppercased()
    }

    /// The row's label, longest first, for the card to show the first that
    /// fits (`VoiceCallCardView`): whole, then its first sentence ("Muted"
    /// of "Muted. Say “Hey Claude” to unmute"), then a word fewer at a time
    /// with an ellipsis, down to one word. Never a word cut in two, as the
    /// text's own truncation does.
    static func labelForms(_ text: String) -> [String] {
        var forms = [text]
        func add(_ form: String) {
            let form = form.trimmingCharacters(in: .whitespaces)
            if !form.isEmpty, !forms.contains(form) { forms.append(form) }
        }
        var base = text
        if let stop = text.range(of: ". ") {
            base = String(text[..<stop.lowerBound])
            add(base)
        }
        // Its own ellipsis ("Switching to Dutch…") is the one it keeps.
        var words = base.replacingOccurrences(of: "\u{2026}", with: "").split(separator: " ").map(String.init)
        while words.count > 1 {
            words.removeLast()
            // Not after a word that only leads on ("to…", "for…").
            var kept = words
            while kept.count > 1, let last = kept.last, ["to", "for", "with", "the", "a", "of", "and"].contains(last.lowercased()) {
                kept.removeLast()
            }
            add(kept.joined(separator: " ") + "\u{2026}")
        }
        return forms
    }

    /// The sessions' languages (`VoiceSettings.sessionLanguages`, by
    /// session id) with `id` set to `language` (nil: back to the default),
    /// and every entry of a session not in `known` gone, when `known` is
    /// given and not empty: a session closed for good doesn't keep one.
    static func sessionLanguages(_ stored: [String: String], setting id: String, to language: String?,
                                 known: Set<String>?) -> [String: String] {
        var result = stored
        result[id] = language
        if let known, !known.isEmpty {
            result = result.filter { known.contains($0.key) || $0.key == id }
        }
        return result
    }

    // MARK: - Lines the app says itself

    /// The few lines Wortel says in a call itself, without the mind
    /// (`VoiceCall`): each in English and Dutch. Everything else the voice
    /// says is the mind's, which answers in the call's language; what the
    /// card shows stays in English, as the rest of the app is.
    enum OwnLine { case stopped }

    static func ownLine(_ line: OwnLine, language: String) -> String {
        let dutch = languageCode(language) == "nl"
        switch line {
        case .stopped:
            return dutch ? "De agent achter het gesprek is gestopt. Hang op en bel opnieuw."
                : "The agent behind the call stopped. End the call and start it again."
        }
    }

    /// What stopped a call before it began, as far as saying it aloud goes
    /// (`VoiceCall.fail`): a permission (the microphone, speech
    /// recognition), the mind (no agent it may use, one that wouldn't
    /// start, or stopped before the call began), or anything else.
    enum StartFailure { case permission, mind, other }

    /// Whether a call that couldn't start says why aloud as well as on the
    /// card: only for the mind, and never for a ringing call, which has no
    /// call to say it in (a missed call). A call is voice first, and the
    /// person is often not looking at the card (the owner, 2026-12-15). A
    /// permission is shown only: it is fixed in System Settings, on screen.
    /// Not with VoiceOver on (`voiceOver`): the card's announcement reads
    /// the same words, and the two spoke over each other.
    static func saysStartFailure(_ cause: StartFailure, ringing: Bool, voiceOver: Bool) -> Bool {
        cause == .mind && !ringing && !voiceOver
    }

    /// The longest a can't-start message holds the call's last sounds
    /// (`VoiceAloneSpeech`): then the call finishes ending, and the
    /// message plays out on its own. Cut there, the longer ones lost
    /// their "what to do" (review of 2026-12-15).
    static let startFailureSpeechLimit: TimeInterval = 10

    /// The mind's note when the call's language is set or changed: read by
    /// it, never said. English, as every note to it is; it answers in
    /// `name`.
    static func languageNote(_ name: String, changed: Bool) -> String {
        changed ? "(The user switched this call to \(name). From now on speak \(name), and expect to hear it.)"
            : "(This call is in \(name). Speak \(name), and expect to hear it.)"
    }

    // MARK: - Hearing again

    /// Which recogniser to start when the one hearing a call ended on its
    /// own (`VoiceCall.hearingEnded`): the same one again, once; then the
    /// session's other one for its language, once; then none, and the call
    /// says it can't hear. `tried` is what was started since hearing last
    /// worked, in order; `fallback` is the other recogniser that hears the
    /// language, if there is one. `again` false: the one that ended isn't
    /// tried again (Nemotron fell behind: it would only fall behind
    /// again), and the fallback is the only try. By name, so it can be
    /// tested here.
    static func recogniserAfterEnd(ended: String, tried: [String], fallback: String?, again: Bool = true) -> String? {
        if again, !tried.contains(ended) { return ended }
        if let fallback, fallback != ended, !tried.contains(fallback) { return fallback }
        return nil
    }

    /// How long a recogniser started again has to hear before hearing
    /// counts as working again: one that ends sooner is one more failure
    /// of the same trouble, and the next step is taken
    /// (`recogniserAfterEnd`), not the first again.
    static let hearingWorksAfter: TimeInterval = 30

    /// Whether a model runs too slowly to use: it took `took` seconds over
    /// `audio` seconds of sound (heard, or made), more than
    /// `modelSlowRatio` of it. Its check when it is made ready
    /// (`VoiceNemotronModel.prepare`, `VoiceSupertonicModel.prepare`),
    /// taken again when it says slow (`readyCheckTries`). Not in a call:
    /// there the question is how late the words are (`LagWatch`).
    static func runsTooSlowly(took: Double, audio: Double) -> Bool {
        audio > 0 && took > audio * modelSlowRatio
    }

    /// Measured 2026-12-12 on this Mac: Nemotron decoding a call in real
    /// time took 20% of its time on the Neural Engine and 33% on the CPU
    /// alone (its ready check, silence, 8% and 27%), and it kept up both
    /// ways; Supertonic made a sentence in 1.4% and 4% of its length. On
    /// the same Mac with its disk full, Core ML put both on the CPU, the
    /// same work took about 25 times the CPU it takes now, and Nemotron's
    /// results came seconds late; that state wasn't measured as a ratio
    /// and can't be made again on purpose. Half is clear of all that keeps
    /// up, for a check made once on a quiet moment. In a call it isn't
    /// falling behind: on 2026-12-12 Nemotron decoded at 44 to 48% of the
    /// audio's time on a Mac loaded by builds, gave each word back 0.51 s
    /// after its end (median, 0.59 s at the 90th), and kept up, and the
    /// in-call check that used this ratio ended it twice in one evening.
    static let modelSlowRatio = 0.5

    /// How many times a ready check that says slow is made in all, a pause
    /// of `readyCheckPause` between, before the model is marked slow: a
    /// build or a replay running beside it made one check slow that the
    /// next wasn't (2026-12-12). The fastest is kept.
    static let readyCheckTries = 3
    static let readyCheckPause: TimeInterval = 2

    /// Whether a recogniser in a call has fallen behind
    /// (`NemotronRecogniser`): how late its words are, which is what the
    /// person hears. After each step it is told the audio waiting to be
    /// given it (`note(lag:at:)`, seconds of audio, at seconds of the
    /// clock). A model that keeps up has about a step's worth waiting,
    /// whatever its share of the audio's time: Nemotron at 45 to 65% of
    /// it, a tenth of a second. One slower than the audio has more waiting
    /// at every step than the one before, without end. So it has fallen
    /// behind once more than `behindLag` has been waiting at every step
    /// for `behindFor`: a moment the Mac stalls (a second or two) is caught
    /// up within it, and the words came late only then. Checked at the end
    /// of each step, so a step that runs long ends it at its end, never
    /// during it: a model that never returns is not caught here.
    struct LagWatch {
        /// Since when (the clock's seconds) every step has had more than
        /// `behindLag` waiting; nil when the last had less.
        private(set) var overSince: Double?

        /// True once it has fallen behind.
        mutating func note(lag: Double, at now: Double) -> Bool {
            guard lag > VoiceText.behindLag else {
                overSince = nil
                return false
            }
            let since = overSince ?? now
            overSince = since
            return now - since >= VoiceText.behindFor
        }
    }

    /// Two seconds of audio waiting: the words on the card and the turn's
    /// end come two seconds late, which the person feels; a step of a
    /// model that keeps up leaves a tenth.
    static let behindLag: Double = 2
    /// Five seconds of it: longer than a stall of the Mac that it catches
    /// up from (a model at half the audio's time works off a 2 s backlog
    /// in 1 s, and is under `behindLag` from the next step). A model
    /// slower than the audio, r its time over the audio's, has `behindLag`
    /// waiting after about `behindLag` / (1 - 1 / r) seconds, and is ended
    /// `behindFor` after, at the end of the step then under way: about 17
    /// s and a step into a call at 1.2 times, 9 s and a step at twice.
    static let behindFor: Double = 5

    // MARK: - Taking over

    /// How much of the audio just heard a recogniser that takes the call
    /// over (`VoiceListener.take`: a language chosen, Nemotron loaded,
    /// hearing started again) is given first. A stretch that began at or
    /// after the first sound of a word misheard it: on short turns cut from
    /// the owner's calls, Nemotron got 2 or 3 word turns right far less
    /// often begun at the sound than begun a quarter second or more before
    /// it (`docs/voice-call.md`, "Taking over"), and a take lands at the
    /// first quiet moment, which can be the moment the user starts again.
    static let leadIn: Double = 1.0

    /// Where in the fed audio the audio given to a recogniser taking over
    /// begins: `leadIn` before `now`, but never before where the last
    /// sound went quiet (plus `leadInAfterSound`), so the end of the turn
    /// already heard isn't heard again, nor before `heardFrom`, where the
    /// call last forgot what it heard (a mute, a pause).
    static func leadInStart(now: Double, lastQuiet: Double?, heardFrom: Double? = nil) -> Double {
        max(now - leadIn, (lastQuiet ?? -.infinity) + leadInAfterSound, heardFrom ?? 0, 0)
    }

    /// How far past the last sound's quiet a lead-in may begin: the gate's
    /// quiet starts as the sound falls under its threshold, a word's tail a
    /// little after.
    static let leadInAfterSound: Double = 0.15

    // MARK: - Nemotron

    /// The 25 languages Nemotron hears (its model card), each with the
    /// region Apple's recognisers list it under, so the card's menu shows
    /// one Dutch, not "Dutch" beside "Dutch (Netherlands)". The model
    /// itself knows no regions: a session in en_GB is heard as English.
    static let nemotronLanguages = [
        "bg_BG", "cs_CZ", "da_DK", "de_DE", "el_GR", "en_US", "es_ES", "et_EE", "fi_FI", "fr_FR", "hr_HR", "hu_HU",
        "it_IT", "lt_LT", "lv_LV", "mt_MT", "nl_NL", "pl_PL", "pt_PT", "ro_RO", "ru_RU", "sk_SK", "sl_SI", "sv_SE",
        "uk_UA",
    ]

    /// One token of Nemotron's, in its own seconds since its last reset:
    /// where the model emitted it, and a frame after (`NemotronRecogniser`).
    struct NemotronToken: Equatable {
        let text: String
        let start: Double
        let end: Double
    }

    /// How much later than the sound Nemotron places a word, against
    /// speech recognition on the owner's calls (2026-12-12, research): its
    /// starts by 0.28 s (median; 0.12 to 0.54 for the middle 80%), its
    /// ends by 0.12 s (-0.14 to 0.26). Taken off every time it gives, so
    /// the rules that place a result against the loudness, the voice and
    /// a mute read its results as they read Apple's.
    static let nemotronStartsLate = 0.28
    static let nemotronEndsLate = 0.12

    /// Where the words among `tokens` lie, in the same seconds, moved
    /// earlier by how late Nemotron places them, and never before `floor`
    /// (where its stretch began: nothing before a reset is in it). From
    /// the first token with a letter or digit to the end of the last;
    /// nil when there is none.
    static func nemotronSpan(of tokens: [NemotronToken], floor: Double) -> (start: Double, end: Double)? {
        func isWord(_ token: NemotronToken) -> Bool { token.text.contains { $0.isLetter || $0.isNumber } }
        guard let first = tokens.first(where: isWord), let last = tokens.last(where: isWord) else { return nil }
        let start = max(floor, first.start - nemotronStartsLate)
        let end = max(start, last.end - nemotronEndsLate)
        return (start, end)
    }

    /// How long Nemotron or Parakeet goes past its last word, heard and
    /// decoded, before it makes a final of its own (`makesOwnFinal`).
    /// Apple's recognisers end a stretch by themselves after a pause;
    /// Nemotron and Parakeet never do, and its stretch would run until the next turn's end,
    /// carrying words the call dropped (echo, someone across the room) at
    /// its start. Longer than the pauses a turn ends on (`longTurnPause`
    /// from the close, itself `Gate.closeAfter` after the sound), so a
    /// turn's own end finalizes first. A turn held for more words
    /// (`smartTurnHoldWait`, `fillersHoldWait`) may get one meanwhile: it only ends the
    /// stretch, the words after it start the next, and the turn takes both
    /// (`Heard`).
    static let ownFinalGap: Double = 3.0

    /// The sample of what Nemotron or Parakeet has been given that is `seconds` into
    /// the call's fed audio, when its first buffer began at `base`. Nil
    /// while nothing has been given (no `base` yet): nothing of it is
    /// before any point, so there is nothing to finish or forget, and
    /// everything to come is after. A missing base counted as 0 made a
    /// mute or a finalize before the first buffer of a recogniser that
    /// took over late cut the call's whole age out of the audio to come.
    static func recogniserSample(_ seconds: Double, base: Double?, rate: Double = 16_000) -> Int? {
        guard let base else { return nil }
        return Int(((seconds - base) * rate).rounded(.down))
    }

    /// Whether Nemotron's or Parakeet's stretch is over on its own: words
    /// in it, and `ownFinalGap` decoded since the last ended
    /// (`decodedThrough`, in its own seconds: the audio given it less what
    /// it holds back, or the audio its last pass read).
    static func makesOwnFinal(lastWordEnd: Double?, decodedThrough: Double) -> Bool {
        guard let lastWordEnd else { return false }
        return decodedThrough - lastWordEnd >= ownFinalGap
    }

    // MARK: - Parakeet

    /// The 25 languages Parakeet hears (its model card): the same as
    /// Nemotron's, with the same regions for the card's menu. It hears
    /// whichever of them is spoken, in any call (`parakeetScript`).
    static let parakeetLanguages = nemotronLanguages

    /// One token of Parakeet's, in the seconds of the audio its pass read:
    /// where it lies and how sure the model was of it (0 to 1).
    struct ParakeetToken: Equatable {
        let text: String
        let start: Double
        let end: Double
        let confidence: Double
    }

    /// One word of a pass: its text with its punctuation, where it lies,
    /// and how sure the model was of its least sure token with a letter or
    /// digit: a full stop after "Stop" can be far less sure than the word,
    /// and would make it look like sound (`parakeetHeard`).
    struct ParakeetWord: Equatable {
        var text: String
        let start: Double
        var end: Double
        var confidence: Double
    }

    /// A pass's tokens made into words. A token that begins with a space
    /// (or SentencePiece's "\u{2581}") begins a word, as does the first; the
    /// others join the word before. A word ends where its last letter or
    /// digit does: a punctuation token's end runs to the end of the audio
    /// read, so "Yeah." ended seconds after the word did. A word with no
    /// letter or digit (a lone mark) is left out.
    static func parakeetWords(_ tokens: [ParakeetToken]) -> [ParakeetWord] {
        func hasLetters(_ text: String) -> Bool { text.contains { $0.isLetter || $0.isNumber } }
        var words: [ParakeetWord] = []
        for token in tokens {
            let begins = words.isEmpty || token.text.hasPrefix(" ") || token.text.hasPrefix("\u{2581}")
            let text = begins ? token.text.trimmingCharacters(in: CharacterSet(charactersIn: " \u{2581}")) : token.text
            if begins {
                // A word begun with a mark alone is as sure as its letters.
                words.append(ParakeetWord(text: text, start: token.start, end: token.end,
                                          confidence: hasLetters(text) ? token.confidence : 1))
                continue
            }
            words[words.count - 1].text += text
            if hasLetters(text) {
                words[words.count - 1].confidence = min(words[words.count - 1].confidence, token.confidence)
                words[words.count - 1].end = token.end
            }
        }
        return words.filter { hasLetters($0.text) }
    }

    /// What a read heard, less a guess at sound: a read of one or two
    /// words none of which the model is surer of than `parakeetLeastSure`
    /// is no words. Over the voice's echo, and in a quiet room, it wrote a
    /// word or two at a time ("yeah", "okay", "mm") that the next reads
    /// took away again; shown, each began or kept up a turn, and one that
    /// stood could stop the voice or be sent as the user's "yes"
    /// (`docs/voice-call.md`, "Parakeet").
    static func parakeetHeard(_ words: [ParakeetWord]) -> [ParakeetWord] {
        guard (1...2).contains(words.count), words.allSatisfy({ $0.confidence < parakeetLeastSure }) else { return words }
        return []
    }

    /// How sure Parakeet must be of one of a short read's words for it to
    /// count (`parakeetHeard`). Chosen again on 2026-12-13, with faint
    /// words dropped (`FaintWords`) and marks no longer counted: in the
    /// nine recordings' replay no floor made 18 more turns of no sound of
    /// the user's over the voice, 4 more in quiet and 5 more stops with
    /// the gate shut, and ended the user's turns about 0.7 s later
    /// (median); the 55 short real turns, each read whole, lose none at
    /// 0.4 (`docs/voice-call.md`, "Parakeet").
    static let parakeetLeastSure: Double = 0.4

    /// The language Parakeet is told, as FluidAudio's `Language` names it.
    /// That hint only says which script its words may be written in, and
    /// every Latin-script language's is the same, but for three that also
    /// take out words: French blocks English function words, Czech and
    /// Slovak each other's letters. So a call in any Latin-script language
    /// tells it "en", the plain Latin script (the hint every measurement
    /// gave it), and a Dutch or English aside in a French call is heard;
    /// Russian, Ukrainian and Bulgarian get their own (Cyrillic), Greek its
    /// own. The call's language says which script, which voice speaks and
    /// what the mind is told; which language is heard is the model's.
    static func parakeetScript(_ language: String) -> String {
        switch languageCode(language) {
        case "ru", "uk", "bg": languageCode(language)
        case "el": "el"
        default: "en"
        }
    }

    /// How often Parakeet reads the turn again, from its first sound: each
    /// read gives every word so far, and a word showed 0.04 s after its
    /// end (median) at this step on the owner's calls, settling 0.07 s
    /// after (`docs/voice-call.md`, "Parakeet").
    static let parakeetStep: Double = 0.25

    /// How much audio Parakeet keeps when a read found no words: the second
    /// before now, so a word just begun is read whole next time, and the
    /// quiet before a turn isn't read again and again. Once a read has
    /// words, its stretch is kept whole until its final.
    static let parakeetKeepsBeforeWords: Double = 1.0

    /// How many samples to drop from the front of a stretch of `count`
    /// that a read found no words in, keeping `parakeetKeepsBeforeWords`.
    static func parakeetDrop(count: Int, hasWords: Bool, rate: Double = 16_000) -> Int {
        hasWords ? 0 : max(0, count - Int(parakeetKeepsBeforeWords * rate))
    }
}

/// The one voice call card there may be (`VoiceCallCard.open`), across
/// every session and every window: "There should always be just one voice
/// window open" (the owner, 2026-12-12). A card opening is the one from
/// then on, and the card that was up, whatever it was showing (a failed
/// call's reason, a missed call), is handed back to be closed, its place
/// given to the new one. Holds the card it has, so a card left showing
/// why its call ended can still be closed after its call has gone.
///
/// Before it, a failed call's card stayed until closed while the call
/// itself was over, so the next call, a ring or a second failure each
/// opened a card of their own beside it: three on screen at once.
@MainActor
final class VoiceCardSlot<Card: AnyObject> {
    private(set) var shown: Card?

    /// `card` opens: it is the one now. The card it takes the place of, if
    /// another was up, to be closed where it stands.
    func open(_ card: Card) -> Card? {
        defer { shown = card }
        return shown === card ? nil : shown
    }

    /// `card` has closed: the slot is empty, unless another card has
    /// taken it since.
    func closed(_ card: Card) {
        if shown === card { shown = nil }
    }

    /// `card`, if it is still the one on screen; nil once another has
    /// taken its place (and closed it) or it has closed. A card handed on
    /// (a ring's card kept as the missed call, a missed call's card turned
    /// into the call) is reused only through this: a call turned into a
    /// card that had given way went on live, microphone on, with no card
    /// on screen (2026-12-13 review).
    func stillShown(_ card: Card?) -> Card? {
        guard let card, shown === card else { return nil }
        return card
    }
}

/// The patterns `VoiceText` reads a piece out loud by, made once. Each is a
/// fixed literal; one that didn't compile would match nothing rather than
/// crash the call (`force_try` in `.swiftlint.yml`), and
/// `VoiceTextTests` would see the words it should have changed.
private enum Spoken {
    /// A version: three or more numbers with dots.
    static let version = pattern(#"(?<![\d.])\d+(?:\.\d+){2,}(?![\d]|\.\d)"#)
    /// A number of three to nine digits, not glued to letters.
    static let long = pattern(#"(?<![\p{L}\d.,])\d{3,9}(?![\p{L}\d]|[.,]\d)"#)
    /// An abbreviation of one or two letters a part ("U.S.", "Ph.D.").
    static let abbreviations = pattern(#"(?<![\p{L}\d.])\p{L}{1,2}\.(?:\p{L}{1,2}\.)+"#)
    /// A file name's or a domain's dot, between letters.
    static let dot = pattern(#"(?<=\p{L})\.(?=\p{L}{1,5}\b)"#)

    private static func pattern(_ text: String) -> NSRegularExpression? {
        try? NSRegularExpression(pattern: text)
    }

    static func matches(_ pattern: NSRegularExpression?, in text: String) -> [NSTextCheckingResult] {
        pattern?.matches(in: text, range: NSRange(text.startIndex..., in: text)) ?? []
    }
}
