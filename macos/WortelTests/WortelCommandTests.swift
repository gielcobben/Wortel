import XCTest

/// Argument parsing for the `wortel` CLI.
///
/// This is where a command-line tool rots, and every failure here is quiet: a
/// relative path resolved against the app's directory instead of the caller's
/// opens the wrong file, a typo'd flag that's ignored starts a session somewhere
/// you didn't ask for, and a command that acts on "the current session" without
/// knowing which one acts on the wrong one.
final class WortelCommandTests: XCTestCase {
    private let session = "6C6F1B1E-0000-4000-8000-000000000001"
    private var environment: [String: String] {
        [WortelCommandParser.sessionVariable: session]
    }

    private func parse(
        _ arguments: [String], cwd: String? = "/Users/x/project"
    ) throws -> WortelCommand {
        try WortelCommandParser.parse(arguments, environment: environment, currentDirectory: cwd)
    }

    // MARK: - open

    /// A CLI is nearly always handed a relative path, and the app is nowhere
    /// near the caller's directory.
    func testOpenResolvesRelativePaths() throws {
        XCTAssertEqual(try parse(["open", "src/main.swift"]),
                       .open(path: "/Users/x/project/src/main.swift"))
        XCTAssertEqual(try parse(["open", "./a.txt"]), .open(path: "/Users/x/project/a.txt"))
        XCTAssertEqual(try parse(["open", "../sibling/a.txt"]),
                       .open(path: "/Users/x/sibling/a.txt"))
    }

    func testOpenKeepsAbsolutePathsAndExpandsTilde() throws {
        XCTAssertEqual(try parse(["open", "/etc/hosts"]), .open(path: "/etc/hosts"))
        XCTAssertEqual(try parse(["open", "~/notes.md"]),
                       .open(path: NSHomeDirectory() + "/notes.md"))
    }

    func testOpenWithoutAPath() {
        XCTAssertThrowsError(try parse(["open"])) { error in
            XCTAssertEqual(error as? WortelCommandParser.ParseError, .missing("a path", "open"))
        }
    }

    // MARK: - new

    func testNewDefaultsToTheCallersDirectory() throws {
        XCTAssertEqual(try parse(["new"]),
                       .newSession(cwd: "/Users/x/project", name: nil, branch: nil, base: nil))
    }

    func testNewFlags() throws {
        let command = try parse(["new", "--cwd", "sub", "--name", "build", "--branch", "fix/x"])
        XCTAssertEqual(command, .newSession(cwd: "/Users/x/project/sub",
                                            name: "build", branch: "fix/x", base: nil))
    }

    /// `--from` is what a script says when it does *not* want the repository's
    /// default branch — including `HEAD`, which is how you stack onto the
    /// current branch on purpose now that nil no longer means that.
    func testNewFrom() throws {
        XCTAssertEqual(
            try parse(["new", "--branch", "fix/x", "--from", "release/2026"]),
            .newSession(cwd: "/Users/x/project", name: nil,
                        branch: "fix/x", base: "release/2026"))
        XCTAssertEqual(
            try parse(["new", "--branch", "fix/x", "--from", "HEAD"]),
            .newSession(cwd: "/Users/x/project", name: nil, branch: "fix/x", base: "HEAD"))
    }

    /// Rejected, not ignored. A dropped flag gives you a session in the wrong
    /// directory and no clue why, which is a worse ten minutes than an error.
    func testUnknownFlagIsRejected() {
        XCTAssertThrowsError(try parse(["new", "--directory", "/tmp"])) { error in
            XCTAssertEqual(error as? WortelCommandParser.ParseError, .unknown("--directory"))
        }
    }

    /// And it has to say which half of the usage to look in: a mistyped
    /// `--brnach` is an option, a mistyped `noew` is a command.
    func testAnUnknownThingIsNamedForWhatItIs() {
        XCTAssertEqual("\(WortelCommandParser.ParseError.unknown("--directory"))",
                       "unknown option \"--directory\"")
        XCTAssertEqual("\(WortelCommandParser.ParseError.unknown("explode"))",
                       "unknown command \"explode\"")
    }

    func testFlagWithoutAValueIsRejected() {
        XCTAssertThrowsError(try parse(["new", "--cwd"])) { error in
            XCTAssertEqual(error as? WortelCommandParser.ParseError, .missing("a value", "--cwd"))
        }
    }

    // MARK: - the calling session

