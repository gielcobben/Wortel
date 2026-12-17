import Foundation

/// What the welcome's voice page says: a row for each of the two models
/// the voice is (Supertonic 3, which speaks, and Nemotron, which hears),
/// with its size and a download button, and one line under them.
/// Foundation only, so every line is tested (`WelcomeVoiceTextTests`); the
/// page that draws it is `WelcomeVoicePage`.
///
/// Nothing on the page has to be pressed (the owner, 2026-12-16): Continue
/// goes on whether or not anything was downloaded, and a download goes on
/// by itself after the page has gone, shown on the titlebar's phone.
enum WelcomeVoiceText {
    /// Where one model's row is.
    enum Row: Equatable {
        /// Not here: its size and the download button.
        case offered
        /// Asked for, behind the other one or the free space being read.
        case queued
        /// Coming down, how far (0 to 1) when known.
        case downloading(Double?)
        /// Waiting for the network, where it stopped.
        case paused(Double?)
        /// Down, being set up for this Mac.
        case settingUp
        case ready
        case failed(VoiceModelFailure)

        /// The download button shows: not asked for, or stopped (it then
        /// tries again from what came down).
        var offersDownload: Bool {
            switch self {
            case .offered, .failed: return true
            case .queued, .downloading, .paused, .settingUp, .ready: return false
            }
        }
    }

    /// A model's row from its download's state, and whether the voice's
    /// setup has it waiting its turn.
    static func row(_ state: VoiceModelState, queued: Bool) -> Row {
        switch state {
        case .notDownloaded: return queued ? .queued : .offered
        case .downloading(let done): return .downloading(done)
        case .waiting(let done): return .paused(done)
        case .preparing: return .settingUp
        case .ready: return .ready
        case .failed(let why): return queued ? .queued : .failed(why)
        }
    }

    /// The words at a row's end, beside its button or its ring: the size
    /// before it is asked for, then how far, in whole megabytes as Settings
    /// counts them (`VoiceModelText.size`).
    static func trailing(_ row: Row, bytes: Int64) -> String {
        switch row {
        case .offered: return VoiceModelText.size(bytes)
        case .queued: return "Waiting"
        case .downloading(let done):
            guard let done else { return "Starting" }
            return "\(megabytes(Int64(Double(bytes) * min(max(done, 0), 1)))) of \(VoiceModelText.size(bytes))"
        case .paused: return "Paused"
        case .settingUp: return "Setting up"
        case .ready: return "Downloaded"
        case .failed: return "Stopped"
        }
    }

    /// What each model does, under its name.
    static func detail(_ model: VoiceModel) -> String {
        switch model {
        case .supertonic: return "Your agent\u{2019}s voice"
        case .nemotron, .parakeet: return "Hears you, on this Mac"
        }
    }

    /// The line under the rows: the recommendation, what a call uses
    /// without them, and Supertonic's licence, which downloading it agrees
    /// to. A stop says why instead, and a wait for the network says so.
    /// Markdown, for the licence's link.
    static func caption(_ rows: [Row], licenceLink: String) -> (text: String, problem: Bool) {
        for row in rows {
            if case .failed(let why) = row { return (why.message, true) }
        }
        if rows.contains(where: { if case .paused = $0 { true } else { false } }) {
            return (VoiceModelText.waiting, false)
        }
        if !rows.isEmpty, rows.allSatisfy({ $0 == .ready }) {
            return ("Both are downloaded. Your next call uses\u{00A0}them.", false)
        }
        return ("Recommended. Without them, calls use the voice built into macOS. "
                + "Supertonic\u{2019}s [licence](\(licenceLink)) rules out some\u{00A0}uses.", false)
    }

    /// Bytes as whole megabytes with no unit, rounded as `VoiceModelText.size`
    /// rounds, so "312 of 621 MB" never reads as two ways of counting.
    static func megabytes(_ bytes: Int64) -> String {
        Int((Double(max(bytes, 0)) / 1_000_000).rounded()).formatted()
    }

    #if DEBUG
    /// A row for a picture of the page (`WelcomeSnapshots`), from the
    /// voice's phase over both models: Supertonic comes down first.
    static func stagedRow(_ model: VoiceModel, phase: VoiceSetupPhase) -> Row {
        switch phase {
        case .notDownloaded: return .offered
        case .checkingSpace: return .queued
        case .downloading(let progress):
            if progress.model == model { return progress.settingUp ? .settingUp : .downloading(progress.fraction) }
            return model == .supertonic ? .ready : .queued
        case .paused(let progress):
            if progress.model == model { return .paused(progress.fraction) }
            return model == .supertonic ? .ready : .queued
        case .failed(let why): return model == .supertonic ? .ready : .failed(why)
        case .ready: return .ready
        }
    }
    #endif
}
