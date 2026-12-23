import AppKit
import AVFAudio
import AVFoundation
import CoreAudio
import Foundation
import os

/// The sound of a voice call (`VoiceCall`): the microphone in, with Apple's
/// voice processing on so the voice the call plays is taken back out of it
/// (echo cancellation), and the voice out, through the same engine. Playing
/// through the engine rather than the system's speech output is what makes
/// the echo cancellation work: it removes what *this* engine plays.
///
/// The microphone tap runs on the audio thread, which is the one place a call
/// leaves the main thread: each buffer is cut to its first channel (voice
/// processing hands over several, the processed voice in each: on a
/// Studio Display all 10 were the same, measured 2026-12-16),
/// measured for loudness (the whole, for the meter, and window by window, for
/// the gate) and handed on through `onMicBuffer`, which must not touch
/// main-thread state. Everything else is main-thread only, but for a
/// recording's writer (`VoiceRecorder`, Debug's Record This Call).
///
/// A change of microphone or speakers under the call (headphones in or
/// out, AirPods connected) stops the engine: Apple's documentation of
/// `AVAudioEngineConfigurationChangeNotification` says the engine "stops
/// itself" and posts it, and that the app "must reestablish connections if
/// the connection formats need to change (e.g. in an input node chain,
/// connections must follow the hardware sample rate". Nothing listened for
/// it until 2026-12-12, and the call went on saying Listening over a dead
/// microphone. Now the engine is built again (`changed`, `rebuild`).
@available(macOS 26.0, *)
final class VoiceAudio {
    nonisolated static let log = Logger(subsystem: "com.gielcobben.Wortel", category: "voice-call")
    /// A new one after each change of device (`rebuild`): the same steps
    /// as the call's start, so the one path proven at every start is the
    /// one a switch takes.
    private(set) var engine = AVAudioEngine()
    /// The voice's player. Paused, played, stopped and made quieter only
    /// here (`pausePlayer`, `playPlayer`, `stopPlayer`, `duck`), so
    /// `playedFrames` and its volume stay right whoever does it. A new one
    /// with each engine: a node belongs to one engine.
    private var player = AVAudioPlayerNode()
    /// Ducked: the voice plays at `VoiceText.duckedVolume` while a sound
    /// over it is judged (`VoiceSpeaker.duck`).
    private(set) var isDucked = false
    /// The pause waiting for the fade to silence (`pausePlayer`).
    private var pausing: DispatchWorkItem?
    /// The player's sample time when it was paused, answered by
    /// `playedFrames` while it is paused: the player itself gives no time
    /// then. Nil while it plays or is stopped.
    private var heldAtPause: AVAudioFramePosition?
    /// The least `playedFrames` answers until the player is stopped, so it
    /// never goes back within a reply: on a resume the live value, less the
    /// output's latency, starts below what was held at the pause.
    private var playedFloor: AVAudioFramePosition = 0
    /// Added to the player's own sample time: where its clock carries on
    /// from after a switch (`continueClock`), so a reply's frames keep
    /// counting on from where the cut piece starts. 0 once stopped.
    private var clockOffset: AVAudioFramePosition = 0
    /// What the player plays: every voice's buffers are converted to this.
    /// Fixed, whatever the device: the mixer converts it to the speakers'
    /// rate, so buffers already made and every frame count stay good across
    /// a change of device.
    let playFormat = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!

    /// Each microphone buffer, mono, with its loudness in dBFS window by
    /// window (`VoiceText.Gate.windows`, about 20 ms each). Audio thread;
    /// the levels are only good until it returns.
    var onMicBuffer: ((AVAudioPCMBuffer, UnsafeBufferPointer<Float>) -> Void)?

    /// Where the microphone's tap writes each buffer's window levels:
    /// allocated once, so the audio thread allocates nothing for them.
    /// Only touched on the audio thread, one buffer at a time.
    private let windowLevels = UnsafeMutableBufferPointer<Float>.allocate(capacity: VoiceText.Gate.maxWindows)

    deinit {
        windowLevels.deallocate()
    }

    /// The latest loudness of the microphone and of the voice, in dBFS, for
    /// the call's meter. Written on the audio thread, read on main.
    let micLevel = OSAllocatedUnfairLock<Float>(initialState: -160)
    let voiceLevel = OSAllocatedUnfairLock<Float>(initialState: -160)
    /// The microphone's buffers so far: a switch is over once one comes
    /// from the new engine (`waitForMicrophone`). Written on the audio
    /// thread.
    let micBuffers = OSAllocatedUnfairLock<Int>(initialState: 0)
    /// Which build's taps may hand on what they get (`build`), 0 for none
    /// since a cut: a buffer of the old engine still on its way after a
    /// switch began is dropped, so the listener takes the first one after
    /// the gap from the new engine (`VoiceListener.cut`).
    private let liveBuild = OSAllocatedUnfairLock<Int>(initialState: 0)
    private var builds = 0

    /// Between `start` and `stop`: only then is a change of device ours to
    /// carry through.
    private(set) var isStarted = false

    /// The engine's input node has been made (and with it, voice
    /// processing's unit): its tap can be removed, and the engine must be
    /// let go at the end (`letGo`). A fresh engine's input node is made by
    /// asking for it, so nothing asks before `build`.
    private var built = false

    /// The one call's audio that holds voice processing, process-wide. Two
    /// voice-processing engines in one process fought on 2026-12-12: a
    /// finished call's, kept alive by a menu, and each new call's, which
    /// stopped itself at every start until the call ended. A build lets
    /// go of a finished call's first (`build`), whatever keeps it.
    nonisolated(unsafe) private static weak var voiceProcessing: VoiceAudio?

    /// When the engine last started, and the devices and formats it was
    /// built on: a change notification that comes soon after a start with
    /// nothing changed is the engine answering its own start (`changed`).
    private(set) var startedAt: Date?
    private var shape: Shape?
    /// The microphone's buffer count and the output's render time when the
    /// engine last started: what has come and gone out since, on this
    /// engine (`microphoneHeardSinceStart`, `outputRendered`).
    private var heardAtStart = 0
    private var renderedFrom: AVAudioFramePosition?

    /// The default devices and the engine's formats, as a change is judged
    /// by: the same on both sides means nothing a rebuild is for changed
    /// (`tryRebuild`).
    struct Shape: Equatable {
        let input: AudioObjectID
        let output: AudioObjectID
        let inputRate: Double
        let outputRate: Double
        let formats: String

        /// The same default devices at the same rates, whatever the engine's
        /// formats read: those are different before and after voice
        /// processing is on, with nothing changed.
        func sameDevices(as other: Shape) -> Bool {
            input == other.input && output == other.output
                && inputRate == other.inputRate && outputRate == other.outputRate
        }
        /// These devices, with the formats another reading found.
        func with(formats: String) -> Shape {
            Shape(input: input, output: output, inputRate: inputRate, outputRate: outputRate, formats: formats)
        }
    }
    /// The devices as the engine's build began (`claimBuild`): what its
    /// voice processing was set up on.
    private var shapeAtBuild: Shape?

    /// The call's audio on: once the sound before it has let go
    /// (`waitForLetGo`), without holding main meanwhile, then built. A call
    /// ended during the wait builds nothing (`stop` cleared `isStarted`).
    /// An engine made ready beforehand (`prepare`) on the devices there are
    /// now is only started: 0.25 s to the microphone's first buffer, where a
    /// build takes 1.9 s on this Mac's own devices and 4.5 s on AirPods
    /// (measured 2026-12-16).
    @MainActor
    func start() async throws {
        isStarted = true
        await preparing?.value
        preparing = nil
        await Self.waitForLetGo()
        guard isStarted else { return }
        if built, let ready = preparedShape {
            preparedShape = nil
            let now = currentShape()
            if now == ready, let format = preparedFormat {
                let ago = Self.ms(Date().timeIntervalSince(preparedAt ?? Date()))
                Self.log.notice("audio: starting the engine made ready \(ago, privacy: .public) ago")
                return try await startPrepared(format: format)
            }
            Self.log.notice("audio: the devices changed since the engine was made ready, building it again")
            letGo()
        }
        // A build given up on while the call still wants it (another
        // engine took voice processing from under it, `claimBuild`) is
        // tried once more; never a call that goes on with no microphone
        // (review of ab523842).
        for attempt in 1...2 {
            if try await buildOffMain(startNow: true) { return }
            guard isStarted, !closed else { return }
            Self.log.notice("audio: the build was given up on, \(attempt == 1 ? "trying again" : "giving up", privacy: .public)")
        }
        throw VoiceCallError(Self.noDevice)
    }

    /// The engine built as `start` would, voice processing on and the taps
    /// in place, but not started: no device runs, so the microphone is not
    /// on (measured 2026-12-16: neither the input nor the output runs until
    /// the start, and a start 3 s later still took 70 ms). Done as a call
    /// begins, beside its recognition and mind, and while a callback rings.
    /// On AirPods too: a unit made ready while they play (the ring) leaves
    /// them at 48 kHz and in use as they were until the start, measured
    /// 2026-12-16. Made while they play, it takes 2 to 3 s (Apple's wait
    /// for a format change, which times out), and 0.9 s while they're
    /// quiet: that wait is what every call-back on them waited out, the
    /// ring still playing, until it was done under the ring. Main thread.
    @MainActor
    func prepare() {
        guard !built, !closed, preparing == nil else { return }
        preparing = Task { @MainActor [weak self] in
            await Self.waitForLetGo()
            guard let self, !self.closed, !self.isStarted, !self.built else { return }
            let began = Date()
            do {
                guard try await self.buildOffMain(startNow: false) else { return }
                Self.log.notice("audio: the engine made ready in \(Self.ms(Date().timeIntervalSince(began)), privacy: .public), not started")
            } catch {
                // The start builds it again and reports what fails then.
                Self.log.notice("audio: making the engine ready failed (\(error.localizedDescription, privacy: .public)), the start builds it")
                self.letGo()
            }
        }
    }

