import Foundation

struct PersistedSession: Codable {
    let id: UUID
    var name: String
    let title: String
    let cwd: String?
    /// Where the session was created, as opposed to where its shell had wandered
    /// by the time this was written. What a session opened beside this one
    /// inherits. See `Session.originCwd`.
    ///
    /// Absent in every file written before sessions had one, and there is no
    /// recovering it: the origin was never recorded, so the last known `cwd` is
    /// the only candidate and `SessionManager.restore` uses it. That is exactly
    /// what the old behaviour would have inherited anyway, so the migration
    /// changes nothing on the launch that reads an old file, and the drift stops
    /// from the next session on.
    let originCwd: String?
    let selected: Bool
    /// Where the name came from, as `Session.NameSource`'s raw value: "user",
    /// "agent", "model" or "placeholder". Decides who may replace it; see
    /// `docs/session-naming.md`. A raw string for the same reason
    /// `inspectorPane` is: what an unrecognised value should mean is
    /// `SessionManager.restore`'s call.
    let nameSource: String
    /// The branch a worktree session was opened on, for the row's tooltip.
    /// nil for a session outside one of Wortel's worktrees. A var, like
    /// `name`, for an archived session: its folder can be renamed and its
    /// branch can be, while it waits.
    var worktreeBranch: String?
    /// The colour you gave the session, as `SessionColour`'s raw value. A raw
    /// string like `nameSource`: a colour only a newer build knows is read as
    /// none by `restore`, without failing the decode.
    let colour: String?
    /// The main window the session is in (`Session.windowID`), matched
    /// against `windows.json`. Absent in older files and in any written by an
    /// older build, which drops it: the session then opens in the first window.
    var windowID: UUID?
    /// Whether the source-control panel is open for this session. Per-session
    /// because whether you want it depends on the session: a manager sitting in
    /// your home directory never needs it, the one in a repo always does.
    ///
    /// Optional, and the two falsy cases are **not** the same: `false` is a
    /// session you deliberately hid the panel on, `nil` is a file written before
    /// visibility was per-session and which therefore said nothing about it.
    /// Only `nil` inherits the old app-wide default (see
    /// `SessionStore.legacyGitPanelVisible`) — conflating the two would reopen
    /// the panel on every session you'd hidden.
    let gitPanelVisible: Bool?

    /// Which inspector pane this session shows, as its raw value — "changes",
    /// "history", "files". Kept a `String?` rather than the enum for the same
    /// reason `gitPanelVisible` is a `Bool?`: this type is a plain reading of
    /// the file, and what an absent *or unrecognised* value should fall back to
    /// is a migration decision. `SessionManager.restore` resolves both.
    ///
    /// nil means either a file written before panes were per-session, or a
    /// session that has simply never had one chosen. Those are the same thing
    /// here — both defer to the last pane chosen anywhere — which is why, unlike
    /// `gitPanelVisible`, this needs no separate legacy flag.
    let inspectorPane: String?

