#if DEBUG
import AppKit
import SwiftUI

/// Pictures of every page of the welcome, light and dark, drawn offscreen and
/// written as PNGs, for looking at a change without driving the app or the
/// screen (`macos/AGENTS.md`). Debug builds only:
///
///     WORTEL_DATA_DIR=~/.wt/snap WORTEL_WELCOME_SNAPSHOTS=/tmp/welcome \
///         Wortel.app/Contents/MacOS/Wortel
///
/// Read in `main.swift` before the scrub; the app draws them and exits
/// before anything else starts. An offscreen window draws as inactive, so
/// trust these for the pages, not for the titlebar.
@MainActor
enum WelcomeSnapshots {
    static let variable = "WORTEL_WELCOME_SNAPSHOTS"

    static func runIfAsked() {
        guard let folder = ProcessInfo.processInfo.environment[variable], !folder.isEmpty else { return }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let out = URL(fileURLWithPath: folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let home = NSHomeDirectory()
        let states: [(String, (WelcomeModel) -> Void)] = [
            ("1-welcome", { $0.stage(page: .welcome, agents: ["claude", "codex", "pi", "opencode"], command: "claude",
                                     notifications: .notAsked) }),
            ("1-welcome-typed", { $0.stage(page: .welcome, agents: ["claude", "codex"], command: "claude --model opus",
                                           notifications: .notAsked) }),
            ("1-welcome-custom", { $0.stage(page: .welcome, agents: ["claude", "codex"], command: "aider --yes",
                                            notifications: .notAsked) }),
            ("1-welcome-looking", { $0.stage(page: .welcome, agents: nil, notifications: .notAsked) }),
            ("1-welcome-no-agent", { $0.stage(page: .welcome, agents: [], command: "claude", notifications: .notAsked) }),
            ("1-welcome-problem", { $0.stage(page: .welcome, agents: ["claude", "codex"], command: "claude --model opus\tx",
                                             notifications: .notAsked) }),
            ("1-welcome-asked", { $0.stage(page: .welcome, agents: ["claude"], command: "claude", notifications: .granted) }),
            ("2-voice", { $0.stage(page: .voice, voice: .notDownloaded) }),
            ("2-voice-checking", { $0.stage(page: .voice, voice: .checkingSpace) }),
            ("2-voice-downloading", { $0.stage(page: .voice, voice: .downloading(progress(312, left: 130))) }),
            ("2-voice-starting", { $0.stage(page: .voice, voice: .downloading(progress(4, left: nil))) }),
            ("2-voice-setting-up", { $0.stage(page: .voice, voice: .downloading(progress(843, left: 10, settingUp: true))) }),
            ("2-voice-second", { $0.stage(page: .voice, voice: .downloading(progress(420, left: 50))) }),
            ("2-voice-paused", { $0.stage(page: .voice, voice: .paused(progress(512, left: nil))) }),
            ("2-voice-failed", { $0.stage(page: .voice, voice: .failed(.filesGone)) }),
            ("2-voice-ready", { $0.stage(page: .voice, voice: .ready) }),
            ("3-notifications", { $0.stage(page: .folder, command: "claude", notifications: .notAsked) }),
            ("1-welcome-folder", { $0.stage(page: .welcome, agents: ["claude", "codex"], command: "claude",
                                            startFolder: "\(home)/Developer") }),
            ("3-notifications-asked", { $0.stage(page: .folder, command: "claude", notifications: .granted) }),
        ]
        for (name, stage) in states {
            for dark in [false, true] {
                let model = WelcomeModel(mode: .firstRun, openedWithFolder: nil)
                stage(model)
                let controller = WelcomeWindowController(model: model)
                let window = controller.window
                window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                window.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
                window.orderFrontRegardless()
                settle(1.0)
                write(window.contentView!, to: out.appendingPathComponent("\(name)-\(dark ? "dark" : "light").png"))
                window.orderOut(nil)
            }
        }
        for dark in [false, true] {
            let card = WelcomeCard(agent: AgentInstall.offered[0]) {}
            card.panelForSnapshots.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            card.panelForSnapshots.setFrameOrigin(NSPoint(x: -10_000, y: -10_000))
            card.panelForSnapshots.orderFrontRegardless()
            settle(0.4)
            write(card.panelForSnapshots.contentView!, to: out.appendingPathComponent("card-\(dark ? "dark" : "light").png"))
            card.close()
        }
        exit(0)
    }

    /// The voice's download, `megabytes` of 843 down.
    private static func progress(_ megabytes: Int64, left: Double?, settingUp: Bool = false) -> VoiceSetupProgress {
        VoiceSetupProgress(model: megabytes < 222 ? .supertonic : .nemotron, settingUp: settingUp,
                           bytesDone: megabytes * 1_000_000, bytesTotal: 843_000_000, secondsLeft: left)
    }

    private static func settle(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    private static func write(_ view: NSView, to url: URL) {
        view.layoutSubtreeIfNeeded()
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
#endif
