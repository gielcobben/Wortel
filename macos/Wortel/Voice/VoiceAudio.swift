#if DEBUG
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
/// main-thread state. Everything else is main-thread only.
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
    /// to count a quarter second in.
    private static func windowLoudness(of buffer: AVAudioPCMBuffer, into levels: UnsafeMutableBufferPointer<Float>) -> Int {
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
#endif
