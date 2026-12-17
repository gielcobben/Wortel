import AVFoundation

/// A sound of the call's own outside a call's engine: the ring, and the
/// hang-up tone. A small engine of its own, stopped as soon as the sound
/// is done, so the speakers are let go at once for the call that follows
/// (`VoiceAudio.waitForLetGo`). Measured on this Mac's speakers on
/// 2026-12-16: an `AVAudioPlayer`, stopped or played to its end, held the
/// output for 2.1 to 2.2 s afterwards, so a call answered from the ring
/// always waited out the 2 s limit; this engine let go 39 ms after its
/// stop. Main thread.
@available(macOS 26.0, *)
@MainActor
final class VoiceTonePlayer {
    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private var stopped = false
    private var buffer: AVAudioPCMBuffer?
    private var loops = false
    private var changeObserver: NSObjectProtocol?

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
        self.buffer = buffer
        self.loops = loops
        // The output changed under it (headphones put on mid-ring): the
        // engine stops, and the ring goes on from the new device, as
        // AVAudioPlayer followed the default output. A tone played once is
        // left stopped: it is over in half a second.
        if loops {
            changeObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.restartRing() }
            }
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

    private func restartRing() {
        guard !stopped, let buffer else { return }
        player.stop()
        do {
            try engine.start()
        } catch {
            return VoiceAudio.log.notice("callback: the ring stopped, the output changed and its engine wouldn't start again")
        }
        player.scheduleBuffer(buffer, at: nil, options: .loops)
        player.play()
        VoiceAudio.log.notice("callback: the ring went on after the output changed")
    }

    /// Silent, and the output let go.
    func stop() {
        guard !stopped else { return }
        stopped = true
        if let changeObserver { NotificationCenter.default.removeObserver(changeObserver) }
        changeObserver = nil
        player.stop()
        engine.stop()
    }
}
