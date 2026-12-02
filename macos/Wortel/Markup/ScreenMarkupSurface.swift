import AppKit

/// A window on the screen, as the window server tells it.
struct ScreenWindow: Equatable {
    let id: CGWindowID
    /// In the display's points, from its top-left.
    let frame: CGRect
    /// The app it belongs to, and its title. Another app's words, so cut
    /// and cleaned (`MarkText.fromPage`) before they are kept: they end up
    /// in a prompt.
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
    /// The window server tells any app where each window is and whose it
    /// is. A window's title needs Screen Recording, which pictures need
    /// anyway. Only what sits below the Dock's level and has something
    /// showing: not the Dock, the menu bar, Wortel's own glass (above
    /// them), a window that is fully clear or one too small to point at.
    /// The Dock showing is a window at the Dock's level as large as the
    /// screen (measured 2026-12-01), and the menu bar's level let it in:
    /// the whole screen was lit. Its owner is checked too, should a Dock
    /// window turn up at another level.
    static func list(on display: CGRect) -> [ScreenWindow] {
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        let dock = Int(CGWindowLevelForKey(.dockWindow))
        let screen = CGRect(origin: .zero, size: display.size)
        return info.compactMap { window in
            let layer = window[kCGWindowLayer as String] as? Int ?? 0
            guard layer >= 0, layer < dock,
                  window[kCGWindowOwnerName as String] as? String != "Dock",
                  (window[kCGWindowAlpha as String] as? Double ?? 1) > 0.01,
                  let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let rect = frame(of: window, on: display),
                  rect.width >= 40, rect.height >= 40,
                  rect.intersects(screen) else { return nil }
            return ScreenWindow(id: id, frame: rect,
                                app: MarkText.fromPage(window[kCGWindowOwnerName as String], most: 60),
                                title: MarkText.fromPage(window[kCGWindowName as String], most: 80))
        }
    }

    /// Where these windows are now, from the display's top-left. A window
    /// not on screen (closed, minimised, on another Space) is left out.
    /// Asked by id, which costs far less than the whole list: it is asked
    /// every frame while there are marks.
    static func frames(of ids: [CGWindowID], on display: CGRect) -> [CGWindowID: CGRect] {
        guard !ids.isEmpty else { return [:] }
        var values = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        let array = values.withUnsafeMutableBufferPointer { buffer in
            CFArrayCreate(nil, buffer.baseAddress, buffer.count, nil)
        }
        let info = CGWindowListCreateDescriptionFromArray(array) as? [[String: Any]] ?? []
        var frames: [CGWindowID: CGRect] = [:]
        for window in info {
            guard window[kCGWindowIsOnscreen as String] as? Bool == true,
                  let id = window[kCGWindowNumber as String] as? CGWindowID,
                  let rect = frame(of: window, on: display) else { continue }
            frames[id] = rect
        }
        return frames
    }

    private static func frame(of window: [String: Any], on display: CGRect) -> CGRect? {
        guard let bounds = window[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { return nil }
        return rect.offsetBy(dx: -display.minX, dy: -display.minY)
    }
}

/// Mark-up on glass over the live screen.
///
/// The screen goes on working under the marks; they are drawn on a clear
/// window of Wortel's over it (`ScreenMarkup`). A mark is tied to the window
/// under it when it is made and moves with that window, as a sticker on the
/// window's glass would: dragged, it follows; minimised, closed or on
/// another Space, it is not drawn. What scrolls inside a window it cannot
/// follow: no app tells another where its content is. A mark over no
/// window stays where it was drawn.
///
/// A mark's picture is taken when it is made, of the screen as it is then
/// and without the glass, so marks made between changes to an app each
/// show their own moment.
@MainActor
final class ScreenMarkupSurface: MarkupSurface {
    /// What the window server and the screen say, asked when needed. The
    /// app's is `ScreenMarkup`'s; a test hands in its own.
    struct Desk {
        /// The windows on the display now, front to back.
        var windows: () -> [ScreenWindow]
        /// Where these windows are now; one not on screen is left out.
        var frames: ([CGWindowID]) -> [CGWindowID: CGRect]
        /// A picture of part of the display as it is now, without the glass.
        var picture: (CGRect, @escaping (CGImage?) -> Void) -> Void
        /// A picture of one window alone, as it is now: what lies over it
        /// is not in it.
        var window: (CGWindowID, @escaping (CGImage?) -> Void) -> Void
    }

