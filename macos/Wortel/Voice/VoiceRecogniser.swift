import AVFAudio
import CoreMedia
import Foundation
import os
import Speech

/// One result of speech recognition, as the call's ears take it
/// (`VoiceListener.received`): a guess or a final, its text, and where it
/// lies in the call's fed audio, in seconds.
///
/// What the recognisers put in `start` and `end` differs, and the
/// listener's rules were written from the first's (`docs/voice-call.md`,
/// "Hearing"): a guess's `start` is where its stretch began (for Nemotron
/// and Parakeet, its first word); a guess's `end` is the audio fed so far
/// for `SpeechTranscriber`, and where its last word ends for
/// `DictationTranscriber` (0.1 to 0.2 s before), Nemotron and Parakeet.
struct VoiceRecognised: Sendable {
    let isFinal: Bool
    let text: String
    let start: Double
    let end: Double
}

/// Which recogniser hears a call: the one chosen in Settings (Voice,
/// Recogniser), or another when the session's language is one only it
/// hears, or the chosen one's model isn't ready (`VoiceRecognition.choose`).
enum VoiceRecogniserKind: String, CaseIterable, Sendable {
    /// `SpeechTranscriber`: Apple's newer model, quick and good with
    /// technical words, in about 45 languages, Dutch not among them.
    case speech
    /// `DictationTranscriber`: the Mac's dictation, in about 55 languages,
    /// Dutch among them; weaker on English technical words.
    case dictation
    /// NVIDIA's Nemotron-Labs-Unified-ASR 0.6B through FluidAudio
    /// (`NemotronRecogniser`): 25 European languages, Dutch among them, in
    /// one model of about 620 MB that is downloaded once, when it is
    /// chosen (`VoiceModelDownload`).
    case nemotron
    /// NVIDIA's Parakeet TDT 0.6B v3 through FluidAudio
    /// (`ParakeetRecogniser`): the same 25 languages, each heard as it is
    /// spoken whatever the call's language, in one model of about 480 MB,
    /// downloaded the same way.
    case parakeet

    /// For Settings and the card's menu.
    var name: String {
        switch self {
        case .speech: "Speech recognition"
        case .dictation: "Dictation"
        case .nemotron: "Nemotron"
        case .parakeet: "Parakeet"
        }
    }

    /// As it reads inside a sentence: "with speech recognition", "with
    /// Nemotron".
    var inSentence: String {
        isDownloaded ? name : name.lowercased()
    }

    /// A model of its own that Settings downloads (`VoiceModelDownload`),
    /// rather than one of Apple's, which the system fetches.
    var isDownloaded: Bool { self == .nemotron || self == .parakeet }

    /// `forget(before:)` ends its stretch there and starts afresh
    /// (Nemotron, Parakeet); Apple's do nothing, their stretches end on
    /// their own after a pause (`VoiceText.endsDroppedStretch`).
    var forgetEndsStretch: Bool { isDownloaded }

    /// Its model's files and checks, for one that is downloaded.
    @available(macOS 26.0, *)
    var model: (any VoiceDownloadedModel.Type)? {
        switch self {
        case .speech, .dictation: nil
        case .nemotron: VoiceNemotronModel.self
        case .parakeet: VoiceParakeetModel.self
        }
    }

    /// The languages its model knows, for one that is downloaded: the 25 on
    /// both of NVIDIA's model cards.
    var modelLanguages: [String] {
        switch self {
        case .speech, .dictation: []
        case .nemotron: VoiceText.nemotronLanguages
        case .parakeet: VoiceText.parakeetLanguages
        }
    }

    /// The languages it can hear on this Mac, installed or not. A
    /// downloaded one's whether its model is down or not.
    @available(macOS 26.0, *)
    func supportedLocales() async -> [Locale] {
        switch self {
        case .speech: await SpeechTranscriber.supportedLocales
        case .dictation: await DictationTranscriber.supportedLocales
        case .nemotron, .parakeet: modelLanguages.map(Locale.init(identifier:))
        }
    }

