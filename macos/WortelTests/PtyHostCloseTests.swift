import XCTest

/// A pty's descriptor is closed once, whichever way its host goes. A second
/// close is never harmless: the kernel hands the freed number to the next
/// thing opened, and the second close takes that instead. In the keeper that
/// is another session's pty, an app's connection or a channel's socket.
final class PtyHostCloseTests: XCTestCase {
    /// The host freed while its cancelled reader's handler is still queued:
    /// `deinit` closes the pty, then the handler runs with no host left. It
    /// used to close the number again, unchecked. Here the number is taken by
    /// /dev/null in between, as the next `open` or `accept` would take it.
    func testAHostFreedBeforeItsReaderEndsClosesThePtyOnce() throws {
        var master: Int32 = -1, slave: Int32 = -1
        XCTAssertEqual(openpty(&master, &slave, nil, nil, nil), 0)
        defer { close(slave) }
        var host: PtyHost? = PtyHost(adopting: master)
        host?.beginReading()

        // Hold the pty's queue, so the reader's cancel handler waits behind
        // it. Held from inside: until the block runs, the handler can still
        // go first.
        let held = DispatchSemaphore(value: 0), holding = DispatchSemaphore(value: 0)
        let queue = try XCTUnwrap(host?.readQueue)
        host?.enqueue { holding.signal(); held.wait() }
        holding.wait()

        host?.release()     // the reader cancelled, its handler queued
        host = nil          // deinit: the pty closed, its number free
        XCTAssertEqual(fcntl(master, F_GETFD), -1, "the pty is closed")

        let stranger = open("/dev/null", O_RDONLY)
        defer { close(stranger) }
        XCTAssertGreaterThanOrEqual(dup2(stranger, master), 0)
        defer { close(master) }

        held.signal()
        queue.sync {}       // the cancel handler has run
        XCTAssertNotEqual(fcntl(master, F_GETFD), -1, "the cancel handler closed a number that was no longer the pty")
    }
}