    // MARK: Made ready before a call

    /// An engine made ready before any call (`makeReady`), for the next
    /// call to take (`takeReady`), and let go unused after `readyFor`.
    @MainActor private static var ready: (audio: VoiceAudio, expiry: DispatchWorkItem)?
    static let readyFor: TimeInterval = 30

    /// The pointer rests on the titlebar's phone: the next call's engine
    /// made ready now, so the click only starts it (1.7 s saved on this
    /// Mac's own devices and on AirPods, measured 2026-12-16). Nothing is
    /// in use until the start: no microphone light, and headphones keep
    /// what they play as it was. Not while a call is on.
    @MainActor
    static func makeReady() {
        // Not before the microphone is allowed: the first call asks for it,
        // and nothing is made ready on a Mac that never called.
        guard ready == nil, AVAudioApplication.shared.recordPermission == .granted else { return }
        let audio = VoiceAudio()
        audio.prepare()
        let expiry = DispatchWorkItem {
            guard let held = ready, held.audio === audio else { return }
            ready = nil
            audio.stop()
            log.notice("audio: the engine made ready for a call went unused, let go")
        }
        ready = (audio, expiry)
        DispatchQueue.main.asyncAfter(deadline: .now() + readyFor, execute: expiry)
    }

    /// The engine made ready for this call, if there is one; else a new one.
    @MainActor
    static func takeReady() -> VoiceAudio {
        guard let held = ready else { return VoiceAudio() }
        held.expiry.cancel()
        ready = nil
        // Let go meanwhile by another call's build (`claimBuild`).
        return held.audio.closed ? VoiceAudio() : held.audio
    }

    /// Made ready and not started yet (`prepare`): on which devices, with
    /// what microphone format, and when.
    private var preparedShape: Shape?
    private var preparedFormat: AVAudioFormat?
    private var preparedAt: Date?
    private var preparing: Task<Void, Never>?
    /// Stopped for good: nothing is made ready after the call's end, and
    /// nothing built finishes.
    private(set) var closed = false

    private static func ms(_ seconds: TimeInterval) -> String { "\(Int(seconds * 1000)) ms" }

    // MARK: Whether sound goes out (the ready tone)

    /// The engine that runs now has handed over a microphone buffer.
    var microphoneHeardSinceStart: Bool { micBuffers.withLock { $0 } > heardAtStart }

    /// How much the engine's output has rendered, in seconds, since it was
    /// first asked after the engine's latest start: sound going out to the
    /// device, silence or not, which a device whose output stalls doesn't
    /// count. Nil when the engine doesn't say (no render time yet, or not
    /// running). Main thread, asked every 20 ms by the ready tone.
    var outputRendered: TimeInterval? {
        guard engine.isRunning, let time = engine.outputNode.lastRenderTime, time.isSampleTimeValid,
              time.sampleRate > 0 else { return nil }
        let from = renderedFrom ?? time.sampleTime
        renderedFrom = from
        return Double(time.sampleTime - from) / time.sampleRate
    }

