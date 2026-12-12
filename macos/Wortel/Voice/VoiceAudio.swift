#if DEBUG
import AppKit
import AVFAudio
import Foundation
import os

/// The sound of a voice call (`VoiceCall`): the microphone in, with Apple's
/// voice processing on so the voice the call plays is taken back out of it
/// (echo cancellation), and the voice out, through the same engine. Playing
/// through the engine rather than the system's speech output is what makes
/// the echo cancellation work: it removes what *this* engine plays.
///
/// The microphone tap runs on the audio thread, which is the one place a call
/// leaves the main thread: each buffer is cut to its first channel (voice
/// processing hands over several, the first being the processed voice),
/// measured for loudness (the whole, for the meter, and window by window, for
/// the gate) and handed on through `onMicBuffer`, which must not touch
/// main-thread state. Everything else is main-thread only, but for a
/// recording's writer (`VoiceRecorder`, Debug's Record This Call).
@available(macOS 26.0, *)
final class VoiceAudio {
    nonisolated static let log = Logger(subsystem: "com.gielcobben.Wortel", category: "voice-call")
    let engine = AVAudioEngine()
    /// The voice's player. Paused, played, stopped and made quieter only
    /// here (`pausePlayer`, `playPlayer`, `stopPlayer`, `duck`), so
    /// `playedFrames` and its volume stay right whoever does it.
    private let player = AVAudioPlayerNode()
    /// Ducked: the voice plays at `VoiceText.duckedVolume` while a sound
    /// over it is judged (`VoiceSpeaker.duck`).
    private(set) var isDucked = false
    /// The pause waiting for the fade to silence (`pausePlayer`).
    private var pausing: DispatchWorkItem?
    /// The player's sample time when it was paused, answered by
    /// `playedFrames` while it is paused: the player itself gives no time
    /// then. Nil while it plays or is stopped.
    private var heldAtPause: AVAudioFramePosition?
    /// The least `playedFrames` answers until the player is stopped, so it
    /// never goes back within a reply: on a resume the live value, less the
    /// output's latency, starts below what was held at the pause.
    private var playedFloor: AVAudioFramePosition = 0
    /// What the player plays: every voice's buffers are converted to this.
    let playFormat = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!

    /// Each microphone buffer, mono, with its loudness in dBFS window by
    /// window (`VoiceText.Gate.windows`, about 20 ms each). Audio thread;
    /// the levels are only good until it returns.
    var onMicBuffer: ((AVAudioPCMBuffer, UnsafeBufferPointer<Float>) -> Void)?

    /// Where the microphone's tap writes each buffer's window levels:
    /// allocated once, so the audio thread allocates nothing for them.
    /// Only touched on the audio thread, one buffer at a time.
    private let windowLevels = UnsafeMutableBufferPointer<Float>.allocate(capacity: VoiceText.Gate.maxWindows)

    deinit {
        windowLevels.deallocate()
    }

    /// The latest loudness of the microphone and of the voice, in dBFS, for
    /// the call's meter. Written on the audio thread, read on main.
    let micLevel = OSAllocatedUnfairLock<Float>(initialState: -160)
    let voiceLevel = OSAllocatedUnfairLock<Float>(initialState: -160)

    func start() throws {
        let input = engine.inputNode
        // Before the engine starts: voice processing can't be turned on while
        // it runs.
        try input.setVoiceProcessingEnabled(true)
        // Voice processing turns other apps' sound down while it's on. As
        // little as it allows, so a call doesn't silence the music.
        input.voiceProcessingOtherAudioDuckingConfiguration =
            AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)

