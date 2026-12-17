import AVFoundation

/// A sound of the call's own outside a call's engine: the ring, and the
/// hang-up tone. A small engine of its own, stopped as soon as the sound
/// is done, so the speakers are let go at once for the call that follows
/// (`VoiceAudio.waitForLetGo`). Measured on this Mac's speakers on
/// 2026-12-16: an `AVAudioPlayer`, stopped or played to its end, held the
/// output for 2.1 to 2.2 s afterwards, so a call answered from the ring
/// always waited out the 2 s limit; this engine let go 39 ms after its
/// stop. Main thread.
@MainActor
final class VoiceTonePlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var stopped = false

    /// Plays `samples` (mono, at `rate`), once or until `stop`, and stops
    /// itself once a sound played once has been heard to its end.
    init?(samples: [Float], rate: Double, loops: Bool) {
        guard !samples.isEmpty,
              let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))
        else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            buffer.floatChannelData?[0].update(from: source.baseAddress!, count: samples.count)
        }
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        do {
            try engine.start()
        } catch {
            return nil
        }
        if loops {
            player.scheduleBuffer(buffer, at: nil, options: .loops)
        } else {
            player.scheduleBuffer(buffer, at: nil, options: [], completionCallbackType: .dataPlayedBack) { [weak self] _ in
                Task { @MainActor in self?.stop() }
            }
        }
        player.play()
    }

    /// Silent, and the output let go.
    func stop() {
        guard !stopped else { return }
        stopped = true
        player.stop()
        engine.stop()
    }
}
