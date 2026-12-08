import AppKit
import SwiftUI

/// The rows over the session list: New, Open, Search and Settings. As the
/// Claude and Codex apps open their sidebars, for whoever looks there first;
/// each is a menu command that exists already (`docs/decisions.md`,
/// 2026-12-04). They stay put while the list scrolls under them, and the
/// list fades at its top edge as it does at its bottom (`SidebarScrollView`).
struct SidebarActions: View {
    /// What `NSOutlineView.Style.sourceList` leaves above the first row.
    static let listTopPadding: CGFloat = 10

    let manager: SessionManager
    let home: SessionWindow

    var body: some View {
        // Read here rather than in SidebarPane, so holding ⌘ redraws these
        // rows and not the list's snapshot.
        let keys = manager.showsShortcutHints
        // Settings ▸ Appearance, or a row's right-click, hides any of them.
        // With all of them hidden there is nothing here, not even the air
        // around them: the list starts under the titlebar row as it did
        // before they came.
        let shown = AppSettings.shared.shownSidebarRows
        if !shown.isEmpty {
            // Read here, so the count and the open list redraw the Inbox row.
            SidebarActionRows(shown: shown, manager: manager, home: home, showsKey: keys,
                              inboxCount: home.inbox.waiting, inboxOpen: home.inbox.isOpen)
                .frame(height: CGFloat(shown.count) * SidebarActionRowView.height)
                // Air under the traffic lights, as the Claude app's first row
                // has, and the room a section keeps under its last row, so
                // these read as a group of their own above Pinned and the
                // folders. Less the 10pt the source-list style puts above the
                // list's first row (measured 2026-12-04: row 0 at y = 10 with
                // no content inset), or the gap here came out 24pt against 14
                // between sections.
                .padding(.top, 8)
                .padding(.bottom, SidebarPillRowView.sectionGap - SidebarActions.listTopPadding)
        }
    }
}

/// The rows as one AppKit view, so a row can be dragged to another place
/// among them, the others sliding out of its way as tabs do.
struct SidebarActionRows: NSViewRepresentable {
    let shown: [SidebarTopRow]
    let manager: SessionManager
    let home: SessionWindow
    let showsKey: Bool
    /// The number at Inbox's end: agents in this window waiting on you.
    var inboxCount = 0
    /// Inbox is drawn selected while its list is open: the one top row that
    /// stands for a place rather than an action.
    var inboxOpen = false

    func makeNSView(context: Context) -> SidebarActionRowsView {
        let view = SidebarActionRowsView()
        // A drag among the shown rows, put into the whole order so a hidden
        // row keeps its place.
        view.onReorder = { shown in
            let settings = AppSettings.shared
            settings.sidebarRowOrder = SidebarTopRow.order(settings.sidebarRowOrder, withShown: shown)
        }
        return view
    }

    func updateNSView(_ view: SidebarActionRowsView, context: Context) {
        let manager = manager, home = home, count = inboxCount, open = inboxOpen
        view.update(shown: shown, showsKey: showsKey,
                    make: { SidebarActionRow.makeView($0) },
                    configure: { kind, row in
                        SidebarActionRow.configure(row, as: kind, manager: manager, home: home)
                        row.count = kind == .inbox ? count : 0
                        row.isSelected = kind == .inbox && open
                    })
    }
}

/// What each row is and does. Open and Settings are on trial
/// (`docs/decisions.md`). Settings ▸ Appearance, or the row's own
/// right-click, can hide any of them.
@MainActor
enum SidebarActionRow {
    static func makeView(_ kind: SidebarTopRow) -> SidebarActionRowView {
        // "New", as the Claude app says it: the row is the only thing it
        // could make. It is ⌥⌘N, New Session at Home, not ⌘N: a row at the
        // top of the sidebar reads as global, so it starts outside every
        // folder, as the Claude app's New starts outside every project. A
        // folder's own "+" is "here", and so is ⌘N. A plain plus rather than the menus'
        // boxed one: at this size, in a row of its own, the box read as a
        // checkbox.
        switch kind {
        case .newSession:
            SidebarActionRowView(symbol: "plus", title: "New", spoken: "New Session at Home",
                                 key: "\u{2325}\u{2318}N", toolTip: "New Session at Home (\u{2325}\u{2318}N)")
        case .search:
            SidebarActionRowView(symbol: "magnifyingglass", title: "Search", key: "\u{2318}P",
                                 toolTip: "Search sessions, files and commands (\u{2318}P)")
        case .openFolder:
            SidebarActionRowView(symbol: "folder", title: "Open", spoken: "Open Folder", key: "\u{2318}O",
                                 toolTip: "Open Folder (\u{2318}O)")
        case .inbox:
            SidebarActionRowView(symbol: "tray", title: "Inbox", key: "\u{21E7}\u{2318}I",
                                 toolTip: "What is waiting on you (\u{21E7}\u{2318}I)")
        case .settings:
            SidebarActionRowView(symbol: "gearshape", title: "Settings", key: "\u{2318},",
                                 toolTip: "Settings (\u{2318},)")
        }
    }