        let format = input.outputFormat(forBus: 0)
        // Voice processing won't start unless what the app plays and what
        // the mic gives it match on rate. Left to itself the engine feeds
        // the speakers in the hardware's own layout, which on a multichannel
        // device differs from the mic side (a Studio Display: 10 channels
        // from the mic, 8 to the speakers), and the engine fails to start
        // with -10875 ("client-side input and output formats do not match").
        // Mono at the mic's rate starts, and voice processing spreads it
        // over the speakers itself. Measured 2026-12-11 on a Studio Display.
        let speakerFormat = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1)
        engine.connect(engine.mainMixerNode, to: engine.outputNode, format: speakerFormat)

        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: playFormat)

        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self, let mono = Self.firstChannel(of: buffer) else { return }
            let level = Self.loudness(of: mono)
            self.micLevel.withLock { $0 = level }
            let count = Self.windowLoudness(of: mono, into: self.windowLevels)
            self.onMicBuffer?(mono, UnsafeBufferPointer(rebasing: self.windowLevels[0..<count]))
        }
        player.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            guard let self else { return }
            let level = Self.loudness(of: buffer)
            self.voiceLevel.withLock { $0 = level }
        }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        engine.inputNode.removeTap(onBus: 0)
        player.removeTap(onBus: 0)
        stopPlayer()
        engine.stop()
    }

    // MARK: The player. Main thread.

    var isPlaying: Bool { player.isPlaying }

    func schedule(_ buffer: AVAudioPCMBuffer, whenPlayed: @escaping AVAudioPlayerNodeCompletionHandler) {
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack, completionHandler: whenPlayed)
    }

    /// Plays, at its volume: full, or ducked. From a pause the mixer fades
    /// it in from silence (about 25 ms), so it doesn't click; a fade to a
    /// pause not yet done turns back from where it got to.
    func playPlayer() {
        pausing?.cancel()
        pausing = nil
        player.volume = volume
        player.play()
        heldAtPause = nil
    }

    /// Silent within `VoiceText.fadeToPause`, keeping what is scheduled:
    /// faded to nothing by the mixer, then paused. Paused at once, the
    /// sound stopped mid-swing, a click (`VoiceText.fadeToPause`). Where it
    /// was is read at the pause, and held: frames already handed to the
    /// output still play out, so the time is taken without the output's
    /// latency off. The fade's 30 ms are still played, at most a short
    /// word's start, and count as played.
    func pausePlayer() {
        guard pausing == nil, heldAtPause == nil else { return }
        player.volume = 0
        let work = DispatchWorkItem { [weak self] in self?.pauseNow() }
        pausing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + VoiceText.fadeToPause, execute: work)
    }

    private func pauseNow() {
        pausing = nil
        let at = max(playedFloor, sampleTime() ?? playedFloor)
        player.pause()
        heldAtPause = at
        playedFloor = at
    }

    /// Everything scheduled dropped, and the clock back to 0.
    func stopPlayer() {
        pausing?.cancel()
        pausing = nil
        player.stop()
        heldAtPause = nil
        playedFloor = 0
    }

    /// A fifth as loud, or back to full (`VoiceText.duckedVolume`): the
    /// mixer fades it there, about 20 ms down and 20 ms up, with nothing
    /// more on the audio thread. Paused or fading to a pause, the volume
    /// waits for `playPlayer`, as a fade run in silence would leave the
    /// resume to start at full volume mid-swing.
    func duck(_ on: Bool) {
        isDucked = on
        guard pausing == nil, heldAtPause == nil else { return }
        player.volume = volume
    }

    private var volume: Float { isDucked ? VoiceText.duckedVolume : 1 }

    /// The voice's level as it comes out, for the call's meter: the
    /// player's own (measured before the mixer), less the duck, or nothing
    /// once it fades to a pause. Main thread.
    var voiceLevelHeard: Float {
        let level = voiceLevel.withLock { $0 }
        let gain = player.volume
        return gain > 0 ? level + 20 * log10(gain) : -160
    }

    /// How many frames the player has played since it last started, less what
    /// is still on its way to the speaker. While paused, where it was when
    /// paused; never less than it said before, until it is stopped; 0 once
    /// stopped. Main thread.
    ///
    /// It used to ask the player alone, which gives no time while paused
    /// (2026-12-11: `playerTime(forNodeTime:)` is nil then), so it answered 0
    /// in every barge-in: the mind was told nothing of the reply was heard,
    /// and the echo test saw only its first 0.3 s.
    var playedFrames: AVAudioFramePosition {
        if let heldAtPause { return heldAtPause }
        guard let time = sampleTime() else { return playedFloor }
        let latency = AVAudioFramePosition(engine.outputNode.presentationLatency * playFormat.sampleRate)
        playedFloor = max(playedFloor, time - latency)
        return playedFloor
    }

    /// The player's own sample time at its last render, or nil when it has
    /// none (not playing).
    private func sampleTime() -> AVAudioFramePosition? {
        guard let nodeTime = player.lastRenderTime, nodeTime.isSampleTimeValid,
              let playerTime = player.playerTime(forNodeTime: nodeTime) else { return nil }
        return playerTime.sampleTime
    }

    // MARK: - Audio thread

    /// The first channel of `buffer` as a buffer of its own, at the same rate.
    private static func firstChannel(of buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let source = buffer.floatChannelData,
              let format = AVAudioFormat(standardFormatWithSampleRate: buffer.format.sampleRate, channels: 1),
              let mono = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength),
              let target = mono.floatChannelData else { return nil }
        let frames = Int(buffer.frameLength)
        if buffer.format.isInterleaved {
            let stride = Int(buffer.format.channelCount)
            for frame in 0..<frames { target[0][frame] = source[0][frame * stride] }
        } else {
            target[0].update(from: source[0], count: frames)
        }
        mono.frameLength = buffer.frameLength
        return mono
    }

    /// The buffer's loudness, as RMS in dBFS (-160 for silence).
    private static func loudness(of buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return -160 }
        var sum: Float = 0
        for frame in 0..<Int(buffer.frameLength) { sum += data[frame] * data[frame] }
        let rms = (sum / Float(buffer.frameLength)).squareRoot()
        return rms > 0 ? 20 * log10(rms) : -160
    }

    /// The buffer's loudness window by window, in dBFS
    /// (`VoiceText.Gate.level(of:)`, the quieter half's RMS), written into
    /// `levels`; how many windows. The buffer is cut into
    /// `VoiceText.Gate.windows` nearly equal windows: the microphone hands
    /// over 100 ms at a time (measured 2026-12-11), too coarse for the gate
    /// to count a quarter second in. Not private: the replay of a recorded
    /// call (`scripts/replay-voice-turns.swift`) measures its audio with it.
    static func windowLoudness(of buffer: AVAudioPCMBuffer, into levels: UnsafeMutableBufferPointer<Float>) -> Int {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let frames = Int(buffer.frameLength)
        let count = min(frames, levels.count, VoiceText.Gate.windows(in: Double(frames) / buffer.format.sampleRate))
        for window in 0..<count {
            let start = frames * window / count
            let end = frames * (window + 1) / count
            levels[window] = VoiceText.Gate.level(of: UnsafeBufferPointer(start: data + start, count: end - start))
        }
        return count
    }
}

