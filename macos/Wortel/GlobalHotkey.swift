import AppKit
import Carbon.HIToolbox

/// The shortcuts Wortel owns outside its own window: ⌃⌥⌘., and ⇧⌘M
/// (`startMarkUp`).
///
/// Every other key equivalent in this app is a menu item, which means AppKit
/// only ever sees it while Wortel is frontmost — the moment you are in your
/// editor or your browser, none of them exist. A terminal holding the sessions
/// you are waiting on is worth reaching without first having to find it, so this
/// registers ⌃⌥⌘. with the window server and toggles the app on it.
///
/// **Carbon, and not an event monitor.** `NSEvent.addGlobalMonitorForEvents` is
/// the modern-looking way to do this and the wrong one twice over: it requires
/// the Accessibility permission (a prompt, on first launch, for an app that
/// otherwise asks for nothing), and it *observes* rather than claims the chord,
/// so the keystroke still reaches whatever app you were in — ⌃⌥⌘. would summon
/// Wortel and type a period into your editor. `RegisterEventHotKey` needs no
/// permission at all and consumes the event.
///
/// It also consumes it ahead of AppKit's menu scan, which is why the matching
/// item in the App menu is not a second, conflicting binding: while this
/// registration holds, that item's key equivalent is unreachable and purely
/// descriptive. If registration fails — another app got to ⌃⌥⌘. first — the menu
/// item quietly becomes the real binding, working wherever Wortel is frontmost,
/// which is the most that is still available in that case.
@MainActor
final class GlobalHotkey {
    static let shared = GlobalHotkey()

    /// ⌃⌥⌘. — three modifiers because a system-wide chord has to survive being
    /// pressed inside every other app on the machine, and anything shorter is
    /// something a terminal, an editor or a browser already wants.
    ///
    /// Deliberately the same chord cmux uses for its equivalent: theirs ships
    /// off by default, and for anyone running both, one of the two failing to
    /// register is a better outcome than one chord summoning either terminal
    /// depending on launch order.
    private static let keyCode = UInt32(kVK_ANSI_Period)
    private static let modifiers = UInt32(cmdKey | optionKey | controlKey)
    /// "WORT". Scopes the events this handler answers to the hot key we
    /// registered, since the handler is installed on the whole application and
    /// would otherwise see anyone else's.
    private static let signature = OSType(0x574F_5254)
    private static let identifier: UInt32 = 1

    /// ⇧⌘M, mark-up (a prototype): over the preview in front while Wortel
    /// is, over the screen anywhere else (`ScreenMarkup`). Wortel's own
    /// menu item has the same keys, so taking the chord system-wide only
    /// adds the places Wortel was not. It is taken from every other app
    /// too, which is the question this prototype has to answer.
    private static let markUpModifiers = UInt32(cmdKey | shiftKey)
    private static let markUpIdentifier: UInt32 = 2

    private var hotKeys: [UInt32: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    fileprivate var onFire: [UInt32: () -> Void] = [:]
    private var layoutObserver: NSObjectProtocol?

    private init() {}

    /// Claim the chord. Idempotent, and silent on failure by design: the chord
    /// is not a setting, so there is nowhere to report into, and there is
    /// nothing the user could do about a chord another app already owns, so
    /// the fallback (the menu item's own key equivalent) is left to speak for
    /// itself.
    func start(onFire: @escaping () -> Void) {
        register(Self.keyCode, Self.modifiers, id: Self.identifier, onFire: onFire)
    }

    /// Claim ⇧⌘M, the same way and with the same silence: the key that
    /// types an m in the keyboard layout in use, and again when that
    /// changes. A hot key is a place on the keyboard, and the place a US
    /// keyboard has M types "," on a French one, so ⇧⌘M did nothing there
    /// and ⇧⌘, was taken from every app.
    func startMarkUp(onFire: @escaping () -> Void) {
        register(Self.keyCode(typing: "m") ?? UInt32(kVK_ANSI_M), Self.markUpModifiers,
                 id: Self.markUpIdentifier, onFire: onFire)
        guard layoutObserver == nil else { return }
        layoutObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(kTISNotifySelectedKeyboardInputSourceChanged as String),
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                // The action from the table, not captured: this block is
                // Sendable and the action is not.
                guard let self, let fire = self.onFire[Self.markUpIdentifier],
                      let old = self.hotKeys.removeValue(forKey: Self.markUpIdentifier) else { return }
                UnregisterEventHotKey(old)
                self.startMarkUp(onFire: fire)
            }
        }
    }

    /// The key that types `character` with ⌘ held, as a menu's key
    /// equivalent is found, in the layout in use; in the last Latin one
    /// where that has no such letter (Russian, Greek). Nil: none does.
    static func keyCode(typing character: String) -> UInt32? {
        let sources = [TISCopyCurrentKeyboardLayoutInputSource(),
                       TISCopyCurrentASCIICapableKeyboardLayoutInputSource()]
        for source in sources.compactMap({ $0?.takeRetainedValue() }) {
            guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { continue }
            let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
            let found = data.withUnsafeBytes { bytes -> UInt32? in
                guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return nil }
                return (0..<UInt16(128)).first { code in
                    var dead: UInt32 = 0
                    var length = 0
                    var typed = [UniChar](repeating: 0, count: 4)
                    let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDisplay), UInt32(cmdKey >> 8),
                                                UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                                                &dead, typed.count, &length, &typed)
                    return status == noErr && String(utf16CodeUnits: typed, count: length).lowercased() == character
                }.map(UInt32.init)
            }
            if let found { return found }
        }
        return nil
    }

    private func register(_ keyCode: UInt32, _ modifiers: UInt32, id: UInt32, onFire: @escaping () -> Void) {
        guard hotKeys[id] == nil else { return }
        self.onFire[id] = onFire

        if handler == nil {
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                     eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(),
                                globalHotkeyEventHandler,
                                1,
                                &spec,
                                Unmanaged.passUnretained(self).toOpaque(),
                                &handler)
        }

        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode,
                                         modifiers,
                                         EventHotKeyID(signature: Self.signature, id: id),
                                         GetApplicationEventTarget(),
                                         0,
                                         &ref)
        if status == noErr, let ref { hotKeys[id] = ref }
    }

    /// The handler for a hot key of ours, or nil for anyone else's.
    fileprivate func action(for id: EventHotKeyID) -> (() -> Void)? {
        guard id.signature == Self.signature else { return nil }
        return onFire[id.id]
    }
}

/// A file-private free function rather than a static on the class: an
/// `EventHandlerUPP` is a C function pointer, which cannot carry actor
/// isolation. The instance arrives through `userData` instead.
private let globalHotkeyEventHandler: EventHandlerUPP = { _, event, userData in
    guard let event, let userData else { return OSStatus(eventNotHandledErr) }

    var id = EventHotKeyID()
    let status = GetEventParameter(event,
                                   EventParamName(kEventParamDirectObject),
                                   EventParamType(typeEventHotKeyID),
                                   nil,
                                   MemoryLayout<EventHotKeyID>.size,
                                   nil,
                                   &id)
    guard status == noErr else { return OSStatus(eventNotHandledErr) }

    let hotkey = Unmanaged<GlobalHotkey>.fromOpaque(userData).takeUnretainedValue()
    // Carbon already delivers this on the main thread; the hop is what gives the
    // compiler the main-actor isolation it needs from a C callback, and it costs
    // one runloop turn on a keystroke that is about to raise a window anyway.
    DispatchQueue.main.async {
        hotkey.action(for: id)?()
    }
    return OSStatus(noErr)
}
