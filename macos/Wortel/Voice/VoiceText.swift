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
    static func pieces(from buffer: String, isFirstOfReply: Bool) -> (pieces: [String], rest: String) {
        var pieces: [String] = []
        var start = buffer.startIndex
        var index = buffer.startIndex
        var first = isFirstOfReply
        while index < buffer.endIndex {
            let character = buffer[index]
            let next = buffer.index(after: index)
            let followedBySpace = next < buffer.endIndex && buffer[next].isWhitespace
            var ends = false
            if character == "\n" {
                ends = true
            } else if ".!?".contains(character), followedBySpace {
                ends = !endsInAbbreviation(buffer[start..<next])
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

    private static func endsInAbbreviation(_ text: Substring) -> Bool {
        guard let last = text.split(whereSeparator: \.isWhitespace).last else { return false }
        return abbreviations.contains(last.lowercased())
    }

    private static func wordCount(_ text: Substring) -> Int {
        text.split(whereSeparator: \.isWhitespace).count
    }

    // MARK: - Making a piece speakable

    /// `piece` with what a voice would read out wrongly taken out: Markdown's
    /// emphasis, headings, list markers and code marks, a link's address (its
    /// words stay), and a bare address altogether. The model is asked not to
    /// write any of it; this is for what gets through.
    static func speakable(_ piece: String) -> String {
        var text = piece
        // A link keeps its words: [the docs](https://…) is "the docs".
        text = text.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        text = text.replacingOccurrences(of: #"https?://\S+"#, with: "", options: .regularExpression)
        // Headings and list markers at the start of the piece.
        text = text.replacingOccurrences(of: #"^\s*(#{1,6}|[-*+]|\d+[.)])\s+"#, with: "", options: .regularExpression)
        for mark in ["**", "__", "`", "*"] {
            text = text.replacingOccurrences(of: mark, with: "")
        }
        return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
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

    // MARK: - Backchannels

    /// What a listener says to show they are listening, not to take a turn: a
    /// sound like this while the voice is talking doesn't stop it.
    private static let backchannels: Set<String> = [
        "mm", "mhm", "mm-hm", "mmhm", "hm", "hmm", "uh-huh", "uh huh", "yeah", "yep", "yes",
        "ok", "okay", "right", "sure", "ja", "oke",
    ]

    /// Whether `text`, heard while the voice was talking, is someone taking a
    /// turn rather than a backchannel or nothing at all.
    static func takesTurn(_ text: String) -> Bool {
        let words = text.lowercased()
            .components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "-")).inverted)
            .filter { !$0.isEmpty }
        guard !words.isEmpty else { return false }
        if words.count <= 2, backchannels.contains(words.joined(separator: " ")) { return false }
        if words.count == 1, backchannels.contains(words[0]) { return false }
        return true
    }

    /// The words of `text`, lowercased, without punctuation.
    static func words(_ text: String) -> [String] {
        text.lowercased()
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
    /// a pause for thought, not the end.
    private static let continuing: Set<String> = [
        "and", "but", "so", "or", "because", "then", "the", "a", "an", "to", "of", "for",
        "with", "in", "on", "at", "from", "that", "which", "if", "is", "are", "was", "my",
        "your", "this", "um", "uh", "uhm", "like", "maybe", "also", "en", "maar", "dus",
        "de", "het", "een", "van", "met", "dat", "die", "eh", "ehm",
    ]

    // MARK: - Sleep

    /// What wakes a sleeping call (the `sleep` tool), as the user would say
    /// it. "Wortel" is easily misheard, so it isn't the only one.
    static let wakePhrases = ["hey claude", "hi claude", "okay claude", "ok claude", "wake up", "hey wortel", "i'm back", "im back"]

    /// Whether a turn heard while sleeping wakes the call, and if so what
    /// was said after the wake phrase (empty when nothing was): nil when it
    /// doesn't wake it.
    static func afterWake(_ turn: String) -> String? {
        let spoken = turn.lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'")
            .components(separatedBy: CharacterSet.letters.union(CharacterSet(charactersIn: "'")).inverted)
            .filter { !$0.isEmpty }
        let original = turn.split(whereSeparator: \.isWhitespace)
        for phrase in wakePhrases {
            let words = phrase.split(separator: " ").map(String.init)
            guard words.count <= spoken.count else { continue }
            for start in 0...(spoken.count - words.count) where Array(spoken[start..<start + words.count]) == words {
                // The rest, as said, if the words line up one to one.
                let after = start + words.count
                guard original.count == spoken.count else {
                    return spoken[after...].joined(separator: " ")
                }
                return original[after...].joined(separator: " ")
                    .trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))
            }
        }
        return nil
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
            return "Nothing in this call so far mentions \(terms.sorted().joined(separator: ", ")). Only this call is kept; earlier calls are not."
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
        case .sent: who = "you sent Claude Code"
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

    static func dropping(handed: [String], from text: String) -> String {
        guard let last = handed.last else { return text }
        let tokens = text.split(whereSeparator: \.isWhitespace)
        guard !tokens.isEmpty else { return "" }
        let place = handed.count - 1
        let low = max(0, place - 3), high = min(tokens.count - 1, place + 2)
        guard low <= high else { return dropping(handed.count, wordsFrom: text) }
        let nearestFirst = (low...high).sorted { abs($0 - place) < abs($1 - place) }
        if let end = nearestFirst.first(where: { token(tokens[$0]) == last }) {
            return tokens.dropFirst(end + 1).joined(separator: " ")
        }
        return dropping(handed.count, wordsFrom: text)
    }

    /// Where a call's card is: out, as it is, or shrunk into the titlebar's
    /// call button.
    enum CardPlace: Equatable { case out, inButton }

    /// Shrunk into the call button only while the call is asleep and that
    /// button can be seen. Otherwise the whole card, at its size and where
    /// it was: a window closed or hidden, or Wortel behind another app,
    /// never makes it smaller. A small pill stood in for it for an hour
    /// (2026-12-11) and was taken out: the owner wants the card as it is.
    static func cardPlace(asleep: Bool, buttonInView: Bool) -> CardPlace {
        asleep && buttonInView ? .inButton : .out
    }

    /// Whether `heard` is the voice's echo once the voice is quiet
    /// (finished, or paused by someone talking over it): what recognition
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

    /// How long a pause after `turn` ends it: the normal pause, or a longer
    /// one when the turn stops in the middle of a sentence ("so I want to",
    /// "and um,"), so a moment to think isn't taken for the end.
    static func pauseToEndTurn(after turn: String) -> TimeInterval {
        let trimmed = turn.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = words(trimmed).last else { return 0.7 }
        if trimmed.hasSuffix(",") || continuing.contains(last) { return 1.5 }
        return 0.7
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
    }

    /// The current turn of the transcript tail `data`, read back to the
    /// user's last message (a prompt, not a tool result).
    static func claudeActivity(_ data: Data) -> ClaudeActivity {
        var activity = ClaudeActivity()
        for entry in AgentAnswer.entries(data) {
            if entry["isSidechain"] as? Bool == true || entry["isMeta"] as? Bool == true { continue }
            let type = entry["type"] as? String
            guard type == "assistant" || type == "user" else { continue }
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

    private static func date(_ stamp: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: stamp) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: stamp)
    }

    private static func cut(_ text: String) -> String {
        text.count > updateLimit ? String(text.prefix(updateLimit)) + "\n(cut here: the rest is in the terminal)" : text
    }
}
