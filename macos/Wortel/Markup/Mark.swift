import CoreGraphics
import Foundation

// Mark-up: pointing at what a preview shows and saying something about it,
// for an agent to read (docs/architecture/mark-up.md). This file is the part
// with no view in it: what a mark is, and what is written down about it.

/// The colours marks take, in turn. The system's own, in the Finder's tag
/// order where the Finder has them. Yellow is left out: a 3pt yellow line on
/// a white page can't be read. They repeat after seven, which is why a mark
/// also has a number.
enum MarkColour: Int, CaseIterable {
    case red, orange, green, blue, purple, pink, teal

    static func of(_ number: Int) -> MarkColour {
        allCases[((number - 1) % allCases.count + allCases.count) % allCases.count]
    }

    /// What the details file calls it, for a sentence like "the red one".
    var name: String {
        switch self {
        case .red: return "red"
        case .orange: return "orange"
        case .green: return "green"
        case .blue: return "blue"
        case .purple: return "purple"
        case .pink: return "pink"
        case .teal: return "teal"
        }
    }
}

/// What an area is drawn with. The pen is a hand's own line; the others are
/// for what a hand draws badly: a straight-sided box, an arrow from one
/// thing to another, a wide see-through stroke over text.
enum MarkPen: String, CaseIterable {
    case pen, box, arrow, highlighter

    /// What a mark drawn with it is called, before its number.
    var word: String {
        switch self {
        case .pen: return "area"
        case .box: return "box"
        case .arrow: return "arrow"
        case .highlighter: return "highlight"
        }
    }

    /// How wide its line is, and how much of what is under it shows through.
    var width: CGFloat { self == .highlighter ? 14 : MarkStroke.width }
    var opacity: CGFloat { self == .highlighter ? 0.35 : 1 }
}

/// The tool in hand while marking up: one of the pens, or the one that
/// moves a drawing already made.
enum MarkupTool: Equatable, CaseIterable {
    // The box first: it is what is in hand to begin with. Most marks say
    // "this area", and a box says it exactly, where a hand's loop is rough.
    case box, pen, arrow, highlighter, move
    /// Over the screen only (`ScreenMarkup`): the glass lets the pointer
    /// through to the apps under it, and only the note bar takes it.
    case through

    /// The bar's order. A preview's is as it shipped: the pens, a divider,
    /// Move. Over the screen the two that draw nothing come first, as a
    /// drawing app has its pointer first, then the pens (`MarkupNoteBar`).
    static func bar(overScreen: Bool) -> [MarkupTool] {
        overScreen ? [.through, .move, .box, .pen, .arrow, .highlighter]
                   : [.box, .pen, .arrow, .highlighter, .move]
    }

    /// What it draws with, or nil for the one that draws nothing.
    var pen: MarkPen? {
        switch self {
        case .pen: return .pen
        case .box: return .box
        case .arrow: return .arrow
        case .highlighter: return .highlighter
        case .move, .through: return nil
        }
    }

    var name: String {
        switch self {
        case .pen: return "Pen"
        case .box: return "Box"
        case .arrow: return "Arrow"
        case .highlighter: return "Highlighter"
        case .move: return "Move"
        case .through: return "Use Apps"
        }
    }

    var symbol: String {
        switch self {
        case .pen: return "scribble"
        case .box: return "rectangle"
        case .arrow: return "arrow.up.right"
        case .highlighter: return "highlighter"
        case .move: return "arrow.up.and.down.and.arrow.left.and.right"
        case .through: return "cursorarrow"
        }
    }
}

/// One thing pointed at: an element that was picked, or an area that was
/// drawn around.
struct Mark: Identifiable, Equatable {
    /// 1, 2, 3 in the order they were made. Never reused while a note
    /// lives: a number on the page and in a sentence has to stay the same
    /// thing when the mark before it is removed.
    let number: Int
    var id: Int { number }
    var colour: MarkColour { .of(number) }