    /// `rename` and `notify` mean "the session I'm running in", which the shell
    /// already knows: every Wortel shell carries WORTEL_SESSION_ID.
    func testCommandsCarryTheCallersSession() throws {
        XCTAssertEqual(try parse(["rename", "build"]), .rename(session: session, name: "build"))
        XCTAssertEqual(try parse(["notify", "Done", "tests passed"]),
                       .notify(session: session, title: "Done", body: "tests passed"))
        XCTAssertEqual(try parse(["notify", "Done"]),
                       .notify(session: session, title: "Done", body: nil))
        XCTAssertEqual(try parse(["mark", "yellow"]), .mark(session: session, colour: "yellow"))
        XCTAssertEqual(try parse(["mark", "none"]), .mark(session: session, colour: "none"))
    }

    /// Run from outside Wortel there is no session, and the command has to say
    /// so rather than guessing at one.
    func testNoSessionOutsideWortel() throws {
        let command = try WortelCommandParser.parse(
            ["rename", "build"], environment: [:], currentDirectory: nil)
        XCTAssertEqual(command, .rename(session: nil, name: "build"))
    }

    func testRenameWithoutAName() {
        XCTAssertThrowsError(try parse(["rename"]))
        XCTAssertThrowsError(try parse(["rename", ""]))
    }

    func testMarkWithoutAColour() {
        XCTAssertThrowsError(try parse(["mark"]))
        XCTAssertThrowsError(try parse(["mark", ""]))
    }

    /// The colour goes over as typed: the app checks it, because the colours
    /// are the app's and a newer app may have one this CLI doesn't.
    func testMarkLeavesTheColourToTheApp() throws {
        XCTAssertEqual(try parse(["mark", "teal"]), .mark(session: session, colour: "teal"))
    }

    /// `remind` goes over as a moment, resolved here, and `none` cancels.
    func testRemind() throws {
        guard case .remind(let id, let at?) = try parse(["remind", "1h"]) else {
            return XCTFail("remind 1h is a reminder")
        }
        XCTAssertEqual(id, session)
        XCTAssertEqual(at, Date().addingTimeInterval(3600).timeIntervalSince1970, accuracy: 5)
        XCTAssertEqual(try parse(["remind", "none"]), .remind(session: session, at: nil))
        // Several words are one time, unquoted.
        guard case .remind(_, _?) = try parse(["remind", "in", "2h"]) else {
            return XCTFail("remind in 2h is a reminder")
        }
        XCTAssertEqual(try parse(["remind", "--session", "agent two", "cancel"]),
                       .remind(session: "agent two", at: nil))
    }

    /// `cd` resolves against where the caller stands: for an agent, where its
    /// own shell tool is, so `cd ../site && wortel cd .` means the site.
    func testCdIsResolvedAgainstTheCaller() throws {
        XCTAssertEqual(try parse(["cd", "../opmaak"]),
                       .changeDirectory(session: session, path: "/Users/x/opmaak"))
        XCTAssertEqual(try parse(["cd", "/Users/x/site"]),
                       .changeDirectory(session: session, path: "/Users/x/site"))
    }

    /// A second word is nearly always the rest of an unquoted path.
    func testCdTakesOneDirectory() {
        XCTAssertThrowsError(try parse(["cd"]))
        XCTAssertThrowsError(try parse(["cd", ""]))
        XCTAssertThrowsError(try parse(["cd", "My", "Project"]))
    }

    /// `close` is the caller's own session, and takes no word: a stray one
    /// is more likely a session name, which it refuses to act on. Another
    /// session only by `--session`, as its own case, which the app takes
    /// only from that session's conductor.
    func testCloseIsTheCallersOrItsPlayers() {
        XCTAssertEqual(try parse(["close"]), .close(session: session))
        XCTAssertThrowsError(try parse(["close", "other"]))
        XCTAssertEqual(try parse(["close", "--session", "other"]), .closePlayer(caller: session, session: "other"))
        XCTAssertThrowsError(try parse(["close", "--session"]))
        XCTAssertThrowsError(try parse(["close", "--session", ""]))
        XCTAssertEqual(try WortelCommandParser.parse(["close"], environment: [:]), .close(session: nil))
    }

    // MARK: - spawn, players, read --answer

    private func invocation(_ arguments: [String], stdin: String? = nil) throws -> WortelCommandParser.Invocation {
        try WortelCommandParser.parseInvocation(arguments, environment: environment,
                                                currentDirectory: "/Users/x/project",
                                                standardInput: stdin.map { text in { text } })
    }

