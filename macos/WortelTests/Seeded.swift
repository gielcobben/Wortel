import Foundation

/// A random number generator that a seed decides, for property tests: a
/// failure says its seed, and the same seed gives the same cases again.
/// SplitMix64, which is small and good enough for picking test cases.
struct Seeded: RandomNumberGenerator {
    private var state: UInt64

    init(_ seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    /// The seeds a property test runs: a fixed set, so a run is repeatable,
    /// and `WORTEL_TEST_SEEDS` (a count) for a longer search by hand. Given
    /// to `xcodebuild` as `TEST_RUNNER_WORTEL_TEST_SEEDS=100000`: it passes on
    /// only what carries that prefix, without it.
    static var seeds: Range<UInt64> {
        let count = ProcessInfo.processInfo.environment["WORTEL_TEST_SEEDS"].flatMap(UInt64.init) ?? 200
        return 0..<count
    }

    mutating func chance(_ p: Double) -> Bool { Double.random(in: 0..<1, using: &self) < p }

    mutating func pick<T>(_ options: [T]) -> T { options.randomElement(using: &self)! }

    mutating func maybe<T>(_ p: Double = 0.5, _ make: (inout Seeded) -> T) -> T? {
        chance(p) ? make(&self) : nil
    }

    /// Text with the characters that break things: quotes, backslashes,
    /// newlines, emoji, combining marks, the empty string.
    mutating func text(max: Int = 24) -> String {
        let alphabet: [String] = ["a", "Z", "0", " ", "/", "~", "\"", "\\", "\n", "\t", "é", "🌱", "\u{301}",
                                  "\u{0}", "-", ".", "{", "}", ":", ","]
        return (0..<Int.random(in: 0...max, using: &self)).map { _ in pick(alphabet) }.joined()
    }

    mutating func date() -> Date {
        // Whole milliseconds: JSON keeps a Date as a Double of seconds, which
        // round-trips exactly at this resolution.
        Date(timeIntervalSince1970: Double(Int.random(in: 1_600_000_000_000...1_900_000_000_000, using: &self)) / 1000)
    }

    mutating func bytes(max: Int) -> [UInt8] {
        (0..<Int.random(in: 0...max, using: &self)).map { _ in UInt8.random(in: 0...255, using: &self) }
    }
}
