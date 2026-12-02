import XCTest

/// OpenCode opens without its own tabs in Wortel unless the person set them.
/// The variable is merged over their `cli.json` and wins on the same key, so
/// every way they can have said something about tabs must keep it out.
final class OpenCodeTabsTests: XCTestCase {
    private func env(_ json: String?, inherited: [String: String] = [:]) -> [String: String] {
        OpenCodeTabs.environment(cliConfig: json.map { Data($0.utf8) }, inherited: inherited)
    }

    private let off = ["OPENCODE_CLI_CONFIG_CONTENT": #"{"tabs":{"mode":"off"}}"#]

    func testNoConfigTurnsTabsOff() {
        XCTAssertEqual(env(nil), off)
    }

    /// Their other settings stay theirs: OpenCode lays the variable over them.
    func testAConfigWithoutTabsTurnsTabsOff() {
        XCTAssertEqual(env(#"{"$schema": "https://opencode.ai/cli.json", "theme": {"name": "nord"}}"#), off)
        // OpenCode allows comments and trailing commas in it.
        XCTAssertEqual(env("{\n  // mine\n  \"theme\": {\"name\": \"nord\"},\n}"), off)
    }

    func testTabsTheyChoseAreLeftAlone() {
        XCTAssertEqual(env(#"{"tabs": {"mode": "global"}}"#), [:])
        XCTAssertEqual(env(#"{"tabs": {"scope": "cwd"}}"#), [:])
    }

    func testAnUnreadableConfigIsLeftAlone() {
        XCTAssertEqual(env("{ not json"), [:])
        XCTAssertEqual(env("[1]"), [:])
    }

    func testTheirOwnVariableIsLeftAlone() {
        XCTAssertEqual(env(nil, inherited: ["OPENCODE_CLI_CONFIG_CONTENT": #"{"tabs":{"mode":"global"}}"#]), [:])
    }

    /// What Wortel sets must be what OpenCode reads as tabs off.
    func testTheValueIsTheSettingOpenCodeReads() throws {
        let value = try XCTUnwrap(env(nil)["OPENCODE_CLI_CONFIG_CONTENT"])
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(value.utf8)) as? [String: [String: String]])
        XCTAssertEqual(object, ["tabs": ["mode": "off"]])
    }

    /// A `cli.json` that links into a dotfiles repository is watched where it
    /// lives: a `tabs` added there after a first shell is seen.
    func testALinkedConfigIsReadAtItsTarget() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenCodeTabsTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("opencode", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let target = root.appendingPathComponent("dotfiles.json")
        try Data("{}".utf8).write(to: target)
        try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("cli.json"),
                                                   withDestinationURL: target)
        let inherited = ["XDG_CONFIG_HOME": root.path]
        XCTAssertEqual(OpenCodeTabs.forNewShell(inherited: inherited), off)
        try Data(#"{"tabs": {"mode": "global"}}"#.utf8).write(to: target)
        XCTAssertEqual(OpenCodeTabs.forNewShell(inherited: inherited), [:])
    }

    func testTheFileFollowsXDG() {
        XCTAssertEqual(OpenCodeTabs.cliConfigURL(inherited: [:], home: "/Users/me").path,
                       "/Users/me/.config/opencode/cli.json")
        XCTAssertEqual(OpenCodeTabs.cliConfigURL(inherited: ["XDG_CONFIG_HOME": "/cfg"], home: "/Users/me").path,
                       "/cfg/opencode/cli.json")
    }
}
