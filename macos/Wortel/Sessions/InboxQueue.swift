import Foundation

/// The inbox's rules, as a value: what is listed, in which order, what the
/// count counts, how the rows hold still under the pointer, and which row
/// comes next when one leaves. `InboxModel` feeds it from the sessions;
/// `InboxQueueTests` holds it to these rules.
///
/// The inbox is a window's sessions that want you, in one list above the
/// terminal area (`docs/decisions.md`, 2026-12-06). Picking a row is picking
/// the session; what it wants is answered in its own terminal.
enum InboxQueue {
    /// One row: a session, what it wants, what it said and since when.
    struct Entry: Equatable {
        let id: UUID
        let kind: AttentionKind
        let message: String?
        let since: Date
    }

    /// A session as the inbox reads it, in sidebar order.
    struct Candidate: Equatable {
        let id: UUID
        let kind: AttentionKind?
        let message: String?
        let since: Date?
    }

    /// What is listed: everything that wants you, but a plain command that
    /// finished, which is news and not a request (the blue dot never pulses
    /// either, `AttentionKind.pulses`).
    static func lists(_ kind: AttentionKind) -> Bool {
        kind != .finished
    }

    /// The rows, loudest first, then the one waiting longest, then the
    /// sidebar's order: as Sort Unread First ranks a live dot
    /// (`SessionManager.sidebarSortKey`).
    ///
    /// `held` is the session you went to from the list. Going to it cleared
    /// its dot (`SessionManager.arrive`), so the list keeps the row it had
    /// until the session gets to work again or you move on (`InboxModel`).
    /// A session that wants you again is listed as it is now, not as held.
    static func entries(from candidates: [Candidate], held: Entry?, now: Date) -> [Entry] {
        var listed: [(entry: Entry, position: Int)] = []
        for (position, candidate) in candidates.enumerated() {
            if let kind = candidate.kind, lists(kind) {
                listed.append((Entry(id: candidate.id, kind: kind, message: candidate.message,
                                     since: candidate.since ?? now), position))
            } else if let held, held.id == candidate.id {
                listed.append((held, position))
            }
        }
        return listed.sorted { a, b in
            if a.entry.kind.priority != b.entry.kind.priority {
                return a.entry.kind.priority > b.entry.kind.priority
            }
            if a.entry.since != b.entry.since { return a.entry.since < b.entry.since }
            return a.position < b.position
        }.map(\.entry)
    }

    /// The number on the Inbox row and in the list's header: agents blocked
    /// on you. A finished turn or a failure is in the list, quieter, and not
    /// counted: nothing is stopped until you look at it.
    static func waitingCount(_ entries: [Entry]) -> Int {
        entries.filter { $0.kind == .needsInput }.count
    }

    /// The rows as shown, given the order shown before. While the pointer is
    /// in the list nothing moves under it (`docs/decisions.md`, 2026-09-29,
    /// why "Needs You" was taken out): a row that is still there keeps its
    /// place and its words stay current, one that left is gone, and a new
    /// one waits until the pointer leaves. Otherwise it is `fresh` as it is.
    static func shown(previous: [UUID], fresh: [Entry], frozen: Bool) -> [Entry] {
        guard frozen else { return fresh }
        let byID = Dictionary(fresh.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return previous.compactMap { byID[$0] }
    }

    /// Where to go when `leaving` leaves the list: the row that was under it,
    /// else the first one left, else nowhere. `shown` is the order as it was
    /// on screen with `leaving` still in it.
    static func next(after leaving: UUID, shown: [UUID], remaining: [Entry]) -> UUID? {
        let left = Set(remaining.map(\.id)).subtracting([leaving])
        if let index = shown.firstIndex(of: leaving),
           let below = shown[(index + 1)...].first(where: left.contains) {
            return below
        }
        return remaining.first { $0.id != leaving }?.id
    }

    /// The row `step` rows away from `current` (⌘↓ is 1, ⌘↑ is -1), held at
    /// the ends. From no row on the list, ⌘↓ goes to the first and ⌘↑ to the
    /// last.
    static func step(_ step: Int, from current: UUID?, in shown: [UUID]) -> UUID? {
        guard !shown.isEmpty else { return nil }
        guard let current, let index = shown.firstIndex(of: current) else {
            return step >= 0 ? shown.first : shown.last
        }
        return shown[max(0, min(shown.count - 1, index + step))]
    }
}
