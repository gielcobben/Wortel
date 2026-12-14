// Replays a recorded voice call (Debug's Record This Call, `VoiceRecorder`)
// through the real turn rules, and says where each turn ended in the
// recording's own time. With a marks file it counts the turns cut off
// mid-thought and the time from the last sound to each turn's end.
// `docs/voice-call.md`, "Recording a call", has the whole of it.
//
// Run it with its wrapper, which builds it with the app's own voice files
// (`Wortel/Voice/VoiceText.swift`, `VoiceAudio.swift`, `VoiceListener.swift`
// and what they need) and FluidAudio, so the gate and the turn's end are the
// app's, not a copy:
//
//   scripts/replay-voice-turns.sh <recording.caf> [--gate-only] [--marks <file>]
//                                 [--pause short|normal|long] [--words] [--smart]
//                                 [--recogniser speech|dictation|nemotron|parakeet]
//                                 [--language <id>] [--models <folder>] [--rules]
//                                 [--results <file>]
//
// The recordings are in the app's data folder, in `voice-recordings/`:
// `~/Library/Application Support/Wortel Dev/voice-recordings/` for a Debug
// build on its own folder, `.../Wortel/voice-recordings/` on a Mac whose
// Debug builds share the usual one. Each is `<date>-<time>.caf`, with
// `<date>-<time>-events.txt` beside it, which this reads for the voice's
// sound (the gate takes louder over it), the pause setting, the language and
// the microphone's buffer length.
//
// Two modes.
//
// --gate-only: the loudness gate (`VoiceText.Gate`, fed the audio window by
// window as `VoiceAudio` measures it) and the pause that ends a turn
// (`VoiceText.pauseToEndTurn`, as for a turn that sounds finished, times the
// pause setting), with no speech recognition: every sound is a turn, a turn
// never waits for recognition to catch up, and the longer pause after "and"
// or a comma is never taken. Quick (seconds for a long call), needs no
// permission, and runs anywhere.
//
// Full (the default): the real `VoiceListener`, fed the recording a buffer
// at a time in real time, through `SpeechAnalyzer` as a call feeds it, with
// the voice's sound set when the events file says it was. A recording of
// ten minutes takes ten minutes: the listener's waits are timers on the
// clock. It asks for no permission: `SpeechAnalyzer` ran from a plain shell
// with Speech Recognition's status undetermined (2026-12-12, a 218 s
// recording), so nothing is checked first. Where Speech Recognition was
// refused it hasn't been tried. The hints recognition is given are the fixed ones (Claude Code, Claude,
// Wortel): the session's name and folder, which a call adds, aren't
// recorded. The first run for a language may download its model.
//
// --recogniser and --language: which recogniser hears it (`VoiceRecogniser`)
// and in what language, in full mode. By default what the events file's
// `setup` line says (`recogniser=`, `language=`), or speech recognition in
// en-US with no events file; a recording made before 2026-12-12 has no
// `recogniser=` and was heard by speech recognition.
//
// --recogniser nemotron hears it with Nemotron (`NemotronRecogniser`), the
// app's own, loaded from `--models <folder>` (the folder FluidAudio keeps
// `nemotron-labs-unified-asr/coreml` in) or else from the app's data folder
// once Settings has made it ready. Its first load on a Mac compiles the
// model for the Neural Engine, which takes minutes. --recogniser parakeet
// hears it with Parakeet (`ParakeetRecogniser`) the same way, `--models`
// then being the folder its files are in (`parakeet-tdt-0.6b-v3`).
//
// --results <file>: a line for every change of the turn's words, as the
// call is told of them (`words`): where in the recording, final or guess,
// how many words, whether the voice was audible (the events file) and the
// gate open, and what the call would do with them over the voice
// (`VoiceCall.wordsArrived`, less its echo test, which needs what the
// voice said: "nod", "stops (gate open)", or `VoiceText.ungatedStop`'s
// verdict), then the words. With Parakeet, a line too for every result it
// hands on (`parakeet`): final or guess, its start and end, its words,
// the least and the mean of its words' confidence, voice, gate, text. For
// finding what each recogniser makes of the voice's echo; the file holds
// what was said, so it stays beside the recording.
//
// With --words, a turn whose words looked whole before it ended
// (`VoiceListener.onProbablyFinished`) says what a speculation on them
// would have come to (`VoiceText.speculationStep`): kept, or thrown away
// as revised or as the user going on, up to `speculationsPerTurn` a turn.
// Whether the call would have started one at all (the mind free, the voice
// quiet) a replay can't know: these are the most there could have been.
//
// --rules (with --words): under each turn, what the call's own word rules
// make of its words (`VoiceText`): a wake phrase (`afterWake`), a stop
// (`asksToStop`), fillers alone (`onlyFillers`), a closing phrase
// (`closesHeldTurn`, as if held at the words before it), and the long pause
// for unfinished words (`pauseToEndTurn`). For checking a language's words
// against what a recogniser makes of them.
//
// The marks file is written by hand, after listening to the recording: one
// time a line, in seconds into the recording (or minutes:seconds), where you
// paused mid-thought; `end` after the time for where a turn really ended
// (your last word). `#` starts a comment.
//
//   # 2026-12-11-143012
//   12.4          so I want to... (paused)
//   31.0 end
//   1:02.5 pause
//
// A mark belongs to the pause the gate heard around it: from half a second
// before the quiet began until the sound came back. A pause mark is a
// cut-off when a turn ended in its pause; an end mark gets the time from the
// last sound to the turn's end in its pause, or "not ended there".
//
// --smart: Smart Turn (`VoiceTurnDetector`, the app's own, with the model
// from `Resources/SmartTurn.mlpackage`, compiled by the wrapper) judges each
// pause, and its policy (`VoiceText.smartTurnPause`) ends turns of its own
// beside today's rule; with a marks file both are counted. In --gate-only it
// is asked at every close the gate hears, on the turn's audio from its first
// sound (less `VoiceText.smartTurnPreRoll`) to the close, the turn being
// today's rule's, as the app's watching mode has it. With no words, every
// sound is taken for speech whose words sound finished, so the policy is
// the model's: "complete" its short pause, "not complete" its long wait.
// That asks the model about every sound, which the app never does (it waits
// for words): a cough's or a key's probability means nothing. In full mode
// the listener judges as in a call, and its `smart` events are read back:
// the policy's turn ends are placed at the close plus the policy's pause.
//
// The user's level (`VoiceText.UserLevel`, `VoiceListener.gateKnowsTheUser`):
// both modes learn it as the listener does and print, among the turns, a
// `level at` line for when it became known and for each sound. In
// --gate-only that is every sound: its loudest window, the user's level then,
// the level it had to reach, and whether it was let in or KEPT OUT (or, with
// `gateKnowsTheUser` false, watching only, WOULD BE KEPT OUT: the turns are
// then the gate's as before, and a second gate beside it has the level). With no
// words there, a turn counts towards the level when the call ended a turn
// with words within its sound and 1.5 s after it (the events file). In full
// mode a turn with words counts when the call ended one with words within
// 1.5 s of it, and the lines are the listener's own
// events: each sound kept out, and each lot of words heard with the gate
// shut and the voice quiet, with its peak, the user's level and `in`, `out`
// or `would-out`.

