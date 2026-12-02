import AppKit

/// Session ▸ Open Recent: the folders opened lately, so one whose last
/// session was closed is a click away again rather than a trip through ⌘O's
/// panel (asked for by a tester, 2026-12-02: closing the sessions took the
/// folder off the sidebar, and nothing brought it back).
///
/// The list is macOS's own recent documents, kept by `NSDocumentController`
/// for any app that declares a document type (Wortel's is `public.folder`).
/// So it is the length set in System Settings, it is in the Dock icon's menu
/// too, and Wortel stores nothing of its own for it. The menu is built here
/// rather than by AppKit: AppKit's opens a recent item as a document, and a
/// folder is opened the way ⌘O opens it, filed in the sidebar's folder for it.
///
/// Recorded where a person opens a folder: ⌘O, Finder or the Dock, a folder
/// dropped on the sidebar. Not a worktree opened from ⌘P, and not a
/// session's own `cd`.
@MainActor
final class RecentFoldersMenu: NSObject, NSMenuDelegate {
    static let shared = RecentFoldersMenu()

    /// Opens a folder as ⌘O does. Set by `AppDelegate`.
    var open: ((String) -> Void)?

    static func note(_ path: String) {
        NSDocumentController.shared.noteNewRecentDocumentURL(URL(fileURLWithPath: path, isDirectory: true))
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        // Nothing on disk is touched while the menu opens: a folder on a
        // share that has gone away would hang the app on a `stat`. Each
        // gets the plain folder icon, and one that has gone is found out
        // when it is picked (`AppDelegate.openRecentFolder`).
        let folders = Self.titled(NSDocumentController.shared.recentDocumentURLs.map(\.path))
        let icon = NSImage(named: NSImage.folderName)?.copy() as? NSImage
        icon?.size = NSSize(width: 16, height: 16)
        for (path, title) in folders {
            let item = ClosureMenuItem(title: title) { [weak self] in self?.open?(path) }
            item.toolTip = (path as NSString).abbreviatingWithTildeInPath
            item.image = icon
            menu.addItem(item)
        }
        if !folders.isEmpty { menu.addItem(.separator()) }
        let clear = ClosureMenuItem(title: "Clear Menu") {
            NSDocumentController.shared.clearRecentDocuments(nil)
        }
        clear.isEnabled = !folders.isEmpty
        menu.addItem(clear)
    }

    /// Each folder by its name, and by its path from home where two share a
    /// name (two checkouts called `web`).
    static func titled(_ paths: [String]) -> [(path: String, title: String)] {
        let names = paths.map { ($0 as NSString).lastPathComponent }
        return zip(paths, names).map { path, name in
            names.filter { $0 == name }.count > 1
                ? (path, (path as NSString).abbreviatingWithTildeInPath)
                : (path, name)
        }
    }
}
