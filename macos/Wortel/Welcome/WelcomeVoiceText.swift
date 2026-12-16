import Foundation

/// What the welcome's voice page says and offers, from where the voice's
/// download is (`VoiceSetupPhase`): the line about what Download Voice
/// fetches, the line under the bar once it has started, how full the bar
/// is, and the two buttons at the foot. Foundation only, so every line is
/// tested (`WelcomeVoiceTextTests`); the page that draws it is
/// `WelcomeVoicePage`.
///
/// One place for all of it: the bar and its line take the place of the
/// offer, so the page doesn't grow or jump as the download starts, pauses
/// or fails, and Continue works from the moment Download Voice is pressed.
enum WelcomeVoiceText {
    /// Before the download: what it fetches, from where, and the voice's
    /// licence, which is agreed to by downloading it. `modelsLeft` and
    /// `bytes` are what isn't on this Mac yet: one of the two may be, from
    /// Settings.
    static func offer(modelsLeft: Int, bytes: Int64, licenceLink: String) -> String {
        let what = modelsLeft == 1 ? "one more model" : "two models"
        return "Downloads \(what), \(VoiceModelText.size(bytes)), from Hugging Face. "
            + "The voice\u{2019}s [licence](\(licenceLink)) rules out some uses."
    }

    /// Both models here, before the welcome or since.
    static let ready = "The voice is downloaded and ready for your next call."

    /// The line under the bar, or in the offer's place: nil before the
    /// download (the offer is shown).
    static func status(_ phase: VoiceSetupPhase) -> String? {
        switch phase {
        case .notDownloaded: return nil
        case .checkingSpace: return "Checking the free space\u{2026}"
        case .downloading(let progress): return line(progress)
        case .paused: return VoiceModelText.waiting
        case .failed(let why): return why.message
        case .ready: return ready
        }
    }

    /// "Downloading the voice, 312 of 843 MB, about 2 minutes left": over
    /// both models, in whole megabytes as Settings counts them
    /// (`VoiceModelText.size`). Once all of it is down, the last model's
    /// set-up: no bytes move then.
    static func line(_ progress: VoiceSetupProgress) -> String {
        let left = timeLeft(progress.secondsLeft).map { ", \($0)" } ?? ""
        if progress.settingUp, progress.bytesDone >= progress.bytesTotal {
            return "Setting up the voice for this Mac" + left
        }
        return "Downloading the voice, \(megabytes(progress.bytesDone)) of \(VoiceModelText.size(progress.bytesTotal))" + left
    }

    /// How full the bar is, or nil for no bar: from the press (an empty bar
    /// while the space is read) until the download stops or is done.
    static func bar(_ phase: VoiceSetupPhase) -> Double? {
        switch phase {
        case .checkingSpace: return 0
        case .downloading(let progress), .paused(let progress): return progress.fraction
        case .notDownloaded, .failed, .ready: return nil
        }
    }

    /// Whether the bar stands still: waiting for the network, it greys.
    static func barWaits(_ phase: VoiceSetupPhase) -> Bool {
        if case .paused = phase { return true }
        return false
    }

    /// "about 2 minutes left", rounded to the minute, and to the hour past
    /// one; under a minute, "less than a minute left". Nil when there is no
    /// rate to go by yet. Held together with no-break spaces: the line wraps
    /// before it, never inside it ("about 2" at a line's end).
    static func timeLeft(_ seconds: Double?) -> String? {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return nil }
        let words: String
        if seconds < 60 {
            words = "less than a minute left"
        } else if Int((seconds / 60).rounded()) < 60 {
            let minutes = Int((seconds / 60).rounded())
            words = minutes == 1 ? "about 1 minute left" : "about \(minutes) minutes left"
        } else {
            let hours = Int((seconds / 3600).rounded())
            words = hours == 1 ? "about 1 hour left" : "about \(hours) hours left"
        }
        return words.replacingOccurrences(of: " ", with: "\u{00A0}")
    }

    /// Bytes as whole megabytes with no unit, rounded as `VoiceModelText.size`
    /// rounds, so "312 of 843 MB" never reads as two ways of counting.
    static func megabytes(_ bytes: Int64) -> String {
        Int((Double(max(bytes, 0)) / 1_000_000).rounded()).formatted()
    }

    /// The page's main button.
    enum Main: Equatable {
        case download
        case `continue`

        var title: String {
            switch self {
            case .download: return "Download Voice"
            case .continue: return "Continue"
            }
        }
    }

    /// The quiet button beside it, if any.
    enum Quiet: Equatable {
        case notNow
        case tryAgain
        /// A sentence in the voice (`WelcomeVoiceSample`).
        case hearIt

        var title: String {
            switch self {
            case .notNow: return "Not Now"
            case .tryAgain: return "Try Again"
            case .hearIt: return "Hear It"
            }
        }
    }

    /// The foot: Download Voice and Not Now until it is pressed; Continue
    /// from then on, at once, while it comes down; Try Again beside it when
    /// it stopped. Hear It once the voice that speaks is here
    /// (`supertonicReady`): it comes down first, so it can be heard while
    /// the recogniser still comes down.
    static func buttons(_ phase: VoiceSetupPhase, supertonicReady: Bool) -> (main: Main, quiet: Quiet?) {
        switch phase {
        case .notDownloaded: return (.download, .notNow)
        case .checkingSpace, .downloading, .paused, .ready: return (.continue, supertonicReady ? .hearIt : nil)
        case .failed: return (.continue, .tryAgain)
        }
    }
}