    /// The languages whose model is on this Mac now: no download first.
    /// A downloaded one's all of them once its model is ready, else none.
    @available(macOS 26.0, *)
    func installedLocales() async -> [Locale] {
        switch self {
        case .speech: await SpeechTranscriber.installedLocales
        case .dictation: await DictationTranscriber.installedLocales
        case .nemotron, .parakeet: model?.isReady == true ? await supportedLocales() : []
        }
    }

    /// The languages a call can hear with it now: Apple's fetch a missing
    /// language at a call's start, so all they hear; a downloaded one only
    /// once its model is ready, so a call never waits on its download.
    @available(macOS 26.0, *)
    func usableLocales() async -> [Locale] {
        isDownloaded ? await installedLocales() : await supportedLocales()
    }

    /// Whether a downloaded one's model has `locale`'s language, in any
    /// region.
    func hearsLanguage(of locale: Locale) -> Bool {
        VoiceText.nearestLocale(locale.identifier, in: modelLanguages, region: nil) != nil
    }
}

/// The audio thread's way into a recogniser (`VoiceListener`'s feeder):
/// buffers in the call's format, one after another, from where the fed
/// audio was when the first came (`base`). A recogniser made mid-call (a
/// change of language) hears from then on, and its own times, which start
/// at its first buffer, are moved by `base` into the call's.
///
/// Only `take` runs on the audio thread; `base` is read on main once the
/// first buffer has set it, under its lock.
///
/// A buffer of the same samples as `format` (rate, sample type, one
/// channel) is sent as it is, whatever else of its format differs: a mono
/// buffer is the same samples interleaved or not, and a converter on the
/// audio thread allocates there.
final class VoiceRecogniserInput: @unchecked Sendable {
    private let send: (AVAudioPCMBuffer) -> Void
    private let format: AVAudioFormat
    private var converter: AVAudioConverter?
    private let baseLock = OSAllocatedUnfairLock<Double?>(initialState: nil)

    /// `format` is what `send` must be given; a buffer in another is
    /// converted first.
    init(format: AVAudioFormat, send: @escaping (AVAudioPCMBuffer) -> Void) {
        self.format = format
        self.send = send
    }

    /// Where in the call's fed audio this recogniser's first buffer began:
    /// 0 for one made before the call's audio started. Nil until then.
    var base: Double? { baseLock.withLock { $0 } }

    /// Audio thread. `fedStart` is where `buffer` begins in the call's fed
    /// audio: the first one sets `base`.
    func take(_ buffer: AVAudioPCMBuffer, fedStart: Double) {
        baseLock.withLock { if $0 == nil { $0 = fedStart } }
        if buffer.format == format || Self.sameSamples(buffer.format, format) {
            send(buffer)
            return
        }
        // Only a recogniser made mid-call whose format isn't the call's
        // (none today: both of Apple's take 16 kHz mono Int16 here).
        if converter == nil || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: format)
        }
        guard let converter else { return }
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 512
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
        var given = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if given {
                status.pointee = .noDataNow
                return nil
            }
            given = true
            status.pointee = .haveData
            return buffer
        }
        if error == nil, output.frameLength > 0 { send(output) }
    }

    static func sameSamples(_ a: AVAudioFormat, _ b: AVAudioFormat) -> Bool {
        a.channelCount == 1 && b.channelCount == 1 && a.sampleRate == b.sampleRate && a.commonFormat == b.commonFormat
            && a.commonFormat != .otherFormat
    }
}

