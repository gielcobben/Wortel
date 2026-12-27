import AppKit
import Observation
import SwiftUI

/// What a voice call shows (`VoiceCall`): a card in a small window of its
/// own that floats above every app, on every Space and over full-screen
/// apps, so the call stays in view whatever is in front. Words first, as
/// Live Voicemail shows a message being left: the turn being spoken, large,
/// its words fading in as they are heard (Claude's as the voice reaches
/// them, `VoiceSpeaker.spokenSoFar`; the user's as speech recognition hears
/// them). Under them one row: what the call is doing, in one label, and the
/// buttons (`VoiceCallCardView`).
///
/// It used to be a view in the session's window, hanging from its tab row,
/// so it hid and moved with that window. Asked for 2026-12-11: above all
/// windows, whichever session or app is in front. The panel never becomes
/// key and doesn't activate Wortel, so typing stays where it was; the card
/// says which session the call is with.
@available(macOS 26.0, *)
@MainActor
final class VoiceCallCard {
    var onClose: (() -> Void)?
    /// Pause or play: paused, or resumed (`VoiceCall.press`).
    var onPause: (() -> Void)?
    /// The mic: muted, or unmuted (`VoiceCall.press`).
    var onMute: (() -> Void)?
    /// The call's menu (`VoiceCall.callMenu`): its language and voice, and
    /// a few things changed while talking. Opened by the row's language
    /// pull-down, or a right-click anywhere on the card. Nil, or a nil
    /// menu, while there is no call to change.
    var callMenu: (() -> NSMenu?)?
    /// A call waiting: End & Answer, and Later.
    var onSwitch: (() -> Void)?
    var onLater: (() -> Void)?
    /// Ringing: Accept. Decline is `onClose`, as hanging up is.
    var onAccept: (() -> Void)?
    /// Missed: Call Back, and Close.
    var onCallBack: (() -> Void)?
    var onDismiss: (() -> Void)?
    /// Another card opened and took this one's place (`slot`): its call,
    /// if it is still going, ends; a missed call's card is let go of.
    var onReplaced: (() -> Void)?
    let model = VoiceCallModel()

    /// The one card on screen, across every session and window
    /// (`VoiceCardSlot`): a card is only ever shown by `open`, which takes
    /// the slot, so a second can't be.
    private static let slot = VoiceCardSlot<VoiceCallCard>()
    static var onScreen: VoiceCallCard? { slot.shown }
    /// `card` if it is still the one on screen (`VoiceCardSlot.stillShown`).
    static func stillShown(_ card: VoiceCallCard?) -> VoiceCallCard? { slot.stillShown(card) }
    /// Cards closed and still on screen for their closing animation: gone
    /// at once when another opens (`open`), so End & Answer never shows two
    /// (2026-12-13: the old card stayed up under the new one while the new
    /// call's engine started, which holds main).
    private static var closing: [NSPanel] = []
    private var host: CardHostingView?
    private var panel: NSPanel?
    private var dragFrom: (mouse: NSPoint, origin: NSPoint)?
    /// The window's height with the card at rest, its history closed: what
    /// the room above the card, a drag's limit and the place remembered
    /// are measured with, as the window may still be tall from a history
    /// on its way closed (`fit`).
    private var restingHeight: CGFloat = 0
    /// A shrink of the window waiting for the card's animation (`fit`).
    private var shrink: DispatchWorkItem?
    private var ticker: Timer?
    /// Where the titlebar's call button is on screen, while it can be seen;
    /// set by the app (`AppDelegate.voiceCallButtonFrame`). The card shrank
    /// into it while the call was asleep; since 2026-12-13 it stays out
    /// muted and paused alike, and goes in only when hidden (`hidden`).
    static var buttonFrame: (() -> NSRect?)?
    /// Hidden by the titlebar's call button, or Session ▸ Hide Call: the
    /// call runs on, and the card stays in the button, Wortel in front or
    /// not (`VoiceText.cardPlace`). The button or Show Call brings it back,
    /// and so does the menu bar's Show Voice Call (`bringForward`), and the
    /// call when it needs the owner (`comeOut`).
    private(set) var hidden = false
    /// Shrunk into the call button and out of sight (`VoiceText.cardPlace`).
    private var inButton = false
    /// Where the window was before it shrank into the button, to come back.
    private var restingOrigin: NSPoint?
    /// The button it shrank into, to come back out of if it can't be found.
    private var lastButton: NSRect?
    private var placing = false
    /// Bumped by each shrink and grow: a shrink's ending that finds another
    /// move started since does nothing.
    private var moves = 0
    private var growing = false
    private var observers: [NSObjectProtocol] = []
    /// Read each frame for the meter and the captions; set by the call.
    var levels: (() -> (mic: Float, voice: Float))?
    var spoken: (() -> String)?

    /// Where the card's top-left corner was left, in screen points, for the
    /// next call, across launches.
    private static let placeKey = "VoiceCallCardTopLeft"
    /// The place the card was left on, by name, when it was on one
    /// (`Place`): bottom left is bottom left of whatever screen the next
    /// call opens on, clear of a Dock that wasn't there before. The point
    /// under `placeKey` is where it was otherwise.
    private static let placeNameKey = "VoiceCallCardPlace"
    /// The size the card was dragged to (`CardEdges`): its width in points
    /// and its history's rows, two plain numbers. Not there at the
    /// standard size, which a double-click on an edge goes back to.
    private static let widthKey = "VoiceCallCardWidth"
    private static let rowsKey = "VoiceCallCardHistoryRows"
    private var edges: CardEdges?
    /// An edge being dragged: which, and the pointer and window where it began.
    private var resize: (edge: CardEdges.Edge, mouse: NSPoint, frame: NSRect)?
    /// Where the pointer was at the last tick, and whether the card set
    /// the pointer's shape (`followPointer`).
    private var lastPointer = NSPoint(x: -1, y: -1)
    private var setCursor = false
    /// The card's place on the screen, if it was snapped to one and is
    /// still there: kept as its width changes (`keepPlace`).
    private var placed: Place?
    /// A move's pull onto the places, and an edge's onto its sizes.
    private let magnet = Magnet()
    private let heightMagnet = Magnet()

