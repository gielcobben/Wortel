import AVFAudio
import Foundation

/// The voice of a call (`VoiceCall`): pieces of a reply, spoken one after
/// another as they arrive, made by a speech engine (`VoiceSpeechEngine`:
/// Apple's on-device synthesizer, or Supertonic 3 when it is chosen and
/// loaded), played through the call's engine (`VoiceAudio`) so the echo
/// cancellation hears it.
///
/// It keeps where each piece starts and how long it is in the player's frames,
/// so when the voice is cut off it can say what was heard and what wasn't
/// (`stop`). A piece still being made counts its frames so far.
///
/// Main thread, except what the speech engine hands back on its own thread
/// (`VoicePieceOutput`), gathered into chunks there and hopping to main with
/// each. A `generation` that moves on with every stop drops what was still
/// on its way from before.
@available(macOS 26.0, *)
@MainActor
final class VoiceSpeaker {
    private let audio: VoiceAudio
    /// Apple's synthesizer: what makes every piece the chosen engine
    /// can't, and every piece when none other was chosen.
    private let apple: AppleSpeechEngine
    /// The Apple voice it speaks with: the one for the call's language,
    /// changed with the language (`speak(in:)`).
    var voice: AVSpeechSynthesisVoice? { apple.voice }
    /// The engine chosen in Settings, when it isn't Apple's
    /// (`VoiceSpeaking`): it speaks once it has loaded, a reply at a time,
    /// so a reply is never in two voices.
    private var chosen: VoiceSupertonicEngine?
    /// The chosen engine, for the card's menu to list and change its voice.
    var chosenEngine: VoiceSupertonicEngine? { chosen }
    /// Whether the reply in progress is the chosen engine's: decided as
    /// it begins (`beginReply`), by whether the engine is ready then.
    private var replyUsesChosen = false
    /// Pieces the chosen engine couldn't make, by number: made by Apple's
    /// instead, again too if a change of device has them made again.
    private var madeByApple: Set<Int> = []
    /// The voice's name, for the call's status: the chosen engine's when
    /// there is one, even before it has loaded.
    var voiceName: String {
        guard let chosen else { return voice?.name ?? "the default voice" }
        return "Supertonic 3, \(VoiceSpeaking.supertonicVoiceName(chosen.voice))"
    }

    /// One piece of a reply, once it has been handed to the engine.
    private struct Scheduled {
        let text: String
        let start: AVAudioFramePosition
        var frames: AVAudioFramePosition
        var finishedMaking = false
        /// Its number in `piecesSaid`, and its buffers still to be played.
        let number: Int
        var inFlight = 0
        /// Where each word starts, in the player's frames from `start`, and
        /// where it ends in `text`: the engine's word marks, if it has them.
        var words: [Word] = []
        /// Where each word likely starts, for a piece made whole with no
        /// marks (`VoiceText.estimatedWordStarts`): read as marks are.
        var estimated: [Word] = []
    }

    struct Word {
        let offset: AVAudioFramePosition
        let end: String.Index
    }

    private var waiting: [(text: String, number: Int)] = []
    private var scheduled: [Scheduled] = []
    private var making = false
    private var replyFinished = true
    private var buffersInFlight = 0
    private var generation = 0
    /// Paused by a sound over the voice (`pause`), until `resume` or `stop`.
    private(set) var isPaused = false {
        didSet { if oldValue || isHeld, !isUndecided { onSettled?() } }
    }
    /// Held: the reply's audio is made but doesn't start playing, while a
    /// sound in the room says whether the user is taking the turn back
    /// (`hold`). Ends by `release`, which plays it, or by `stop`, which
    /// drops it. A held reply that finishes with nothing to play stays held
    /// until one of them, so whatever waits for it to finish (a hang-up)
    /// waits for the sound to be judged too.
    private(set) var isHeld = false {
        didSet { if oldValue || isPaused, !isUndecided { onSettled?() } }
    }
    /// Ducked by a sound over the voice (`duck`): playing on, a fifth as
    /// loud, until `resume`, `pause` or `stop`.
    private(set) var isDucked = false {
        didSet { if oldValue, !isUndecided { onSettled?() } }
    }
    /// Where the player was each time it gave way (ducked, or paused
    /// without a duck first) in this reply, and where it came back up
    /// (`resume`; nil while it still gives way): what played between was
    /// played over the user, so `stop` doesn't count it as heard. Only the
    /// first stretch was kept until 2026-12-11, and `resume` cleared it, so
    /// a stop after a cough counted the ducked words as heard.
    private var gaveWay: [(from: AVAudioFramePosition, to: AVAudioFramePosition?)] = []
    /// When the voice last began to give way, while it does: pieces whose
    /// end played then were played under the user (`resume`).
    private var gaveWayAt: Date?
    /// The reply in progress is a line of the call's own (`announce`: "I'm
    /// listening.", "I'm here.", an error said aloud), not the mind's: a
    /// stop over it tells the mind nothing, and words with the gate shut
    /// don't stop it (`VoiceCall`).
    private(set) var isOwnLine = false
    /// Paused, held or ducked: whether the reply will be heard isn't
    /// settled yet. Acting tools wait (`VoiceText.toolDecision`), and so
    /// does a hang-up the reply asked for (`VoiceCall.carryOutAfterSpeaking`).
    /// Switching too (`cut`): the user can't be heard then, so nothing may
    /// go ahead on their silence. And suspended (the call's pause,
    /// `suspend`): nothing goes ahead until the person is back.
    var isUndecided: Bool { isPaused || isHeld || isDucked || isSwitching || isSuspended }
    /// The call is paused (`suspend`), until `unsuspend` or `stop`: nothing
    /// is made or played, and the reply waits from the start of the piece
    /// it was cut in. Not the barge-in's `isPaused`, which keeps the audio.
    private(set) var isSuspended = false
    /// When the suspension began, for the cancel windows it cut
    /// (`unsuspend`).
    private var suspendBegan: Date?
    /// What of the reply was heard before the suspension: the pieces over,
    /// whole, which stay heard, and the start of the piece cut, which is
    /// heard only if the reply is stopped before it plays again (`stop`).
    private var heardBeforeSuspend = ""
    private var heardOfPieceCut = ""
    /// The sound device changed under the call (`cut`), until the new one
    /// is up (`carryOn`): nothing is made or played.
    private(set) var isSwitching = false
    /// When the switch began, for the cancel windows it cut (`carryOn`).
    private var switchBegan: Date?
    /// What of the reply had reached the microphone when a switch cut it:
    /// the echo test's words (`recentlySaid`, `saidSinceDuck`) until the
    /// piece played again has gone past it. Empty between replies.
    private var reachedBeforeCut = ""
    /// Ducked or paused by a sound over the voice: the call is judging it.
    var isGivingWay: Bool { isPaused || isDucked }