    /// The side column's tabs in strip order, as `SideTab` raw values, and the
    /// one in front. nil in every file written before the column had tabs:
    /// `SessionManager.restore` turns the old visible-and-pane pair into a
    /// one-tab strip, so a session that had Changes open opens on a Changes tab.
    let sideTabs: [String]?
    let activeSideTab: String?
    /// The side column's width in points, per session. nil until the divider is
    /// first dragged in that session (and in every older file), which means
    /// "the last width chosen anywhere".
    let sideColumnWidth: Double?
    /// The strip under the session's terminal: its tabs as `SideTab` raw
    /// values, the one in front, and whether it's showing. nil in older files:
    /// no strip. Files from when the strip held terminals only list bare
    /// UUIDs; `restore` reads those as terminal tabs.
    let bottomTabs: [String]?
    let activeBottomTab: String?
    let bottomVisible: Bool?
    /// What ⌘⇧T can bring back, as `ClosedTab` raw values, newest last.
    let closedTabs: [String]?
    /// The main area's tabs, the session's terminal (`session`) among them, as
    /// `SideTab` raw values, and the one in front (nil: the terminal). Which
    /// side the column is on. nil in older files: just the terminal, trailing.
    let mainTabs: [String]?
    let activeMainTab: String?
    let sideColumnLeading: Bool?
    /// `Session.browserAddresses`, keyed by the tab id's string. nil in older
    /// files: no browsers.
    let browserAddresses: [String: String]?
    /// `Session.gitCheckout`. nil in older files: follow the terminal.
    let gitCheckout: String?
    /// `Session.panesFolder`. nil in older files: the session's own folder.
    let panesFolder: String?
    /// `Session.tabHabits`, kind to region, raw values. nil in older files:
    /// everything opens in the column.
    let tabHabits: [String: String]?
    /// How the session's area is divided (`Session.splitLayout`, the tree as
    /// `SplitLayout` encodes it: the main row, the column, the strip and the
    /// panes), and each pane's tabs by the pane id's string. The tree is nil
    /// while the main row is all there is, and the panes while there are
    /// none, so a session with neither a column, a strip nor a split saves
    /// exactly what it saved before there was a tree.
    ///
    /// The column's and the strip's tabs are not in here: they are saved in
    /// `sideTabs` and `bottomTabs` as they always were, with whether each is
    /// up, so an older build shows them. A file from such a build has those
    /// and no leaf for them, which `WorkspaceTabs.normalized` puts in.
    ///
    /// Read leniently (`try?`): a tree or a pane this build can't read is no
    /// split, not a file that can't be opened. `SessionManager.restore` then
    /// puts whatever tabs it did read where they can be reached.
    let splitLayout: SplitLayout?
    let paneTabs: [String: PersistedPaneTabs]?
    /// The leaves of `splitLayout` whose share is still the guess they were
    /// put in at (`WorkspaceTabs.unsized`, by `SplitLayout.Leaf.rawValue`):
    /// a column or a strip opened in a session no window has laid out since,
    /// which includes every session of a file from before they were leaves
    /// that was not on screen before the next save. Restored as unsized, so
    /// the window gives each the session's width (or the strip's height)
    /// when it is first shown. nil when there are none, and in older files,
    /// where every saved share is taken as chosen.
    ///
    /// Until 2026-11-27 this was not saved: one save after an upgrade, the
    /// column of every session not on screen came back at a third of the
    /// window for good, instead of at its own width.
    let unsizedLeaves: [String]?

    /// The agent CLI running in this session when the app last quit, and how it
    /// was launched — the input to resuming it on the next launch.
    ///
    /// This is recorded here rather than read back from the shell integration's
    /// marker file because a **clean quit destroys that marker**: killing the
    /// agent hands control back to the shell, which prints one last prompt on its
    /// way down, and that prompt's `precmd` deletes the marker before the next
    /// launch can ever read it. The app already knows what's running (the live
    /// badge), so it snapshots it at termination instead. Markers remain the
    /// live-state source and still cover the crash case, where nothing gets to
    /// clean up.
    let runningAgent: String?
    let runningModel: String?
    /// The exact launch command, for agents with no "continue last" primitive.
    let runningArgv: String?
    /// The agent's own conversation id, observed from the transcript file the
    /// running agent held open at quit. Exact, where `cwd` alone can only guess —
    /// it's what lets a repo with two agent sessions resume each into the right
    /// conversation. nil when it couldn't be observed; the guess still applies.
    let runningConversationID: String?
    /// When that agent started, as its marker says: which run the saved
    /// conversation is of (`SessionManager.savedConversation`).
    let runningStartedAt: Date?
    /// The folder that agent was started in, as its marker says. Not always
    /// `cwd`: bash reports its folder only at a prompt, so `cd ~/b && codex`
    /// in a session at `~/a` leaves `cwd` at `~/a`, and the conversation is
    /// `~/b`'s (Codex and Pi look one up by folder). nil in a file from
    /// before 2026-12-03, which means `cwd`.
    let runningCwd: String?
    /// Set when the agent named by `runningAgent` was asleep at the save
    /// (`AgentSleep`): "finished" or "waiting", for which clock it was on.
    /// The next launch then leaves it asleep, and resumes it when the session
    /// is selected instead of at once. A build from before this field reads
    /// `runningAgent` alone and resumes it at launch, which loses nothing.
    let agentAsleep: String?
    /// When keys last went into the session, for deep sleep's "typed and
    /// not sent": an agent with a prompt half written gets the long clock,
    /// and a relaunch must not forget that there may be one.
    let lastTypedAt: Date?
    /// `Session.createdAt` and `Session.lastSentAt`, for the sidebar's
    /// order. Absent in older files, and an older build drops them on its
    /// next save; either way the order falls back (`SectionSort`).
    let createdAt: Date?
    let lastSentAt: Date?
    /// The last Claude conversation this session was seen writing to, kept
    /// **whether or not** that agent is still running.
    ///
    /// `runningConversationID` answers "what was running at quit", and goes
    /// away with the agent. This answers "which conversation is this session's",
    /// which is a different fact and must not depend on the first: an agent
    /// that died for an outside reason (on 2026-10-07, a keeper force-quit from
    /// the Dock) had its id dropped at the very next save, and from then on
    /// nothing on disk said which conversation belonged where. Resuming from a
    /// surviving marker then fell back to the newest transcript per directory,
    /// which hands two sessions in one repo the same conversation. Overwritten
    /// when a newer conversation is observed; never cleared by an exit.
    let lastConversationID: String?
    /// The session's port block (`PortBlock`), by its first port. Absent in
    /// files from before sessions had one; `restore` gives those one.
    let portBase: Int?
    /// `Session.remindAt`. nil in older files, and for a session with no
    /// reminder. A var: an archived session keeps none (`archivedEntry`).
    var remindAt: Date?
    /// What the session's agent last said it was doing (`ProgramStatus.State`,
    /// by its name), when it is one that reports its own state. nil for one
    /// that does not, and in older files. Kept so that an agent still running
    /// at the next launch is taken at its word from the start, instead of
    /// being guessed at until it next says something.
    let reportedState: String?
    /// `Session.agentPaintedDark`: whether the Mac was dark when the running
    /// agent started. nil with no agent and in older files, where an agent
    /// still running is taken to have started in the appearance of the launch.
    let agentPaintedDark: Bool?