    static func configure(_ view: SidebarActionRowView, as kind: SidebarTopRow,
                          manager: SessionManager, home: SessionWindow) {
        // Every row's right-click ends in Hide from Sidebar: the row goes,
        // its command and key stay in the menus, and Settings ▸ Appearance
        // has its switch to bring it back.
        view.onHide = { AppSettings.shared.hiddenSidebarRows.insert(kind) }
        switch kind {
        case .newSession:
            // Exactly ⌥⌘N: what Settings says to start, at home and in no
            // folder (an agent gets a folder of its own under ~/Wortel). In
            // this window, whichever is active.
            view.onPress = { _ in
                _ = manager.inWindow(home) { manager.newHomeSession(via: .sidebar, starting: .preferred) }
            }
            // The rest of the ways in, which the bottom bar's + had.
            view.makeMenu = { [weak view] in
                newSessionMenu(manager) {
                    view?.window?.makeKeyAndOrderFront(nil)
                    manager.activate(home)
                }
            }
        case .search:
            view.onPress = { press in
                (NSApp.delegate as? AppDelegate)?.showSessionSwitcher(fromSidebarPress: press)
            }
            view.makeMenu = nil
        case .openFolder:
            view.onPress = { _ in openFolderSession(manager) }
            view.makeMenu = nil
        case .inbox:
            // In this window, whichever is active: ⇧⌘I's.
            view.onPress = { _ in
                manager.activate(home)
                home.inbox.toggle()
            }
            view.makeMenu = nil
        case .settings:
            view.onPress = { _ in (NSApp.delegate as? AppDelegate)?.showSettings(nil) }
            view.makeMenu = nil
        }
    }
}

/// The rows, one under the other in the order given, and the drag that
/// moves one. A press that travels more than a few points is a drag rather
/// than a click: the row follows the pointer up and down, held in the
/// pressed grey, and the rows it passes slide into the place it left, on
/// the tabs' time and curve (`Motion`). Let go, it settles into its place
/// and the order is stored (`onReorder`); the sidebar of every window, and
/// Settings' picture, follow it from there.
@MainActor
final class SidebarActionRowsView: NSView {
    /// The shown rows in their new order, after a drag that moved one.
    var onReorder: ([SidebarTopRow]) -> Void = { _ in }

    /// The rows by kind, kept while shown so a reorder moves the same views.
    private var views: [SidebarTopRow: SidebarActionRowView] = [:]
    /// The order on screen: the one given, or during a drag, where the rows
    /// are going.
    private var order: [SidebarTopRow] = []
    private var drag: Drag?

    private struct Drag {
        let row: SidebarTopRow
        /// Where in the row it was picked up, from its top.
        let grab: CGFloat
        /// The order when it was picked up, to tell whether anything moved.
        let start: [SidebarTopRow]
    }

    override var isFlipped: Bool { true }

    func update(shown: [SidebarTopRow], showsKey: Bool,
                make: (SidebarTopRow) -> SidebarActionRowView,
                configure: (SidebarTopRow, SidebarActionRowView) -> Void) {
        for (kind, view) in views where !shown.contains(kind) {
            view.removeFromSuperview()
            views[kind] = nil
        }
        var added = false
        for kind in shown {
            let view: SidebarActionRowView
            if let existing = views[kind] {
                view = existing
            } else {
                view = make(kind)
                view.onDrag = { [weak self] phase, event in self?.dragged(kind, phase, event) }
                view.onMove = { [weak self] step in self?.move(kind, by: step) ?? false }
                views[kind] = view
                addSubview(view)
                added = true
            }
            configure(kind, view)
            view.showsKey = showsKey
        }
        for view in views.values { view.isMovable = shown.count > 1 }
        // The order the settings have now. A drag under way keeps its own
        // until it lets go; then its order is the one stored, and this
        // changes nothing. Unless a row came or went under it (hidden from
        // Settings meanwhile): then the drag is over, and the rows go to
        // the order given.
        if let drag, Set(order) != Set(shown) {
            views[drag.row]?.isHeld = false
            self.drag = nil
            for view in views.values { view.isHoverSuppressed = false }
        }
        guard drag == nil, added || order != shown else { return }
        // Moved in another window or in Settings: slide there. A row coming
        // or going changes the height, which SwiftUI does at once, so
        // everything lands at once with it. The order a drag here stored
        // arrives equal to the one on screen and changes nothing, so the
        // row being let go settles undisturbed.
        let moved = !added && Set(order) == Set(shown)
        order = shown
        place(animated: moved)
        sortSubviews()
    }