/// One stretch of a call recorded, for judging the turn rules on real turns
/// (`scripts/replay-voice-turns.swift`, `docs/voice-call.md`, "Recording a
/// call"). Debug builds only, and only while the owner has Record This Call
/// on in the call's menu: off at every call's start, never stored.
///
/// What is recorded is what speech recognition is fed, at the moment it is
/// fed it (`VoiceListener`'s feeder): the microphone after voice processing
/// (echo cancellation), its first channel, converted to the analyzer's own
/// format. Mono, at the analyzer's rate, 16-bit integers or 32-bit floats as
/// the analyzer takes them, in a CAF file. Beside it, a text file of what
/// happened when, in seconds of the recording's own audio (`note`): fixed
/// words and numbers only, never words of the call, as the log. Both under
/// the data folder in `voice-recordings/`, never sent anywhere, and removed
/// once 30 days old (`sweep`, at the start of each call).
///
/// Threads. `take` runs on the audio thread: it copies the buffer into a
/// ring made once, under a lock, and wakes the writer, and allocates nothing
/// and never waits on the disk. A full ring (the disk `ringSeconds` behind)
/// drops the buffer, counted and logged once, and it is written later as
/// silence of the same length, so the file's time stays the fed audio's and
/// memory never grows. `queue` owns the files: it drains the ring into the
/// audio file and writes the events. Everything else is main-thread.
@available(macOS 26.0, *)
final class VoiceRecorder: @unchecked Sendable {
    /// Where recordings go: never the repository, never a temp folder.
    static var folder: URL { DataDirectory.file("voice-recordings") }
    /// How long a recording is kept (`sweep`).
    static let keptFor: TimeInterval = 30 * 24 * 60 * 60
    /// How far the writer may fall behind before audio is dropped.
    static let ringSeconds: Double = 10
    /// Owns every recording's files, and the sweep. Not private: a test
    /// program stalls it to see audio dropped and counted.
    static let queue = DispatchQueue(label: "sh.wortel.voice-recording", qos: .utility)

