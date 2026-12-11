#if DEBUG
import AppKit
import Observation
import SwiftUI

/// What a voice call shows (`VoiceCall`): a card of glass in a small window
/// of its own that floats above every app, on every Space and over full-screen
/// apps, so the call stays in view whatever is in front. It holds the
/// conversation as captions: what is being said now, large, and the line
/// before it, small, above. Words fade in as they are heard: Claude's as the
/// voice reaches them (`VoiceSpeaker.spokenSoFar`), the user's as speech
/// recognition hears them.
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
    /// The moon: asleep, or awake again (`VoiceCall.toggleSleep`).
    var onSleep: (() -> Void)?
    let model = VoiceCallModel()
    private var host: CardHostingView?
    private var panel: NSPanel?
    private var dragFrom: (mouse: NSPoint, origin: NSPoint)?
    /// A shrink of the window waiting for the card's animation (`fit`).
    private var shrink: DispatchWorkItem?
    private var ticker: Timer?
    /// Where the titlebar's call button is on screen, while it can be seen;
    /// set by the app (`AppDelegate.voiceCallButtonFrame`). Asleep, the card
    /// shrinks into it; with no button in view the whole card stays, as it
    /// is (`VoiceText.cardPlace`).
    static var buttonFrame: (() -> NSRect?)?
    /// Shrunk into the call button and out of sight, asleep.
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
    /// next call, across launches. Debug builds only, like the call.
    private static let placeKey = "VoiceCallCardTopLeft"

    /// Shows the card in its floating window: where it was left last time,
    /// or in the bottom-left corner of the screen that `area` (the session's
    /// main area) is on. Not the top right, where the Mac's notifications
    /// come in, and not the top middle, where it began (2026-12-11).
    func open(title: String, over area: NSView?) {
        model.title = title
        model.onClose = { [weak self] in self?.onClose?() }
        model.onSleep = { [weak self] in self?.onSleep?() }
        model.onDrag = { [weak self] _ in self?.drag() }
        model.onDragEnded = { [weak self] in self?.dragEnded() }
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
        self.host = host
        self.panel = panel
        let screen = area?.window?.screen ?? NSApp.keyWindow?.screen ?? NSScreen.main
        panel.setFrameTopLeftPoint(Self.startingTopLeft(size: size, screen: screen))
        panel.orderFrontRegardless()
        model.shown = true
        let ticker = Timer(timeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(ticker, forMode: .common)
        self.ticker = ticker
        // Asleep, where the card goes follows whether the button can be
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
    }

    // MARK: Asleep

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

    /// Awake: the card. Asleep: shrunk into the call button when it can be
    /// seen, and otherwise the card as it is, never gone with the mic on.
    private func place() {
        guard let panel, model.shown else { return }
        let button = Self.buttonFrame?()
        switch VoiceText.cardPlace(asleep: model.state == .sleeping, buttonInView: button != nil) {
        case .inButton:
            if !inButton, let button { shrink(panel, into: button) }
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
        model.docked = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.reduceMotion ? 0.2 : Self.dockDuration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.2, 1)
            if !Self.reduceMotion {
                panel.animator().setFrameOrigin(NSPoint(x: button.midX - size.width / 2, y: button.midY - size.height / 2))
            }
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.moves == move, self.inButton, self.panel === panel else { return }
                panel.orderOut(nil)
                panel.setFrameOrigin(resting)
            }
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
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Self.reduceMotion ? 0.2 : Self.dockDuration
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1)
            panel.animator().setFrameOrigin(resting)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.moves == move else { return }
                self.growing = false
            }
        }
    }

    private static func startingTopLeft(size: NSSize, screen: NSScreen?) -> NSPoint {
        if let saved = UserDefaults.standard.string(forKey: placeKey) {
            let point = NSPointFromString(saved)
            // Only where some screen still has the card's top-left corner in
            // view: the window's corner is the margin out from it, and above
            // the visible frame once the card is up at the menu bar.
            let card = NSPoint(x: point.x + CardHostingView.margin, y: point.y - CardHostingView.margin)
            if NSScreen.screens.contains(where: { $0.visibleFrame.insetBy(dx: -1, dy: -1).contains(card) }) {
                return point
            }
        }
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // The card 16pt in from the corner, its window's clear margin past it.
        let inset = 16 - CardHostingView.margin
        return NSPoint(x: visible.minX + inset, y: visible.minY + inset + size.height)
    }

    /// Dragged anywhere on the card: the window follows the pointer, measured
    /// on the screen. The gesture's own translation is in the window's
    /// coordinates, which move with the window as it is dragged.
    private func drag() {
        guard let panel else { return }
        let mouse = NSEvent.mouseLocation
        if dragFrom == nil { dragFrom = (mouse, panel.frame.origin) }
        guard let from = dragFrom else { return }
        var origin = NSPoint(x: from.origin.x + mouse.x - from.mouse.x,
                             y: from.origin.y + mouse.y - from.mouse.y)
        // Kept where it can be grabbed again: the card's top on a screen.
        let frame = NSRect(origin: origin, size: panel.frame.size)
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? panel.screen
        if let visible = screen?.visibleFrame {
            let margin = CardHostingView.margin
            origin.x = min(max(origin.x, visible.minX - margin), visible.maxX - frame.width + margin)
            origin.y = min(max(origin.y, visible.minY - frame.height + 80), visible.maxY - frame.height + margin)
        }
        panel.setFrameOrigin(origin)
    }

    private func dragEnded() {
        dragFrom = nil
        guard let panel else { return }
        let topLeft = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        UserDefaults.standard.set(NSStringFromPoint(topLeft), forKey: Self.placeKey)
    }

    /// The card grew or shrank (a caption, a note): the window takes its new
    /// size, its top staying put so the card grows downwards.
    ///
    /// Growing is at once, so the card's animation has room; shrinking waits
    /// for the animation to finish, so the window doesn't cut the card off
    /// while it is still on its way.
    private func fit() {
        guard let panel, let host else { return }
        let size = host.fittingSize
        guard size != panel.frame.size else { return }
        if size.height < panel.frame.height {
            shrink?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.resize(to: host.fittingSize) }
            shrink = work
            DispatchQueue.main.asyncAfter(deadline: .now() + Motion.opening, execute: work)
        } else {
            shrink?.cancel()
            resize(to: size)
        }
    }

    /// The card's edge nearer the middle of the screen moves, the other
    /// stays: in the lower half it grows upwards, so a card in a bottom
    /// corner doesn't run off the screen.
    private func resize(to size: NSSize) {
        guard let panel, size != panel.frame.size else { return }
        let visible = (panel.screen ?? NSScreen.main)?.visibleFrame
        let lowerHalf = visible.map { panel.frame.midY < $0.midY } ?? false
        let y = lowerHalf ? panel.frame.minY : panel.frame.maxY - size.height
        panel.setFrame(NSRect(x: panel.frame.minX, y: y, width: size.width, height: size.height), display: true)
    }

    /// How long nothing has been said, and nobody talking, before the
    /// captions step back and the card is about listening.
    private static let quietAfter: TimeInterval = 6

    private func tick() {
        if let levels = levels?() {
            model.micLevel = Self.meter(levels.mic)
            model.voiceLevel = Self.meter(levels.voice)
        }
        if model.micLevel > 0.3 { model.lastActivity = Date() }
        let quiet = model.state == .sleeping
            || (model.state == .listening && Date().timeIntervalSince(model.lastActivity) > Self.quietAfter)
        if quiet != model.quiet { model.quiet = quiet }
        if model.state == .speaking, let text = spoken?(), !text.isEmpty {
            model.claudeSaid(text)
        }
    }

    /// dBFS to 0...1 for the meter: -55 and below is nothing, -15 is full.
    private static func meter(_ db: Float) -> CGFloat {
        CGFloat(min(1, max(0, (db + 55) / 40)))
    }

    func show(state: VoiceCall.State) {
        if state == .thinking || state == .speaking { model.note = nil }
        if state != model.state { model.lastActivity = Date() }
        model.state = state
        place()
    }
    func heard(_ words: String) { model.youSaid(words, final: false) }
    func you(_ turn: String) { model.youSaid(turn, final: true) }
    func latency(_ seconds: Double) { model.latency = seconds }
    /// Talked to while asleep: a soft pulse, and how to wake it.
    func hintAsleep() {
        model.note = "Say \u{201C}Hey Claude\u{201D} to wake me."
        model.pulse += 1
    }
    func note(_ text: String) { model.note = text }

    /// The header says what the call is doing for a moment, in place of its
    /// state: sending to Claude Code. In the same place and size, so the
    /// card doesn't grow. It used to be a note under the captions with the
    /// whole message, and the card jumped taller with each send (2026-12-11).
    func activity(_ activity: VoiceCallModel.Activity) {
        activityToken += 1
        activityShownAt = Date()
        model.activity = activity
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
        ticker?.invalidate()
        ticker = nil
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
        DispatchQueue.main.asyncAfter(deadline: .now() + Motion.closing + 0.05) {
            panel?.orderOut(nil)
            panel?.contentView = nil
        }
    }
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
}