    // Tolerate older files without a `name` / `nameSource` field.
    enum CodingKeys: String, CodingKey {
        case id, name, title, cwd, originCwd, selected, nameSource, worktreeBranch, colour, windowID
        case gitPanelVisible, inspectorPane, sideTabs, activeSideTab, sideColumnWidth
        case bottomTabs, activeBottomTab, bottomVisible, closedTabs
        case mainTabs, activeMainTab, sideColumnLeading, browserAddresses, gitCheckout, panesFolder, tabHabits
        case splitLayout, paneTabs, unsizedLeaves
        case runningAgent, runningModel, runningArgv, runningConversationID, runningStartedAt, runningCwd
        case lastConversationID, portBase, remindAt, agentAsleep, lastTypedAt
        case createdAt, lastSentAt
        case reportedState, agentPaintedDark
    }
    /// Read-only: the flag `nameSource` replaced. Kept apart from `CodingKeys`
    /// so the synthesised encoder never writes it again.
    private enum LegacyKeys: String, CodingKey {
        case nameIsUserSet
    }
    init(id: UUID, name: String, title: String, cwd: String?, originCwd: String? = nil,
         selected: Bool, nameSource: String, worktreeBranch: String? = nil,
         colour: String? = nil, windowID: UUID? = nil,
         gitPanelVisible: Bool?, inspectorPane: String? = nil,
         sideTabs: [String]? = nil, activeSideTab: String? = nil,
         sideColumnWidth: Double? = nil,
         bottomTabs: [String]? = nil, activeBottomTab: String? = nil, bottomVisible: Bool? = nil,
         closedTabs: [String]? = nil,
         mainTabs: [String]? = nil, activeMainTab: String? = nil,
         sideColumnLeading: Bool? = nil,
         browserAddresses: [String: String]? = nil,
         gitCheckout: String? = nil,
         panesFolder: String? = nil,
         tabHabits: [String: String]? = nil,
         splitLayout: SplitLayout? = nil,
         paneTabs: [String: PersistedPaneTabs]? = nil,
         unsizedLeaves: [String]? = nil,
         runningAgent: String? = nil, runningModel: String? = nil, runningArgv: String? = nil,
         runningConversationID: String? = nil, runningStartedAt: Date? = nil,
         runningCwd: String? = nil,
         lastConversationID: String? = nil,
         portBase: Int? = nil, remindAt: Date? = nil, agentAsleep: String? = nil,
         lastTypedAt: Date? = nil, createdAt: Date? = nil, lastSentAt: Date? = nil,
         reportedState: String? = nil, agentPaintedDark: Bool? = nil) {
        self.id = id; self.name = name; self.title = title; self.cwd = cwd
        self.originCwd = originCwd
        self.selected = selected; self.nameSource = nameSource
        self.worktreeBranch = worktreeBranch
        self.colour = colour
        self.windowID = windowID
        self.gitPanelVisible = gitPanelVisible
        self.inspectorPane = inspectorPane
        self.sideTabs = sideTabs
        self.activeSideTab = activeSideTab
        self.sideColumnWidth = sideColumnWidth
        self.bottomTabs = bottomTabs
        self.activeBottomTab = activeBottomTab
        self.bottomVisible = bottomVisible
        self.closedTabs = closedTabs
        self.mainTabs = mainTabs
        self.activeMainTab = activeMainTab
        self.sideColumnLeading = sideColumnLeading
        self.browserAddresses = browserAddresses
        self.gitCheckout = gitCheckout
        self.panesFolder = panesFolder
        self.tabHabits = tabHabits
        self.splitLayout = splitLayout
        self.paneTabs = paneTabs
        self.unsizedLeaves = unsizedLeaves
        self.runningAgent = runningAgent; self.runningModel = runningModel
        self.runningArgv = runningArgv
        self.runningConversationID = runningConversationID
        self.runningStartedAt = runningStartedAt
        self.runningCwd = runningCwd
        self.lastConversationID = lastConversationID
        self.portBase = portBase
        self.remindAt = remindAt
        self.agentAsleep = agentAsleep
        self.lastTypedAt = lastTypedAt
        self.createdAt = createdAt
        self.lastSentAt = lastSentAt
        self.reportedState = reportedState
        self.agentPaintedDark = agentPaintedDark
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Only the id is required. Every other field this build can't read as
        // what it expects (a newer or older build wrote it otherwise) reads
        // as absent: it costs that field, not the list. Strict, one such
        // field made the whole file unreadable, which starts the app with no
        // sessions (`SessionFileTests.testOneOddSessionDoesNotCostTheOthers`).
        // The id still does that: a session without one that reads as a
        // UUID fails the list, as before. No build has written one.
        id = try c.decode(UUID.self, forKey: .id)
        title = c.lenient(String.self, .title) ?? "shell"
        name = c.lenient(String.self, .name) ?? "Session"
        cwd = c.lenient(String.self, .cwd)
        // Left nil for older files, like the two below: what a session with no
        // recorded origin should fall back to is `restore`'s decision, not this
        // type's. (It falls back to `cwd`, the only evidence there is.)
        originCwd = c.lenient(String.self, .originCwd)
        selected = c.lenient(Bool.self, .selected) ?? false
        // Files written before sources existed said only whether the user had
        // named the session. A `true` is exactly `user`; a `false` was a default
        // or a model guess, and both are things anything may now replace, so
        // `placeholder`. Older still (no flag at all) is treated as user-set, so
        // the feature never surprises anyone by relabelling a session they had
        // long since settled on.
        if let source = c.lenient(String.self, .nameSource) {
            nameSource = source
        } else {
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            let userSet = legacy.lenient(Bool.self, .nameIsUserSet) ?? true
            nameSource = userSet ? "user" : "placeholder"
        }
        // Absent for every session written before worktree sessions carried
        // their branch, and for any session outside a worktree; both mean "no
        // branch to show", and `restore` asks git for the ones that are in one.
        // So is the reftable stub, which earlier builds saved as the branch
        // (`GitWorktree.reftableStubBranch`).
        worktreeBranch = c.lenient(String.self, .worktreeBranch)
            .flatMap { $0 == GitWorktree.reftableStubBranch ? nil : $0 }
        // Absent for every session never given a colour, and in every file
        // written before there were any: both mean none.
        colour = c.lenient(String.self, .colour)
        windowID = c.lenient(UUID.self, .windowID)
        // Left nil for older files rather than defaulted here: what an absent
        // field should fall back to is a migration decision, and this type stays
        // a plain reading of the file. `SessionManager.restore` resolves it.
        gitPanelVisible = c.lenient(Bool.self, .gitPanelVisible)
        // Same reasoning, and the same deliberate nil: an absent pane is a
        // session with no preference, and which pane that should mean is
        // `restore`'s call, not this type's.
        inspectorPane = c.lenient(String.self, .inspectorPane)
        sideTabs = c.lenient([String].self, .sideTabs)
        activeSideTab = c.lenient(String.self, .activeSideTab)
        sideColumnWidth = c.lenient(Double.self, .sideColumnWidth)
        bottomTabs = c.lenient([String].self, .bottomTabs)
        activeBottomTab = c.lenient(String.self, .activeBottomTab)
        bottomVisible = c.lenient(Bool.self, .bottomVisible)
        closedTabs = c.lenient([String].self, .closedTabs)
        mainTabs = c.lenient([String].self, .mainTabs)
        activeMainTab = c.lenient(String.self, .activeMainTab)
        sideColumnLeading = c.lenient(Bool.self, .sideColumnLeading)
        browserAddresses = c.lenient([String: String].self, .browserAddresses)
        gitCheckout = c.lenient(String.self, .gitCheckout)
        panesFolder = c.lenient(String.self, .panesFolder)
        tabHabits = c.lenient([String: String].self, .tabHabits)
        // Not `try`: a damaged tree, or one from a build that splits in a
        // way this one doesn't know, must not cost the whole session list.
        splitLayout = try? c.decodeIfPresent(SplitLayout.self, forKey: .splitLayout)
        // Pane by pane: one value that can't be read costs that pane, not
        // the others, whose terminals would lose their row.
        paneTabs = (try? c.decodeIfPresent([String: LenientPaneTabs].self, forKey: .paneTabs))
            .map { $0.compactMapValues(\.value) }
        // Leniently too: a value this build can't read is a share taken as
        // chosen, which is what a file without it means.
        unsizedLeaves = (try? c.decodeIfPresent([String].self, forKey: .unsizedLeaves)) ?? nil
        // Absent in files written before agent resume moved off the marker file,
        // and absent for any session with no agent running at quit — both mean
        // "nothing to resume", so a plain nil is the whole migration.
        runningAgent = c.lenient(String.self, .runningAgent)
        runningModel = c.lenient(String.self, .runningModel)
        runningArgv = c.lenient(String.self, .runningArgv)
        runningConversationID = c.lenient(String.self, .runningConversationID)
        runningStartedAt = c.lenient(Date.self, .runningStartedAt)
        runningCwd = c.lenient(String.self, .runningCwd)
        // Older files never recorded it; the running id, when there is one, is
        // the same fact for a session whose agent was alive at quit.
        lastConversationID = c.lenient(String.self, .lastConversationID)
            ?? runningConversationID
        portBase = c.lenient(Int.self, .portBase)
        agentAsleep = c.lenient(String.self, .agentAsleep)
        lastTypedAt = c.lenient(Date.self, .lastTypedAt)
        createdAt = c.lenient(Date.self, .createdAt)
        lastSentAt = c.lenient(Date.self, .lastSentAt)
        remindAt = c.lenient(Date.self, .remindAt)
        reportedState = c.lenient(String.self, .reportedState)
        agentPaintedDark = c.lenient(Bool.self, .agentPaintedDark)
    }
}

