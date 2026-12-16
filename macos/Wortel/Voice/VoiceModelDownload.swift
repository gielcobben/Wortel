import Foundation
import Observation

/// Whether a downloaded model is on this Mac, and getting it there: one
/// for each of the call's models, Nemotron's, Parakeet's and Supertonic
/// 3's, for Settings, the voice's setup (`VoiceSetup`) and the call.
/// Nothing is fetched until a Download button asks, never by choosing a
/// model and never by a call. A download stopped by the network waits and
/// goes on by itself (`VoiceModelState.waiting`). Main thread; the
/// download runs in a task and its progress comes back to main.
@available(macOS 26.0, *)
@MainActor
@Observable
final class VoiceModelDownload {
    static let nemotron = VoiceModelDownload(VoiceNemotronModel.self)
    static let parakeet = VoiceModelDownload(VoiceParakeetModel.self)
    static let supertonic = VoiceModelDownload(VoiceSupertonicModel.self)

    /// The one for `model`.
    static func of(_ model: VoiceModel) -> VoiceModelDownload {
        switch model {
        case .nemotron: nemotron
        case .parakeet: parakeet
        case .supertonic: supertonic
        }
    }

    typealias State = VoiceModelState

    let model: any VoiceDownloadedModel.Type
    private(set) var state: State
    private var task: Task<Void, Never>?
    /// How far the download under way has got, so a bar never goes back
    /// when a try begins again from what came down; and the waits for the
    /// network since it last got further.
    private var furthest: Double?
    private var waits = 0

    private init(_ model: any VoiceDownloadedModel.Type) {
        self.model = model
        state = model.isReady ? .ready : model.isSlow ? .failed(.tooSlow) : .notDownloaded
    }

    /// Fetch the model, then get it ready. Again after a failure, it goes
    /// on from where it stopped. Stopped by the network, it waits, then
    /// goes on: once the Mac is back online, or, online, after a while
    /// (`VoiceSetupRules.retryDelay`), until it gets there, fails for
    /// another reason, or is cancelled.
    func download() {
        guard task == nil else { return }
        switch state {
        case .notDownloaded, .failed: break
        case .downloading, .waiting, .preparing, .ready: return
        }
        state = .downloading(nil)
        furthest = nil
        waits = 0
        let model = self.model
        let name = model.logName
        VoiceAudio.log.notice("\(name, privacy: .public): download started")
        let began = Date()
        task = Task { [weak self] in
            while true {
                do {
                    try await model.download { fraction in
                        Task { @MainActor in
                            guard let self, case .downloading = self.state else { return }
                            if fraction > (self.furthest ?? -1) + 0.0001 {
                                self.furthest = fraction
                                self.waits = 0
                            }
                            self.state = .downloading(self.furthest)
                        }
                    }
                    self?.state = .preparing
                    VoiceAudio.log.notice("\(name, privacy: .public): downloaded in \(Int(Date().timeIntervalSince(began)), privacy: .public) s, preparing")
                    let preparing = Date()
                    let checked = try await model.prepare()
                    VoiceAudio.log.notice("\(name, privacy: .public): ready, prepared in \(Int(Date().timeIntervalSince(preparing)), privacy: .public) s, checked in \(Int((checked * 1000).rounded()), privacy: .public) ms")
                    self?.state = .ready
                    break
                } catch {
                    let reason = model.reason(error)
                    let outcome: VoiceSetupRules.Outcome = Task.isCancelled ? .stopped
                        : VoiceSetupRules.outcome(VoiceModels.signal(error, reason: reason))
                    guard let self else { return }
                    switch outcome {
                    case .stopped:
                        VoiceAudio.log.notice("\(name, privacy: .public): download cancelled")
                        self.state = .notDownloaded
                    case .failed(let why):
                        VoiceAudio.log.error("\(name, privacy: .public): download stopped (\(reason, privacy: .public))")
                        self.state = .failed(why)
                    case .waitForConnection:
                        self.waits += 1
                        self.state = .waiting(self.furthest)
                        VoiceAudio.log.notice("\(name, privacy: .public): download waits for the network (\(reason, privacy: .public), wait \(self.waits, privacy: .public))")
                        guard await VoiceConnection.shared.waitToRetry(attempt: self.waits), !Task.isCancelled else {
                            self.state = .notDownloaded
                            break
                        }
                        VoiceAudio.log.notice("\(name, privacy: .public): download goes on")
                        self.state = .downloading(self.furthest)
                        continue
                    }
                    break
                }
            }
            self?.task = nil
        }
    }

    /// Returns once the download under way, if any, has ended: ready,
    /// failed or cancelled. Waiting for the network is still under way.
    func finished() async {
        await task?.value
    }

    /// Settings' Try Again and the voice's setup when it couldn't start:
    /// stopped with `why` without fetching (no room, `VoiceSetup`).
    func stop(_ why: VoiceModelFailure) {
        guard task == nil, state != .ready else { return }
        state = .failed(why)
    }

    /// Stop a download under way. What came down stays, for the next try.
    func cancelDownload() {
        task?.cancel()
    }

    /// Put the model's files in the Trash: chosen by the person, and kept
    /// there rather than deleted, as everything Wortel removes for them.
    /// Calls then hear with the recogniser they would otherwise use.
    func remove() {
        task?.cancel()
        task = nil
        let folder = model.repositoryFolder
        if FileManager.default.fileExists(atPath: folder.path) {
            do {
                try FileManager.default.trashItem(at: folder, resultingItemURL: nil)
            } catch {
                VoiceAudio.log.error("\(self.model.logName, privacy: .public): couldn't be put in the Trash")
                state = .failed(.trashRefused)
                return
            }
        }
        VoiceAudio.log.notice("\(self.model.logName, privacy: .public): removed")
        state = .notDownloaded
    }

    /// Settings' pictures (`SettingsSnapshots`): a state shown without
    /// fetching anything.
    #if DEBUG
    func stageForSnapshot(_ state: State) {
        task?.cancel()
        task = nil
        self.state = state
    }
    #endif
}
