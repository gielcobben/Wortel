import AppKit

/// A window on the screen as it was when the still was taken (`ScreenMarkup`).
struct ScreenWindow: Equatable {
    /// In the still's points, from its top-left.
    let frame: CGRect
    /// The app it belongs to, and its title, as the window server names
    /// them. Another app's words, so cut and cleaned (`MarkText.fromPage`)
    /// before they are kept: they end up in a prompt.
    let app: String?
    let title: String?

    /// How a chip and the copied text call it: `Safari window "GitHub"`.
    var name: String {
        let window = app.map { "\($0) window" } ?? "window"
        guard let title, !title.isEmpty else { return window }
        return "\(window) \"\(title)\""
    }

    /// The windows on the display whose global bounds are `display`, front
    /// to back, with their frames counted from that display's top-left.
    ///
    /// The window server tells this to any app: where each window is, and
    /// whose it is. A window's title needs Screen Recording, which taking
    /// the still needed anyway. Only what sits below the menu bar's level
    /// and has something showing: not the menu bar, the Dock, a window
    /// that is fully clear or one too small to point at.
    static func list(on display: CGRect) -> [ScreenWindow] {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let menuBar = Int(CGWindowLevelForKey(.mainMenuWindow))
        let screen = CGRect(origin: .zero, size: display.size)
        return info.compactMap { window in
            let layer = window[kCGWindowLayer as String] as? Int ?? 0
            guard layer >= 0, layer < menuBar,
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  rect.width >= 40, rect.height >= 40 else { return nil }
            let local = rect.offsetBy(dx: -display.minX, dy: -display.minY).intersection(screen)
            guard !local.isNull, local.width >= 20, local.height >= 20 else { return nil }
            return ScreenWindow(frame: local,
                                app: MarkText.fromPage(window[kCGWindowOwnerName as String], most: 60),
                                title: MarkText.fromPage(window[kCGWindowName as String], most: 80))
        }
    }
}

/// Mark-up over a still of the screen.
///
/// The still is shown at the screen's own size in a window over the whole
/// screen, so a point of the layer is a point of the still and nothing
/// ever moves: a mark is placed once and stays. A click picks the window
/// under it, as ⇧⌘4 then Space does; a drag draws, and the window under
/// the middle of what was drawn is named in the details.
@MainActor
final class ScreenMarkupSurface: MarkupSurface {
    private let still: CGImage
    private let windows: [ScreenWindow]
    /// The screen, in points.
    private let size: CGSize
    private let imageView: NSImageView
    /// The window each picked mark is, by its place in `windows`.
    private var picked: [Int: Int] = [:]
    private var drawn: Set<Int> = []

    init(still: CGImage, size: CGSize, windows: [ScreenWindow], imageView: NSImageView) {
        self.still = still
        self.size = size
        self.windows = windows
        self.imageView = imageView
    }

    var view: NSView? { imageView }
    var picksThings: Bool { true }
    var scrollsInside: Bool { false }
    var readingColumn: CGRect? { nil }

    /// The layer has the still's frame: nothing to convert.
    func attach(to layer: NSView) {}
    /// A still never moves.
    func activate(moved: @escaping () -> Void) {}

    func deactivate(forgetting: Bool) {
        guard forgetting else { return }
        picked = [:]
        drawn = []
    }

    // MARK: - Marks

    private var screen: CGRect { CGRect(origin: .zero, size: size) }

    private func window(at point: CGPoint) -> Int? {
        windows.firstIndex { $0.frame.contains(point) }
    }

    /// The app of the window under a mark, said about every mark: "the
    /// box is over Ikoon" is half of what the agent needs to know.
    func app(of mark: Mark) -> String? {
        if let index = picked[mark.number] { return windows[index].app }
        guard let placement = placement(of: mark.number) else { return nil }
        let box = placement.box(of: mark.shape)
        return window(at: CGPoint(x: box.midX, y: box.midY)).flatMap { windows[$0].app }
    }

    func probe(at point: CGPoint, reply: @escaping (CGRect?) -> Void) {
        reply(window(at: point).map { windows[$0].frame })
    }