    enum Shape: Equatable {
        /// The whole of what it is tied to: a picked element.
        case thing
        /// A drawn area. The box and the ink are in the units of what the
        /// mark is tied to, measured from its origin, so they move and
        /// scale with it (`MarkPlacement`).
        case area(box: CGRect, ink: [CGPoint])
    }

    let shape: Shape
    /// What it is called without its number: `button "Download"`, or "area".
    let name: String
    /// The picture's file name in the note's folder, once it is written.
    var picture: String?
    var details: MarkDetails
    /// What a drawn area was drawn with. A picked element has no pen.
    var pen = MarkPen.pen

    /// How a chip and the copied text refer to it. An element has a name of
    /// its own; a drawn mark only has what it is and its number.
    var reference: String {
        if case .area = shape { return "\(pen.word) \(number)" }
        return name
    }
}

/// Where a mark is now, in the view the marks lie over: the origin and size
/// of what it is tied to, how many points one of its units is, and the part
/// of the view it may show in (a mark inside a scrolling panel is cut off
/// where the panel is).
struct MarkPlacement: Equatable {
    var origin: CGPoint
    var size: CGSize
    var scale: CGFloat
    var clip: CGRect

    /// The mark's box in the view.
    func box(of shape: Mark.Shape) -> CGRect {
        switch shape {
        case .thing:
            return CGRect(origin: origin, size: size)
        case .area(let box, _):
            return CGRect(x: origin.x + box.minX * scale, y: origin.y + box.minY * scale,
                          width: box.width * scale, height: box.height * scale)
        }
    }

    /// Where a mark's numbered badge goes: on the corner of a picked
    /// element, and where the hand began on a drawn area, so the number
    /// touches the ink it belongs to (on the corner of the area's box it
    /// floated beside a loop, belonging to nothing).
    func badge(of shape: Mark.Shape) -> CGPoint {
        if case .area(_, let ink) = shape, let first = ink.first { return point(first) }
        return box(of: shape).origin
    }

    /// A point of the ink in the view.
    func point(_ point: CGPoint) -> CGPoint {
        CGPoint(x: origin.x + point.x * scale, y: origin.y + point.y * scale)
    }

    /// A drawn area and its ink, both in the view, as a shape in the units
    /// of what is placed here, from its origin: the other way from
    /// `box(of:)` and `point`. That is what lets a drawing move and zoom
    /// with what it is tied to.
    func shape(of area: CGRect, ink: [CGPoint]) -> Mark.Shape {
        func own(_ point: CGPoint) -> CGPoint {
            CGPoint(x: (point.x - origin.x) / scale, y: (point.y - origin.y) / scale)
        }
        return .area(box: CGRect(origin: own(area.origin),
                                 size: CGSize(width: area.width / scale, height: area.height / scale)),
                     ink: ink.map(own))
    }
}

/// Where a mark has to go for its chip's click to show it.
///
/// What is brought into view is the mark's own box, never the thing it is
/// tied to: a box drawn on a page is tied to the element around it, which
/// can be the whole of a long article, and centring that put the box 350
/// to 1,300pt off the screen (measured 2026-11-25). And "in view" is the
/// room left uncovered: the note bar floats over the bottom of the preview,
/// and a mark under it counted as shown.
enum MarkReveal {
    /// How far `box` has to move to be shown in `room`, both in one view's
    /// points. Nothing when it is wholly there already: a mark in view
    /// stays where the eye found it. Otherwise, on each side where it is
    /// not inside, to the middle of the room, or where it is larger than
    /// the room, its start to the room's start: a mark's top and left are
    /// where it begins, and its middle could be anything. `moving` says
    /// the view has scrolled up or down for it already (to a block that
    /// was not built): it is placed as one that had to move, even where
    /// that scroll happened to leave it inside.
    static func shift(_ box: CGRect, into room: CGRect, moving: Bool = false) -> CGVector {
        guard !box.isNull, !room.isNull, room.width > 0, room.height > 0 else { return .zero }
        let slack: CGFloat = 0.5
        func along(_ start: CGFloat, _ length: CGFloat, _ roomStart: CGFloat, _ roomLength: CGFloat,
                   settled: Bool) -> CGFloat {
            if settled, start >= roomStart - slack, start + length <= roomStart + roomLength + slack { return 0 }
            if length <= roomLength { return (roomStart + roomLength / 2) - (start + length / 2) }
            return roomStart - start
        }
        return CGVector(dx: along(box.minX, box.width, room.minX, room.width, settled: true),
                        dy: along(box.minY, box.height, room.minY, room.height, settled: !moving))
    }

