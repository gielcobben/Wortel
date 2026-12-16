import Foundation

/// The voice's download (`VoiceSetup`) as it is told outside Settings: in
/// words for the titlebar's phone (`VoiceCallBackLook.downloadTip`), the
/// call card's one quiet line and its one-time offer, and the Setup
/// popover's Voice row. Foundation only, so every line and rule is tested
/// (`VoiceSetupLookTests`); the views that draw them are `VoiceCallButton`,
/// `VoiceCallCardView` and `PermissionsView`.
enum VoiceSetupLook {
    // MARK: Numbers

    /// Whole megabytes, as Finder counts and as `VoiceModelText.size`
    /// rounds, so "312 of 843 MB" here and "843 MB" in Settings are one
    /// number read the same way.
    static func megabytes(_ bytes: Int64) -> Int {
        Int((Double(max(bytes, 0)) / 1_000_000).rounded())
    }

    /// "312 of 843 MB".
    static func amount(_ progress: VoiceSetupProgress) -> String {
        "\(megabytes(progress.bytesDone).formatted()) of \(megabytes(progress.bytesTotal).formatted()) MB"
    }

    /// How far, in whole percent, rounded down: never 100 before it is.
    static func percent(_ fraction: Double) -> Int {
        Int((min(max(fraction, 0), 1) * 100).rounded(.down))
    }

    /// About how long is left, in a few words, or nil without a rate.
    /// Rounded as a person would say it, never to the second: the count
    /// is the rate over the last 8 s (`VoiceSetupRules.Rate`).
    static func timeLeft(_ seconds: Double?) -> String? {
        guard let seconds, seconds.isFinite, seconds >= 0 else { return nil }
        if seconds < 60 { return "less than a minute left" }
        if seconds < 90 { return "about a minute left" }
        let minutes = Int((seconds / 60).rounded())
        if minutes < 60 { return "about \(minutes) minutes left" }
        if seconds < 5400 { return "about an hour left" }
        return "about \(Int((seconds / 3600).rounded())) hours left"
    }

    /// Down, and the last of it being set up for this Mac: no bytes move,
    /// so a count would sit at its end.
    static func settingUpLast(_ progress: VoiceSetupProgress) -> Bool {
        progress.settingUp && progress.bytesDone >= progress.bytesTotal
    }

    /// What is still to come down: the models not ready yet. "843 MB" for
    /// both, less once one of them is here (a Download in Settings).
    static func bytesToGet(_ models: [(ready: Bool, bytes: Int64)]) -> Int64 {
        models.filter { !$0.ready }.reduce(0) { $0 + max($1.bytes, 0) }
    }

    // MARK: The call card's offer

    /// The UserDefaults key that says the voice's download has been
    /// offered: set when the call card has shown its offer once, or by the
    /// welcome's Voice page once it is answered (Download Voice or Not
    /// Now). With it set, no call card offers it again. A Bool; absent is
    /// false.
    static let offeredKey = "voice.downloadOffered"

    /// Whether a call starting now offers the voice: on a Mac that can
    /// have it, not offered before (the welcome's page, or an earlier
    /// call's card), and nothing of it under way, failed or here. One of
    /// the two models here and the other not is still not downloaded, and
    /// is offered for what is left.
    static func offersDownload(offered: Bool, alreadyOffered: Bool, phase: VoiceSetupPhase) -> Bool {
        offered && !alreadyOffered && phase == .notDownloaded
    }

    /// What the call card says about the voice where the words go, while
    /// no turn is shown.
    enum CardLine: Equatable {
        /// "Get the better voice (843 MB)", with Download and Not Now.
        case offer(bytes: Int64)
        /// One quiet line.
        case text(String)
    }

    /// The offer while it is open (this call's, not answered) and nothing
    /// is under way; a line while the voice comes down or waits for the
    /// network; why it stopped only when Download was pressed on this
    /// card, as that person is waiting for it; otherwise nothing. The call
    /// runs on Apple's meanwhile and takes the voice between turns once it
    /// is here (`VoiceCall.watchVoiceSetup`).
    static func cardLine(_ phase: VoiceSetupPhase, offered: Bool, offerOpen: Bool, pressedHere: Bool,
                         bytesToGet: Int64) -> CardLine? {
        guard offered else { return nil }
        switch phase {
        case .notDownloaded:
            return offerOpen ? .offer(bytes: bytesToGet) : nil
        case .checkingSpace:
            return .text("Better voice downloading")
        case .downloading(let progress):
            if settingUpLast(progress) { return .text("Better voice setting up") }
            return .text("Better voice downloading, \(percent(progress.fraction))%")
        case .paused(let progress):
            return .text("Better voice paused at \(percent(progress.fraction))%")
        case .failed(let why):
            guard pressedHere, why != .trashRefused else { return nil }
            return .text("Better voice not ready. \(why.message)")
        case .ready:
            return nil
        }
    }

    /// The offer's heading.
    static func offerTitle(bytes: Int64) -> String {
        "Get the better voice (\(megabytes(bytes).formatted()) MB)"
    }

    /// Under it: where it comes from and Supertonic's licence, which is
    /// shown before Supertonic is downloaded (the privacy page). Markdown:
    /// the licence's link.
    static func offerNote(licenceLink: String) -> String {
        "Hears and speaks on this Mac. Supertonic\u{2019}s [licence](\(licenceLink)) rules out some uses."
    }

    // MARK: The Setup popover's Voice row

    /// The Voice row's control, at its trailing end.
    enum SetupControl: Equatable {
        case download
        case tryAgain
        /// The system's small ring, at how far; dimmed while paused.
        case progress(Double, paused: Bool)
        /// The system's small spinner: a step with no count.
        case spinner
        /// Here: the row's checkmark.
        case done
    }

    struct SetupRow: Equatable {
        /// Markdown: the licence's link before the download.
        let detail: String
        let control: SetupControl
    }

    /// The Voice row in every phase: what it costs and its licence (the
    /// voice's, Supertonic's being the one that rules uses out), then how
    /// far, then setting it up, or why it stopped, or that it is here.
    /// Written to fit two lines at the popover's width (measured: the
    /// row's 212pt at 11pt).
    static func setupRow(_ phase: VoiceSetupPhase, bytesToGet: Int64, licenceLink: String) -> SetupRow {
        switch phase {
        case .notDownloaded:
            return SetupRow(detail: "Hears and speaks in calls: \(megabytes(bytesToGet).formatted()) MB. Its [licence](\(licenceLink)) rules out some uses.",
                            control: .download)
        case .checkingSpace:
            return SetupRow(detail: "Checking the free space.", control: .spinner)
        case .downloading(let progress):
            if settingUpLast(progress) { return SetupRow(detail: "Setting it up for this Mac.", control: .spinner) }
            let left = timeLeft(progress.secondsLeft).map { ", \($0)" } ?? ""
            return SetupRow(detail: "\(amount(progress))\(left).", control: .progress(progress.fraction, paused: false))
        case .paused(let progress):
            return SetupRow(detail: VoiceModelText.waiting, control: .progress(progress.fraction, paused: true))
        case .failed(.trashRefused):
            return SetupRow(detail: VoiceModelFailure.trashRefused.message, control: .download)
        case .failed(let why):
            return SetupRow(detail: why.message, control: .tryAgain)
        case .ready:
            return SetupRow(detail: "On this Mac. Calls hear and speak with it.", control: .done)
        }
    }
}
