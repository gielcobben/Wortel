import XCTest
import os

/// A pty's descriptor is closed once, whichever way its host goes. A second
/// close is never harmless: the kernel hands the freed number to the next
/// thing opened, and the second close takes that instead. In the keeper that
/// is another session's pty, an app's connection or a channel's socket
/// (docs/incidents.md, 2026-12-01).
final class PtyHostCloseTests: XCTestCase {
    /// The host freed while its cancelled reader's handler is still queued.
    /// The handler is the one closer: the pty stays open until it runs, and
    /// is closed once when it does. It used to be closed by `deinit` first
    /// and then again by the handler, on whatever had the number by then.
    func testAHostFreedBeforeItsReaderEndsClosesThePtyOnce() throws {
        var master: Int32 = -1, slave: Int32 = -1
        XCTAssertEqual(openpty(&master, &slave, nil, nil, nil), 0)
        defer { close(slave) }
        var host: PtyHost? = PtyHost(adopting: master)
        host?.beginReading()

        // Hold the pty's queue, so the reader's cancel handler waits behind
        // it. Held from inside: until the block runs, the handler can still
        // go first. Both sides wait by looking, not on a semaphore: the
        // pty's User-interactive queue blocked on one the test thread
        // signals is a priority inversion, which Xcode reports when the
        // test runs lower (CI's runner runs it at Utility, 2026-12-10;
        // here, `taskpolicy -c utility`).
        let holding = OSAllocatedUnfairLock(initialState: false)
        let held = OSAllocatedUnfairLock(initialState: true)
        let queue = try XCTUnwrap(host?.readQueue)
        host?.enqueue {
            holding.withLock { $0 = true }
            while held.withLock({ $0 }) { usleep(1_000) }
        }
        while !holding.withLock({ $0 }) { usleep(1_000) }

        host?.release()     // the reader cancelled, its handler queued
        host = nil          // the host gone, the handler still to run
        XCTAssertNotEqual(fcntl(master, F_GETFD), -1,
                          "closed before the reader's handler ran: the number is free under a live source")

        held.withLock { $0 = false }
        queue.sync {}       // the handler has run
        XCTAssertEqual(fcntl(master, F_GETFD), -1, "the handler did not close the pty")
    }

    /// A host that never read closes its pty itself: no handler will.
    func testAHostThatNeverReadClosesItsPty() {
        var master: Int32 = -1, slave: Int32 = -1
        XCTAssertEqual(openpty(&master, &slave, nil, nil, nil), 0)
        defer { close(slave) }
        var host: PtyHost? = PtyHost(adopting: master)
        host?.release()
        host = nil
        XCTAssertEqual(fcntl(master, F_GETFD), -1)
    }
}