import AVFAudio
import Foundation
import Speech
import os

/// A gate change: opened (the sound began `run` before `at`) or closed (the
/// quiet began `run` before `at`).
struct GateChange {
    let at: Double
    let open: Bool
    let run: Double
}

struct TurnEnd {
    let at: Double
    let kind: String
    let words: Int?
    var text: String?
    /// What speculations on its words came to (`--words`), if any.
    var speculation: String?
}

struct Mark {
    let at: Double
    let end: Bool
}

/// A pause Smart Turn judged: where the gate closed and when that was heard
/// (the end of the buffer it closed in), the answer in thousandths, how
/// long it took (ms) and how much of the turn it heard (s), and the policy's
/// pause from then and why.
struct Judgement {
    let close: Double
    let heardAt: Double
    var probability: Int?
    var took: Int?
    var heard: Double?
    var policy: Double?
    var why: String?
}

/// What the events file says.
struct Events {
    var rate: Double?
    var bufferSeconds = 0.1
    var pause = "normal"
    var language = "en-US"
    var recogniser = "speech"
    var voice: [(at: Double, audible: Bool)] = []
    var gate: [GateChange] = []
    var turns: [TurnEnd] = []
    /// The call's own Smart Turn judgements (`smart p=` lines).
    var smart: [(at: Double, probability: Int)] = []
    /// Muting, pausing and coming back (2026-12-13): `mute`, `unmute by=`,
    /// `paused`, `resumed by=`, and `heard kept why=mute` (muted with words
    /// in hand: that turn ends at once and is answered). And a call
    /// recorded before: `sleep` and `wake by=`, read as a pause. `forgets`
    /// is the word `VoiceListener.forgetHeard` is called with then, nil for
    /// a resume by voice (the wake phrase's own rule keeps only what
    /// follows it), "kept" for `endTurnNow`; `muted` and `paused` what the
    /// call is after it, nil where it doesn't change.
    var quiet: [(at: Double, forgets: String?, muted: Bool?, paused: Bool?)] = []

    init(_ text: String) {
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let parts = line.split(separator: " ").map(String.init)
            guard parts.count >= 2, let at = Double(parts[0]) else { continue }
            var values: [String: String] = [:]
            for part in parts.dropFirst() {
                let pair = part.split(separator: "=", maxSplits: 1).map(String.init)
                if pair.count == 2 { values[pair[0]] = pair[1] }
            }
            let what = parts.dropFirst().prefix { !$0.contains("=") }.joined(separator: " ")
            switch what {
            case "setup":
                rate = values["rate"].flatMap(Double.init)
                pause = values["pause"] ?? pause
                language = values["language"] ?? language
                recogniser = values["recogniser"] ?? recogniser
            case "buffers": bufferSeconds = values["seconds"].flatMap(Double.init) ?? bufferSeconds
            case "voice audible": voice.append((at, true))
            case "voice quiet": voice.append((at, false))
            case "gate open": gate.append(GateChange(at: at, open: true, run: Double(values["run"] ?? "") ?? 0))
            case "gate close": gate.append(GateChange(at: at, open: false, run: Double(values["quiet"] ?? "") ?? 0))
            case "turn end": turns.append(TurnEnd(at: at, kind: values["kind"] ?? "?", words: values["words"].flatMap(Int.init)))
            case "smart": if let p = values["p"].flatMap(Int.init) { smart.append((at, p)) }
            // A call recorded before 2026-12-13's review marked `mute` right
            // after `heard kept why=mute` too: that one is the same mute,
            // and forgetting there dropped the kept words.
            case "mute":
                if let last = quiet.last, last.forgets == "kept", at - last.at < 0.01 { break }
                quiet.append((at, "mute", true, nil))
            case "heard kept": if values["why"] == "mute" { quiet.append((at, "kept", true, nil)) }
            case "unmute": quiet.append((at, values["by"] == "voice" ? nil : "unmute", false, nil))
            case "paused", "sleep": quiet.append((at, "pause", nil, true))
            case "resumed", "wake": quiet.append((at, values["by"] == "voice" ? nil : "resume", nil, false))
            default: break
            }
        }
        voice.sort { $0.at < $1.at }
        gate.sort { $0.at < $1.at }
        turns.sort { $0.at < $1.at }
        quiet.sort { $0.at < $1.at }
    }

    /// Whether the call was muted at `t`.
    func mutedAt(_ t: Double) -> Bool {
        quiet.last { $0.at <= t && $0.muted != nil }?.muted ?? false
    }

    /// Whether the call was paused at `t`.
    func pausedAt(_ t: Double) -> Bool {
        quiet.last { $0.at <= t && $0.paused != nil }?.paused ?? false
    }

    /// Whether the voice was audible at `t`.
    func voiceAudible(at t: Double) -> Bool {
        voice.last { $0.at <= t }?.audible ?? false
    }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(2)
}

func seconds(_ value: Double) -> String { String(format: "%.3f", value) }

/// "12.4", "1:02.5".
func parseTime(_ text: String) -> Double? {
    let parts = text.split(separator: ":")
    if parts.count == 2, let minutes = Double(parts[0]), let rest = Double(parts[1]) { return minutes * 60 + rest }
    return Double(text)
}

func readMarks(_ url: URL) -> [Mark] {
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { fail("Can't read the marks file.") }
    var marks: [Mark] = []
    for (number, raw) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
        let line = raw.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let first = words.first else { continue }
        guard let at = parseTime(first) else { fail("Marks file, line \(number + 1): \"\(first)\" isn't a time.") }
        marks.append(Mark(at: at, end: words.dropFirst().first == "end"))
    }
    return marks.sorted { $0.at < $1.at }
}

/// The whole recording as floats at its own rate.
func readAudio(_ url: URL) -> (samples: [Float], rate: Double) {
    guard let file = try? AVAudioFile(forReading: url) else { fail("Can't open \(url.lastPathComponent) as audio.") }
    let format = file.processingFormat
    guard format.channelCount == 1, format.commonFormat == .pcmFormatFloat32,
          let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length)) else {
        fail("\(url.lastPathComponent) isn't a mono recording.")
    }
    do { try file.read(into: buffer) } catch { fail("Can't read \(url.lastPathComponent).") }
    return (Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))), format.sampleRate)
}

/// The recording cut into buffers of the microphone's length, as a call
/// hands them over: (first frame, frames).
func buffers(count: Int, rate: Double, seconds: Double) -> [(start: Int, frames: Int)] {
    let size = max(1, Int((seconds * rate).rounded()))
    return stride(from: 0, to: count, by: size).map { ($0, min(size, count - $0)) }
}

func pcm(_ samples: [Float], _ range: (start: Int, frames: Int), rate: Double) -> AVAudioPCMBuffer {
    let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(range.frames))!
    buffer.frameLength = AVAudioFrameCount(range.frames)
    samples.withUnsafeBufferPointer { all in
        buffer.floatChannelData![0].update(from: all.baseAddress! + range.start, count: range.frames)
    }
    return buffer
}