    func testSpawnTakesATaskAndItsOptions() throws {
        XCTAssertEqual(try parse(["spawn", "fix the flaky test"]),
                       .spawn(caller: session, task: "fix the flaky test", name: nil, agent: nil, here: false))
        // Unquoted words are one task, as `remind` reads its time.
        XCTAssertEqual(try parse(["spawn", "fix", "the", "test", "--name", "flaky", "--agent", "Codex", "--here"]),
                       .spawn(caller: session, task: "fix the test", name: "flaky", agent: "codex", here: true))
        let json = try invocation(["spawn", "x", "--json"])
        XCTAssertTrue(json.json)
        XCTAssertEqual(try invocation(["spawn", "--stdin"], stdin: "  a long\ntask\n").command,
                       .spawn(caller: session, task: "a long\ntask", name: nil, agent: nil, here: false))
    }

    func testSpawnTakesAModelAndAnEffort() throws {
        XCTAssertEqual(try parse(["spawn", "x", "--model", "claude-sonnet-5-5", "--effort", "Low"]),
                       .spawn(caller: session, task: "x", name: nil, agent: nil, here: false,
                              model: "claude-sonnet-5-5", effort: "low"))
        XCTAssertThrowsError(try parse(["spawn", "x", "--model", ""]))
        XCTAssertThrowsError(try parse(["spawn", "x", "--effort"]))
    }

    func testSpawnRefusesWhatItCantStart() {
        XCTAssertThrowsError(try parse(["spawn"]))
        XCTAssertThrowsError(try parse(["spawn", "   "]))
        XCTAssertThrowsError(try parse(["spawn", "x", "--name", " "]))
        XCTAssertThrowsError(try parse(["spawn", "x", "--agent", ""]))
        XCTAssertThrowsError(try parse(["spawn", "x", "--worktree"]))
        XCTAssertThrowsError(try invocation(["spawn", "x", "--stdin"], stdin: "y"))
        XCTAssertThrowsError(try parse(["spawn", String(repeating: "x", count: WortelCLI.maximumSendBytes + 1)]))
    }

    func testPlayersIsTheCallers() throws {
        XCTAssertEqual(try parse(["players"]), .players(caller: session))
        XCTAssertTrue(try invocation(["players", "--json"]).json)
        XCTAssertThrowsError(try parse(["players", "x"]))
    }

    func testReadAnswerIsItsOwnCase() throws {
        XCTAssertEqual(try parse(["read", "flaky", "--answer"]), .readAnswer(session: "flaky"))
        XCTAssertTrue(try invocation(["read", "flaky", "--answer", "--json"]).json)
        XCTAssertThrowsError(try parse(["read", "flaky", "--answer", "--lines", "5"]))
    }

    /// `--json` on `new` is the CLI's alone, and only before `--`: after it,
    /// it is the command's.
    func testNewTakesJSONBeforeTheCommandOnly() throws {
        let plain = try invocation(["new", "--json", "--name", "x"])
        XCTAssertTrue(plain.json)
        XCTAssertEqual(plain.command, .newSession(cwd: "/Users/x/project", name: "x", branch: nil, base: nil))
        let running = try invocation(["new", "--", "jq", "--json"])
        XCTAssertFalse(running.json)
        XCTAssertEqual(running.command, .newRunning(.newSession(cwd: "/Users/x/project", name: nil, branch: nil,
                                                                base: nil), argv: ["jq", "--json"]))
    }

    /// A reminder that can't be understood is refused here, not set for some
    /// other time: a bare number could be minutes or a time of day.
    func testRemindRefusesWhatItCantRead() {
        XCTAssertThrowsError(try parse(["remind"]))
        XCTAssertThrowsError(try parse(["remind", "20"]))
        XCTAssertThrowsError(try parse(["remind", "soon"]))
        XCTAssertThrowsError(try parse(["remind", "0m"]))
        XCTAssertThrowsError(try parse(["remind", "1h", "check CI"]))
        XCTAssertThrowsError(try parse(["remind", ""]))
    }

