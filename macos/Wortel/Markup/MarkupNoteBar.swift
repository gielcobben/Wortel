import AppKit

/// The note bar: where the sentence is written, floating at the bottom of
/// the preview.
///
/// It is the command palette's card (the `.popover` material, 16pt corners,
/// a hairline, a soft shadow) holding a text view, the tools, Copy, and the
/// agent beside it when there is one. It talks to nobody and sends nothing:
/// Return puts text on the clipboard, ⌘Return types it into the agent's
/// prompt and leaves Return there to the person, which is what keeps it on
/// the right side of "no AI chat box of its own" (docs/decisions.md,
/// 2026-11-25 and 2026-11-29).
@MainActor
final class MarkupNoteBar: NSView, NSTextViewDelegate {
    static let font = NSFont.systemFont(ofSize: 13)
    /// Every line the same height, one that has room for a chip.
    static let lineHeight: CGFloat = 22
    static let widest: CGFloat = 640
    static let corner: CGFloat = 16
    /// How far the bar floats from the preview's edges.
    static let margin: CGFloat = 16
    /// The bar's own padding either side of its words.
    static let inset: CGFloat = 16
    private static let mostLines: CGFloat = 6
    private static let padding = NSSize(width: inset, height: 14)
    private static let toolRow: CGFloat = Chrome.controlSize
    private static let toolGap: CGFloat = 8
    private static let groundAlpha: CGFloat = 0.86
    /// The edge: black or white at 16%, a step past the chrome's strongest
    /// hairline (12%), because this line is the only thing that says where
    /// the bar ends over a page of any colour.
    private static let edge = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor.white.withAlphaComponent(0.16) : NSColor.black.withAlphaComponent(0.16)
    }

    static var attributes: [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.minimumLineHeight = lineHeight
        paragraph.maximumLineHeight = lineHeight
        // A line is taller than its text, to hold a chip. Left alone the
        // text sits at the bottom of the line and the caret, which is as
        // tall as the line, stands well above it. Lifted to the middle,
        // the caret is as far over the text as under it.
        let natural = ceil(font.ascender - font.descender + font.leading)
        return [.font: font, .foregroundColor: NSColor.labelColor, .paragraphStyle: paragraph,
                .baselineOffset: ((lineHeight - natural) / 2).rounded(.down)]
    }

    private let session: MarkupSession
    /// What the bar is made of: the popover material, a ground over it for
    /// the words, one hairline for an edge and a shadow under it. It was
    /// the system's glass for a day (docs/decisions.md, 2026-11-25): its
    /// rim is soft by design, and the owner wanted an edge.
    private let material = NSVisualEffectView()
    /// The card: what is cut to the bar's shape, and carries its edge.
    private let card = FlippedView()
    /// Everything in the bar.
    private let content = FlippedView()
    /// What the words are read against: the page's raised colour, nearly
    /// opaque. A material alone lets a page's text through as a smear
    /// behind the note's own; this keeps the sentence legible over
    /// anything, and lets a little of the page through to say it floats.
    private let ground = FilledView(color: Chrome.raised.withAlphaComponent(MarkupNoteBar.groundAlpha))
    private let scroll = NSScrollView()
    private let textLayout = NoteLayoutManager()
    let textView: NoteTextView
    /// The tools, in a row under the text with Copy at its other end, as a
    /// chat composer has it: the words get the bar's whole width, which is
    /// what a narrow column has least of. The chrome's own glyph buttons
    /// (28pt, 8pt corners, a 14pt glyph), the one in hand lit.
    private var tools: [(tool: MarkupTool, button: HoverFillButton)] = []
    private let divider = ToolbarDivider()
    private let clear = HoverFillButton.glyph("trash", "Clear Note")
    /// Copy, and the agent's prompt: grey, the chrome's own size, each with
    /// its key in it. Not the system's default button, which was the one
    /// blue button in the app.
    private let copyButton = NoteActionButton(label: "Copy", key: "\u{21A9}", symbol: "doc.on.doc",
                                              symbolWithLabel: false)
    private let agentButton = NoteActionButton(label: "", key: "\u{2318}\u{21A9}", symbol: "arrow.up",
                                               symbolWithLabel: true)
    private let spinner = NSProgressIndicator()
    /// The page changed under the note and waits for it (`pageChanged`).
    /// In the tool row, between the tools and Copy, so the bar keeps its
    /// height; absent where the row has no room for all of it.
    private let waiting = NSTextField(labelWithString: "The page changed. It loads when you copy.")
    /// The bar grew or shrank a line: whoever places it lays out again.
    var onHeightChange: () -> Void = {}
    /// The pointer is on a mark's chip, or on none.
    var onHoverMark: (Int?) -> Void = { _ in }
    /// A mark's chip was clicked.
    var onPickMark: (Int) -> Void = { _ in }
    /// The next layout scrolls to the caret: the note is back, and opens
    /// where it will be typed into.
    private var followCaret = false

    /// Over the screen: its bar has Use Apps, and the tools in another order.
    private let overScreen: Bool

    init(session: MarkupSession, placeholders: [String], overScreen: Bool = false) {
        self.session = session
        self.overScreen = overScreen
        // An explicit TextKit 1 stack on the session's text, so the note
        // outlives this view and a chip is a plain attachment.
        let container = NSTextContainer(size: NSSize(width: 200, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        container.lineFragmentPadding = 0
        textLayout.addTextContainer(container)
        session.text.addLayoutManager(textLayout)
        textView = NoteTextView(frame: .zero, textContainer: container)
        material.material = .popover
        material.blendingMode = .withinWindow
        material.state = .active
        super.init(frame: .zero)

        wantsLayer = true
        // Through the view, not the layer: AppKit owns a view's layer and
        // sets its shadow back to none. The first bar had its shadow on
        // the layer, and so no shadow at all.
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.25)
        shadow.shadowBlurRadius = 20
        shadow.shadowOffset = NSSize(width: 0, height: -6)
        self.shadow = shadow

        // One shape cuts everything in the card and carries its edge, so
        // the material, the ground and the line all end on the same pixel.
        card.wantsLayer = true
        card.layer?.cornerRadius = Self.corner
        card.layer?.cornerCurve = .continuous
        card.layer?.masksToBounds = true
        addSubview(card)
        card.addSubview(material)
        card.addSubview(ground)
        card.addSubview(content)

        textView.delegate = self
        textView.placeholders = placeholders
        textView.isRichText = true
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.font = Self.font
        textView.textColor = .labelColor
        textView.typingAttributes = Self.attributes
        textView.insertionPointColor = .controlAccentColor
        textView.textContainerInset = .zero
        textView.isVerticallyResizable = true
        // Free to grow as tall as the note. A text view made with a frame
        // of zero has a largest size of zero (measured 2026-11-27), so past
        // six lines it stayed the box's height, its words ran on below it
        // unclipped and cut off by the bar, and there was nothing to
        // scroll: the caret went out of sight with the line it was on.
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.smartInsertDeleteEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.usesFontPanel = false
        textView.usesRuler = false
        if #available(macOS 15.0, *) {
            // They rewrite the text and would drop the chips.
            textView.writingToolsBehavior = .none
        }
        textView.onReturn = { [weak session] in session?.copyNote() }
        textView.onCommandReturn = { [weak session] in session?.copyNote(intoPrompt: true) }
        textView.onEscape = { [weak session] in session?.escape() }
        textView.onTab = { [weak self] in self?.stepTool(forward: $0) }
        textView.nameOfMark = { [weak session] in session?.mark($0)?.reference }
        textView.onHoverMark = { [weak self] in self?.onHoverMark($0) }
        textView.onPickMark = { [weak self] in self?.onPickMark($0) }
        textView.setAccessibilityLabel("Note")
        // At the end of a note that is come back to. A text view made anew
        // has its caret at the start, and the next mark's chip goes where
        // the caret is: after Esc and back, every new mark landed before
        // the sentence (found by a run over a page, an image and Markdown,
        // 2026-11-25).
        textView.setSelectedRange(NSRange(location: session.text.length, length: 0))

        scroll.documentView = textView
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.hasVerticalScroller = true
        scroll.scrollerStyle = .overlay
        scroll.autohidesScrollers = true
        content.addSubview(scroll)

        copyButton.target = self
        copyButton.action = #selector(copyNote)
        copyButton.setAccessibilityLabel("Copy")
        copyButton.toolTip = "Copy the note (\u{21A9})"
        content.addSubview(copyButton)
        agentButton.target = self
        agentButton.action = #selector(putInPrompt)
        agentButton.isHidden = true
        content.addSubview(agentButton)

        // Using the apps under the marks is only a thing over the screen.
        for tool in MarkupTool.bar(overScreen: overScreen) {
            let button = HoverFillButton.glyph(tool.symbol, tool.name)
            Self.byFrame(button)
            button.target = self
            button.action = #selector(pickTool(_:))
            button.tag = tools.count
            content.addSubview(button)
            tools.append((tool, button))
        }
        Self.byFrame(divider)
        content.addSubview(divider)

        // Only while there is something to clear: absent, not greyed.
        Self.byFrame(clear)
        clear.target = self
        clear.action = #selector(clearNote)
        content.addSubview(clear)

        spinner.style = .spinning
        // The smallest: it stands where a 12pt key was.
        spinner.controlSize = .mini
        spinner.isDisplayedWhenStopped = false
        content.addSubview(spinner)

        waiting.font = .systemFont(ofSize: 12)
        waiting.textColor = .secondaryLabelColor
        waiting.lineBreakMode = .byClipping
        content.addSubview(waiting)

        update()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }

    /// The view is back: its text view shows the note again, the caret at
    /// its end, where the next chip goes.
    func attach() {
        guard !session.text.layoutManagers.contains(textLayout) else { return }
        session.text.addLayoutManager(textLayout)
        textView.setSelectedRange(NSRange(location: session.text.length, length: 0))
        textView.typingAttributes = Self.attributes
        // Its text went when it left, and the clip with it to the top: a
        // long note came back showing its first lines and not the caret.
        followCaret = true
        update()
        onHeightChange()
    }

    /// The view is leaving: the note stays, its text view does not.
    func detach() {
        session.text.removeLayoutManager(textLayout)
        // A tab moving rows has its new bar on the note before this one
        // goes, and clearing here took away the undo it was already using.
        // A text view's undo edits the text through whichever text view is
        // on it when it runs (measured 2026-11-27: after the first of two
        // left, undo went through the second and asked nothing of the
        // first), so the stack is kept while another bar is on the note.
        // With none it goes, as it always did: an undo kept with no text
        // view on the note at all, for a bar that comes later, was not
        // measured.
        guard session.text.layoutManagers.isEmpty else { return }
        session.undo.removeAllActions()
    }

    func undoManager(for view: NSTextView) -> UndoManager? { session.undo }

    func textDidChange(_ notification: Notification) {
        update()
        onHeightChange()
    }

    @objc private func copyNote() { session.copyNote() }
    @objc private func putInPrompt() { session.copyNote(intoPrompt: true) }

    /// In a window now: which agent is beside it is a question of the
    /// window's session.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { update() }
    }

    /// The whole note, marks and words. An edit of the text like any
    /// other, so ⌘Z brings it all back.
    @objc private func clearNote() {
        textView.breakUndoCoalescing()
        textView.insertText("", replacementRange: NSRange(location: 0, length: session.text.length))
        textView.breakUndoCoalescing()
        update()
        onHeightChange()
        focus()
    }

    /// The arrow over the bar and its buttons. The preview around it has
    /// the crosshair, and a button has no pointer of its own to put back.
    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .arrow)
    }

    /// A press on the bar itself, beside the text: the keyboard to the note.
    override func mouseDown(with event: NSEvent) {
        focus()
    }

    @objc private func pickTool(_ sender: NSButton) {
        guard tools.indices.contains(sender.tag) else { return }
        session.tool = tools[sender.tag].tool
        update()
        // The keyboard stays in the note: a tool is taken up mid-sentence.
        focus()
    }

    /// Tab and ⇧Tab in the note: the next tool along the bar, or the one
    /// before, round from the end to the start. The keyboard is the note's
    /// while mark-up is on, so a letter for each tool would type it.
    func stepTool(forward: Bool) {
        guard let at = tools.firstIndex(where: { $0.tool == session.tool }) else { return }
        let next = (at + (forward ? 1 : tools.count - 1)) % tools.count
        session.tool = tools[next].tool
        update()
    }

    /// What the buttons say and whether they can be pressed. The agent's is
    /// asked for each time: an agent started or quit while the bar is up
    /// shows at the next keystroke or mark.
    func update() {
        let agent = window == nil ? nil : MarkupSession.agentName(window)
        agentButton.isHidden = agent == nil
        if let agent, agent != agentButton.label {
            agentButton.label = agent
            agentButton.setAccessibilityLabel("Put in \(agent)\u{2019}s Prompt")
            agentButton.toolTip = "Put the note in \(agent)\u{2019}s prompt, without sending it (\u{2318}\u{21A9})"
        }
        let copying = session.isCopying
        let enabled = !session.marks.isEmpty && !copying
        copyButton.isEnabled = enabled
        agentButton.isEnabled = enabled
        // On the agent's button only while it is there: ⌘Return with none
        // shown copies, and spun on a hidden button the spinner stood in
        // the bar's corner, over the note.
        agentButton.isBusy = copying && session.copyIntoPrompt && !agentButton.isHidden
        copyButton.isBusy = copying && !agentButton.isBusy
        if copying { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        for (tool, button) in tools { button.isSelected = tool == session.tool }
        needsLayout = true
    }

    /// Put a mark's chip where the cursor is, as an edit of its own: ⌘Z
    /// right after takes back that mark and nothing typed before it.
    func insert(_ mark: Mark) {
        textView.breakUndoCoalescing()
        // Before the bar has been laid out there is no width to fit to.
        let room = scroll.contentSize.width
        // After what is selected, never in place of it. A drawing is not
        // typing: with a chip selected (it was just clicked), a new mark
        // put in its place would delete the mark that chip stood for.
        let selection = textView.selectedRange()
        textView.insertText(MarkChip.string(for: mark, fitting: room > 60 ? room : .greatestFiniteMagnitude),
                            replacementRange: NSRange(location: NSMaxRange(selection), length: 0))
        textView.breakUndoCoalescing()
        textView.typingAttributes = Self.attributes
        update()
        onHeightChange()
    }

    /// Select a mark's chip, as a click on it does, and scroll the note to
    /// it if the note is long. Nothing else: the mark is where it is.
    func selectChip(_ number: Int) {
        guard let range = textView.range(ofChip: number) else { return }
        focus()
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
    }

    func focus() {
        window?.makeFirstResponder(textView)
    }

    // MARK: - Layout

    /// How tall the bar is at a width: its lines, up to six, and never less
    /// than a control's row.
    func height(forWidth width: CGFloat) -> CGFloat {
        let textWidth = max(width - Self.padding.width * 2, 40)
        guard let container = textView.textContainer else { return 44 }
        container.size = NSSize(width: textWidth, height: CGFloat.greatestFiniteMagnitude)
        textLayout.ensureLayout(for: container)
        var used = textLayout.usedRect(for: container).height
        // A line just begun by Return has no glyph yet, and still shows.
        if session.text.string.hasSuffix("\n") || session.text.length == 0 {
            used = max(used, textLayout.extraLineFragmentRect.maxY)
        }
        let lines = max(1, min(Self.mostLines, (used / Self.lineHeight).rounded(.up)))
        return lines * Self.lineHeight + Self.padding.height + Self.toolGap + Self.toolRow + 10
    }

    /// A titlebar control laid out by `layout()`'s frames instead: its own
    /// size constraints go, or they fight the zero frame it has until the
    /// first layout, and AppKit logs the conflict every time (14 lines a bar).
    private static func byFrame(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = true
        NSLayoutConstraint.deactivate(view.constraints.filter {
            $0.secondItem == nil && ($0.firstAttribute == .width || $0.firstAttribute == .height)
                && type(of: $0) == NSLayoutConstraint.self
        })
    }

    override func layout() {
        super.layout()
        card.frame = bounds
        material.frame = bounds
        ground.frame = bounds
        content.frame = bounds
        // One pixel of the screen it is on, whatever its scale: a line of
        // one point is two pixels on most Macs, and reads as soft.
        card.layer?.borderWidth = 1 / (window?.backingScaleFactor ?? 2)
        // The row of tools along the bottom, Copy and the agent at its far end.
        let row = NSRect(x: 0, y: bounds.height - 10 - Self.toolRow, width: bounds.width, height: Self.toolRow)
        var x: CGFloat = 10
        for (tool, toolButton) in tools {
            // Apart from the pens: Move, and Use Apps with it, draw nothing.
            // After them over the screen, where they come first; before
            // Move in a preview, where it comes last.
            if tool == .move, !overScreen {
                divider.frame = NSRect(x: x + 4, y: row.midY - 8, width: 1, height: 16)
                x += 9
            }
            toolButton.frame = NSRect(x: x, y: row.minY, width: Self.toolRow, height: Self.toolRow)
            x += Self.toolRow + 2
            if tool == .move, overScreen {
                divider.frame = NSRect(x: x + 2, y: row.midY - 8, width: 1, height: 16)
                x += 7
            }
        }
        // The buttons as full as the row has room for: the keys go first,
        // then the words, leaving each its glyph. In a 260pt column the five
        // tools leave about 75pt.
        let shown = [copyButton, agentButton].filter { !$0.isHidden }
        let room = bounds.width - 12 - (x + 6)
        var style = NoteActionButton.Style.full
        for candidate in [NoteActionButton.Style.full, .noKey, .glyph] {
            style = candidate
            let wanted = shown.reduce(0) { $0 + $1.width(for: candidate) } + CGFloat(shown.count - 1) * 6
            if wanted <= room { break }
        }
        var end = bounds.width - 12
        for actionButton in shown.reversed() {
            actionButton.style = style
            let width = actionButton.width(for: style)
            actionButton.frame = NSRect(x: end - width, y: row.minY, width: width, height: Self.toolRow)
            end -= width + 6
        }
        clear.frame = NSRect(x: copyButton.frame.minX - 6 - Self.toolRow, y: row.minY,
                             width: Self.toolRow, height: Self.toolRow)
        spinner.sizeToFit()
        let busy = agentButton.isBusy ? agentButton : copyButton
        let slot = busy.convert(busy.busySlot, to: content)
        spinner.frame.origin = NSPoint(x: (slot.midX - spinner.frame.width / 2).rounded(),
                                       y: (slot.midY - spinner.frame.height / 2).rounded())
        // There while there is something to clear and room to stand apart
        // from the tools: in the narrowest column the tools and Copy have
        // the row to themselves, and ⌘A then ⌫ clears.
        clear.isHidden = session.text.length == 0 || clear.frame.minX < x + 6
        waiting.sizeToFit()
        let gap = (clear.isHidden ? copyButton.frame.minX : clear.frame.minX) - 12 - (x + 10)
        waiting.isHidden = !session.pageChanged || waiting.frame.width > gap
        waiting.frame.origin = NSPoint(x: x + 10, y: (row.midY - waiting.frame.height / 2).rounded())
        let before = scroll.frame.size
        let following = caretInSight()
        scroll.frame = NSRect(x: Self.padding.width, y: Self.padding.height,
                              width: max(bounds.width - Self.padding.width * 2, 40),
                              height: max(row.minY - Self.toolGap - Self.padding.height, Self.lineHeight))
        textView.frame.size.width = scroll.contentSize.width
        // The caret stays in sight when the box changes size: the text view
        // scrolls to it as it is typed into, but against the box before the
        // bar grew a line, or before the window was made narrower and the
        // words wrapped onto more lines. Only when it was in sight: a note
        // scrolled back to read stays where it was through a resize.
        if followCaret || (following && scroll.frame.size != before) {
            followCaret = false
            textView.scrollRangeToVisible(NSRange(location: caret, length: 0))
        }
        colour()
    }

    /// Where typing goes: the end of the selection, never the whole of it.
    /// A selection taller than the box has no one place to scroll to.
    private var caret: Int { NSMaxRange(textView.selectedRange()) }

    /// Whether the caret's line is in the box, as it is laid out now.
    private func caretInSight() -> Bool {
        let glyphs = textLayout.numberOfGlyphs
        let glyph = textLayout.glyphIndexForCharacter(at: caret)
        // At the end the caret is on the line Return began, if there is
        // one, and on the last line of words if not.
        let line: NSRect = if glyph < glyphs {
            textLayout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        } else if !textLayout.extraLineFragmentRect.isEmpty || glyphs == 0 {
            textLayout.extraLineFragmentRect
        } else {
            textLayout.lineFragmentRect(forGlyphAt: glyphs - 1, effectiveRange: nil)
        }
        let middle = line.midY + textView.textContainerOrigin.y
        let box = scroll.contentView.bounds
        return middle >= box.minY && middle <= box.maxY
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        colour()
    }

    private func colour() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            card.layer?.borderColor = Self.edge.cgColor
        }
    }
}

