#if DEBUG
import AVFAudio
import Foundation

/// What makes the voice's sound (`VoiceSpeaker`): one piece of a reply at a
/// time, text in, audio out. The speaker does everything after that the
/// same way for every engine: resampling to the player's format in 100 ms
/// chunks, the cushion, what was heard, the captions, the echo test's
/// words, `timeLeft`, and the generation that drops what comes after a stop.
///
/// An engine is made on main and used from main. What it makes comes back
/// through `VoicePieceOutput`, on a thread of the engine's own, in order:
/// audio buffers, word marks among them if the engine has them, then the
/// end, once. A third engine implements these four members and nothing
/// else; the speaker never looks inside one.
@available(macOS 26.0, *)
@MainActor
protocol VoiceSpeechEngine: AnyObject {
    /// Fixed words for the log and the defaults: "apple", "supertonic-3".
    var id: String { get }
    /// Whether it can make a piece now: loaded, with a voice for the
    /// call's language. A piece asked of an engine that isn't is made by
    /// Apple's instead (`VoiceSpeaker.makeNext`).
    var isReady: Bool { get }
    /// Start making `text` (already `VoiceText.speakable`), and return at
    /// once. One piece at a time: the speaker asks for the next only after
    /// this one's end, or after `cancel`.
    func make(_ text: String, output: VoicePieceOutput)
    /// Stop making at once. What was on its way may still arrive; the
    /// speaker's generation drops it, so this need only stop the work.
    func cancel()
}

/// Where one piece's audio goes, as an engine makes it. Called on the
/// engine's own thread, never two at once, in order.
struct VoicePieceOutput: Sendable {
    /// A buffer of the piece, in the engine's own format: mono, 32-bit
    /// float, at its own rate. Never empty.
    let audio: @Sendable (AVAudioPCMBuffer) -> Void
    /// Where words start in the piece, in frames of the engine's own
    /// audio at `rate`, with where each word ends in the text. Optional:
    /// an engine without them never calls it, and what was heard is then
    /// the share of the piece's frames played (`VoiceText.heard`).
    let words: @Sendable (_ marks: [VoiceWordMark], _ rate: Double) -> Void
    /// Everything has been given. With a reason (fixed words, for the
    /// log) when the piece couldn't be made and no audio was given: the
    /// speaker has it made by Apple's voice instead.
    let end: @Sendable (_ failure: StaticString?) -> Void
}

/// A word's start in a piece's audio, and its end in the piece's text.
struct VoiceWordMark: Sendable {
    /// Frames of the engine's own audio from the piece's start. Not
    /// rounded: Apple's come as byte offsets, divided here.
    let frame: Double
    let end: String.Index
}

/// Apple's on-device speech synthesizer: the call's voice since the
/// start, and the one that needs nothing downloaded. Buffers of 7 to 12 ms
/// at 22.05 kHz for its voices, word marks exact to the frame (measured
/// 2026-12-11, Ava Premium), no quiet before a piece's first sound and
/// 200 to 220 ms after its last (2026-12-12).
@available(macOS 26.0, *)
@MainActor
final class AppleSpeechEngine: VoiceSpeechEngine {
    let id = "apple"
    /// The voice a piece is made in from the next one on: changed with the
    /// call's language, or on the card's menu (`VoiceSpeaker.speak(in:)`).
    var voice: AVSpeechSynthesisVoice?
    private let synthesizer = AVSpeechSynthesizer()

    init(voice: AVSpeechSynthesisVoice?) {
        self.voice = voice
    }

    var isReady: Bool { true }

    func make(_ text: String, output: VoicePieceOutput) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        let source = SourceFormat()
        synthesizer.write(utterance, toBufferCallback: { buffer in
            // The synthesizer's own queue. An empty buffer is its end.
            guard let pcm = buffer as? AVAudioPCMBuffer else { return }
            source.note(pcm.format)
            if pcm.frameLength == 0 {
                output.end(nil)
            } else {
                output.audio(pcm)
            }
        }, toMarkerCallback: { markers in
            // The same queue. A marker's offset is in bytes of the
            // synthesizer's own audio (22.05 kHz mono float: 4 a frame),
            // which comes before the marker, so its format is known here.
            guard let (bytesPerFrame, rate) = source.format else { return }
            let words: [VoiceWordMark] = markers.filter { $0.mark == .word }.compactMap {
                guard let range = Range($0.textRange, in: text) else { return nil }
                return VoiceWordMark(frame: Double($0.byteSampleOffset) / bytesPerFrame, end: range.upperBound)
            }
            guard !words.isEmpty else { return }
            output.words(words, rate)
        })
    }

    func cancel() {
        synthesizer.stopSpeaking(at: .immediate)
    }
}

/// The synthesizer's own audio format, noted from its first buffer on its
/// queue and read there by the marker callback.
private final class SourceFormat: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: (bytesPerFrame: Double, rate: Double)?
    func note(_ format: AVAudioFormat) {
        lock.withLock {
            guard stored == nil else { return }
            let bytes = Double(format.streamDescription.pointee.mBytesPerFrame)
            if bytes > 0 { stored = (bytes, format.sampleRate) }
        }
    }
    var format: (bytesPerFrame: Double, rate: Double)? { lock.withLock { stored } }
}
#endif
