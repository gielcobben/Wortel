#if DEBUG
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
/// "Hearing"): a guess's `start` is where its stretch began for all three
/// (for Nemotron, its first word); a guess's `end` is the audio fed so far
/// for `SpeechTranscriber`, and where its last word ends for
/// `DictationTranscriber` (0.1 to 0.2 s before) and Nemotron.
struct VoiceRecognised: Sendable {
    let isFinal: Bool
    let text: String
    let start: Double
    let end: Double
}

/// Which recogniser hears a call: the one chosen in Settings (Voice,
/// Recogniser), or another when the session's language is one only it
/// hears, or Nemotron's model isn't ready (`VoiceRecognition.choose`).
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
    /// chosen (`VoiceNemotron`).
    case nemotron

    /// For Settings and the card's menu.
    var name: String {
        switch self {
        case .speech: "Speech recognition"
        case .dictation: "Dictation"
        case .nemotron: "Nemotron"
        }
    }

    /// As it reads inside a sentence: "with speech recognition", "with
    /// Nemotron".
    var inSentence: String {
        self == .nemotron ? name : name.lowercased()
    }

    /// The languages it can hear on this Mac, installed or not. Nemotron's
    /// whether its model is down or not.
    @available(macOS 26.0, *)
    func supportedLocales() async -> [Locale] {
        switch self {
        case .speech: await SpeechTranscriber.supportedLocales
        case .dictation: await DictationTranscriber.supportedLocales
        case .nemotron: VoiceText.nemotronLanguages.map(Locale.init(identifier:))
        }
    }

    /// The languages whose model is on this Mac now: no download first.
    /// Nemotron's all of them once its model is ready, else none.
    @available(macOS 26.0, *)
    func installedLocales() async -> [Locale] {
        switch self {
        case .speech: await SpeechTranscriber.installedLocales
        case .dictation: await DictationTranscriber.installedLocales
        case .nemotron: VoiceNemotronModel.isReady ? await supportedLocales() : []
        }
    }

    /// The languages a call can hear with it now: Apple's fetch a missing
    /// language at a call's start, so all they hear; Nemotron only once
    /// its model is ready, so a call never waits on its download.
    @available(macOS 26.0, *)
    func usableLocales() async -> [Locale] {
        self == .nemotron ? await installedLocales() : await supportedLocales()
    }

    /// The language it hears that is `locale` ("nl" is "nl_NL"), if any.
    /// Nemotron's model knows no regions: `locale` itself, when it has the
    /// language.
    @available(macOS 26.0, *)
    func supportedLocale(equivalentTo locale: Locale) async -> Locale? {
        switch self {
        case .speech: await SpeechTranscriber.supportedLocale(equivalentTo: locale)
        case .dictation: await DictationTranscriber.supportedLocale(equivalentTo: locale)
        case .nemotron:
            VoiceText.nearestLocale(locale.identifier, in: VoiceText.nemotronLanguages, region: nil) == nil ? nil : locale
        }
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

/// What the call's ears need of a speech recogniser (`VoiceListener`):
/// prepare it for a language, feed it the call's audio, ask it to finish
/// what it has through a point (the turn's end waits on that: `catchUp`),
/// hear its results, and stop it. Times in and out are the call's fed
/// audio's, in seconds.
///
/// Two of Apple's, through one class (`AppleRecogniser`), and NVIDIA's
/// Nemotron (`NemotronRecogniser`), made by `VoiceRecognition.make` and
/// chosen by `VoiceRecognition.choose`.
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
    /// `onResult` (Nemotron's, made on main before it returns), so the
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
    /// (`VoiceListener.forgetHeard`: a mute, a sleep, or back from one).
    /// Apple's do nothing here: their stretches end on their own, and the
    /// listener drops what begins before it (`VoiceText.heardBefore`).
    /// Nemotron's would run on across it, so it starts afresh there.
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
        let module: any SpeechModule
        let supported: Locale
        switch kind {
        case .speech:
            supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) ?? Locale(identifier: "en-US")
            module = SpeechTranscriber(locale: supported, transcriptionOptions: [],
                                       reportingOptions: [.volatileResults, .fastResults], attributeOptions: [])
        case .nemotron:
            throw VoiceCallError("Nemotron isn't one of Apple's recognisers.")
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
            throw VoiceCallError("Speech recognition has no audio format for \(supported.identifier).")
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
    /// hears the language, else the first of speech recognition, dictation
    /// and Nemotron that does (`VoiceText.recogniser`). Nemotron hears
    /// nothing here until its model is ready (`usableLocales`), so a call
    /// with it chosen and not downloaded hears with the one it would
    /// otherwise use. So a session in Dutch is heard by dictation or
    /// Nemotron whatever Settings says, and nobody has to know which
    /// recogniser has which language. `without` leaves one out.
    static func choose(for locale: Locale, preferred: VoiceRecogniserKind,
                       without: VoiceRecogniserKind? = nil) async -> VoiceRecogniserKind {
        let kinds = VoiceRecogniserKind.allCases
        var lists: [[String]] = []
        for kind in kinds { lists.append(kind == without ? [] : await kind.usableLocales().map(\.identifier)) }
        let index = VoiceText.recogniser(for: locale.identifier, preferred: kinds.firstIndex(of: preferred) ?? 0, supported: lists)
        return kinds[index]
    }

    /// A recogniser of `kind`, not yet prepared.
    @MainActor
    static func make(_ kind: VoiceRecogniserKind) -> VoiceRecogniser {
        kind == .nemotron ? NemotronRecogniser() : AppleRecogniser(kind: kind)
    }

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
#endif
