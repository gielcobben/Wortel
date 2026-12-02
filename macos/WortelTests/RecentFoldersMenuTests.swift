import XCTest

/// Session ▸ Open Recent names a folder as Finder does, and tells two
/// folders of the same name apart by where they are.
@MainActor
final class RecentFoldersMenuTests: XCTestCase {
    func testAFolderIsNamedByItsPathOnlyWhereTwoShareAName() {
        let home = NSHomeDirectory()
        let titled = RecentFoldersMenu.titled(["\(home)/a/web", "/srv/site", "\(home)/b/web"])
        XCTAssertEqual(titled.map(\.title), ["~/a/web", "site", "~/b/web"])
        XCTAssertEqual(titled.map(\.path), ["\(home)/a/web", "/srv/site", "\(home)/b/web"])
    }

    func testTheMenuEndsInClearMenu() {
        let menu = NSMenu()
        RecentFoldersMenu.shared.menuNeedsUpdate(menu)
        XCTAssertEqual(menu.items.last?.title, "Clear Menu")
    }
}
