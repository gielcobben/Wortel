import Foundation
import Network
import Observation

/// The voice: Supertonic 3, which speaks, and Nemotron, which hears,
/// downloaded together on one click (the welcome's Download Voice, the call
/// card's offer, Settings ▸ Speech Models' Download and Try Again). The one
/// place that owns that download, so everything that shows it reads the
/// same: the welcome's page, the titlebar's phone, the call card and
/// Settings. Main thread, observable: read `phase`, `supertonicReady` and
/// `nemotronReady` in a view, or in `withObservationTracking`.
///
/// Built on each model's own download (`VoiceModelDownload`), which fetches,
/// sets up and checks it, and waits for the network and goes on by itself
/// when it was the network that stopped it. This adds the order (Supertonic
/// first, being smaller, so the welcome can play it while Nemotron comes
/// down), the free space read before anything is fetched, and the time
/// left over both. Nothing is fetched without a click: the privacy page
/// promises that, and Supertonic's licence is shown before it.
///
/// Once both are here, a call with nothing chosen in Settings hears with
/// Nemotron and speaks with Supertonic (`VoiceSetupRules.recogniser`,
/// `engine`). A call started before takes them between turns
/// (`VoiceCall.watchVoiceSetup`).
@available(macOS 26.0, *)
@MainActor
@Observable
final class VoiceSetup {
    static let shared = VoiceSetup()

    /// What it downloads, over both models: 843 MB.
    static let downloadBytes = VoiceSetupRules.models.reduce(Int64(0)) { $0 + $1.downloadBytes }

    /// The free space is being read, before anything is fetched.
    private(set) var checkingSpace = false
    /// About how long until both are ready, read once a second while a
    /// download is under way; nil before there is a rate to go by.
    private(set) var secondsLeft: Double?

    /// Models still to fetch, in order, and the task fetching them. The
    /// queue is observed: the welcome's rows say a model waits its turn.
    private var queue: [VoiceModel] = []
    @ObservationIgnored private var driver: Task<Void, Never>?
    @ObservationIgnored private var rate = VoiceSetupRules.Rate()

    private init() {}

    // MARK: Reading it

    /// Where the voice's setup is, over both models.
    var phase: VoiceSetupPhase {
        VoiceSetupRules.phase(supertonic: VoiceModelDownload.supertonic.state,
                              nemotron: VoiceModelDownload.nemotron.state,
                              supertonicBytes: VoiceModel.supertonic.downloadBytes,
                              nemotronBytes: VoiceModel.nemotron.downloadBytes,
                              checkingSpace: checkingSpace, secondsLeft: secondsLeft)
    }

    /// Supertonic 3 is here and checked: it can speak (the welcome's Hear
    /// It), whether or not Nemotron is.
    var supertonicReady: Bool { VoiceModelDownload.supertonic.state == .ready }

    /// Nemotron is here and checked: a call can hear with it.
    var nemotronReady: Bool { VoiceModelDownload.nemotron.state == .ready }

    var isReady: Bool { supertonicReady && nemotronReady }

    /// Asked for and not started yet: behind the other model, or the free
    /// space being read.
    func isQueued(_ model: VoiceModel) -> Bool { queue.contains(model) }

    /// Reading the space, coming down, waiting for the network or being
    /// set up: the titlebar's ring turns.
    var isUnderWay: Bool {
        switch phase {
        case .checkingSpace, .downloading, .paused: true
        case .notDownloaded, .failed, .ready: false
        }
    }

    // MARK: Acting on it

    /// Download Voice: both models, Supertonic first, after the free space
    /// is read. Whatever is here already is skipped; a model under way is
    /// waited for; one that failed is tried again from what came down.
    /// Nothing on a Mac that isn't offered the voice.
    func start() {
        guard VoiceSetupRules.isOffered else { return }
        enqueue(VoiceSetupRules.models)
    }

    /// Cancel on either model: the voice is one download, so the one
    /// queued behind doesn't start in its place (review of 284ffe5f).
    /// What came down stays, for the next try.
    func cancel() {
        queue = []
        for model in VoiceSetupRules.models { VoiceModelDownload.of(model).cancelDownload() }
    }

    /// Try Again, after a failure: the same as `start`, the voice being
    /// one thing. Settings ▸ Speech Models' Try Again on either model.
    func retry() { start() }

    /// One of the two, from a Download button in Settings: read the space,
    /// then fetch it, through the same order and count as the voice's.
    func download(_ model: VoiceModel) {
        guard VoiceSetupRules.isOffered else { return }
        guard VoiceSetupRules.models.contains(model) else { return VoiceModelDownload.of(model).download() }
        enqueue([model])
    }

