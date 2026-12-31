import AVFAudio
import AudioToolbox
import Foundation
import os

/// A call's engine on its way out: shut down, kept until macOS has stopped
/// telling it things, and only then destroyed.
///
/// Destroying it at once crashed Wortel (2026-12-31, AirPods taken out and
/// put back during a call). AVFAudio's I/O unit, as it goes, takes its
/// property listener off, releases the queue that listener hands its work
/// to, and then waits for the voice-processing unit to be done. A
/// notification that unit had already lined up runs during that wait and
/// uses the released queue. A change of device is what lines them up, and
/// is also what a call lets its engine go for.
///
/// Nor can it simply be kept for a while: a voice-processing engine
/// destroyed while a newer one runs stops the newer one, shut down or not
/// (measured 2026-12-31). So the next engine is built once this one is gone
/// (`allGone`, `isEmpty`).
///
/// Main thread, but for `heard`.
@available(macOS 26.0, *)
enum VoiceEngineLeaving {
    /// The longest one is kept: a unit that never goes quiet doesn't hold
    /// up the call for ever.
    static let limit: TimeInterval = 3

    private struct Leaving {
        let engine: AVAudioEngine
        let player: AVAudioPlayerNode
        let since: Date
    }
    nonisolated(unsafe) private static var leaving: [Leaving] = []
    /// When any unit last told its listeners something. One for all of them
    /// and never freed: a listener's own state must outlive its unit too.
    private static let heard = OSAllocatedUnfairLock(initialState: Date.distantPast)

    static var isEmpty: Bool { leaving.isEmpty }

    private static let properties: [AudioUnitPropertyID] = [
        kAudioUnitProperty_StreamFormat, kAudioUnitProperty_SampleRate, kAudioUnitProperty_Latency,
        kAudioOutputUnitProperty_CurrentDevice, kAudioOutputUnitProperty_IsRunning,
    ]

    /// Hear what the engine's voice-processing unit tells AVFAudio, on the
    /// same queue. Once voice processing is on: that makes the unit.
    static func listen(to engine: AVAudioEngine) {
        guard let unit = engine.inputNode.audioUnit else { return }
        for property in properties {
            AudioUnitAddPropertyListener(unit, property, { _, _, _, _, _ in
                VoiceEngineLeaving.heard.withLock { $0 = Date() }
            }, nil)
        }
    }

    /// `engine`, stopped, shut down now and destroyed once it is quiet.
    /// Only one voice processing was tried on: asking any other for its
    /// input node would make one.
    static func leave(_ engine: AVAudioEngine, _ player: AVAudioPlayerNode) {
        if let unit = engine.inputNode.audioUnit { AudioUnitUninitialize(unit) }
        leaving.append(Leaving(engine: engine, player: player, since: Date()))
        if leaving.count == 1 { look() }
    }

    private static func look() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            let now = Date(), last = heard.withLock { $0 }
            leaving.removeAll { one in
                let kept = now.timeIntervalSince(one.since)
                if VoiceText.engineIsQuiet(shut: one.since, heard: last, now: now) { return true }
                guard kept >= limit else { return false }
                VoiceAudio.log.error("audio: an engine let go never went quiet, destroyed after \(Int(kept * 1000), privacy: .public) ms")
                return true
            }
            if !leaving.isEmpty { look() }
        }
    }

    /// Back once every engine let go is gone, or the wait was cancelled
    /// (its call ended).
    @MainActor
    static func allGone() async {
        while !isEmpty {
            do { try await Task.sleep(for: .milliseconds(10)) } catch { return }
        }
    }
}
