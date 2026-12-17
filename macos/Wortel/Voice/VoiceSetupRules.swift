import Foundation

/// Where the voice's setup is (`VoiceSetup`): Supertonic 3 and Nemotron,
/// downloaded together as "the voice", read as one by the welcome's page,
/// the titlebar's phone, the call card and Settings ▸ Speech Models.
enum VoiceSetupPhase: Equatable {
    /// Neither under way, and not both here. One may be (`VoiceSetup.supertonicReady`).
    case notDownloaded
    /// Download Voice was pressed and the free space is being read.
    case checkingSpace
    case downloading(VoiceSetupProgress)
    /// Stopped on the network; it goes on by itself once the Mac is back
    /// online, from what came down.
    case paused(VoiceSetupProgress)
    /// Nothing under way, and one of the two stopped, with why.
    case failed(VoiceModelFailure)
    /// Both here and checked at speed: calls hear with Nemotron and speak
    /// with Supertonic 3 unless another was chosen.
    case ready
}

/// How far the voice's download is, over both models.
struct VoiceSetupProgress: Equatable {
    /// The model under way now: Supertonic 3 first, then Nemotron.
    let model: VoiceModel
    /// Down, and being set up for this Mac (Core ML's compile, then the
    /// timed check): no bytes move meanwhile.
    let settingUp: Bool
    /// Over both models, ready ones counted whole.
    let bytesDone: Int64
    let bytesTotal: Int64
    /// About how long until both are ready, once there is a rate to go by.
    let secondsLeft: Double?

    var fraction: Double {
        bytesTotal > 0 ? min(max(Double(bytesDone) / Double(bytesTotal), 0), 1) : 0
    }
}

/// The voice's setup as rules, Foundation only, so each is tested
/// (`VoiceSetupRulesTests`): whether this Mac is offered it, the room it
/// needs, what an error does to a download, how long to wait before going
/// on, the phase the two models' states add up to, the time left, and the
/// recogniser and voice a call uses when none was chosen.
enum VoiceSetupRules {
    /// The two models, in the order they are fetched: Supertonic first, as
    /// it is smaller and the welcome plays it once it is here.
    static let models: [VoiceModel] = [.supertonic, .nemotron]

    // MARK: This Mac

    /// Whether this Mac is offered the voice: macOS 26, which the call
    /// needs, and Apple silicon, whose Neural Engine the models need (on
    /// Intel the speed check would mark them slow). Read at run time: on
    /// Apple silicon an Intel build under Rosetta says so too.
    static var isOffered: Bool {
        guard #available(macOS 26.0, *) else { return false }
        return isOffered(macOS26: true, appleSilicon: isAppleSilicon)
    }

    static func isOffered(macOS26: Bool, appleSilicon: Bool) -> Bool { macOS26 && appleSilicon }

