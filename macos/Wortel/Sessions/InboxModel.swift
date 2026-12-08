import AppKit
import Observation

/// One window's inbox: whether it is open, its rows, and the session you went
/// to from it (`docs/decisions.md`, 2026-12-06).
///
/// The rules are `InboxQueue`'s. What lives here is the part that has to
/// watch the sessions:
///
/// - **The held row.** Going to a session clears its dot at once
///   (`SessionManager.arrive`), and the row would leave with it the moment it
///   was picked. So the row of the session you go to while the list is open
///   is kept, as it read before the dot cleared, until the session gets to
///   work again or you move on.
/// - **Moving on by itself.** When the held session gets to work (you
///   answered it, sent it something, ran a command), its row leaves and the
///   next one is selected, a beat later so you see it start. Keys are held
///   for a moment after that move (`InboxKeyHold`): a key meant for the
///   session you answered must not land on the next one's question.
///
/// Watched whether the list is open or not: the Inbox row shows its count
/// either way.
@Observable
@MainActor
final class InboxModel {
    /// The list is on screen in this window.
    private(set) var isOpen = false
    /// The rows as shown.
    private(set) var rows: [InboxQueue.Entry] = []
    /// Agents blocked on you, in this window: the Inbox row's number.
    private(set) var waiting = 0
    /// The session in front is one on the list, so its terminal is shown
    /// under it. Not otherwise: the terminal under the list is a window into
    /// the session that needs you, and with none picked (inbox zero, or
    /// rows come in with none picked yet) there is nothing under the list.
    private(set) var showsSession = false
    /// The pointer is over the list: its rows hold still (`InboxQueue.shown`).
    var pointerInside = false {
        didSet { if pointerInside != oldValue, !pointerInside { refresh() } }
    }

    @ObservationIgnored private weak var window: SessionWindow?
    /// The session you went to from the list, its row as it was, and whether
    /// it has been seen at rest since: one that was still working when you
    /// went to it has to stop and start again before that counts as going
    /// back to work.
    @ObservationIgnored private var held: (entry: InboxQueue.Entry, sawRest: Bool)?
    @ObservationIgnored private var lastSelected: Session.ID?
    @ObservationIgnored private var advance: DispatchWorkItem?
    @ObservationIgnored private var watching = false

    /// How long the session you answered is left on screen working before
    /// the next one comes: long enough to see that it took the answer.
    static let advanceBeat: TimeInterval = 0.6

    init(window: SessionWindow) {
        self.window = window
    }

    /// Start watching, once the window has its manager.
    func start() {
        guard !watching else { return }
        watching = true
        watch()
    }

    // MARK: Opening and moving

    func toggle() {
        isOpen ? close() : open()
    }

    func open() {
        guard !isOpen else { return }
        isOpen = true
        lastSelected = window?.selectedID
        // Open on the session in front if it is in the list, as if you had
        // come to it from there; otherwise on the first.
        if let selected = lastSelected, let row = rows.first(where: { $0.id == selected }) {
            hold(row)
        } else if let first = rows.first, let window, let manager = window.manager {
            go(to: first.id, manager: manager, window: window)
        }
        refresh()
        syncShortcuts()
    }

    func close() {
        guard isOpen else { return }
        isOpen = false
        held = nil
        advance?.cancel()
        advance = nil
        refresh()
        syncShortcuts()
    }

    /// ⌘↑ / ⌘↓ are the list's while the active window's is open.
    func syncShortcuts() {
        guard let window, window.manager?.activeWindow === window else { return }
        MainMenu.syncInboxShortcuts(open: isOpen)
    }

    /// A row was clicked.
    func pick(_ id: UUID) {
        guard let window, let manager = window.manager else { return }
        if window.selectedID == id {
            manager.returnKeyboardToSession()
            return
        }
        go(to: id, manager: manager, window: window)
    }

    /// ⌘↓ is 1, ⌘↑ is -1.
    func step(_ step: Int) {
        guard isOpen, let window, let manager = window.manager,
              let target = InboxQueue.step(step, from: window.selectedID, in: rows.map(\.id)),
              target != window.selectedID
        else { return }
        go(to: target, manager: manager, window: window)
    }

