import AppKit
import SwiftUI

/// One line of a `WelcomePopUp`'s menu.
struct WelcomeMenuItem {
    var title = ""
    /// Grey, under the title: a folder's place.
    var note: String?
    var symbol: String?
    var selected = false
    var separator = false
    var action: () -> Void = {}

    static let divider = WelcomeMenuItem(separator: true)
}

/// A page's pop-up menu: what VoiceOver calls it, what it holds, its lines.
/// Which of the welcome's pop-ups: page 1 has both, the folder first.
enum WelcomeMenuID: CaseIterable {
    case folder
    case agent
}

struct WelcomeMenu {
    let name: String
    let value: String
    let items: [WelcomeMenuItem]
    /// Only this much of the box's end takes the click, for a field with
    /// the menu's chevrons at its end: the rest is the field's. The menu
    /// still opens under the whole box, as wide as it. nil: all of it.
    var clickWidth: CGFloat?
}

/// The welcome's one kind of card, in the manner of System Settings: the
/// page's controls as rows of one rounded group, a hairline between rows,
/// what a row is at its left and its value or switch at its right. Every
/// page ends in one, at the same place over the buttons (sketch C).
struct WelcomeGroup<Content: View>: View {
    static var radius: CGFloat { 12 }
    @ViewBuilder var content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        VStack(spacing: 0) { content }
            .background(shape.fill(WelcomeStyle.quiet))
            // A hovered row's fill keeps to the card's corners.
            .clipShape(shape)
    }
}

/// The hairline between two rows of a `WelcomeGroup`, from the rows' text
/// to the card's far edge, as System Settings draws it.
struct WelcomeRowDivider: View {
    var body: some View {
        Rectangle()
            .fill(WelcomeStyle.line2)
            .frame(height: 0.5)
            .padding(.leading, WelcomeRow<EmptyView>.inset)
    }
}

/// One row of a `WelcomeGroup`: its name in ink, under it one line in grey
/// (what it does, or where), and at its end its value, button or switch.
/// Every row is the same height, on every page.
struct WelcomeRow<Trailing: View>: View {
    static var height: CGFloat { 48 }
    static var inset: CGFloat { 14 }

    let title: String
    var detail: Text?
    /// A small grey mark after the name ("Recommended").
    var tag: String?
    /// The name's side keeps its words whole and the value gives way (a
    /// long command); otherwise the value stays whole (a long path).
    var titleFirst = false
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(title)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(WelcomeStyle.ink)
                        .lineLimit(1)
                    if let tag {
                        Text(tag)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(WelcomeStyle.ink2)
                            .padding(.horizontal, 6)
                            .frame(height: 16)
                            .background(Capsule().fill(WelcomeStyle.line2.opacity(0.6)))
                            .fixedSize()
                    }
                }
                if let detail {
                    detail
                        .font(.system(size: 12))
                        .foregroundStyle(WelcomeStyle.tone)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }
            .layoutPriority(titleFirst ? 2 : 0)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, Self.inset)
        .frame(height: Self.height)
        .contentShape(Rectangle())
    }
}

/// A row that is a pop-up: its value at its end, then the chevrons, and
/// the whole row opening the menu, over the card (it sits at the page's
/// foot). Page 1's start folder and its first command are each one.
///
/// Only the row is drawn here. The click is an AppKit view the window
/// controller lays over it (`WelcomeMenuAreaView`), where this says it is
/// (`welcomeMenuPlace`), and the menu's lines are the model's (`menu`).
struct WelcomePopUp<Label: View>: View {
    static var radius: CGFloat { WelcomeGroup<EmptyView>.radius }

    let model: WelcomeModel
    let menu: WelcomeMenuID
    let title: String
    var detail: Text?
    var titleFirst = false
    @ViewBuilder var label: Label

    var body: some View {
        WelcomeRow(title: title, detail: detail, titleFirst: titleFirst) {
            HStack(spacing: 8) {
                label
                WelcomePopUpChevrons()
            }
            .layoutPriority(1)
        }
        .background(model.menuHovered == menu ? WelcomeStyle.quiet : .clear)
        .animation(.easeOut(duration: 0.12), value: model.menuHovered)
        .welcomeMenuPlace(model, menu: menu)
        .accessibilityHidden(true)
    }
}

