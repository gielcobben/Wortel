import AppKit
import Observation

/// What the welcome's window asks of the app: the sessions, the main window
/// and the notification centre are the app delegate's (`AppDelegate`).
@MainActor
protocol WelcomeHost: AnyObject {
    /// An agent's installer, typed on a terminal's prompt for the person to
    /// run: the session it went into.
    func welcomeOfferInstall(_ line: String) -> Session?
    /// Whether `session` is still open, and back at its prompt or running
    /// an agent: the installer has finished.
    func welcomeInstallSettled(_ session: Session) -> Bool?
    /// Put macOS's notification question, as the welcome ends with its
    /// switch on.
    func welcomeAskForNotifications()
    /// The welcome ended. `folder` is where to begin (nil: none chosen),
    /// `skipped` whether it was Skip or the window's close button.
    func welcomeEnded(_ model: WelcomeModel, folder: String?, skipped: Bool)
    /// A usage event, held by the app until its launch event is sent.
    func welcomeCapture(_ event: TelemetryEvent)
}

/// The welcome's state: the page on screen, and what each page has found and
/// been told. The views draw it; the window controller wires it to the app.
@MainActor
@Observable
final class WelcomeModel {
    let mode: Welcome.Mode
    /// The folder the app was opened with at a first launch (dropped on it):
    /// where it begins, so the folder page is left out.
    let openedWithFolder: String?

    private(set) var page: Welcome.Page
    /// Which way the last move went, for the transition.
    private(set) var forward = true

    /// The agents found on the Mac, from `AgentCommands.offered`. nil while
    /// still looking.
    private(set) var agentsFound: [String]?
    /// The command line new sessions will start with, as typed or picked.
    var commandDraft: String
    /// An installer typed on a prompt, while the welcome waits beside it.
    private(set) var installing: AgentInstall.Agent?
    /// The sessions installers were typed into: they are not the session a
    /// first run ends in.
    private(set) var installSessions: Set<UUID> = []

    /// The person picked or typed a command here, and it is not saved yet.
    @ObservationIgnored private var commandTouched = false
    /// The first page was left forward: nothing chooses an agent for them
    /// after that.
    @ObservationIgnored private var commandSettled = false

    /// The last page's notifications switch: on until switched off. macOS's
    /// question is put as the welcome ends, if the page was seen and it is
    /// still on (`asksForNotifications`).
    var wantsNotifications = true
    /// The last page, with the switch, came on screen: a welcome skipped
    /// before it never asks for a switch nobody saw (review of d7597571).
    @ObservationIgnored private var sawNotificationsPage = false
    /// The question was put as the welcome ended.
    private(set) var askedNotifications = false

    /// Whether this Mac is offered the voice, read once: the voice page.
    let voiceOffered: Bool

    /// The folder page's choice: where a session outside a folder starts
    /// (Settings ▸ Start folder). nil is the home folder. It starts as
    /// Settings has it, and is saved only if it was changed here.
    private(set) var startFolder: String? = StartFolder.current
    @ObservationIgnored private var startFolderTouched = false
    /// Folders chosen with Choose Folder…, newest first, for the menu.
    private(set) var pickedFolders: [String] = []

    @ObservationIgnored weak var host: WelcomeHost?
    @ObservationIgnored private var history = PromptHistoryStore()
    @ObservationIgnored private var installWatch: Task<Void, Never>?
    @ObservationIgnored private var ended = false

    init(mode: Welcome.Mode, openedWithFolder: String?, settings: AppSettings? = nil) {
        self.mode = mode
        self.openedWithFolder = openedWithFolder
        commandDraft = (settings ?? .shared).newSessionCommand
        page = .welcome
        voiceOffered = VoiceSetupRules.isOffered
        page = Welcome.resume(at: mode == .replay ? nil : Welcome.savedPage(), in: pages)
        // Resumed past the first page: it was left forward, and what its
        // pop-up said then was saved, a Terminal answer too (review of
        // d7597571). Nothing chooses an agent for them now.
        if page > .welcome { commandSettled = true }
    }

