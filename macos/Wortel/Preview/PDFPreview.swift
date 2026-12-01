import AppKit
import PDFKit
import QuickLookUI
import SwiftUI

/// A PDF, drawn by PDFKit in a view of Wortel's own.
///
/// It was Quick Look until 2026-11-27, which shows a PDF well and is closed
/// to the app: nothing could be marked up there, ⌘F found nothing, ⌘+ did
/// nothing, and a PDF an agent built again opened back on page 1. Here the
/// pages scroll one under the other, as wide as the preview (never more
/// than twice their size), and ⌘+ and ⌘− move them with the text of every
/// other preview. The text can be selected and copied, a link followed
/// as `PDFLink` says: never as PDFKit would, which opens any link with
/// `NSWorkspace`, and a link to a `.command` runs it.
///
/// **Rewritten under its preview, it stays where it was read.** A build
/// writes the PDF again every few seconds (LaTeX, a report), and each
/// time the page and the point on it at the top of the view are put back,
/// and so is a zoom. The file is read whole, off the main thread, and never
/// mapped: a mapped file truncated by the next build faults the whole app
/// (`PreviewDocument` says the same of text). A read that lands mid-write
/// and is no PDF leaves the last good one on screen, or waits for the next
/// write: pdfTeX writes the catalog last, and a truncated PDF opens at no
/// cut point (measured in review, 2026-11-27).
struct PDFPreview: View {
    @Bindable var document: PreviewDocument
    @Bindable var find: PreviewFind
    /// Where mark-up finds this PDF (`MarkupViews`).
    var markup: MarkupViews?
    /// The layer is over it: the page takes no pointer of its own.
    var isMarkingUp = false
    /// Where a link clicked in it goes. Nil: `PDFLink`'s rule, a file tab's.
    /// A browser tab's PDF follows its links in the tab.
    var onLink: ((URL) -> Void)?

    var body: some View {
        // A PDF PDFKit will not open (locked, damaged, or no PDF at all):
        // Quick Look, which asks for a password and knows more damage than
        // we do. Until the file is written again.
        if document.pdfUnreadable {
            QuickLook(url: document.url)
        } else {
            // The version read here, so the file read again is this view's
            // to hear, whoever holds it.
            PDFPreviewView(url: document.url, version: document.contentVersion, document: document, find: find,
                           focusedMatch: find.focusedLine, query: find.query, reveal: document.lineReveal,
                           markup: markup, isMarkingUp: isMarkingUp, onLink: onLink)
        }
    }
}

/// The `PDFView`, and what it is told.
private struct PDFPreviewView: NSViewRepresentable {
    let url: URL
    let version: Int
    let document: PreviewDocument
    let find: PreviewFind
    /// Read here so a step through the matches updates the view.
    let focusedMatch: Int?
    let query: String
    let reveal: PreviewDocument.LineReveal?
    var markup: MarkupViews?
    var isMarkingUp: Bool
    var onLink: ((URL) -> Void)?

    func makeCoordinator() -> PDFPreviewCoordinator { PDFPreviewCoordinator() }

    func makeNSView(context: Context) -> PreviewPDFView {
        let view = PreviewPDFView()
        let coordinator = context.coordinator
        coordinator.view = view
        coordinator.document = document
        coordinator.find = find
        coordinator.markup = markup
        coordinator.onLink = onLink
        document.sign(picture: coordinator)
        view.delegate = coordinator
        // A tab made again opens where it was read: the page and how far
        // down it, which `onTopLine` has been noting all along.
        coordinator.pending = PDFPlace(page: (document.anchorLine ?? 1) - 1, down: document.anchorOffset)
        view.isMarkingUp = isMarkingUp
        markup?.sign(pdf: view)
        coordinator.load(url, version: version)
        return view
    }

