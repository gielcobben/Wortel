import AppKit

/// The Mac's own overview of Wortel's windows (App Exposé), shown when the
/// Dock icon is clicked while Wortel is already in front with two or more
/// windows open (`AppDelegate.applicationShouldHandleReopen`), so the small
/// window behind the big one is one click away.
///
/// There is no public API for App Exposé. Two ways in, tried in order:
/// - `CoreDockSendNotification("com.apple.expose.front.awake")`, the Dock's
///   private call for "the front app's windows". Instant, no permission.
/// - The Mission Control app's own binary with argument `2`, which does the
///   same from outside. A process launch, so a beat slower.
@MainActor
enum DockOverview {
    private typealias SendNotification = @convention(c) (CFString, Int32) -> Void

    private static let send: SendNotification? = {
        guard let handle = dlopen(
            "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY),
            let symbol = dlsym(handle, "CoreDockSendNotification") else { return nil }
        return unsafeBitCast(symbol, to: SendNotification.self)
    }()

    /// Shows the front app's windows. Wortel must be the front app by then.
    static func show() {
        if let send {
            send("com.apple.expose.front.awake" as CFString, 0)
            return
        }
        let missionControl = URL(fileURLWithPath:
            "/System/Applications/Mission Control.app/Contents/MacOS/Mission Control")
        let process = Process()
        process.executableURL = missionControl
        process.arguments = ["2"]
        try? process.run()
    }
}