    /// Shows the card in its floating window: where it was left last time,
    /// or in the bottom-left corner of the screen that `area` (the session's
    /// main area) is on. Not the top right, where the Mac's notifications
    /// come in, and not the top middle, where it began (2026-12-11).
    ///
    /// Whatever card is up gives way to it, and it opens where that one
    /// was: a failed call's card left saying why, a missed call's, any
    /// session's. A failed call's card stayed until closed and the next
    /// call opened its own on the place remembered, so the owner had a
    /// live card and two ended ones on screen at once (2026-12-12).
    func open(title: String, over area: NSView?) {
        let taken = Self.slot.open(self)?.giveWay()
        model.title = title
        model.onClose = { [weak self] in self?.closePressed() }
        model.onPause = { [weak self] in self?.onPause?() }
        model.onMute = { [weak self] in self?.onMute?() }
        model.callMenu = { [weak self] in self?.callMenu?() }
        model.onSwitch = { [weak self] in self?.onSwitch?() }
        model.onAccept = { [weak self] in self?.onAccept?() }
        model.onCallBack = { [weak self] in self?.onCallBack?() }
        model.onDismiss = { [weak self] in self?.onDismiss?() }
        model.onLater = { [weak self] in self?.onLater?() }
        model.onDrag = { [weak self] _ in self?.drag() }
        model.onDragEnded = { [weak self] in self?.dragEnded() }
        // The voice's offer, for someone who has not been offered it yet
        // (the welcome's Voice page, or an earlier call's card).
        model.voiceOfferOpen = VoiceSetupLook.offersDownload(
            offered: VoiceSetupCardLine.offered,
            alreadyOffered: UserDefaults.standard.bool(forKey: VoiceSetupLook.offeredKey),
            phase: VoiceSetup.shared.phase)
        let screen = area?.window?.screen ?? NSApp.keyWindow?.screen ?? NSScreen.main
        // The size it was left at, as far as the screen it opens on allows.
        let defaults = UserDefaults.standard
        let saved = CGFloat(defaults.double(forKey: Self.widthKey))
        model.width = min(max(saved, VoiceCallCardView.width), Self.widest(on: Self.cornerScreen() ?? screen))
        if defaults.object(forKey: Self.rowsKey) != nil {
            model.historyRows = max(VoiceCallModel.standardRows, defaults.integer(forKey: Self.rowsKey))
        }
        let host = CardHostingView(rootView: VoiceCallCardView(model: model))
        host.sizingOptions = [.intrinsicContentSize]
        host.onSizeChange = { [weak self] in self?.fit() }
        let size = host.fittingSize
        let panel = CardPanel(contentRect: NSRect(origin: .zero, size: size),
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // The glass draws its own shadow, inside the clear margin.
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        panel.onScroll = { [weak self] in self?.scrolled($0) ?? false }
        panel.onContextMenu = { [weak self] in self?.contextMenu($0) ?? false }
        model.pointerOnCard = { [weak self] in self?.pointerOnCard() ?? false }
        restingHeight = size.height
        self.host = host
        self.panel = panel
        let edges = CardEdges(frame: host.bounds)
        edges.autoresizingMask = [.width, .height]
        edges.offers = { [weak self] in self?.offeredEdges() ?? (false, false) }
        edges.onPress = { [weak self] edge, clicks in self?.beginResize(edge, clicks: clicks) }
        edges.onDrag = { [weak self] in self?.resized() }
        edges.onRelease = { [weak self] in self?.endResize() }
        host.addSubview(edges)
        host.edges = edges
        self.edges = edges
        panel.setFrameTopLeftPoint(taken.map { Self.topLeft(taking: $0, size: size) }
                                   ?? Self.startingTopLeft(size: size, screen: screen))
        placed = Self.place(of: restingCard(panel), on: panel.screen)
        for old in Self.closing {
            old.orderOut(nil)
            old.contentView = nil
        }
        Self.closing = []
        panel.orderFrontRegardless()
        model.shown = true
        let ticker = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker
        // Where the card goes may follow whether the button can be
        // seen: Wortel coming to the front or going behind, a window shown,
        // hidden, covered or minimized.
        let names: [Notification.Name] = [
            NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
            NSWindow.didChangeOcclusionStateNotification,
            NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
        ]
        observers = names.map {
            NotificationCenter.default.addObserver(forName: $0, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.placeSoon() }
            }
        }
        // The Dock shown, hidden or resized, a display plugged in or taken
        // away: the card stays in view, and on its place if it had one.
        observers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refitSoon() }
        })
    }

    // MARK: In view

    private var refitting = false

    /// After the screens have settled: the Dock slides, and a display's
    /// arrival moves windows about for a moment.
    private func refitSoon() {
        guard !refitting else { return }
        refitting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            self?.refitting = false
            self?.refit()
        }
    }

    /// The card whole on its screen again after the screen changed under
    /// it: on its place by the new visible frame, or moved the least that
    /// brings it clear of the Dock and the menu bar. Not while it is held.
    /// In the call button, it is where it comes back out to that moves.
    private func refit() {
        guard let panel, model.shown, dragFrom == nil, resize == nil else { return }
        let margin = CardHostingView.margin
        let from = inButton ? (restingOrigin ?? panel.frame.origin) : panel.frame.origin
        let card = NSRect(x: from.x + margin, y: from.y + margin,
                          width: panel.frame.width - 2 * margin, height: restingHeight - 2 * margin)
        let screen = Self.screen(at: NSPoint(x: card.midX, y: card.midY)) ?? panel.screen ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        let at = placed?.origin(card.size, in: visible)
            ?? VoiceText.cardFitted(card, in: visible, inset: Place.inset)
        let origin = NSPoint(x: at.x - margin, y: at.y - margin)
        guard abs(origin.x - from.x) > 0.5 || abs(origin.y - from.y) > 0.5 else { return }
        if inButton {
            restingOrigin = origin
            UserDefaults.standard.set(NSStringFromPoint(NSPoint(x: origin.x, y: origin.y + restingHeight)), forKey: Self.placeKey)
            return
        }
        settle(panel, at: origin, on: screen)
        savePlace(at: origin)
    }

    // MARK: Into the call button

    /// After the windows have settled: an app coming forward orders its
    /// windows a moment after it says so.
    private func placeSoon() {
        guard !placing else { return }
        placing = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            self?.placing = false
            self?.place()
        }
    }

    /// The menu bar's Show Voice Call: the card in front of other windows,
    /// out of the call button if it was hidden there.
    func bringForward() {
        guard let panel, model.shown else { return }
        if hidden { return setHidden(false) }
        if !inButton { panel.orderFrontRegardless() }
    }

    /// Whether the card can be hidden now: a call going on, nothing on the
    /// card that has to be seen, and the call button in sight to go into.
    /// Otherwise Hide Call is greyed and the button's click does nothing
    /// to the card.
    var canHide: Bool {
        guard model.shown, !hidden else { return hidden }
        return hidable && Self.buttonFrame?() != nil
    }

    /// A call that can be out of sight: going on, not failed or over, with
    /// no call waiting on it and hearing.
    var hidable: Bool {
        model.phase == .call && model.failure == nil && model.waiting == nil && model.hearing == nil
            && model.state != .ended && model.state != .ringing
    }

    /// The call needs the owner: a hidden card comes out and stays out.
    /// A failure, the end, a call waiting, hearing stopped (here), an
    /// error from the mind and a pause the mind asked for (`VoiceCall`).
    /// Nothing else brings it out: not Wortel going behind, not a mute or
    /// a pause of the owner's (2026-12-13).
    func comeOut() { setHidden(false) }

    /// The titlebar's call button during a call, and Session ▸ Hide Call /
    /// Show Call: the card into the button, or back out, the call going on
    /// either way.
    func toggleHidden() { setHidden(!hidden) }

    func setHidden(_ on: Bool) {
        guard on != hidden, !on || canHide else { return }
        hidden = on
        place()
        // The call button's tooltip and the menu's title follow.
        NotificationCenter.default.post(name: VoiceCallNotice.changed, object: nil)
    }

    /// The card out, or shrunk into the call button while it is hidden
    /// (`VoiceText.cardPlace`), where it stays with Wortel behind.
    private func place() {
        guard let panel, model.shown else { return }
        let button = Self.buttonFrame?()
        // Ended by itself or by a hang-up, a hidden card is closed where
        // it is (`VoiceCall.end`): out of the button first, it flashed
        // there, over other apps too (review of 2026-12-13). A failure
        // comes out to say why (`failed`).
        if hidden, !hidable, model.state != .ended || model.failure != nil { hidden = false }
        switch VoiceText.cardPlace(hidden: hidden) {
        case .inButton:
            // Hidden only with the button in sight (`canHide`), so the
            // button it went into is known if this one can't be seen.
            if !inButton, let button = button ?? lastButton { shrink(panel, into: button) }
        case .out:
            if inButton { grow(panel, from: button ?? lastButton) }
        }
    }

    private static var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private static let dockDuration: TimeInterval = 0.4

    private func shrink(_ panel: NSPanel, into button: NSRect) {
        moves += 1
        let move = moves
        inButton = true
        lastButton = button
        // Mid-way back out of the button, the window isn't where it rests.
        let resting = growing ? (restingOrigin ?? panel.frame.origin) : panel.frame.origin
        restingOrigin = resting
        let size = panel.frame.size
        // Into the button it goes as the card at rest.
        model.closeHistory()
        model.docked = true
        let to = Self.reduceMotion ? panel.frame.origin
            : NSPoint(x: button.midX - size.width / 2, y: button.midY - size.height / 2)
        glide.run(panel, to: to, duration: Self.reduceMotion ? 0.2 : Self.dockDuration,
                  curve: (0.3, 0, 0.2, 1)) { [weak self] in
            guard let self, self.moves == move, self.inButton, self.panel === panel else { return }
            panel.orderOut(nil)
            panel.setFrameOrigin(resting)
        }
    }

    private func grow(_ panel: NSPanel, from button: NSRect?) {
        moves += 1
        inButton = false
        let resting = restingOrigin ?? panel.frame.origin
        let size = panel.frame.size
        if let button, !Self.reduceMotion {
            panel.setFrameOrigin(NSPoint(x: button.midX - size.width / 2, y: button.midY - size.height / 2))
        }
        panel.orderFrontRegardless()
        model.docked = false
        let move = moves
        growing = true
        glide.run(panel, to: resting, duration: Self.reduceMotion ? 0.2 : Self.dockDuration,
                  curve: (0.2, 0.9, 0.3, 1)) { [weak self] in
            guard let self, self.moves == move else { return }
            self.growing = false
        }
    }

    /// The card's window moving into the call button and out of it. Its
    /// own steps, not the window's animator: given a window's frame, that
    /// didn't move it at all in the harness on macOS 27 (2026-12-12), and
    /// the card came out of the button and stayed on it, top right, where
    /// a drag then made it the place the next call opened.
    private let glide = WindowGlide()

    /// The screen the card's remembered top-left corner is on, if one is.
    private static func cornerScreen() -> NSScreen? {
        guard let saved = UserDefaults.standard.string(forKey: placeKey) else { return nil }
        let point = NSPointFromString(saved)
        // The window's corner is the margin out from the card's, and above
        // the visible frame once the card is up at the menu bar.
        let card = NSPoint(x: point.x + CardHostingView.margin, y: point.y - CardHostingView.margin)
        return NSScreen.screens.first { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(card) }
    }

    /// Where a card at rest is, to open the next one there: its window's
    /// top-left corner at rest (where it comes back out to, in the call
    /// button), the place it is on, if one, and its screen.
    struct Spot {
        let topLeft: NSPoint
        let placed: Place?
        let screen: NSScreen?
    }

    /// Closed for another card (`open`): where it was, then the card gone,
    /// then its owner told.
    private func giveWay() -> Spot? {
        let spot = panel.map { panel in
            let origin = inButton ? (restingOrigin ?? panel.frame.origin) : panel.frame.origin
            return Spot(topLeft: NSPoint(x: origin.x, y: origin.y + restingHeight), placed: placed, screen: panel.screen)
        }
        let replaced = onReplaced
        onReplaced = nil
        close()
        replaced?()
        return spot
    }

    /// The window's top-left corner for a card of `size` opening where
    /// `spot`'s card was: on its place, at this card's size, or with the
    /// same top-left corner.
    private static func topLeft(taking spot: Spot, size: NSSize) -> NSPoint {
        guard let place = spot.placed, let visible = (spot.screen ?? NSScreen.main)?.visibleFrame else { return spot.topLeft }
        let margin = CardHostingView.margin
        let card = NSSize(width: size.width - 2 * margin, height: size.height - 2 * margin)
        let origin = place.origin(card, in: visible)
        return NSPoint(x: origin.x - margin, y: origin.y - margin + size.height)
    }

    /// The card's close: a call going is hung up (`VoiceCall.end`); a card
    /// left after its call ended, saying why, closes itself, as its call
    /// may be gone and was asked only to close it.
    private func closePressed() {
        if model.failure != nil || model.state == .ended { close() } else { onClose?() }
    }

    /// Where the card's window opens, by its top-left corner: on the place
    /// it was left on, by that place's name, on the screen it was left on
    /// if that is still there and otherwise the one the call starts on;
    /// or where it was left, moved the least that puts all of it in view;
    /// or bottom left. All of the card, not its corner alone: a place left
    /// at the bottom of a screen with no Dock opened behind another's Dock
    /// (`VoiceText.cardFitted`).
    private static func startingTopLeft(size: NSSize, screen: NSScreen?) -> NSPoint {
        let margin = CardHostingView.margin
        let defaults = UserDefaults.standard
        let card = NSSize(width: size.width - 2 * margin, height: size.height - 2 * margin)
        // The window's corner from the card's: its clear margin past it.
        func topLeft(_ origin: NSPoint) -> NSPoint { NSPoint(x: origin.x - margin, y: origin.y - margin + size.height) }
        let left = cornerScreen()
        let visible = (left ?? screen)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        if let place = defaults.string(forKey: placeNameKey).flatMap(Place.init(rawValue:)) {
            return topLeft(place.origin(card, in: visible))
        }
        if let saved = defaults.string(forKey: placeKey), left != nil {
            // Only where some screen still has the card's top-left corner
            // in view.
            let point = NSPointFromString(saved)
            let at = NSRect(x: point.x + margin, y: point.y - size.height + margin, width: card.width, height: card.height)
            return topLeft(VoiceText.cardFitted(at, in: visible, inset: Place.inset))
        }
        return topLeft(Place.bottomLeft.origin(card, in: visible))
    }

    /// Dragged anywhere on the card: the window follows the pointer, measured
    /// on the screen. The gesture's own translation is in the window's
    /// coordinates, which move with the window as it is dragged. Near one
    /// of the places on the screen under the pointer, it is pulled onto it
    /// (`Place`, `Magnet`); let go there, it settles on it.
    ///
    /// An open history goes with it, as tall as it was (asked after a call
    /// on 2026-12-12; it used to close as the card was taken). Taken up
    /// where there is less room above, it loses rows from the top, down to
    /// the card's three, and gets them back as the card comes down again.
    private func drag() {
        guard let panel, !inButton, !model.docked else { return }
        if dragFrom == nil {
            takeOver()
            dragFrom = (NSEvent.mouseLocation, panel.frame.origin)
            model.held = true
            // Ticking while held: a pointer come to rest by a place is
            // caught, and the pull goes on, with no events to say so.
            magnet.start { [weak self] in self?.moved() }
        }
        moved()
    }

    /// The card taken while it was on its way somewhere (onto a place,
    /// out of the call button): it stays under the pointer from here.
    private func takeOver() {
        glide.stop()
        growing = false
    }

    private func moved() {
        guard let panel, let from = dragFrom else { return }
        // A drag whose end never came (the gesture cancelled): over.
        guard NSEvent.pressedMouseButtons & 1 != 0 else {
            dragEnded()
            return
        }
        let mouse = NSEvent.mouseLocation
        let screen = Self.screen(at: mouse) ?? panel.screen
        let free = freeOrigin(from: from, mouse: mouse, screen: screen)
        var origin = free
        if let visible = screen?.visibleFrame {
            let margin = CardHostingView.margin
            let card = NSPoint(x: free.x + margin, y: free.y + margin)
            let shown = magnet.pull(card, to: placeStops(in: visible), slack: Self.placeSlack,
                                    off: Self.snapOff, still: Self.reduceMotion)
            origin = NSPoint(x: shown.x - margin, y: shown.y - margin)
        }
        if origin != panel.frame.origin { panel.setFrameOrigin(origin) }
        if model.historyOpen, let visible = screen?.visibleFrame { roomForHistory(in: visible) }
    }

    /// Where the pointer puts the window: kept where it can be grabbed
    /// again, the card's top on a screen, the card at rest, its history
    /// above it limited instead.
    private func freeOrigin(from: (mouse: NSPoint, origin: NSPoint), mouse: NSPoint, screen: NSScreen?) -> NSPoint {
        var origin = NSPoint(x: from.origin.x + mouse.x - from.mouse.x,
                             y: from.origin.y + mouse.y - from.mouse.y)
        if let visible = screen?.visibleFrame {
            let margin = CardHostingView.margin
            let width = panel?.frame.width ?? 0
            origin.x = min(max(origin.x, visible.minX - margin), visible.maxX - width + margin)
            origin.y = min(max(origin.y, visible.minY - restingHeight + 80), visible.maxY - restingHeight + margin)
        }
        return origin
    }

    /// The history's rows where the card is now: no more than there is
    /// room for above it, down to the card's three.
    private func roomForHistory(in visible: NSRect) {
        guard let panel else { return }
        let card = restingCard(panel)
        let row = CaptionLine.lineHeight + CaptionLine.spacing
        let rest = card.height - VoiceCallCardView.wordsHeight
        let room = Int(((visible.maxY - card.minY - rest + CaptionLine.spacing) / row).rounded(.down))
        model.setHistory(rows: max(3, min(model.historyRows, room)), remember: false)
    }

    private func dragEnded() {
        guard let panel, let from = dragFrom else { return }
        let mouse = NSEvent.mouseLocation
        let screen = Self.screen(at: mouse) ?? panel.screen
        var landing: (place: Place, origin: NSPoint)?
        if let visible = screen?.visibleFrame {
            let margin = CardHostingView.margin
            let free = freeOrigin(from: from, mouse: mouse, screen: screen)
            let stops = placeStops(in: visible)
            if let index = magnet.landing(NSPoint(x: free.x + margin, y: free.y + margin), among: stops, off: Self.snapOff) {
                landing = (Place.allCases[index], NSPoint(x: stops[index].at.x - margin, y: stops[index].at.y - margin))
            }
        }
        magnet.stop()
        dragFrom = nil
        model.held = false
        model.heldUntil = Date()
        if let landing {
            placed = landing.place
            settle(panel, at: landing.origin, on: screen)
            savePlace(at: landing.origin)
        } else if panel.frame.origin != from.origin {
            // Only a card that moved: a press and let go in place is not a
            // new place, nor does it leave the one it is on.
            placed = nil
            savePlace()
        }
    }

    /// Onto a place, with the motion of an edge let go; at once with Reduce
    /// Motion. The history's rows as there is room for them there.
    private func settle(_ panel: NSPanel, at origin: NSPoint, on screen: NSScreen?) {
        let done = { [weak self] in
            if self?.model.historyOpen == true, let visible = screen?.visibleFrame { self?.roomForHistory(in: visible) }
        }
        guard panel.frame.origin != origin else { return done() }
        if Self.reduceMotion {
            panel.setFrameOrigin(origin)
            done()
        } else {
            glide.run(panel, to: origin, duration: 0.24, curve: (0.25, 0.8, 0.25, 1), done: done)
        }
    }

    /// The card at rest's corner, not a window still tall from its
    /// history: the next call's card opens where this one was left. Only
    /// the person moving the card, or its left edge, says where that is:
    /// never the card on its way into the call button or out of it.
    private func savePlace(at origin: NSPoint? = nil) {
        guard let panel, !inButton, !model.docked else { return }
        let origin = origin ?? panel.frame.origin
        let topLeft = NSPoint(x: origin.x, y: origin.y + restingHeight)
        UserDefaults.standard.set(NSStringFromPoint(topLeft), forKey: Self.placeKey)
        if let placed {
            UserDefaults.standard.set(placed.rawValue, forKey: Self.placeNameKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.placeNameKey)
        }
    }

    // MARK: Places

    /// Where the card snaps to on a screen: its four corners, the middle of
    /// its top and bottom, and its middle, asked for after a call on
    /// 2026-12-12. All 16pt in from the screen's edges, clear of the menu
    /// bar and the Dock, as the card first opens, bottom left. By the card
    /// at rest: an open history above it gives up rows where there is no
    /// room, as when dragged there by hand.
    enum Place: String, CaseIterable {
        case bottomLeft, bottom, bottomRight, topLeft, top, topRight, middle

        /// The side it keeps as the card's width changes.
        var side: VoiceCallModel.Pin {
            switch self {
            case .bottomLeft, .topLeft: .left
            case .bottomRight, .topRight: .right
            case .bottom, .top, .middle: .middle
            }
        }

        /// How far in from the screen's edges the places are: where the
        /// card first opens (`startingTopLeft`), as a notification sits in
        /// from its corner.
        static let inset: CGFloat = 16

        /// The card's bottom-left corner there, for a card of `size`.
        func origin(_ size: NSSize, in visible: NSRect) -> NSPoint {
            let inset = Self.inset
            let x: CGFloat = switch side {
            case .left: visible.minX + inset
            case .right: visible.maxX - inset - size.width
            case .middle: (visible.midX - size.width / 2).rounded()
            }
            let y: CGFloat = switch self {
            case .bottomLeft, .bottom, .bottomRight: visible.minY + inset
            case .topLeft, .top, .topRight: visible.maxY - inset - size.height
            case .middle: (visible.midY - size.height / 2).rounded()
            }
            return NSPoint(x: x, y: y)
        }
    }

    /// How near a place the card is caught, and how much further it is
    /// let go: near enough that a card brought roughly to a corner ends
    /// up on it, and a little more back out, so it never flickers there.
    /// 24 and 16 at first, with a catch only under 700 pt/s: the owner
    /// found that too shy with the card in hand, into the corners and
    /// into the centre alike (2026-12-12), so both the reach and the speed
    /// it is caught at are doubled.
    private static let placeReach: CGFloat = 48
    private static let placeSlack: CGFloat = 24
    /// Command held while dragging: no place and no size catches it.
    private static var snapOff: Bool { NSEvent.modifierFlags.contains(.command) }

    private func placeStops(in visible: NSRect) -> [Magnet.Stop] {
        guard let panel else { return [] }
        let size = restingCard(panel).size
        return Place.allCases.map { Magnet.Stop(at: $0.origin(size, in: visible), reach: Self.placeReach) }
    }

    /// The place a card is on, if it is on one.
    private static func place(of card: NSRect, on screen: NSScreen?) -> Place? {
        guard let visible = screen?.visibleFrame else { return nil }
        return Place.allCases.first { Magnet.distance($0.origin(card.size, in: visible), card.origin) < 1 }
    }

    private static func screen(at point: NSPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(point) }
    }

    /// A card on a place whose width changed: still on it, by its new
    /// width, and remembered there if that is not where it was (`from`).
    private func keepPlace(from: NSPoint) {
        guard let panel, let placed, let visible = panel.screen?.visibleFrame else { return }
        let margin = CardHostingView.margin
        let at = placed.origin(restingCard(panel).size, in: visible)
        let origin = NSPoint(x: at.x - margin, y: at.y - margin)
        if abs(origin.x - panel.frame.minX) > 0.5 || abs(origin.y - panel.frame.minY) > 0.5 {
            settle(panel, at: origin, on: panel.screen)
        }
        if abs(origin.x - from.x) > 0.5 || abs(origin.y - from.y) > 0.5 { savePlace(at: origin) }
    }

    // MARK: Resizing

    /// The widest the card is dragged: a line of about 65 of its words'
    /// characters, past which a line is hard to follow back to its start,
    /// and never wider than its screen less 16pt each side, which on a
    /// small laptop is the first to count.
    private static let widestCard: CGFloat = 720
    private static func widest(on screen: NSScreen?) -> CGFloat {
        guard let visible = screen?.visibleFrame else { return widestCard }
        return max(VoiceCallCardView.width, min(widestCard, visible.width - 32))
    }

    /// The card's edges that can be dragged now: the sides whenever the card
    /// is out, and the top while the history is open: up for more rows,
    /// down for fewer and, past the fewest, to close it. Not while a
    /// history is on its way closed, when the window is taller than the
    /// card.
    private func offeredEdges() -> (sides: Bool, top: Bool) {
        guard panel != nil, !inButton, !model.docked else { return (false, false) }
        guard resize == nil else { return (true, model.historyOpen) }
        let settling = model.historyShown && !model.historyOpen
        if settling { return (false, false) }
        return (true, model.historyOpen)
    }

    /// How few and how many rows the history may have where the card is:
    /// the standard nine, or fewer where the screen has no room for them,
    /// up to the room above the card and the rows its turns fill.
    private func rowLimits() -> (fewest: Int, most: Int, room: Int)? {
        guard let panel, let visible = (panel.screen ?? NSScreen.main)?.visibleFrame else { return nil }
        let card = restingCard(panel)
        let row = CaptionLine.lineHeight + CaptionLine.spacing
        let rest = card.height - VoiceCallCardView.wordsHeight
        let room = Int(((visible.maxY - card.minY - rest + CaptionLine.spacing) / row).rounded(.down))
        let fewest = min(VoiceCallModel.standardRows, room)
        let turns = Int(((model.historyContentHeight + CaptionLine.spacing) / row).rounded(.up))
        return (fewest, max(fewest, min(room, turns)), room)
    }

    /// How tall the history shows now: its height, or the turns' when they
    /// are fewer.
    private var historyShownHeight: CGFloat {
        min(model.historyMax, max(VoiceCallCardView.wordsHeight, model.historyContentHeight))
    }

    /// An edge taken: the card is resized from it until it is let go. A
    /// double-click puts the card back to its standard size, and that
    /// press is the double-click's alone: dragged on, nothing more moves.
    private func beginResize(_ edge: CardEdges.Edge, clicks: Int) {
        guard let panel else { return }
        if clicks >= 2 {
            standardSize(from: edge)
            return
        }
        resize = (edge, NSEvent.mouseLocation, panel.frame)
        model.held = true
        // Only a card that is on its place keeps to it.
        if let placed, Self.place(of: restingCard(panel), on: panel.screen) != placed { self.placed = nil }
        // The other side stays put, also in the frame before SwiftUI has
        // laid the card out at its new width; on a place in the middle,
        // the middle, both sides going as the one dragged goes.
        if edge.movesLeft || edge.movesRight {
            model.pin = placed?.side == .middle ? .middle : (edge.movesLeft ? .right : .left)
        }
        takeOver()
        heightMagnet.stop()
        magnet.start { [weak self] in self?.resized(byPointer: false) }
        cursor(for: edge).set()
        setCursor = true
    }

    /// How near the standard width or the widest a side is caught, and the
    /// history's top its fewest rows or its most: less than a place's, as
    /// a size is aimed at along one line. A row in between has none: the
    /// top follows the pointer and settles on the nearest row when let go.
    private static let sizeReach: CGFloat = 12
    private static let sizeSlack: CGFloat = 10

    /// The pointer moved with an edge held, or the hold's clock ticked
    /// (`Magnet`). The card's bottom never moves, as for its history: the
    /// row stays where it is.
    private func resized(byPointer: Bool = true) {
        guard let panel, let resize, !inButton else { return }
        let mouse = NSEvent.mouseLocation
        let margin = CardHostingView.margin
        let start = resize.frame
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame
        if resize.edge.movesLeft || resize.edge.movesRight {
            let was = start.width - 2 * margin
            let out = resize.edge.movesLeft ? resize.mouse.x - mouse.x : mouse.x - resize.mouse.x
            let middle = model.pin == .middle
            // As wide as the screen has room for on the side being dragged,
            // or on both in the middle: the card stays whole on it.
            let left = visible.map { start.minX + margin - $0.minX } ?? .infinity
            let right = visible.map { $0.maxX - (start.maxX - margin) } ?? .infinity
            let room = middle ? was + 2 * min(left, right) : was + (resize.edge.movesLeft ? left : right)
            let most = max(was, min(Self.widest(on: panel.screen), room))
            let free = min(max((was + (middle ? 2 : 1) * out).rounded(), VoiceCallCardView.width), most)
            let stops = [VoiceCallCardView.width, most].map { Magnet.Stop(at: NSPoint(x: $0, y: 0), reach: Self.sizeReach) }
            let width = magnet.pull(NSPoint(x: free, y: 0), to: stops, slack: Self.sizeSlack,
                                    off: Self.snapOff, still: Self.reduceMotion).x.rounded()
            if width > model.width {
                // Wider: the window first, so the card never meets its edge.
                let x = switch model.pin {
                case .left: start.minX
                case .right: start.maxX - width - 2 * margin
                case .middle: (start.midX - width / 2 - margin).rounded()
                }
                panel.setFrame(NSRect(x: x, y: panel.frame.minY, width: width + 2 * margin, height: panel.frame.height),
                               display: true)
                model.width = width
            } else if width < model.width {
                // Narrower: the card first, and the window takes its size
                // once it is laid out (`fit`), so the card is never cut by
                // a window already narrower than it.
                model.width = width
            }
        }
        if resize.edge.movesTop, model.historyOpen, let limits = rowLimits() {
            // The top follows the pointer, past the fewest rows down to the
            // card's three, where letting go closes the history. Let go, it
            // settles on a whole row (`endResize`). Near the fewest rows or
            // the most it is caught there, and below where letting go
            // closes it, it shows the card closed, however fast it came.
            let card = restingCard(panel)
            let rest = card.height - VoiceCallCardView.wordsHeight
            let top = start.maxY - margin + mouse.y - resize.mouse.y
            let words = VoiceCallCardView.wordsHeight
            let most = VoiceCallModel.historyHeight(rows: limits.most)
            let free = min(max(top - card.minY - rest, words), most)
            let shown = heightMagnet.pull(NSPoint(x: 0, y: free), to: heightStops(limits), slack: Self.sizeSlack,
                                          off: Self.snapOff, still: Self.reduceMotion)
            model.dragHistory(to: shown.y)
        }
        if byPointer { cursor(for: resize.edge).set() }
    }

    /// Where the history's top edge stops: closed (the card's three rows)
    /// all the way up to where letting go closes it, then its fewest rows
    /// and its most.
    private func heightStops(_ limits: (fewest: Int, most: Int, room: Int)) -> [Magnet.Stop] {
        let words = VoiceCallCardView.wordsHeight
        let fewest = fewestHeight(limits)
        let closes = fewest - Self.closesBelow(fewest)
        return [
            Magnet.Stop(at: NSPoint(x: 0, y: words), reach: max(0, closes - words), always: true),
            Magnet.Stop(at: NSPoint(x: 0, y: fewest), reach: Self.sizeReach),
            Magnet.Stop(at: NSPoint(x: 0, y: VoiceCallModel.historyHeight(rows: limits.most)), reach: Self.sizeReach),
        ]
    }

    /// The fewest rows the history settles on, as a height: nine, or fewer
    /// where there is no room or not that many turns.
    private func fewestHeight(_ limits: (fewest: Int, most: Int, room: Int)) -> CGFloat {
        min(VoiceCallModel.historyHeight(rows: limits.fewest),
            max(VoiceCallCardView.wordsHeight, model.historyContentHeight))
    }

    /// How far below its fewest rows a top edge is let go to close the
    /// history: two rows, or half the way down to the card's three when
    /// the turns are fewer. Less, and it goes back to its rows, so a drag
    /// that only meant to make it shorter doesn't close it.
    private static func closesBelow(_ fewest: CGFloat) -> CGFloat {
        min(2 * (CaptionLine.lineHeight + CaptionLine.spacing), (fewest - VoiceCallCardView.wordsHeight) / 2)
    }

    private func endResize() {
        guard let panel, let host, let resize else { return }
        self.resize = nil
        let closing = heightMagnet.caught == 0
        magnet.stop()
        heightMagnet.stop()
        // The last step's size, at once, while still held: the card laid
        // out at its width and the window taking it, not after the wait a
        // window shrinking has (`fit`).
        host.layoutSubtreeIfNeeded()
        fit()
        model.held = false
        model.heldUntil = Date()
        let defaults = UserDefaults.standard
        if resize.edge.movesLeft || resize.edge.movesRight {
            if model.width == VoiceCallCardView.width {
                defaults.removeObject(forKey: Self.widthKey)
            } else {
                defaults.set(Double(model.width), forKey: Self.widthKey)
            }
        }
        if resize.edge.movesTop, model.historyOpen, let limits = rowLimits() {
            let shown = historyShownHeight
            let fewest = fewestHeight(limits)
            if closing || shown < fewest - Self.closesBelow(fewest) {
                // Its rows stay what they were, for the next time it opens.
                model.closeHistory()
            } else {
                let row = CaptionLine.lineHeight + CaptionLine.spacing
                let rows = min(max(Int(((shown + CaptionLine.spacing) / row).rounded()), limits.fewest), limits.most)
                model.setHistory(rows: rows, remember: true, motion: VoiceCallModel.settle)
                if rows == VoiceCallModel.standardRows {
                    defaults.removeObject(forKey: Self.rowsKey)
                } else {
                    defaults.set(rows, forKey: Self.rowsKey)
                }
            }
        }
        // On a place, still on it: a side that was dragged past it comes
        // back. Elsewhere, a left side that moved is where the card starts.
        if placed != nil, resize.edge.movesLeft || resize.edge.movesRight {
            keepPlace(from: resize.frame.origin)
        } else if panel.frame.minX != resize.frame.minX {
            savePlace()
        }
    }

    /// While the card goes back to its standard width, the window keeps the
    /// width it had until the card is there (`fit`).
    private var narrowing = false

    /// A double-click on an edge: the standard width and the history's
    /// standard rows, whichever edge it was, so the card is all of it back
    /// as it came, with the motion of an edge let go. The side clicked is
    /// the side that moves, as in a drag.
    private func standardSize(from edge: CardEdges.Edge) {
        guard let panel else { return }
        resize = nil
        model.held = false
        model.heldUntil = Date()
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: Self.widthKey)
        defaults.removeObject(forKey: Self.rowsKey)
        let width = VoiceCallCardView.width
        if let placed, Self.place(of: restingCard(panel), on: panel.screen) != placed { self.placed = nil }
        if model.width != width {
            // On a place, its side stays; elsewhere the side not clicked.
            model.pin = placed?.side ?? (edge.movesLeft ? .right : .left)
            let left = panel.frame.origin
            if Self.reduceMotion {
                model.width = width
                host?.layoutSubtreeIfNeeded()
                narrowed(from: edge, left: left)
            } else {
                narrowing = true
                withAnimation(VoiceCallModel.settle) { model.width = width } completion: { [weak self] in
                    // After SwiftUI's turn: inside it the card has no size
                    // to ask for yet (zero, measured in the harness).
                    DispatchQueue.main.async { self?.narrowed(from: edge, left: left) }
                }
            }
        }
        model.historyRows = VoiceCallModel.standardRows
        if model.historyOpen, let limits = rowLimits() {
            model.setHistory(rows: limits.fewest, remember: false, motion: VoiceCallModel.settle)
        }
    }

    /// The card is back at its standard width: the window takes its size,
    /// and a left side that moved is where the card now starts.
    private func narrowed(from _: CardEdges.Edge, left: NSPoint) {
        guard let panel else { return }
        narrowing = false
        fit()
        if placed != nil {
            keepPlace(from: left)
        } else if panel.frame.minX != left.x {
            savePlace()
        }
    }

    /// The system's pointer for resizing from that edge, its arrows only the
    /// ways the card can still go.
    private func cursor(for edge: CardEdges.Edge) -> NSCursor {
        let position: NSCursor.FrameResizePosition = switch edge {
        case .left: .left
        case .right: .right
        case .top: .top
        case .topLeft: .topLeft
        case .topRight: .topRight
        }
        var directions: NSCursor.FrameResizeDirection.Set = .all
        if edge == .left || edge == .right, let panel {
            if model.width <= VoiceCallCardView.width {
                directions = .outward
            } else if model.width >= Self.widest(on: panel.screen) {
                directions = .inward
            }
        } else if edge == .top, let limits = rowLimits(),
                  historyShownHeight >= VoiceCallModel.historyHeight(rows: limits.most) {
            // Down it always goes: to fewer rows, and past them to close.
            directions = .inward
        }
        return .frameResize(position: position, directions: directions)
    }

    /// The pointer's shape over the card's edges, set from the card's tick:
    /// a panel of an app that is not in front is not reliably told the
    /// pointer moved (as screen mark-up found, `ScreenMarkup.tick`). Only
    /// when the pointer has moved, and nothing but a point in a rectangle
    /// unless it is over the card.
    private func followPointer() {
        guard let panel, let edges, panel.isVisible, !inButton else { return }
        let mouse = NSEvent.mouseLocation
        guard mouse != lastPointer || resize != nil else { return }
        lastPointer = mouse
        var edge = resize?.edge
        if edge == nil, panel.frame.contains(mouse),
           NSWindow.windowNumber(at: mouse, belowWindowWithWindowNumber: 0) == panel.windowNumber {
            edge = edges.edge(at: edges.convert(panel.convertPoint(fromScreen: mouse), from: nil))
        }
        if let edge {
            cursor(for: edge).set()
            setCursor = true
        } else if setCursor {
            NSCursor.arrow.set()
            setCursor = false
        }
    }

    /// Scrolled up over the card: its history opens upwards, as tall as
    /// the screen has room for above the card, up to the menu bar, as a
    /// drag may take the card (`drag`).
    private func scrolled(_ event: NSEvent) -> Bool {
        guard let panel, !inButton else { return false }
        // Over the card at rest, not its clear margin, nor the window still
        // tall a moment after its history closed (`fit`).
        let card = restingCard(panel)
        guard card.contains(panel.convertPoint(toScreen: event.locationInWindow)) || model.historyOpen else { return false }
        var room: CGFloat?
        if let visible = (panel.screen ?? NSScreen.main)?.visibleFrame {
            // The card's height less its words, at rest, is what stays.
            room = visible.maxY - card.minY - (card.height - VoiceCallCardView.wordsHeight)
        }
        return model.scrolled(event, room: room)
    }

    /// The card at rest on the screen: the window's bottom edge stays, and
    /// its top is the resting height up from it.
    private func restingCard(_ panel: NSPanel) -> NSRect {
        let margin = CardHostingView.margin
        return NSRect(x: panel.frame.minX + margin, y: panel.frame.minY + margin,
                      width: panel.frame.width - 2 * margin, height: restingHeight - 2 * margin)
    }

    /// Whether the pointer is on the card as it is drawn now, for a history
    /// to close by itself when the panel never heard the pointer leave. Its
    /// edges count, the part of them just outside it too: a pointer there
    /// is about to resize it.
    private func pointerOnCard() -> Bool {
        guard let panel, panel.isVisible else { return false }
        let card = panel.frame.insetBy(dx: CardHostingView.margin - CardEdges.outside,
                                       dy: CardHostingView.margin - CardEdges.outside)
        return card.contains(NSEvent.mouseLocation)
    }

    /// The card grew or shrank (its history opening or closing): the window
    /// takes its new size, its bottom staying put so the row doesn't move.
    ///
    /// Growing is at once, so the card's animation has room; shrinking waits
    /// for the animation to finish, so the window doesn't cut the card off
    /// while it is still on its way. While an edge is held nothing animates,
    /// and the window follows at once both ways.
    private func fit() {
        guard let panel, let host else { return }
        let size = fitting(host, panel)
        // Asked in the middle of SwiftUI's own update it can be nothing.
        guard size != panel.frame.size, size.width > 0, size.height > 0 else { return }
        if size.height < panel.frame.height, !model.held {
            shrink?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.resize(to: self?.fitting(host, panel) ?? host.fittingSize) }
            shrink = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.opening, execute: work)
        } else {
            shrink?.cancel()
            resize(to: size)
        }
    }

    /// The bottom edge stays, wherever the card is: at rest the card is one
    /// size, and only its history makes it taller, upwards over the row.
    /// It used to move the edge nearer the middle of the screen, for a card
    /// that grew as captions came, and the history grew downwards in the
    /// top half of a screen, moving the row.
    private func resize(to size: NSSize) {
        guard let panel, size != panel.frame.size, size.width > 0, size.height > 0 else { return }
        if !model.historyShown { restingHeight = size.height }
        // The side that stays is the one an edge wasn't dragged from, or
        // the middle of a card on a place in the middle.
        let x = switch model.pin {
        case .left: panel.frame.minX
        case .right: panel.frame.maxX - size.width
        case .middle: (panel.frame.midX - size.width / 2).rounded()
        }
        panel.setFrame(NSRect(x: x, y: panel.frame.minY, width: size.width, height: size.height), display: true)
    }

    /// The window's size for the card as it is laid out: no narrower than it
    /// is while the card is on its way back to its standard width.
    private func fitting(_ host: CardHostingView, _ panel: NSPanel) -> NSSize {
        var size = host.fittingSize
        if narrowing { size.width = max(size.width, panel.frame.width) }
        return size
    }

    private func tick() {
        // In the call button nothing of the card is seen; it catches up
        // on its way out.
        guard !inButton else { return }
        followPointer()
        if let levels = levels?() {
            // Only a level that moved is written: the meter is the one view
            // that reads them (`VoiceLevels`), and a quiet room is the same
            // number 30 times a second.
            model.levels.set(mic: Self.meter(levels.mic), voice: Self.meter(levels.voice))
        }
        if model.levels.mic > 0.3 { model.lastActivity = Date() }
        model.settle()
        if model.state == .speaking, let text = spoken?(), !text.isEmpty {
            model.claudeSaid(text)
        }
    }

    /// dBFS to 0...1 for the meter: -55 and below is nothing, -15 is full.
    private static func meter(_ db: Float) -> CGFloat {
        CGFloat(min(1, max(0, (db + 55) / 40)))
    }

    /// The call's state, and whether its microphone is muted, which goes
    /// with any state (`VoiceText.Quiet`).
    func show(state: VoiceCall.State, muted: Bool = false) {
        let muted = state != .ended && muted
        let was = model.quietLook
        let now = VoiceText.quietLook(muted: muted, paused: state == .paused)
        if state != model.state || muted != model.muted {
            model.lastActivity = Date()
            if let now, now != was {
                announce(VoiceText.quietAnnouncement(now), priority: .low)
            } else if let was, now == nil, state != .ended {
                announce(VoiceText.backAnnouncement(from: was), priority: .low)
            }
        }
        if state != model.state {
            // A status that lasts until the state changes goes with it; one
            // timed stays its time, unless the voice is under way.
            if model.status?.timed == false || state == .thinking || state == .speaking {
                model.status = nil
            }
        }
        model.state = state
        model.muted = muted
        // Muted, paused or over, nothing is heard for a turn: held words go.
        if muted || state == .paused || state == .ended { model.dropHeld() }
        if state != .paused { model.newsWaiting = false }
        // An ended call has no history to read; paused, it has. Nor does
        // it hear.
        if state == .ended {
            model.closeHistory()
            model.hearing = nil
        }
        place()
    }
    func heard(_ words: String) { model.youSaid(words, final: false) }
    /// Words heard over the voice, not yet decided (`VoiceCallModel.heldWords`).
    func heardHeld(_ words: String) { model.youHeld(words) }
    func heldDropped() { model.dropHeld() }
    func you(_ turn: String) { model.youSaid(turn, final: true) }
    /// Talked to while paused: a soft pulse, and how to resume.
    func hintPaused() {
        status(VoiceText.pausedHint(agent: model.agent()), for: 4)
        model.pulse += 1
    }

    /// What the call is doing, in the row's label in place of the state:
    /// preparing, the voice it speaks with, ending, paused. Every status goes
    /// here, one line, the rest of what it could say in `detail`, the
    /// label's tooltip. Until the state changes, or `seconds` when given.
    /// They were notes in a slot under the captions, kept empty most of the
    /// call so the card kept its height (2026-12-11).
    /// `onClick`: the label does it when clicked, while this status shows
    /// (a held turn, sent at once).
    func status(_ text: String, detail: String? = nil, for seconds: TimeInterval? = nil, onClick: (() -> Void)? = nil) {
        statusToken += 1
        model.status = .init(text: text, detail: detail, timed: seconds != nil)
        model.statusClick = onClick
        guard let seconds else { return }
        let token = statusToken
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.statusToken == token else { return }
            self.model.status = nil
        }
    }
    private var statusToken = 0

    /// Hearing has stopped (`VoiceCall.showHearing`): said in the label
    /// over every status and state until it is taken down (nil), so no
    /// status that comes and goes meanwhile ("Voice: ...", a hint) and no
    /// state ("Listening", "Muted") can say the call hears when it
    /// doesn't. Apart from `status` for that.
    func hearing(_ text: String?, detail: String? = nil) {
        model.hearing = text.map { .init(text: $0, detail: detail, timed: false) }
        if let text { announce(text, priority: .high) }
        // Out of the call button: the call can't hear, and says so here.
        if text != nil { comeOut() }
        NotificationCenter.default.post(name: VoiceCallNotice.changed, object: nil)
    }

    /// Takes down the status `text`, if it is the one showing.
    func clearStatus(_ text: String) {
        guard model.status?.text == text else { return }
        statusToken += 1
        model.status = nil
    }

    /// The session's agent is too old to take messages from the call: said
    /// where the words go whenever no turn is shown (`VoiceCallModel.outdated`),
    /// and to VoiceOver once. nil when it no longer is.
    func agentOutdated(says: String, button: String, reporter: ReportedStatus.Reporter) {
        let outdated = VoiceCallModel.Outdated(says: says, button: button, reporter: reporter)
        guard model.outdated != outdated else { return }
        model.outdated = outdated
        announce(says, priority: .high)
    }

    func agentCurrent() {
        model.outdated = nil
    }

    /// The call couldn't go on: why, where the words go, as there is no more
    /// to say.
    func failed(_ message: String, used: String? = nil) {
        model.used = used
        model.closeHistory()
        model.status = nil
        model.failure = message
        announce("The call ended. \(message)", priority: .high)
        // Out of the call button, if it was hidden there, to say why.
        comeOut()
        place()
    }

    /// Hung up: the card stays `overFor` to say what the call used, longer
    /// while the pointer is on it, then closes itself. Hidden in the call
    /// button, it closes there, as it would with nothing to say.
    func over(used: String) {
        guard !hidden, !inButton else { return close() }
        model.status = nil
        model.activity = nil
        model.used = used
        closeOnceRead(after: Self.overFor)
    }
    private static let overFor: TimeInterval = 5

    private func closeOnceRead(after wait: TimeInterval) {
        // Holds the card: its call has let go of it by then.
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [self] in
            // Closed meanwhile, by its button or another card.
            guard panel != nil else { return }
            if pointerOnCard() { closeOnceRead(after: 1) } else { close() }
        }
    }

    /// A callback ringing: the same card, saying who is calling and about
    /// what, with Decline and Accept (`VoiceCallback`). The incoming call
    /// was a window of its own at the top of the screen, and the card
    /// appeared somewhere else on Accept (2026-12-11): now Accept turns
    /// this card into the call, in place.
    func incoming(session: String, headline: String, detail: String) {
        model.caller = .init(session: session, headline: headline, detail: detail)
        model.phase = .incoming
        announce("Incoming call from \(session). \(headline)", priority: .high)
    }
    /// Unanswered: the card stays, with Close and Call Back.
    func missed() {
        model.phase = .missed
        announce("Missed call from \(model.caller?.session ?? "a session")", priority: .medium)
    }
    /// Answered, or called back: the card becomes the call.
    func connect() { model.phase = .call }
    /// Another session's callback during this call, or nil once it is
    /// dealt with: the label says who is calling, with Later and End &
    /// Answer beside it.
    func waiting(_ call: VoiceCallModel.Waiting?) {
        if let call, call != model.waiting {
            announce("\(call.session) is calling. \(call.headline)", priority: .medium)
        }
        model.waiting = call
        // A hidden card comes out to show who is calling, and stays out.
        if call != nil { comeOut() }
        place()
        // The call button's tooltip: it can't hide the card now.
        NotificationCenter.default.post(name: VoiceCallNotice.changed, object: nil)
    }

    /// What a person who can't see the card would miss: said once, as VoiceOver
    /// has it. Not the words of the call, which the voice says aloud.
    private func announce(_ text: String, priority: NSAccessibilityPriorityLevel) {
        NSAccessibility.post(element: host ?? NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: priority.rawValue])
    }

    /// The label says what the call is doing for a moment, in place of its
    /// state: a tool of the voice's at work, such as sending to Claude Code
    /// or searching the call. It used to be a note under the
    /// captions with the whole message, and the card jumped taller with
    /// each send (2026-12-11).
    func activity(_ activity: VoiceCallModel.Activity) {
        activityToken += 1
        activityShownAt = Date()
        model.activity = activity
    }

    /// This call is being recorded (Debug's Record This Call), or no longer:
    /// a red dot in the row for as long as it lasts, and the label says so
    /// where it would say Listening. Announced once each way.
    func recording(_ on: Bool) {
        guard on != model.recording else { return }
        model.recording = on
        announce(on ? "Recording this call" : "Recording stopped", priority: .medium)
    }

    /// The call's language on the row's circle (`VoiceText.languageBadge`):
    /// what it says, the language's full name for its tooltip and
    /// VoiceOver, and whether the call is on its way to it (a language
    /// chosen and not taken yet), which it shows from the moment it is
    /// chosen, so the control never goes back and forth.
    func language(badge: String, name: String, switching: Bool) {
        let language = VoiceCallModel.Language(badge: badge, name: name, switching: switching)
        if model.language != language { model.language = language }
    }

    /// A right-click or a Control-click on the card, not on its pull-down,
    /// which opens its own: the same menu, at the pointer. A convenience
    /// for a hand that reaches for it there, as the mic's hidden menu was
    /// (2026-12-12); the pull-down is the way to it that can be seen.
    private func contextMenu(_ event: NSEvent) -> Bool {
        guard let host, model.phase == .call, model.language != nil, !model.docked else { return false }
        let local = host.convert(event.locationInWindow, from: nil)
        guard host.bounds.insetBy(dx: CardHostingView.margin, dy: CardHostingView.margin).contains(local),
              !(host.hitTest(event.locationInWindow) is CardPullDownView),
              let menu = callMenu?() else { return false }
        NSMenu.popUpContextMenu(menu, with: event, for: host)
        return true
    }

    /// Back to the state, once it has been up long enough to read.
    func activityDone() {
        let token = activityToken
        let wait = max(0, Self.activityAtLeast - Date().timeIntervalSince(activityShownAt))
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, self.activityToken == token else { return }
            self.model.activity = nil
        }
    }
    private var activityToken = 0
    private var activityShownAt = Date.distantPast
    private static let activityAtLeast: TimeInterval = 1.2

    func close() {
        Self.slot.closed(self)
        ticker?.invalidate()
        ticker = nil
        resize = nil
        dragFrom = nil
        magnet.stop()
        heightMagnet.stop()
        glide.stop()
        model.held = false
        if setCursor {
            NSCursor.arrow.set()
            setCursor = false
        }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        if inButton {
            inButton = false
            panel?.orderOut(nil)
        }
        model.shown = false
        let panel = self.panel
        self.panel = nil
        self.host = nil
        if let panel { Self.closing.append(panel) }
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.closing + 0.05) {
            panel?.orderOut(nil)
            panel?.contentView = nil
            Self.closing.removeAll { $0 === panel }
        }
    }
}

