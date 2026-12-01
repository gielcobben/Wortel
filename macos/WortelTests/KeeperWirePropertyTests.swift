import XCTest

/// The keeper's wire, over many generated messages rather than the few
/// shapes somebody thought of: the JSON commands and replies, and a
/// session's output channel cut wherever a socket likes. The keeper outlives
/// the app by design, so each end meets peers it was not built with.
final class KeeperWirePropertyTests: XCTestCase {

    // MARK: The output channel

    private enum Seen: Equatable { case snapshot(Data), output(Data), invalid }

    /// Feed `bytes` in the pieces `cuts` makes, merging consecutive output.
    private func read(_ bytes: [UInt8], cuts: [Int]) -> [Seen] {
        var reader = KeeperChannelReader()
        var seen: [Seen] = []
        var start = 0
        for end in cuts + [bytes.count] where end > start {
            Array(bytes[start..<end]).withUnsafeBufferPointer { raw in
                reader.feed(raw.baseAddress!, count: raw.count) { found in
                    switch found {
                    case .snapshot(let data): seen.append(.snapshot(data))
                    case .output(let out):
                        if case .output(let before) = seen.last {
                            seen[seen.count - 1] = .output(before + Data(out))
                        } else {
                            seen.append(.output(Data(out)))
                        }
                    case .invalid: seen.append(.invalid)
                    }
                }
            }
            start = end
        }
        return seen
    }

    /// Any run of frames, cut anywhere, comes back as the frames that went in.
    func testAnyFramesComeBackHoweverTheyAreCut() {
        for seed in Seeded.seeds {
            var random = Seeded(seed)
            var bytes: [UInt8] = []
            var expected: [Seen] = []
            for _ in 0..<Int.random(in: 0...12, using: &random) {
                if random.chance(0.3) {
                    var payload = random.bytes(max: 300)
                    if payload.isEmpty { payload = [0] }
                    bytes += KeeperChannel.header(.snapshot, length: payload.count) + payload
                    expected.append(.snapshot(Data(payload)))
                } else {
                    let payload = random.bytes(max: 300)
                    bytes += KeeperChannel.header(.output, length: payload.count) + payload
                    guard !payload.isEmpty else { continue }
                    if case .output(let before) = expected.last {
                        expected[expected.count - 1] = .output(before + Data(payload))
                    } else {
                        expected.append(.output(Data(payload)))
                    }
                }
            }
            let cuts = bytes.isEmpty ? [] : (0..<Int.random(in: 0...20, using: &random))
                .map { _ in Int.random(in: 0...bytes.count, using: &random) }.sorted()
            XCTAssertEqual(read(bytes, cuts: cuts), expected, "seed \(seed)")
        }
    }

    /// Anything at all, cut anywhere: no crash, and once something is not a
    /// channel nothing more comes out of it.
    func testAnyBytesAreFramesOrInvalidAndInvalidIsTheEnd() {
        for seed in Seeded.seeds {
            var random = Seeded(seed)
            let bytes = random.bytes(max: 2000)
            let cuts = (0..<Int.random(in: 0...10, using: &random))
                .map { _ in Int.random(in: 0...max(bytes.count, 1), using: &random) }.sorted()
            let seen = read(bytes, cuts: cuts)
            if let bad = seen.firstIndex(of: .invalid) {
                XCTAssertEqual(bad, seen.count - 1, "seed \(seed): pieces after .invalid")
            }
        }
    }

    /// A header says what it was made with, and five bytes are a header only
    /// when they name a frame and a length the channel allows.
    func testHeadersReadBackAndOnlyHeadersRead() {
        for seed in Seeded.seeds {
            var random = Seeded(seed)
            let frame = random.pick([KeeperChannel.Frame.output, .snapshot])
            let length = Int.random(in: 0...KeeperChannel.maximumFrame, using: &random)
            let parsed = KeeperChannel.parse(header: KeeperChannel.header(frame, length: length))
            XCTAssertEqual(parsed?.frame, frame, "seed \(seed)")
            XCTAssertEqual(parsed?.length, length, "seed \(seed)")

            let five = (0..<5).map { _ in UInt8.random(in: 0...255, using: &random) }
            let length5 = five.dropFirst().reduce(0) { $0 << 8 | Int($1) }
            let valid = KeeperChannel.Frame(rawValue: five[0]) != nil && length5 <= KeeperChannel.maximumFrame
            XCTAssertEqual(KeeperChannel.parse(header: five) != nil, valid, "seed \(seed): \(five)")
        }
    }