    /// `--pr` is its own command on the wire, so an older app refuses it
    /// rather than opening a plain session, and it can't be mixed with a branch.
    func testNewFromPullRequest() throws {
        XCTAssertEqual(try parse(["new", "--pr", "#12"]),
                       .newFromPullRequest(cwd: "/Users/x/project", name: nil, pr: "#12"))
        XCTAssertThrowsError(try parse(["new", "--pr", "12", "--branch", "x"]))
        XCTAssertThrowsError(try parse(["new", "--pr", "12", "--from", "main"]))
    }

    /// `--worktree` stands alone (no value), is its own command on the wire,
    /// and names no branch, so it can't be given one.
    func testNewWorktree() throws {
        XCTAssertEqual(try parse(["new", "--worktree"]), .newWorktree(cwd: "/Users/x/project", name: nil))
        XCTAssertEqual(try parse(["new", "--worktree", "--name", "Fix"]),
                       .newWorktree(cwd: "/Users/x/project", name: "Fix"))
        XCTAssertEqual(try parse(["new", "--name", "Fix", "--worktree"]),
                       .newWorktree(cwd: "/Users/x/project", name: "Fix"))
        XCTAssertThrowsError(try parse(["new", "--worktree", "--branch", "x"]))
        XCTAssertThrowsError(try parse(["new", "--worktree", "--pr", "7"]))
    }

    /// After `--` is the command, its flags included: `--resume` and `--help`
    /// there are claude's, not ours. Any of the three `new`s can take one.
    func testNewRunningACommand() throws {
        XCTAssertEqual(try parse(["new", "--cwd", "/x", "--", "claude", "--resume", "abc"]),
                       .newRunning(.newSession(cwd: "/x", name: nil, branch: nil, base: nil),
                                   argv: ["claude", "--resume", "abc"]))
        XCTAssertEqual(try parse(["new", "--", "claude", "--help"]),
                       .newRunning(.newSession(cwd: "/Users/x/project", name: nil, branch: nil, base: nil),
                                   argv: ["claude", "--help"]))
        XCTAssertEqual(try parse(["new", "--worktree", "--", "claude", "fix the login"]),
                       .newRunning(.newWorktree(cwd: "/Users/x/project", name: nil),
                                   argv: ["claude", "fix the login"]))
        XCTAssertEqual(try parse(["new", "--pr", "12", "--", "make", "test"]),
                       .newRunning(.newFromPullRequest(cwd: "/Users/x/project", name: nil, pr: "12"),
                                   argv: ["make", "test"]))
        // Only the first `--` divides; a later one is the command's.
        XCTAssertEqual(try parse(["new", "--", "git", "log", "--", "a"]),
                       .newRunning(.newSession(cwd: "/Users/x/project", name: nil, branch: nil, base: nil),
                                   argv: ["git", "log", "--", "a"]))
    }

    func testNewWithAnEmptyCommand() {
        XCTAssertThrowsError(try parse(["new", "--cwd", "/x", "--"])) { error in
            XCTAssertEqual(error as? WortelCommandParser.ParseError, .missing("a command after --", "new"))
        }
        // The flags before it are still checked.
        XCTAssertThrowsError(try parse(["new", "--directory", "/x", "--", "ls"]))
    }

    /// The line the shell is given runs exactly the words the caller's shell
    /// handed over: plain words as typed, everything else quoted, and nothing
    /// a shell would expand a second time.
    func testShellLine() {
        XCTAssertEqual(WortelCommandParser.shellLine(["claude", "--resume", "0f3a-9b"]),
                       "claude --resume 0f3a-9b")
        XCTAssertEqual(WortelCommandParser.shellLine(["claude", "fix the login"]),
                       "claude 'fix the login'")
        XCTAssertEqual(WortelCommandParser.shellLine(["echo", "it's"]), "echo 'it'\\''s'")
        XCTAssertEqual(WortelCommandParser.shellLine(["ls", "~", "$HOME", "*", "=ls", ""]),
                       "ls '~' '$HOME' '*' '=ls' ''")
        XCTAssertEqual(WortelCommandParser.shellLine(["codex", "--model=o3"]), "codex --model=o3")
        // Closed out of the quotes and escaped there, which fish reads too.
        XCTAssertEqual(WortelCommandParser.shellLine(["grep", "a\\b", "C:\\dir\\"]),
                       "grep 'a'\\\\'b' 'C:'\\\\'dir'\\\\''")
        // A first word with `=` is a program's name, not an assignment.
        XCTAssertEqual(WortelCommandParser.shellLine(["FOO=1", "make", "X=2"]), "'FOO=1' make X=2")
    }

