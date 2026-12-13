import AppKit

/// Wortel in the menu bar: always there, as the mark, from any app.
///
/// **The mark, in one colour.** The app icon's w and cursor without the tile,
/// as a template image that macOS tints for a light or dark menu bar
/// (`Resources/MenuBarIcon.svg`, exported from `AppIcon.icon` by
/// `scripts/export-menu-bar-icon.py`, never drawn by hand: `docs/brand.md`).
///
/// **What it says beside the mark.** The sessions waiting on you: a dot in
/// the loudest kind's colour and how many, the same dot the sidebar shows.
/// The Dock badge says how many only while the Dock is showing; this is for
/// the rest of the day: Wortel behind a full-screen browser, the Dock
/// hidden, a second display. In a Debug build, a voice call's dot too, as
/// the titlebar's call button has it: green in a call or ringing, orange
/// asleep, red for a missed call.
///
/// **Its menu**, built as it opens so it's never stale: the waiting
/// sessions, each opening its session; the voice call (Debug builds, macOS
/// 26), started with any session from here, shown, put to sleep or ended;
/// and Show Wortel.
///
/// Until 2026-12-11 the item was there only while something waited, and
/// gone the rest of the time. The owner wanted Wortel reachable from the
/// menu bar always: to call a session and to bring the call or the app up
/// from anywhere (`docs/decisions.md`).
@MainActor
final class MenuBarItem: NSObject, NSMenuDelegate {
    struct Actions {
        /// A waiting session picked: that session, with Wortel in front.
        let open: (Session.ID) -> Void
        let showApp: () -> Void
        #if DEBUG
        /// A call with this session, from wherever you are.
        let startCall: (Session) -> Void
        /// The call's session in front, and its card.
        let showCall: () -> Void
        /// The missed call's session called back.
        let callBack: () -> Void
        #endif
    }

    private let manager: SessionManager
    private let actions: Actions
    private let item: NSStatusItem
    private var observer: NSObjectProtocol?

    init(manager: SessionManager, actions: Actions) {
        self.manager = manager
        self.actions = actions
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()
        item.autosaveName = "Wortel"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        item.button?.image = Self.mark
        item.button?.setAccessibilityLabel(AppName.shown)
        #if DEBUG
        observer = NotificationCenter.default.addObserver(
            forName: VoiceCallNotice.changed, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        #endif
        refresh()
    }

    /// Waiting sessions, loudest first, then in sidebar order.
    private var waiting: [Session] {
        manager.sessionsInSidebarOrder.enumerated()
            .filter { $0.element.attention != nil }
            .sorted { a, b in
                let pa = a.element.attention?.priority ?? 0, pb = b.element.attention?.priority ?? 0
                return pa != pb ? pa > pb : a.offset < b.offset
            }
            .map(\.element)
    }

    /// The dots and the count beside the mark, and its tooltip.
    func refresh() {
        guard let button = item.button else { return }
        let waiting = waiting
        let title = NSMutableAttributedString()
        var tips: [String] = []
        if let (color, tip) = Self.callDot() {
            title.append(Self.dotText(color))
            tips.append(tip)
        }
        if let loudest = waiting.first?.attention {
            if title.length > 0 { title.append(NSAttributedString(string: "  ")) }
            title.append(Self.dotText(SessionStatusIndicator.attentionColor(loudest)))
            title.append(NSAttributedString(string: " \(waiting.count)", attributes: [.font: Self.font]))
            tips.append(waiting.count == 1
                ? "\u{201c}\(waiting[0].leafName)\u{201d} is waiting"
                : "\(waiting.count) sessions are waiting")
        }
        if title.length > 0 {
            title.insert(NSAttributedString(string: " "), at: 0)
            button.attributedTitle = title
            button.imagePosition = .imageLeading
        } else if Self.mark == nil {
            button.title = AppName.shown
        } else {
            button.attributedTitle = NSAttributedString()
            button.imagePosition = .imageOnly
        }
        button.toolTip = tips.isEmpty ? AppName.shown : tips.joined(separator: ". ")
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let now = Date()
        for session in waiting {
            guard let kind = session.attention else { continue }
            var parts = [session.leafName]
            if let folder = session.folderPath { parts.append(folder) }
            if let since = manager.attentionNote(for: session).since {
                parts.append(Self.age(now.timeIntervalSince(since)))
            }
            let entry = ClosureMenuItem(title: parts.joined(separator: " \u{00b7} ")) { [weak self] in
                self?.actions.open(session.id)
            }
            entry.image = Self.dot(SessionStatusIndicator.attentionColor(kind))
            if let message = manager.attentionNote(for: session).message { entry.toolTip = message }
            menu.addItem(entry)
        }
        if menu.numberOfItems > 0 { menu.addItem(.separator()) }
        #if DEBUG
        if #available(macOS 26.0, *) {
            addCallItems(to: menu)
            menu.addItem(.separator())
        }
        #endif
        menu.addItem(ClosureMenuItem(title: "Show \(AppName.shown)") { [weak self] in self?.actions.showApp() })
    }

