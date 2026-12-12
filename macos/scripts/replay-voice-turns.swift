// Replays a recorded voice call (Debug's Record This Call, `VoiceRecorder`)
// through the real turn rules, and says where each turn ended in the
// recording's own time. With a marks file it counts the turns cut off
// mid-thought and the time from the last sound to each turn's end.
// `docs/voice-call.md`, "Recording a call", has the whole of it.
//
// Run it with its wrapper, which compiles it with the app's own voice files
// (`Wortel/Voice/VoiceText.swift`, `VoiceAudio.swift`, `VoiceListener.swift`
// and what they need), so the gate and the turn's end are the app's, not a
// copy:
//
//   scripts/replay-voice-turns.sh <recording.caf> [--gate-only] [--marks <file>]
//                                 [--pause short|normal|long] [--words]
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
// clock. It needs Speech Recognition allowed for the app it runs from: run it
// in a Wortel terminal (Wortel has it once it has made a call) or allow your
// terminal in System Settings, Privacy & Security, Speech Recognition. It
// asks for nothing itself: without the permission it says so and stops. The
// hints recognition is given are the fixed ones (Claude Code, Claude,
// Wortel): the session's name and folder, which a call adds, aren't
// recorded. The first run for a language may download its model.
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

import AVFAudio
import Foundation
import Speech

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
}

struct Mark {
    let at: Double
    let end: Bool
}

/// What the events file says.
struct Events {
    var rate: Double?
    var bufferSeconds = 0.1
    var pause = "normal"
    var language = "en-US"
    var voice: [(at: Double, audible: Bool)] = []
    var gate: [GateChange] = []
    var turns: [TurnEnd] = []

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
            case "buffers": bufferSeconds = values["seconds"].flatMap(Double.init) ?? bufferSeconds
            case "voice audible": voice.append((at, true))
            case "voice quiet": voice.append((at, false))
            case "gate open": gate.append(GateChange(at: at, open: true, run: Double(values["run"] ?? "") ?? 0))
            case "gate close": gate.append(GateChange(at: at, open: false, run: Double(values["quiet"] ?? "") ?? 0))
            case "turn end": turns.append(TurnEnd(at: at, kind: values["kind"] ?? "?", words: values["words"].flatMap(Int.init)))
            default: break
            }
        }
        voice.sort { $0.at < $1.at }
        gate.sort { $0.at < $1.at }
        turns.sort { $0.at < $1.at }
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

/// The gate and the pause, as `VoiceListener` runs them, without words:
/// each buffer measured as the microphone's tap does
/// (`VoiceAudio.windowLoudness`), the gate stepped once a window, its change
/// heard at the end of the buffer it happened in, and the pause timed from
/// then (`VoiceText.pauseToEndTurn` of no words: the short pause). A gate
/// that opens again before the pause runs out keeps the turn going; a tie
/// is said, as in a call it goes either way.
func gateOnly(_ samples: [Float], rate: Double, events: Events, scale: Double) -> (gate: [GateChange], turns: [TurnEnd]) {
    var gate = VoiceText.Gate()
    let levels = UnsafeMutableBufferPointer<Float>.allocate(capacity: VoiceText.Gate.maxWindows)
    defer { levels.deallocate() }
    let pause = VoiceText.pauseToEndTurn(after: "") * scale
    var changes: [GateChange] = []
    var turns: [TurnEnd] = []
    var deadline: Double?
    for range in buffers(count: samples.count, rate: rate, seconds: events.bufferSeconds) {
        let buffer = pcm(samples, range, rate: rate)
        let start = Double(range.start) / rate
        let end = Double(range.start + range.frames) / rate
        // The pause ran out before this buffer's changes were heard.
        if let due = deadline, due < end - 1e-9 {
            turns.append(TurnEnd(at: due, kind: "pause ran out", words: nil))
            deadline = nil
        }
        let count = VoiceAudio.windowLoudness(of: buffer, into: levels)
        guard count > 0 else { continue }
        let overVoice = events.voiceAudible(at: start)
        let window = Double(range.frames) / rate / Double(count)
        for index in 0..<count {
            guard let change = gate.step(level: levels[index], seconds: window, overVoice: overVoice) else { continue }
            changes.append(GateChange(at: change.at, open: change.talking, run: change.run))
            if change.talking {
                if let due = deadline, abs(due - end) < 1e-9 {
                    turns.append(TurnEnd(at: due, kind: "pause ran out (a tie with the gate opening again: in a call, either)", words: nil))
                }
                deadline = nil
            } else {
                deadline = end + pause
            }
        }
    }
    if let due = deadline { turns.append(TurnEnd(at: due, kind: "pause ran out", words: nil)) }
    return (changes, turns)
}

// MARK: - Full: the real listener