    /// Real shells as the oracle: each line, typed into zsh, bash, sh and
    /// fish where it's installed, has to come back as exactly the words it
    /// was made from.
    func testShellLineRoundTripsThroughRealShells() throws {
        let cases: [[String]] = [
            ["claude", "--resume", "0f3a-9b"],
            ["claude", "fix the login, don't break $HOME or `ls` * ? [a] {b,c} !x"],
            ["echo", "it's", "\"double\"", "a\\b", "trailing\\", "\\'", "''", ""],
            ["echo", "~", "~/x", "=ls", "%self", "#not a comment", "a;b", "a&&b", "a|b"],
            ["echo", "two\nlines", "caf\u{e9}", "\u{1F468}\u{200D}\u{1F469}"],
        ]
        let shells = ["/bin/zsh", "/bin/bash", "/bin/sh", "/opt/homebrew/bin/fish", "/usr/local/bin/fish"]
            .filter { FileManager.default.isExecutableFile(atPath: $0) }
        for shell in shells {
            for argv in cases {
                // `printf '%s\0'` prints each word NUL-ended; the first word
                // is replaced, as `echo` would collapse what we're checking.
                let line = "printf '%s\\0' " + WortelCommandParser.shellLine(Array(argv.dropFirst()))
                let process = Process()
                process.executableURL = URL(fileURLWithPath: shell)
                process.arguments = ["-c", line]
                let output = Pipe()
                process.standardOutput = output
                try process.run()
                let data = output.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let words = String(decoding: data, as: UTF8.self).split(separator: "\0", omittingEmptySubsequences: false)
                    .dropLast().map(String.init)
                XCTAssertEqual(words, Array(argv.dropFirst()), "\(shell): \(line)")
            }
        }
    }

    /// The line is typed into a shell still in canonical mode: a control
    /// character would act as a key, and a line past MAX_CANON is thrown away
    /// whole. Both are refused up front; a newline, an emoji and a line that
    /// just fits are not.
    func testCommandsThatCantBeTypedAreRefused() throws {
        for argv in [["printf", "a\tb"], ["echo", "\u{3}"], ["echo", "\u{1b}[2J"], ["echo", "a\u{7f}"],
                     ["echo", "a\rb"]] {
            XCTAssertThrowsError(try parse(["new", "--"] + argv), "\(argv)") { error in
                guard case .unrunnable? = error as? WortelCommandParser.ParseError else {
                    return XCTFail("\(argv): \(error)")
                }
            }
        }
        XCTAssertEqual(try WortelCommandParser.startupLine(["sh", "-c", "echo one\necho two"]),
                       "sh -c 'echo one\necho two'\n")
        XCTAssertNoThrow(try WortelCommandParser.startupLine(["claude", "fix it \u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"]))

        let fits = String(repeating: "x", count: Int(MAX_CANON) - "echo \n".utf8.count)
        XCTAssertEqual(try WortelCommandParser.startupLine(["echo", fits]).utf8.count, Int(MAX_CANON))
        XCTAssertThrowsError(try WortelCommandParser.startupLine(["echo", fits + "x"]))
        XCTAssertThrowsError(try parse(["new", "--", "echo", fits + "x"]))
    }

    // MARK: - split

    /// A new terminal beside the caller's main one: to the right unless told
    /// which side, and in the caller's session unless told which.
    func testSplitDefaultsToTheRightOfTheCaller() throws {
        XCTAssertEqual(try parse(["split"]), .split(session: session, edge: "right", argv: []))
        for edge in ["right", "down", "left", "up"] {
            XCTAssertEqual(try parse(["split", edge]), .split(session: session, edge: edge, argv: []))
        }
        // Outside Wortel there is no session, and the app says so.
        XCTAssertEqual(try WortelCommandParser.parse(["split", "down"], environment: [:], currentDirectory: nil),
                       .split(session: nil, edge: "down", argv: []))
    }

    /// The sides are the app's (`SplitLayout.Edge`); the CLI spells them
    /// itself because it can't see that type.
    func testSplitSidesAreTheLayouts() {
        XCTAssertEqual(Set(WortelCommandParser.splitEdges), Set(SplitLayout.Edge.allCases.map(\.rawValue)))
        XCTAssertEqual(WortelCommandParser.splitEdges.first, "right")
    }