/// A window moved to a point over a time, along a timing curve, a frame at
/// a time, and always ending exactly there. Only while it moves: nothing
/// runs at rest. A new move takes over from one under way.
@MainActor
private final class WindowGlide {
    private var timer: Timer?
    private weak var window: NSWindow?
    private var from = NSPoint.zero
    private var to = NSPoint.zero
    private var began: CFTimeInterval = 0
    private var duration: TimeInterval = 0
    private var curve = (0.0, 0.0, 1.0, 1.0)
    private var done: (() -> Void)?

    func run(_ window: NSWindow, to end: NSPoint, duration: TimeInterval,
             curve: (Double, Double, Double, Double), done: @escaping () -> Void) {
        timer?.invalidate()
        self.window = window
        from = window.frame.origin
        to = end
        began = CACurrentMediaTime()
        self.duration = duration
        self.curve = curve
        self.done = done
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.step() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Taken over by the person: where the window is now, it stays, and
    /// what was to happen at the end doesn't.
    func stop() {
        timer?.invalidate()
        timer = nil
        done = nil
    }

    private func step() {
        guard let window else {
            timer?.invalidate()
            timer = nil
            return
        }
        let t = min(1, (CACurrentMediaTime() - began) / duration)
        let p = Self.ease(t, curve)
        window.setFrameOrigin(NSPoint(x: from.x + (to.x - from.x) * p, y: from.y + (to.y - from.y) * p))
        guard t >= 1 else { return }
        timer?.invalidate()
        timer = nil
        let done = self.done
        self.done = nil
        done?()
    }

    /// The cubic Bézier curve through (0, 0), the two control points and
    /// (1, 1), as `CAMediaTimingFunction` has it: its height at `x`.
    private static func ease(_ x: Double, _ c: (Double, Double, Double, Double)) -> Double {
        if x <= 0 { return 0 }
        if x >= 1 { return 1 }
        func bezier(_ t: Double, _ a: Double, _ b: Double) -> Double {
            3 * (1 - t) * (1 - t) * t * a + 3 * (1 - t) * t * t * b + t * t * t
        }
        // The curve's t for this x, by halving: x grows with t.
        var low = 0.0, high = 1.0, t = x
        for _ in 0..<24 {
            t = (low + high) / 2
            if bezier(t, c.0, c.2) < x { low = t } else { high = t }
        }
        return bezier(t, c.1, c.3)
    }
}

/// What the card snaps to as it is dragged: its places on the screen, and
/// the sizes an edge stops at. Caught when it comes within a stop's reach
/// slowly, so a card thrown across the screen passes through; let go once
/// it is `slack` further away than that, so it never flickers between the
/// two at the edge of the reach. Caught or let go, it is pulled across in
/// a few frames, not jumped (`pull`). Command held, nothing catches.
/// Runs a clock only while something is held (`start`, `stop`): the pull
/// goes on, and a pointer coming to rest near a stop is caught, with no
/// events to say so.
@MainActor
private final class Magnet {
    struct Stop {
        var at: NSPoint
        /// How near it catches.
        var reach: CGFloat
        /// Caught however fast: a stop that is a zone, as below the history's
        /// fewest rows, where it closes.
        var always = false
    }

    /// The stop it is held at, by its place in the last list of stops.
    private(set) var caught: Int?
    /// Where it was last shown, and where the pointer put it then, if it
    /// has been this hold.
    private var shown: NSPoint?
    private var lastFree = NSPoint.zero
    /// The stops it was taken from, which don't catch it until it has
    /// been out of their reach: a card picked up from its place moves
    /// with the pointer from the first point, not after a tug.
    private var leaving: Set<Int> = []
    private var samples: [(time: CFTimeInterval, at: NSPoint)] = []
    private var last: CFTimeInterval = 0
    private var timer: Timer?
    private var tick: (@MainActor () -> Void)?

    /// Faster than this, in points a second, it passes stops by: a person
    /// aiming at a place slows down there, and a card being thrown across
    /// the screen is not aimed at the places on its way.
    static let catchSpeed: CGFloat = 1400
    /// How quickly a pull closes the distance: about 95% in 0.15 s.
    private static let pullTime: CFTimeInterval = 0.05

