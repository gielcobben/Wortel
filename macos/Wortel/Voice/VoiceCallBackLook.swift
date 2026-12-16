import Foundation

/// The titlebar's phone while a call-back waits (`VoiceCallButton`, the
/// owner, 2026-12-13): no call on, and a session has been asked to call
/// back when it is done (`VoiceCallback`). A steady blue dot on the plain
/// phone, the owner's colour for it, and a click calls the latest of them
/// now. Foundation only, and tested (`VoiceCallBackLookTests`).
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
}