    private let desk: Desk
    /// The display, in points.
    private let size: CGSize
    private let host: NSView
    private var moved: (() -> Void)?

    /// What a mark is on: a window, and where that window was last seen
    /// (nil while it is not on screen), or the desk.
    private struct Tie {
        var window: ScreenWindow?
        var frame: CGRect?
        /// The mark is the window itself, picked with a click.
        var isWindow: Bool
    }
    private var ties: [Int: Tie] = [:]

    init(desk: Desk, size: CGSize, host: NSView) {
        self.desk = desk
        self.size = size
        self.host = host
    }

    var view: NSView? { host }
    var picksThings: Bool { true }
    var scrollsInside: Bool { false }
    var readingColumn: CGRect? { nil }

    /// The layer has the display's frame: nothing to convert.
    func attach(to layer: NSView) {}

    func activate(moved: @escaping () -> Void) {
        self.moved = moved
    }

    func deactivate(forgetting: Bool) {
        moved = nil
        if forgetting { ties = [:] }
    }

    /// Look where the marks' windows are now, and move the marks if one
    /// moved. Every frame while mark-up is on (`ScreenMarkup.tick`).
    func follow() {
        let ids = Array(Set(ties.values.compactMap { $0.window?.id }))
        guard !ids.isEmpty else { return }
        let now = desk.frames(ids)
        var changed = false
        for (number, tie) in ties {
            guard let id = tie.window?.id, now[id] != tie.frame else { continue }
            ties[number]?.frame = now[id]
            changed = true
        }
        if changed { moved?() }
    }

    // MARK: - Marks

    private var screen: CGRect { CGRect(origin: .zero, size: size) }

    /// The app of the window a mark is on: "the box is over Ikoon" is half
    /// of what the agent needs to know.
    func app(of mark: Mark) -> String? {
        ties[mark.number]?.window?.app
    }

    /// The windows as they were a moment ago, for the outline that follows
    /// the pointer: read again at most four times a second, not on every
    /// frame the pointer moves. A pick or a drawing reads them anew.
    private var recent: (at: Date, windows: [ScreenWindow])?

    private var windowsNow: [ScreenWindow] {
        if recent == nil || Date().timeIntervalSince(recent!.at) > 0.25 {
            recent = (Date(), desk.windows())
        }
        return recent?.windows ?? []
    }

    func probe(at point: CGPoint, reply: @escaping (CGRect?) -> Void) {
        reply(windowsNow.first { $0.frame.contains(point) }?.frame)
    }

    /// The part of the window under a point that shows: its frame, less
    /// every window in front of it, as ⇧⌘4 then Space lights it. Its whole
    /// frame lit the windows in front of it too, and a window as large as
    /// the screen lit everything.
    func outline(at point: CGPoint) -> CGPath? {
        let windows = windowsNow
        guard let index = windows.firstIndex(where: { $0.frame.contains(point) }) else { return nil }
        let frame = windows[index].frame
        var shape = CGPath(rect: frame, transform: nil)
        for front in windows[..<index] where front.frame.intersects(frame) {
            shape = shape.subtracting(CGPath(rect: front.frame, transform: nil))
        }
        return shape
    }