    func pick(_ number: Int, at point: CGPoint, unless picked: [Int], reply: @escaping (MarkPick?) -> Void) {
        guard let index = window(at: point) else { return reply(nil) }
        if let already = picked.first(where: { self.picked[$0] == index }) { return reply(.already(already)) }
        self.picked[number] = index
        let window = windows[index]
        var details = MarkDetails()
        details.kind = "window"
        details.app = window.app
        details.title = window.title
        reply(.tied(MarkTie(placement: placement(of: number)!, name: window.name, details: details)))
    }

    func tie(_ number: Int, to box: CGRect, reply: @escaping (MarkTie?) -> Void) {
        guard box.intersects(screen) else { return reply(nil) }
        drawn.insert(number)
        var details = MarkDetails()
        details.app = window(at: CGPoint(x: box.midX, y: box.midY)).flatMap { windows[$0].app }
        reply(MarkTie(placement: placement(of: number)!, name: nil, details: details))
    }

    func placement(of number: Int) -> MarkPlacement? {
        if let index = picked[number] {
            let frame = windows[index].frame
            return MarkPlacement(origin: frame.origin, size: frame.size, scale: 1, clip: screen)
        }
        guard drawn.contains(number) else { return nil }
        return MarkPlacement(origin: .zero, size: size, scale: 1, clip: screen)
    }

    func forget(_ number: Int) {
        picked[number] = nil
        drawn.remove(number)
    }

    /// The whole screen is in view.
    func reveal(_ mark: Mark, coveredBelow covered: CGFloat) {}
    func expectsMove(deltaX: CGFloat, deltaY: CGFloat) -> Bool { false }

    // MARK: - Pictures

    /// Pixels a point of the still.
    private var density: CGFloat { CGFloat(still.width) / max(size.width, 1) }

    private func pixels(_ rect: CGRect) -> CGImage? {
        let crop = CGRect(x: rect.minX * density, y: rect.minY * density,
                          width: rect.width * density, height: rect.height * density)
            .integral.intersection(CGRect(x: 0, y: 0, width: still.width, height: still.height))
        guard !crop.isNull, crop.width >= 1, crop.height >= 1 else { return nil }
        return still.cropping(to: crop)
    }

    func capture(_ rect: CGRect, reply: @escaping (MarkCapture?) -> Void) {
        let inside = rect.intersection(screen)
        guard !inside.isNull, inside.width >= 1, inside.height >= 1, let cut = pixels(inside),
              let picture = ViewPicture.onBackground(cut, CGColor(gray: 1, alpha: 1)) else { return reply(nil) }
        reply(MarkCapture(image: picture, showing: inside))
    }

    /// The windows the marks are on, not the whole screen: what the note
    /// is about, without the rest of the desk. A mark on no window brings
    /// in only itself.
    func whole(_ marks: [Mark], reply: @escaping (MarkupWhole?) -> Void) {
        var part = CGRect.null
        for mark in marks {
            guard let placement = placement(of: mark.number) else { continue }
            let box = placement.box(of: mark.shape)
            part = part.union(box)
            if let index = picked[mark.number] ?? window(at: CGPoint(x: box.midX, y: box.midY)) {
                part = part.union(windows[index].frame)
            }
        }
        part = part.isNull ? screen : part.insetBy(dx: -16, dy: -16).intersection(screen).integral
        guard let cut = pixels(part) else { return reply(nil) }
        let size = part.size, all = CGRect(origin: .zero, size: size)
        var placements: [Int: MarkPlacement] = [:]
        for mark in marks {
            guard var placement = placement(of: mark.number) else { continue }
            placement.origin.x -= part.minX
            placement.origin.y -= part.minY
            placement.clip = all
            placements[mark.number] = placement
        }
        let held = Pixels(image: cut)
        reply(MarkupWhole(draw: { context in
            context.draw(held.image, in: CGRect(origin: .zero, size: size))
        }, size: size, visible: all, placements: placements))
    }

    /// The still's pixels, to draw on another thread.
    private struct Pixels: @unchecked Sendable {
        let image: CGImage
    }
}
