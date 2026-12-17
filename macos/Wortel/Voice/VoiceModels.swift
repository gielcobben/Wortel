import FluidAudio
import Foundation

/// What the voice call's downloaded models share, all through FluidAudio:
/// Supertonic 3, the second voice (`VoiceSupertonicModel`), and the two
/// recognisers, Nemotron (`VoiceNemotronModel`) and Parakeet
/// (`VoiceParakeetModel`). Where they are fetched from and which commit of
/// each, set in one place; and the mark that says a model's folder may be
/// used.
@available(macOS 26.0, *)
enum VoiceModels {
    /// Each model's repository, and the commit of it this code was written
    /// and measured against. FluidAudio follows `main`; the pin is laid
    /// over it (`ModelRegistry.revisionOverrides`).
    static let supertonic = (repository: "FluidInference/supertonic-3-coreml",
                             revision: "2b5b939dfa1bca362c5212dcafeb8aadde90b1bc")
    static let nemotron = (repository: "FluidInference/nemotron-labs-unified-asr-0.6b-coreml",
                           revision: "bd13ddde81d3134719c520845346b3252daf3175")
    static let parakeet = (repository: "FluidInference/parakeet-tdt-0.6b-v3-coreml",
                           revision: "7dd20fe6b1797d35f5e3307e8b1732d9a178edfe")

    /// Where FluidAudio fetches from and which commits, set once, by
    /// whichever model is first fetched or loaded, before any of its
    /// downloads. Every pin in one assignment: FluidAudio's dictionary is
    /// a plain static with no lock, and two models each adding their own
    /// key from their own first use, on two threads at once, could lose one
    /// (the review of 2026-12-12). A `static let` runs this once, whatever
    /// the thread. Its own default for the host can be changed by an
    /// environment variable, which this overrides. FluidAudio's log lines
    /// go to the system log only, warnings and up: in a Debug build it
    /// mirrors everything to the console.
    static let configured: Void = {
        ModelRegistry.baseURL = "https://huggingface.co"
        ModelRegistry.revisionOverrides = ModelRegistry.revisionOverrides.merging(
            [supertonic.repository: supertonic.revision, nemotron.repository: nemotron.revision,
             parakeet.repository: parakeet.revision]) { _, pinned in pinned }
        AppLogger.minimumLevel = .warning
        AppLogger.mirrorsToConsole = false
    }()

    /// What a model's mark says (`wortel-ready` in its folder): ready, the
    /// files down and the model checked; down but too slow on this Mac to
    /// use when it was checked (`VoiceText.runsTooSlowly`); or neither, as
    /// with no mark, or one of another revision.
    enum Mark: Equatable { case ready, slow, none }

    static func mark(at url: URL, revision: String) -> Mark {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return .none }
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.first == revision else { return .none }
        return lines.contains("slow") ? .slow : .ready
    }

    /// The revision, and "slow" on a line of its own when it was.
    static func write(_ mark: Mark, at url: URL, revision: String) throws {
        try Data((revision + (mark == .slow ? "\nslow\n" : "\n")).utf8).write(to: url, options: .atomic)
    }

    /// What stopped a download or a set-up, as the rules read it
    /// (`VoiceSetupRules.outcome`): FluidAudio's errors unwrapped to the
    /// network, an HTTP status, files that aren't there, a full disk, or
    /// the model itself. `reason` is the model's own fixed words for it
    /// (`VoiceDownloadedModel.reason`), which name a slow check.
    ///
    /// Hugging Face, asked for a pinned revision that is gone, answers the
    /// file listing with a 404 and a JSON object (`{"error":"Invalid rev
    /// id: …"}`), and FluidAudio, which expects a list, throws
    /// `invalidResponse`; a file gone from a revision is a 404 for the
    /// file (`downloadFailed` over an "HTTP" error), or, missing from the
    /// listing, `modelNotFound` once the rest is down. A repository that
    /// is gone answers 401. Measured with curl, 2026-12-16.
    static func signal(_ error: Error, reason: String) -> VoiceSetupRules.Signal {
        if error is CancellationError { return .cancelled }
        if reason == "too slow on this Mac" { return .slow }
        if let error = error as? DownloadError {
            switch error {
            case .downloadFailed(_, let underlying): return signal(underlying, reason: "")
            case .invalidResponse, .modelNotFound, .modelMissing: return .missingFiles
            case .rateLimited, .stalled: return .network
            case .invalidArtifact, .htmlErrorResponse: return .badFile
            case .networkDisabled: return .setUp
            }
        }
        if let error = error as? Supertonic3Error, case .downloadFailed = error { return .network }
        if let error = error as? URLError {
            switch error.code {
            case .cancelled: return .cancelled
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff,
                 .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return .offline
            default: return .network
            }
        }
        let ns = error as NSError
        if ns.domain == "HTTP" { return .http(ns.code) }
        if (ns.domain == NSCocoaErrorDomain && ns.code == NSFileWriteOutOfSpaceError)
            || (ns.domain == NSPOSIXErrorDomain && ns.code == Int(ENOSPC)) {
            return .outOfSpace
        }
        return .setUp
    }
}

/// What Settings and a call need of a recogniser's downloaded model
/// (`VoiceNemotronModel`, `VoiceParakeetModel`): whether it is here and
/// checked, fetching it, getting it ready, and where its files are to put
/// them in the Trash. Each is an enum of statics, as the model's files are
/// one per data folder.
@available(macOS 26.0, *)
protocol VoiceDownloadedModel {
    /// Fixed words for the log: "nemotron", "parakeet".
    static var logName: String { get }
    /// Down, loaded and checked: a call may use it (`VoiceModels.Mark`).
    static var isReady: Bool { get }
    /// Down, and too slow on this Mac when it was last checked.
    static var isSlow: Bool { get }
    /// What Move to Trash puts in the Trash.
    static var repositoryFolder: URL { get }
    /// Fetches what isn't there yet, reporting how far (0 to 1).
    static func download(progress: @escaping @Sendable (Double) -> Void) async throws
    /// The first load after a download, timed on silence, then marked
    /// ready or slow. Throws when slow. Returns the time the check took.
    @discardableResult static func prepare() async throws -> Double
    /// Fixed words for an error, for the log.
    static func reason(_ error: Error) -> String
}