    /// The width the rows were last placed at. Only a new width places
    /// them again here: a layout pass while a dropped row settles (⌘
    /// pressed, the stored order arriving) would snap it.
    private var placedWidth: CGFloat = -1

    override func layout() {
        super.layout()
        guard drag == nil, bounds.width != placedWidth else { return }
        placedWidth = bounds.width
        place(animated: false)
    }

    /// Subviews in the order on screen, which is the order VoiceOver reads
    /// them in. A drag lifts its row to the top of them while it is held.
    private func sortSubviews() {
        guard drag == nil else { return }
        let sorted = order.compactMap { views[$0] }
        if subviews != sorted { subviews = sorted }
    }

    private func slot(_ index: Int) -> NSRect {
        NSRect(x: 0, y: CGFloat(index) * SidebarActionRowView.height,
               width: bounds.width, height: SidebarActionRowView.height)
    }

    /// Every row at its place in `order`, but the one being dragged.
    private func place(animated: Bool) {
        let frames = order.enumerated().compactMap { index, kind -> (NSView, NSRect)? in
            guard kind != drag?.row, let view = views[kind] else { return nil }
            return (view, slot(index))
        }
        guard animated else {
            for (view, frame) in frames { view.frame = frame }
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.tabs
            context.timingFunction = Motion.curve
            context.allowsImplicitAnimation = true
            for (view, frame) in frames { view.animator().frame = frame }
        }
    }

    private func dragged(_ kind: SidebarTopRow, _ phase: SidebarActionRowView.DragPhase, _ event: NSEvent) {
        guard let view = views[kind] else { return }
        let y = convert(event.locationInWindow, from: nil).y
        switch phase {
        case .began:
            guard order.count > 1, let index = order.firstIndex(of: kind) else { return }
            drag = Drag(row: kind, grab: y - slot(index).minY, start: order)
            // Over the rows it passes.
            addSubview(view, positioned: .above, relativeTo: nil)
            view.isHeld = true
            for other in views.values where other !== view { other.isHoverSuppressed = true }
        case .moved:
            guard drag?.row == kind else { return }
            follow(view, to: y)
        case .ended:
            guard let drag, drag.row == kind else { return }
            self.drag = nil
            view.isHeld = false
            for other in views.values { other.isHoverSuppressed = false }
            let index = order.firstIndex(of: kind) ?? 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Motion.tabs
                context.timingFunction = Motion.curve
                context.allowsImplicitAnimation = true
                view.animator().frame = slot(index)
            } completionHandler: { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.sortSubviews()
                    for row in self.views.values { row.settleHover() }
                }
            }
            if order != drag.start { onReorder(order) }
        }
    }

    /// The row under the pointer, kept within the rows, and the others out
    /// of its way: it takes the place its middle is over.
    private func follow(_ view: SidebarActionRowView, to y: CGFloat) {
        guard let drag else { return }
        let height = SidebarActionRowView.height
        let top = min(max(0, y - drag.grab), CGFloat(order.count - 1) * height)
        view.frame = NSRect(x: 0, y: top, width: bounds.width, height: height)
        let target = min(order.count - 1, max(0, Int((top + height / 2) / height)))
        guard let from = order.firstIndex(of: drag.row), from != target else { return }
        order.remove(at: from)
        order.insert(drag.row, at: target)
        place(animated: true)
    }

    /// VoiceOver's Move Up and Move Down on a row: one place, at once.
    /// False at either end, so VoiceOver says nothing happened.
    private func move(_ kind: SidebarTopRow, by step: Int) -> Bool {
        guard drag == nil, let from = order.firstIndex(of: kind) else { return false }
        let to = from + step
        guard order.indices.contains(to) else { return false }
        var next = order
        next.swapAt(from, to)
        onReorder(next)
        return true
    }
}