    private func enqueue(_ models: [VoiceModel]) {
        for model in models where !queue.contains(model) && VoiceModelDownload.of(model).state != .ready {
            queue.append(model)
        }
        // Keep the voice's order whatever was asked for first.
        queue.sort { (VoiceSetupRules.models.firstIndex(of: $0) ?? 0) < (VoiceSetupRules.models.firstIndex(of: $1) ?? 0) }
        guard driver == nil, !queue.isEmpty else { return }
        checkingSpace = true
        driver = Task { [weak self] in
            let free = await Task.detached(priority: .userInitiated) { Self.freeBytes() }.value
            guard let self else { return }
            self.checkingSpace = false
            guard VoiceSetupRules.hasRoom(available: free) else {
                VoiceAudio.log.error("voice setup: \((free ?? 0) / 1_000_000, privacy: .public) MB free, not started")
                for model in self.queue { VoiceModelDownload.of(model).stop(.noSpace) }
                self.queue = []
                self.driver = nil
                return
            }
            VoiceAudio.log.notice("voice setup: started, \(self.queue.map(\.rawValue).joined(separator: ", "), privacy: .public) of \(Self.downloadBytes / 1_000_000, privacy: .public) MB")
            let ticker = Task { [weak self] in await self?.tick() }
            while !self.queue.isEmpty {
                let download = VoiceModelDownload.of(self.queue.removeFirst())
                download.download()
                await download.finished()
                // The disk filled: the next would write onto it too
                // (review of 284ffe5f).
                if download.state == .failed(.noSpace) {
                    for model in self.queue { VoiceModelDownload.of(model).stop(.noSpace) }
                    self.queue = []
                }
            }
            ticker.cancel()
            self.secondsLeft = nil
            self.rate.reset()
            self.driver = nil
            VoiceAudio.log.notice("voice setup: ended, \(self.isReady ? "both ready" : "supertonic \(self.supertonicReady ? "ready" : "not ready"), nemotron \(self.nemotronReady ? "ready" : "not ready")", privacy: .public)")
        }
    }

    /// Once a second while the download runs: the bytes done read into the
    /// rate, and the time left from it. A wait for the network starts the
    /// rate over, so the time left isn't the wait's.
    private func tick() async {
        while !Task.isCancelled {
            if isUnderWay, case .downloading(let progress) = phase {
                rate.add(time: Date().timeIntervalSinceReferenceDate, bytes: progress.bytesDone)
                let setUps = VoiceSetupRules.models.filter {
                    let state = VoiceModelDownload.of($0).state
                    return state != .ready && state != .preparing
                }.count
                secondsLeft = VoiceSetupRules.secondsLeft(bytesLeft: progress.bytesTotal - progress.bytesDone,
                                                          bytesPerSecond: rate.bytesPerSecond, setUpsLeft: setUps)
            } else {
                rate.reset()
                secondsLeft = nil
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// What the data folder's volume has free for something the person
    /// asked for (purgeable space counted, as Finder does), or nil when it
    /// won't say. Off main: the system may work it out.
    nonisolated private static func freeBytes() -> Int64? {
        let folder = DataDirectory.file("voice-models").deletingLastPathComponent()
        let values = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
}

/// Whether the Mac is online, for a download waiting for the network
/// (`VoiceModelDownload`): the system's path monitor, on the main queue,
/// started the first time a download waits and kept from then on.
@available(macOS 26.0, *)
@MainActor
final class VoiceConnection {
    static let shared = VoiceConnection()

    private var monitor: NWPathMonitor?
    private(set) var isOnline = true

    /// Waits before the next try (`VoiceSetupRules.retryDelay`): offline,
    /// until the Mac is back online, read each second; online, a while.
    /// False when the task was cancelled meanwhile.
    func waitToRetry(attempt: Int) async -> Bool {
        watch()
        do {
            if let delay = VoiceSetupRules.retryDelay(attempt: attempt, online: isOnline) {
                try await Task.sleep(for: .seconds(delay))
            } else {
                while !isOnline { try await Task.sleep(for: .seconds(1)) }
                // A moment for the route to settle once it is back.
                try await Task.sleep(for: .seconds(1))
            }
            return true
        } catch {
            return false
        }
    }

    private func watch() {
        guard monitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            let online = path.status == .satisfied
            MainActor.assumeIsolated { self?.isOnline = online }
        }
        monitor.start(queue: .main)
        self.monitor = monitor
    }
}
