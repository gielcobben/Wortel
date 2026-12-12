import Foundation

/// A piece of the voice as samples: where the speech in it is, and the
/// quiet an engine leaves around and inside it. Pure, tested
/// (`VoiceSamplesTests`). Foundation only, and not Debug-only, so the
/// tests compile it as it is.
///
/// Apple's voices end every piece 200 to 220 ms after its last sound and
/// begin with none, and the speaker leans on that: `VoiceText.breakInTail`
/// stops the voice inside the quiet at a piece's end. Supertonic 3 makes
/// 270 to 590 ms of quiet before a piece and 410 to 790 ms after it, and a
/// piece longer than its own chunk of about 110 characters is made in
/// parts joined by their quiet, 0.9 s of it measured in the middle of one
/// sentence (2026-12-12). `tightened` gives such a piece Apple's shape.
enum VoiceSamples {
    /// Quiet kept before a piece's first sound.
    static let lead: TimeInterval = 0.02
    /// Quiet kept after its last: Apple's, and more than `breakInTail`.
    static let tail: TimeInterval = 0.2
    /// The longest quiet kept inside a piece: about a sentence's pause.
    /// Supertonic's own between words and clauses inside one of its
    /// chunks were 65 to 205 ms; between two chunks, 0.94 s.
    static let longestPause: TimeInterval = 0.25
    /// What counts as sound: a 5 ms window whose peak is -60 dBFS or more.
    /// Measured on Supertonic 3 (2026-12-12): its quiet is -94 to -102
    /// dBFS; a soft start ("f" of "fine", "h" of "het") rises from -74 and
    /// passes -60 30 to 70 ms before the vowel, so it is kept, and what
    /// is cut below it is 35 dB under the voice. The breath it ends a
    /// piece with sits at -55 to -65 and counts as sound where it passes.
    static let threshold: Float = 0.001
    static let window: TimeInterval = 0.005

    /// `samples` as they should play: from `lead` before the first window
    /// of sound to `tail` after the last (padded with silence when the
    /// engine left less), every quiet inside longer than `longestPause`
    /// cut down to it by taking out its middle. Empty when nothing in it
    /// is loud enough to be sound.
    static func tightened(_ samples: [Float], rate: Double) -> [Float] {
        let runs = sound(in: samples, rate: rate)
        guard let first = runs.first, let last = runs.last else { return [] }
        let leadSamples = Int(lead * rate)
        let tailSamples = Int(tail * rate)
        let pauseHalf = Int(longestPause * rate) / 2
        var out: [Float] = []
        out.reserveCapacity(samples.count)
        var from = max(0, first.lowerBound - leadSamples)
        for (run, next) in zip(runs, runs.dropFirst()) {
            // The quiet between two runs, `run.upperBound..<next.lowerBound`:
            // kept whole if short, else its two ends.
            if next.lowerBound - run.upperBound > 2 * pauseHalf {
                out += samples[from..<(run.upperBound + pauseHalf)]
                from = next.lowerBound - pauseHalf
            }
        }
        let end = min(samples.count, last.upperBound + tailSamples)
        out += samples[from..<end]
        let short = last.upperBound + tailSamples - end
        if short > 0 { out += repeatElement(0, count: short) }
        return out
    }

    /// The stretches of sound in `samples`, as runs of loud windows, in
    /// order. A window is `window` long (the last may be shorter).
    static func sound(in samples: [Float], rate: Double) -> [Range<Int>] {
        let size = max(1, Int(window * rate))
        var runs: [Range<Int>] = []
        var start: Int?
        var index = 0
        samples.withUnsafeBufferPointer { all in
            while index < all.count {
                let end = min(index + size, all.count)
                var peak: Float = 0
                for sample in all[index..<end] { peak = max(peak, abs(sample)) }
                if peak >= threshold {
                    if start == nil { start = index }
                } else if let begun = start {
                    runs.append(begun..<index)
                    start = nil
                }
                index = end
            }
        }
        if let begun = start { runs.append(begun..<samples.count) }
        return runs
    }
}
