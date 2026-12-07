import AppKit
import SwiftUI

// Settings ▸ Appearance: a picture of the top of a Wortel window on the lake.
// It is the preview of light or dark (it follows the app, as everything
// does), and each of the rows over the session list has a switch on it that
// shows or hides the row. A hidden row is faint. A row is dragged up or
// down to move it, as in the sidebar itself, hidden ones too: they keep
// their place for when they are shown again (`AppSettings.sidebarRowOrder`).
//
// Drawn from the sidebar's own numbers (`SidebarPillRowView`,
// `SidebarActionRowView`) and at its size, never scaled: it is the sidebar,
// not a drawing of one. 85% was tried first and read as zoomed out. The
// sidebar runs off the right and fades into the box there, so the switches
// stand on the faded end with their right edge on the column's, in line with
// every other switch on the page. It runs off the bottom under the last row.
//
// Eyes on the rows came first (2026-12-04) and were less plainly a setting
// than a switch. The picture running on to the box's edge, and the switches
// beside a narrower picture, were sketched against the fade and turned down.

struct SidebarRowsPicture: View {
    @Bindable var settings: AppSettings

    /// The lake left of the window and above it.
    private static let lake: CGFloat = 20
    /// The titlebar row over the sidebar, and the air under it before the
    /// first row (`SidebarActions`).
    private static let titlebar: CGFloat = 40
    private static let firstRowTop: CGFloat = titlebar + 8
    /// Where the fade into the box begins and where nothing is left, as
    /// parts of the picture's width: the last of it is clear, so a switch
    /// stands on the box.
    private static let fade: (from: CGFloat, to: CGFloat) = (0.58, 0.82)

    @Environment(\.colorScheme) private var scheme

    /// A row being dragged, and how far.
    @State private var drag: (row: SidebarTopRow, from: Int, by: CGFloat)?
    /// Where the rows are going while one is dragged: the stored order once
    /// it is let go.
    @State private var dragOrder: [SidebarTopRow]?

    private var order: [SidebarTopRow] { dragOrder ?? settings.sidebarRowOrder }
    /// Where a drag is measured: the rows' own place, which doesn't move.
    fileprivate static let space = "sidebarRowsPicture"
    /// The tabs' time and curve (`Motion`), as the sidebar's rows slide.
    private static let slide = Animation.timingCurve(0.23, 1, 0.32, 1, duration: Motion.tabs)

    var body: some View {
        let width = SettingsMetrics.controlWidth
        let height = Self.lake + Self.firstRowTop
            + CGFloat(SidebarTopRow.allCases.count) * SidebarActionRowView.height + 8
        scene(width: width, height: height)
            .frame(width: width, height: height, alignment: .topLeading)
            .clipShape(RoundedRectangle(cornerRadius: Chrome.controlRadius, style: .continuous))
            .mask(LinearGradient(stops: [.init(color: .black, location: 0),
                                         .init(color: .black, location: Self.fade.from),
                                         .init(color: .clear, location: Self.fade.to)],
                                 startPoint: .leading, endPoint: .trailing))
            // Over the fade, not under it: the switches and what is clicked.
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    ForEach(order, id: \.self) { row in
                        PictureRowSwitch(row: row, isShown: binding(for: row),
                                         place: order.firstIndex(of: row) ?? 0, count: order.count,
                                         move: { move(row, by: $0) },
                                         onDrag: { dragged(row, by: $0) }, onDrop: dropped)
                            .frame(height: SidebarActionRowView.height)
                            .offset(y: top(of: row))
                            .zIndex(drag?.row == row ? 1 : 0)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: CGFloat(order.count) * SidebarActionRowView.height,
                       alignment: .topLeading)
                .coordinateSpace(name: Self.space)
                .padding(.leading, Self.lake)
                .padding(.top, Self.lake + Self.firstRowTop)
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Sidebar rows")
            // A drag the system cut short never ends: nothing is left held
            // when the window opens again.
            .onDisappear {
                drag = nil
                dragOrder = nil
            }
    }

    /// Where a row is drawn, from the first row's top: its place in the
    /// order, or under the pointer while it is dragged, kept within the rows.
    private func top(of row: SidebarTopRow) -> CGFloat {
        let height = SidebarActionRowView.height
        if let drag, drag.row == row {
            return min(max(0, CGFloat(drag.from) * height + drag.by), CGFloat(order.count - 1) * height)
        }
        return CGFloat(order.firstIndex(of: row) ?? 0) * height
    }

