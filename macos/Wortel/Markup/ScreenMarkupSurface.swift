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
    /// Weak: the host holds the layer, which holds this. Strong, every
    /// glass was kept with its note for as long as Wortel ran.
    private weak var host: NSView?
    private var moved: (() -> Void)?

    /// What a mark is on: a window, and where that window was last seen
    /// (nil while it is not on screen), or the desk.
    private struct Tie {
        var window: ScreenWindow?
        var frame: CGRect?
        /// The mark is the window itself, picked with a click.
        var isWindow: Bool
        /// The windows that lay over the mark when it was made, and so are
        /// part of what was marked. Any other over it later covers it.
        var under: Set<CGWindowID> = []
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
        let desk = desk, onScreen = screen
        let picture: (@escaping (MarkCapture?) -> Void) -> Void = { reply in
            desk.window(window.id) { image in
                if let image { return reply(MarkCapture(image: image, showing: window.frame)) }
                // Not to be had on its own: what shows of it on the screen.
                let part = window.frame.intersection(onScreen).integral
                desk.picture(part) { reply($0.map { MarkCapture(image: $0, showing: part) }) }
            }
        }
        reply(.tied(MarkTie(placement: placement(of: number)!, name: window.name, details: details,
                            picture: picture)))
    }

    /// Tied to the window under `point` (the middle of what was drawn, or
    /// an arrow's tip), or to the desk where there is none.
    func tie(_ number: Int, to box: CGRect, at point: CGPoint, reply: @escaping (MarkTie?) -> Void) {
        guard box.intersects(screen) else { return reply(nil) }
        let windows = desk.windows()
        let window = windows.first { $0.frame.contains(point) }
        ties[number] = Tie(window: window, frame: window?.frame, isWindow: false,
                           under: Self.over(box, of: window?.id, in: windows))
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

    /// The windows lying over `box`, in front of the window `id`; all
    /// that lie over it for a mark on the desk.
    private static func over(_ box: CGRect, of id: CGWindowID?, in windows: [ScreenWindow]) -> Set<CGWindowID> {
        let front = id.flatMap { id in windows.firstIndex { $0.id == id } } ?? windows.count
        return Set(windows[..<front].filter { $0.frame.intersects(box) }.map(\.id))
    }

    /// The marks as they are now, each with some of what is around it, not
    /// the whole screen nor the whole of the windows they are on: a box
    /// over one line of a mail client brought in the whole inbox. A picked
    /// window is the mark, so it comes whole, with a little room.
    ///
    /// Nothing the marks are not about goes in. A mark whose window left
    /// the screen, or that another window has since come over, is left out
    /// (the note says it is not in the picture): the screen there shows
    /// something else now. With none left there is no picture at all, never
    /// the whole display. A picked window is drawn from a picture of its
    /// own, so what lies over it is not in it.
    func whole(_ marks: [Mark], reply: @escaping (MarkupWhole?) -> Void) {
        let windows = desk.windows()
        var shown: [(mark: Mark, placement: MarkPlacement, box: CGRect)] = []
        for mark in marks {
            guard let tie = ties[mark.number], let placement = placement(of: mark.number) else { continue }
            let box = placement.box(of: mark.shape)
            guard box.intersects(screen) else { continue }
            if !tie.isWindow, !Self.over(box, of: tie.window?.id, in: windows).isSubset(of: tie.under) { continue }
            shown.append((mark, placement, box))
        }
        let part = shown.reduce(CGRect.null) { part, item in
            let room = item.mark.shape == .thing ? Self.roomAroundWindow : Self.roomAroundMark
            return part.union(item.box.insetBy(dx: -room, dy: -room))
        }.intersection(screen).integral
        guard !part.isNull, part.width >= 1, part.height >= 1 else { return reply(nil) }
        let size = part.size, all = CGRect(origin: .zero, size: size)
        var placements: [Int: MarkPlacement] = [:]
        for item in shown {
            var placement = item.placement
            placement.origin.x -= part.minX
            placement.origin.y -= part.minY
            placement.clip = all
            placements[item.mark.number] = placement
        }
        // In the picture's points: where each picked window goes, and where
        // the drawings elsewhere are, which a window's own picture must not
        // be laid over.
        let inPart = { (rect: CGRect) in rect.offsetBy(dx: -part.minX, dy: -part.minY) }
        let picked = shown.compactMap { item -> (id: CGWindowID, at: CGRect)? in
            guard let tie = ties[item.mark.number], tie.isWindow, let id = tie.window?.id else { return nil }
            return (id, inPart(item.box))
        }
        let ids = Set(picked.map(\.id))
        let drawn = shown.compactMap { item -> CGRect? in
            guard let tie = ties[item.mark.number], !tie.isWindow, tie.window.map({ ids.contains($0.id) }) != true
            else { return nil }
            return inPart(item.box.insetBy(dx: -MarkStroke.room, dy: -MarkStroke.room))
        }
        let desk = desk
        desk.picture(part) { image in
            guard let image else { return reply(nil) }
            Self.pictures(of: picked.map(\.id), from: desk) { alone in
                let held = Pixels(image: image)
                let windows = picked.compactMap { item in
                    alone[item.id].map { (pixels: Pixels(image: $0), at: item.at) }
                }
                reply(MarkupWhole(draw: { context in
                    Self.draw(held, size: size, windows: windows, keeping: drawn, in: context)
                }, size: size, visible: all, placements: placements))
            }
        }
    }

    /// Each window's own picture, one after another.
    private static func pictures(of ids: [CGWindowID], from desk: Desk, done: [CGWindowID: CGImage] = [:],
                                 reply: @escaping ([CGWindowID: CGImage]) -> Void) {
        guard let id = ids.first else { return reply(done) }
        desk.window(id) { image in
            var done = done
            done[id] = image
            pictures(of: Array(ids.dropFirst()), from: desk, done: done, reply: reply)
        }
    }

    /// The screen's part, each picked window's own picture over it, and the
    /// screen again where something was drawn on another window. The
    /// context's y runs up, the points' down.
    private nonisolated static func draw(_ screen: Pixels, size: CGSize,
                                         windows: [(pixels: Pixels, at: CGRect)],
                                         keeping drawn: [CGRect], in context: CGContext) {
        let up = { (rect: CGRect) in
            CGRect(x: rect.minX, y: size.height - rect.maxY, width: rect.width, height: rect.height)
        }
        let all = CGRect(origin: .zero, size: size)
        context.draw(screen.image, in: all)
        guard !windows.isEmpty else { return }
        for window in windows { context.draw(window.pixels.image, in: up(window.at)) }
        guard !drawn.isEmpty else { return }
        context.saveGState()
        context.clip(to: drawn.map(up))
        context.draw(screen.image, in: all)
        context.restoreGState()
    }

    /// Around a drawn mark in the whole: enough to see where it is.
    static let roomAroundMark: CGFloat = 48
    static let roomAroundWindow: CGFloat = 16

    /// A picture's pixels, to draw on another thread.
    private struct Pixels: @unchecked Sendable {
        let image: CGImage
    }
}