// MARK: - Gate only

/// What a replay found: the gate's changes and today's turn ends, and with
/// --smart the pauses Smart Turn judged and the policy's own turn ends.
struct Replay {
    var gate: [GateChange] = []
    var turns: [TurnEnd] = []
    var judgements: [Judgement] = []
    var policyTurns: [TurnEnd]?
    /// The gate and the user's level (`VoiceText.UserLevel`): each sound
    /// with its level, the user's level then and whether it was let in,
    /// and in full mode each lot of words with the gate shut the same way.
    var notes: [(at: Double, text: String)] = []
    /// What the call would have done with words over the voice, each time
    /// the words changed (`VoiceCall.wordsArrived`, less its echo test).
    var verdicts: [(at: Double, verdict: String)] = []
    var speculationsKept = 0
    /// With a voice file: words heard with the gate shut over the voice,
    /// and how many of them were among what the voice was saying.
    var voiceWords: (heard: Int, matched: Int)?
}

/// A recording's voice file (`<date>-<time>-voice.txt`, `VoiceRecorder.noteVoice`):
/// each piece the voice said, when it sounded, and its words.
struct VoicePiece {
    let from: Double
    let to: Double
    let text: String
}

func readVoice(_ url: URL) -> [VoicePiece]? {
    guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
    return text.split(separator: "\n").compactMap { line in
        guard !line.hasPrefix("#") else { return nil }
        let parts = line.split(separator: " ", maxSplits: 3).map(String.init)
        guard parts.count == 4, let from = Double(parts[0]), let to = Double(parts[1]) else { return nil }
        return VoicePiece(from: from, to: to, text: parts[3])
    }
}

/// A sound or words against the user's level, as the report prints it.
func levelNote(_ what: String, level: Float, user: Float?, floor: Float, letIn: Bool) -> String {
    let userText = user.map { "user \(Int($0.rounded()))" } ?? "user unknown"
    let opening = floor > -160 ? ", opens from \(Int(floor.rounded()))" : ""
    let out = VoiceListener.gateKnowsTheUser ? "KEPT OUT" : "WOULD BE KEPT OUT"
    return "\(what) \(Int(level.rounded())) dBFS, \(userText)\(opening): \(letIn ? "in" : out)"
}

/// Smart Turn for a replay: the app's detector on the model the wrapper
/// compiled, and the call's language.
struct Smart {
    let detector: VoiceTurnDetector
    let languageHeard: Bool
}

/// The gate and the pause, as `VoiceListener` runs them, without words:
/// each buffer measured as the microphone's tap does
/// (`VoiceAudio.windowLoudness`), the gate stepped once a window, its change
/// heard at the end of the buffer it happened in, and the pause timed from
/// then (`VoiceText.pauseToEndTurn` of no words: the short pause). A gate
/// that opens again before the pause runs out keeps the turn going; a tie
/// is said, as in a call it goes either way. With `smart`, the detector's
/// ring is fed each buffer as the listener's feeder feeds it, the model is
/// asked at each close, and the policy's pause runs beside today's.
@MainActor
func gateOnly(_ samples: [Float], rate: Double, events: Events, scale: Double, smart: Smart?) async -> Replay {
    var gate = VoiceText.Gate()
    // Watching only (`gateKnowsTheUser` false): the gate with the user's
    // level beside the real one, as the listener runs it.
    var watchGate = VoiceText.Gate()
    let acts = VoiceListener.gateKnowsTheUser
    let levels = UnsafeMutableBufferPointer<Float>.allocate(capacity: VoiceText.Gate.maxWindows)
    defer { levels.deallocate() }
    let pause = VoiceText.pauseToEndTurn(after: "") * scale
    var result = Replay()
    // The user's level, learned as the listener learns it from turns sent
    // to the mind. With no words here, a turn counts as sent when the call
    // ended a turn with words within its sound and 1.5 s after its end
    // (the events file), or every turn without one.
    var user = VoiceText.UserLevel()
    var meter = VoiceText.Levels()
    let sent = events.turns.filter { ($0.words ?? 0) > 0 }.map(\.at)
    var floor: Float = -160
    var kept = 0
    var turnSound: Double?
    if smart != nil { result.policyTurns = [] }
    var deadline: Double?
    var policyDeadline: Double?
    // Where today's turn's first sound began, for the model's window.
    var soundStart: Double?
    for range in buffers(count: samples.count, rate: rate, seconds: events.bufferSeconds) {
        let buffer = pcm(samples, range, rate: rate)
        let start = Double(range.start) / rate
        let end = Double(range.start + range.frames) / rate
        // The pause ran out before this buffer's changes were heard.
        if let due = deadline, due < end - 1e-9 {
            result.turns.append(TurnEnd(at: due, kind: "pause ran out", words: nil))
            deadline = nil
            soundStart = nil
            if let level = meter.takeOpen(), let from = turnSound,
               events.turns.isEmpty || sent.contains(where: { $0 >= from && $0 <= due + 1.5 }) {
                let known = user.level != nil
                user.add(level)
                floor = user.floor ?? -160
                if !known, let now = user.level {
                    result.notes.append((due, "the user's level is known: \(Int(now.rounded())) dBFS, opens from \(Int((user.floor ?? -160).rounded()))"))
                }
            }
            turnSound = nil
        }
        if let due = policyDeadline, due < end - 1e-9 {
            result.policyTurns?.append(TurnEnd(at: due, kind: "policy", words: nil))
            policyDeadline = nil
        }
        smart?.detector.append(buffer)
        let count = VoiceAudio.windowLoudness(of: buffer, into: levels)
        guard count > 0 else { continue }
        let overVoice = events.voiceAudible(at: start)
        let window = Double(range.frames) / rate / Double(count)
        for index in 0..<count {
            let change = gate.step(level: levels[index], seconds: window, overVoice: overVoice, floor: acts ? floor : -160)
            if !acts { _ = watchGate.step(level: levels[index], seconds: window, overVoice: overVoice, floor: floor) }
            let counted = acts ? gate : watchGate
            meter.add(levels[index], endingAt: 0, gateOpen: gate.talking)
            if counted.keptOut != kept {
                kept = counted.keptOut
                result.notes.append((counted.keptOutAt, levelNote("a sound, loudest", level: counted.keptOutLoudest, user: user.level,
                                                               floor: max(floor, overVoice ? VoiceText.Gate.talkingLevelOverVoice : VoiceText.Gate.talkingLevel),
                                                               letIn: false)))
            }
            guard let change else { continue }
            result.gate.append(GateChange(at: change.at, open: change.talking, run: change.run))
            if change.talking {
                if turnSound == nil { turnSound = change.runStart }
                result.notes.append((change.runStart, levelNote("a sound, loudest", level: change.loudest, user: user.level,
                                                                floor: max(floor, overVoice ? VoiceText.Gate.talkingLevelOverVoice : VoiceText.Gate.talkingLevel),
                                                                letIn: true)))
                if let due = deadline, abs(due - end) < 1e-9 {
                    result.turns.append(TurnEnd(at: due, kind: "pause ran out (a tie with the gate opening again: in a call, either)", words: nil))
                    soundStart = nil
                }
                deadline = nil
                policyDeadline = nil
                if soundStart == nil { soundStart = change.runStart }
            } else {
                deadline = end + pause
                if let smart, let from = soundStart {
                    let judged = await judge(smart, from: from, close: change.at, heardAt: end, scale: scale)
                    result.judgements.append(judged)
                    policyDeadline = end + (judged.policy ?? pause)
                }
            }
        }
    }
    if let due = deadline { result.turns.append(TurnEnd(at: due, kind: "pause ran out", words: nil)) }
    if let due = policyDeadline { result.policyTurns?.append(TurnEnd(at: due, kind: "policy", words: nil)) }
    return result
}