    /// Whether the default output device is Bluetooth headphones or a
    /// speaker on Bluetooth.
    static var outputIsBluetooth: Bool {
        transport(of: defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)) == "Bluetooth"
    }

    // MARK: The sound before the call

    /// The last of this process's own sound before a call: the ring
    /// stopped, a call's engine let go, a hang-up tone played. What and
    /// when, for the next call's start (`waitForLetGo`). Main thread.
    nonisolated(unsafe) private static var soundBefore: (what: String, at: Date)?
    /// How long a call's start waits for that sound to let go, from the
    /// start of the wait, and how long a mark counts after the sound. Not
    /// measured: the log says how long each wait took.
    static let letGoLimit: TimeInterval = 2

    /// A sound of this process's own stopped or played (`what`, fixed
    /// words): the next call's audio waits for it to let go.
    static func soundPlayed(_ what: String) {
        soundBefore = (what, Date())
    }

    /// A call's voice processing starts only once the sound before it has
    /// let go of the devices: this process running neither the default
    /// output nor the default input (`kAudioDevicePropertyDeviceIsRunning`),
    /// or `letGoLimit` from the start of the wait, whichever is first. On
    /// 2026-12-13, on Bluetooth headphones, a call-back answered from the
    /// ring and another started by End & Answer a second after the last
    /// call's engine was let go both started while the headphones were
    /// still moving between profiles: the system's start errors, a timeout
    /// waiting for streams, a voice-processing unit built at 48 kHz on a
    /// device at 24 kHz, a robot voice, and a microphone that heard nothing
    /// for the rest of the call. Polled every 10 ms without holding main.
    ///
    /// The mark isn't cleared here: it ages out after `letGoLimit`, so a
    /// call ended during its wait (End & Answer again) leaves the next one
    /// waiting too. Only the default devices are read, never the voice-
    /// processing aggregate, which is gone with its engine; the output's
    /// nominal rate is logged, at the start and the end, not waited on,
    /// until a call shows whether and when it moves.
    @MainActor
    private static func waitForLetGo() async {
        guard let before = soundBefore, Date().timeIntervalSince(before.at) < letGoLimit else { return }
        let began = Date()
        func runs(_ selector: AudioObjectPropertySelector) -> Bool? { deviceRunsHere(defaultDevice(selector)) }
        func word(_ value: Bool?) -> String { value.map { $0 ? "yes" : "no" } ?? "unknown" }
        func rate() -> Int { Int(nominalRate(defaultDevice(kAudioHardwarePropertyDefaultOutputDevice))) }
        let firstRate = rate()
        let since = Int(began.timeIntervalSince(before.at) * 1000)
        log.notice("audio: waiting for the sound before the call (\(before.what, privacy: .public), \(since, privacy: .public) ms ago): output running \(word(runs(kAudioHardwarePropertyDefaultOutputDevice)), privacy: .public), input running \(word(runs(kAudioHardwarePropertyDefaultInputDevice)), privacy: .public), output \(firstRate, privacy: .public) Hz")
        var running = true
        var rateMoves = 0
        var lastRate = firstRate
        while Date().timeIntervalSince(began) < letGoLimit {
            running = runs(kAudioHardwarePropertyDefaultOutputDevice) == true || runs(kAudioHardwarePropertyDefaultInputDevice) == true
            let now = rate()
            if now != lastRate {
                lastRate = now
                rateMoves += 1
            }
            if !running { break }
            // Cancelled (the call ended while it was made ready): a sleep
            // would return at once from here on, a busy loop on main.
            do { try await Task.sleep(for: .milliseconds(10)) } catch { break }
        }
        let waited = Int(Date().timeIntervalSince(began) * 1000)
        log.notice("audio: the sound before the call \(running ? "still ran" : "let go", privacy: .public), waited \(waited, privacy: .public) ms, the output's rate moved \(rateMoves, privacy: .public) times, now \(lastRate, privacy: .public) Hz")
    }

    /// Whether this process runs `device`'s audio now; nil when it can't be
    /// read.
    private static func deviceRunsHere(_ device: AudioObjectID) -> Bool? {
        guard device != kAudioObjectUnknown else { return nil }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunning,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var running: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &running) == noErr else { return nil }
        return running != 0
    }

    /// Whether the default input device runs in this process, as a word
    /// for the log: what a voice-processing engine whose microphone works
    /// runs, as far as is known (not yet measured on a dead one).
    private static func inputRunsWord() -> String {
        switch deviceRunsHere(defaultDevice(kAudioHardwarePropertyDefaultInputDevice)) {
        case true?: "yes"
        case false?: "no"
        case nil: "unknown"
        }
    }

    /// The engine as the call needs it: voice processing on, the speakers
    /// at the microphone's rate, the player, both taps, started. At the
    /// call's start and after each change of device, on a new engine.
    private func build(startNow: Bool = true) throws {
        let build = claimBuild()
        try Self.enableVoiceProcessing(on: engine)
        let format = try connectGraph()
        installTaps(build: build, format: format)
        engine.prepare()
        try finish(format: format, startNow: startNow)
    }

    /// The same build, its two slow steps (voice processing turned on, the
    /// engine prepared: 0.8 s each on this Mac's own devices, and the first
    /// 3.8 s on AirPods) on a queue of their own, so main isn't held: until
    /// 2026-12-16 every call's start froze the app that long. Nothing else
    /// touches the engine meanwhile: the call hasn't connected, and a
    /// `stop` during it only marks the audio closed (`buildingOffMain`),
    /// the build letting go once it is back on main. False when the call
    /// ended meanwhile, with nothing built.
    @MainActor
    private func buildOffMain(startNow: Bool) async throws -> Bool {
        let build = claimBuild()
        let engine = self.engine
        buildingOffMain = true
        giveUpBuild = false
        changeDuringBuild = nil
        func abandoned() -> Bool {
            guard closed || giveUpBuild || engine !== self.engine else { return false }
            buildingOffMain = false
            giveUpBuild = false
            letGo()
            return true
        }
        do {
            try await Self.offMain { try Self.enableVoiceProcessing(on: engine) }
            if abandoned() { return false }
            let format = try connectGraph()
            installTaps(build: build, format: format)
            try await Self.offMain { engine.prepare() }
            if abandoned() { return false }
            if startNow {
                try await startOffMain(format: format)
                if abandoned() { return false }
            } else {
                try finish(format: format, startNow: false)
                // The devices as the set-up began: a change during it then
                // makes the start build again (`start`). The formats as they
                // read now: before voice processing was on they read
                // otherwise, and a ready engine compared with those was never
                // used (14 calls of 14 on one Mac, 2026-12-22 and 23).
                if let ready = preparedShape { preparedShape = shapeAtBuild?.with(formats: ready.formats) }
            }
        } catch {
            // Failed after the call ended: nothing to tell, only the engine
            // to let go.
            if abandoned() { return false }
            buildingOffMain = false
            throw error
        }
        buildingOffMain = false
        if startNow { replayChange() }
        return true
    }

    /// An engine made ready (`prepare`) started, off main as a build is
    /// (on AirPods the start is where they move to their call profile,
    /// 0.4 s, measured 2026-12-16).
    @MainActor
    private func startPrepared(format: AVAudioFormat) async throws {
        let engine = self.engine
        buildingOffMain = true
        giveUpBuild = false
        changeDuringBuild = nil
        observeChanges()
        var failure: Error?
        do {
            try await startOffMain(format: format)
        } catch {
            failure = error
        }
        buildingOffMain = false
        let gaveUp = giveUpBuild
        giveUpBuild = false
        if closed || gaveUp || engine !== self.engine {
            letGo()
            if closed { return }
        } else if let failure {
            // The ready engine wouldn't start: one fresh build, as a call
            // without one gets (review of ab523842).
            Self.log.notice("audio: the engine made ready didn't start (\(failure.localizedDescription, privacy: .public)), building it again")
            letGo()
        } else {
            return replayChange()
        }
        if try await buildOffMain(startNow: true) { return }
        guard isStarted, !closed else { return }
        throw VoiceCallError(Self.noDevice)
    }

    /// The engine started on the build queue, and what a start records
    /// read back on main (`startEngine`). The caller holds the engine
    /// (`buildingOffMain`).
    @MainActor
    private func startOffMain(format: AVAudioFormat) async throws {
        let engine = self.engine
        let input = engine.inputNode
        let starting = Date()
        heardAtStart = micBuffers.withLock { $0 }
        renderedFrom = nil
        startTried = true
        try await Self.offMain { try engine.start() }
        guard engine === self.engine else { return }
        startedAt = Date()
        formats = Formats(input: format, output: engine.outputNode.outputFormat(forBus: 0))
        shape = currentShape()
        logInput(input, startTook: startedAt!.timeIntervalSince(starting))
    }

    /// A change of device that came while the engine was the build
    /// queue's, held (`changed`) and handled once it is back, as it was
    /// when a build held main and the notification waited behind it: one
    /// of voice processing's own then reads as such (`VoiceText.ownStop`).
    private var changeDuringBuild: String?
    /// A start was tried on this engine, whether or not it came up: the
    /// devices may have moved for it, so its letting go is waited for
    /// (`letGo`, `waitForLetGo`).
    private var startTried = false

    private func replayChange() {
        guard let why = changeDuringBuild else { return }
        changeDuringBuild = nil
        changed(why)
    }

    /// The queue the two slow steps of a build run on (`buildOffMain`),
    /// one at a time.
    private static let buildQueue = DispatchQueue(label: "sh.wortel.voice-audio-build", qos: .userInitiated)

    private static func offMain(_ work: @escaping @Sendable () throws -> Void) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            buildQueue.async { done.resume(with: Result { try work() }) }
        }
    }

    /// A build under way on the build queue: the engine is the queue's
    /// until it is back.
    private var buildingOffMain = false
    /// Let go while it was being built (`letGo`): the build gives up once
    /// back, and the audio may be built again. Unlike `closed`, which is
    /// the call's end.
    private var giveUpBuild = false

    /// This call's build begun: another call's voice processing let go,
    /// changes watched, a new build number.
    private func claimBuild() -> Int {
        // A finished call's voice processing, still held by whatever keeps
        // that call (`voiceProcessing`): let go before this one is made.
        if let other = Self.voiceProcessing, other !== self {
            if other.isStarted {
                Self.log.error("audio: another call's microphone is still on as this one starts")
            } else {
                Self.log.notice("audio: a finished call still held the microphone's voice processing, let go of it first")
                other.letGo()
            }
        }
        Self.voiceProcessing = self
        observeChanges()
        shapeAtBuild = currentShape()
        builds += 1
        let build = builds
        liveBuild.withLock { $0 = build }
        built = true
        return build
    }

    /// Voice processing on. Before the engine starts: it can't be turned on
    /// while it runs. Any thread, the engine being that thread's alone.
    private static func enableVoiceProcessing(on engine: AVAudioEngine) throws {
        let input = engine.inputNode
        try input.setVoiceProcessingEnabled(true)
        // Voice processing turns other apps' sound down while it's on. As
        // little as it allows, so a call doesn't silence the music.
        input.voiceProcessingOtherAudioDuckingConfiguration =
            AVAudioVoiceProcessingOtherAudioDuckingConfiguration(enableAdvancedDucking: false, duckingLevel: .min)
    }

    /// The mixer to the speakers and the player to the mixer, once the
    /// devices' formats are read and usable: the microphone's format.
    private func connectGraph() throws -> AVAudioFormat {
        let format = engine.inputNode.outputFormat(forBus: 0)
        // A device gone or still changing reads 0 Hz or no channels, and
        // `connect` and `installTap` given that raise an Objective-C
        // exception, which no `try` catches: Wortel itself would go down.
        // Checked first, it is a failure like any other: a switch tries
        // again or ends the call, a start fails the call.
        try Self.require(format, "microphone")
        try Self.require(engine.outputNode.outputFormat(forBus: 0), "speakers")
        // Voice processing won't start unless what the app plays and what
        // the mic gives it match on rate. Left to itself the engine feeds
        // the speakers in the hardware's own layout, which on a multichannel
        // device differs from the mic side (a Studio Display: 10 channels
        // from the mic, 8 to the speakers), and the engine fails to start
        // with -10875 ("client-side input and output formats do not match").
        // Mono at the mic's rate starts, and voice processing spreads it
        // over the speakers itself. Measured 2026-12-11 on a Studio Display.
        guard let speakerFormat = AVAudioFormat(standardFormatWithSampleRate: format.sampleRate, channels: 1) else {
            throw VoiceCallError(Self.noDevice)
        }
        engine.connect(engine.mainMixerNode, to: engine.outputNode, format: speakerFormat)
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: playFormat)
        return format
    }

    /// The taps on, and the engine started: the whole of a restart
    /// (`restart`).
    private func begin(build: Int, format: AVAudioFormat) throws {
        installTaps(build: build, format: format)
        engine.prepare()
        try startEngine(format: format)
    }

    private func installTaps(build: Int, format: AVAudioFormat) {
        let input = engine.inputNode
        player.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            guard let self, self.liveBuild.withLock({ $0 }) == build else { return }
            let level = Self.loudness(of: buffer)
            self.voiceLevel.withLock { $0 = level }
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self, self.liveBuild.withLock({ $0 }) == build, let mono = Self.firstChannel(of: buffer) else { return }
            self.micBuffers.withLock { $0 += 1 }
            let level = Self.loudness(of: mono)
            self.micLevel.withLock { $0 = level }
            let count = Self.windowLoudness(of: mono, into: self.windowLevels)
            self.onMicBuffer?(mono, UnsafeBufferPointer(rebasing: self.windowLevels[0..<count]))
        }
    }

    /// A built and prepared engine started, or kept ready (`prepare`).
    private func finish(format: AVAudioFormat, startNow: Bool) throws {
        guard startNow else {
            // Not watched for changes until it runs: the start compares the
            // devices instead (`start`).
            stopObserving()
            preparedShape = currentShape()
            preparedFormat = format
            preparedAt = Date()
            return
        }
        try startEngine(format: format)
    }

    /// The engine, built and prepared, started.
    private func startEngine(format: AVAudioFormat) throws {
        let input = engine.inputNode
        let starting = Date()
        heardAtStart = micBuffers.withLock { $0 }
        renderedFrom = nil
        startTried = true
        try engine.start()
        startedAt = Date()
        formats = Formats(input: format, output: engine.outputNode.outputFormat(forBus: 0))
        shape = currentShape()
        logInput(input, startTook: startedAt!.timeIntervalSince(starting))
    }

    /// The devices' nominal rates, and the voice-processing unit's own
    /// device's when it can be read, as fixed words for the start's and the
    /// switch's lines: `devices input R Hz, output R Hz, unit R Hz|the
    /// input|unknown`. Logged only (review of 2026-12-13): a healthy and a
    /// dead start on Bluetooth headphones read the same engine formats, and
    /// what the devices read in either is not known yet. Not before a build:
    /// asking for the input node makes one.
    private func deviceRates() -> String {
        let input = Self.defaultDevice(kAudioHardwarePropertyDefaultInputDevice)
        let output = Self.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)
        var unit = "unknown"
        if built, let audioUnit = engine.inputNode.audioUnit {
            var device = AudioObjectID(kAudioObjectUnknown)
            var size = UInt32(MemoryLayout<AudioObjectID>.size)
            if AudioUnitGetProperty(audioUnit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                    &device, &size) == noErr, device != kAudioObjectUnknown {
                unit = device == input ? "the input" : "\(Int(Self.nominalRate(device))) Hz"
            }
        }
        return "devices input \(Int(Self.nominalRate(input))) Hz, output \(Int(Self.nominalRate(output))) Hz, unit \(unit)"
    }

    /// The default devices, their rates, and the engine's formats now.
    private func currentShape() -> Shape {
        let input = Self.defaultDevice(kAudioHardwarePropertyDefaultInputDevice)
        let output = Self.defaultDevice(kAudioHardwarePropertyDefaultOutputDevice)
        let now = Formats(input: engine.inputNode.outputFormat(forBus: 0), output: engine.outputNode.outputFormat(forBus: 0))
        return Shape(input: input, output: output, inputRate: Self.nominalRate(input), outputRate: Self.nominalRate(output),
                     formats: now.description)
    }

    private static func defaultDevice(_ selector: AudioObjectPropertySelector) -> AudioObjectID {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &device) == noErr
        else { return AudioObjectID(kAudioObjectUnknown) }
        return device
    }

    private static func nominalRate(_ device: AudioObjectID) -> Double {
        guard device != kAudioObjectUnknown else { return 0 }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyNominalSampleRate,
                                                 mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var rate: Float64 = 0
        var size = UInt32(MemoryLayout<Float64>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &rate) == noErr else { return 0 }
        return rate
    }

    /// What shapes the microphone's level before the gate hears it, read
    /// only, at the call's start and after each change of device: whether
    /// voice processing's automatic gain control is on, the system's
    /// microphone mode (Control Centre's Mic Mode: standard, voice
    /// isolation, wide spectrum) and the one asked for, and what kind of
    /// device the input is, as a fixed word, never its name. Measured to
    /// choose the gate's levels from calls (2026-12-12); nothing is set.
    /// Since 2026-12-13 also how long the engine's start took, its formats,
    /// and whether the input device runs: a start that struggled is what a
    /// dead microphone followed.
    private func logInput(_ input: AVAudioInputNode, startTook: TimeInterval) {
        let gain = input.isVoiceProcessingAGCEnabled ? "on" : "off"
        let active = Self.word(AVCaptureDevice.activeMicrophoneMode)
        let preferred = Self.word(AVCaptureDevice.preferredMicrophoneMode)
        Self.log.notice("audio: input gain control \(gain, privacy: .public), microphone mode \(active, privacy: .public) (preferred \(preferred, privacy: .public)), device \(Self.inputTransport(), privacy: .public), started in \(Int(startTook * 1000), privacy: .public) ms, \(self.formats.description, privacy: .public), input running \(Self.inputRunsWord(), privacy: .public), \(self.deviceRates(), privacy: .public)")
    }

    private static func word(_ mode: AVCaptureDevice.MicrophoneMode) -> String {
        switch mode {
        case .standard: "standard"
        case .voiceIsolation: "voice-isolation"
        case .wideSpectrum: "wide-spectrum"
        @unknown default: "other"
        }
    }

    /// The default input device's transport, as one fixed word.
    private static func inputTransport() -> String {
        transport(of: defaultDevice(kAudioHardwarePropertyDefaultInputDevice))
    }

    /// A device's transport, as one fixed word.
    private static func transport(of device: AudioObjectID) -> String {
        guard device != kAudioObjectUnknown else { return "unknown" }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &transport) == noErr else { return "unknown" }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "built-in"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "Bluetooth"
        case kAudioDeviceTransportTypeUSB: return "USB"
        default: return "other"
        }
    }

    /// What a call that can't open the microphone or the speakers says.
    static let noDevice = "The microphone or speakers aren't available. Check Sound in System Settings, then call again."

    /// A format the engine can be connected with: a rate and channels. What
    /// a missing device reads is neither (`build`).
    private static func require(_ format: AVAudioFormat, _ side: String) throws {
        guard format.sampleRate > 0, format.channelCount > 0 else {
            log.notice("audio: no usable \(side, privacy: .public) format (\(Int(format.sampleRate), privacy: .public) Hz \(format.channelCount, privacy: .public) ch)")
            throw VoiceCallError(noDevice)
        }
    }

    /// Both taps off. The player's only while it is on an engine: on a
    /// node on none, removing a tap raises an exception ("NULL != engine",
    /// measured 2026-12-12), as for a call whose sound never started (a
    /// ring declined) or a build that failed before the player was on it.
    private func removeTaps() {
        if built { engine.inputNode.removeTap(onBus: 0) }
        if player.engine != nil { player.removeTap(onBus: 0) }
    }

    /// The call's end: everything stopped, and the engine let go
    /// (`letGo`), so nothing that keeps this call keeps its microphone.
    func stop() {
        isStarted = false
        closed = true
        preparing?.cancel()
        preparing = nil
        preparedShape = nil
        // The engine is the build queue's until it is back: the build lets
        // go of it then (`buildOffMain`).
        guard !buildingOffMain else { return }
        switchWork?.cancel()
        switchWork = nil
        switching = nil
        stopObserving()
        removeTaps()
        stopPlayer()
        engine.stop()
        letGo()
    }

    /// The engine and its player let go for fresh ones never built, whose
    /// input node is never asked for: the voice-processing unit goes with
    /// the old engine, here, on main. Until 2026-12-13 a finished call's
    /// engine lived as long as the call did, and a menu kept one call
    /// alive into the next (`MenuBarItem.addCallItems`): letting go of it
    /// then stopped the live call's engine, two seconds of hearing lost,
    /// and while it lived new calls' engines stopped at each start.
    private func letGo() {
        guard built else { return }
        // Being built on the build queue: let go once it is back
        // (`buildOffMain`), never under it.
        guard !buildingOffMain else {
            giveUpBuild = true
            return
        }
        // Only an engine that ran held the devices: one made ready and let
        // go unused leaves the next call nothing to wait for.
        let ran = startedAt != nil || startTried
        stopObserving()
        liveBuild.withLock { $0 = 0 }
        removeTaps()
        engine.stop()
        engine = AVAudioEngine()
        player = AVAudioPlayerNode()
        built = false
        heldAtPause = nil
        startedAt = nil
        startTried = false
        shape = nil
        if Self.voiceProcessing === self { Self.voiceProcessing = nil }
        if ran { Self.soundPlayed("the last call") }
    }

    // MARK: A change of device. Main thread.

    /// The device's formats as the engine was last built, for the log: the
    /// microphone's side after voice processing, and the speakers'.
    struct Formats {
        var input: AVAudioFormat?
        var output: AVAudioFormat?

        var description: String {
            func one(_ format: AVAudioFormat?) -> String {
                format.map { "\(Int($0.sampleRate)) Hz \($0.channelCount) ch" } ?? "-"
            }
            return "input \(one(input)), output \(one(output))"
        }
    }
    private(set) var formats = Formats()

    /// A switch began (the engine is down: what plays is cut, the
    /// microphone gone); the microphone is heard again on a new engine
    /// (`microphoneBack`: listening carries on); a change came after that
    /// and the new engine is down too (`cutAgain`: the microphone is gone
    /// again); it is done (the device has been quiet for `quietBeforeVoice`:
    /// the voice carries on); or it failed twice (the call can't go on).
    enum SwitchEvent { case began, microphoneBack, cutAgain, done, failed }
    var onSwitch: ((SwitchEvent) -> Void)?

    /// How long after the last change notification the engine is built
    /// again. The notifications of one change come in a burst (connecting
    /// a Bluetooth headset posts several as its routes and formats settle),
    /// and the documentation gives no time to wait; building too early
    /// costs only another rebuild, as the new engine posts its own
    /// notification when the device changes again. Half a second absorbs a
    /// burst and keeps a wired switch short.
    static let settle: TimeInterval = 0.5
    /// The settle for a change that comes after a rebuild in the same
    /// switch, or within `recentSwitch` of the last switch: the device is
    /// still moving, so it is given longer before the next engine.
    static let settleAgain: TimeInterval = 1
    static let recentSwitch: TimeInterval = 5
    /// The settle for a change after which the default devices, their
    /// rates and the engine's formats read as before: long enough for the
    /// notification that follows an engine found stopped by itself (98 to
    /// 102 ms later on 2026-12-12), then the same engine is started again
    /// (`restart`) instead of a new one built.
    static let settleSame: TimeInterval = 0.25
    /// How long a restarted engine has to hand over its first microphone
    /// buffer before a new one is built instead: a started engine's first
    /// buffer came 100 to 150 ms after its start on 2026-12-12.
    static let microphoneWithinRestart: TimeInterval = 0.5
    /// How long the device must have been quiet (no change notification)
    /// before the voice carries on. AirPods connecting in the first call
    /// (2026-12-11) posted the change at 0, 0.115, 2.004 and 4.202 s: with
    /// the voice back as soon as the microphone was, each of the later two
    /// would have been a switch of its own, the sentence cut and said again
    /// each time. The gaps were 1.9 and 2.2 s, so 2.5 s of quiet. Listening
    /// doesn't wait for it: the microphone's buffers go to the listener as
    /// soon as the new engine hands them over, and hearing the user sooner
    /// costs nothing.
    static let quietBeforeVoice: TimeInterval = 2.5
    /// After a failed try, how long before the second: a device still
    /// settling has had about two seconds by then.
    static let retryAfter: TimeInterval = 1.5
    /// How long a started engine has to hand over its first microphone
    /// buffer before the try counts as failed: a started engine whose
    /// microphone stays silent is the very failure this is for. Twice that
    /// while the engine says it is running: a Bluetooth hands-free link may
    /// be slow to start, and two misses end the call. Neither is measured.
    static let microphoneWithin: TimeInterval = 2
    static let microphoneWithinRunning: TimeInterval = 4
    /// The longest a switch may go without a working microphone, from the
    /// first change or from when the microphone was last heard: a device
    /// that never comes back ends the call rather than leaving it
    /// switching for ever. Until the review of 2026-12-12 it ran from the
    /// first change, and with the voice waiting `quietBeforeVoice`, a link
    /// that flapped every 2 s ended a call that had a microphone most of
    /// the time.
    static let switchLimit: TimeInterval = 10
    /// The longest one switch lasts while the microphone keeps coming
    /// back: at it the voice carries on if the microphone is back (or as
    /// soon as it is), and later changes are a new switch. The call
    /// doesn't end for it.
    static let switchCap: TimeInterval = 30

    /// The switch under way: when it began, the formats before it, the
    /// failed tries since the last change notification, and the changes
    /// seen. Nil when none is.
    private struct Switching {
        let began: Date
        let before: Formats
        var failures = 0
        var tries = 0
        var changes = 1
        /// When the last change notification came.
        var lastChange: Date
        /// The microphone is heard on the engine built in this switch.
        var microphoneBack = false
        /// When the microphone was last heard: the first change, or a
        /// later one that cut an engine whose microphone was working.
        var microphoneLastHeard: Date
        /// The microphone's buffer count when the engine of this switch
        /// was built, nil before one is: buffers past it mean the new
        /// engine's microphone was heard, whether or not
        /// `waitForMicrophone` has looked yet.
        var heardAtRebuild: Int?
        /// The last change found the default devices, their rates and the
        /// engine's formats as before (`Shape`).
        var same = false
        /// The same engine was started again in this switch, and whether
        /// the try under way is that (`restart`): once a switch.
        var restarted = false
        var restarting = false
        /// Changes that came within `ownStart` of a start, nothing changed.
        var ownStops = 0
    }
    /// When the last switch was done, for `settleAgain`.
    private var lastSwitchDone: Date?
    private var switching: Switching?
    private var switchWork: DispatchWorkItem?
    private var changeObserver: NSObjectProtocol?

    /// From a change until the microphone is heard on the new engine: the
    /// player plays nothing, and its clock holds (`continueClock`).
    var isSwitching: Bool { switching != nil }

    /// The engine, running: false from the moment it stops itself, before
    /// the main thread hears of the change.
    var isRunning: Bool { switching == nil && engine.isRunning }

    private func observeChanges() {
        stopObserving()
        let id = ObjectIdentifier(engine)
        // Never touch the engine here: the notification comes on an
        // internal queue, and the documentation says tearing the engine
        // down from its handler can deadlock.
        changeObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, ObjectIdentifier(self.engine) == id else { return }
                self.changed("a change notification")
            }
        }
    }

    private func stopObserving() {
        if let changeObserver { NotificationCenter.default.removeObserver(changeObserver) }
        changeObserver = nil
    }

    /// A played-back callback came while the engine wasn't running and no
    /// switch was under way: the engine stopped by itself (stopping flushes
    /// every scheduled buffer's callback, measured 2026-12-12). Carried
    /// through as a change of device: the only way back is a new engine.
    func stoppedByItself() {
        changed("stopped by itself")
    }

    /// The device changed under the engine, or it stopped: everything on it
    /// is cut at once (`cut`), and it is built again once the changes have
    /// settled (`settle`). Later changes in the same switch start the wait
    /// again and forget earlier failures: the device has moved on since.
    private func changed(_ why: String) {
        guard isStarted else { return }
        // The engine is the build queue's: handled once it is back
        // (`replayChange`).
        if buildingOffMain {
            changeDuringBuild = why
            return
        }
        // Read before anything is cut: the devices and formats now against
        // those the engine was built on, and how long it had run.
        let now = currentShape()
        let same = shape.map { now == $0 } ?? false
        let ran = startedAt.map { Date().timeIntervalSince($0) }
        let own = VoiceText.ownStop(same: same, ranFor: ran)
        // Told late of the set-up's own changes: the engine started after
        // them, and runs. Cutting it here was what failed the calls of
        // 2026-12-22 and 23. A switch under way goes on waiting for its
        // microphone, so its next step (`switchWork`) is left alone.
        if VoiceText.changeIsFromSetUp(ownStop: own, engineRunning: engine.isRunning,
                                       sameDevicesAsBuilt: shapeAtBuild.map { now.sameDevices(as: $0) } ?? false) {
            VoiceAudio.log.notice("audio: a change from before the engine's start (\(why, privacy: .public), handled \(Int((ran ?? 0) * 1000), privacy: .public) ms after it), the engine runs on")
            return
        }
        switchWork?.cancel()
        let how = (same ? ", the same devices and formats" : "")
            + (own ? ", \(Int((ran ?? 0) * 1000)) ms after the engine started" : "")
        let settle: TimeInterval
        if var current = switching {
            current.changes += 1
            current.failures = 0
            current.lastChange = Date()
            current.same = same
            if own { current.ownStops += 1 }
            // Its microphone heard, even if `waitForMicrophone` hasn't
            // looked yet: the listener has its buffers, and must be cut
            // too (until the review of 2026-12-12, only once it had).
            let wasBack = current.microphoneBack
                || current.heardAtRebuild.map { micBuffers.withLock { $0 } > $0 } ?? false
            current.microphoneBack = false
            current.heardAtRebuild = nil
            if wasBack { current.microphoneLastHeard = Date() }
            settle = current.tries > 0 ? Self.settleAgain : same ? Self.settleSame : Self.settle
            switching = current
            // A new engine already up, waiting for its microphone or for
            // the quiet: down again too.
            cut()
            VoiceAudio.log.notice("audio: another change in the switch (\(current.changes, privacy: .public) so far, \(why, privacy: .public)\(how, privacy: .public)), building again in \(Int(settle * 1000), privacy: .public) ms")
            if wasBack { onSwitch?(.cutAgain) }
            // The engine answers each start by stopping, and nothing
            // changed: another build would be answered the same way.
            if VoiceText.switchGivesUp(ownStops: current.ownStops) {
                switchWork?.cancel()
                return giveUp("the engine stopped at its start \(current.ownStops) times, nothing changed")
            }
        } else {
            let recent = lastSwitchDone.map { Date().timeIntervalSince($0) < Self.recentSwitch } ?? false
            settle = same ? Self.settleSame : recent ? Self.settleAgain : Self.settle
            VoiceAudio.log.notice("audio: the device changed (\(why, privacy: .public), engine running: \(self.engine.isRunning ? "yes" : "no", privacy: .public)\(recent ? ", soon after the last switch" : "", privacy: .public)\(how, privacy: .public)), switching from \(self.formats.description, privacy: .public), \(self.deviceRates(), privacy: .public)")
            var current = Switching(began: Date(), before: formats, lastChange: Date(), microphoneLastHeard: Date())
            current.same = same
            current.ownStops = own ? 1 : 0
            switching = current
            cut()
            onSwitch?(.began)
        }
        later(settle) { [weak self] in self?.tryRebuild() }
    }

    /// Everything on the engine stopped: the taps, the player, the engine
    /// (stopped already, by itself; stopped again in case it wasn't). The
    /// player's scheduled buffers are dropped with it, and their callbacks
    /// come as if played: `VoiceSpeaker.cut` ignores them. The meters read
    /// nothing.
    private func cut() {
        liveBuild.withLock { $0 = 0 }
        pausing?.cancel()
        pausing = nil
        removeTaps()
        engine.stop()
        micLevel.withLock { $0 = -160 }
        voiceLevel.withLock { $0 = -160 }
    }

    private func later(_ seconds: TimeInterval, _ body: @escaping () -> Void) {
        let work = DispatchWorkItem(block: body)
        switchWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    private func tryRebuild() {
        guard isStarted, var current = switching else { return }
        guard Date().timeIntervalSince(current.microphoneLastHeard) < Self.switchLimit else {
            return giveUp("no microphone for \(Int(Self.switchLimit)) s")
        }
        current.tries += 1
        let heard = micBuffers.withLock { $0 }
        current.heardAtRebuild = heard
        // Nothing a new engine is for changed: the same one started again,
        // once a switch, without the second of setting up voice processing
        // (`restart`). Anything else, or that failing, builds a new one.
        let inPlace = VoiceText.restartsInPlace(same: current.same, restarted: current.restarted, ownStops: current.ownStops)
        current.restarted = current.restarted || inPlace
        current.restarting = inPlace
        switching = current
        if inPlace {
            do {
                try restart()
                VoiceAudio.log.notice("audio: the same devices and formats, the engine started again in place")
            } catch {
                return restartFailed("error \((error as NSError).code)")
            }
            return waitForMicrophone(after: heard, since: Date())
        }
        do {
            try rebuild()
        } catch {
            return failed(error is VoiceCallError ? "no usable format" : "error \((error as NSError).code)")
        }
        waitForMicrophone(after: heard, since: Date())
    }

    /// The same engine, taps on again and started (`begin`): what a change
    /// that changed nothing is answered with. What a rebuild protects
    /// against is a new device or a new rate under the engine: connections
    /// made at the old rate raise an exception or fail to start (-10875),
    /// and voice processing was set up for the old device. With the
    /// default devices, their rates and the engine's formats as before,
    /// neither is the case, and a rebuild costs 1.3 to 1.9 s of setting up
    /// voice processing again (2026-12-12) with no microphone. The player
    /// is stopped first, as a new one would be fresh.
    private func restart() throws {
        builds += 1
        let build = builds
        liveBuild.withLock { $0 = build }
        // A tone cut short is over: its completion mustn't stop the player
        // again once the voice is back on it.
        toneAlone = false
        player.stop()
        heldAtPause = nil
        let format = engine.inputNode.outputFormat(forBus: 0)
        try Self.require(format, "microphone")
        try begin(build: build, format: format)
    }

    /// The restart threw or its microphone stayed silent: a new engine
    /// now, as for any other change, without counting it as a failed try.
    private func restartFailed(_ why: String) {
        guard var current = switching else { return }
        current.restarting = false
        switching = current
        cut()
        VoiceAudio.log.notice("audio: the restart in place failed (\(why, privacy: .public)), building a new engine")
        later(0.05) { [weak self] in self?.tryRebuild() }
    }

    /// A new engine and player, built as at the call's start (`build`).
    /// Not the old engine restarted: voice processing is set up only on a
    /// stopped engine, and its formats are read fresh this way. The old
    /// one is stopped and let go here, on main, never in the notification's
    /// handler. Its taps are gone (`cut`), so nothing of it reaches the
    /// call. The clock and the duck carry over (`continueClock`, `volume`).
    private func rebuild() throws {
        stopObserving()
        removeTaps()
        // Stopped before it goes, so what it had scheduled calls back (a
        // tone's completion says the voice is quiet again); a node let go
        // playing may never call.
        toneAlone = false
        player.stop()
        engine.stop()
        engine = AVAudioEngine()
        player = AVAudioPlayerNode()
        heldAtPause = nil
        try build()
    }

    /// The new engine's microphone hands over a buffer: listening carries
    /// on, and the voice once the device has been quiet long enough
    /// (`waitForQuiet`). A try that started but whose microphone stays
    /// silent has failed.
    ///
    /// A buffer can come from a voice-processing unit whose microphone is
    /// dead (2026-12-13: silence at -82 dBFS for the rest of the call). An
    /// engine restarted in place is taken back only once the input device
    /// runs here too; until then, or when it never does, a new engine is
    /// built, which costs a second and a half and never ends the call. A
    /// new engine's buffers are taken as they are, the input's running
    /// logged beside them: a quiet room is never a failure.
    private func waitForMicrophone(after heard: Int, since started: Date) {
        guard var current = switching else { return }
        let inputRuns = Self.inputRunsWord()
        if micBuffers.withLock({ $0 }) > heard, !current.restarting || inputRuns != "no" {
            current.microphoneBack = true
            switching = current
            let took = Int(Date().timeIntervalSince(current.began) * 1000)
            VoiceAudio.log.notice("audio: the microphone is back \(took, privacy: .public) ms after the change (\(current.changes, privacy: .public) changes, try \(current.tries, privacy: .public)\(current.restarting ? ", in place" : "", privacy: .public), input running \(inputRuns, privacy: .public)), listening")
            onSwitch?(.microphoneBack)
            return waitForQuiet()
        }
        let limit = current.restarting ? Self.microphoneWithinRestart
            : engine.isRunning ? Self.microphoneWithinRunning : Self.microphoneWithin
        guard Date().timeIntervalSince(started) < limit else {
            if current.restarting {
                let why = micBuffers.withLock({ $0 }) > heard ? "the input device not running" : "no microphone audio"
                return restartFailed("\(why) \(Int(limit * 1000)) ms after the start")
            }
            cut()
            return failed("no microphone audio \(Int(limit * 1000)) ms after the start")
        }
        later(0.05) { [weak self] in self?.waitForMicrophone(after: heard, since: started) }
    }

    /// Done once no change has come for `quietBeforeVoice`, or the switch
    /// has lasted `switchCap`: the voice carries on. A change before then
    /// cuts the new engine too (`changed`), and this wait ends with it.
    private func waitForQuiet() {
        guard let current = switching, current.microphoneBack else { return }
        let now = Date()
        let left = Self.quietBeforeVoice - now.timeIntervalSince(current.lastChange)
        let capLeft = Self.switchCap - now.timeIntervalSince(current.began)
        guard left <= 0 || capLeft <= 0 else {
            return later(min(left, capLeft)) { [weak self] in self?.waitForQuiet() }
        }
        if left > 0 {
            VoiceAudio.log.notice("audio: changes for \(Int(Self.switchCap), privacy: .public) s, the microphone back: carrying on, a later change is a new switch")
        }
        switching = nil
        lastSwitchDone = Date()
        let took = Int(Date().timeIntervalSince(current.began) * 1000)
        VoiceAudio.log.notice("audio: switched in \(took, privacy: .public) ms (\(current.changes, privacy: .public) changes, try \(current.tries, privacy: .public)): \(current.before.description, privacy: .public) to \(self.formats.description, privacy: .public), \(self.deviceRates(), privacy: .public)")
        onSwitch?(.done)
    }

    /// One more try after `retryAfter`, or the call ends.
    private func failed(_ why: String) {
        guard var current = switching else { return }
        current.failures += 1
        switching = current
        guard current.failures >= 2 else {
            VoiceAudio.log.notice("audio: the switch failed (\(why, privacy: .public), try \(current.tries, privacy: .public)), trying again in \(Int(Self.retryAfter * 1000), privacy: .public) ms")
            return later(Self.retryAfter) { [weak self] in self?.tryRebuild() }
        }
        giveUp(why)
    }

    private func giveUp(_ why: String) {
        guard let current = switching else { return }
        let took = Int(Date().timeIntervalSince(current.began) * 1000)
        VoiceAudio.log.error("audio: the switch failed (\(why, privacy: .public), try \(current.tries, privacy: .public), \(took, privacy: .public) ms after the change), the call ends")
        onSwitch?(.failed)
    }

    // MARK: The player. Main thread.

    /// Not while switching: the player then belongs to an engine that is
    /// down, or to none yet.
    var isPlaying: Bool { switching == nil && player.isPlaying }

    func schedule(_ buffer: AVAudioPCMBuffer, whenPlayed: @escaping AVAudioPlayerNodeCompletionHandler) {
        toneAlone = false
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack, completionHandler: whenPlayed)
    }

    /// The ready tone is all the player has had since it started: once it
    /// has played, the player is stopped again, so the voice's first
    /// reply starts on a clock at 0 as it always has.
    private var toneAlone = false

    /// The call's ready tone (`VoiceText.callToneSamples`), through the
    /// voice's own player: out of the speakers the call uses, measured by
    /// the player's tap as the voice is, and in what voice processing
    /// takes away from the microphone. False when it can't play now (the
    /// engine down, the voice already playing). `played` on main once it
    /// has, or once it was dropped.
    func playTone(_ samples: [Float], played: @escaping () -> Void) -> Bool {
        guard isRunning, !player.isPlaying, !samples.isEmpty,
              let buffer = AVAudioPCMBuffer(pcmFormat: playFormat, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else { return false }
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        toneAlone = true
        player.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else { return played() }
                // The voice came meanwhile: it plays on after the tone.
                if self.toneAlone, self.isRunning { self.stopPlayer() }
                self.toneAlone = false
                played()
            }
        }
        playPlayer()
        return true
    }

    /// Plays, at its volume: full, or ducked. From a pause the mixer fades
    /// it in from silence (about 25 ms), so it doesn't click; a fade to a
    /// pause not yet done turns back from where it got to. Not while the
    /// engine is down: in the moment between it stopping itself and the
    /// main thread hearing of it, the speaker may still ask.
    func playPlayer() {
        guard isRunning else { return }
        pausing?.cancel()
        pausing = nil
        player.volume = volume
        player.play()
        heldAtPause = nil
    }

    /// After a switch: the clock reads `frame` until the new player has
    /// played past it, and counts on from there (`VoiceSpeaker.cut`: the
    /// start of the piece that was cut, played again from its start). Not
    /// paused: a pause the speaker keeps holds the new player unplayed.
    func continueClock(from frame: AVAudioFramePosition) {
        pausing?.cancel()
        pausing = nil
        heldAtPause = nil
        playedFloor = frame
        clockOffset = frame
    }

    /// Silent within `VoiceText.fadeToPause`, keeping what is scheduled:
    /// faded to nothing by the mixer, then paused. Paused at once, the
    /// sound stopped mid-swing, a click (`VoiceText.fadeToPause`). Where it
    /// was is read at the pause, and held: frames already handed to the
    /// output still play out, so the time is taken without the output's
    /// latency off. The fade's 30 ms are still played, at most a short
    /// word's start, and count as played.
    func pausePlayer() {
        // Switching, nothing plays: the speaker's pause keeps the new player
        // from starting.
        guard switching == nil, pausing == nil, heldAtPause == nil else { return }
        player.volume = 0
        let work = DispatchWorkItem { [weak self] in self?.pauseNow() }
        pausing = work
        DispatchQueue.main.asyncAfter(deadline: .now() + VoiceText.fadeToPause, execute: work)
    }

    private func pauseNow() {
        pausing = nil
        let at = max(playedFloor, sampleTime() ?? playedFloor)
        player.pause()
        heldAtPause = at
        playedFloor = at
    }

    /// Everything scheduled dropped, and the clock back to 0.
    func stopPlayer() {
        pausing?.cancel()
        pausing = nil
        // Nothing plays before the engine is back from the build queue,
        // and the player is the queue's until then (`buildingOffMain`).
        if !buildingOffMain { player.stop() }
        heldAtPause = nil
        playedFloor = 0
        clockOffset = 0
    }

    /// A fifth as loud, or back to full (`VoiceText.duckedVolume`): the
    /// mixer fades it there, about 20 ms down and 20 ms up, with nothing
    /// more on the audio thread. Paused or fading to a pause, the volume
    /// waits for `playPlayer`, as a fade run in silence would leave the
    /// resume to start at full volume mid-swing.
    func duck(_ on: Bool) {
        isDucked = on
        guard pausing == nil, heldAtPause == nil else { return }
        player.volume = volume
    }

    private var volume: Float { isDucked ? VoiceText.duckedVolume : 1 }

    /// The voice's level as it comes out, for the call's meter: the
    /// player's own (measured before the mixer), less the duck, or nothing
    /// once it fades to a pause. Main thread.
    var voiceLevelHeard: Float {
        let level = voiceLevel.withLock { $0 }
        // The player is the build queue's while it builds: nothing plays.
        guard !buildingOffMain else { return -160 }
        let gain = player.volume
        return gain > 0 ? level + 20 * log10(gain) : -160
    }

    /// How many frames the player has played since it last started, less what
    /// is still on its way to the speaker. While paused, where it was when
    /// paused; never less than it said before, until it is stopped; 0 once
    /// stopped. Main thread.
    ///
    /// It used to ask the player alone, which gives no time while paused
    /// (2026-12-11: `playerTime(forNodeTime:)` is nil then), so it answered 0
    /// in every barge-in: the mind was told nothing of the reply was heard,
    /// and the echo test saw only its first 0.3 s.
    var playedFrames: AVAudioFramePosition {
        if let heldAtPause { return heldAtPause }
        if buildingOffMain { return playedFloor }
        guard let time = sampleTime() else { return playedFloor }
        let latency = AVAudioFramePosition(engine.outputNode.presentationLatency * playFormat.sampleRate)
        playedFloor = max(playedFloor, time - latency)
        return playedFloor
    }

    /// The player's own sample time at its last render, from where its
    /// clock carries on (`clockOffset`), or nil when it has none (not
    /// playing, or switching: a stopped engine's player may still answer
    /// from before). A player on no engine (a build that failed) raises an
    /// exception when asked for its render time.
    private func sampleTime() -> AVAudioFramePosition? {
        guard switching == nil, player.engine != nil, let nodeTime = player.lastRenderTime, nodeTime.isSampleTimeValid,
              let playerTime = player.playerTime(forNodeTime: nodeTime) else { return nil }
        return clockOffset + playerTime.sampleTime
    }

    // MARK: - Audio thread

    /// The first channel of `buffer` as a buffer of its own, at the same rate.
    private static func firstChannel(of buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let source = buffer.floatChannelData,
              let format = AVAudioFormat(standardFormatWithSampleRate: buffer.format.sampleRate, channels: 1),
              let mono = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength),
              let target = mono.floatChannelData else { return nil }
        let frames = Int(buffer.frameLength)
        if buffer.format.isInterleaved {
            let stride = Int(buffer.format.channelCount)
            for frame in 0..<frames { target[0][frame] = source[0][frame * stride] }
        } else {
            target[0].update(from: source[0], count: frames)
        }
        mono.frameLength = buffer.frameLength
        return mono
    }

    /// The buffer's loudness, as RMS in dBFS (-160 for silence).
    private static func loudness(of buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return -160 }
        var sum: Float = 0
        for frame in 0..<Int(buffer.frameLength) { sum += data[frame] * data[frame] }
        let rms = (sum / Float(buffer.frameLength)).squareRoot()
        return rms > 0 ? 20 * log10(rms) : -160
    }

    /// The buffer's loudness window by window, in dBFS
    /// (`VoiceText.Gate.level(of:)`, the quieter half's RMS), written into
    /// `levels`; how many windows. The buffer is cut into
    /// `VoiceText.Gate.windows` nearly equal windows: the microphone hands
    /// over 100 ms at a time (measured 2026-12-11), too coarse for the gate
    /// to count a quarter second in. Not private: the replay of a recorded
    /// call (`scripts/replay-voice-turns.swift`) measures its audio with it.
    static func windowLoudness(of buffer: AVAudioPCMBuffer, into levels: UnsafeMutableBufferPointer<Float>) -> Int {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        let frames = Int(buffer.frameLength)
        let count = min(frames, levels.count, VoiceText.Gate.windows(in: Double(frames) / buffer.format.sampleRate))
        for window in 0..<count {
            let start = frames * window / count
            let end = frames * (window + 1) / count
            levels[window] = VoiceText.Gate.level(of: UnsafeBufferPointer(start: data + start, count: end - start))
        }
        return count
    }
}