    func updateNSView(_ view: PreviewPDFView, context: Context) {
        let coordinator = context.coordinator
        coordinator.document = document
        coordinator.find = find
        coordinator.markup = markup
        coordinator.onLink = onLink
        view.isMarkingUp = isMarkingUp
        markup?.sign(pdf: view)
        find.search(by: coordinator) { [weak coordinator] in coordinator?.search($0, scrolling: true) }
        if coordinator.loaded != version { coordinator.load(url, version: version) }
        document.sign(picture: coordinator)
        coordinator.show(match: focusedMatch, of: query)
        if let reveal {
            coordinator.go(toPage: reveal.line - 1)
            DispatchQueue.main.async { document.revealDone(reveal) }
        }
    }

    static func dismantleNSView(_ view: PreviewPDFView, coordinator: PDFPreviewCoordinator) {
        coordinator.stop()
        // Its matches were in this view: the find is no longer its.
        coordinator.find?.stopSearching(by: coordinator)
    }
}

/// A place in a PDF: a page, from 0, and how far down it the view's top
/// is, in the page's points. What survives the file being read again, the
/// view being made again and a zoom.
struct PDFPlace: Equatable {
    var page: Int
    var down: CGFloat
    /// Where the view's left edge is across the page, in its points, when
    /// it is zoomed wider than the view: a two-column paper read in its
    /// right column stays there. Nil: the page's left edge.
    var across: CGFloat?
}

/// PDFKit's view, with the pointer left alone while it is marked up: a
/// view on top takes the clicks, but PDFKit hears the pointer move through
/// a tracking area of its own (measured 2026-11-27) and would set the text
/// cursor over every line under the crosshair.
final class PreviewPDFView: PDFView {
    var isMarkingUp = false

    override func mouseMoved(with event: NSEvent) {
        guard !isMarkingUp else { return }
        super.mouseMoved(with: event)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyBackground()
    }

    /// A light grey round the pages, so white paper stands out
    /// (`Chrome.pageBackdrop`), resolved again when the Mac goes dark: a
    /// colour taken once keeps the light one.
    func applyBackground() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            backgroundColor = Chrome.pageBackdrop.usingColorSpace(.sRGB) ?? Chrome.pageBackdrop
        }
    }
}

/// What a click on a link in a PDF does. A PDF is a file from anywhere (a
/// download, a server's, an agent's), and its links are its author's.
/// PDFKit's own answer opens any of them with `NSWorkspace`: a link to
/// `file:///…/run.command` runs it in Terminal at a click, and a scheme of
/// another app opens that app. A link within the PDF (to a page) is PDFKit's
/// and never comes here.
enum PDFLink: Equatable {
    /// A web address, to the browser, as a link in rendered Markdown goes.
    case web(URL)
    /// A file or a folder, shown in the Finder: never opened, which for a
    /// script or an app is running it.
    case reveal(URL)
    /// Anything else: nothing. Another app's scheme is not a PDF's to open.
    case none

    static func decide(_ url: URL) -> PDFLink {
        switch url.scheme?.lowercased() {
        case "http", "https": return .web(url)
        case "file": return .reveal(url)
        default: return .none
        }
    }
}

/// A page's corners, rounded, and its shadow, laid over it as PDFKit's
/// page overlay. PDFKit has no corner radius of its own, and its page
/// shadow is square: behind round corners it stood out at each one. So
/// PDFKit's shadow is off, and this fills each corner outside the round with
/// the backdrop's colour and lays a round shadow round the page. No line
/// round it: on the grey backdrop, under the shadow, a hairline read as a
/// second, lighter ring (looked at enlarged, 2026-11-29). Nothing between a page and the scroll view clips,
/// so the shadow shows past the page's edge (measured 2026-11-29).
///
/// The shadow is a small picture, drawn once and stretched round the page
/// (`PageShadow`): the shadow outside a round rect, nothing inside it. Not
/// a layer's own shadow, masked off the page: that is drawn by the window
/// server alone, and no picture of the view has it, so it could not be
/// looked at before it was shown; and a mask is a second offscreen pass.
///
/// The same size on screen at any zoom: the view is scaled with the page,
/// so it measures how large a point of it is shown. Takes no click: text is
/// selected and links are followed through it.
final class PageEdge: NSView {
    /// The corners' radius on screen, in points: small, as a sheet of
    /// paper is, and under a control's 8.
    static let radius: CGFloat = 6

