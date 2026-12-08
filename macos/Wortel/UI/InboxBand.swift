import AppKit
import Observation

/// The inbox on screen: a row in the titlebar ("Inbox", how many are waiting
/// on you), one line per session that wants you, and a hairline, over the
/// window's tree of splits (`MainAreaController`). The session picked is the
/// one in front below it, in its own terminal, answered with its own keys
/// (`docs/decisions.md`, 2026-12-06).
///
/// AppKit, as the sidebar's rows are, and for the same reason: nothing here
/// ever takes the keyboard. A click picks a row and the keyboard stays with
/// (or goes back to) the terminal.
@MainActor
final class InboxBandView: NSView {
    static let rowHeight: CGFloat = 30
    /// Rows the list has room for until its divider is dragged; more
    /// scroll. One height whatever it holds, so the terminal under it never
    /// jumps as rows come and go.
    static let defaultRows = 4
    /// Air above the first row and under the last.
    static let listInset: CGFloat = 4

    let header = InboxHeaderView()
    private let page = FilledView(color: Chrome.content)
    private let scroll = NSScrollView()
    private let rowsView = InboxRowsView()
    private let empty = NSTextField(labelWithString: "Nothing is waiting on you.")
    private let line = FilledView(color: Chrome.hairline)
    private var rowViews: [InboxRowView] = []
    private var ages: Timer?

    private weak var model: InboxModel?
    private weak var home: SessionWindow?

    /// It has the whole area: nothing of a session is under it.
    var fills = false {
        didSet { if fills != oldValue { needsLayout = true } }
    }