    // ---- pages -----------------------------------------------------------------

    /// The pages shown, in order. The page on screen is always among them,
    /// so a button always has somewhere to go.
    var pages: [Welcome.Page] {
        let shown = Welcome.pages(voiceOffered: voiceOffered)
        return shown.contains(page) ? shown : (shown + [page]).sorted()
    }

    func next() {
        guard let index = pages.firstIndex(of: page) else { return }
        leave(page)
        if index + 1 < pages.count { go(to: pages[index + 1], forward: true) } else { finish() }
    }

    /// → : the next page, as its dot would take you there. Never the main
    /// button's answer (it would install, or download), and never past the
    /// last page.
    func stepForward() {
        guard let index = pages.firstIndex(of: page), index + 1 < pages.count else { return }
        jump(to: pages[index + 1])
    }

    func back() {
        guard let index = pages.firstIndex(of: page), index > 0 else { return }
        go(to: pages[index - 1], forward: false)
    }

    /// The dot under the pointer, by its place in `pages` (it darkens).
    var hoveredDot: Int?

    /// Where each pop-up is, from the page's top-left corner, for the
    /// click area the window lays over it (`WelcomeMenuAreaView`).
    var menuPlaces: [WelcomeMenuID: CGRect] = [:]
    /// The pop-up the pointer is over (it darkens).
    var menuHovered: WelcomeMenuID?
    /// Custom Command… was picked on page 1: the pop-up gives way to the
    /// field, which takes the keyboard once (`focusesField`).
    var typesCommand = false
    var focusesField = false

    /// A pop-up's menu, while its page is the one you are on.
    func menu(_ id: WelcomeMenuID) -> WelcomeMenu? {
        guard page == .welcome else { return nil }
        switch id {
        case .folder: return showsStartFolder ? WelcomeStartFolderRow(model: self).popUpMenu : nil
        case .agent: return WelcomeAgentChooser(model: self).popUpMenu
        }
    }

    /// Page 1's start folder row: not when the app was opened with a
    /// folder, where it begins.
    var showsStartFolder: Bool { openedWithFolder == nil }

    /// Any page is a dot's click away, back or ahead. A page skipped is
    /// left unanswered: nothing asked, nothing written, and the command is
    /// saved at the end all the same (`finish`).
    func canJump(to target: Welcome.Page) -> Bool {
        guard target != page, pages.contains(target) else { return false }
        // Forward past a command Continue would refuse: no.
        return !(target > page && page == .welcome && commandProblem != nil)
    }

    /// A click on a dot. Going forward leaves this page as Continue would
    /// (its command is saved).
    func jump(to target: Welcome.Page) {
        guard canJump(to: target) else { return }
        let forward = target > page
        if forward { leave(page) }
        go(to: target, forward: forward)
    }

    private func go(to page: Welcome.Page, forward: Bool) {
        self.forward = forward
        self.page = page
        if mode != .replay { Welcome.save(page: page) }
        arrived(at: page)
    }

    /// The page came on screen.
    func arrived(at page: Welcome.Page) {
        host?.welcomeCapture(.welcomePage(page: page.telemetry, mode: mode.telemetry))
        switch page {
        case .welcome:
            // Whether macOS has been asked: the last page's switch is only
            // for a question not put yet.
            Permissions.shared.refresh()
        case .folder:
            sawNotificationsPage = true
            // Its card holds the usage-data notice: shown, so the popover
            // off the sidebar's ⓘ need not open as well. A welcome skipped
            // before this page leaves it to the popover.
            if TelemetrySettings.needsNotice { TelemetrySettings.markNoticeShown() }
        case .voice:
            break
        }
    }

    /// Leaving a page forward: what it was told is kept.
    private func leave(_ page: Welcome.Page) {
        switch page {
        case .welcome:
            confirmCommand()
            // Its other choice is kept the same way: a Skip or a quit after
            // this page no longer loses it (review of d7597571).
            if startFolderTouched {
                AppSettings.shared.setStartFolder(startFolder)
                startFolderTouched = false
            }
        // The page was the offer: the call card doesn't make it again
        // (`VoiceSetupLook.offeredKey`), downloaded or not.
        case .voice: UserDefaults.standard.set(true, forKey: VoiceSetupLook.offeredKey)
        case .folder: break
        }
    }