    private let shade = CALayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(shade)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isOpaque: Bool { false }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        refresh()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refresh()
    }

    /// Onto a screen of another density: the shadow's picture for it.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        refresh()
    }

    /// Drawn again for a new size, zoom or appearance.
    func refresh() {
        needsDisplay = true
        placeShadow()
    }

    /// Points of this view per point on screen: one over the page's zoom.
    /// Measured along the diagonal, which a page turned a quarter (`/Rotate
    /// 90`) keeps; its width becomes its height (found in review).
    private var unit: CGFloat {
        guard bounds.width > 0, bounds.height > 0 else { return 1 }
        let window = convert(bounds, to: nil)
        let shown = hypot(window.width, window.height) / hypot(bounds.width, bounds.height)
        return shown > 0 && shown.isFinite ? 1 / shown : 1
    }

    private var isDark: Bool {
        effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }

    private func placeShadow() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let unit = unit
        let pixels = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        guard let shadow = PageShadow.image(dark: isDark, pixels: pixels) else { return }
        let room = PageShadow.room * unit
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.frame = bounds.insetBy(dx: -room, dy: -room)
        shade.contents = shadow
        // The picture's corners and sides at their own size on screen, its
        // middle stretched over the page.
        shade.contentsScale = pixels / unit
        shade.contentsCenter = PageShadow.middle
        CATransaction.commit()
    }

    override func draw(_ dirtyRect: NSRect) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        let unit = unit
        let radius = Self.radius * unit
        let round = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        let corners = NSBezierPath(rect: bounds)
        corners.append(round)
        corners.windingRule = .evenOdd
        effectiveAppearance.performAsCurrentDrawingAppearance {
            Chrome.pageBackdrop.setFill()
            corners.fill()
        }
    }
}

/// The shadow round a page, as a picture to stretch: a round rect's
/// shadow, with the round rect itself cut out, so nothing of it lies on
/// the page. One a look and a screen density, made once.
@MainActor
enum PageShadow {
    /// Its blur, and how far down it falls, on screen.
    static let blur: CGFloat = 5
    static let drop: CGFloat = 1.5
    /// How far it reaches past the page's edge: a whole point, so the
    /// page's edge falls between two pixels of the picture at any density.
    /// At 11.5 (blur twice and the drop, as it was) a screen that is not
    /// Retina cut the page out in the middle of a pixel, and that pixel's
    /// shadow lay over the page: a line round every page, alpha 33 of 255
    /// (found on CI's runner, measured 2026-12-01). Retina hid it: 11.5
    /// points is 23 whole pixels there.
    static var room: CGFloat { (blur * 2 + drop).rounded(.up) }
    /// The picture's side, in points: the room either side, the corners'
    /// round either side, and one point between to stretch.
    static var side: CGFloat { (room + PageEdge.radius) * 2 + 1 }
    /// The one point in the middle that is stretched over the page.
    static var middle: CGRect {
        let at = (room + PageEdge.radius) / side
        return CGRect(x: at, y: at, width: 1 / side, height: 1 / side)
    }

    private static var made: [String: CGImage] = [:]

    static func image(dark: Bool, pixels: CGFloat) -> CGImage? {
        let key = "\(dark)-\(pixels)"
        if let image = made[key] { return image }
        let size = Int((side * pixels).rounded(.up))
        guard size > 0, let context = CGContext.picture(width: size, height: size) else { return nil }
        context.scaleBy(x: pixels, y: pixels)
        let page = CGRect(x: room, y: room, width: side - room * 2, height: side - room * 2)
        let round = CGPath(roundedRect: page, cornerWidth: PageEdge.radius, cornerHeight: PageEdge.radius,
                           transform: nil)
        // A shadow's offset and blur are in the context's base space: in
        // pixels, whatever the scale.
        context.setShadow(offset: CGSize(width: 0, height: -drop * pixels), blur: blur * pixels,
                          color: CGColor(gray: 0, alpha: dark ? 0.5 : 0.2))
        context.addPath(round)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fillPath()
        // The page itself out: only the shadow past its edge is left.
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.setBlendMode(.clear)
        context.addPath(round)
        context.fillPath()
        let image = context.makeImage()
        made[key] = image
        return image
    }
}