    let audioURL: URL
    let eventsURL: URL
    let rate: Double
    /// Where in the fed audio the recording began, as the main thread saw it
    /// when it was turned on: the events' zero until the first buffer comes
    /// with its own place (`State.origin`), at most a buffer later.
    private let startFed: Double

    /// The audio thread's side: the ring's place and fill, the silence owed
    /// for dropped buffers, what was dropped, and where the first buffer
    /// taken began in the fed audio. Under `state`'s lock.
    private struct State {
        var read = 0
        var count = 0
        var gap = 0
        var droppedBuffers = 0
        var droppedFrames = 0
        var origin: Double?
        var bufferFrames = 0
        var stopped = false
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let ring: UnsafeMutablePointer<Float>
    private let capacity: Int

    // The writer's side, only ever touched on `queue`.
    private var file: AVAudioFile?
    private var events: FileHandle?
    private let chunk: AVAudioPCMBuffer
    private let wake: DispatchSourceUserDataAdd
    private var written = 0
    private var toldDropped = false
    private var toldBuffers = false
    private var quitObserver: NSObjectProtocol?

    /// A new recording in `folder`, of buffers in `format` (the analyzer's:
    /// mono, 16-bit integers or 32-bit floats). `startFed` is where in the
    /// fed audio it starts, `setup` the first events line's numbers (rate,
    /// pause, language: no words). Main thread.
    init(folder: URL, format: AVAudioFormat, startFed: Double, setup: String, now: Date = Date()) throws {
        let bits: Int
        switch format.commonFormat {
        case .pcmFormatInt16: bits = 16
        case .pcmFormatFloat32: bits = 32
        default: throw VoiceCallError("Can't record speech recognition's audio format.")
        }
        guard format.channelCount == 1 else { throw VoiceCallError("Can't record audio of more than one channel.") }
        rate = format.sampleRate
        self.startFed = startFed
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Self.stamp(now)
        var name = stamp
        var tries = 1
        while files.fileExists(atPath: folder.appendingPathComponent(name + ".caf").path) {
            tries += 1
            name = "\(stamp)-\(tries)"
        }
        audioURL = folder.appendingPathComponent(name + ".caf")
        eventsURL = folder.appendingPathComponent(name + "-events.txt")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: bits,
            AVLinearPCMIsFloatKey: bits == 32,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let file = try AVAudioFile(forWriting: audioURL, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard files.createFile(atPath: eventsURL.path, contents: nil),
              let events = FileHandle(forWritingAtPath: eventsURL.path) else {
            file.close()
            try? files.removeItem(at: audioURL)
            throw VoiceCallError("Couldn't make the recording's events file.")
        }
        guard let chunkFormat = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let chunk = AVAudioPCMBuffer(pcmFormat: chunkFormat, frameCapacity: AVAudioFrameCount(rate)) else {
            file.close()
            try? events.close()
            throw VoiceCallError("Couldn't make the recording's buffer.")
        }
        self.file = file
        self.events = events
        self.chunk = chunk
        capacity = Int(rate * Self.ringSeconds)
        ring = .allocate(capacity: capacity)
        ring.initialize(repeating: 0, count: capacity)
        wake = DispatchSource.makeUserDataAddSource(queue: Self.queue)
        let header = """
            # A voice call, recorded: what speech recognition was fed, and what happened when.
            # Each line: seconds into \(audioURL.lastPathComponent), then the event. No words of the call.
            0.000 setup \(setup) bits=\(bits)\(bits == 32 ? " float" : "")

            """
        events.write(Data(header.utf8))
        wake.setEventHandler { [weak self] in self?.drain() }
        wake.activate()
        // A quit leaves a closed file too: the call isn't ended at a quit,
        // so the recording waits for its writer here, a moment at most.
        quitObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.stop(waitUpTo: 2) }
        VoiceAudio.log.notice("recording: started, \(Int(self.rate), privacy: .public) Hz, \(bits, privacy: .public)-bit")
    }

