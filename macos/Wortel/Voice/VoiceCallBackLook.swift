import Foundation

/// The titlebar's phone while a call-back waits (`VoiceCallButton`, the
/// owner, 2026-12-13): no call on, and a session has been asked to call
/// back when it is done (`VoiceCallback`). A steady blue dot on the plain
/// phone, the owner's colour for it, and a click calls the latest of them
/// now. Since 2026-12-16 it also wears the voice's download (`Download`,
/// below). Foundation only, and tested (`VoiceCallBackLookTests`).
enum VoiceCallBackLook {
    /// What the phone shows with no call on, loudest first: a missed call
    /// (red), then a call-back waiting (blue), then nothing. A call going
    /// on or ringing wins over both, and is the button's own.
    enum Idle: Equatable { case missed, callBack, plain }

    static func idle(missed: Bool, callBacks: Int) -> Idle {
        missed ? .missed : callBacks > 0 ? .callBack : .plain
    }

    /// The tooltip, latest armed first in `sessions`: that one named, and
    /// how many more wait. A click calls the session in front, whichever
    /// is waiting (2026-12-16).
    static func tooltip(sessions: [String]) -> String {
        guard let latest = sessions.first else { return "" }
        let others = sessions.count - 1
        if others == 0 {
            return "Calls you back about \u{201C}\(latest)\u{201D} when it's done. \(click)"
        }
        let more = others == 1 ? "1 more session" : "\(others) more sessions"
        return "Calls you back about \u{201C}\(latest)\u{201D} and \(more) when they're done. \(click)"
    }

    private static let click = "Click to call the session you're in"

    /// When the next call-back waiting runs out (`lasts` after it was
    /// armed), for the phone to lose its dot then: the first end still to
    /// come, or nil with none.
    static func nextRunOut(armedSince: [Date], lasts: TimeInterval, now: Date) -> Date? {
        armedSince.map { $0.addingTimeInterval(lasts) }.filter { $0 > now }.min()
    }

    /// What closing or archiving a session leaves (`VoiceCallback.forget`):
    /// the other sessions' call-backs, and the missed call if it is
    /// another's. Its own dot went with it, not with the next look.
    static func afterClosing<ID: Hashable>(_ closed: ID, armed: Set<ID>, missed: ID?) -> (armed: Set<ID>, missed: ID?) {
        (armed.subtracting([closed]), missed == closed ? nil : missed)
    }

    /// Session ▸ Cancel Call-Back: the session in front if it has one
    /// waiting, otherwise the latest armed. Nil, greyed, with none.
    static func cancelTarget<ID: Equatable>(front: ID?, waiting: [ID]) -> ID? {
        if let front, waiting.contains(front) { return front }
        return waiting.first
    }

    /// The item's title: whose call-back it cancels, once there is one.
    static func cancelTitle(_ session: String?) -> String {
        session.map { "Cancel Call-Back About \u{201C}\($0)\u{201D}" } ?? "Cancel Call-Back"
    }

    // MARK: The voice's download (2026-12-16)

    /// What the phone wears for the voice's download (`VoiceSetup`): a
    /// thin ring around it while the voice comes down, and a small "!" on
    /// its corner when the download stopped. A shape, never another dot:
    /// red is a missed call, blue a call-back waiting, green and orange a
    /// call on. The click is the phone's as ever (`VoiceCallButton`).
    enum Download: Equatable {
        case none
        /// Under way: how far, 0 to 1, or nil while it has no count yet
        /// (the free space being read): the ring turns.
        case ring(Double?)
        /// Waiting for the network at how far: the ring stays, fainter.
        case paused(Double)
        /// Stopped, and Settings ▸ Speech Models has Try Again: the "!".
        case failed
    }

    /// The download's look for `phase`, on a Mac the voice is offered on
    /// (`VoiceSetupRules.isOffered`), none elsewhere. A Trash that was
    /// refused is not the download's failure and has no Try Again: no "!".
    static func download(_ phase: VoiceSetupPhase, offered: Bool) -> Download {
        guard offered else { return .none }
        switch phase {
        case .notDownloaded, .ready, .failed(.trashRefused): return .none
        case .checkingSpace: return .ring(nil)
        case .downloading(let progress): return .ring(progress.fraction)
        case .paused(let progress): return .paused(progress.fraction)
        case .failed: return .failed
        }
    }

    /// Whether the phone shows the download at all: only with no call on
    /// and no missed call, so beside the plain phone and a call-back's blue
    /// dot. A call on and ringing keep their looks (the card says how the
    /// download is going), and so does a missed call, which is louder news
    /// than a download, until it is called back or let go.
    static func wearsDownload(callOn: Bool, idle: Idle) -> Bool {
        !callOn && idle != .missed
    }

    /// The download's line in the phone's tooltip: what is coming down and
    /// how far, that it paused and goes on by itself, or why it stopped and
    /// where Try Again is. Nil when there is nothing to say.
    static func downloadTip(_ phase: VoiceSetupPhase, offered: Bool) -> String? {
        guard offered else { return nil }
        switch phase {
        case .notDownloaded, .ready, .failed(.trashRefused): return nil
        case .checkingSpace: return "Downloading the voice: checking the free space"
        case .downloading(let progress):
            if VoiceSetupLook.settingUpLast(progress) { return "Setting up the voice for this Mac" }
            let left = VoiceSetupLook.timeLeft(progress.secondsLeft).map { ", \($0)" } ?? ""
            return "Downloading the voice: \(VoiceSetupLook.amount(progress))\(left)"
        case .paused(let progress):
            return "The voice\u{2019}s download paused at \(VoiceSetupLook.amount(progress)). It goes on by itself once it can connect"
        case .failed(let why):
            return "The voice isn\u{2019}t ready. \(why.message) Settings \u{25B8} Speech Models has Try Again"
        }
    }

    /// The phone's tooltip and its VoiceOver label with the download's line
    /// first, as the ring or the "!" is what a person won't know, then what
    /// a click does: two lines on hover, one sentence after another read.
    static func withDownload(_ download: String?, look: String) -> (tooltip: String, spoken: String) {
        guard let download else { return (look, look) }
        return ("\(download)\n\(look)", "\(download). \(look)")
    }
}
