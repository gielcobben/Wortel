#if DEBUG
import AVFoundation
import CoreML
import Foundation
import os

/// Hears whether the person has finished their turn, from the sound and not
/// the words: Smart Turn v3.2 (Pipecat, BSD-2-Clause) run through Core ML
/// (`docs/voice-call.md`, "Smart Turn, watching"). One a call, made when
/// the call starts and let go when it ends (`VoiceListener`).
///
/// What goes in: up to 8 seconds of 16 kHz mono Float32, the end of the
/// turn, zero-padded at the FRONT when shorter (the model was trained with
/// the speech at the end of the window). What comes out: the chance, 0 to 1,
/// that the turn is complete; 0.5 and above is the model's own "complete".
/// The log-mel front end Whisper uses is inside the converted model
/// (`scripts/smart-turn/`), so there is no feature code here to get wrong.
/// It means nothing on a window with no speech in it (silence came out 0.46,
/// noise 0.8): the listener asks only once the turn has words.
///
/// Threads.
/// - `append` is for the audio thread. It copies into a ring made once,
///   under a lock, allocates nothing and never waits on anything but that
///   lock, which is held for a copy of at most one buffer.
/// - The model loads, and predictions run, on `queue`, a serial queue of this
///   type's own, never on main and never on the audio thread. A prediction
///   copies its window out of the ring under the same lock (at most 0.5 MB),
///   then runs.
/// - `complete`'s answer comes on the main queue.
/// Everything else is thread-safe by that lock or touched only on `queue`.
@available(macOS 26.0, *)
final class VoiceTurnDetector: @unchecked Sendable {
    /// What the model hears: 16 kHz mono, 8 s.
    static let sampleRate = 16_000
    static let windowSamples = 8 * sampleRate
    /// What the ring keeps: the window, and 4 s more, so a pause can be
    /// judged on the audio up to its own close when the turn's first words
    /// come after it (speech recognition runs up to a second behind, and its
    /// catch-up up to a second more; `VoiceListener`).
    static let keptSamples = 12 * sampleRate
    /// The converted model's names (`scripts/smart-turn/convert.py`).
    private static let inputName = "audio"
    private static let outputName = "probability"

    private static let log = Logger(subsystem: "com.gielcobben.Wortel", category: "voice-call")

    /// The bundled, compiled model: `SmartTurn.mlmodelc` in the app's
    /// resources (Xcode compiles `Resources/SmartTurn.mlpackage` there, in
    /// Debug builds only). Nil if it is missing.
    static var bundledModelURL: URL? {
        Bundle.main.url(forResource: "SmartTurn", withExtension: "mlmodelc")
    }

    /// One judgement: the chance the turn is complete, how long the copy
    /// and the prediction took, and how much audio of the turn the window
    /// held, in seconds (the rest was zeros).
    struct Answer: Equatable, Sendable {
        let probability: Float
        let seconds: TimeInterval
        let heard: Double
    }

    /// The ring: every sample appended so far is numbered from 0 (`total`
    /// is the next one's number); the last `keptSamples` of them are kept,
    /// sample n at index n % keptSamples. Made once, never grown or freed
    /// while the detector lives.
    private struct Ring {
        var total = 0
    }
    private let ring: UnsafeMutablePointer<Float>
    private let state = OSAllocatedUnfairLock(initialState: Ring())

    private let queue = DispatchQueue(label: "sh.wortel.voice-turn-detector", qos: .userInitiated)
    // Only touched on `queue`.
    private var model: MLModel?
    private var input: MLMultiArray?
    private var failed = false

    /// How long the model took to load, and its warm-up prediction took, in
    /// seconds, once loaded. Nil until then. For the log and for tests.
    var loadSeconds: TimeInterval? { timings.withLock { $0.load } }
    var warmUpSeconds: TimeInterval? { timings.withLock { $0.warm } }
    private struct Timings { var load: TimeInterval?; var warm: TimeInterval? }
    private let timings = OSAllocatedUnfairLock(initialState: Timings())

    /// Starts loading the model off main at once. `warmUp` runs one
    /// prediction on silence after loading, so the first real one doesn't pay
    /// for Core ML preparing the model (the app wants it; a measurement of the
    /// first prediction doesn't).
    init(modelURL: URL, warmUp: Bool = true) {
        ring = .allocate(capacity: Self.keptSamples)
        ring.initialize(repeating: 0, count: Self.keptSamples)
        queue.async { [self] in load(modelURL, warmUp: warmUp) }
    }

    deinit {
        ring.deallocate()
    }

    // MARK: Audio in

    /// `count` samples of 16 kHz mono Float32, as the audio thread has them.
    func append(_ samples: UnsafePointer<Float>, count: Int) {
        guard count > 0 else { return }
        let capacity = Self.keptSamples
        state.withLockUnchecked { s in
            // A buffer longer than the ring: only its end can be kept, but
            // every sample is still counted.
            let skipped = max(0, count - capacity)
            var at = (s.total + skipped) % capacity
            var left = count - skipped
            var source = samples + skipped
            while left > 0 {
                let n = min(left, capacity - at)
                ring.advanced(by: at).update(from: source, count: n)
                source += n
                left -= n
                at = (at + n) % capacity
            }
            s.total += count
        }
    }