    /// The first chunk of a reply's audio has been made (`chunkFrames`, or a
    /// short piece whole): for the reply's timing line.
    var onFirstChunk: (() -> Void)?
    /// The first sound of a reply has been sent to the speaker.
    var onFirstAudio: (() -> Void)?
    /// Everything of the reply has been played.
    var onFinished: (() -> Void)?
    /// A pause or a hold has ended (`isUndecided` turned false): played on,
    /// or dropped. Once each time, even when both end together.
    var onSettled: (() -> Void)?
    /// More pieces have been played to the end, or dropped (`overAt`).
    var onPlayed: (() -> Void)?
    /// Sound started or stopped coming out (`isAudible`), for the gate's
    /// raised threshold and the echo rule (`VoiceListener.setVoiceAudible`).
    var onAudible: ((Bool) -> Void)?
    /// A piece has sounded to its end, or was stopped part way (`cut`):
    /// its words and how long it sounded, for a recording's voice file
    /// (`VoiceListener.noteVoice`).
    var onPieceSounded: ((_ text: String, _ seconds: Double, _ cut: Bool) -> Void)?
    /// The sentence a break was asked for (`breakAtSentenceEnd`) is ending:
    /// true when the call stopped the voice there, false to play on.
    var onBreakPoint: (() -> Bool)?

    /// Sound is really coming out: the player runs, not paused, with audio
    /// queued. Ducked counts: the voice still plays, a fifth as loud, and
    /// its echo is still to be kept out. False in a gap of a reply (the
    /// words before a tool played, the rest not come), while paused (from
    /// the start of the fade to silence) or held, and once it is over; true
    /// again when audio plays again. It used to be the call's own flag, set
    /// at a reply's first sound and cleared only at its end or a pause, so
    /// the gap after the words before a send kept the gate at its raised
    /// threshold, and a "no" at a normal voice in the cancel window opened
    /// nothing (2026-12-11). Also false for a moment when the player runs
    /// dry inside a piece (`gaps`).
    private(set) var isAudible = false

    private func noteAudible() {
        let now = audio.isPlaying && !isPaused && buffersInFlight > 0
        guard now != isAudible else { return }
        isAudible = now
        onAudible?(now)
    }

    /// Pieces handed to `say` in the call so far, numbered from 1 in order,
    /// and how many of them are over: played to the end, or dropped by a
    /// stop. They play in order, so these are the first `piecesOver`.
    /// For an acting tool, which waits until the words before it have been
    /// heard (`VoiceText.announcement`).
    private(set) var piecesSaid = 0
    private var piecesOver = 0
    /// When each piece of the reply in progress was over, by number.
    private var overTimes: [Int: Date] = [:]
    /// The number the reply in progress's first piece has, or will have.
    private var replyFirstPiece = 1
    /// The last sign of the voice moving: audio made or played, or a pause,
    /// a resume, a hold or a release. A tool waiting to be heard gives up
    /// after `VoiceText.stallLimit` without one.
    private(set) var lastProgress = Date()

    /// The words of the reply in progress so far, as a mark to wait on
    /// (`overAt`): the number of its last piece, or nil when it has said
    /// nothing yet.
    var saidSoFar: Int? { piecesSaid >= replyFirstPiece ? piecesSaid : nil }

    /// When the pieces up to `mark` were all over (played, or dropped), or
    /// nil while some are still to come.
    func overAt(_ mark: Int) -> Date? {
        guard mark <= piecesOver else { return nil }
        return overTimes[mark] ?? .distantPast
    }

    /// `chosen`: the engine chosen in Settings, made and loading as the
    /// call began (`VoiceSpeaking.engineForCall`), or nil for Apple's alone.
    init(audio: VoiceAudio, language: String, chosen: VoiceSupertonicEngine? = nil) {
        self.audio = audio
        self.language = language
        self.apple = AppleSpeechEngine(voice: Self.chosenVoice(for: language))
        self.chosen = chosen
        chosen?.language = VoiceSupertonicModel.language(for: language)
        if chosen != nil, chosen?.language == nil {
            VoiceAudio.log.notice("voice: \(VoiceSpeaking.supertonic, privacy: .public) has no voice for the call's language, Apple's voice speaks")
        }
    }

    /// The engine downloaded while the call went on (`VoiceCall.adoptVoice`),
    /// made and loading: it speaks from the first reply that begins once it
    /// has loaded, as `beginReply` decides each reply's engine, so the one
    /// in progress stays Apple's to its end. Nothing when one is here.
    func adopt(_ engine: VoiceSupertonicEngine) {
        guard chosen == nil else { return engine.release() }
        engine.language = VoiceSupertonicModel.language(for: language)
        chosen = engine
    }

    /// The call is over: the chosen engine lets its model go. What is
    /// said after, if anything, is Apple's.
    func endCall() {
        chosen?.release()
        replyUsesChosen = false
    }
    /// The call's language code, for how a range or an arrow is read
    /// (`VoiceText.speakable`).
    private var language: String

    /// The call's language changed (the card's menu): what is made from
    /// now on is made in `language`'s voice. Called between replies
    /// (`VoiceCall.chooseLanguage`), so no reply changes voice halfway.
    func speak(in language: String) {
        self.language = language
        apple.voice = Self.chosenVoice(for: language)
        // The same model, told the other language; Apple's for one it hasn't.
        if let chosen {
            chosen.language = VoiceSupertonicModel.language(for: language)
            if chosen.language == nil {
                VoiceAudio.log.notice("voice: \(chosen.id, privacy: .public) has no voice for the call's language, Apple's voice speaks")
            }
        }
    }

    /// The voice for `language` was chosen on the card's menu: taken at
    /// once when it is the call's language.
    func use(_ chosen: AVSpeechSynthesisVoice) {
        guard chosen.language.hasPrefix(language) else { return }
        apple.voice = chosen
    }

