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
        let release = SettingsBuild(hasVoice: false, updates: true, usageData: true)
        let debug = SettingsBuild(hasVoice: true, updates: false, usageData: false)

        for dark in [false, true] {
            let look = dark ? "dark" : "light"
            for section in release.sections {
                defaults.set(section.rawValue, forKey: SettingsSection.storedKey)
                window(build: release, dark: dark, name: "release-\(section.rawValue)-\(look)", out: out)
            }
            defaults.set(SettingsSection.general.rawValue, forKey: SettingsSection.storedKey)
            window(build: debug, dark: dark, name: "debug-general-\(look)", out: out)
            defaults.set(SettingsSection.updates.rawValue, forKey: SettingsSection.storedKey)
            window(build: debug, dark: dark, name: "debug-updates-\(look)", out: out)
            #if DEBUG
            if #available(macOS 26.0, *) {
                defaults.set(SettingsSection.voice.rawValue, forKey: SettingsSection.storedKey)
                for (name, stage) in voiceStages {
                    stage(defaults)
                    window(build: debug, dark: dark, name: "voice-\(name)-\(look)-top", out: out)
                    window(build: debug, dark: dark, name: "voice-\(name)-\(look)-foot", out: out, scrolled: true)
                }
                rows(dark: dark, name: "model-rows-\(look)", out: out)
            }
            #endif
        }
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
                VoiceSpeaking.shared.stageForSnapshot(.ready)
                VoiceModelStorage.shared.stageForSnapshot([.nemotron: 621 * gb, .parakeet: 164 * gb,
                                                          .supertonic: 219 * gb])
            }),
            ("nothing", { defaults in
                defaults.set(VoiceRecogniserKind.speech.rawValue, forKey: VoiceSettings.Key.recogniser)
                defaults.set(VoiceSpeaking.apple, forKey: VoiceSpeaking.Key.engine)
                VoiceModelDownload.parakeet.stageForSnapshot(.notDownloaded)
                VoiceModelDownload.nemotron.stageForSnapshot(.notDownloaded)
                VoiceSpeaking.shared.stageForSnapshot(.notDownloaded)
                VoiceModelStorage.shared.stageForSnapshot([:])
            }),
            ("chosen", { defaults in
                defaults.set(VoiceRecogniserKind.nemotron.rawValue, forKey: VoiceSettings.Key.recogniser)
                defaults.set(VoiceSpeaking.supertonic, forKey: VoiceSpeaking.Key.engine)
                VoiceModelDownload.parakeet.stageForSnapshot(.notDownloaded)
                VoiceModelDownload.nemotron.stageForSnapshot(.notDownloaded)
                VoiceSpeaking.shared.stageForSnapshot(.notDownloaded)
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
            VoiceModelText.storedRow(.init(model: .nemotron, state: state, bytes: size, isChosen: chosen),
                                     licenceLink: link)
        }
        let under: [VoiceModelRowText] = [
            chosen(.notDownloaded), chosen(.downloading(nil)), chosen(.downloading(0.34)), chosen(.preparing),
            chosen(.failed(VoiceModels.connectionMessage)), chosen(.failed(VoiceModels.setUpMessage)),
            chosen(.failed(VoiceModels.slowMessage)),
        ].compactMap { $0 }
        let onMac: [VoiceModelRowText] = [
            stored(.ready, chosen: true, size: 620_900_000), stored(.ready, chosen: false, size: 620_900_000),
            stored(.notDownloaded, chosen: false, size: 211_000_000),
            stored(.failed(VoiceModels.trashMessage), chosen: false, size: 620_900_000),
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
                SectionTitle(text: "On this Mac")
                SettingsBox {
                    ForEach(Array(onMac.enumerated()), id: \.offset) { index, text in
                        if index > 0 { Hairline() }
                        VoiceModelRow(model: .nemotron, text: text)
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
