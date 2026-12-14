import Foundation
import Observation

/// What each of the call's downloaded models takes on this Mac, measured on
/// disk, for Settings ▸ Voice ▸ On this Mac (`VoiceRows`). Measured, not the
/// download's size: a download that stopped part way takes what came down,
/// and that is what Move to Trash gives back. Measured off main when the
/// page is shown and whenever a model's state changes; nothing runs while
/// Settings is closed.
@available(macOS 26.0, *)
@MainActor
@Observable
final class VoiceModelStorage {
    static let shared = VoiceModelStorage()

    /// Bytes on disk by model, 0 for none. Empty until first measured.
    private(set) var bytes: [VoiceModel: Int64] = [:]
    /// Settings' pictures set these by hand, and nothing measures over them.
    @ObservationIgnored private var staged = false
    @ObservationIgnored private var measuring: Task<Void, Never>?

    /// Measure again. One at a time: a second ask while one runs measures
    /// once more after it.
    func measure() {
        guard !staged else { return }
        let folders = Dictionary(uniqueKeysWithValues: VoiceModel.allCases.map { ($0, $0.folder) })
        let previous = measuring
        measuring = Task { [weak self] in
            await previous?.value
            let measured = await Task.detached(priority: .utility) {
                folders.mapValues(Self.allocatedSize)
            }.value
            self?.bytes = measured
        }
    }

    /// Gone to the Trash: nothing on disk, said at once rather than after
    /// the next measure, or its row would show what it took for a moment
    /// as what a stopped download left.
    func forget(_ model: VoiceModel) {
        guard !staged else { return }
        bytes[model] = 0
    }

    #if DEBUG
    func stageForSnapshot(_ bytes: [VoiceModel: Int64]) {
        staged = true
        measuring?.cancel()
        self.bytes = bytes
    }
    #endif

    /// Everything under `folder`, as the disk counts it; 0 when it isn't
    /// there.
    nonisolated private static func allocatedSize(_ folder: URL) -> Int64 {
        let keys: [URLResourceKey] = [.totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: keys) else { return 0 }
        var total: Int64 = 0
        for case let url as URL in walk {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else { continue }
            total += Int64(values.totalFileAllocatedSize ?? 0)
        }
        return total
    }
}

@available(macOS 26.0, *)
extension VoiceModel {
    /// What Move to Trash puts in the Trash, and so what is measured.
    var folder: URL {
        switch self {
        case .nemotron: VoiceNemotronModel.repositoryFolder
        case .parakeet: VoiceParakeetModel.repositoryFolder
        case .supertonic: VoiceSupertonicModel.folder
        }
    }

    /// What the download fetches, measured from the pinned commit's files.
    var downloadBytes: Int64 {
        switch self {
        case .nemotron: VoiceNemotronModel.downloadBytes
        case .parakeet: VoiceParakeetModel.downloadBytes
        case .supertonic: VoiceSupertonicModel.downloadBytes
        }
    }

    @MainActor var licenceLink: String {
        switch self {
        case .nemotron: VoiceNemotronModel.licence.absoluteString
        case .parakeet: VoiceParakeetModel.licence.absoluteString
        case .supertonic:
            VoiceSpeaking.engines.first { $0.id == VoiceSpeaking.supertonic }?.licenceLink?.absoluteString ?? ""
        }
    }

    /// Where it is, and its three actions. Main thread.
    @MainActor var state: VoiceModelState {
        switch self {
        case .nemotron: VoiceModelDownload.nemotron.state
        case .parakeet: VoiceModelDownload.parakeet.state
        case .supertonic: VoiceSpeaking.shared.supertonicState
        }
    }

    @MainActor func download() {
        switch self {
        case .nemotron: VoiceModelDownload.nemotron.download()
        case .parakeet: VoiceModelDownload.parakeet.download()
        case .supertonic: VoiceSpeaking.shared.download()
        }
    }

    @MainActor func cancelDownload() {
        switch self {
        case .nemotron: VoiceModelDownload.nemotron.cancelDownload()
        case .parakeet: VoiceModelDownload.parakeet.cancelDownload()
        case .supertonic: VoiceSpeaking.shared.cancelDownload()
        }
    }

    /// Into the Trash, never deleted: chosen by the person, and kept there
    /// as everything Wortel removes for them is.
    @MainActor func moveToTrash() {
        switch self {
        case .nemotron: VoiceModelDownload.nemotron.remove()
        case .parakeet: VoiceModelDownload.parakeet.remove()
        case .supertonic: VoiceSpeaking.shared.remove()
        }
        if state == .notDownloaded { VoiceModelStorage.shared.forget(self) }
    }

    /// The recogniser it is, for one that hears.
    var recogniser: VoiceRecogniserKind? {
        switch self {
        case .nemotron: .nemotron
        case .parakeet: .parakeet
        case .supertonic: nil
        }
    }

    static func of(_ kind: VoiceRecogniserKind) -> VoiceModel? {
        switch kind {
        case .speech, .dictation: nil
        case .nemotron: .nemotron
        case .parakeet: .parakeet
        }
    }
}