    private static var isAppleSilicon: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 && value == 1
    }

    // MARK: Room

    /// Free space needed before the download starts: the models take
    /// 843 MB, and Core ML's compile and a disk with room to work need
    /// more; a nearly full disk is what made the models too slow once
    /// (`docs/decisions.md`, 2026-12-12).
    static let neededFreeBytes: Int64 = 5_000_000_000

    /// Room to start. Unknown (the volume wouldn't say) starts: the disk
    /// filling is still caught as it comes down (`Signal.outOfSpace`).
    static func hasRoom(available: Int64?) -> Bool {
        guard let available else { return true }
        return available >= neededFreeBytes
    }

    // MARK: When a download stops

    /// What stopped a download, read from FluidAudio's errors
    /// (`VoiceModels.signal`).
    enum Signal: Equatable {
        case cancelled
        /// The Mac is offline: no route, no host, the connection lost.
        case offline
        /// The network otherwise: a timeout, a stall, a rate limit.
        case network
        /// A file's request answered with this status.
        case http(Int)
        /// The pinned revision's listing or files aren't there.
        case missingFiles
        /// A file came down wrong: not the size the listing gave, or a
        /// web page instead (a proxy's). Tried once more, then given up
        /// (`givesUp`): it may come down wrong every time.
        case badFile
        /// The disk filled.
        case outOfSpace
        /// Down, and too slow on this Mac.
        case slow
        /// Anything else, Core ML's load among it.
        case setUp
    }

    enum Outcome: Equatable {
        /// Cancelled: back to not downloaded, what came down kept.
        case stopped
        /// Waits for the network and goes on by itself.
        case waitForConnection
        case failed(VoiceModelFailure)
    }

    static func outcome(_ signal: Signal) -> Outcome {
        switch signal {
        case .cancelled: .stopped
        case .offline, .network, .badFile: .waitForConnection
        case .http(let status):
            // A timeout, a rate limit or the server's own trouble passes;
            // any other refusal of a pinned file doesn't.
            if status == 408 || status == 429 || (500...599).contains(status) { .waitForConnection }
            else if (400...499).contains(status) { .failed(.filesGone) }
            else { .failed(.setUp) }
        case .missingFiles: .failed(.filesGone)
        case .outOfSpace: .failed(.noSpace)
        case .slow: .failed(.tooSlow)
        case .setUp: .failed(.setUp)
        }
    }

    /// Online waits in a row that got no further before a download gives
    /// up, about ten minutes of them (`retryDelay`): Try Again then.
    static let onlineWaitsAllowed = 6

    /// Whether a download that waits for the network gives up instead
    /// (`.failed(.unreachable)`), so it never turns for ever with no Try
    /// Again (review of 284ffe5f): a file that came down wrong twice, or
    /// `onlineWaitsAllowed` online waits that got no further. Waits
    /// while offline don't count: the Mac coming back is what they wait
    /// for.
    static func givesUp(badFiles: Int, onlineWaits: Int) -> Bool {
        badFiles >= 2 || onlineWaits > onlineWaitsAllowed
    }

    /// How long a waiting download waits before it tries again: offline,
    /// until the Mac is back online (nil); online (a stall, the server's
    /// trouble), 5 s, then twice as long each time it fails again without
    /// getting further, at most 5 minutes. `attempt` counts from 1.
    static func retryDelay(attempt: Int, online: Bool) -> TimeInterval? {
        guard online else { return nil }
        let doubled = 5 * pow(2, Double(max(attempt, 1) - 1))
        return min(doubled, 300)
    }

    // MARK: The phase

    /// The phase the two models' states add up to. Under way wins, so the
    /// phone's ring turns while Nemotron comes down after Supertonic
    /// stopped; then a failure, then both ready.
    static func phase(supertonic: VoiceModelState, nemotron: VoiceModelState,
                      supertonicBytes: Int64, nemotronBytes: Int64,
                      checkingSpace: Bool, secondsLeft: Double?) -> VoiceSetupPhase {
        if supertonic == .ready, nemotron == .ready { return .ready }
        if checkingSpace { return .checkingSpace }
        let both = [(VoiceModel.supertonic, supertonic, supertonicBytes), (.nemotron, nemotron, nemotronBytes)]
        if let (model, state, _) = both.first(where: { $0.1.isUnderWay }) {
            let progress = VoiceSetupProgress(
                model: model, settingUp: state == .preparing,
                bytesDone: both.reduce(0) { $0 + bytesDone($1.1, of: $1.2) },
                bytesTotal: supertonicBytes + nemotronBytes, secondsLeft: secondsLeft)
            // Paused only while nothing moves: one waiting beside one
            // coming down is still downloading.
            let moving = both.contains { $0.1.isUnderWay && !$0.1.isWaiting }
            return moving ? .downloading(progress) : .paused(progress)
        }
        for (_, state, _) in both {
            if case .failed(let why) = state { return .failed(why) }
        }
        return .notDownloaded
    }

    /// What of a model counts as down: all of it once down, how far while
    /// it comes down or waits, nothing otherwise.
    static func bytesDone(_ state: VoiceModelState, of total: Int64) -> Int64 {
        switch state {
        case .ready, .preparing: total
        case .downloading(let done?), .waiting(let done?): Int64(min(max(done, 0), 1) * Double(total))
        case .downloading(nil), .waiting(nil), .notDownloaded, .failed: 0
        }
    }

    // MARK: Time left

    /// Setting a model up for this Mac once it is down: Core ML's compile
    /// (about 7 s measured) and the timed check.
    static let setUpSeconds: Double = 10

    /// The download's rate over its last few seconds, from the bytes done
    /// read about once a second, and the time left at it. Starts over when
    /// the count goes back (a download begun again) or the download waits.
    struct Rate: Equatable {
        /// Seconds of samples the rate is taken over.
        static let window: Double = 8
        /// Seconds of samples before a rate is given.
        static let least: Double = 2

        private(set) var samples: [Sample] = []

        struct Sample: Equatable {
            let time: Double
            let bytes: Int64
        }

        mutating func add(time: Double, bytes: Int64) {
            if let last = samples.last, bytes < last.bytes || time < last.time { samples = [] }
            samples.append(Sample(time: time, bytes: bytes))
            samples.removeAll { time - $0.time > Self.window }
        }

        mutating func reset() { samples = [] }

        /// Bytes a second, once there are enough samples and they moved.
        var bytesPerSecond: Double? {
            guard let first = samples.first, let last = samples.last, last.time - first.time >= Self.least,
                  last.bytes > first.bytes else { return nil }
            return Double(last.bytes - first.bytes) / (last.time - first.time)
        }
    }

    /// About how long until both are ready: what is left to come down at
    /// the rate, and a set-up for each model not set up yet. Nil without a
    /// rate, unless only setting up is left.
    static func secondsLeft(bytesLeft: Int64, bytesPerSecond: Double?, setUpsLeft: Int) -> Double? {
        let setUp = Double(max(setUpsLeft, 0)) * setUpSeconds
        guard bytesLeft > 0 else { return setUp }
        guard let rate = bytesPerSecond, rate > 0 else { return nil }
        return Double(bytesLeft) / rate + setUp
    }

    // MARK: What a call uses unless chosen

    /// The recogniser a call hears with: the one chosen in Settings, else
    /// the best ready on this Mac, Nemotron once it is downloaded and
    /// checked at speed, speech recognition until then. `stored` is the
    /// stored choice's raw value if it names one (`VoiceRecogniserKind`).
    static func recogniser(stored: String?, nemotronReady: Bool) -> String {
        if let stored, !stored.isEmpty { return stored }
        return nemotronReady ? "nemotron" : "speech"
    }

    /// The engine a call speaks with: the one chosen, else Supertonic 3
    /// once it is downloaded and checked at speed, Apple's until then.
    /// `stored` only if it names an engine (`VoiceSpeaking.engines`).
    static func engine(stored: String?, supertonicReady: Bool) -> String {
        if let stored, !stored.isEmpty { return stored }
        return supertonicReady ? "supertonic-3" : "apple"
    }
}