    deinit {
        ring.deallocate()
    }

    /// "2026-12-11-143012": a recording's name, and where it sorts.
    static func stamp(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d-%02d-%02d-%02d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
                      parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }

    /// A buffer the analyzer was just fed, and where in the fed audio it
    /// began. Audio thread: a copy into the ring and a wake, no allocation,
    /// no wait on the disk. Taken after `stop`: ignored.
    func take(_ buffer: AVAudioPCMBuffer, fedStart: Double) {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return }
        let floats = buffer.floatChannelData?[0]
        let ints = buffer.int16ChannelData?[0]
        guard floats != nil || ints != nil else { return }
        let taken = state.withLockUnchecked { s -> Bool in
            guard !s.stopped else { return false }
            if s.origin == nil {
                s.origin = fedStart
                s.bufferFrames = frames
            }
            // Silence owed for buffers dropped before this one comes first.
            var free = capacity - s.count
            if s.gap > 0 {
                let zeros = min(s.gap, free)
                fill(at: (s.read + s.count) % capacity, count: zeros) { target, _, n in target.update(repeating: 0, count: n) }
                s.count += zeros
                s.gap -= zeros
                free -= zeros
            }
            guard s.gap == 0, frames <= free else {
                s.gap += frames
                s.droppedBuffers += 1
                s.droppedFrames += frames
                return true
            }
            fill(at: (s.read + s.count) % capacity, count: frames) { target, offset, n in
                if let floats {
                    target.update(from: floats + offset, count: n)
                } else if let ints {
                    for index in 0..<n { target[index] = Float(ints[offset + index]) / 32_768 }
                }
            }
            s.count += frames
            return true
        }
        if taken { wake.add(data: 1) }
    }

    /// `count` frames of the ring from `start`, in at most two runs as it
    /// wraps: `body(target, offset into the source, frames)`.
    private func fill(at start: Int, count: Int, _ body: (UnsafeMutablePointer<Float>, Int, Int) -> Void) {
        let first = min(count, capacity - start)
        if first > 0 { body(ring + start, 0, first) }
        if count > first { body(ring, first, count - first) }
    }

    /// A line in the events file: `event` at `at` in the fed audio. Fixed
    /// words and numbers only. Main thread; written on `queue`.
    func note(_ event: String, at: Double) {
        Self.queue.async { [self] in
            let origin = state.withLock { $0.origin } ?? startFed
            write(String(format: "%.3f ", at - origin) + event + "\n")
        }
    }

    private func write(_ line: String) {
        events?.write(Data(line.utf8))
    }