/// Copy, or the agent's prompt: a grey button the chrome's size (28pt, 8pt
/// corners, a 14pt glyph) with its key in it, as a menu row has its
/// shortcut (12pt, tertiary). Pressed by no key.
///
/// The keys are the note's (`NoteTextView` copies on Return, puts the note
/// in the prompt on ⌘Return, and leaves ⇧Return, ⌥Return and an input
/// method's Return to the text). Copy was the system's default button until
/// 2026-11-29, and as that took Return from the whole window: the key
/// window offers every key to its views before the first responder, and a
/// key that climbs the responder chain to the window presses its default
/// button, so the address field, the find field and a terminal in another
/// split lost their Return to a copy. It was also the one blue button in
/// the app.
private final class NoteActionButton: NSButton {
    /// As much as the row has room for.
    enum Style { case full, noKey, glyph }

    var label: String { didSet { needsDisplay = true } }
    let key: String
    let symbol: String
    /// The glyph before the word too, and not only in place of it.
    let symbolWithLabel: Bool
    var style = Style.full { didSet { if style != oldValue { needsDisplay = true } } }
    /// Its copy is being made: the bar's spinner stands in for its key, or
    /// for all of it where it shows no key (`busySlot`).
    var isBusy = false { didSet { if isBusy != oldValue { needsDisplay = true } } }
    private var hovering = false { didSet { if hovering != oldValue { needsDisplay = true } } }
    private var trackingArea: NSTrackingArea?