/// One pane's row as it's saved: its tabs as `SideTab` raw values, and the one
/// in front. A plain reading of the file, like `PersistedSession`: which tabs
/// are real and what is in front when the file doesn't say is `restore`'s.
struct PersistedPaneTabs: Codable, Equatable {
    let tabs: [String]
    let active: String?

    init(tabs: [String], active: String? = nil) {
        self.tabs = tabs
        self.active = active
    }

    private enum CodingKeys: String, CodingKey { case tabs, active }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        tabs = (try? c.decodeIfPresent([String].self, forKey: .tabs)) ?? []
        active = try? c.decodeIfPresent(String.self, forKey: .active)
    }
}

/// A saved pane that may not be one: nil for a value that isn't an object
/// at all, so `paneTabs` can be read entry by entry.
private struct LenientPaneTabs: Decodable {
    let value: PersistedPaneTabs?
    init(from decoder: Decoder) throws { value = try? PersistedPaneTabs(from: decoder) }
}

extension PersistedSession {
    /// The session's tabs as this entry has them, made consistent: what
    /// `SessionManager.restoredSession` gives a session, in one pure function
    /// so a test runs the same steps. `panelVisible` is whether the column
    /// was up (the entry's own, or the old app-wide flag for a file from
    /// before it was per session), and `defaultPane` the pane a file from
    /// before the column had tabs opens its column on, when the entry names
    /// none.
    func restoredTabs(panelVisible: Bool, defaultPane: InspectorPane) -> WorkspaceTabs {
        // The column's tabs. A file from before the column had them said only
        // whether it was up and on which pane, and that becomes a strip of
        // one: a session with Changes open opens on a Changes tab, and one
        // that never had the column up starts with none, which is also what
        // makes its first ⌘⌥G open the pane you'd expect.
        var tabs = WorkspaceTabs(
            main: (mainTabs ?? []).compactMap(SideTab.init(rawValue:)),
            activeMain: activeMainTab.flatMap(SideTab.init(rawValue:)),
            side: (sideTabs ?? []).compactMap(SideTab.init(rawValue:)),
            activeSide: activeSideTab.flatMap(SideTab.init(rawValue:)),
            sideVisible: panelVisible,
            bottom: (bottomTabs ?? []).compactMap(Self.stripTab),
            activeBottom: activeBottomTab.flatMap(Self.stripTab),
            bottomVisible: bottomVisible ?? false,
            closed: (closedTabs ?? []).compactMap(ClosedTab.init(rawValue:)),
            habits: Dictionary(uniqueKeysWithValues: (tabHabits ?? [:]).compactMap { key, value in
                TabKind(rawValue: key).flatMap { kind in TabRegion(rawValue: value).map { (kind, $0) } }
            }),
            // Before the tree is put right: it is the edge a column with no
            // leaf of its own yet is given one at.
            sideLeading: sideColumnLeading ?? false)
        // The panes split off the main area. A pane whose key isn't an id
        // still has tabs, a terminal among them perhaps: they go in a pane of
        // their own under a new id, which no leaf of the tree names, so
        // `normalized` folds it into the main row. That, a leaf with no pane
        // and a tree that couldn't be read are `normalized`'s, which never
        // leaves a tab (a terminal with a shell in the keeper) without a row.
        for (key, pane) in paneTabs ?? [:] {
            tabs.panes[UUID(uuidString: key) ?? UUID()] = WorkspaceTabs.PaneTabs(
                tabs: pane.tabs.compactMap(SideTab.init(rawValue:)),
                active: pane.active.flatMap(SideTab.init(rawValue:)))
        }
        // The tree as it was saved, or none. A file from before the column
        // and the strip were leaves of it has their tabs and no place for
        // them (no tree at all, or one of panes only): `normalized` puts
        // each where it opens, to be sized by the window when it is shown.
        tabs.layout = splitLayout ?? SplitLayout()
        // A share that was saved is not a guess, whatever making `tabs`
        // put in the tree it had before this one, unless the file says it
        // was still one (`unsizedLeaves`). Those, and the leaves
        // `normalized` puts in for a file without them in its tree, are
        // given their size when the session is first shown.
        tabs.unsized = Set((unsizedLeaves ?? []).compactMap(SplitLayout.Leaf.init(rawValue:)))
        if sideTabs == nil, panelVisible {
            let pane = inspectorPane.flatMap(InspectorPane.init(rawValue:)) ?? defaultPane
            tabs.side = [.pane(pane)]
            tabs.activeSide = .pane(pane)
        }
        // A column or a strip an older build had hidden with its tabs kept:
        // its panes closed, anything else in it on screen. Nothing is hidden
        // any more (`WorkspaceTabs.showHidden`).
        tabs.showHidden()
        // Whatever the file said, made consistent: the terminal in the main
        // row exactly once, what's in front something the row has, an empty
        // column or strip hidden. See `WorkspaceTabs.normalized`.
        return tabs.normalized()
    }