/// The card's state, for the view.
@available(macOS 26.0, *)
@MainActor
@Observable
final class VoiceCallModel {
    var title = ""
    var state: VoiceCall.State = .starting
    var shown = false
    var note: String?
    var latency: Double?
    var micLevel: CGFloat = 0
    var voiceLevel: CGFloat = 0
    /// Nothing said for a while and nobody talking: the captions step back
    /// and the wave comes forward (`VoiceCallCard.tick`).
    var quiet = false
    /// The last word, change of state or loud moment.
    var lastActivity = Date()
    /// Counted up to make the card pulse once (`hintAsleep`).
    var pulse = 0
    /// Shrinking into the call button, or out of it.
    var docked = false
    /// Shown in the header in place of the state while it lasts.
    var activity: Activity?

    enum Activity: Equatable {
        case sending, drafting
        var label: String { self == .sending ? "Sending to Claude Code" : "Typing for Claude Code" }
        var symbol: String { self == .sending ? "paperplane.fill" : "keyboard" }
    }
    /// The conversation, oldest first; the last four are drawn, and what
    /// fits of them shown (`VoiceCallCardView.captions`).
    var lines: [Line] = []
    var onClose: (() -> Void)?
    var onSleep: (() -> Void)?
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
    }

    private var nextID = 0

    /// What the user is saying, so far or in all.
    func youSaid(_ text: String, final: Bool) {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return }
        lastActivity = Date()
        if let last = lines.last, last.who == .you, !last.final {
            lines[lines.count - 1].words = merged(last.words, words)
            lines[lines.count - 1].final = final
        } else {
            append(.you, words, final: final)
        }
    }

    /// What Claude has said of its reply so far.
    func claudeSaid(_ text: String) {
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return }
        if let last = lines.last, last.who == .claude, !last.final {
            // Only ever grows: a stop or a pause reads as nothing played.
            guard words.count >= last.words.count else { return }
            if words.count > last.words.count { lastActivity = Date() }
            lines[lines.count - 1].words = merged(last.words, words)
        } else {
            append(.claude, words, final: false)
        }
    }

    /// The reply is over: the next words start a line of their own.
    func endClaudeLine() {
        guard let last = lines.last, last.who == .claude else { return }
        lines[lines.count - 1].final = true
    }

    private func append(_ who: Line.Who, _ words: [String], final: Bool) {
        // A line of Claude's still open ends with the user's next words.
        if let last = lines.last, !last.final { lines[lines.count - 1].final = true }
        let now = Date()
        let delays = Self.stagger(words.count)
        nextID += 1
        let line = Line(id: nextID, who: who, words: words.enumerated().map { index, word in
            nextID += 1
            return Word(id: nextID, text: word, appeared: now.addingTimeInterval(delays[index]))
        }, final: final)
        lines.append(line)
        if lines.count > 6 { lines.removeFirst(lines.count - 6) }
    }

    /// The new words against those shown, so that only what is really new
    /// comes in and the rest stays exactly where it is.
    ///
    /// Speech recognition revises its guess as it hears more: a word's
    /// capital or full stop changes, a word is put in or taken out early in
    /// the sentence. Matched by place alone (until 2026-12-11), one word put
    /// in early made every word after it new, and the whole sentence came in
    /// again. Now the words the old and new guesses share at their start
    /// and at their end are kept, compared without case or punctuation
    /// (`VoiceCallModel.same`), and only the words between them change:
    /// those in a place already shown swap quietly, and only words past the
    /// end of what was shown come in.
    private func merged(_ old: [Word], _ new: [String]) -> [Word] {
        let now = Date()
        var prefix = 0
        while prefix < old.count, prefix < new.count, Self.same(old[prefix].text, new[prefix]) { prefix += 1 }
        var suffix = 0
        while suffix < old.count - prefix, suffix < new.count - prefix,
              Self.same(old[old.count - 1 - suffix].text, new[new.count - 1 - suffix]) { suffix += 1 }
        var result: [Word] = []
        for index in 0..<prefix {
            var word = old[index]
            word.text = new[index]
            result.append(word)
        }
        let oldMiddle = old.count - prefix - suffix
        let changed = Array(new[prefix..<(new.count - suffix)])
        let delays = Self.stagger(changed.count)
        for (offset, text) in changed.enumerated() {
            nextID += 1
            // In a place already shown, or put in before words that stay:
            // a revision. Past the end of what was shown: new.
            let revised = offset < oldMiddle || suffix > 0
            result.append(Word(id: nextID, text: text, appeared: now.addingTimeInterval(delays[offset]), revised: revised))
        }
        for index in (old.count - suffix)..<old.count {
            var word = old[index]
            word.text = new[new.count - (old.count - index)]
            result.append(word)
        }
        return result
    }

    /// When each of `count` words arriving together starts coming in: one
    /// after another, 45 ms apart, the whole of them under 0.4 s however
    /// many there are. Speech recognition hands over words a few at a time.
    static func stagger(_ count: Int) -> [TimeInterval] {
        guard count > 1 else { return Array(repeating: 0, count: count) }
        let gap = min(0.045, 0.4 / Double(count - 1))
        return (0..<count).map { Double($0) * gap }
    }

    /// The same word, but for its case and the punctuation round it.
    static func same(_ a: String, _ b: String) -> Bool {
        func bare(_ word: String) -> String {
            word.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.symbols))
        }
        return bare(a) == bare(b)
    }
}

