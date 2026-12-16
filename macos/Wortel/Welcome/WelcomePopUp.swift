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
struct WelcomeMenu {
    let name: String
    let value: String
    let items: [WelcomeMenuItem]
}

/// The choice a page asks for, in the words' column: what is chosen, large,
/// and the others in a menu under it. The owner asked for the agent's field
/// (then on page 2) to be "bigger and dropdown" (2026-12-04): nobody had seen that
/// the list on the photo could be clicked.
///
/// Only the box is drawn here. The click is an AppKit view the window
/// controller lays over it (`WelcomeMenuAreaView`), where this says it is
/// (`welcomeMenuPlace`), and the menu's lines are the model's (`menu`).
struct WelcomePopUp<Label: View>: View {
    static var height: CGFloat { 44 }
    static var radius: CGFloat { 10 }

    let model: WelcomeModel
    let page: Welcome.Page
    @ViewBuilder var label: Label

    var body: some View {
        HStack(spacing: 10) {
            label
                .frame(maxWidth: .infinity, alignment: .leading)
            WelcomePopUpChevrons()
        }
        .padding(.leading, 14)
        .padding(.trailing, 14)
        .frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
            .fill(model.menuHovered ? WelcomeStyle.line2 : WelcomeStyle.quiet))
        .animation(.easeOut(duration: 0.12), value: model.menuHovered)
        .welcomeMenuPlace(model, page: page)
        .accessibilityHidden(true)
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
    /// Says where the page's menu opens from: this view's frame, in the
    /// page's own coordinates (from its top-left corner).
    func welcomeMenuPlace(_ model: WelcomeModel, page: Welcome.Page) -> some View {
        background(GeometryReader { proxy in
            let frame = proxy.frame(in: .global)
            Color.clear
                .onAppear { model.menuPlaces[page] = frame }
                .onChange(of: frame) { _, new in model.menuPlaces[page] = new }
                // Only its own: the view that takes its place (the field
                // for the pop-up) may have appeared first.
                .onDisappear { if model.menuPlaces[page] == frame { model.menuPlaces[page] = nil } }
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
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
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
        // Under the box, its left edge on the box's.
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.height + 6), in: self)
        hover(false)
    }

    @objc private func chosen(_ sender: NSMenuItem) {
        guard opened.indices.contains(sender.tag) else { return }
        opened[sender.tag].action()
    }
}
