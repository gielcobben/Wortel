import Foundation

/// A voice call's scorecard: one line of counts and times at its end, in
/// the log and in `voice-scorecards.jsonl` in the data folder
/// (`docs/voice-call.md`, "The scorecard", has every key). Kept on this
/// Mac, never sent. Built from the call's own event marks, the same fixed-word
/// lines a recording's events file holds (`VoiceListener.mark`), so a
/// count means the same in a call and in its recording; never words of
/// the call. Pure: `add` takes one mark at a time, `record` makes the line.
struct VoiceScorecard {
    var turnsAnswered = 0
    var turnsNoWords = 0
    var turnsFillers = 0
    /// Turns with words and no gate opening since the turn before: the
    /// voice's echo or the room, taken for the user.
    var phantomTurns = 0
    var echoDrops = 0
    var echoWords = 0
    var faintDrops = 0
    var afarDrops = 0
    /// Replies taken back once under way: the user went on (`wentOn`), or
    /// late words of the turn came (`late`).
    var takenBack: [String: Int] = [:]
    /// Replies started before the turn ended and thrown away, by why
    /// (`VoiceText.SpeculationEnd`), a call's end left out.
    var speculationsThrown: [String: Int] = [:]
    var stopsGateOpen = 0
    var stopsGateShut = 0
    /// Turns the user went on after, a reply taken back, by what ended the
    /// turn (`VoiceText.TurnPauseBy`: `rule`, `hold`, `smart`).
    var cutOffs: [String: Int] = [:]
    var smartWaits = 0
    var updatesTold = 0
    var updatesHeld = 0
    /// The longest an update waited from coming to being told, seconds.
    var updateLongestWait: Double = 0
    var callBacksArmed = 0
    /// From a turn's end (its hand-on) to the reply's first sound, seconds.
    var replyLatencies: [Double] = []
    /// Turn ends whose wait for recognition ran to `recognitionLag`.
    var catchUpLimits = 0
    var recogniserFellBehind = 0
    var recogniserStarts = 0
    var deviceChanges = 0
    var mutes = 0
    var pauses = 0
    var keptTurns = 0
    var mindErrors = 0
    var shadowEvents = 0
    var shadowDiffers = 0
    var shadowBreaks = 0
    var shadowOdd = 0

    // What a count needs to remember between marks.
    private var gateOpenedSinceTurn = false
    private var lastTurnEnd: (at: Double, by: String)?
    private var replyFrom: Double?
    private var updatesWaiting: [Double] = []
    private var lastFaintFrom: String?
    private var lastAfarFrom: String?
    private var lastKeptMute: Double?

