import AppKit

/// Mark-up over an image, or the picture an SVG makes.
///
/// Every mark is tied to the picture itself, in the picture's own points.
/// What moves it is the view being resized, which scales the picture down
/// to fit, and a pinch, which magnifies the scroll view the picture is in
/// (`ZoomingImageView`) and lets it scroll. So a mark's unit is how large
/// one point of the picture is shown, and it is shown only where the
/// scroll view shows the picture.
///
/// A mark's picture is not a snapshot of the screen. It is cut from the
/// file's own pixels, which for a screenshot shown at half its size is four
/// times what the screen has.
@MainActor
final class ImageMarkupSurface: MarkupSurface {
    private let views: MarkupViews
    private weak var layer: NSView?
    private var moved: (() -> Void)?
    private let watch = ViewWatch()
    /// The clip view of the scroll view the picture is in: a pinch and a
    /// scroll move its bounds and not the picture's frame.
    private let zoomWatch = ViewWatch()
    private var tied: Set<Int> = []

    init(views: MarkupViews) {
        self.views = views
    }

    var view: NSView? { views.image }
    var picksThings: Bool { false }
    var scrollsInside: Bool { false }
    var readingColumn: CGRect? { nil }

    // MARK: - On and off

    /// The layer, and with it which of the file's previews the marks are
    /// on, where the file is shown more than once (`MarkupViews`).
    func attach(to layer: NSView) {
        self.layer = layer
        views.layer = layer
    }

    func activate(moved: @escaping () -> Void) {
        self.moved = moved
        views.onChange = { [weak self] in self?.changed() }
        observe()
    }

    func deactivate(forgetting: Bool) {
        moved = nil
        views.onChange = {}
        watch.stop()
        zoomWatch.stop()
        if forgetting { tied = [] }
    }

    /// Watch the image view that is there now: it is made anew with its
    /// tab.
    private func observe() {
        watch.watch(views.image) { [weak self] in self?.moved?() }
        zoomWatch.watch(views.image?.enclosingScrollView?.contentView, scrolling: true) { [weak self] in
            self?.moved?()
        }
    }

    /// The image view is another one, or shows another picture.
    private func changed() {
        observe()
        moved?()
    }

    // MARK: - Marks

    /// Where the picture is drawn in the layer, and how large one of its
    /// points is. The view scales it down to fit and never up, centred, in
    /// its own points; a pinch then magnifies those points.
    private var shown: (rect: CGRect, scale: CGFloat)? {
        guard let view = views.image, let layer, let image = view.image,
              image.size.width > 0, image.size.height > 0,
              view.bounds.width > 0, view.bounds.height > 0 else { return nil }
        let bounds = view.bounds
        let frame = layer.convert(bounds, from: view)
        let fit = min(1, bounds.width / image.size.width, bounds.height / image.size.height)
        let scale = fit * frame.width / bounds.width
        guard scale > 0 else { return nil }
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        return (CGRect(x: frame.midX - size.width / 2, y: frame.midY - size.height / 2,
                       width: size.width, height: size.height), scale)
    }

    func probe(at point: CGPoint, reply: @escaping (CGRect?) -> Void) { reply(nil) }
    func pick(_ number: Int, at point: CGPoint, unless picked: [Int], reply: @escaping (MarkPick?) -> Void) { reply(nil) }

    func tie(_ number: Int, to box: CGRect, at point: CGPoint, reply: @escaping (MarkTie?) -> Void) {
        // Drawn wholly beside the picture, or over the part of a zoomed
        // one that is scrolled out of sight: nothing there to mark.
        guard let shown, let layer, shown.rect.intersection(clip(in: layer)).intersects(box)
        else { return reply(nil) }
        tied.insert(number)
        guard let placement = placement(of: number) else { return reply(nil) }
        reply(MarkTie(placement: placement, name: nil, details: MarkDetails()))
    }

    func placement(of number: Int) -> MarkPlacement? {
        guard tied.contains(number), let shown, let layer else { return nil }
        return MarkPlacement(origin: shown.rect.origin, size: shown.rect.size, scale: shown.scale,
                             clip: clip(in: layer))
    }

    func forget(_ number: Int) { tied.remove(number) }

    // MARK: - Scrolling