    /// Held: a clock ticking `tick` until `stop`.
    func start(_ tick: @escaping @MainActor () -> Void) {
        stop()
        last = CACurrentMediaTime()
        self.tick = tick
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick?() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Let go: the clock stops, and the next hold starts uncaught.
    func stop() {
        timer?.invalidate()
        timer = nil
        tick = nil
        caught = nil
        shown = nil
        leaving = []
        samples = []
    }

    /// How fast the dragged thing has moved over the last moment.
    private var speed: CGFloat {
        guard let first = samples.first, let latest = samples.last, latest.time - first.time > 0.01 else { return 0 }
        return hypot(latest.at.x - first.at.x, latest.at.y - first.at.y) / CGFloat(latest.time - first.time)
    }

    /// Where to show something the pointer puts at `free`, among `stops`.
    func pull(_ free: NSPoint, to stops: [Stop], slack: CGFloat, off: Bool, still: Bool) -> NSPoint {
        let now = CACurrentMediaTime()
        samples.append((now, free))
        samples.removeAll { now - $0.time > 0.08 }
        if shown == nil {
            leaving = Set(stops.indices.filter { Self.distance(free, stops[$0].at) <= stops[$0].reach })
        }
        leaving = leaving.filter { $0 < stops.count && Self.distance(free, stops[$0].at) <= stops[$0].reach }
        if let index = caught {
            if off || index >= stops.count || Self.distance(free, stops[index].at) > stops[index].reach + slack {
                caught = nil
            }
        }
        if caught == nil, !off {
            let fast = speed > Self.catchSpeed
            caught = stops.indices
                .filter { !leaving.contains($0) && Self.distance(free, stops[$0].at) <= stops[$0].reach && (stops[$0].always || !fast) }
                .min { Self.distance(free, stops[$0].at) < Self.distance(free, stops[$1].at) }
        }
        let step = still ? 1 : CGFloat(1 - exp(-(now - last) / Self.pullTime))
        last = now
        var next = shown ?? free
        let wasFree = shown == nil ? free : lastFree
        lastFree = free
        if let caught {
            // Onto the stop, whatever the pointer does inside its reach.
            let at = stops[caught].at
            next.x += (at.x - next.x) * step
            next.y += (at.y - next.y) * step
            if Self.distance(next, at) < 0.25 { next = at }
        } else {
            // Back under the pointer: what is left of the way there closes,
            // and the pointer's own moves are followed as they come.
            next.x = free.x + (next.x - wasFree.x) * (1 - step)
            next.y = free.y + (next.y - wasFree.y) * (1 - step)
            if Self.distance(next, free) < 0.25 { next = free }
        }
        shown = next
        return next
    }

    /// Let go at `free`: the stop it is held at, or one it is within reach
    /// of however fast it came.
    func landing(_ free: NSPoint, among stops: [Stop], off: Bool) -> Int? {
        guard !off else { return nil }
        if let caught, caught < stops.count { return caught }
        return stops.indices
            .filter { Self.distance(free, stops[$0].at) <= stops[$0].reach }
            .min { Self.distance(free, stops[$0].at) < Self.distance(free, stops[$1].at) }
    }

    static func distance(_ a: NSPoint, _ b: NSPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }
}

/// The card's window. AppKit keeps a window's top below the menu bar
/// (`constrainFrameRect`), and this window's top is the clear margin above
/// the card (`CardHostingView.margin`), so the card itself stopped 40pt
/// short of the menu bar when dragged up (measured 2026-12-11: a panel put
/// 40pt above the visible frame came back to it). Where the card may go is
/// `VoiceCallCard.drag`'s to say: the card's top at the menu bar at most.
@available(macOS 26.0, *)
private final class CardPanel: NSPanel {
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// A scroll over the card, before the view under the pointer has it:
    /// true when it is the card's (`VoiceCallCard.scrolled`).
    var onScroll: ((NSEvent) -> Bool)?
    /// A right-click or a Control-click on the card: true when the card
    /// opened its menu for it (`VoiceCallCard.contextMenu`).
    var onContextMenu: ((NSEvent) -> Bool)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, onScroll?(event) == true { return }
        if event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)),
           onContextMenu?(event) == true { return }
        super.sendEvent(event)
    }
}

/// The meter's levels, 0...1. Only `VoiceMeter` reads them, so a level
/// moving 30 times a second draws the meter and nothing else.
@available(macOS 26.0, *)
@MainActor
@Observable
final class VoiceLevels {
    private(set) var mic: CGFloat = 0
    private(set) var voice: CGFloat = 0

    /// A level that is the same as it was is not a change.
    func set(mic: CGFloat, voice: CGFloat) {
        if mic != self.mic { self.mic = mic }
        if voice != self.voice { self.voice = voice }
    }
}

/// The card's state, for the view.
@available(macOS 26.0, *)
@MainActor
@Observable
final class VoiceCallModel {
    var title = ""
    /// The session's agent, read where the hint is drawn (`VoiceCall.wakeAgent`):
    /// the wake phrase is its name in a Pi, Codex, OpenCode or Gemini CLI session
    /// (`VoiceText.wakeCall`), and Claude's once it is gone.
    @ObservationIgnored var agent: () -> String? = { nil }
    var state: VoiceCall.State = .starting
    var shown = false
    /// In the row's label in place of the state (`VoiceCallCard.status`).
    var status: Status?
    /// Hearing has stopped: in the label over `status` and the state
    /// (`VoiceCallCard.hearing`).
    var hearing: Status?
    /// What clicking the label does while `status` shows, if anything.
    @ObservationIgnored var statusClick: (() -> Void)?
    struct Status: Equatable {
        var text: String
        var detail: String?
        /// Goes by itself after a while, rather than with the state.
        var timed: Bool
    }
    /// Why the call couldn't go on, shown where the words go.
    var failure: String?
    /// What the call used, once it is over (`VoiceText.usedLine`).
    var used: String?
    /// The meter's two levels, in an observable of their own: they change 30
    /// times a second, and a card that read them itself was drawn again
    /// from the top each time.
    let levels = VoiceLevels()
    /// Nothing said for a while and nobody talking: the row's label comes
    /// forward, as the card is about listening (`settle`).
    var quiet = false
    /// The last word, change of state or loud moment. Not read by a view.
    @ObservationIgnored var lastActivity = Date()
    /// Counted up to make the card pulse once (`hintPaused`).
    var pulse = 0
    /// Shrinking into the call button, or out of it.
    var docked = false
    /// The microphone muted, in any state: the mic lit
    /// (`VoiceCallCard.show(state:muted:)`).
    var muted = false
    /// Paused: the voice held, play on the card's second button.
    var paused: Bool { state == .paused }
    /// Paused with a session update waiting, told on the resume: the
    /// card's dot (`VoiceCall.newsWaiting`).
    var newsWaiting = false
    /// Paused, muted, or neither (not `quiet`, which is the label coming
    /// forward after a while of nothing said).
    var quietLook: VoiceText.Quiet? { VoiceText.quietLook(muted: muted, paused: paused) }
    /// Shown in the label in place of the state while it lasts.
    var activity: Activity?
    /// The call is being recorded (`VoiceCallCard.recording`).
    var recording = false
    /// The call's language, on the row's pull-down (`VoiceCallCard.language`).
    var language: Language?
    struct Language: Equatable {
        /// What the circle says: "EN", "NL", "YUE" (`VoiceText.languageBadge`).
        var badge: String
        /// "Dutch (Netherlands)": its tooltip, and its value to VoiceOver.
        var name: String
        /// Chosen, and taken by the call at the next pause.
        var switching: Bool
    }

    /// The session's agent is a version too old to take messages from the
    /// call (`VoiceCall.checkAgentVersion`): said where the words go while
    /// no turn is shown, with a button that opens the update popover.
    var outdated: Outdated?

    /// The voice's one-time offer on this card, "Get the better voice"
    /// (`VoiceSetupLook.offersDownload`): decided as the card opens, and
    /// closed by its Download or Not Now. Shown where the words go while no
    /// turn is (`VoiceSetupCardLine`).
    var voiceOfferOpen = false
    /// Download was pressed on this card's offer: if the download stops,
    /// the card says why, as this person is waiting for it.
    var voiceOfferTaken = false
    struct Outdated: Equatable {
        /// "Pi 0.82.1 can't take messages from a call."
        var says: String
        /// "Update Pi".
        var button: String
        var reporter: ReportedStatus.Reporter
    }

    /// Each of the voice's tools that takes a moment, while it runs. Hanging
    /// up, a pause and a callback have their own status.
    enum Activity: Equatable {
        case sending, drafting, checking, reading, searching
        var label: String {
            switch self {
            case .sending: "Sending to the agent"
            case .drafting: "Typing for the agent"
            case .checking: "Checking on the agent"
            case .reading: "Reading the session"
            case .searching: "Searching this call"
            }
        }
        var symbol: String {
            switch self {
            case .sending: "paperplane.fill"
            case .drafting: "keyboard"
            case .checking: "eye"
            case .reading: "text.bubble"
            case .searching: "magnifyingglass"
            }
        }
    }
    /// The conversation, oldest first, a turn a line; the last is shown
    /// (`VoiceCallCardView.transcript`), until it has gone (`leftLine`).
    var lines: [Line] = []
    /// The turn that has gone away after its time (`settleTurn`). It stays in
    /// `lines`; the card only stops showing it, so a turn that comes next
    /// needs no resetting and can't flash.
    var leftLine: Int?
    /// The turn being shown, if it has not left.
    var shownLines: [Line] { lines.suffix(1).filter { $0.id != leftLine } }
    /// What the words area draws: the turn shown, and under it the user's
    /// words that came over it. Words held (`heldWords`) go under the voice's
    /// reply, or alone when nothing is shown, never in the reply's place:
    /// a "yeah" that took the reply's place had it come in again when the
    /// voice carried on (2026-12-12). Once decided they stay where they
    /// are, now the user's turn, under the reply they came over
    /// (`underReply`), until another turn comes or theirs leaves.
    var shownTurn: (line: Line, under: Line?)? {
        let live = shownLines.first
        // Under the user's own turn too: words said while the mind thinks
        // (the reply is held for them) are shown as at once as any.
        if let heldWords { return live.map { ($0, heldWords) } ?? (heldWords, nil) }
        if let live, live.who == .you, let pair = underReply, pair.you == live.id,
           lines.count >= 2, lines[lines.count - 2].id == pair.reply {
            return (lines[lines.count - 2], live)
        }
        return live.map { ($0, nil) }
    }
    /// The user's words heard over the voice while the call hasn't decided
    /// whether they are the user's turn (echo, a backchannel, a guess that
    /// waits for its final): shown at once, greyer than a turn, so the
    /// person sees they were heard (the owner, 2026-12-16: snappy, and the
    /// speaker in control). Decided theirs, they become their turn in place
    /// (`youSaid`); not, they go (`dropHeld`). Only what the card shows: the
    /// call decides as it did.
    private(set) var heldWords: Line?
    private var heldWordsAt: Date?
    /// How long held words stay with nothing new heard: the call decides
    /// within a second or two, and a turn's end drops them anyway; this is
    /// the net under a path that forgets to.
    static let heldLasts: TimeInterval = 5
    /// The reply the user's turn came over as held words, and that turn,
    /// shown together (`shownTurn`).
    private var underReply: (reply: Int, you: Int)?
    /// The turns before `lines`, oldest first, for the history: each as its
    /// words in one string, not their word-by-word timing, so an old turn
    /// costs what its text does. With `lines`, at most `historyLimit`.
    private(set) var earlier: [PastTurn] = []
    static let historyLimit = 200
    struct PastTurn: Identifiable, Equatable {
        let id: Int
        let who: Line.Who
        let text: String
    }

    // MARK: The history

    /// Scrolled up over the card, it grows upwards into the call's earlier
    /// turns, over the turn being spoken (`History`).
    /// Asked for after the first call (2026-12-11): the owner scrolled up
    /// on the card to reread what the voice had said, and nothing happened.
    private(set) var historyOpen = false
    /// How tall the history's words may be: `historyRows`, or the whole
    /// rows the screen has room for above the card (`VoiceCallCard.scrolled`).
    private(set) var historyMax: CGFloat = 0
    /// How many rows the history opens to: nine, or as many as its top
    /// edge was dragged to (`VoiceCallCard.resized`), remembered between
    /// calls. Fewer only where the screen has no room for them.
    @ObservationIgnored var historyRows = VoiceCallModel.standardRows
    static let standardRows = 9
    /// How tall the history's turns are together, as laid out, for how far
    /// its top edge can be dragged: no further than there are turns.
    @ObservationIgnored var historyContentHeight: CGFloat = 0
    /// How wide the card is: the standard width, or as wide as a side was
    /// dragged to, remembered between calls (`VoiceCallCard.resized`).
    var width: CGFloat = VoiceCallCardView.width
    /// The side of the card that stays as its width changes: the one an
    /// edge wasn't dragged or double-clicked from, or on a place it was
    /// snapped to, that place's side, its middle for one in the middle
    /// (`VoiceCallCard.Place`). The card is drawn against that side of the
    /// window, so a frame where the window has its new width and the card
    /// not yet doesn't move it, and the window keeps that side as it takes
    /// the card's size (`VoiceCallCard.resize(to:)`).
    var pin = Pin.left
    enum Pin { case left, right, middle }
    /// An edge or the card is held: the history follows the pointer without
    /// animating, and doesn't close by itself. Not read by a view.
    @ObservationIgnored var held = false
    /// When the card or an edge was let go: the pointer may have left the
    /// card while it was held, and the history's two seconds start here.
    @ObservationIgnored var heldUntil = Date.distantPast
    /// How the history's next change of height moves, once, in place of
    /// the flow of new rows: an edge let go settling on a whole row, or the
    /// card put back to its standard size (`History.grow`).
    @ObservationIgnored var nextHistoryMotion: Animation?
    /// How long a top edge let go takes to settle on a row, and the card
    /// to go back to its standard size. Under the window's wait before it
    /// shrinks (`Motion.opening`), so the card is never cut off on the way.
    static let settle = Animation.smooth(duration: 0.24)
    /// Where the history is scrolled to, and where the pointer is, for its
    /// closing by itself (`settleHistory`). Not read by a view.
    @ObservationIgnored var historyAtBottom = true
    @ObservationIgnored var pointerOver = false
    /// Where the pointer really is, asked while the history is open
    /// (`VoiceCallCard.pointerOnCard`).
    @ObservationIgnored var pointerOnCard: (() -> Bool)?
    @ObservationIgnored private var pointerLeft = Date.distantPast
    @ObservationIgnored private var historyOpenedAt = Date.distantPast
    /// When the card was last dragged: the click that ends a drag doesn't
    /// close the history.
    @ObservationIgnored var draggedAt = Date.distantPast
    /// How long the pointer is off the card, the history at its bottom,
    /// before it closes.
    static let historyCloses: TimeInterval = 2

    /// Whether there is anything above what the card shows: a turn before
    /// this one, or the start of a turn too long for its three rows. Only
    /// in a call going on: ringing, missed, failed or ended there is none.
    /// Paused, there is.
    var hasHistory: Bool {
        guard phase == .call, failure == nil, state != .ended, state != .ringing, !docked else { return false }
        let live = shownLines.first
        if !earlier.isEmpty || lines.count > (live == nil ? 0 : 1) { return true }
        guard let live, let rows = turnRows, rows.ids.contains(live.id) else { return false }
        return rows.rows > 3
    }

    /// A scroll over the card, before anything in it sees it: true when it
    /// is the card's, not the history's to scroll. Upwards, and not the
    /// coasting of a flick that began somewhere else, it opens the history,
    /// up to `room` high (`historyRows` when nil). The rest of that scroll,
    /// its coasting included, is the card's too: it went on into the
    /// history as it appeared, which slid the turn down and back while the
    /// card grew (measured in the harness). The next scroll reads back.
    func scrolled(_ event: NSEvent, room: CGFloat?) -> Bool {
        if historyOpen {
            guard openingScroll else { return false }
            let next = event.phase.contains(.began) || event.phase.contains(.mayBegin)
            // A wheel's clicks have no phases: the opening's time is theirs.
            let wheel = event.phase.isEmpty && event.momentumPhase.isEmpty
            if next || (wheel && Date().timeIntervalSince(historyOpenedAt) > 0.4) {
                openingScroll = false
                return false
            }
            if event.momentumPhase.contains(.ended) { openingScroll = false }
            return true
        }
        guard event.momentumPhase.isEmpty, event.scrollingDeltaY > 0,
              event.scrollingDeltaY >= abs(event.scrollingDeltaX), openHistory(room: room) else { return false }
        openingScroll = !event.phase.contains(.ended)
        return true
    }
    @ObservationIgnored private var openingScroll = false

    @discardableResult
    func openHistory(room: CGFloat? = nil) -> Bool {
        guard !historyOpen, hasHistory else { return false }
        // Whole rows: nine, three times the card's, or as many as its top
        // edge was dragged to (`historyRows`), or as many as there is
        // room for. A row cut short by the card's top edge looked broken,
        // even under the fade.
        let row = CaptionLine.lineHeight + CaptionLine.spacing
        let rows = min(CGFloat(historyRows), ((room ?? .infinity) + CaptionLine.spacing) / row).rounded(.down)
        // Less than a row more than the card shows is not worth opening.
        guard rows >= 4 else { return false }
        historyMax = Self.historyHeight(rows: Int(rows))
        historyAtBottom = true
        historyOpenedAt = Date()
        historyOpen = true
        historyShown = true
        return true
    }

    static func historyHeight(rows: Int) -> CGFloat {
        CGFloat(rows) * CaptionLine.lineHeight + CGFloat(rows - 1) * CaptionLine.spacing
    }

    /// The history's top edge dragged: as tall as `height`, which follows
    /// the pointer, between whole rows and below the fewest
    /// (`VoiceCallCard.resized`). Its rows are what it settles on.
    func dragHistory(to height: CGFloat) {
        guard historyOpen, height != historyMax else { return }
        historyMax = height
    }

    /// The history at `rows` whole rows: an edge let go, the card moved
    /// where there is less room or more, or put back to its standard size.
    /// `remember` keeps them for the next time it opens.
    func setHistory(rows: Int, remember: Bool, motion: Animation? = nil) {
        guard historyOpen else { return }
        if remember { historyRows = rows }
        let height = Self.historyHeight(rows: rows)
        guard height != historyMax else { return }
        nextHistoryMotion = motion
        historyMax = height
    }

    /// The history is in the card: open, or on its way closed.
    private(set) var historyShown = false
    /// The card has shrunk back to its size: the words at rest again.
    func historyClosed() {
        if !historyOpen { historyShown = false }
    }

    /// Back to the card at rest, with the same motion it opened with. A
    /// turn's time to go away starts again from here (`settleTurn`).
    func closeHistory() {
        guard historyOpen else { return }
        historyOpen = false
    }

    /// The pointer came onto the card or left it.
    func pointer(over: Bool) {
        pointerOver = over
        if !over { pointerLeft = Date() }
    }

    /// The history closes by itself once it is back at its bottom and the
    /// pointer has been off the card a moment. Scrolled up, it stays: the
    /// person is reading.
    private func settleHistory(now: Date) {
        guard historyOpen, !held else { return }
        // Hover alone missed the pointer leaving: the window shrinking
        // from under a still pointer, the screen locking, a Space changing.
        // Held, the history never closed and the turn never left.
        if pointerOver, let onCard = pointerOnCard, !onCard() { pointer(over: false) }
        guard historyAtBottom, !pointerOver else { return }
        // Just outside the card, on its edge, about to drag it taller: hover
        // said the pointer left, but it is still the card's.
        if let onCard = pointerOnCard, onCard() { return }
        if now.timeIntervalSince(max(pointerLeft, historyOpenedAt, heldUntil)) >= Self.historyCloses { closeHistory() }
    }

    /// How many rows the shown turn fills, as the view laid it out, for how
    /// long it stays (`settleTurn`). Not read by a view.
    /// The rows the turn on screen fills, and the lines it shows: the
    /// user's turn under a reply counts there too (review of e6488691),
    /// so a long one stays `longTurnStays`.
    @ObservationIgnored var turnRows: (ids: [Int], rows: Int)?
    /// When the turn was found to be over, to count from.
    @ObservationIgnored private var overSince: (id: Int, at: Date)?
    var onClose: (() -> Void)?
    var onPause: (() -> Void)?
    var onMute: (() -> Void)?
    @ObservationIgnored var callMenu: (() -> NSMenu?)?
    var onSwitch: (() -> Void)?
    var onLater: (() -> Void)?
    var onAccept: (() -> Void)?
    var onCallBack: (() -> Void)?
    var onDismiss: (() -> Void)?
    /// What the card is: a call, a callback ringing, or one missed.
    enum Phase: Equatable { case call, incoming, missed }
    var phase: Phase = .call
    /// Who is calling, ringing or missed.
    var caller: Caller?
    struct Caller: Equatable {
        var session: String
        var headline: String
        var detail: String
    }
    /// A call waiting: who, and what happened.
    var waiting: Waiting?
    struct Waiting: Equatable {
        var session: String
        var headline: String
    }
    var onDrag: ((CGSize) -> Void)?
    var onDragEnded: (() -> Void)?

    struct Word: Identifiable, Equatable {
        let id: Int
        var text: String
        let appeared: Date
        /// A word speech recognition changed its mind about, in a place
        /// already shown: it swaps quietly instead of coming in (`BlurIn`).
        var revised = false
    }

    struct Line: Identifiable, Equatable {
        enum Who { case you, claude }
        let id: Int
        let who: Who
        var words: [Word]
        var final: Bool
        /// The user's words heard over the voice and not yet decided
        /// (`VoiceCallModel.heldWords`): shown greyer than their turns.
        var held = false
    }