/// The model asked about the pause closed at `close`, on the turn's audio
/// from `from` (less the pre-roll) to the close, and the policy's pause:
/// every sound taken for speech whose words sound finished.
@MainActor
func judge(_ smart: Smart, from: Double, close: Double, heardAt: Double, scale: Double) async -> Judgement {
    let rate = Double(VoiceTurnDetector.sampleRate)
    let answer = await withCheckedContinuation { (done: CheckedContinuation<VoiceTurnDetector.Answer?, Never>) in
        smart.detector.complete(from: Int(((from - VoiceText.smartTurnPreRoll) * rate).rounded()),
                                through: Int((close * rate).rounded())) { done.resume(returning: $0) }
    }
    let policy = VoiceText.smartTurnPause(probability: answer?.probability, wordsUnfinished: false, speechHeard: true,
                                          languageHeard: smart.languageHeard, scale: scale)
    // As deciding times it (`VoiceText.smartTurnEnd`): asked at the close,
    // here the answer comes after the prediction alone.
    let rule = VoiceText.pauseToEndTurn(after: "") * scale
    let end = VoiceText.smartTurnEnd(rule: rule, policy: policy, answeredAfter: answer?.seconds)
    return Judgement(close: close, heardAt: heardAt, probability: answer.map { VoiceText.perMille($0.probability) },
                     took: answer.map { Int(($0.seconds * 1000).rounded()) }, heard: answer?.heard,
                     policy: end.seconds, why: policy.why.rawValue + (end.late ? ", answer late" : ""))
}

// MARK: - Full: the real listener

