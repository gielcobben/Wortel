import Foundation
import Observation

/// Whether a recogniser's model is on this Mac, and getting it there, for
/// the Voice tab's Hearing section and the call (`VoiceRows`, `VoiceCall`):
/// one for Nemotron's and one for Parakeet's. The same shape as the
/// speaking voice's (`VoiceSpeaking`): nothing is fetched until the row's
/// Download button asks, never by choosing it and never by a call. Main
/// thread; the download runs in a task and its progress comes back to main.
@available(macOS 26.0, *)
@MainActor
@Observable
final class VoiceModelDownload {
    static let nemotron = VoiceModelDownload(VoiceNemotronModel.self)
    static let parakeet = VoiceModelDownload(VoiceParakeetModel.self)

    /// The one for `kind`, if its model is downloaded.
    static func of(_ kind: VoiceRecogniserKind) -> VoiceModelDownload? {
        switch kind {
        case .speech, .dictation: nil
        case .nemotron: nemotron
        case .parakeet: parakeet
        }
    }

    /// The speaking voice's states, so one row shows both
    /// (`VoiceModelRow`).
    typealias State = VoiceSpeaking.State

    let model: any VoiceDownloadedModel.Type
    private(set) var state: State
    private var task: Task<Void, Never>?

    private init(_ model: any VoiceDownloadedModel.Type) {
        self.model = model
        state = model.isReady ? .ready : model.isSlow ? .failed(VoiceModels.slowMessage) : .notDownloaded
    }

    /// Fetch the model, then get it ready. Again after a failure, it goes
    /// on from where it stopped.
    func download() {
        guard task == nil else { return }
        switch state {
        case .notDownloaded, .failed: break
        case .downloading, .preparing, .ready: return
        }
        state = .downloading(nil)
        let model = self.model
        let name = model.logName
        VoiceAudio.log.notice("\(name, privacy: .public): download started")
        let began = Date()
        task = Task { [weak self] in
            do {
                try await model.download { fraction in
                    Task { @MainActor in
                        guard let self, case .downloading = self.state else { return }
                        self.state = .downloading(fraction)
                    }
                }
                self?.state = .preparing
                VoiceAudio.log.notice("\(name, privacy: .public): downloaded in \(Int(Date().timeIntervalSince(began)), privacy: .public) s, preparing")
                let preparing = Date()
                let checked = try await model.prepare()
                VoiceAudio.log.notice("\(name, privacy: .public): ready, prepared in \(Int(Date().timeIntervalSince(preparing)), privacy: .public) s, checked in \(Int((checked * 1000).rounded()), privacy: .public) ms")
                self?.state = .ready
            } catch {
                VoiceAudio.log.error("\(name, privacy: .public): download stopped (\(model.reason(error), privacy: .public))")
                self?.state = error is CancellationError || Task.isCancelled ? .notDownloaded
                    : .failed(Self.failureMessage(error, reason: model.reason(error)))
            }
            self?.task = nil
        }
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
                state = .failed(VoiceModels.trashMessage)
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

    /// In the speaking row's words (`VoiceSpeaking`): one row, one voice.
    private static func failureMessage(_ error: Error, reason: String) -> String {
        if reason == "too slow on this Mac" { return VoiceModels.slowMessage }
        if error is URLError || reason == "download failed" || reason == "network error" {
            return VoiceModels.connectionMessage
        }
        return VoiceModels.setUpMessage
    }
}