    private static let titleFont = NSFont.systemFont(ofSize: 13)
    private static let keyFont = NSFont.systemFont(ofSize: 12)
    private static let side: CGFloat = 10
    private static let glyphSlot: CGFloat = 16

    init(label: String, key: String, symbol: String, symbolWithLabel: Bool) {
        self.label = label
        self.key = key
        self.symbol = symbol
        self.symbolWithLabel = symbolWithLabel
        super.init(frame: .zero)
        isBordered = false
        title = ""
        refusesFirstResponder = true
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool { false }
    override var alignmentRectInsets: NSEdgeInsets { NSEdgeInsetsZero }
    /// Not blended with the window's glass under it, as
    /// `TruncationAwareField` is not.
    override var allowsVibrancy: Bool { false }


    /// Where the spinner goes while busy: the key's place, so the word
    /// stays; the middle when there is no key to stand in for.
    var busySlot: NSRect {
        guard style == .full else { return bounds }
        var x = Self.side + Self.width(of: label, Self.titleFont) + 8
        if symbolWithLabel { x += Self.glyphSlot + 5 }
        return NSRect(x: x, y: 0, width: Self.width(of: key, Self.keyFont), height: bounds.height)
    }

    func width(for style: Style) -> CGFloat {
        if style == .glyph { return Chrome.controlSize }
        var width = Self.side * 2 + Self.width(of: label, Self.titleFont)
        if symbolWithLabel { width += Self.glyphSlot + 5 }
        if style == .full { width += 8 + Self.width(of: key, Self.keyFont) }
        return width.rounded(.up)
    }

    private static func width(of text: String, _ font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseEnteredAndExited, whenHovers, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) { hovering = true }
    override func mouseExited(with event: NSEvent) { hovering = false }

    /// A click on it takes the bar away under a pointer still on it, and
    /// no `mouseExited` comes: the bar came back lit as if hovered.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        hovering = false
    }

