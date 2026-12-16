#if DEBUG
import AppKit
import SwiftUI

/// Pictures of the Settings window, every section in light and dark, the
/// Voice page at its top and its foot, and a model's row in each of its
/// states, drawn offscreen and written as PNGs at 2x, for looking at a
/// change without driving the app or the screen (`macos/AGENTS.md`). Debug
/// builds only, and only in a copy with a bundle id of its own: the
/// pictures stage the voice call's choices in the app's defaults, which a
/// Debug build on a Mac that opted in shares with the installed app.
///
///     WORTEL_DATA_DIR=~/.wt/snap WORTEL_SETTINGS_SNAPSHOTS=/tmp/settings \
///         WortelSnap.app/Contents/MacOS/Wortel
///
/// Read in `main.swift` before the scrub; the app draws them and exits
/// before anything else starts. The window's glass can't be drawn
/// offscreen (it shows the desktop), so each picture is laid on the fixed
/// colour Settings' own picture uses for it (`SidebarRowsPicture.glass`).
@MainActor
enum SettingsSnapshots {
    static let variable = "WORTEL_SETTINGS_SNAPSHOTS"

    static func runIfAsked() {
        guard let folder = ProcessInfo.processInfo.environment[variable], !folder.isEmpty else { return }
        let id = Bundle.main.bundleIdentifier ?? ""
        guard id != "com.gielcobben.Wortel", id != "com.gielcobben.Wortel.dev" else {
            FileHandle.standardError.write(Data("Settings snapshots stage the app's defaults: run them in a copy with a bundle id of its own (the test-copy skill).\n".utf8))
            exit(1)
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let out = URL(fileURLWithPath: folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let defaults = UserDefaults.standard
        // A release on macOS 26 has the call; one on an older Mac doesn't.
        // A development build has no updater and reports nothing.
        let release = SettingsBuild(hasVoice: true, updates: true, usageData: true)
        let older = SettingsBuild(hasVoice: false, updates: true, usageData: true)
        let debug = SettingsBuild(hasVoice: true, updates: false, usageData: false)

        for cards in [true, false] {
            SettingsCards.shown = cards
            let mode = cards ? "card" : "plain"
            for dark in [false, true] {
                let look = dark ? "dark" : "light"
                for section in release.sections where section != .voice && section != .models {
                    defaults.set(section.rawValue, forKey: SettingsSection.storedKey)
                    window(build: release, dark: dark, name: "release-\(section.rawValue)-\(look)-\(mode)", out: out)
                    page(section, build: release, dark: dark, name: "page-\(section.rawValue)-\(look)-\(mode)", out: out)
                }
                defaults.set(SettingsSection.updates.rawValue, forKey: SettingsSection.storedKey)
                window(build: debug, dark: dark, name: "debug-updates-\(look)-\(mode)", out: out)
                if #available(macOS 26.0, *) {
                    for (name, stage) in voiceStages {
                        stage(defaults)
                        for section in [SettingsSection.voice, .models] {
                            defaults.set(section.rawValue, forKey: SettingsSection.storedKey)
                            window(build: release, dark: dark, name: "\(section.rawValue)-\(name)-\(look)-\(mode)", out: out)
                            page(section, build: release, dark: dark,
                                 name: "page-\(section.rawValue)-\(name)-\(look)-\(mode)", out: out)
                        }
                    }
                    if cards { rows(dark: dark, name: "model-rows-\(look)", out: out) }
                }
                // The sidebar alone in a short window, at its top and
                // scrolled to its foot.
                if cards {
                    for build in [release, older] {
                        let which = build.hasVoice ? "macos26" : "older"
                        sidebar(build: build, dark: dark, name: "sidebar-\(which)-short-\(look)", out: out)
                        sidebar(build: build, dark: dark, name: "sidebar-\(which)-short-scrolled-\(look)", out: out,
                                scrolled: true)
                    }
                }
            }
        }
        SettingsCards.shown = true
        exit(0)
    }

    /// The window with `build`'s sections, in front as stored, drawn.
    private static func window(build: SettingsBuild, dark: Bool, name: String, out: URL, scrolled: Bool = false) {
        let controller = SettingsWindowController(settings: .shared, updater: .shared, build: build)
        guard let window = controller.window else { return }
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        // As `show` leaves it: nothing focused.
        window.makeFirstResponder(nil)
        settle(0.8)
        if scrolled, let scroll = window.contentView.flatMap(firstScrollView) {
            let document = scroll.documentView?.bounds.height ?? 0
            let visible = scroll.contentView.bounds.height
            scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, document - visible)))
            scroll.reflectScrolledClipView(scroll.contentView)
            settle(0.3)
        }
        write(window.contentView!, dark: dark, to: out.appendingPathComponent("\(name).png"))
        window.orderOut(nil)
        controller.close()
    }

    /// A section's whole page at its own height, on the page's colour: what
    /// the window shows a part of at a time.
    private static func page(_ section: SettingsSection, build: SettingsBuild, dark: Bool, name: String, out: URL) {
        let state = SettingsState(settings: .shared, build: build)
        let view = SettingsRows(section: section, state: state, settings: .shared, updater: .shared)
            .background(Color(nsColor: Chrome.content))
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        settle(0.6)
        write(host, dark: dark, to: out.appendingPathComponent("\(name).png"))
        window.orderOut(nil)
    }

    /// The sidebar alone, 200pt wide and `height` tall, on the glass's
    /// colour: what it does when the window is shorter than its rows.
    private static func sidebar(build: SettingsBuild, dark: Bool, name: String, out: URL, height: CGFloat = 260,
                                scrolled: Bool = false) {
        let state = SettingsState(settings: .shared, build: build)
        let host = NSHostingView(rootView: SettingsSidebar(state: state)
            .frame(width: SettingsMetrics.sidebarWidth - 1, height: height))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame.size = NSSize(width: SettingsMetrics.sidebarWidth - 1, height: height)
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        settle(0.5)
        if scrolled, let scroll = firstScrollView(in: host) {
            let document = scroll.documentView?.bounds.height ?? 0
            let visible = scroll.contentView.bounds.height
            scroll.contentView.scroll(to: NSPoint(x: 0, y: max(0, document - visible)))
            scroll.reflectScrolledClipView(scroll.contentView)
            settle(0.3)
        }
        write(host, dark: dark, to: out.appendingPathComponent("\(name).png"))
        window.orderOut(nil)
    }

    private static func firstScrollView(in view: NSView) -> NSScrollView? {
        if let scroll = view as? NSScrollView { return scroll }
        for child in view.subviews { if let found = firstScrollView(in: child) { return found } }
        return nil
    }

    /// The Voice page in the states worth seeing: a download under way
    /// with two models here, and nothing downloaded at all.
    @available(macOS 26.0, *)
    private static var voiceStages: [(String, (UserDefaults) -> Void)] {
        let gb: Int64 = 1_000_000
        return [
            ("downloading", { defaults in
                defaults.set(VoiceRecogniserKind.parakeet.rawValue, forKey: VoiceSettings.Key.recogniser)
                defaults.set(VoiceSpeaking.supertonic, forKey: VoiceSpeaking.Key.engine)
                VoiceModelDownload.parakeet.stageForSnapshot(.downloading(0.34))
                VoiceModelDownload.nemotron.stageForSnapshot(.ready)
                VoiceModelDownload.supertonic.stageForSnapshot(.ready)
                VoiceModelStorage.shared.stageForSnapshot([.nemotron: 621 * gb, .parakeet: 164 * gb,
                                                          .supertonic: 219 * gb])
            }),
            ("nothing", { defaults in
                defaults.set(VoiceRecogniserKind.speech.rawValue, forKey: VoiceSettings.Key.recogniser)
                defaults.set(VoiceSpeaking.apple, forKey: VoiceSpeaking.Key.engine)
                VoiceModelDownload.parakeet.stageForSnapshot(.notDownloaded)
                VoiceModelDownload.nemotron.stageForSnapshot(.notDownloaded)
                VoiceModelDownload.supertonic.stageForSnapshot(.notDownloaded)
                VoiceModelStorage.shared.stageForSnapshot([:])
            }),
            ("chosen", { defaults in
                defaults.set(VoiceRecogniserKind.nemotron.rawValue, forKey: VoiceSettings.Key.recogniser)
                defaults.set(VoiceSpeaking.supertonic, forKey: VoiceSpeaking.Key.engine)
                VoiceModelDownload.parakeet.stageForSnapshot(.notDownloaded)
                VoiceModelDownload.nemotron.stageForSnapshot(.notDownloaded)
                VoiceModelDownload.supertonic.stageForSnapshot(.notDownloaded)
                VoiceModelStorage.shared.stageForSnapshot([:])
            }),
        ]
    }

    /// Every state of a model's row, as the table in
    /// `docs/architecture/settings.md` lists them, in boxes on the page.
    @available(macOS 26.0, *)
    private static func rows(dark: Bool, name: String, out: URL) {
        let link = VoiceModel.nemotron.licenceLink
        let bytes = VoiceModel.nemotron.downloadBytes
        func chosen(_ state: VoiceModelState) -> VoiceModelRowText? {
            VoiceModelText.chosenRow(.nemotron, state: state, downloadBytes: bytes, licenceLink: link)
        }
        func stored(_ state: VoiceModelState, chosen: Bool, size: Int64) -> VoiceModelRowText {
            VoiceModelText.listRow(.init(model: .nemotron, state: state, bytes: size, downloadBytes: bytes,
                                         isChosen: chosen), licenceLink: link)
        }
        let under: [VoiceModelRowText] = [
            chosen(.notDownloaded), chosen(.downloading(nil)), chosen(.downloading(0.34)), chosen(.preparing),
            chosen(.waiting(0.34)), chosen(.failed(.noSpace)), chosen(.failed(.filesGone)),
            chosen(.failed(.setUp)), chosen(.failed(.tooSlow)),
        ].compactMap { $0 }
        let onMac: [VoiceModelRowText] = [
            stored(.ready, chosen: true, size: 620_900_000), stored(.ready, chosen: false, size: 620_900_000),
            stored(.notDownloaded, chosen: false, size: 211_000_000),
            stored(.failed(.trashRefused), chosen: false, size: 620_900_000),
        ]
        let view = VStack(alignment: .leading, spacing: SettingsMetrics.boxGap) {
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(text: "Under its picker")
                SettingsBox {
                    ForEach(Array(under.enumerated()), id: \.offset) { index, text in
                        if index > 0 { Hairline() }
                        VoiceModelRow(model: .nemotron, text: text)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionTitle(text: "Speech Models")
                SettingsBox {
                    ForEach(Array(onMac.enumerated()), id: \.offset) { index, text in
                        if index > 0 { Hairline(leading: 30) }
                        VoiceModelRow(model: .nemotron, text: text, tile: true)
                    }
                }
            }
        }
        .padding(SettingsMetrics.inset)
        .frame(width: SettingsMetrics.width, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: Chrome.content))
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        host.frame.size = host.fittingSize
        let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
        window.orderFrontRegardless()
        settle(0.5)
        write(host, dark: dark, to: out.appendingPathComponent("\(name).png"))
        window.orderOut(nil)
    }

    private static func settle(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// At 2x, on the glass's fixed colour.
    private static func write(_ view: NSView, dark: Bool, to url: URL) {
        view.layoutSubtreeIfNeeded()
        let size = view.bounds.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2),
                                         pixelsHigh: Int(size.height * 2), bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        guard let drawn = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: drawn)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
        appearance.performAsCurrentDrawingAppearance {
            SidebarRowsPicture.glass.setFill()
            NSRect(origin: .zero, size: size).fill()
        }
        drawn.draw(in: NSRect(origin: .zero, size: size), from: .zero, operation: .sourceOver, fraction: 1,
                   respectFlipped: true, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