    /// A press on the row's empty part that has travelled: the row follows
    /// it and the others make room.
    private func dragged(_ row: SidebarTopRow, by distance: CGFloat) {
        // Where it was picked up, the first time it moves.
        let from = drag.flatMap { $0.row == row ? $0.from : nil }
            ?? settings.sidebarRowOrder.firstIndex(of: row) ?? 0
        drag = (row, from, distance)
        let height = SidebarActionRowView.height
        let target = min(order.count - 1, max(0, Int((top(of: row) + height / 2) / height)))
        var next = order
        guard let at = next.firstIndex(of: row), at != target else { return }
        next.remove(at: at)
        next.insert(row, at: target)
        withAnimation(Self.slide) { dragOrder = next }
    }

    /// Let go: it settles into its place, which is stored.
    private func dropped() {
        withAnimation(Self.slide) {
            if let dragOrder { settings.sidebarRowOrder = dragOrder }
            dragOrder = nil
            drag = nil
        }
    }

    /// VoiceOver's Move Up and Move Down.
    private func move(_ row: SidebarTopRow, by step: Int) {
        var next = settings.sidebarRowOrder
        guard let from = next.firstIndex(of: row), next.indices.contains(from + step) else { return }
        next.swapAt(from, from + step)
        withAnimation(Self.slide) { settings.sidebarRowOrder = next }
    }

    private func binding(for row: SidebarTopRow) -> Binding<Bool> {
        Binding(get: { !settings.hiddenSidebarRows.contains(row) },
                set: { shown in
                    if shown {
                        settings.hiddenSidebarRows.remove(row)
                    } else {
                        settings.hiddenSidebarRows.insert(row)
                    }
                })
    }

    private func scene(width: CGFloat, height: CGFloat) -> some View {
        let lake = scheme == .dark ? Lake.dark : Lake.light
        return ZStack(alignment: .topLeading) {
            LinearGradient(colors: [lake.top, lake.bottom], startPoint: .top, endPoint: .bottom)
            window
                // As wide and as tall as the picture from where it starts,
                // so its right and bottom edges are never seen.
                .frame(width: width, height: height)
                .offset(x: Self.lake, y: Self.lake)
        }
    }

    private var window: some View {
        let corner = UnevenRoundedRectangle(topLeadingRadius: 13, style: .continuous)
        return ZStack(alignment: .topLeading) {
            Color(nsColor: Self.glass)
            titlebarRow
            ZStack(alignment: .topLeading) {
                ForEach(order, id: \.self) { row in
                    PictureRowName(row: row, isShown: !settings.hiddenSidebarRows.contains(row),
                                   isHeld: drag?.row == row)
                        .offset(y: top(of: row))
                        .zIndex(drag?.row == row ? 1 : 0)
                }
            }
            .padding(.top, Self.firstRowTop)
        }
        .clipShape(corner)
        .overlay(corner.strokeBorder(Color(nsColor: Chrome.hairlineStrong), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.16), radius: 6, y: 2)
    }

    /// The traffic lights and the sidebar's button, where the window has
    /// them. Back and forward are off the picture, at the sidebar's far end.
    private var titlebarRow: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(Self.lights.enumerated()), id: \.offset) { index, colour in
                Circle()
                    .fill(colour)
                    .overlay(Circle().strokeBorder(.black.opacity(0.12), lineWidth: 0.5))
                    .frame(width: 13, height: 13)
                    .position(x: 18.75 + 23 * CGFloat(index), y: 19.75)
            }
            Image(systemName: "sidebar.left")
                .font(.system(size: 15, weight: .regular))
                .foregroundStyle(Color(nsColor: .secondaryLabelColor))
                .position(x: 91.5, y: 19.75)
        }
        .frame(width: 120, height: Self.titlebar, alignment: .topLeading)
    }

    private static let lights = [
        Color(red: 1.0, green: 0.37, blue: 0.34),
        Color(red: 1.0, green: 0.74, blue: 0.18),
        Color(red: 0.16, green: 0.78, blue: 0.25),
    ]

    /// The sidebar's glass as it looks over the lake, fixed per appearance:
    /// the material itself shows the desktop, which this picture can't.
    /// Light measured off the owner's sidebar at 2x (2026-12-04).
    private static let glass = NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.16, green: 0.16, blue: 0.17, alpha: 1)
            : NSColor(srgbRed: 239 / 255, green: 238 / 255, blue: 236 / 255, alpha: 1)
    }
}