    /// What the voice has said lately, to tell its own words heard back
    /// through the microphone from the user's (`VoiceText.isEcho`): while it
    /// speaks, and for three seconds after, as speech recognition runs
    /// behind the sound. Empty after that.
    ///
    /// Only what has been played. It used to hold every piece as soon as it
    /// was queued, so words the user said that matched what the voice was
    /// *about* to say were dropped as echo, and an interruption could go
    /// unheard.
    var recentlySaid: String {
        let earlier = (finishedAt.map { Date().timeIntervalSince($0) < 3 } ?? false) ? said : ""
        // A reply in progress counts in a gap too: the words before a tool
        // call have played and the rest waits for the tool, so nothing is
        // being made or played, yet those words are what echoes now. They
        // go into `said` only when the reply ends. Not before its first
        // sound: a reply held (a speculation, or a sound while thinking)
        // has played nothing, and its first 0.3 s of words, counted from a
        // stopped player's 0, would drop the user's words that matched
        // them as echo.
        guard isSpeaking || !scheduled.isEmpty, firstAudioSent else { return earlier }
        let now = playedSoFar()
        return [earlier, now].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The reply as far as it has reached the microphone: a little past the
    /// speaker, for markers that run a few ms early, and never less than
    /// what had played when a switch cut it (`reachedBeforeCut`): the piece
    /// cut is played again from its start, and its echo from before the
    /// cut can still be on its way.
    private func playedSoFar() -> String {
        let now = heard(upTo: audio.playedFrames + frames(0.3), margin: 0).heard
        return now.count >= reachedBeforeCut.count ? now : reachedBeforeCut
    }
    private var said = ""
    private var finishedAt: Date?

    /// Keep what was heard of the reply that just ended, for `recentlySaid`.
    private func remember(_ heard: String) {
        let earlier = (finishedAt.map { Date().timeIntervalSince($0) < 3 } ?? false) ? said : ""
        said = String([earlier, heard].filter { !$0.isEmpty }.joined(separator: " ").suffix(4_000))
        finishedAt = Date()
    }

    /// Whether anything is being made or played.
    var isSpeaking: Bool {
        !waiting.isEmpty || making || buffersInFlight > 0
    }

    /// Start a new reply. Pieces follow with `say`, and `finishReply` says
    /// there are no more.
    func beginReply() {
        replyFirstPiece = piecesSaid + 1
        isOwnLine = false
        overTimes = [:]
        replyFinished = false
        firstChunkMade = false
        firstAudioSent = false
        replyUsesChosen = chosen?.isReady ?? false
    }

    func say(_ piece: String) {
        let text = VoiceText.speakable(piece, language: language)
        guard !text.isEmpty else { return }
        piecesSaid += 1
        waiting.append((text, piecesSaid))
        lastProgress = Date()
        makeNext()
    }

    func finishReply() {
        replyFinished = true
        finishIfDone()
    }

    /// A short line said outside any reply, like "I'm here."
    func announce(_ line: String) {
        beginReply()
        isOwnLine = true
        say(line)
        finishReply()
    }

    // MARK: Duck, pause, resume, stop

    /// A fifth as loud at once (the mixer fades it in about 20 ms), playing
    /// on, for the moment it takes to tell whether someone is talking over
    /// the voice or only made a sound: it gives way at once, and a cough
    /// costs a dip rather than a gap. Undecided until `resume`, `pause` or
    /// `stop`, as a pause is. A reply in a gap counts (`isInReply`): an
    /// acting tool waits there for its cancel window, and a sound must make
    /// it wait as over the voice.
    ///
    /// What it means for what reads the voice: `playedFrames` and
    /// `recentlySaid` go on with the sound, which still reaches the
    /// microphone; `spokenSoFar` too, so the card shows the words as they
    /// play; `isAudible` stays true, and the gate keeps its raised
    /// threshold; but `stop` doesn't count what played while ducked as
    /// heard, as the user was talking over it (`gaveWay`), and the echo
    /// test takes words that began with the sound that ducked it for the
    /// user's unless they are a run of what it said since
    /// (`saidSinceDuck`). The reply doesn't finish while ducked
    /// (`finishIfDone`), so a hang-up it asked for waits for the sound to
    /// be judged.
    func duck() {
        guard isInReply, !isUndecided else { return }
        gaveWay.append((audio.playedFrames, nil))
        gaveWayAt = Date()
        audio.duck(true)
        lastProgress = Date()
        isDucked = true
    }

    /// Silent within 30 ms (`VoiceAudio.pausePlayer` fades it out),
    /// keeping everything: a sound over the voice went on, so it is
    /// someone talking. Not audible from the start of the fade. Ducked
    /// first or not, what played from the duck, or this, on isn't counted
    /// as heard by `stop` (`gaveWay`).
    func pause() {
        guard isInReply, !isPaused else { return }
        if !isDucked {
            gaveWay.append((audio.playedFrames, nil))
            gaveWayAt = Date()
        }
        audio.pausePlayer()
        lastProgress = Date()
        isPaused = true
        noteAudible()
    }

    // MARK: The call's pause

    /// The call is paused: the voice stops at once, and the reply keeps
    /// what it hasn't said, from the start of the piece (a sentence, or a
    /// first piece's clause) it was cut in. Pieces said meanwhile wait with
    /// it; nothing is made or played until `unsuspend`, and the reply
    /// doesn't finish (`isUndecided`). A duck, a barge-in pause or a hold
    /// in play is let go: the pause decides for them. What played before
    /// the cut stays heard (`stop`).
    func suspend() {
        guard !isSuspended else { return }
        let played = audio.playedFrames
        let cutAt = scheduled.firstIndex { $0.number > piecesOver }
        if let cutAt, scheduled[cutAt].frames > 0, scheduled[cutAt].start < played {
            let piece = scheduled[cutAt]
            onPieceSounded?(piece.text, Double(min(played, piece.start + piece.frames) - piece.start)
                                / audio.playFormat.sampleRate, true)
        }
        let all = heard(upTo: played, margin: frames(0.15)).heard
        let before = scheduled[..<(cutAt ?? scheduled.count)].map(\.text).joined(separator: " ")
        heardBeforeSuspend = [heardBeforeSuspend, before].filter { !$0.isEmpty }.joined(separator: " ")
        heardOfPieceCut = all.count > before.count
            ? String(all.dropFirst(before.count)).trimmingCharacters(in: .whitespaces) : ""
        // The echo test's words: all that reached the microphone.
        remember(heard(upTo: played + frames(0.3), margin: 0).heard)
        isSuspended = true
        suspendBegan = Date()
        lastProgress = Date()
        generation += 1
        breakAfter = nil
        breakCheck?.cancel()
        breakCheck = nil
        apple.cancel()
        chosen?.cancel()
        making = false
        buffersInFlight = 0
        if let cutAt {
            waiting = scheduled[cutAt...].map { (text: $0.text, number: $0.number) } + waiting
        }
        scheduled = []
        audio.stopPlayer()
        audio.duck(false)
        isDucked = false
        isPaused = false
        isHeld = false
        gaveWay = []
        gaveWayAt = nil
        reachedBeforeCut = ""
        finishAfterSwitch = false
        // The first sound back is the reply's first again: the call goes
        // from thinking to speaking by it.
        firstAudioSent = false
        noteAudible()
    }

    /// Back from the call's pause: the reply plays on from the start of the
    /// piece it was cut in, with what came meanwhile. Words over within the
    /// last cancel window before the pause are over now
    /// (`VoiceText.cancelWindow`), so a send they announced gets its whole
    /// window, as after a switch (`carryOn`).
    func unsuspend() {
        guard isSuspended else { return }
        let now = Date()
        isSuspended = false
        heardOfPieceCut = ""
        lastProgress = now
        if let began = suspendBegan?.addingTimeInterval(-VoiceText.cancelWindow) {
            let moved = overTimes.filter { $0.value >= began }.keys
            for number in moved { overTimes[number] = now }
            if !moved.isEmpty { onPlayed?() }
        }
        suspendBegan = nil
        makeNext()
        finishIfDone()
        noteAudible()
        if !isUndecided { onSettled?() }
    }

    /// Speaking, or between the pieces of a reply that isn't over: the
    /// words before a tool call have played and the rest waits for the
    /// tool. Nothing is made or played then, yet the reply goes on.
    var isInReply: Bool {
        isSpeaking || (!replyFinished && !scheduled.isEmpty)
    }

    /// Nothing of the reply starts playing until `release`; what comes is
    /// still made. For a sound while the reply is being thought of, before
    /// any of it was heard: it may be the user going on. And for a reply
    /// started before the turn was confirmed (a speculation), until it is.
    func hold() {
        lastProgress = Date()
        isHeld = true
    }

    /// The held reply plays, as soon as it is ready, or is over if it
    /// finished with nothing to play.
    func release() {
        guard isHeld else { return }
        lastProgress = Date()
        isHeld = false
        startPlayingIfReady()
        finishIfDone()
        noteAudible()
    }

    /// Back to full: from a duck the mixer fades it up, from a pause it
    /// plays again, faded in from silence.
    func resume() {
        guard isGivingWay else { return }
        let now = Date()
        lastProgress = now
        if let last = gaveWay.indices.last, gaveWay[last].to == nil { gaveWay[last].to = audio.playedFrames }
        // Words that finished playing while it gave way were played under
        // the user, a fifth as loud or not at all: over now, as they are
        // heard from here, so an acting tool they announced gets its whole
        // cancel window after the voice is back (`VoiceText.cancelWindow`).
        // Kept as they were, a send went ahead at the resume.
        if let began = gaveWayAt {
            let moved = overTimes.filter { $0.value >= began }.keys
            for number in moved { overTimes[number] = now }
            if !moved.isEmpty { onPlayed?() }
        }
        gaveWayAt = nil
        audio.duck(false)
        isDucked = false
        if isPaused {
            isPaused = false
            if buffersInFlight > 0 { audio.playPlayer() } else { startPlayingIfReady() }
        }
        // Paused in a gap, or ducked to its end, the reply may have finished
        // meanwhile.
        finishIfDone()
        noteAudible()
    }

    /// A held reply that never played, dropped (a speculation thrown away,
    /// `VoiceCall.abandonSpeculation`): nothing of it was heard, so it adds
    /// nothing to what the voice said lately (`recentlySaid`), and isn't
    /// logged as cut off. Its pieces are over, so a tool waiting on them
    /// asks again (`onPlayed`), and the hold's end wakes the rest
    /// (`onSettled`).
    func discard() {
        reset()
    }

    // MARK: A change of device

    /// The sound device changed and the engine is down (`VoiceAudio`'s
    /// switch): what was playing is cut. The piece cut, and every piece
    /// after it, is made again from its start once the new engine is up
    /// (`carryOn`), so the user hears a short repeat, never a hole. Until
    /// then it counts as not heard: the clock goes back to its start
    /// (`VoiceAudio.continueClock`), so `stop` doesn't count it and a tool
    /// it announces waits for it. Pieces over before stay over. Made again
    /// rather than kept: the synthesizer's path is the one every piece
    /// takes, and a piece half made at the cut needs it anyway. What had
    /// reached the microphone stays the echo test's (`reachedBeforeCut`).
    /// Paused, held or ducked, it stays so; a stretch it gave way over that
    /// is to be played again is forgotten, as it will be heard this time.
    ///
    /// Stopping an engine calls every scheduled buffer's played-back
    /// callback at once, as if played (measured 2026-12-12): the
    /// generation moves on, so they count for nothing.
    func cut() {
        guard !isSwitching else { return }
        let played = audio.playedFrames
        let reached = heard(upTo: played + frames(0.3), margin: 0).heard
        if reached.count > reachedBeforeCut.count { reachedBeforeCut = reached }
        isSwitching = true
        switchBegan = Date()
        lastProgress = Date()
        generation += 1
        apple.cancel()
        chosen?.cancel()
        making = false
        buffersInFlight = 0
        let cutAt = scheduled.firstIndex { $0.number > piecesOver }
        let from = cutAt.map { scheduled[$0].start } ?? played
        let again = cutAt.map { scheduled.count - $0 } ?? 0
        if let cutAt {
            waiting = scheduled[cutAt...].map { (text: $0.text, number: $0.number) } + waiting
            scheduled.removeSubrange(cutAt...)
        }
        gaveWay = gaveWay.compactMap { stretch in
            guard let to = stretch.to else { return (min(stretch.from, from), nil) }
            return stretch.from < from ? (stretch.from, min(to, from)) : nil
        }
        audio.continueClock(from: from)
        noteAudible()
        guard again > 0 else { return }
        let rate = audio.playFormat.sampleRate
        VoiceAudio.log.notice("audio: the voice was cut, \(again, privacy: .public) pieces to make again from \(String(format: "%.2f", Double(from) / rate), privacy: .public) s into the reply (\(String(format: "%.2f", Double(max(0, played - from)) / rate), privacy: .public) s of the cut piece had played)")
    }

    /// The new engine is up and hears the microphone: the pieces cut are
    /// made again and play, unless paused or held. Words over from the
    /// last cancel window before the cut on are over now
    /// (`VoiceText.cancelWindow`): the user couldn't be heard during the
    /// switch, so a send they announced gets its whole window after it, as
    /// after a resume.
    func carryOn() {
        guard isSwitching else { return }
        let now = Date()
        isSwitching = false
        lastProgress = now
        if let began = switchBegan?.addingTimeInterval(-VoiceText.cancelWindow) {
            let moved = overTimes.filter { $0.value >= began }.keys
            for number in moved { overTimes[number] = now }
            if !moved.isEmpty { onPlayed?() }
        }
        switchBegan = nil
        makeNext()
        // A reply that finished meanwhile is over now, all of it played
        // before the cut, or with nothing to play (only a tool call, or
        // only what `speakable` empties); one stopped meanwhile has
        // nothing left to finish. Until 2026-12-12 only the first: a reply
        // with no words whose end came during a switch never finished, and
        // the call stayed Thinking.
        if finishAfterSwitch || !scheduled.isEmpty {
            finishAfterSwitch = false
            finishIfDone()
        }
        noteAudible()
        if !isUndecided { onSettled?() }
    }

    // MARK: Breaking in on itself

    /// The piece to break after (`breakAtSentenceEnd`), and the check that
    /// waits for its end.
    private var breakAfter: Int?
    private var breakCheck: DispatchWorkItem?
    /// A break at the end of the sentence in play is asked for.
    var breaksAtSentenceEnd: Bool { breakAfter != nil }

    /// About how long the rest of the reply takes to say, and how many
    /// characters it is: what is made, by its frames; what isn't, by its
    /// length at the reply's own pace so far (15 characters a second
    /// before any piece is whole: 14 to 18 measured on four sentences of
    /// the Premium English voice, 2026-12-12).
    func timeLeft() -> (seconds: TimeInterval, characters: Int) {
        let rate = audio.playFormat.sampleRate
        let played = audio.playedFrames
        let whole = scheduled.filter(\.finishedMaking)
        let madeCharacters = whole.reduce(0) { $0 + $1.text.count }
        let madeFrames = whole.reduce(AVAudioFramePosition(0)) { $0 + $1.frames }
        let perCharacter = madeCharacters >= 20 ? Double(madeFrames) / rate / Double(madeCharacters) : 1.0 / 15
        var seconds = 0.0
        for piece in scheduled {
            let end = piece.finishedMaking ? Double(piece.start + piece.frames)
                : Double(piece.start) + Double(piece.text.count) * perCharacter * rate
            seconds += max(0, end - Double(max(played, piece.start))) / rate
        }
        let waitingCharacters = waiting.reduce(0) { $0 + $1.text.count }
        seconds += Double(waitingCharacters) * perCharacter
        let unsaid = heard(upTo: played, margin: 0).unsaid.reduce(0) { $0 + $1.count }
        return (seconds, unsaid + waitingCharacters)
    }

    /// Stop at the end of the piece playing now, a sentence (or a first
    /// piece's clause), never in a word: `onBreakPoint` is asked once the
    /// player is `VoiceText.breakInTail` from its end, inside the quiet the
    /// synthesizer ends each piece with. Waits while the voice gives way or
    /// is held, and comes to nothing if the reply has nothing after that
    /// piece (it simply finishes), or is stopped first (`reset`). In a gap
    /// between pieces, at once. False when nothing of the reply plays.
    @discardableResult
    func breakAtSentenceEnd() -> Bool {
        guard isInReply, let piece = pieceInPlay else { return false }
        breakAfter = piece.number
        checkBreak()
        return true
    }

    private func checkBreak() {
        breakCheck?.cancel()
        breakCheck = nil
        guard let after = breakAfter else { return }
        // Nothing after it: the reply ends there by itself.
        let more = !replyFinished || !waiting.isEmpty || scheduled.contains { $0.number > after }
        guard more else {
            breakAfter = nil
            return
        }
        var wait = 0.05
        if !isUndecided {
            let rate = audio.playFormat.sampleRate
            let piece = scheduled.first { $0.number == after }
            // Over already (a gap), or played to its tail.
            let due = piece.flatMap { $0.finishedMaking ? $0.start + $0.frames - frames(VoiceText.breakInTail) : nil }
            if piece == nil || after <= piecesOver || due.map({ audio.playedFrames >= $0 }) == true {
                breakAfter = nil
                _ = onBreakPoint?()
                return
            }
            if let due { wait = min(0.25, max(0.01, Double(due - audio.playedFrames) / rate)) }
        }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.checkBreak() }
        }
        breakCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + wait, execute: work)
    }

    /// Stop for good: what was heard, and what was not said. `quietly`
    /// leaves out the `interrupted:` line, for a stop that isn't the
    /// user's (a break for an update, which logs its own).
    @discardableResult
    func stop(quietly: Bool = false) -> (heard: String, unsaid: String) {
        // Heard: only what played before it gave way, as the user was
        // talking over what played after. Said, for the echo test: all
        // that played, ducked too, as all of it reached the microphone.
        let played = audio.playedFrames
        if let piece = scheduled.first(where: { $0.frames > 0 && $0.start < played && $0.start + $0.frames > played }) {
            onPieceSounded?(piece.text, Double(played - piece.start) / audio.playFormat.sampleRate, true)
        }
        let (all, unsaid) = heard(upTo: played, margin: frames(0.15))
        let heardNow = heardLeavingOut(gaveWay, of: all, upTo: played)
        // A piece a switch cut is heard only once played again (`cut`), but
        // its start reached the microphone before.
        let sounded = gaveWay.isEmpty ? heardNow : self.heard(upTo: played, margin: 0).heard
        let reached = sounded.count >= reachedBeforeCut.count ? sounded : reachedBeforeCut
        let rest = (unsaid + waiting.map(\.text)).joined(separator: " ")
        // Stopped after a suspension: what was heard before it comes first.
        let heard = [heardBeforeSuspend, heardOfPieceCut, heardNow].filter { !$0.isEmpty }.joined(separator: " ")
        // Nothing in play (a mute or a hang-up after the reply was over, or
        // after an interrupt already stopped it): nothing was cut, and the
        // line used to read "0 characters heard, 0 not said".
        if !quietly, !(heard.isEmpty && all.isEmpty && rest.isEmpty) {
            VoiceAudio.log.notice("interrupted: \(heard.count, privacy: .public) characters heard, \(rest.count, privacy: .public) not said")
        }
        reset()
        remember(reached)
        return (heard, rest)
    }

    /// What of the reply in progress has been played so far, a word at a
    /// time: what the call shows as it speaks. Empty between replies.
    func spokenSoFar() -> String {
        // A word shows as it starts rather than once it is over: an eighth
        // of a second ahead of the speaker, about the length of a short word.
        guard audio.isPlaying else { return "" }
        return heard(upTo: audio.playedFrames + frames(0.125), margin: 0).heard
    }

    /// The reply's text split at `played`: whole words whose start is at
    /// least `margin` before it count as heard. By the synthesizer's word
    /// markers (measured 2026-12-11, Ava Premium: exact to the frame); a
    /// piece without them falls back to its share of the frames.
    ///
    /// The share was all there was before, and it ran ahead: a piece still
    /// being made counted only its frames so far, so the share of it played
    /// came out too big, and words not yet heard were reported as heard.
    /// `all`, what played up to `played`, less the words that played while
    /// the voice gave way (`stretches`): a word heard counts from 0.15 s in,
    /// as `stop` counts it, and one that started before the voice came back
    /// up wasn't heard. The parts left are joined with an ellipsis.
    private func heardLeavingOut(_ stretches: [(from: AVAudioFramePosition, to: AVAudioFramePosition?)],
                                 of all: String, upTo played: AVAudioFramePosition) -> String {
        guard !stretches.isEmpty else { return all }
        let tokens = all.split(separator: " ").map(String.init)
        func count(_ frame: AVAudioFramePosition, margin: AVAudioFramePosition) -> Int {
            min(tokens.count, heard(upTo: frame, margin: margin).heard.split(separator: " ").count)
        }
        var parts: [[String]] = []
        var from = 0
        for stretch in stretches {
            let start = count(stretch.from, margin: frames(0.15))
            if start > from { parts.append(Array(tokens[from..<start])) }
            from = max(from, stretch.to.map { count(min($0, played), margin: 0) } ?? tokens.count)
        }
        if from < tokens.count { parts.append(Array(tokens[from...])) }
        return parts.map { $0.joined(separator: " ") }.joined(separator: " \u{2026} ")
    }

    /// The piece of the reply playing now, or else the last one that began
    /// playing, its number and words: what a short answer over the voice
    /// answers (`VoiceText.nodAnswers`). Nil before any has.
    var pieceInPlay: (number: Int, text: String)? {
        let played = audio.playedFrames
        return scheduled.last { $0.frames > 0 && $0.start < played }.map { ($0.number, $0.text) }
    }

    /// What the voice said from `VoiceText.duckLookBack` before it ducked
    /// to now, while it gives way to the sound that ducked it, ducked and
    /// playing on or paused since: the ducked echo test's words
    /// (`VoiceListener.isEcho`). Paused, "now" is where it stopped
    /// (`playedFrames` holds there), so it is all that played from the
    /// duck. Nil when it isn't giving way.
    ///
    /// It used to be nil once paused too, and a paused voice got the tail
    /// test, which takes only the last words of what it said. A reply's
    /// first words opened the gate with their own echo, the voice ducked,
    /// paused half a second later, and recognition's words for that echo
    /// came after the pause: "You're right. I said the" against said words
    /// that ran on a word past them, not the tail, so they were kept as the
    /// user's and stopped the reply after 6 characters (2026-12-15).
    var saidSinceDuck: String? {
        guard isGivingWay, let duck = gaveWay.last, duck.to == nil else { return nil }
        let now = playedSoFar()
        let before = heard(upTo: max(0, duck.from - frames(VoiceText.duckLookBack)), margin: 0).heard
        return now.split(separator: " ").dropFirst(before.split(separator: " ").count).joined(separator: " ")
    }

    private func heard(upTo played: AVAudioFramePosition, margin: AVAudioFramePosition) -> (heard: String, unsaid: [String]) {
        var heard: [String] = []
        var unsaid: [String] = []
        for piece in scheduled {
            let end = piece.start + piece.frames
            if piece.frames > 0, end <= played, piece.finishedMaking {
                heard.append(piece.text)
                continue
            }
            guard piece.frames > 0, piece.start < played else {
                unsaid.append(piece.text)
                continue
            }
            let part: String
            let marks = piece.words.isEmpty ? piece.estimated : piece.words
            if !marks.isEmpty {
                let into = played - piece.start - margin
                part = marks.last(where: { $0.offset <= into })
                    .map { String(piece.text[..<$0.end]) } ?? ""
            } else {
                part = VoiceText.heard(piece.text, fraction: Double(played - piece.start) / Double(max(piece.frames, 1)))
            }
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty { heard.append(trimmed) }
            let rest = piece.text.dropFirst(part.count).trimmingCharacters(in: .whitespaces)
            if !rest.isEmpty { unsaid.append(rest) }
        }
        return (heard.joined(separator: " "), unsaid)
    }

    private func frames(_ seconds: Double) -> AVAudioFramePosition {
        AVAudioFramePosition(seconds * audio.playFormat.sampleRate)
    }

    private func reset() {
        generation += 1
        breakAfter = nil
        breakCheck?.cancel()
        breakCheck = nil
        finishAfterSwitch = false
        apple.cancel()
        chosen?.cancel()
        audio.stopPlayer()
        waiting = []
        scheduled = []
        making = false
        buffersInFlight = 0
        isPaused = false
        replyFinished = true
        isHeld = false
        gaveWay = []
        gaveWayAt = nil
        reachedBeforeCut = ""
        audio.duck(false)
        isDucked = false
        isSuspended = false
        suspendBegan = nil
        heardBeforeSuspend = ""
        heardOfPieceCut = ""
        noteAudible()
        // Dropped pieces are over: a tool waiting on them asks again, and
        // finds its turn withdrawn. A switch under way stays (`carryOn`).
        if piecesOver < piecesSaid {
            let now = Date()
            for number in (piecesOver + 1)...piecesSaid { overTimes[number] = now }
            piecesOver = piecesSaid
            onPlayed?()
        }
    }

    // MARK: Making and playing

    private var firstChunkMade = false
    private var firstAudioSent = false

    /// Audio a piece has ready, at least this much, is handed to the player
    /// as one buffer: 100ms. The synthesizer makes buffers of 7 to 12ms
    /// (Ava Premium: 841 of them for ten seconds of speech), and scheduling
    /// each through a hop to the main thread starved the player whenever main
    /// was busy for longer than one of them. Every starve was a click.
    nonisolated static let chunkFrames: AVAudioFrameCount = 4_800
    /// How much is queued before a reply starts to play, so a busy moment on
    /// the main thread is absorbed rather than heard: 200ms. The synthesizer
    /// makes speech about five times faster than it plays, so the wait is
    /// about 40ms.
    static let cushionFrames: AVAudioFramePosition = 9_600

    private func makeNext() {
        // Switching: made once the new engine is up (`carryOn`); suspended,
        // once the call is back (`unsuspend`).
        guard !making, !isSwitching, !isSuspended, !waiting.isEmpty else { return }
        making = true
        let (text, number) = waiting.removeFirst()
        let generation = self.generation
        // Where it starts: after what is already scheduled, or now.
        let start = max(scheduled.last.map { $0.start + $0.frames } ?? 0, audio.playedFrames)
        scheduled.append(Scheduled(text: text, start: start, frames: 0, number: number))
        let index = scheduled.count - 1
        let chunker = Chunker(target: audio.playFormat)
        let playRate = audio.playFormat.sampleRate
        let engine: VoiceSpeechEngine = if let chosen, replyUsesChosen, chosen.isReady, !madeByApple.contains(number) {
            chosen
        } else {
            apple
        }
        let engineID = engine.id
        let owner = WeakSpeaker(self)
        engine.make(text, output: VoicePieceOutput(audio: { buffer in
            // The engine's own thread: converted and gathered here, so
            // main sees a buffer every 100ms instead of every 10.
            guard let chunk = chunker.add(buffer) else { return }
            nonisolated(unsafe) let handed = chunk
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    owner.speaker?.received(handed, ended: false, generation: generation, index: index)
                }
            }
        }, words: { marks, rate in
            let words = marks.map { Word(offset: AVAudioFramePosition($0.frame * playRate / rate), end: $0.end) }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    owner.speaker?.marked(words, generation: generation, index: index)
                }
            }
        }, end: { failure in
            nonisolated(unsafe) let handed = failure == nil ? chunker.finish() : nil
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    if let failure {
                        owner.speaker?.failed(failure, engine: engineID, generation: generation, index: index)
                    } else {
                        owner.speaker?.received(handed, ended: true, generation: generation, index: index)
                    }
                }
            }
        }))
    }

    /// The engine couldn't make a piece, and gave nothing of it: Apple's
    /// voice makes it instead, so the call never goes quiet over a model.
    private func failed(_ failure: StaticString, engine: String, generation: Int, index: Int) {
        guard generation == self.generation, index == scheduled.count - 1, scheduled[index].frames == 0 else { return }
        let piece = scheduled.removeLast()
        VoiceAudio.log.error("voice: \(engine, privacy: .public) couldn't make a piece (\(failure.description, privacy: .public)), Apple's voice says it")
        madeByApple.insert(piece.number)
        waiting.insert((piece.text, piece.number), at: 0)
        making = false
        makeNext()
    }

    private func marked(_ words: [Word], generation: Int, index: Int) {
        guard generation == self.generation, scheduled.indices.contains(index) else { return }
        scheduled[index].words.append(contentsOf: words)
    }

    private func received(_ chunk: AVAudioPCMBuffer?, ended: Bool, generation: Int, index: Int) {
        guard generation == self.generation, scheduled.indices.contains(index) else { return }
        if let chunk, chunk.frameLength > 0 {
            if !firstChunkMade {
                firstChunkMade = true
                onFirstChunk?()
            }
            scheduled[index].frames += AVAudioFramePosition(chunk.frameLength)
            scheduled[index].inFlight += 1
            buffersInFlight += 1
            lastProgress = Date()
            audio.schedule(chunk) { [weak self] _ in
                let speaker = self
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { speaker?.played(generation: generation, index: index) }
                }
            }
        }
        if ended {
            scheduled[index].finishedMaking = true
            // No marks: where its words likely start, now its length is known.
            if scheduled[index].words.isEmpty, scheduled[index].frames > 0 {
                scheduled[index].estimated = VoiceText.estimatedWordStarts(
                    scheduled[index].text, frames: scheduled[index].frames, rate: audio.playFormat.sampleRate
                ).map { Word(offset: $0.offset, end: $0.end) }
            }
            making = false
            lastProgress = Date()
            // A piece that made no audio is over at once.
            markOver()
        }
        startPlayingIfReady()
        if ended {
            makeNext()
            finishIfDone()
        }
        noteAudible()
    }

    /// Play once the cushion is queued, or once there is nothing more coming
    /// for now (a short reply, or the end of what the model has said so far).
    private func startPlayingIfReady() {
        guard !audio.isPlaying, !isPaused, !isHeld, buffersInFlight > 0 else { return }
        let queued = (scheduled.last.map { $0.start + $0.frames } ?? 0) - audio.playedFrames
        guard queued >= Self.cushionFrames || !making else { return }
        audio.playPlayer()
        if !firstAudioSent {
            firstAudioSent = true
            onFirstAudio?()
        }
    }

    /// Times the player ran dry in the middle of a piece: each is a click or
    /// a stutter. Counted for the call's log, which says whether the cushion
    /// is enough.
    private(set) var gaps = 0

    private func played(generation: Int, index: Int) {
        guard generation == self.generation else { return }
        // The engine stopped, by itself: stopping calls every scheduled
        // buffer's callback as if it had played (measured 2026-12-12). Not
        // played, and the engine needs building again. Counted, a change of
        // device would have finished the reply unheard and let a send it
        // announced go ahead.
        guard audio.isRunning else {
            if !audio.isSwitching { audio.stoppedByItself() }
            return
        }
        buffersInFlight -= 1
        lastProgress = Date()
        if scheduled.indices.contains(index) { scheduled[index].inFlight -= 1 }
        // Quiet from here, before a waiting tool hears its words are over.
        noteAudible()
        markOver()
        if buffersInFlight == 0, making, !isPaused {
            gaps += 1
            VoiceAudio.log.notice("voice ran dry mid-piece (\(self.gaps, privacy: .public) so far)")
        }
        finishIfDone()
    }

    /// Pieces whose audio has all been played back, in order from the
    /// first not yet over: `piecesOver`, and their times.
    private func markOver() {
        let before = piecesOver
        for piece in scheduled where piece.number > piecesOver {
            guard piece.finishedMaking, piece.inFlight == 0 else { break }
            piecesOver = piece.number
            if piece.frames > 0 { onPieceSounded?(piece.text, Double(piece.frames) / audio.playFormat.sampleRate, false) }
            overTimes[piece.number] = Date()
        }
        if piecesOver > before { onPlayed?() }
    }

    private func finishIfDone() {
        // Finished during a switch: finished at the carry-on (`carryOn`),
        // whether or not it had anything to say.
        if isSwitching, replyFinished { finishAfterSwitch = true }
        // Held, paused or ducked with nothing to play: finished once it is
        // released or resumed.
        guard replyFinished, waiting.isEmpty, !making, buffersInFlight == 0, !isUndecided else { return }
        markOver()
        // Stopped between replies, so the player's clock starts again at the
        // next reply's first sound and the frame sums stay small.
        remember(scheduled.map(\.text).joined(separator: " "))
        audio.stopPlayer()
        scheduled = []
        // The player's clock starts again: frames from this reply mean
        // nothing in the next.
        gaveWay = []
        reachedBeforeCut = ""
        finishAfterSwitch = false
        heardBeforeSuspend = ""
        noteAudible()
        onFinished?()
    }
    /// A reply's end came during a switch (`finishIfDone`): finished at the
    /// carry-on. Not every carry-on finishes: after a stop, that would be
    /// a second `onFinished`.
    private var finishAfterSwitch = false

    // MARK: Choosing a voice

    /// The voice picked for `language` (Settings, or the card's menu:
    /// `VoiceSettings.voice(for:)`) when it is installed and speaks it,
    /// otherwise the best one.
    static func chosenVoice(for language: String) -> AVSpeechSynthesisVoice? {
        if let id = VoiceSettings.voice(for: language), let voice = AVSpeechSynthesisVoice(identifier: id),
           voice.language.hasPrefix(language) {
            return voice
        }
        return bestVoice(for: language)
    }

    /// The voices installed for `language`, best first, then by name: what
    /// the Voice tab offers.
    static func voices(for language: String) -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix(language) && !$0.voiceTraits.contains(.isNoveltyVoice) }
            .sorted { a, b in
                a.quality != b.quality ? a.quality.rawValue > b.quality.rawValue : a.name < b.name
            }
    }

    /// The best voice installed for `language` ("en", "nl"): Premium, then
    /// Enhanced, then any. Siri's voices are not offered to apps; a Premium
    /// voice is downloaded in System Settings, Accessibility, Spoken Content.
    static func bestVoice(for language: String) -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter {
            $0.language.hasPrefix(language) && !$0.voiceTraits.contains(.isNoveltyVoice)
        }
        let preferredRegion = Locale.current.region?.identifier
        return voices.max { a, b in
            if a.quality != b.quality { return a.quality.rawValue < b.quality.rawValue }
            // Same quality: the user's own region first, then en-US for English.
            func rank(_ voice: AVSpeechSynthesisVoice) -> Int {
                if let region = preferredRegion, voice.language.hasSuffix(region) { return 2 }
                return voice.language == "en-US" ? 1 : 0
            }
            return rank(a) < rank(b)
        } ?? AVSpeechSynthesisVoice(language: language)
    }
}
/// The speaker, held weakly by what an engine hands back on its own thread:
/// a stop or the call's end lets it go while a piece is still being made.
@available(macOS 26.0, *)
private final class WeakSpeaker: Sendable {
    weak let speaker: VoiceSpeaker?
    init(_ speaker: VoiceSpeaker) { self.speaker = speaker }
}