/// A row that is a switch: the whole row flips it, as a pop-up row opens
/// its menu, the switch included, so a click on it flips it once. Not a
/// row with a link in it (`rowFlips` false): a click on the link would
/// flip the switch too (review of d7597571), so there only the switch does.
struct WelcomeSwitchRow: View {
    let title: String
    var detail: Text?
    var rowFlips = true
    @Binding var isOn: Bool

    var body: some View {
        let row = WelcomeRow(title: title, detail: detail) {
            Toggle(title, isOn: $isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                .allowsHitTesting(!rowFlips)
        }
        if rowFlips {
            row.onTapGesture { isOn.toggle() }
        } else {
            row
        }
    }
}

/// The two chevrons a pop-up button ends in.
struct WelcomePopUpChevrons: View {
    var body: some View {
        Image(systemName: "chevron.up.chevron.down")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(WelcomeStyle.ink2)
    }
}

extension View {
    /// Says where a pop-up's menu opens from: this view's frame, in the
    /// page's own coordinates (from its top-left corner).
    func welcomeMenuPlace(_ model: WelcomeModel, menu: WelcomeMenuID) -> some View {
        background(GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            Color.clear
                .onAppear { model.menuPlaces[menu] = frame }
                .onChange(of: frame) { _, new in model.menuPlaces[menu] = new }
                // Only its own: the view that takes its place (the field
                // for the pop-up) may have appeared first.
                .onDisappear { if model.menuPlaces[menu] == frame { model.menuPlaces[menu] = nil } }
        })
    }
}

/// Where a click opens the page's menu: the whole box, edge to edge. An
/// AppKit view the window controller lays over the box, above everything
/// SwiftUI draws, as the dots' is (`WelcomeDotsClickView`). Inside the
/// SwiftUI page only part of the box took the click (2026-12-05), as the
/// dots took none. It never moves the window and answers the first click.
final class WelcomeMenuAreaView: NSView {
    var provide: () -> WelcomeMenu? = { nil }
    var hover: (Bool) -> Void = { _ in }
    private var opened: [WelcomeMenuItem] = []
    private var tracking: NSTrackingArea?

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // Reached with Tab only where the Mac is set to tab through every
    // control, as its own pop-up buttons are.
    override var acceptsFirstResponder: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var canBecomeKeyView: Bool { NSApp.isFullKeyboardAccessEnabled }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() {
        let radius = WelcomePopUp<EmptyView>.radius
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }

    override func mouseDown(with event: NSEvent) { open() }

    /// Clicks outside the part that opens the menu go through, to the
    /// field under it.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let width = provide()?.clickWidth else { return super.hitTest(point) }
        let local = convert(point, from: superview)
        return local.x >= bounds.width - width ? super.hitTest(point) : nil
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 49, 125, 126: open()   // Space, Down, Up
        default: super.keyDown(with: event)
        }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .popUpButton }
    override func accessibilityLabel() -> String? { provide()?.name }
    override func accessibilityValue() -> Any? { provide()?.value }
    override func accessibilityPerformPress() -> Bool {
        open()
        return true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        var rect = bounds
        if let width = provide()?.clickWidth {
            rect = NSRect(x: bounds.maxX - width, y: bounds.minY, width: width, height: bounds.height)
        }
        let area = NSTrackingArea(rect: rect, options: [.mouseEnteredAndExited, .activeInKeyWindow],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }

    private func open() {
        guard let items = provide()?.items, !items.isEmpty else { return }
        opened = items
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.minimumWidth = bounds.width
        for (index, item) in items.enumerated() {
            if item.separator {
                menu.addItem(.separator())
                continue
            }
            let entry = NSMenuItem(title: item.title, action: #selector(chosen(_:)), keyEquivalent: "")
            entry.target = self
            entry.tag = index
            entry.state = item.selected ? .on : .off
            if let symbol = item.symbol {
                entry.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            }
            if let note = item.note, #available(macOS 14.4, *) { entry.subtitle = note }
            menu.addItem(entry)
        }
        // Over the box, which sits at the foot of the page, its left edge
        // on the box's: the point is the menu's top-left corner.
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -(menu.size.height + 6)), in: self)
        hover(false)
    }

    @objc private func chosen(_ sender: NSMenuItem) {
        guard opened.indices.contains(sender.tag) else { return }
        opened[sender.tag].action()
    }
}