    private var nextID = 0

    /// What the user is saying, so far or in all.
    func youSaid(_ text: String, final: Bool) {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return }
        lastActivity = Date()
        if let last = lines.last, last.who == .you, !last.final {
            // Written only when it changed: a write is a change to the views
            // that read `lines`, equal or not.
            let updated = merged(last.words, words)
            if updated != last.words { lines[lines.count - 1].words = updated }
            if final != last.final { lines[lines.count - 1].final = final }
            dropHeld()
        } else if let pending = heldWords {
            // Held words decided the user's: the same line, its words where
            // they were, now a turn, under the reply they came over.
            let reply = shownLines.first.flatMap { $0.who == .claude ? $0.id : nil }
            if let last = lines.last, !last.final { lines[lines.count - 1].final = true }
            var line = pending
            line.held = false
            line.words = merged(pending.words, words)
            line.final = final
            heldWords = nil
            heldWordsAt = nil
            underReply = reply.map { ($0, line.id) }
            lines.append(line)
            trimLines()
        } else {
            append(.you, words, final: final)
        }
    }

    /// Words heard over the voice, not yet decided (`heldWords`).
    func youHeld(_ text: String) {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        // A guess taken back to nothing, or only echo left of it: nothing
        // is held now.
        guard !words.isEmpty else { return dropHeld() }
        // The user's turn already on the card: their words are there.
        if let last = lines.last, last.who == .you, !last.final { return }
        lastActivity = Date()
        heldWordsAt = Date()
        if var line = heldWords {
            let updated = merged(line.words, words)
            if updated != line.words {
                line.words = updated
                heldWords = line
            }
            return
        }
        // At once, under the reply: no lead for a turn sliding away.
        let now = Date()
        let times = VoiceText.pacedWords(words.count, after: nil, now: now, from: now)
        nextID += 1
        let id = nextID
        heldWords = Line(id: id, who: .you, words: words.enumerated().map { index, word in
            nextID += 1
            return Word(id: nextID, text: word, appeared: times[index])
        }, final: false, held: true)
    }

    /// Held words not the user's after all, or the call no longer hearing.
    func dropHeld() {
        if heldWords != nil { heldWords = nil }
        heldWordsAt = nil
    }

    /// What Claude has said of its reply so far.
    func claudeSaid(_ text: String) {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return }
        if let last = lines.last, last.who == .claude, !last.final {
            // Only ever grows: a stop or a pause reads as nothing played.
            guard words.count >= last.words.count else { return }
            if words.count > last.words.count { lastActivity = Date() }
            let updated = merged(last.words, words)
            if updated != last.words { lines[lines.count - 1].words = updated }
        } else {
            append(.claude, words, final: false)
        }
    }

    /// The reply is over: the next words start a line of their own.
    func endClaudeLine() {
        guard let last = lines.last, last.who == .claude else { return }
        lines[lines.count - 1].final = true
    }

    // MARK: Settling

    /// How long nothing has been said, and nobody talking, before the row's
    /// label comes forward.
    static let quietAfter: TimeInterval = 6
    /// How long a finished turn stays before it goes: a turn of up to two
    /// rows, and a longer one, which takes longer to read.
    static let turnStays: TimeInterval = 4
    static let longTurnStays: TimeInterval = 6
    static let shortTurnRows = 2

    /// Called 30 times a second (`VoiceCallCard.tick`): the state that comes
    /// of time passing.
    func settle(now: Date = Date()) {
        let quiet = state == .paused
            || (state == .listening && now.timeIntervalSince(lastActivity) > Self.quietAfter)
        if quiet != self.quiet { self.quiet = quiet }
        if let heldWordsAt, now.timeIntervalSince(heldWordsAt) > Self.heldLasts { dropHeld() }
        settleHistory(now: now)
        settleTurn(now: now)
    }

    /// A finished turn goes away a few seconds after it is over, the way an
    /// older turn goes when a new one comes, and the words area stays empty
    /// until the next turn. It used to stay and dim to 32% (2026-12-11).
    ///
    /// Over means: the voice has finished it (or the user's has been heard
    /// to its end), and the call is back to listening or paused, so not
    /// while it thinks or speaks. Counted from its last word landing. Only
    /// a turn in the call goes: a failure's text and what a ringing or missed
    /// call says are not turns, and a call waiting is in the label. Not
    /// while the history is open, where the turn is the newest; once it
    /// closes, the turn's time starts again.
    func settleTurn(now: Date) {
        guard phase == .call, failure == nil, !historyOpen, state == .listening || state == .paused,
              let last = lines.last, last.final else {
            overSince = nil
            return
        }
        guard leftLine != last.id else { return }
        let landed = last.words.map(\.appeared).max() ?? now
        if overSince?.id != last.id { overSince = (last.id, max(now, landed)) }
        guard let since = overSince?.at else { return }
        let rows = turnRows?.ids.contains(last.id) == true ? turnRows?.rows ?? 0 : 0
        let stays = rows > Self.shortTurnRows ? Self.longTurnStays : Self.turnStays
        if now.timeIntervalSince(since) >= stays { leftLine = last.id }
    }

    private func append(_ who: Line.Who, _ words: [String], final: Bool) {
        // A line of Claude's still open ends with the user's next words.
        if let last = lines.last, !last.final { lines[lines.count - 1].final = true }
        let now = Date()
        // After another turn, a moment for it to slide away first.
        let times = VoiceText.pacedWords(words.count, after: nil, now: now,
                                         from: lines.isEmpty ? now : now.addingTimeInterval(Self.turnLead))
        nextID += 1
        let line = Line(id: nextID, who: who, words: words.enumerated().map { index, word in
            nextID += 1
            return Word(id: nextID, text: word, appeared: times[index])
        }, final: final)
        lines.append(line)
        trimLines()
    }

    private func trimLines() {
        if lines.count > 6 {
            // An older turn keeps only its text, for the history.
            let gone = lines.prefix(lines.count - 6)
            earlier += gone.map { PastTurn(id: $0.id, who: $0.who, text: $0.words.map(\.text).joined(separator: " ")) }
            if earlier.count > Self.historyLimit - 6 { earlier.removeFirst(earlier.count - (Self.historyLimit - 6)) }
            lines.removeFirst(lines.count - 6)
        }
    }

    /// The new words against those shown, so that only what is really new
    /// comes in and the rest stays exactly where it is.
    ///
    /// Speech recognition revises its guess as it hears more: a word's
    /// capital or full stop changes, a word is put in or taken out early in
    /// the sentence. Matched by place alone (until 2026-12-11), one word put
    /// in early made every word after it new, and the whole sentence came in
    /// again. Now the words the old and new guesses share at their start
    /// and at their end are kept, compared without case or punctuation,
    /// and only the words between them change: those in a place already
    /// shown swap quietly, and only words past the end of what was shown
    /// come in (`VoiceText.mergeWords`, the rule, tested).
    private func merged(_ old: [Word], _ new: [String]) -> [Word] {
        let now = Date()
        let merge = VoiceText.mergeWords(old.map(\.text), new)
        let prefix = merge.kept, suffix = merge.keptAtEnd
        var result: [Word] = []
        for index in 0..<prefix {
            var word = old[index]
            word.text = new[index]
            result.append(word)
        }
        let changed = Array(new[prefix..<(new.count - suffix)])
        // In a place already shown, or put in before words that stay: a
        // revision, swapped now. Past the end of what was shown: new, and
        // paced after the words before them.
        let revised = merge.revised
        let times = VoiceText.pacedWords(revised.filter { !$0 }.count, after: old.map(\.appeared).max(), now: now)
        var next = 0
        for (offset, text) in changed.enumerated() {
            nextID += 1
            var appeared = now
            if !revised[offset] {
                appeared = times[next]
                next += 1
            }
            result.append(Word(id: nextID, text: text, appeared: appeared, revised: revised[offset]))
        }
        for index in (old.count - suffix)..<old.count {
            var word = old[index]
            word.text = new[new.count - (old.count - index)]
            result.append(word)
        }
        return result
    }

    /// How long a new turn waits for the last to slide away. How the words
    /// are paced (`VoiceText.pacedWords`) and matched (`sameWord`,
    /// `mergeWords`) is in `VoiceText`, tested.
    static let turnLead: TimeInterval = 0.12
}

// MARK: - The view

/// Reduce Motion as the card sees it: the system's, unless a harness forces
/// it (`EnvironmentValues.accessibilityReduceMotion` can only be read).
private struct ForcedReduceMotion: EnvironmentKey {
    static let defaultValue: Bool? = nil
}

extension EnvironmentValues {
    var cardReduceMotion: Bool? {
        get { self[ForcedReduceMotion.self] }
        set { self[ForcedReduceMotion.self] = newValue }
    }
    /// How far a paused card has stepped back: 0.72, and up to whole for
    /// a moment when talked to (`hintPaused`); 1 otherwise. Read by
    /// `CardDim`, on the card's words, glyph and label.
    var cardDim: Double {
        get { self[CardDimKey.self] }
        set { self[CardDimKey.self] = newValue }
    }
}

private struct CardDimKey: EnvironmentKey {
    static let defaultValue = 1.0
}

/// The paused card's step back, on what it is put on (`cardDim`): its
/// words, the glyph and the label. Not the row's buttons: the red pill
/// dimmed with the rest read as one that couldn't be pressed, and it can,
/// as can play, the mic and the language (review of 2026-12-13). It was
/// the whole card's opacity until then. Not the glass and its edge
/// either: at 72% the material let what is behind the card through
/// unblurred, and the card looked see-through (the owner, 2026-12-16).
private struct CardDim: ViewModifier {
    @Environment(\.cardDim) private var dim
    func body(content: Content) -> some View { content.opacity(dim) }
}

@propertyWrapper
private struct ReduceMotion: DynamicProperty {
    @Environment(\.accessibilityReduceMotion) private var system
    @Environment(\.cardReduceMotion) private var forced
    var wrappedValue: Bool { forced ?? system }
}

/// Words first, as Live Voicemail shows a message being left: what is being
/// said, large, one speaker's turn at a time, older lines sliding up under a
/// fade. Under it one row: what the call is doing, in one label, and the
/// buttons. The same two parts ringing, in a call and missed, so the card is
/// one size in every state. Picked from sketches 2026-12-11; before, a header
/// on top, four small lines of captions, and a slot underneath kept for a
/// note or a waiting call, mostly empty.
@available(macOS 26.0, *)
struct VoiceCallCardView: View {
    let model: VoiceCallModel
    @ReduceMotion private var reduceMotion
    /// Decline turning into the call's red button on Accept.
    @Namespace private var controls
    /// Ringing into the call: the card stays where it is, and what is in it
    /// changes, Decline gliding into the hang-up button.
    static let morph = Animation.smooth(duration: 0.5)

    /// Springs with no bounce, as the system's own moves are: the card
    /// coming and going, a status, a change of state.
    private static let settle = Animation.smooth(duration: 0.35)
    /// For the words as they come in: the turn sliding up as a line wraps.
    static let flow = Animation.smooth(duration: 0.5)
    /// What every change is with Reduce Motion on: a short fade, and nothing
    /// that moves (`moving`).
    static let fade = Animation.easeInOut(duration: 0.2)
    /// Small and quiet (2026-12-11: 520 wide with 19pt words was too much).
    /// The narrowest it is: a side dragged makes it wider (`model.width`,
    /// `VoiceCallCard.resized`), asked for after a call on 2026-12-12.
    static let width: CGFloat = 420
    static let radius: CGFloat = 18
    /// The row along the bottom: the status and the buttons.
    static let rowHeight: CGFloat = 30

