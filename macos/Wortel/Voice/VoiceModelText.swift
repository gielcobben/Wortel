import Foundation

/// The voice call's downloaded models as Settings tells them: their names,
/// their licences, what a model's row says in each state under its picker
/// on the Voice page, and in the list on Speech Models. Foundation only, so every line is tested
/// (`VoiceModelTextTests`); the rows that draw it are `VoiceModelRow` and
/// `VoiceRows`, and the downloads themselves are `VoiceModelDownload` and
/// `VoiceSpeaking`.
///
/// A model's row always carries its name. The first one carried only its
/// state ("Downloaded") and a licence line, so the one name on it was
/// NVIDIA's.

/// Where a model's download is: the same states for a recogniser's and
/// for the speaking voice's.
enum VoiceModelState: Equatable {
    case notDownloaded
    /// How far, 0 to 1, when known.
    case downloading(Double?)
    /// Stopped on the network, how far it had got: it goes on by itself,
    /// from what came down, once the Mac is back online
    /// (`VoiceSetupRules.retryDelay`).
    case waiting(Double?)
    /// Down, and being loaded once so Core ML can compile it for this Mac.
    case preparing
    case ready
    /// Stopped, with why. Trying again picks up where it was.
    case failed(VoiceModelFailure)

    /// Which of them, without how far or why: what changes what is on
    /// disk.
    var phase: Int {
        switch self {
        case .notDownloaded: 0
        case .downloading: 1
        case .preparing: 2
        case .ready: 3
        case .failed: 4
        case .waiting: 5
        }
    }

    var isWaiting: Bool {
        if case .waiting = self { true } else { false }
    }

    /// Fetching, waiting to go on, or being set up: not to be started again.
    var isUnderWay: Bool {
        switch self {
        case .downloading, .waiting, .preparing: true
        case .notDownloaded, .ready, .failed: false
        }
    }
}

/// Why a model's download stopped, a small closed set: each has its line
/// on the model's row (`message`), and the voice's setup tells them apart
/// (`VoiceSetupPhase.failed`). A lost connection is not one of them: the
/// download waits and goes on by itself (`VoiceModelState.waiting`).
enum VoiceModelFailure: Equatable {
    /// Less than `VoiceSetupRules.neededFreeBytes` free before it started,
    /// or the disk filled while it came down.
    case noSpace
    /// Hugging Face no longer has the pinned files: a 404 or 410 for a
    /// file, or the listing of a revision that is gone.
    case filesGone
    /// Down, and too slow on this Mac when it was checked.
    case tooSlow
    /// Down, and Core ML couldn't load it, or anything else.
    case setUp
    /// Move to Trash, refused: the files are still there.
    case trashRefused
    /// Online, and Hugging Face didn't send it, again and again, or sent
    /// a file wrong twice (`VoiceSetupRules.givesUp`).
    case unreachable

    var message: String {
        switch self {
        case .noSpace: VoiceModelText.noSpace
        case .filesGone: VoiceModelText.filesGone
        case .tooSlow: VoiceModelText.tooSlow
        case .setUp: VoiceModelText.setUp
        case .trashRefused: VoiceModelText.trashRefused
        case .unreachable: VoiceModelText.unreachable
        }
    }
}

/// A model the call downloads: two recognisers and a voice.
enum VoiceModel: String, CaseIterable {
    case nemotron
    case parakeet
    case supertonic

    var name: String {
        switch self {
        case .nemotron: "Nemotron"
        case .parakeet: "Parakeet"
        case .supertonic: "Supertonic 3"
        }
    }

    /// One sentence on its licence, the word "licence" a link to it.
    /// Nemotron's allows any use; Parakeet's (CC BY 4.0) any use that
    /// credits NVIDIA, which THIRD-PARTY-NOTICES.md does; Supertonic's
    /// (OpenRAIL-M) rules some out, which the person agrees to by
    /// downloading it.
    func licence(link: String) -> String {
        switch self {
        case .nemotron: "NVIDIA\u{2019}s [licence](\(link)) allows any use."
        case .parakeet: "NVIDIA\u{2019}s [licence](\(link)) allows any use, with credit."
        case .supertonic: "Its [licence](\(link)) rules out some uses."
        }
    }
}

/// A button or a sign of progress on a model's row, in the order drawn.
enum VoiceModelControl: Equatable {
    case download
    case cancel
    /// A bar, at how far.
    case progress(Double)
    /// The system's small spinner: a step with no count.
    case spinner
    case tryAgain
    case moveToTrash

    /// The button's words: title case, as macOS's buttons are, and Trash
    /// named, as a destructive item says where the thing goes
    /// (`docs/voice.md`).
    var title: String? {
        switch self {
        case .download: "Download"
        case .cancel: "Cancel"
        case .tryAgain: "Try Again"
        case .moveToTrash: "Move to Trash"
        case .progress, .spinner: nil
        }
    }
}