    /// Everything in the ring to the file. On `queue`.
    private func drain() {
        guard let file else { return }
        let (frames, dropped) = state.withLock { ($0.bufferFrames, $0.droppedBuffers) }
        if !toldBuffers, frames > 0 {
            toldBuffers = true
            write(String(format: "0.000 buffers seconds=%.3f\n", Double(frames) / rate))
        }
        if !toldDropped, dropped > 0 {
            toldDropped = true
            VoiceAudio.log.notice("recording: the disk fell behind, audio is dropped and written as silence")
        }
        while true {
            let (start, count) = state.withLock { ($0.read, $0.count) }
            guard count > 0 else { return }
            let n = min(count, Int(chunk.frameCapacity))
            // The writer's own copy, outside the lock: the audio thread only
            // writes past what is filled.
            let target = chunk.floatChannelData![0]
            let first = min(n, capacity - start)
            target.update(from: ring + start, count: first)
            if n > first { (target + first).update(from: ring, count: n - first) }
            chunk.frameLength = AVAudioFrameCount(n)
            do {
                try file.write(from: chunk)
            } catch {
                // The disk refused: nothing more is written, and the file
                // is closed at the stop as it is.
                VoiceAudio.log.error("recording: writing failed, the rest is not recorded")
                self.file = nil
                return
            }
            written += n
            state.withLock {
                $0.read = ($0.read + n) % capacity
                $0.count -= n
            }
        }
    }

    /// Ends the recording: no more is taken, what is in the ring and the
    /// silence owed are written, and both files closed, on `queue`. With
    /// `waitUpTo`, this waits that long for it (a quit). Main thread.
    func stop(waitUpTo wait: TimeInterval? = nil) {
        let first = state.withLock { s -> Bool in
            defer { s.stopped = true }
            return !s.stopped
        }
        guard first else { return }
        if let quitObserver { NotificationCenter.default.removeObserver(quitObserver) }
        quitObserver = nil
        let done = DispatchSemaphore(value: 0)
        Self.queue.async { [self] in
            drain()
            let (gap, dropped) = state.withLock { ($0.gap, $0.droppedBuffers) }
            if gap > 0, let file {
                // The silence owed, so the file is as long as what was fed.
                var left = gap
                chunk.floatChannelData![0].update(repeating: 0, count: Int(chunk.frameCapacity))
                while left > 0 {
                    let n = min(left, Int(chunk.frameCapacity))
                    chunk.frameLength = AVAudioFrameCount(n)
                    guard (try? file.write(from: chunk)) != nil else { break }
                    written += n
                    left -= n
                }
            }
            wake.cancel()
            file?.close()
            file = nil
            let seconds = Double(written) / rate
            write(String(format: "%.3f end seconds=%.3f dropped=%d\n", seconds, seconds, dropped))
            try? events?.close()
            events = nil
            let bytes = (try? FileManager.default.attributesOfItem(atPath: audioURL.path)[.size] as? Int) ?? 0
            VoiceAudio.log.notice("recording: stopped, \(String(format: "%.1f", seconds), privacy: .public) s, \(bytes, privacy: .public) bytes, \(dropped, privacy: .public) buffers dropped")
            done.signal()
        }
        if let wait { _ = done.wait(timeout: .now() + wait) }
    }

    /// Removes every recording in `folder` last written `age` ago or more:
    /// only the files a recording is made of (`stamp`'s names, `.caf` and
    /// `-events.txt`), so a marks file the owner wrote beside one stays.
    /// Removed, not moved to the Trash: Wortel made them for itself, and
    /// `../../docs/decisions.md` says how old they may get. On `queue`.
    static func sweep(folder: URL = folder, olderThan age: TimeInterval = keptFor, now: Date = Date()) {
        let files = FileManager.default
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        guard let names = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) else { return }
        let cutoff = now.addingTimeInterval(-age)
        for url in names where isRecording(url.lastPathComponent) {
            guard let date = try? url.resourceValues(forKeys: keys).contentModificationDate, date <= cutoff else { continue }
            try? files.removeItem(at: url)
        }
    }

    /// Whether `name` is one of a recording's files.
    static func isRecording(_ name: String) -> Bool {
        name.wholeMatch(of: #/\d{4}-\d{2}-\d{2}-\d{6}(-\d+)?(\.caf|-events\.txt)/#) != nil
    }
}
#endif