    func testSplitInAnotherSession() throws {
        XCTAssertEqual(try parse(["split", "--session", "Site build"]),
                       .split(session: "Site build", edge: "right", argv: []))
        XCTAssertEqual(try parse(["split", "down", "--session", "6c6f1b1e"]),
                       .split(session: "6c6f1b1e", edge: "down", argv: []))
        XCTAssertEqual(try parse(["split", "--session", "x", "up"]), .split(session: "x", edge: "up", argv: []))
        // A session called "left" is a session, not a side.
        XCTAssertEqual(try parse(["split", "--session", "left"]), .split(session: "left", edge: "right", argv: []))
    }

    /// Everything after `--` is the command, its own flags and anything in it
    /// that looks like ours included.
    func testSplitRunningACommand() throws {
        XCTAssertEqual(try parse(["split", "--", "npm", "run", "dev"]),
                       .split(session: session, edge: "right", argv: ["npm", "run", "dev"]))
        XCTAssertEqual(try parse(["split", "down", "--", "htop"]),
                       .split(session: session, edge: "down", argv: ["htop"]))
        XCTAssertEqual(try parse(["split", "left", "--session", "x", "--", "sh", "-c", "make && make test"]),
                       .split(session: "x", edge: "left", argv: ["sh", "-c", "make && make test"]))
        XCTAssertEqual(try parse(["split", "--", "tmux", "--session", "y", "left", "--", "a"]),
                       .split(session: session, edge: "right", argv: ["tmux", "--session", "y", "left", "--", "a"]))
    }

    func testSplitRefusesWhatItCantRead() {
        XCTAssertThrowsError(try parse(["split", "sideways"])) { error in
            XCTAssertEqual(error as? WortelCommandParser.ParseError,
                           .invalid("the side", "\u{201c}sideways\u{201d}", "right, down, left or up"))
            XCTAssertEqual("\(error)", "the side can't be \u{201c}sideways\u{201d}: it takes right, down, left or up")
        }
        // One side: a second word is a command that lost its `--`.
        XCTAssertThrowsError(try parse(["split", "down", "htop"])) { error in
            XCTAssertEqual(error as? WortelCommandParser.ParseError, .unexpected("htop", "split"))
        }
        XCTAssertThrowsError(try parse(["split", "--"])) { error in
            XCTAssertEqual(error as? WortelCommandParser.ParseError, .missing("a command after --", "split"))
        }
        XCTAssertThrowsError(try parse(["split", "--session"])) { error in
            XCTAssertEqual(error as? WortelCommandParser.ParseError, .missing("a value", "--session"))
        }
        XCTAssertThrowsError(try parse(["split", "--session", ""]))
        XCTAssertThrowsError(try parse(["split", "--sesion", "x"])) { error in
            XCTAssertEqual(error as? WortelCommandParser.ParseError, .unknown("--sesion"))
        }
        // What can't be typed into a shell, as for `new`.
        XCTAssertThrowsError(try parse(["split", "--", "printf", "a\tb"])) { error in
            guard case .unrunnable? = error as? WortelCommandParser.ParseError else { return XCTFail("\(error)") }
            XCTAssertFalse("\(error)".hasPrefix("new "), "said by split too")
        }
    }

    /// What the app accepts, and the other spelling of grey with it.
    func testColourNames() {
        XCTAssertEqual(SessionColour.named("yellow"), .yellow)
        XCTAssertEqual(SessionColour.named("Yellow"), .yellow)
        XCTAssertEqual(SessionColour.named("gray"), .grey)
        XCTAssertEqual(SessionColour.named("grey"), .grey)
        XCTAssertNil(SessionColour.named("teal"))
        XCTAssertNil(SessionColour.named(SessionColour.none))
    }

    // MARK: - Finding its own bundle

    /// How `--version` knows what it is: the tool has no Info.plist of its own,
    /// so it reads the bundle it was copied into.
    func testTheToolFindsTheBundleItShippedIn() {
        XCTAssertEqual(
            WortelCLI.appBundle(containing: "/Applications/Wortel.app/Contents/Resources/bin/wortel"),
            "/Applications/Wortel.app")
        // The same walk has to work wherever a nested binary is put.
        XCTAssertEqual(
            WortelCLI.appBundle(containing: "/Applications/Wortel.app/Contents/MacOS/wortel"),
            "/Applications/Wortel.app")
    }