/// What a model's row shows: its name, one to three short lines under it,
/// and its controls.
struct VoiceModelRowText: Equatable {
    let title: String
    /// Markdown: the licence's link.
    let note: String
    let controls: [VoiceModelControl]
    /// The note is a failure's reason, in the label colour.
    var isProblem = false
    /// Its state at a glance, on a tag beside the name in the Speech Models
    /// list ("In use", "Downloaded", …): read down the names, not row by
    /// row. Nil under a picker, where the picker says it is chosen.
    var tag: String? = nil
}

enum VoiceModelText {
    // Why a download stopped, said on its row.

    /// Down, and too slow on this Mac to use when it was checked: it stays,
    /// and Try Again checks it again.
    static let tooSlow = "It runs too slowly on this Mac right now, which a nearly full disk can cause. Free some space, then try again."
    /// A download waiting for the network: what came down stays, and it
    /// goes on by itself.
    static let waiting = "The download paused: no connection. It continues when you\u{2019}re back online."
    /// An Intel Mac (`VoiceSetupRules.isOffered`): not offered, as it would
    /// come down only to be found too slow.
    static let needsAppleSilicon = "It needs a Mac with Apple silicon."
    /// Not started, or stopped, for want of room (`VoiceSetupRules.neededFreeBytes`).
    static let noSpace = "There isn\u{2019}t enough free space. Free at least 5 GB, then try again."
    /// Online, and the files wouldn't come down (`VoiceModelFailure.unreachable`).
    static let unreachable = "It couldn\u{2019}t be downloaded: Hugging Face didn\u{2019}t send its files. Try again later."
    /// The pinned files are gone from Hugging Face.
    static let filesGone = "It can\u{2019}t be downloaded right now: its files aren\u{2019}t on Hugging Face any more."
    /// Down, and Core ML couldn't load it.
    static let setUp = "It couldn\u{2019}t be set up on this Mac. Try again, or move it to the Trash."
    /// Move to Trash, refused (`FileManager.trashItem`): the files are still
    /// there, so the one thing to offer is the Trash again.
    static let trashRefused = "Its files couldn\u{2019}t be moved to the Trash."

    /// A stopped row's buttons: the Trash, and trying again unless what
    /// failed was the Trash itself.
    private static func stoppedControls(_ why: VoiceModelFailure) -> [VoiceModelControl] {
        why == .trashRefused ? [.moveToTrash] : [.moveToTrash, .tryAgain]
    }

    /// A waiting row's controls: the bar where it stopped, if it had a
    /// count, and Cancel.
    private static func waitingControls(_ done: Double?) -> [VoiceModelControl] {
        done.map { [.progress(min(max($0, 0), 1)), .cancel] } ?? [.cancel]
    }

    /// "620.9 MB", as Finder counts.
    /// In whole megabytes, always: a download's size, how far it has got
    /// and what it takes on disk are then one number read three ways, and
    /// never "620.9 MB" in one row and "621 MB" in the next, as the system's
    /// formatter gives depending on the digits.
    static func size(_ bytes: Int64) -> String {
        "\(Int((Double(max(bytes, 0)) / 1_000_000).rounded()).formatted()) MB"
    }

    /// The row under the picker that chose `model`, while it is not here
    /// yet: what it costs and its licence, then how far, then setting it
    /// up, or why it stopped. Nil once it is ready: from then on it is under
    /// On this Mac, and the picker's line says nothing more about it.
    static func chosenRow(_ model: VoiceModel, state: VoiceModelState, downloadBytes: Int64,
                          licenceLink: String, runsHere: Bool = true) -> VoiceModelRowText? {
        let name = model.name
        if !runsHere, state != .ready { return VoiceModelRowText(title: name, note: needsAppleSilicon, controls: []) }
        switch state {
        case .notDownloaded:
            return VoiceModelRowText(title: name,
                                     note: "\(size(downloadBytes)) to download. " + model.licence(link: licenceLink),
                                     controls: [.download])
        case .downloading(nil):
            return VoiceModelRowText(title: name, note: "Starting the download.", controls: [.spinner, .cancel])
        case .downloading(let done?):
            let done = min(max(done, 0), 1)
            return VoiceModelRowText(title: name,
                                     note: "\(size(Int64(done * Double(downloadBytes)))) of \(size(downloadBytes)).",
                                     controls: [.progress(done), .cancel])
        case .waiting(let done):
            return VoiceModelRowText(title: name, note: waiting, controls: waitingControls(done))
        case .preparing:
            return VoiceModelRowText(title: name, note: "Setting it up for this Mac.", controls: [.spinner])
        case .ready:
            return nil
        case .failed(let why):
            return VoiceModelRowText(title: name, note: why.message, controls: stoppedControls(why), isProblem: true)
        }
    }