@MainActor
func full(_ samples: [Float], rate: Double, events: Events, pause: String, words: Bool, smartModel: URL?,
          recogniser: VoiceRecogniserKind, language: String) async -> Replay {
    // The pause the listener reads (`VoiceSettings.pause`), in memory only.
    UserDefaults.standard.register(defaults: [VoiceSettings.Key.pause: pause])
    let listener = VoiceListener()
    // Faint words are kept while the call was paused: the call ignores the
    // turn unless it holds the wake phrase.
    listener.keepsFaintWords = { events.pausedAt(replaySeconds()) }
    // Smart Turn only with --smart: a program has no bundled model.
    listener.turnDetectorModel = smartModel
    // --results: what the call is told of the words, and Parakeet's results.
    var results: [String] = []
    if resultsFile != nil {
        // How often a punctuation mark is less sure than 0.4, and how
        // often counting it would have made a read of one or two words
        // into no words (`VoiceText.parakeetWords`): counts only.
        ParakeetRecogniser.tokenWatch = { tokens in
            func letters(_ text: String) -> Bool { text.contains { $0.isLetter || $0.isNumber } }
            var all: [Double] = []
            for token in tokens {
                let begins = all.isEmpty || token.text.hasPrefix(" ") || token.text.hasPrefix("\u{2581}")
                if !letters(token.text) {
                    punctuation.marks += 1
                    if token.confidence < VoiceText.parakeetLeastSure { punctuation.unsure += 1 }
                }
                if begins { all.append(token.confidence) } else { all[all.count - 1] = min(all[all.count - 1], token.confidence) }
            }
            let words = VoiceText.parakeetWords(tokens)
            if all.count == words.count, (1...2).contains(words.count),
               all.allSatisfy({ $0 < VoiceText.parakeetLeastSure }), !VoiceText.parakeetHeard(words).isEmpty {
                punctuation.saved += 1
            }
        }
        ParakeetRecogniser.watch = { result, heard in
            let least = heard.map(\.confidence).min() ?? 0
            let mean = heard.isEmpty ? 0 : heard.map(\.confidence).reduce(0, +) / Double(heard.count)
            let at = replaySeconds()
            let row: [String] = [String(format: "%.2f", at), "parakeet", result.isFinal ? "final" : "guess",
                                 String(format: "%.2f", result.start), String(format: "%.2f", result.end), "\(heard.count)",
                                 String(format: "%.3f", least), String(format: "%.3f", mean),
                                 events.voiceAudible(at: result.end) ? "voice" : "-", listener.isTalking ? "open" : "shut",
                                 result.text]
            results.append(row.joined(separator: "\t"))
        }
    }
    defer {
        if let resultsFile { try? results.joined(separator: "\n").appending("\n").write(to: resultsFile, atomically: true, encoding: .utf8) }
    }
    var changes: [GateChange] = []
    var turns: [TurnEnd] = []
    var texts: [String] = []
    var judgements: [Judgement] = []
    var policyTurns: [TurnEnd] = []
    var notes: [(at: Double, text: String)] = []
    listener.onMark = { event, at in
        let parts = event.split(separator: " ")
        func value(_ key: String) -> String? {
            parts.first { $0.hasPrefix(key + "=") }.map { String($0.dropFirst(key.count + 1)) }
        }
        if event.hasPrefix("gate open") {
            changes.append(GateChange(at: at, open: true, run: Double(value("run") ?? "") ?? 0))
        } else if event.hasPrefix("gate close") {
            changes.append(GateChange(at: at, open: false, run: Double(value("quiet") ?? "") ?? 0))
        } else if event.hasPrefix("turn end") {
            // Muted, the call ignores a turn but the one kept at the press;
            // paused, one without the wake phrase.
            let kind = (value("kind") ?? "?")
                + (events.mutedAt(at) ? ", heard muted, ignored unless kept at the mute"
                    : events.pausedAt(at) ? ", heard paused, ignored unless a wake" : "")
            turns.append(TurnEnd(at: at, kind: kind, words: value("words").flatMap(Int.init)))
        } else if event.hasPrefix("heard dropped") {
            notes.append((at, event))
        } else if event.hasPrefix("smart p=") {
            judgements.append(Judgement(close: at, heardAt: at, probability: value("p").flatMap(Int.init),
                                        took: value("ms").flatMap(Int.init), heard: value("heard").flatMap(Double.init)))
        } else if event.hasPrefix("level kept sound") || event.hasPrefix("level words") || event.hasPrefix("level user")
                    || event.hasPrefix("level faint") {
            notes.append((at, event))
        } else if event.hasPrefix("smart pause") || event.hasPrefix("smart turn") {
            // The policy's pause for the pause judged at `at`; it ends a turn
            // there when it would have cut the user off, or the turn ended.
            let policy = value("would").flatMap(Double.init)
            if let index = judgements.lastIndex(where: { abs($0.close - at) < 1e-6 }) {
                judgements[index].policy = policy
                judgements[index].why = value("why")
            }
            if let policy, policy >= 0, event.hasPrefix("smart turn") || value("cutoff") == "yes" {
                policyTurns.append(TurnEnd(at: at + policy, kind: "policy", words: nil))
            }
        }
    }
    // A turn with words counts towards the user's level as sent to the
    // mind when the call, too, ended a turn with words within 1.5 s of it
    // (the events file); with no events, every one. The call drops echo,
    // turns heard muted or paused and turns whose words it never made out, which a
    // replay can't tell by itself.
    let sent = events.turns.filter { ($0.words ?? 0) > 0 }.map(\.at)
    // --click-held: the card's waiting line clicked that long after it
    // shows (`VoiceListener.sendHeldTurn`), once per hold.
    listener.onHolding = { holding in
        let shown = replaySeconds()
        // With --words, the words it holds on, to sort the holds by how
        // the turn stopped.
        notes.append((shown, "holding \(holding ? "shown" : "gone")" + (holding && words ? ": \"\(listener.currentTurn)\"" : "")))
        guard holding, let after = clickHeldAfter else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + after) {
            MainActor.assumeIsolated {
                notes.append((replaySeconds(), "clicked to send, holding \(listener.isHolding ? "shown" : "gone")"))
                listener.sendHeldTurn()
            }
        }
    }
    // Speculations as the call would start and judge them (`--words`).
    var speculation: (words: String, gateOpened: Bool)?
    var verdicts: [(at: Double, verdict: String)] = []
    var speculationsKept = 0
    var voiceWords = (heard: 0, matched: 0)
    var countedWords = 0
    var tries = 0
    var outcomes: [String] = []
    var speculations: [String] = []
    listener.onProbablyFinished = { finished in
        guard speculation == nil, tries < VoiceText.speculationsPerTurn, !VoiceText.words(finished.words).isEmpty,
              !VoiceText.onlyFillers(finished.words) else { return }
        tries += 1
        speculation = (finished.words, false)
    }
    listener.onTalkingChanged = { talking in
        if talking { speculation?.gateOpened = true }
    }
    listener.onWords = { words in
        // What the call would make of the words over the voice
        // (`VoiceCall.wordsArrived`), less its echo test: a replay has no
        // record of what the voice said. For the metrics, and --results.
        let at = replaySeconds()
        let voice = events.voiceAudible(at: at)
        let open = listener.isTalking
        let final = listener.latestWordsFinal
        var verdict = "-"
        if voice {
            if !VoiceText.takesTurn(words) {
                verdict = "nod"
            } else if open {
                verdict = "stops (gate open)"
            } else {
                verdict = VoiceText.ungatedStop(words, said: "", final: final).rawValue
            }
            verdicts.append((at, verdict))
        }
        // The voice file: the turn's new words, in a final with the gate
        // shut over the voice, against the pieces sounding in the three
        // seconds before (recognition hands words over up to a second
        // late, and a final covers a stretch).
        let count = VoiceText.words(words).count
        if let pieces = voicePieces, voice, !open, final, count > countedWords {
            let new = VoiceText.words(words).dropFirst(countedWords).joined(separator: " ")
            let saying = pieces.filter { $0.from <= at && $0.to >= at - 3 }.map(\.text)
            voiceWords.heard += count - countedWords
            voiceWords.matched += VoiceScorecard.wordsInVoice(heard: new, said: saying)
        }
        countedWords = max(countedWords, count)
        if resultsFile != nil {
            let row: [String] = [String(format: "%.2f", at), "words", final ? "final" : "guess", "\(VoiceText.words(words).count)",
                                 voice ? "voice" : "-", open ? "open" : "shut", verdict, words]
            results.append(row.joined(separator: "\t"))
        }
        guard let spec = speculation else { return }
        if case .abort(let why) = VoiceText.speculationStep(.words(words), spoken: spec.words, gateOpenedSince: spec.gateOpened) {
            outcomes.append("thrown, \(why.rawValue)")
            speculation = nil
        }
    }
    listener.onTurn = { turn, _ in
        if let spec = speculation {
            switch VoiceText.speculationStep(.turnEnded(turn), spoken: spec.words, gateOpenedSince: spec.gateOpened) {
            case .commit: outcomes.append("kept")
            case .abort(let why): outcomes.append("thrown, \(why.rawValue)")
            case .keep: break
            }
        }
        speculationsKept += outcomes.filter { $0 == "kept" }.count
        countedWords = 0
        speculations.append(outcomes.joined(separator: "; "))
        speculation = nil
        tries = 0
        outcomes = []
        texts.append(turn)
        // `turn end` is marked just before the turn is handed on.
        let at = turns.last?.at ?? 0
        if !VoiceText.words(turn).isEmpty, events.turns.isEmpty || sent.contains(where: { abs($0 - at) <= 1.5 }) {
            listener.turnWasTheUsers()
        }
    }
    let preparing = Date()
    do {
        let used = try await listener.prepare(locale: Locale(identifier: language), hints: ["Claude Code", "Claude", "Wortel"],
                                              kind: recogniser) { print("Downloading the model for \(language).") }
        print("\(recogniser.name) ready for \(used.identifier) in \(seconds(Date().timeIntervalSince(preparing))) s. Feeding \(seconds(Double(samples.count) / rate)) s in real time.")
    } catch {
        fail("Speech recognition didn't start: \(error.localizedDescription)")
    }
    let ranges = buffers(count: samples.count, rate: rate, seconds: events.bufferSeconds)
    let voiceIsSpeaking = listener.voiceIsSpeaking
    // The microphone's side: a buffer every buffer's length, on a thread of
    // its own, as the tap calls `hear`.
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
        let thread = Thread {
            let levels = UnsafeMutableBufferPointer<Float>.allocate(capacity: VoiceText.Gate.maxWindows)
            let began = DispatchTime.now().uptimeNanoseconds
            replayBegan.withLock { $0 = began }
            var audible = false
            var nextQuiet = 0
            for range in ranges {
                let start = Double(range.start) / rate
                // A mute, a pause or a click back, at its place in the
                // audio: the listener forgets what was heard, as the call
                // has it do (`VoiceCall.mute`, `pause`, `resume`).
                while nextQuiet < events.quiet.count, events.quiet[nextQuiet].at <= start {
                    if let why = events.quiet[nextQuiet].forgets {
                        DispatchQueue.main.async {
                            MainActor.assumeIsolated {
                                if why == "kept" { listener.endTurnNow { _ in } } else { listener.forgetHeard(why) }
                            }
                        }
                    }
                    nextQuiet += 1
                }
                let due = began + UInt64(start * 1e9)
                let now = DispatchTime.now().uptimeNanoseconds
                if due > now { usleep(useconds_t((due - now) / 1000)) }
                let voice = events.voiceAudible(at: start)
                if voice != audible {
                    audible = voice
                    voiceIsSpeaking.value = voice
                    DispatchQueue.main.async { MainActor.assumeIsolated { listener.setVoiceAudible(voice) } }
                }
                let buffer = pcm(samples, range, rate: rate)
                let count = VoiceAudio.windowLoudness(of: buffer, into: levels)
                listener.hear(buffer, levels: UnsafeBufferPointer(rebasing: levels[0..<count]))
            }
            levels.deallocate()
            done.resume()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
    }
    // The last turn's pause and its wait for recognition.
    try? await Task.sleep(for: .seconds(4))
    listener.stop()
    if words {
        var next = 0
        for index in turns.indices where turns[index].kind != "empty" && next < texts.count {
            turns[index].text = texts[next]
            turns[index].speculation = speculations[next].isEmpty ? nil : speculations[next]
            next += 1
        }
    }
    return Replay(gate: changes, turns: turns, judgements: judgements, policyTurns: smartModel == nil ? nil : policyTurns,
                  notes: notes, verdicts: verdicts, speculationsKept: speculationsKept,
                  voiceWords: voicePieces == nil ? nil : voiceWords)
}