    /// The buffer the recogniser was just fed: mono, 16 kHz, 16-bit integers
    /// or 32-bit floats. Any other shape is not the model's and is ignored;
    /// the listener makes no detector for one.
    func append(_ buffer: AVAudioPCMBuffer) {
        guard buffer.format.channelCount == 1, Int(buffer.format.sampleRate) == Self.sampleRate else { return }
        if let floats = buffer.floatChannelData?[0] {
            append(floats, count: Int(buffer.frameLength))
        } else if let ints = buffer.int16ChannelData?[0] {
            // Integers are scaled a few hundred at a time through a buffer
            // on the stack, so nothing is allocated.
            let frames = Int(buffer.frameLength)
            var offset = 0
            withUnsafeTemporaryAllocation(of: Float.self, capacity: 512) { scratch in
                while offset < frames {
                    let n = min(512, frames - offset)
                    for i in 0..<n { scratch[i] = Float(ints[offset + i]) / 32_768 }
                    append(scratch.baseAddress!, count: n)
                    offset += n
                }
            }
        }
    }

    /// How many samples have been appended: the next one's number.
    var appended: Int { state.withLock { $0.total } }

    // MARK: Prediction

    /// Runs the model on the samples numbered `from` up to `through` (not
    /// included), at most the last 8 s of them, and answers on main: nil if
    /// the model failed to load or to predict, or no sample of that stretch
    /// is still kept. Samples asked for but no longer kept, before the
    /// window or overwritten, are zeros at the front. The audio is copied
    /// when the prediction starts on `queue`, so a call made before the
    /// model has loaded waits for it.
    func complete(from: Int, through: Int, _ done: @escaping @MainActor (Answer?) -> Void) {
        queue.async { [self] in
            let start = DispatchTime.now().uptimeNanoseconds
            let result = predict(from: from, through: through)
            let seconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
            let answer = result.map { Answer(probability: $0.probability, seconds: seconds, heard: $0.heard) }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(answer) } }
        }
    }

    // Everything below runs on `queue`.

    private func load(_ url: URL, warmUp: Bool) {
        let start = DispatchTime.now().uptimeNanoseconds
        do {
            let configuration = MLModelConfiguration()
            configuration.computeUnits = .all
            let loaded = try MLModel(contentsOf: url, configuration: configuration)
            let array = try MLMultiArray(shape: [1, NSNumber(value: Self.windowSamples)], dataType: .float32)
            array.dataPointer.assumingMemoryBound(to: Float.self).update(repeating: 0, count: Self.windowSamples)
            input = array
            model = loaded
            let load = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
            timings.withLock { $0.load = load }
            var warm: TimeInterval?
            if warmUp {
                let warmStart = DispatchTime.now().uptimeNanoseconds
                // A window of zeros is a valid input; this only primes Core ML.
                _ = run()
                let took = Double(DispatchTime.now().uptimeNanoseconds - warmStart) / 1e9
                timings.withLock { $0.warm = took }
                warm = took
            }
            Self.log.notice("smart-turn: the model loaded in \(Int((load * 1000).rounded()), privacy: .public) ms, warmed up in \(warm.map { "\(Int(($0 * 1000).rounded())) ms" } ?? "-", privacy: .public)")
        } catch {
            failed = true
            Self.log.error("smart-turn: the model did not load (\((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public)), the word rule decides")
        }
    }

    /// The window copied into `input`, oldest first and zeros in front, and
    /// the model run on it.
    private func predict(from: Int, through: Int) -> (probability: Float, heard: Double)? {
        guard !failed, let input else { return nil }
        let target = input.dataPointer.assumingMemoryBound(to: Float.self)
        let window = Self.windowSamples, capacity = Self.keptSamples
        let held = state.withLockUnchecked { s -> Int in
            let end = min(through, s.total)
            let begin = max(from, end - window, s.total - capacity, 0)
            let count = max(0, end - begin)
            let pad = window - count
            if pad > 0 { target.update(repeating: 0, count: pad) }
            var at = begin % capacity
            var written = 0
            while written < count {
                let n = min(count - written, capacity - at)
                (target + pad + written).update(from: ring + at, count: n)
                written += n
                at = (at + n) % capacity
            }
            return count
        }
        guard held > 0, let probability = run() else { return nil }
        return (probability, Double(held) / Double(Self.sampleRate))
    }

    private func run() -> Float? {
        guard let model, let input else { return nil }
        do {
            let features = try MLDictionaryFeatureProvider(dictionary: [Self.inputName: MLFeatureValue(multiArray: input)])
            let out = try model.prediction(from: features)
            guard let array = out.featureValue(for: Self.outputName)?.multiArrayValue, array.count > 0 else { return nil }
            let value = array[0].floatValue
            return value.isFinite ? value : nil
        } catch {
            Self.log.error("smart-turn: a judgement failed (\((error as NSError).domain, privacy: .public) \((error as NSError).code, privacy: .public))")
            return nil
        }
    }
}
#endif