/// One stretch of a call recorded, for judging the turn rules on real turns
/// (`scripts/replay-voice-turns.swift`, `docs/voice-call.md`, "Recording a
/// call"). Debug builds only, and only while the owner has Record This Call
/// on in the call's menu: off at every call's start, never stored.
///
/// What is recorded is what speech recognition is fed, at the moment it is
/// fed it (`VoiceListener`'s feeder): the microphone after voice processing
/// (echo cancellation), its first channel, converted to the analyzer's own
/// format. Mono, at the analyzer's rate, 16-bit integers or 32-bit floats as
/// the analyzer takes them, in a CAF file. Beside it, a text file of what
/// happened when, in seconds of the recording's own audio (`note`): fixed
/// words and numbers only, never words of the call, as the log. And a third,
/// the voice's own words (`noteVoice`): each piece it said, when it sounded
/// and what it said, for judging echo against it later; the one file of a
/// recording with words in it (the owner agreed, 2026-12-13: this Mac only,
/// Record This Call only). All under the data folder in `voice-recordings/`,
/// never sent anywhere, and removed once 30 days old (`sweep`, at the start
/// of each call).
///
/// Threads. `take` runs on the audio thread: it copies the buffer into a
/// ring made once, under a lock, and wakes the writer, and allocates nothing
/// and never waits on the disk. A full ring (the disk `ringSeconds` behind)
/// drops the buffer, counted and logged once, and it is written later as
/// silence of the same length, so the file's time stays the fed audio's and
/// memory never grows. `queue` owns the files: it drains the ring into the
/// audio file and writes the events. Everything else is main-thread.
@available(macOS 26.0, *)
final class VoiceRecorder: @unchecked Sendable {
    /// Where recordings go: never the repository, never a temp folder.
    static var folder: URL { DataDirectory.file("voice-recordings") }
    /// How long a recording is kept (`sweep`).
    static let keptFor: TimeInterval = 30 * 24 * 60 * 60
    /// How far the writer may fall behind before audio is dropped.
    static let ringSeconds: Double = 10
    /// Owns every recording's files, and the sweep. Not private: a test
    /// program stalls it to see audio dropped and counted.
    static let queue = DispatchQueue(label: "sh.wortel.voice-recording", qos: .utility)