    /// One model as Settings ▸ Speech Models lists it: where its download
    /// is, what it takes on disk, and whether a call uses it.
    struct Listed: Equatable {
        let model: VoiceModel
        let state: VoiceModelState
        /// Measured on disk, not the download's size: what a stopped
        /// download left, or the whole model once it is here.
        let bytes: Int64
        /// The whole download, for one not here yet.
        let downloadBytes: Int64
        /// Chosen in Voice ▸ Hearing or Speaking.
        let isChosen: Bool
        /// This Mac can run the models (`VoiceSetupRules.isOffered`).
        var runsHere = true
    }

    /// A model's state at a glance, the word on its tag. In use is a model
    /// that is here and chosen: one chosen and not here yet is not used by
    /// any call, so it is Not downloaded, with a line saying it is chosen.
    enum Standing: Equatable {
        case inUse
        case downloaded
        case notDownloaded
        case downloading
        case paused
        case settingUp
        case stopped

        var label: String {
            switch self {
            case .inUse: "In use"
            case .downloaded: "Downloaded"
            case .notDownloaded: "Not downloaded"
            case .downloading: "Downloading"
            case .paused: "Paused"
            case .settingUp: "Setting up"
            case .stopped: "Stopped"
            }
        }
    }

    static func standing(_ listed: Listed) -> Standing {
        switch listed.state {
        case .ready: listed.isChosen ? .inUse : .downloaded
        case .notDownloaded: .notDownloaded
        case .downloading: .downloading
        case .waiting: .paused
        case .preparing: .settingUp
        case .failed: .stopped
        }
    }

    /// What it is for, said first on its line.
    static func purpose(_ model: VoiceModel) -> String {
        model == .supertonic ? "For speaking." : "For hearing."
    }

    /// The row Speech Models draws for a model, in every state: its name
    /// and its tag, what it is for, then its size, how far, or why it
    /// stopped, and the buttons that fit. Every model Wortel can download
    /// is listed, here or not, so the list is where they are managed.
    static func listRow(_ listed: Listed, licenceLink: String) -> VoiceModelRowText {
        let model = listed.model
        let name = model.name
        let tag = standing(listed).label
        let purpose = purpose(model)
        let licence = model.licence(link: licenceLink)
        if !listed.runsHere, listed.state != .ready {
            return VoiceModelRowText(title: name, note: "\(purpose) \(needsAppleSilicon)",
                                     controls: listed.bytes > 0 ? [.moveToTrash] : [], tag: Standing.notDownloaded.label)
        }
        switch listed.state {
        case .ready:
            return VoiceModelRowText(title: name, note: "\(purpose) \(size(listed.bytes)) on this Mac. " + licence,
                                     controls: [.moveToTrash], tag: tag)
        case .notDownloaded:
            let chosen = listed.isChosen ? " Chosen, and used once it is here." : ""
            guard listed.bytes > 0 else {
                return VoiceModelRowText(title: name,
                                         note: "\(purpose) \(size(listed.downloadBytes)) to download.\(chosen) " + licence,
                                         controls: [.download], tag: tag)
            }
            // What a download that stopped left: Download picks up from
            // it, and one not chosen can go to the Trash.
            return VoiceModelRowText(title: name,
                                     note: "\(purpose) \(size(listed.bytes)) of \(size(listed.downloadBytes)) came down.\(chosen)",
                                     controls: listed.isChosen ? [.download] : [.moveToTrash, .download], tag: tag)
        case .downloading(nil):
            return VoiceModelRowText(title: name, note: "\(purpose) Starting the download.",
                                     controls: [.spinner, .cancel], tag: tag)
        case .downloading(let done?):
            let done = min(max(done, 0), 1)
            return VoiceModelRowText(title: name,
                                     note: "\(purpose) \(size(Int64(done * Double(listed.downloadBytes)))) of \(size(listed.downloadBytes)).",
                                     controls: [.progress(done), .cancel], tag: tag)
        case .waiting(let done):
            return VoiceModelRowText(title: name, note: "\(purpose) \(waiting)", controls: waitingControls(done), tag: tag)
        case .preparing:
            return VoiceModelRowText(title: name, note: "\(purpose) Setting it up for this Mac.",
                                     controls: [.spinner], tag: tag)
        case .failed(let why):
            return VoiceModelRowText(title: name, note: why.message, controls: stoppedControls(why), isProblem: true,
                                     tag: tag)
        }
    }

    /// What the models take on this Mac together, measured.
    static func total(_ listed: [Listed]) -> Int64 {
        listed.reduce(0) { $0 + max($1.bytes, 0) }
    }

    /// What the picker's line adds while the model it chose isn't here:
    /// what a call uses instead. `instead` is said inside the sentence
    /// ("speech recognition", "Apple\u{2019}s voice").
    static func untilHere(hears instead: String) -> String {
        "Until it is here, calls hear with \(instead)."
    }

    static func untilHere(speaks instead: String) -> String {
        "Until it is here, calls speak with \(instead)."
    }
}