    /// The part of a view of `size` that the note bar does not cover, when
    /// it covers `covered` points of its bottom.
    static func room(_ size: CGSize, coveredBelow covered: CGFloat) -> CGRect {
        CGRect(x: 0, y: 0, width: size.width, height: max(size.height - max(covered, 0), 0))
    }
}

/// What the details file says about a mark. Everything optional is left out
/// of the file when a kind of preview has nothing to say there.
struct MarkDetails: Codable, Equatable {
    var number = 0
    var colour = ""
    /// "element", "line" (of a PDF) or "area".
    var kind = ""
    /// What a drawn area was drawn with: "pen", "box", "arrow", "highlighter".
    var shape: String?
    var name = ""
    var picture: String?
    /// Where it is in the page or file, in its own units: x, y, width, height.
    var bounds: [Double]?
    /// In a PDF: the page it is on, counted from 1.
    var page: Int?

    // A page's element.
    var tag: String?
    var role: String?
    /// A page's element's text, or in a PDF the text of the line picked
    /// or of the lines inside an area.
    var text: String?
    var selector: String?
    /// The selector of the frame it is in, when it is in one.
    var frame: String?
    var styles: [String: String]?
    var html: String?
    /// For an area in a page: what lies inside it.
    var elements: [Inside]?

    // On the screen: the app of the window the mark is on, and that
    // window's title when the mark is the window.
    var app: String?
    var title: String?

    struct Inside: Codable, Equatable {
        var name: String
        var selector: String?
        var text: String?
    }
}

/// Text that came from what was marked up, made safe to put on the
/// clipboard.
///
/// A page names its own elements: an `aria-label`, an id, a class are
/// whatever the page's author wrote. What is copied is pasted into a
/// terminal, where an escape character is an instruction and a line break
/// can end one prompt and start another. So nothing from a preview reaches
/// the note with a control character, a line or paragraph separator, or an
/// invisible formatting character (the ones that reorder text or hide in
/// it) still in it.
///
/// Nor with a message hidden in what does not show. A variation selector,
/// the combining grapheme joiner, a Hangul filler and the tag characters are
/// drawn as nothing, and a run of them can spell out a whole instruction
/// after one visible letter: an id of `x` and 400,000 variation selectors
/// read `div #x` on the chip and reached the clipboard whole (found in
/// review, 2026-11-27). So every default-ignorable character goes too, but for the
/// two an emoji is drawn with: a VS16 straight after one, and a joiner
/// between two. And a letter keeps eight combining marks at most: more than
/// any script stacks, and fewer than a tower of them that covers the lines
/// around it.
enum MarkText {
    /// The most combining marks one letter keeps.
    static let marksPerLetter = 8

