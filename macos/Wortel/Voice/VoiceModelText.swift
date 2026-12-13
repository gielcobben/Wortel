import Foundation

/// The voice call's downloaded models as Settings tells them: their names,
/// their licences, what a model's row says in each state, and which are
/// listed under On this Mac. Foundation only, so every line is tested
/// (`VoiceModelTextTests`); the rows that draw it are `VoiceModelRow` and
/// `VoiceRows`, and the downloads themselves are `VoiceModelDownload` and
/// `VoiceSpeaking`.
///
/// A model's row always carries its name. The first one carried only its
/// state ("Downloaded") and a licence line, so the one name on it was
/// NVIDIA's.

/// Where a model's download is: the same five states for a recogniser's
/// and for the speaking voice's.
enum VoiceModelState: Equatable {
    case notDownloaded
    /// How far, 0 to 1, when known.
    case downloading(Double?)
    /// Down, and being loaded once so Core ML can compile it for this Mac.
    case preparing
    case ready
    /// Stopped, with why, to show. Trying again picks up where it was.
    case failed(String)

    /// Which of the five, without how far or why: what changes what is on
    /// disk.
    var phase: Int {
        switch self {
        case .notDownloaded: 0
        case .downloading: 1
        case .preparing: 2
        case .ready: 3
        case .failed: 4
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
}

enum VoiceModelText {
    // Why a download stopped, said on its row.

    /// Down, and too slow on this Mac to use when it was checked: it stays,
    /// and Try Again checks it again.
    static let tooSlow = "It runs too slowly on this Mac right now, which a nearly full disk can cause. Free some space, then try again."
    /// A download that stopped on the network: what came down stays.
    static let connection = "The download stopped. Check the connection, then try again."
    /// Down, and Core ML couldn't load it.
    static let setUp = "It couldn\u{2019}t be set up on this Mac. Try again, or move it to the Trash."
    /// Move to Trash, refused (`FileManager.trashItem`): the files are still
    /// there, so the one thing to offer is the Trash again.
    static let trashRefused = "Its files couldn\u{2019}t be moved to the Trash."

    /// A stopped row's buttons: the Trash, and trying again unless what
    /// failed was the Trash itself.
    private static func stoppedControls(_ why: String) -> [VoiceModelControl] {
        why == trashRefused ? [.moveToTrash] : [.moveToTrash, .tryAgain]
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
                          licenceLink: String) -> VoiceModelRowText? {
        let name = model.name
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
        case .preparing:
            return VoiceModelRowText(title: name, note: "Setting it up for this Mac.", controls: [.spinner])
        case .ready:
            return nil
        case .failed(let why):
            return VoiceModelRowText(title: name, note: why, controls: stoppedControls(why), isProblem: true)
        }
    }

    /// One model as On this Mac shows it, from what it takes on disk.
    struct Stored: Equatable {
        let model: VoiceModel
        let state: VoiceModelState
        /// Measured on disk, not the download's size.
        let bytes: Int64
        /// Chosen in Hearing or Speaking.
        let isChosen: Bool
    }

    /// The models On this Mac lists, in `VoiceModel`'s order: every one
    /// that is ready, chosen or not, and one that is not chosen with files
    /// left from a download that stopped. A chosen one on its way down, or
    /// stopped, is told under its picker instead, and one downloading or
    /// preparing is only ever told there. Empty, the group is absent.
    static func stored(_ models: [Stored]) -> [Stored] {
        models.filter { stored in
            switch stored.state {
            case .ready: return true
            case .downloading, .preparing: return false
            case .notDownloaded, .failed: return !stored.isChosen && stored.bytes > 0
            }
        }
    }

    /// The row On this Mac draws for one it lists.
    static func storedRow(_ stored: Stored, licenceLink: String) -> VoiceModelRowText {
        let name = stored.model.name
        let size = size(stored.bytes)
        switch stored.state {
        case .ready:
            return VoiceModelRowText(title: name,
                                     note: "\(stored.isChosen ? "In use" : "Not in use"). \(size).\n"
                                        + stored.model.licence(link: licenceLink),
                                     controls: [.moveToTrash])
        case .failed(let why):
            return VoiceModelRowText(title: name, note: why, controls: stoppedControls(why), isProblem: true)
        case .notDownloaded, .downloading, .preparing:
            return VoiceModelRowText(title: name, note: "Partly downloaded. \(size).", controls: [.moveToTrash])
        }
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
