# Decisions

What was decided, why, and what was tried and taken out. Its job is to stop a
deliberate choice being undone by someone who didn't know it was one, and to
stop a dead end being walked a second time.

Look here before changing how something works. If what you want to build is
listed under "tried and dropped", the reason it was dropped is the thing to
answer first.

Each entry has a date, the decision, the reason, and the commit where the
reasoning is written out in full (`git show <hash>`). Add to it in the same
commit as the change: one entry, newest last within its section. An entry is
never deleted; a reversal gets a new entry that names the old one.

Deeper records for single areas: `macos/docs/worktrees.md`,
`macos/docs/file-preview.md`, `macos/docs/session-naming.md`,
`macos/docs/cli.md`, `macos/docs/telemetry.md`, `macos/docs/running-processes.md`.

## The product

- **2026-07-10. The name is Wortel.** It was Vellum for the first two days
  (`240164f`). A rename to Terminaal was built on 2026-07-29 and not merged:
  the name stayed Wortel.
- **2026-07-08. Configuration is the bundled `wortel.conf` and nothing else.**
  The user's Ghostty config is never loaded, and neither are CLI arguments,
  which on macOS means Xcode's debug flags (`0197ac4`).
- **2026-09-03. No settings window, ever, and `wortel.conf` cannot grow keys.**
  libghostty rejects keys it doesn't know. A preference becomes a command or a
  checkmark menu item (`c770301`, `14764bd`). The window half was reversed on
  2026-11-18, below; the `wortel.conf` half stands.
- **2026-11-18. "No settings window, ever" was reversed.** There is one, on
  ⌘,, and it is kept short. A row is for something **decided once that truly
  differs per person**: the commit box in Source Control, where a server
  opens, automatic updates, anonymous usage data. Their checkmarks left the
  menus (the usage-data switch is still in the sidebar's ⓘ too). What is
  flipped while working stays a checkmark in the View menu (Sort Unread
  First, which side the column is on; that second one went with the splits
  on 2026-11-26, when the side column stopped being a place). What
  the app can know for itself gets
  no switch. Fonts, colours, keys and scrollback are still decided once, and
  font size is still ⌘+ and ⌘−. Why now: people who never file their sessions
  needed to say what a new session starts, and the answer that needed no
  setting (start the agent of the session you are on) could not be predicted
  by the person pressing ⌘N. A new row needs the same argument: who differs,
  and why can't the app know? The window is drawn as Wortel's own are (its
  titlebar row with two tabs, rows in boxes on a page), chosen the same day
  over the system's preferences window, which was built and used first
  (`macos/docs/architecture/settings.md`).
- **2026-11-18. A new session starts what Settings says, and nothing unless
  it says so.** Settings ▸ New sessions start with is one line, typed into
  the new shell as its first command (the way `wortel new -- <command>` is):
  `claude`, `claude --model opus`, anything. Empty, which is how it ships,
  is a terminal. The field has a pull-down of the agents found on the Mac,
  asked of the login shell when the window opens. All four ways in follow it.
  `wortel new` does not (a script says `--` when it wants a command), and
  neither does the session made at launch. Tried first and dropped before it
  shipped: starting the agent of the session you are on, which nobody could
  predict, and a menu of agents, which was more than the one line. Asking
  once at first launch was put off until it is shown to be needed.
- **2026-11-18. New Terminal (⌃⌘N) exists only while Settings names a
  command.** It is ⌘N without that line, in the Session menu, the sidebar's
  + and a folder's menu. With the field empty it would be a second New
  Session, so it is absent. This is the answer the "four ways" entry below
  asks for: not a fifth place to start, the same place minus one typed line.
- **2026-11-23. New Terminal at Home, on the same condition.** With an agent
  in the field, ⌥⌘N starts it in a folder of its own, and the plain shell at
  home that ⌥⌘N used to be took a ⌃⌘N and a `cd`. It is ⌥⌘N minus the typed
  line, as New Terminal is ⌘N minus it: in the Session menu and the
  sidebar's +, on ⌃⌥⌘N (⌃ for "without the command", ⌥ for "at home"). The
  + menu is in three groups by where the session lands: where you are
  (session, terminal, worktree), at home, and Open Folder. Its items show
  no keys: that was tried the same day, to teach them, and taken out for
  making a short menu wide and busy. The Session menu has them. Its worktree item is "New Worktree…", as a folder's menu has
  it; the Session menu keeps the full "New Worktree Session…". Since
  2026-12-04 the + is gone and this menu is the sidebar's New Session row's
  "…" and right-click (under Sidebar, below).
- **2026-09-29. "Wortel has no tabs" was reversed.** Tabs in three fixed places:
  the main area, a side column, a bottom strip. Still no splits and no free
  grid. The terminal engine's own tab and split actions still return
  "unhandled" (`9c864df`, `50ec9ca`). "No splits" held until 2026-11-26,
  when it was reversed (the first two entries of "Window, terminal and
  keys"; released in 2026.50.1). "Three fixed places" held until
  the same day: the side column and the strip are splits of one tree now,
  which open where they always did. The engine's "unhandled" stands.
- **2026-08-08. "Deliberately no CLI" was reversed.** The `wortel` command
  exists so that Wortel never needs a per-agent integration (`76ea9f8`).
- **2026-08-04. No invented benchmark numbers**, on the site or anywhere
  (`a55082b`).
- **2026-11-23. A Mac with no agent is told so once, and offered three.**
  Of the first ten installs that report, three never started an agent and
  none of those came back another day. The permissions popover gets a Setup
  section, there only while something is missing: "An agent" (Claude Code,
  Codex or Pi) and "Git" (`decisions.md`, Git panel). Picking an agent puts
  that agent's own one-line installer on a prompt, unsent
  (`AgentInstall`, `SessionManager.offerCommand`): the person reads it and
  presses Return, in their own shell. Wortel downloads, runs and installs
  nothing, and writes nothing into the agent afterwards, so "the agent is a
  guest" holds. Only agents whose installer needs nothing a new Mac lacks:
  a line starting with `npm` or `brew` is two more installs there. Each
  line was read off the agent's own page that day. Whether the Mac has an
  agent is asked (the usual folders, then the login shell) only until the
  answer has been yes once, or an agent has run in a session, and never
  after. Only the shell's own "none" counts as a no: when it gave no answer
  (too slow, a shell Wortel can't ask) nothing is said, because the folders
  alone miss a version manager's and every alias, and "no agent" in front
  of someone who has had one for a year is worse than silence. A marker
  alone is not an agent either: the shell writes it from the command line,
  for `claude` typed on a Mac without it and for a whole
  `npm install -g @anthropic-ai/claude-code`, so it would have taken the
  row away for good (and waiting five seconds first, tried the same day, is
  outlasted by an install). A marker has the shell asked again; a status
  report is an agent. The line is typed only where it will be
  seen, the terminal in front of its session, and otherwise in a new
  session. The missing agent raises the sidebar's icon until the popover has
  been opened once: someone who uses Wortel as a plain terminal is told one
  time. Not built: the same for updating an agent that is too old. Which
  installer it came from can be guessed wrong, and how often it happens is
  not known yet (`agent_outdated`, below, counts it).
- **2026-12-01. Settings has Appearance: System, Light or Dark.** Asked for
  by the owner. Who differs: someone who keeps the Mac light and wants the
  terminal dark (or the other way round), which the app cannot know. A
  Settings row and not a View menu checkmark, because it is set once. Drawn
  as the Mac's System Settings ▸ Appearance draws its own, three pictures of
  the window with the accent's ring around the one chosen, not a pop-up
  menu: the choice is something to see. It sets `NSApp.appearance` and
  nothing else, since every part of the app that is light or dark already
  follows the app's appearance (`macos/docs/appearance.md`), and it is
  applied before libghostty starts at launch. System, which is the Mac's,
  is the default (`macos/docs/architecture/settings.md`).
- **2026-12-04. A first launch opens the welcome.** Five pages in a window
  of their own (`macos/Wortel/Welcome/`): what Wortel is, which agent new
  sessions start, notifications, the skill, and a folder to begin in. It
  ends in that folder with the agent running. This reverses "asking once at
  first launch was put off until it is shown to be needed" (2026-11-18): it
  was shown. Of 13 installs that reported a first launch since 2026-11-13,
  the 5 that never started an agent never came back, 7 of the 8 that did
  came back, and 1 had set what new sessions start. Not taken from the app
  that prompted it (Rex): a look-and-feel step, since Wortel's look is
  decided once, and leaving every new tab a plain terminal. A window of its
  own and not a page over the main window: it is composed for one size,
  nothing has to be switched off while it is up, and a replay never covers
  a running terminal. On a first run the main window is held back until a
  session exists, so a first launch shows one thing. Closing it is Skip;
  quitting half way opens it again on the same page. Only on the real data
  folder: a test copy meets it only with `WORTEL_WELCOME=1`.
- **2026-12-05. The welcome asks in pop-ups, and its pictures are the
  app's window.** The first build asked in the cards on the photos. Nobody
  saw that they could be clicked, and the folder list there read as loose
  pieces. Pages 2 and 5 now ask in a pop-up beside the words; pages 3 and 5
  show the window the choice leads to. Tried and turned down on the way: the
  choices in the column with a still picture of the app, and with a scene
  per page that played it ("terrible"; kept on a local branch,
  `welcome-film-experiment`). Do not redesign the pages around animation
  without being asked.
- **2026-12-04. An existing install that never named a command meets the
  welcome once.** After the update, over the running app, and never again
  once closed. One with a command set never sees it by itself. The people
  who tried Wortel and never found "New sessions start with" are who it is
  for; everyone can replay it from the Help menu. In that case and in a
  replay it starts nothing unless a folder is opened on its last page.
- **2026-12-16. The welcome is three pages, and the voice is one of
  them.** What Wortel is, with the agent pop-up, the usage-data switch and
  a notifications switch (on until switched off) on one page; the voice
  ("Talk to your agents"), only on macOS 26 with Apple silicon; the folder
  to begin in. The owner asked for the welcome to be simplified heavily
  and for the voice to be part of it, and decided each point one at a
  time. Dropped: the agent's page of its own (its pop-up and its install
  offer moved to page 1), the notifications page (macOS's question is put
  as the welcome ends, finished or skipped, if the switch is on, over the
  window it leads to; no test banner), and the skill page (the Setup
  popover still offers the skill). The microphone is not asked in the
  welcome: the first call asks. The voice page's Download Voice needs a
  click, as the privacy page promises, shows Supertonic's licence before
  it, and fetches both models in the background with a bar on the page:
  Continue works at once, and the download carries on after the welcome
  (`VoiceSetup`). Once Supertonic is here (it comes down first), Hear It
  plays one sentence in Female 4 through a player of its own: no call, no
  microphone, nothing of the call's audio. Not Now fetches nothing. Amends "A first launch opens
  the welcome" and "The welcome asks for notifications, on its third page"
  (both 2026-12-04) and the skill's "The welcome's fourth page asks". The
  telemetry's pages changed with it, and `welcome_ended` lost `skill` with
  nothing about the voice in its place (calls are not reported).
  The same evening (d7597571) the pages took their final shape: page 1
  the start folder and the first command, page 2 the voice as two rows
  (Supertonic 3 and Nemotron, each with its own download button, no bar,
  no Hear It, no Not Now), page 3 "Know when it's done" with the
  notifications and usage-data switches. No page is a folder's any more,
  and the last page reports as `notify`. From the review of that day:
  macOS's notifications question is put only once page 3 was seen (a
  Skip before it asks nothing), the start folder is saved when page 1 is
  left forward, as the command is, and a Skip on the voice page counts as
  its one offer.
- **2026-12-05. Settings has Start folder: where a session at Home
  starts.** Asked for by a user whose first command in every terminal was
  `cd sites`. Who differs: where someone keeps their work (`~/Sites`,
  `~/Developer`, `~/code`), which is decided once and which the app cannot
  know. Home unless chosen. Built on the branch `start-folder`, not merged
  yet. What was decided, with the owner, one question at a time:
  - **It stands in for home and nothing else.** The session made at launch,
    New and ⌥⌘N, ⌃⌥⌘N, a new window, ⌘N with nothing to inherit, and ⌘N
    beside a session that was born at home (or the session from before the
    setting would make the row look broken). ⌘N in a
    folder still starts in that folder: the row that every terminal has
    ("working directory for new sessions": home, the previous session's, or
    a path) would have undone the four ways in, which already answer "the
    previous session's".
  - **An agent starts in it, with no folder of its own.** The folders under
    `~/Wortel` (2026-11-19) exist because Claude forgets its trust answer
    for the home folder only. Chosen over keeping them for agents and using
    the start folder for plain terminals alone, which would have made the
    row do nothing visible for someone whose New starts Claude. The cost:
    conversations started there share one folder, and its `CLAUDE.md` is
    the person's, so nothing tells the agent to offer `wortel cd` (the
    skill still knows the command).
  - **The menus keep "at Home".** "New Session in Sites" (the item naming
    the folder) and "in Start Folder" were offered and not chosen: the
    names stay as they are, and Home means where you start.
  - **Named "Start folder"**, the asker's own word, over "Home folder"
    (reads as the Mac's) and "New sessions start in" (promises more than it
    covers: ⌘N in a folder).
  - **A Settings row, not a menu item**: decided once. A pop-up like
    Finder's "New Finder windows show", so nothing is typed and what is
    stored always was a folder.
  - **The welcome offers it on its last page, as a switch**, off until
    switched on: the folder the chosen one is kept in. A sixth page was
    turned down (a question for everyone, about something few change), and
    so was leaving it to Settings alone. Other terminals keep this in their
    settings and ask nobody at first launch.
  - **A folder that is gone falls back to home and is kept**, as a folder's
    root is.
  - **Not counted**: no event (it would add a property to the privacy
    page). How it works: `macos/docs/architecture/settings.md`.
- **2026-12-13. Settings has a sidebar: General, Appearance, Voice,
  Updates.** Asked for by the owner once the window held 17 rows in three
  tabs (a Debug build: 5 in General, 7 to 9 in the voice call's tab, 3 in
  Updates). It answers to "one Settings window, kept short" like this: it is
  still one window, and it adds no row. A release shows 8 rows in three
  sections, General, Appearance and Updates; the sidebar exists for the
  sections, not for more settings, and the rule for a row is unchanged.
  (Superseded 2026-12-14: a release shows six pages, and the window is
  560pt tall. See the entry below.)
  - **Why a sidebar and not more tabs.** Apple's guidance describes a
    settings window as a toolbar of panes and says nothing of a sidebar
    (HIG, Settings): a title that follows the pane, the last pane reopened,
    minimise and zoom dimmed. Apple's own apps keep tabs to about ten panes
    (Safari) and use a sidebar past that (System Settings) or for panes
    that grow (Xcode 26's Components). Here the titlebar's tab strip is the
    limit: four tabs of about 95pt each between the traffic lights don't
    fit a 520pt row, and Appearance, whose picture made General the
    tallest tab, wanted a section of its own. Tabs kept would have meant a
    wider window anyway. The guidance's three asks are kept: the title is
    the section, the last one reopens, and minimise and zoom are dimmed.
  - **Superseded 2026-12-14 (window 720 by 740pt with the cards, 600pt
    without): one size, 720 by 600pt, the page scrolling.** The tabs' window grew
    and shrank to each tab; under a sidebar that stays put, a window that
    jumps in height reads as broken. 600 fits a 13-inch MacBook's default
    screen with its menu bar and Dock, with room to spare; General,
    Appearance and Updates fit whole, and the Voice page scrolls.
  - **Hearing and Speaking are one Voice section** (On this Mac as a group
    of it superseded 2026-12-14), with Thinking and On
    this Mac as groups on the same page. The language is what the call
    listens for and what it speaks, and the voices offered follow it:
    split into two sections, it would have had to live in one of them. The
    call card's Voice Settings… lands on one page.
  - **Superseded 2026-12-14 (Speech Models is a page of its own, and On
    this Mac is gone): the downloaded models are chosen where they are
    used, and listed under On this Mac.** A Models section (a row per model, download,
    active, delete) was proposed and not built: with three models, of two
    kinds, it would have listed 3 of the 6 choices (Apple's recognisers and
    voices are not downloads) and been a second place to choose. Apps with
    a model library (superwhisper, VoiceInk, Jan) have one because their
    models are many and are chosen elsewhere, per mode. The gap it would
    have closed is real: a model downloaded and then chosen away from was
    on disk with no row anywhere. On this Mac lists every model that is
    here, In use or Not in use, with what it takes measured on disk and
    Move to Trash. Revisit as a section if the models pass about five, or
    serve more than the call.
  - **A model's row carries its name in every state.** It said
    "Downloaded" over "NVIDIA's licence allows any use", so the one name
    on it was NVIDIA's.
  - **Move to Trash, not Remove**, as a destructive item says where the
    thing goes (`docs/voice.md`). It always did move the files to the Trash.
    Trashing the model in use leaves the picker on it: the choice is kept,
    the row under the picker offers Download again, and the picker's line
    says what calls use until then (Apple's). No confirmation: the Trash is
    the undo.
  - **Appearance is a page built for itself**, the same day, after the
    first pictures of it: a row named Appearance under the page's title
    Appearance, a picture of half a window pinned top right on the
    controls' column over half an empty page, and the light-or-dark switch
    sharing one row with the sidebar's top rows, which are not appearance
    of the same kind. Now: System, Light and Dark as three pictures of the
    window, as the Mac's Appearance pane has them (tried on 2026-12-04 and
    taken out because they said the same thing as the sidebar's picture in
    the same row; a group apart, they don't), then Sidebar, a whole window
    as wide as the page with its switches. The smaller answer, no Appearance
    section and the old row back in General, was rendered beside it
    (branch `settings-appearance-in-general`).
  - **The sidebar never takes the keyboard**, as the main window's doesn't,
    so it has no focus ring; the up and down arrows move through it from
    anywhere but a text field.
  - **Tried and left for later:** a bolder Voice page, with a line at its
    top saying how a call will hear, speak and think, and On this Mac as a
    bar of what the models take. Rendered beside this one for the owner to
    choose (branch `settings-sidebar-bold`).
  How it works: `macos/docs/architecture/settings.md`.
- **2026-12-14. Settings has nine small pages, as finished as System
  Settings', with no setting added.** The owner, on the calm Voice page and
  General: "General is very empty", with System Settings' General,
  Appearance, Displays and Siri as the bar; then: split the pages up, one
  thing each, and let the sidebar grow and scroll.
  - **The pages, from what already existed**: General (the commit box,
    where servers open), Appearance; Sessions (the command, the start
    folder, moved from General), Agents (the wortel skill's state, the
    agents found); Voice, Speech Models (macOS 26, with the call); Privacy (usage data, moved
    from Updates, and the two permissions the sidebar's ⓘ shows), Updates
    (the version and what is waiting, as Software Update opens), About
    (version, What's New, shortcuts, privacy policy, source, feedback;
    the version left the sidebar's foot for it). Each row that goes
    somewhere does what the popover or the Help menu already does.
  - **Tiles in the sidebar**, colour for a place, not a state, which
    DESIGN.md otherwise keeps out; asked for, and one per page from the
    palette or the Mac's. The sidebar's groups are 12pt apart and it
    scrolls: no limit on the pages.
  - **Speech Models is a page of its own**, listing every model a call can
    download, here or not, with its purpose, size, state and the button
    that fits; Voice keeps its pickers and links to it. Voice is the
    longest page, and freeing a gigabyte is another errand from choosing
    how a call hears. **"In use" is the one loud tag**, white on the
    accent beside the name; "Not in use" is gone. A checkmark was
    considered: it reads as "downloaded" beside a list of downloads.
  - **The card at the top of each page is behind a constant**
    (`SettingsCards.shown`), not a setting: the owner decides from
    pictures of every page both ways. With cards the window is 740pt tall
    (was 600), so every page but Voice fits whole; without, 600.
  - **Pages combined to six, window about 560pt tall (owner, 2026-12-14,
    the same day, after clicking through the nine).** Fewer pages and a
    smaller window, mainly the height. General holds Tabs, New sessions
    (from Sessions) and Agents (from Agents); Updates ends in About, as
    System Settings keeps About and Software Update together; so the
    sidebar is General, Appearance | Voice, Speech Models | Privacy,
    Updates. No row went and none came. The window is 720 by 560pt and
    the pages scroll (Voice, General, Updates, Appearance); the cards are
    compact (a 40pt tile beside the name and its sentence, instead of a
    56pt tile over them) so General's first group is in view. A stored
    `settings.section` of a removed page opens the page that holds it now.
    (Supersedes the 740 and 600pt above.)

## Window, terminal and keys

- **2026-11-26. The side column and the strip are splits: one tree for
  everything beside the sidebar.** Built on the branch `flexible-panes` in
  one day, like the entry below, which it follows by a few hours. On `main`
  since it was read and merged ("Read before main", at the end of this
  entry), in betas from 2026.48.2, and released in 2026.50.1
  (2026-12-07).
  The first version of splits divided the main area and left the side column
  and the strip as panes of their own beside it. The owner tried it and
  asked, the same day, for no difference between a split and the side
  column: it should all be splits, with a default arrangement, and Wortel
  should keep looking as it always has. The first version had made two kinds
  of thing out of one: a column that could not be split or dropped on,
  beside splits that could (`535ec74` the model, `02e39b6` the views,
  `599ef1f` the probe). **Three choices, made by the owner when asked.** A
  split along the top of the window has its tab row in the titlebar, as the
  side column always did, and only a split lower down has a row of its own.
  The strip becomes a split too. ⌥⌘B and ⌘J still hide and show theirs with
  the tabs kept. (The owner took that third pick back the same afternoon:
  "Nothing is hidden", at the end of this entry. Where this entry says
  hidden, read it as how the tree was built that morning.) **One tree.** The leaves of `SplitLayout` are the main row
  (the one with the session's terminal), the side column (`.side`), the
  strip (`.bottom`) and the splits somebody made (`.pane(id)`). The side
  column is a leaf exactly while it has tabs, and so is the strip. The
  window's own split view holds two panes now: the sidebar, and everything
  else (`MainAreaController`, one `SplitTreeView`).
  `TerminalWorkspaceController` is gone, and so is the column's pane with
  its width capture, its collapsing and its resize priority. **One kind of
  leaf on screen** (`SplitLeafView`): a row over a page. Along the top of
  the window the row is a titlebar row: the titlebar's height, see-through
  to the window, a hairline under it, its empty part moves the window, and
  the leftmost one makes room for the sidebar's controls. Lower down it is
  the strip's kind of row: 36pt on a faint band over the page, and a
  double-click on its empty part zooms the split. So the terminal with
  Changes beside it is laid out exactly as it was, with both rows in the
  titlebar. (It looked exactly as it did, too, until the rows were made
  identical later the same day: see "Every row is the same" further on.)
  This replaces "a row per
  split, not more rows in the titlebar" in the entry below, where the
  titlebar showed the session's name while split and every split had a 36pt
  row under it. The reason given there, that a titlebar row lies over the
  whole main area, went with the panes that made it true. **What is still
  the side column's and the strip's, and why.** Three things that morning,
  two since the afternoon. *Hidden with the tabs kept: until the afternoon
  only.* ⌥⌘B and ⌘J put theirs away and brought it back as it was. That
  was what those keys had always done, and a split made with ⌘D has no need
  of it: it goes when its last tab closes. A hidden leaf stayed in the tree
  with its weight, took no room and had no divider, and everything that
  measures (frames, dividers, neighbours) is handed the set of hidden
  leaves. The set is still in the model and nothing in the app fills it
  ("Nothing is hidden", below). *A place and a size to open at.* They are where things open
  without anyone saying where (Changes, a browser, ⌘J's terminal). The side
  column takes the outer edge of the whole area, the left one when the
  session has it there (`sideColumnLeading`), and the strip goes directly
  under the main row. They open at the size they always did: the session's
  own column width or the last one chosen anywhere (440pt to start with),
  at most half the area, and the strip's height (240pt to start with), at
  most six tenths. The model knows shares, not points, so it puts the leaf
  in at a guessed share marked `unsized`, and the window gives it the real
  size the first time it lays it out (`MainAreaController.sizeNewLeaves`).
  A divider's drag that changes either one is remembered for the next
  session that opens one. *Their share when the others are made equal.*
  ⌃⌘=, one more split among equals and a split closing all leave the two
  what they had. Otherwise ⌃⌘= with one split beside Changes would hand
  Changes a third of the window, and a second ⌘D would make a quarter where
  it makes a third without the column. That morning ⇧⌥⌘B still moved the
  side column to the other side, and the session's own tab dropped on it
  still traded sides with it. Both went in the afternoon (below).
  **Everything else is one rule for all.** Any split, those two included,
  can be split (⌘D from Changes makes a split beside Changes), zoomed,
  dropped on, reached by ⌃⌥⌘ with an arrow and by ⌘] and ⌘[ in reading
  order, and resized by its divider. A tab let go on a split's edge makes a
  split there, and on its middle moves in. The area's own edges no longer
  stand for "open the column" and "open the strip": those drop zones and
  their labels are gone. What lights up says nothing: a middle said "Move
  Here" and an edge "Split Right" until the owner tried it and found the
  tint and the line enough, the same day. An edge lights up half of the
  split under the pointer, and a drop that would move nothing lights up
  nothing. ⌃⌘ with an arrow takes the tab in front to the neighbouring
  split. With none there, toward the side column's edge or down still opens
  the side column or the strip when it is not there. **Sizes are shares
  everywhere.** On a window resize Changes grows and shrinks with the
  window, where it kept its width and the terminal took all of the change.
  That gives up two rules that were never entries here and stood in
  `macos/docs/architecture/git-panel.md` until today: "a window resize goes
  to the main area", and its exception, that a browser in front of the
  column took the resize instead. The cost: a diff that kept the width it
  was given is now wider on a wide window and narrower on a small one, and
  the terminal beside it gains fewer columns from a wider window. A divider stops at a
  split's minimum (160 by 100 points), so dragging one to the edge no
  longer closes the column or the strip. **Dimming
  goes by how many.** With more than two splits on screen the tab in front
  of one you are not in has a quiet title, the main row's like any other.
  With one or two, as always, nothing is dimmed: the cursor says where you
  are. **⌥⌘B and ⌘J still slide.** The first build of the tree cut where
  they used to slide, because the tree set every frame in one pass. The
  slide came back the same day. `SplitTreeView.apply` takes `slides`, and
  then steps every leaf's real frame from where it is to where it goes, the
  way AppKit's own split view steps a pane open: a timer at 120 a second,
  0.26 s to open and 0.18 s to close, on the app's curve (`Motion`). Every
  terminal's resize is held until it lands, so the terminal beside it still
  gets one new size and not one a frame. The dividers are hidden for its
  length, the rows take the look of their final place before anything
  moves, and the leaf that comes or goes is squeezed to nothing against the
  edge it shares with the neighbour that makes room. It is asked for only
  when the side column or the strip is opened or put away by hand
  (`MainAreaController.slides`: ⌥⌘B, ⌘J, a tab opened there), never on a
  session switch and never with a zoom in the change. One that goes because
  its last tab closed cuts, as it did before. Since the afternoon that is
  the only way either goes, so they slide open and are put away in one cut
  (below). A split somebody makes or
  closes, a zoom and equalize still land in one cut. A change during a
  slide, a window resize under it and a session switch land it first.
  **Saved.**
  `splitLayout` is written whenever the tree is more than the main row, so
  a session with a column or a strip writes it now. `sideTabs`,
  `bottomTabs`, `gitPanelVisible`, `bottomVisible`, `sideColumnLeading` and
  `sideColumnWidth` are still written, so an older build shows the column
  and the strip. The first version's build (`de5808e`) cannot read a tree
  with a `side` or a `bottom` leaf and reads it as no split. The split
  view's autosave name went from `main-split` to `window-split` (two panes
  instead of three), and the sidebar's width is carried over once.
  `macos/docs/architecture/workspace-tabs.md` has the rest. **Verified
  (2026-11-26, macOS 27.0, throwaway copies), before the five fixes
  below:** WortelTests, 1928 tests, 0 failures. `macos/scripts/try-splits.sh`: the side column alone (its
  picture is the window as it has always looked), hidden and shown (back at 440pt), the strip
  likewise (240pt), splits of the main row, of the strip and of the side
  column, a zoom, the keyboard by direction across all of them, a divider
  drag, equalize, a window resize, a session switch and back, drops on an
  edge and into the strip, the side column moved to the left with the
  sidebar collapsed, and a relaunch: 0 faults.
  `macos/scripts/try-switch.sh --side --widths`: 0 of 72 returns wrong. Its
  probe reads the side column's leaf from the tree now. Before that it
  looked for a pane that no longer exists and would have called every
  return right. **Not checked:** `macos/scripts/check-terminals.sh` on this
  build, a drag with a real pointer, several windows, and the look by eye
  beyond the probe's pictures. **Five things found while this was
  written down, fixed the same day.** The slide, above. A session's
  terminal out of sight followed a window resize by the whole change
  (`SurfaceView.followWindow`, the 2026-11-20 entry below), which was right
  while the panes beside it kept their width and wrong once sizes were
  shares: beside a side column it was told a width it would never be shown
  at. Now the app is asked (`SurfaceView.sizeWhenShown`,
  `MainAreaController.terminalSize(of:)`): the session's own tree is laid
  out in the window as it is, and the terminal is told the size of its main
  row's page. The old way is kept only for when nobody can say (for one,
  the main row behind a zoom on another split). `ResizeBench` looked for the
  column's divider in the window's split view, found none and skipped its
  divider round in silence. It reads the tree now, and counts the side
  column changing width at every step of a window round, since it gives
  with the terminal. Dimming had two owners (`SplitPaneController.sync`
  wrote `isKeyRow` without the count) and has one, `dressRows`. And
  `wortel split`'s room check now leaves out a column or a strip that is
  hidden in that session. **Verified after those (2026-11-26, a throwaway
  copy):** `try-splits.sh --relaunch column column column strip strip strip
  right down zoom zoom column column resize:900x560 next next next strip
  strip`: 0 faults, and the five splits back after the relaunch. **Not run
  again after them:** the two session-switch runs, which passed before
  them (`try-switch.sh --side --widths`, 0 of 72), and the rest of
  `check-terminals.sh`. **Every row is the same, and the session's
  controls are the window's.** The owner, trying the build with one tree:
  the side column's toggle looked odd in the middle of the window, and the
  main row having no tab was inconsistent. Everything should be the same.
  Both came from the rows still being three kinds. The main row showed the
  session's name as a plain title until a second tab joined it, and carried
  the session's "…", what it is running and the column's toggle while the
  column was hidden. The side column's row carried the toggle. The strip's
  row had a chevron to hide it. That was right while those rows were the
  window's fixed places. Once any split can sit to the right of either,
  the same buttons land in the middle of the window. Now every split's row is one thing (`PaneBar`): its tabs, a
  "+" after the last, and nothing else, but for the button that says a
  split is zoomed. `MainBar`, `SideColumnBar` and `BottomBar` are gone.
  What belonged to the session or the window is at the trailing end of the
  titlebar, in the one overlay that already held the sidebar's toggle and
  Back and Forward at the leading end (`WindowControls`, which was
  `SidebarControls`): what the session is running, its "…", and the side
  column's toggle, plain like the sidebar's toggle that it mirrors (the
  toggle lasted an hour, see below). They
  stay there whatever the splits do, and the rightmost titlebar row makes
  room for them as the leftmost does for the others
  (`LeafBar.trailingClearance`). The strip's chevron has no successor:
  ⌘J. Two picks the owner made when asked. A
  lone terminal shows a tab too, always a tab and never a bare title: the
  session's own terminal is a tab named after the session, pinned, so no
  close button and no menu, and it cannot leave its row. And a new session
  still starts with just the terminal, the side column opening with ⌥⌘B as
  before. The cost: a session with nothing but its terminal now has a tab
  in its titlebar where it had a title, so the window nobody arranged no
  longer looks exactly as it did before splits. It is arranged the same.
  Verified so far (2026-11-26, throwaway copies): the app builds, and
  `try-splits.sh --picture column` and a mixed layout were looked at in
  light and in dark: the rows identical, the controls in the corner, the
  rightmost row clear of them. Not claimed here: the unit tests and the
  tour on this change. **Nothing is hidden: ⌥⌘B and ⌘J after the side
  column stopped being a place.** An hour after the buttons moved to the
  corner, the owner, about the "Show Side Column" button there: "I still
  don't get this button then, since everything is movable". Asked what to
  do with it, they picked removing the whole idea: no button and no hidden
  state, for the strip as well. That reverses the third of their own picks
  from that morning, to keep ⌥⌘B and ⌘J as hide and show with the tabs
  kept. The reason is the one behind the whole entry, followed to its end.
  A split that can be anywhere is not a place, so there is no side column
  to show or hide, only Changes and Files, which are tabs. And a second
  kind of "gone" for two splits out of many, there but out of sight with a
  shell still running in it, was the last thing that made those two
  different. What the keys do now. **⌥⌘B** (View ▸ Show Changes and Files,
  Hide Changes and Files) opens Changes and Files in the split they open in
  (the outer edge, the right unless the session has it on the left), the
  pane last used in front, and takes the keyboard there. Pressed with any
  of Changes, History or Files open in that split, it closes them and the
  keyboard goes back to the main row. Closing is what "put away" is now: a
  pane holds nothing a close loses. Anything else in that split (a
  terminal, a file, a page) stays, and the split with it. A pane already
  open in another split is not opened a second time. ⌃⌘1, ⌃⌘2, ⌃⌘3 and
  ⌃⇧G are the same toggle for one pane: in front already, in that split or
  in the strip, its tab is closed, where it used to hide the whole column.
  (In every split since later that day: "One click", at the end.)
  **⌘J** (View ▸ Terminal Below, also ⌃`) makes a strip under the main row
  with a terminal in it when there is none. With one, it takes the keyboard
  to it, and from it back to the main row. It never hides anything. To
  have the whole window for one split for a moment, zoom it (⇧⌘↩): that
  is what hide and show was for. Gone with the idea: the corner's toggle
  (the session's "…" and what it is running stay there); View ▸ Move Side
  Column to the Left (⇧⌥⌘B) and the session tab's drop that traded sides
  (to have Changes on the left, drag it there); Tab ▸ New Terminal in Side
  Column (⌘D does it); and a tab's right-click Move to Main Area, Side
  Column or Bottom Strip (a tab goes to another split by a drag or by ⌃⌘
  with an arrow, and Split Right and Split Down are still in that menu).
  The strip's item in the session's "…" became Terminal Below, and left
  the "…" with the rest of it later that day (below). No menu and no
  tooltip says "side column" or "bottom strip" any more. In these docs the
  two words now mean only where Changes and Files, and ⌘J's terminal, open
  by default (`docs/glossary.md`). A session saved by a build that could
  hide them is mended once, when it is read (`WorkspaceTabs.showHidden`):
  the panes of a hidden column or strip are closed, and anything else in
  it comes on screen, because a shell must not be out of reach. Opening
  still slides, and putting away cuts: the tabs are closed first, so a
  slide would be of an empty page. The cost: a strip with a dev
  server in it, or a terminal beside Changes, can no longer be put out of
  sight and kept running there. It stays on screen, and the way to get the
  room is to zoom the split you want. And the two keys know only the
  default places: Changes dragged into another split is brought forward by
  ⌥⌘B, not closed by it, and the split that comes back is at the width
  last dragged to and at the outer edge. What was not taken out, read from
  the code: the model's two flags and `SplitLayout`'s hidden set are still
  there with nothing setting them. (⌃⌘ with an arrow, with the session's own
  terminal in front, still flipped the side the column opens on for an
  hour, the swap by another door; it does nothing now.) Verified (2026-11-26, a throwaway copy, `try-splits.sh
  --relaunch column column column tab column column strip strip strip zoom
  zoom`): ⌥⌘B opens Changes and Files at 440pt, closes them (the split
  gone, the keyboard in the main row) and opens them again; with a
  terminal tab added to that split it closes the two panes and leaves the
  terminal and the split, and opens them again; ⌘J makes the strip, goes
  back to the main row, goes to the strip; a zoom and back; 0 faults, and
  the three splits back after a relaunch. WortelTests pass, three
  expectations changed to "on screen from the moment it holds a tab" and
  one test new for `showHidden`. Not looked at by eye. **Three controls,
  three meanings, and nothing said twice.** (This arrangement lasted a few
  hours. The split buttons went and the "+" changed in "One click", the
  next part, and came back in "An empty tab", the part after it, which is
  the rule now. Kept as what was tried.) The owner,
  right after: "New
  Terminal, or Terminal below are just splits right? So maybe we should
  show split icons in the toolbar and not in the ellipses menu". They then
  saw that New Terminal, New Browser, Changes, History and Files were in
  every row's "+" already. The "…" had grown a second job: beside the
  session's own actions it repeated what "+" opens and offered the two
  splits, and every "+" offered the two splits again. Now each control
  means one thing. **A row's "+"** adds a tab to that split and only that:
  New Terminal, New Browser, Changes, History, Files. **Two buttons at the
  trailing end of the titlebar**, before what the session is running and
  the "…" at the edge (the owner's order: the layout's two, then the
  session's two), make a split: Split Right (⌘D) and Split Down (⇧⌘D). They send
  the menu's own actions, so the button and the key are one thing: the
  split you are in, the same room check, the same sound when there is no
  room. **The "…"** is the session itself and nothing else, the menu its
  sidebar row has (rename, pin, close and the rest), there for when the
  sidebar is hidden. New Terminal, New Browser, Split Right, Split Down and
  Terminal Below left it. A tab's right-click keeps Split Right and Split
  Down, which mean something else there: that tab into a split of its own.
  One rule had to follow. A click anywhere in a split makes it the split
  you are in, and the window's controls lie over the end of whichever row
  is under them, so a press on Split Right would first have moved you to
  the corner's split and then split that one. A press on any of the
  window's controls no longer counts as going anywhere
  (`MainSplitViewController.region(at:)`). The trailing end now holds four
  controls where the session's row once held three, which is the cost: the
  rightmost titlebar row gives up that much more of its width. Verified
  (2026-11-26, a throwaway copy): the app builds, and `try-splits.sh
  --picture column focus-left right down` ran with 0 faults, the picture
  showing the four controls in the corner. The unit tests were not run
  again for this: it changes no rule. **One click for what you open.** (This
  one lasted a few hours too. The four buttons it added are gone and the
  "+" is no longer a terminal: "An empty tab", next. What stands of it is
  the one rule for a pane's command, and how a short row makes room.) The
  owner, after living with it: "I really don't like i have to click twice
  for changes, files, browser, or history. Can we make that one simple
  click?" A row's "+" had become one list of everything a tab can be, so
  each of them was a click to open the list and a click to pick. Before
  the splits, Changes and Files were one button away: "a downgrade that
  opening files or changes or whatever now takes 2 events". So the things
  a session opens beside its terminal got buttons, at the trailing end of
  the titlebar: Changes, History, Files and a new browser, then, after a
  wider gap, what the session is running and the "…" at the edge. That
  made eight with the two split buttons, and eight did not fit. Measured
  in a render: with Changes and Files in a split at the 440pt they open
  at, the row under the buttons cut "Changes" short and scrolled Files out
  of sight. The owner, on that choice: "maybe we don't need the split
  button, but then how do you split?" The split buttons went, a few hours
  after they came. **How you split now:** ⌘D and ⇧⌘D, a tab let go on an
  edge, a right-click on a tab, a right-click on a "+", the Tab menu,
  `wortel split`. And each pane button makes a split when there is none.
  **A pane's button** sends the menu's own command (⌃⌘1, ⌃⌘2, ⌃⌘3), is lit
  while that pane is a tab anywhere in the session, and its tooltip says
  Show or Close. **One rule for a pane's command, wherever the pane is**
  (`GitPanelModel.activate`): not open, it opens in the split Changes and
  Files open in; open behind another tab or behind a zoom, it comes
  forward; on screen, it closes. Before, a pane in the main row was
  swapped for the terminal with its tab kept, and one in a split made by
  hand only ever came forward. A lit button that did nothing, or two kinds
  of off, would not have been a button. `activateHides` is the same rule
  for the menu's Show and Hide. **The globe** opens a browser where a
  browser opens by itself (beside the terminal, until one has been moved
  elsewhere), not over the tab you are in: a button is pressed to see a
  page next to the work. ⇧⌘L still opens one in the split you are in. **A
  row's "+" is one click too: a new terminal in that split.** A
  right-click on it lists the rest of what a tab can be there (New
  Terminal, New Browser, Changes, History, Files), and Split Right and
  Split Down for a terminal in a split beside or under that one. So "+"
  no longer means "a tab, pick which", and the "three meanings" above are
  now: "+" is a terminal here, the corner is what you open and the
  session, and a split is a key, a drag or a right-click. What it gives
  up: the split buttons were the only way to split that was on screen in
  the window itself, and by the mouse a pane or a browser into one particular split
  is two steps again (the right-click on its "+"). **Why six fit.** The
  buttons are 2pt apart. A row's zoom button takes no room while it is
  hidden, where it kept 36pt at every row's end for a button only a zoomed
  split shows. And a row short of room first has the tabs behind the front
  one give up the room each keeps for its close button, which shows in
  place of the tab's glyph on hover instead, as Safari's does, before any
  title is cut or the row scrolls (`SideTabStrip.plan`). (The button over
  the glyph went later that day: "A tab's close button has one place", at
  the end. Such a tab has no close button now.) The row clears
  the buttons, 8pt to the window's edge and 4pt before its own "+"
  (`WindowControls.trailingWidth`). A press on the window's controls still
  counts as going nowhere. Verified (2026-11-26, throwaway copies): the
  app builds. `try-splits.sh` renders of the plain window, of Changes and
  Files in a 440pt split (both tabs named, six buttons, Changes and Files
  lit) and of a zoomed split were looked at. `try-splits.sh column right
  down focus-left zoom zoom tab close strip equalize resize:900x560 wide
  column`: 0 faults. `try-switch.sh --side --widths`: 0 of 72 wrong. Not
  verified, since each needs a pointer: a click on any of the buttons or
  on a "+", the right-click menu, and the close button on hover over a
  tab that gave up its room. **An empty tab asks what it should be.** The
  owner, on the six buttons: "no no no, i dont like it." Then, with a
  picture of the Claude app's side panel, which opens empty and lists on
  its page what it can show, each with its key: "it's still two clicks but
  since the panel already shows on one click the one other click feels
  simpler? Maybe we could try something like that? ... And it should be on
  every window right? Because you can potentially open everything
  everywhere?" That last sentence is what the six buttons got wrong. A
  button in the corner opened Changes in one place, the default one, in a
  window where anything can be anywhere, and six of them crowded the row
  under them. And it says what was wrong with the menu before them: two
  clicks with nothing on screen in between. So there is a new kind of tab,
  the empty tab (`SideTab.blank`, titled "New Tab"). **A row's "+" opens
  one in that split**, in every split. The first click gives you the
  place, and the tab's page asks what goes in it (`NewTabPage`): Terminal,
  Browser, Changes, History, Files, each with the key that opens the same
  thing without asking (⌘T, ⇧⌘L, ⌃⌘1, ⌃⌘2, ⌃⌘3 as built; ⇧⌘ and a letter
  since "One shape for the keys", below), Changes with its count. A
  click on a row, or the arrows and Return, puts that in the tab's place.
  Escape closes the empty tab. A pane that is open in another split is
  moved here. A row that already has an empty tab brings it forward, not a
  second one. The "+" has no menu and no right-click menu any more
  (`NewTabMenu` is deleted). **The corner is four buttons again**, in the
  owner's order from earlier: Split Right, Split Down, what the session is
  running, "…". (Until that evening: the two split buttons are on every
  split's own row now, "A split's buttons are on its own row", at the end.)
  A split button makes the split with an empty tab in it.
  **The keys do not ask.** ⌘D and ⇧⌘D still put a terminal in the new
  split, ⌘T a terminal in this one, ⌃⌘1 opens Changes. A key says what it
  wants, and a button is pressed by someone still deciding. That is why
  the page prints the keys: it is also where they are learned. Changes,
  History, Files and the globe are no longer buttons. What stays from "One
  click": one rule for a pane's command wherever the pane is, a row's zoom
  button taking no room while hidden, and tabs behind the front one giving
  up their close button's room when the row is short. Small rules that
  came with it. The new tab is opened before the empty one is closed, so a
  split whose only tab was the empty one is still there to be filled. The
  empty tab takes the keyboard from a terminal it covers. It is saved
  (`"new:<id>"`), so it is back after a relaunch, and a build from before
  it reads it as no tab and drops it, which loses nothing. An empty tab is
  not counted as a tab opened: what it becomes is. The cost: opening
  Changes by the mouse is two clicks, where it was one button away before
  the splits and the six buttons had it at one. The owner chose that,
  for the second click being on a page that is already there. Verified
  (2026-11-26, throwaway copies): the app builds. WortelTests, 1934 tests,
  0 failures, two of them new (the empty tab's saved form, and that it
  holds its split until it is replaced). Renders were looked at of the
  page in a split made by a split button, in a split under the main row,
  and of the rows after picking Changes and Terminal. `try-splits.sh blank
  close blank-right zoom zoom close column blank pick-terminal blank-down
  pick-changes equalize next next --relaunch`: 0 faults, and after the
  relaunch too. Not verified, since each takes a pointer or a real key: a
  click on a row of the page, on a "+" or on a split button; the arrows,
  Return and Escape on the page; and where the keyboard is after a pick.
  **Reset Layout: the way back, and the first preset.** The owner: "Can we
  also make some kind of window reset button in the menubar? So if you're
  lost you can always go back to the default preset? Maybe in the future
  we can have some more presets. So reset is basically a preset default."
  With every split movable a session can end up in an arrangement nobody
  meant, and until now the only way out was to undo it tab by tab. View ▸
  Reset Layout puts the session's tabs back in the arrangement a session
  starts in (`WorkspaceTabs.Preset.standard`, `arranged(as:keeping:)`).
  "Default" was taken to mean the window Wortel has always had. The main
  row holds the session's terminal and every other terminal and file, as
  tabs. Changes, History, Files and browsers are in the one split beside
  it, at the outer edge and at the size it opens at, and that split is
  there only if any of them is open. No strip, no split made by hand, no
  zoom. **Nothing is closed.** A terminal moved into the main row keeps
  running as a tab there. Default could also have meant "a new session's
  window", the terminal alone, and that would have ended every shell in a
  split: a way back that ends your dev server is not a way back. Empty
  tabs do go, since they hold nothing. The tab you were looking at stays
  in front where it lands, and the keyboard goes with it. Sizes and the
  zoom go back too: they are the layout. (So did the habits, where a kind
  of tab opened, until they went altogether later that day.) Which edge
  Changes and Files take stays: that was a choice, not a mess. The item
  was dimmed at first when there was nothing to put back. It is never
  dimmed while there is a session now, and with nothing to put back it
  does nothing ("Five things from the owner's list", at the end). **No key.** It is for when you are
  lost, not for every day, and it takes away an arrangement somebody made.
  **An enum of one.** `Preset` has the one case, so that a second preset
  is a case and a branch and not a second mechanism. The menu has one item
  until there is a second. Nothing is
  named, saved or loaded by the user, so "no layout to build" in
  `docs/product.md` stands. **The cost: it cannot be undone.** One click
  in a menu and the arrangement is gone, with the tabs all still there.
  That is why it has no key.
  Verified (2026-11-26, throwaway copies): the app builds. WortelTests,
  1938 tests, 0 failures, four of them new. `try-splits.sh column
  focus-left right down strip blank-right zoom reset reset next next
  --relaunch`: 0 faults, and the render after the reset shows four
  terminals as tabs of the main row, the one that was zoomed in front, and
  Changes and Files in a 440pt split on the right. Not verified: choosing
  the item from the real menu, and its dimming. **One shape for the keys
  of what you open: ⇧⌘ and the first letter.** The owner, of the empty
  tab's page listing ⌘T, ⇧⌘L, ⌃⌘1, ⌃⌘2 and ⌃⌘3: "I do think the shortcuts
  should be all more simular and easier to use to quickly open any of
  these when you know the shortcuts". The page had put five keys of three
  shapes in one column, which is where it showed. What other tools do,
  read from their own docs that day: VS Code has ⇧⌘E Explorer, ⇧⌘F Search,
  ⇧⌘D Run and ⇧⌘X Extensions, with Source Control (⌃⇧G) and the terminal
  (⌃`) outside the pattern. Zed has ⇧⌘E project, ⇧⌘B outline, ⇧⌘D debug
  and ⇧⌘C collab, with git (⌃⇧G) and the terminal (⌃`) outside it. The
  Claude app has ⇧⌘D Changes, ⇧⌘B Browser and ⇧⌘F Files, with the terminal
  on ⌘J. cmux and Warp have no family (⌘T, ⌘D, ⇧⌘D, and cmux's browser on
  ⇧⌘L). JetBrains and Xcode number theirs (⌘1 Project, ⌘9 Git). So ⇧⌘ and
  the first letter is the common shape, and the terminal is the exception
  in every one of them. The choice: Changes ⇧⌘C, History ⇧⌘H, Files ⇧⌘F,
  New Browser Tab ⇧⌘B. A terminal stays ⌘T, for the same reason it is the
  exception everywhere: ⌘T is "new tab" in every app with tabs, and a
  terminal is what a tab is here. The old keys keep working as hidden menu
  items (⌃⌘1, ⌃⌘2, ⌃⌘3, ⇧⌘L, and the older ⌥⇧⌘G, ⇧⌘E and ⌥⌘E), so nothing
  anyone has in their fingers stops. Numbering, as the git apps do and as
  the panes were, was the other shape: it says nothing about which pane a
  number is, and ⌘1 to ⌘9 are the sessions. **The ⇧⌘F trap.** ⇧⌘F is a
  default of libghostty's (`end_search`, performable), and a performable
  binding goes to libghostty ahead of the menu (the 2026-11-12 entry
  below). With a terminal focused, Show Files would never have run and
  the key would have gone on to the program. `wortel.conf` unbinds it,
  the seventh such key. The other three letters are no default of
  libghostty's, read in its `Config.zig` at the pinned commit. **A check
  that presses the key.** The mistake cannot be seen in the menu, so the
  probe got a step that can: `key:<chord>` (`key:shift+cmd+f`) makes a
  key-down the way the system makes one (a CGEvent turned into an NSEvent
  and never posted, so it reaches no other app), asks the session's
  terminal whether it would take it ahead of the menu, by the same test
  `performKeyEquivalent` makes, and otherwise hands it to the main menu.
  A key the terminal takes first, or that nothing takes, is a fault. An
  NSEvent built by hand did not match Shift chords at all (⇧⌘D, known to
  work, found no item), which is why it is a CGEvent. Run it for every
  new menu key. **A tab-row bug, fixed with it.** The owner: "when i click
  the plus button the other tab is animating weirdly". A tab's natural
  width read whether the row had already asked it to give up its close
  button's room, so the row's plan depended on its own last answer and
  flipped on every layout pass. After a tab was added to a row short of
  room, titles were cut short ("Ch…", "F") until the next pass. It came in
  with the rule itself (`b4b7710`). A tab's natural width no longer reads
  it, and which tabs give up the room is settled before a slide starts.
  **Left as it is:** the gap between the last tab and the "+", which is
  the room every tab keeps for its close button. The owner: "if it is what
  it is, all good." The other way is the close button over the glyph on
  every tab, where a click meant to pick a tab closes it, and that is done
  only when a row is short of room. (Not even then, since later that day:
  "A tab's close button has one place", at the end.) **Owed at the
  release:** the site's
  list of shortcuts (`web/`) still has the old keys, as it describes the
  released app. (Done before 2026.50.1: the list in `web/src/data/site.ts`
  has the new keys there, checked 2026-12-16.) Verified (2026-11-26,
  throwaway copies): WortelTests, 1938
  tests, 0 failures, run before the two tab-row fixes, which are in a view
  the tests do not build. With the unbind taken out, `key:shift+cmd+f`
  reports the terminal taking it ahead of the menu; with it in, the menu
  takes it and Files opens. `key:` for ⇧⌘C, ⇧⌘F, ⇧⌘H, ⇧⌘B and ⌘T, and for
  ⌃⌘1, ⌃⌘2, ⌃⌘3, ⇧⌘L and ⇧⌘E: each goes to the menu and does its thing, 0
  faults. Renders of a 440pt split's row after "+" with two tabs in it,
  and after two relayouts: all three titles whole each time. Not verified:
  the keys on the real keyboard in the real app, and with a browser page
  or a text field holding the keyboard. **On the empty tab's page the
  letter alone picks.** The owner: "can we also add that when you are on
  the selection window on a new tab that you can press the first letter to
  open that pane there?" T, B, C, H or F on the page picks Terminal,
  Browser, Changes, History or Files, in that tab's place. It is safe
  there and nowhere else: nothing can be typed on that page, the five
  first letters all differ, and they are the letters these things already
  have in their shortcuts. With ⌘, ⌃ or ⌥ held the key is not the page's,
  and any other letter does nothing. For the letter to arrive, the page
  has to have the keyboard, so it takes it in three cases now: when it
  appears in the split you are in, when the keyboard is sent to a split
  whose front tab is an empty one (it is taken off the terminal first),
  and on a click in the page. **A terminal stays ⌘T and does not become
  ⇧⌘T.** The owner asked whether it should, to finish the pattern. The
  reasoning, which they took later that day ("let's try this for now then
  and see how it feels", in "New Tab has a key", below): ⌘T is "new tab"
  in every app with
  tabs, and ⇧⌘T is "reopen closed tab" in every one of them, Wortel
  included. Moving both would break two habits to tidy a table. And in
  each tool looked at, the terminal is the one key outside the pattern.
  Verified (2026-11-26, throwaway copies): WortelTests, 1938 tests, 0
  failures. `try-splits.sh blank-right type:x type:c blank type:t`: x does
  nothing, c turns the empty tab into Changes, t into a terminal.
  `blank-right type:down type:down type:return blank type:escape blank
  focus-left focus-right type:h blank`: Return on the second row makes a
  browser, Escape closes the empty tab, and after going to another split
  and back h makes History. `type:c` with a terminal in front goes to the
  terminal's view. 0 faults in each. Not verified: the keys on the real
  keyboard, and the click in the page. **New Tab has a key, ⌥⌘T, and ⌘T
  and ⌘D do not ask.** The owner asked whether it should be the other way
  round: ⌘T the tab that asks and ⇧⌘T the terminal, and ⌘D likewise. "What
  do you think is the nicest UX for everyone? Pro and Beginner?" The
  answer they took, on trial ("let's try this for now then and see how it
  feels"): ⌘T and ⌘D stay a terminal at once. In every terminal those two
  keys are followed by typing, and on a page where a first letter picks a
  row, that typing would pick rows. ⌘D then `htop` would open History. ⌘T
  then `git status` would open a terminal at the `t` and run ` status` in
  it. Beginners use the "+" and the split buttons, which ask, and whose
  page teaches the keys. A key says what it wants. What was missing was a
  key for the tab that asks, so the page can be reached without the
  mouse. It is **Tab ▸ New Tab, ⌥⌘T**: an empty tab in the split you are
  in, the row's "+" as a key (its tooltip now says so). ⌥ is "the other
  one" of a key here, as ⌥⌘N is of ⌘N. ⌥⌘T then C puts Changes in the
  split you are in, which no key did before. Not ⇧⌘T, which the owner
  proposed first: that is Reopen Closed Tab, here and in every browser.
  They settled on ⌥⌘T, and ⇧⌘T is one line away if they want it after
  using this. There is no asking key for a split: ⌥⌘D is the system's (it
  hides and shows the Dock) and ⌃⌘D is Look Up. The split buttons ask. Two
  fixes to the empty tab came with it. A closed empty tab is not
  remembered: every pick closes one, and Reopen Closed Tab was bringing
  empty tabs back. And Escape on the page gives the keyboard to what is in
  front of that row now, or to the main row if the split went with the
  tab, where it had been left with nothing. Verified (2026-11-26,
  throwaway copies): WortelTests, 1939 tests, 0 failures, one new. With
  keys made as the system makes them: ⌥⌘T opens an empty tab and c makes
  it Changes; ⌥⌘T then t makes a terminal; ⇧⌘T after that reopens nothing
  (it reopened the empty tab before the fix); ⌥⌘T with an empty tab in the
  row brings that one forward; Escape closes it and the keyboard is in the
  main row's terminal, also when the split closes with it. Not verified:
  the real keyboard. **Five things from the owner's list, the same day.**
  *Close goes back to where you were.* The owner: "if i do cmd+d cmd+d
  cmd+d then cmd+w the focus is on the main window instead of the previous
  split." When the split you are in closed, the keyboard always went to
  the main row. It goes to the split you were in before it now, the latest
  of the last twelve that is still on screen (`GitPanelModel.regionTrail`,
  `regionBefore`). The same when Changes and Files are put away from under
  you, and when the strip's last tab closes. What is zoomed still wins.
  *A tab added to a row made the row scroll and come back.* The owner:
  "when opening a new tab the other excisting tab animates weirdly even if
  there is plety of space." A second cause, beside the one fixed under
  "One shape for the keys". The row checks that the tab in front is in
  view, and measured it against the visible width as it was while the
  slide was still widening it. The new tab looked out of view, the row
  scrolled to it, and scrolled back as it widened. Measured with a new
  probe step that samples the row's drawn position every 20 ms: with room
  for every tab, the tab you had went 58 points out and back (0, 58, 26,
  13, 4, 2, 0). It measures against the width the row is going to now, and
  the same sample reads 0 throughout. *One rule for where a thing opens,
  and no memory.* The owner: "i feel like the browser pane has some other
  rules than other panes, we should remove all rules and make sure
  everything is the same and consistent now. The user is in control." Two
  rules went. A file or a browser opened where you had last moved one of
  its kind, per session (2026-11-17, under "Files, previews, browser"), so
  where the next one opened depended on something you did a while ago,
  and a browser followed a rule no pane had. And ⇧⌘B opened its browser
  over the tab you were in, the one of the four keys that did. Now, when
  nothing says where: a file opens in the main row, and a browser in the
  split beside your work, where Changes, History and Files open. ⇧⌘B opens
  it there too, as ⇧⌘C, ⇧⌘H, ⇧⌘F and a ⌘-clicked address do. To have any
  of them in a split of your choosing, say so: that split's "+", a split
  button, ⌥⌘T and the letter, or move it. This takes out a behaviour that
  is in the released app, on the owner's instruction: there a file or a
  browser opens where you last moved one. The cost is the person who
  moved a browser under the terminal once and has every next one open
  there: they now move each one, or open it there. What is kept: ⌥-click
  still means the other place, once. And a file looked at from Changes or
  Files still shows in the preview tab wherever that tab is, which is the
  tab's place and not a memory. The field that held the memory stays in
  the saved session, unread, so an older file still decodes. *Reset Layout
  could not be found.* The owner: "where was the reset windows or default
  preset? I can't find that anywhere." It is in View, after Equalize
  Splits, and it was dimmed whenever there was nothing to put back, which
  also kept it out of the command palette (⇧⌘P lists only what is
  enabled). It is never dimmed while there is a session now, it has an
  icon in the palette, and with nothing to put back it does nothing.
  *Should the family be ⌥⌘ and a letter?* The owner: "should all be
  cmd+option+T,B,H,C ?" Answered, not built: ⌥⌘H is Hide Others across
  macOS, and ⌥⌘D shows and hides the Dock, so ⌥⌘ cannot be the family.
  The one-modifier answer would be New Tab on ⇧⌘T with Reopen Closed Tab
  moved to ⌥⌘T. That was offered to the owner and is not decided.
  Verified (2026-11-26, throwaway copies): WortelTests, 1939 tests, 0
  failures after the eight that described the memory were rewritten, run
  before the change to Reset Layout's dimming and the palette icons.
  `right right right close close close`: the keyboard goes back through
  the splits in order. `trace-blank` with room: the row's scroll position
  is 0 at every sample; in a row short of room it scrolls one way only,
  62 to 163. `key:shift+cmd+b` from the main row twice: two browsers in
  the split beside, none over the terminal. `right down blank close strip
  key:shift+cmd+c close close reset next next --relaunch`: 0 faults. Not
  verified: any of it by hand in the real app. **Closing a tab scrolled
  the row and snapped it back** (`55a9148`). The owner: "when i open a
  bunch of tabs cmd+t it is peaceful but when i close them cmd+w it does
  weird animations on the whole tab row". After a close the row's content
  is left at its old, wider width until the tabs have slid into place, and
  two things measured against that stale width: how far the row may
  scroll, and which edge fades. With room for every tab, closing the last
  one scrolled the row 20 points and back (0, 10, 12, 17, 19, 20, then 0
  at 200 ms). A row scrolled to its end barely moved and then jumped 69
  points. Both read the width the content is going to now
  (`settledContentWidth`), and the same samples read 0 throughout, or move
  one way only. It is the third fault of this kind in the tab row in a
  day, and the rule from all three is in
  `macos/docs/architecture/workspace-tabs.md`: during a slide, measure
  against where things are going. **Read before main.** The owner: "Let's
  fix this small issue then code review and make it ready for main!" The
  branch was read by four reviewers, one each for the model and saved
  sessions, the panel model and commands, the split views, and tabs, drags
  and the probes, and audited against the repository's rules. No finding
  was severe. Fixed (`63f4282`), by group. *Keyboard and commands.* Escape
  on an empty split, or a pane closed from under you, sent the keyboard two
  splits back, because two places each refocused: one does now. A shell
  that exited in another split moved the keyboard: it moves on a close
  only when you were in the split the tab closed in. (A click on a tab's
  close button in another split is a click in that split, so it does put
  you there: the second reading, below, corrected a comment that said
  otherwise.) ⌥⌘B behind a zoom
  closed Changes and Files unseen: it shows them. *Views.* The main row's
  and the strip's pages still took their minimum size from SwiftUI as
  required constraints, against frames now set by hand, so a page taller
  than its split drew past it. A slide in progress when its window closed
  left a 120 Hz timer running and every terminal's resize held: a slide
  ends itself. ⌘D in a zoomed split measured the zoomed size and could
  leave two splits under the minimum: room is measured without the zoom,
  and so is the size a hidden session's terminal is told. A divider's size
  before a drag was read after the first step, so a one-step drag was not
  remembered: it is read on the press. A divider's drag laid the tree out
  twice a step, a split of a session not on screen re-did its page on
  every tab change, and every window listened to every session's splits:
  each stopped. And the dividers, which are Wortel's own views now, were
  not there for VoiceOver at all: they are splitters, with increment and
  decrement. *Tabs and drags.* A tab drag could outlive its row (the ghost
  stayed on screen) or its session (a drop on an edge made a split holding
  another session's tab): the row lives as long as the drag, a new drag
  ends an old one, and a drop is refused when the tab is gone or the
  session changed. Split Right and Split Down are not offered on a split's
  only tab. *Model and saved sessions.* One unreadable split in
  `sessions.json` cost every split, and a split whose key was no id lost
  its tabs: they are read one by one, and a stray split's tabs fold into
  the main row. A divider with no room for two parts could save a weight
  of zero. Restore is one pure function that the app and the tests both
  call, after two tests were found asserting states restore never made.
  *Probes, scripts, menus.* The Debug probes were in every Debug build
  with a folder of its own, which is every contributor's everyday build:
  they are installed only when `WORTEL_DATA_DIR` was given. The two test
  scripts clean up on an interrupt. View says Focus Split, Focus Next
  Split and Focus Previous Split, where it said Area. Dead code from the
  day's designs went (`setVisible`, `setSideLeading`, `setColumnLeading`,
  the probe step `swap`), and comments that told an earlier design as the
  current one were corrected, the shipped `wortel.conf`'s among them.
  **Found and left**, so nobody finds them again. `habits`,
  `Session.tabHabits`, `TabKind` and the `recordsHabit` parameters are
  inert and still in the code: taking them out changes signatures and a
  saved field. `sideVisible`, `bottomVisible` and `hiddenLeaves` are
  vestigial. `GitPanelModel.fillEmptyColumn` is private and never called.
  A new terminal tab opens wide and narrows about 180 ms later, when its
  title arrives. A closed tab's view goes at once, with no fade. In a row
  short of room a tab behind the front one shows its close button over
  its glyph on hover, which the owner found confusing ("the user should
  have one place where the close lives"). Undecided when this was written,
  and decided since: "A tab's close button has one place", at the end. And the website is owed at the release: its shortcut list and
  its "no splits" copy (`web/src/app/gen/Browser.astro`, `Code.astro`,
  `FileMain.astro`, `Terminal.astro`, `web/src/components/home/Panes.astro`,
  `web/src/data/site.ts`, `web/src/scripts/panes.ts`). Verified
  (2026-11-26, throwaway copies), after `63f4282`: the app builds.
  WortelTests, 1940 tests, 0 failures, run before the views batch, which
  the tests do not compile. A tour of splits, zooms, a strip, three
  session switches and a relaunch: 0 faults. `right blank-right
  type:escape` ends in the first split made, not the main row. `column
  focus-left zoom column` ends with Changes and Files showing and no zoom.
  `resize:900x600 column tab zoom right` gives the main row 337, the side
  split 170 and the new split 170. `try-switch.sh --side --widths`: 0 of
  72 wrong. After `main` was merged into the branch (`011bd59`): the app
  builds. Not verified: the drag fixes, VoiceOver on a divider, the slide
  timer on a closing window, and the page sizing in a strip at its
  minimum. Each takes a pointer, VoiceOver or a second window. **A split's
  buttons are on its own row.** The owner, that evening: "my biggest open
  question is still if we should use these split icons on every pane
  header. ... it's weird that they are all the way to the right, even
  though if you have focus on a left pane and click the split it splits on
  there." The pair had been put in the window's corner that morning as the
  menu's own actions, "the split you're in". That is the indirection the
  owner named: to know what a click would do, you had to know where the
  keyboard was. Now every split's row ends with its own Split Right and
  Split Down, and a click splits that split, whichever one has the
  keyboard. The rule is that a control sits on the thing it acts on. As
  before, the split it makes holds an empty tab that asks what goes there,
  and with no room for two nothing is made and the sound says so. ⌘D and
  ⇧⌘D are unchanged: the split you are in, a terminal, no asking. A row
  with less than 240pt of its own, after what it gives up to the window's
  controls, shows no split buttons, so that a narrow split's row belongs to
  its tabs. ⌘D, a tab's right-click and a drag to an edge still split it.
  The window's trailing end keeps two buttons, what the session is running
  and "…". Both are about the session, which is why they are the window's
  and not a row's. With one split the window looks as it did, because that
  split's end is the corner. This takes back a sentence written that
  morning, "no row has a button of its own": the rows had lost the
  session's buttons, which was right, and with them the idea that a row
  could carry anything. A row carries what is about its split. The cost:
  two more buttons in every row wide enough, where the corner had one pair
  for the whole window. Verified (2026-11-26, throwaway copies): the app
  builds. A render with a main row, three 160pt splits under it and
  Changes and Files beside: the main row and the side split each show
  their pair at their own end, the three narrow ones show a tab and a "+"
  only, and the corner has the running button and "…". `blank-right type:t
  blank-down type:escape right down zoom zoom strip resize:900x560
  key:shift+cmd+c close close reset next next --relaunch`: 0 faults. The
  unit tests were not run again: the change is in views only. Not
  verified: a click on a row's split button. **A hover that stayed lit**
  (`6d403fd`). The owner, of a row's Split Right: "if i click on this one
  in the main window, the hover hangs. the background stays visible." A
  view that moves out from under a pointer standing still is sent no
  mouse-exited, and that button moves itself: the click halves its split
  and the row's end goes with it. Every button of the kind now checks its
  hover against where the pointer really is, after its own action and when
  its tracking areas are rebuilt. **Read a second time, on main.** The
  owner: "commit and push this branch. then merge into main, and do a code
  review." Three reviewers read what had changed since the first review:
  that review's own fixes, which agents had written without building and
  nobody had read, the tab row's close fix, each row's own split buttons,
  and the hover fix. A fourth agent ran every check on the merged tree. No
  finding was severe. Fixed. *Keyboard.* The trail of splits you were in
  crossed a session switch, so closing a split in one session could send
  the keyboard to that session's Changes list instead of the terminal you
  were in. A switch empties the trail now. A split that has gone is not
  pushed onto it either: pushed as the main row, it would have broken the
  very case the trail was made for, ⌘D three times then ⌘W three times.
  ⌘W on an empty tab, or on a pane whose list had the keyboard, in a split
  that kept other tabs, left the keyboard nowhere, while Escape on the
  same page worked: a close hands the keyboard on for those two as well,
  still once. And a side split or strip that had gone was not read as gone,
  so ⌘W after its only tab was dragged to another window gave nobody the
  keyboard. *Layout.* The first review's "never store a weight of zero"
  refused a move whenever any part of a split was laid out at 0pt, so in a
  row squeezed under its minimums one part rounding to nothing stuck the
  divider between the other two. A part the move does not change keeps its
  weight, and only the parts it changes need room. *Tabs.* After a close
  that made a row fit, its trailing fade stayed for the length of the
  slide. *Views.* A tab dropped on the edge of a zoomed split was checked
  for room against the zoomed size: the first review had fixed ⌘D and
  missed the drag. And a row with nothing at its end (under 240pt, not
  zoomed) had no constraint deciding where its tabs stopped. *Tests.*
  Restore's oldest migration, a file from before the column had tabs, had
  no test, and has two. **Read and found right**, so nobody reads them
  again for nothing. Restore through `PersistedSession.restoredTabs` is
  step for step what the inline code did. A parked split hides its
  terminal and hands the keyboard back exactly once. The slide's hold on
  resizes is released exactly once on every path. The probe gate's order
  of evaluation holds. **Found and left.** The probe gate reads "the
  variable was present at launch", and a contributor's own Debug Wortel
  puts `WORTEL_DATA_DIR` into every shell it starts, so a Debug build
  started from one of those shells gets the probes. That is narrower than
  before the first review, and does not happen on a Mac where Debug builds
  share the installed app's folder. `closeOthers` refocuses the kept tab
  more than once. During a slide in which a row grows, the fade's mask is
  already at the final width. Verified (2026-11-26, throwaway copies). On
  the merged tree before these fixes, by the checks agent: a Debug build;
  WortelTests, 1941 tests, 0 failures; a Release build with no probe in
  it; every probe tour; `try-switch.sh --side --widths`, 0 of 72 wrong;
  `try-appearance.sh`, passed; `check.sh macos`, ok; and
  `check-terminals.sh` but for its two window-resize cases, which need an
  Accessibility permission that session had not got and were not run.
  After the fixes: the app builds. WortelTests, 1944 tests, 0 failures,
  three new. `right right right close close close` goes back through the
  splits in order. `next key:shift+cmd+c focus-left next next column right
  next right close` ends in the main row of the session on screen (by the
  reviewer's reading it ended in that session's Changes before; it was not
  run before the fix). `blank close` and `right tab blank close` keep the
  keyboard in the split. `resize:900x600 column tab zoom drop:0.right`
  gives 337, 170 and 170. A tour with a relaunch, 0 faults, and a render
  of three 160pt rows, each a tab and a "+" where they belong. Not
  verified: anything with a pointer, VoiceOver, the stuck divider on
  screen (its test passes), and the fade, of which no sample was taken
  after the fix. **A tab's close button has one place.** The owner, earlier
  that day: "Why is the (X) close on the other side of the icon when it's
  not active? it's confusing, the user should have one place where the
  close lives". It only happened in a row short of room, where a tab
  behind the front one gives up the room kept for its close button and,
  for a few hours, showed the button over its glyph while the pointer was
  on it, as Safari does with narrow tabs. Two things were wrong with
  that. One button had two places. And a click on a tab's glyph, meant to
  pick the tab, closed it. Told that, and offered no button there at all,
  the owner said: "yes do the × change". So such a tab still gives up the
  room, and shows no close button, pointer over it or not. Its glyph is
  never hidden. The close button is at a tab's trailing end or nowhere. A
  tab without one is closed by coming forward first (then its button is
  there), by ⌘W, by a middle click, or by Close Tab in its right-click
  menu. The cost: in a narrow split, closing a tab behind the front one
  with the mouse is two clicks or a middle click. Verified (2026-11-26, a
  throwaway copy): the app builds. `tab tab hover-tabs right right tab tab
  hover-tabs`: in the roomy main row "pinned: no close | back: close at
  end | front: close at end"; in a 160pt split with three tabs "hug: no
  close | hug: no close | front: close at end"; 0 faults. WortelTests
  1944 tests, 0 failures. A reviewer read the commit and found no defect,
  and that the step as first written could not catch the fault it is for
  (the button back on a tab that gave up its room): it now can, checked by
  taking the rule out of `applyState`, which gives "hug: close at end OVER
  the title" and a fault. Not verified: with a real pointer.
- **2026-11-26. "No splits" was reversed: the main area splits into columns
  and rows.** Built on the branch `flexible-panes` and on `main` since it
  was merged. In betas from 2026.48.2, and released in 2026.50.1
  (2026-12-07). This entry records the first version. The
  same day the side column and the strip became splits too (the entry
  above), and where the two differ that one is the rule: the places are
  marked here. The owner asked for a window layout
  that is more flexible, "more like cmux: multiple columns and rows next to
  each other", in the app's own look. And ⌘D and ⇧⌘D were already standing
  in for every terminal's split right and split down, as a terminal in the
  side column and one in the strip. They are the real thing now: a new
  terminal in a split of its own, beside or under the area you are in
  (`007dae4` the model, `00d9106` the views and the commands, `843cdd8`).
  It reverses "Still no splits and no free grid" in the 2026-09-29 entry of
  "The product". **The rules.** A split is a part of the window beside the
  sidebar with a tab row of its own (in this first version: a part of the
  main area that was split off). It is made by ⌘D or ⇧⌘D, by Split
  Right or Split Down in a tab's menu (that tab moves into it), by the two
  split buttons at the end of a split's own row (which make it with an
  empty tab in it; in this first version the two were items in a row's "+"
  and in the session's "…": the entry above, at its end), or by letting go
  of a tab or a file on an edge.
  It is there only while it has tabs: closing its last one takes it away
  and its siblings take the room. Sizes are shares, so a window resize
  keeps them, and no split is laid out under 160 by 100 points while there
  is room. ⌘D and ⇧⌘D beep and do nothing where there is no room: first
  that meant "where the split you are in is too small to be two", and ⌘D in
  a side column 280 points wide did nothing, which the owner hit the same
  day. Now a split too small to be two takes the new one's room from the
  whole row or column it is in, an equal share from all
  (`SplitLayout.insertSpreading`), and the beep is for a row with no room
  either. ⇧⌘↩ shows one split alone and then all of them again (not saved),
  ⌃⌘= makes them equal, ⌘] and ⌘[ walk them in reading order, and the
  session's own terminal never leaves the main row. Saved per session as
  `splitLayout`, whenever the tree is more than the main row, and
  `paneTabs`, while there are splits somebody made.
  `macos/docs/architecture/workspace-tabs.md` has the rest. **The frame
  stayed, and only the main area split: the first version only.** There
  the side column and the strip were panes of their own beside the tree,
  not in it, and "every window is the same fixed frame of four places"
  (2026-11-19, below) held as written. They are leaves of the tree since
  the entry above. What stands: a session with nothing split is arranged
  as it was before splits (its row shows a tab where it had a title, the
  entry above). It no longer saves exactly as before, since a session
  with a column or a strip writes `splitLayout` too. **The word is "split",
  not "pane".** A pane is already
  Changes, History or Files (`docs/glossary.md`). The code says
  `TabRegion.pane` and `SplitLayout` for the same thing. **A row per split,
  not more rows in the titlebar: replaced the same day.** In the first
  version, while the main area was split, every split had its own 36pt row
  on the strip's band, the main row's included, and the titlebar showed the
  session's name. The reason was that a titlebar row lay over the whole
  main area, not over one split, and a split under another had no titlebar
  over it at all. Now a split along the top of the window has its row in
  the titlebar and only one lower down has the strip's kind of row (the
  entry above). What stands: a row lower down is the strip's because it is
  the same thing in another place, a row of tabs that is not in the
  titlebar. And the tab in front of a split you are not in has a quiet
  title, so the row ⌘T, ⌘W and ⌘D act in can be told from its neighbours,
  since the entry above only with more than two splits on screen. **Equal
  siblings stay equal.** A second
  Split Right gives three thirds, not a half and two quarters, which is
  what every split halving its source comes to. Once a divider has been
  dragged the sizes are somebody's choice, and a new split halves only the
  one it came from. The side column and the strip keep their share through
  all of it (the entry above). **No animation.** A split appears and goes
  in one cut, so each terminal beside it gets one new size. **⌃⌥⌘ with an
  arrow moves the keyboard by direction**, across every split on screen,
  the side column and the strip among them. iTerm and Ghostty use ⌥⌘ with
  an arrow for this. Those are sessions and tabs here, and ⌃⌘ with an arrow
  moves a tab, so ⌃⌥⌘ was what was free. ⌃⌘ with an arrow now takes the tab
  in front to the neighbouring split. With none that way, toward the side
  column's edge or down still opens the side column or the strip when it is
  not there, as it always did. **One flat view, not split views inside split views**
  (`SplitTreeView`). Every split is a direct subview whose frame comes from
  `SplitLayout.frames`, so a split that comes, goes or changes edge never
  takes another one out of the window on its way. A terminal that left the
  window would have to be shown again, which is what every terminal host in
  the app avoids. Nesting `NSSplitView`s because AppKit has them is the
  trap. **A fix that came with it:** the session's terminal took the
  keyboard whenever its area reappeared
  (`TerminalHostViewController.viewDidAppear`), so showing all splits again
  after a zoom put you in the main terminal, and with a file in front of the
  split you were in ⌘W then closed the session. It takes it the first time
  only, which is a window starting, and whoever ends a zoom says where the
  keyboard goes (`GitPanelModel.toggleZoom`, `onFocusMainTerminal`). **A
  review of the branch found that and nine smaller things**, all fixed in
  `04ef2e5`: a file dropped on an edge lost its diff, a press on a divider
  moved the area you're in, a tab let go under its own row split upward
  where it used to be a drag abandoned. **Limits.** A terminal in any split
  but the main row is a side terminal: agent tracking, naming and resume
  follow the session's own terminal only, and it is never hibernated, so a
  session with four splits keeps four surfaces while it is out of sight. A
  split holds tabs, never another session. ⌃⌥⌘ with an arrow is taken from
  the program in the terminal even when there is nowhere to go, as every
  disabled menu key here is. **Verified, the first version (2026-11-26, macOS
  27.0):** WortelTests, 1873 tests, 0 failures. In a throwaway copy, with
  `macos/scripts/try-splits.sh` and the Debug-only `SplitProbe`: three
  splits, a zoom and back, a divider drag, equalize, the keyboard by
  direction, a session switch away and back (also with terminals dropped
  after 0.3 s, `HIBERNATE_AFTER=0.3`), a new tab, drops on edges and
  middles through the drag's own resolver, every split closed, and a quit
  and relaunch with four splits. At every step each terminal on screen had
  been told the size of its view and sat inside its split, and the keyboard
  was where it was expected: 0 faults. The window's picture (`--picture`)
  was looked at in dark and in light. After the review's fixes: the tour
  again, a zoom ended by closing the zoomed split's last tab (keyboard and
  area in the main terminal), a split's only terminal moved into the main
  row, a drop on its own row's top edge (nowhere), 0 faults; and the window
  resized in steps with four splits (`resize:`), smaller, larger and with
  the session out of sight: shares kept, every terminal told its view's
  size. `scripts/check-terminals.sh` on the last build: seven of nine ok
  (switching, sleeping terminals, pages, a crash and a quit, light and
  dark, panes sliding). **Not checked:** its two window-resize tests, which
  did not run (they drive the window through System Events, and `osascript`
  had no Accessibility access in the session that ran them), so "a session
  out of sight follows a window resize, once" is not re-proved on this
  branch; a drag with a real pointer, light mode on a screen, several
  windows with splits, the un-zoom with a file in front and the dropped
  file's diff by hand. All of that was run on the first version (up to
  `de5808e`). The build with one tree was checked again and has its own
  lists in the entry above. `check-terminals.sh` has not been run on it at
  all, so the seven of nine say nothing about that build. **The
  site changes with the release, not
  before:** it describes the released app. The places are in
  `web/src/data/site.ts`: the "One window, four places" feature, and the
  answers about Ghostty ("tabs, splits and a large configuration file"),
  about iTerm2 and the others ("no splits"), and "Does Wortel have tabs or
  split panes?". `web/src/pages/llms.txt.ts` has two lines of its own
  ("replaces tabs and splits", "no split panes"). (Done in `d7e83de6`,
  before 2026.50.1, checked 2026-12-16.)
- **2026-11-19. Several windows, each with its own sessions.** "One window"
  had been a principle of design, never something tried and taken out. A
  window owns its sessions (`Session.windowID`), its sidebar lists only
  those, and a session moves between windows with its terminal running: a
  drag onto another sidebar, a drag out of every window (a new one there, as
  Safari, Arc and Warp tear off tabs), or Move to New Window / Move to Window ▸
  / Merge All Windows. Two windows showing the same session was the other
  model; it was not chosen, because an NSView has one parent and dragging
  between windows would have meant nothing. Every window is the same fixed
  frame of four places. See `macos/docs/architecture/window-and-sidebar.md`.
  **Until 2026-11-26.** Since the splits (released in 2026.50.1)
  every window is a sidebar and one tree of splits, which starts out as the
  same four places (the first entry of this section).
- **2026-11-19. Drags between windows: spring-loading, and tabs that move.**
  A drag held over a window behind brings it forward, as in the Finder, on
  the Mac's own spring-loading setting and delay rather than one of ours.
  A file or browser tab let go on another window's row moves into that
  window's session, keeping its page or document. Terminal tabs don't: a
  side shell belongs to its session's folder, and no tab moves between
  sessions inside one window either.
- **2026-11-19. ⇧⌘N is New Window; New Worktree Session is ⌥⇧⌘N.** Apple's
  own apps use ⌘N for a window, but where ⌘N makes something smaller than a
  window (VS Code, Zed, cmux) a window is ⇧⌘N, and Wortel's ⌘N is a session.
  ⌥⇧⌘N keeps the worktree in the N family. A new window starts with a session
  at home, as ⌥⌘N makes, so it is not a fifth way to start a session: it is
  the fourth, somewhere new.
- **2026-11-19. Closing a window closes its sessions, with the usual
  question.** Only while another window stays open; the last one closes as
  the one window always did, the app quitting and every session kept. Moving
  the sessions into another window instead was the safe choice, and was not
  the one chosen: a window you close is work you are done with, as in
  Terminal. Worktree sessions archive, as ⇧⌘W does.
- **2026-12-11. Closing the last window hides it; the app stays running.**
  As Mac apps do: the Dock icon brings the window back as it was, and ⌘Q
  quits. Its sessions are kept running, not closed, since the quit it
  replaces kept every one of them; closing them, as Terminal does, would end
  work that until now survived. With no window shown, ⌘W and ⇧⌘W beep
  rather than close something out of sight. Previews close with it, as they
  did at quit. A voice call (Debug builds) goes on as it was, awake and
  listening, its card at its size, where it was and not dimmed: closing the
  window to keep talking is what the owner wants. The card itself, floating
  over every app, is what shows the mic is live. Tried the same day and taken
  out: the call going to sleep there (the owner wanted to keep talking), and
  before that the card shrinking to a small pill while asleep (the card is
  never made smaller by a window closing or hiding, or by Wortel going behind
  another app). Asleep with the titlebar's call button in view, it still
  shrinks into that button. The 2026-11-19 entry above still holds for
  every window but the last.
- **2026-12-11. A voice callback rings with Wortel's own card, not Apple's
  call screen.** Asked for: "call me back" hangs up and Wortel rings when
  the session finishes or needs the user. CallKit's incoming call and
  LiveCommunicationKit's `ConversationManager` are marked unavailable on
  macOS in the macOS 27 SDK (Mac Catalyst only, where developers report the
  screen doesn't show), and the ringtone notification sound is iOS only. So
  the ring is the voice card in an incoming state, with Answer, Decline, 30
  seconds and a missed call on the titlebar's phone, built to behave as a
  Mac's FaceTime call does where that makes sense (`macos/docs/voice-call.md`,
  "Call back"). The ring is the call card in an incoming state, with
  Decline and Accept, a ring and the Dock bouncing, and Accept turns it into
  the call in place. The first version was the card in its corner, silent
  until Wortel could read the Focus, and the owner's first callback went
  unseen and unheard; the second a window of its own at the top of the
  screen, which looked unlike the card that replaced it. So it rings aloud,
  Focus or not, until a signed build with the Communication Notifications
  entitlement can tell. A
  time-sensitive notification with Answer and Decline is for the signed
  beta, as is that entitlement. Debug builds only, like the call.
- **2026-12-11. A voice call carries on from one that ended in the last 30
  minutes.** The call's `claude` process is kept running that long, so the
  next call with the session (or a callback's ring) remembers what was said.
  This changes the same day's "only this call is searched": the call before
  is searched too when this one carries on from it. Not saving the
  conversation to disk and resuming it, which would outlive a quit: in
  memory only, it ends with Wortel, and nothing of a call is written down.
- **2026-12-11. The voice card is words first, with one row under them.**
  Picked from sketches (Apple Music's lyrics, iPhone Live Captions and Live
  Voicemail, each with its controls on top, along the bottom, or as an
  upright card in a corner): Live Voicemail's look, with the row along the
  bottom. The turn being spoken is large (20pt semibold), one speaker's turn
  at a time, three lines high, from the top left and sliding up under a fade
  once full; the user's turn is grey. Every status (preparing speech recognition, the voice in use, a call
  waiting, asleep, ending) is the row's one label, where Speaking and
  Listening already were, with any more it could say as its tooltip. The slot
  under the captions that held a note or a waiting call is gone: kept empty
  most of the call so the card wouldn't change height, it was the space that
  looked reserved. Ringing and missed are the same two parts: what happened in
  the large text, Decline and Accept (or Close and Call Back) in the row.
- **2026-12-12. A voice call has more than one recogniser.** The owner
  speaks Dutch in some sessions, and `SpeechTranscriber`, which the call
  was built on, has no Dutch on macOS 26 (45 languages, measured on the
  owner's Mac). `DictationTranscriber` has 54, Dutch among them, and a
  word in a guess a little sooner (a median 0.41 to 0.53 s after it ends
  in the audio, against 0.62 to 0.66 s), but is weaker on technical words
  and puts its punctuation where it likes. So both stay, behind one seam
  of the app's own (`VoiceRecogniser`): Settings picks the one a call
  prefers, and a session in a language it can't hear is heard by the
  other, so nobody has to know which hears what. The seam is also where a
  model that isn't Apple's goes (NVIDIA's Nemotron, step 2 of the plan in
  `macos/docs/voice-call-plan.md`), with no change to the pause, echo and
  stop rules, which read only its results' text and times.
- **2026-12-12. A session's language for a voice call is kept in the
  app's defaults, by session id, not in `sessions.json`.** One dictionary
  (`VoiceCallSessionLanguages`), set from the call's menu on the card
  (the mic's, until the language pull-down below). The call is a Debug-only prototype: a field in the session file
  would be read and written by every build, and saved away by an older
  one (`docs/incidents.md`), for a feature that never ships. An entry
  goes when it is next written and its session is neither open nor
  archived. The voice is kept per language (`VoiceCallVoices`), not per
  session: a Dutch voice chosen once is the Dutch voice everywhere, which
  is what a person who speaks two languages to it wants.
- **2026-12-12. A voice call's language is a pull-down on its card, and
  the mic is only mute again.** The language and the voice were in a menu
  opened by a right-click or a held press on the card's mic, and the owner,
  after using it: nobody will find it. The language is the one fact about
  the call a person who speaks Dutch in one session and English in another
  needs at a glance, so it is shown, as its code ("EN", "NL") in a circle
  like the mic's, before it, and a press opens the call's menu: the
  language (Other Languages for those fetched when chosen), the voice,
  Record This Call and Voice Settings…. That is all: what is decided once
  (the recogniser, the speaking engine, the downloads) stays in Settings,
  reached from the menu, and mute, sleep and End are buttons already. The
  code, not the name: one width whatever the language, and room left for
  the row's label at 420pt. In the status row it read as part of the
  label or moved with it, and a globe didn't say which language. A
  right-click on the card still opens the same menu, as a convenience;
  the pull-down is the way to it. The row gives way in one order: the
  session's name, then the label, each a word at a time, never a word
  cut. First built as a capsule with "EN-US" and a chevron, which the
  owner found loud and out of place in a real call: the code alone, no
  region, in a circle drawn by the mic's own view, so the three can't
  drift apart.
- **2026-12-12. A voice call's mute is its sleep with a look of its own,
  and a button of its own.** The owner asked for a mute button beside the
  moon, to talk to someone in the room mid-call without the voice picking
  it up. Saying "hold on" or "mute" already did that, through the `sleep`
  tool, so there is no second mechanism: muted is the sleeping state with
  a flag (`VoiceCall.muted`, `VoiceText.Quiet`), the same listening for
  the wake phrase alone, the same dropped turn, the same recording. What
  makes it a mute is what the owner can read at a glance: the card stays
  where it is (never into the titlebar's call button, Wortel in front or
  not), the mic is lit and struck through, and the label says "Muted.
  Say “Hey Claude” to unmute". Unmuted by the button it says nothing
  aloud (the card says it); by the wake phrase it is a wake by voice. It
  is a second button though the mechanism is one because the two are for
  different moments: the moon tucks the call away while the owner works
  elsewhere, and wakes by itself when Claude Code reports; a mute is for
  a conversation in the room, so a report is held and told on unmuting
  rather than waking the voice to listen to that conversation. A break
  asked for out loud is a mute too, so the card stays in view; only the
  moon and the titlebar's button tuck it away. The mic is the button
  furthest from the red pill, as a call had been ended that morning by a
  click meant for its neighbour.
- **2026-12-12. Claude Code's Stop hook, for the voice call, in Debug
  builds.** The 2026-11-19 "nothing installed into an agent" is loosened by
  the owner for one thing: a plugin Wortel writes into its own data folder
  and loads only in Claude Code started in Wortel's shells, through
  `CLAUDE_CODE_PLUGIN_DIRS` set to Wortel's folder (a person's own export of
  it in an rc file wins, and that session falls back to the transcript; the
  inherited value is scrubbed, being the launching shell's). Nothing goes
  into `~/.claude`. Debug builds only until it has been used. What must stay
  true: the hook is `Stop` alone, costs milliseconds (9.5 ms measured), prints
  nothing and always exits 0; it is believed only from the session's own
  Claude Code; it tells a voice call and a callback and nothing else, OSC
  7501 staying the authority on busy, needs-you and done; a nested
  `claude -p`, the voice's own mind included, leaves nothing. The
  transcript watch stays as the fallback for shells without it.
  2026-12-13, after a review: the hook only makes news sooner. The
  transcript is heard beside it while a call is on or a callback armed,
  and each answer is taken once, so a record lost no longer loses the
  answer (narrower, re-enabling the watch on a refusal, was weighed: it
  missed a record never written). "The session's own Claude Code" is by
  pid, the one nearest its shell, not by the record's conversation id,
  which `/clear` and `/resume` change. A record is one file per Claude
  Code process, replaced at each Stop, so nothing piles up while the
  installed app, which has no inbox, runs.
- **2026-12-12. A voice call and an armed callback hear the transcript
  being written.** A turn that never had words ends with no report at
  all, and a live call missed one at 23:42. While a call is on with a
  Claude Code session or a callback is armed for it, a file-system event
  source on its transcript asks for one look per burst of writes: no
  timer, no read until a write, ended with the call. It reads Claude
  Code's undocumented `turn_duration` line, so it is the fallback for a
  shell without the Stop hook, never the authority on busy or done.
- **2026-12-12. An armed callback looks for its answer when a report
  comes, not on a timer.** "Call me back when it's done" never rang when
  the turn ended with a background agent still running: Claude Code
  reports `working` there, not `done`. Status is left alone (the sidebar
  is right that work goes on). Each root `working` from a session with a
  callback armed or a call on reads its transcript's tail once, and the
  transcript's `turn_duration` line confirms the turn ended; a call on
  with the session is told the answer then. A first version read the
  file every 3 s while armed; the owner did not want a file read on a
  timer, and the report comes 3 to 8 ms after the turn ends anyway.
  Claude Code's Stop hook (`background_tasks`) would say it outright, but
  nothing is installed into an agent (2026-11-19).
- **2026-12-12. Asked to hang up, the voice hangs up, at once and without
  a goodbye.** The goodbye was there so a misheard "hang up" could be
  talked over. The owner, from a call: no goodbye, no "hanging up now",
  nothing spoken first. A hang-up still runs only on a turn that is the
  user's own and finished (a reply taken back can't hang up), and the
  mind is still told to ask when it can't tell a break from an end. A
  call ended by mistake is one ⌃⌘T away, with its mind kept for half an
  hour. "Call me back" keeps its goodbye: it says what will happen next.
- **2026-12-12. A voice call opens without a word.** It said "I'm
  listening." as the microphone came on. The owner, after a day of calls:
  the call should just open quietly and be ready. The card says Listening
  and names the voice, which is the same news without the wait, and a
  person who starts talking at once is no longer talking over a line. A
  call that Wortel rings back still says why it called first.
- **2026-12-12. The skill tells an agent about voice calls, in a Debug
  build.** The owner asked for it from a call: the session should know a
  request was spoken and may be misheard, and that they may be away from
  the screen. It is a section of the `wortel` skill and not a note typed
  into each session or a line in every message: the skill is already the
  one place Wortel explains itself to an agent, only its description costs
  anything in a conversation that never has a call, and a message that
  says "From the voice call:" is what makes the agent read the rest. The
  section is a file of its own that a release leaves out, since a release
  has no call to explain.
- **2026-12-12. A voice call is told Claude Code's answer while its
  background agents still run; the sidebar is not.** In a call Claude
  Code wrote its answer and said `done`, but two subagents it had started
  were still running, so the turn was held open (`ProgramRecords
  .finishHeld`) and the voice said "still working" for more than eight
  minutes with the answer on screen. Holding the turn is right for the
  row: Claude Code carries on by itself with what the agents leave, and
  a "finished" dot followed by the spinner again would be wrong. For
  someone listening it is the other way round: the answer is what they
  asked for, and "it answered, its agents are still going" is news. So
  the root's `done` while held is told to the call at once
  (`ReportedStatus.answersWhileHeld`), its `<session_state>` says
  answered with N agents running, and `check_claude_code` gives the last
  message. The sidebar, dots, notifications, `wortel wait` and telemetry
  go on as before. When the hold ends, the call is told the message again
  only if it is new; else one short line that the agents finished.
- **2026-12-12. The voice card remembers a place by its name, and is
  always whole in view.** It opened behind the Dock: its place was a
  point, saved at the bottom of a screen that had no Dock, and only its
  top-left corner was checked on opening. A card on a place is now saved
  as that place, so bottom left is bottom left of any screen, clear of
  its Dock; any other position is moved the least that shows all of it;
  and a change of screen or Dock during a call fits it again. Raising the
  card's window over the Dock was not considered: nothing of Wortel's
  covers the Dock.
- **2026-12-12. The voice card snaps to places, and its edges only at
  sizes that mean something.** The owner's idea after resizing it by hand:
  corners, the middles of the top and bottom, the centre, 16pt in; a
  magnet that catches a slow card within 48pt (24 at first, which the
  owner found too shy) and lets a fast one
  through, with Command to turn it off. The edges stop at the standard
  and the largest sizes and at the closed card. A detent on every row was
  driven and dropped: the edge hung and lurched, the stepping the owner
  had already called unpolished. In the same round: the words fade out at
  the card's own edge instead of at a padding line, moving the card no
  longer closes its history (that was mine, and wrong), the history's top
  dragged well down closes it, and scrolled back to the bottom it follows
  the call again.
- **2026-12-12. The voice card is resized by its edges, and the user's
  turns are in the text colour.** After a real call the owner found their
  own turns faded and the card small. The size is direct: drag a side to
  widen it (420 to 720), the top with the history open for more rows, and
  double-click an edge to put it back. It is remembered as two numbers in
  UserDefaults and is not a setting: nothing differs per person that a drag
  doesn't say. The user's turns lose their grey (3.8:1 on the light card)
  for the text colour in regular weight, against the voice's semibold.
- **2026-12-12. The voice card scrolls back through the call, upwards, and
  closes by itself.** The owner tried to scroll up in their first call to
  reread what the voice had said. Scrolling up over the card grows it
  upwards, its row fixed, into the earlier turns: nine rows at most (three
  times the words at rest), whole rows only, since a part row cut at the
  card's top edge looked broken even under the fade. It closes at the bottom
  once the pointer has been away 2 s, or on a click: the panel never takes
  the keyboard, so there is no Escape, and for the same reason no selection
  or copy yet. The scroll that opens it is the card's to its end: passed on
  to the list, it moved the turn as the card grew. At rest the card is still
  its one fixed size.
- **2026-12-11. The voice card's finished turn goes away.** It stayed and
  dimmed to a third after 6 s; the owner asked for it to go. It leaves 4 s
  after its last word (6 s over two rows) the way an older turn leaves for a
  new one, so the card has one way of clearing, and never while the mind
  thinks about it. The words laid out are those shown so far, so a row comes
  with its first word. The levels are an observable of their own, so 30
  updates a second redraw the meter and not the card. Reduce Motion means
  fades only; VoiceOver gets one group, the words as a value it does not
  announce (the voice speaks them), and an announcement per event.
- **2026-12-11. Wortel is always in the menu bar, as its mark.** The item was
  there only while a session waited ("absent, not greyed"), so nothing of
  Wortel could be reached from another app the rest of the day. The owner
  wanted to start a voice call with any session, bring the call up and bring
  Wortel up from the menu bar at any time. Now the item is always there, in
  release builds too, and its menu has the waiting sessions, the call (Debug
  builds, as the call is) and Show Wortel (`MenuBarItem`). Its image is the
  mark in one colour: the app icon's own w and cursor layers, without the
  tile, put down where `icon.json` places them and exported by
  `macos/scripts/export-menu-bar-icon.py` (99.3% the same pixels as Icon
  Composer's render), not drawn for the menu bar. The menu bar takes only a
  template image, which macOS tints, so the colours and the tile can't come
  along. A phone symbol was offered and turned down: it's Wortel's item, not
  the call's.
- **2026-12-11. A voice call logs its decisions at `.notice`, and one timing
  line a reply.** At `.info` macOS didn't keep them: a day's log had none of
  the barge-in, interrupted or echo lines, so cutting in couldn't be checked
  afterwards. `.notice` is kept. The reply's times went into one line of
  `key=value` in a fixed order, every time after the gate closed, rather
  than several lines that had to be matched up, and the quiet before the
  gate is measured from the buffers rather than added on as a fixed quarter
  second (`macos/docs/voice-call.md`). Counts, lengths and times only, never
  the words.
- **2026-12-11. A voice call's withdrawn turn can't act, and a sound while
  it thinks only holds the reply.** Tools that act (typing into Claude
  Code, hanging up, sleep, a callback) run only while their turn's reply is
  still wanted; tools that only read always run, and a name not on the
  reading list counts as acting, so a new tool gets the stricter rule.
  Typing asks once the paste can reach the program and not again: once the
  text is in, Return follows. A check before Return was tried the same day
  and taken out, as it left the text typed and unsent, and the next message
  was pasted after it and went in with it. A sound while the reply is
  being thought of holds it (made, not played) until there are words or it
  is quiet, as a sound over the voice already paused it; taking it back at
  once dropped the reply on a cough. Any words take a held reply back, not
  only words that take a turn: none of it was heard, so "yes" answers what
  came before, and kept as a backchannel it was never sent. A held reply,
  or a voice paused by a sound, isn't settled, so acting tools wait for it
  to be played on or dropped rather than run: otherwise half a request, or
  one the user was saying "no, wait" to, could reach Claude Code. That is
  the "wait" the speculative replies of the plan will use for a reply that
  isn't committed. A hang-up or sleep waits for the sound to be judged too,
  and called off it disarms a callback.
- **2026-12-11. Once a voice call's voice is quiet, words that began after
  the user opened the gate are the user's, not its echo.** The tail rule
  (the voice's last words, in order) dropped answers that repeat the
  question's end: "yes, run it again" after "do you want me to run it
  again?". A new opening of the loudness gate alone was tried first and
  turned down in review: recognition runs 0.3 to 1 s behind the audio, so
  late words for the voice's last second, arriving as a cough opens the
  gate, would have counted as the user's, and a late "send it" after "do
  you want me to send it?" as consent. Echo taken as consent is the
  failure to rule out; a short answer dropped is only said again. So the
  tail test is skipped only when the gate opened since the voice went quiet
  (not in its first 0.2 s) and the words' audio begins at or after where
  that opening's loud run began, less two buffers; every other case is
  tested as before. Chosen over a shorter echo window or a looser match,
  which trade one miss for another, and over per-word times, which aren't
  known to be on the results the call acts on. The cautious form, not
  measured: it rests on a result carrying where its stretch began, and
  whether a result after a silence starts at the new speech is not known.
  If it starts earlier, the answer is dropped as before. `echo-result`
  log lines measure it in the next real call. While the voice plays, the
  echo test is unchanged.
- **2026-12-11. A voice call speaks before a tool, and every tool shows in
  the card's row.** The mind called the tool first and spoke after, so a
  request for Claude Code was silent for the whole tool and the mind's
  second request: 39% of a day's turns waited over 2 s for the first words.
  Now the prompt asks for one short sentence of what it is about to do,
  never of how it went, then the tool, and nothing after a tool that acts
  unless the result changes that, following OpenAI's published advice for
  voice agents (no filler, varied wording, nothing before a direct answer).
  The sentence is said the moment the stream says a tool is starting, not
  held for more text. At first the acting tool didn't wait for it to be
  heard, to keep the sentence's length off every send; changed the same
  day, below. Returning from a send before the paste lands was left out:
  "Sent" would then mean "being sent". Checking, reading the session and
  searching the call show in the row's one label while they run, as
  sending did, not in a new place for status.
- **2026-12-11. A voice call's send waits until the user has heard it
  announced, and a moment more.** Asked for by the owner after a call in
  which the voice said "I'll ask Claude Code to say hello back" and the
  message was typed and sent before any of the sentence had been heard, so
  "no, stop" came too late. A tool that types into a session now waits
  until the words the reply said before it have played to the end, then a
  cancel window of 0.7 s (a first value, to be set from real calls; 0.5 s
  at first, which left no margin), and
  phase 1's rules decide what a sound or words in that time do. A cancel
  window was chosen over speed for anything that types into a session: a
  request reaches Claude Code later by the length of its sentence plus the
  window, about 4 s for "I'll ask Claude Code to run the tests". Hanging
  up, sleep and a callback don't wait, as what they do already waits for
  the voice to finish. A tool whose words never finish playing (a stalled
  voice, 3 s without progress) is refused rather than sent unheard.
- **2026-12-11. A voice call's mind starts beside speech recognition and
  is warmed with a silent first turn.** A call's first reply was slower
  than the rest (2.6 s against 1.1 s in the review). Measured: the process
  and its tool server are ready 0.15 s after the spawn, yet a first turn
  after 3 s idle took 0.86 to 1.9 s to its first words, against 0.62 to
  0.79 s for any second turn, and 0.68 s for a turn after a warm-up. The
  time is the first request, which only a turn makes, so both were built:
  the parallel start, and a `<warmup/>` turn whose reply is never heard,
  shown or kept and whose tool calls are refused. It costs one small turn
  of the user's subscription per call. A user who speaks first waits
  behind it rather than stopping it: a message after an interrupted
  warm-up was answered as one ("ok"), while one queued behind it got its
  own answer. A call that opens by sending at once isn't warmed.
- **2026-12-11. A voice call's loudness gate counts time, not buffers, and
  a turn waits for recognition to catch up.** The gate opened after four
  loud buffers and closed after twelve quiet ones, written for 21 ms
  buffers; the microphone hands over 100 ms, so it took 0.4 s to open and
  1.2 s to close (`quiet=1200` in every reply of the owner's first call),
  and a turn ended 1.9 s after the user stopped. Now each buffer is
  measured in windows of about 20 ms and the gate opens on 0.1 s of sound
  (0.2 s over the voice) and closes on 0.25 s of quiet. Each window is
  judged on its own rather than by a running mean, which would smear a key
  click over its length and close every turn later; the time a run takes
  already keeps out clicks and the gaps inside words. Opening over the
  voice takes twice as long on purpose: pausing for its own echo is worse
  than giving way 0.2 s later. The pause after the gate (0.7 s, 1.5 s after
  "and" or a comma, times the Settings pause) is unchanged: it is what the
  design always said, and the extra second was a bug that happened to be
  forgiving. A pause in the middle of a thought now ends the turn after
  about 0.95 s (1.75 s after "and"), not 1.9 s (2.7 s), so more turns are
  cut short until Smart Turn; the Settings pause is the way to lengthen
  it. The slow gate had hidden speech recognition's lag (its words come in
  bursts about a second apart), so a turn whose pause runs out now waits
  until the analyzer has finalized through the gate's close
  (`finalize(through:)`), at most 1 s, and words for audio before the
  close no longer start the pause again. Finalizing at every close was
  turned down: the gate closes in each quarter-second gap between phrases,
  and that would cut sentences into separately recognised pieces. What
  had leaned on the slow close now waits that second itself: a sound over
  the voice is judged, and a session update held, until a second after
  the gate closes. The echo rule's margin, two buffers (meant as 43 ms, in
  fact 0.2 s), is two windows, 40 ms: the safe side. Tested with synthetic
  loudness; not yet tried in a call, where the `catch-up` part of the
  turn's timing line measures the wait. The opening rule and the late
  words were changed after a review the same day (next entry).
- **2026-12-11. The voice gate opens on loud time within a span, and a
  turn's late words join it rather than end it or start one.** A review of
  the entry above found the run rule kept out the words it was for: speech
  is onset, closure, vowel and decay, and against envelopes shaped so,
  over the voice the 0.2 s run opened for "no" and "wait" at -22 dBFS only
  and almost never for "stop", so barge-in waited for the words. It now
  opens on 0.1 s of loud windows within 0.16 s (over the voice 0.12 s
  within 0.24 s) with 0.06 s of them unbroken, which typing a key every
  80 ms has the loud time for but never the unbroken core; the 0.25 s
  close is unchanged. Every guess after a close re-timed the pause from
  it, since a guess starts where its stretch began, before the close, so
  someone trailing off under the threshold was cut off while still
  talking: a guess's new words now re-time only within 0.5 s of the close
  (a final says by its own time), and otherwise start the pause again. Not
  cutting someone off was put first. The cost, as first written here "up
  to half a second", is more: the close is already 0.25 s after the last
  sound, so words in a guess more than about 0.75 s after the last word
  restart the pause, and the turn ends later by the time from the close to
  that guess, half a second at least and often a second (corrected the same
  day, below). Words of a turn handed on that come
  within a second of it join it and it goes again whole, taking back a
  reply still being thought of, rather than the mind getting the last word
  as a turn. A stretch is taken as over at a result after where it was
  finalized, so a "yes" heard first as a final isn't stripped as the old
  turn's words, and a late final replaces the guess that stood for it
  rather than doubling it. A finalize still out no longer ends the waiting
  for later turns; they wait for it, as long and no longer. Tested on
  envelopes and result sequences; not yet tried in a call.

- **2026-12-11. The voice gate judges a window by its quieter half, and a
  finalize that never returns costs one turn.** A second review of the
  entry above. Fast typing as a microphone hears it (key-down and key-up
  clicks, rolled keys, bursts at 6 to 10 a second) opened the gate in
  about two runs of three at -20 dBFS: a click made its whole 20 ms
  window loud, and a few in a row made the 0.06 s core. A longer core
  alone (0.1 s) still let about one run in five through. A window is now
  as loud as the quieter of its 10 ms halves, which a voice fills and a
  click seldom does, with a 0.08 s core: 2 of 7,200 synthetic runs opened
  it, and the six short words still open, over the voice the same or
  sooner (0.1 s of loud time there, not 0.12), in silence up to a window
  later. Windows keep their loudness rather than a verdict, judged against
  the stricter threshold of their moment and now. A restart of the pause
  keeps the close, so a revision re-times instead of restarting again and
  the turn still waits for recognition. A finalize older than the 1 s
  limit, or one a turn waited behind to its limit, is taken as lost and
  its late return ignored; one that never returned used to cost every
  later turn the full second. The finalize's grace now always runs, as it
  can publish a final for a stretch that had no guess. A guess back at a
  finalized stretch's start with only new words in it ends that stretch
  (it had replaced the old words, and after a hand-on lost the user's
  first ones); one that begins with the stretch's first word is held
  until its final says, a word shown late rather than lost or doubled.
  Tested on synthetic envelopes, synthetic typing and result sequences;
  not yet tried in a call.

- **2026-12-11. A voice call starts its reply before the pause has
  confirmed the turn, and plays it only if it does.** A plain turn spent
  about 1.1 s from the user stopping to the mind being sent it (the gate's
  close, the 0.7 s pause, recognition catching up), and then 0.85 to 1.05
  s more to the first audio. The reply is now started once the words look
  whole and held until the turn ends with the same words; otherwise it is
  thrown away and the turn sent as it ends, with a note that the reply
  before was never heard. Starting at the gate's close was turned down:
  the turn's last word often comes after it (a stretch's final about 0.5 s
  after its last word in the first call), so it waits for a final reaching
  the last sound, or half a second of audio. Expected: the first sound
  about 0.6 s sooner on a plain turn, 0.3 s when it waited for the half
  second. It doesn't start while the mind has a turn running or queued,
  the warm-up included, as a queued turn can't be stopped reliably and
  thrown away would cost a whole unwanted reply; so the first turn of a
  call that comes during the warm-up gains nothing. Finalizing recognition
  early was turned down too: done at every gap it cuts sentences into
  separately recognised pieces (the entry on the gate, above). The cost is
  a `claude` turn on the user's subscription and a note in the mind's
  context for every one thrown away, two at most a turn. The judgement: if
  the next calls' logs show more than about one in four thrown away
  (`speculation: thrown away` lines over `speculation: started` lines),
  turn it off (`VoiceCall.speculates`) until Smart Turn says when a turn
  is complete. Proved by tests of the rules, the speaker and the mind
  driven against a stand-in `claude`, and the note against the real one;
  not yet tried in a call, where the timing line's `gain` measures it.
- **2026-12-11. A voice call's mind stays Sonnet by default.** In the
  review's timing (three turns each, 2026-12-11) Haiku 5.5 was not quicker
  than Sonnet 5.5 to its first words, and the latency work targets the
  pause, not the model; a reply started before the pause ends (the entry
  above) makes the mind's speed matter less still. Settings still offers
  Haiku and Opus.
- **2026-12-11. A sound over the voice ducks it, and words stop it without
  the gate.** The voice paused hard at the gate's opening, so a cough cost
  a second or more of silence and every pause and resume clicked (the last
  sample before the silence 0.3 to 0.6 of full scale, measured offline).
  It now drops to a fifth at once and plays on; if the gate is still open
  half a second later it pauses as well, faded out over 30 ms; quiet with
  nothing said brings it back up, words that take the turn stop it. A duck
  alone was turned down: someone talking would have the rest of the reply
  played under them and counted as heard. The fade is the mixer's own
  (every volume change is ramped at a fixed pace, about 20 ms for the
  duck), so nothing more runs on the audio thread. What played after the
  duck is not counted as heard when the voice is stopped, but counts for
  the echo test; the reply doesn't finish while ducked, so a hang-up waits
  for the judgement as it did for a pause. Over the voice the gate needs
  -32 dBFS to keep its echo out, so a quiet "no, stop" before a send was
  heard only after it: words with the gate shut now stop the voice too,
  but only past a stricter test than the echo test (a word that stops and
  nothing the voice said, for one or two words; at most a third shared and
  no fragment of two, for more), as the gate isn't there to say they were
  the user's. The check of a sound looks again when its words can no
  longer come (a second after the gate's close) rather than at 0.8 s and
  every 0.3 s after. Proved offline with the real speaker and player code
  and speech from the synthesizer; not tried on the Mac's speakers, where
  echo lives: every stop with the gate shut is logged with its numbers.
- **2026-12-11. A voice call's tool call is its turn's by the id `claude`
  sends with it, and the ducked voice's echo is a run of what it said since
  the duck.** A tool call used to belong to the turn after the last whose
  result had been read. A speculation thrown away and the turn sent at once
  put the thrown turn's result ahead of its call, which comes over HTTP:
  with a stand-in, 100 calls in 100 were counted as the new turn's, wanted,
  and could have typed into Claude Code. `claude` sends the call's
  `tool_use` id in the MCP request (`_meta["claudecode/toolUseId"]`), the
  same as the block's in its stream, so a call now belongs to the turn
  whose stream had that block, and all were refused. Counting with the
  stream's turn alone, suggested in review, was not enough: the next
  turn's first event was read before the call came every time. While
  ducked, the any-word echo test dropped a short answer that repeated words
  of the question ("the build"); counting ducked as quiet would lower the
  gate under a voice still playing, and the tail test misses an echo of a
  voice that plays on. Words that begin with the sound that ducked it are
  now echo only as a run of the words played since, in order. What played
  ducked or paused is never counted as heard, a pause's or duck's stretch
  each, and words that finished playing in one are over only at the
  resume, so a send keeps its cancel window. A stop word counts as said by
  the voice for its forms and sound-alikes ("now" for "no", "whole" for
  "hold"). A pending note that the turn goes on becomes the withdrawn note
  when the turn is dropped; a withdrawn message's own note goes again.
  None of it tried in a call.
- **2026-12-11. A voice call can be recorded, by hand, for one call, and
  the recording is removed after 30 days.** The turn rules and Smart Turn
  can only be judged on real turns, so Debug builds have Record This Call
  in the call's menu: off at every call's start and never stored, a red dot
  on the card and "Recording this call" in its label for as long as it
  lasts. It records the audio speech recognition is fed (the microphone
  after echo cancellation, at the analyzer's rate) and a file of events
  beside it with no words in it, under the data folder in
  `voice-recordings/`, and sends nothing anywhere. A recording is removed
  once 30 days have passed since it was last written, swept at the start of
  every call; only the files a recording is made of, so a marks file the
  owner wrote beside one stays. Removed, not moved to the Trash, as a note's
  pictures are (the 2026-11-25 entry): Wortel made them for itself, they
  hold the user's voice and whatever the room held, and a Trash keeping
  that after Wortel let it go helps nobody. This is the one removal outside
  the cache that the rule "Trash rather than `rm`" leaves out (`AGENTS.md`).
  30 days is long enough to record a set of turns and judge a rule against
  them, and short enough that nothing of a call lies about for long; one to
  keep is copied out. A launch-wide switch was not chosen: each call is
  recorded only when asked for, and the next starts unrecorded.
- **2026-12-12. A voice call builds a new engine when the device changes,
  and says the cut sentence again.** Connecting AirPods mid-call stopped
  the microphone: AVAudioEngine posted its configuration change and nothing
  listened. A new engine, built by the steps of the call's start, rather
  than the old one reconnected: voice processing is only set up on a
  stopped engine and its formats are read fresh, and the start's path is
  the one proven on every call. Rebuilt 0.5 s after the last notification,
  done when the new microphone is heard, one more try 1.5 s after a
  failure, and the call ends after two (or 10 s of a device that never
  settles), with the reason on the card. The player keeps its fixed 48 kHz
  so frame counts mean the same on any device. The piece cut is made again
  from its start, a short repeat rather than a hole, and counts as unheard
  until it plays again; keeping its buffers to replay was the other way,
  and needed a second bookkeeping for the piece half made. Stopping an
  engine calls back every scheduled buffer as played (measured), so those
  callbacks are ignored. The listener feeds the analyzer silence for the
  gap, so its session and the audio's time carry on. Proved offline only;
  the owner's device checks are in `macos/docs/voice-call-plan.md`.
- **2026-12-12. After a device change, a voice call listens again at once
  and speaks again only once the device has been quiet 2.5 s.** In the
  first call AirPods posted the change at 0, 0.115, 2.004 and 4.202 s; with
  the voice back as soon as the microphone was, that would have been three
  switches, the sentence cut and said again each time. Hearing the user
  sooner costs nothing, so listening doesn't wait; the voice does, and a
  change soon after a rebuild gets 1 s before the next engine rather than
  0.5 s. A turn's end waits for the microphone and its pause starts again
  then. The cost: a wired plug-in's voice comes back about 3 s after the
  change rather than about 0.7 s. The call ends after 10 s with no
  working microphone, not 10 s after the first change, as a link that
  flaps every 2 s is never quiet for 2.5 s; a switch whose microphone
  keeps coming back carries on at 30 s. Review findings, not yet tried
  on a device.
- **2026-12-12. A voice call's backchannel is up to three listening words,
  and its wake phrase must open the turn.** "Got it", "I see", "okay okay"
  and "ja ja" stopped the voice; a backchannel is now up to three words,
  each from an English and Dutch list or one of its phrases. A wake phrase
  anywhere in a turn woke the call ("I told Claude to wake up the
  server"), and "hey cloud" didn't: the phrase must now open the turn,
  after at most two sounds like "uh", and the name's usual mishearings
  count. A false wake costs an "I'm here"; a missed one, a user talking to
  nobody. Loosened after a review the same day (the name alone anywhere
  a sentence or stretch began), it woke on "Claude's done", "Claude Code
  is slow" and "Cloud storage...", and a call woken by mistake listens to
  the room and may act; a second review the same day settled on the
  cautious side. A greeting and the name, or a wake phrase, wake it at
  the start of the turn, of a later sentence or of a later stretch, after
  "yeah", "hmm", "ja" and the like; the name alone only opening the turn,
  with nothing, a wake phrase, a comma or a pause after it; "Claude Code"
  never; only on a final, and not on the sleep line's echo. "Claude
  what's the status" in one breath stays asleep: a phrase said again is
  the cheaper miss. A backchannel over the reply is sent once the reply
  ends only if the piece playing as the user's sound began asked
  something and was the reply's last: "yes" to the closing question is
  an answer, an "mm-hm" over the statement before it is a nod (a rule
  that also sent a nod when the reply ended within a second, and read
  the piece late, sent it as "yes"). The user's words
  over the voice show on the card only once they
  take the turn. The prompt gains `docs/voice.md`'s plain tone and "ask,
  don't guess" at words it couldn't make out; "say nothing to speech not
  meant for you" was left out, as the one empty reply read back was
  stray tool-call markup, which would have been spoken.
- **2026-12-12. A voice call's acting tool call without an id runs only
  if the wanted turn streamed the same call.** Without `claude`'s
  `tool_use` id, a withdrawn turn's call could take a block the next turn
  had started and type into Claude Code. An acting call now needs a
  complete block of the wanted turn with the same tool and input, or it is
  refused; reading calls keep the looser match. The worst left is a
  withdrawn call that asks for exactly what the next turn asks, which runs
  once, as wanted; since a review the same day the other of the two is
  given its answer rather than a refusal, and a call whose id was already
  answered gets that answer again without acting.
- **2026-12-12. A voice call has Smart Turn, converted to Core ML by us, in
  Debug builds only, and it only watches.** The pause rule can't tell a
  finished sentence from a pause mid-thought except by its last words.
  Smart Turn v3.2 (Daily's, for Pipecat, BSD-2-Clause, 23 languages with
  Dutch among them) hears it from the sound: a Whisper Tiny encoder and a
  small classifier, 8 s of 16 kHz in, a probability out. Core ML rather
  than the ONNX file it ships as: no runtime to add (onnxruntime would be
  the app's first large dependency for one model), and it can use the
  Neural Engine. Our own conversion, as nobody publishes one for it: the
  model rebuilt in PyTorch from the unquantised ONNX weights at a pinned
  revision, the log-mel front end inside it so Swift hands it raw samples,
  the front end in fp32 and the encoder in fp16, the weights palettised to
  8 bits, 9 MB (`macos/scripts/smart-turn/README.md` has the hashes and
  the checks: within 0.046 of the original on 22 test clips, none on the
  other side of 0.5). The int8 ONNX was not the source: it is up to 0.69
  away from the full model on the same clips. In the Debug app only, as
  the call is: `project.yml` leaves it out of the Release configuration,
  so a release doesn't grow by 9 MB for a feature it doesn't have. It
  watches first: it is asked at each pause and its policy (complete: end
  0.25 s after the close, never under 0.5 s; not complete: wait up to 3 s)
  is logged beside what the word rule did, cut-offs and time saved or
  cost, while every turn ends exactly as before. On synthetic speech it
  took sentences cut off mid-clause with a falling tone for finished (0.82
  to 0.99), and its job is exactly those pauses, so it decides only once
  the owner's recorded turns, Dutch and English, say it cuts off less and
  keeps the user waiting less. A speech detector (Silero VAD) in place of
  the loudness gate was planned with it and is not built: the gate's close
  asks the model well enough to judge it.

- **2026-12-12. A report that comes while a voice call says goodbye to
  call back rings after the call has ended.** It went into the call, which
  hung up before telling it, and it was lost (found in review). Ringing
  after is the callback the user asked for; keeping the call open for it
  would have broken the goodbye. Talking over the goodbye keeps the call,
  and the report is told in it instead.
- **2026-12-12. A short "okay" after the voice asked something is an
  answer, and the note after a withdrawn message says the next one is
  new.** In the owner's fifth call "okay" after a question was answered
  with silence, and the user's next words were read as withdrawn: the
  note in front of them said "don't act on it". The silence rule now
  names when a short word is an answer (after a question, an offer, a
  wait for a go-ahead, a reply cut off), and the withdrawn note ends
  "What follows here is new and stands on its own: answer it."
- **2026-12-12. The word rule knows English modals and the other words a
  sentence can't end on**, whatever the punctuation recognition adds, so
  "...we could." is held like "...we could,". Measured first on the
  day's six recordings: 2 turn ends newly called unfinished out of 77,
  both really unfinished. Dutch modals stay out, as Dutch sentences end
  on them.
- **2026-12-12. A voice call holds a turn only on a word a sentence can't
  stop on, not on "so".** In the owner's call at 21:22 every hold that
  was wrong ended on a hand-over or a word finished sentences end on ("I
  guess so", "where it comes from", "by that?"), and Smart Turn called
  each incomplete, so the owner had to prod it or it ran its 12 s. Such
  a turn now waits the long pause, 1.5 s, and is never held; articles,
  "to", modals, "I", "we" and the like still hold for 12 s. Replayed over
  the day's eight recordings: 18 holds to 12, the mid-sentence ones kept,
  two the owner went on from after "this." and "So" lost. A lower Smart
  Turn bar and a shorter hold on weak evidence were rejected: the model
  called every one of these endings incomplete, and the 9.7 s pause the
  hold exists for would be cut.
- **2026-12-12. A voice call reads Codex's and Pi's own files as it reads
  Claude Code's.** Their whole last answer, their progress while working
  and their conversation come from Codex's rollout and Pi's session file,
  found the way a finished turn's answer is and read as a tail off main.
  Any other agent's progress and words are said to be unreadable, never
  guessed.
- **2026-12-12. A voice call names the session's agent, whichever it is.**
  The mind's state note, updates and tool answers say "Codex", "Pi" or
  "Claude Code" (`WelcomeModel.displayName`), read afresh each time, and
  the prompt and tools say "the agent", since the agent can change during
  a call. The tools are renamed `ask_agent`, `check_agent`,
  `draft_for_agent` and `read_agent_session`. An agent that doesn't report
  its state reads as not known, never idle.
- **2026-12-12. A voice call reads a turn's end from Claude Code's
  transcript when its status still says `working`.** At turn ends that
  left a background agent running, Claude Code reported its root
  `working`, not `done` (21:20, 22:08, and 22:11 with no relaunch), so
  `check_claude_code` said it was still working on an answer already
  given. Its `turn_duration` line, with `pendingBackgroundAgentCount`,
  now counts as the answer. How status is restored after a relaunch is
  unchanged: nothing was lost there.
- **2026-12-12. Nothing a voice call's reply writes after `stay_quiet` is
  said.** The tool's description and answer said to write nothing more,
  and in the owner's call at 21:38 the mind wrote a line 3.5 s after it
  anyway, which the voice spoke. The call now drops the rest of that
  reply's text, and the tool's answer says the reply ends there.
- **2026-12-12. Nothing said while a voice call is muted or asleep is
  ever heard.** In the owner's fifth call a sentence said muted was sent
  to the mind when the card unmuted: recognition runs on for the wake
  phrase, and the turn open at the unmute went on as the user's. The
  listener now forgets what it has heard at a mute, a sleep, an unmute or
  wake from the card and a wake by an update, and drops every later
  result whose audio began before that moment. A mute mid-sentence drops
  that sentence too ("not for you"), and a stretch the user talks on
  into across an unmute is dropped until recognition ends it: losing a
  few words after an unmute was chosen over letting any muted word
  through.
- **2026-12-12. After the owner's third and fourth calls, a voice call
  keeps its replies to a sentence or two and may answer with silence,
  breaks in on itself at a sentence's end for a session update, holds an
  unfinished turn 12 s with a way out, and only watches the user's
  level.** From those calls' logs and recordings:
  - Replies cut into had a median of 130 to 260 characters before the
    cut, and the owner found the voice wanted the last word. The prompt
    asks for one sentence, two at most, no recap, no closing offer, and
    no question at the end unless the user's choice is needed. Silence
    is a tool (`stay_quiet`), not an empty reply, so the log can tell a
    chosen silence (`outcome=silent`) from one that went wrong. A rule
    in the listener that drops "okay" after a reply was not built: the
    mind's silence sounds the same, and it would drop a "yes" to an
    offer made without a question mark.
  - A session update waited for the whole reply. With more than 2 s
    left it now stops the reply at a sentence's end, 0.12 s before the
    piece's last frame, inside the 0.2 s of quiet the voice leaves after
    each sentence (measured), and the mind is told it wasn't the user who
    interrupted. Only once the mind has finished the reply, so no tool's
    cancel window is open, and never while the user is talking, a turn
    is open, the voice is ducked or paused, or the call is muted.
  - The 6 s hold passed the owner's own test but held two finished turns
    whose replies then took about 8 s. It is 12 s now, because the owner
    pauses longer when thinking, with the card saying it waits ("Waiting
    for you to go on") and two ways out that send the turn at once
    without the trailed-off note: a click on that line, or "that's it",
    "that's all", "dat is het", "dat was het", "dat is alles" as the
    whole of what follows (taken off the turn).
  - The user's level kept one faint sound out in three calls; it needs
    three turns a call, was tuned on one recording with 1 to 4 dB to
    spare, and the mute button now covers talking to the room. It
    watches only (`gateKnowsTheUser` false): the gate and the words are
    as before it, and its lines say what it would have kept out. On
    again when calls with another voice nearby show those lines only on
    that voice.
  - Noise that stopped the voice was measured and no rule was built: two
    wordless stops in 47, the real ones begin the same way (39 on a
    one-word guess, 13 of those with the next word about a second later),
    and every rule tried that left the two alone held a real stop back
    by about a second.
- **2026-12-12. After the owner's second recorded call, a voice call
  holds an unfinished turn 6 s, keeps Smart Turn's answer through a
  restarted pause, never sends fillers alone, tells the mind when the
  user trailed off, and learns how loud the user is to keep another
  voice in the room out.** From that call's log and recording:
  - The owner tried the hold on purpose. Held 3 s, the second try went on
    0.4 s too late and its reply was taken back; the hold is now 6 s
    (only the hold: the policy's own 3 s, in the watching lines, stays).
    Words come more than half a second after the close restart the
    pause, and that dropped the model's answer, so the last two turns
    (a filler alone, four words ending in a filler) couldn't be held. The
    gate hasn't opened since the close, so the sound judged is the same:
    the answer stands, and an unasked close is asked after a restart.
  - A filler alone went to the mind as a turn. Fillers alone now wait 6 s
    for the words after them and are dropped if none come (or, if they
    stopped the voice, the mind is told the user trailed off, so the call
    doesn't fall silent). Over a reply they stay backchannels.
  - A hold that runs out on unfinished words is sent with "(They trailed
    off mid-sentence.)", and the prompt asks for one short prompt to go
    on, no guess at the rest.
  - Someone else talking in the room opened the gate and their words went
    into the owner's turn. `VoiceListener.gateKnowsTheUser`: the user's
    level is the median of the last five sent turns' 90th-percentile
    window (the median of a turn's windows wandered 17 dB for one
    speaker), known after three, forgotten on a device change, memory
    only. A sound must then reach that less 17 dB to open the gate
    (never above -30, never below -42, over the voice never below -32);
    the gate still closes on the fixed level. Words with the gate shut
    and the voice quiet whose sound (from half a second before their
    range to a quarter after) wouldn't have opened it are dropped, by the gate's own test
    rather than their loudest window, unless they ask to stop or the
    call is asleep. The margin came from replaying both
    recordings: 13 or 14 dB kept every one of the owner's turns and kept
    the other voice out with the user at -20, but 1 dB wide on each
    side: at the gate's measure, the loudest 0.1 s, the other voice
    reached -33 dBFS and the owner's softest openings -32, though in
    RMS they are 15 dB apart. Shutting the user out is the worse
    mistake, so it is 17: the owner's turns have 4 dB, the other
    voice's words in a turn are still dropped, and its loudest stretch
    opens the gate again (a turn of no words in the call). In a full replay
    whose level read -22 the other voice got in. The automatic gain
    control was left alone: it didn't drift through either call.
- **2026-12-12. After the owner's first real calls, a voice call wakes by
  where the words' sound began, takes a misheard name after a greeting,
  keeps recording asleep, stops on a gate-shut guess only when it asks,
  never answers with no words, and lets Smart Turn hold one kind of
  turn.** Each from that morning's log:
  - The owner's "hey Claude" 3 s after the sleep line was taken for the
    line's echo, twice, because the echo window went by the clock (5 s
    after the sleep). Its sound began 1.2 s after the voice went quiet.
    Words are the line's echo now only if their own start is while the
    voice played or within 0.24 s of its going quiet: the echo rule's own
    tail (`voiceTailGrace`) and its slack for recognition's start
    (`openingMargin`). Later is the user, whatever the words.
  - A misheard "hey Claude" left it asleep. After a greeting (with what
    recognition makes of "hey": hay, hei, he, eh, a, ay) any word that
    sounds like the name wakes it: c, k or g, l, one of its vowels, one of
    its endings, as a rule rather than a list, which missed the next
    mishearing each time. "Glad" fits and is left out. The name alone
    stays as strict as it was. The cost is a rare ordinary phrase that
    fits ("a cloud of...", "he glowed" opening a turn).
  - A recording ended at sleep, so the failed wakes weren't in it. It
    now runs until the call ends or the owner unticks it, with `sleep`,
    `wake` and the shape of each ignored turn in its events.
  - A guess of two words with the gate shut stopped a reply, and its
    final had none (someone else in the room, most likely). A guess now
    stops the voice with the gate shut only if it holds a word that asks
    (stop, wait, no, hold on, hang on, the name, wacht, nee, ho); any
    other waits for its final or the gate. A quiet "no, stop" still stops
    at once.
  - Turns of no words (recognition's "." alone) were kept as nods over a
    reply, which could have been sent as answers, and one after a cut-in
    went to the mind as ".", and it guessed. A turn of no words is never
    a nod or an answer; after a cut-in the mind is told plainly that no
    words were made out, so it asks.
  - Smart Turn heard real pauses mid-sentence as unfinished, and also
    finished sentences (p 0.019, 0.236; 0.047 on a replay of a pause the
    call had at 0.754). Deciding on its "incomplete" alone would have cost
    those turns 2.3 s of silence, so `smartTurnActs` stays off. Only where
    the words also sound unfinished does its "incomplete" hold the turn
    for its 3 s (`smartTurnHolds`): one turn end of that morning's 47.
  - The gate's levels are to be chosen from calls: each turn's loudness,
    the loudness around gate-shut words, the input's gain control,
    microphone mode and kind of device (never its name) are logged and
    in a recording's events. Nothing is changed on them yet.

- **2026-07-08. The window paints the background; the terminal is transparent
  with no blur.** Blur costs the compositor every frame (`1206fcc`). Since
  2026-11-19 the terminal is opaque and draws the page itself, in the page's
  own colour, so the contrast floor can measure against it (below). Still no
  blur.
- **2026-07-14. The shell is AppKit split panes hosting SwiftUI.** It went
  AppKit, then SwiftUI `NavigationSplitView`, then back. A SwiftUI inspector is
  a fixed thickness and resizes the window instead of its siblings (`2cc5b81`).
  **Until 2026-11-26** there were three such panes. Since the splits (released in
  2026.50.1) the split view holds two, the sidebar and
  everything else,
  and what is beside the sidebar is one flat view of splits (the first
  entry of this section). Still AppKit, still hosting SwiftUI.
- **2026-07-08. ⌘A clears the input line; Select All is ⇧⌘A.** It flips to ⌘A
  only while a text field or web view has the keyboard (`338b28c`, `abc2146`).
- **2026-07-10. `mouse-hide-while-typing = false`.** It hid the pointer across
  the whole app, not only over the terminal (`8c89a2f`).
- **2026-08-10. A multi-line paste is not confirmed.** Pasting an agent's
  output back is the central gesture here (`fed9ce4`).
- **2026-09-04. The global hotkey is a Carbon hot key, hardcoded.** An event
  monitor would need the Accessibility permission, which a zero-config terminal
  should never ask for (`84fe389`).
- **2026-09-29. Tried and dropped: search in the terminal's scrollback.** Added
  and removed the same day. Agents run in the alternate screen, so it saw one
  screen (`39cc6fa`, `07b4af6`).
- **2026-11-20. A terminal out of sight gives back its surface after a minute,
  whatever its program is doing, and comes back exactly.** The keeper keeps
  the terminal, so the surface (about 70 MB) holds nothing that can be lost:
  shown again, it asks the keeper for a snapshot down its channel and goes on
  from it, 30 to 45 ms. Meanwhile the channel is still read, for the
  program's status and for what the surface would have raised (titles, the
  working directory, progress, a command ending), and a window resize still
  reaches it through the keeper. Memory pressure drops every hidden one at
  once, as before.
- **2026-11-17. A terminal out of sight for ten minutes hibernates.** Every
  **Replaced 2026-11-20:** the keeper keeps every terminal, so a surface out of sight
  goes after a minute and comes back from a snapshot; see "The keeper keeps each
  session's terminal" under Keeper. Kept here for what was measured.
  hidden terminal kept its frames and scrollback, about 70 MB a session, so the
  app's memory grew with the number of sessions. Now the surface is freed (on
  a macOS memory warning, every hidden one at once) and the shell keeps
  running; the app keeps reading its pty, so the keeper is never involved. The
  screen is saved with libghostty's `write_screen_file:copy,vt` and written
  into a new terminal when shown, followed by what came meanwhile.
  `SignalScanner` reads titles, OSC 9;4, notifications, bells and OSC 133;D off
  the output while there is no terminal, so the dots keep working. Nothing
  answers a program's terminal queries meanwhile, so a running agent keeps
  its terminal unless it has been watched through a hibernation (only
  Claude Code so far). Waking takes 10 to 30 ms, and the switch waits for it
  (half a second at most), so "a switch in one frame" now holds for sessions
  seen in the last ten minutes. A
  hibernated terminal's coloured scrollback keeps the theme it was saved in.
  Side terminals don't hibernate. Measured on a test copy: 252 to 128 MB with
  seven of eight terminals hibernated. A terminal made at launch and not yet
  shown (every session gets one, for its dots and resume) hibernates after a
  minute instead, so a relaunch doesn't hold every session's frames for ten.
- **2026-09-29. A terminal resizes once per pane animation and never while
  hidden.** Every resize re-wraps the screen and sends SIGWINCH to the agent
  (`2dfae43`, `c20f403`). **Since 2026-11-20 a hidden one follows a window
  resize, once:** see "A terminal out of sight follows its window". **Until
  2026-11-26** the side column and the strip were panes that AppKit
  animated. Since the splits (released in 2026.50.1) they are
  splits of one tree, and
  the tree slides them itself when ⌥⌘B or ⌘J opens one, with resizes held
  until it lands (the first entry of this section; putting one away is
  closing its tabs since that afternoon, and cuts). The rule
  is the same: one resize, when it lands.
- **2026-11-18. A session switch lays out the column and strip before it shows
  the terminal.** SwiftUI showed the terminal first, in the previous session's
  layout, and the column followed 10 to 85 ms later: the terminal was drawn
  too small, then grew, sometimes resized twice. Now the switch runs in the
  same turn as the selection, with resizes held, and the terminal is shown
  once at its final size. Measured with the old and new paths alternating on
  the same clicks: unchanged when the column stays put; when it opens or
  closes, the first frame comes with the column (60 to 110 ms) instead of a
  wrong frame first. Opening or closing the column itself is that cost.
  **Since 2026-11-26** (the splits, released in 2026.50.1) the
  column and the strip are leaves of one tree, and what the switch lays out first is that
  tree's frames (`MainAreaController.applyNow`). The rule is the same. The
  timings above are from before and were not taken again.
- **2026-11-18. A terminal checks its size against its view whenever things
  settle.** Seen three times in a day: the terminal drawn at an old size and
  pinned top left, so either cut off by the side column (too wide) or sitting
  in a corner of its page (too narrow, once at the 45 by 15 a terminal has
  before it is told anything, for twelve minutes after a relaunch). A size
  reaches a terminal when its view is resized, and is put off while a pane
  animates or the view is hidden, to be applied by whatever ends that. Each
  hand-off can drop one, and a dropped size stayed dropped until the window
  was resized. So the terminal now remembers what it was last told
  (`toldSize`) and compares it with its view (`reconcileSize`) after a hold
  is released, after it is shown, woken or joins a window, and when its area
  is laid out, and once more 0.3 s after things settle (one check for
  however many of those come together). A stretch of holding that lasts two
  seconds is let go, whatever holds and releases happened inside it. **Which hand-off drops the size is
  not known**: it was not reproduced in a test copy (three relaunches, right
  size each time). Every catch is logged in the `layout` category with what
  it found, so the next one names its cause; this entry should be replaced by
  that fix. **2026-11-19:** the too-wide case was not a dropped size at all,
  which is why this net never caught it: the terminal's view was that wide,
  left there by SwiftUI, and was told exactly its size. See the entry on the
  terminal's pane. The too-narrow case was the placeholder grid, also above.
- **2026-11-19. A new terminal starts at the size a session's terminal last
  **Partly replaced 2026-11-20:** the placeholder rule stands; the forced repaint
  (one column narrow and back) is gone, as a relaunched terminal is no longer empty.
  had on screen, and its pty ignores it until it is told one.** Agents in
  sessions not looked at since a relaunch printed everything 45 columns wide,
  in a full-width page, for good (an agent wraps its own output, so nothing
  reflows it). Measured: eight of twelve Claude Code ptys at 15x45. A surface
  reports libghostty's placeholder grid (45 by 15) as soon as it exists, the
  pty passed it on, and a hidden terminal is never resized, so the agent
  worked at that width until shown. Reproduced in a test copy: after a
  relaunch the two sessions not on screen were sent 15x45. Now
  `PtyHost.ignoreSizesUntilTold` drops a new surface's reports until
  `setSurfaceSize`, and a surface made or woken out of sight is told the last
  size a session's terminal was shown at (kept in defaults,
  `terminal.lastShownSize`; since the same evening that session's own, see
  "A terminal made out of sight is told its own session's size"). Same test after: every pty kept 34x102, and no
  program was ever told 15x45. It may also be the "too narrow" case above.
  **The placeholder was also what repainted a relaunched terminal**, which
  starts empty: 45 then the real width was a change of width, and Claude Code
  answers one by printing its whole conversation again. (Measured again on
  2026-11-19 with 2.1.329's inline renderer under a pty harness: a width
  change of one column redraws the visible screen, not the conversation.
  Enough to repaint an empty terminal, not to recolour scrollback.) Without it the first
  builds left idle agents blank (in the running app, and 4 of 6 in a copy).
  So a relaunched or woken terminal's first size is a forced repaint
  (`PtyHost.resize`): one column narrower, and the true width back once the
  program has been quiet for 0.3 s. A brand-new session is not asked; it has
  nothing to repaint. Side terminals are told no first size: their page is
  the column's. Back to back the two reached a program as
  one SIGWINCH at the old size; back after a fixed 150 ms, or at the first
  output, they cut a reprint short and left only the coloured words on
  screen. Verified in a copy: seven idle Claude Codes, six out of sight, came
  back after a relaunch with the same text at the same width, and the one on
  screen was screenshotted correct.
- **2026-11-19. The terminal's pane is AppKit, and SwiftUI draws only what
  stands in front of it.** The pane was a SwiftUI view with the terminals'
  host inside it as a representable, so SwiftUI decided where the host was.
  On a session switch that brought the side column back, SwiftUI took the
  pane's new width and did not move the host: it applied that placement at
  the next change of size and not before. Until then the terminal was as
  wide as the page without the column, ran under the column and was cut off
  by it, and its program wrapped for a width nobody could see. Seen on
  2026-11-18 (the entry on a terminal checking its size) and in a recording
  on 2026-11-19. Made to happen on demand with `macos/scripts/try-switch.sh`
  (a Debug build switching sessions itself at six paces and writing down
  where the terminal is): 61 of 72 returns ended under the column by its
  full 440 points, with libghostty's frame rule or ours, so not that. The
  split view and the hosting view were right every time; only the host
  inside was a layout behind. Laying the hosting view out again did not
  flush it, a change of its size by one point did. Now
  `TerminalPaneController` holds the host and sizes it by its autoresizing
  mask, and the pages that can stand in for a terminal (no sessions, a
  worktree being made, the attention ring) are a SwiftUI view on top that
  takes clicks only while a page is up. Same script: 0 of 72, the terminal
  in the same place to the point (221,0 438x660 with the column, 879x660
  without), and the keyboard on it after a relaunch. What it saves a step
  of a resize was only measured from a window that was partly covered, so
  it is not given. **The side column followed the same day**
  (`SideColumnController`, built as the strip's `BottomPaneController`
  already was): its terminals were the last ones a SwiftUI view placed. It
  was never caught a layout behind (`try-switch.sh --side`, 0 of 72 before
  and after, with the divider moving on the switch as well), so this is the
  rule being kept, not a fault being fixed. The first try at it took every
  pane to no height: the page's hosting view was pinned to the column, and
  with a terminal in front the page is empty and asked for none. A hosting
  view that fills a pane takes `sizingOptions = []`.
- **2026-11-19. A height kept in defaults is not `@AppStorage`.** With the
  side column open, a plain window resize cost 8.4 ms a step against 4.7
  with it shut, and about 110 steps in 240 ran over the 8.3 ms a frame
  lasts, though the column's width was not changing (counted: 0 of 480
  steps). Logging who asked the column's hosting view for layout named it:
  `UserDefaultObserver.noteChange`, 57 times in a round. A view with an
  `@AppStorage` property is told about every write to defaults, whatever the
  key, and starts a transaction for each; AppKit writes to defaults at
  every step of a resize (the window's frame and the split view's dividers
  are both autosaved); and the source-control panel kept its list's height
  that way. So the panel was laid out at every step for a value nobody was
  changing. The two heights (the changes list, the history list) are now a
  `StoredHeight`: one observable object each, written to defaults when
  dragged. Same benchmark, old and new frame rule turn about, the window on
  screen: 8.4 to 5.2 ms a step with the column open, and the divider 7.5 to
  5.3. **Tried and dropped on the way, each measured:** `safeAreaRegions =
  []` on the panes' hosting views (their insets are 0 on all sides, so it
  cannot move anything, and it changes nothing: 7.4 and 8.0 against 7.5 and
  7.9); setting the column's maximum width only when it would bite instead
  of at every step (8.4 to 9.7 against 8.4 to 9.3).
- **2026-11-19. A benchmark's window is on screen, or it is not a
  measurement.** A window that is covered is cheaper: SwiftUI lays nothing
  out for one nobody can see. The same build read 5.5 ms a step with the
  copy's window behind another and 8 ms with it in front, minutes apart, and
  most of a day's figures for this work had been taken from a copy behind
  the windows of whoever was working: a change that did nothing looked like
  3.5 ms a step, and went as far as a commit. `ResizeBench` now floats the
  copy's window over everything, on every Space, for the seconds a round
  takes, counts the steps it was on screen for, and a round seen for fewer
  than all of them prints "NOT A MEASUREMENT". Every figure in the entries
  around this one is from a window on screen; where one is not, it says.
- **2026-11-19. A woken terminal is written into only once it has its
  **Replaced 2026-11-20:** nothing is written back into a woken terminal; it is
  restored from the keeper's snapshot (still waiting for its size first).
  size.** A new surface is 45 columns by 15 rows, libghostty's own, whatever
  it is told as it is made: libghostty gathers resizes for 25 ms and takes
  the size on its IO thread, while what the host writes is parsed at once.
  A wake wrote the saved screen and what had been missed about 6 ms after
  making the surface, so into 45 columns. A saved screen survives that (its
  lines re-wrap when the size lands), which is why this passed every check
  that read a woken screen back. What a program wrote meanwhile does not:
  an agent draws in place, and at 45 columns a line of 78 is two rows, so
  "up three and clear" clears a line and a half. Found by
  `macos/scripts/try-hibernate-screen.sh`, a stand-in agent whose screen is
  compared with what it drew: woken as it began to write, with nothing lost
  (422 + 3167 bytes), it had 3 lines of 120 missing and 18 left over, its
  status line cut at exactly column 45. That is the picture of the session
  seen mid-turn on 2026-11-19, more than the 512 KB below: its second wake
  that day replayed 17 KB, well inside what is kept. Now the wake asks the
  terminal itself for its grid (the cursor sent to the far corner, read
  back with `ghostty_surface_ime_point`; `ghostty_surface_size` only knows
  what was told) every millisecond and writes nothing until it is the grid
  it was told, a quarter of a second at the most
  (`SurfaceView.waitForGrid`). Same script after: every line, once, in
  order, and "its size after 26.6 ms" in the log. The cost is those 26 ms
  on every wake, on that session's queue only. **And a woken terminal's
  program is no longer made to repaint.** It was asked to, like a relaunched
  one, by going one column narrow and back, on the belief that a snapshot
  lacks what had scrolled off; it holds all of it (a shell's `seq 1 300`
  read back whole after a wake, 303 lines for 303). The repaint cost a
  moment at the wrong width and had Claude Code clear the terminal and print
  its conversation again over a screen that was already right. Checked with
  a real Claude Code: its pty stays 34x102 through a wake and its screen
  reads the same before and after. Only the two wakes that cannot be
  trusted are still asked, by the wake itself once it knows
  (`PtyHost.repaintNow`): one whose missed output outran what is kept, so
  its start is gone, and one whose terminal never took its size within the
  quarter second. **A relaunch's replay waits the same way since the same
  evening**: see the next entry but one.
- **2026-11-19. A terminal made out of sight is told its own session's size,
  **Partly replaced 2026-11-20:** each session's own size stands; there is no
  keeper replay to wait.
  and the keeper's replay waits for it.** After a relaunch, scrolled up, an
  agent's conversation was wrapped at 70 columns in a window of 114, and at
  the very top of the scrollback was its footer in pieces. The running app's
  log: a minute after launch every hidden terminal hibernated at 70x37. Two
  causes. One size was kept for every session, the last one shown, and that
  one had its side column open: every agent out of sight was given 70
  columns, and Claude Code answers a relaunch's repaint by printing its whole
  conversation again at the width it is given; shown later at its own width
  it redraws only the screen, so everything above stayed at 70. And the
  keeper's replay, what an agent drew while the app was gone, was written
  into the new surface before it took its size, into 45 columns, where
  drawing in place lands in pieces: the wake's fault (above), on the other
  path. Now each session's own size on screen is kept as well
  (`SurfaceView.shownSizes`, by session, in defaults, let go with the
  session), and a terminal made or woken out of sight is told its own, the
  shared one only for a session never shown; and the replay waits on the
  pty's queue until the terminal has been told a size and taken it
  (`SurfaceView.waitForToldGrid`, a quarter second at most). New test,
  `macos/scripts/try-relaunch-size.sh`: a session shown wide, another shown
  last with the column open, a stand-in agent drawing in place while the
  copy is quit. Main before: the wide one was given 49 then 50 columns, and
  the drawing came back as 361 lines for 61. After: 101 then 102, and every
  line once. **No longer true by the next morning:** a relaunched terminal
  started empty, so scrolling up stopped at the relaunch; see "Every
  terminal's screen is kept through a relaunch".
- **2026-11-20. Every terminal's screen is kept through a relaunch.** A
  **Replaced the same day, by the next build:** nothing is saved at quit; the
  keeper keeps every terminal (`SavedScreens` removed).
  relaunched terminal started empty: all it got was what the keeper buffered
  while the app was gone, then its program was made to repaint by a change of
  width. A shell's scrollback was lost at every update, and an agent's screen
  was whatever it printed again, with what it had printed before laid out as
  it was then (the same message twice, once narrow, seen the same evening).
  Now each session's own terminal writes its screen and scrollback to the
  data folder as the app quits (`SurfaceView.saveScreenForQuit`, the
  hibernation dump; for a hibernated one its snapshot and what it missed),
  after its pty stops being read, so what comes later is the keeper's. At
  the next launch the screen is written back first, at the size it was saved
  at, then the keeper's replay, and nothing is asked of the program: no
  repaint (`SavedScreens`). Used only when it can be trusted, the old way
  otherwise: the app that saved it is the last one that ran on the data
  folder (`InstanceLock.previousOwner`, read before the lock is written), the
  Mac is in the same light or dark, and the keeper's replay did not lose its
  start. A side terminal is not saved: it is told no size until it is shown.
  The files are 0600 in the data folder, taken once, and whatever is left a
  minute after launch is deleted. A woken terminal is now told the size it
  went to sleep at, for the same reason, and its view's size after.
  `macos/scripts/try-relaunch-size.sh`: a shell awake at the quit and one
  asleep each keep all their numbered lines through a relaunch (200 and 250;
  before, none), a stand-in agent's screen from before the quit is there
  with what it drew meanwhile under it, and the hidden session is not made
  to repaint. A real Claude Code: the same 21 lines before the quit and after
  the relaunch, its conversation once, its pty untouched; saved in the other
  appearance, not used, and repainted the old way. Saving five screens at
  quit took 8 ms.
  **After its review, the same day:** the save is a hibernation, not a dump
  of its own. At quit every session's terminal is put to sleep the way one
  out of sight is (`hibernateForQuit`, shown or not), and what is saved is
  that sleep: the modes it was in, its screen with palette colours kept as
  the palette's (a dump of its own wrote them as fixed colours, so restored
  text stayed in the theme of the day), and what it missed. Nothing waits on
  the main thread, which the terminals' own work needs (the 2026-10-07
  deadlock): the quit is answered later, looks every 10 ms, and gives up
  after 1.5 s on what is not done, which then comes back the old way
  (`SavedScreens.saveAll`). At launch the screen is used only at the grid it
  was saved at (a different display scale or font size makes another grid
  of the same pixels), else the old way with a repaint. Files of sessions
  still there are kept until their terminal is made; only those of sessions
  gone are deleted. `try-relaunch-size.sh` checks a palette colour is saved
  as the palette's, and that a hidden session given no size had its screen
  put back (the log says so), not just nothing. A saved grid changed by hand
  to 999 columns: refused, repainted. Saving five screens took 25 ms.
- **2026-11-20. An agent with background work still going is busy until it
  ends.** A Claude Code turn that ended while a command it started in the
  background was still running dropped the spinner, and said "finished",
  though Claude Code carries on by itself when the command ends. Claude Code
  reports each background command, monitor and remote agent as a child
  record, `working` until it ends; they were kept and ignored. Now a `done`
  said while a piece of work is unfinished (working, or blocked on a
  question) holds the turn open (`ProgramRecords.standing`, `finishHeld`),
  and it is announced finished 3 s after the last piece ends, since Claude
  Code carries on with what the command left. Chosen by the person over
  announcing the turn's end and keeping the spinner, and over a quieter mark
  of its own, knowing a monitor that runs for hours keeps the spinner on for
  hours. Narrowed after its review: only a `done` holds (Esc's `idle` does
  not), work listed after a turn was over changes nothing, a background
  agent's question does not end the turn, and sleep, a typed draft's
  protection and what a relaunch remembers go by the root alone.
  `verify-agent-status.py` has four scenarios for it: main before failed the
  first two, after passed 50 of 50. A real Claude Code 2.1.329 ending its
  turn with a 25 s command in the background stayed working until it
  replied to the result, then was finished once.
- **2026-11-21. Of Claude Code's background work, only a subagent keeps its
  turn open; a server does not.** A dev server Claude Code started in the
  background is a child record `working` for as long as it runs, so the rule
  above kept the row's spinner on for hours and no turn of that session was
  ever announced finished. A server already has its place in the running
  processes popover. Read in Claude Code 2.1.330's own code: its root
  already says `working` ("1 shell still running") for a command it waits
  on, one started since your last message that it does not read as a server
  or watcher (`vite`, `next dev`, `npm run dev`, `serve`, `uvicorn`…), and
  for a monitor, and says `done` beside a server. And its record ids name
  the kind of task: a letter and eight of `[0-9a-z]`, `a`, `r`, `t`, `w` for
  its agents, `b` for a background command. So a `working` piece of Claude
  Code's work holds the turn only when its id is an agent's
  (`ProgramRecords.holdsTurnOpen`), and the root speaks for the rest. A
  piece blocked on a question still holds, and another program's pieces are
  held as before. Chosen by the person: only subagents are busy. What it
  gives up: a server Claude Code does not read as one (`python3 -m
  http.server`, `rails s`) is still a command it says it waits on, so the
  spinner stays until your next message. Deep sleep is unchanged: an agent
  with a server running is not put to sleep, since ending it would end the
  server. `verify-agent-status.py`: three new scenarios (a server beside a
  finished turn, a question after it, a command Claude Code waits on), the
  background command ones now use agent ids, 53 of 53 pass. With `--real`,
  the real Claude Code 2.1.330 waiting on a `sleep 20` it started stayed
  working until it ended and was then finished once, and beside the
  `npm run dev` it started it was finished with the server still up. Found
  in the review: a replay put the root before the work, so a turn held by a
  subagent came back from a relaunch as finished; the work now goes first
  when it held the turn.
- **2026-11-20. A terminal out of sight follows its window, once a resize
  ends.** It kept its size while hidden, so what its agent printed after a
  window resize was laid out for a width it would never be shown at, and
  stayed so in the scrollback. The rule against it was for a storm: every
  hidden terminal took the shown one's size at every session switch. Now a
  session's own terminal that is out of sight takes the window's change of
  size, 0.4 s after the window stops changing, on top of its own size
  (`SurfaceView.followWindow`): the panes beside it keep their width, so
  that is the size it will be shown at. One SIGWINCH a window resize, none
  for a switch. `macos/scripts/try-hidden-resize.sh`: two drags of 20 steps,
  and the hidden session was given one size after each, after the drag, the
  same as the shown one. Its view keeps that size, so a change of display
  or scale passes on the followed size, not the old one. **Not covered:** a terminal made at launch and not
  shown since is not in the window and does not follow; it is told its own
  last size when it is made. **Until 2026-11-26:** "the panes beside it
  keep their width" is no longer so since the splits (released in
  2026.50.1), where sizes are shares (the first entry of this section). Adding the window's
  whole change told a terminal beside a side column a width it would not be
  shown at, so the follow now asks for the size the session's main row has
  in its own splits, in the window as it is (`SurfaceView.sizeWhenShown`),
  and adds the window's change only when nobody can say. Still once a
  window resize. `try-hidden-resize.sh` was not run again.
- **2026-11-19. An agent at work keeps its terminal.** A hibernated terminal
  **Replaced 2026-11-20:** nothing is lost by dropping a terminal now, so one
  whose agent is at work goes like any other.
  keeps what its program writes meanwhile, up to 512 KB. An agent's output
  is drawing, each piece placed from where the last ended, so with the start
  gone the rest lands on an old screen in pieces. Seen: a Claude Code
  hibernated mid-turn by a memory warning, away nine and a half minutes,
  woken with exactly 512 KB of the more it had written, its screen scattered
  words until the turn ended and the repaint of 2026-11-19 put it right. So
  a terminal whose agent is at work is not hibernated, by the clock or by a
  memory warning, and hibernates when the turn is over. And a hibernated one
  whose agent starts a turn by itself (a task of its own finishing, a
  wake-up, another session writing to it) is woken out of sight once half
  of what can be kept is used, while nothing is lost yet, and goes back on
  the clock (`HibernationPolicy.outrunning`). A shell printing a log is left
  asleep: what it loses is the oldest lines. Verified in a test copy with a
  six second clock: a Claude Code at work for 45 s stayed awake and
  hibernated 7 s after it finished; a hibernated one stayed asleep through
  5.8 KB written while resting, was woken on reporting work and writing
  more (the limit set to 6 KB), stayed awake while working and hibernated
  again when it rested. The cost is the terminals of agents at work, about
  70 MB each, for as long as they work.
- **2026-11-19. A terminal's new size waits for its frame only when it is
  one change, not a drag.** libghostty's layer draws a frame on the main
  thread at every change of its bounds and waits for the GPU to finish it.
  That is right for one change (a session switch, a pane landing): the frame
  is in the same commit as the size. Under a drag it is paid at every step,
  and a step has 8.3 ms at 120 Hz. Measured with `macos/scripts/bench-resize.sh`
  (a Debug build resizing its own window 480 times at 120 Hz, the time the
  run loop is awake per step, old and new turn about in one app, the window
  on screen): with a frame at every step, 6.8 ms a step with the column shut
  and one step in eight too late, 6.9 ms with it open, 7.3 ms dragging the
  divider. Now a size that follows another within 50 ms skips the frame and
  takes the renderer's own a frame later, a frame of an older size stays up
  for 30 ms at most, and the drag's last size is checked once it ends
  (`SurfaceView.frameForNewSize`). Same benchmark: 4.5 ms and one step in
  eighty, 5.2 ms, 5.3 ms. A pane sliding open or shut, held at its size as
  before, had 10 to 15 turns of the run loop over 8.3 ms and has 1.
  The
  frame that was dropped rarely showed anything new: the terminal re-wraps
  on its own thread after it is told, so the frame in the same commit was
  mostly the old screen at the new size, which the layer shows anyway by
  pinning what it has to the top left. **Tried and dropped the same day:**
  a frame only when a row or a column is gained (the average fell, the late
  steps did not: they are the ones with a new column); never a frame (a drag
  in step with the renderer loses every one of its frames to libghostty's
  size check, 391 of 480 steps began on an old one); a `GeometryReader`
  around the changes list and the diff replaced by a height reading (no
  change measured, taken out). And a guess that did not hold: a change of
  pixels alone does not reach the program, SIGWINCH came only with a new
  grid (125 for 123 changes over 480 steps). **What is left** with the
  column open is not the terminal: over half of a step is SwiftUI, in the
  column's panel and in the view the terminal sits in. A new terminal
  engine would not touch that either.
- **2026-11-18. A session switches on mouse-down**, as in Finder's sidebar.
  It switched on mouse-up, after AppKit had ruled out a drag, so the time the
  button was held (115 ms a click on average, sampled) came before every
  switch. ⌘ and ⇧ still act on mouse-up, and so does a press inside a
  selection of several, which may be the start of dragging them.
- **2026-11-18. Tried and dropped: opening the column at the session's width
  by setting its frame before uncollapsing.** It saved the second layout of
  the column's content (23 ms), but the frame no longer matched the split
  view's own layout: the main pane was seen running under the column until
  the window was resized. Done properly it has to go through the split view.
  **Until 2026-11-26:** since the splits (released in 2026.50.1)
  the column is no pane of that split view. It is a leaf of the tree and gets its width
  there, the first time it is laid out (`MainAreaController.sizeNewLeaves`).
- **2026-10-07. ⇧⌘[ and ⇧⌘] are tabs**, the system's convention. Sessions are
  ⌥⌘↑ and ⌥⌘↓ (`c87fd17`).
- **2026-10-20. A reload of the config is applied synchronously on the main
  thread**, as Ghostty.app does. Applied a turn later, a program asking for the
  background colour got the old one. See `incidents.md` (`3d8e922`).
- **2026-11-12. A performable libghostty binding goes before the menu**, as in
  Ghostty.app, so ⌘C with nothing selected reaches the program (`24559b1`).
  Libghostty's defaults on keys the menu owns and Wortel never handles (⌘J,
  ⇧⌘T, ⌘F, ⌘G, ⇧⌘G) are unbound in `wortel.conf`: otherwise each one does
  nothing and goes on to the program, and ⌘J typed `j` into Claude instead of
  opening the strip. To list what is still performable, ask
  `ghostty_surface_key_is_binding` for its flags; `ghostty_config_trigger`
  doesn't report performable bindings. **2026-11-26:** ⌘, and ⇧⌘F have
  joined the list (⇧⌘F is libghostty's `end_search`, and became Show Files
  with the splits), and there is a check now: the probe's
  `key:` step presses a key and says whether the terminal would take it
  ahead of the menu (`macos/docs/architecture/command-menus-hotkey.md`).
- **2026-11-16. The main window is movable only while fn-⌃ is held, a menu
  is open or the pointer is outside it** (`WindowMovability`). Not any
  modifier: ⌃ and ⌘ are down half the time in a terminal. Replaces
  "off only while the pointer is over the titlebar band" (`83f29e0`), which
  hung on the band's `mouseEntered` arriving before the press: the first grab
  of a tab just opened from the Files pane often moved the window. A busy main
  thread after the open and tracking areas rebuilt with `.assumeInside` can
  each lose it; neither was caught in the act. The pointer starts as inside:
  read from the frame before the saved one was applied, it left the window
  movable from launch (`e83bbd6` for why it's off at all).
- **2026-11-19. Light and dark have one source and one place.** The source is
  the app's appearance; the place is `GhosttyRuntime.syncColorScheme`, which
  tells the app handle and every terminal view there is, in a window or not.
  Before, each view told its own terminal from its own appearance, which a
  view outside a window never hears: every session not yet looked at since
  launch kept the old theme. A view's appearance is now only a reason to look
  again, as are waking, unlocking and becoming active. Ghostty.app made the
  same move (its PR #9360). `macos/docs/appearance.md`.
- **2026-11-19. The app-level config reload is answered with nothing.** It
  amends the 2026-10-20 entry, which still holds for a surface's reload.
  `ghostty_app_update_config` re-applies the config to every surface with the
  scheme that surface still holds, and each re-apply ends in a theme report:
  a program was told the old theme first, then the new one twice. Measured
  with Claude Code, which answered the first by reading a background that had
  not changed yet. A new surface takes its scheme from the app handle, so the
  call has nothing left to do here. To check again on a libghostty update:
  `macos/scripts/try-appearance.sh`.
- **2026-11-19. A hibernated screen keeps its palette colours as palette
  **Replaced 2026-11-20:** a snapshot keeps every cell's style as it is.
  colours.** It reverses the last line of the 2026-11-17 hibernation entry
  ("keeps the theme it was saved in"). libghostty's dump writes them as the
  24-bit values of the moment, so the palette is swapped for marker colours
  for the dump and the markers are turned back into indices on waking
  (`SnapshotPalette`). Considered and not done: matching the dump's colours
  against the theme's palette, which also catches a program's own white.
- **2026-11-19. Text is never drawn unreadable: `minimum-contrast = 2`.** A
  program that read the colours once goes on painting the old theme after a
  change, and Codex's input box became near-white text on a near-white band.
  Below a ratio of 2 the renderer draws the text black or white. Not higher:
  the faintest colours anyone chose measure 2.28 and up, the unreadable pairs
  1.1 (`macos/docs/appearance.md`). **Taken out the same day:** with
  `background-opacity = 0` libghostty measures against a transparent, so
  black, background, and every default-foreground character on the light
  theme was drawn white on the white page. Seen in the running app, then
  reproduced in a test copy and gone with only that line removed. Back the
  same evening over an opaque page: the next entry.
- **2026-11-19. The terminal draws the page, and the floor is back at 1.9.**
  An agent with Remote Control on is never restarted at a change (above and
  below), and people who use it keep it on in most sessions, so for them the
  restart left almost everything unreadable: a hibernated inline Claude Code
  woke dark text on the dark page. The floor's measure was the bug, not the
  floor. In Ghostty 1.3.1's shader (`cell_text_vertex`) the background a cell
  is measured against is the terminal's background premultiplied by
  `background-opacity`, so at 0 it is black. Now `background-opacity = 1`
  and each bundled theme's `background` is the page colour
  (`Chrome.content`: the dark theme's `#0d1117` became `#1f1f1f`), so the
  terminal draws the page under its text and the floor measures against it;
  `PageColourTests` keeps the two equal. 1.9, measured: what a change leaves
  is 1.0 to 1.6 (Claude Code's text colour 1.27 on the dark page and 1.00 on
  the light one, its dark warning 1.63 and permission 1.88 on white), and the
  faintest colours meant to be seen are GitHub Dark's black on the dark page
  (1.99) and Claude Code's `subtle` on its own page (2.04, 2.19). Looked at
  in a test copy in light and dark, with a row of each colour and a Codex
  and an inline Claude left in the other theme: readable, plain text
  unchanged, no seam at the terminal's edge. Not looked at: a window being
  resized, where a frame pinned at its old size meets the page. Also: a program asking for the background is now told
  the colour it is on (it was told `#0d1117` on a `#1f1f1f` page). A program
  that sets the background (OSC 11) now changes what is shown, as in any
  terminal.
- **2026-11-19. An idle agent is restarted into its conversation when the
  appearance changes.** Codex reads the colours once, at startup, and keeps
  them for the life of its process; Claude Code can leave what it already
  drew. A new terminal does not help (tried: Codex redrew the old band into
  it), and a resize or a focus report changes neither (both projects'
  trackers), so a new process is the only thing that repaints. The rule: at a
  change, the idle agent in front is restarted where it stands once it has
  rested five seconds, an idle one out of sight for twenty seconds is ended
  and resumed when selected (deep sleep's mechanism, under its checks), and
  one that is working, waiting on an answer, running something, reachable by
  Remote Control or has had text typed into it since it last set to work is
  left until it next comes to rest out of sight. "Painted for the other
  appearance" is the appearance at the agent's start against the one now, so
  a change there and back restarts nothing. A click or a scroll is not text:
  reading an answer must not keep it unreadable.
  **Amended the same day: not an agent that repaints itself.** Claude Code's
  fullscreen renderer (`tui: fullscreen`, on the alternate screen) repaints
  every cell it coloured when it is told of the change, and a hibernated one
  is told when its terminal wakes. Measured in a copy, 2.1.329: hibernated in
  light, the copy turned dark, woken; its next snapshot held only the dark
  theme's colours. Restarting it only ended the process (seen: two seconds
  after it had repainted). So an agent on the alternate screen with `?2031`
  on is not painted for the other appearance
  (`TerminalModes.repaintsItselfOnSchemeChange`), by the record as it is:
  a woken terminal reports only a `?2031` on record. Known limit: the
  recorder does not see a full reset (`ESC c`, which `reset` sends), so after
  one, or after a program killed on the alternate screen, an inline Claude
  can read as fullscreen and is not restarted; the floor keeps it readable. Its inline renderer cannot:
  what it printed stays in the old colours, and a width change reprints only
  the visible screen (measured, 2.1.329), so inline Claude and Codex are
  still restarted, under the same holds. With the floor above, what they
  leave is readable until then.
  **Which agents: Claude Code and Codex.** Claude by its own record, as for
  deep sleep. Codex by its status reports (OSC 7501, 0.164 and later), the
  only word it gives on being idle; an older Codex says nothing and is left,
  with the contrast floor. Pi follows a change by itself, and no Pi that
  reports was at hand to check, so it is not in the list.
  **Codex does not say which conversation it is in**, and a `/new` inside it
  moves it without a word, so the one Wortel knows could be one it has left.
  Moving takes keys. So text that went in after the last sign of it being in
  the known conversation (its command line naming it, or a write to its
  rollout) leaves it alone (`AgentConversation.lastSeenIn`).
  **Codex has no handler for any signal**: SIGTERM, SIGHUP and SIGINT each
  end it at once with the alternate screen, mouse reporting and its keyboard
  flags left on (measured in a pty, 0.170). So what an agent switched on is
  taken back by Wortel before the signal (`TerminalModes.undo`), and put back
  if the agent does not go.
  Run in a copy of the app the same day, Codex 0.170 and Claude Code 2.1.328,
  one turn each, the copy changed between light and dark: the Codex in front
  was ended and back in its conversation 0.4 s later, painted for dark; a
  Codex and a Claude out of sight were ended, left a shell on the primary
  screen, and came back in their conversations when asked for; a Claude and a
  Codex with a prompt half written, a Claude at work, and a Codex moved to
  another conversation with `/new` were not touched; and the Claude at work
  was ended once it said it was idle and eight seconds had passed (the clock
  shortened for the test). Not seen: Remote Control keeping one awake for
  this, a real change of the Mac's appearance, and a change during a relaunch.
  A review of the code afterwards found what a test that sends text by
  script could not: a key coming up counted as text, so the release of the
  Return that sent a prompt, landing after the agent said `working`, held the
  agent for the whole turn; and the agent in front, at work when the Mac
  changed, would have been restarted five seconds into the answer it then
  gave. Both fixed, by reading, with no person at a keyboard in a test.
  Known limits: after a relaunch an agent has to take one turn before it can
  be repainted, since when it last set to work was not saved and anything
  typed since it started counts; and zsh says `terminated` for a Codex ended
  this way, which is true.
- **2026-11-21. A program never reads the clipboard; the user's paste is
  still not confirmed.** Every clipboard confirmation was approved, so an
  OSC 52 read in any output (a `cat`ed file, an ssh host) had the clipboard
  written back into the pty. Now only a paste is approved; an OSC 52 or kitty
  read is refused through `ghostty_surface_deny_clipboard_request`, which
  answers the program (empty, or EPERM) so nothing waits. In code, not as
  `clipboard-read = deny` in wortel.conf: that would answer nothing at all.
  OSC 52 writes stay on, so planted text can reach the clipboard; the paste
  approval of 2026-08-10 stands because a paste is the user's keystroke,
  bracketed paste (zsh, fish, bash 5.1, the agents) makes a newline harmless
  and ESC is stripped from every paste. A shell without bracketed paste is
  the case left open.
- **2026-11-23. Text from an input method is typed, not pasted.** Dictation,
  the emoji picker and an input method's commit went to libghostty as a
  paste (`ghostty_surface_text`), so an agent with bracketed paste on showed
  dictated words as "[Pasted text]". They now go through the key encoder,
  ported from Ghostty.app (ecbeb60ca, 751a60df6), with its fixes for keys
  that commit or edit a composition and for DEL as key text. Wortel's
  `doCommand` no longer scrolls to the top or bottom on ⌘↑/⌘↓: it overrode
  libghostty's previous and next prompt (Ghostty 30fdc8f4c). Not ported:
  Ghostty.app's split focus clicks and its menu shortcut translation, which
  Wortel has no equivalent of.
- **2026-11-24. The terminal font is the Mac's own SF Mono, reached by API.**
  `font-family = SF Mono` found the font only on a Mac with Apple's separate
  SF Mono download in `/Library/Fonts`; everywhere else the terminal quietly
  drew Ghostty's embedded JetBrains Mono. macOS ships SF Mono only as a
  hidden system UI font, and CoreText refuses it by name: a family search
  for `.SF NS Mono` with a style returns every font of that style, and
  `CTFontCreateWithName` returns Times New Roman. `wortel.conf` now names
  `system-mono`, which a Ghostty patch (`GhosttyKit/Patches/0101`) resolves
  through `NSFont.monospacedSystemFont`, the font the diff view and Markdown
  code already use. Considered and not chosen: bundling SF Mono (its licence
  forbids redistribution), Menlo (always there, but not the system's look),
  and keeping `SF Mono` first with `system-mono` as a fallback (the owner's
  Mac would then draw the 2022 download while everyone else drew the system
  copy).
- **2026-11-30. A zoomed split's row has only the way out.** The owner,
  on the lit button sitting between Split Down and the session's buttons:
  "i want to be very clear you're in focus mode and it's easy to exit out
  of it." Measured on their screenshot: the five buttons were all 28pt on
  one 32pt pitch, so the way out read as the third of five, and as one of
  the session's. So a zoomed split hides its two split buttons (a split is
  something you make among the others, and the others are what is hidden),
  and its button stands 8pt further off the corner. ⌘D and ⇧⌘D still split
  it and end the zoom. Then, the same day, the button lost its glyph and its
  fill. The owner: "Not sure if i like the icon and the active state
  constantly." A fill elsewhere means a panel is open or a switch is on, and
  two arrows pointing in read as "exit full screen", not "bring the others
  back". It became words and its key, "Show All Splits ⇧⌘↩", drawn as
  mark-up's "Copy ↩" is. The owner on that: "it should be a simple button
  like the other action in the top right of the window ... Not a label and
  shortcut." So it is the glyph button again, unlit like the corner's, with
  the key in its tooltip. What says the split is zoomed is its row: no split
  buttons, only the way out. The extra 8pt before the corner went too, once
  the button was unlit: the owner, "i dont want the gap, it looks awfull."
  It is spaced as every other button is.
- **2026-11-30. A double-click on a tab zooms its split.** The owner,
  after ⇧⌘↩: "should we have a button or an interaction for this? Like
  double click on a tab to go into fullscreen?" A row's empty part already
  zoomed on a double-click, but only lower down: along the top it is the
  Mac's and zooms the window, so the splits side by side along the top, the
  usual ones, had no way to zoom by the mouse. A tab is in every row. A
  second double-click, on a tab of the zoomed split, shows the others
  again. The italic preview tab keeps what a double-click did there: it is
  kept, and nothing zooms, since that double-click means "this file
  stays". No button: the row has no room for one (the corner is paid for
  by the row under it). A double-click counts only when both presses are
  on the same tab, in pairs (`SideTabView.firstPress`), not by the event's
  `clickCount`, which counts presses near one spot on any view: the review
  found that a click on one tab's × and the next on the tab that slid under
  it came as a double-click and zoomed, and that a zoom and back at once
  came as a 3 and a 4. And it starts no drag, since the zoom has just moved
  the row under the pointer.
- **2026-12-10. A Dock click while Wortel is in front shows its windows.**
  The owner works with a big window (an agent beside a page, sidebar
  hidden) and a small one for everything else, and the small one gets lost
  behind the big one: "I see myself clicking on the icon in the dock, and
  for some reason I expect it to almost go into like this like native
  macOS like window overview mode." With two or more main windows open
  and Wortel already in front, a click on its Dock icon now shows the
  Mac's own App Exposé of Wortel's windows (`DockOverview`,
  `AppDelegate.applicationShouldHandleReopen`). That click did nothing
  before, so it costs nobody anything. From another app the click only
  brings Wortel forward, as everyone expects: the prototype showed the
  overview from there too, an extra click on every switch with two windows
  open, and was narrowed before it was merged. No overview of our own was
  drawn: the Mac's already looks right, animates right and knows Spaces.
  There is no public API for it, so it is the Dock's private
  `CoreDockSendNotification("com.apple.expose.front.awake")`, found by
  `dlsym`, and, if that is ever gone, the Mission Control app's binary with
  argument `2`, which does the same from outside. The Dock can make
  Wortel active a moment before the reopen event arrives, so "in front"
  is active and active for over half a second: an estimate, not measured.
- **2026-12-12. A hidden window is not a window anyone can see.** Since
  closing the last window hides it (2026-12-11), "is there a main window"
  and "can the person see one" are different questions, and five places
  asked the first meaning the second (`HiddenWindow`, tested). A question
  that wants an answer brings its hidden window back, ordered in without
  making Wortel active, so nothing takes the keyboard: the Trash question
  and the "still running" one of a `wortel close`, a lost keeper, an
  archive problem. The two about a session also raise attention on it
  ("needs you"), taken down once answered. Treating the hidden window as no
  window was the other choice and was turned down: its answers were made
  for a moment that no longer comes. For the Trash question it is keep,
  which is safe, but the person never hears that the agent's close came to
  nothing; for "still running" it is close at once, which stops a dev
  server nobody agreed to stop. Before, the close waited for ever, since
  the hour a turn is given doesn't run while a question is up, and nothing
  said so. AppKit already orders a hidden window in for a sheet (measured
  in a scratch program, on a locked screen, 2026-12-12), so the window did
  come back, unannounced; the attention is what is new. A page's own
  dialogs in a browser tab of a hidden window get their default answer, as
  a page in no window does: nobody asked. Also: closing the last window in
  native full screen leaves full screen first and then hides, so no empty
  Space is left behind (not seen: full screen can't be entered on a locked
  screen, which is all this was tried on). ⌘W with every window hidden
  beeps before it looks at tabs, as the 2026-12-11 entry says, where before
  it closed a page or a split out of sight. A Dock click during the first
  launch's welcome brings the welcome forward and leaves the main window
  held behind it. And a window emptied in the same turn as another stays
  when it turns out to be the last, on its empty page, as the one window
  does when its last session closes: both used to close, and Wortel ran on
  with no window for the Dock to bring back.

## Sidebar

- **2026-07-13. No SwiftUI double-tap or `.contextMenu` on a list row.** A
  double-tap gesture holds every single click for the double-click interval.
  Use AppKit's `doubleAction` and the click catchers (`f4ea301`, `643fe42`).
- **2026-07-28. A row is one line.** The path subtitle and the running-agent
  subtitle were both dropped (`b14563c`, `4b70440`). The one exception since was
  a worktree row, which carried its branch on a second line, until
  2026-12-04 (below).
- **2026-09-08. A folder carries a directory, and a new session in it starts
  there.** Where there is none, it starts where the selected session was born,
  not where its shell has wandered (`e032078`).
- **2026-09-09. A generated name can never create a folder.** Its slash is
  replaced with a look-alike. Only a slash typed by hand moves a session
  (`6759a87`).
- **2026-09-29. Tried and dropped: a "Needs You" section.** Removed the same
  day: rows appeared twice and the list jumped. A second line on waiting rows
  replaced it and went too. What stays is the dot, a tooltip, View ▸ Sort
  Unread First, and ⌥⇧⌘↓ (`02403df`, `eb55c35`, `3e03d28`).
- **2026-09-29. "Delete Folder" is "Ungroup Sessions"**, so it cannot read as
  touching the disk (`6965cd7`).
- **2026-10-15. Tried and dropped: an Archived fold under each folder.** A day
  of it was clutter. ⌘P finds what is put away (`af02d49`, `290d46f`).
- **2026-11-09. ⌘1 to ⌘9, ⌥⌘↑/↓ and the row picked after a close follow the
  rows as drawn**, not the stored order (`24697f0`, `653029d`).
- **2026-11-17. A folded section keeps no gap under it.** The 14pt between
  sections sets an open section's rows apart from the next; under a folded one
  it only spread the headers out. Folded folders now stack as rows do. The
  gap is the bottom of a section's last row, so it folds with the rows, and a
  press or hover in it belongs to no row. As room above the next header it had
  to change that header's height beside the fold, and the two animations made
  the title jump.
- **2026-11-21. A folded section with a session at work shows the three
  dots.** Its header showed only the loudest attention dot of what it hid, so
  a folder of working agents looked like one of idle shells. Now, when
  nothing in it is louder, the header has a row's working dots after its
  chevron (`SessionManager.isWorking(inFolder:)`, and for Pinned and
  Sessions). A dot still wins, as on a row. A pinned session is spoken for by
  Pinned only, no longer by its folder too, and a header speaks only for its
  own window's sessions: folding is shared by every window, and the dot of a
  folder folded in two windows showed what the other window was hiding.
- **2026-11-27. A hidden sidebar's toggle shows the loudest dot.**
  With the sidebar hidden nothing in the window said a session was waiting:
  the Dock badge and the menu bar item count the whole app. Now the toggle
  carries one dot on its corner (the `GlyphBadge` the Running button has),
  in the colour of the loudest attention among the window's sessions,
  as a folded header does for its rows (`attentionBehindSidebar`), and its
  tooltip names the kind. The selected session counts too: it was left out
  as "on screen" at first, but its dot is cleared the moment you are in
  front of it, so one it still has (a window behind another, or raised
  while you were away) showed in no titlebar at all. No working dots: an
  agent at work would light it nearly all the time. Still, not breathing, like the
  badge beside it, and with no count, which the Dock has. A click only shows
  the sidebar, where the row has its dot; ⌘⌥] is what goes to the session,
  so the button does one thing whether it has a dot or not.
- **2026-11-17. One sidebar toggle and one pair of arrows, over all the rows.**
  There were three sets (the sidebar's row, and the main area's or the
  column's once it was collapsed), swapped with `isHidden`: the arrows were
  clipped by the closing sidebar's edge and the next row's set popped in at
  the end. Now `SidebarControls` sits over the titlebar, the toggle never
  moves, the arrows ride the sidebar's edge and stop beside the toggle, and
  the rows to the right are pushed along by the same number every frame.
  **Since 2026-11-26** (the splits, released in 2026.50.1) the
  same overlay is `WindowControls` and has a trailing end as well: what
  the session is running, and its "…" (the first entry of "Window,
  terminal and keys").
- **2026-11-18. A new session at the top level goes on top.** It went after
  the selected row, so in a list nobody arranges a new row turned up in the
  middle. Now that list reads newest first, as a list of chats does. In a
  folder nothing changed: after the selected row, or at the folder's end.
  ⌘N, do the thing, ⌘W still lands where it started, by a rule of its own:
  closing a session you just made and never left selects the one it was made
  from, as a browser tab does. Otherwise the row above, as before.
- **2026-11-19. The folders come before the sessions in no folder.** Pinned,
  then the folders, then Sessions, as ChatGPT, Claude and Codex put projects
  above the loose chats. Someone who never files a session sees no change;
  someone with many open folders folds them to reach the loose list. With no
  folderless session yet, a session is taken out of its folder by a drop in
  the empty space under the list, or, since that space is gone once the list
  overflows, at the top: the gap under Pinned's last row, or the top edge of
  the first folder's header (found in review the same day, after the top
  zones had been taken out with the section above them).
- **2026-11-19. Each section sorts itself, Recent unless you say
  otherwise.** Sort By in a folder's "…", and in the Sessions header's:
  Recent, Created, Name, Manual (one word each, as the
  submenu of Sort By needs no more; "Recent Activity" and "Date Created"
  were tried first). Every section starts on
  Recent, the ones that existed too; Manual is the order you dragged, kept
  underneath all along, so it comes back exactly. Pinned stays by hand.
  **Activity is a Return of yours** (or the session being made): not a click,
  not a scroll, not `wortel send`, and not the agent working, because rows
  that move while you aim at them is what the "Needs You" section was
  dropped for. A sorted order still waits while the pointer is on a row.
  **A drop into a sorted section goes into it**, as in a sorted Finder
  window: its header lights up, there is no line between rows, and the
  session takes its sorted place. A place in a list only exists in Manual.
  This narrows 2026-11-18's "goes on top" to Manual sections; in a sorted one
  a new session is on top by Recent or Created anyway. Sort
  Unread First still puts its band over whichever order a section has. The
  choice is view state, like a fold, not a setting.
- **2026-11-19. Greys in the sidebar's list are NSColor's label colours,
  never SwiftUI's `.secondary` or `.tertiary`.** Those two are drawn
  vibrantly, blended with the glass, and the list's fade mask (on while the
  rows run past the window) takes the blend away: the section headers went
  dark grey on dark. Plain `tertiaryLabelColor` is what DESIGN.md already
  named for headers and branch lines, mask or not.
- **2026-11-19. Section headers have a grey of their own, between the
  tertiary and the secondary.** Still hard to read after the fix above, said
  the person using it, and measured so: on the sidebar, in a capture of a
  copy with the list running past the window, the tertiary grey was 2.2:1 in
  dark and 1.9:1 in light, where the session names are 10.8 and 8.0. The
  secondary (4.5:1, 3.9:1) was tried and was too light: the headers came too
  close to the rows. Halfway, white at 45% in dark and black at 38% in light
  (`Chrome.sectionHeader`), measures 3.2:1 and 2.6:1, chosen by eye in the
  running app. Branch lines stay tertiary: a small second line under a name,
  read after it.
- **2026-11-23. Closing the session you're in goes back to the one you were
  in before it**, in that window, replacing "otherwise the row above" from
  2026-11-18. The rows' order says little about what you were doing: new rows
  go on top, folders come first, and the row above was often unrelated. The
  "just made" rule is now one case of it: the session ⌘N was pressed in goes
  on the way back however short the visit. Any other visit goes on it only if
  it lasted 3 seconds or you typed, clicked or scrolled in it, so clicking
  past rows or stepping with ⌥⌘↓ leaves nothing behind. With no way back
  (after launch, or it was closed, moved or folded away) the row below, which
  slides into the closed row's place so the selection stays put on screen, as
  in Finder and Mail; the bottom row's is the one above. Closing several
  selected rows at once follows the same rule, stepping over all of them.
  Attention plays no part: going to whatever is waiting is ⌘⌥]'s to do, when
  asked, and a close never seeks it out. The cost is a ⌘W sweep, which walks
  back through where you were rather than down the list
  (`SidebarStep.afterClosing`, `SessionWindow.trail`).
- **2026-12-04. Two rows over the list: New Session and Search.** The
  Claude and Codex apps open their sidebars with rows like these, and people
  coming from them look there first, where Wortel had a small + in the
  bottom corner and nothing at all for ⌘P. Built on the branch
  `sidebar-new-search` as an experiment, kept only once the owner has used
  it. What was decided, one question at a time:
  - **Two and no more.** Claude's has New, Search, Projects, Artifacts,
    Scheduled and more; those go to places Wortel doesn't have. Scheduled
    came closest (Remind Me) and was left out: a reminder is already on its
    row.
  - **New Session is ⌘N, exactly**: what Settings says to start, in the
    selected session's folder, even from a row that looks global. Starting
    the agent of the selected session was tried for ⌘N on 2026-11-18 and
    dropped as unpredictable; one rule for New wherever it is pressed.
    **Reversed the same day, once in use: New is ⌥⌘N**, New Session at
    Home, in no folder (an agent in a folder of its own under `~/Wortel`).
    A row at the very top of the sidebar reads as global, and the Claude
    app's New starts outside every project too. "Here" has its own ways
    in: a folder header's "+", ⌘N, and New Session first in New's "…".
  - **Named as the menus name them**, "New Session" (not Claude's "New")
    and "Search" (not "Go to Session…", which undersells what ⌘P finds).
    Drawn as the Claude app draws its rows, after the first look "didn't
    feel properly aligned": a plain plus (the menus' boxed one read as a
    checkbox), glyphs as dark as the titles and larger than the bottom
    bar's, and 8pt of air under the titlebar row.
  - **The whole sidebar went to the Claude app's scale with them**, chosen
    over enlarging the two rows alone, which would have looked a size
    larger than the list under them. Measured off the two apps side by side
    at 2x: rows 34pt (were 30; two-line rows 48, were 44), text 18pt in
    (was 20), the pill 8pt from the sidebar's edges (was 10). The cost is
    about 12% fewer rows on screen. Names went to Claude's 14pt too and
    came back to 13 the same day, a point too big in use.
  - **The first row says "New"**, as Claude's does, asked for once it was
    in use. Its tooltip and VoiceOver still say "New Session", the Session
    menu's name for the same thing.
  - **On trial the same day: more rows**, Open (Open Folder…, ⌘O) after
    New and Settings after Search, asked for "just to see how it looks". Each is a menu command
    that exists. New Worktree and Prompts (⌘Y) were among them and taken
    out after a look (New Worktree is still in New's "…"). Not decided: "two and no
    more" above stands until the owner says otherwise.
  - **The folderless section is headed "Recents"**, as the Claude app's
    is; it said "Sessions". It sorts by Recent unless you choose otherwise
    in its "…", so under Name or Manual the word fits less well.
    Everywhere else (docs, code, ⌘P's own "Sessions" group) the word is
    unchanged.
  - **A worktree row is one line too**: the branch glyph in front of the
    name, on every worktree row, and the branch on the row's tooltip. The
    line under the name mostly said the name again as a slug
    (`sidebar row behaviour review` over `sidebar-row-behaviour-review`)
    and cost 14pt a row. The glyph pushes those names along, so the column
    is ragged where it means something; a glyph column for every row was
    turned down as busier, one in the pill's 10pt gutter kept as the
    fallback. A reminder's time and "Folder is gone" keep their second
    line: rare, and the reminder's place was chosen (2026-11-16). With the
    branch gone, the time is always written in full.
  - **They stay put** while the list scrolls, which fades at its top edge
    under them. That replaced the line under the titlebar row, which came
    on while the list was scrolled: rows no longer go under that row.
  - **The key shows in the row's trailing slot on hover and while ⌘ is
    held**, as a session row shows its ⌘1…⌘9. Keys were taken out of the +
    menu (2026-11-23), but these are two rows, not a menu.
  - **The bottom bar's + went.** One place to start a session. Its menu is
    the New Session row's "…" (on hover) and right-click.
  - **Search toggles**, as ⌘P does: a click with the palette open closes it
    (the press that takes the keyboard from the palette is remembered, so
    it doesn't reopen it, `SessionSwitcher.wasClosed(by:)`).
  - **They take no drops.** Dropping a session on New Session to take it
    out of its folder would be a hidden rule on a button; the top edge of
    the list still does that.
  - **Counted**: `session_created` has `via: sidebar`, and `palette_used` a
    `via` of `menu` or `sidebar`, so whether the rows are used is a number
    and not only a feeling.
  - **Each row can be hidden, in Settings ▸ Appearance** (on the branch, to
    try). It passes the test a Settings row has to: decided once, and it
    differs per person, since someone who works from the keyboard has no
    use for a row that repeats a shortcut, and someone coming from the
    Claude app looks there first. A hidden row's command and shortcut stay
    in the menus. Hiding from a right-click on the row, with a View menu
    checkmark, was offered and not chosen. The control is a picture of the
    top of the window at 100% with a switch on each row, sketched off
    screenshots over about thirty versions. What was tried on the way, in
    order: four switches in a list (a form about the sidebar, where a
    picture reads as the sidebar); a tab of its own; one long page; two
    columns; section headings; the picture at 85% (read as zoomed out);
    eyes on the rows (less plainly a setting than a switch); a row of its
    own under Appearance's three small pictures (the big picture already
    shows light or dark, so they went, and System, Light, Dark became a
    switch over it).
  - **Settings is laid out as System Settings lays its rows out**, with
    that picture: the name on the left and the control on a 280pt column
    on the right, the window 520pt wide (was 380), and three boxes: the
    command; Appearance; the commit box and local servers. The sidebar in
    the picture fades into the box on the right so its switches end on the
    column's edge with the page's others.
- **2026-12-06. The top rows can be put in any order, and hidden from their
  own right-click.** Asked for once the rows were in use. Reverses "hiding
  from a right-click … was offered and not chosen" (2026-12-04): every
  row's right-click now ends in Hide from Sidebar, after New's own items
  where it has them, and its tooltip says Settings ▸ Appearance brings the
  row back. No "Show" items in that menu and no View menu checkmark: the
  picture's switches are where a row comes back, and four menu items to
  undo one would be more than the rows themselves.
  - **Moved by dragging, in the sidebar and in Settings' picture**, which
    share one stored order (`sidebar.topRowOrder`). The order holds hidden
    rows too, so a row shown again comes back where it was; a drag in the
    sidebar reorders the shown rows around the hidden ones' places. A press
    stays a click until it travels 4pt. The dragged row follows the
    pointer within the rows in the pressed grey, and the others slide out
    of its way, as tabs do; there is no insertion line, since there are
    four rows and the slide shows the place. No other menu item (Move Up,
    Move Down) for sighted use: dragging is how a list is reordered on the
    Mac. VoiceOver has Move Up and Move Down as actions on each row.
  - **Not counted.** No telemetry event for a move or a hide: the question
    the rows' `via: sidebar` answers is whether they are used, and a
    hidden row shows in that already.
  - **The rows still take no drops** (2026-12-04): a session dragged onto
    them does nothing, and a row can't be dragged out into the list.

## Sessions

- **2026-09-08. A name comes from the best source that has spoken:** the user,
  the agent's own title, the first prompt, the on-device model, a placeholder.
  The prompt is read off the pty, never through a hook in an agent's config
  (`d25e1da`, `9707353`).
- **2026-09-29. Nothing is saved before the session file has been read.** An
  unreadable file is set aside, never overwritten. See `incidents.md`
  (`229f024`, `d024540`).
- **2026-09-30. One Wortel per data folder.** A second copy brings the first
  forward and exits. Test builds get their own folder (`f9de25c`).
- **2026-10-14. A session gets a block of ten ports.** `WORTEL_PORT` holds the
  first, and `CONDUCTOR_PORT` is set to the same. `PORT` is left alone on
  purpose (`f580fad`).
- **2026-11-09. Four ways to start a session, and only four:** ⌘N, ⌥⌘N at
  home, ⇧⌘N on a branch, ⌘O somewhere else. Cut that day: Fork Session, Open
  Branch (⇧⌘O), New Folder, Move To, Change Directory, `wortel fork` and
  `wortel cd`. Seven ways in was more than anyone kept apart. Don't add a fifth
  without answering that (`b447405`). `wortel cd` came back on 2026-11-19
  for agents only, with no menu item (below).
- **2026-11-16. Remind Me, as Slack has it.** Row menu, Session menu, ⌘P and
  `wortel remind`: Slack's own choices, In 30 Minutes, In 1 Hour, In 3 Hours,
  Tomorrow at 09:00, Monday at 09:00 (the next one), Custom…. A row's menu
  calls it Edit Reminder while one is set, with Cancel Reminder under it. When
  it's due the session gets the unread ring and a banner, or only a flash of
  the ring if you're looking at it. While it waits the row says when on a small
  grey line under the name ("Tomorrow at 09:00"), where a worktree's branch
  is. A row with a branch has both on that line, the time first and
  written short there ("Tue 09:00"), so the branch isn't squeezed out; a
  line that still doesn't fit slides on hover, as the name does. (Tried first, in order:
  nothing on the row, with the time greyed at the top of the submenu, which
  made a menu a place to look things up; a small clock in the status slot,
  which said nothing without a hover it couldn't get, since the slot becomes
  the "×"; that clock as a third hover button; the time as grey text in the
  status slot, which had to hide whenever a dot, a ring or the working dots
  were there. That slot is for what a session is doing now.) The row is a
  line taller for it, which a second line was once taken out for; that one
  came and went each time an agent finished, and this one comes when you set
  a reminder and goes when it reminds you. There
  is no note: the session's name is the note. One wall-clock timer, for the earliest. The banner is also left
  with Notification Center a minute late, so it still comes with Wortel quit;
  a running Wortel takes that one back and posts its own. Closing a session
  ends its reminder, archived or not. Custom… is the system's alert holding
  a month to pick a day from and a menu of times on the half hour. The
  calendar is Wortel's own (`ReminderPicker`): the system's date field, with
  its drop-down calendar, stepper and selection, was tried inline, in a sheet
  and wrapped to match the alert's buttons, and never sat with them; macOS has
  no other (SwiftUI's compact one is iOS only). A typed box (`fri 9am`) was
  tried and taken out: a calendar was what was wanted. `wortel remind` kept
  the words it learned for it. The alert shows no icon and no title: the month is the
  heading, and an icon, "Remind Me" and the session's name made a header
  taller than the thing it headed. (The title is still set, for VoiceOver.) It is a sheet on the
  window, as Close's question is: the window dims under it. It is laid out with the picker short and then grown, with the
  icon hidden: an alert that would be taller than about five thirds of its
  width (measured, macOS 26) lays itself out sideways and twice as wide, and
  one 292pt wide to stay under that read as not quite an alert.
- **2026-11-24. A new session opens on an empty page until its program is
  up.** A session made with a line to run (Settings' line, `wortel new --`)
  showed the whole start: the prompt, the line typed on it, the agent's
  interface popping in. Measured that day on one Mac: the shell 0.1 to 0.3 s,
  then Claude Code 0.3 to 0.8 s, Codex 0.3 s, Pi 0.8 to 1.2 s. None of it is
  Wortel's to make faster, so it is kept out of sight: the terminal is under
  a page of its own colour, at its full size and being drawn into, and the
  page comes off in one cut (`StartCover`, `TerminalHostViewController`).
  The rule reads the session's own output. Nothing counts before the shell
  marks the line started (`OSC 133;C`), because zsh sets bracketed paste at
  its own prompt. After it, a mode a full-screen program sets, then 50 ms of
  quiet (at most 0.3 s), is the first frame: at that moment the screen was
  whole for all three agents. The agent's marker lands 3 to 7 ms after the
  mark, so a line with no marker and no mode by 0.15 s is not an agent and
  is shown (`wortel new -- npm run dev`). The line ending first, or the
  shell never starting it in 2.5 s, lifts the page on the shell; 2 s without
  an interface lifts it anyway. That wait was 4 s for an hour, and a spinner
  on the page was considered for it: both hide a slow start, which is the
  one worth seeing (an update, a login, a shell that is stuck), so the page
  comes off sooner and the terminal is its own progress. **2026-11-26: the
  page gets a spinner after 0.75 s after all.** Not for the slow start past
  the cap, which is still shown, but for an ordinary one under it: Pi's up
  to two seconds of empty page read as a hang. Claude Code and Codex are
  usually up before 0.75 s and keep the plain page. The delay counts from
  the start, so switching back to a session that has been starting a while
  shows it at once.
  **What is typed under the page is held, and goes only to the program.**
  Lifted on the shell, it is dropped: a sentence meant for an agent is a
  command to a shell. **A Return that was held is never typed, nor anything
  after it:** it was pressed at a screen nobody had seen, and Codex put
  "Update now" up a quarter second after its first frame, with Return as
  yes. The text is left in the program's input to be read and sent. Return
  is caught as the key, before it is encoded: a program that has just asked
  for the kitty keyboard protocol is sent `CSI 13 u` for it, which no rule
  about bytes would know. A paste and `wortel send` wait for the start to be
  over instead, since the program has not asked for bracketed paste before
  then. The paste goes in only to an interface that came up, after the held
  keys (the order between them is not kept), and is dropped otherwise.
  `wortel send` types whatever came of the start, as it was told to, which
  makes `wortel new -- claude` followed at once by `wortel send --enter`
  arrive as one prompt; its Return is the script's own, and lands on
  whatever the program shows first. The waits add up to under `send`'s five
  seconds of patience. Review, the same day, found five ways it was wrong
  as first built: a line left on a prompt unsent (the Setup row's install
  line) was covered for three seconds and its Return thrown away, so only a
  line that ends in a newline is covered; a paste was typed raw when the
  page lifted without an interface; a start given up on (closed, attached
  to again) typed its held keys; a shell that died under the page stayed
  hidden until the wait ran out; and the marker wait could run out on a
  busy main thread with the news of the marker still queued, so the marker
  is read from disk once before that answer is given. A second review
  (2026-11-25) found a middle-click paste or dropped text did not wait as
  ⌘V does, and went in with its Returns: one write with a line break in it
  now ends the hold like a Return and is dropped whole, since cutting it at
  the break could hand over a bracketed paste's opening without its end. Only zsh and bash, whose marks were seen working; fish joins
  when its marks have been checked on a Mac that has it. Left out: a resume
  after a lost keeper, agent sleep's wake and `wortel cd` (each comes back
  to a screen worth reading), a plain terminal, and keeping a spare agent
  warm, which would be instant and would cost memory, hooks and MCP servers
  for a session nobody may open.

- **2026-12-02. Session ▸ Open Recent.** A folder leaves the sidebar with
  its last session, and a tester found nothing brought it back but ⌘O's
  panel. The list is macOS's own recent documents (Wortel declares
  `public.folder`), so it is as long as System Settings says, it is in the
  Dock icon's menu too, and Wortel keeps no list of its own. A folder is
  recorded when a person opens it: ⌘O, Finder or the Dock, a drop on the
  sidebar, and a pick from the menu. Not a worktree opened from ⌘P, and not
  a shell's `cd`. The menu is Wortel's, not AppKit's automatic one, which
  would open the pick as a document; a pick does what ⌘O does
  (`RecentFoldersMenu`). Not hand-checked: the menu as drawn.

## Attention and agent detection

- **2026-07-10. Take the agent's own signal; fall back to the screen.** No
  list of per-agent screen patterns, no sniffing the Enter key. Those are what
  make the indicator flaky elsewhere.
- **2026-07-13. Attention has kinds, and a louder kind is never downgraded.**
  A sound plays for a fresh episode or a jump to a louder kind, and "finished"
  is silent (`dd7615a`, `7973141`).
- **2026-08-05. Trust in a self-reporting agent has no timeout.** Claude sends
  one progress report per turn and no keepalive, so a timeout made a thinking
  agent look silent. And one changed frame is never work: it takes two within
  five seconds, re-baselined on resize and activation (`a40d7b8`).
- **2026-09-09. An agent is found by its process name first, then by its
  arguments, and liveness fails open.** Unknown counts as running, and a marker
  needs several misses before it is removed (`4c62c74`, `b09005a`). The
  argument pass accepts any path component equal to the name, so a tool running
  out of `/tmp/claude-501/…` reads as Claude. That is why it is never used to
  pick a process to signal.
- **2026-09-17. For the jobs list the match is strict:** an argument counts
  only as the program's own file or its package directory.
  `claude-demo/server.js` was being read as an agent, and a false positive
  there hides a real server (`fb118d7`).
- **2026-10-30. For Claude Code and Codex, a turn end must be backed by the
  agent's own conversation file.** An idle compaction, a recap or a spinner at
  startup is not a turn. An agent that keeps no such file, and a file that
  cannot be read, keep the older signals (`ea8fc85`, `b9da818`).
- **2026-11-02. A minute without input counts as away**, and scripted input
  from `wortel send` is not the user coming back (`38fd58b`, `61aab5e`).
- **2026-11-10. No notification for an answer already read** (`bfab785`).
- **2026-11-19. A program that reports its own state is taken at its word.**
  Codex, Claude Code and Pi now say `working`, `blocked`, `done` and `error`
  themselves (the Program Status Protocol, OSC 7501). For a session that
  reports, nothing is guessed: no title, no screen, no word in a notification.
  Wortel answers the protocol's question, which is all Claude Code and Pi wait
  for. Reported 2026-11-19 by a Codex user who had gone back to another
  terminal: four in five Codex turn ends were arriving as "needs input".
- **2026-11-19. Still nothing installed into an agent.** Hooks were weighed
  for this and left out. Since Codex 0.157 its hooks run in a shared
  background process with the environment of whichever terminal started it
  first, and the trackers of the terminals that install hooks are a list of
  the ways they fail: a stop hook that never arrives, a banner per approved
  tool call, a user's own hooks overwritten.
- **2026-11-19. For a program that never says `done`, going idle ends the
  turn.** opencode reports `working`, `blocked` and `idle` only. Read
  literally, its finished turns would be silent, and nothing else listens to
  a session that reports. Not for the agents read to say `done` (Codex, Claude
  Code, Pi, crush), whose `idle` is an interrupt or servers starting.
- **2026-11-19. Nothing is guessed any more.** An agent says what it is doing
  in a status report, or Wortel does not claim to know. Taken out: reading a
  title for a spinner or "Action Required", hashing every agent's screen once
  a second, reading the end of progress as the end of a turn, and asking the
  agent's conversation file whether any of that had been a turn. Each was
  right most of the time, and each incident about a dot in `incidents.md` is
  one of them being wrong. About 1,500 lines and a once-a-second timer went
  with them. For a few hours the same day they were kept as a fallback for
  agents that don't report, and then cut: the product is for where agents are
  going, eight of them report already, and in three weeks of usage data
  nobody had started one that doesn't. This replaces the lines above from
  2026-08-05 to 2026-11-10 about the screen tier, liveness in that tier, the
  conversation-file check and the answer already read.
- **2026-11-19. What that costs, on purpose.** Gemini CLI, goose, aider, cline
  and cursor-agent show no spinner and no turn end until they report, and
  neither does an older Codex, Claude Code, Pi, opencode or crush. Those five
  get a mark that says to update. A notification or a bell of a program's own
  still arrives, sorted by how it opens, never by a word somewhere in it.
- **2026-11-19. The sidebar never takes the keyboard, and pressing the
  session you are in puts you back in its terminal.** Any press in the list
  that didn't switch sessions left the keyboard in it, invisibly. Ending a
  rename hands it back to the terminal too, not to nobody.
- **2026-11-19. A program's notifications are read by Wortel, not by the
  terminal core.** The core allows one a second for the whole app and drops a
  repeat inside five seconds, so two sessions notifying in the same second
  were one notification. Wortel holds the pty and reads them there, one banner
  a second per session.
- **2026-11-19. An agent too old to report gets a warning triangle, on its
  row and in the sidebar's bar, with a popover.** Its session shows nothing
  otherwise, and nothing else says why. The row's triangle sits where the
  status would be; the bar's opens a popover with the version needed and a
  Release Notes button. A grey line under the session's name was built first
  and taken out: it read as disabled and was cut off. The session's menu
  starts with "Update Pi…", which opens the popover, so the row's triangle is
  not a dead end. No button that runs the update: Wortel can't know whether
  the agent came from npm, Homebrew or its own installer.
- **2026-09-10. The screen fallback stays for Pi.** An upstream request for it
  to report progress was declined.
- **2026-11-23. Notifications are asked for when there is one to show, not
  at launch.** macOS puts the question once. At launch it was answered before
  anyone had seen what a notification from Wortel is for: of the first ten
  installs that report, seven had them off at their latest launch (a count
  that includes allowed with every way of showing one turned off). Now the
  prompt comes with the first banner (a session out of sight that finished
  or needs you) or the first reminder set, and that banner is posted once it
  is answered, if the session still wants anyone. Reminders handed to
  Notification Center again at launch and at quit never put the question:
  that had it back at every launch for anyone who let the prompt slide away
  with a reminder still pending. Until then the permissions
  icon is in the sidebar with its Grant button, as it is for a no. Not
  checked: the Dock badge before the question has been put, which needs a
  signed build on a Mac that was never asked.
- **2026-12-04. The welcome asks for notifications, on its third page.**
  Amends the entry above: the question is still put next to what it is for,
  and the welcome is where that is shown (three sidebar rows, one needing
  you). After Allow one banner arrives at once, silently, so the person sees
  what one looks like. Someone who skips the page is asked with the first
  banner, as before.

- **2026-12-02. OpenCode opens without its own tabs, unless you set
  them.** OpenCode V2 has tabs of its own, a conversation each, inside one
  Wortel session: tabs in tabs. It means to report every open tab (its
  `program_status.rs`), but in 2.4.3 opening another tab while the first
  works sends `idle`: Wortel announced a finished turn at once, and nothing
  when the first one really finished (measured 2026-12-02). A tester was
  turning them off by hand with a prefix on their command. Now every shell
  Wortel starts carries `OPENCODE_CLI_CONFIG_CONTENT={"tabs":{"mode":"off"}}`
  (`OpenCodeTabs`), as it carries Claude's fullscreen switch. Read from
  OpenCode's 2.4.3 bundle the same day: the variable is deep-merged over
  `cli.json`, so the person's other settings stand and nothing is written to
  the file, but it wins on the same key. So it is left out when their
  `cli.json` mentions `tabs`, can't be read, or the variable is already set.
  Left as it is: an `XDG_CONFIG_HOME` exported only in shell startup files
  is not seen, so a `tabs` set there is overridden. Catching it means the
  same check in all three shell integrations, for someone who moved that
  folder and also wants OpenCode's tabs.
  Earlier the same day this said the switch was the person's to make: the
  worry was that the variable replaced the whole file, and it doesn't.
  Checked in a test copy: a new session's shell had the variable, `/new`
  in OpenCode drew no tab strip, a command line turning tabs on drew one,
  and no `cli.json` appeared in `~/.config/opencode`.
- **2026-12-03. Silence alone no longer says "update".** An agent that can
  report and has said nothing for 20s is told to update only when the version
  running is read and found older than the first that reports. Claude Code
  2.1.335 was told it needed 2.1.295: a new version that takes its
  question for unanswered is silent for its whole run too. The version
  is read from the path the agent runs from (`AgentVersion`), never by running
  `claude --version`, which starts a second copy. One new enough, or not
  known, gets no word at all rather than another notice: the orange triangle
  keeps meaning one thing, something to update, and a notice saying "start it
  again" would ask the person to work around Wortel's own miss. From this day
  `agent_outdated` counts only a version read as old.

## Agent resume

- **2026-07-22. The running agent is recorded at quit**, because the shell's
  last prompt deletes its marker (`588c518`).
- **2026-10-07. Resume by exact conversation id.** Guessing by file time (the
  first transcript born after the agent started) put three sessions into one
  conversation (`a94573c`, `c7e95d5`).
- **2026-10-07. A marker is renamed into place whole, and a shell clears only
  the marker it wrote** (`1f5f80b`, `7e715c7`).
- **Never signal a process found by matching its command line.** Take the
  agent from the terminal's foreground process group.
- **2026-11-18. An idle agent is put to sleep, and resumed when its session
  is selected.** Fourteen idle Claude Code processes on one Mac held 3.1 GB
  (130 to 395 MB each); hibernation frees only the terminal's 70 MB. So an
  agent that has finished its turn, in a session that is not the selected
  one, is ended after an hour, and its exact conversation is typed back into
  the shell when the session is selected. One waiting on you (a question, a
  plan, a permission prompt), or with a command of its own still running, or
  with keys typed and not sent, gets eight hours. A working agent and the
  selected session never sleep. A memory warning shortens only the first
  clock, to ten minutes. No switch, never named in the UI, and the row looks
  as it did. This is the chosen exception to two rules, and it was chosen
  knowing both: "the agent is never killable" (running-processes.md) and
  "nothing destructive without you choosing it". What it costs is what the
  agent had started (it is ended with it), a pending question after its eight
  hours, and a second or two when you come back. What it keeps is the
  conversation, the shell, its directory and its environment.
  How it stays honest: which clock comes from the agent's own word
  (`~/.claude/sessions/<pid>.json`: `idle`, `waiting`, `shell`; anything
  else never sleeps), the agent is the terminal's foreground group and never
  a command line, every doubt leaves it awake, SIGTERM and never SIGKILL, and
  an agent that does not go is simply still awake. Claude Code only until
  another agent has been checked the same way (`AgentSleep.enabledAgents`).
  Seen with Claude Code 2.1.327 in a test copy, clocks at 30 and 90 s: asleep
  32 s after its session was left; gone in 0.13 s with status 143 and the
  terminal a shell's again; kept awake while selected; held to the long clock
  with `python3 -m http.server` running under it, and that server ended with
  it; resumed on the same conversation by selection and by `wortel send`;
  still asleep after a quit and relaunch; no dot raised by any of it. Not
  seen: the memory-warning path, and a wake by a click in a window (only by
  the selection a launch makes). Known limits: an agent on a scheduled loop
  with nothing running looks finished and sleeps at its hour; a server that
  had already detached itself from the agent is left running; nothing sleeps
  while Wortel is quit.
- **2026-11-18. An agent with Remote Control on gets the long clock.** Remote
  Control lives in the agent's process, so a sleeping agent is offline on the
  phone, and nothing there can wake it: only a click on the Mac does. A
  session in use from the phone never sleeps (each message is a turn, which
  restarts the clock); the loss was the one left an hour and then picked up
  from somewhere else. So `bridgeSessionId` in Claude's own record, which it
  writes when Remote Control links and sets to `null` when it goes (read in
  2.1.327's code), puts the agent on the eight-hour clock, the same one as a
  question waiting on you, and a memory warning does not shorten it. Not
  "never": with Remote Control on at launch for every session, deep sleep
  would never run for exactly the people with the most sessions open. Seen on
  this Mac the same day: a slept session woken by a click had its Remote
  Control link again. Not yet seen: the link going to `null` when Remote
  Control is turned off by hand. Turning it off doesn't shorten a clock
  already armed for eight hours; the agent sleeps then, which errs awake.
- **2026-11-19. An agent in the home folder never sleeps.** Claude Code
  never records its trust answer for the home folder ("Yes lasts for this
  session only"; `hasTrustDialogAccepted` stays `false` for `~` in
  `~/.claude.json`, and 2.1.328's own messages say home trust is
  session-only). So a resume there stopped at "Is this a project you
  trust?" instead of coming back. Seen on this Mac: a session slept and
  woken by a click came up at that question for `~`. Any other folder an
  agent already ran in had its answer recorded when it started, so the home
  folder is the one case, and the rule is that one path (by its real path),
  not a copy of Claude's trust lookup, which also walks up to a git root and
  maps a worktree to its main checkout. Answering the question for the
  person was not considered: it is a safety prompt. A home-folder session
  that was already asleep before this still asks once when woken. Nor is it
  restarted to repaint after a light or dark change: that is the same
  restart, and would stop at the same question.
- **2026-11-19. An agent session headed for the home folder gets a folder
  of its own, `~/Wortel/<day>/<n>`.** The other half of the entry above:
  on this Mac 7 of 21 sessions were Claude in `~` (⌘N with Settings'
  command, people using the list as chats), so never sleeping there would
  have kept most of what deep sleep was for. The Codex app does the same for
  a thread with no project (`~/Documents/Codex/<date>/<slug>`, per its
  issue tracker). Decided with the user: agents only (a plain terminal
  still opens at `~`), ⌥⌘N included; `~/Wortel`, not `~/Documents` (a macOS
  permission prompt, and iCloud syncs it) and not hidden (it is where the
  agent's files are); day and number, since Claude files a conversation
  under its folder's path and the folder can never be renamed after the
  session. Trust: a trusted folder covers every folder under it (Claude's
  own lookup outside git, and seen in this Mac's config: twenty folders
  under one trusted `~/Developer`, none asked). So until `~/Wortel` is
  trusted, a Claude session starts in `~/Wortel` itself and Claude asks its
  own question once; Wortel only reads `~/.claude.json`. Rejected: Wortel
  writing the trust record (another app's security setting, in a file every
  running Claude rewrites), and Claude asking in each new folder. Existing
  home sessions were left where they are.
- **2026-11-19. `wortel cd` is back, for the agent only.** Cut on 11-09 with
  Change Directory; back because agent sessions now start in a folder of
  their own on purpose (above), so moving to the project the chat turned
  into is the expected next step, and without it the git panel showed the
  chat folder while the agent worked in Opmaak. No menu item, so the four
  ways in stay four. The agent asks first: `~/Wortel/CLAUDE.md`, written by
  Wortel when missing, tells it to offer the move and run `wortel cd` once
  the person agrees. Built on deep sleep's road rather than restoring the
  old `SessionMove` (about a thousand lines, written before sleep existed):
  wait for the turn to end, end the agent as a sleep does (the selected
  session included), type `cd` and the exact resume, file the row as ⌘O
  would. Claude only. Seen 2026-11-19 with Claude Code 2.1.328 in a test
  copy: told "move this session to b", the agent ran `wortel cd`, was told
  "Not moved yet", finished its reply, quit, and came back in `b` on the
  same conversation (it remembered a word from before), the row filed under
  a new folder "b". In a second session, asked only to work on a README in
  `b`, it offered "Should I move this session to b first?" on its own, the
  guide read from the folder above where it started. Not seen: the hour's
  give-up, a move of a session made by ⌘N in `~/Wortel` itself. The guide
  only reaches agents started under `~/Wortel`: one in a project folder
  told the person a move was impossible and suggested `/add-dir`. Wortel
  doesn't write into a person's own `~/.claude/CLAUDE.md`; a paragraph there
  (when `$WORTEL_SESSION_ID` is set, offer the move, run `wortel cd`) is what
  reaches every session, and it is theirs to add. The guide is also written
  at launch when `~/Wortel` exists, for a folder an earlier build made.
- **2026-11-19. Wortel installs a Claude Code skill, `wortel`.** What the
  `wortel` command can do, for the agent running in a session
  (`Resources/wortel-skill.md`, `AgentSkill`). A skill and not CLAUDE.md:
  only its description is in every conversation, the rest is read when it
  applies. A Mac app has no install step, so it goes in at launch, when
  `~/.claude` exists: once, then kept up to date with each update for as
  long as the file is exactly what Wortel last wrote (a digest in the
  defaults). Edited, it is left alone; deleted, it stays deleted. No menu
  item: deleting the folder is the way to say no. The user's call, against
  "Wortel doesn't write into an agent's own folders" above: a skill is a
  file of Wortel's own in a folder made for them, not a change to the
  person's instructions or settings. Claude Code only; other agents that
  read the same format are not checked yet.
- **2026-12-04. The skill is written when the person says yes, to two
  folders.** The welcome's fourth page asks, and Install writes the same
  file to `~/.claude/skills/wortel` and `~/.agents/skills/wortel`. Read from
  each agent's own docs or source that day: Claude Code reads only
  `~/.claude/skills`; Codex, Pi, OpenCode, Gemini CLI, Amp, Goose, Cline and
  Crush read `~/.agents/skills`, and OpenCode, Amp, Goose and Crush read
  both and keep one quietly. Aider reads neither. Both copies always, the
  owner's choice over "only where an agent on this Mac reads it". The text
  is written for any agent, and says which commands only work for Claude
  Code (`wortel cd`). An install that already had the Claude Code copy
  keeps it and its updates, and is asked for the shared one in the
  popover's Setup section rather than given it silently. Amends the entry
  above, whose "at launch, unasked" stands for those installs only.
- **2026-12-02. An agent runs a dev server itself, in the background; a
  split is for when the person asks.** The skill said a dev server, a watcher
  or a log goes in a split (`wortel split`), and its description named "a dev
  server", so "run the server" loaded the skill and put the server where the
  agent couldn't read it: not whether it came up, not its errors, and it
  couldn't stop or restart it. Now the skill tells the agent to start those
  as a background command of its own, which Wortel already shows in the
  running processes and doesn't count as a busy turn (2026-11-21 above), and
  to use `wortel split` only when the person asks for a split or wants the
  thing to outlive the agent: a background command stops when the
  conversation ends, at the time limit and when the agent is put to sleep.
  A split goes on through those, until it or the session is closed. A
  background command also holds up `wortel cd` (Claude Code says `shell`,
  which reads as waiting, and a move needs a finished agent) and makes
  `wortel close` ask, so the skill says to stop it first. The description
  no longer names a dev server. The user's call.
  Claude Code 2.1.334 can also put a time limit on a background command,
  behind a flag: its Bash tool then says "default 10 minutes, max 2 hours",
  and a server started without a `timeout` was stopped at 10 minutes and
  came back on another port. So the skill says to ask for the longest
  `timeout` and tell the person when it stops, without naming numbers that
  differ per session. Measured with `claude -p` on Opus, the test project's
  skill the only one loaded (`--setting-sources project`) and a `wortel`
  that only logs: "run the dev server" and three other wordings went to a
  split 5 of 5 times with the old skill and 0 of 4 with the new; asked for
  a split, both opened one. With the time limit line, 3 of 4 asked for two
  hours, but 2 of those 3 never loaded the skill, so that is Claude Code's
  own tool text and not the line: most "run the server" requests no longer
  load it at all. The fourth, without the skill, used `nohup`.
- **2026-11-19. From the review of the four above.** `~/Wortel` is used
  only when Wortel made it (a `.made-by-wortel` file): someone's own
  `~/Wortel`, or `~/wortel` on a case-insensitive disk, was about to get a
  guide saying "it is not a project" and day folders inside it. A move has
  a deadline once the agent is ended (two minutes to arrive), is called off
  when the resume gives up or the session closes, and `wortel cd .` cancels
  a waiting one instead of quitting and resuming the agent in place. A move
  waits on the same "working" sleep does, pending debounce included. Smaller:
  Claude's trust is remembered once given instead of `~/.claude.json` read on
  every ⌘N, a second session made while the first is at the trust question
  gets its own folder, `devx claude` counts as Claude, a skill file
  identical to Wortel's but unrecorded (a synced `~/.claude`) is adopted so
  updates still reach it, and a moved row's name is made unique in its new
  folder. Seen again in a test copy with a real Claude: `wortel cd b` then
  `wortel cd .` from the agent left it in `a` ("Move cancelled"); a move of
  the idle agent from outside landed in `b`; a second ask said "Already
  in".

- **2026-12-02. OpenCode resumes its exact conversation, by what it
  reports.** Each of OpenCode V2's status records is one of its
  conversations, by id (`ses_…`), so the session's conversation is the one
  it last reported working or waiting in: nothing is read or guessed while
  it runs, and two sessions in one folder come back each in its own
  (`opencode --session <id>`), where `--continue` brought both back in the
  newest. Its database (`~/.local/share/opencode/opencode.db`) is opened
  read-only and asked three things: which folder a conversation is in (for
  a resume), the start of its last answer (for the banner) and the prompts
  typed to it (for ⌘Y). Tested in a copy of the app with OpenCode 2.4.3 on
  2026-12-02: two sessions in one folder, the keeper killed, each back in
  its own conversation.
- **2026-12-02. A literal environment prefix comes back with the resume.**
  `OPENCODE_CLI_CONFIG_CONTENT='{"tabs":{"mode":"off"}}' opencode` came back
  as `opencode --continue`, tabs on again, because only plain words were
  carried. A `NAME='value'` in single quotes is read back by a shell exactly
  as written, so it is carried too (`AgentCommandLine.isLiteralAssignment`).
  A value with a space or anything to expand is still left out. And quoted
  text after `NAME=` or `--flag=` is no longer taken for a prompt to name
  the session by (`FirstPrompt.fromCommandLine`): the tester's row was named
  after the JSON.
- **2026-12-02. OpenCode V2 is known by all its names.** `opencode2` (its
  second command) and `npx @opencode/cli` (whose last part, `cli`, names
  nothing) are opencode, in all three shells. An opencode 1.x that says
  nothing is told the new version is a new install (`npm i -g
  @opencode/cli`): its own `opencode upgrade` stays on 1.x, and
  `npm i -g opencode-ai` still installs 1.19.6.
- **2026-12-15. Quitting an agent in its folder under `~/Wortel` goes back
  home.** Someone who starts a session at home and quits the agent with
  Ctrl+C was left in `~/Wortel/2026-12-15/1`, a place they never chose,
  while the same quit in `~/Developer` leaves them in `~/Developer`. The
  folder exists only for Claude's trust question, so the shell now goes
  back to where the session started (the start folder, when one is set)
  when an agent ends there, unless the person or `wortel cd` moved it
  first. Done in the shell integration, at the prompt that
  already notices an agent ended, so it works for every agent and shell
  with no `cd` typed into the terminal. Wortel's own endings are told
  apart by status: in one Mac's exit log on 2026-12-15 (Claude Code
  2.1.347), Claude quit with 0 (129 times) or 1, Ctrl-C included, and
  Wortel's sleeps, moves and repaints ended it with 143 (257 times); after any signal but Ctrl-C (a status above 128, 130 aside) the
  shell stays, since a resume is typed where it stands. Considered and left: one shared `~/Wortel` instead of
  `<day>/<n>`, so every chat would share a conversations folder. Resume
  falls back on "the newest conversation in this folder" when no id is
  known, and a shared folder would make that guess wrong more often, for
  no gain the person sees once quitting takes them home. Also left:
  keeping every agent's conversations in one place of Wortel's own, which
  Wortel can't do: each agent files its conversations itself, Claude by
  the folder it runs in.
- **2026-12-17. Grok and Antigravity CLI are known agents, resumed by
  id.** Both report their state (OSC 7501) and asked inside Wortel, so the
  dots worked before they had a name; what knowing them adds is the rest: a
  marker, a name from the first prompt (and Grok's own title), the banner's
  quote, a resume, no Quit button on the agent in the running list,
  `grok`/`agy` in Settings, and their prompts in ⌘Y, read from each one's
  own history file. Each holds its conversation open, so it is
  read from the live process's open files, which is exact whatever moved
  it; the alternative, guessing by start time as for Pi and Codex, is kept
  only as Grok's fallback. `agent`, which Grok's installer also links, is
  not taken as Grok: the Cursor CLI installs the same name. Nor is
  `antigravity` taken as `agy`: it is the Antigravity editor's command,
  which opens a window and returns. Grok starts each MCP server in a
  process group of its own, so a child of `grok` leading its own group,
  other than its shell tool, is counted as the agent's rather than offered
  a Quit (`docs/running-processes.md`).

## Keeper

- **2026-08-09. The keeper passes the pty's descriptor and never forwards
  **Reversed 2026-11-20:** the keeper reads every pty and forwards it; below.
  bytes.** Exactly one reader per pty. Throughput measured the same as a local
  pty (`2f5f2f1`).
- **2026-09-14. Repaint after a reattach by a real size change.** SIGWINCH
  **Gone 2026-11-20:** a reattached terminal is restored, not repainted.
  alone repainted one session in nine (`9eb98e5`).
- **2026-09-17. Terminal modes are recorded by the app and declared again
  **Replaced 2026-11-20:** modes travel in the keeper's snapshot
  (`macos/docs/terminal-modes.md`).
  before the replay.** The keeper cannot do it: while attached, the app is the
  one reading (`cd53f94`, `e14c917`).
- **2026-10-07. The replay is written off the main thread** (`2c3303d`).
- **2026-11-20. The keeper keeps each session's terminal, and the app shows a
  copy.** Every terminal bug of 2026-11-18/20 was in a path that rebuilt a
  terminal in the app: the keeper's 512 KB replay, hibernation's VT dump,
  screens saved at quit, forced repaints. Each could land at the wrong size or
  moment, and an agent never redraws its history, so the damage stayed. Now
  the keeper reads every pty, always, into a libghostty-vt terminal per
  session at the pty's own size, and the app's surface is restored from an
  exact snapshot of it (Wortel's Ghostty patch,
  `ghostty_surface_restore_snapshot`) and fed the same bytes over a framed
  channel. Nothing is replayed, saved or repainted; `ReplayAnswers`,
  `SavedScreens`, the hibernation dump and the forced repaints are gone. The
  keeper answers the program's queries, with or without the app; the
  surface answers nothing. Options weighed: the keeper rendering into an
  IOSurface, and the app rendering a state it does not own; libghostty offers
  neither without forking its renderer. Measured on Release builds: `cat` of
  64 MB through a shown session 99 to 110 MB/s against 97 to 103 before (the
  keeper parses in parallel), 0.46 s more CPU per 64 MB in the keeper; a
  keystroke's round trip 42 µs at the median against 28; the keeper 0.5 MB a
  session idle, a full 10 MB scrollback compressed to about 2 MB once quiet.
  Verified with `macos/scripts/try-app-crash.sh` (an agent drawing in place
  through a `kill -9`, a quit and a dropped terminal, read back exactly) and
  real vim, Codex, Pi and Claude Code through a `kill -9`. **What it costs:** a
  keeper crash now loses the terminals as well as the shells (accepted;
  saving snapshots to disk is the follow-up if it matters).
- **2026-11-20. Protocol "2", and the update that brought it ended every shell,
  once.** A protocol 1 keeper cannot serve an app that no longer reads the pty.
  Moving running sessions onto a new keeper live (passing each pty across,
  then `SIGKILL` to the old one) was weighed and not chosen: the person chose a
  clean restart over migration code, with agents resumed by their exact
  conversation and the release note saying so.
- **2026-11-20. Ghostty is built here, from source.** The snapshot format is only
  defined within one Ghostty commit, so the app's GhosttyKit and the keeper's
  libghostty-vt are built from one patched tree (`macos/scripts/build-ghostty.sh`:
  Ghostty `5ebe501`, libghostty-spm's patch stack, Wortel's patch). Moving from
  Ghostty 1.3.1 changed the old rebuild paths' results (a replayed in-place
  drawing gained three stray lines), so the upgrade ships only with the
  keeper's terminal. `scrollback-limit-bytes` is pinned at 1.3's 10 MB.
  **A keeper of another Ghostty commit is replaced**, like one of another
  protocol (it reports its commit in `ping`): its snapshots would not read,
  and a keeper holding sessions outlives an update. So any release that
  moves Ghostty restarts running shells once, agents resumed; say so in its
  note.
- **2026-11-25. Ghostty is moved to its tags, and a weekly check says when.**
  Nothing told anyone a Ghostty fix existed: the pin was moved when someone
  remembered. `.github/workflows/ghostty-watch.yml` (Linux, Mondays; the work
  is `macos/scripts/ghostty-watch.sh` and `ghostty-news.py`) keeps one issue
  with what changed since the pin that reaches Wortel, sorted by what each
  change asks for, and opens a draft pull request for the newest `v*` or
  `vt-*` tag past the pin (one, if two came in a week) that moves only the
  pin, with `macos.yml` started on it. That run is linked in a comment on
  the pull request: one started by workflow_dispatch is on the commit but
  not in the pull request's checks (pull request 4, the first). A token of
  its own would make the pull request's own CI run, at the cost of a secret
  to keep; the link was enough. Tags rather
  than Ghostty's main branch: every move restarts the user's shells once
  (above) and needs the review in the `update-ghostty` skill, so it is done
  at the points upstream calls stable, or at once for a security fix. The
  review is not automated on purpose: the move to 5ebe501 built and passed
  every test and still shipped dead links, because a callback's answer and
  two defaults had changed meaning. The report names no Ghostty pull request
  as `#n` or by link: this repository is public, and each mention would land
  in that pull request's timeline every week. An advisory counts only when
  the fix it names is not in the pin: Ghostty publishes them hours after the
  release that fixes them, so the date alone reported fixes Wortel had.
  Renovate was not used: it can follow a git ref, but not sort the changes
  or open the issue, and it would be a second place the rules live.
- **2026-11-20. A quiet terminal's scrollback is compressed by the keeper**,
  after a 15 s look that finds it unchanged. 108 MB to 23 MB for ten full
  scrollbacks; decompressed when touched.
- **2026-11-20. The agent status question (`OSC 7501 ; ?`) is the keeper's to
  answer, not the app's.** The app answered it at first, as it had before the
  keeper kept the terminal. But the keeper now answers everything else, at
  once, and Claude Code sends DA1 right behind its question and reads a DA1
  answer that comes first as "no". The app's answer, a round trip later, came
  second every time it was measured, and agents started in a dropped terminal
  or resumed from sleep stayed silent and showed the "update Claude Code"
  triangle. libghostty-vt answers it itself, in order, once a
  `program_status` callback is set. Its reply lists the states and kinds
  rather than the bare `?` Wortel sent; the lists are the same ones. A side
  effect: an agent started while Wortel is closed is answered too.
- **2026-11-20. A keeper that ends on a signal kills its shells; one replaced
  by the app has its shells killed by the app first.** **Replaced the same day,
  below:** a killed shell never saves its history. The protocol 2 update
  resumed none of the agents that were running: four of four lost in a copy
  going from 2026.47.2 to this build, and seven sessions on a real machine.
  The old keeper hung its shells up, each agent ended cleanly, its shell
  reached a prompt, and the prompt hook removed the agent's marker, as when
  the person quits it. A second cause in the same place: a busy agent took
  two seconds to end, and the app, restoring meanwhile, saw it running and
  owed it nothing. With the shell killed first, the marker stays, and an agent
  whose shell is dead counts as gone however long it takes to exit. Closing
  one session still hangs it up: that is the person's choice, and nothing is
  owed. Verified with four real Claude Codes across the update and across a
  keeper stopped while the app was closed: four of four resumed both times.
- **2026-11-20. An agent that never wrote its conversation starts afresh; a
  saved id for this run beats a guess by start time.** With that fix, four
  Claudes opened in one folder, one used, all came back in the used one's
  conversation. The three unused ones had never written theirs (Claude writes
  its transcript at the first message, though its process file names the id
  from the start), so the next evidence was tried: a transcript born within two
  minutes of their start, which was the used one's, and failing that "continue
  the latest", which is too. Now what the agent said it was in decides; one
  never written means it starts again with its own command line. And the id
  saved at quit is used before the start-time guess, but only for the same
  run, by its start time (`runningStartedAt`, new), so a crash that left a
  marker for a later run still falls through to the guess. Verified: the same
  four, across the update and a keeper stop, came back one in its own
  conversation and three started afresh; then, with a second one used, two
  in their own.
- **2026-11-20. The agent under a shell is the match nearest the shell.**
  Claude Code runs its helpers (its grep) as its own binary, whose path names
  `claude` too, and `AgentLiveness.locate` took the first match in the process
  table, which lists the newest first: during a turn, a helper. A helper has
  no `~/.claude/sessions/<pid>.json`, so the conversation went unread exactly
  when it is read, and a session started with a bare `claude --resume` was
  saved with the id Claude has before a conversation is picked, never
  written, and came back to the picker. Measured on the live session: the
  helper before, Claude itself and its conversation after.
- **2026-11-20. Shells are hung up as always, and the agents' markers are put
  back after.** Replaces killing the shells outright, which a review found
  costs every session's command history at each update and logout (zsh and
  bash write it as they exit; macOS's `/etc/zshrc` appends nothing before
  that) and leaves background jobs running without their shell. Now the
  keeper ending on a signal, and the app replacing an older keeper, read every
  agent marker, end the shells the polite way, wait for them (3 s at most,
  past the SIGKILL `PtyHost.stop` sends at two), and put back each marker a
  last prompt removed, never over one that is there (`AgentMarkerHold`).
  The same review, also fixed: of several processes naming Claude, the one
  with its own process file is the agent, so a wrapper (`caffeinate -i
  claude`) is passed over as a helper is; a fresh start drops `--continue`
  and `--resume`; a session restored with no marker is not given the
  start-time guess; a terminal still being restored is not dropped, and
  closing one tells whoever waits on it.
  A second review then found the wait was for `login`, which the keeper forks,
  while an interactive zsh puts itself in a process group of its own,
  outlives `login`, and reaches its last prompt after: the markers were put
  back too early and removed again. The wait is now for the shells the held
  markers name (`shellpid=`), 5 s at most. The test's stand-in shell had the
  same blind spot (`sh -c` stays in `login`'s group); it is now shaped like
  zsh, and failed before the change.
- **2026-10-07. Tried and dropped, twice: moving the keeper out of the app's
  reach.** As a launchd agent, then as a background-only helper app. The Dock
  still offered "Stop Running in Background" both times. Real separation needs
  private API, which is not used. The answer is recovery (`da09bc4`/`0066004`,
  `6a09af8`/`3500073`, `198a870`).
- **2026-10-07. The protocol version stays "1".** A bump ends every running
  **Bumped 2026-11-20 to "2"**, on purpose; below.
  shell on update. Every addition is optional, both ways (`c9b9713`).
- **2026-10-08. A keeper holding shells is never replaced because a ping
  failed or its build is older.** Only when it answers and names another
  protocol.

## Worktrees

`macos/docs/worktrees.md` is the full record, with the survey behind it.

- **2026-08-07. Worktrees live outside the repository by default**, in
  `~/.wortel/worktrees`. A repository can name another place with
  `wortel.worktreePath` (`7d8d057`). Removal is never forced (`205a1da`).
- **2026-08-10. A new branch forks from the default branch's remote ref**, not
  from where you stand. `--from HEAD` stacks on purpose (`698ce52`, `323d4a6`).
- **2026-10-06. Cleanup inspects first, moves to the Trash, and never runs
  `git worktree prune`**, which would forget a worktree on an unmounted volume
  (`0949df6`).
- **2026-10-14. Ownership is a recorded marker, not a path.** Wortel removes
  only what it made, and never locks a worktree. The old default paths still
  count, for worktrees made before the marker (`614c303`).
- **2026-10-14. Closing a worktree session archives it**, into its own file, so
  an older build never starts it as a live shell (`af02d49`).
- **2026-10-27. ⇧⌘N has its sheet back**, with Return as the instant path. It
  was sheetless for two weeks, and choosing the base and the place was missed
  (`e1ec96b`, `7d8d057`).
- **2026-10-14. Pull requests are plain git refs.** No `gh` (`36f4a57`).
- **Dropped on purpose:** a Spotlight exclusion marker, a Time Machine
  exclusion (worktrees hold uncommitted work), diff stats on rows (git per row).

## Git panel

- **2026-07-15. `git log` runs without `--topo-order`** and the window is
  re-sorted in-process: 870 ms against 20 ms on a large repository. Adding the
  flag back "for correctness" is the trap (`283d943`).
- **2026-07-15. History is read-only and HEAD-only. Checkout never forces**
  (`96d8a5f`, `c5fd8d7`).
- **2026-09-14. Pull is fast-forward only.** There is no conflict UI
  (`ace5ace`).
- **2026-11-24. `check-ignore` runs without `GIT_LITERAL_PATHSPECS`.** Every
  git has had it since `45f5f2a` (2026-11-09: a path with brackets means
  that file only), and `check-ignore` refuses the `literal` magic outright,
  so from then nothing was ever reported ignored: the Files pane stopped
  greying ignored files. It reads each line as one path, never a glob, so
  leaving it out for this one command names no other file. Pinned by
  `FileListingTests.testCheckIgnoreAnswers`.
- **2026-10-06. Only the repository on screen does git work.** Every git gets
  `core.fsmonitor=false`. Other worktrees are read when asked, never on a timer
  (`c20f403`, `9b366bb`).
- **2026-10-06. git runs in its own process group with a time limit**
  (`bf6d719`).
- **2026-10-13. Tried and dropped: a pull-request button.** It made a network
  call every minute (`c80edaf`, `3c0646b`).
- **2026-10-21. The panes show the session's own folder**, not where its shell
  or its agent has gone inside the same repository (`8ffb707`, `c704b8a`).
- **2026-11-21. Every diff git prints for us is git's own:
  `--no-ext-diff --no-textconv`.** git runs in any folder a terminal reports
  (OSC 7, which any output can send), and a repository's config can name a
  program for git to run on a diff. A binary file shows as binary even where
  the user configured a textconv for it; that is the price. Filter and merge
  drivers (`git status`, `merge-tree`) can't be turned off by a flag and are
  not covered.
- **2026-11-21. Every git we run gets `log.showSignature=false`**, so a
  repository can't make `log` and `show` start its own `gpg.program`.
  `gpg.program` is not blanked: the Commit button signs with the user's. The
  filter-driver gap stays, as for any git-aware prompt
  (`macos/docs/architecture/git-panel.md`).
- **2026-11-23. Git is never started on a Mac that has none.** `/usr/bin/git`
  is always there, and without Xcode or Apple's command line tools it is a
  stub that raises macOS's installer. Wortel runs git unasked (a row's
  branch, the Changes pane), so that dialog would have come at a moment
  nobody chose. Whether git can run is read from the disk first
  (`DeveloperTools`, the way `xcode-select` resolves a developer directory),
  and while it can't, the git panes say "Git is not installed" with an
  Install… button and the permissions popover has a Git row. Both open
  Apple's own installer (`xcode-select --install`): Wortel downloads and
  installs nothing itself. A git of the person's own (Nix, MacPorts) is used
  when Apple's is absent. One more state, for an Xcode that was selected
  and then deleted: the tools are on the disk, git fails on the selection,
  and the installer only says "already installed". There the button is Fix,
  and it types `sudo xcode-select --reset` on a prompt for the person to
  run, since it needs an administrator. That runs inside Wortel, so for a
  few minutes after it the disk is read every two seconds: nothing else
  would tell the panes it worked. Not reproduced on a Mac without the tools: the
  detection is tested, the stub's dialog is Apple's documented behaviour.

- **2026-11-24. The diff under the Changes list can be put away**: drag its
  divider to the bottom (less than the diff's 120pt minimum left, it snaps
  shut) or untick View ▸ Show Diff in Changes; both are the same switch. A
  checkmark, not a Settings row, because it is flipped while working. While
  it's hidden a selected row runs no `git diff` (`StoredFlag.changesDiff`,
  checked in `GitRepoModel.loadDiff`). It was kept rather than removed for
  reading a diff without the main area changing.

## Files, previews, browser

`macos/docs/file-preview.md` is the full record.

- **2026-07-31. The file tree is read-only and lists only expanded
  directories**, with one watch per open directory. Move to Trash is the one
  exception, because `rm` has no Trash (`93e1ddb`, `45a2d8c`).
- **2026-08-06. Tried and dropped: a preview that follows the selection, with
  a pin.** Two gestures made three states.
- **2026-08-07. Tried and dropped: a TextKit Markdown renderer.** It won
  selection across blocks and lost everything else (`5681398`).
- **2026-08-10. Remote images in Markdown are not fetched, and links go
  through a scheme allowlist** (`6717464`).
- **2026-11-19. A ⌘-clicked path in a terminal is resolved by the app and
  opens in the preview**, at its line: against the terminal's folder, the
  session's, their repository roots and one folder below (only when a single
  folder has it, never a guess between two), with sentence punctuation and
  `:line` taken off. Relative paths from agents opened nothing before, and
  any other file went to its default app, where a click could run a script.
  A `localhost` address opens in a tab beside the terminal unless servers
  go to the browser (Settings). "Open in" a file's editor uses its default
  app, so there is no editor setting. Tried and dropped the same day: a menu
  on a right-clicked link. libghostty finds links only for ⌘-click, so the
  app had to read the cell under the pointer itself, the menu didn't appear
  when tried, and ⌘-click plus the editor button already cover it.
- **2026-11-23. Every ⌘-clicked link in a terminal is opened by the app**, not
  handed back to libghostty. Its Oct 2026 change makes the macOS fallback
  refuse matched URLs and OSC 8 links, so in 2026.47.4 no web link opened.
  Web and mail links open directly; another app's scheme asks first, as a
  page's does; a link with hidden characters does nothing.
- **2026-11-24. A link an agent broke over rows is put back together by the
  app, from the rows around the click, not by a patch to Ghostty.** Agents
  wrap their own text, so a long path arrives as two rows with a line break
  and an indent, and libghostty matches one row: the click opened half a
  path, or nothing. A path is joined only when the join exists on disk, which
  is what makes joining safe. cmux patched its Ghostty to join rows that end
  in certain punctuation instead, and has open bugs for each shape that rule
  misses (a break inside a `%XX`, an indented row; its #8583, #9866,
  #24990). Web addresses have no disk to ask, so a row is only followed when
  it was full, and an OSC 8 link (Claude Code's and Codex's prose) is left
  as the program tagged it. Cost: on ⌘-hover a half libghostty doesn't match
  shows no underline, though the click opens it.
- **2026-11-23. A selection goes to a pasteboard of Wortel's own.** Ghostty's
  1.4 defaults on macOS (`copy-on-select = primary`, `middle-click-action =
  primary-paste`) only work with a selection clipboard, so Wortel has one, as
  Ghostty.app does: selecting no longer replaces what ⌘C copied, and a middle
  click pastes the selection. Until 2026.47.4 a selection went to the system
  clipboard because the old Ghostty fell back to it, not because it was
  chosen; on the new one it went nowhere. When Claude Code has the mouse it
  copies a selection itself (OSC 52), which still reaches the clipboard.
- **2026-11-09. A page or a document never opens another app without a yes**
  (`fd2d45c`).
- **2026-09-29. Files and browsers are tabs.** The Markdown preview moved from
  the column to a window to a tab. The browser was a pane, was removed as
  unused after six days, and came back as a tab. The separate browser window
  was dropped (`0e13607`, `6ee3e30`, `09ce308`).
- **2026-11-17. A file opens in the main area until you put one elsewhere.**
  The column was the default, and the habit is per session, so every new
  session sent files back to the narrow column. Now a file starts in the main
  area, dragging one onto a row (between rows, out of a list, or a preview
  window docking) teaches where files go, and ⌥ means "the other place"
  rather than "the main area". The habit stays per session.
  Browsers still start in the column, beside what they show.
  **Until 2026-11-26.** Since the splits (released in 2026.50.1)
  nothing teaches where files or browsers go any more. A file opens beside the
  terminal's tab and a browser in the split beside, every time (the first
  entry of "Window, terminal and keys", at its end). ⌥ still means the
  other place.
- **2026-11-16. A preview window has the main window's chrome**: its own 40pt
  row on the glass, the file tab's header in it, and a file button of its own
  in place of the system's proxy icon. No system window tabs for previews.
- **2026-11-16. A file tab dragged out of the window becomes a preview
  window** where it's let go, as Safari's tabs do, and a preview window
  dragged by its row onto a tab row becomes a tab again. Files only:
  terminals and browsers have no window of their own. Only the rows take a
  window, never the drop zones, so moving one over the main window does
  nothing.
- **2026-11-13. Markdown front matter renders as a YAML code block**, not as
  a table like GitHub's (front matter nests) and not hidden (it is part of the
  file). Detection is strict, because `---` is also a rule and a setext
  underline.
- **2026-11-21. A browser tab hands only a web address to another app.** A
  page's response the tab can't show went to `NSWorkspace.open` whatever its
  scheme, so a local page linking to a `.command` file would have run it.
  Now `http` and `https` go to the browser, a `file:` is shown in the
  Finder, and anything else stays put. `mailto:` never reaches this point:
  it is asked about before it loads (2026-11-09).
  **2026-11-27:** the header's Open in Your Browser had the same hole, on a
  tab showing a file (a tab follows a page's link to `./run.command`). A
  file now goes to the default browser named as the app to open it with,
  and to the Finder when there is none or it is Wortel.
- **2026-11-25. An `.html` file opens as the page it makes, in a browser
  tab**, from `wortel open` and a ⌘-clicked path, and loads again when the
  file changes on disk. A browser tab and not a Rendered mode of the file
  tab (as Markdown has): the page needs links, scripts, the inspector, and
  later mark-up and an agent's commands, which are a browser tab's. Files,
  Changes and ⌘P still open the file's own tab, because those lists are for
  reading a change and the preview tab only works with file tabs; that tab
  has an "Open as Page" button. `index.html:42` is the file at its line.
  This is the one place a ⌘-click runs what a file holds: the page's scripts
  run, in WebKit's sandboxed process, as a page behind a ⌘-clicked
  `localhost` link's do. It was weighed against the 2026-11-19 rule that a
  click never launches anything. That rule is about a program started as
  you (a `.command` in Terminal); a page can't do that. Measured 2026-11-25:
  a page opened from a file could not read another file, beside it or
  elsewhere, by `fetch`, `XMLHttpRequest` or a frame. What it can do is
  what any page can: use the network, and so tell a server it was opened.
  Not done: a store of its own without the tab's sign-ins, scripts off, or
  read access cut to the file's folder (a page then loses a stylesheet one
  folder up). The spike for phase 3 looks at a separate store anyway.
- **2026-11-27. What a local page names is watched wherever it is, if it is
  a file or a folder.** A page naming a FIFO or a serial port froze the app,
  and again at each launch: `open` on one never returns. The fix is the
  path's type (a stat first, and `O_NONBLOCK`), not a limit to the page's
  own folder, which was weighed and left out: a page loads `../style.css`,
  and its reload on a change there would be lost.
- **2026-11-25. A page's source shows in the same tab, behind a Page ·
  Source switch**, chosen by the owner over a file tab opened beside it.
  Nothing moves but the content: no second tab, the switch is under the
  pointer both ways, and the page stays loaded under the source. The cost is
  two places a file's text can show (this, and its file tab), and no Diff
  here: the diff is the file tab's, from Changes.
- **2026-11-25. The address field takes a file.** `file:` was refused there
  with the other non-web schemes (2026-09-29). A tab shows files now, the
  field shows the file it is on, and only a person types in it. Scripts
  (`javascript:`, `data:`) are still refused.
- **2026-11-25. A download in a browser tab is saved to `~/Downloads`, and
  nothing downloaded is opened.** This replaces the 2026-11-21 rule for web
  addresses: a response a tab couldn't show went to the default browser,
  which is signed out of the site that offered the file. A `file:` is still
  only shown in the Finder. The list is a button in the tab's header with a
  popover, as Safari has, chosen over a line under the page (no way back to
  an earlier download) and over no sign at all (a click on a download link
  looked like nothing happened). One list for the app, not saved: a history
  of downloads is a browser's job, and the files are in the folder. No
  question before a download, as the browser plan decided for an agent's
  shell: asking adds no safety when nothing is opened. A partial file from a
  stopped or failed download is removed, not moved to the Trash: Wortel made
  it seconds ago and it is half a file.
  **2026-11-27:** that partial file is now `<name>.download` until the
  download finishes, as Safari's is, and only a `.download` is ever removed,
  the one that download was given. A name a server suggests loses a
  `.download` ending, so it can't be another download's unfinished file.
  A quit or a crash mid-download had left a truncated file under the real
  name, and a failed download sharing a name with a running one deleted
  the other's file. One left by a quit stays where it is, and its name says
  what it is.
- **2026-11-26. A `download` link in a frame from another site saves
  nothing.** A response from such a frame was already refused; a link with
  the `download` attribute was not, and a frame can click its own link from
  script with no person involved, so the rule had a way round it. The link
  is now held to the same rule, by the frame it is in and not by where it
  points: a frame from another site can point a link at the page's own host.
  It is cancelled, not loaded instead. The cost is a real download button
  inside another site's embed, which does nothing; the file is a click away
  on that site itself.
- **2026-11-25. Find in a page is WebKit's public find behind the file tab's
  own bar**, with Safari's keys (⌘F, ⌘G, ⇧⌘G, ⌘E). One find bar in the app,
  not the system's `NSTextFinder` bar beside Wortel's. The cost is the count:
  the public call says found or not, so a page's bar says "Not found" where
  a file's says "3 of 12". The count and every match lit at once are behind
  private calls (`_countStringMatches`), left out for the reason the plan
  leaves out a view of network requests. ⌘F reaches the page in front from
  the terminal, as ⌘R does.
- **2026-11-24. A preview tab: a file looked at from Changes or Files while
  a file is in front takes the place of the one before it**, in one tab with
  an italic title, as in Xcode and VS Code. A click or ↑/↓ in the list does
  it, Space opens it (Finder's key) or closes it when it's in front, and so
  does a double-click in the list, from anywhere: a double-click that opened
  a kept tab made the next click open a second tab beside it. A double-click
  on the file the preview already shows keeps it, as in VS Code (with a
  file in front that is any double-click, since its first click put the file
  there); so do a double-click on the italic tab, a drag, or Open in the
  row's menu. With the
  terminal (or a page) in front a click only selects: the main area also
  holds the agent you're watching, and a click to stage a file must not
  cover it. Why this isn't the follow-the-selection window dropped on
  2026-08-06: that was a window with a pin, and nothing on screen said which
  window would change; here the italic title says it, it's the convention
  people already have from their editors, and it never comes up over a
  terminal by itself. Selecting several rows never moves it. After a
  relaunch it is an ordinary tab (`WorkspaceTabs.peek`).
- **2026-11-24. ⌘P finds files, close to Zed's file finder.** Once something
  is typed, a Files section sits under the sessions and over the commands;
  with nothing typed ⌘P is as it was, so ⌘P then Return still goes back. In a
  repository the list is git's index (`ls-files`: 20 ms for the Linux tree's
  97k files, no walk), plus the untracked files the git panel's status
  already has, or one `ls-files --others` the first time, queued behind the
  other background scans. Zed walks repositories too; with several worktrees
  of a 500k-file monorepo open, where `git status` takes 7 s, each would pay
  that walk. Elsewhere it is Zed's walk: five levels, VCS folders and
  `node_modules` skipped, no symlinks, a repository inside listed by git, and
  never from `/`, the home folder or a volume's top. Kept live by FSEvents,
  one changed folder re-read at a time. Matching is fzf's v2 scoring with
  the file name a tier above the path (VS Code's and Zed's rule): measured
  optimised at 487k paths, 1 to 12 ms a key. Debug builds are about 40 times
  slower at this, which only shows on a repository that size.
- **2026-11-25. Mark-up: point at what a preview shows, write one sentence,
  copy it.** One mode for every preview (a page first; source, a diff,
  Markdown and an image next), turned on from the preview's own header or
  View ▸ Mark Up. A click picks an element of a page, a drag draws, each mark
  is a picture and a chip in the note. Return copies plain text with the
  paths of the pictures and a details file. It copies, and neither types
  into a terminal nor sends: the person pastes it where they want, into
  this session's agent, another one, or an issue, and a copy cannot land in
  a question an agent is asking. That is also what keeps the note bar on
  the right side of "no AI chat box of its own" (`docs/product.md`): it
  talks to nobody. `macos/docs/architecture/mark-up.md` has how it is
  built.
- **2026-11-25. The marks are a native view over the preview, not a script
  in the page.** cmux draws its marks inside the page; so would have been
  quicker here. A layer of the app's own cannot be broken by a page or
  change one, is in no picture of the page by accident, and is one piece of
  code for every kind of preview, with an adapter each for where a mark is
  and how a picture is taken. The cost was expected to be a mark trailing a
  scrolling page, since WebKit scrolls in another process. Measured, a
  report reaches the app 0.6 ms after its scroll event on an idle page and
  as late as the page stalls on a busy one (41 ms with 40 ms stalls). So
  marks follow the page's reports and are drawn faint only while one is
  owed for more than 50 ms. Drawing them faint on every scroll was planned
  and dropped once the number was in.
- **2026-11-25. No lock on the header while marks exist.** When the preview
  goes elsewhere (a new address, a reload, a route change, Page · Source,
  a closed tab) mark-up ends and the marks and the note are dropped, without
  asking. cmux does the same. Switching the header's controls off while
  marks exist was the first proposal: it protects a sentence from a stray
  ⌘R, but it is extra code on top of this rule and not instead of it, since
  a page navigates by itself and nothing can lock that. One thing does
  wait: Wortel's own reload of a page whose file changed, which would
  otherwise wipe a note mid-sentence for an edit the agent made.
- **2026-11-25. After a copy the note is still there.** Return copies and
  turns mark-up off; turning it on again finds the marks and the sentence,
  until the preview goes elsewhere. The owner's choice over a clean start
  each time, which was the recommendation (by then the agent has usually
  changed the page). It lets a note be copied again or added to. ⌘A then ⌫
  clears it.
- **2026-11-25. The picture of the whole is the whole page.** Every mark
  drawn on one picture of the page from top to bottom, as cmux has, chosen
  by the owner over a picture of what is in view at Return. cmux scrolls the
  page tile by tile and stitches. Here `WKWebView.createPDF` gives the whole
  page without scrolling it (measured: a 6,000pt page in 8 ms, the part
  below the fold included), so nothing moves while it is taken. 1,600
  pixels wide at most; past 12 screens tall it is the stretch around the
  marks, and says so.
- **2026-11-25. A mark has a colour and a number.** Its badge on the
  preview and its chip in the note carry the same number, and a drawn area
  is "area 2" in what is copied. cmux ties them by colour alone, from 14
  colours. Here the colours are the system's, seven before they repeat (the
  Finder's tag order, without yellow, which cannot be read as a line on
  white), so the number is what holds after the seventh mark and for an eye
  that cannot tell the colours apart.
- **2026-11-25. A note's pictures go in the app's cache folder and are
  removed after seven days.** `~/Library/Caches/<bundle id>/Markup/<day>/<n>/`:
  no space in the path, no macOS permission question, and macOS does not
  empty it by itself, which it does the temp folder (at a restart, and
  after three days). A pasted image goes after one day because its path is
  typed straight into a prompt; a note is copied and may be pasted later.
  Swept at launch and whenever a new note's folder is made. cmux keeps the
  newest 100 files instead; a count leaves months-old pictures until more
  are made. Removed, not moved to the Trash, as the pasted images are:
  Wortel made every file there, nobody but an agent reading a path was
  meant to open one, and a Trash filling with week-old screenshots helps
  nobody. This is the one kind of removal the rule "Trash rather than
  `rm`" leaves out (`AGENTS.md`).
- **2026-12-01. Space held while drawing a mark carries it.** The owner,
  after the same move in design tools: move the mark you are drawing without letting go. Held
  mid-drag, the box keeps its size, the arrow its length and angle and the
  pen's line its shape, and they follow the pointer; let go of Space and
  the drag draws on from there. Only a Space that went down in the press
  carries. The keyboard is the note's while marking up, so Space is heard
  by a local key monitor that lives from the press until Space comes up,
  past the mouse-up: a key held a moment longer than the button repeats,
  and each repeat typed a space into the note. Not built: Space held
  *before* a press panning, as a design tool's canvas does (mark-up has
  no canvas to pan).
  The monitor alone was not enough: the text input system hands the same
  key to the note and types its space whatever the monitor returned (every
  press and repeat, measured with a log of each change to the note), so
  the note now refuses the one space typed while a Space the layer took is
  down. A Space already held when the press began used to be the note's,
  which typed a row of spaces during the drag; its repeats are taken too,
  and it carries nothing. ⌘, ⌃, ⌥ and Globe with Space stay the system's,
  repeats included.
  `macos/docs/architecture/mark-up.md`, "The tools".
- **2026-11-25. Mark Up is ⇧⌘M.** Preview's own key for its Markup toolbar
  is ⇧⌘A, which is Select All in a terminal here. cmux uses ⌃⌥⌘D. M is
  free in Wortel and on no Mac convention.
- **2026-11-25. Mark-up is built in two stages, pages first.** The plan
  asked how many kinds of view the layer has to sit over, and to split by
  kind past two. There are four that can be marked up (a web view, a table,
  a lazy SwiftUI stack, an image view) and one that cannot (Quick Look). So
  the first stage is everything shared and the page, and the second is the
  file tab and the preview window. Not built, with the reason: arrow keys
  to an element's parent or child (the note has the keyboard, and the
  arrows move its caret; a container is picked by its padding or by a drag
  around it).
- **2026-11-25. Mark-up has tools after all: a pen, a box, an arrow, a
  highlighter and Move.** The plan said no tools: a click picks, a drag
  draws, and nothing to switch between. That held for a day. Having used
  it, the owner asked for more than a freehand line, and a hand draws a
  box and an arrow badly. So the pen stays what a drag does by default and
  a click still picks with any pen in hand; the tools add shapes, they do
  not replace the gesture. They sit in a row inside the note bar, under
  the text with Copy at the other end, the owner's choice over one row
  beside the text (which squeezes the words in a narrow column) and over
  the preview's header (full already, and far from the drawing). Shift
  straightens whichever is in hand. Moving a drawing is a fifth tool, the
  owner's choice over dragging it by its number badge, which was the
  recommendation: a tool is what drawing apps have taught. Text on the
  preview was offered and not taken: the note holds the words.
- **2026-11-25. With Move in hand a drawing is selected and resized, the
  way tldraw's select tool does it, less most of it.** Asked for by the
  owner, who named tldraw as the thing to learn from. Taken from its
  source: select at the press and change nothing until the press has
  travelled 4pt; corner handles that scale about the opposite corner,
  Shift for proportions, Option for the middle, mirroring past the
  corner; an arrow has only its two ends and no box; one handle where
  four would crowd; Esc mid-drag puts back exactly what was there, and
  one Esc is one step. Left out: rotation, handles on the sides, nudging
  with the arrow keys (the keyboard is in the note), dragging out a copy,
  snapping guides, arrow bends, and returning to Move after each shape
  (tldraw does for a box and an arrow; here the pen in hand stays in
  hand, since a note usually has several marks of one kind). A handle is
  taken from 20pt around, larger than tldraw's 12, because it is used
  over a busy page and not a blank canvas.
- **2026-11-25. The note bar is the system's glass, where there is glass.**
  `docs/brand.md` says never glass for its own sake, and the rest of the
  app's glass is the window's own material under the frame. The note bar
  is the case Apple's guidance names: a control surface floating over
  content, which on macOS 26 and later is what glass is for ("a distinct
  functional layer for controls and navigation", and for larger pieces a
  rounded rectangle, not a capsule). So the bar keeps its shape and takes
  the system's material, its edge and its shadow, and adds none of its
  own. What Messages' own compose field measures was looked for and is
  published nowhere; nothing here is copied from it by number. Before
  macOS 26 the bar is the popover material with an edge and a shadow.
- **2026-11-25. The note bar is not glass after all: a card with a ground,
  a hairline and a shadow.** The entry above held for a day. On glass the
  owner could not read the note over a README (the page's text came
  through behind it), and after a near-opaque ground was put inside the
  glass, still found the bar's edges soft. Glass's rim is a lit, blurred
  edge by design, and nothing public sharpens it. So the bar is the
  popover material, a ground of the page's raised colour at 86%, one line
  of one screen pixel at 16% and a shadow, all cut by one shape. What was
  kept from the glass day: the larger size, the 16pt corners, Copy as the
  one tinted thing.
- **2026-11-25. The box is the tool in hand to begin with, and it is
  dashed.** The pen was first because a freehand drag was all there was
  before there were tools. Asked by the owner whether the box should be:
  yes. Most marks say "this area", a box says it exactly, and a picture of
  a rectangle is easier for an agent to read than a loop. Dashed, the
  owner's idea, which also settles something that was wrong before: a
  picked element is outlined solid, and a drawn box in a solid line looked
  the same. The pen is one click away, second in the row.
- **2026-11-25. A box is a solid line again.** The dashes held for a day.
  The owner tried the dashed box and preferred the solid line it was
  before, having seen both. So a box is the pen's 3pt solid line again; it
  is still first in the row and in hand to begin with. The cost is what
  the dashes were for: a drawn box and a picked element are both solid
  rounded rectangles in the mark's colour. What still tells them apart, in
  how each is drawn: an element's outline is 2pt and hugs the element from
  just outside it, with its badge on the element's top-left corner; a box
  is 3pt, where the hand put it, with its badge where the drag began. And
  the chip says which: an element by its name, a box by the word "box".
- **2026-11-25. Shift does not square a box.** Shift while drawing a box
  made it a square. The owner: holding Shift for an area has no purpose, a
  rectangle is fine. It now does nothing to a box being drawn, and still
  straightens the pen, the highlighter and the arrow. Resizing a box by a
  handle is not drawing one: there Shift still keeps the proportions,
  which is the system's convention for resizing.
- **2026-11-25. A click on an element already picked selects its chip.**
  A second click on the same element made a second mark with a second
  number on top of the first. It now makes no mark and uses no number;
  the mark's chip is selected in the note, as a click on the chip would
  select it, without bringing anything into view (it was just clicked).
  Only a mark made by picking counts: an element a drawing is tied to can
  still be picked, since the drawing says "this area" and the pick "this
  element". A picked mark whose chip was deleted does not count.
- **2026-11-25. A selected chip is drawn as a selected token, and the
  pointer over it is the arrow.** A chip was selected as a character is,
  and the system painted its selection block behind it, taller and wider
  than the capsule. The owner did not like it. A selected chip is now
  solid in its mark's colour with its words on it, as Mail's address
  tokens are, with no selection behind it; words around it keep the
  system's highlight. White words where white has 3:1 on the colour, black
  where it does not (orange, green and teal, light and dark). What
  selection means is unchanged. Over a chip the pointer is the arrow, the
  owner's call: a chip is clicked, not edited.
- **2026-11-25. Over rendered Markdown the note bar is a little wider than
  the text.** First built as exactly the reading column. The owner saw it
  wider (a bug: it took the column only at the first scroll) and liked it
  wider. So it is the column and the bar's own padding more either side:
  the note's words start under the document's, which is the alignment that
  can be seen, and the card stands proud of the text.
- **2026-11-26. A mark that has left the view leaves a pin, and the pin can
  be pressed.** A badge was already held at the edge its mark scrolled out
  by, as a circle. The owner asked for a drop there, a pin. It is one only
  once none of the mark shows, with its point toward the mark, so the
  shape says something a circle did not: which way, and that the mark is
  gone and not cut off. Two things were added that were not asked for,
  because a pin is otherwise wrong in the two commonest cases: pins that
  would sit on one another are lined up side by side, and a pin for a mark
  below is kept above the note bar. And a press on a pin brings its mark
  into view, as its chip's click does: a thing that points somewhere is
  pressed to go there.
- **2026-11-26. A pin is always whole, also where what its mark may show
  in has no room for one.** A badge was held inside its mark's clip and cut
  off at it. The clip of a mark in a box that clips (a card, the window drawn
  on wortel.sh) is what is left of the box, and scrolled past, that was a
  strip a few points tall at the top of the view: the owner saw the pin's
  point under the page's own header and not its number, and once the box had
  gone there was no pin at all. Where the clip is too small for a pin (37pt
  each way) or a circle (20pt), the badge now stands in that much of the
  view round the clip, above the note bar where there is room, and only the
  ink is cut off. A clip big enough keeps its badge in it as before, so a
  pin for a mark in a scrolling panel stays in the panel.
- **2026-11-26. A note's lines are evenly spaced, and a chip that starts a
  line starts where the words do.** The owner found the note bar's spacing
  odd with chips in it. Measured: a line with a chip had its baseline 3pt
  higher than a line of words, so lines of words were 25pt and 19pt apart
  around it and a chip touched the line above; a chip first on its line
  stood 3pt in, its clear room before it; and a chip's words sat a point
  under the sentence's baseline. Every line now has the words' baseline,
  a chip first on its line has no room before it, and its words are on the
  baseline. Kept as they were: the 22pt line, the 3pt gaps beside a chip
  elsewhere, the 12pt semibold number and the bar's padding. The system's
  own token field stands a line's first token in too; here that read as a
  mistake against the lines of words around it.
- **2026-11-26. The pen does not make a rough shape a clean one. Tried and
  taken out the same day.** Preview's Sketch pen turns a rough loop into a
  clean oval on letting go, and the owner asked what could be learned
  from it. Built: a recogniser of our own geometry (Apple has no API for
  it), a line, an arrow, a box and an oval, kept as kinds there already
  were. Tuned against strokes made by a program it took almost none of
  the owner's loops; measured then against real people's single strokes
  (Google's Quick, Draw! dataset) it took 61% of circles and 18% of
  leaning ones, and retuned on those, 94% of circles, 87% of squares and
  91% of lines, with 8 of 9,227 zigzags and squiggles wrongly made a
  shape. The owner used that and wanted it gone: it does it sometimes and
  not other times, and a tool that cannot be predicted is watched on
  every stroke. That is the finding, and no threshold fixes it: 94% is
  one loop in sixteen left rough for no reason a person can see. In
  Preview the drawing is the product; here a mark points, and the agent
  that reads it reads a rough loop as well as a clean one, so the clean
  shape was looks only, at the price of 570 lines with 35 thresholds. The
  box is in hand to begin with and is exact every time, and Shift makes a
  line straight. The code is in the branch's history (`MarkSnap.swift`)
  for anyone who finds a use where the shape is what is kept.
- **2026-11-26. The mark-up adapters' protocol has no extension with
  defaults.** A default in an extension is what a call through
  `any MarkupSurface` runs whatever the adapter implements, which is how
  every mark on a file was once tied to nothing while the tests passed. The
  rule was "every member the layer calls is a requirement"; a rule kept by
  remembering is kept until someone forgets. Without the extension an
  adapter that leaves a requirement out does not compile, and the price is
  a line in an adapter that has nothing to do for it.
- **2026-11-25. In rendered Markdown the picture of the whole is what is in
  view.** A page and a file's source are pictured whole, as decided above:
  a page by its PDF, a table by scrolling it a screen at a time inside one
  turn of the run loop, so nothing is seen to move. Markdown is a lazy
  SwiftUI stack. Tried the table's way: scrolled 4,000pt down, it had
  drawn nothing by the end of that turn and had drawn it a moment later.
  So the document would have to be seen scrolling from end to end, a turn
  a screen. It is pictured as it is in view, the copied text says "The
  part with the marks", and every mark still has its own picture.
- **2026-11-25. A mark on a file is tied to its line or its block, and
  finds it again after the file is rewritten.** A file under a preview is
  rewritten all day; that is what the agent beside it does. A mark kept
  at a scroll position would sit on another line after the first edit
  above it. So a mark on source or a diff remembers what its row held and
  looks for it again near where it was, and a mark on Markdown is an
  offset in a block. When the line or block is gone the mark is not
  drawn, and its chip and picture stay: the note is still about what was
  there.
- **2026-11-25. A mark knows its line by its neighbours, and where that
  is not enough it is not drawn.** A line's text was all a mark knew it
  by, and the nearest line that read the same took its place. Code is
  full of such lines: measured, three lines added above two marks put
  both five rows off. So a mark remembers the four rows either side of
  its own, and of the rows that read the same the one whose neighbours
  agree most is its row. Where several read the same and none has a
  neighbour left, the mark has no place until its line is back. Nearest
  was the other choice there; a mark on the wrong line says something
  about that line, and one that is not drawn says nothing false.
- **2026-11-25. A drawn area on a page follows the block under its
  middle.** It was tied to the element that held all of it, which made
  what is copied about it right and its place wrong: that element is
  often the whole column, and text moves inside a column that stays put
  (measured: 76pt after a paragraph was added above, 209pt after ⌘+ far
  down a page). What is copied still names the element that holds it
  whole. The middle and not the corner, since an area is drawn around
  something and its corner is beside that thing.
- **2026-11-25. A page is looked at every frame only while something in
  it moves.** A transition, an animation and a picture arriving move
  things with no scroll, resize or mutation to hear. Looking every frame
  for as long as mark-up is on would catch all of it and was left out:
  it is a timer by another name, on every page, for the few that move.
  The look starts from what announces a move (a transition's or an
  animation's events, a load, a scroll, mark-up turned on) and ends 400
  ms after the last one. What it misses is a script's animation that
  nothing announces, which is in the known limits.
- **2026-11-26. A new fragment is not elsewhere.** Any new address ended
  mark-up, and a docs site writes the heading in view into the address as
  it scrolls, so scrolling over a page dropped the note. Measured in
  WebKit: a new fragment, `replaceState` and `pushState` are each heard
  only as a new address, never as a load. Now an address that differs
  from the last only after its `#` keeps mark-up on, whichever of the
  three made it; a new path or query ends it, as a route change in a
  single-page app. Telling `replaceState` from `pushState` (whether the
  history entry is a new one) was looked at and not used: a scroll-spy
  can use either, and both are a fragment.
- **2026-11-26. A note not yet copied holds Wortel's own reload; a copied
  one does not.** Wortel's reload of a page whose file changed waited only
  while mark-up was on. Esc keeps the note, and the reload then ran and
  dropped it, words and marks nobody had copied. Now it also waits while
  the note has anything in it that has not been copied, and runs once it
  is copied or cleared. After a copy it runs at once, as before, though
  the note goes with it: the loop is copy the note, the agent edits the
  file, see the change, and a copied note has been used. A reload the
  person asks for (⌘R) still ends mark-up whatever the note holds.
- **2026-11-27. A page's own load waits for the note too.** The owner
  marked up a page on a Vite server while an agent edited the files it
  served; the server reloaded the page, which ended mark-up and dropped
  every mark. The rule above held only Wortel's reload of a file. Every
  dev server and live-reload tool reloads from a script in the page
  (`location.reload()`; some set `location.href` or go to the page that
  was edited), so the hold is in the navigation policy and keyed on what
  the load is, not on the server: while mark-up is on or the note is
  uncopied, a load of the main frame the page makes by itself is
  cancelled and made once the note lets go, a reload as a reload past
  the cache and a load elsewhere as a load there (the owner's choice: a
  page being marked up never leaves on its own). What still goes through:
  the person's loads (⌘R, Back, the address field, which let go of the
  note first; after Esc a link, a form, a step through history, and any
  load within 5 seconds of their click or key on the page, since WebKit
  reports a button's `location =` like a dev server's reload), a frame
  inside the page, a POST (held, it would be sent twice), and a new
  fragment. A note of words with no mark holds nothing, as it can't be
  copied. Hot updates in place were never loads and still apply.
  A `pushState` route change is no load and cannot be held, and still
  ends mark-up. The cost is a page one edit behind while it waits, so
  the header's Reload carries a dot and the note bar says the page
  changed. Re-placing the marks on the reloaded page (as Plannotator
  does with a selector per mark) was weighed and left: the pictures are
  of the old page, a drawn area has no element, and the edit may have
  removed what was marked. Measured 2026-11-27 with a real `WKWebView` and
  the rule itself: Vite 8 (an `index.html` edit, a module without HMR, a
  restart's reconnect: held; a CSS edit: no load), live-server, and plain
  pages (`location.reload()`, `href` to itself, `assign` elsewhere, meta
  refresh, a script's click and GET form: held; hash, frame reload, POST,
  the person's click after Esc: through), each released as one load.
- **2026-11-26. A load that fails ends mark-up.** A reload during mark-up
  against a stopped server fails before anything is loaded: no load, no
  new address, so nothing ended it. The page went behind a notice, and
  with it the button and the menu item, while mark-up stayed on, holding
  the swipe back, the page's pointer and any reload owed, with no way to
  see it or turn it off. It now ends when a load fails, which matches the
  rule above (a reload ends it), and loses nothing that was not going:
  the load that brings the page back would end it then. Turning it off
  and keeping the note until then was the other choice, and keeps a note
  for no more than that wait.
- **2026-11-26. A diff emptied under its marks keeps the note in sight.**
  When the agent put a file back while it was marked up in Diff, the diff
  had nothing to mark, and the bar, the marks and the header's button
  went while mark-up stayed on; the next view of the file dropped a note
  nobody could see. A file rewritten under its marks is not elsewhere,
  and a line that is gone leaves its chip, so now the layer stays over
  the view it was turned on in while mark-up is on, the marks with no
  place and the note, the tools and the button where they were. Turning
  mark-up off when the view empties, the note kept as Esc keeps it, was
  the other choice. It hides a note for something the person did not
  do, which the next view of the file then drops unseen, and a diff also
  has nothing to mark for the moment it is read again after every
  rewrite, so that rule would have turned mark-up off at every edit, or
  needed a way to tell the two apart.
- **2026-11-27. A PDF is Wortel's own view, and is marked up.** It was
  Quick Look's, which is closed to the app, so a PDF had no Mark Up, no
  ⌘F and no ⌘+, and one rebuilt by an agent (LaTeX, a report) opened
  back on page 1. Now `PDFPreview` (PDFKit) shows it in every place a
  file is shown, and `PDFMarkupSurface` ties a drawn area to its page
  and a click to the line of text under it. Weighed: a PDF drawn as
  images in the web view (pdf.js) would have been a page like any other
  to mark up, at the cost of a script engine and a second renderer for
  something the system draws; a mark kept on the screen and not on the
  page would have been wrong at the first scroll. A browser tab on a PDF
  is covered by the same view, since WebKit's PDF plugin gives the page's
  script one `<embed>` and no scroll or zoom to follow, and the app no
  bytes but by private calls: a `file:` PDF is read where it is, one
  from a server fetched once more with the page's cookies into the
  cache, removed when the tab leaves it. Measured and reasoned in
  `macos/docs/architecture/mark-up.md` ("A PDF").
- **2026-11-29. A browser tab's PDF is Wortel's view by itself only when it
  is on this Mac.** Covering every PDF a page loads read any website's
  PDF with PDFKit in the app's own process, which holds the terminals,
  where WebKit reads it in a sandboxed one: a hostile PDF and a PDFKit bug
  would land beside the user's sessions. So a `file:` PDF and one from a
  server of the Mac's own (`localhost`, `*.localhost`, `127.x.x.x`, `::1`)
  are covered as they load, which is the agent's work this was for, and
  one from any other site stays in WebKit's viewer until the person
  presses Mark Up on it. Weighed: drawing PDFs in a helper process of our
  own (an XPC service) keeps them all out of the app, at the cost of a
  second process and a picture-only view with no PDFKit text, which
  mark-up and find need; and no cover at all for other sites, which takes
  mark-up from a PDF someone was sent. A file opened from disk is read
  in-app as it always was (Quick Look did too).
- **2026-11-27. A server's PDF is fetched again by WebKit, and its copy is
  kept an hour.** The first version fetched it with the app's own
  `URLSession` and the page's cookies, matched by hand. Review found it
  blocked by App Transport Security for every plain-http host but
  `localhost`, sending a parent domain's host-only cookie to subdomains,
  and carrying cookies through a redirect to another host. The tab's web
  view now downloads it (`WKWebView.startDownload`), which does all three
  as the page's load did. Its copy in `Caches/<bundle id>/PDF/` is removed
  when the tab leaves the PDF or closes; one an app that quit left behind
  is removed by a sweep once it is an hour old and no tab holds it. The
  hour is long enough that no copy a tab is reading is near it (each load
  writes it again) and short enough that a quit app's copies are gone by
  the next morning. This is the cache exception in `AGENTS.md`.

- **2026-12-01. Tried on a branch: mark-up anywhere on the screen.**
  The owner marks up apps they build (Wortel, Ikoon) with ⇧⌘4 and a
  paste today, and wanted that to be mark-up. One key, as deep as Wortel
  can see: ⇧⌘M over a preview is the live mark-up it was, and anywhere
  else a still of the screen with the same tools, note and copy. A
  still, because another app cannot be followed through a scroll without
  Accessibility, which a terminal does not ask for (2026-09-04), and the
  agent's rebuild replaces the live window anyway. A long page is for
  the browser tab. Built as a prototype to find out whether two depths
  under one key read as one feature (`macos/docs/architecture/mark-up.md`,
  "The screen"). Open: taking ⇧⌘M from every app (Chrome uses it), and
  Screen Recording, which every program in the terminal then shares.
- **2026-12-02. The screen is marked up live, through clear glass.** The
  owner used the still and wanted the apps to keep working under the
  marks. A clear panel over the screen instead, with a Use Apps tool that
  lets the pointer through and marks that move with their windows. The
  reason for the still was following a window without Accessibility: the
  window server's list gives each window's frame without it, which is
  enough for a mark to follow a move, though not a scroll inside a
  window. A picked window is pictured alone, and the picture of the whole
  is the marks with room round them, not every window they touch.
- **2026-12-02. Screen Recording is granted by a drag.** The owner's ask:
  a press without the grant opens the list in System
  Settings and a card under it with Wortel's icon to drag in. macOS's own
  prompt shows once ever and then leaves you to find the app with the
  list's +. The card also says that programs run in Wortel get the grant
  too, so it is not given without knowing.
- **2026-12-02. Screen mark-up went to `main`.** The owner wants it in a
  beta and to use it for a few days. A review first changed what the
  glass may do: no shortcut of Wortel's runs from it, and a mark whose
  window is gone or covered is left out of the picture rather than
  picturing what is there now. ⇧⌘M stays taken from every app for now.

## Running processes

- **2026-09-14. A job is a tree of processes inside a process group, usually
  the whole group. Memory is footprint, not RSS. An agent is never a row you
  can kill. No probing ports over HTTP** (`23deb3b`, `474be65`).
- **2026-09-17. A detached server is tied to its session only when its group
  holds a listening port.** Excluding `.app` bundles instead hid Electron dev
  builds (`fb118d7`).

- **2026-12-02. A job goes to the session it was started for, even under
  another session's tree.** OpenCode V2 runs one background server for every
  OpenCode session, a child of whichever session started OpenCode first,
  and every session's commands run under it, each with its own session's
  `WORTEL_SESSION_ID`. By the tree, session 2's dev server was session 1's,
  in its pill, and stopped when session 1 closed (measured 2026-12-02). Now
  a group under OpenCode's pty daemon whose environment names another open
  session is that session's (read nowhere else, so it costs nothing
  without OpenCode);
  one whose environment can't be read (an Apple binary) stays where it
  hangs. OpenCode's server and its `opencode-pty` daemon are the agent:
  never a row with Quit, and never an orphan or a detached server once the
  session that started them has gone, though they hold a port.
- **2026-12-16. The running popover lists servers only.** A row is a job
  holding a port that isn't only a Node inspector's. It listed every
  process group, under an "Other processes" heading for what served
  nothing, with the agents' memory on a line at the foot. On the owner's
  Mac it showed twelve rows and not one server: `SWBBuildService` and
  `DTServiceHub` left by an `xcodebuild`, and ten of Claude Code's own
  `git fsmonitor--daemon`s, each in a group of its own under the agent.
  The titlebar's dot is green for a server and absent otherwise (it was
  grey for any other work). What is shown changed, not what is stopped:
  closing a session still stops all its work.

## The command

`macos/docs/cli.md` is the full record.

- **2026-08-08. No installer, no symlink.** The binary is in the bundle and on
  the `PATH` of every shell Wortel starts (`c5e4c42`). The target is
  `WortelCLI`, because a target named `wortel` collides with the app's in the
  build intermediates on a case-insensitive disk (`76ea9f8`).
- **2026-08-08. It never activates the app.**
- **2026-10-14. A new verb or flag is its own case on the wire**, so an older
  app refuses it instead of half-doing it (`e1ec96b`).
- **2026-11-03. `wortel send` has no prompt and no label**, like a person
  typing. Replies are never written on the main thread (`c065094`).
- **Rejected when the reach verbs were planned:** usage meters and rate-limit
  auto-continue (agents show that themselves), nested child sessions,
  user-named sections.
- **2026-11-21. Both sockets serve only this user.** The CLI's and the
  keeper's socket are owner-only from the moment they are bound (the umask is
  narrowed around `bind`; a chmod after it left a window, and a Unix socket
  can't be fchmod'ed first), and a connection whose peer is another user, or
  can't be named, is closed unread (`getpeereid`).
- **2026-11-26. `wortel split` opens a split and takes nothing.** An agent
  that wants its dev server where the person can see it had `wortel new`,
  which is a row of its own away from the work. `wortel split`, with a side
  (`right`, `down`, `left`, `up`) and a command after `--`, puts a terminal in
  a split beside the session's main row, in its folder. Unlike ⌘D it leaves
  the keyboard, the selection, the window order, a zoom and Back's trail
  alone, because it runs while someone is typing to the agent. Its shell
  starts at once even when the session is not on screen or the split is
  behind a zoom: a side terminal is otherwise made when its tab is first
  shown, and a command that runs "when you next look" is not what was asked
  for. It prints nothing: the terminal's id would be taken by `read` and
  `send` as its session, and answer with the wrong screen. No `--focus`, and
  no verb to close or read a split yet (`macos/docs/cli.md`).
- **2026-12-02. `wortel new` in a project files it as ⌘O would.** A session
  an agent started in a directory no folder covered went to the top level
  (Sessions), even in a git project, so asking an agent for a new session
  left it loose while ⌘O on the same directory made a folder for it. Now
  `wortel new` makes that folder too (`folder(forDirectory:)`), after the
  covering folder and the caller's own folder. The home folder, anything
  above it, `/` and the agents' folders under `~/Wortel` are no project and
  still go to the top level (`ChatFolder.isProject`).
- **2026-12-02. `wortel new --name` keeps the row's folder.** A folder is
  part of a session's name, and `--name` replaced the whole of it, so a named
  session (`--worktree` too) landed in Sessions whatever folder it had been
  filed in. A name without a `/` is now only the row's name
  (`SessionName.named`). `wortel rename` follows the same rule, since an
  agent naming its row took it out of its project the same way; a leading
  `/` is how it still moves a row to the top level. Renaming in the app is
  unchanged: the field holds the whole name.

## Shell integration

- **2026-07-10. The start of a command is a real event**, an OSC 9;4 emitted
  from the bundled integration's preexec hook, because libghostty has no
  "command started" action. Long-lived interactive programs are skipped.
- **2026-07-15. OSC 7 reports `localhost`, not `$HOST`** (`fcf5052`).
- **2026-07-29. A change goes into all three shells.** The fish copy often
  cannot be run before it ships. That fix left fish out for that reason
  (`aa715d5`); later ones went in marked untested. Say which in the commit.
- **2026-08-08. PATH is set through `WORTEL_BIN_DIR`, and `Contents/MacOS` is
  removed from it in zsh and bash.** fish and elvish get the prepend only.
  libghostty's `env_vars` only adds and was silently ignored (`b24f2bb`).
- **2026-11-23. Upstream shell fixes are ported by hand, and a new terminfo
  reaches hosts already set up.** Ghostty's fixes after v1.3.1 (a directory
  name could inject escape sequences, `SetEnv` clobbered the user's ssh
  config, bash's exit status and PROMPT_COMMAND bugs) went into Wortel's
  copies, not a re-vendor: upstream's ssh is now a binary Wortel does not
  ship. bash's title is printed with control bytes removed rather than put in
  PS1 as `\w`, which passes them through. The ssh cache entry carries a
  checksum of the bundled terminfo and the remote step always runs `tic`, so
  the 5ebe501 entry (overline, `Se` to the default cursor) replaces an old one.
  The list is in `macos/docs/debugging.md`.
- **2026-11-23. `~/.local/bin` is on the PATH of every shell Wortel starts,
  last.** Claude Code's own installer puts `claude` there, a Mac that never
  had a dotfile does not look there, and the installer's note about adding
  a line to `~/.zshrc` is missed: the first thing a new session said was
  "command not found: claude" (reported 2026-11-23, from a new Mac).
  Appended by the shell integration after the person's own startup files,
  so it never wins over anything already found and a PATH set there is
  kept. Added whether or not the folder exists, because the shell that runs
  the installer is the one that has to find the result (checked in zsh and
  bash: not found, install, found, same shell). The cost, on purpose:
  `claude` then runs in Wortel and not in another terminal until that line
  is added. The shell Settings asks which agents this Mac has
  (`AgentDiscovery`) has no integration, so its question adds the folder
  too, or an agent that runs in every session would be missing there. fish and elvish have the same lines and were not run.
- **2026-11-24. Claude Code opens fullscreen in Wortel, unless the person
  chose otherwise.** Seen on a small window: the side column open, the
  terminal at its 320pt minimum (44 columns), Claude made an edit, and after
  the column closed that diff stayed 44 columns wide, broken mid-word. Claude
  Code's inline renderer redraws only the visible screen at a new width.
  Measured with 2.1.331 in a pty harness, 44 to 100 columns: the visible
  rows came back wide, everything above stayed at 44, Ctrl+L the same, and
  only `claude --continue` reprinted it all. Its fullscreen renderer redraws
  the whole conversation at any width and for either appearance, so every
  shell Wortel starts gets `CLAUDE_CODE_NO_FLICKER=1` (`ClaudeRenderer`).
  Claude reads that variable before its `tui` setting and before its own
  safety switch (fullscreen turned off on a Mac where it failed to start
  several times, which names this variable as the override), so it is left
  out when Claude's user settings name a `tui` (a `/tui classic` stays
  classic), when Claude's global config holds `fullscreenAutoDisabled`,
  when the inherited environment sets it or
  `CLAUDE_CODE_DISABLE_ALTERNATE_SCREEN`, and when the settings file is not
  JSON. Looked at at each shell's start (read again only when a file
  changed), so a choice holds from the next new shell. Project settings are
  not read. Only a screen reader still turns fullscreen off ahead of the
  variable; tmux's control mode, which Claude would otherwise leave inline,
  does not. Not done: restarting
  an inline Claude when its terminal widens, as is done for a change of
  appearance; it would restart the agent at every peek at Changes and leave
  the narrow copy above the reprint. A shell the keeper kept from before
  this has no variable until it is replaced.

## Release and updates

- **2026-07-10. Versions are the date:** `<ISO year>.<ISO week>.<n>`. It went
  semver, integer, then this, in one day (`fb2fdd1`, `b1edbd3`).
- **2026-07-13. No Sparkle deltas.** Full zips only (`3e6aa5f`).
- **2026-07-30. The version comes from the live feed, not a local file.** See
  `incidents.md` (`10c089d`).
- **2026-08-09. One Markdown note per release; publishing without one is
  refused** (`677a75c`).
- **2026-08-10. `updates/` is its own Worker.** The update channel must not go
  down with a bad site build. Serving comes before counting (`5e40cea`).
- **2026-10-07. Updates download quietly, with a one-click restart.** A
  "What's new" icon after an update was dropped (`9c72bcf`, `5f99cb2`).
- **2026-11-09. A publish runs the tests, refuses uncommitted changes, and
  builds against tracked package versions** (`1f55136`, `38a56b0`).
- **2026-11-20. Restart to Update quits Wortel itself if Sparkle hasn't
  after 3 seconds.** On a laptop a click did nothing: Sparkle's installer had
  the click, but the quit request its helper sends never arrived, and only a
  ⌘Q finished the update. The cause did not reproduce in test copies, so
  the click no longer depends on that request. The fallback quits from a
  run-loop timer: started from a `Task` it deadlocked against the deferred
  quit.
- **2026-11-24. The website downloads a DMG; Sparkle keeps the zip.** A
  plain disk image: the app beside a link to Applications, large icons, no
  toolbar, no background picture, nothing branded
  (`macos/scripts/make-dmg.sh`). It is notarized and stapled on its own and
  goes up as `Wortel-latest.dmg` and `Wortel-<version>.dmg`, never into
  `macos/releases/`, where `generate_appcast` would sign it into the feed as
  a second archive. `Wortel-latest.zip` is still uploaded every release,
  because the old link is pasted in places nobody can edit. The site's build
  links the zip (and its steps) until a HEAD finds the DMG, so a deploy before
  the first release that uploads one can't put a 404 behind the button.
- **2026-11-26. A beta channel, cut by hand, for changes that can't be taken
  back.** **Changed 2026-11-27:** a beta no longer takes the next number in
  the week; it is named for the release it leads up to (`2026.48.4b1`);
  below. **Changed 2026-11-29:** Settings ▸ Beta updates shows on every build
  that updates, not only on a beta or a Mac already on the channel. Waiting
  to be handed a DMG left no way in for someone who wants new versions
  early, and the row already existed: showing it adds no setting. Installing
  a beta DMG still joins by itself: turning the row off on a regular build
  forgets the choice rather than storing off, which only a beta stores (so
  its next launch doesn't join again). Regular releases stay fast and go to
  everyone; a keeper protocol change or anything as risky goes to a few testers first, with
  `release.sh --publish --beta`. One feed: the beta's `<item>` is tagged
  `<sparkle:channel>beta</sparkle:channel>`, which every Sparkle Wortel has
  shipped (2.9) leaves out unless the app names the channel
  (`allowedChannels(for:)`). Testers get the regular releases too. A beta
  takes the next number in the week like any release, so the derivation is
  unchanged. Joining is installing a beta's DMG: the build carries
  `WortelUpdateChannel = beta` and its first launch puts the Mac on the
  channel, as Ghostty's update channel follows the build that is running.
  **Settings ▸ Beta updates** is the way out (and, since 2026-11-29, a way in
  for anyone): a tester is a different person from everyone else, decided
  once, and a channel joined by installing a file needs a visible way to
  leave. Leaving keeps the beta installed until the
  next regular release passes it, since Sparkle never offers an older
  version, and a beta already downloaded still installs at the next
  restart. A beta's note says `beta: true` and is left off the changelog,
  its pages, the feed and the sitemap, so the update popover has no What's
  New for a beta (its link would land on the newest regular note); the next
  regular note tells everyone what it carried. The site, `Wortel-latest.*` and the site
  deploy are untouched by a beta. Not built: builds on every commit (Ghostty's
  "tip"), which would need signing and notarizing in CI for a handful of
  testers.
- **2026-11-26. Work goes from its branch to `main`, and releases and betas
  are cut from `main`. No dev, next or canary branch.** Asked whether one
  was needed between the branches and `main`. One maintainer with many
  agents would merge every feature twice, keep the two in step, meet
  conflicts in this file (every branch adds to it) and in the appcast, and
  give unchecked work a second place to wait and go stale. `main` already
  is where things come together, and what stands between it and people is
  the release checklist ("the build has been used"), not a branch. Ghostty
  and Zed cut their early channels from `main` too. So the safety goes into
  the review before `main`, sized to the change: the multi-agent cloud
  review for anything large or touching privacy, telemetry or a page's
  script, always, which the owner starts. `release.sh` refuses to publish
  from another branch (`--allow-branch` for an emergency): a beta cut from
  a branch is taken away from its testers by the next regular release. No
  regular release goes out while a beta is out. A feature branch may be
  pushed without asking, since it reaches nobody; `main`, a release and a
  deploy are still asked for each time.
- **2026-11-26. A beta wears its own icon.**
  `macos/Wortel/AppIconBeta.icon`, the mark in glass on a blue blueprint
  grid, made in Icon Composer by the owner. A beta is otherwise the same app
  as a regular release, so a tester had no way to see in the Dock which one
  they were running. `release.sh --publish --beta` builds with
  `ASSETCATALOG_COMPILER_APPICON_NAME=AppIconBeta` and refuses to publish
  when the built `CFBundleIconName` doesn't match the channel, in either
  direction. Debug and regular builds keep `AppIcon` (XcodeGen's default),
  and only the chosen icon goes into `Assets.car`. Both checks run right
  after the build, before notarizing. The next regular release should put
  the regular icon back on a tester's Mac; not yet seen, since whether the
  Dock refreshes its cached icon after an in-place Sparkle update is
  unverified. Not a second bundle id: a
  beta that is a different app would be a second set of sessions and a
  second keeper.
- **2026-11-27. A beta calls itself Wortel Beta.** The icon was the only
  sign, so `release.sh --publish --beta` also passes
  `WORTEL_DISPLAY_NAME=Wortel Beta`, and refuses a beta whose built name
  isn't that and a regular release whose name isn't "Wortel". Only the name
  shown: the bundle stays `Wortel.app`, with the same executable, bundle id
  and data folder, because the keeper and the `wortel` command run from
  inside it and Sparkle replaces it in place. Measured on a copy named
  `Wortel.app` (macOS 27): with `CFBundleDisplayName` "Wortel Beta" alone,
  only the running app's name (⌘-Tab) changed; the Dock and Finder showed
  the file's name, and the menu bar's bold title follows `CFBundleName`.
  Setting `CFBundleName` too reached the menu bar but still not the Dock or
  Finder. What reached all of them: Info.plist keeps "Wortel", matching the
  file, and `en.lproj/InfoPlist.strings` says "Wortel Beta" for both keys,
  written by `macos/scripts/display-name.sh` as a build phase (Finder shows
  a localized name only when the file is named for the plain one). English
  is the bundle's only localization, so a Mac in Dutch or Japanese gets it
  too. The app menu's own items (About, Show/Hide, Hide, Quit), the menu
  bar extra's Show item, a window with no session, `wortel --version` and
  the feedback mail's version line read the same name (`AppName`). Prose
  about what Wortel does still says Wortel, and so does "Wortel 2026.x is
  ready", which names the update being offered, and that may be a regular
  release. A renamed `.app` shows its file name, as macOS intends. Whether
  the next regular release puts "Wortel" back in a tester's Dock and Finder
  at once, or only once their caches refresh, is not yet seen.
- **2026-11-27. A beta is named for the release it leads up to:
  `2026.48.4b1`, read as "2026.48.4 beta 1".** This reverses one sentence
  of the 2026-11-26 beta-channel entry above, "A beta takes the next number
  in the week like any release". The first two betas took regular numbers
  (2026.48.2, .3), which left the public changelog jumping from 2026.48.1
  to 2026.48.4 with nothing to say why. Now a beta is the next release's
  number with `b1`, `b2`… after it (1 to 99), and the release itself is that
  number: it is newer than every beta of it, so Sparkle replaces the beta on
  a tester's Mac with it whether their betas are on or off, and the regular
  numbers have no gaps. Two spellings, because Sparkle compares
  `CFBundleVersion` with `SUStandardVersionComparator` (read in 2.9.4 and
  run): it stops reading at a `-`, so `2026.48.4-beta.1` equals `2026.48.4`
  and the release would never be offered over it; a space is a separator, so
  `2026.48.4 beta 1` ranks *above* `2026.48.4`. A letter run ranks below the
  bare version and the number after it counts. So `CFBundleVersion`, the
  zip, the DMG, `releases/BUILD` and the note's filename say `2026.48.4b1`,
  and `CFBundleShortVersionString`, which Sparkle's dialog, About,
  `wortel --version` and Send Feedback show, says "2026.48.4 beta 1". The
  arithmetic is `macos/scripts/version.sh`, not `sort -V` (which puts `b1`
  after the release); `scripts/test-version.sh` holds it to Sparkle's own
  comparator in `check.sh`, before every publish, and again, required,
  against the Sparkle.framework the release build links. A publish refuses
  to count when neither the feed nor `releases/BUILD` names a version it can
  read, rather than restart the week at .1 over one already out.
  `scripts/try-beta-updates.sh` runs real Sparkle in throwaway copies
  against a local feed (19 checks passed on 2026-11-27 with Sparkle 2.9.4:
  who is offered what, and the release installed over a beta comes back as
  Wortel, regular icon, no channel). `generate_appcast` keeps three versions
  a channel, as it always has, and of the betas a release has passed keeps
  only the newest: measured, a run of betas never pushes a regular release
  out of the feed. A week that ends during a beta moves on: a beta of
  2026.48.4 promoted in week 49 ships as 2026.49.1, ranked above it all the
  same. Crash and hang reports read a beta in either spelling and send it as
  `2026.48.4b1`, the name of its dSYM folder; a beta's spaced version would
  otherwise have dropped its crash reports. Every event's `app_version` is
  `CFBundleVersion` now, the same string as before for a release, so a beta
  is one row in PostHog, not two. The updates Worker reads a beta's agent
  ("Wortel Beta/2026.48.4 beta 1 Sparkle/…"), which it had missed since
  betas took the Wortel Beta name.

## Telemetry and privacy

`macos/docs/telemetry.md` is the full record.

- **2026-08-10. No event takes a `String`.** Opt-out, off in one menu item,
  silent under `DO_NOT_TRACK`, in a Debug build and in a locally built Release.
  No buffer on disk (`30606e7`).
- **2026-08-10. The notice is a popover with a switch, not a consent dialog**
  (`e57d111`).
- **2026-12-04. On a first launch the notice is a line on the welcome's
  first page**, with the same switch, and the ⓘ popover is not opened as
  well. The first event is still sent when it was (it says it is the first
  launch), so the line describes something that has started, as the popover
  did.
- **2026-08-10. The site's analytics store nothing on the device.** Country
  only, no location from the IP (`4ea8d49`, `fbd7a9a`).
- **2026-08-10. The privacy page lists every event**, and says that update
  checks cannot be opted out of (`ccdaa86`).
- **2026-11-23. A hang is reported like a crash.** The first hang a user sent
  (twelve hours stuck in SwiftUI layout at 30 GB) had read only as
  `previous_exit: unclean`, and nothing in the numbers said where. After an
  unclean run the head of macOS's `.hang` report is reduced to `app_hung`:
  closed sets, buckets and offsets into our binary, the same bargain as
  `app_crashed`. MetricKit's hang diagnostics were not used, for the same
  reason as for crashes: the `.hang` file is the one the person can open.
- **2026-11-23. `agent_outdated` counts the warning triangle.** An agent
  that can report its state ran in a version too old to: which agent, from
  the fixed list, once per run that stays silent. Three of the first seven
  people who started an agent never got a status from it and nothing said
  why. It decides whether helping with an update is worth building.

## Website

- **2026-08-04. No em-dashes in anything served or generated** (`d4297da`).
- **2026-08-11. Tried and dropped: scroll snapping**, even `proximity`
  (`3ca76ee`, `1aeddd4`).
- **2026-08-11. Tried and dropped: a raster screenshot of the app on the
  page.** At that size the text turns to texture (`64254b8`, `2dd3400`).
- **2026-08-09. A deploy runs the npm build**, which strips the local pixel
  tools. See `incidents.md` (`fe5eb95`).
- **2026-10-08. Tried and dropped: a pinned window with scroll-driven
  chapters.** It takes the scroll away from the reader. Plain scroll; the films
  play by themselves.
- **2026-11-11. The launch design: light, one container, one left edge.**
  Rejected on the way: an icon drawn for the site, an all-dark centred rewrite,
  a row of steps under the window, windows wider than the app really is. The
  photo behind the windows was removed and then restored
  (`1c68eca`, `3d2a7e3`, `bdbabd3`).
- **The app on the site is 1:1 and generated from the canvas.** Never scaled,
  never hand-edited.
- **2026-11-19. The canvas is brought level in batches, not at every
  release.** Redrawing it from the app is hours of capturing and comparing,
  and releases go out several times a week, so a standing step would be
  skipped or done badly. A marker names the commit the canvas shows, the
  release skill reports how many drawing commits have landed since, and the
  `sync-visuals` skill does the work. That day the site matched the canvas
  byte for byte and the canvas was 52 such commits behind the app.
- **2026-11-21. The homepage tells the hybrid: a real terminal first, agents
  one key away.** A stage of its own shows a shell, an agent typed into it,
  the field in Settings that names it, and ⌘N starting it. The agents take
  turns on the page (Claude Code, Codex, Pi), so it never reads as a Claude
  terminal; Codex was captured from a real run, Pi from its source and theme
  because it could not run here. Dropped: the worktree and survival stages
  (every agent app keeps its sessions; they are tiles now), the specs list
  (merged into the bento), a wordmark in the bento's middle (read as a logo),
  a photo behind the whole bento (read as wallpaper), and a compact window for
  the panes film's Terminal chapter. The bento follows Apple's keynote summary
  slides: one piece of the real product per tile, tiles of uneven size.
- **2026-11-27. The homepage sells splits and mark-up, in the order a day
  with agents goes.** Hero, a terminal first, which agent needs you, then
  "Split it anywhere" (the window film rebuilt as four chapters in one
  window: arranged, split, three at once, zoom) and a new section, "Show it
  what you mean", whose film marks up the landing page in a browser split and
  pastes the note into the agent beside it. Then the tiles and the answers.
  Studied first, in a browser: polar.sh, framer.com and paper.design. Taken:
  one cast through every film (the same sessions, the same landing page on
  `localhost:4321`), one cause and effect per chapter held at its end, the
  window re-arranged in place and never swapped for a picture, cause in one
  split and effect in the other, a composition of its own on a phone. Not
  taken: logo walls, carousels, a decorative ending, dark only, a GPU
  background. Splits cut where the app cuts (a made split, a zoom) and slide
  only where the app slides (`⌥⌘B`, `⌘J`). The plan tile went back to a plain
  rendered plan so mark-up is not told twice. The section comes off the page
  with two lines in `pages/index.astro`.
- **2026-11-23. Every release has a page of its own**, at
  `/updates/<version>`, so one release can be linked, shared and found by a
  search, and the changelog is also an Atom feed at `/feed.xml`. The
  changelog shows the newest release in full and every earlier one as a row
  under its month: twelve in full made a page twelve screens long that
  nobody could scan, and the same text twice for a search engine. "What's
  new" in the hero goes to the changelog, not to the release's page, because
  from there the rest is one scroll away. `/updates#<version>` keeps working,
  since the app links that way. Every Download button goes to `/download`
  and the download starts on arrival, so nobody gets a zip without the three
  steps that say what to do with it; a plain visit to that page only shows
  the button.
- **2026-11-23. Only the first screen's pictures come with the page.** The
  homepage fetched all five photos and the browser pane's screenshot at
  once, 1.8 MB, and on a phone (4x slower CPU, slow 4G, measured with
  Playwright against the built site) the hero's photo showed at 6.7 s because
  it waited behind the other four. Now the hero's photo is preloaded, every
  other stage asks for its photo when it comes within a screen and a half,
  screens up to 900px get a 1600-wide WebP copy, and the 80px icons use a
  256px file, not the 512px one. Measured the same way afterwards: 292 KB and
  2.1 s on the homepage, 38 KB and 0.6 s on `/docs`, no layout shift on any
  page. The desktop photos are the same JPEGs as before: WebP was not used
  there because the fog is where its banding would show.
- **2026-11-23. What the app windows show is not the page's content.** The
  file preview in a window has headings of its own, which gave the homepage
  three `<h1>`s, two of them a made-up plan's title. They are plain blocks
  now (`AppContent.astro`), and every window carries `data-nosnippet`.
- **2026-11-23. One row opens every section on every page, and headings are
  light and short.** A hairline, the heading at the left in two lines (the
  claim in ink, its other half in grey), one paragraph and a link from the
  middle of the page; then the stage. Inner pages are made of the same row.
  The grey half of a homepage heading used to be the caption of the chapter
  playing: it changed every few seconds and the reader had to chase it, so the
  words now stay and the chapter tabs are the only thing that names a chapter.
  The hero's second button stayed (the newest release). A button to the
  source on GitHub is in the nav and in the closing call, not in the hero,
  where a third button crowded the two that matter there, and
  the questions moved into the right
  column beside their heading. This reverses "one left edge" from 2026-11-11:
  the text now starts beside its heading, not under it. On the homepage that
  is the middle of the page. Inner pages were first given the same split, and
  a whole page of text in the right half read as a sidebar with an empty page
  next to it, so they went back to the measure they had: the name in three
  columns, the text in eight.
  The first pass was modelled on polar.sh and its field guide, and read as
  theirs. Tried and dropped from it: section numbers and a margin index in
  mono, links in mono brackets, grey photographs with film grain, 8px corners,
  a list of the page's sections beside the hero. Also dropped: the two-tone
  heading set as one long line across the page.
- **2026-11-24. On a phone a window is a small window, not a cropped one.**
  This reverses "it stays at its real size and the stage crops it". Cropped,
  three quarters of what a phone showed was the sidebar, the terminal was a
  strip a few words wide, and in the panes film the column each chapter is
  about was off screen. Now the window is as wide as the stage with its
  sidebar folded (a state the app has: the main pane's minimum is 80 points)
  and the terminal wraps, as a terminal does. It is still never scaled. The
  panes and agents films, which are about two parts of the window, keep a
  wider window and pan. Three liberties, taken so the session's name stays
  readable in the bar: no Back and Forward there, one tab in the hero, and
  Settings at the stage's width. Tried on the way: the real bar with all
  three buttons, which left the name two letters ("Qu…"), and Settings at its
  380 points, which cut every switch in half at the stage's edge.
- **2026-11-24. A phone is not handed the download.** Every Download button
  leads to `/download`, which started the download on arrival, on a phone
  too: a Mac app in a phone's Downloads. There the page now offers to send
  itself to the Mac (the share sheet, so AirDrop is one tap) and keeps the
  download, the disk image or the zip, a link away.
- **2026-11-24. No page scrolls sideways on a phone.** `/docs` did: the
  commands table was as wide as its longest command. A table of terms is a
  list there, and `/compare` shows Wortel and one other app, each question
  over its two answers, instead of five columns to scroll through with the
  question out of sight.
- **2026-11-24. A terminal on the site scrolls; it does not drop rows.**
  The films print lines into a full terminal, and the rows that no longer fit
  were taken out of the page, which moved every row under them. Chrome counts
  that as layout shift: 0.036 on a phone while the terminal was a strip, and
  0.108 once it was a whole window there, past the 0.1 that search treats as
  good. The rows now stay, unseen, and the terminal's box is scrolled past
  them to a row's edge. It looks the same and measures 0, on a phone and on
  a wide screen (which was at 0.012).
- **2026-11-24. A photo always covers its stage.** A closer crop was a
  background width (`200%`), which says nothing about height: on a phone,
  where a stage is taller than the photo's shape, the photo ended early and a
  band of the stage's flat colour showed under it (pale, or near black with
  the dark veil). That was the Start stage, the closing photo on `/compare`
  and `/about`, and one bento tile at 360px and under. A crop is now a number
  (`data/photo.ts`): the photo's layer is that many times the stage's width
  and the photo covers the layer, so it is that wide or as tall as the stage,
  whichever is more. Wide screens draw the same crop as before. Since the
  photo now fills a narrow closing stage, what lies behind its words is no
  longer always fog, so the fog there holds through the words before it fades.
  A stage that has not asked for its photo yet keeps its veil, so in dark mode
  it is not a pale box.
- **2026-11-24. Nothing but the stage clips a window.** On a phone the box
  around the window was given its own clip, for the wider windows that pan.
  It also cut the window's shadow off in a straight line above the window,
  which read as a pale band across the top of the photo (a dark one at
  night). The stage clips at its own edges already, so the inner clip is
  gone, and the pan and the two overlays measured against that box (Settings,
  the notification) are measured against the plain one.
- **2026-11-25. The panel under the bento is the site's grey, not a beige
  of its own.** It was `--fog-2`, a cream that nothing else on the site
  used. It is now `--btn-2`, the grey the quiet buttons and a chosen row are
  filled with, and `--fog-2` and `--fog-3` are gone so the beige cannot come
  back by name.
- **2026-11-25. The closing photo has no version line.** "Version 2026.47.4
  · 27 MB" sat beside the buttons as small grey print on the landscape, where
  it could not be read. It is gone at every width (a phone had already lost
  it). The download page says the version and the size.
- **2026-11-26. The letter: an opt-in email list, collected and nothing
  more yet.** Sparkle was the only way to reach people who use Wortel, so an
  update that broke auto-update would have had no one to tell. One form (on
  `/download` after the click, at the foot of `/updates`, on `/letter`), never
  in front of the download and never in the app. Double opt-in: a
  confirmation mail with a link to a page whose button confirms, because mail
  scanners open every link and a confirming GET would confirm every address
  typed in. The same "check your inbox" for every answer, so the form cannot
  tell anyone who is on the list. Kept: address, dates, which form, a random
  token; no IP. Unconfirmed rows go after a week, swept on the next join
  rather than by a cron; leaving deletes the row rather than flagging it. The
  list is D1 (EU jurisdiction) behind the site's own Worker, not `updates/`,
  which only reads and must not go down with a site change. Cloudflare Email
  Sending sends only the confirmation mail, which is what it is for
  (transactional); how letters are sent is decided when there is one to
  send, and every one must carry the leave link the privacy page promises.
  No Turnstile: abuse is held by a hidden field, a per-IP rate limit and one
  mail per address a day, without a third-party script on the page. The two
  button pages are static files at `/letter/confirming` and `/letter/leaving`
  that the Worker serves with the token filled in; `run_worker_first` was
  tried for this and turned every other POST, `/ph` included, into a 405.
- **2026-11-27. A browser's navigation reaches the site's Worker.** Since
  compatibility date 2025-04-01 the assets layer answers a navigation to a
  path with no file itself, with the 404 page, so in a browser the letter's
  confirm link opened "Nothing grows here" and its buttons got a 405; curl,
  which sends no `Sec-Fetch-Mode`, reached the Worker, which is why it was
  missed. `assets_navigation_has_no_effect` turns that off rather than a
  `run_worker_first` list (see the entry above). A file is still served
  without the Worker; only misses wake it. The 404 page drops its query
  before analytics starts, so a mangled link's token is not reported.
- **2026-11-27. The letter's unconfirmed addresses are swept by a daily
  cron, not only on a join.** The 2026-11-26 entry above swept on the next
  join, on the thought that the table only grows through one; but on a week
  with no join, nothing ran, and an unconfirmed address stayed past the week
  `/privacy` promises. A cron (`17 3 * * *`, `scheduled` in
  `web/worker/index.ts`) runs the same delete once a day; a join still runs
  it too, so an address past its week starts again with a new token.
- **2026-11-27. A join answers before its mail is sent, and a failed mail
  is not reported.** Waiting for the mail made a new address's answer slower
  than a known one's, and a failed send answered "sorry" only for an address
  that was mailed: both told a stranger whether an address was on the list.
  Now every valid join runs the same two statements and answers "check your
  inbox"; the mail goes out in `waitUntil`. When it fails, the log says so
  and the claim is undone, so sending the form again tries again, which is
  what the "check your inbox" page already tells someone whose mail does not
  come. The cost: with Email Sending off, the form looks like it worked.
- **2026-11-27. `/learn`: a guide in the order you need it, with its own
  example work, ending under the surface.** Between the homepage (the point,
  once), the feature pages (one feature in depth) and `/docs` (exact), there
  was no page that walks a newcomer through Wortel in order. `/learn` is ten
  parts, from the first agent to quitting, and the last part says the name
  out loud: the window is above the surface, the process holding the shells
  is below it, and quitting takes away only the window. Its pictures are the
  homepage's five films (`StartFilm` and `AgentsFilm` were split out of the
  homepage's sections for it) and five new ones: worktrees drawn as roots,
  the real sidebar with what each signal means, one session driving another
  with `wortel`, a keyboard you hold modifiers on, and the quit film. The
  launch design rejected "a row of steps under the window" (2026-11-11
  above); here the steps are the film's own chapters, follow it while it
  plays and press it, because on a guide the steps are the point.
  Tried and dropped (2026-11-29): one working day, each part at a time from
  08:30 to 23:00. The owner did not like the times. And with the homepage's
  films as they are, the page read as the homepage again: its windows now
  work on an online shop (`LEARN.example`), passed to a stage as
  `data-example` and applied by `Sidebar` in `scripts/app.ts`, which renames
  only what is read, so every scene still finds rows by the canvas's names.
  A film whose window shows a session's own work (a diff, the site's page)
  keeps that session and its folder. The two pictures of what is
  underneath (the worktrees, and the quit film) are flows on a dot grid,
  nodes wired port to port (`.flow` in `site.css`, `scripts/wires.ts`): the
  quit film was a 234-point sidebar on the lake, and a sidebar that small
  read as a squashed app. Also tried and dropped: an index of the ten
  parts under the opening, as a row of links (the owner did not like it;
  the page reads top to bottom). Not done: a sticky index (no pinned
  anything, 2026-10-08), taking keys from the browser on the keyboard (a key
  pressed only lights its cap).
- **2026-11-30. The docs are a page a subject, in Markdown, and ⌘K finds
  anything on the site.** `/docs` was one long page drawn from
  `DOCS_SECTIONS` in `site.ts`. It is now a front page (search, the tour,
  every page by its group, the first keys to know) and fourteen pages in
  `src/content/docs`, each with a cover of the real window where one helps,
  a link back to its part of `/learn`, Copy as Markdown and Edit on GitHub.
  Every shortcut is `/docs/shortcuts`, listed in full and filtered as you
  type; the app's ⌘/ opens it. ⌘K is in every page's nav and searches every
  page, docs section and shortcut (`/search.json`). Each docs page is also
  Markdown at its address plus `.md`, in the sitemap and in the `llms`
  files. A cover drops the sidebar where the subject is not the sidebar.
- **2026-11-30. One line for what Wortel is: "a native macOS terminal for
  coding agents".** The `<title>` said that, the Markdown an agent reads
  opened with "A terminal for your agents. Any of them, side by side.", and
  five descriptions each put it another way. The owner chose the line that
  says what it is, for the title, the Markdown copies, the share card and
  search. The hero keeps "Meet Wortel / A terminal for your agents". Weighed
  and not chosen: the hero's line everywhere (the title would lose "native"
  and "macOS"), and `product.md`'s "for working next to coding agents" (cut
  off in a search result).
- **2026-11-30. The long homepage text is kept for agents, under the page's
  headings.** `SECTIONS` in `site.ts` was an older homepage of ten sections
  that only `index.md`, `llms.txt` and `llms-full.txt` printed, one of them
  "Sessions, not tabs". Retiring it was recommended; the owner chose to keep
  a longer text for assistants. So each entry takes its heading, second
  line, paragraph and link from `HOME`, in the page's order, and adds only
  what it says beyond that: the two cannot carry different headings again.
- **2026-11-30. The site does not say Ghostty's engine is "unmodified", and
  names Ghostty less.** Ghostty is built from source with two additive
  patches (`macos/GhosttyKit/Patches`), so "unmodified" and "exactly as it
  ships" were not literally true. The claim is dropped and Under the hood
  states the two additions once. The owner, the same day: Ghostty was being
  made more important than it is, on every page through the footer's "Built
  on Ghostty" and twelve times on the homepage. It is named where it
  explains something (`voice.md`), and the footer line is gone. The licence
  notices are where they were, in the Terms and `THIRD-PARTY-NOTICES.md`.
- **2026-11-30. The films keep their pace.** Every film was timed at real
  speed against a yardstick of 1 s plus 0.3 s a new word after a chapter's
  last change. Nearly every chapter is short by it, because it counts every
  word an agent prints. Offered: count only what a chapter is about and
  lengthen about ten holds; apply it strictly; or only shorten the holds
  that sit still. The owner chose the last. The quit film's "At work" went
  from 4.5 s to 3 and "Open again" from 5.5 to 3.5. Nothing was lengthened.
- **2026-11-30. Every page of the site has a Markdown copy, and `llms.txt`
  is a map of them.** `/about`, `/download`, `/letter`, `/privacy` and
  `/terms` had none. `llms.txt` lists every page once, grouped as the site
  groups them, each linking its `.md` with a line that says what it answers.
  Tested by giving a fresh agent only `curl`, `llms.txt` and what it links,
  and ten newcomer's questions. A docs page, Settings, was added because
  nothing a person could read said what the Settings rows are or what the
  app sends.
- **2026-11-30. `/compare` was read against every product again, and 25
  cells changed.** The owner asked for it during the final pass. Three
  helpers read each product's own site, docs and repository, and every
  change was opened at its source before it was written
  (`web/src/data/compare.ts`, the header lists the pages). What had moved:
  Superset is Paradev, and its terminals now live under a background daemon;
  Emdash's desktop app is Emdash Classic, on Electron, and adds hooks to each
  agent's config; Conductor is on Electron and says its local sessions end
  with the app; iTerm2 has Session Status and keeps jobs through a crash or
  an upgrade; Warp has a Code Review panel; cmux has a diff viewer; Ghostty
  has AppleScript; herdr has a native app beside the terminal program the
  column describes, now "Herdr TUI". Seven "not published" cells have
  published answers. So the page no longer says Wortel is "the one" that
  answers all three questions, and the FAQ no longer says the difference from
  the agent managers is what happens when you quit: Paradev keeps its
  terminals too. What is still Wortel's alone in the grid is doing it in a
  native terminal with nothing installed into an agent. The page has no date
  on it; the header's is the one to move at the next read.
- **2026-12-07. The site's colours are oklch, and the accent is P3 where
  the screen is.** The owner found the site washed out and asked for oklch
  and P3 throughout. Measured first: the app defines its colours as sRGB
  (`Chrome.swift`, `NSColor(srgbRed:)`), so the site's sampled values were
  already right, and the fog, ink and greys gain nothing from a wider gamut.
  What sRGB was cutting is the accent: the icon's cursor is Display P3, and
  both of the site's blues sat at sRGB's edge. So every colour in the site's
  own CSS was rewritten as the oklch equivalent of its 8-bit value (screens
  before and after differ by at most one step on a text edge), and on a P3
  screen the accent keeps its lightness and hue and takes the chroma P3 has
  room for. The app's windows keep the app's sRGB hex, so they still match
  the app.

## Contributing

- **2026-11-21. A Debug build is its own app unless the Mac opted in.** Out
  of a fresh clone it uses `Wortel Dev` and the bundle id
  `com.gielcobben.Wortel.dev`, so it can't adopt an installed Wortel's
  sessions, replace its keeper (which ends every shell when the protocols
  differ) or prune its UserDefaults. The maintainer's daily Wortel is a Debug
  build from whichever worktree was built last, so the way back is one file
  per Mac, `debug-builds-share-this-folder` in the usual data folder, read by
  `DataDirectory` (the app, the keeper and the `wortel` command) and by
  `scripts/debug-bundle-id.sh` (the bundle id, at build time). Not a
  gitignored file in the checkout: every worktree Wortel makes would lack it.
  Not an environment variable: a launch from the Dock or Finder doesn't carry
  one, and the keeper and the command must reach the same answer as the app.
  Not a bundle id from an `xcodebuild` variable: that would be a second
  opt-in to keep in step with the first.
- **2026-11-21. `bench/measure.sh` measures a throwaway copy.** It used to
  `pkill -9` every running Wortel, the one running the script included. A
  copy with its own bundle id and data folder is stopped by path and pid.
- **2026-11-21. Contributions are under the project's licence,
  GPL-3.0-or-later, and there is no contributor licence agreement.** What
  comes in goes out under the same terms (`CONTRIBUTING.md`).
- **2026-11-21. Wortel is GPL-3.0-or-later.** Chosen over MIT so nobody can
  ship a closed fork of the whole app, and it sits with the three shell
  integration scripts that are GPL already (from Kitty, via Ghostty). The name
  and icon stay outside the licence (`TRADEMARKS.md`); the official builds
  stay free for any use. The Terms said "not open source" and "you may not
  sell it" until this day; the GPL allows selling, so that line went.
- **2026-11-21. The tests get a data folder of their own.** `WortelTests`
  compiles `DataDirectory` with `WORTEL_TESTS`, which points it at a per-run
  folder in `$TMPDIR` unless `WORTEL_DATA_DIR` says otherwise. Before, a test
  that drove a terminal reached `TerminalModeRecorder.shared`, which loaded
  and saved `terminal-modes.json` in the real folder and pruned it to the
  test's sessions: every test run rewrote the running Wortel's file.
- **2026-11-23. CI leaves out `KeeperTerminalProtocolTests`, for now.** The
  first CI runs failed it every time, a different two of its nine tests each
  run, always the same way: a second attach to a live session got a channel
  that ended with no snapshot and no output, and the keeper logged nothing
  (none of `attachTerminal`'s three logged exits). It reproduces on `main`
  (9e7f675) on this Mac with the class run under `taskpolicy -b`: two of four
  runs failed. So it is a keeper race that load exposes, possibly what a blank
  terminal after a reattach is, and it is open. CI skips the class through
  `XCODEBUILD_FLAGS` in `.github/workflows/macos.yml`; `./scripts/check.sh`
  still runs it. Remove the skip with the fix. On 2026-12-01 the other keeper failures
  under load ("Bad file descriptor" on a fresh socket, a keeper said not to
  be running) turned out to be a pty closed twice (`docs/incidents.md`) and
  were fixed; this race is not that, and still fails under load with it.
- **2026-11-23. CI runs only what a change touches.** The first day of CI
  used about 75 macOS minutes, which a private repository bills at ten times
  a Linux minute, and GitHub warned about the monthly limit. The one
  workflow became two with path filters: `macos.yml` (the app, `check.sh`,
  the licence files) and `web.yml` (`web/`, `updates/`), so docs and site
  changes never start a Mac. A newer push cancels the run before it, on
  `main` too. The Ghostty build is saved as soon as it exists rather than
  only when every test passes: no run had reused one, so every run spent
  five minutes building it again. A hung run stops at 30 minutes, not 60.
- **2026-11-24. An agent closes its own session with `wortel close`.** Told
  "delete this worktree", an agent reached for `git worktree remove` from
  inside the worktree, lost the path between messages twice, and needed
  `--force` for the untracked files it had copied in, while closing the row
  in Wortel would have kept the worktree for those same files. Now it runs
  `wortel close` and finishes its reply: the session closes when the turn
  ends (not cut off mid-sentence, as `cd` waits), and the worktree goes as a
  click's would, except that uncommitted files are asked about at once on
  the session's window instead of keeping it, and a yes trashes the files
  shown (by path; a new one keeps it). Return keeps: the sheet arrives
  unasked, so trashing takes a click. Trash, never `rm`, and the branch only when Wortel made it
  and nothing on it is unique. One verb, no `--force` and no `--session`: a
  flag the agent picks would be the agent deciding to throw away files, and
  the question puts that with the person.
- **2026-12-14. `wortel close <session>…` closes other sessions, for a
  tidy-up the person asks an agent for.** Asked to "clean up old dead
  sessions", an agent could list them and nothing more: closing was the
  session's own business. Still no `--force`, and the uncommitted-files
  question still puts throwing files away with the person. What changes is
  who may name the session. Left open, with the reason said back: working,
  waiting for the person, still being made, pinned, a reminder set. Those are
  the person's signs of wanting it, and the agent can't see them. Idle,
  finished and failed close. The skill has the agent ask before closing
  sessions the person didn't name. A plain session closes as its × does,
  not archived: archiving one would change saving and ⌘P, and is its own
  change. `wortel list` gained `USED` (`lastUsed` in the JSON): the person's
  last Return there, else when it was made, so "old" means old to them, not
  to an agent that kept working.
- **2026-11-24. A new worktree session is two lines from the start.** Named
  for its placeholder branch (`brave-river-1a2f`), the row was one line until
  the agent's title came, then grew its branch line and pushed every row below
  it down. Started with a known agent it is now called for the agent
  ("Claude") with the branch underneath while it prepares, so the title
  replaces words and nothing moves. A plain shell keeps the branch as its
  name: nothing will title it, and "Terminal" over its branch would say less.
- **2026-11-26. CI keeps no Zig cache.** `mlugg/setup-zig` saved its own
  cache of about 400 MB after every macOS run, a new entry each time (four
  on `main` in two days), and a repository keeps 10 GB of caches, dropping
  the least recently used. That puts the 32 MB Ghostty build at risk, and
  losing it costs the five-minute build. Zig is only needed when that build
  misses, so `use-cache: false`. The Ghostty cache was checked first: it
  restores in 4 s and the build step then takes 1 s, so CI does not rebuild
  Ghostty per commit.
- **2026-11-27. A note on screen twice draws its marks once.** A file's
  mark-up session is one per path, app-wide, so the file in two windows or
  two splits is one note with a layer over each. Marks drawn over both would
  need an adapter per layer with the ties shared between them: every file
  adapter split in two, for a case that is rare. So one layer has the marks,
  the one last shown or used (a press, a scroll, a chip, its window to the
  front), and the other keeps the note and draws none until it is used.
  What was there before was wrong, not just limited: a mark drawn in one
  window was tied through the other's table, and closing the newer layer
  left the older one making no marks (`macos/docs/architecture/mark-up.md`).
- **2026-11-27. The review for large work is `/code-review max`, not the
  cloud review.** The rule of 2026-11-26 made the multi-agent cloud review
  (`/code-review ultra`) required for anything large or touching privacy,
  telemetry or a page's script, without saying that it is billed: a few free
  runs per account, then about $5 to $25 a run in usage credits. Made a
  standing rule, that is a charge on most merges, and agents were told to
  ask for it. `max` runs in the session on normal usage, and it is what the
  2026.48.3 beta was checked with (20 fixes came out of it). The cloud review
  stays something the owner may start, never something an agent asks for.
- **2026-11-29. Mark-up's ⌘Return types the note into the agent's prompt,
  and still sends nothing.** The owner asked whether a note should go
  straight into the session beside the preview. The first decision
  (2026-11-25) copied only, for two reasons: a note typed in with Return
  can answer a question the agent is asking, and a bar that sends is a chat
  box of its own. Neither is against typing it in without Return, as ⌘Y
  does with a prompt. So Return still copies, and ⌘Return types the note
  into the prompt of the agent in the session the window shows and moves
  the keyboard there; Return in the terminal is the person's. Where that
  would go wrong (no agent, an agent asleep, one asking something, a
  preview window) it copies instead. Built to try out
  (`macos/docs/architecture/mark-up.md`, "When it ends"). Once tried, the
  owner wanted it seen, and Copy not blue: the bar ends in two grey
  buttons with their keys in them, "Copy ↩" and "↑ Claude ⌘↩", the
  second only while an agent is there to take it. The owner's choice over
  a round arrow beside Copy (the commit box's) and over a grey Copy alone.
  Only an agent that reports what it is doing (OSC 7501) gets the note
  typed in: another's question cannot be seen with its session in front,
  and the note could answer it. The rest get a copy and no button.

- **2026-11-30. A picture zooms on its own; text zooms together.** A pinch
  and ⌘+ ⌘− ⌘0 move one thing per preview: the shared type size over text,
  that view's own zoom over a PDF or an image, as Preview, Safari and
  every image viewer do. A PDF used to follow the type size, which made
  ⌘0 do nothing after a pinch and could not work for an image, whose
  zoom has no type size to be a ratio of. The image zoom is not kept: a
  picture opened again opens fitted.
- **2026-11-30. A copied note is done with.** Return or ⌘Return turns
  mark-up off, and turning it on again starts a new note; Esc still keeps
  it. This takes back "After a copy the note is still there" (2026-11-25),
  which the owner chose so a note could be copied again or added to. In
  use it came and went at random: a copied note holds no reload, so the
  agent's edit that reloaded the page (a `file:` page, a dev server's full
  reload) dropped it, and one that did not (CSS, a hot update) left it,
  marks and all, over the fixed page. A reload held while marking up also
  ran the moment the note was copied. The owner, asked, chose done over
  kept-until-cleared, which would have meant finding every picked element
  again on the reloaded page and old marks over the page that was fixed.
  Dropped at the next turn on rather than at the copy, so the bar fades
  out with what was sent in it; words typed while the copy was being made
  keep the note (`macos/docs/architecture/mark-up.md`, "When it ends").

- **2026-11-29. Keys a film presses show in one place: under the window.**
  Each film had placed its own: at the window's foot, in its middle, over
  the split that has the keyboard, in the gap above a prompt, between a
  page's buttons and its note bar. Each place was chosen to cover nothing,
  and together they read as keys turning up anywhere. Now every stage with
  keys keeps a band under its window as tall as the chapters' row above it
  (96, a phone's 72), and the keys sit in its middle (`site.css`,
  `[data-keys]`). The placing code in `panes.ts`, `review.ts`, `markup.ts`
  and `surfaces.ts` and the room terminals kept clear for keys
  (`data-reserve`) went with it. The caps were redrawn as caps (a face lit
  from above, a ring, an edge under it that a press closes), the inline
  `kbd` the same way, and a chord goes down a cap at a time, modifiers
  first, and comes up together (`pressKeys`).

- **2026-12-01. A finished turn's ring is not drawn beside the working dots.**
  The unread ring sat beside the busy indicator on purpose, so a session
  that failed and went straight back to work still said so. With agents
  started again by their own background tasks (a `/code-review` finishing
  wakes Claude a minute after its turn ended), rows showed a mint ring
  and the three dots together, which read as two states at once. Now a
  `.turnDone` ring is left out while the session is busy; a failure, a
  plain command's `.finished` and a session marked unread by hand keep
  theirs. Only the drawing changed: the session is still unread for Sort
  Unread First and Mark as Read, and the ring is back when the work stops.

- **2026-12-01. Code quality is measured, and held by a ratchet.** The
  baseline is `macos/docs/quality.md`: hotspots from git (revisions times
  complexity), fixes traced to the commits that caused them, the incidents
  by kind, the field data, the compiler under stricter settings, the tests
  under the sanitizers. `scripts/check.sh macos` now builds the app before
  the tests (they compile 151 of its 252 files, so nothing proved the app
  itself compiled, the hotspots least of all), and
  `macos/scripts/quality/ratchet.py` holds compiler warnings per file,
  SwiftLint findings per rule, tests with a runtime issue (Auto Layout
  conflicts) and Periphery's unused code to `macos/quality-baseline.json`:
  lower, never higher, except by a hand edit a reviewer sees. Warnings
  differ between compilers, so they are held only under the Xcode major
  version the baseline came from, and CI picks the newest Xcode it has. SwiftLint runs bug rules only (a crash, a leak, a lost
  error, a condition that can't be what it says); no style rule and no
  reformat, which would bury `git blame` and collide with every agent working
  in the checkout. The repository is public, so the longer CI run costs time,
  not money. Not chosen: a crash and hang rate per active user as the
  verdict on a change. Since crash reporting shipped there were 66 launches
  from a handful of people and no crash or hang event at all; one person's
  afternoon moves a release by 30 points.

- **2026-12-01. One odd field in `sessions.json` costs that field, not the
  list.** A property test over generated files (`SessionFileTests`) found
  that any optional field of a type this build doesn't expect, in any one
  session, made the whole file unreadable: set aside, and the app started
  with one empty session, every session's id gone. A beta and a regular
  build on one Mac read each other's files, so a field whose type ever
  changes would do it. `PersistedSession` now needs only the id, and reads
  every other field leniently, as it already did the split tree and the
  panes' tabs. The same day, saved state and resume left `SessionManager`
  for `SavedAgent`, pure and tested, and `SessionStore.saveNow` writes
  nothing until `load` has run, whoever calls it (the 2026-09-29 rule, which
  only `SessionManager` kept before).

- **2026-12-12. A voice call has a second voice, Supertonic 3, behind an
  engine boundary; Apple's stays the default.** Apple's best Dutch voices
  sounded flat next to it, and of those tried it was the one good in Dutch
  as well as English (Kokoro has no Dutch). It runs on the Neural Engine
  through FluidAudio (Apache-2.0), pinned at 0.18.7, the first version
  with it; FluidAudio was already the candidate for Silero and Kokoro.
  Every engine is one protocol (`VoiceSpeechEngine`): a piece in, its
  sound, word marks if it has them and an end out, and a cancel; the
  speaker does the rest the same for all, so a third is one file. Apple
  behind it is unchanged sample for sample. Supertonic makes a piece whole
  in 50 to 100 ms, gives no word marks (where its words are is estimated,
  `voice-call.md`), and any piece it can't make is Apple's.
- **2026-12-12. Supertonic's model lives in the data folder, fetched only
  when asked for.** Choosing the engine in Settings chooses it; the
  download is a button of its own under it, after its size and a link to
  its licence, whose use restrictions the person is agreeing to. Until it
  is down, and in a call started before, Apple's voice speaks. 209 MB in `voice-models/supertonic-3`, a pinned Hugging
  Face revision, with a mark written only once a test sentence had sound,
  so nothing half-downloaded is used. Not in `~/.cache` (FluidAudio's
  default): the data folder is what Wortel removes, backs up and counts as
  its own, and a Debug build's `Wortel Dev` keeps it apart. Not in the
  app: 220 MB is too much for a choice few make, and the weights'
  OpenRAIL-M licence asks less of an app that doesn't ship them.
- **2026-12-12. A release doesn't carry FluidAudio.** Linked but unused, it
  made the app 48 MB larger and loaded Core ML and NaturalLanguage at
  launch. The voice call is Debug only, so Release leaves the package's
  object files out of the link and removes its resource bundle
  (`macos/docs/building.md`). Measured: the same size, libraries and
  symbols as before. The package is still fetched and compiled, about 45 s
  of a release build, rather than a second project or a Debug-only
  package, which XcodeGen can't express without either.
- **2026-12-12. A voice call can hear with NVIDIA's Nemotron, a third
  recogniser, downloaded on a button of its own.** Speech recognition has
  no Dutch and dictation is weak on technical words; Nemotron-Labs-Unified-ASR
  0.6B hears 25 languages, Dutch among them, streams, and never rewrote a
  word it had given in the research. It runs through FluidAudio, already
  linked for Supertonic 3, at the same pin (0.18.7). Its model (620.9 MB,
  OpenMDW-1.1) is fetched as Supertonic's is: never by choosing it, only on
  the Download button under it, after its size and its licence. A call
  never waits for it: it starts with Apple's recogniser and hands over to
  Nemotron between turns once it has loaded, and until it is downloaded
  it is Apple's, said on the card. A final is made by finishing and
  resetting the model at the listener's `finalize`, with the samples
  counted so none is lost or given twice, and by itself after 3 s decoded
  past its last word. No hints: FluidAudio's vocabulary boosting needs an
  English-only second model and a second pass at every turn's end.
  Measured on the owner's seven recordings (`macos/docs/voice-call.md`):
  turns end as soon as dictation's (1.16 s after the sound, median), a
  word comes back 0.5 s after it is said, and it threw 3 speculations as
  revised where speech recognition threw 28. It is a choice, not the
  default: a 620 MB download, and on a Mac whose Neural Engine can't take
  it (a full disk did that) it falls seconds behind.
- **2026-12-12. Hearing that stops on its own is started again, and the
  card says so.** A recogniser whose results ended for a reason other than
  our own `stop()` (Apple's results stream throwing or finishing, Nemotron
  failing to take audio, decode, finish or reset) left the call deaf with
  the card still saying it listened. Each recogniser now says once that it
  ended (`VoiceRecogniser.onEnded`, a fixed-word reason, never after
  `stop()`), and the call tries the same recogniser once more, then the
  session's other recogniser for the language, then says "Can’t hear you"
  on the card. Tries are counted again after 30 s of working hearing, so a
  recogniser that fails at once is not retried forever. A restart, not a
  second recogniser kept warm: the failure has not been seen in a call.
- **2026-12-12. A downloaded voice model is ready only once it runs at
  speed, and Nemotron that falls behind in a call hands the call back.**
  On the owner's Mac with its disk full, Core ML ran both models on the CPU
  at many times the cost, and Nemotron's turns came seconds late, while
  its row said Downloaded. Loading proved only that the files opened. Now
  the ready mark is written after a timed run (Nemotron decoding 2 s of
  silence, Supertonic making a sentence), and one that takes more than half
  the audio's length is marked slow: its row says so in plain words, with
  Try Again, and no call is handed to it. In a call, Nemotron checks the
  same ratio every 5 s of audio; two slow checks in a row end it as fallen
  behind, and the call goes back to Apple's recogniser for the rest of the
  call, the card saying so. Half, because on this Mac the CPU alone runs
  Nemotron at a third of real time and keeps up; a check of the decode
  rather than of free disk space, because speed is what the call needs and
  a full disk is only one way to lose it. (In a call, replaced the same
  day by the lag check below; the ready check takes a slow result again.)
- **2026-12-12. A recogniser falls behind in a call when its words are
  late, not when it is slower than half the audio.** The ratio check ended
  Nemotron twice in one evening of the owner's calls on a Mac busy with
  builds: three 5 s checks at 52 to 63%, while the call as a whole ran at
  44 to 48% and words came back half a second after they were said. It was
  keeping up, and the fall back to speech recognition made those calls
  worse. Now it is the audio waiting after each step: more than 2 s at
  every step for 5 s ends it. A model at 45 to 65% of the audio's time
  never does over a whole call; one slower than the audio does within
  about 21 s at 1.2 times and 11 s at twice (harness, 2026-12-12). A ratio
  near real time was the other way: it says nothing about a backlog that
  is caught up from, and still ends a call on a busy minute. The ready
  check keeps its half, being made once at a quiet moment, but a slow
  result is taken again, up to three times two seconds apart, before the
  model is marked slow.
- **2026-12-12. Choosing a recogniser leaves the Settings language alone
  when it hears that language in any region.** Only the very locale used
  to count, so on a Mac in English (Canada), or English with the
  Netherlands region, choosing Nemotron (which lists languages, not
  regions) turned "as the Mac" into a fixed American English, and choosing
  back didn't undo it. A call already heard the language in the nearest
  region a recogniser has. The default now moves only when the recogniser
  chosen can't hear its language at all (Dutch, then speech recognition),
  to the nearest it can, so the row never shows a language the list
  doesn't have.
- **2026-12-12. A recogniser taking over a voice call is given the second
  before it.** The first command after Nemotron took over came out as
  another word, twice. A take lands at the first quiet moment, which can
  be the moment the user starts again, and the new recogniser began at
  the take, mid-word. Begun 0.1 s after a short turn's first sound,
  Nemotron got 2 of 12 right; begun 0.25 s before, 8. The feeder keeps
  its last 1.5 s of buffers, and `take` gives the new recogniser the last
  second first, never from before the last sound went quiet or before a
  mute, under the input's lock. A take only after a longer silence was
  the other way: it would wait out a user who keeps talking, and still
  lose the start of the turn that ends it.
- **2026-12-13. A voice call's engine goes when the call ends, and a
  change that changed nothing starts the same engine again.** Opening the
  menu bar item's menu to record a call made it hold that call after it
  ended, engine and voice processing too, until the menu was opened in
  the next call: letting it go then stopped the live engine (two seconds
  of hearing lost, four recorded calls of seven), and while it lived two
  calls in a row stopped at every start and ended themselves. The menu
  now holds the call weakly, and `VoiceAudio.stop` lets the engine go
  whatever holds the call. A change with the same devices, rates and
  formats restarts the engine in place, once, instead of setting voice
  processing up again on a new one, and a switch whose engine stops at
  its own start three times ends at once instead of rebuilding for 10 s.
  A rebuild stays the answer to a real change of device or rate: that is
  what it protects against.
- **2026-12-13. Smart Turn makes a pause it is sure of longer, and never
  ends a turn sooner.** On the owner's 15 recordings of 2026-12-12 (369
  pauses, 155 turn ends), Smart Turn's own policy (0.5 s on "complete",
  3 s on "not complete") would have cut off 25 turns where today's word
  rule cut off 20, and answered 24 finished turns 2.3 s later. Waiting
  on every "not complete" kept more but cost every false one; the
  model's "complete" can't be trusted to end a turn sooner (it heard 10
  of the 20 cut-offs complete). So the call waits 1.5 s instead of 0.7
  only where the model is sure (p under 0.2) and answered in time: 13
  cut-offs, 17 finished turns answered 0.8 s later, none sooner. With no
  answer the word rule decides exactly as before.
  `macos/docs/voice-call.md`, "Smart Turn decides the unsure pauses".
- **2026-12-13. A voice call still opens without a word, and now with a
  tone.** The 2026-12-12 decision stands: no "I'm listening", nothing to
  talk over. A soft pair of notes rising (0.29 s, about -18 dBFS) plays
  once the microphone's first buffer has come, through the call's own
  player so it is on the call's speakers and in the echo canceller's
  reference, and counts as the voice for the gate while it plays; the
  same pair falling plays once a call that opened has closed. Made in
  code, no sound file. No ready tone on a call Wortel rang or that opens
  with what happened: its first words say the same.
  `macos/docs/voice-call.md`, "Two tones: ready and hang-up".


**2026-12-13. Smart Turn makes a pause it is sure of longer, and never ends a turn sooner.** On the owner's 15 recordings of 2026-12-12 (369 pauses, 155 turn ends), Smart Turn's own policy (0.5 s on "complete", 3 s on "not complete") would have cut off 25 turns where today's word rule cut off 20, and answered 24 finished turns 2.3 s later. Waiting on every "not complete" kept more but cost every false one; the model's "complete" can't be trusted to end a turn sooner (it heard 10 of the 20 cut-offs complete). So the call waits 1.5 s instead of 0.7 only where the model is sure (p under 0.2) and answered in time: 13 cut-offs, 17 finished turns answered 0.8 s later, none sooner. With no answer the word rule decides exactly as before. `macos/docs/voice-call.md`, "Smart Turn decides the unsure pauses".
- **2026-12-13. A voice call can hear with NVIDIA's Parakeet, a fourth
  recogniser, read again from the turn's first sound every quarter
  second.** In the research on the owner's recordings it got as many
  short turns exactly right as any (18 of 19), and it hears the same 25
  languages as Nemotron, telling them apart itself. It doesn't stream, so
  the stretch is read whole every 0.25 s, with FluidAudio's window reuse
  keeping a read under 0.1 s past 15 s; FluidAudio's sliding window was
  not used. The same download row, ready check, keep-up rule and
  hand-over as Nemotron's (483.3 MB, CC BY 4.0, credited in
  `THIRD-PARTY-NOTICES.md`). The call's language only tells it the
  script, Latin for every Latin-script language, as the hint for French,
  Czech and Slovak would take words out. Two costs, measured in the
  replay (`macos/docs/voice-call.md`, "Parakeet"): read again, a shown
  word can change, which every rule acting on a guess already allows
  for; and over the voice's echo and in quiet it writes a word or two at
  a time, so a read of one or two words none surer than 0.4 is no words.
  On 55 short real turns that drops 4, all heard wrong anyway; in the
  replay it took turns with no sound of the user's from 220 to 57 (85
  once a word's punctuation no longer counted against it and a word read
  away for one read could come back, review of 2026-12-13). Still
  open: it hears much more under the voice than Nemotron (words that
  would stop the voice 24 to 26 times in the seven recordings, Nemotron 3), and
  how much of that the call's echo test removes is known only from a
  call. It is a choice, not the default.
- **2026-12-13. Words said just before a mute are answered.** A mute
  dropped the turn in hand, and in a call that lost 42 words the owner
  had just said while a pause was waited out. Now a mute with the user's
  words in hand ends that turn at once (no pause, hold or Smart Turn
  wait, only recognition catching up so its last words are in) and sends
  it to the mind with a sentence saying the user muted and can't answer,
  so it asks nothing. The reply is spoken with the mic shown muted, and
  nothing said meanwhile acts; the call is muted as ever once it is over.
  A mute with nothing in hand, and the moon, are as before. Kept small:
  the owner plans to split mute (the mic only) from a pause later, and
  this doesn't build toward that.
  2026-12-13, after a review: nothing said after the press reaches the
  mind. The turn kept at a mute could carry on past it (the gate
  opening, or a late final restarting its pause), and room talk could
  ride in as its late words. Now every result whose sound began at the
  press or runs past it is dropped until the call is unmuted, asleep or
  muted as ever; a kept turn that isn't one to answer starts no reply;
  an error from the mind mutes the call at once; unmuting keeps a
  call-back the reply armed. The kept turn has a deadline of its own
  (1.5 s), so the call always hears back about it.
- **2026-12-13. Mute or the moon during a call-back's goodbye hangs up,
  the call-back kept.** Pressed while `call_back_when_done`'s goodbye
  played, either disarmed the call-back without a word and left the call
  muted or asleep. The mind had said it would hang up and ring back, so
  the press now ends the call at once and the call-back stays armed:
  muting a call that is hanging up leaves nothing to unmute. An error
  line said in the goodbye's place still hangs up after it (no change);
  talked over, it calls the hang-up off, as talking over the goodbye
  does, and an owed hang-up or sleep never outlives its reply.
  2026-12-13, after a review: an error from the mind while muted for a
  reply that asked for a call-back ends the call the same way, the
  call-back kept: it used to mute the call and disarm it.
- **2026-12-13. Faint words with the gate shut are nobody's, for every
  recogniser.** In the owner's Dutch calls Parakeet wrote fillers, and
  whole made-up English phrases, out of the voice's echo and the room;
  turns of them, with no gate opening, stopped the voice. Words that come
  with the gate shut whose loudest window is at or under the opening
  level that knows the user less 8 dB (the watching gate's: the gate
  itself still opens at -42; -45 with the user at -20, -50 before their
  level is known, -40 over the voice) are now dropped: no turn, no held
  pause or reply, no stop, counted in fixed words. The from-afar test
  still skips the voice, as its echo would set the level; this one reads
  the loudest window, which the echo can only raise, so over the voice
  it keeps more, never less. In the nine recordings' replay it took
  turns of no sound of the user's from 81 over the voice and 6 in quiet
  to 42 and 5, and no turn of the user's was lost. Measured on the
  owner's quiet echo (-59 to -67 dBFS); on loud speakers the echo can
  sit above the line, and the echo rules stand alone there. Parakeet's
  floor was chosen again with it in place and stays 0.4: no floor brought
  back 22 of those turns and 5 stops, and cost the user's turns 0.7 s;
  the floor costs no short real turn. Telling Parakeet the call's
  language instead of the Latin script changed no word in 131 stretches,
  so short Dutch replies it writes as English stay so.
  `macos/docs/voice-call.md`, "Faint words" and "Parakeet".
  2026-12-13, later: a faint final ends its stretch and keeps the guess
  that stood for it. Taken as a final of no words (a694232c, after a
  review asked that it end its stretch), it took the user's words out of
  the turn, and the rest was judged again over the voice: in replays
  the voice was stopped with the gate shut where it hadn't been.
- **2026-12-13. The voice call's states get a pure core, tested by random
  calls, before it drives anything.** Review after review found the same
  kind of bug in the call: a state that never clears (Thinking for good, a
  muted reply the call can't leave, a hang-up carried out at the end of an
  unrelated reply, an update never told). Fixing each where it was found
  left the next one. `VoiceCallCore` holds the decisions those states live
  in as one value: the phase, the quiet, the reply with a watchdog, what a
  reply asked for after it (tied to that reply), updates waiting, the end.
  It describes the call as it is meant to be, so the seven suspects and
  five known defects are right in it, each pinned by a test named for it.
  A random-sequence test checks its invariants after every event of
  scripted calls answered by a small world, and that every call comes to
  rest once the world goes quiet. `VoiceCall` doesn't use it yet: the next
  steps run it in shadow and compare, then hand it the quiet, the reply,
  the updates and the end, one at a time, so each can be tried alone.
  Decided with it: a mute or the moon during a call-back's goodbye keeps
  the call-back (the goodbye is cut, the call ends and rings back as
  promised), and a goodbye cut by an error line still hangs up once the
  line has played. `macos/docs/voice-call.md`, "The call's core"; the map
  it was built from is `macos/docs/voice-call-states.md`.
- **2026-12-13. The voice call's core shadows the call before it drives
  it.** `VoiceCall` feeds `VoiceCallCore` the events it handles, at the
  place it handles them, applies none of the core's effects, and logs in
  fixed words where the two disagree for more than a second, the core's
  broken invariants, and a summary at each call's end, also into the
  recording's events. Real calls judge the core this way before any
  decision is handed to it, and a disagreement can never change the call.
  The second's grace is because the core decides at once what the call
  decides on timers of its own; shorter, every sound's judgement would be a
  line. `macos/docs/voice-call.md`, "The core in shadow"; the wiring is
  section 7 of `macos/docs/voice-call-states.md`.
- **2026-12-13. Every voice call leaves a scorecard, and the replay judges
  against a baseline.** The hardening plan needs numbers before and after
  each change, from real calls and from recordings. At a call's end one
  line of counts and times goes to the log and to `voice-scorecards.jsonl`
  in the data folder (Debug only, capped at 512 KB by dropping the older
  half), counted from the same fixed-word marks a recording's events
  hold, so nothing of the call's words is in it. The replay runs a
  recording three times and keeps each metric's median and spread in
  `voice-recordings/baseline.json`, beside the recordings and never in
  the repository, and fails a pass worse than that beyond the spread: one
  run moves by a stop or two, so a single run proves nothing. Words per
  run were left out as a metric (one recording swung from 225 to 411).
  `macos/docs/voice-call.md`, "The scorecard" and "The replay's baseline".
- **2026-12-13. A recording keeps the voice's own words beside it.** The
  owner agreed: this Mac only, Record This Call only. `-voice.txt` holds
  each piece the voice said and when it sounded, so echo can be judged
  against what was actually said; the events file still holds no words,
  and the user's words are in no file. Swept with the recording after 30
  days. `macos/docs/voice-call.md`, "Recording a call".
- **2026-12-13. A call the owner starts keeps the session's call-back
  until it tells the news.** When the owner calls a session whose
  call-back is still armed, the call-back stays armed while the agent
  works, and is used up once the call has sent the session's news (its
  answer, a held answer, a question, an error) to the mind. Told means
  sent, not queued, so an answer a mute held when the call ended still
  rings. New work after the answer has no call-back unless the mind arms
  one. Before, the first report routed into the call used it up whether
  it was told or not, so an answer held by a mute was lost.
  `macos/docs/voice-call.md`, "Edge cases, as a real call has
  them".
- **2026-12-13. Calling off the mind's call-back puts back the one from
  before the call.** A call-back armed before the owner started the call
  is set aside when the mind arms its own (`call_back_when_done`). If
  that one is then called off (the owner talks over the goodbye, or
  another reply begins before it is said), the one from before is armed
  again, unless the call told the news since or it has run out. Before,
  calling it off disarmed every call-back for the session while the agent
  still worked, so nothing rang when it finished: the same loss the rule
  above exists to prevent. `macos/docs/voice-call.md`, "Edge cases, as a
  real call has them".
- **2026-12-13. The voice call's core decides the quiet.** Mute, sleep,
  muted-for-reply with its kept turn, and the hang-up or mute a reply asks
  for are decided by `VoiceCallCore`, and `VoiceCall` only does what each
  event's step says (`VoiceCall.perform`), keeping no flag of its own for
  any of it. The rest of the call stays its own, shadowed by the core. The
  quiet went first because its past bugs were all one kind, a flag left
  set by one of many paths, which a single owner makes impossible rather
  than fixed again. `macos/docs/voice-call.md`, "The core decides the
  quiet".
- **2026-12-13. Until a fact is handed over, the call's version is the
  truth for the core.** Where a decision of the quiet reads the reply
  (finished, stopped, over a reply, the tool's turn, its error), the call
  tells the core what it did and the core takes it, logging where its own
  model differed; it never acts on its own inference there. The reply's
  30 s watchdog went back to counting only: the call never had one, and
  acting on it stopped muted replies and disarmed call-backs in review.
  The owner chooses its behaviour from real numbers. `macos/docs/voice-call.md`,
  "The core decides the quiet".
- **2026-12-13. A call's audio starts only once this process's sound
  before it has let go, and an engine that stopped at its own start gets
  a new engine.** Two calls on Bluetooth headphones (a call-back answered
  from the ring, and End & Answer a second after the last call) started
  voice processing while the headphones were moving between profiles: a
  struggled start, an engine at 48 kHz on a device at 24 kHz, a robot
  voice, a microphone handing over silence that counted as "the
  microphone is back". Now the ring, a call's engine and the hang-up tone
  mark their end, and a start within 2 s of the mark waits (at most 2 s
  from the wait's start, without holding main) until this process runs
  neither default device; End & Answer plays no hang-up tone; a restart
  in place needs a start that held and its input running; a closing card
  goes at once when another opens. The engine's and the devices' rates
  are logged at every start and switch, not acted on: a healthy and a
  dead Bluetooth start read the same engine formats, and a rebuild on a
  mismatch, tried first, could cost every Bluetooth call a second engine
  (review). No level check: the recordings show none tells a quiet room
  from a dead microphone. The engine's start itself still holds main (1.6
  s a call, 6.2 s that one): its own change. Not proven without a real
  call on the headphones. `macos/docs/voice-call.md`, "A call opened on
  Bluetooth headphones right after other sound".
- **2026-12-13. The ready tone waits until the call can hear, and on
  Bluetooth until sound has gone out, and is about half a second.** It
  played on every call that day and was never heard on Bluetooth
  headphones, read as their move to the call profile swallowing a 0.29 s
  tone. Now it plays only while the call listens with no switch under
  way and the running engine's microphone heard, on Bluetooth after 0.5
  s of rendered output (the nearest signal there is; the half second is
  not measured), within 2 s of the engine's latest start, once a call;
  and it is 0.52 s at peak 0.2 with a little sustain, the hang-up tone
  lengthened with it as it shares the code. `macos/docs/voice-call.md`,
  "Two tones".

- **2026-12-13. A goodbye over the call-back's goodbye keeps the
  call-back.** In a real call "okay, bye" over the voice's goodbye took
  the turn, called the call-back off, and the mind then ended the call
  with nothing armed. Talked over, the call-back's fate now waits for the
  turn as it ends: a goodbye of the user's own (short closing words, in
  English or Dutch) hangs up with it kept; only a question or a new
  request calls it off and keeps the call open. If the mind ends the call
  in its reply to that turn, or to a goodbye straight after, the
  call-back is put back. `macos/docs/voice-call.md`, "call_back_when_done".
  The same day: a turn that says not to call back ("don't call me back",
  "bel me niet terug", and with a call-back at stake also "no need, bye"
  or "laat maar") calls it off with no net and cancels the session's
  call-backs, one armed before the call too, so nothing rings later; a
  turn that takes the turn only as the goodbye ends is decided the same
  way as one with words in hand.
- **2026-12-13. A call-back's answer is newer than its request.** An
  answer is taken for a call-back only if it was written after the
  request it waits on reached the session (`ask_agent`'s send in the
  arming turn, or the arming less 5 s when none went), and never one a
  call told before the arming. Armed 0.2 s after a request, a call-back took the
  answer before for its own and would have rung at once with old news.
  Told means sent to the mind, not queued: an answer still waiting at the
  arming stays the call-back's.
- **2026-12-13. A call-back rings with the display asleep or the screen
  locked.** It used to be a missed call at once, on the reasoning that
  nobody would see or hear it. Two call-backs were missed so in one
  evening: the Mac kept awake by an app, the display asleep, macOS raising
  its lock screen as it slept and letting the owner back in on the first
  touch without a password. Dark or locked is not away. Now only another
  app on the microphone (a meeting) stops a ring. One begun dark or
  locked rings until the screen is seen, up to 60 s, and 20 s more from
  then (at most 80 s), to wake the Mac and unlock it.
  `macos/docs/voice-call.md`, "Call back".
  `macos/docs/voice-call.md`, "Call back".
- **2026-12-13. A voice call is muted or paused, never asleep.** Mute
  and sleep were one state with a flag: both stopped the voice and
  dropped the reply, and either came back by "Hey Claude". The owner
  wanted them apart: mute for talking to someone in the room while the
  call goes on, pause for "not now". Mute is the microphone's alone: the
  voice talks on (a reply plays to its end, a new one may start, the
  session's news is told), only the words in hand at the press are
  answered, and only a press of the mic unmutes. Pause stops the voice at
  once and holds the reply where it was cut; the mind is not interrupted
  and writes on; only "Hey Claude" is heard; a press or the phrase alone
  plays the reply on from the start of the cut sentence, or plays the
  ready tone if nothing was held (no "I'm here"); the phrase with more
  words drops the held reply, tells the mind where it was cut, and is a
  turn; news waits and is told on the resume. The mind's `sleep` tool is
  `pause_call`. During a call-back's goodbye a pause hangs up at once and
  a mute lets the goodbye play out, then hangs up, the call-back kept
  both ways. What was "muted for a reply" is only the kept turn now: its
  reply ending leaves the call muted, and an error in it is said aloud,
  a call-back the reply armed carried out once that line has played.
  `macos/docs/voice-call.md`, "Muted and paused".
- **2026-12-13. A call-back's goodbye doesn't wait on the mind.** A call
  took 33 s and three rounds to hang up: after the goodbye the mind looped
  on `stay_quiet`, the voice's finish waited for its turn to end, and the
  owner's "okay" after a goodbye said whole called the call-back off. Now
  the first `stay_quiet` with a hang-up or pause owed finishes the voice, a
  second one in the same reply is told to end the turn, and words over a
  goodbye with nothing of it left to say leave it to the turn, where an
  acknowledgement hangs up too, the call-back kept, while a question or a
  refusal does not. An update that comes meanwhile waits and is not said
  into the goodbye; news still untold at the hang-up rings with the
  call-back.
  `macos/docs/voice-call.md`, "Hung up: Wortel rings".
- **2026-12-13. The wake phrase follows the session's agent.** In a Pi
  session "Hey Pi" also resumes a paused call, in a Codex session "Hey
  Codex"; "Hey Claude" keeps working everywhere, as the voice is Claude.
  The agent's name counts only after a greeting and only in its own
  session, and its spellings are what Apple's speech and dictation,
  Nemotron and Parakeet wrote for generated speech, with near-misses run
  to decide what is left out ("bye", "pay", "code"). The card names the
  agent's phrase. `macos/docs/voice-call.md`, "Muted and paused".

- **2026-12-13. The titlebar's phone shows a call-back waiting.** Asked
  for a call-back, the owner had nothing on screen saying one was armed
  until it rang. With no call on and one armed, the phone carries a
  steady blue dot (the owner's colour; a call on, ringing or a missed
  call win over it), its tooltip names the session, and a click calls it
  now, the call-back kept until that call tells the news. Two or more:
  the latest armed is named and called, the rest counted. Session ▸
  Cancel Call-Back cancels the one of the session in front, or the
  latest. `macos/docs/voice-call.md`, "Hung up: Wortel rings".
  2026-12-16: a click calls the session in front, as ⌃⌘T, not the
  latest armed. From another session the click rang the session that
  asked to call back, and the owner reported it as a bug.

- **2026-12-14. Over a voice that gave way, only a final stops it.** Twice
  on the Mac's speakers a one-word guess stopped a reply for good and its
  final then had no words. Ducked or paused, a guess of words that take a
  turn now keeps the voice paused; their final stops it, and a final that
  is empty, echo or a backchannel lets it play on from the pause. A turn
  ending on a guess over it asks for its final first (at most 1 s), and
  words that stand as a guess for 4 s stop it anyway. Not ducked: as
  before. A rule on held words, or on two words, would have missed one of
  the two cut-offs.
  `macos/docs/voice-call.md`, "Talking over the voice".

- **2026-12-14. The voice call ships in betas, no switch (owner,
  2026-12-14).** It was `#if DEBUG` since 2026-12-11, kept to development
  builds until the privacy question was settled. Beta testers know a feature
  may be unfinished, so a release now carries the call as Debug has it, on
  macOS 26 and later: the Session menu's items, the titlebar's phone, the
  menu bar's call section, the Voice tab in Settings (not argued row by row
  yet, `macos/docs/architecture/settings.md`), Claude Code's Stop hook
  (installed on macOS 26 only, where an inbox reads it), the skill's voice
  section, Smart Turn's model and FluidAudio (about 48 MB more in a
  universal app, `macos/docs/building.md`), without its LuxTTS data bundle,
  which nothing Wortel calls reads and a build phase removes.
  No flag and no hidden default. Debug keeps Record This Call, a
  developer's tool; old recordings are swept at launch too. The microphone
  and speech recognition prompts name Wortel's own use beside a program's
  in a session. Before it shipped, a privacy audit and two security
  reviews the same day: the voice types nothing while the agent waits on
  the user (by the program's own state, not the dot showing clears) or can
  report and isn't, presses Return only for an agent that reports, types
  one line with no control characters, and into an agent with no
  reporting only as a bracketed paste, leaving Return to the user; the
  mind keeps the user's routing and opt-outs (Bedrock, Vertex, a proxy,
  `DISABLE_*`) from Wortel's environment, the user's and the managed
  Claude Code settings, and the session's agent's shell when it names a
  route, never a project's settings (a cloned repository could redirect
  the call) nor a bare key exported for another agent, and still nothing
  that ties it to a session; model downloads send no Hugging Face token,
  while shells keep theirs; the Stop hook writes only while a call or a
  call-back is on; and the privacy page gets a voice call section,
  drafted on the branch, published only once the owner approves its
  words. `macos/docs/voice-call.md`, "Privacy, before it shipped".

  in a session. Before it shipped, a privacy audit the same day: the voice
  types nothing while the agent waits on the user (by the program's own
  state, not the dot showing clears); the mind keeps the user's routing and
  opt-outs (Bedrock, Vertex, a proxy, `DISABLE_*`) from Wortel's
  environment and Claude Code's settings, and still nothing that ties it to
  a session; model downloads send no Hugging Face token; and the privacy
  page gets a voice call section, drafted on the branch, published only
  once the owner approves its words. `macos/docs/voice-call.md`, "Privacy,
  before it shipped".
- **2026-12-14. Pi's file is the one its turn wrote, and no answer is older
  than the turn.** After a `/new` or `/resume` inside Pi, a voice call read
  the conversation Pi had left and spoke its last answer as the new turn's.
  The call and the turn's banner now take Pi's file the way Codex's is
  taken: the one a turn wrote since it began, the known conversation first
  only when its id is exact, else one a user's message since the turn began
  is in, never one another session is in (its known conversation, or the
  file its turns were last found in), and none when two could be. Pi's own session folder settings are read. And the call's
  turn-end read, for every agent, takes nothing written before the turn:
  the banner's words rather than an old answer. Resume still goes by the
  conversation Pi started in: following a guess there is what put four
  sessions into one conversation (2026-11-20). `macos/docs/voice-call.md`,
  "Which Pi file".
- **2026-12-14. The warning comes when the version is read, not after 20 s
  of silence.** An agent that can report and runs a version too old to was
  told to update only after it had said nothing for 20 seconds: a leftover
  from when silence was the evidence, which 2026-12-03 ended. Now the
  version is read two seconds after the agent's interface is up (bracketed
  paste on, looked for every half second), and the triangle comes then: the
  two seconds give one that reports the time to, so a misread version is
  still caught by the report. Still
  only for an agent seen starting, never for a version that can't be read
  or is current, and `agent_outdated` once per run. A voice call on such a
  session says so on its card and to its mind from the start, reading the
  version itself when the watch hasn't. `macos/docs/agent-signals.md`, "An
  agent too old to report"; `macos/docs/voice-call.md`, "An agent too old
  for the call".
- **2026-12-14. A call's mind is the session's own agent, on its own
  default model (owner, 2026-12-14).** The mind was always `claude -p` on
  Sonnet 5.5, so a person with Pi or Codex and no Claude Code couldn't
  call. Now it is the session's agent when that is Claude Code, Pi or Codex
  and runs here, else the first of those three that does, and the call
  says what to install when none does. Every engine works the same way
  ("consistency and simplicity", the owner's words): one adapter each
  behind `VoiceMind`, one stream of events, no `--model` passed so each
  thinks on its agent's own default (Claude Code too, which loses the
  Sonnet default; a model chosen before stays), and one Model row in
  Settings, Voice, a menu grouped by agent with each one's default first,
  stored per agent, rather than a row per agent. Each runs in an empty
  folder with none of its own coding tools, settings, skills, context
  files or the user's MCP servers; Pi and Codex take only their own
  routing, and only from a session whose agent is the same engine; Codex
  gets a home of the call's own with the user's `auth.json` linked, not
  copied. What the user says goes to the provider of the agent the call
  thinks with, under that agent's login. A setting to pick the engine was
  not added: the session's agent is the answer, and the fallback is a
  fixed order. `macos/docs/voice-call.md`, "The mind runs on the session's
  agent".
- **2026-12-14. A call's engine is never one a project can plant, and
  each runs on a home of the call's own (review of 1d8df1b2).** The
  session's agent's engine is the file its process runs; any other is
  found only on Wortel's own `PATH`, the install folders and the login
  shell, never a relative folder, `node_modules` or the session's folder or
  repository: the session agent's `PATH` is gone from the search. Pi gets
  its own agent folder as Codex gets its home (the user's login and models
  linked, only the model and network keys of their settings), as Pi starts
  every server in the agent folder's `mcp.json` whatever `--tools` says. A
  Codex whose login is in the keychain isn't a mind: its keychain entry is
  named for the user's own Codex folder, and a refresh in a call's home
  would have logged them out. The mind is told which engine and model it
  thinks with, not that it is Claude. `macos/docs/voice-call.md`, "The mind
  runs on the session's agent".
- **2026-12-14. Two rows, Agent and Model, not one menu of every agent's
  models (owner, 2026-12-14).** The first Model row was a menu grouped by
  agent, a model stored per agent: three sets of choices in one list, and
  an agent that could be chosen only by running its session. "Simplicity
  and consistency", the owner's words: Settings, Voice, Thinking is now
  Agent ("Same as the session", the default, then Claude Code, Pi and
  Codex, only those that can run here) and Model (the chosen agent's own
  default, then its models; with "Same as the session" only "The agent's
  default"). A chosen agent thinks for every call whatever the session
  runs; one that can't run any more (Pi older than 1.10, Codex in the
  keychain) stays shown with a plain line saying why, and the call follows
  "Same as the session". One agent key and one model key, the model cleared
  when the agent changes; an explicit model of before agents were chosen
  became Claude Code with it, the per-agent keys went, nothing else
  migrated. Credentials as before: a session's keys and routing reach only
  the session's own agent, so a chosen agent that differs takes only its
  own login and config. The privacy page says so. `macos/docs/voice-call.md`,
  "The mind runs on the session's agent".
- **2026-12-14. OpenCode is a fourth mind, and a call reads an OpenCode
  session.** A call in an OpenCode session reads its answers, progress
  and conversation from OpenCode's database, read-only, in the
  conversation OpenCode itself reports (its status records name it), and
  "Hey OpenCode" resumes it after a greeting (its written name only, not
  measured). As a mind, OpenCode is last in the fallback order (Claude
  Code, Pi, Codex, OpenCode), so no one's call moved, and is offered only
  with a login of its own. It runs as `opencode serve --stdio` with a home
  of the call's own, as the others do. Two things differ, both measured:
  its `read` stays allowed, in the call's empty folder only, because with
  every one of its own tools off OpenCode's hosted free models refused
  every turn; and its login lives in its database beside the
  conversations, so the call uses the user's database where it is (a copy
  would have kept a refreshed token from them), which means the call's
  conversation is written there and deleted when the call ends, or after
  a crash at Wortel's next launch (only when a trace says one may be left)
  or the next call. A sweep deletes only a conversation that is surely a
  call's (the call's folder exactly, its title, no parent, 30 s old):
  never one listed because the server filtered loosely (review of
  8a348ba9). The privacy page says so.
  `macos/docs/voice-call.md`, "The mind runs on the session's agent".

- **2026-12-14. A Pi mind is the user's Pi as they set it up (owner,
  2026-12-14).** On a work laptop a Pi that reaches its model through a
  company package, its extensions and gateway keys exported in the shell
  told a call it wasn't logged in: the call ran Pi with `--no-extensions`,
  a settings file of a dozen keys and only Pi's routing variables. Filtering
  more cleverly would chase every company's setup; "consistency and
  simplicity", the owner's words: the call runs the Pi the user runs, with
  their packages, extensions, settings (a copy, without `codemode` and
  `sessionDir`) and shell environment (the session's Pi's, else the login
  shell's, markers dropped). What stays the call's: none of their MCP
  servers (no `mcp.json`, and servers their extensions register are named
  off in the call's own, where Pi lets one tell), only Wortel's tools
  (`--tools` hides every extension's), an empty folder, no context files or
  skills, no session saved, the call's token by environment only and taken
  out of it once read, an extension's question cancelled at once. Claude
  Code and Codex keep their narrow environments. The privacy page says so.
  `macos/docs/voice-call.md`, "Pi on a work setup".

- **2026-12-14. A call's Pi is the one the login shell runs, takes
  startup questions itself, and may be 1.9.0.** Three general lessons of
  one user's report: their `pi` is a wrapper script earlier on their
  shell's `PATH` that sets up their provider; a package asks a question
  while Pi starts; their Pi is 1.9.0. Pi's command is now looked for as
  the login shell finds it first, then the file the session's Pi runs,
  then the rest, since the session's Pi is what the wrapper starts and
  running that file alone skips the wrapper; the others keep the
  session's file first (nothing says their commands are wrappers). Pi
  reads no input until every extension has started, so a question
  awaited at startup can't be answered from outside; Wortel's extension
  answers every dialog itself as a cancel does, the first prompt waits
  for Pi to read input, and a Pi that doesn't in 30 s is stopped with
  words to say. The minimum is 1.9.0, not 1.10: a whole call ran on it
  (flags, extension order, a real tool call, interrupt, model list,
  cancelled questions), and the "no built-in MCP before 1.10" the
  minimum rested on was wrong for 1.9.0. Older was not tried.
  `macos/docs/voice-call.md`, "Pi in general".
- **2026-12-14. Gemini CLI is a fifth mind, and its sessions are resumed
  by id.** The call can think with the user's own Gemini CLI, last in the
  fallback order (Claude Code, Pi, Codex, OpenCode, Gemini CLI), so no
  one's call moved, and offered only when a login exists in the shell's
  environment or Gemini's sign-in file (never `authenticate`: a login
  Wortel would create is not the user's to make). It runs as `gemini
  --acp`, JSON-RPC over stdio, in a private home with settings of the
  call's own and Wortel's tool server as its only MCP server, the token in
  the JSON on stdin. Three things differ, all measured: Gemini's tool
  updates carry no input and the tool server gets no id, so an acting call
  is matched to the turn by its name alone (the same as Pi's and
  OpenCode's, and the one case `knowsToolInput` is false); low thinking is
  set through `modelConfigs` because the first words took 3.0 to 3.9 s
  without it and 1.4 to 1.8 s with it; and it finds its command as
  Claude Code, Codex and OpenCode do, not as Pi does, because Pi's rule
  exists since a wrapper is Pi's setup, and nothing like that is known of
  Gemini. A chat reader for the call (its answers, progress) is left out:
  Gemini CLI stays "another agent" there. In sessions: an unnamed Gemini
  session was named `Ready (folder)`, so a state word with a trailing
  bracketed folder is a state; and since Gemini says nothing of its
  conversation, Wortel types `gemini --session-id <uuid>` for a new one and
  resumes it with `gemini --resume <uuid>`, so two Gemini sessions in one
  folder come back each in its own (tried in a test copy after a keeper
  loss: three sessions, three conversations, each remembered its word). A
  chat in which nothing was said is no conversation, as Gemini itself
  deletes it. The privacy page says what Gemini's call loads.
  `macos/docs/voice-call.md`, `macos/docs/architecture/sessions.md`.
- **2026-12-15. A call's Pi has the login shell's environment, not the
  session Pi's.** On the work laptop, beta 4's call said "The agent behind
  the call stopped": the call took the session Pi's environment, which
  the user's `pi` wrapper had made for the Pi behind it, without the
  folder of a tool the wrapper needs before it runs Pi, and the wrapper
  exited in 10 ms. Typing `pi` in a new terminal works, so the call does
  what that does: the login shell's environment, the session Pi's only
  when the shell doesn't answer. Given up: a key exported by hand in one
  session only. The other engines keep the session's first. Beta 5
  showed a second gap: `pi --version` ran in Wortel's bare environment,
  where the wrapper printed no version, so Pi was passed over and the
  call silently thought with Claude Code. The version check now runs in
  the environment the command will run in (the login shell's for Pi),
  and only a command that succeeded gives a version.
  `macos/docs/voice-call.md`, "The wrapper's own environment".
- **2026-12-15. Open in Your Browser closes the tab it came from.** The
  page went to the default browser and stayed open beside the terminal
  too: two copies, the one left behind still running its scripts and
  holding its dev server's socket. It closes once the browser has it, as
  ⌘W does, so ⇧⌘T brings it back. Waiting until the browser was in front
  (Wortel resigning active) was tried and taken out: Wortel resigns
  before the browser's window has drawn, so the close was seen all the
  same, and closing at once feels instant. Not when the open fails, and not when a
  file has no browser to go to and is shown in the Finder.
  `macos/docs/architecture/workspace-tabs.md`.
- **2026-12-15. A folder can be picked for the panes, apart from the
  terminal.** A session started in `~/Developer` with its agent working in
  one repository there showed "Not a git repository" in Changes; moving the
  session (`wortel cd`) was the only way to see its changes. Now the empty
  pane offers the repository the agent works in, read from its transcript
  (Claude Code only so far), and Choose Folder…; Files offers a nested
  project from its folder menu, and the session's menu has Choose Folder…
  (no Back: choosing the session's own folder is the way back). The
  buttons sit side by side with the bare repository name; stacked they
  read as a form, and links were tried and were worse. The pick is per session and saved, the
  panes treat it as the session's own folder (commit and branch switching
  work, unlike a worktree picked from the chip, which stays a glance), and
  the terminal doesn't move. `macos/docs/architecture/git-panel.md`.
- **2026-12-15. An agent chosen for the voice call that can't run starts
  no call; it no longer falls back.** On the work laptop, with Pi picked in
  Settings, Voice, Pi's version check failed and the call quietly thought
  with Claude Code, which answered "not logged in". Nobody was told, and
  the conversation went to a provider the user hadn't picked, which at
  work is the part that matters. Now the call doesn't start and says why
  and what to do (installed, too old, no version, not signed in, each in
  its own words), and Settings' Agent row says the same. "Same as the
  session" keeps falling back, and its ready line says which agent it
  thinks with and why. Both are also said aloud, the same day (the owner:
  a call is voice first, and the card is easily missed): the fallback's
  sentence once after the ready tone, as a line of the call's own, and a
  can't-start message of the mind's by Apple's synthesizer (not with
  VoiceOver on, which reads the card), the call's last sounds waiting at
  most 10 s while it plays on to its end. A permission error stays shown
  only. A mind kept from the last call carries on only when it is the
  agent and model chosen now; changing either in Settings ends the kept
  ones, or a kept Claude Code went on answering after Pi was picked.
  `macos/docs/voice-call.md`, "No fallback from a chosen agent".
- **2026-12-15. Paused by a sound, the voice's echo is judged as when
  ducked: a run of what it played since the duck, not its tail.** A
  reply's first words, said before the echo canceller of a new call's
  engine had settled, opened the gate with their own echo; the voice
  ducked, paused half a second later, and recognition's words for the echo
  ("You're right. I said the") came after the pause. Paused, the voice got
  the tail test, and what it had said ran a word past the echo, so the
  words were kept as the user's and the reply stopped after 6 characters.
  The log has the same shape at the first sounded reply of calls on
  2026-12-14 and 2026-12-15. Now the run rule holds while the voice gives
  way, ducked or paused; paused, a guess that is a run waits for its final
  rather than being dropped, so a user's first word the voice also said
  isn't thrown away. An opening since the voice went quiet still makes
  the words the user's. `macos/docs/voice-call.md`, "Ducked, what each
  reader sees".

- **2026-12-16. A held turn waits 4 s, not 12.** Finished turns stayed
  listening: of 51 holds in two days of the owner's calls, 49 went on
  within 2.9 s, and the two that ran long (7.3 and 9.1 s) were finished
  sentences the owner had to speak again to send. Every other
  end-of-turn system caps the wait between 1.3 and 8 s. Fillers alone
  keep 12 s, and the note to the mind says they may have stopped, so a
  finished turn is answered. `macos/docs/voice-call.md`, "Four seconds".

- **2026-12-16. With nothing chosen, a voice call hears with Nemotron and
  speaks with Supertonic 3 once they are downloaded, and starts on
  Nemotron.** This supersedes "Apple's stays the default" (2026-12-12, the
  second voice) and "It is a choice, not the default" (2026-12-12,
  Nemotron). The owner: the voice should be part of the welcome, and
  Apple's should not be what people hear. The default is now the best one
  ready on this Mac: Nemotron and Supertonic once their marks say they are
  down and ran at speed, Apple's until then (`VoiceSetupRules`). A choice
  stored in Settings stays, Apple's too, and nothing is migrated. The
  download still needs a click (the welcome's Download Voice, the call
  card's offer, Settings), as the privacy page promises, and is one owner
  for both models (`VoiceSetup`): 5 GB free first, Supertonic first, a
  lost connection waits and goes on by itself, files gone from Hugging
  Face say so. A call with Nemotron ready starts on it rather than on
  Apple's with a hand-over: it loads in under a tenth of a second once set
  up, so the hand-over only cost the first turn its better recogniser.
  Apple's Speech Recognition permission is asked only when a call hears
  with Apple's. Supertonic's default voice is Female 4, the owner's pick.
  Only on macOS 26 with Apple silicon: on Intel the speed check would mark
  both slow. `macos/docs/voice-call.md`, "The voice's download".

- **2026-12-16. The titlebar's phone wears the voice's download: a ring,
  and a "!" when it stopped.** The owner, planning the welcome: people
  carry on while the voice comes down, so something has to say it is
  coming, and where. A thin ring around the phone while it downloads, gone
  when it is ready, its tooltip saying what and how far; a small "!" badge
  when it stopped, its tooltip the reason and where Try Again is. The click
  is unchanged and still calls the session in front: the ring is news, not
  a control, and a click that opened Settings mid-download would take the
  phone away from calling. The mark is a shape and not a coloured dot
  because the phone's colours are taken: red is a missed call, blue a
  call-back waiting, green and orange a call on; an orange or red dot for
  a stopped download would read as one of those. It sits on the lower-left
  corner, where Apple's own phone badges go, so the blue dot keeps the
  upper-right and both can show. Monochrome, the glyph's own colour, as
  progress is not a state that needs anyone. A call on, ringing and a
  missed call keep their looks: the card says how the download goes during
  a call, and a missed call is louder news. Alongside: the call card's one
  quiet line while the voice comes down, its one-time offer for people who
  already did the welcome (never again once shown, key
  `voice.downloadOffered`, which the welcome's Not Now sets too), and an
  optional Voice row in the Setup popover. `macos/docs/voice-call.md`,
  "The voice's download".

- **2026-12-16. A call's audio is made ready before it starts.** The owner:
  a call took about 5 s to hear them, a call-back on AirPods 7 s from
  Answer to the voice. Voice processing's set-up (1.7 s, 3 to 4.5 s on
  AirPods while they play) never turns the microphone on, so it is done
  ahead: as the call begins, while a call-back rings, and when the pointer
  rests on the titlebar's phone, let go after 30 s unused. It is invisible
  (no device runs, no microphone light) and costs nothing a person sees,
  which is why it needs no setting. The ring and the hang-up tone play
  through an `AVAudioEngine`, which lets the speakers go in 39 ms where
  `AVAudioPlayer` held them 2 s, and the set-up runs off main, which froze
  the app 1.8 s at every start. From click or Answer to listening: 0.14
  to 0.72 s, from 1.9 to 6.5 s. `macos/docs/voice-call.md`, "A call's
  start, made fast".
  The call-back's opening is sent to the mind while it rings and its
  reply held until Answer, so the first words are ready when it connects
  ("A call-back's first words, ready at Answer"). A call that is never
  answered then ends its mind rather than keeping one that remembers a
  reply nobody heard.

- **2026-12-16. The titlebar's call button is a voice's wave, not a
  phone.** The owner, from a call: the button is for talking to the
  agent, a voice, and a phone read as calling a person. `waveform` at rest,
  with a call-back's blue dot, and during a call with the green dot (the
  filled phone had marked a call on; the dot alone does now). An incoming
  call and a missed one keep the phone with its incoming arrow, which says
  "a call coming in" better than a wave would, and the call card's Accept,
  Call Back and End keep their phones: they are a call's own actions.

- **2026-12-27. What a voice call used, on its card once it is over, for
  who asks for it.** A call runs an agent of its own and nothing said what
  that took. Show what a call used (Settings ▸ Voice, off by default) keeps
  the card for 5 s after a hang-up, longer under the pointer, with a small
  line under its row: "38k tokens · $0.12". It is a switch because it truly
  differs per person: most don't count tokens, and the card has to stay
  after the hang-up to say it, which nobody else should pay for. Off,
  nothing changes. Nothing during the call: a number that ticks is not
  calm. Tokens leave out what is read again from the cache, the whole
  conversation each turn; the cost is the agent's own figure, so there is
  no price list to keep, and at API prices, which on a subscription is not
  a charge (its tooltip says so). A call that carries on with a kept mind
  counts from where the last one ended. Claude Code only: the other
  agents' usage isn't read yet, and their calls show no line.
