import XCTest

/// `VoiceSamples.tightened`, which gives a piece of Supertonic's speech
/// Apple's shape (20 ms of quiet before, 200 ms after, no pause inside
/// longer than a quarter second), and `VoiceText.estimatedWordStarts`,
/// which places the words of a piece with no word marks.
final class VoiceSamplesTests: XCTestCase {
    private let rate = 44_100.0

    private func quiet(_ seconds: Double) -> [Float] {
        // Supertonic's quiet: noise at about -96 dBFS.
        (0..<Int(seconds * rate)).map { $0 % 2 == 0 ? 0.000_016 : -0.000_016 }
    }

    private func tone(_ seconds: Double, peak: Float) -> [Float] {
        (0..<Int(seconds * rate)).map { peak * Float(sin(Double($0) * 2 * .pi * 220 / rate)) }
    }

    private func seconds(_ samples: [Float]) -> Double { Double(samples.count) / rate }

    func testQuietAroundAPieceIsCutToApplesShape() {
        let piece = quiet(0.45) + tone(1, peak: 0.3) + quiet(0.6)
        let out = VoiceSamples.tightened(piece, rate: rate)
        XCTAssertEqual(seconds(out), 0.02 + 1 + 0.2, accuracy: 0.006)
        // The sound itself is whole, and starts 20 ms in.
        let sound = VoiceSamples.sound(in: out, rate: rate)
        XCTAssertEqual(sound.count, 1)
        XCTAssertEqual(Double(sound[0].lowerBound) / rate, 0.02, accuracy: 0.006)
    }

    /// A soft "f" or "h" rising from -74 dBFS: what passes -60 is kept,
    /// with 20 ms before it.
    func testASoftStartIsNotClipped() {
        let soft = tone(0.03, peak: 0.0002) + tone(0.06, peak: 0.002)  // -74 dBFS, then -54
        let piece = quiet(0.3) + soft + tone(0.5, peak: 0.3) + quiet(0.5)
        let out = VoiceSamples.tightened(piece, rate: rate)
        // 20 ms before the -54 part, which is kept whole, then the vowel.
        XCTAssertEqual(seconds(out), 0.02 + 0.06 + 0.5 + 0.2, accuracy: 0.006)
    }

    /// The quiet between two of the model's chunks, 0.9 s measured in one
    /// sentence, comes down to a quarter second; a word's pause stays.
    func testALongPauseInsideIsShortenedAndAShortOneKept() {
        let piece = quiet(0.3) + tone(0.5, peak: 0.3) + quiet(0.15) + tone(0.5, peak: 0.3)
            + quiet(0.9) + tone(0.5, peak: 0.3) + quiet(0.5)
        let out = VoiceSamples.tightened(piece, rate: rate)
        XCTAssertEqual(seconds(out), 0.02 + 0.5 + 0.15 + 0.5 + 0.25 + 0.5 + 0.2, accuracy: 0.012)
        let runs = VoiceSamples.sound(in: out, rate: rate)
        XCTAssertEqual(runs.count, 3)
        XCTAssertEqual(Double(runs[2].lowerBound - runs[1].upperBound) / rate, 0.25, accuracy: 0.011)
    }

    /// Less quiet after the last sound than Apple's: padded with silence,
    /// so a break at a sentence's end (`VoiceText.breakInTail`) is in quiet.
    func testAShortTailIsPadded() {
        let piece = tone(0.5, peak: 0.3) + quiet(0.05)
        let out = VoiceSamples.tightened(piece, rate: rate)
        XCTAssertEqual(seconds(out), 0.5 + 0.2, accuracy: 0.006)
        XCTAssertTrue(out.suffix(Int(0.12 * rate)).allSatisfy { abs($0) < VoiceSamples.threshold })
    }

    func testNothingLoudIsNothing() {
        XCTAssertTrue(VoiceSamples.tightened(quiet(1), rate: rate).isEmpty)
        XCTAssertTrue(VoiceSamples.tightened([], rate: rate).isEmpty)
    }

    // MARK: - Where the words of a piece with no marks start

    func testEstimatedWordsSpreadOverTheSpeech() {
        let piece = "Done, I made the change."
        let rate = 48_000.0
        let frames = Int64(2 * rate)
        let words = VoiceText.estimatedWordStarts(piece, frames: frames, rate: rate)
        XCTAssertEqual(words.map { String(piece[..<$0.end]) },
                       ["Done,", "Done, I", "Done, I made", "Done, I made the", "Done, I made the change."])
        // The first starts after the lead, none in the tail, in order.
        XCTAssertEqual(words[0].offset, Int64(0.02 * rate))
        XCTAssertLessThan(words.last!.offset, frames - Int64(0.2 * rate))
        XCTAssertEqual(words.map(\.offset), words.map(\.offset).sorted())
        // The comma's pause: "I" starts later than its characters alone say.
        let speech = Double(frames) - 0.22 * rate
        let byCharacters = Int64(0.02 * rate + speech * 6 / 24)
        XCTAssertGreaterThan(words[1].offset, byCharacters)
    }

    func testEstimatedWordsOfNothing() {
        XCTAssertTrue(VoiceText.estimatedWordStarts("", frames: 48_000, rate: 48_000).isEmpty)
        XCTAssertTrue(VoiceText.estimatedWordStarts("   ", frames: 48_000, rate: 48_000).isEmpty)
    }
}