    /// The part of the layer the picture can show in: the scroll view's,
    /// where it is in one, so a zoomed picture's mark ends at its edge.
    private func clip(in layer: NSView) -> CGRect {
        guard let scroll = views.image?.enclosingScrollView else { return layer.bounds }
        let clip = scroll.clip(in: layer).intersection(layer.bounds)
        return clip.isNull ? .zero : clip
    }

    /// Unzoomed, all of the picture is in view and this does nothing. Zoomed,
    /// the picture is scrolled to the mark, as a file's rows are.
    func reveal(_ mark: Mark, coveredBelow covered: CGFloat) {
        guard let layer, let scroll = views.image?.enclosingScrollView,
              let placement = placement(of: mark.number) else { return }
        scroll.reveal(placement.box(of: mark.shape), within: placement.clip, of: layer, coveredBelow: covered)
    }

    /// A scroll moves the clip view, which is heard in the same call, so
    /// nothing is ever owed.
    func expectsMove(deltaX: CGFloat, deltaY: CGFloat) -> Bool { false }

    // MARK: - Pictures

    /// The file's own pixels: its largest bitmap, which the preview has
    /// decoded already. Or, for a picture with no pixels of its own (an
    /// SVG, a PDF page), twice its size in points and never more than
    /// `ViewPicture.mostPixels` a side: an SVG's size is whatever the file
    /// declares, and one that declares 100,000 points must not be drawn
    /// into a bitmap of 200,000.
    private static func pixels(of image: NSImage) -> CGImage? {
        let bitmaps = image.representations.compactMap { $0 as? NSBitmapImageRep }
        if let largest = bitmaps.max(by: { $0.pixelsWide < $1.pixelsWide }), let pixels = largest.cgImage {
            return pixels
        }
        let most = CGFloat(ViewPicture.mostPixels)
        let scale = min(2, most / image.size.width, most / image.size.height)
        guard scale > 0, scale.isFinite else { return nil }
        var rect = CGRect(x: 0, y: 0, width: max((image.size.width * scale).rounded(), 1),
                          height: max((image.size.height * scale).rounded(), 1))
        return image.cgImage(forProposedRect: &rect, context: nil, hints: nil)
    }

    func capture(_ rect: CGRect, reply: @escaping (MarkCapture?) -> Void) {
        guard let shown, let view = views.image, let image = view.image,
              let pixels = Self.pixels(of: image) else { return reply(nil) }
        let inside = rect.intersection(shown.rect)
        guard !inside.isNull, inside.width >= 1, inside.height >= 1 else { return reply(nil) }
        let perPoint = CGSize(width: CGFloat(pixels.width) / image.size.width,
                              height: CGFloat(pixels.height) / image.size.height)
        let crop = CGRect(x: (inside.minX - shown.rect.minX) / shown.scale * perPoint.width,
                          y: (inside.minY - shown.rect.minY) / shown.scale * perPoint.height,
                          width: inside.width / shown.scale * perPoint.width,
                          height: inside.height / shown.scale * perPoint.height)
            .integral.intersection(CGRect(x: 0, y: 0, width: pixels.width, height: pixels.height))
        guard !crop.isNull, crop.width >= 1, crop.height >= 1, let cut = pixels.cropping(to: crop),
              let picture = ViewPicture.onBackground(cut, ViewPicture.background(of: view)) else { return reply(nil) }
        reply(MarkCapture(image: picture, showing: inside))
    }

    func whole(_ marks: [Mark], reply: @escaping (MarkupWhole?) -> Void) {
        guard let view = views.image, let image = view.image, let pixels = Self.pixels(of: image),
              image.size.width > 0, image.size.height > 0 else { return reply(nil) }
        let size = image.size
        let all = CGRect(origin: .zero, size: size)
        var placements: [Int: MarkPlacement] = [:]
        for number in tied {
            placements[number] = MarkPlacement(origin: .zero, size: size, scale: 1, clip: all)
        }
        let held = Pixels(image: pixels)
        var whole = MarkupWhole(draw: { context in
            context.draw(held.image, in: CGRect(origin: .zero, size: size))
        }, size: size, visible: all, placements: placements)
        whole.background = ViewPicture.background(of: view)
        reply(whole)
    }

    /// A picture's pixels, to draw on another thread.
    private struct Pixels: @unchecked Sendable {
        let image: CGImage
    }
}