    private func go(to id: UUID, manager: SessionManager, window: SessionWindow) {
        advance?.cancel()
        advance = nil
        if let row = rows.first(where: { $0.id == id }) { hold(row) }
        lastSelected = id
        manager.activate(window)
        manager.select(id, in: window)
        manager.returnKeyboardToSession()
        refresh()
    }

    private func hold(_ entry: InboxQueue.Entry) {
        let busy = window?.manager?.sessions.first { $0.id == entry.id }?.isBusy ?? false
        held = (entry, sawRest: !busy)
    }

    // MARK: Watching

    private func watch() {
        withObservationTracking {
            refresh()
        } onChange: { [weak self] in
            Task { @MainActor in self?.watch() }
        }
    }

    /// Read what the rows depend on, and set them. Inside the observation:
    /// a dot, a session busy or not, the selection, the sessions themselves.
    private func refresh() {
        guard let window, let manager = window.manager else { return }
        let sessions = manager.sessionsInSidebarOrder(in: window)
        let selected = window.selectedID

        if isOpen, selected != lastSelected {
            // You went somewhere else: a row you came to from somewhere other
            // than the list is held too, if it was on it. A session that
            // isn't on it is leaving the inbox, by the sidebar or ⌘1: it
            // closes, so the session you went to is there whole.
            held = nil
            lastSelected = selected
            if let selected, let row = rows.first(where: { $0.id == selected }) {
                hold(row)
            } else if selected != nil {
                close()
                return
            }
        }

        // The held session got to work again: its row is done.
        if let current = held, let session = sessions.first(where: { $0.id == current.entry.id }) {
            if !session.isBusy {
                if !current.sawRest { held?.sawRest = true }
            } else if current.sawRest, current.entry.id == selected {
                scheduleAdvance(from: current.entry.id)
            }
        } else if held != nil {
            held = nil
        }

        let candidates = sessions.map { session -> InboxQueue.Candidate in
            let note = session.attention == nil ? (message: nil, since: nil) : manager.attentionNote(for: session)
            return .init(id: session.id, kind: session.attention, message: note.message, since: note.since)
        }
        // A held row whose session is working is on its way out: kept for the
        // beat, so the list and the terminal change together.
        let fresh = InboxQueue.entries(from: candidates, held: isOpen ? held?.entry : nil, now: Date())
        let shown = InboxQueue.shown(previous: rows.map(\.id), fresh: fresh, frozen: isOpen && pointerInside)
        if shown != rows { rows = shown }
        let picked = isOpen && selected.map { id in shown.contains { $0.id == id } } == true
        if picked != showsSession { showsSession = picked }
        let count = InboxQueue.waitingCount(fresh)
        if count != waiting { waiting = count }
    }

    private func scheduleAdvance(from id: UUID) {
        guard advance == nil else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.advance = nil
            self.moveOn(from: id)
        }
        advance = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.advanceBeat, execute: work)
    }

    /// The held session is at work: let its row go and go to the next.
    private func moveOn(from id: UUID) {
        guard isOpen, let window, let manager = window.manager, held?.entry.id == id,
              window.selectedID == id,
              manager.sessions.first(where: { $0.id == id })?.isBusy == true
        else { return }
        let before = rows.map(\.id)
        held = nil
        // The rows without it, as they are now.
        refresh()
        guard let next = InboxQueue.next(after: id, shown: before, remaining: rows) else { return }
        InboxKeyHold.start()
        go(to: next, manager: manager, window: window)
    }
}

/// Keys held back from the terminals for a moment after the inbox moved you
/// to the next session by itself: a key meant for the one you just answered
/// must not answer the next one's question. Read by `SurfaceView.keyDown`.
@MainActor
enum InboxKeyHold {
    static let duration: TimeInterval = 0.4
    private static var until: Date?

    static func start() {
        until = Date().addingTimeInterval(duration)
    }

    static var isHolding: Bool {
        guard let until else { return false }
        if Date() < until { return true }
        self.until = nil
        return false
    }
}
