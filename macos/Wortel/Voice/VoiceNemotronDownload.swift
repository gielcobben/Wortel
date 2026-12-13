#if DEBUG
import Foundation
import Observation

/// Whether Nemotron's model is on this Mac, and getting it there, for the
/// Voice tab's Hearing section and the call (`VoiceRows`, `VoiceCall`). The
/// same shape as the speaking voice's (`VoiceSpeaking`): nothing is fetched
/// until the row's Download button asks, never by choosing it and never by
/// a call. Main thread; the download runs in a task and its progress comes
/// back to main.
@available(macOS 26.0, *)
@MainActor
@Observable
final class VoiceNemotron {
    static let shared = VoiceNemotron()

    /// The speaking voice's states, so one row shows both
    /// (`VoiceModelRow`).
    typealias State = VoiceSpeaking.State

    private(set) var state: State
    private var task: Task<Void, Never>?

    private init() {
        state = VoiceNemotronModel.isReady ? .ready
            : VoiceNemotronModel.isSlow ? .failed(VoiceModels.slowMessage) : .notDownloaded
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
        VoiceAudio.log.notice("nemotron: download started")
        let began = Date()
        task = Task { [weak self] in
            do {
                try await VoiceNemotronModel.download { fraction in
                    Task { @MainActor in
                        guard let self, case .downloading = self.state else { return }
                        self.state = .downloading(fraction)
                    }
                }
                self?.state = .preparing
                VoiceAudio.log.notice("nemotron: downloaded in \(Int(Date().timeIntervalSince(began)), privacy: .public) s, preparing")
                let preparing = Date()
                let checked = try await VoiceNemotronModel.prepare()
                VoiceAudio.log.notice("nemotron: ready, prepared in \(Int(Date().timeIntervalSince(preparing)), privacy: .public) s, checked in \(Int((checked * 1000).rounded()), privacy: .public) ms")
                self?.state = .ready
            } catch {
                VoiceAudio.log.error("nemotron: download stopped (\(VoiceNemotronModel.reason(error), privacy: .public))")
                self?.state = error is CancellationError || Task.isCancelled ? .notDownloaded : .failed(Self.failureMessage(error))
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
        let folder = VoiceNemotronModel.repositoryFolder
        if FileManager.default.fileExists(atPath: folder.path) {
            do {
                try FileManager.default.trashItem(at: folder, resultingItemURL: nil)
            } catch {
                VoiceAudio.log.error("nemotron: couldn't be put in the Trash")
                state = .failed("Its files couldn\u{2019}t be moved to the Trash.")
                return
            }
        }
        VoiceAudio.log.notice("nemotron: removed")
        state = .notDownloaded
    }

    private static func failureMessage(_ error: Error) -> String {
        // In the speaking row's words (`VoiceSpeaking`): one row, one voice.
        if case VoiceNemotronModel.Failure.slow = error { return VoiceModels.slowMessage }
        if error is URLError || VoiceNemotronModel.reason(error) == "download failed" {
            return "Check the connection, then try again."
        }
        return "It couldn\u{2019}t be set up on this Mac. Try again, or remove it."
    }
}
#endif