/// What a downloaded recogniser is fed (Nemotron's, Parakeet's): the
/// samples come in on the microphone's thread and wait here, as floats,
/// until the recogniser's loop takes them on main. Made with room for a few
/// seconds, so the audio thread seldom grows it; a take swaps it with
/// the loop's own array, emptied first, so nothing is made or freed
/// under the lock the audio thread takes. (Until 2026-12-12 a take
/// copied it out and emptied it in place, which, the copy still
/// holding it, made a new 256 KB array under the lock 40 times a
/// second.)
final class VoiceSampleFeed: @unchecked Sendable {
    static let rate = 16_000.0
    /// What it is fed: what Apple's recognisers take, so the call's feeder,
    /// Smart Turn and a recording are as they always were, and a change of
    /// recogniser mid-call needs no converter (`VoiceRecogniserInput`).
    static let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: 1, interleaved: false)!

    private struct Held {
        var samples: [Float] = []
        var closed = false
    }
    private let held: OSAllocatedUnfairLock<Held>

    init() {
        var start = Held()
        start.samples.reserveCapacity(Int(Self.rate) * 4)
        held = OSAllocatedUnfairLock(initialState: start)
    }

    /// Audio thread: a buffer of 16-bit or float samples, one channel.
    func add(_ buffer: AVAudioPCMBuffer) {
        let count = Int(buffer.frameLength)
        guard count > 0 else { return }
        nonisolated(unsafe) let ints = buffer.int16ChannelData
        nonisolated(unsafe) let floats = buffer.floatChannelData
        held.withLock { held in
            guard !held.closed else { return }
            if let ints {
                for index in 0..<count { held.samples.append(Float(ints[0][index]) / 32768) }
            } else if let floats {
                held.samples.append(contentsOf: UnsafeBufferPointer(start: floats[0], count: count))
            }
        }
    }

    /// Main: how many samples are waiting for the next take.
    var waiting: Double { Double(held.withLock { $0.samples.count }) }

    /// Main: everything added since the last take, into `samples`,
    /// whose earlier contents go and whose room the feed takes over.
    func take(into samples: inout [Float]) {
        samples.removeAll(keepingCapacity: true)
        if samples.capacity == 0 { samples.reserveCapacity(Int(Self.rate) * 4) }
        // Unchecked: the closure swaps in an array of main's, which it
        // never keeps, and doesn't escape.
        held.withLockUnchecked { swap(&$0.samples, &samples) }
    }

    func close() {
        held.withLock { $0.closed = true; $0.samples = [] }
    }
}

/// Whether a downloaded recogniser keeps up with a call (Nemotron's,
/// Parakeet's): after each step it says how much audio is waiting in its
/// feed, and it has fallen behind once more than `VoiceText.behindLag` has
/// waited at every step for `VoiceText.behindFor` (`VoiceText.LagWatch`):
/// what the person feels as late words. Then it ends with
/// `VoiceRecognition.fellBehind`, and the call hears with another
/// (`VoiceCall.hearingEnded`). Its time over the audio's is kept for the
/// stop line only: a model at half of it, or more, keeps up.
@available(macOS 26.0, *)
struct VoiceKeepUp {
    /// Fixed words for the log: "nemotron", "parakeet".
    let name: String
    private var watch = VoiceText.LagWatch()
    /// The audio waiting after each step, in seconds.
    private(set) var lags: [Double] = []
    private var worked: (took: Double, heard: Double) = (0, 0)

    init(name: String) {
        self.name = name
    }

    mutating func heard(_ seconds: Double) { worked.heard += seconds }
    mutating func took(_ seconds: Double) { worked.took += seconds }

    /// After a step, with `waiting` seconds of audio in the feed: true once
    /// it has fallen behind.
    mutating func fellBehind(waiting: Double) -> Bool {
        lags.append(waiting)
        guard watch.note(lag: waiting, at: Date().timeIntervalSinceReferenceDate) else { return false }
        let name = self.name
        VoiceAudio.log.notice("\(name, privacy: .public): \(VoiceListener.ms(waiting), privacy: .public) of audio waiting at every step for \(Int(VoiceText.behindFor), privacy: .public) s")
        return true
    }

    /// Its time over the audio's, as a percentage.
    var percent: Double { worked.heard > 0 ? worked.took / worked.heard * 100 : 0 }
}