// MARK: - The report

/// A pause the gate heard: where the quiet began, where it closed, and where
/// the sound came back (the recording's end if it never did).
struct Gap {
    let quietFrom: Double
    let closedAt: Double
    let resumed: Double
}

func gaps(_ changes: [GateChange], end: Double) -> [Gap] {
    var result: [Gap] = []
    for (index, change) in changes.enumerated() where !change.open {
        let next = changes[(index + 1)...].first { $0.open }
        result.append(Gap(quietFrom: change.at - change.run, closedAt: change.at, resumed: next.map { $0.at - $0.run } ?? end))
    }
    return result
}

/// The pause a mark at `t` belongs to: from half a second before its quiet
/// began until the sound came back, the nearest if two.
func gap(for t: Double, in gaps: [Gap]) -> Gap? {
    gaps.filter { $0.quietFrom - 0.5 <= t && t <= $0.resumed }.min { abs($0.quietFrom - t) < abs($1.quietFrom - t) }
}

/// A judged pause as the report prints it.
func describe(_ judged: Judgement) -> String {
    var line = "smart at the close \(seconds(judged.close)): p=" + (judged.probability.map { "\($0)" } ?? "-")
    if let took = judged.took, let heard = judged.heard { line += String(format: " (%d ms, %.2f s heard)", took, heard) }
    if let policy = judged.policy { line += ", policy \(seconds(policy)) s" + (judged.why.map { " (\($0))" } ?? "") }
    return line
}

func report(_ result: Replay, events: Events, length: Double, marks: [Mark]?, rules: Bool) {
    let pauses = gaps(result.gate, end: length)
    func lastSound(before t: Double) -> Double? {
        pauses.last { $0.quietFrom <= t && t <= $0.resumed + 1e-9 }?.quietFrom
    }
    var changes = result.gate[...]
    var judged = result.judgements[...]
    var notes = result.notes.sorted { $0.at < $1.at }[...]
    for (number, turn) in result.turns.enumerated() {
        while let note = notes.first, note.at <= turn.at + 1e-9 {
            notes = notes.dropFirst()
            print("    level at \(seconds(note.at)): \(note.text)")
        }
        var line = "turn \(number + 1):"
        var gateParts: [String] = []
        while let change = changes.first, change.at <= turn.at + 1e-9 {
            changes = changes.dropFirst()
            gateParts.append(change.open
                ? "opened \(seconds(change.at)) (sound from \(seconds(change.at - change.run)))"
                : "closed \(seconds(change.at)) (quiet from \(seconds(change.at - change.run)))")
        }
        if !gateParts.isEmpty { line += " gate " + gateParts.joined(separator: ", ") + ";" }
        line += " ended \(seconds(turn.at)) (\(turn.kind)\(turn.words.map { ", \($0) words" } ?? ""))"
        if let sound = lastSound(before: turn.at) { line += ", \(seconds(turn.at - sound)) s after the last sound" }
        print(line)
        if let text = turn.text {
            print("        \"\(text)\"")
            if rules { print("        rules: " + wordRules(text)) }
            if let speculation = turn.speculation { print("        speculation: " + speculation) }
        }
        while let next = judged.first, next.close <= turn.at + 1e-9 {
            judged = judged.dropFirst()
            print("        " + describe(next))
        }
    }
    for change in changes {
        print("after the last turn: gate \(change.open ? "opened" : "closed") \(seconds(change.at))")
    }
    for note in notes { print("    level at \(seconds(note.at)): \(note.text)") }
    for next in judged { print("after the last turn: " + describe(next)) }
    if let policy = result.policyTurns {
        print("\nThe policy's turn ends (Smart Turn): " + (policy.isEmpty ? "none"
            : policy.map { end in seconds(end.at) + (lastSound(before: end.at).map { " (\(seconds(end.at - $0)) s after the last sound)" } ?? "") }
                .joined(separator: ", ")))
    }
    // How near the replay's gate came to the call's own, from the events file.
    if !events.gate.isEmpty {
        let matched = events.gate.filter { live in
            result.gate.contains { $0.open == live.open && abs($0.at - live.at) <= 0.06 }
        }.count
        print("\nIn the call: \(events.gate.count) gate changes, \(matched) of them within 0.06 s in this replay (\(result.gate.count) here).")
        print("In the call, turns ended at: " + events.turns.map { "\(seconds($0.at)) (\($0.kind), \($0.words ?? 0) words)" }.joined(separator: ", "))
        if !events.smart.isEmpty {
            print("In the call, Smart Turn judged: " + events.smart.map { "\(seconds($0.at)) p=\($0.probability)" }.joined(separator: ", "))
        }
    }
    guard let marks else { return }
    count(marks, turns: result.turns, pauses: pauses, title: "Marks, today's rule")
    if let policy = result.policyTurns {
        count(marks, turns: policy, pauses: pauses, title: "Marks, the policy (Smart Turn)")
    }
}

/// What the call's word rules make of a turn's words (`--rules`).
func wordRules(_ text: String) -> String {
    var found: [String] = []
    if let rest = VoiceText.afterWake(text) { found.append("wakes (rest: \(VoiceText.words(rest).count) words)") }
    if VoiceText.asksToStop(VoiceText.words(text)) { found.append("asks to stop") }
    if VoiceText.onlyFillers(text) { found.append("fillers alone") }
    if !VoiceText.takesTurn(text) { found.append("backchannel") }
    let all = VoiceText.words(text).count
    if all > 1, (1..<all).contains(where: { VoiceText.closesHeldTurn(text, heldWords: $0) != nil }) { found.append("closing phrase") }
    if VoiceText.pauseToEndTurn(after: text) > VoiceText.turnPause { found.append("sounds unfinished") }
    let last = text.trimmingCharacters(in: .whitespacesAndNewlines).last.map(String.init) ?? "-"
    found.append("ends with \(last.rangeOfCharacter(from: .punctuationCharacters) != nil ? "\"\(last)\"" : "a word")")
    return found.joined(separator: ", ")
}

