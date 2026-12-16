import AVFAudio
import FluidAudio
import Foundation
import Observation

/// Hear It, on the welcome's voice page: one short sentence in the voice a
/// call speaks with, Supertonic 3's Female 4 (`VoiceSupertonicModel
/// .defaultVoice`), made and played on a press. Not a call: no microphone,
/// nothing of the call's audio (`VoiceAudio`), its own player on the Mac's
/// output. Nothing during a call, which has the speakers.
///
/// The model is loaded for the press and let go once the sentence is made
/// (it holds 92 to 133 MB loaded, and takes about 0.2 to 3 s to load), and
/// the sound is kept, so a second press plays at once. Main thread; the
/// model works in FluidAudio's actor, and only the text goes in and the
/// samples come out.
@available(macOS 26.0, *)
@MainActor
@Observable
final class WelcomeVoiceSample {
    static let shared = WelcomeVoiceSample()

    enum State: Equatable {
        case idle
        /// Loading the model and making the sentence: the button turns.
        case making
        case playing
    }

    private(set) var state = State.idle

    /// What it says: one plain sentence, what a call sounds like
    /// (`docs/voice.md`).
    static let sentence = "Hi. This is how your agent sounds when you call it."

    @ObservationIgnored private var sound: Data?
    @ObservationIgnored private var player: AVAudioPlayer?
    @ObservationIgnored private var task: Task<Void, Never>?

    private init() {}

    /// Make the sentence if it isn't made yet, and play it once. A press
    /// while it is being made or played does nothing.
    func play() {
        guard state == .idle, VoiceCall.current == nil else { return }
        if let sound { return start(sound) }
        guard VoiceSupertonicModel.isReady else { return }
        state = .making
        task = Task { [weak self] in
            let made = await Self.make()
            guard let self else { return }
            self.task = nil
            guard let made else {
                self.state = .idle
                return
            }
            self.sound = made
            self.start(made)
        }
    }

    /// The sentence as a WAV file, or nil when the model couldn't make it.
    private static func make() async -> Data? {
        do {
            let (manager, style) = try await VoiceSupertonicModel.load(voice: VoiceSupertonicModel.defaultVoice)
            let made = await Result { try await manager.synthesize(text: sentence, language: "en", style: style) }
            await manager.cleanup()
            let samples = try made.get().samples
            let kept = VoiceSamples.tightened(samples, rate: Double(Supertonic3Constants.sampleRate))
            guard !kept.isEmpty else { return nil }
            return VoiceText.wav(kept, rate: Supertonic3Constants.sampleRate)
        } catch {
            VoiceAudio.log.error("welcome: the voice's sample couldn't be made (\(VoiceSupertonicModel.reason(error), privacy: .public))")
            return nil
        }
    }

    private func start(_ sound: Data) {
        guard let player = try? AVAudioPlayer(data: sound) else {
            state = .idle
            return
        }
        self.player = player
        player.play()
        state = .playing
        let length = player.duration
        task = Task { [weak self] in
            try? await Task.sleep(for: .seconds(length + 0.1))
            guard let self, self.player === player else { return }
            self.player = nil
            self.task = nil
            self.state = .idle
        }
    }
}

private extension Result where Failure == Error {
    /// `Result(catching:)` for an async body.
    init(_ body: () async throws -> Success) async {
        do { self = .success(try await body()) } catch { self = .failure(error) }
    }
}
