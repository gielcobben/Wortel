#if DEBUG
import AppKit

/// Flip one running copy between light and dark without flipping the Mac.
///
/// A test of appearance handling needs the appearance to change, and changing
/// the system's changes it for every app on the machine, the person's real
/// Wortel and the agents in it included. This sets `NSApp.appearance` instead,
/// which AppKit propagates exactly as it does a system change: the app's
/// `effectiveAppearance` changes (KVO fires) and every view in a window is told.
///
/// Debug builds only, and addressed by pid, so a notification meant for a test
/// copy can never reach another Wortel:
///
///     osascript -l JavaScript -e 'ObjC.import("Foundation");
///       $.NSDistributedNotificationCenter.defaultCenter
///        .postNotificationNameObjectUserInfoDeliverImmediately(
///          "sh.wortel.test.appearance.<pid>", "dark", $(), true)'
///
/// The object is `dark`, `light`, or `system` to hand it back to the Mac (or
/// to the choice saved in Settings). `grow-environment` sets 40 new
/// variables in this process, as a system framework may at any time: enough
/// for libc to move its `environ` array and free the old one, which is what
/// left every terminal light until a relaunch (`docs/appearance.md`,
/// 2026-12-15).
/// `macos/scripts/try-appearance.sh` wraps it.
enum AppearanceTestHook {
    private static var observer: NSObjectProtocol?

    static func install() {
        let name = Notification.Name("sh.wortel.test.appearance.\(ProcessInfo.processInfo.processIdentifier)")
        observer = DistributedNotificationCenter.default().addObserver(
            forName: name, object: nil, queue: .main
        ) { note in
            switch note.object as? String {
            case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
            case "light": NSApp.appearance = NSAppearance(named: .aqua)
            case "grow-environment":
                for n in 0..<40 { setenv("WORTEL_TEST_GROWN_\(n)", "1", 1) }
            // "system" hands the copy back to where it started: the Mac's,
            // or what Settings ▸ Appearance says.
            default: AppSettings.shared.appearance.apply()
            }
        }
    }
}
#endif