    /// One mark, `event` at `at` seconds of the call's audio.
    mutating func add(_ event: String, at: Double) {
        let parts = event.split(separator: " ")
        func value(_ key: String) -> String? {
            parts.first { $0.hasPrefix(key + "=") }.map { String($0.dropFirst(key.count + 1)) }
        }
        func number(_ key: String) -> Int { value(key).flatMap(Int.init) ?? 0 }
        func starts(_ prefix: String) -> Bool { event == prefix || event.hasPrefix(prefix + " ") }
        if starts("gate open") {
            gateOpenedSinceTurn = true
        } else if starts("turn end") {
            let words = number("words")
            if words == 0 {
                turnsNoWords += 1
            } else if !gateOpenedSinceTurn {
                phantomTurns += 1
            }
            if value("wait") == "limit" { catchUpLimits += 1 }
            gateOpenedSinceTurn = false
            lastTurnEnd = (at, value("by") ?? "rule")
        } else if starts("turn dropped fillers") || starts("turn fillers trailed off") {
            turnsFillers += 1
        } else if starts("reply") {
            if let kind = value("kind") {
                if kind == "update" {
                    updatesTold += updatesWaiting.count
                    if let first = updatesWaiting.min() { updateLongestWait = max(updateLongestWait, at - first) }
                    updatesWaiting = []
                } else {
                    turnsAnswered += 1
                    replyFrom = lastTurnEnd?.at ?? at
                }
            } else if starts("reply taken back"), let why = value("why") {
                takenBack[why, default: 0] += 1
                if why == "wentOn" || why == "late" { cutOffs[lastTurnEnd?.by ?? "rule", default: 0] += 1 }
                replyFrom = nil
            }
        } else if starts("speculation kept") {
            turnsAnswered += 1
            replyFrom = lastTurnEnd?.at ?? at
        } else if starts("speculation thrown"), let why = value("why"), why != "ended" {
            speculationsThrown[why, default: 0] += 1
        } else if starts("voice audible") {
            if let from = replyFrom {
                replyLatencies.append(max(0, at - from))
                replyFrom = nil
            }
        } else if starts("stop") {
            if value("gate") == "shut" { stopsGateShut += 1 } else { stopsGateOpen += 1 }
            replyFrom = nil
        } else if starts("echo dropped") || starts("echo turn") {
            echoDrops += 1
            echoWords += number("words")
        } else if starts("level faint") {
            // A mark each time a stretch's words change: one drop a stretch.
            if value("from") != lastFaintFrom { faintDrops += 1 }
            lastFaintFrom = value("from")
        } else if starts("level words") {
            // `in`, `out` or `would-out`: only words kept out count.
            if parts.last == "out", value("from") != lastAfarFrom {
                afarDrops += 1
                lastAfarFrom = value("from")
            }
        } else if starts("smart wait") {
            smartWaits += 1
        } else if starts("update queued") {
            updatesWaiting.append(at)
        } else if starts("update held") {
            updatesHeld += 1
        } else if starts("callback armed") {
            callBacksArmed += 1
        } else if starts("recogniser") {
            recogniserStarts += 1
        } else if starts("recognition ended") {
            if value("why") == "fell-behind" { recogniserFellBehind += 1 }
        } else if starts("device change") {
            deviceChanges += 1
        } else if starts("mute") {
            // A mute is the microphone's (2026-12-13): the voice talks on,
            // and a reply's clock with it. Right after `heard kept why=mute`
            // (calls before the review of 35c9a012), the same mute.
            if lastKeptMute.map({ at - $0 < 0.01 }) != true { mutes += 1 }
        } else if (starts("paused") && !starts("paused ignored")) || starts("sleep") {
            // `paused ignored` (now `pause ignored`) is a turn heard while
            // paused, no pause of its own (review of 35c9a012).
            // A reply's clock stops at a pause (a sleep, in calls before
            // 2026-12-13): the voice is held, and the next sound (a reply
            // carried on, an update told after the resume, 21 s later) is
            // no reply's wait (2026-12-13 calls: 22.7 s and 16.9 s that
            // weren't).
            replyFrom = nil
            pauses += 1
        } else if starts("heard kept") {
            keptTurns += 1
            // A mute that kept the turn is marked so alone.
            if value("why") == "mute" {
                mutes += 1
                lastKeptMute = at
            }
        } else if starts("mind error") {
            mindErrors += 1
        } else if starts("core: summary") {
            shadowEvents = number("events")
            func total(_ key: String) -> Int {
                guard let start = event.range(of: key + "=[")?.upperBound,
                      let end = event[start...].firstIndex(of: "]") else { return 0 }
                return event[start..<end].split(separator: ",").reduce(0) { sum, item in
                    sum + (item.split(separator: ":").last.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) } ?? 0)
                }
            }
            shadowDiffers = total("differs")
            shadowBreaks = total("breaks")
            shadowOdd = total("odd")
        }
    }

    /// How a call ended without the owner or the mind asking, as a fixed
    /// code, from the words `VoiceCall.end(by:)` and `fail(by:)` log; nil
    /// when the owner (a button, the menu, the command, End & Answer, a
    /// press, closing the session) or the mind (a tool) asked. `unknown` for words this doesn't
    /// know, so a new way is never counted as asked for.
    static func endedByItself(_ by: String) -> String? {
        switch by {
        case "the card's button", "the menu bar", "the Start Voice Call command", "End & Answer",
             "a press during the call-back's goodbye", "a tool", "its session closing":
            nil
        case "another card opening": "cardReplaced"
        case "the ring running out": "ringRanOut"
        case "a start that failed": "startFailed"
        case "an answer that failed": "answerFailed"
        case "a device change that failed": "deviceFailed"
        // Calls before 2026-12-13, when a mute held the voice too.
        case "an error while muted for a reply": "errorBeforeCallBack"
        case "an error while ringing": "ringFailed"
        default: "unknown"
        }
    }

    /// What the record says of the call beside its counts.
    struct Call {
        var started: Date
        var seconds: Double
        var recogniser: String
        var language: String
        var endedBy: String
        var callBack: Bool
    }

    /// The scorecard's line: one JSON object, keys sorted, counts and times
    /// only. `calendar` places `started` in local time.
    func record(_ call: Call, calendar: Calendar = .current) -> String {
        let latencies = replyLatencies.sorted()
        func quantile(_ p: Double) -> Double? {
            latencies.isEmpty ? nil : latencies[min(latencies.count - 1, Int(Double(latencies.count) * p))]
        }
        func rounded(_ value: Double?) -> Any { value.map { ($0 * 1000).rounded() / 1000 } ?? NSNull() }
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: call.started)
        let started = String(format: "%04d-%02d-%02dT%02d:%02d:%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
                             parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
        let object: [String: Any] = [
            "started": started,
            "seconds": rounded(call.seconds),
            "recogniser": call.recogniser,
            "language": call.language,
            "endedBy": call.endedBy,
            "endedByItself": Self.endedByItself(call.endedBy) ?? NSNull(),
            "callBack": call.callBack,
            "turnsAnswered": turnsAnswered,
            "turnsNoWords": turnsNoWords,
            "turnsFillers": turnsFillers,
            "phantomTurns": phantomTurns,
            "echoDrops": echoDrops,
            "echoWords": echoWords,
            "faintDrops": faintDrops,
            "afarDrops": afarDrops,
            "takenBack": takenBack,
            "speculationsThrown": speculationsThrown,
            "stopsGateOpen": stopsGateOpen,
            "stopsGateShut": stopsGateShut,
            "cutOffs": cutOffs,
            "smartWaits": smartWaits,
            "updatesTold": updatesTold,
            "updatesHeld": updatesHeld,
            "updateLongestWait": rounded(updatesTold > 0 ? updateLongestWait : nil),
            "callBacksArmed": callBacksArmed,
            "replyLatencyMedian": rounded(quantile(0.5)),
            "replyLatencyP90": rounded(quantile(0.9)),
            "replyLatencyMost": rounded(latencies.last),
            "catchUpLimits": catchUpLimits,
            "recogniserFellBehind": recogniserFellBehind,
            "recogniserStarts": recogniserStarts,
            "deviceChanges": deviceChanges,
            "mutes": mutes,
            "pauses": pauses,
            "keptTurns": keptTurns,
            "mindErrors": mindErrors,
            "shadowEvents": shadowEvents,
            "shadowDiffers": shadowDiffers,
            "shadowBreaks": shadowBreaks,
            "shadowOdd": shadowOdd,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Where scorecards go, one line a call.
    static var file: URL { DataDirectory.file("voice-scorecards.jsonl") }
    /// The file's cap: past it, the older half of its lines go.
    static let fileLimit = 512 * 1024

    /// `line` appended to `url`, the oldest half of the lines dropped first
    /// when the file has reached `limit` bytes (about 500 calls at 1 KB a
    /// line), so it never grows without bound. Main thread: one small
    /// write at a call's end.
    static func append(_ line: String, to url: URL = file, limit: Int = fileLimit) {
        var text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        if text.utf8.count + line.utf8.count >= limit {
            let lines = text.split(separator: "\n")
            text = lines.suffix(lines.count / 2).joined(separator: "\n") + (lines.count > 1 ? "\n" : "")
        }
        text += line + "\n"
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// How many of `heard`'s words are among what the voice was saying
    /// (`said`, the pieces sounding then): words heard with the gate shut
    /// over the voice that are its own, heard back. Case and punctuation
    /// aside; counts only.
    static func wordsInVoice(heard: String, said: [String]) -> Int {
        let saying = Set(said.flatMap { VoiceText.words($0) })
        return VoiceText.words(heard).filter { saying.contains($0) }.count
    }
}

/// A replay's numbers for one recording, and the baseline they are judged
/// against (`scripts/replay-voice-turns.sh --baseline`, `docs/voice-call.md`,
/// "The replay's baseline"). Counts and seconds only.
enum VoiceReplayScore {
    /// Which way a metric gets worse, for the ones a baseline judges.
    enum Worse { case higher, lower }

    /// The metrics, and which way each gets worse; nil for those only
    /// reported.
    static let metrics: [(name: String, worse: Worse?)] = [
        ("userTurns", .lower),
        ("phantomVoice", .higher),
        ("phantomQuiet", .higher),
        ("emptyTurns", .higher),
        ("stopsGateShut", .higher),
        ("stopsGateOpen", nil),
        ("turnEndMedian", .higher),
        ("faintDrops", nil),
        ("speculationsKept", nil),
    ]

    /// A turn as a replay ended it: where, and its words.
    struct Turn { var at: Double; var words: Int }

    /// The metrics of one run. `gate` is each change of the gate (`run`:
    /// how long the sound or the quiet had lasted when it changed),
    /// `voiceAudible(from, to)` whether the voice sounded in that stretch,
    /// `verdicts` what the call would have done with words over the voice
    /// (`stops`, `stops (gate open)`, others), at their times.
    static func measure(turns: [Turn], gate: [(at: Double, open: Bool, run: Double)],
                        voiceAudible: (Double, Double) -> Bool, faintDrops: Int,
                        verdicts: [(at: Double, verdict: String)], speculationsKept: Int) -> [String: Double] {
        var user = 0, phantomVoice = 0, phantomQuiet = 0, empty = 0
        var ends: [Double] = []
        var previous = 0.0
        for turn in turns {
            defer { previous = turn.at }
            if turn.words == 0 { empty += 1; continue }
            let opened = gate.contains { $0.open && $0.at > previous && $0.at <= turn.at }
            if opened {
                user += 1
                if let close = gate.last(where: { !$0.open && $0.at <= turn.at }) {
                    ends.append(turn.at - (close.at - close.run))
                }
            } else if voiceAudible(previous, turn.at) {
                phantomVoice += 1
            } else {
                phantomQuiet += 1
            }
        }
        var open = 0, shut = 0
        var last: Double?
        for (at, verdict) in verdicts where verdict == "stops" || verdict == "stops (gate open)" {
            defer { last = at }
            guard last.map({ at - $0 > 1.5 }) ?? true else { continue }
            if verdict == "stops" { shut += 1 } else { open += 1 }
        }
        return [
            "userTurns": Double(user), "phantomVoice": Double(phantomVoice), "phantomQuiet": Double(phantomQuiet),
            "emptyTurns": Double(empty), "stopsGateShut": Double(shut), "stopsGateOpen": Double(open),
            "turnEndMedian": median(ends) ?? 0, "faintDrops": Double(faintDrops),
            "speculationsKept": Double(speculationsKept),
        ]
    }

    static func median(_ values: [Double]) -> Double? {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return nil }
        let middle = sorted.count / 2
        return sorted.count % 2 == 1 ? sorted[middle] : (sorted[middle - 1] + sorted[middle]) / 2
    }

    /// Several runs of one recording: each metric's median, and its spread
    /// (the most less the least).
    static func summary(_ runs: [[String: Double]]) -> [String: (median: Double, spread: Double)] {
        var out: [String: (Double, Double)] = [:]
        for (name, _) in metrics {
            let values = runs.compactMap { $0[name] }
            guard let middle = median(values), let low = values.min(), let high = values.max() else { continue }
            out[name] = (middle, high - low)
        }
        return out
    }

    /// The least a metric may move before it counts: one turn or stop, or
    /// a tenth of a second.
    static func floor(_ name: String) -> Double { name == "turnEndMedian" ? 0.1 : 1 }

    /// A recording's baseline: each metric's median and how far it may
    /// move (the spread measured when it was made, at least `floor`).
    struct Entry: Codable, Equatable {
        var recogniser: String
        var runs: Int
        var median: [String: Double]
        var tolerance: [String: Double]
    }

    static func entry(recogniser: String, runs: [[String: Double]]) -> Entry {
        let summed = summary(runs)
        return Entry(recogniser: recogniser, runs: runs.count,
                     median: summed.mapValues(\.median),
                     tolerance: Dictionary(uniqueKeysWithValues: summed.map { ($0.key, max($0.value.spread, floor($0.key))) }))
    }

    /// The metrics worse than the baseline beyond its tolerance, each as
    /// `name now (baseline ± tolerance)`.
    static func worse(_ now: [String: Double], than base: Entry) -> [String] {
        metrics.compactMap { name, worse in
            guard let worse, let value = now[name], let median = base.median[name] else { return nil }
            let tolerance = base.tolerance[name] ?? floor(name)
            let bad = worse == .higher ? value > median + tolerance : value < median - tolerance
            return bad ? String(format: "%@ %.2f (baseline %.2f ± %.2f)", name, value, median, tolerance) : nil
        }
    }
}