/// Turns an engine's buffers into 100ms buffers in the player's format, on
/// the engine's own thread, for one piece. One converter for the
/// whole piece, so the resampler's filter runs on across buffer edges, and
/// flushed at its end so the last few milliseconds are not left inside it.
/// The resampler at its best quality: 22.05 to 48kHz for Apple's voices.
@available(macOS 26.0, *)
private final class Chunker: @unchecked Sendable {
    private let target: AVAudioFormat
    private var converter: AVAudioConverter?
    private var pending: AVAudioPCMBuffer?

    init(target: AVAudioFormat) {
        self.target = target
    }

    /// The next full chunk, if this buffer completed one.
    func add(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        append(convert(buffer, ending: false))
        guard let pending, pending.frameLength >= VoiceSpeaker.chunkFrames else { return nil }
        self.pending = nil
        return pending
    }

    /// What is left, at the end of the piece.
    func finish() -> AVAudioPCMBuffer? {
        append(convert(nil, ending: true))
        defer { pending = nil }
        return pending
    }

    private func convert(_ buffer: AVAudioPCMBuffer?, ending: Bool) -> AVAudioPCMBuffer? {
        if let buffer, buffer.format == target { return buffer }
        if converter == nil, let buffer {
            converter = AVAudioConverter(from: buffer.format, to: target)
            converter?.sampleRateConverterAlgorithm = AVSampleRateConverterAlgorithm_Mastering
            converter?.sampleRateConverterQuality = AVAudioQuality.max.rawValue
        }
        guard let converter else { return nil }
        let ratio = target.sampleRate / converter.inputFormat.sampleRate
        let frames = Double(buffer?.frameLength ?? 0) * ratio
        guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: AVAudioFrameCount(frames) + 2_048) else { return nil }
        var given = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if given || buffer == nil {
                status.pointee = ending ? .endOfStream : .noDataNow
                return nil
            }
            given = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil && output.frameLength > 0 ? output : nil
    }

    private func append(_ buffer: AVAudioPCMBuffer?) {
        guard let buffer, buffer.frameLength > 0 else { return }
        if pending == nil {
            pending = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: VoiceSpeaker.chunkFrames * 2)
        }
        guard let pending, let into = pending.floatChannelData, let from = buffer.floatChannelData else { return }
        if pending.frameLength + buffer.frameLength > pending.frameCapacity {
            // Bigger than the room left: grow by copying into a larger one.
            guard let larger = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: pending.frameLength + buffer.frameLength + VoiceSpeaker.chunkFrames),
                  let to = larger.floatChannelData else { return }
            to[0].update(from: into[0], count: Int(pending.frameLength))
            larger.frameLength = pending.frameLength
            self.pending = larger
            return append(buffer)
        }
        (into[0] + Int(pending.frameLength)).update(from: from[0], count: Int(buffer.frameLength))
        pending.frameLength += buffer.frameLength
    }
}