// MARK: - The view

@available(macOS 26.0, *)
struct VoiceCallCardView: View {
    let model: VoiceCallModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Springs with no bounce, as the system's own moves are: the card
    /// coming and going, a note, a change of state.
    private static let settle = Animation.smooth(duration: 0.35)
    /// For the captions as words come in: the stream drifting up as a line
    /// wraps or a new one starts. Gentle, as lyrics scroll.
    static let flow = Animation.smooth(duration: 0.5)
    /// Small and quiet (2026-12-11: 520 wide with 19pt words was too much).
    static let width: CGFloat = 420
    static let radius: CGFloat = 18

    var body: some View {
        styled
            .animation(Self.flow, value: model.lines)
            .animation(Self.settle, value: model.note)
            .animation(Self.settle, value: model.state)
            .animation(Self.settle, value: model.activity)
            // Stepping back is slow and calm; coming forward again is quick.
            .animation(model.quiet ? .smooth(duration: 1.0) : Self.flow, value: model.quiet)
            // Asleep: the whole card steps back, and comes forward for a
            // moment when it is talked to (`hintAsleep`).
            .keyframeAnimator(initialValue: 0.0, trigger: model.pulse) { [model] view, lift in
                view
                    .opacity(model.shown ? (model.state == .sleeping ? 0.72 + 0.28 * lift : 1) : 0)
                    .scaleEffect(1 + 0.012 * lift)
            } keyframes: { _ in
                CubicKeyframe(1, duration: 0.35)
                CubicKeyframe(1, duration: 0.6)
                CubicKeyframe(0, duration: 0.9)
            }
            // Into the call button and out of it, as the window moves there
            // (`VoiceCallCard.shrink`).
            .scaleEffect(model.docked && !reduceMotion ? 0.1 : 1)
            .opacity(model.docked ? 0 : 1)
            .animation(.smooth(duration: 0.4), value: model.docked)
            .scaleEffect(model.shown || reduceMotion ? 1 : 0.97, anchor: .top)
            .offset(y: model.shown || reduceMotion ? 0 : -6)
            .blur(radius: model.shown || reduceMotion ? 0 : 3)
            .animation(model.shown ? .smooth(duration: 0.4) : .smooth(duration: 0.22), value: model.shown)
            .padding(CardHostingView.margin)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            captions
                // Quiet: the last words stay readable, well back.
                .opacity(model.quiet ? 0.32 : 1)
            if let note = model.note {
                Text(note)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
        .frame(width: Self.width, alignment: .leading)
    }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
    }

