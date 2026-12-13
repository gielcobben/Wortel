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
/// What the two recognisers of today put in `start` and `end` differs, and
/// the listener's rules were written from the first's (`docs/voice-call.md`,
/// "Hearing"): a guess's `start` is where its stretch began for both; a
/// guess's `end` is the audio fed so far for `SpeechTranscriber`, and where
/// its last word ends for `DictationTranscriber` (0.1 to 0.2 s before).
struct VoiceRecognised: Sendable {
    let isFinal: Bool
    let text: String
    let start: Double
    let end: Double
}

/// Which recogniser hears a call: the one chosen in Settings (Voice,
/// Recogniser), or the other when the session's language is one only the
/// other hears (`VoiceRecognition.choose`).
enum VoiceRecogniserKind: String, CaseIterable, Sendable {
    /// `SpeechTranscriber`: Apple's newer model, quick and good with
    /// technical words, in about 45 languages, Dutch not among them.
    case speech
    /// `DictationTranscriber`: the Mac's dictation, in about 55 languages,
    /// Dutch among them; weaker on English technical words.
    case dictation

    /// For Settings and the card's menu.
    var name: String {
        switch self {
        case .speech: "Speech recognition"
        case .dictation: "Dictation"
        }
    }

    /// The languages it can hear on this Mac, installed or not.
    @available(macOS 26.0, *)
    func supportedLocales() async -> [Locale] {
        switch self {
        case .speech: await SpeechTranscriber.supportedLocales
        case .dictation: await DictationTranscriber.supportedLocales
        }
    }

    /// The languages whose model is on this Mac now: no download first.
    @available(macOS 26.0, *)
    func installedLocales() async -> [Locale] {
        switch self {
        case .speech: await SpeechTranscriber.installedLocales
        case .dictation: await DictationTranscriber.installedLocales
        }
    }

    /// The language it hears that is `locale` ("nl" is "nl_NL"), if any.
    @available(macOS 26.0, *)
    func supportedLocale(equivalentTo locale: Locale) async -> Locale? {
        switch self {
        case .speech: await SpeechTranscriber.supportedLocale(equivalentTo: locale)
        case .dictation: await DictationTranscriber.supportedLocale(equivalentTo: locale)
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
        if buffer.format == format {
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
}

/// What the call's ears need of a speech recogniser (`VoiceListener`):
/// prepare it for a language, feed it the call's audio, ask it to finish
/// what it has through a point (the turn's end waits on that: `catchUp`),
/// hear its results, and stop it. Times in and out are the call's fed
/// audio's, in seconds.
///
/// Today two of Apple's, through one class (`AppleRecogniser`); a third,
/// not Apple's, conforms the same way and is chosen as they are
/// (`VoiceRecogniserKind`, `VoiceRecognition.choose`).
@available(macOS 26.0, *)
@MainActor
protocol VoiceRecogniser: AnyObject {
    var kind: VoiceRecogniserKind { get }
    /// Each result as it comes, on main.
    var onResult: ((VoiceRecognised) -> Void)? { get set }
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
    private(set) var input: VoiceRecogniserInput?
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
            } catch is CancellationError {
            } catch {
                // Recognition ended on its own: the call hears nothing more
                // from here. It went unlogged (2026-12-12 review); the
                // error's domain and code say which, with no words in them.
                let error = error as NSError
                if !Task.isCancelled {
                    VoiceAudio.log.error("recognition: ended with an error (\(error.domain, privacy: .public) \(error.code, privacy: .public)), nothing more is heard")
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
        let base = input?.base ?? 0
        // Whole frames, rounded down, so never past what was fed.
        let time = CMTime(value: CMTimeValue(((seconds - base) * rate).rounded(.down)), timescale: CMTimeScale(rate))
        try await analyzer.finalize(through: time)
    }

    func stop() {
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
    /// hears the language, else the other that does
    /// (`VoiceText.recogniser`). So a session in Dutch is heard by
    /// dictation whatever Settings says, and nobody has to know which
    /// recogniser has which language.
    static func choose(for locale: Locale, preferred: VoiceRecogniserKind) async -> VoiceRecogniserKind {
        let kinds = VoiceRecogniserKind.allCases
        var lists: [[String]] = []
        for kind in kinds { lists.append(await kind.supportedLocales().map(\.identifier)) }
        let index = VoiceText.recogniser(for: locale.identifier, preferred: kinds.firstIndex(of: preferred) ?? 0, supported: lists)
        return kinds[index]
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