/// The foggy lake the window stands on, light and dark: the sky of the
/// site's and the app icon's lake, as a top and a bottom colour.
private struct Lake {
    let top: Color
    let bottom: Color

    static let light = Lake(top: Color(red: 0.86, green: 0.90, blue: 0.93),
                            bottom: Color(red: 0.70, green: 0.77, blue: 0.83))
    static let dark = Lake(top: Color(red: 0.24, green: 0.29, blue: 0.35),
                           bottom: Color(red: 0.10, green: 0.13, blue: 0.17))
}

/// A row's glyph and name, where the sidebar draws them: the glyph centred
/// on the rows' one axis, the name at 44 (`SidebarActionRowView.layout`).
private struct PictureRowName: View {
    let row: SidebarTopRow
    let isShown: Bool
    /// Being dragged: the sidebar's pressed grey under it, as a dragged row
    /// there has.
    let isHeld: Bool

    var body: some View {
        ZStack(alignment: .topLeading) {
            if isHeld {
                RoundedRectangle(cornerRadius: SidebarPillRowView.pillRadius, style: .continuous)
                    .fill(Color(nsColor: .labelColor).opacity(SidebarPillRowView.pillAlpha))
                    // On past where the picture has faded, as the sidebar's
                    // pill runs on to its far edge.
                    .frame(width: 240,
                           height: SidebarActionRowView.height - 2 * SidebarPillRowView.pillInset.height)
                    .offset(x: SidebarPillRowView.pillInset.width, y: SidebarPillRowView.pillInset.height)
            }
            Image(systemName: row.symbol)
                .font(.system(size: 14, weight: .regular))
                .position(x: SidebarPillRowView.textLeading + 9, y: SidebarActionRowView.height / 2)
            Text(row.title)
                .font(.system(size: SidebarPillRowView.nameFont))
                .fixedSize()
                .frame(width: 120, alignment: .leading)
                .position(x: 44 + 60, y: SidebarActionRowView.height / 2)
        }
        // The sidebar's text on its glass measures 70% black, where the
        // label colour on an opaque page is 85%.
        .foregroundStyle(Color(nsColor: .labelColor).opacity(0.82))
        .opacity(isShown ? 1 : 0.32)
        .frame(width: 260, height: SidebarActionRowView.height, alignment: .topLeading)
    }
}

/// A row's switch, at the picture's trailing edge, and the row itself as
/// something to click: as on every row of the page, a click on the name
/// flips the switch, and a press that travels drags the row. One gesture
/// tells the two apart, so they never compete for a press. It is on the
/// row's empty part alone, since the switch takes its own clicks.
private struct PictureRowSwitch: View {
    let row: SidebarTopRow
    @Binding var isShown: Bool
    /// Where it is among `count` rows, for which moves VoiceOver offers.
    let place: Int
    let count: Int
    let move: (Int) -> Void
    /// How far down (or up, below zero) it has been dragged.
    let onDrag: (CGFloat) -> Void
    let onDrop: () -> Void

    /// The press has gone far enough to be a drag; from then on, letting go
    /// never flips the switch.
    @State private var travelled = false
    /// The sidebar's distance (`SidebarActionRowView`).
    private static let dragDistance: CGFloat = 4

    var body: some View {
        HStack(spacing: 0) {
            Color.clear
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .named(SidebarRowsPicture.space))
                    .onChanged { value in
                        let moved = value.translation
                        if !travelled, hypot(moved.width, moved.height) > Self.dragDistance { travelled = true }
                        if travelled { onDrag(moved.height) }
                    }
                    .onEnded { _ in
                        if travelled { onDrop() } else { isShown.toggle() }
                        travelled = false
                    })
                .onDisappear { travelled = false }
            Toggle(row.title, isOn: $isShown)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .accessibilityLabel("Show \(row.title)")
                // Only the moves there are: none up from the top.
                .accessibilityActions {
                    if place > 0 { Button("Move Up") { move(-1) } }
                    if place < count - 1 { Button("Move Down") { move(1) } }
                }
        }
    }
}