    // ---- 3: usage data, notifications; 1: the agent --------------------------

    /// Never in a Debug build, so a picture of the page stages it
    /// (`WelcomeSnapshots`) to show the page as a release has it.
    var showsUsageData: Bool { stagedUsageData ?? TelemetrySettings.isSwitchable }
    @ObservationIgnored var stagedUsageData: Bool?
    var sharesUsageData: Bool {
        get {
            access(keyPath: \.sharesUsageData)
            return TelemetrySettings.isEnabledByUser
        }
        set {
            withMutation(keyPath: \.sharesUsageData) { Telemetry.setReporting(newValue) }
        }
    }

    /// Look for agents: the usual folders at once, then the login shell,
    /// which also knows aliases and version managers.
    func findAgents() {
        let quick = AgentDiscovery.scan(names: AgentCommands.offered)
        if !quick.isEmpty { setFound(quick) }
        Task { @MainActor in
            let found = await AgentDiscovery.find()
            // The shell knows more than the folders, never less.
            self.setFound(found.isEmpty ? quick : found)
        }
    }

    private func setFound(_ found: [String]) {
        agentsFound = found
        if !found.isEmpty { Permissions.shared.noteAgent() }
        choosePreferred()
    }

    /// The agent the newest prompt in the histories went to.
    @ObservationIgnored private var newestAgent: String?

    /// The most recently used agent, chosen already: only while nothing is
    /// set in Settings and the person has not chosen or answered. The page
    /// may be up when the agents are found (a quit on it, or a shell slow to
    /// answer). Never on a replay: there an empty setting is their choice.
    private func choosePreferred() {
        guard mode != .replay, AppSettings.shared.newSessionCommand.isEmpty,
              !commandTouched, !commandSettled,
              let found = agentsFound, let first = found.first else { return }
        if let newestAgent, found.contains(newestAgent) {
            commandDraft = newestAgent
        } else if trimmedCommand.isEmpty {
            commandDraft = first
        }
    }

    var trimmedCommand: String { commandDraft.trimmingCharacters(in: .whitespaces) }

    var commandProblem: NewSessionCommand.Problem? {
        if case .failure(let problem) = NewSessionCommand.check(commandDraft) { return problem }
        return nil
    }

    func pick(_ command: String) {
        commandDraft = command
        commandTouched = true
    }

    /// Typed into the field.
    func typed(_ command: String) {
        guard command != commandDraft else { return }
        pick(command)
    }

    /// Leaving the first page forward: what its pop-up shows is the answer. An agent
    /// that is only on offer to install is no answer: saved, every new
    /// session would type a command the Mac does not have.
    private func confirmCommand() {
        if agentsFound == [], AgentInstall.offered.contains(where: { $0.command == trimmedCommand }) {
            commandDraft = AppSettings.shared.newSessionCommand
        } else {
            saveCommand()
        }
        commandTouched = false
        commandSettled = true
    }

    private func saveCommand() {
        guard commandProblem == nil else { return }
        let settings = AppSettings.shared
        if settings.newSessionCommand != trimmedCommand { settings.newSessionCommand = trimmedCommand }
    }