    var body: some View {
        // Read here: the keyframe closure below isn't on the main actor.
        let shown = model.shown
        let paused = model.state == .paused
        let still = reduceMotion
        return styled
            // A new turn, and the words wrapping a row up, are movement: with
            // Reduce Motion the row appears with its first word and the
            // turns cross-fade (`turnOut`), nothing slides.
            .animation(reduceMotion ? nil : Self.flow, value: model.lines)
            .animation(reduceMotion ? nil : Self.flow, value: model.heldWords)
            .animation(moving(Self.flow), value: model.leftLine)
            .animation(moving(Self.settle), value: model.status)
            .animation(moving(Self.settle), value: model.hearing)
            .animation(moving(Self.settle), value: model.failure)
            .animation(moving(Self.settle), value: model.used)
            .animation(moving(Self.settle), value: model.state)
            .animation(moving(Self.settle), value: model.activity)
            .animation(moving(Self.settle), value: model.recording)
            .animation(moving(Self.settle), value: model.language)
            .animation(moving(Self.settle), value: model.waiting)
            .animation(moving(Self.morph), value: model.phase)
            .animation(moving(Self.settle), value: model.caller)
            // The label coming forward is slow and calm; going back is quick.
            .animation(model.quiet ? .smooth(duration: 1.0) : Self.flow, value: model.quiet)
            // Paused: the card's content steps back, not its glass or its
            // buttons (`CardDim`),
            // and comes forward for a moment when it is talked to
            // (`hintPaused`).
            .keyframeAnimator(initialValue: 0.0, trigger: model.pulse) { view, lift in
                view
                    .environment(\.cardDim, paused ? 0.72 + 0.28 * lift : 1)
                    .opacity(shown ? 1 : 0)
                    .scaleEffect(still ? 1 : 1 + 0.012 * lift)
            } keyframes: { _ in
                CubicKeyframe(1, duration: 0.35)
                CubicKeyframe(1, duration: 0.6)
                CubicKeyframe(0, duration: 0.9)
            }
            // Into the call button and out of it, as the window moves there
            // (`VoiceCallCard.shrink`).
            .scaleEffect(model.docked && !reduceMotion ? 0.1 : 1)
            .opacity(model.docked ? 0 : 1)
            .animation(moving(.smooth(duration: 0.4)), value: model.docked)
            .scaleEffect(model.shown || reduceMotion ? 1 : 0.97, anchor: .top)
            .offset(y: model.shown || reduceMotion ? 0 : -6)
            .blur(radius: model.shown || reduceMotion ? 0 : 3)
            .animation(moving(model.shown ? .smooth(duration: 0.4) : .smooth(duration: 0.22)), value: model.shown)
            .padding(CardHostingView.margin)
            // Held to the window's bottom: the history grows the card
            // upwards, and the window grows at once, ahead of it (`fit`).
            // Centred in it, as a hosting view puts its content, the row
            // would rise by half of each step. Held to its left side, and
            // to its right while the left edge is dragged, to its middle on
            // a place in the middle (`pin`).
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: pinned)
            // One group for VoiceOver, in the order it is read: the words, the
            // row, its buttons.
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Voice call")
    }

    private var pinned: Alignment {
        switch model.pin {
        case .left: .bottomLeading
        case .right: .bottomTrailing
        case .middle: .bottom
        }
    }

    /// An animation that moves things, or with Reduce Motion the plain fade.
    private func moving(_ animation: Animation) -> Animation {
        reduceMotion ? Self.fade : animation
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            words
                .modifier(CardDim())
                // The voice's offer, or how its download is going, where the
                // words go while no turn is: over them, as their own
                // element, so its buttons can be reached and pressed.
                .overlay { setupLine }
            row
        }
        .padding(.horizontal, 16)
        .padding(.top, Self.topInset)
        .padding(.bottom, 10)
        .frame(width: model.width, alignment: .leading)
        // In the padding under the row, so the card keeps its size.
        .overlay(alignment: .bottomLeading) {
            if let used = model.used {
                Text(used)
                    .font(.system(size: 10))
                    .monospacedDigit()
                    .foregroundStyle(.tertiary)
                    .help(VoiceText.usedDetail)
                    .padding(.leading, 16)
                    .padding(.bottom, 5)
                    .transition(.opacity)
            }
        }
        // The words run up through the padding above them to the card's
        // edge, under its fade (`topFade`): cut there, by its rounding.
        .clipShape(shape)
    }

    /// The voice's offer or its download's line, between turns: never over
    /// what is said, a failure or an agent too old to take messages. It
    /// waits for a turn going out to have gone, and goes at once for one
    /// coming in.
    @ViewBuilder
    private var setupLine: some View {
        if model.phase == .call, model.failure == nil, model.outdated == nil, model.shownTurn == nil, !model.historyShown {
            VoiceSetupCardLine(model: model)
                .transition(.asymmetric(insertion: .opacity.animation(.easeOut(duration: 0.3).delay(0.3)),
                                        removal: .opacity.animation(.easeOut(duration: 0.12))))
        }
    }

    /// The card's padding above the words: where the first row starts, and
    /// the room a row going out of sight fades through on its way to the
    /// card's edge.
    static let topInset: CGFloat = 12

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
    }

    /// The system's popover material, blurring what is behind the window: a
    /// soft grey in dark, not the near black the glass made of a dark
    /// desktop (2026-12-11), with a faint edge as a popover has, and a close
    /// shadow for its edge and a deep soft one to lift it off what is
    /// behind, as a notification is, inside the clear margin
    /// (`CardHostingView.margin`). The soft one was 16% black, 12pt, 5pt
    /// down: 4% darker than the desktop at most and gone 16pt under the
    /// card, it read as no shadow (2026-12-11).
    private var styled: some View {
        content
            // Never dimmed: paused, the glass at 72% let what is behind the
            // card show through sharp (the owner, 2026-12-16).
            .background { CardMaterial(radius: Self.radius) }
            .overlay { shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.08), radius: 1, y: 0.5)
            .shadow(color: .black.opacity(0.12), radius: 3, y: 1.5)
            .shadow(color: .black.opacity(0.26), radius: 18, y: 9)
            .contentShape(shape)
            // Dragged anywhere on the card, its window follows (`VoiceCallCard.drag`).
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged {
                    model.draggedAt = Date()
                    model.onDrag?($0.translation)
                }
                .onEnded { _ in model.onDragEnded?() })
            // For the history to close by itself once the pointer has left.
            .onHover { model.pointer(over: $0) }
    }

    // MARK: The words

    /// Three of the large lines, always, words or not, so the card is one
    /// size from the moment it opens.
    static var wordsHeight: CGFloat {
        3 * CaptionLine.lineHeight + 2 * CaptionLine.spacing
    }
    /// The soft edge where words go out of sight below: a row's height
    /// (`HistoryFrame`).
    static var fadeHeight: CGFloat { 0.34 * wordsHeight }
    /// The soft edge at the top, where there is more above: the words run
    /// on through the padding to the card's edge, gone there, `fadeFloor`
    /// at the padding's lower edge, and whole `fadeBelow` under it. They
    /// were cut a padding's distance under the card's edge, at a line
    /// nobody could see (asked for after a call, 2026-12-12).
    static let fadeBelow: CGFloat = 10
    static let fadeFloor = 0.55

    /// The top fade as a mask, from the card's edge down: over the padding,
    /// to the card's edge (`edge`) or flat where something else fades the
    /// edge, then `below` points, up to `fadeBelow`, to whole. With nothing
    /// above, `below` is 0 and the words are as they are.
    static func topFade(below: CGFloat, edge: Bool) -> some View {
        let floor = 1 - (1 - fadeFloor) * Double(min(1, max(0, below) / fadeBelow))
        return VStack(spacing: 0) {
            Group {
                if edge {
                    LinearGradient(stops: [
                        .init(color: .black.opacity(0), location: 0),
                        .init(color: .black.opacity(0.15 * floor), location: 0.35),
                        .init(color: .black.opacity(0.6 * floor), location: 0.7),
                        .init(color: .black.opacity(floor), location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                } else {
                    Color.black.opacity(floor)
                }
            }
            .frame(height: topInset)
            LinearGradient(colors: [.black.opacity(floor), .black], startPoint: .top, endPoint: .bottom)
                .frame(height: max(0, below))
            Color.black
        }
    }
    /// How far past the text, left and right, the words' clip reaches, into
    /// the card's padding: a word blurring in at the end of a line spreads a
    /// few points past it, and a clip at the text's edge cut it off.
    static let wordsBleed: CGFloat = 12

    /// In a call, the turn being spoken; ringing or missed, what happened;
    /// a call that couldn't go on, why. From the top left, as a page starts.
    /// Scrolled up, the call so far (`History`), in the words' place.
    @ViewBuilder
    private var words: some View {
        if model.historyShown, model.phase == .call, model.failure == nil {
            // Swapped in one frame, each drawing the turn where the other
            // did: a cross-fade of the two would dim it halfway.
            History(model: model)
                .transition(.identity)
        } else {
            resting
                .transition(.identity)
        }
    }

    private var resting: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            switch model.phase {
            case .call:
                if let failure = model.failure {
                    Self.large(Text(failure), color: .secondary)
                        .transition(.opacity)
                } else if let outdated = model.outdated, model.shownTurn == nil {
                    // Between turns, so it never covers what is said.
                    OutdatedAgentLine(outdated: outdated)
                        .transition(swap)
                } else {
                    transcript
                        .transition(swap)
                }
            case .incoming, .missed:
                Self.large(Text(model.caller?.headline ?? ""), color: .primary)
                    .transition(swap)
            }
        }
        .frame(height: Self.wordsHeight)
        // One element for VoiceOver, its value the words as they are now.
        // Not announced as they change: the voice says its own words aloud.
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel(wordsLabel)
        .accessibilityValue(wordsValue)
    }

    /// One thing for another: the words area changing what it is about.
    private var swap: AnyTransition {
        reduceMotion ? .opacity : AnyTransition(.opacity.combined(with: .blurReplace))
    }

    private var wordsLabel: String {
        switch model.phase {
        case .call: model.failure == nil ? "Conversation" : "Why the call ended"
        case .incoming, .missed: "Reason for the call"
        }
    }

    private var wordsValue: String {
        switch model.phase {
        case .call:
            if let failure = model.failure { return failure }
            if let outdated = model.outdated, model.shownTurn == nil { return outdated.says }
            guard let turn = model.shownTurn else { return "" }
            return ([turn.line] + (turn.under.map { [$0] } ?? [])).map { $0.words.map(\.text).joined(separator: " ") }
                .joined(separator: "\n")
        case .incoming, .missed:
            return model.caller?.headline ?? ""
        }
    }

    private static func large(_ text: Text, color: Color) -> some View {
        text
            .font(CaptionLine.font)
            .foregroundStyle(color)
            .lineSpacing(CaptionLine.spacing)
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One speaker's turn at a time, as Live Voicemail shows one caller: the
    /// new turn takes the place of the last.
    private var transcript: some View {
        ZStack(alignment: .topLeading) {
            ForEach(model.shownTurn.map { [$0] } ?? [], id: \.line.id) { shown in
                // A new turn's words blur in one by one (`BlurIn`), so the
                // turn itself just arrives; the one before steps out, and
                // so does a turn whose time is up (`VoiceCallModel.settleTurn`).
                // The user's words over a reply go under it (`shownTurn`).
                Turn(line: shown.line, under: shown.under, height: Self.wordsHeight, bleed: Self.wordsBleed,
                     onRows: { model.turnRows = ([shown.line.id] + (shown.under.map { [$0.id] } ?? []), $0) })
                    .transition(.asymmetric(insertion: .identity, removal: turnOut))
            }
        }
        .frame(height: Self.wordsHeight, alignment: .topLeading)
        // A turn sliding out goes on up through the padding and out of
        // sight at the card's edge, under the fade; left and right, the
        // words' bleed stays.
        .mask {
            Self.topFade(below: 0, edge: true)
                .padding(.top, -Self.topInset)
                .padding(.horizontal, -Self.wordsBleed)
        }
    }

    /// The turn before slides up and out, fading, the way a long turn
    /// already moves, as the conversation going on. It blurred and faded
    /// where it was, under the new turn's first words (2026-12-11). The same
    /// for a turn whose time is up: the card has one way of clearing. With
    /// Reduce Motion it only fades.
    private var turnOut: AnyTransition {
        reduceMotion
            ? AnyTransition.opacity.animation(Self.fade)
            : AnyTransition.move(edge: .top).combined(with: .opacity).animation(.smooth(duration: 0.32))
    }

    // MARK: The row

    /// What the call is doing, in one label: ringing or missed, a call
    /// waiting, sending to Claude Code, a status (`VoiceCallCard.status`),
    /// or the state. Where it could say more, the rest is its tooltip.
    private var label: (text: String, detail: String?) {
        switch model.phase {
        case .incoming: return ("Incoming call", model.caller?.detail)
        case .missed: return ("Missed call", model.caller?.detail)
        case .call:
            if let waiting = model.waiting { return ("\(waiting.session) is calling", waiting.headline) }
            if let activity = model.activity { return (activity.label, nil) }
            if let hearing = model.hearing { return (hearing.text, hearing.detail) }
            if let status = model.status { return (status.text, status.detail) }
            // Muted or paused, said for as long as it lasts, whatever the
            // voice is doing: a new state takes the call's status away
            // (`VoiceCallCard.show`), and what said muted went with it,
            // and recording and listening, the label said "Recording this
            // call" in its place (review of 2026-12-13). The recording has
            // its red dot either way.
            if let quiet = model.quietLook {
                return (VoiceText.quietStatus(quiet, muted: model.muted, agent: model.agent()),
                        VoiceText.quietDetail(quiet, recording: model.recording, updateHeld: model.newsWaiting))
            }
            if model.recording, model.state == .listening {
                return ("Recording this call", "Kept on this Mac for 30 days, and never sent anywhere.")
            }
            return (model.state.rawValue, nil)
        }
    }

    private var row: some View {
        let title = model.phase == .call ? model.title : (model.caller?.session ?? model.title)
        let showsTitle = model.waiting == nil || model.phase != .call
        return HStack(spacing: 8) {
            glyph
                .frame(width: 18, height: 14)
                .modifier(CardDim())
                // The label says it all: the meter and the symbols are only
                // for the eyes.
                .accessibilityHidden(true)
            if model.recording, model.phase == .call {
                // Always there while it records, whatever the label says
                // (Speaking, a tool, a status): the person can always see
                // they are being recorded. Steady, as the Mac's own
                // recording dot is.
                Circle()
                    .fill(Color(nsColor: .systemRed))
                    .frame(width: 7, height: 7)
                    .modifier(CardDim())
                    .help("Recording this call")
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
            // The label and the session's name, with no gap of the row's
            // own when the name is left out, giving way in that order: the
            // name first, then the label a word at a time (`RowLabelFit`).
            RowLabelFit {
                // Every form of the label, longest first (`VoiceText.labelForms`):
                // with the language pull-down at 420, the muted label is
                // "Muted", its whole text the tooltip.
                ForEach(Array(VoiceText.labelForms(label.text).enumerated()), id: \.offset) { index, form in
                    Text(form)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(model.quiet ? .primary : .secondary)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                        .help(index == 0 ? label.detail ?? "" : [label.text, label.detail].compactMap(\.self).joined(separator: ". "))
                        // A status that does something when clicked (a held
                        // turn: sent now), and only then a tap: the tooltip
                        // says so, and a drag on the label moves the card as
                        // before.
                        .gesture(model.status != nil && model.statusClick != nil && model.waiting == nil && model.activity == nil
                                 ? TapGesture().onEnded { model.statusClick?() } : nil)
                }
                // Whole, or a word fewer at a time, or left out with its
                // gap: squeezed by a long label and the buttons at 420, it
                // was drawn as a stray letter or two (rendered 2026-12-12,
                // and in the owner's call). VoiceOver reads it with the
                // label.
                if showsTitle {
                    CardSessionName(title: title)
                } else {
                    // No name, and no gap for one.
                    Color.clear.frame(width: 0, height: 0)
                }
            }
            // The label and which session it is with, as one thing, read
            // whole whatever form of it shows.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenLabel(showsTitle && !title.isEmpty ? "\(label.text), \(title)" : label.text))
            .modifier(CardDim())
            .layoutPriority(1)
            // At least the row's own gap either side: 16pt to the buttons.
            // It was 24 with two buttons; with the mic as well, the muted
            // label and the recording dot need the 8 (rendered 2026-12-12).
            Spacer(minLength: 0)
            buttons
        }
        .frame(height: Self.rowHeight)
    }

    /// The row's label as VoiceOver reads it: with the recording, when the
    /// dot shows it and the words don't.
    private func spokenLabel(_ text: String) -> String {
        guard model.recording, model.phase == .call, !text.hasPrefix("Recording") else { return text }
        return text + ", recording this call"
    }

    @ViewBuilder
    private var glyph: some View {
        let symbol: (name: String, color: Color)? = switch model.phase {
        case .incoming: ("phone.fill", Color(nsColor: .systemGreen))
        case .missed: ("phone.arrow.down.left", Color(nsColor: .systemRed))
        case .call:
            if model.waiting != nil {
                ("phone.arrow.down.left", Color(nsColor: .systemGreen))
            } else if let activity = model.activity {
                (activity.symbol, Color.secondary)
            } else if model.paused {
                ("pause.fill", Color.secondary)
            } else if model.muted {
                ("microphone.slash.fill", Color.secondary)
            } else {
                nil
            }
        }
        if let symbol {
            Image(systemName: symbol.name)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(symbol.color)
                .symbolEffect(.wiggle, options: .repeat(.periodic(delay: 1.4)),
                              isActive: model.phase == .incoming && !reduceMotion)
                .id(symbol.name)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.8)))
        } else {
            VoiceMeter(state: model.state, levels: model.levels)
                .transition(.opacity)
        }
    }

    @ViewBuilder
    private var buttons: some View {
        switch model.phase {
        case .incoming:
            CallPill(title: "Decline", symbol: "phone.down.fill", color: Color(nsColor: .systemRed)) {
                model.onClose?()
            }
            .glide(id: "hangUp", in: controls, on: !reduceMotion)
            CallPill(title: "Accept", symbol: "phone.fill", color: Color(nsColor: .systemGreen)) {
                model.onAccept?()
            }
            .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.9)))
        case .missed:
            CallPill(title: "Close", symbol: nil, color: Color.primary.opacity(0.1), foreground: .primary) {
                model.onDismiss?()
            }
            CallPill(title: "Call Back", symbol: "phone.fill", color: Color(nsColor: .systemGreen)) {
                model.onCallBack?()
            }
            .transition(.opacity)
        case .call:
            if model.waiting != nil {
                Button("Later") { model.onLater?() }
                    .buttonStyle(.plain)
                    // Its own width: the label beside it gives way instead.
                    .fixedSize()
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
                CallPill(title: "End & Answer", symbol: nil, color: Color(nsColor: .systemGreen),
                         hint: "Ends this call and answers \(model.waiting?.session ?? "the other call")") {
                    model.onSwitch?()
                }
                .transition(.opacity)
            } else if model.failure == nil, model.state != .ended {
                // Nothing to mute or pause once the call has failed or
                // ended. The mic first, so the red pill is the pause's
                // neighbour, not the mute's: a call was ended by a click
                // meant for the button beside it (2026-12-12). Before the
                // mic, the call's language, a pull-down with the call's
                // menu: it was a right-click or a held press on the mic,
                // which nobody would find (the owner, 2026-12-12).
                // Not while the call starts: its menu has nothing to change
                // yet, and "Preparing speech recognition…" needs the room.
                if let language = model.language, model.state != .starting {
                    LanguagePullDown(language: language, menu: { model.callMenu?() })
                        .transition(.opacity)
                }
                QuietButtonView(button: .mic, muted: model.muted, paused: model.paused, action: { model.onMute?() })
                    .transition(.opacity)
                // Paused with news from the session, told on the resume:
                // a dot on play, which is what tells it.
                QuietButtonView(button: .pause, muted: model.muted, paused: model.paused,
                                news: model.paused && model.newsWaiting, action: { model.onPause?() })
                    .transition(.opacity)
            }
            if model.failure != nil || model.used != nil {
                // A failed call's card is over: nothing to hang up. The red
                // pill read as a call that could still be ended (the
                // owner's three cards, 2026-12-12); a quiet close, one of
                // the row's circles, says the card is all that is left.
                CardCloseButton(action: { model.onClose?() })
                    .transition(.opacity)
            } else {
                EndButton(help: "End Call (\u{2303}\u{2318}T)", action: { model.onClose?() })
                    .glide(id: "hangUp", in: controls, on: !reduceMotion)
            }
        }
    }
}

/// A turn in the words area: from the top left while it fits in its three
/// lines, then held to the bottom so it slides up line by line, its oldest
/// lines going out under a fade at the top, which is there only then. It
/// was held to the bottom from its first line, so a short turn sat low with
/// space above it (asked for 2026-12-11). Each turn places itself, so the
/// one going out and the one coming in don't move each other.
@available(macOS 26.0, *)
private struct Turn: View {
    let line: VoiceCallModel.Line
    /// The user's words that came over it (`VoiceCallModel.shownTurn`),
    /// held or their turn, under it after a turn's gap.
    var under: VoiceCallModel.Line?
    let height: CGFloat
    /// How far past the text, left and right, the clip and fade reach.
    let bleed: CGFloat
    /// How many rows the turn fills, now and as it grows.
    let onRows: (Int) -> Void
    @State private var overflows = false

    var body: some View {
        // The text and room under it: the area's height with the text at
        // its top while it fits, so a short turn starts at the top left;
        // taller, the text's own height, held to the bottom below.
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: History.gap) {
                CaptionLine(line: line)
                if let under { CaptionLine(line: under) }
            }
                // Its whole height, however tall, not the height offered.
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: Bool.self) { $0.size.height > height + 0.5 } action: { overflows = $0 }
                .onGeometryChange(for: Int.self) { CaptionLine.rows(forHeight: $0.size.height) } action: { onRows($0) }
            Spacer(minLength: 0)
        }
            // Drawn up through the card's padding, the text still starting
            // under it while it fits: a row going out above shows there,
            // fading to the card's edge (`transcript` fades the edge itself,
            // which a turn sliding out moves past).
            .padding(.top, inset)
            .padding(.horizontal, bleed)
            .frame(height: height + inset, alignment: .bottom)
            .clipped()
            .mask { VoiceCallCardView.topFade(below: overflows ? VoiceCallCardView.fadeBelow : 0, edge: false) }
            .animation(.smooth(duration: 0.35), value: overflows)
            .padding(.horizontal, -bleed)
            .padding(.top, -inset)
    }

    private var inset: CGFloat { VoiceCallCardView.topInset }
}

/// The call so far, in the words' place, while the history is open: the
/// earlier turns above the one being spoken, oldest at the top, in the same
/// type, a gap between turns where the speaker changes (the user's regular
/// weight, as at rest, says who). A scroll view as tall as the turns, up to the
/// history's height, so a short call doesn't open onto empty space.
///
/// It takes the resting card's place drawn exactly as the card was: the
/// turn being spoken at the bottom, in a box of the card's three rows,
/// from its top left, so a short turn is where it was and a long one ends
/// on the bottom row as it did. Then the top edge rises over the turns
/// before it, and comes back down on closing, the turn staying put. Where
/// nothing was shown (the turn had gone), the turns fade in as it rises.
/// Exists only while open or closing: at rest the card is as it was.
@available(macOS 26.0, *)
private struct History: View {
    let model: VoiceCallModel
    @ReduceMotion private var reduceMotion
    /// The words' height, from the card's three rows to the history's,
    /// moved by the opening and closing (`HistoryFrame`).
    @State private var height = VoiceCallCardView.wordsHeight
    /// How tall the turns are together, and the box of the one being spoken.
    @State private var contentHeight: CGFloat = 0
    @State private var slotHeight = VoiceCallCardView.wordsHeight
    /// How far up from the bottom it is scrolled.
    @State private var fromBottom: CGFloat = 0
    /// At the bottom, it follows the call: new words and turns scroll it
    /// along. Scrolled up, it stays where it is being read, until it is
    /// scrolled down to the bottom again. Only a scroll changes this, not
    /// the turns or the history changing size (`followed`).
    @State private var following = true
    /// Until when its own scroll to the bottom is on its way: the steps of
    /// that are not the person scrolling up.
    @State private var followingUntil = Date.distantPast
    /// When the turns or the history last changed size: the scroll view
    /// moves itself a moment after, which is not a scroll either.
    @State private var resizedAt = Date.distantPast
    /// What is scrolling it: the person (a trackpad, a wheel), its own
    /// scroll to the bottom, or nothing.
    @State private var scrollPhase = ScrollPhase.idle
    @State private var position = ScrollPosition(edge: .bottom)
    /// Whether the earlier turns show, where they fade (`pastOpacity`).
    @State private var revealed = false
    /// Grown to its height once: after that, new rows grow it as a turn
    /// slides up at rest.
    @State private var opened = false
    /// Closing: the turns drawn where they were without the scroll view,
    /// and brought down to the bottom as the card shrinks. The scroll view
    /// kept its top where it was as it shrank (measured in the harness): the
    /// card closed onto the oldest rows, then jumped to the turn.
    @State private var closing = false

    /// Opening is a little slower than closing, as everywhere in Wortel.
    static let open = Animation.smooth(duration: 0.4)
    static let close = Animation.smooth(duration: 0.3)
    /// Between one turn and the next: half a row more than between a
    /// turn's own rows, enough to read as another speaker without a name.
    static let gap: CGFloat = 14

    var body: some View {
        let live = model.shownLines.first
        let bleed = VoiceCallCardView.wordsBleed
        Group {
            if closing {
                turns(live)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView(.vertical) {
                    // Room at the top for the card's padding, which the
                    // scroll view reaches up through (`HistoryFrame`): at
                    // the top of the call, the first row is where it is at rest.
                    turns(live)
                        .padding(.top, VoiceCallCardView.topInset)
                }
                // Its scroller under the padding, clear of the card's corner.
                .contentMargins(.top, VoiceCallCardView.topInset, for: .scrollIndicators)
                .scrollPosition($position)
                .defaultScrollAnchor(.bottom, for: .initialOffset)
                // At the bottom, new words keep it there; scrolled up, they
                // don't move what is being read. After a scroll up and down
                // again, this alone no longer kept it at the bottom
                // (measured in the harness, 2026-12-12): `followed` does.
                .defaultScrollAnchor(following ? .bottom : .top, for: .sizeChanges)
                // The system's overlay scroller while scrolling, and none
                // where it would take room from the words and wrap them again.
                .scrollIndicators(NSScroller.preferredScrollerStyle == .overlay ? .automatic : .never)
                .onScrollGeometryChange(for: Scrolled.self) {
                    Scrolled(content: $0.contentSize.height, container: $0.containerSize.height,
                             below: $0.contentSize.height - $0.visibleRect.maxY)
                } action: { old, new in followed(old, new) }
                .onScrollPhaseChange { _, phase in
                    scrollPhase = phase
                    if phase == .idle { arrive() }
                }
            }
        }
        .modifier(HistoryFrame(height: height, fromBottom: fromBottom, contentHeight: contentHeight,
                               slotHeight: live == nil ? nil : slotHeight, still: closing,
                               fadesBelow: closing || !following))
        .padding(.horizontal, -bleed)
        .contentShape(Rectangle())
        // A click on the words puts it away; not the click that ends a drag
        // of the card.
        .simultaneousGesture(TapGesture().onEnded {
            if Date().timeIntervalSince(model.draggedAt) > 0.3 { model.closeHistory() }
        })
        .onAppear {
            // Closed in the same pass as it opened (the call ended, or the
            // card docked): no change of `historyOpen` will come to put the
            // card at rest again.
            if model.historyOpen { reveal() } else { model.historyClosed() }
        }
        .onChange(of: model.historyOpen) { _, open in
            if open { reopen() } else { close() }
        }
        .onChange(of: model.historyMax) { grow() }
        .onDisappear { model.historyClosed() }
        // A list of turns, each read with who said it; nothing announced
        // as it opens.
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Conversation")
    }

    /// The turns, oldest first, the one being spoken last in a box of the
    /// card's three rows.
    private func turns(_ live: VoiceCallModel.Line?) -> some View {
        // The earlier turns fade only where nothing showed before, when the
        // turn had already gone. Otherwise the rising edge uncovers them.
        let pastOpacity: Double = live == nil ? (revealed ? 1 : 0) : 1
        return VStack(alignment: .leading, spacing: Self.gap) {
            ForEach(model.earlier) { turn in
                PastTurnText(turn: turn)
                    .opacity(pastOpacity)
                    .transition(.identity)
            }
            ForEach(model.lines) { line in
                let isLive = line.id == live?.id
                // The same view as it goes from being spoken to being
                // earlier, so it doesn't fade out and in again.
                CaptionLine(line: line)
                    .frame(minHeight: isLive ? VoiceCallCardView.wordsHeight : 0, alignment: .topLeading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if isLive { slotHeight = $0 } }
                    .opacity(isLive ? 1 : pastOpacity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityLabel(PastTurnText.speaker(line.who))
                    .accessibilityValue(line.words.map(\.text).joined(separator: " "))
                    .transition(.identity)
            }
        }
        .padding(.horizontal, VoiceCallCardView.wordsBleed)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
            contentHeight = $0
            model.historyContentHeight = $0
            grow()
        }
    }

    /// As tall as the turns, between the card's three rows and the most
    /// the history may be.
    private func grow() {
        guard model.historyOpen, !closing else { return }
        let target = min(model.historyMax, max(VoiceCallCardView.wordsHeight, contentHeight))
        let motion = model.nextHistoryMotion
        model.nextHistoryMotion = nil
        guard target != height else { return }
        if reduceMotion || model.held {
            // A cut, the turns there at once: nothing slides, and a fade
            // after the cut showed the taller card empty first. Its top
            // edge dragged, it follows the pointer.
            height = target
        } else {
            withAnimation(motion ?? (opened ? VoiceCallCardView.flow : Self.open)) { height = target }
        }
        opened = true
    }