/// The marks against one rule's turn ends: each pause mark kept or cut off,
/// each end mark's time from the last sound to the turn's end.
func count(_ marks: [Mark], turns: [TurnEnd], pauses: [Gap], title: String) {
    print("\n\(title):")
    var cutOffs = 0, pauseMarks = 0, endMarks = 0
    var delays: [Double] = []
    for mark in marks {
        guard let gap = gap(for: mark.at, in: pauses) else {
            print("  \(seconds(mark.at)) \(mark.end ? "end" : "pause"): no pause the gate heard there")
            if mark.end { endMarks += 1 } else { pauseMarks += 1 }
            continue
        }
        let ended = turns.first { $0.at >= gap.quietFrom && $0.at < gap.resumed }
        if mark.end {
            endMarks += 1
            if let ended {
                delays.append(ended.at - gap.quietFrom)
                print("  \(seconds(mark.at)) end: the turn ended \(seconds(ended.at - gap.quietFrom)) s after the last sound (\(seconds(gap.quietFrom)))")
            } else {
                print("  \(seconds(mark.at)) end: not ended there (the sound came back at \(seconds(gap.resumed)))")
            }
        } else {
            pauseMarks += 1
            if let ended {
                cutOffs += 1
                print("  \(seconds(mark.at)) pause: CUT OFF, the turn ended at \(seconds(ended.at)), \(seconds(ended.at - gap.quietFrom)) s into a pause of \(seconds(gap.resumed - gap.quietFrom)) s")
            } else {
                print("  \(seconds(mark.at)) pause: kept, a pause of \(seconds(gap.resumed - gap.quietFrom)) s")
            }
        }
    }
    var summary = "\n\(pauseMarks) pauses mid-thought, \(cutOffs) cut off. \(endMarks) turn ends, \(delays.count) ended in their pause"
    if !delays.isEmpty {
        let sorted = delays.sorted()
        let median = sorted.count % 2 == 1 ? sorted[sorted.count / 2] : (sorted[sorted.count / 2 - 1] + sorted[sorted.count / 2]) / 2
        summary += String(format: ": last sound to turn end median %.3f s, mean %.3f s, longest %.3f s", median,
                          delays.reduce(0, +) / Double(delays.count), sorted.last!)
    }
    print(summary + ".")
}

/// When feeding began, to say where in the recording something happened
/// on the main thread (`--click-held`).
let replayBegan = OSAllocatedUnfairLock<UInt64>(initialState: 0)
func replaySeconds() -> Double {
    let began = replayBegan.withLock { $0 }
    return began == 0 ? 0 : Double(DispatchTime.now().uptimeNanoseconds - began) / 1e9
}
/// --click-held: seconds after the waiting line shows that it is clicked.
nonisolated(unsafe) var clickHeldAfter: Double?
/// Parakeet's punctuation marks over a replay (`tokenWatch`).
nonisolated(unsafe) var punctuation = (marks: 0, unsure: 0, saved: 0)

/// --results: where the words and Parakeet's results are written.
nonisolated(unsafe) var resultsFile: URL?
/// The recording's voice file, if it has one.
nonisolated(unsafe) var voicePieces: [VoicePiece]?

/// --metrics: the run's numbers (`VoiceReplayScore.measure`), appended as
/// one JSON line: the recording, its recogniser, and the metrics.
func writeMetrics(_ result: Replay, events: Events, recording: URL, recogniser: VoiceRecogniserKind, to url: URL) {
    func audible(from: Double, to: Double) -> Bool {
        events.voiceAudible(at: from) || events.voice.contains { $0.audible && $0.at > from && $0.at <= to }
    }
    let metrics = VoiceReplayScore.measure(
        turns: result.turns.map { .init(at: $0.at, words: $0.words ?? 0) },
        gate: result.gate.map { ($0.at, $0.open, $0.run) }, voiceAudible: audible,
        // One drop a stretch, however often its words changed.
        faintDrops: Set(result.notes.filter { $0.text.hasPrefix("level faint") }
            .map { $0.text.split(separator: " ").first { $0.hasPrefix("from=") } ?? "" }).count,
        verdicts: result.verdicts, speculationsKept: result.speculationsKept)
    let line: [String: Any] = ["recording": recording.deletingPathExtension().lastPathComponent,
                               "recogniser": recogniser.rawValue, "metrics": metrics]
    guard let data = try? JSONSerialization.data(withJSONObject: line, options: [.sortedKeys]) else { return }
    let text = String(decoding: data, as: UTF8.self) + "\n"
    if let handle = FileHandle(forWritingAtPath: url.path) {
        handle.seekToEndOfFile()
        handle.write(Data(text.utf8))
        try? handle.close()
    } else {
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }
}

/// --score: the metrics files of several runs, each recording's medians
/// and spreads, against the baseline (or written as it, with --write).
/// Exits 1 when a metric is worse than the baseline beyond its tolerance.
func score(_ files: [URL], baseline url: URL, write: Bool) -> Never {
    var runs: [String: (recogniser: String, metrics: [[String: Double]])] = [:]
    for file in files {
        for line in ((try? String(contentsOf: file, encoding: .utf8)) ?? "").split(separator: "\n") {
            guard let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                  let recording = object["recording"] as? String, let metrics = object["metrics"] as? [String: Double] else { continue }
            runs[recording, default: ((object["recogniser"] as? String) ?? "?", [])].metrics.append(metrics)
        }
    }
    var book = (try? JSONDecoder().decode([String: VoiceReplayScore.Entry].self, from: Data(contentsOf: url))) ?? [:]
    var worse: [String] = []
    for recording in runs.keys.sorted() {
        let (recogniser, measured) = runs[recording]!
        let summary = VoiceReplayScore.summary(measured)
        print("\(recording) (\(recogniser), \(measured.count) runs):")
        for (name, _) in VoiceReplayScore.metrics {
            guard let value = summary[name] else { continue }
            var base = ""
            if let entry = book[recording], let median = entry.median[name] {
                base = String(format: ", baseline %.2f ± %.2f", median, entry.tolerance[name] ?? 0)
            }
            print(String(format: "  %@ %.2f, spread %.2f", name, value.median, value.spread) + base)
        }
        if write {
            book[recording] = VoiceReplayScore.entry(recogniser: recogniser, runs: measured)
        } else if let entry = book[recording] {
            for line in VoiceReplayScore.worse(summary.mapValues(\.median), than: entry) {
                worse.append("\(recording): \(line)")
            }
        } else {
            print("  no baseline for it")
        }
    }
    if write {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(book), (try? data.write(to: url)) != nil else { fail("Couldn't write \(url.path).") }
        print("\nBaseline written: \(url.path)")
        exit(0)
    }
    if worse.isEmpty {
        print("\nNothing worse than the baseline.")
        exit(0)
    }
    print("\nWorse than the baseline:")
    for line in worse { print("  " + line) }
    exit(1)
}

