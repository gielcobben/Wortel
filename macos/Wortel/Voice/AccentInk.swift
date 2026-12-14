import AppKit

/// The words on the In use tag: white where white can be read on the accent
/// (3:1, as `MarkDrawing.leastContrast` asks of a solid chip), black where it
/// cannot. The Mac's blue, purple, pink and red keep white; a yellow, orange
/// or green accent gets black, which white on them would not be read on.
enum AccentInk {
    static func on(_ accent: CGColor) -> NSColor {
        MarkDrawing.contrast(CGColor(gray: 1, alpha: 1), accent) >= MarkDrawing.leastContrast
            ? .white : NSColor.black.withAlphaComponent(0.85)
    }

    /// The same, worked out for the appearance it is drawn in, as the accent
    /// is not one colour: it follows the Mac's setting, and the system's
    /// colours are lighter in the dark.
    static var onControlAccent: NSColor {
        NSColor(name: nil) { appearance in
            var accent = CGColor(gray: 0, alpha: 1)
            appearance.performAsCurrentDrawingAppearance {
                accent = NSColor.controlAccentColor.usingColorSpace(.sRGB)?.cgColor ?? accent
            }
            return on(accent)
        }
    }
}