    /// `unsized` as the file keeps it: the leaves of `layout` still at a
    /// guessed share, in a fixed order, or nil when there are none (and
    /// then the key is not written at all).
    static func savedUnsized(_ unsized: Set<SplitLayout.Leaf>, in layout: SplitLayout) -> [String]? {
        let saved = unsized.filter(layout.contains).map(\.rawValue).sorted()
        return saved.isEmpty ? nil : saved
    }

    /// A strip tab as saved: a `SideTab` raw value, or, in files from when the
    /// strip held terminals only, a bare UUID.
    private static func stripTab(_ raw: String) -> SideTab? {
        SideTab(rawValue: raw) ?? UUID(uuidString: raw).map { .terminal($0) }
    }
}

/// Persists the session list (order, titles, cwds, selection) to
/// Application Support. App state, not user config — Wortel stays zero-config.
/// Writes are debounced; `saveNow` runs synchronously for termination.
@MainActor
final class SessionStore {
    /// Panel visibility used to be one app-wide UserDefaults flag. Sessions
    /// persisted before it moved onto the session say nothing about it, and
    /// inherit this once so nobody's panel vanishes on update; they carry their
    /// own value from the next save on. Read-only — nothing writes this key any
    /// more, and it goes dead once every session has been re-saved.
    static var legacyGitPanelVisible: Bool {
        UserDefaults.standard.bool(forKey: "git.panelVisible")
    }

