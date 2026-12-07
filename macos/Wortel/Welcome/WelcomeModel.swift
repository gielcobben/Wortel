import AppKit
import Observation

/// What the welcome's window asks of the app: the sessions, the main window
/// and the notification centre are the app delegate's (`AppDelegate`).
@MainActor
protocol WelcomeHost: AnyObject {
    /// Put the main window on screen if it was held back, below `window`.
    func welcomeRevealMainWindow(below window: NSWindow?)
    /// An agent's installer, typed on a terminal's prompt for the person to
    /// run: the session it went into.
    func welcomeOfferInstall(_ line: String) -> Session?
    /// Whether `session` is still open, and back at its prompt or running
    /// an agent: the installer has finished.
    func welcomeInstallSettled(_ session: Session) -> Bool?
    /// Put macOS's notification question, and answer whether it was allowed.
    func welcomeAskForNotifications(_ answered: @escaping (Bool) -> Void)
    /// The banner that shows what a notification from Wortel looks like.
    func welcomeSendTestNotification()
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
    enum SkillState: Equatable {
        /// Neither copy, or not both: Install writes both.
        case offered
        /// Claude Code's copy is there, the shared one is not.
        case claudeHasIt
        case installed
        case declined
        case failed
    }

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
    /// The agent page was answered (Continue, or Not Now): nothing chooses
    /// for them after that.
    @ObservationIgnored private var commandSettled = false

    private(set) var askedNotifications = false
    private(set) var testSent = false

    private(set) var skill: SkillState = .offered
    /// Whether the skill page put its question and got an answer.
    private(set) var skillAnswered = false

    /// The folders found in the agents' histories. nil while reading.
    private(set) var folders: [String]?
    /// A folder chosen with Open Folder…, shown first in the list.
    private(set) var picked: String?
    /// The folder the main button opens.
    var selectedFolder: String?
    /// A folder that was clicked and turned out to be gone.
    private(set) var missingFolder: String?
    /// The folder page's switch: the folder the chosen one is kept in
    /// becomes the start folder (`offeredStartFolder`). Off until switched
    /// on, and saved only when the page's button opens the folder. It is a
    /// yes to one folder: the switch is on only while that folder is the one
    /// offered, so choosing another folder never carries the yes along.
    var makesStartFolder: Bool {
        get { offeredStartFolder.map { $0 == startFolderYes } ?? false }
        set { startFolderYes = newValue ? offeredStartFolder : nil }
    }
    private var startFolderYes: String?

    @ObservationIgnored weak var host: WelcomeHost?
    @ObservationIgnored private var history = PromptHistoryStore()
    @ObservationIgnored private var installWatch: Task<Void, Never>?
    @ObservationIgnored private var ended = false

    init(mode: Welcome.Mode, openedWithFolder: String?, settings: AppSettings = .shared) {
        self.mode = mode
        self.openedWithFolder = openedWithFolder
        commandDraft = settings.newSessionCommand
        page = .welcome
        skill = Self.readSkill()
        skillWasThereAtStart = !AgentSkill.isOffered()
        page = Welcome.resume(at: mode == .replay ? nil : Welcome.savedPage(), in: pages)
    }

    // ---- pages -----------------------------------------------------------------

    /// The pages shown, in order. Worked out again as answers come in: the
    /// skill page goes for someone who chose a terminal on a Mac with no
    /// agent.
    /// The page on screen is always among them: it can stop applying while
    /// it is up (the agent search comes back empty), and without its place
    /// in the list no button would move.
    var pages: [Welcome.Page] {
        let shown = Welcome.pages(openedWithFolder: openedWithFolder != nil,
                                  skillInstalled: skillWasThereAtStart,
                                  terminalWithoutAgent: agentsFound == [] && trimmedCommand.isEmpty)
        return shown.contains(page) ? shown : (shown + [page]).sorted()
    }

    /// Read once: the page should not vanish under the person after they
    /// press Install.
    @ObservationIgnored private let skillWasThereAtStart: Bool

    var isLastPage: Bool { page == pages.last }

    func next() {
        guard let index = pages.firstIndex(of: page) else { return }
        leave(page)
        if index + 1 < pages.count { go(to: pages[index + 1], forward: true) } else { finish() }
    }

    /// → : the next page, as its dot would take you there. Never the main
    /// button's answer (it would ask for notifications, or install), and
    /// never past the last page.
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

    /// Where each page's pop-up is, from the page's top-left corner, for
    /// the click area the window lays over it (`WelcomeMenuAreaView`).
    var menuPlaces: [Welcome.Page: CGRect] = [:]
    /// The pointer is over the pop-up (it darkens).
    var menuHovered = false
    /// Custom Command… was picked on page 2: the pop-up gives way to the
    /// field, which takes the keyboard once (`focusesField`).
    var typesCommand = false
    var focusesField = false

    /// The menu of the page you are on, if it has one.
    var menu: WelcomeMenu? {
        switch page {
        case .agent: return WelcomeAgentPage(model: self).popUpMenu
        case .folder: return WelcomeFolderPage(model: self).popUpMenu
        default: return nil
        }
    }