    /// `text` with those characters gone. On one line, every run of white
    /// space becomes one space; with `lines` kept, a new line and a tab
    /// stay (for HTML in the details file, which is written as JSON).
    static func clean(_ text: String, lines: Bool = false) -> String {
        var out = String.UnicodeScalarView()
        var gap = false
        // How many marks the letter last kept has.
        var marks = 0
        // The character last kept is an emoji (a digit counts, for a
        // keycap's VS16), or one drawn as a picture, which a joiner may join
        // to the next.
        var emoji = false
        var picture = false
        // A joiner after a picture, kept only if a picture comes next.
        var joining = false
        func keep(_ scalar: Unicode.Scalar) {
            if joining, !gap, isPicture(scalar) { out.append("\u{200D}") }
            joining = false
            if gap, !out.isEmpty { out.append(" ") }
            gap = false
            out.append(scalar)
        }
        // Between words, or at a line's start: nothing is joined across it.
        func apart() {
            joining = false
            emoji = false
            picture = false
            marks = 0
        }
        for scalar in text.unicodeScalars {
            let properties = scalar.properties
            if lines, scalar == "\n" || scalar == "\t" {
                apart()
                out.append(scalar)
                gap = false
                continue
            }
            if properties.isDefaultIgnorableCodePoint {
                if scalar == "\u{FE0F}", emoji {
                    keep(scalar)
                    emoji = false
                } else if scalar == "\u{200D}", picture {
                    joining = true
                    picture = false
                }
                continue
            }
            switch properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .privateUse, .unassigned:
                // A control character that separated words still does.
                if properties.isWhitespace || scalar == "\n" || scalar == "\t" {
                    apart()
                    gap = true
                }
            case .spaceSeparator:
                apart()
                if lines { out.append(" ") } else { gap = true }
            case .nonspacingMark, .spacingMark, .enclosingMark:
                guard marks < marksPerLetter else { continue }
                keep(scalar)
                marks += 1
                emoji = false
                picture = false
            default:
                keep(scalar)
                marks = 0
                emoji = properties.isEmoji
                picture = isPicture(scalar)
            }
        }
        return String(out)
    }

    /// An emoji drawn as a picture. Unicode counts a digit, `#` and `*` as
    /// emoji too, for the keycaps they start; a joiner after one draws
    /// nothing.
    private static func isPicture(_ scalar: Unicode.Scalar) -> Bool {
        scalar.properties.isEmoji && !scalar.isASCII
    }

    /// A string a page gave, cut to `most` characters and cleaned. Cut by
    /// Unicode scalar, not by what is drawn as one character: a letter and
    /// 400,000 marks after it is one `Character`, and a cut by those kept
    /// all of it.
    static func fromPage(_ value: Any?, most: Int, lines: Bool = false) -> String? {
        guard let text = value as? String else { return nil }
        let cut = String(String.UnicodeScalarView(text.unicodeScalars.prefix(most)))
        let clean = clean(cut, lines: lines)
        return clean.isEmpty ? nil : clean
    }

    /// A selector a page gave, whole and as it was, or none. Cutting one or
    /// taking a character out of it makes it find something else, or
    /// nothing; a selector is only of use to an agent when it is the one
    /// that finds the element.
    static func selectorFromPage(_ value: Any?, most: Int = 600) -> String? {
        guard let text = value as? String, !text.isEmpty,
              text.unicodeScalars.count <= most, clean(text) == text else { return nil }
        return text
    }
}

/// What was marked up: the first lines of the details file, and the line
/// under the sentence in what is copied.
enum MarkupSubject: Equatable {
    case page(String)
    /// A file and the view of it: "Source", "Diff", "Rendered".
    case file(path: String, view: String?)
    /// A still of the screen, and the apps whose windows the marks are on.
    case screen(apps: [String])

    var line: String {
        switch self {
        // A file's name may hold a line break; the line it is named on may not.
        case .page(let address): return "Page: \(MarkText.clean(address))"
        case .file(let path, let view):
            let path = MarkText.clean(path)
            return view.map { "File: \(path) (\($0))" } ?? "File: \(path)"
        case .screen(let apps):
            return apps.isEmpty ? "Screen" : "Screen: \(apps.map { MarkText.clean($0) }.joined(separator: ", "))"
        }
    }
}

/// The details file.
struct MarkupDetailsFile: Codable, Equatable {
    var page: String?
    var file: String?
    var view: String?
    /// The apps on the screen that have marks.
    var screen: [String]?
    /// The picture of the whole, when there is one.
    var whole: String?
    var marks: [MarkDetails]

    init(subject: MarkupSubject, whole: String?, marks: [MarkDetails]) {
        switch subject {
        case .page(let address): page = address
        case .file(let path, let view):
            file = path
            self.view = view
        case .screen(let apps): screen = apps
        }
        self.whole = whole
        self.marks = marks
    }

    func encoded() -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return (try? encoder.encode(self)) ?? Data("{}".utf8)
    }
}