    /// Installed outside a bundle there is no version to read, and saying
    /// "unknown" beats naming some directory that happens to be up the path.
    func testABinaryOutsideABundleHasNoBundle() {
        XCTAssertNil(WortelCLI.appBundle(containing: "/usr/local/bin/wortel"))
        XCTAssertNil(WortelCLI.appBundle(containing: "wortel"))
        XCTAssertNil(WortelCLI.appBundle(containing: "/"))
    }

    /// The case it exists for: a symlink on the PATH. What we were exec'd as is
    /// the link, which is inside no bundle — the bundle is where it points.
    func testASymlinkResolvesBackToTheBundle() throws {
        let bundle = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("V\(UInt32.random(in: 0..<0xFFFF)).app/Contents/Resources/bin")
        try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
        let real = bundle.appendingPathComponent("wortel")
        FileManager.default.createFile(atPath: real.path, contents: Data())
        let link = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("wortel-link-\(UInt32.random(in: 0..<0xFFFF))")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        defer {
            try? FileManager.default.removeItem(at: link)
            try? FileManager.default.removeItem(
                at: bundle.deletingLastPathComponent().deletingLastPathComponent()
                    .deletingLastPathComponent())
        }

        XCTAssertEqual(WortelCLI.appBundle(containing: link.path)?.hasSuffix(".app"), true)
    }

    // MARK: - Shape

    func testNoCommandAndUnknownCommand() {
        XCTAssertThrowsError(try parse([])) { error in
            XCTAssertEqual(error as? WortelCommandParser.ParseError, .noCommand)
        }
        XCTAssertThrowsError(try parse(["explode"])) { error in
            XCTAssertEqual(error as? WortelCommandParser.ParseError, .unknown("explode"))
        }
    }

    /// The wire format has to survive a round trip, since the two ends are
    /// separate binaries that will be updated separately.
    func testCommandsRoundTripThroughJSON() throws {
        let commands: [WortelCommand] = [
            .open(path: "/a/b.txt"),
            .newSession(cwd: "/a", name: "x", branch: "fix/y", base: "main"),
            .newSession(cwd: nil, name: nil, branch: nil, base: nil),
            .rename(session: session, name: "build"),
            .notify(session: nil, title: "Done", body: nil),
            .mark(session: session, colour: "yellow"),
            .remind(session: session, at: 1_800_000_000),
            .remind(session: nil, at: nil),
            .newWorktree(cwd: "/a", name: nil),
            .newFromPullRequest(cwd: "/a", name: nil, pr: "12"),
            .newRunning(.newWorktree(cwd: "/a", name: nil), argv: ["claude", "--resume", "x"]),
            .split(session: session, edge: "down", argv: ["npm", "run", "dev"]),
            .split(session: nil, edge: "right", argv: []),
            .readAnswer(session: "flaky"),
            .spawn(caller: session, task: "a\nb", name: "x", agent: "codex", here: true),
            .spawn(caller: nil, task: "a", name: nil, agent: nil, here: false),
            .spawn(caller: nil, task: "a", name: nil, agent: "pi", here: false, model: "anthropic/x", effort: "high"),
            .players(caller: session),
            .closePlayer(caller: session, session: "x"),
            .version,
        ]
        for command in commands {
            let data = try JSONEncoder().encode(command)
            XCTAssertEqual(try JSONDecoder().decode(WortelCommand.self, from: data), command)
        }
    }

    func testResponsesRoundTrip() throws {
        for response in [WortelResponse.success("done", value: "id"), .failure("nope")] {
            let data = try JSONEncoder().encode(response)
            XCTAssertEqual(try JSONDecoder().decode(WortelResponse.self, from: data), response)
        }
    }