    override var isHidden: Bool {
        didSet { if isHidden { hovering = false } }
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds, xRadius: Chrome.controlRadius, yRadius: Chrome.controlRadius)
        Chrome.selectedFill.setFill()
        shape.fill()
        // A step up under the pointer and again while pressed, over the
        // grey it always has.
        if isEnabled, !isBusy, isHighlighted || hovering {
            (isHighlighted ? Chrome.selectedFill : Chrome.hoverFill).setFill()
            shape.fill()
        }
        guard !isBusy || style == .full else { return }
        // Busy is disabled too, and keeps its colours: it is the one at work.
        let lit = isEnabled || isBusy
        // Chrome's own tones, not the system's label colours, which are
        // made for blending with the glass this sits on (`Chrome.textOnGlass`).
        let ink = lit ? Chrome.textOnGlass : Chrome.faintOnGlass
        let glyphInk = lit ? Chrome.glyphOnGlass : Chrome.faintOnGlass
        var x = Self.side
        if style == .glyph || symbolWithLabel {
            let slot = style == .glyph ? bounds.width : Self.glyphSlot
            let origin = style == .glyph ? 0 : x
            if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(Chrome.glyph) {
                let size = image.size
                let box = NSRect(x: (origin + (slot - size.width) / 2).rounded(),
                                 y: ((bounds.height - size.height) / 2).rounded(),
                                 width: size.width, height: size.height)
                // Tinted as a template is, the way the tools beside it are
                // (`contentTintColor`): a palette colour drew it a shade
                // fainter than they are.
                // Resolved here, in the appearance being drawn in: the
                // image draws its handler later, and caches it.
                let ink = NSColor(cgColor: glyphInk.cgColor) ?? glyphInk
                let tinted = NSImage(size: size, flipped: false) { rect in
                    image.draw(in: rect)
                    ink.set()
                    rect.fill(using: .sourceIn)
                    return true
                }
                tinted.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1,
                            respectFlipped: true, hints: nil)
            }
            if style == .glyph { return }
            x += Self.glyphSlot + 5
        }
        let title = NSAttributedString(string: label, attributes: [.font: Self.titleFont, .foregroundColor: ink])
        let titleSize = title.size()
        title.draw(at: NSPoint(x: x, y: ((bounds.height - titleSize.height) / 2).rounded()))
        guard style == .full, !isBusy else { return }
        x += ceil(titleSize.width) + 8
        let keys = NSAttributedString(string: key,
                                      attributes: [.font: Self.keyFont, .foregroundColor: lit ? Chrome.faintOnGlass : Chrome.disabledOnGlass])
        let keySize = keys.size()
        keys.draw(at: NSPoint(x: x, y: ((bounds.height - keySize.height) / 2).rounded()))
    }
}

/// A view that counts from its top-left, to lay the bar's parts out in.
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