    /// Any page is a dot's click away, back or ahead. A page skipped is
    /// left unanswered: nothing asked, nothing written, and the command is
    /// saved at the end all the same (`finish`).
    func canJump(to target: Welcome.Page) -> Bool {
        guard target != page, pages.contains(target) else { return false }
        // Forward past a command Continue would refuse: no.
        return !(target > page && page == .agent && commandProblem != nil)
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
            // The line at its foot is the usage-data notice: shown, so the
            // popover off the sidebar's ⓘ need not open as well.
            if TelemetrySettings.needsNotice { TelemetrySettings.markNoticeShown() }
        case .notifications:
            Permissions.shared.refresh()
        case .folder:
            if folders == nil { readFolders() }
        default:
            break
        }
    }

    /// Leaving a page forward: what it was told is kept.
    private func leave(_ page: Welcome.Page) {
        switch page {
        case .agent: confirmCommand()
        case .skill: if !skillAnswered, skill == .offered || skill == .claudeHasIt { answerSkill(false) }
        default: break
        }
    }

    // ---- 1: usage data ---------------------------------------------------------

    var showsUsageData: Bool { TelemetrySettings.isSwitchable }
    var sharesUsageData: Bool {
        get {
            access(keyPath: \.sharesUsageData)
            return TelemetrySettings.isEnabledByUser
        }
        set {
            withMutation(keyPath: \.sharesUsageData) { Telemetry.setReporting(newValue) }
        }
    }

    // ---- 2: the agent ----------------------------------------------------------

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

    /// The agent a command line starts, or nil for a terminal or one Wortel
    /// doesn't know.
    var chosenAgent: String? { AgentCommands.agent(in: trimmedCommand) }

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

    /// Leaving the agent page forward: what it shows is the answer. An agent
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

    /// Not Now on the agent page: new sessions keep starting what they did.
    func skipAgent() {
        commandDraft = AppSettings.shared.newSessionCommand
        typesCommand = false
        commandTouched = false
        commandSettled = true
        guard let index = pages.firstIndex(of: page), index + 1 < pages.count else { return }
        go(to: pages[index + 1], forward: true)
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

    // ---- 3: notifications ------------------------------------------------------

    var notifications: Permissions.State { stagedNotifications ?? Permissions.shared.notifications }
    /// A state set for a picture of the page (`WelcomeSnapshots`).
    @ObservationIgnored var stagedNotifications: Permissions.State?

    /// The system's question is up and not answered yet: the button waits.
    private(set) var askingNotifications = false

    func allowNotifications() {
        switch notifications {
        case .notAsked, .unknown:
            askedNotifications = true
            askingNotifications = true
            host?.welcomeAskForNotifications { [weak self] granted in
                guard let self else { return }
                self.askingNotifications = false
                if granted { self.sendTest() }
            }
        case .denied:
            Permissions.shared.fixNotifications()
        case .granted:
            sendTest()
        }
    }

    func sendTest() {
        host?.welcomeSendTestNotification()
        testSent = true
    }

    // ---- 4: the skill ----------------------------------------------------------

    private static func readSkill() -> SkillState {
        let claude = AgentSkill.isInstalled(.claude), agents = AgentSkill.isInstalled(.agents)
        if claude && agents { return .installed }
        if claude { return .claudeHasIt }
        return .offered
    }

    func installSkill() {
        skillAnswered = true
        skill = AgentSkill.answer(true) ? .installed : .failed
    }

    func answerSkill(_ yes: Bool) {
        if yes { return installSkill() }
        skillAnswered = true
        // A no to the copies not yet written. Claude Code's, written before
        // the welcome, stays as it was.
        for destination in AgentSkill.Destination.allCases where !AgentSkill.isInstalled(destination) {
            UserDefaults.standard.set(false, forKey: destination.allowedKey)
        }
        skill = .declined
    }

    // ---- 5: the folder ---------------------------------------------------------

    /// The histories, read off the main thread, never looking at a folder in
    /// Documents, Desktop or Downloads (`RecentFolders`).
    func readFolders() {
        var store = history
        let preferring = RecentFolders.agent(for: trimmedCommand)
        let home = NSHomeDirectory()
        let chats = ChatFolder.root
        Task.detached(priority: .userInitiated) {
            let entries = store.load(resolvingProjects: false)
            let folders = RecentFolders.pick(
                from: entries, preferring: preferring, home: home, chatRoot: chats,
                resolve: { path in
                    var isDirectory: ObjCBool = false
                    guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
                          isDirectory.boolValue else { return nil }
                    if let guarded = RecentFolders.guardedRepository(of: path, home: home, pointer: { file in
                        var isFolder: ObjCBool = false
                        guard FileManager.default.fileExists(atPath: file, isDirectory: &isFolder),
                              !isFolder.boolValue else { return nil }
                        return try? String(contentsOfFile: file, encoding: .utf8)
                    }) { return guarded }
                    return GitWorktree.repositoryHome(containing: path) ?? path
                })
            await MainActor.run {
                self.history = store
                self.folders = folders
                if self.selectedFolder == nil { self.selectedFolder = folders.first }
            }
        }
    }

    /// Read early, so the agent page can choose the agent last used and the
    /// folder page is ready before anyone reaches it.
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

    func pickFolder(_ path: String) {
        picked = path
        selectedFolder = path
        missingFolder = nil
    }

    /// The folder list shown: one picked with Open Folder… first.
    var listedFolders: [String] {
        let found = folders ?? []
        guard let picked else { return found }
        return [picked] + found.filter { $0 != picked }
    }

    var folderSource: WelcomeFolderSource {
        if openedWithFolder != nil { return .dropped }
        guard let selectedFolder else { return .none }
        return selectedFolder == picked ? .opened : .recent
    }

    /// The main button on the last page: the folder chosen, after a look at
    /// it now that it was clicked (macOS may ask about Documents here, which
    /// is the moment it is expected).
    func openSelected() {
        guard let folder = selectedFolder else { return finish() }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory), isDirectory.boolValue else {
            missingFolder = folder
            folders = folders?.filter { $0 != folder }
            if picked == folder { picked = nil }
            selectedFolder = listedFolders.first
            return
        }
        finish(folder: folder)
    }

    /// Not Now on the last page: no folder.
    func notNow() {
        if page == .folder {
            selectedFolder = nil
            finish()
        } else {
            next()
        }
    }

    /// The start folder on offer beside the folder chosen: the folder it is
    /// kept in (`~/Sites` for `~/Sites/shop`), where someone who typed `cd
    /// sites` first thing in every terminal keeps their work. nil when that
    /// is no place to start (`StartFolder.offer`), or is the start folder
    /// already: then there is nothing to ask.
    var offeredStartFolder: String? {
        guard let selectedFolder,
              let offer = StartFolder.offer(forProject: selectedFolder, chatRoot: ChatFolder.root),
              offer != AppSettings.shared.startFolder else { return nil }
        return offer
    }

    // ---- the end -----------------------------------------------------------------

    func finish(folder: String? = nil) {
        guard !ended else { return }
        ended = true
        // The start folder, only with the switch on and the folder it was
        // offered beside opened: Not Now and Skip change nothing.
        if let folder, let start = StartFolder.offer(forProject: folder, chatRoot: ChatFolder.root),
           start == startFolderYes {
            AppSettings.shared.setStartFolder(start)
        }
        // Only what was chosen: a pick not confirmed yet, or, on a first run,
        // the agent the folder page showed starting when its button opened
        // the folder. A replay with nothing picked changes nothing.
        if commandTouched || (mode == .firstRun && folder != nil && !commandSettled) { confirmCommand() }
        host?.welcomeEnded(self, folder: folder ?? openedWithFolder, skipped: false)
    }

    func skip() {
        guard !ended else { return }
        ended = true
        installWatch?.cancel()
        host?.welcomeEnded(self, folder: nil, skipped: true)
    }

    var hasEnded: Bool { ended }

    /// The event for its end.
    func endedEvent(skipped: Bool, folder: String?) -> TelemetryEvent {
        let skillAnswer: WelcomeSkill
        switch skill {
        case .installed: skillAnswer = skillWasThereAtStart ? .already : .installed
        case .declined, .failed: skillAnswer = .declined
        case .offered, .claudeHasIt: skillAnswer = .notOffered
        }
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
                             folderFrom: folder == nil ? .none : folderSource,
                             notifications: notificationState, asked: askedNotifications, skill: skillAnswer)
    }

    // ---- words ---------------------------------------------------------------

    /// What an agent is called, for a tile.
    static func displayName(_ command: String) -> String {
        if let known = ReportedStatus.knownReporters[command] {
            return command == "opencode" ? "OpenCode" : known.name
        }
        switch command {
        case "gemini": return "Gemini CLI"
        case "cursor-agent": return "Cursor"
        case "goose": return "Goose"
        case "aider": return "Aider"
        case "cline": return "Cline"
        case "amp": return "Amp"
        default: return command
        }
    }

    /// A folder as listed: its name, and where it is under the home folder.
    static func place(_ path: String) -> (name: String, parent: String) {
        let name = (path as NSString).lastPathComponent
        var parent = (path as NSString).deletingLastPathComponent
        let home = NSHomeDirectory()
        if parent == home { parent = "~" } else if parent.hasPrefix(home + "/") {
            parent = "~" + parent.dropFirst(home.count)
        }
        return (name, parent)
    }
}

#if DEBUG
extension WelcomeModel {
    /// A page in a given state, for `WelcomeSnapshots`. Debug builds only.
    func stage(page: Welcome.Page, agents: [String]? = nil, command: String = "",
               notifications: Permissions.State? = nil, testSent: Bool = false,
               skill: SkillState = .offered, folders: [String]? = nil) {
        self.page = page
        agentsFound = agents
        commandDraft = command
        stagedNotifications = notifications
        self.testSent = testSent
        self.skill = skill
        self.folders = folders
        selectedFolder = folders?.first
    }
}
#endif