/// What the call's ears need of a speech recogniser (`VoiceListener`):
/// prepare it for a language, feed it the call's audio, ask it to finish
/// what it has through a point (the turn's end waits on that: `catchUp`),
/// hear its results, and stop it. Times in and out are the call's fed
/// audio's, in seconds.
///
/// Two of Apple's, through one class (`AppleRecogniser`), and NVIDIA's
/// Nemotron (`NemotronRecogniser`) and Parakeet (`ParakeetRecogniser`), made
/// by `VoiceRecognition.make` and chosen by `VoiceRecognition.choose`.
@available(macOS 26.0, *)
@MainActor
protocol VoiceRecogniser: AnyObject {
    var kind: VoiceRecogniserKind { get }
    /// Each result as it comes, on main.
    var onResult: ((VoiceRecognised) -> Void)? { get set }
    /// It stopped hearing on its own (its results ended with an error, its
    /// model failed): fixed words for why, for the log. Called at most
    /// once, on main, and never after `stop()`; it is stopped by then, so
    /// a `finalize` throws. The listener tells the call, which starts
    /// hearing again (`VoiceCall.hearingEnded`).
    var onEnded: ((String) -> Void)? { get set }
    /// Why it ended on its own, once it has (`onEnded`'s words), else nil.
    /// One made ready beside the call and still waiting to take over
    /// (`VoiceListener.prepareNext`) has nobody to tell; the listener
    /// reads this instead and never hands the call to one that ended
    /// (`VoiceListener.take`).
    var endedOnItsOwn: String? { get }
    /// Whether a `finalize` returns only once its finals have reached
    /// `onResult` (Nemotron's and Parakeet's, made on main before it
    /// returns), so the
    /// turn needn't wait for late ones (`VoiceText.finalizeGrace`).
    /// Apple's publish theirs by another way.
    var finalsBeforeReturn: Bool { get }
    /// Ready to hear `locale`, with `hints` (names it may otherwise
    /// mishear). Its model is fetched first if it isn't on this Mac,
    /// `downloading` called just before. Returns the language it hears
    /// (the nearest it has) and the format it is to be fed (`input`).
    func prepare(locale: Locale, hints: [String], downloading: @escaping () -> Void) async throws -> (locale: Locale, format: AVAudioFormat)
    /// Fed on the audio thread, once `prepare` has returned.
    var input: VoiceRecogniserInput? { get }
    /// Returns once everything through `seconds` of the fed audio has been
    /// heard and its finals handed to `onResult`'s way (they may reach
    /// main after the return). Throws once the recogniser has stopped.
    func finalize(through seconds: Double) async throws
    /// Nothing before `seconds` of the fed audio is to be heard any more
    /// (`VoiceListener.forgetHeard`: a mute, a pause, or back from one).
    /// Apple's do nothing here: their stretches end on their own, and the
    /// listener drops what begins before it (`VoiceText.heardBefore`).
    /// Nemotron's and Parakeet's would run on across it, so they start
    /// afresh there.
    func forget(before seconds: Double)
    /// No more audio and no more results. A `finalize` still out returns
    /// or throws on its own.
    func stop()
}

/// Apple's two recognisers, through `SpeechAnalyzer`: `SpeechTranscriber`
/// as the call has always used it, or `DictationTranscriber`.
@available(macOS 26.0, *)
@MainActor
final class AppleRecogniser: VoiceRecogniser {
    let kind: VoiceRecogniserKind
    var onResult: ((VoiceRecognised) -> Void)?
    var onEnded: ((String) -> Void)?
    private(set) var endedOnItsOwn: String?
    let finalsBeforeReturn = false
    private(set) var input: VoiceRecogniserInput?
    private var stopped = false
    private var analyzer: SpeechAnalyzer?
    private var inputs: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var rate: Double = 16_000

    init(kind: VoiceRecogniserKind) {
        self.kind = kind
    }