    // MARK: Commands and replies

    private static func command(_ r: inout Seeded) -> KeeperCommand {
        let session = UUID().uuidString
        switch Int.random(in: 0..<9, using: &r) {
        case 0: return .ping
        case 1: return .close(session: session)
        case 2: return .list
        case 3:
            let plan = KeeperSpawnPlan(executable: "/bin/" + r.text(), arguments: (0..<3).map { _ in r.text() },
                                       environment: [r.text(max: 8): r.text()],
                                       workingDirectory: r.maybe { $0.text() }, initialInput: r.maybe { $0.text() })
            return .terminal(session: session, plan: plan, columns: .random(in: 1...500, using: &r),
                             rows: .random(in: 1...300, using: &r))
        case 4:
            return .resize(session: session, columns: .random(in: 0...UInt16.max, using: &r),
                           rows: .random(in: 0...UInt16.max, using: &r),
                           cellWidth: .random(in: 0...UInt32.max, using: &r),
                           cellHeight: .random(in: 0...UInt32.max, using: &r))
        case 5:
            return .appearance(KeeperAppearance(dark: r.chance(0.5), foreground: .random(in: 0...0xFFFFFF, using: &r),
                                                background: .random(in: 0...0xFFFFFF, using: &r),
                                                cursor: r.maybe { .random(in: 0...0xFFFFFF, using: &$0) },
                                                palette: r.chance(0.5) ? (0..<256).map { _ in .random(in: 0...0xFFFFFF, using: &r) } : []))
        case 6: return .modes(session: session, modes: (0..<5).map { _ in .random(in: 0...UInt16.max, using: &r) })
        case 7: return .resync(session: session)
        default: return .inject(session: session, bytes: Data(r.bytes(max: 200)))
        }
    }

    private static func response(_ r: inout Seeded) -> KeeperResponse {
        KeeperResponse(ok: r.chance(0.8), message: r.maybe { $0.text() }, pid: r.maybe { .random(in: 1...99999, using: &$0) },
                       replay: r.maybe { Data($0.bytes(max: 300)) },
                       sessions: r.maybe { r in (0..<3).map { _ in
                           KeeperSessionState(session: UUID().uuidString, pid: .random(in: 1...99999, using: &r),
                                              attached: r.chance(0.5), buffered: .random(in: 0...Keeper.replayLimit, using: &r))
                       } },
                       version: r.maybe { $0.text(max: 4) }, build: r.maybe { $0.text(max: 6) },
                       executable: r.maybe { $0.text() }, ghostty: r.maybe { $0.text(max: 12) },
                       existing: r.maybe { $0.chance(0.5) }, inputDelivered: r.maybe { $0.chance(0.5) },
                       startedAt: r.maybe { $0.date().timeIntervalSince1970 },
                       modes: r.maybe { r in (0..<4).map { _ in r.chance(0.5) } })
    }

    /// Every command and reply goes over as one line and comes back the same.
    func testCommandsAndRepliesComeBackAsTheyWent() throws {
        for seed in Seeded.seeds {
            var random = Seeded(seed)
            let command = Self.command(&random)
            let line = try JSONEncoder().encode(command)
            XCTAssertFalse(line.contains(0x0A), "seed \(seed): a newline inside a line")
            XCTAssertEqual(try JSONDecoder().decode(KeeperCommand.self, from: line), command, "seed \(seed)")

            let response = Self.response(&random)
            let reply = try JSONEncoder().encode(response)
            XCTAssertFalse(reply.contains(0x0A), "seed \(seed): a newline inside a line")
            XCTAssertEqual(try JSONDecoder().decode(KeeperResponse.self, from: reply), response, "seed \(seed)")
        }
    }

    /// A damaged line decodes or throws; it never takes either end down.
    func testADamagedLineDecodesOrThrows() throws {
        for seed in Seeded.seeds {
            var random = Seeded(seed)
            var line = Array(try JSONEncoder().encode(Self.command(&random)))
            if random.chance(0.5) {
                line = Array(line.prefix(Int.random(in: 0..<line.count, using: &random)))
            } else {
                for _ in 0..<Int.random(in: 1...6, using: &random) {
                    line[Int.random(in: 0..<line.count, using: &random)] = UInt8.random(in: 0...255, using: &random)
                }
            }
            _ = try? JSONDecoder().decode(KeeperCommand.self, from: Data(line))
            _ = try? JSONDecoder().decode(KeeperResponse.self, from: Data(line))
        }
    }
}