    /// What a change of the scroll view's geometry was: a scroll, when
    /// neither the turns nor the history changed size, which says whether
    /// it follows the call; otherwise the turns or the history grew or
    /// shrank under it, and following, it goes on to the bottom.
    private func followed(_ old: Scrolled, _ new: Scrolled) {
        fromBottom = max(0, new.below)
        let now = Date()
        let resized = abs(new.content - old.content) > 0.5 || abs(new.container - old.container) > 0.5
        if resized { resizedAt = now }
        // Within a pixel or two: the turns' height is rounded to pixels,
        // the bottom it is scrolled to not always.
        if new.below < 2 {
            following = true
        } else if resized {
            // The turns grew (new words): it scrolls along as rows slide up
            // at rest. The history itself changing height (opening, an edge,
            // the card put back to its size) has its own motion, and an
            // animated scroll on top of that was lost: it ended 800 points
            // from the bottom (measured in the harness). There it is a cut.
            if following, !closing { follow(animated: abs(new.container - old.container) <= 0.5) }
        } else {
            // Up from the bottom: the person scrolling, as the scroll view
            // says, or a move with nothing else to explain it. Not its own
            // way down, nor the scroll view settling after a change of size,
            // nor anything while an edge or the card is held.
            switch scrollPhase {
            case .tracking, .interacting, .decelerating:
                following = false
            case .animating:
                break
            default:
                if !model.held, now >= followingUntil, now.timeIntervalSince(resizedAt) > 0.3 { following = false }
            }
        }
        model.historyAtBottom = following
    }

    /// To the bottom, as new rows slide up on the card at rest: with the
    /// same flow, cut while an edge is held (it follows the pointer) or
    /// with Reduce Motion.
    private func follow(animated: Bool) {
        if !animated || reduceMotion || model.held {
            cutToBottom()
        } else {
            followingUntil = Date().addingTimeInterval(0.6)
            withAnimation(VoiceCallCardView.flow) { position.scrollTo(edge: .bottom) }
        }
        // A scroll can be overtaken by another change and not get there.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { arrive() }
    }

    /// At the bottom at once, not with the motion of whatever changed the
    /// history's size: inside that change's animation the scroll was
    /// animated too, and was lost (measured in the harness).
    private func cutToBottom() {
        var cut = Transaction()
        cut.disablesAnimations = true
        withTransaction(cut) { position.scrollTo(edge: .bottom) }
    }

    /// Following, but not at the bottom once nothing is moving it: there,
    /// at once.
    private func arrive() {
        guard following, !closing, model.historyOpen, fromBottom >= 2, Date() >= followingUntil else { return }
        cutToBottom()
    }

    /// Scrolled up again while closing: back to the scroll view, at the
    /// bottom, where the closing has brought it.
    private func reopen() {
        if closing {
            closing = false
            fromBottom = 0
            following = true
            position.scrollTo(edge: .bottom)
        }
        reveal()
        grow()
    }

    private func reveal() {
        if reduceMotion {
            revealed = true
        } else {
            withAnimation(Self.open) { revealed = true }
        }
    }

    /// Down to the card's three rows, at its bottom, and then the card at
    /// rest takes over. With Reduce Motion, a cut back to the card.
    private func close() {
        opened = false
        closing = true
        if reduceMotion {
            revealed = false
            height = VoiceCallCardView.wordsHeight
            fromBottom = 0
            model.historyClosed()
        } else {
            // Where the turns faded in, they are gone before the card is
            // back to its size, not still there in it.
            withAnimation(.easeOut(duration: 0.18)) { revealed = false }
            withAnimation(Self.close, completionCriteria: .removed) {
                height = VoiceCallCardView.wordsHeight
                fromBottom = 0
            } completion: {
                guard !model.historyOpen else { return }
                model.historyClosed()
            }
        }
    }
}

/// The history's scroll view's geometry, as `History.followed` reads it.
private struct Scrolled: Equatable {
    var content: CGFloat
    var container: CGFloat
    var below: CGFloat
}

/// The history's height, and how far from the bottom it shows, moved a
/// frame at a time, with its soft edges worked out from them in the same
/// frame: at the top while there is more above, as a long turn has at
/// rest, and at the bottom while there is more below. Never over the box
/// of the turn being spoken while that is short, so the frame it opens and
/// closes on is the card at rest.
@available(macOS 26.0, *)
private struct HistoryFrame: ViewModifier, Animatable {
    var height: CGFloat
    var fromBottom: CGFloat
    let contentHeight: CGFloat
    /// The turn being spoken's box, if it is there.
    let slotHeight: CGFloat?
    /// The turns drawn without the scroll view (closing): moved here.
    let still: Bool
    /// Whether what is below shows as a soft edge: not while the history
    /// follows the call, on its way down to new words.
    let fadesBelow: Bool

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(height, fromBottom) }
        set { (height, fromBottom) = (newValue.first, newValue.second) }
    }

    func body(content: Content) -> some View {
        let inset = VoiceCallCardView.topInset
        // How far under the padding the top fade reaches: as far as there
        // is more above, up to `fadeBelow`, and never into the box of a
        // short turn being spoken.
        var top = min(VoiceCallCardView.fadeBelow, max(0, contentHeight - height - fromBottom))
        if let slotHeight {
            let slotTop = height + fromBottom - slotHeight
            if slotTop > -0.5 { top = min(top, max(0, slotTop)) }
        }
        let bottom = fadesBelow ? min(VoiceCallCardView.fadeHeight, max(0, fromBottom)) : 0
        // Up through the card's padding to its edge, where the rows above
        // fade out; the layout's height is still the history's.
        return content
            .offset(y: still ? fromBottom : 0)
            .frame(height: height + inset, alignment: .bottom)
            .clipped()
            .mask {
                VStack(spacing: 0) {
                    VoiceCallCardView.topFade(below: top, edge: true)
                    // Gone at its edge, as at the top: at 12% a row cut
                    // there was a flat line of faint text over the row.
                    LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                        .frame(height: bottom)
                }
            }
            .padding(.top, -inset)
    }
}

/// An earlier turn in the history: its text, as the turn was shown.
@available(macOS 26.0, *)
private struct PastTurnText: View {
    let turn: VoiceCallModel.PastTurn

    /// Who said a turn, for VoiceOver: the two sides the card shows by weight.
    static func speaker(_ who: VoiceCallModel.Line.Who) -> String {
        who == .claude ? "Claude" : "You"
    }

    var body: some View {
        Text(turn.text)
            .font(CaptionLine.font(turn.who))
            .foregroundStyle(CaptionLine.style(turn.who))
            .lineSpacing(CaptionLine.spacing)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(Self.speaker(turn.who))
            .accessibilityValue(turn.text)
    }
}

/// One turn of the conversation, large, its words fading in from when each
/// was heard: Claude's semibold in the text colour, the user's regular at
/// 60% of it, so the two sides read apart without names. 20pt, as Live
/// Voicemail's text is large; the stream of 14pt lines it replaced
/// (2026-12-11) read as small print.
///
/// The user's turns were the secondary grey until 2026-12-12, and read as
/// faded: 3.8:1 on the light card's material, under the 4.5:1 body text
/// wants. Told apart by weight they are as dark as the voice's (12:1 in
/// light, 11:1 in dark), and the change of weight shows a new speaker as
/// well as the grey did, in the history and at rest. A bar beside the
/// user's turns, and a medium weight, were tried in the harness: the bar
/// was one thing more on a small card, and medium too near semibold.
///
/// Weight alone was too little in the history (the owner, 2026-12-16:
/// scrolled up, both sides read as the same black). The user's turns are
/// now 60% of the text colour: the voice's replies are what is read back.
/// A tint was left out: colour on Wortel means a state (`DESIGN.md`).
@available(macOS 26.0, *)
private struct CaptionLine: View {
    let line: VoiceCallModel.Line
    static let size: CGFloat = 20
    static let weight: Font.Weight = .semibold
    static var font: Font { .system(size: size, weight: weight) }
    /// A turn's type, by who said it. The same line height in both weights,
    /// so the rows the card counts are the same.
    static func font(_ who: VoiceCallModel.Line.Who) -> Font {
        who == .claude ? font : .system(size: size, weight: .regular)
    }
    /// A turn's colour, by who said it: the voice's whole, the user's at
    /// `youOpacity` of it.
    static func style(_ who: VoiceCallModel.Line.Who, held: Bool = false) -> some ShapeStyle {
        HierarchicalShapeStyle.primary.opacity(who == .claude ? 1 : held ? heldOpacity : youOpacity)
    }
    /// The user's words while the call decides whether they are their turn
    /// (`VoiceCallModel.heldWords`): clearly fainter than a turn of theirs, so
    /// firming up to `youOpacity` reads as a change.
    static let heldOpacity = 0.32
    /// The user's turns against the voice's (the owner, 2026-12-16): about
    /// 5.6:1 on the light card and 6:1 on the dark, by working out the
    /// label colour over the popover material's grey, above the 4.5:1 body
    /// text wants, where the secondary grey (about half) was 3.8:1.
    static let youOpacity = 0.6
    /// Between the lines of a turn.
    static let spacing: CGFloat = 2
    /// A line of the text, as SwiftUI lays it out: asked of SwiftUI itself,
    /// once. AppKit's `defaultLineHeight` is 23pt at this size and SwiftUI
    /// makes the line 24pt, so three lines didn't fit the area reserved for
    /// three, and a turn of exactly three faded its first line (2026-12-11).
    /// No font metric gives the same number at every size: ascender plus
    /// descender rounded up is off by a point at 15, 17 and 24pt.
    @MainActor static let lineHeight: CGFloat = {
        let probe = Text("Ag").font(font).fixedSize()
        return NSHostingView(rootView: probe).fittingSize.height
    }()
    @ReduceMotion private var reduceMotion
    /// Every word has landed: nothing to draw until there are new ones.
    @State private var settled = false

    /// How many rows a text of this height fills.
    static func rows(forHeight height: CGFloat) -> Int {
        max(0, Int(((height + spacing) / (lineHeight + spacing)).rounded()))
    }

    var body: some View {
        let newest = line.words.map(\.appeared).max() ?? .distantPast
        // Frames come only until the last word has landed, and then none at
        // all (`settled`, set by the task below). `paused` was worked out
        // when the view was, which is not when the last word finishes, so a
        // turn at rest kept the screen drawing, 4% of a core (measured in
        // the harness; 0% now). A schedule of my own that ran out did the
        // same, the update cycle asking it again and again.
        TimelineView(.animation(paused: settled)) { context in
            // Only the words that have come in are laid out. Laid out whole, a
            // word that wrapped made its row at once, and the row stood
            // empty until the word's turn, up to 0.6 s later.
            let shown = line.words.prefix(while: { $0.appeared <= context.date })
            text(of: shown)
                .font(Self.font(line.who))
                .foregroundStyle(Self.style(line.who, held: line.held))
                .lineSpacing(Self.spacing)
                .textRenderer(BlurIn(now: context.date.timeIntervalSinceReferenceDate, still: reduceMotion))
                // A word coming in is the renderer's to show: the text itself
                // must not cross-fade with each one.
                .contentTransition(.identity)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                // The turn sliding up as a row is made, from here: this
                // changes with the clock, not with the model.
                .animation(reduceMotion ? nil : VoiceCallCardView.flow, value: shown.count)
        }
        // New words start the clock again, and it stops when the last has landed.
        .task(id: newest) {
            settled = false
            let wait = newest.addingTimeInterval(BlurIn.duration + 0.05).timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if !Task.isCancelled { settled = true }
        }
    }

    /// The words, each marked with when it appeared (`WordTime`).
    private func text(of words: ArraySlice<VoiceCallModel.Word>) -> Text {
        var result = Text("")
        for (index, word) in words.enumerated() {
            result = result + Text((index == 0 ? "" : " ") + word.text)
                .customAttribute(WordTime(appeared: word.appeared.timeIntervalSinceReferenceDate, revised: word.revised))
        }
        return result
    }
}

/// When a word of a caption appeared, carried on its run of the text for
/// `BlurIn`.
private struct WordTime: TextAttribute {
    let appeared: TimeInterval
    /// A revision in place: a short fade, no blur and no rise.
    var revised = false
}

/// Draws a caption with each word coming in on its own: from blurred,
/// clear and a point and a half low, to sharp and in place, in 0.4 s on a
/// spring with no bounce, words that come together one after another
/// (`VoiceText.pacedWords`), and a word changed in place more quietly
/// still. The text holds the words that have come in, each added at its
/// own time (`CaptionLine`), and is drawn word by word, so a word coming in
/// never moves the ones before it. With Reduce Motion a word only fades in.
///
/// Before (2026-12-11) a word faded in by its colour alone over 0.45 s, and
/// every word that arrived cross-faded the whole line under the card's
/// animation: asked for something smoother and snappier.
private struct BlurIn: TextRenderer {
    static let duration: TimeInterval = 0.4
    /// Where a word starts: this blurred and this far below its place.
    /// Lighter at each try (7 and 5, then 3 and 2): asked for 2026-12-11.
    static let blur: CGFloat = 2.5
    static let rise: CGFloat = 1.5
    /// A word changed in place: a quicker, fainter version of the same.
    static let revisedDuration: TimeInterval = 0.25
    static let revisedBlur: CGFloat = 1.5

    let now: TimeInterval
    let still: Bool

    /// Room for the blur round the text, so it isn't cut off at the edges.
    /// Not at the sides: padding there makes SwiftUI draw the text wider
    /// than it sized it, so a reply sometimes had a line too many in its
    /// frame, an empty row, and drew past the card's padding. The card's
    /// clip leaves room at the sides instead (`VoiceCallCardView.wordsBleed`).
    var displayPadding: EdgeInsets { EdgeInsets(top: 10, leading: 0, bottom: 10, trailing: 0) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                guard let word = run[WordTime.self] else {
                    context.draw(run)
                    continue
                }
                let length = word.revised ? Self.revisedDuration : Self.duration
                let t = min(1, max(0, (now - word.appeared) / length))
                guard t < 1 else {
                    context.draw(run)
                    continue
                }
                let p = Self.progress(t)
                var piece = context
                if word.revised {
                    // Swapped in place: from faint and softly blurred, no rise.
                    piece.opacity = 0.35 + 0.65 * p
                    if !still, p < 0.99 { piece.addFilter(.blur(radius: Self.revisedBlur * (1 - p))) }
                    piece.draw(run)
                    continue
                }
                piece.opacity = still ? t : min(1, p * 1.25)
                if !still {
                    let left = 1 - p
                    if left > 0.01 { piece.addFilter(.blur(radius: Self.blur * left)) }
                    piece.translateBy(x: 0, y: Self.rise * left)
                }
                piece.draw(run)
            }
        }
    }

    /// A spring with no bounce, as the system eases: the critically damped
    /// response, scaled so it has all but landed at the end of the time.
    /// Smoother at the start than Wortel's curve, which jumped most of the
    /// way in the first frames.
    static func progress(_ t: Double) -> Double {
        let w = 7.0
        let x = t * w
        return min(1, (1 - (1 + x) * exp(-x)) / (1 - (1 + w) * exp(-w)))
    }
}

/// Five bars: the user's voice while listening, Claude's while speaking, a
/// slow wave while thinking.
@available(macOS 26.0, *)
private struct VoiceMeter: View {
    let state: VoiceCall.State
    /// The one place the levels are read (`VoiceLevels`).
    let levels: VoiceLevels
    @ReduceMotion private var reduceMotion

    var body: some View {
        let mic = levels.mic, voice = levels.voice
        // Standing still, it draws nothing: listening to a quiet room the
        // bars are all 3pt whatever the time (the level multiplies the wave),
        // and ended or ringing they are flat.
        let still = reduceMotion || state == .ended || state == .ringing || (state == .listening && mic == 0)
        TimelineView(.animation(paused: still)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<5, id: \.self) { index in
                    Capsule()
                        .fill(.secondary)
                        .frame(width: 2.5, height: 3 + 13 * height(index, time, mic: mic, voice: voice))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(.easeOut(duration: 0.12), value: mic)
        .animation(.easeOut(duration: 0.12), value: voice)
        .accessibilityHidden(true)
    }

    /// 0...1 for bar `index` at `time`.
    private func height(_ index: Int, _ time: TimeInterval, mic: CGFloat, voice: CGFloat) -> CGFloat {
        // The middle bars stand taller than the outer ones.
        let shape: [CGFloat] = [0.55, 0.85, 1, 0.85, 0.55]
        let wobble = CGFloat(0.75 + 0.25 * sin(time * 9 + Double(index) * 1.7))
        switch state {
        case .listening: return shape[index] * mic * wobble
        case .speaking: return shape[index] * max(voice, 0.08) * wobble
        case .thinking, .starting:
            return 0.15 + 0.25 * CGFloat((sin(time * 4 - Double(index) * 0.8) + 1) / 2)
        case .paused:
            // Barely breathing.
            return 0.08 + 0.1 * CGFloat((sin(time * 1.2 - Double(index) * 0.6) + 1) / 2)
        case .ended, .ringing: return 0
        }
    }
}

/// The card's background: the system's popover material behind the window,
/// in the shape of the card, following light and dark.
@available(macOS 26.0, *)
private struct CardMaterial: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerRadius = radius
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.layer?.cornerRadius = radius
    }
}

/// The session's name after the row's label (`TitleFit`), faded out while
/// it is left out. One view throughout, so a name coming back slides along
/// the row from where it was: chosen among views (`ViewThatFits`), the new
/// one flew in from the card's corner (rendered 2026-12-12).
@available(macOS 26.0, *)
private struct CardSessionName: View {
    let title: String
    @State private var shown = true

    var body: some View {
        TitleFit(gap: 8) {
            // Whole, or a word fewer at a time (`VoiceText.labelForms`).
            ForEach(Array(VoiceText.labelForms(title).enumerated()), id: \.offset) { _, form in
                Text(form)
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .opacity(shown ? 1 : 0)
        .animation(.easeInOut(duration: 0.2), value: shown)
        .clipped()
        .onGeometryChange(for: Bool.self) { $0.size.width > 0 } action: { shown = $0 }
    }
}

/// Lays out the session's name after a gap: the longest of its forms
/// (the subviews, longest first) that fits whole, or nothing, gap and
/// all, so the label beside it keeps the room. Never a word cut: it was
/// cut to no fewer than 44 points, and with "EN-US" and a session's real
/// name beside "Listening" at 420 that was a few letters and an ellipsis
/// (the owner's card, 2026-12-12; the sheets had a name of four letters).
private struct TitleFit: Layout {
    let gap: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let form = choose(proposal.width, subviews) else {
            return CGSize(width: 0, height: subviews.first?.sizeThatFits(.unspecified).height ?? 0)
        }
        let size = subviews[form].sizeThatFits(.unspecified)
        return CGSize(width: gap + size.width, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let form = choose(bounds.width, subviews)
        for index in subviews.indices {
            let x = index == form ? bounds.minX + gap : bounds.minX - 10_000
            subviews[index].place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading, proposal: .unspecified)
        }
    }

    /// The first form that fits whole in `width` after the gap.
    private func choose(_ width: CGFloat?, _ subviews: Subviews) -> Int? {
        guard let width else { return subviews.isEmpty ? nil : 0 }
        return subviews.indices.first { gap + subviews[$0].sizeThatFits(.unspecified).width <= width + 0.5 }
    }
}

/// The row's label and the session's name after it (the last subview),
/// giving way in order: the name first, a word at a time and then left
/// out (`TitleFit`), then the label, a form at a time (the other subviews,
/// longest first: `VoiceText.labelForms`). The name never comes back
/// beside a label cut short: "Muted docs" read as one phrase. A form not
/// in use is placed out of sight, and to VoiceOver the whole is one
/// label (`VoiceCallCardView.row`).
private struct RowLabelFit: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // Its form whole, even the shortest where nothing fits: what the
        // row needs at the least, so the row makes room for one word
        // rather than cutting it.
        let (form, name) = choose(proposal.width, subviews)
        let size = subviews[form].sizeThatFits(.unspecified)
        return CGSize(width: size.width + name, height: size.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let (form, name) = choose(bounds.width, subviews)
        let width = subviews[form].sizeThatFits(.unspecified).width
        for index in subviews.indices.dropLast() where index != form {
            subviews[index].place(at: CGPoint(x: bounds.minX - 10_000, y: bounds.midY), anchor: .leading, proposal: .unspecified)
        }
        subviews[form].place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
                             proposal: ProposedViewSize(width: width, height: bounds.height))
        subviews[subviews.count - 1].place(at: CGPoint(x: bounds.minX + width, y: bounds.midY), anchor: .leading,
                                           proposal: ProposedViewSize(width: name, height: bounds.height))
    }

    /// Which form shows in `width`, and the name's width after it.
    private func choose(_ width: CGFloat?, _ subviews: Subviews) -> (form: Int, name: CGFloat) {
        let forms = subviews.count - 1
        guard forms > 0 else { return (0, 0) }
        let whole = subviews[0].sizeThatFits(.unspecified).width
        guard let width else {
            return (0, subviews[forms].sizeThatFits(.unspecified).width)
        }
        if whole <= width {
            let name = subviews[forms].sizeThatFits(ProposedViewSize(width: width - whole, height: nil)).width
            return (0, min(name, width - whole))
        }
        let fits = (0..<forms).first { subviews[$0].sizeThatFits(.unspecified).width <= width }
        return (fits ?? forms - 1, 0)
    }
}