/// What becomes of a ⌘ or ⌃ key while the glass has the keyboard, once the
/// note has passed on it as a shortcut. The app behind looks in front, so
/// none may reach Wortel's menus: ⇧⌘W there ended a session out of sight.
enum GlassKey {
    /// A text key (an arrow, a delete, ⌃A, ⌘.): the note's, as typing is.
    case note
    /// Any other shortcut: nobody's.
    case swallowed
    /// No ⌘ and no ⌃: not a shortcut, left alone.
    case typing

    init(flags: NSEvent.ModifierFlags, keyCode: UInt16, characters: String?) {
        guard flags.contains(.command) || flags.contains(.control) else {
            self = .typing
            return
        }
        // Return, Tab, ⌫, Esc, forward delete, Home, End, the page keys and
        // the arrows, by their key codes.
        let moves: Set<UInt16> = [36, 76, 51, 53, 117, 115, 119, 116, 121, 123, 124, 125, 126]
        if flags.contains(.command) {
            let editing: Set<UInt16> = [51, 117, 123, 124, 125, 126]
            self = (editing.contains(keyCode) && !flags.contains(.control) && !flags.contains(.option))
                || characters == "." ? .note : .swallowed
        } else {
            // ⌃Tab and ⌃` are the menu's; a ⌃ letter is the note's.
            let letter = characters?.first.map { $0.isLetter } ?? false
            self = letter || (moves.contains(keyCode) && keyCode != 48) ? .note : .swallowed
        }
    }
}
