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
        let folders = ["\(home)/Developer/wortel", "\(home)/Developer/opmaak", "\(home)/Developer/site",
                       "\(home)/Documents/thesis"]
        let states: [(String, (WelcomeModel) -> Void)] = [
            ("1-welcome", { $0.stage(page: .welcome) }),
            ("2-agent", { $0.stage(page: .agent, agents: ["claude", "codex", "pi", "opencode"], command: "claude") }),
            ("2-agent-typed", { $0.stage(page: .agent, agents: ["claude", "codex"], command: "claude --model opus") }),
            ("2-agent-looking", { $0.stage(page: .agent, agents: nil) }),
            ("2-no-agent", { $0.stage(page: .agent, agents: [], command: "claude") }),
            ("3-notifications", { $0.stage(page: .notifications, notifications: .notAsked) }),
            ("3-notifications-sent", { $0.stage(page: .notifications, notifications: .granted, testSent: true) }),
            ("3-notifications-off", { $0.stage(page: .notifications, notifications: .denied) }),
            ("4-skill", { $0.stage(page: .skill, skill: .offered) }),
            ("4-skill-claude", { $0.stage(page: .skill, skill: .claudeHasIt) }),
            ("4-skill-installed", { $0.stage(page: .skill, skill: .installed) }),
            ("5-folder", { $0.stage(page: .folder, command: "claude", folders: folders) }),
            ("5-folder-none", { $0.stage(page: .folder, folders: []) }),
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