    /// Every command names itself the same way on the command line and on the
    /// wire, so a log line and a shell history entry read alike.
    func testVerbsMatchTheCommandLine() {
        XCTAssertEqual(WortelCommand.open(path: "/a").verb, "open")
        XCTAssertEqual(WortelCommand.newSession(cwd: nil, name: nil, branch: nil, base: nil).verb, "new")
        XCTAssertEqual(WortelCommand.rename(session: nil, name: "a").verb, "rename")
        XCTAssertEqual(WortelCommand.notify(session: nil, title: "a", body: nil).verb, "notify")
        XCTAssertEqual(WortelCommand.mark(session: nil, colour: "red").verb, "mark")
        XCTAssertEqual(WortelCommand.remind(session: nil, at: nil).verb, "remind")
        XCTAssertEqual(WortelCommand.split(session: nil, edge: "right", argv: []).verb, "split")
        XCTAssertEqual(WortelCommand.list(caller: nil).verb, "list")
        XCTAssertEqual(WortelCommand.read(session: "a", lines: nil).verb, "read")
        XCTAssertEqual(WortelCommand.send(session: "a", text: "", enter: true).verb, "send")
        XCTAssertEqual(WortelCommand.wait(session: "a", text: nil, fromStart: false, idle: true, exit: false,
                                          timeout: 30).verb, "wait")
        XCTAssertEqual(WortelCommand.readAnswer(session: "a").verb, "read")
        XCTAssertEqual(WortelCommand.spawn(caller: nil, task: "a", name: nil, agent: nil, here: false).verb, "spawn")
        XCTAssertEqual(WortelCommand.players(caller: nil).verb, "players")
        XCTAssertEqual(WortelCommand.closePlayer(caller: nil, session: "a").verb, "close")
        XCTAssertEqual(WortelCommand.version.verb, "--version")
    }

    func testUsageListsEveryCommand() {
        for verb in ["open", "new", "rename", "notify", "mark", "remind", "split [right|down|left|up]", "list",
                     "read <session>",
                     "send <session>", "wait <session>", "spawn <task>", "players", "--answer", "--model <model>",
                     "--effort <effort>",
                     "close [--session <player>]", "--version"] {
            XCTAssertTrue(WortelCommandParser.usage.contains(verb), "usage omits \(verb)")
        }
        // The colours are listed by hand there (the CLI can't see the app's
        // type), so a colour added to the app has to be added to the usage.
        for colour in SessionColour.allCases.map(\.rawValue) + [SessionColour.none] {
            XCTAssertTrue(WortelCommandParser.usage.contains(colour), "usage omits \(colour)")
        }
        XCTAssertTrue(WortelCommandParser.usage.contains(WortelCommandParser.sessionVariable))
    }

    /// The app gives up on a `send` well before the CLI gives up on the app,
    /// Return included: an app that typed after the CLI had reported a
    /// failure made a retrying script send its prompt twice.
    func testTheAppGivesUpOnASendBeforeTheCLIDoes() {
        XCTAssertLessThanOrEqual(WortelCLI.sendPatience + 2, WortelCLI.answerTimeout)
    }

    func testAnswerDeadlines() {
        let plain = WortelCommand.newSession(cwd: nil, name: nil, branch: nil, base: nil)
        let worktree = WortelCommand.newWorktree(cwd: nil, name: nil)
        XCTAssertEqual(WortelCLI.answerDeadline(for: .rename(session: nil, name: "x")), 10)
        XCTAssertEqual(WortelCLI.answerDeadline(for: .split(session: nil, edge: "right", argv: ["make"])), 10)
        XCTAssertEqual(WortelCLI.answerDeadline(for: plain), 10)
        XCTAssertEqual(WortelCLI.answerDeadline(for: .newSession(cwd: nil, name: nil, branch: "x", base: nil)), 660)
        XCTAssertEqual(WortelCLI.answerDeadline(for: worktree), 660)
        XCTAssertEqual(WortelCLI.answerDeadline(for: .newFromPullRequest(cwd: nil, name: nil, pr: "1")), 660)
        XCTAssertEqual(WortelCLI.answerDeadline(for: .newRunning(worktree, argv: ["claude"])), 660)
        XCTAssertEqual(WortelCLI.answerDeadline(for: .newRunning(plain, argv: ["ls"])), 10)
        XCTAssertEqual(WortelCLI.answerDeadline(for: .wait(session: "a", text: nil, fromStart: false, idle: true, exit: false, timeout: 5)), 15)
        XCTAssertEqual(WortelCLI.answerDeadline(for: .wait(session: "a", text: nil, fromStart: false, idle: true, exit: false, timeout: 0)), 0)
        // Room for an agent asleep to come back before the text goes in.
        XCTAssertEqual(WortelCLI.answerDeadline(for: .send(session: "a", text: "x", enter: true)), 40)
        XCTAssertEqual(WortelCLI.answerDeadline(for: .spawn(caller: nil, task: "a", name: nil, agent: nil,
                                                            here: false)), 660)
        XCTAssertEqual(WortelCLI.answerDeadline(for: .spawn(caller: nil, task: "a", name: nil, agent: nil,
                                                            here: true)), 10)
    }
}