    /// `sessions.json` in the data folder, unless a test gives another.
    let fileURL: URL

    init(url: URL? = nil) {
        fileURL = url ?? DataDirectory.file("sessions.json")
    }

    private var pendingSave: DispatchWorkItem?

    /// Whether `load` has run. **Nothing is saved before it has**
    /// (2026-09-29): a launch that failed before reading the file (an
    /// exception thrown while building the window) had no sessions, and saved
    /// that on its way out over every session there was. The shells lived on
    /// in the keeper; the list of what they were did not. `SessionManager`
    /// keeps the same rule as `hasRestored`; this is the one that holds for
    /// any caller.
    private(set) var hasLoaded = false

    /// Whether the last `load` read the file, or found none. False when there
    /// was one and it couldn't be read: nothing may then be inferred from what
    /// the list *doesn't* contain (see `SessionManager.recoverOrphanedShells`).
    private(set) var loadedCleanly = true

    /// What reading the file came to. Only a file that isn't there is an
    /// empty list; one that is there and can't be read says nothing about
    /// which sessions exist.
    enum Loaded {
        case sessions([PersistedSession])
        case missing
        case unreadable
    }

    nonisolated static func read(_ url: URL) -> (Loaded, Error?) {
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            let cocoa = error as NSError
            let posix = cocoa.userInfo[NSUnderlyingErrorKey] as? NSError
            let missing = (cocoa.domain == NSCocoaErrorDomain && cocoa.code == NSFileReadNoSuchFileError)
                || (cocoa.domain == NSPOSIXErrorDomain && cocoa.code == Int(ENOENT))
                || (posix?.domain == NSPOSIXErrorDomain && posix?.code == Int(ENOENT))
            return (missing ? .missing : .unreadable, missing ? nil : error)
        }
        do {
            return (.sessions(try JSONDecoder().decode([PersistedSession].self, from: data)), nil)
        } catch {
            return (.unreadable, error)
        }
    }

    func load() -> [PersistedSession] {
        hasLoaded = true
        let (loaded, error) = Self.read(fileURL)
        switch loaded {
        case .sessions(let sessions):
            loadedCleanly = true
            return sessions
        case .missing:
            loadedCleanly = true
            return []
        case .unreadable:
            // Unreadable is not empty. Starting fresh is still the only way to
            // open a window, but the next save would overwrite the list, and
            // with it every session's id: the shells the keeper is holding for
            // them could then never be attached to, or closed, again. Set it
            // aside so it can be recovered. One copy, replaced each time, so a
            // file that keeps failing doesn't leave a trail. A file that is
            // there and can't be read at all is the same case as one that
            // doesn't decode.
            loadedCleanly = false
            NSLog("sessions.json unreadable, set aside: %@", String(describing: error))
            try? FileManager.default.removeItem(at: asideURL)
            try? FileManager.default.copyItem(at: fileURL, to: asideURL)
            return []
        }
    }

    /// Where an unreadable file is set aside: beside it, one copy.
    var asideURL: URL {
        fileURL.deletingLastPathComponent().appendingPathComponent("sessions.unreadable.json")
    }

    func scheduleSave(_ provider: @escaping () -> [PersistedSession]) {
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.saveNow(provider())
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: work)
    }

    func saveNow(_ sessions: [PersistedSession]) {
        pendingSave?.cancel()
        pendingSave = nil
        guard hasLoaded else {
            NSLog("session store: not saved, the file was never read")
            return
        }
        do {
            let url = fileURL
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(sessions)
            try data.write(to: url, options: .atomic)
        } catch {
            NSLog("session store save failed: %@", error.localizedDescription)
        }
    }
}