    func pick(_ number: Int, at point: CGPoint, unless picked: [Int], reply: @escaping (MarkPick?) -> Void) {
        guard let window = desk.windows().first(where: { $0.frame.contains(point) }) else { return reply(nil) }
        if let already = picked.first(where: { ties[$0]?.isWindow == true && ties[$0]?.window?.id == window.id }) {
            return reply(.already(already))
        }
        ties[number] = Tie(window: window, frame: window.frame, isWindow: true)
        var details = MarkDetails()
        details.kind = "window"
        details.app = window.app
        details.title = window.title
        // The window alone, whole where another lies over it: a click on
        // the part that shows means that window, not what covers the rest.
        let desk = desk
        let picture: (@escaping (MarkCapture?) -> Void) -> Void = { reply in
            desk.window(window.id) { image in
                reply(image.map { MarkCapture(image: $0, showing: window.frame) })
            }
        }
        reply(.tied(MarkTie(placement: placement(of: number)!, name: window.name, details: details,
                            picture: picture)))
    }

    /// Tied to the window under `point` (the middle of what was drawn, or
    /// an arrow's tip), or to the desk where there is none.
    func tie(_ number: Int, to box: CGRect, at point: CGPoint, reply: @escaping (MarkTie?) -> Void) {
        guard box.intersects(screen) else { return reply(nil) }
        let window = desk.windows().first { $0.frame.contains(point) }
        ties[number] = Tie(window: window, frame: window?.frame, isWindow: false)
        var details = MarkDetails()
        details.app = window?.app
        reply(MarkTie(placement: placement(of: number)!, name: nil, details: details))
    }

    func placement(of number: Int) -> MarkPlacement? {
        guard let tie = ties[number] else { return nil }
        guard tie.window != nil else { return MarkPlacement(origin: .zero, size: size, scale: 1, clip: screen) }
        guard let frame = tie.frame else { return nil }
        return MarkPlacement(origin: frame.origin, size: frame.size, scale: 1, clip: screen)
    }

    func forget(_ number: Int) {
        ties[number] = nil
    }

    /// The marks are where they are on the screen: nothing to scroll.
    func reveal(_ mark: Mark, coveredBelow covered: CGFloat) {}
    func expectsMove(deltaX: CGFloat, deltaY: CGFloat) -> Bool { false }

    // MARK: - Pictures

    func capture(_ rect: CGRect, reply: @escaping (MarkCapture?) -> Void) {
        let inside = rect.intersection(screen).integral
        guard !inside.isNull, inside.width >= 1, inside.height >= 1 else { return reply(nil) }
        desk.picture(inside) { image in
            reply(image.map { MarkCapture(image: $0, showing: inside) })
        }
    }

    /// The marks as they are now, each with some of what is around it, not
    /// the whole screen nor the whole of the windows they are on: a box
    /// over one line of a mail client brought in the whole inbox. A picked
    /// window is the mark, so it comes whole, with a little room.
    func whole(_ marks: [Mark], reply: @escaping (MarkupWhole?) -> Void) {
        var part = CGRect.null
        for mark in marks {
            guard let placement = placement(of: mark.number) else { continue }
            let room = mark.shape == .thing ? Self.roomAroundWindow : Self.roomAroundMark
            part = part.union(placement.box(of: mark.shape).insetBy(dx: -room, dy: -room))
        }
        part = part.isNull ? screen : part.intersection(screen).integral
        guard !part.isNull, part.width >= 1, part.height >= 1 else { return reply(nil) }
        let size = part.size, all = CGRect(origin: .zero, size: size)
        var placements: [Int: MarkPlacement] = [:]
        for mark in marks {
            guard var placement = placement(of: mark.number) else { continue }
            placement.origin.x -= part.minX
            placement.origin.y -= part.minY
            placement.clip = all
            placements[mark.number] = placement
        }
        desk.picture(part) { image in
            guard let image else { return reply(nil) }
            let held = Pixels(image: image)
            reply(MarkupWhole(draw: { context in
                context.draw(held.image, in: CGRect(origin: .zero, size: size))
            }, size: size, visible: all, placements: placements))
        }
    }

    /// Around a drawn mark in the whole: enough to see where it is.
    static let roomAroundMark: CGFloat = 48
    static let roomAroundWindow: CGFloat = 16

    /// A picture's pixels, to draw on another thread.
    private struct Pixels: @unchecked Sendable {
        let image: CGImage
    }
}