// MARK: - Main

@main
enum ReplayVoiceTurns {
    @MainActor
    static func main() async {
        var arguments = Array(CommandLine.arguments.dropFirst())
        var gateOnlyMode = false, words = false, smart = false, rules = false
        var marksURL: URL?, pause: String?, recogniserName: String?, languageName: String?
        var modelsPath: String?, resultsPath: String?, metricsPath: String?
        var scoring: URL?, writeBaseline = false
        var recording: URL?
        var others: [URL] = []
        while !arguments.isEmpty {
            let argument = arguments.removeFirst()
            switch argument {
            case "--gate-only": gateOnlyMode = true
            case "--words": words = true
            case "--smart": smart = true
            case "--rules": rules = true
            case "--click-held":
                guard let value = arguments.first.flatMap(Double.init) else { fail("--click-held needs seconds, such as 1.") }
                arguments.removeFirst()
                clickHeldAfter = value
            case "--recogniser":
                guard let value = arguments.first, VoiceRecogniserKind(rawValue: value) != nil else {
                    fail("--recogniser is speech, dictation, nemotron or parakeet.")
                }
                recogniserName = arguments.removeFirst()
            case "--models":
                guard !arguments.isEmpty else { fail("--models needs the folder the model is in.") }
                modelsPath = arguments.removeFirst()
            case "--results":
                guard !arguments.isEmpty else { fail("--results needs a file.") }
                resultsPath = arguments.removeFirst()
            case "--metrics":
                guard !arguments.isEmpty else { fail("--metrics needs a file.") }
                metricsPath = arguments.removeFirst()
            case "--score":
                guard !arguments.isEmpty else { fail("--score needs the baseline file.") }
                scoring = URL(fileURLWithPath: arguments.removeFirst())
            case "--write": writeBaseline = true
            case "--recordings-folder":
                print(VoiceRecorder.folder.path)
                exit(0)
            case "--language":
                guard !arguments.isEmpty else { fail("--language needs a language, such as nl-NL.") }
                languageName = arguments.removeFirst()
            case "--marks":
                guard !arguments.isEmpty else { fail("--marks needs a file.") }
                marksURL = URL(fileURLWithPath: arguments.removeFirst())
            case "--pause":
                guard let value = arguments.first, VoiceSettings.Pause(rawValue: value) != nil else {
                    fail("--pause is short, normal or long.")
                }
                pause = arguments.removeFirst()
            case "-h", "--help":
                print("replay-voice-turns.sh <recording.caf> [--gate-only] [--marks <file>] [--pause short|normal|long] [--words] [--smart] [--recogniser speech|dictation|nemotron|parakeet] [--language <id>] [--models <folder>] [--rules] [--click-held <seconds>] [--results <file>] [--metrics <file>]; or --baseline [--runs N] [--write] [<recording.caf>...] through replay-voice-turns.sh")
                exit(0)
            default:
                guard !argument.hasPrefix("-") else { fail("Unknown argument: \(argument)") }
                if recording == nil { recording = URL(fileURLWithPath: argument) } else { others.append(URL(fileURLWithPath: argument)) }
            }
        }
        if let scoring { score(recording.map { [$0] + others } ?? [], baseline: scoring, write: writeBaseline) }
        guard others.isEmpty else { fail("One recording at a time.") }
        guard let recording else { fail("Which recording? replay-voice-turns.sh <recording.caf> [--gate-only] [--marks <file>]") }
        let eventsURL = recording.deletingLastPathComponent()
            .appendingPathComponent(recording.deletingPathExtension().lastPathComponent + "-events.txt")
        let events = Events((try? String(contentsOf: eventsURL, encoding: .utf8)) ?? "")
        if events.rate == nil { print("No events file beside it: the voice counts as quiet throughout, 0.1 s buffers.") }
        let (samples, rate) = readAudio(recording)
        let pauseName = pause ?? events.pause
        let scale = VoiceSettings.Pause(rawValue: pauseName)?.scale ?? 1
        let length = Double(samples.count) / rate
        let marks = marksURL.map(readMarks)
        let recogniser = VoiceRecogniserKind(rawValue: recogniserName ?? events.recogniser) ?? .speech
        let language = languageName ?? events.language
        if let modelsPath {
            if recogniser == .parakeet {
                VoiceParakeetModel.folderOverride = URL(fileURLWithPath: modelsPath)
            } else {
                VoiceNemotronModel.rootOverride = URL(fileURLWithPath: modelsPath)
            }
        }
        resultsFile = resultsPath.map { URL(fileURLWithPath: $0) }
        voicePieces = readVoice(recording.deletingLastPathComponent()
            .appendingPathComponent(recording.deletingPathExtension().lastPathComponent + "-voice.txt"))
        print("\(recording.lastPathComponent): \(seconds(length)) s at \(Int(rate)) Hz, \(seconds(events.bufferSeconds)) s buffers, pause \(pauseName) (\(scale)), \(gateOnlyMode ? "gate only" : "\(recogniser.name.lowercased()), \(language)").\n")
        // The model the wrapper compiled (`SmartTurn.mlmodelc`).
        var smartModel: URL?
        if smart {
            guard let path = ProcessInfo.processInfo.environment["WORTEL_SMART_TURN_MODEL"] else {
                fail("--smart needs the compiled model: run this through replay-voice-turns.sh.")
            }
            guard Int(rate) == VoiceTurnDetector.sampleRate else {
                fail("--smart needs a recording at \(VoiceTurnDetector.sampleRate) Hz, as the model hears; this one is \(Int(rate)) Hz.")
            }
            smartModel = URL(fileURLWithPath: path)
        }
        let result: Replay
        if gateOnlyMode {
            let judge = smartModel.map {
                Smart(detector: VoiceTurnDetector(modelURL: $0), languageHeard: VoiceText.smartTurnHears(language: language))
            }
            result = await gateOnly(samples, rate: rate, events: events, scale: scale, smart: judge)
        } else {
            result = await full(samples, rate: rate, events: events, pause: pauseName, words: words, smartModel: smartModel,
                                recogniser: recogniser, language: language)
        }
        report(result, events: events, length: length, marks: marks, rules: rules)
        if let voiceWords = result.voiceWords {
            print("\nThe voice file: \(voiceWords.heard) words heard with the gate shut over the voice, \(voiceWords.matched) of them among what the voice was saying.")
        }
        if let metricsPath, !gateOnlyMode {
            writeMetrics(result, events: events, recording: recording, recogniser: recogniser, to: URL(fileURLWithPath: metricsPath))
        }
        if let summary = NemotronRecogniser.lastSummary { print("\nNemotron: " + summary + ".") }
        if let summary = ParakeetRecogniser.lastSummary { print("\nParakeet: " + summary + ".") }
        if punctuation.marks > 0 {
            print("Parakeet's marks: \(punctuation.marks) in its reads, \(punctuation.unsure) of them under \(VoiceText.parakeetLeastSure); \(punctuation.saved) reads of one or two words that counting them would have made no words.")
        }
        exit(0)
    }
}