    func prepare(locale: Locale, hints: [String], downloading: @escaping () -> Void) async throws -> (locale: Locale, format: AVAudioFormat) {
        // Mid-call, a fall back from Nemotron is where the permission is
        // asked first (`VoiceRecognition.speechAuthorized`).
        guard await VoiceRecognition.speechAuthorized() else { throw VoiceCallError(VoiceRecognition.notAuthorized) }
        let module: any SpeechModule
        let supported: Locale
        switch kind {
        case .speech:
            supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) ?? Locale(identifier: "en-US")
            module = SpeechTranscriber(locale: supported, transcriptionOptions: [],
                                       reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        case .nemotron, .parakeet:
            throw VoiceCallError("\(kind.name) isn't one of Apple's recognisers.")
        case .dictation:
            supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) ?? Locale(identifier: "en-US")
            module = DictationTranscriber(locale: supported, contentHints: [], transcriptionOptions: Self.dictationTranscription,
                                          reportingOptions: [.volatileResults, .frequentFinalization],
                                          attributeOptions: [.audioTimeRange])
        }
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            downloading()
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else {
            throw VoiceCallError("Speech recognition has no audio format for \(supported.identifier). Pick another language in Settings, Voice, then call again.")
        }
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        let context = AnalysisContext()
        context.contextualStrings[.general] = hints
        analyzer = SpeechAnalyzer(inputSequence: stream, modules: [module], analysisContext: context)
        inputs = continuation
        rate = format.sampleRate
        input = VoiceRecogniserInput(format: format) { buffer in
            continuation.yield(AnalyzerInput(buffer: buffer))
        }
        resultsTask = Task { [weak self] in
            do {
                switch module {
                case let transcriber as SpeechTranscriber:
                    for try await result in transcriber.results { self?.deliver(result.isFinal, result.text, result.range) }
                case let transcriber as DictationTranscriber:
                    for try await result in transcriber.results { self?.deliver(result.isFinal, result.text, result.range) }
                default:
                    break
                }
                // The results ran out with no stop of ours: nothing more
                // is heard from it.
                if !Task.isCancelled { self?.end("results ended") }
            } catch is CancellationError {
            } catch {
                // Recognition ended on its own: the call hears nothing more
                // from it, and is told (`onEnded`). The error's domain and
                // code say which, with no words in them.
                let error = error as NSError
                if !Task.isCancelled {
                    VoiceAudio.log.error("recognition: ended with an error (\(error.domain, privacy: .public) \(error.code, privacy: .public))")
                    self?.end("results failed")
                }
            }
        }
        return (supported, format)
    }

    /// Dictation's transcription options. `.punctuation`: without it there
    /// is none at all, and the listener's few readings of punctuation (a
    /// comma at a turn's end, a comma or question mark after the name)
    /// would have nothing to read; with it, it is erratic.
    static let dictationTranscription: Set<DictationTranscriber.TranscriptionOption> = [.punctuation]

    /// A result in the call's time: its own, which starts at its first
    /// buffer, moved by where that was in the fed audio (`input.base`).
    private func deliver(_ isFinal: Bool, _ text: AttributedString, _ range: CMTimeRange) {
        let base = input?.base ?? 0
        var words = String(text.characters)
        if kind == .dictation {
            // Dictation hands a sentence's full stop or question mark over
            // at the start of the next stretch ("? What is in"), or alone
            // as a final of no length ("?" at 8.16 to 8.16), measured
            // 2026-12-12. Alone it would close the stretch open after it
            // (`VoiceText.Heard`), and in front it is a stray mark in the
            // turn: so a result with no word is dropped, and marks before
            // its first word are taken off. Its range is kept.
            guard words.contains(where: { $0.isLetter || $0.isNumber }) else { return }
            words = String(words.drop { !($0.isLetter || $0.isNumber) })
        }
        onResult?(VoiceRecognised(isFinal: isFinal, text: words,
                                  start: range.start.seconds + base, end: range.end.seconds + base))
    }

    func finalize(through seconds: Double) async throws {
        guard let analyzer else { throw VoiceCallError("Speech recognition has stopped.") }
        // Nothing fed to it yet: nothing to finish (and a base of 0 would
        // ask for the call's whole age of audio it never had).
        guard let base = input?.base else { return }
        // Whole frames, rounded down, so never past what was fed.
        let time = CMTime(value: CMTimeValue(((seconds - base) * rate).rounded(.down)), timescale: CMTimeScale(rate))
        try await analyzer.finalize(through: time)
    }

    func forget(before seconds: Double) {}

    /// Ended on its own: stopped, then said, once.
    private func end(_ why: String) {
        guard !stopped else { return }
        endedOnItsOwn = why
        stop()
        onEnded?(why)
    }

    func stop() {
        stopped = true
        inputs?.finish()
        resultsTask?.cancel()
        let analyzer = self.analyzer
        Task { await analyzer?.cancelAndFinishNow() }
        self.analyzer = nil
    }
}