    /// The system's popover material, blurring what is behind the window: a
    /// soft grey in dark, not the near black the glass made of a dark
    /// desktop (2026-12-11), with a faint edge as a popover has, and a close
    /// shadow for its edge and a soft one to lift it, inside the clear margin
    /// (`CardHostingView.margin`).
    private var styled: some View {
        content
            .background { CardMaterial(radius: Self.radius) }
            .overlay { shape.strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5) }
            .shadow(color: .black.opacity(0.08), radius: 1, y: 0.5)
            .shadow(color: .black.opacity(0.16), radius: 12, y: 5)
            .contentShape(shape)
            // Dragged anywhere on the card, its window follows (`VoiceCallCard.drag`).
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .global)
                .onChanged { model.onDrag?($0.translation) }
                .onEnded { _ in model.onDragEnded?() })
    }

    private var header: some View {
        HStack(spacing: 8) {
            Group {
                if let activity = model.activity {
                    Image(systemName: activity.symbol)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                } else if model.state == .sleeping {
                    Image(systemName: "moon.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                } else {
                    VoiceMeter(state: model.state, mic: model.micLevel, voice: model.voiceLevel)
                        .transition(.opacity)
                }
            }
            .frame(width: 18, height: 14)
            Text(model.activity?.label ?? model.state.rawValue)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(model.quiet ? .primary : .secondary)
                .contentTransition(.opacity)
            Text(model.title)
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .lineLimit(1)
            Spacer(minLength: 8)
            if let latency = model.latency {
                Text(String(format: "%.1f s", latency))
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .help("How long after you stopped talking the voice began")
                    .contentTransition(.numericText())
            }
            SleepButton(asleep: model.state == .sleeping, action: { model.onSleep?() })
            EndButton(action: { model.onClose?() })
        }
        .frame(height: 26)
    }

    /// The transcript as one stream, like a song's lyrics on screen: every
    /// line in the same type, the newest words coming in at the bottom and
    /// the stream drifting up, older lines fading by opacity alone towards
    /// the top. Four lines high, always, so the card keeps its size while
    /// the words move (2026-12-11: before, the line in front was larger and
    /// the one before smaller, and the card grew with each).
    static let captionsHeight: CGFloat = 4 * CaptionLine.lineHeight
    /// How far past the text, left and right, the captions' clip and fade
    /// reach, into the card's padding. A word blurring in at the end of a
    /// line spreads a few points past it; clipped at the text's own edge it
    /// showed a hard cut on the right, where the newest words are
    /// (2026-12-11).
    static let captionsBleed: CGFloat = 12

    @ViewBuilder
    private var captions: some View {
        let shown = Array(model.lines.suffix(5))
        if !shown.isEmpty {
            VStack(alignment: .leading, spacing: CaptionLine.gap) {
                ForEach(shown) { line in
                    // A new line's words blur in one by one (`BlurIn`),
                    // so the line itself just arrives.
                    CaptionLine(line: line)
                        .transition(.asymmetric(insertion: .identity, removal: .opacity))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Self.captionsBleed)
            .frame(height: Self.captionsHeight, alignment: .bottom)
            .clipped()
            .mask {
                LinearGradient(stops: [
                    .init(color: .black.opacity(0), location: 0),
                    .init(color: .black.opacity(0.35), location: 0.22),
                    .init(color: .black.opacity(0.7), location: 0.5),
                    .init(color: .black, location: 0.76),
                ], startPoint: .top, endPoint: .bottom)
            }
            .padding(.horizontal, -Self.captionsBleed)
            .padding(.top, 6)
            .transition(.opacity)
        }
    }
}

/// One line of the conversation, its words fading in from when each was
/// heard. The line in front is large; the one before it steps back.
@available(macOS 26.0, *)
private struct CaptionLine: View {
    let line: VoiceCallModel.Line
    /// Every line's type, one size for all.
    static let size: CGFloat = 14
    static let spacing: CGFloat = 3
    /// The space between two lines of the conversation.
    static let gap: CGFloat = 4
    /// A line of text, for the stream's height.
    static var lineHeight: CGFloat {
        ceil(NSFont.systemFont(ofSize: size).boundingRectForFont.height * 0.95) + spacing
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let newest = line.words.map(\.appeared).max() ?? .distantPast
        // Runs only while a word is still coming in.
        TimelineView(.animation(paused: Date().timeIntervalSince(newest) > BlurIn.duration + 0.05)) { context in
            text
                .font(.system(size: Self.size))
                .foregroundStyle(line.who == .claude ? Color.primary : Color.secondary)
                .lineSpacing(Self.spacing)
                .textRenderer(BlurIn(now: context.date.timeIntervalSinceReferenceDate, still: reduceMotion))
                // A word coming in is the renderer's to show: the text itself
                // must not cross-fade with each one.
                .contentTransition(.identity)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityLabel(line.words.map(\.text).joined(separator: " "))
    }

    /// The line's words, each marked with when it appeared (`WordTime`).
    private var text: Text {
        var result = Text("")
        for (index, word) in line.words.enumerated() {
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
/// (`VoiceCallModel.stagger`), and a word changed in place more quietly
/// still. The text is laid out
/// whole and only drawn word by word, so a word coming in never
/// moves the ones around it. With Reduce Motion a word only fades in.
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
    var displayPadding: EdgeInsets { EdgeInsets(top: 10, leading: 10, bottom: 10, trailing: 10) }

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
    let mic: CGFloat
    let voice: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion || state == .ended)) { context in
            let time = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 2) {
                ForEach(0..<5, id: \.self) { index in
                    Capsule()
                        .fill(.secondary)
                        .frame(width: 2.5, height: 3 + 13 * height(index, time))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(.easeOut(duration: 0.12), value: mic)
        .animation(.easeOut(duration: 0.12), value: voice)
    }

    /// 0...1 for bar `index` at `time`.
    private func height(_ index: Int, _ time: TimeInterval) -> CGFloat {
        // The middle bars stand taller than the outer ones.
        let shape: [CGFloat] = [0.55, 0.85, 1, 0.85, 0.55]
        let wobble = CGFloat(0.75 + 0.25 * sin(time * 9 + Double(index) * 1.7))
        switch state {
        case .listening: return shape[index] * mic * wobble
        case .speaking: return shape[index] * max(voice, 0.08) * wobble
        case .thinking, .starting:
            return 0.15 + 0.25 * CGFloat((sin(time * 4 - Double(index) * 0.8) + 1) / 2)
        case .sleeping:
            // Barely breathing.
            return 0.08 + 0.1 * CGFloat((sin(time * 1.2 - Double(index) * 0.6) + 1) / 2)
        case .ended: return 0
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

/// Beside the red pill: the moon that puts the voice to sleep, filled
/// while it is asleep, and a click wakes it.
@available(macOS 26.0, *)
private struct SleepButton: View {
    let asleep: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            // Filled either way (2026-12-11: the outline read as thin); lit
            // and on a stronger fill while asleep.
            Image(systemName: "moon.fill")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(asleep ? Color.primary : Color.secondary)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 26, height: 22)
                .background(Capsule().fill(Color.primary.opacity(asleep ? 0.14 : (hovering ? 0.08 : 0.04))))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .onHover { hovering = $0 }
        .help(asleep ? "Wake" : "Sleep")
        .accessibilityLabel(asleep ? "Wake" : "Sleep")
    }
}

/// A button that gives a little under the finger.
@available(macOS 26.0, *)
private struct PressScale: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.18), value: configuration.isPressed)
    }
}

/// The card's main control, as a call's is: a red pill with the hang-up
/// glyph, 28pt high as every control. Was a grey glyph (2026-12-11).
@available(macOS 26.0, *)
private struct EndButton: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: "phone.down.fill")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 34, height: 22)
                .background(Capsule().fill(Color(nsColor: .systemRed).opacity(hovering ? 1 : 0.88)))
                .contentShape(Capsule())
        }
        .buttonStyle(PressScale())
        .onHover { hovering = $0 }
        .help("End Call (\u{2303}\u{2318}T)")
        .accessibilityLabel("End Call")
    }
}

/// Hosts the card with a clear margin round it for the glass's shadow, and
/// lets clicks in that margin through to what is under it.
@available(macOS 26.0, *)
final class CardHostingView: NSHostingView<VoiceCallCardView> {
    /// Room for the card's soft shadow, which reaches about 34pt below it
    /// (14pt of blur, 6pt down): 24 cut it off at the bottom.
    static let margin: CGFloat = 40
    /// The card's size changed: its window follows (`VoiceCallCard.fit`).
    var onSizeChange: (() -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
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
#endif