@MainActor
final class PDFPreviewCoordinator: NSObject, PDFViewDelegate, PDFPageOverlayViewProvider, PictureZoom {
    /// Each page's edges, drawn again when the zoom changes their size.
    private let edges = NSHashTable<PageEdge>.weakObjects()

    nonisolated func pdfView(_ view: PDFView, overlayViewFor page: PDFPage) -> NSView? {
        MainActor.assumeIsolated {
            let edge = PageEdge()
            edges.add(edge)
            return edge
        }
    }

    /// A link clicked in the PDF: where its preview says, or as `PDFLink`
    /// says, never PDFKit's way.
    nonisolated func pdfViewWillClick(onLink sender: PDFView, with url: URL) {
        MainActor.assumeIsolated { follow(url) }
    }

    private func follow(_ url: URL) {
        if let onLink { return onLink(url) }
        switch PDFLink.decide(url) {
        case .web(let url): NSWorkspace.shared.open(url)
        case .reveal(let url):
            // Only what is there: a Finder with nothing selected says
            // nothing about a link to a file that is not.
            if FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        case .none: break
        }
    }

    weak var view: PreviewPDFView?
    weak var document: PreviewDocument?
    weak var find: PreviewFind?
    var markup: MarkupViews?
    var onLink: ((URL) -> Void)?
    /// How far past the fit this view is zoomed: 1 is the fit. ⌘+ ⌘− move
    /// it, ⌘0 puts it back, and a pinch is taken into it (`keepPinch`), so
    /// a resize and the file read again keep it. This view's own, as a
    /// picture's is (`PictureZoom`).
    var zoom: CGFloat = 1
    /// The fit and the scale Wortel last set: a scale since that is not
    /// it was a pinch, measured against that fit.
    private var lastFit: CGFloat = 0
    private var lastScale: CGFloat = 0
    /// The version of the file on screen, or being read.
    private(set) var loaded: Int?
    /// Where to open once a document is in: a tab made again.
    var pending: PDFPlace?
    /// The file's bytes, kept for searching them off the main thread.
    private var data: Data?
    /// The width the pages were last fitted to.
    private var fittedWidth: CGFloat = 0
    private var observers: [NSObjectProtocol] = []

    /// The widest a page is shown at the default type size: twice its own
    /// size. A wide window fitted a letter page 2.7 times over, a few
    /// lines to a screen.
    static let largest: CGFloat = 2

    // MARK: - Reading the file

    private var reading = 0

    func load(_ url: URL, version: Int) {
        loaded = version
        reading += 1
        let token = reading
        Task.detached(priority: .userInitiated) {
            // Not mapped: the next build truncates it.
            let data = try? Data(contentsOf: url)
            await MainActor.run { [weak self] in
                guard let self, token == self.reading else { return }
                self.show(data)
            }
        }
    }

    /// How long a first read that looks like a PDF and does not open is
    /// waited on for the write that finishes it, before Quick Look.
    static let patience: TimeInterval = 2
    private var giveUp: DispatchWorkItem?