/// Which recogniser hears a call, and in what language.
@available(macOS 26.0, *)
enum VoiceRecognition {
    /// The recogniser for `locale`: the one chosen in Settings when it
    /// hears the language, else the first of speech recognition, dictation,
    /// Nemotron and Parakeet that does (`VoiceText.recogniser`). A
    /// downloaded one hears nothing here until its model is ready
    /// (`usableLocales`), so a call with it chosen and not downloaded hears
    /// with the one it would otherwise use. So a session in Dutch is heard
    /// by dictation, Nemotron or Parakeet whatever Settings says, and nobody
    /// has to know which recogniser has which language. `without` leaves
    /// some out.
    static func choose(for locale: Locale, preferred: VoiceRecogniserKind,
                       without: Set<VoiceRecogniserKind> = []) async -> VoiceRecogniserKind {
        let kinds = VoiceRecogniserKind.allCases
        var lists: [[String]] = []
        for kind in kinds { lists.append(without.contains(kind) ? [] : await kind.usableLocales().map(\.identifier)) }
        let index = VoiceText.recogniser(for: locale.identifier, preferred: kinds.firstIndex(of: preferred) ?? 0, supported: lists)
        return kinds[index]
    }

    /// Apple's Speech Recognition permission, asked the first time one of
    /// Apple's recognisers is to hear a call: at a call's start when it
    /// hears with one, or when a call on Nemotron has to fall back to one.
    /// A call on Nemotron alone never asks.
    @MainActor
    static func speechAuthorized() async -> Bool {
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: return true
        case .denied, .restricted: return false
        case .notDetermined: break
        @unknown default: break
        }
        let status = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        return status == .authorized
    }

    static let notAuthorized = "Wortel may not use speech recognition. Allow it in System Settings, Privacy & Security, Speech Recognition."

    /// A recogniser of `kind`, not yet prepared.
    @MainActor
    static func make(_ kind: VoiceRecogniserKind) -> VoiceRecogniser {
        switch kind {
        case .speech, .dictation: AppleRecogniser(kind: kind)
        case .nemotron: NemotronRecogniser()
        case .parakeet: ParakeetRecogniser()
        }
    }

    /// A downloaded recogniser's `onEnded` words when it couldn't keep up
    /// (`VoiceKeepUp`): the call hears with another for the rest of it.
    static let fellBehind = "fell behind"

    /// Each recogniser's languages on this Mac now, for the card's menu.
    static func installed() async -> [[String]] {
        var lists: [[String]] = []
        for kind in VoiceRecogniserKind.allCases { lists.append(await kind.installedLocales().map(\.identifier)) }
        return lists
    }

    /// A language's name in English, for the mind's note ("Dutch").
    static func englishName(_ identifier: String) -> String {
        Locale(identifier: "en").localizedString(forLanguageCode: VoiceText.languageCode(identifier)) ?? identifier
    }

    /// A language's name as the Mac names it, for the card and its menu
    /// ("Dutch (Netherlands)").
    static func name(_ identifier: String) -> String {
        Locale.current.localizedString(forIdentifier: identifier) ?? identifier
    }

    /// Without its region ("Dutch"), for the card's one line, which a
    /// region made too long to read whole.
    static func shortName(_ identifier: String) -> String {
        Locale.current.localizedString(forLanguageCode: VoiceText.languageCode(identifier)) ?? name(identifier)
    }
}