@MainActor
func full(_ samples: [Float], rate: Double, events: Events, pause: String, words: Bool) async -> (gate: [GateChange], turns: [TurnEnd]) {
    // Asks nothing: only reads whether it was allowed.
    guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
        fail("""
            Speech recognition isn't allowed for the app this runs in, so only --gate-only can run.
            Run it in a Wortel terminal, or allow your terminal in System Settings, Privacy & Security, Speech Recognition.
            """)
    }
    // The pause the listener reads (`VoiceSettings.pause`), in memory only.
    UserDefaults.standard.register(defaults: [VoiceSettings.Key.pause: pause])
    let listener = VoiceListener()
    var changes: [GateChange] = []
    var turns: [TurnEnd] = []
    var texts: [String] = []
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
            turns.append(TurnEnd(at: at, kind: value("kind") ?? "?", words: value("words").flatMap(Int.init)))
        }
    }
    listener.onTurn = { turn, _ in texts.append(turn) }
    do {
        let used = try await listener.prepare(locale: Locale(identifier: events.language), hints: ["Claude Code", "Claude", "Wortel"])
        print("Speech recognition ready for \(used.identifier). Feeding \(seconds(Double(samples.count) / rate)) s in real time.")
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
            var audible = false
            for range in ranges {
                let start = Double(range.start) / rate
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
            next += 1
        }
    }
    return (changes, turns)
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

func report(_ result: (gate: [GateChange], turns: [TurnEnd]), events: Events, length: Double, marks: [Mark]?) {
    let pauses = gaps(result.gate, end: length)
    func lastSound(before t: Double) -> Double? {
        pauses.last { $0.quietFrom <= t && t <= $0.resumed + 1e-9 }?.quietFrom
    }
    var changes = result.gate[...]
    for (number, turn) in result.turns.enumerated() {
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
        if let text = turn.text { print("        \"\(text)\"") }
    }
    for change in changes {
        print("after the last turn: gate \(change.open ? "opened" : "closed") \(seconds(change.at))")
    }
    // How near the replay's gate came to the call's own, from the events file.
    if !events.gate.isEmpty {
        let matched = events.gate.filter { live in
            result.gate.contains { $0.open == live.open && abs($0.at - live.at) <= 0.06 }
        }.count
        print("\nIn the call: \(events.gate.count) gate changes, \(matched) of them within 0.06 s in this replay (\(result.gate.count) here).")
        print("In the call, turns ended at: " + events.turns.map { "\(seconds($0.at)) (\($0.kind), \($0.words ?? 0) words)" }.joined(separator: ", "))
    }
    guard let marks else { return }
    print("\nMarks:")
    var cutOffs = 0, pauseMarks = 0, endMarks = 0
    var delays: [Double] = []
    for mark in marks {
        guard let gap = gap(for: mark.at, in: pauses) else {
            print("  \(seconds(mark.at)) \(mark.end ? "end" : "pause"): no pause the gate heard there")
            if mark.end { endMarks += 1 } else { pauseMarks += 1 }
            continue
        }
        let ended = result.turns.first { $0.at >= gap.quietFrom && $0.at < gap.resumed }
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

// MARK: - Main

@main
enum ReplayVoiceTurns {
    @MainActor
    static func main() async {
        var arguments = Array(CommandLine.arguments.dropFirst())
        var gateOnlyMode = false, words = false
        var marksURL: URL?, pause: String?
        var recording: URL?
        while !arguments.isEmpty {
            let argument = arguments.removeFirst()
            switch argument {
            case "--gate-only": gateOnlyMode = true
            case "--words": words = true
            case "--marks":
                guard !arguments.isEmpty else { fail("--marks needs a file.") }
                marksURL = URL(fileURLWithPath: arguments.removeFirst())
            case "--pause":
                guard let value = arguments.first, VoiceSettings.Pause(rawValue: value) != nil else {
                    fail("--pause is short, normal or long.")
                }
                pause = arguments.removeFirst()
            case "-h", "--help":
                print("replay-voice-turns.sh <recording.caf> [--gate-only] [--marks <file>] [--pause short|normal|long] [--words]")
                exit(0)
            default:
                guard recording == nil, !argument.hasPrefix("-") else { fail("Unknown argument: \(argument)") }
                recording = URL(fileURLWithPath: argument)
            }
        }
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
        print("\(recording.lastPathComponent): \(seconds(length)) s at \(Int(rate)) Hz, \(seconds(events.bufferSeconds)) s buffers, pause \(pauseName) (\(scale)), \(gateOnlyMode ? "gate only" : "speech recognition, \(events.language)").\n")
        let result = gateOnlyMode
            ? gateOnly(samples, rate: rate, events: events, scale: scale)
            : await full(samples, rate: rate, events: events, pause: pauseName, words: words)
        report(result, events: events, length: length, marks: marks)
        exit(0)
    }
}