    #if DEBUG
    /// What the call is doing, and what can be done with it from here. The
    /// titles are the Session menu's (Start Voice Call, End Voice Call).
    ///
    /// Every item holds the call weakly. The menu is built when it opens
    /// and kept until it opens again, and until 2026-12-13 its items held
    /// the call: a call the owner had opened this menu in (to record it)
    /// lived on after it ended, with its microphone's voice processing,
    /// until the menu was next opened, in the next call. Letting it go
    /// then stopped that call's engine and cost it two seconds of hearing,
    /// and while it lived, new calls' engines stopped at each start until
    /// the call ended (`docs/voice-call.md`, "A finished call's microphone").
    @available(macOS 26.0, *)
    private func addCallItems(to menu: NSMenu) {
        if let call = VoiceCall.current, call.state != .ended {
            if call.state == .ringing {
                let name = call.incoming?.sessionName ?? "a session"
                menu.addItem(Self.header("Incoming call about \u{201c}\(name)\u{201d}"))
                menu.addItem(ClosureMenuItem(title: "Answer Voice Call") { [weak call] in call?.answer() })
                menu.addItem(ClosureMenuItem(title: "Decline Voice Call") { [weak call] in call?.end(by: "the menu bar") })
                return
            }
            let name = call.session?.leafName ?? "a session"
            // "Muted" for a mute, "Sleeping" for a sleep (`VoiceText.Quiet`).
            menu.addItem(Self.header("\(call.stateWord) \u{00b7} \(name)"))
            menu.addItem(ClosureMenuItem(title: "Show Voice Call") { [weak self] in self?.actions.showCall() })
            let sleepTitle = switch VoiceText.toggleStep(quiet: call.quiet) {
            case .unmute: "Unmute Voice Call"
            case .wake: "Wake Voice Call"
            case .mute, .sleep: "Put Voice Call to Sleep"
            }
            // Starting, an item with no action, which the menu greys: it
            // enables items itself, so `isEnabled` was set back and the item
            // could be clicked to no effect (2026-12-12 review).
            let sleep = call.state != .starting
                ? ClosureMenuItem(title: sleepTitle) { [weak call] in call?.toggleSleep() }
                : NSMenuItem(title: sleepTitle, action: nil, keyEquivalent: "")
            menu.addItem(sleep)
            // Debug's recording of this call, for replaying its turns
            // (`VoiceRecorder`): off at every call's start, never stored.
            // Starting or asleep it can't start: an item with no action,
            // which the menu greys (it enables items itself, so `isEnabled`
            // alone would be set back).
            let record = call.isRecording || call.mayRecord
                ? ClosureMenuItem(title: "Record This Call") { [weak call] in
                    guard let call else { return }
                    call.setRecording(!call.isRecording)
                }
                : NSMenuItem(title: "Record This Call", action: nil, keyEquivalent: "")
            record.state = call.isRecording ? .on : .off
            menu.addItem(record)
            menu.addItem(ClosureMenuItem(title: "End Voice Call") { [weak call] in call?.end(by: "the menu bar") })
            return
        }
        if let missed = VoiceCallback.shared.missedCall {
            menu.addItem(ClosureMenuItem(title: "Call Back About \u{201c}\(missed.sessionName)\u{201d}") { [weak self] in
                self?.actions.callBack()
            })
        }
        let start = NSMenuItem(title: "Start Voice Call", action: nil, keyEquivalent: "")
        let sessions = NSMenu()
        for session in manager.sessionsInSidebarOrder {
            let entry = ClosureMenuItem(title: session.leafName) { [weak self] in self?.actions.startCall(session) }
            entry.toolTip = session.folderPath
            sessions.addItem(entry)
        }
        start.submenu = sessions
        start.isEnabled = sessions.numberOfItems > 0
        menu.addItem(start)
    }

    /// The call's dot beside the mark: the titlebar call button's.
    private static func callDot() -> (NSColor, String)? {
        guard #available(macOS 26.0, *) else { return nil }
        if let call = VoiceCall.current, call.state != .ended {
            return switch call.state {
            case .sleeping: (.systemOrange, call.quiet == .muted ? "A voice call is muted" : "A voice call is asleep")
            case .ringing: (.systemGreen, "Incoming voice call")
            default: (.systemGreen, "In a voice call")
            }
        }
        if let missed = VoiceCallback.shared.missedCall {
            return (.systemRed, "Missed call about \u{201c}\(missed.sessionName)\u{201d}")
        }
        return nil
    }
    #else
    private static func callDot() -> (NSColor, String)? { nil }
    #endif

    /// "now", "4m", "2h", "3d".
    static func age(_ seconds: TimeInterval) -> String {
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(Int(seconds / 60))m"
        case ..<86_400: return "\(Int(seconds / 3600))h"
        default: return "\(Int(seconds / 86_400))d"
        }
    }

    private static func header(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private static let font = NSFont.menuBarFont(ofSize: 0)

    /// The mark, 15pt high, in the menu bar's own colour. Nil only if the
    /// bundle lost the file, and then the item shows Wortel's name.
    private static let mark: NSImage? = {
        guard let url = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "svg"),
              let image = NSImage(contentsOf: url), image.size.height > 0
        else { return nil }
        let height: CGFloat = 15
        image.size = NSSize(width: (image.size.width / image.size.height * height).rounded(), height: height)
        image.isTemplate = true
        image.accessibilityDescription = AppName.shown
        return image
    }()

    private static func dot(_ color: NSColor) -> NSImage? {
        let configuration = NSImage.SymbolConfiguration(pointSize: 8, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        return NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
    }

    /// A dot in the title, centred on its text.
    private static func dotText(_ color: NSColor) -> NSAttributedString {
        guard let image = dot(color) else { return NSAttributedString() }
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = NSRect(x: 0, y: (font.capHeight - image.size.height) / 2,
                                   width: image.size.width, height: image.size.height)
        return NSAttributedString(attachment: attachment)
    }
}