/// A worktree session you closed, waiting in ⌘P's Archived rows to be
/// continued: the session exactly as it would have been saved, its agent and
/// conversation included, and the worktree it lives in.
///
/// **Kept in a file of its own** (`archived-sessions.json`), never in
/// `sessions.json`: an older build reads that one, and would start every
/// archived session again as a live shell. This file it never opens.
struct ArchivedSession: Codable, Identifiable {
    var session: PersistedSession
    let archivedAt: Date
    /// The worktree's folder: where the shell starts again, and what's
    /// recreated from the branch when it has gone.
    let checkout: String
    /// The repository the worktree belongs to (`GitWorktree.Linked.repoHome`).
    let repoHome: String?
    /// Wortel made the worktree, so it may offer to delete it.
    let isOwned: Bool

    var id: UUID { session.id }
    var name: String { session.name }
    var folderPath: String? { SessionName.folder(of: session.name) }
    var leafName: String { SessionName.leaf(of: session.name) }
    var branch: String? { session.worktreeBranch }

    init(session: PersistedSession, archivedAt: Date, checkout: String, repoHome: String?, isOwned: Bool) {
        self.session = session
        self.archivedAt = archivedAt
        self.checkout = checkout
        self.repoHome = repoHome
        self.isOwned = isOwned
    }