    private func show(_ data: Data?) {
        guard let view else { return }
        guard let data, let pdf = PDFDocument(data: data), !pdf.isLocked, pdf.pageCount > 0 else {
            // Mid-write, or not there: the last good one stays, or the next
            // write is waited for.
            guard view.document == nil, let data else { return }
            let locked = PDFDocument(data: data)?.isLocked == true
            let isPDF = data.prefix(1024).range(of: Data("%PDF-".utf8)) != nil
            if locked || !isPDF { return unreadable() }
            // Says it is a PDF and does not open: damaged, or a build
            // caught halfway. Quick Look, unless the rest comes.
            giveUp?.cancel()
            let version = loaded
            let wait = DispatchWorkItem { [weak self] in
                guard let self, self.loaded == version, self.view?.document == nil else { return }
                self.unreadable()
            }
            giveUp = wait
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.patience, execute: wait)
            return
        }
        giveUp?.cancel()
        let first = view.document == nil
        // Opening, the place asked for, or page 1's top. Never PDFKit's own
        // start: setting the zoom zooms about the view's middle, and page 1
        // opened 54 points in, its top cut off, which every zoom after kept
        // (measured 2026-11-29).
        let place = first ? (pending ?? PDFPlace(page: 0, down: 0)) : self.place()
        pending = nil
        self.data = data
        searchable = nil
        if first { setUp(view) }
        // Pinched: the same scale on the new pages. Otherwise the fit for
        // them, times the zoom the keys set. A pinch is a scale that is not
        // the last one Wortel set; before 2026-11-30 it was one that was not
        // the fit, and PDFKit's own drift as margins changed passed for one.
        let pinched = keepPinch() ? view.scaleFactor : nil
        view.document = pdf
        view.layoutDocumentView()
        if let pinched {
            view.scaleFactor = pinched
            lastScale = view.scaleFactor
        } else {
            fit(keepingPlace: false)
        }
        watchScroll()
        if var place {
            // A page's top asked for when opening (a fresh PDF's page 1, a
            // tab made again after `report.pdf:3`) is shown with the gap
            // over it, as going to a page is (`go(toPage:)`). The margins
            // are the fit's, set just above.
            if first, place.down == 0 { place.down = -view.pageBreakMargins.top }
            go(to: place)
        }
        markup?.changed()
        // The matches were in the old document: found again, where they are
        // now, with the reader left where they were reading.
        if let find, !find.query.isEmpty { search(find.query, scrolling: false) }
    }

    private func unreadable() {
        // Not mid-update of a view: the flag changes what is drawn.
        DispatchQueue.main.async { [weak self] in self?.document?.pdfUnreadable = true }
    }

    private func setUp(_ view: PreviewPDFView) {
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.autoScales = false
        // Each page's corners and edge are Wortel's (`PageEdge`), not
        // PDFKit's square shadow. Set before the first document: PDFKit asks
        // the provider as it lays pages out.
        view.pageShadowsEnabled = false
        view.pageOverlayViewProvider = self
        // Room between pages for their shadows. PDFKit's is 9.5 points of
        // the page, 4 on screen at a narrow split's zoom, where one page's
        // shadow lay on the next (measured 2026-11-29).
        view.pageBreakMargins = NSEdgeInsets(top: 10, left: 8, bottom: 10, right: 8)
        view.applyBackground()
        view.postsFrameChangedNotifications = true
        observers.append(NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: view, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.resized() }
            })
        observers.append(NotificationCenter.default.addObserver(
            forName: .PDFViewScaleChanged, object: view, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.edges.allObjects.forEach { $0.refresh() } }
            })
    }

    /// Hear the view scroll, to note where it is read. PDFKit makes its
    /// scroll view with the first document: before that there is none.
    private func watchScroll() {
        guard let clip = view?.documentView?.enclosingScrollView?.contentView, clip !== watchedClip else { return }
        if let scrolled { NotificationCenter.default.removeObserver(scrolled) }
        watchedClip = clip
        clip.postsBoundsChangedNotifications = true
        scrolled = NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: clip, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.noteTop() }
            }
    }
    private weak var watchedClip: NSClipView?
    private var scrolled: NSObjectProtocol?

    func stop() {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        if let scrolled { NotificationCenter.default.removeObserver(scrolled) }
        scrolled = nil
        reading += 1
        giveUp?.cancel()
        searchToken.next()
    }

    // MARK: - Size

    /// The scale that fits the pages to the width, never past `largest`.
    private var fit: CGFloat {
        guard let view else { return 1 }
        // PDFKit's own answer for the size it is at now, which is the width
        // of the widest page with its margin, in continuous mode.
        let fit = view.scaleFactorForSizeToFit
        return min(fit > 0 ? fit : 1, Self.largest)
    }

    /// The fit, times the zoom.
    private var fitted: CGFloat { fit * zoom }

    /// ⌘+ and ⌘− a step from the scale on screen, a pinch's included, and
    /// ⌘0 the fit again. Within PDFKit's own bounds, the ones a pinch has.
    func zoom(by step: Int) {
        guard let view, view.document != nil else { return }
        if step == 0 {
            zoom = 1
        } else {
            let target = view.scaleFactor * pow(PictureZoomStep.factor, CGFloat(step))
            zoom = min(max(target, view.minScaleFactor), view.maxScaleFactor) / fit
        }
        fit(keepingPlace: true)
    }

    /// A scale that is not the one Wortel set was a pinch: taken into the
    /// zoom, against the fit it was made at, before the pages are fitted
    /// again.
    var zoomView: NSView? { view }

    @discardableResult
    private func keepPinch() -> Bool {
        guard let view, view.document != nil, lastFit > 0,
              abs(view.scaleFactor - lastScale) > 0.001 else { return false }
        zoom = view.scaleFactor / lastFit
        return true
    }

    /// Fit the pages to the width, times the zoom.
    func fit(keepingPlace: Bool) {
        guard let view, view.document != nil else { return }
        let place = keepingPlace ? self.place() : nil
        fittedWidth = view.bounds.width
        let fit = self.fit
        let scale = fit * zoom
        view.pageBreakMargins = Self.margins(at: scale)
        view.scaleFactor = scale
        lastFit = fit
        lastScale = view.scaleFactor
        if let place { go(to: place) }
    }

    /// The room round each page, in its points, for `scale`: 10 above and
    /// below and 8 either side, and more when the pages are shown small,
    /// so the gap on screen never narrows past a page's shadow. Fixed in
    /// the page's points it shrank with the zoom, and at a narrow split's
    /// fit one page's shadow lay on the next (found in review,
    /// 2026-11-29). Set where Wortel sets the zoom; a pinch keeps them.
    static func margins(at scale: CGFloat) -> NSEdgeInsets {
        let least = (PageShadow.room + 2) / max(scale, 0.05)
        return NSEdgeInsets(top: max(10, least / 2), left: max(8, least / 2),
                            bottom: max(10, least / 2), right: max(8, least / 2))
    }

    /// A new width fits the pages again: a split dragged, a window resized.
    private func resized() {
        guard let view, view.document != nil, abs(view.bounds.width - fittedWidth) > 0.5 else { return }
        keepPinch()
        fit(keepingPlace: true)
    }

    // MARK: - Place

    /// The page at the top of the view, and how far down it the top is.
    func place() -> PDFPlace? {
        guard let view, let pdf = view.document else { return nil }
        // The top edge, in the middle: the page there, or nearest it.
        let top = CGPoint(x: view.bounds.midX, y: view.bounds.maxY)
        guard let page = view.page(for: top, nearest: true) else { return nil }
        let inPage = view.convert(top, to: page)
        let box = page.bounds(for: view.displayBox)
        // Across only when the page is wider than the view: otherwise
        // PDFKit centres it, and there is no place across to keep.
        let left = view.convert(CGPoint(x: view.bounds.minX, y: top.y), to: page)
        let shown = view.convert(box, from: page)
        let across = shown.width > view.bounds.width + 1 ? max(left.x, box.minX) : nil
        // In the gap under a page: the next page, less than nothing down.
        // As the page above, the distance was past the page's foot and
        // clamped back (found in review).
        if inPage.y < box.minY, let next = pdf.page(at: pdf.index(for: page) + 1) {
            let nextBox = next.bounds(for: view.displayBox)
            let inNext = view.convert(top, to: next)
            let nextLeft = view.convert(CGPoint(x: view.bounds.minX, y: top.y), to: next)
            return PDFPlace(page: pdf.index(for: next), down: nextBox.maxY - inNext.y,
                            across: across.map { _ in max(nextLeft.x, nextBox.minX) })
        }
        // Above the page's top (less than nothing down) where the view's
        // top is in the gap over it: kept, so the gap is. Rounded up to the
        // page's top, a zoom at the top of a PDF (which puts the view back
        // where it was) left the paper against the bar above it (owner's
        // report, 2026-11-29).
        return PDFPlace(page: pdf.index(for: page), down: box.maxY - inPage.y, across: across)
    }

    func go(to place: PDFPlace) {
        guard let view, let pdf = view.document, pdf.pageCount > 0 else { return }
        let index = min(max(place.page, 0), pdf.pageCount - 1)
        guard let page = pdf.page(at: index) else { return }
        let box = page.bounds(for: view.displayBox)
        // Scrolled to, not gone to: PDFKit's `go(to:)` puts the page's top
        // at the view's, and never a point in the gap above it.
        let target = CGPoint(x: place.across ?? box.minX, y: box.maxY - place.down)
        guard let document = view.documentView, let scroll = document.enclosingScrollView else { return }
        let clip = scroll.contentView
        let want = document.convert(view.convert(target, from: page), from: view)
        let top = document.convert(CGPoint(x: view.bounds.minX, y: view.bounds.maxY), from: view)
        var origin = clip.bounds.origin
        origin.y += want.y - top.y
        if place.across != nil { origin.x += want.x - top.x }
        clip.scroll(to: clip.constrainBoundsRect(CGRect(origin: origin, size: clip.bounds.size)).origin)
        scroll.reflectScrolledClipView(clip)
        noteTop()
    }

    /// A page asked for (`report.pdf:3`): its top, with the gap over it.
    func go(toPage index: Int) {
        go(to: PDFPlace(page: index, down: -(view?.pageBreakMargins.top ?? 0)))
    }

    /// The document notes where it is read, as a page and a distance (in
    /// `visibleLine` and `visibleOffset`): a tab made again opens there.
    private func noteTop() {
        guard let place = place() else { return }
        document?.visibleLine = place.page + 1
        document?.visibleOffset = place.down
    }

    // MARK: - Find

    /// Each match as found: its page and where in the page's text.
    private var matches: [(page: Int, range: NSRange)] = []
    private var matchesQuery = ""
    private var shown: (query: String, match: Int?)?

    /// The most matches counted: a word found 9,000 times in a long PDF is
    /// not stepped through one by one, and the search stops there.
    nonisolated static let mostMatches = 2000
    /// How long typing rests before it is searched: a word typed is one
    /// search, not one a letter.
    static let typingPause: TimeInterval = 0.12

    /// The file parsed once for searching, on the search queue only. One
    /// per version of the file: parsed anew for each key, five searches of
    /// a 1,000-page PDF at once held 4 GB (measured in review, 2026-11-27).
    private final class Searchable: @unchecked Sendable {
        let document: PDFDocument?
        init(_ data: Data) { document = PDFDocument(data: data) }
    }
    private var searchable: Searchable?
    private static let searchQueue = DispatchQueue(label: "sh.wortel.pdf-search", qos: .userInitiated)

    /// Which search counts: the newest. Read on the search queue between
    /// matches, so a search overtaken stops where it is.
    final class Token: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        @discardableResult func next() -> Int { lock.withLock { value += 1; return value } }
        func isCurrent(_ token: Int) -> Bool { lock.withLock { value == token } }
    }
    private let searchToken = Token()

    /// Search the file's words off the main thread: 300 pages took half a
    /// second on the main thread (measured 2026-11-27), a stall at every
    /// key typed. `scrolling`: a query typed is shown; the same query found
    /// again in a PDF read anew only marks its matches, and leaves the
    /// reader where they were reading.
    func search(_ query: String, scrolling: Bool) {
        let token = searchToken.next()
        guard !query.isEmpty, let data else {
            matches = []
            matchesQuery = query
            highlight()
            find?.found(0, for: query)
            return
        }
        let parsed = searchable ?? Searchable(data)
        searchable = parsed
        DispatchQueue.main.asyncAfter(deadline: .now() + (scrolling ? Self.typingPause : 0)) { [weak self] in
            guard let self, self.searchToken.isCurrent(token) else { return }
            let current = self.searchToken
            weak let owner = self
            Self.searchQueue.async {
                let found = Self.matches(of: query, in: parsed.document) { current.isCurrent(token) }
                DispatchQueue.main.async {
                    guard let self = owner, let found, self.searchToken.isCurrent(token) else { return }
                    self.matches = found
                    self.matchesQuery = query
                    let focused = self.find?.focusedLine
                    self.highlight()
                    self.find?.found(found.count, for: query, more: found.count >= Self.mostMatches)
                    // Found again after a rewrite: the step it was on is
                    // the one shown, so nothing scrolls.
                    self.shown = scrolling ? nil : (query, self.find?.focusedLine ?? focused)
                    if let find = self.find { self.show(match: find.focusedLine, of: find.query) }
                }
            }
        }
    }

    /// The matches of `query`, one after the other from the start, and no
    /// more than `mostMatches`: the count bounds the work, not only what is
    /// kept. Nil when `going` says the search was overtaken.
    nonisolated static func matches(of query: String, in pdf: PDFDocument?,
                                    going: () -> Bool = { true }) -> [(page: Int, range: NSRange)]? {
        guard let pdf else { return [] }
        var found: [(page: Int, range: NSRange)] = []
        var last: PDFSelection?
        var previous: (page: Int, location: Int)?
        while found.count < mostMatches {
            guard going() else { return nil }
            guard let next = pdf.findString(query, fromSelection: last, withOptions: [.caseInsensitive, .diacriticInsensitive]),
                  let page = next.pages.first, next.numberOfTextRanges(on: page) > 0 else { break }
            let index = pdf.index(for: page), range = next.range(at: 0, on: page)
            // Past the end it starts over at the top: the search is done.
            if let previous, (index, range.location) <= (previous.page, previous.location) { break }
            found.append((index, range))
            previous = (index, range.location)
            last = next
        }
        return found
    }

    private func selection(_ match: (page: Int, range: NSRange)) -> PDFSelection? {
        view?.document?.page(at: match.page)?.selection(for: match.range)
    }

    /// Every match marked on the pages, as Preview does.
    private func highlight() {
        guard let view else { return }
        let all = matches.prefix(500).compactMap { match -> PDFSelection? in
            let selection = selection(match)
            selection?.color = NSColor.findHighlightColor.withAlphaComponent(0.45)
            return selection
        }
        view.highlightedSelections = all.isEmpty ? nil : all
        if all.isEmpty { view.clearSelection() }
    }

    /// The match `index` selected and scrolled to, once per step.
    func show(match index: Int?, of query: String) {
        guard query == matchesQuery, shown?.query != query || shown?.match != index else { return }
        shown = (query, index)
        guard let view, let index, matches.indices.contains(index), let selection = selection(matches[index]) else { return }
        view.setCurrentSelection(selection, animate: false)
        view.go(to: selection)
    }
}

/// Anything that isn't text we can show, nor an image or a PDF. Quick Look
/// handles fonts and archives, and it costs a view to ask.
struct QuickLook: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> QLPreviewView {
        let view = QLPreviewView(frame: .zero, style: .normal) ?? QLPreviewView()
        view.previewItem = url as NSURL
        return view
    }

    func updateNSView(_ view: QLPreviewView, context: Context) {
        guard (view.previewItem as? NSURL) as URL? != url else { return }
        view.previewItem = url as NSURL
    }
}