/// A call that couldn't start because of its mind says why aloud, once
/// (`VoiceCall.fail`, `VoiceText.saysStartFailure`). Nothing of the call's
/// own voice exists yet then (the speaker is made once the mind is up, and
/// the engine starts at `connect`), so it is Apple's synthesizer on the
/// default output, in the English voice the user picked or the best one:
/// the message is in English, as the card is. `done` (the call's last
/// sounds) comes when it has been said, or at
/// `VoiceText.startFailureSpeechLimit` while it plays on to its end, or
/// when the next call starts and cuts it (`stop`), whichever is first, and
/// only once. Cut at the limit, the longer messages lost their "what to
/// do" (review of 2026-12-15).
@available(macOS 26.0, *)
final class VoiceAloneSpeech: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    /// The one being said, main only: kept until it is said or cut.
    @MainActor private static var current: VoiceAloneSpeech?
    private let synthesizer = AVSpeechSynthesizer()
    /// Main only; nil once it has been called.
    private var done: (() -> Void)?

    @MainActor static func say(_ text: String, then done: @escaping () -> Void) {
        stop()
        let speech = VoiceAloneSpeech()
        speech.done = done
        current = speech
        speech.synthesizer.delegate = speech
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = VoiceSpeaker.chosenVoice(for: "en")
        speech.synthesizer.speak(utterance)
        DispatchQueue.main.asyncAfter(deadline: .now() + VoiceText.startFailureSpeechLimit) { [weak speech] in
            MainActor.assumeIsolated { speech?.release() }
        }
    }

    /// Cut short: another call is starting.
    @MainActor static func stop() {
        guard let current else { return }
        current.synthesizer.stopSpeaking(at: .immediate)
        current.over()
    }

    /// The call may finish ending; the words play on.
    @MainActor private func release() {
        guard let done else { return }
        self.done = nil
        done()
    }

    /// Said, or cut.
    @MainActor private func over() {
        release()
        if Self.current === self { Self.current = nil }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        ended()
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        ended()
    }

    private func ended() {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated { self?.over() }
        }
    }
}