    init(model: InboxModel, home: SessionWindow) {
        self.model = model
        self.home = home
        super.init(frame: .zero)
        empty.font = .systemFont(ofSize: 13)
        empty.textColor = .secondaryLabelColor
        empty.alignment = .center
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = rowsView
        rowsView.onPointer = { [weak model] inside in model?.pointerInside = inside }
        for view in [page, header, scroll, empty, line] as [NSView] { addSubview(view) }
        observe()
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// What the band asks of the area until its divider is dragged, with
    /// the hairline under it.
    static var defaultHeight: CGFloat {
        Chrome.titlebarHeight + CGFloat(defaultRows) * rowHeight + 2 * listInset + 1
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        header.frame = NSRect(x: 0, y: 0, width: width, height: Chrome.titlebarHeight)
        let listTop = Chrome.titlebarHeight
        let listFrame = NSRect(x: 0, y: listTop, width: width, height: max(0, bounds.height - listTop - 1))
        page.frame = listFrame
        scroll.frame = listFrame
        line.frame = NSRect(x: 0, y: bounds.height - 1, width: width, height: 1)
        line.isHidden = fills
        let contentHeight = max(listFrame.height,
                                CGFloat(rowViews.count) * Self.rowHeight + 2 * Self.listInset)
        rowsView.frame = NSRect(x: 0, y: 0, width: scroll.contentSize.width, height: contentHeight)
        for (index, row) in rowViews.enumerated() {
            row.frame = NSRect(x: 0, y: Self.listInset + CGFloat(index) * Self.rowHeight,
                               width: rowsView.bounds.width, height: Self.rowHeight)
        }
        // In the middle of the list's room: the whole area at inbox zero.
        let emptySize = empty.intrinsicContentSize
        let room = fills ? NSRect(x: 0, y: listTop, width: width, height: bounds.height - listTop) : listFrame
        empty.frame = NSRect(x: 0, y: room.midY - emptySize.height / 2, width: width,
                             height: emptySize.height)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        ages?.invalidate()
        ages = nil
        guard window != nil else { return }
        // "4 min" moves on its own, and nothing observed says so.
        let timer = Timer(timeInterval: 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        RunLoop.main.add(timer, forMode: .common)
        ages = timer
    }

    // MARK: Contents

    private func observe() {
        withObservationTracking {
            update()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
    }

    private func update() {
        guard let model, let home, let manager = home.manager else { return }
        let rows = model.rows
        let selected = home.selectedID
        let sessions = Dictionary(manager.sessions.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        header.setCount(model.waiting, listed: rows.count)

        while rowViews.count < rows.count {
            let row = InboxRowView()
            rowViews.append(row)
            rowsView.addSubview(row)
        }
        while rowViews.count > rows.count {
            rowViews.removeLast().removeFromSuperview()
        }
        let now = Date()
        for (row, entry) in zip(rowViews, rows) {
            let session = sessions[entry.id]
            row.configure(entry: entry,
                          agent: session?.runningAgent.map(WelcomeModel.displayName) ?? "Terminal",
                          name: session?.name ?? "",
                          age: Self.age(since: entry.since, now: now),
                          selected: entry.id == selected)
            let id = entry.id
            row.onPress = { [weak model] in model?.pick(id) }
        }
        empty.isHidden = !rows.isEmpty
        scroll.isHidden = rows.isEmpty
        needsLayout = true
    }

    /// "now", "4 min", "2 h", "3 d": how long it has been waiting.
    static func age(since: Date, now: Date) -> String {
        let seconds = max(0, now.timeIntervalSince(since))
        if seconds < 60 { return "now" }
        if seconds < 3600 { return "\(Int(seconds / 60)) min" }
        if seconds < 86_400 { return "\(Int(seconds / 3600)) h" }
        return "\(Int(seconds / 86_400)) d"
    }
}

/// The band's row in the titlebar. A titlebar row like a split's along the
/// top: its empty part moves the window and a double-click zooms it, and it
/// makes room for the sidebar's controls and the session's
/// (`MainSplitViewController.updateLeadingInsets`).
@MainActor
final class InboxHeaderView: ChromeBarView {
    private let title = NSTextField(labelWithString: "Inbox")
    private let count = NSTextField(labelWithString: "")

    var leadingClearance: CGFloat = 0 {
        didSet { if leadingClearance != oldValue { needsLayout = true } }
    }
    var trailingClearance: CGFloat = 0 {
        didSet { if trailingClearance != oldValue { needsLayout = true } }
    }

    override init() {
        super.init()
        title.font = .systemFont(ofSize: 13, weight: .medium)
        title.textColor = .labelColor
        count.font = .systemFont(ofSize: 13)
        count.textColor = .secondaryLabelColor
        count.lineBreakMode = .byTruncatingTail
        for label in [title, count] {
            label.translatesAutoresizingMaskIntoConstraints = true
            addSubview(label)
        }
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    /// Only what is blocked on you is counted. A failure or a finished turn
    /// on the list is not waiting on you, and "nothing is waiting" over rows
    /// said the list was empty when it wasn't: then the row says nothing.
    func setCount(_ waiting: Int, listed: Int) {
        let words = waiting > 0 ? "\(waiting) waiting on you" : ""
        if count.stringValue != words {
            count.stringValue = words
            needsLayout = true
        }
    }

    override func layout() {
        super.layout()
        // Over the rows' dots (`InboxRowView`), less the label's own 2pt, so
        // the title starts the column the rows start; or past the window's
        // controls when the sidebar is hidden.
        let x = max(InboxRowView.dotLeading - 2, leadingClearance + 8)
        let titleSize = title.intrinsicContentSize
        // A few points to spare: at its measured width the label clipped its
        // last letter.
        title.frame = backingAlignedRect(
            NSRect(x: x, y: (bounds.height - titleSize.height) / 2,
                   width: ceil(titleSize.width) + 4, height: titleSize.height),
            options: .alignAllEdgesNearest)
        let countX = x + ceil(titleSize.width) + 8
        let end = bounds.width - max(16, trailingClearance + 8)
        let countSize = count.intrinsicContentSize
        count.frame = backingAlignedRect(
            NSRect(x: countX, y: (bounds.height - countSize.height) / 2,
                   width: max(0, end - countX), height: countSize.height),
            options: .alignAllEdgesNearest)
    }
}

/// The rows' scrolling content. Says when the pointer comes and goes, so the
/// rows hold still under it (`InboxQueue.shown`).
@MainActor
final class InboxRowsView: NSView {
    var onPointer: (Bool) -> Void = { _ in }
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { onPointer(true) }
    override func mouseExited(with event: NSEvent) { onPointer(false) }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Closed with the pointer on it: it never heard the pointer leave.
        if window == nil { onPointer(false) }
    }
}

/// One session in the list: its dot, its agent, its name, what it said, and
/// how long it has waited. Picked, it is the session in front: the grey of a
/// selected sidebar row, never the accent, since the keyboard is the
/// terminal's.
@MainActor
final class InboxRowView: NSView {
    /// Where the text starts, with the dot before it.
    static let textLeading: CGFloat = 36
    /// Where the dot starts.
    static let dotLeading: CGFloat = 20
    static let agentWidth: CGFloat = 84

    var onPress: () -> Void = {}

    private let dot = AttentionDot.DotView()
    private let agent = NSTextField(labelWithString: "")
    private let name = NSTextField(labelWithString: "")
    private let message = NSTextField(labelWithString: "")
    private let age = NSTextField(labelWithString: "")
    private var trackingArea: NSTrackingArea?
    private var pressing = false

    private var selected = false {
        didSet { if selected != oldValue { needsDisplay = true } }
    }
    private var hovering = false {
        didSet { if hovering != oldValue { needsDisplay = true } }
    }

    init() {
        super.init(frame: .zero)
        for label in [agent, name, message, age] {
            label.font = .systemFont(ofSize: 13)
            label.lineBreakMode = .byTruncatingTail
            label.cell?.truncatesLastVisibleLine = true
            label.maximumNumberOfLines = 1
            addSubview(label)
        }
        agent.textColor = .secondaryLabelColor
        name.textColor = .labelColor
        age.textColor = .secondaryLabelColor
        age.alignment = .right
        age.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        addSubview(dot)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    func configure(entry: InboxQueue.Entry, agent agentName: String, name sessionName: String,
                   age waited: String, selected: Bool) {
        dot.configure(color: SessionStatusIndicator.attentionColor(entry.kind),
                      motion: entry.kind.pulses ? .pulse : .still)
        if agent.stringValue != agentName { agent.stringValue = agentName }
        if name.stringValue != sessionName { name.stringValue = sessionName }
        let said = entry.message ?? ""
        if message.stringValue != said { message.stringValue = said }
        // A request reads as one; what is only news is quieter.
        message.textColor = entry.kind == .needsInput ? .secondaryLabelColor : .tertiaryLabelColor
        if age.stringValue != waited { age.stringValue = waited }
        self.selected = selected
        setAccessibilityLabel([agentName, sessionName, said, waited].filter { !$0.isEmpty }
            .joined(separator: ", "))
        needsLayout = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let fill: NSColor
        if selected || pressing { fill = Chrome.selectedFill }
        else if hovering { fill = Chrome.hoverFill }
        else { return }
        fill.setFill()
        let pill = bounds.insetBy(dx: 8, dy: 1)
        NSBezierPath(roundedRect: pill, xRadius: Chrome.controlRadius, yRadius: Chrome.controlRadius).fill()
    }

    override func layout() {
        super.layout()
        let diameter: CGFloat = 7
        dot.frame = backingAlignedRect(
            NSRect(x: Self.dotLeading, y: bounds.midY - diameter / 2, width: diameter, height: diameter),
            options: .alignAllEdgesNearest)
        func place(_ label: NSTextField, x: CGFloat, width: CGFloat) {
            let height = label.intrinsicContentSize.height
            label.frame = backingAlignedRect(
                NSRect(x: x - 2, y: bounds.midY - height / 2, width: max(0, width), height: height),
                options: .alignAllEdgesNearest)
        }
        let ageWidth: CGFloat = 56
        let end = bounds.width - 20
        place(age, x: end - ageWidth, width: ageWidth + 2)
        let agentX = Self.textLeading
        place(agent, x: agentX, width: Self.agentWidth - 8)
        let nameX = agentX + Self.agentWidth
        let room = end - ageWidth - 12 - nameX
        let nameWidth = min(220, max(100, room * 0.32))
        place(name, x: nameX, width: nameWidth - 12)
        let messageX = nameX + nameWidth
        place(message, x: messageX, width: end - ageWidth - 12 - messageX)
    }

    // MARK: Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    override func mouseDown(with event: NSEvent) {
        pressing = true
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        if inside != pressing {
            pressing = inside
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        pressing = false
        needsDisplay = true
        if inside { onPress() }
    }

    override func accessibilityPerformPress() -> Bool {
        onPress()
        return true
    }
}