    let audioURL: URL
    let eventsURL: URL
    let voiceURL: URL
    let rate: Double
    /// Where in the fed audio the recording began, as the main thread saw it
    /// when it was turned on: the events' zero until the first buffer comes
    /// with its own place (`State.origin`), at most a buffer later.
    private let startFed: Double

    /// The audio thread's side: the ring's place and fill, the silence owed
    /// for dropped buffers, what was dropped, and where the first buffer
    /// taken began in the fed audio. Under `state`'s lock.
    private struct State {
        var read = 0
        var count = 0
        var gap = 0
        var droppedBuffers = 0
        var droppedFrames = 0
        var origin: Double?
        var bufferFrames = 0
        var stopped = false
    }
    private let state = OSAllocatedUnfairLock(initialState: State())
    private let ring: UnsafeMutablePointer<Float>
    private let capacity: Int

    // The writer's side, only ever touched on `queue`.
    private var file: AVAudioFile?
    private var events: FileHandle?
    private var voice: FileHandle?
    private let chunk: AVAudioPCMBuffer
    private let wake: DispatchSourceUserDataAdd
    private var written = 0
    private var toldDropped = false
    private var toldBuffers = false
    private var quitObserver: NSObjectProtocol?

    /// A new recording in `folder`, of buffers in `format` (the analyzer's:
    /// mono, 16-bit integers or 32-bit floats). `startFed` is where in the
    /// fed audio it starts, `setup` the first events line's numbers (rate,
    /// pause, language: no words). Main thread.
    init(folder: URL, format: AVAudioFormat, startFed: Double, setup: String, now: Date = Date()) throws {
        let bits: Int
        switch format.commonFormat {
        case .pcmFormatInt16: bits = 16
        case .pcmFormatFloat32: bits = 32
        default: throw VoiceCallError("Can't record speech recognition's audio format.")
        }
        guard format.channelCount == 1 else { throw VoiceCallError("Can't record audio of more than one channel.") }
        rate = format.sampleRate
        self.startFed = startFed
        let files = FileManager.default
        try files.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Self.stamp(now)
        var name = stamp
        var tries = 1
        while files.fileExists(atPath: folder.appendingPathComponent(name + ".caf").path) {
            tries += 1
            name = "\(stamp)-\(tries)"
        }
        audioURL = folder.appendingPathComponent(name + ".caf")
        eventsURL = folder.appendingPathComponent(name + "-events.txt")
        voiceURL = folder.appendingPathComponent(name + "-voice.txt")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: rate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: bits,
            AVLinearPCMIsFloatKey: bits == 32,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
        let file = try AVAudioFile(forWriting: audioURL, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        guard files.createFile(atPath: eventsURL.path, contents: nil),
              let events = FileHandle(forWritingAtPath: eventsURL.path) else {
            file.close()
            try? files.removeItem(at: audioURL)
            throw VoiceCallError("Couldn't make the recording's events file.")
        }
        guard let chunkFormat = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1),
              let chunk = AVAudioPCMBuffer(pcmFormat: chunkFormat, frameCapacity: AVAudioFrameCount(rate)) else {
            file.close()
            try? events.close()
            throw VoiceCallError("Couldn't make the recording's buffer.")
        }
        self.file = file
        self.events = events
        // The voice's words: none of the call's own without it, so a file
        // that can't be made only leaves them out.
        if files.createFile(atPath: voiceURL.path, contents: nil), let voice = FileHandle(forWritingAtPath: voiceURL.path) {
            let header = """
                # What the voice said in \(audioURL.lastPathComponent): each line the seconds into it a piece
                # began to sound and stopped, `said` or `cut` (stopped before its end), then its words.

                """
            try? voice.write(contentsOf: Data(header.utf8))
            self.voice = voice
        }
        self.chunk = chunk
        capacity = Int(rate * Self.ringSeconds)
        ring = .allocate(capacity: capacity)
        ring.initialize(repeating: 0, count: capacity)
        wake = DispatchSource.makeUserDataAddSource(queue: Self.queue)
        let header = """
            # A voice call, recorded: what speech recognition was fed, and what happened when.
            # Each line: seconds into \(audioURL.lastPathComponent), then the event. No words of the call.
            0.000 setup \(setup) bits=\(bits)\(bits == 32 ? " float" : "")

            """
        // The throwing write: the old `write(_:)` raises an exception no
        // `catch` can take when the disk is full, and the app goes down
        // (2026-12-12 review; the disk had filled that day). A failure here
        // shows at the first line written on `queue`, which drops the file.
        try? events.write(contentsOf: Data(header.utf8))
        wake.setEventHandler { [weak self] in self?.drain() }
        wake.activate()
        // A quit leaves a closed file too: the call isn't ended at a quit,
        // so the recording waits for its writer here, a moment at most.
        quitObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.stop(waitUpTo: 2) }
        VoiceAudio.log.notice("recording: started, \(Int(self.rate), privacy: .public) Hz, \(bits, privacy: .public)-bit")
    }

    deinit {
        ring.deallocate()
    }

    /// "2026-12-11-143012": a recording's name, and where it sorts.
    static func stamp(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d-%02d-%02d-%02d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
                      parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }

    /// A buffer the analyzer was just fed, and where in the fed audio it
    /// began. Audio thread: a copy into the ring and a wake, no allocation,
    /// no wait on the disk. Taken after `stop`: ignored.
    func take(_ buffer: AVAudioPCMBuffer, fedStart: Double) {
        let frames = Int(buffer.frameLength)
        guard frames > 0 else { return }
        let floats = buffer.floatChannelData?[0]
        let ints = buffer.int16ChannelData?[0]
        guard floats != nil || ints != nil else { return }
        let taken = state.withLockUnchecked { s -> Bool in
            guard !s.stopped else { return false }
            if s.origin == nil {
                s.origin = fedStart
                s.bufferFrames = frames
            }
            // Silence owed for buffers dropped before this one comes first.
            var free = capacity - s.count
            if s.gap > 0 {
                let zeros = min(s.gap, free)
                fill(at: (s.read + s.count) % capacity, count: zeros) { target, _, n in target.update(repeating: 0, count: n) }
                s.count += zeros
                s.gap -= zeros
                free -= zeros
            }
            guard s.gap == 0, frames <= free else {
                s.gap += frames
                s.droppedBuffers += 1
                s.droppedFrames += frames
                return true
            }
            fill(at: (s.read + s.count) % capacity, count: frames) { target, offset, n in
                if let floats {
                    target.update(from: floats + offset, count: n)
                } else if let ints {
                    for index in 0..<n { target[index] = Float(ints[offset + index]) / 32_768 }
                }
            }
            s.count += frames
            return true
        }
        if taken { wake.add(data: 1) }
    }

    /// `count` frames of the ring from `start`, in at most two runs as it
    /// wraps: `body(target, offset into the source, frames)`.
    private func fill(at start: Int, count: Int, _ body: (UnsafeMutablePointer<Float>, Int, Int) -> Void) {
        let first = min(count, capacity - start)
        if first > 0 { body(ring + start, 0, first) }
        if count > first { body(ring, first, count - first) }
    }

    /// A line in the events file: `event` at `at` in the fed audio. Fixed
    /// words and numbers only. Main thread; written on `queue`.
    func note(_ event: String, at: Double) {
        Self.queue.async { [self] in
            let origin = state.withLock { $0.origin } ?? startFed
            write(String(format: "%.3f ", at - origin) + event + "\n")
        }
    }

    /// A piece the voice said, from `from` to `to` in the fed audio, and
    /// its words, for the voice file; `cut` when it was stopped before its
    /// end. Its start is its end less how long it sounded, so a pause for
    /// a sound in the middle moves it later than it was. Main thread;
    /// written on `queue`.
    func noteVoice(_ text: String, from: Double, to: Double, cut: Bool) {
        let words = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        Self.queue.async { [self] in
            guard let voice else { return }
            let origin = state.withLock { $0.origin } ?? startFed
            let line = String(format: "%.3f %.3f %@ ", max(0, from - origin), max(0, to - origin), cut ? "cut" : "said") + words + "\n"
            if (try? voice.write(contentsOf: Data(line.utf8))) == nil {
                try? voice.close()
                self.voice = nil
            }
        }
    }

    private func write(_ line: String) {
        guard let events else { return }
        do {
            try events.write(contentsOf: Data(line.utf8))
        } catch {
            // The disk refused: no more events, the audio goes on as it can.
            VoiceAudio.log.error("recording: writing the events failed, the rest are not written")
            try? events.close()
            self.events = nil
        }
    }

    /// Everything in the ring to the file. On `queue`.
    private func drain() {
        guard let file else { return }
        let (frames, dropped) = state.withLock { ($0.bufferFrames, $0.droppedBuffers) }
        if !toldBuffers, frames > 0 {
            toldBuffers = true
            write(String(format: "0.000 buffers seconds=%.3f\n", Double(frames) / rate))
        }
        if !toldDropped, dropped > 0 {
            toldDropped = true
            VoiceAudio.log.notice("recording: the disk fell behind, audio is dropped and written as silence")
        }
        while true {
            let (start, count) = state.withLock { ($0.read, $0.count) }
            guard count > 0 else { return }
            let n = min(count, Int(chunk.frameCapacity))
            // The writer's own copy, outside the lock: the audio thread only
            // writes past what is filled.
            let target = chunk.floatChannelData![0]
            let first = min(n, capacity - start)
            target.update(from: ring + start, count: first)
            if n > first { (target + first).update(from: ring, count: n - first) }
            chunk.frameLength = AVAudioFrameCount(n)
            do {
                try file.write(from: chunk)
            } catch {
                // The disk refused: nothing more is written, and the file
                // is closed at the stop as it is.
                VoiceAudio.log.error("recording: writing failed, the rest is not recorded")
                self.file = nil
                return
            }
            written += n
            state.withLock {
                $0.read = ($0.read + n) % capacity
                $0.count -= n
            }
        }
    }

    /// Ends the recording: no more is taken, what is in the ring and the
    /// silence owed are written, and both files closed, on `queue`. With
    /// `waitUpTo`, this waits that long for it (a quit). Main thread.
    func stop(waitUpTo wait: TimeInterval? = nil) {
        let first = state.withLock { s -> Bool in
            defer { s.stopped = true }
            return !s.stopped
        }
        guard first else { return }
        if let quitObserver { NotificationCenter.default.removeObserver(quitObserver) }
        quitObserver = nil
        let done = DispatchSemaphore(value: 0)
        Self.queue.async { [self] in
            drain()
            let (gap, dropped) = state.withLock { ($0.gap, $0.droppedBuffers) }
            if gap > 0, let file {
                // The silence owed, so the file is as long as what was fed.
                var left = gap
                chunk.floatChannelData![0].update(repeating: 0, count: Int(chunk.frameCapacity))
                while left > 0 {
                    let n = min(left, Int(chunk.frameCapacity))
                    chunk.frameLength = AVAudioFrameCount(n)
                    guard (try? file.write(from: chunk)) != nil else { break }
                    written += n
                    left -= n
                }
            }
            wake.cancel()
            file?.close()
            file = nil
            let seconds = Double(written) / rate
            write(String(format: "%.3f end seconds=%.3f dropped=%d\n", seconds, seconds, dropped))
            try? events?.close()
            events = nil
            try? voice?.close()
            voice = nil
            let bytes = (try? FileManager.default.attributesOfItem(atPath: audioURL.path)[.size] as? Int) ?? 0
            VoiceAudio.log.notice("recording: stopped, \(String(format: "%.1f", seconds), privacy: .public) s, \(bytes, privacy: .public) bytes, \(dropped, privacy: .public) buffers dropped")
            done.signal()
        }
        if let wait { _ = done.wait(timeout: .now() + wait) }
    }

    /// Removes every recording in `folder` last written `age` ago or more:
    /// only the files a recording is made of (`stamp`'s names, `.caf`,
    /// `-events.txt` and `-voice.txt`), so a marks file the owner wrote
    /// beside one stays.
    /// Removed, not moved to the Trash: Wortel made them for itself, and
    /// `../../docs/decisions.md` says how old they may get. On `queue`.
    static func sweep(folder: URL = folder, olderThan age: TimeInterval = keptFor, now: Date = Date()) {
        let files = FileManager.default
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        guard let names = try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys)) else { return }
        let cutoff = now.addingTimeInterval(-age)
        for url in names where isRecording(url.lastPathComponent) {
            guard let date = try? url.resourceValues(forKeys: keys).contentModificationDate, date <= cutoff else { continue }
            try? files.removeItem(at: url)
        }
    }

    /// Whether `name` is one of a recording's files.
    static func isRecording(_ name: String) -> Bool {
        name.wholeMatch(of: #/\d{4}-\d{2}-\d{2}-\d{6}(-\d+)?(\.caf|-events\.txt|-voice\.txt)/#) != nil
    }
}