    /// No agent on the Mac: its installer on a terminal's prompt, unsent, and
    /// the welcome aside until it has run.
    func install(_ agent: AgentInstall.Agent) {
        guard let session = host?.welcomeOfferInstall(agent.line) else { return }
        installSessions.insert(session.id)
        installing = agent
        commandDraft = agent.command
        onStepAside(agent)
        installWatch?.cancel()
        installWatch = Task { @MainActor [weak self] in
            // Every two seconds, a few `stat`s and one look at the process
            // table, for as long as it takes: an installer can take minutes.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, let host = self.host else { return }
                guard let settled = host.welcomeInstallSettled(session) else {
                    // The terminal was closed: back, with nothing found.
                    self.installFinished(found: false)
                    return
                }
                let found = !AgentDiscovery.scan(names: [agent.command]).isEmpty
                if found, settled {
                    self.installFinished(found: true)
                    return
                }
            }
        }
    }

    /// The installer is on a terminal's prompt: the window makes way for it.
    @ObservationIgnored var onStepAside: (AgentInstall.Agent) -> Void = { _ in }
    /// Back from the installer: by itself once it has run, or by the card's
    /// button.
    @ObservationIgnored var onInstallFinished: () -> Void = {}

    func installFinished(found: Bool) {
        installWatch?.cancel()
        installWatch = nil
        guard let agent = installing else { return }
        installing = nil
        if found || !AgentDiscovery.scan(names: [agent.command]).isEmpty {
            Permissions.shared.noteAgent()
            agentsFound = (agentsFound ?? []).filter { $0 != agent.command } + [agent.command]
            pick(agent.command)
        }
        onInstallFinished()
    }

    /// macOS's answer for notifications, or the state staged for a picture
    /// (`WelcomeSnapshots`).
    var notifications: Permissions.State { stagedNotifications ?? Permissions.shared.notifications }
    @ObservationIgnored var stagedNotifications: Permissions.State?

    /// The switch is for a question macOS hasn't been asked: once it has an
    /// answer, the Setup popover and System Settings are where it changes.
    var showsNotificationsSwitch: Bool { notifications == .notAsked || notifications == .unknown }

    /// The welcome ends with the switch on and macOS not asked yet: its
    /// question is put then, over the window the welcome leads to, not in
    /// the middle of the pages (`docs/decisions.md`, 2026-12-16).
    var asksForNotifications: Bool { sawNotificationsPage && wantsNotifications && showsNotificationsSwitch }

    // ---- 2: the voice ----------------------------------------------------------

    /// The two models, in the order they come down.
    var voiceModels: [VoiceModel] {
        guard #available(macOS 26.0, *) else { return [] }
        return VoiceSetupRules.models
    }

    /// One model's row: its download's state (`VoiceModelDownload`), or the
    /// phase staged for a picture.
    func voiceRow(_ voice: VoiceModel) -> WelcomeVoiceText.Row {
        #if DEBUG
        if let stagedVoice { return WelcomeVoiceText.stagedRow(voice, phase: stagedVoice) }
        #endif
        guard #available(macOS 26.0, *) else { return .offered }
        return WelcomeVoiceText.row(VoiceModelDownload.of(voice).state, queued: VoiceSetup.shared.isQueued(voice))
    }
    @ObservationIgnored var stagedVoice: VoiceSetupPhase?

    /// What a model's download fetches.
    func voiceBytes(_ voice: VoiceModel) -> Int64 {
        guard #available(macOS 26.0, *) else { return 0 }
        return voice.downloadBytes
    }

    /// Supertonic's licence, which downloading it agrees to: the link
    /// Settings ▸ Speech Models shows.
    var voiceLicenceLink: String {
        guard #available(macOS 26.0, *) else { return "" }
        return VoiceModel.supertonic.licenceLink
    }

    /// A row's download button: that model, in the background, through the
    /// voice's one download (`VoiceSetup`). The page stays, and Continue
    /// goes on at once; the titlebar's phone shows it from then on.
    func downloadVoice(_ voice: VoiceModel) {
        guard #available(macOS 26.0, *) else { return }
        UserDefaults.standard.set(true, forKey: VoiceSetupLook.offeredKey)
        VoiceSetup.shared.download(voice)
    }

    // ---- the start folder (page 1) --------------------------------------------

    /// Read early, so the first page can choose the agent last used.
    func prepare() {
        findAgents()
        var store = history
        Task.detached(priority: .utility) {
            let newest = store.load(resolvingProjects: false).first?.agent.rawValue
            await MainActor.run {
                self.history = store
                self.newestAgent = newest
                self.choosePreferred()
            }
        }
    }

    /// Choose Folder… on the folder page.
    func pickFolder(_ path: String) {
        pickedFolders = [path] + pickedFolders.filter { $0 != path }
        chooseStartFolder(path)
    }

    /// A line of the folder page's menu: a folder, or nil for home.
    func chooseStartFolder(_ path: String?) {
        startFolder = path.flatMap { $0 == NSHomeDirectory() ? nil : $0 }
        startFolderTouched = true
    }

    /// The folders the menu lists under Home: the one Settings has, and the
    /// ones chosen here.
    var folderChoices: [String] {
        var seen = Set<String>()
        return ([StartFolder.current].compactMap { $0 } + pickedFolders).filter { seen.insert($0).inserted }
    }

    var folderSource: WelcomeFolderSource { openedWithFolder != nil ? .dropped : .none }

    // ---- the end -----------------------------------------------------------------

    /// The last page's button. Never a folder of its own to open: the
    /// folder page chooses where sessions start, not a project
    /// (`docs/decisions.md`, 2026-12-16).
    func finish() {
        guard !ended else { return }
        ended = true
        // The start folder, only if it was changed here: Skip changes
        // nothing.
        if startFolderTouched { AppSettings.shared.setStartFolder(startFolder) }
        // Only what was chosen: a pick not confirmed yet, or, on a first run,
        // the agent the last page showed starting. A replay with nothing
        // picked changes nothing.
        if commandTouched || (mode == .firstRun && !commandSettled) { confirmCommand() }
        end(folder: openedWithFolder, skipped: false)
    }

    func skip() {
        guard !ended else { return }
        ended = true
        installWatch?.cancel()
        // Skipped on the voice page: it was the offer all the same, and the
        // call card doesn't make it again (review of d7597571).
        if page == .voice { UserDefaults.standard.set(true, forKey: VoiceSetupLook.offeredKey) }
        end(folder: nil, skipped: true)
    }

    /// Finished or skipped: macOS's question follows either, once the last
    /// page and its switch were seen (`asksForNotifications`).
    private func end(folder: String?, skipped: Bool) {
        let ask = asksForNotifications
        askedNotifications = ask
        host?.welcomeEnded(self, folder: folder, skipped: skipped)
        if ask { host?.welcomeAskForNotifications() }
    }

    var hasEnded: Bool { ended }

    /// The event for its end.
    func endedEvent(skipped: Bool, folder: String?) -> TelemetryEvent {
        let command = AppSettings.shared.newSessionCommand
        let agent: AgentName = NewSessionCommand.line(for: command) == nil
            ? .noAgent : AgentCommands.agent(in: command).map { AgentName(command: $0) } ?? .other
        let notificationState: NotificationState
        switch notifications {
        case .granted: notificationState = .granted
        case .denied: notificationState = .denied
        case .notAsked: notificationState = .notAsked
        case .unknown: notificationState = .unknown
        }
        return .welcomeEnded(outcome: skipped ? .skipped : .finished, page: page.telemetry,
                             mode: mode.telemetry, agent: agent,
                             // A skip opens the folder dropped on Wortel too
                             // (`AppDelegate.welcomeEnded`).
                             folderFrom: (folder ?? (skipped ? openedWithFolder : nil)) == nil ? .none : folderSource,
                             notifications: notificationState, asked: askedNotifications)
    }

    // ---- words ---------------------------------------------------------------

    /// What an agent is called, for a tile (`AgentNames`).
    static func displayName(_ command: String) -> String {
        AgentNames.displayName(command)
    }
}

#if DEBUG
extension WelcomeModel {
    /// A page in a given state, for `WelcomeSnapshots`. Debug builds only.
    func stage(page: Welcome.Page, agents: [String]? = nil, command: String = "",
               notifications: Permissions.State? = nil, wantsNotifications: Bool = true,
               voice: VoiceSetupPhase? = nil, startFolder: String? = nil) {
        self.page = page
        agentsFound = agents
        commandDraft = command
        stagedNotifications = notifications
        stagedUsageData = true
        self.wantsNotifications = wantsNotifications
        stagedVoice = voice
        self.startFolder = startFolder
    }
}
#endif