/// One of the row's circles: the language, the mic and pause, drawn
/// here and only here, so the three can't drift apart. 28 by 26, as the
/// row is 26 high; on the quiet fill, a little stronger under the
/// pointer, and lit (the primary colour, on a stronger fill) while it is
/// the one in effect or its menu is open. What it holds is drawn in the
/// circle's colour: a symbol at 11pt medium, or the language's code.
@available(macOS 26.0, *)
private struct RowCircle<Content: View>: View {
    let lit: Bool
    let hovering: Bool
    @ViewBuilder let content: Content

    var body: some View {
        content
            .foregroundStyle(lit ? Color.primary : Color.secondary)
            .frame(width: 28, height: 26)
            .background(Capsule().fill(Color.primary.opacity(lit ? 0.14 : (hovering ? 0.08 : 0.06))))
            .contentShape(Capsule())
    }
}

/// The card's words for its mic and pause that go with the menu's keys:
/// here, not in `VoiceText`, as the keys are the Session menu's
/// (`MainMenu`, ⌃⌘M and ⌃⌘P).
extension VoiceText {
    /// Session ▸ Mute and Pause's keys, as the menu shows them.
    static func quietButtonShortcut(_ button: QuietButton) -> String {
        switch button {
        case .mic: "\u{2303}\u{2318}M"
        case .pause: "\u{2303}\u{2318}P"
        }
    }

    /// The button's tooltip: its VoiceOver label and its key, as the red
    /// pill's "End Call (⌃⌘T)", and with news waiting, that.
    static func quietButtonHelp(_ button: QuietButton, muted: Bool, paused: Bool, news: Bool) -> String {
        let help = "\(quietButtonLabel(button, muted: muted, paused: paused)) (\(quietButtonShortcut(button)))"
        return news ? "\(help). \(newsWaitingValue)" : help
    }

    /// Play's VoiceOver value while its dot shows.
    static let newsWaitingValue = "The session has news"
}

/// Beside the red pill: the mic that mutes the microphone, and pause,
/// which pauses the call and turns to play. Each is lit, on a stronger
/// fill, while it is in effect (`VoiceText.isLit`); a click undoes it
/// (`VoiceText.quietStep`). The mic is struck through while muted, pause
/// is play while paused, swapping as the system swaps a symbol.
///
/// Paused with news waiting (`VoiceCallModel.newsWaiting`), play has a
/// dot on its corner, as a titlebar glyph has (`GlyphBadge`): still, 6pt,
/// a ring cut out of the symbol around it, in the sidebar's mint for an
/// agent with something for you. The tooltip and VoiceOver say so.
@available(macOS 26.0, *)
private struct QuietButtonView: View {
    let button: VoiceText.QuietButton
    let muted: Bool
    let paused: Bool
    var news = false
    let action: () -> Void
    @State private var hovering = false

    /// The dot's size, and the ring cut around it (`GlyphBadge`'s).
    private static let dot: CGFloat = 6
    private static let ring: CGFloat = 1.5

    var body: some View {
        let label = VoiceText.quietButtonLabel(button, muted: muted, paused: paused)
        let help = VoiceText.quietButtonHelp(button, muted: muted, paused: paused, news: news)
        // A plain button again: a click is a mute and nothing else. The
        // mic held its menu from ea666563 to 2026-12-12, a right-click or a
        // press held half a second, timed beside the button; the menu is
        // the language circle's now (`LanguagePullDown`), and nothing
        // here waits on a press.
        Button(action: action) {
            RowCircle(lit: VoiceText.isLit(button, muted: muted, paused: paused), hovering: hovering) {
                // Filled either way (2026-12-11: the outline read as thin).
                Image(systemName: VoiceText.quietButtonSymbol(button, muted: muted, paused: paused))
                    .font(.system(size: 11, weight: .medium))
                    .contentTransition(.symbolEffect(.replace))
                    .modifier(NewsCut(on: news, dot: Self.dot, ring: Self.ring))
                    .overlay(alignment: .topTrailing) {
                        if news {
                            Circle()
                                .fill(Color(nsColor: .systemMint))
                                .frame(width: Self.dot, height: Self.dot)
                                .offset(x: Self.dot / 2, y: -Self.dot / 2 + 1)
                                .transition(.opacity)
                        }
                    }
                    .animation(.smooth(duration: 0.2), value: news)
            }
        }
        .buttonStyle(PressScale())
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(label)
        .accessibilityValue(news ? VoiceText.newsWaitingValue : "")
    }
}

/// A ring cut out of a symbol where the news dot sits (`QuietButtonView`),
/// and no mask at all without the dot.
@available(macOS 26.0, *)
private struct NewsCut: ViewModifier {
    let on: Bool
    let dot: CGFloat
    let ring: CGFloat

    func body(content: Content) -> some View {
        if on {
            content.mask {
                Rectangle()
                    .overlay(alignment: .topTrailing) {
                        Circle()
                            .frame(width: dot + 2 * ring, height: dot + 2 * ring)
                            .offset(x: dot / 2 + ring, y: -dot / 2 + 1 - ring)
                            .blendMode(.destinationOut)
                    }
                    .compositingGroup()
            }
        } else {
            content
        }
    }
}

/// The call's language, before the mic: one of the row's circles
/// (`RowCircle`) with the language's code in it, "EN" or "NL", and the
/// call's menu under it on a press (`VoiceCall.callMenu`): the language,
/// the voice, recording, Voice Settings. Lit while its menu is open, as
/// the mic is while muted. It was a capsule of its own with "EN-US" and a
/// chevron in bold, a third shape in the row, louder than the symbols
/// beside it (the owner, 2026-12-12). The letters are as heavy as the
/// symbols' strokes look: the symbols' 11pt medium, rounded, tracked a
/// little (semibold and 10pt rendered heavier or smaller than the mic),
/// and a step smaller for a three-letter code ("YUE"). The region, the
/// full name and the switch to come are its tooltip and VoiceOver's.
/// The press, the pointer and VoiceOver are an AppKit view's over it
/// (`CardPullDownView`), as a menu opens on the press, not its release,
/// and the card's drag must never have it.
@available(macOS 26.0, *)
private struct LanguagePullDown: View {
    let language: VoiceCallModel.Language
    let menu: () -> NSMenu?
    @State private var hovering = false
    @State private var open = false

    var body: some View {
        RowCircle(lit: open, hovering: hovering) {
            Text(language.badge)
                .font(.system(size: language.badge.count > 2 ? 9.5 : 11, weight: .medium, design: .rounded))
                .tracking(0.2)
                .fixedSize()
                .contentTransition(.opacity)
        }
        .accessibilityHidden(true)
        .overlay {
            PullDownCatcher(value: language.name,
                            help: language.switching ? "Switching to \(language.name)" : "Language: \(language.name)",
                            menu: menu, onHover: { hovering = $0 }, onOpen: { open = $0 })
        }
    }
}

/// The pull-down's AppKit side (`CardPullDownView`).
@available(macOS 26.0, *)
private struct PullDownCatcher: NSViewRepresentable {
    let value: String
    let help: String
    let menu: () -> NSMenu?
    let onHover: (Bool) -> Void
    let onOpen: (Bool) -> Void

    func makeNSView(context: Context) -> CardPullDownView {
        let view = CardPullDownView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: CardPullDownView, context: Context) {
        view.makeMenu = menu
        view.onHover = onHover
        view.onOpen = onOpen
        if view.accessibilityValue() as? String != value { view.setAccessibilityValue(value) }
        if view.toolTip != help {
            view.toolTip = help
            view.setAccessibilityHelp(help)
        }
    }
}

/// Over the language pull-down: the press, which opens the call's menu at
/// once (a menu opens on the press, and a drag along it to an item and a
/// release there chooses, as on any Mac pull-down), the pointer for the
/// capsule's hover, and the control VoiceOver reads: a pop-up button
/// named Language whose value is the language's full name. Being an
/// AppKit view, a press on it never reaches the card's drag.
///
/// The menu opens under the control, its left edge on the control's, or
/// over it where the screen has no room below: the card's own place is
/// the bottom of the screen, and a menu pushed up by AppKit there covers
/// the control it came from.
@available(macOS 26.0, *)
final class CardPullDownView: NSView {
    var makeMenu: (() -> NSMenu?)?
    var onHover: ((Bool) -> Void)?
    var onOpen: ((Bool) -> Void)?
    /// Between the control and its menu.
    static let gap: CGFloat = 4

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.popUpButton)
        setAccessibilityLabel("Language")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override var acceptsFirstResponder: Bool { true }

    override func mouseDown(with event: NSEvent) { open() }
    override func rightMouseDown(with event: NSEvent) { open() }
    override func keyDown(with event: NSEvent) {
        if [" ", "\r"].contains(event.charactersIgnoringModifiers ?? "") || event.keyCode == 125 { open() } else { super.keyDown(with: event) }
    }
    override func accessibilityPerformPress() -> Bool { open() }
    override func accessibilityPerformShowMenu() -> Bool { open() }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }

    /// Where the menu's top-left corner goes, in this view: under it, or
    /// over it when a menu `height` tall has no room below on `visible`
    /// (the screen's, without the Dock) from `frame` (this view's, on
    /// screen). Unflipped, as the view is.
    static func menuOrigin(height: CGFloat, frame: NSRect, visible: NSRect) -> NSPoint {
        if frame.minY - gap - height >= visible.minY { return NSPoint(x: 0, y: -gap) }
        return NSPoint(x: 0, y: frame.height + gap + height)
    }

    @discardableResult
    func open() -> Bool {
        guard let menu = makeMenu?() else { return false }
        var at = NSPoint(x: 0, y: -Self.gap)
        if let window, let visible = window.screen?.visibleFrame {
            let frame = window.convertToScreen(convert(bounds, to: nil))
            at = Self.menuOrigin(height: menu.size.height, frame: frame, visible: visible)
        }
        onOpen?(true)
        // Returns when the menu has closed, its item chosen or not.
        menu.popUp(positioning: nil, at: at, in: self)
        onOpen?(false)
        // The pointer may have left while the menu had it, unseen.
        if let window {
            onHover?(bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)))
        }
        return true
    }
}

/// A failed call's card's one control: Close, one of the row's circles
/// (`RowCircle`), an xmark in the symbols' 11pt medium. The card stays
/// until it is closed or another card takes its place
/// (`VoiceCallCard.open`): what it says is why the call ended, and a card
/// gone by itself while the person looked away would leave them not
/// knowing.
@available(macOS 26.0, *)
private struct CardCloseButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            RowCircle(lit: false, hovering: hovering) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .medium))
            }
        }
        .buttonStyle(PressScale())
        .onHover { hovering = $0 }
        .help("Close")
        .accessibilityLabel("Close")
    }
}

/// The words area's line for an agent too old to take messages from the
/// call (`VoiceCallModel.outdated`): what it can't do, in the turn's large
/// type and grey, as a failure is, and the button that opens what the
/// sidebar's warning opens (`AgentUpdateNotice`), off itself.
@available(macOS 26.0, *)
private struct OutdatedAgentLine: View {
    let outdated: VoiceCallModel.Outdated
    @State private var anchor = PopoverAnchor()

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(outdated.says)
                .font(CaptionLine.font)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                guard let view = anchor.view else { return }
                AgentUpdateNotice.shared.show([outdated.reporter], from: view)
            } label: {
                Label(outdated.button, systemImage: "exclamationmark.triangle")
            }
            .controlSize(.small)
            .tint(Color(nsColor: .systemOrange))
            .background(PopoverAnchorView(anchor: anchor))
            .help("Which version it needs, and its release notes")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The voice's download on the call card (`VoiceSetupLook.cardLine`),
/// where the words go while no turn is. For someone not offered the voice
/// yet, once: "Get the better voice (843 MB)" in the turn's large type and
/// grey, as an agent too old is, Supertonic's licence under it (shown
/// before it is downloaded), then Download, the card's grey pill, and Not
/// Now, plain as Later is. While the voice comes down: one quiet line at
/// the foot of the area, "Better voice downloading, 64%", in the row
/// label's type, its number rolling on; gone once it is here, as the call
/// takes the voice between turns. Reads `VoiceSetup` itself, so a new count
/// draws this line again and not the card.
@available(macOS 26.0, *)
private struct VoiceSetupCardLine: View {
    let model: VoiceCallModel
    @ReduceMotion private var reduceMotion

    /// Whether this Mac is offered the voice, read once.
    static let offered = VoiceSetupRules.isOffered

    var body: some View {
        let setup = VoiceSetup.shared
        let left = VoiceSetupLook.bytesToGet([(ready: setup.supertonicReady, bytes: VoiceModel.supertonic.downloadBytes),
                                              (ready: setup.nemotronReady, bytes: VoiceModel.nemotron.downloadBytes)])
        switch VoiceSetupLook.cardLine(setup.phase, offered: Self.offered, offerOpen: model.voiceOfferOpen,
                                       pressedHere: model.voiceOfferTaken, bytesToGet: left) {
        case .offer(let bytes):
            offer(bytes)
        case .text(let text):
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .contentTransition(reduceMotion ? .opacity : .numericText())
                .animation(reduceMotion ? nil : .smooth(duration: 0.3), value: text)
                .modifier(CardDim())
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        case nil:
            EmptyView()
        }
    }

    private func offer(_ bytes: Int64) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Group {
                Text(VoiceSetupLook.offerTitle(bytes: bytes))
                    .font(CaptionLine.font)
                    .lineLimit(1)
                Text(LocalizedStringKey(VoiceSetupLook.offerNote(licenceLink: VoiceModel.supertonic.licenceLink)))
                    .font(.system(size: 11))
                    .lineLimit(1)
            }
            .foregroundStyle(.secondary)
            .modifier(CardDim())
            HStack(spacing: 12) {
                CallPill(title: "Download", symbol: "arrow.down", color: Color.primary.opacity(0.1), foreground: .primary,
                         hint: "Downloads the voice from Hugging Face. Calls take it between turns once it is here") {
                    model.voiceOfferTaken = true
                    model.voiceOfferOpen = false
                    VoiceSetup.shared.start()
                }
                Button("Not Now") { model.voiceOfferOpen = false }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        // Offered once: from now on no card offers it again, answered or
        // not (Settings, the Setup popover and the titlebar still have it).
        .onAppear { UserDefaults.standard.set(true, forKey: VoiceSetupLook.offeredKey) }
    }
}

/// Where an AppKit popover hangs off a SwiftUI view: the view behind it.
@MainActor
private final class PopoverAnchor {
    weak var view: NSView?
}

private struct PopoverAnchorView: NSViewRepresentable {
    let anchor: PopoverAnchor
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }
    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
}

/// A button that gives a little under the finger.
@available(macOS 26.0, *)
private struct PressScale: ButtonStyle {
    @ReduceMotion private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        // With Reduce Motion it dims instead of shrinking.
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.92 : 1)
            .opacity(configuration.isPressed && reduceMotion ? 0.7 : 1)
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.18), value: configuration.isPressed)
    }
}

/// The card's main control, as a call's is: a red pill with the hang-up
/// glyph, 26pt high as every button in the row. Was a grey glyph
/// (2026-12-11).
@available(macOS 26.0, *)
private struct EndButton: View {
    /// The tooltip, with the shortcut; VoiceOver says it without.
    let help: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "phone.down.fill")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 26)
                .background(Capsule().fill(Color(nsColor: .systemRed).opacity(hovering ? 1 : 0.88)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel("End call")
    }
}

/// A button in the row with words on it: Decline, Accept, Close, Call Back,
/// End & Answer.
@available(macOS 26.0, *)
private struct CallPill: View {
    let title: String
    let symbol: String?
    let color: Color
    var foreground: Color = .white
    /// What it does, for VoiceOver, where the title doesn't say.
    var hint: String?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                    .fixedSize()
            }
            .foregroundStyle(foreground)
            .padding(.horizontal, 12)
            .frame(height: 26)
            .background(Capsule().fill(color).opacity(hovering ? 1 : 0.9))
            .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityHint(hint ?? "")
    }
}

extension View {
    /// Matched with the same id elsewhere, so one glides into the other, or
    /// not at all (`on`: Reduce Motion has them swap in place).
    @ViewBuilder
    fileprivate func glide(id: String, in namespace: Namespace.ID, on: Bool) -> some View {
        if on { matchedGeometryEffect(id: id, in: namespace) } else { self }
    }
}

/// The card's edges, which resize it: the left and right sides make it
/// wider, and with its history open the top makes the history taller, the
/// top corners both. Its bottom stays where it is, as it does when the
/// history opens, so the row and its buttons never move. The body of the
/// card still moves it (`VoiceCallCard.drag`): an edge is a band 5pt in
/// from the card's edge and 4pt out past it, about as much as a window's.
///
/// Drawn by nothing: the pointer's shape says where an edge is
/// (`VoiceCallCard.followPointer`). Not in VoiceOver's view: the card works
/// the same at any size, and its size is only for the eyes.
@available(macOS 26.0, *)
final class CardEdges: NSView {
    enum Edge: Equatable {
        case left, right, top, topLeft, topRight
        var movesLeft: Bool { self == .left || self == .topLeft }
        var movesRight: Bool { self == .right || self == .topRight }
        var movesTop: Bool { self == .top || self == .topLeft || self == .topRight }
    }

    static let inside: CGFloat = 5
    static let outside: CGFloat = 4
    /// How far along each edge from a top corner the corner reaches: about
    /// the card's rounding.
    static let corner: CGFloat = 16

    /// Which edges can be dragged now (`VoiceCallCard.offeredEdges`).
    var offers: () -> (sides: Bool, top: Bool) = { (false, false) }
    /// Pressed, with the click count: two is a double-click.
    var onPress: ((Edge, Int) -> Void)?
    var onDrag: (() -> Void)?
    var onRelease: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// The edge at a point in this view, if there is one there now.
    func edge(at point: NSPoint) -> Edge? {
        let offered = offers()
        guard offered.sides || offered.top else { return nil }
        let card = bounds.insetBy(dx: CardHostingView.margin, dy: CardHostingView.margin)
        let inside = Self.inside, outside = Self.outside, corner = Self.corner
        // Nothing past the bottom: it stays.
        guard point.x >= card.minX - outside, point.x <= card.maxX + outside, point.y >= card.minY,
              point.y <= card.maxY + (offered.top ? outside : 0) else { return nil }
        if offered.top, point.y >= card.maxY - corner {
            if point.x <= card.minX + corner { return .topLeft }
            if point.x >= card.maxX - corner { return .topRight }
        }
        if offered.top, point.y >= card.maxY - inside { return .top }
        guard offered.sides else { return nil }
        if point.x <= card.minX + inside { return .left }
        if point.x >= card.maxX - inside { return .right }
        return nil
    }

    /// Never found by hit-testing on its own: only for a press on an edge
    /// (`CardHostingView.hitTest`).
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    private var held = false

    override func mouseDown(with event: NSEvent) {
        guard let edge = edge(at: convert(event.locationInWindow, from: nil)) else { return }
        held = true
        onPress?(edge, event.clickCount)
    }

    override func mouseDragged(with event: NSEvent) {
        if held { onDrag?() }
    }

    override func mouseUp(with event: NSEvent) {
        guard held else { return }
        held = false
        onRelease?()
    }

    /// A scroll on an edge is the card's, as it was before there were
    /// edges: the history's, which scrolls under it.
    override func scrollWheel(with event: NSEvent) {
        guard let host = superview as? CardHostingView else { return }
        let point = host.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow
        host.cardHit(point)?.scrollWheel(with: event)
    }
}

/// Hosts the card with a clear margin round it for the glass's shadow, and
/// lets clicks in that margin through to what is under it.
@available(macOS 26.0, *)
final class CardHostingView: NSHostingView<VoiceCallCardView> {
    /// Room for the card's soft shadow, which reaches about 36pt below it
    /// (18pt of blur, 9pt down): 24 cut an earlier one off at the bottom.
    static let margin: CGFloat = 40
    /// The card's size changed: its window follows (`VoiceCallCard.fit`).
    var onSizeChange: (() -> Void)?
    /// The edges that resize the card, asked first for a press, whatever
    /// SwiftUI has put above them since (the history's scroll view).
    var edges: CardEdges?

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let edges, edges.edge(at: edges.convert(point, from: superview)) != nil { return edges }
        return cardHit(point)
    }

    /// What is under a point in the card, edges aside.
    func cardHit(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard bounds.insetBy(dx: Self.margin, dy: Self.margin).contains(local) else { return nil }
        return super.hitTest(point)
    }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        // After this layout pass, not inside it.
        DispatchQueue.main.async { [weak self] in self?.onSizeChange?() }
    }

    /// The panel never becomes key, so the first click is the one that counts
    /// (End Call, a drag).
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
}