/// One of the rows. Drawn as a session row is, so it sits in the list's
/// column: the same pill on hover, the same trailing slot, which shows the
/// row's key on hover and while ⌘ is held (where a session row shows its
/// ⌘1…⌘9), and, on New, a "…" with the menu right-click opens. Every row's
/// right-click ends in Hide from Sidebar, and a press that travels is a
/// drag to move it (`SidebarActionRowsView`).
///
/// AppKit, as the rows' own buttons are: it never takes the keyboard, and a
/// press works in a window that isn't key yet, as a row's does.
@MainActor
final class SidebarActionRowView: NSView {
    /// A session row's height: the whole sidebar is at the Claude app's
    /// scale (2026-12-04).
    static let height: CGFloat = SidebarPillRowView.oneLineRowHeight
    /// The glyph: larger than the bottom bar's, and as dark as the title, so
    /// it reads as part of the row rather than a grey mark beside it.
    static let glyphConfig = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
    /// The row was clicked, with the mouse-down that began the click (nil
    /// from accessibility).
    var onPress: (NSEvent?) -> Void = { _ in }
    /// The row's own menu, on the "…" and at the top of right-click's.
    /// Nil: no "…", and a right-click that has only Hide from Sidebar.
    var makeMenu: (() -> NSMenu)? {
        didSet { updateTrailing() }
    }
    /// Hide from Sidebar, the last item of every right-click.
    var onHide: (() -> Void)?

    enum DragPhase { case began, moved, ended }
    /// A press that has travelled, every step of it, and its end. Only while
    /// `isMovable`.
    var onDrag: ((DragPhase, NSEvent) -> Void)?
    /// VoiceOver's Move Up (-1) and Move Down (1); whether it moved.
    var onMove: ((Int) -> Bool)?
    /// There are other rows to move it among.
    var isMovable = false {
        didSet {
            guard isMovable != oldValue else { return }
            setAccessibilityCustomActions(isMovable ? [
                NSAccessibilityCustomAction(name: "Move Up") { [weak self] in self?.onMove?(-1) ?? false },
                NSAccessibilityCustomAction(name: "Move Down") { [weak self] in self?.onMove?(1) ?? false },
            ] : nil)
        }
    }
    /// Being dragged: the pressed grey, for as long as it is held.
    var isHeld = false {
        didSet { if isHeld != oldValue { needsDisplay = true; updateTrailing() } }
    }
    /// How far a press travels before it is a drag rather than a click.
    private static let dragDistance: CGFloat = 4
    /// ⌘ is held: the key shows whether or not the pointer is here.
    var showsKey = false {
        didSet { if showsKey != oldValue { updateTrailing() } }
    }
    /// A number in the slot, where nothing else is shown there: Inbox's
    /// agents waiting on you. Absent at zero.
    var count = 0 {
        didSet {
            guard count != oldValue else { return }
            countLabel.stringValue = count > 0 ? "\(count)" : ""
            setAccessibilityValue(count > 0 ? "\(count) waiting" : nil)
            updateTrailing()
        }
    }
    /// Drawn with the selected row's grey: Inbox while its list is open.
    var isSelected = false {
        didSet { if isSelected != oldValue { needsDisplay = true } }
    }

    private let glyph = NSImageView()
    private let label: NSTextField
    private let keyLabel: NSTextField
    private let countLabel = NSTextField(labelWithString: "")
    private let moreButton = SidebarCloseButton(symbol: "ellipsis", label: "More", pointSize: 10)
    private var trackingArea: NSTrackingArea?
    /// The mouse-down of a click under way, while the pointer is still on
    /// the row.
    private var press: NSEvent?
    /// The press became a drag (`onDrag`).
    private var dragging = false

    private var hovering = false {
        didSet { if hovering != oldValue { needsDisplay = true; updateTrailing() } }
    }
    private var pressed = false {
        didSet { if pressed != oldValue { needsDisplay = true } }
    }
    /// Its menu is open: lit as under the pointer, as the + was.
    private var menuOpen = false {
        didSet { if menuOpen != oldValue { needsDisplay = true; updateTrailing() } }
    }