    enum CodingKeys: String, CodingKey { case session, archivedAt, checkout, repoHome, isOwned }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        session = try c.decode(PersistedSession.self, forKey: .session)
        checkout = try c.decode(String.self, forKey: .checkout)
        // Absent only in a hand-edited file; "now" keeps it archived.
        archivedAt = try c.decodeIfPresent(Date.self, forKey: .archivedAt) ?? Date()
        repoHome = try c.decodeIfPresent(String.self, forKey: .repoHome)
        // Unknown means not Wortel's: the one reading that can't delete work.
        isOwned = try c.decodeIfPresent(Bool.self, forKey: .isOwned) ?? false
    }
}

/// `archived-sessions.json`. Written whole on every change: it changes only
/// when you archive, restore or delete one, and it's small.
enum ArchiveStore {
    private static var fileURL: URL { DataDirectory.file("archived-sessions.json") }

    static func load(from url: URL = fileURL) -> [ArchivedSession] {
        guard let data = try? Data(contentsOf: url) else { return [] }
        // One unreadable entry costs that entry, not the file.
        struct Lenient: Decodable {
            let value: ArchivedSession?
            init(from decoder: Decoder) throws { value = try? ArchivedSession(from: decoder) }
        }
        guard let entries = try? JSONDecoder().decode([Lenient].self, from: data) else {
            // Not a list at all: a damaged file, or one a newer build wrote.
            // Set aside rather than read as empty, or the next archive would
            // write one entry over every session in it.
            let aside = url.deletingPathExtension()
                .appendingPathExtension("unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: url, to: aside)
            NSLog("archived sessions unreadable, kept as %@", aside.lastPathComponent)
            return []
        }
        return entries.compactMap(\.value)
    }

    static func save(_ archived: [ArchivedSession], to url: URL = fileURL) {
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            if archived.isEmpty {
                try? FileManager.default.removeItem(at: url)
                return
            }
            try JSONEncoder().encode(archived).write(to: url, options: .atomic)
        } catch {
            NSLog("archived sessions save failed: %@", error.localizedDescription)
        }
    }
}

extension PersistedSession {
    /// The conversation saved for this session's running agent, if the save
    /// was of the run `marker` records: a crash can leave a marker for a run
    /// that began after the last save, and the saved id is then another
    /// run's. The same run by its start time; a save from before start times
    /// were kept (2026.47 and older) by its agent and command line. With no
    /// marker, the saved run is the only one there is.
    func savedConversation(forRunOf marker: AgentMarker?) -> String? {
        guard let saved = runningConversationID else { return nil }
        guard let marker else { return saved }
        if let savedStart = runningStartedAt, let started = marker.startedAt {
            return abs(savedStart.timeIntervalSince(started)) < 2 ? saved : nil
        }
        return runningAgent == marker.agent && runningArgv == marker.argv ? saved : nil
    }
}

private extension KeyedDecodingContainer {
    /// `key` as a `T`, or nil when it is absent, null, or not a `T`.
    func lenient<T: Decodable>(_ type: T.Type, _ key: Key) -> T? {
        (try? decodeIfPresent(type, forKey: key)) ?? nil
    }
}