    init(symbol: String, title: String, spoken: String? = nil, key: String, toolTip: String) {
        label = NSTextField(labelWithString: title)
        keyLabel = NSTextField(labelWithString: key)
        super.init(frame: .zero)
        self.toolTip = toolTip

        glyph.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(Self.glyphConfig)
        glyph.contentTintColor = .labelColor
        glyph.imageScaling = .scaleNone
        // The session list's name font and colour (MarqueeName).
        label.font = .systemFont(ofSize: SidebarPillRowView.nameFont)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        // A session row's ⌘1…⌘9 (SessionStatusIndicator).
        keyLabel.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        keyLabel.textColor = .secondaryLabelColor
        keyLabel.alignment = .center
        keyLabel.isHidden = true
        // A session row's grey at its end, as a folded folder says what it
        // is hiding.
        countLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        countLabel.textColor = .secondaryLabelColor
        countLabel.alignment = .center
        countLabel.isHidden = true
        moreButton.isHidden = true
        moreButton.onClick = { [weak self] in self?.showMenu(from: nil) }
        for view in [glyph, label, keyLabel, countLabel, moreButton] as [NSView] { addSubview(view) }

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(spoken ?? title)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    /// A click in a window behind works on the first press, as a row's does.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    /// A press here is a click, never the start of moving the window.
    override var mouseDownCanMoveWindow: Bool { false }

    /// The pill a session row draws, at the same inset.
    private var pillRect: NSRect {
        bounds.insetBy(dx: SidebarPillRowView.pillInset.width, dy: SidebarPillRowView.pillInset.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        // Pressed is the selected row's grey for as long as the button is
        // down: these are buttons, so nothing stays selected after.
        let alpha: CGFloat
        if pressed || isHeld || isSelected { alpha = SidebarPillRowView.pillAlpha }
        else if hovering || menuOpen { alpha = SidebarPillRowView.hoverAlpha }
        else { return }
        NSColor.labelColor.withAlphaComponent(alpha).setFill()
        NSBezierPath(roundedRect: pillRect, xRadius: SidebarPillRowView.pillRadius,
                     yRadius: SidebarPillRowView.pillRadius).fill()
    }

    override func layout() {
        super.layout()
        let pill = pillRect
        let size = SidebarCloseButton.size
        // The slot of a session row's dot, ×, "…" and ⌘-number
        // (SidebarPillRowView.layout), measured the same way.
        let gap = max(0, (SidebarPillRowView.oneLineRowHeight - 2 * SidebarPillRowView.pillInset.height
                          - size) / 2)
        let slot = backingAlignedRect(
            NSRect(x: pill.maxX - gap - size, y: pill.midY - size / 2, width: size, height: size),
            options: .alignAllEdgesNearest)
        moreButton.frame = slot
        // The key in the slot, or just before the "…" when that is there.
        let keySize = keyLabel.intrinsicContentSize
        let keyWidth = ceil(keySize.width)
        // Centred on the slot as ⌘1…⌘9 are, but never closer than 6pt to the
        // pill's end, which a wide one (⇧⌘N) would reach.
        let keyX = moreButton.isHidden ? min(slot.midX - keyWidth / 2, pill.maxX - 6 - keyWidth)
            : slot.minX - 4 - keyWidth
        keyLabel.frame = backingAlignedRect(
            NSRect(x: keyX, y: bounds.midY - keySize.height / 2, width: keyWidth, height: keySize.height),
            options: .alignAllEdgesNearest)
        // The count where the key goes, when the key isn't there.
        let countSize = countLabel.intrinsicContentSize
        let countWidth = ceil(countSize.width)
        countLabel.frame = backingAlignedRect(
            NSRect(x: min(slot.midX - countWidth / 2, pill.maxX - 6 - countWidth),
                   y: bounds.midY - countSize.height / 2, width: countWidth, height: countSize.height),
            options: .alignAllEdgesNearest)
        // Every row's glyph centred on one axis, so a plus (15pt wide) and a
        // folder (19pt) stand in one column rather than starting at one
        // edge. 27pt in keeps the widest, the folder, on the names' column
        // (18pt), as the Claude app's list sits under its glyphs. The title
        // at 44pt, where it has them.
        let box = NSSize(width: 24, height: 24), axis = SidebarPillRowView.textLeading + 9
        glyph.imageAlignment = .alignCenter
        glyph.frame = NSRect(x: axis - box.width / 2, y: bounds.midY - box.height / 2,
                             width: box.width, height: box.height)
        // 42, as a label draws its text 2pt into its frame: the text at 44.
        let titleX: CGFloat = 42
        let end = !moreButton.isHidden ? moreButton.frame.minX - 4
            : !keyLabel.isHidden ? keyLabel.frame.minX - 8
            : !countLabel.isHidden ? countLabel.frame.minX - 8 : pill.maxX - 12
        let titleHeight = label.intrinsicContentSize.height
        label.frame = backingAlignedRect(
            NSRect(x: titleX, y: bounds.midY - titleHeight / 2, width: max(0, end - titleX),
                   height: titleHeight),
            options: .alignAllEdgesNearest)
    }

    /// What the slot shows: the key on hover or while ⌘ is held, and the
    /// "…" on hover for a row with a menu.
    private func updateTrailing() {
        let lit = hovering || menuOpen || isHeld
        moreButton.isHidden = !(lit && makeMenu != nil)
        keyLabel.isHidden = !(lit || showsKey)
        countLabel.isHidden = count == 0 || !keyLabel.isHidden || !moreButton.isHidden
        needsLayout = true
    }

    // MARK: - Pointer

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    /// Another row is being dragged: this one doesn't light as it passes.
    var isHoverSuppressed = false {
        didSet { if isHoverSuppressed { hovering = false } }
    }

    override func mouseEntered(with event: NSEvent) { hovering = !isHoverSuppressed }
    override func mouseExited(with event: NSEvent) { hovering = false }

    /// The pointer may have moved while a menu had it, or while a row was
    /// dragged, and the row never heard.
    func settleHover() {
        guard let window, !isHoverSuppressed else { return hovering = false }
        hovering = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    override func mouseDown(with event: NSEvent) {
        // A drag whose mouse-up went elsewhere (a panel opened by its key
        // mid-drag): put the row down before anything else.
        if dragging {
            dragging = false
            onDrag?(.ended, event)
        }
        // A control-click is a right-click, never the row's own action.
        if event.modifierFlags.contains(.control) {
            return showMenu(from: event)
        }
        press = event
        pressed = true
    }

    override func mouseDragged(with event: NSEvent) {
        if dragging { return onDrag?(.moved, event) ?? () }
        if let press, isMovable, let onDrag {
            let from = press.locationInWindow, to = event.locationInWindow
            if hypot(to.x - from.x, to.y - from.y) > Self.dragDistance {
                // No longer a click: let go anywhere, it does nothing but
                // put the row down.
                self.press = nil
                pressed = false
                dragging = true
                // Picked up where the press was, not where the pointer had
                // got to, or the row trails it by that much.
                onDrag(.began, press)
                return onDrag(.moved, event)
            }
        }
        pressed = press != nil && bounds.contains(convert(event.locationInWindow, from: nil))
    }

    override func mouseUp(with event: NSEvent) {
        if dragging {
            dragging = false
            return onDrag?(.ended, event) ?? ()
        }
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        let began = press
        press = nil
        pressed = false
        guard inside, let began else { return }
        onPress(began)
        // Open's panel had the pointer, as a menu would have.
        settleHover()
    }

    override func rightMouseDown(with event: NSEvent) {
        showMenu(from: event)
    }

    /// The menu, at the pointer for a right-click, or hanging from the "…"
    /// as a session row's does: its right edge on the button's, never past
    /// the row's leading edge.
    private func showMenu(from event: NSEvent?) {
        // Not while a row is dragged: the menu would take the mouse-up that
        // puts it down.
        guard !dragging, !isHoverSuppressed else { return }
        let menu = makeMenu?() ?? NSMenu()
        if let onHide {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            let hide = ClosureMenuItem(title: "Hide from Sidebar") { onHide() }
            hide.setGlyph("eye.slash")
            hide.toolTip = "Its shortcut still works. Settings \u{25B8} Appearance shows it again."
            menu.addItem(hide)
        }
        guard !menu.items.isEmpty else { return }
        menuOpen = true
        if let event {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        } else {
            let leading = moreButton.convert(NSPoint(x: pillRect.minX, y: 0), from: self).x
            let x = max(leading, moreButton.bounds.width - menu.size.width)
            menu.popUp(positioning: nil, at: NSPoint(x: x, y: moreButton.bounds.maxY + 4), in: moreButton)
        }
        menuOpen = false
        settleHover()
    }

    override func accessibilityPerformPress() -> Bool {
        onPress(nil)
        return true
    }

    /// The right-click menu for VoiceOver, which can't hover for the "…".
    override func accessibilityPerformShowMenu() -> Bool {
        guard makeMenu != nil || onHide != nil else { return false }
        // After this returns: the menu holds the run loop while it is open.
        DispatchQueue.main.async { [weak self] in self?.showMenu(from: nil) }
        return true
    }
}
