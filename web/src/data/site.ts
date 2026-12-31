// ==========================================================================
// The site's content, in one place.
//
// Every page a person reads, the Markdown copies an agent reads
// (data/markdown.ts), /llms.txt, /llms-full.txt, the search index
// (data/search.ts) and the structured data (data/schema.ts) render from this
// module, so they cannot drift: an answer a model reads out of llms-full.txt
// is the same sentence a person reads on the page.
// Add content HERE, not in the templates.
//
// Two things are Markdown instead, a file each (src/content.config.ts): the
// docs in src/content/docs, and the changelog in src/content/releases. The
// legal pages are Markdown too, in src/content/legal.
//
// HOUSE RULE: no em dashes anywhere in copy. Use a colon, a full stop, a
// semicolon or parentheses instead. This applies to every string in this file,
// to the templates, and to any HTML comment that ships in the build.
// ==========================================================================

// The download is the DMG that release.sh --publish uploads. Until the bucket
// has one (a site deployed before the first release that uploads it), linking
// there would put a 404 behind every Download button, so the build keeps the
// zip until a HEAD finds the DMG. Only a definite 404 falls back: an offline
// build links the DMG, and a deploy is never offline.
const DMG = 'https://updates.wortel.sh/Wortel-latest.dmg';
const ZIP = 'https://updates.wortel.sh/Wortel-latest.zip';
const DOWNLOAD = await fetch(DMG, { method: 'HEAD' }).then(
  (r) => (r.status === 404 ? ZIP : DMG),
  () => DMG,
);
/** Whether the download is the disk image, which the steps and llms.txt say. */
export const DOWNLOAD_IS_DMG = DOWNLOAD === DMG;

// THE ONE LINE. What Wortel is, the same words wherever it is said in a line:
// the <title>, the heading of every Markdown copy and of llms-full.txt, the
// share card's alt text and the search index. The hero's own heading is
// HOME.hero. docs/decisions.md, 2026-11-30.
const LINE = 'a native macOS terminal for coding agents';
export const SITE = {
  name: 'Wortel',
  url: 'https://wortel.sh',
  /** 49 chars, inside the ~60 Google renders before truncating. */
  title: `Wortel: ${LINE}`,
  /** 156 chars, inside the ~155-160 shown in a result snippet. */
  description:
    'A native macOS terminal for coding agents. ⌘N starts yours, a dot says which one needs you, each gets a worktree, and the shells keep running when you quit.',
  author: 'Giel Cobben',
  authorUrl: 'https://gielcobben.com',
  /** The source, under the GPL. */
  repo: 'https://github.com/gielcobben/Wortel',
  /** release.sh --publish always mirrors the newest notarized DMG here. */
  download: DOWNLOAD,
  appcast: 'https://updates.wortel.sh/appcast.xml',
  /** Sparkle's minimumSystemVersion, minus the ".0" that reads as noise. */
  minMacOS: '14',
  minMacOSName: 'Sonoma',
} as const;

// ---- /download: from the disk image to a running agent --------------------
export const INSTALL_STEPS: [string, string][] = [
  ...(DOWNLOAD_IS_DMG
    ? ([
        ['Open Wortel.dmg', 'It is in Downloads. A window opens with Wortel and your Applications folder side by side.'],
        ['Drag it to Applications', 'From there it can replace itself when a new version comes out. Then eject the disk image.'],
        ['Open it from Applications', 'macOS asks once whether to open an app from the internet. Say yes, and you are in.'],
      ] as [string, string][])
    : ([
        ['Open the zip', 'Safari unzips it for you, so Wortel is already waiting in Downloads.'],
        ['Drag it to Applications', 'From there it can replace itself when a new version comes out.'],
        ['Open it', 'macOS asks once whether to open an app from the internet. Say yes, and you are in.'],
      ] as [string, string][])),
  ['Pick your agent', 'Wortel opens on a short welcome. Tell it which agent you use, and every new session starts it. No agent yet? It types the installer for you.'],
];

// ---- the letter: an email when something big ships ------------------------
// The form (components/LetterForm.astro) is on /download after the click, at
// the foot of /updates, and on /letter. The requests behind it are
// worker/letter-routes.ts; what is kept is written up in privacy.md.
export const LETTER = {
  name: 'By email',
  line: 'An email when something big ships, a few times a year. Nothing else, and every one has a link to leave.',
  /** On /download, under "Downloading", while the reader waits. */
  whileDownloading: 'While it downloads: an email when something big ships, a few times a year?',
  field: 'Email address',
  placeholder: 'you@example.com',
  button: 'Subscribe',
  /** The form, answered in place. */
  sent: 'Check your inbox and press Confirm in the mail. Until then the address is not on the list.',
  sorry: 'That didn’t go through. Check the address, or try again in a minute.',
  feed: 'Rather not give an address? The changelog is also a feed.',
  kept: 'Only the address, the day you joined and which form you used. Unconfirmed addresses are forgotten after a week, and leaving deletes the address.',
  /** The pages the requests end on (pages/letter/[state].astro). `form` puts the form under the words; `button` is a page whose form the Worker fills with the token from the link. */
  states: {
    sent: { title: 'Check your inbox', lead: 'A mail is on its way. Press Confirm in it and you’re on the list. Nothing there after a few minutes? Look in spam, or check the address and send it again.', form: true },
    confirming: { title: 'One more press', lead: 'Press Confirm for an email when something big ships, a few times a year.', button: 'Confirm', action: '/letter/confirm' },
    joined: { title: 'You’re on the list', lead: 'The next letter comes when something big ships. Every one has a link to leave.' },
    leaving: { title: 'Leave the letter', lead: 'Press Leave and the address is deleted, not just switched off.', button: 'Leave', action: '/letter/leave' },
    left: { title: 'You’re off the list', lead: 'The address is deleted, and nothing else about you was kept.' },
    expired: { title: 'This link has expired', lead: 'A link is good for a week. After that an unconfirmed address is forgotten, so send it again here.', form: true },
    sorry: { title: 'That didn’t go through', lead: 'Check the address, or try again in a minute.', form: true },
  },
} as const;
export type LetterState = keyof typeof LETTER.states;

// ---- the beta -------------------------------------------------------------
// No beta is out now: the betas 2026.48.2 to 2026.49.1b3 became 2026.50.1,
// and their flags came off. While the next beta is out, what
// only the beta has carries `beta: true` here: a homepage heading in HOME, a
// section in SECTIONS, a page of the docs (its frontmatter), a question in
// the FAQ, or a table row as its third item. The
// pages draw a small "Beta" beside it (components/Beta.astro, `.beta` in
// styles/site.css). Plain text (the Markdown, the llms files, the structured
// data's feature list) says "(beta)" after it through betaNote(), and never
// puts the word in a title. The splits and mark-up lines in data/schema.ts
// and pages/llms.txt.ts read the flags on HOME.window and HOME.markup.
// In the docs' Markdown, a sentence, list item or table cell that ends in
// "(beta)" gets the label too (rehypeDocs in astro.config.mjs).
// WHEN THE BETA BECOMES A REGULAR RELEASE THE FLAGS COME OFF: delete every
// `beta: true` in this file and in the docs' frontmatter, and every "(beta)"
// in the docs, and that is all. The rest stays for the next beta.
export const BETA = { label: 'Beta', text: '(beta)' } as const;
/** What only the beta has. */
export type Beta = { beta?: true };
/** " (beta)" after what only the beta has, for plain text; nothing otherwise.
 *  It takes a Head too, so a heading in HOME or LEARN with no flag on it
 *  still type-checks once a beta's flags come off. */
export const betaNote = (b?: Beta | Head): string => (b?.beta ? ` ${BETA.text}` : '');

// ---- the prose below the fold ---------------------------------------------
// A block is one of: a paragraph, a bullet list, or a two-column table. Keeping
// the shape this narrow is what lets llms-full.txt.ts render Markdown from the
// same array without a second copy of the copy.
export type Block =
  | { p: string }
  /** A small heading inside a section, where it holds more than one subject. */
  | { h: string }
  | { list: string[] }
  /** Something as it is typed or pasted, on lines of its own. */
  | { code: string }
  | {
      table: {
        head: [string, string];
        /** A row's third item marks it as only in the beta (BETA, above). */
        rows: [string, string, Beta?][];
        /** Which column holds literal keys/values and is set in mono. */
        mono?: 'first' | 'last';
      };
    };

export type Section = Beta & {
  id: string;
  title: string;
  /** The heading's second line, where it has one. */
  tone?: string;
  lead?: string;
  /** Where it goes further: linked after the section in the Markdown. */
  page?: readonly [text: string, href: string];
  blocks: Block[];
};

// ---- the bento: what is around the terminal ---------------------------------
// One calm poster under "Everything around the terminal": ten tiles, each ONE
// piece of the product and a label of a few words, in the order they are
// read (components/home/Bento.astro places them). No sentences on the
// poster: `body` is the sentence a screen reader and a crawler get instead.
//
// It is not the list of features. What has a section of its own on the
// homepage has no tile (any agent as a command, who needs you, the diff, a
// rendered plan, the browser), and neither do the two facts the paragraph
// over the poster states (one short Settings window, free). The Markdown pages print the
// tiles' sentences under the same heading (SECTIONS, below).
export type Tile = {
  scene: 'hero' | 'worktree' | 'palette' | 'splits' | 'markup' | 'history' | 'files' | 'send' | 'looks' | 'quit';
  label: string;
  body: string;
};

export const BENTO: { tiles: Tile[] } = {
  tiles: [
    { scene: 'hero', label: 'A real terminal, in every session', body: 'Every session is a real terminal in a native Mac app: Swift, AppKit and Metal, with no web view under the terminal.' },
    { scene: 'worktree', label: 'A worktree per agent', body: 'A worktree session has a branch and a folder of its own, so several agents share one repository without colliding.' },
    { scene: 'palette', label: 'Every command on ⇧⌘P', body: 'A command palette on ⇧⌘P runs any command, and ⌘P goes to any session by name, or any file in its project.' },
    { scene: 'splits', label: 'Splits, each with its own tabs', body: 'Everything beside the sidebar is made of splits, and every split has its own row of tabs: a terminal, a browser, a file, your changes.' },
    { scene: 'markup', label: 'Mark up what you see', body: 'Mark Up draws on a page, a diff, source, rendered Markdown or an image, and copies your note as text an agent can read.' },
    { scene: 'history', label: 'The branch graph', body: 'History is the commit list with its branch graph, in a tab beside the terminal.' },
    { scene: 'files', label: 'The project tree', body: 'Files is the project as a tree. Drag a row into the terminal and its path lands at your prompt.' },
    { scene: 'quit', label: 'Outlives the app', body: 'Shells run outside the app. After a quit, an update or a crash, each session is as you left it.' },
    { scene: 'looks', label: 'Follows light and dark', body: 'Every terminal follows the system between light and dark, at once.' },
    { scene: 'send', label: 'Agents that work together', body: 'Every session has the wortel command on its PATH. One agent can hand another a task, wait for it, and read what it said.' },
  ],
};

// ==========================================================================
// The homepage's own words: the hero, and the row each section opens with
// (components/Section.astro). A heading is two short lines, the claim and its
// other half, with no full stops; the body is one short paragraph. They stay
// as they are while the section's film plays, so nothing here is written per
// chapter. The longer version of each section is SECTIONS below, which the
// Markdown pages render under these same headings.
// ==========================================================================
export type Head = Beta & {
  title: string;
  tone?: string;
  body?: string;
  /** Where it goes further, under the heading: the feature's own page
   *  (/layouts, /mark-up), or a part of /docs. */
  link?: readonly [text: string, href: string];
};

export const HOME = {
  hero: {
    title: 'Meet Wortel',
    tone: 'A terminal for your agents',
    body: 'Claude Code, Codex, Pi or your own: any agent runs in Wortel as it is, side by side with the rest, and a dot says which one needs you.',
  },
  terminal: {
    title: 'A terminal first',
    tone: 'An agent is one more command',
    body: 'Every session is a real shell on Ghostty’s engine. Type `claude`, `codex` or `pi` and the agent runs in it. Name yours once in Settings and `⌘N` opens every new session with it already running.',
    link: ['How new sessions start', '/docs/agents'],
  },
  agents: {
    title: 'Know which one needs you',
    tone: 'The agent says so, Wortel shows it',
    body: 'Claude Code, Codex, Pi, opencode and others report when they are working, waiting on you, done or failed. A dot in the sidebar, a notification for a session out of sight, and `⌥⇧⌘↓` takes you there.',
    link: ['How the agents report', '/docs/attention'],
  },
  // This entry, the section that reads it (components/home/Review.astro) and
  // its line in pages/index.astro go together.
  review: {
    title: 'See what it did',
    tone: 'The diff, the commits, the files',
    body: 'When an agent says it is done, its work is one key away. `⇧⌘C` opens Changes beside the terminal, `⇧⌘H` the commits with their graph and `⇧⌘F` the project as a tree. Pick a file and it opens in a preview tab: its source, its diff or rendered Markdown.',
    link: ['Changes, History and Files', '/docs/review'],
  },
  window: {
    title: 'Split it anywhere',
    tone: 'Every split has its own tabs',
    body: '`⌘D` splits where you are to the right and `⇧⌘D` splits it down. Drag a tab to the edge of any split and it makes a new one there. A tab is a terminal, a browser, a file or your changes, and `⇧⌘↩` gives one split the whole window.',
    link: ['Everything a layout does', '/layouts'],
  },
  // This entry, the section that reads it (components/home/Markup.astro) and
  // its line in pages/index.astro go together.
  markup: {
    title: 'Show it what you mean',
    tone: 'Point at it, say it, send it',
    body: 'Mark Up `⇧⌘M` works on a page, a diff, source, rendered Markdown, an image or a PDF. Click an element or draw around anything, write one sentence around the marks, and `⌘Return` puts it in your agent’s prompt, with a picture of each mark. It goes when you press Return.',
    link: ['Everything mark-up does', '/mark-up'],
  },
  glance: {
    title: 'Everything around the terminal',
    tone: 'Native, made for a day of agents',
    body: 'Worktrees, a command palette, previews and a browser, sessions that outlive the app, and one short Settings window. Free, and Wortel sends nothing about your work.',
  },
  questions: {
    title: 'The short answers',
    tone: 'The exact ones are in the docs',
    body: 'How it differs from other terminals and from the agent managers, what it runs on, and what it keeps.',
    link: ['Read the docs', '/docs'],
  },
} as const satisfies { hero: Required<Pick<Head, 'title' | 'tone' | 'body'>> } & Record<string, Head>;

// ==========================================================================
// The homepage at length: what /index.md, /llms-full.txt and the list in
// /llms.txt print. Kept for agents, who read more than a visitor does
// (docs/decisions.md, 2026-11-30).
//
// ONE STORY AT TWO LENGTHS. Each entry takes its heading, its second line, its
// paragraph and its link from HOME, in the page's own order, so the long form
// cannot carry a heading the page does not. `blocks` is only what it says
// beyond the page's paragraph, and `id` is the section's own on the page
// (components/home/*.astro). The questions are FAQ, below.
//
// What a paragraph here explains is also stated on its page of /docs, with
// the same words for the same things (docs/glossary.md).
// ==========================================================================
const long = (id: string, head: Head, blocks: Block[]): Section => ({
  id, title: head.title, tone: head.tone, lead: head.body, page: head.link, ...(head.beta ? { beta: true as const } : {}), blocks,
});
export const SECTIONS: Section[] = [
  long('what-is-wortel', HOME.hero, [
    { p: 'Most agent apps are a chat window with a small terminal inside, and an ordinary terminal runs your agents but does not keep track of them. Wortel is a terminal first, and the rest of the window is arranged around it: a sidebar of named sessions, a worktree for each agent, the diff of what each one did, and shells that keep running when you quit.' },
    { p: 'It is a native Mac app, written in Swift and AppKit, with no web view under the terminal. Open it and the work is where you left it: every session still named, still in its own folder. There is no layout to build first.' },
    { p: 'Free and open source, signed and notarized, for macOS ' + SITE.minMacOS + ' ' + SITE.minMacOSName + ' or later on Apple silicon and Intel. Wortel is Dutch for root.' },
  ]),
  long('splits', HOME.window, [
    { p: 'The + in a split’s row opens a tab that asks what it should be: a terminal, a browser, Changes, History or Files. A tab let go on the middle of a split moves into it, and a split is gone when its last tab closes.' },
    { p: 'Wortel opens the first two splits for you, where they have always been: `⌥⌘B` opens Changes and Files beside the terminal and `⌘J` a second terminal under it. So the window is useful before you arrange anything, and arranging it is never a setting.' },
    { p: 'Switching work stays the sidebar’s job: a split holds tabs, never another session. `⇧⌘N` opens another window with a sidebar of its own, and a session dragged from one window to another keeps running.' },
  ]),
  long('mark-up', HOME.markup, [
    { p: 'A click picks an element of a page or a line of a PDF, and a drag draws around anything, with a box, a pen, an arrow or a highlighter. Each mark gets a colour and a number, and sits in your note as a chip, so the sentence is written around the marks.' },
    { p: 'Return copies the note as plain text, with a picture of each mark and the page or file it was about, to paste to an agent in this session or another. `⌘Return` puts it in the prompt of the agent beside the preview instead. Either way, pressing Return in the terminal is left to you.' },
  ]),
  long('terminal-first', HOME.terminal, [
    { p: 'Any agent runs as it is: Claude Code, Codex, Gemini, opencode, Pi, or one Wortel has never heard of. Nothing is installed into an agent and nothing is written into its configuration.' },
    { p: 'Every session has a name and a row in the sidebar. Put a slash in the name and what is before the last slash becomes a folder, so twelve sessions across four projects read as four groups. A folder sorts by recent activity, date created, name or by hand, from Sort By in its “…”. Names, folders and the selection come back on launch.' },
    { p: 'A click switches session on the press, with the terminal at its full size. One out of sight for a minute gives its terminal’s memory back, and comes back exactly as it was when you select it.' },
  ]),
  long('coding-agents', HOME.agents, [
    { p: 'Wortel takes an agent at its word and guesses nothing, so a dot means what the agent said, not what its screen looked like. An agent that does not report shows no status, and one in a version too old to report is marked with the version it needs.' },
    { p: 'A notification never arrives for the session in front of you, or for an answer you have already read.' },
    { p: 'There is no integration per agent, on purpose: a terminal that knows six agents by name is wrong about the seventh. Every session has a `wortel` command on its `PATH` instead, so anything that can run a command can drive the app, and one agent can hand another a task, wait for it and read what it said.' },
  ]),
  long('git-and-files', HOME.review, [
    { p: 'Changes is the working tree file by file, with syntax-highlighted diffs and a place to write the commit. History is the commit list with its branch graph. Files is the project as a tree: drag a row into the terminal and its path lands at your prompt, escaped.' },
    { p: 'A file you pick in Changes or Files shows in a preview tab, its title in italics, and the next file you pick takes its place. Double-click it to keep it. With the terminal in front a click only selects, so the agent stays in view: Space or a double-click opens the preview. A file opens as source, its diff, rendered Markdown, an image or a PDF, and as Quick Look shows it for anything else.' },
    { p: '`⌘P` finds any file in the session’s repository or folder once you type, and `name:120` opens it at that line. ⌘-click a path in the terminal and it opens the same way, even when an agent broke it over two rows. `⇧⌘B` opens a browser tab beside the terminal, for the site an agent is building.' },
  ]),
  long('more', HOME.glance, [
    { list: BENTO.tiles.map((t) => `**${t.label}.** ${t.body}`) },
    { h: 'A worktree for each agent' },
    { p: 'Two agents in one checkout edit the same files. A worktree session `⌥⇧⌘N` checks a branch out in a folder of its own that shares the repository’s history, objects and remotes, so it costs a folder, not a clone. The folders are outside the repository, in `~/.wortel/worktrees`, where they cannot be committed by accident. A new branch forks from the repository’s default branch, and closing the session keeps the branch and its work.' },
    { h: 'Quit, and it carries on' },
    { p: 'Your shells are not the app’s children. A small process beside the app holds them, with each terminal’s screen and scrollback. Quit, update or crash: an agent that was working keeps working, and each session comes back to the shell it had, with what it printed meanwhile. It is on by default, and there is nothing to switch on.' },
    { h: 'Next to nothing to configure' },
    { p: 'The font, the colours, the keys and the scrollback were chosen once. The terminal’s whole configuration is a read-only file inside the app, and there are no themes, no plugins and no dotfile. Font size, and light or dark, are all you can change about the look. A terminal you can spend an afternoon tuning is a terminal you will.' },
    { p: 'Settings `⌘,` is a small window with a sidebar of six pages, for what differs per person: what a new session starts with and in which folder, light or dark and which rows top the sidebar, whether the commit box shows, whether a local server opens in your browser, automatic updates, beta updates, and anonymous usage data.' },
    { h: 'What leaves your Mac' },
    { p: 'Wortel sends nothing about your work: no session names, paths, commands, file names or repository names. A voice call you start goes through your own agent: Claude Code, Pi, Codex, OpenCode or Gemini CLI. The app reports which of its features are used, anonymously, and Share anonymous usage data in Settings turns that off. It also checks for updates. wortel.sh/privacy lists every event.' },
  ]),
];

// ==========================================================================
// The feature pages: one feature, in depth. /mark-up and /layouts.
//
// A feature page sits between the homepage, which makes the point once, and
// /docs, which states it exactly: it shows everything the feature does, a
// part at a time. components/FeaturePage.astro lays one out from a
// FeaturePage, and data/markdown.ts writes its Markdown from the same object:
//   heading, tone, lead   the page's opening lines, over its first film
//   parts                 one section each, opening with the homepage's row
//                         (a two-line heading, one short paragraph, a link)
//                         over what the page file puts in the slot named for
//                         the part's id, with short facts under it
//   reference             rows to read, as /docs has them: keys, the exact
//                         behaviour
//   more                  where to go from here: the other feature pages and
//                         the reference
// To add a page: write its FeaturePage here, add it to FEATURE_PAGES, and
// give it a file in pages/ that fills the slots (pages/mark-up.astro), a
// Markdown twin (pages/mark-up.md.ts) and a line in pages/sitemap.xml.ts.
// ==========================================================================
export type FeaturePart = Head & {
  id: string;
  /** Short points under what the part shows: a few words, then a sentence. */
  facts?: [string, string][];
  /** Something the part shows as text (what is on the clipboard): the page
   *  file places it, and the Markdown prints it under the paragraph. */
  code?: { label: string; text: string };
};
export type FeaturePage = Beta & {
  path: string;
  /** The link to it, where another page lists it, and the sentence beside it. */
  name: string;
  blurb: string;
  /** Under about 60 characters, and about 150. */
  title: string;
  description: string;
  heading: string;
  tone: string;
  lead: string;
  /** The quiet button beside Download: the part of /docs that goes further. */
  docs: readonly [text: string, href: string];
  parts: FeaturePart[];
  reference: Section[];
  /** Where to go from here, after the other feature pages. */
  more: { name: string; blurb: string; href: string }[];
};

/** The note the page's two tiles show, first in its bar and then as Return
 *  puts it on the clipboard: what is typed, around the two marks the canvas
 *  draws on the page (a link picked with a click, a box drawn round the
 *  paragraph). It is the film's note with a second sentence, so the bar
 *  stands as tall as the text it becomes. */
/** The labels of the tiles on /mark-up (components/markup/Tiles.astro). */
export const MARKUP_TILES = {
  pick: 'A click picks an element',
  draw: 'A drag draws on anything',
  bar: 'The note, in its bar',
} as const;
export const MARKUP_NOTE = {
  words: ['Make ', ' the accent colour, and ', ' needs more room above it. On a phone it runs to four lines and touches the button.'],
  marks: ['link “Download for macOS”', 'box'],
} as const;
/** That note as it is copied: the sentence with each mark as its name and
 *  its picture's path, an empty line, the page, the picture of the whole and
 *  the details file (macos/Wortel/Markup/MarkupNote.swift, copied). The
 *  folders are the ones a first note of a day gets, with the cache folder cut
 *  short. */
const MARKUP_COPIED = [
  MARKUP_NOTE.words.map((w, i) => (i ? `${MARKUP_NOTE.marks[i - 1]} (~/Library/Caches/…/Markup/2026-11-27/1/${i}.png)` : '') + w).join(''),
  '',
  'Page: http://localhost:4321/',
  'All marks: ~/Library/Caches/…/Markup/2026-11-27/1/whole.png',
  'Details: ~/Library/Caches/…/Markup/2026-11-27/1/details.json',
].join('\n');

export const MARKUP_PAGE: FeaturePage = {
  path: '/mark-up',
  name: 'Mark-up',
  blurb: 'Point at what a preview shows, write one sentence around the marks, and hand it to your agent.',
  /** 46 chars. */
  title: 'Mark-up in Wortel: show an agent what you mean',
  /** 152 chars. */
  description:
    'Mark Up draws on a page, a diff, source, rendered Markdown or an image in Wortel, and copies your note as plain text with pictures, for any coding agent.',
  heading: 'Mark up what you see',
  tone: 'Then hand it to your agent',
  lead: 'Mark Up `⇧⌘M` draws on what a preview shows: a page, a file, its diff, an image. You write one sentence around the marks, and `⌘Return` puts it in your agent’s prompt as text it can read. Return copies it instead.',
  docs: ['Mark-up in the docs', '/docs/mark-up'],
  parts: [
    {
      id: 'surfaces',
      title: 'On whatever is in front',
      tone: 'A page, a file, its diff, an image',
      body: 'Mark Up is a button in every preview’s header. It works over a page in a browser tab, a file’s source, its diff, rendered Markdown, an image and a PDF, in a tab or in a preview window. Not over a font, or anything else Quick Look shows.',
      link: ['The browser tab', '/docs/browser'],
    },
    {
      id: 'marks',
      title: 'Click it, or draw on it',
      tone: 'Each mark gets a colour and a number',
      body: 'A click picks an element of a page, or a line of a PDF. A drag draws around anything, with a box, a pen, an arrow or a highlighter. Each mark lands in your note as a chip with its number, and deleting the chip removes the mark.',
    },
    {
      id: 'note',
      title: 'Write around the marks',
      tone: 'Return copies it as plain text',
      body: 'A bar at the bottom of the preview holds your note, with each mark in it as a chip. Return copies it and turns mark-up off, to paste to an agent in this session or another. `⌘Return` puts it in the prompt of this session’s agent instead. Nothing is sent: Return in the terminal stays yours.',
      link: ['Exactly what is copied', '/docs/mark-up'],
      code: { label: 'On the clipboard', text: MARKUP_COPIED },
    },
  ],
  reference: [
    {
      id: 'keys',
      title: 'The keys',
      blocks: [
        {
          table: {
            head: ['Action', 'Shortcut'],
            mono: 'last',
            rows: [
              ['Mark up the page or file in front, and stop', '⇧⌘M'],
              ['Copy the note, and stop', 'Return'],
              ['Put the note in the agent’s prompt, and stop', '⌘Return'],
              ['Stop, and keep the note', 'Esc'],
            ],
          },
        },
        { p: 'Mark Up is also a button in a preview’s header, and View ▸ Mark Up. The note’s bar ends in two buttons: Copy, and one named for the agent while there is one to take the note.' },
      ],
    },
    {
      id: 'kept',
      title: 'What is kept',
      blocks: [
        { p: 'Esc stops and keeps the note. A note you copied is done with, and the next one starts empty. A note is also dropped when the preview goes elsewhere: another address, a reload, a file switched between Diff, Source and Rendered, a closed tab.' },
        { p: 'The pictures stay on your Mac, in Wortel’s cache folder, and are removed after seven days.' },
      ],
    },
  ],
  more: [
    { name: 'Documentation', blurb: 'Every shortcut and command, and the parts worth knowing exactly.', href: '/docs' },
    { name: 'Everything around the terminal', blurb: 'Worktrees, the command palette, a browser, and sessions that outlive the app.', href: '/#more' },
  ],
};

export const LAYOUTS_PAGE: FeaturePage = {
  path: '/layouts',
  name: 'Layouts',
  blurb: 'Splits, tabs, zoom and windows: how the window bends to the work.',
  /** 49 chars. */
  title: 'Layouts in Wortel: splits, tabs, zoom and windows',
  /** 151 chars. */
  description:
    'Split a Wortel window anywhere with ⌘D or by dragging a tab. Every split has its own tabs, ⇧⌘↩ gives one the whole window, and ⇧⌘N opens another window.',
  heading: 'Arrange it as you go',
  tone: 'Splits, tabs, zoom and windows',
  lead: 'Everything beside the sidebar is made of splits. `⌘D` splits where you are to the right and `⇧⌘D` splits it down, a dragged tab makes a split where you let it go, and `⇧⌘↩` gives one the whole window.',
  docs: ['Splits in the docs', '/docs/splits'],
  parts: [
    {
      id: 'tabs',
      title: 'Every split has its own tabs',
      tone: 'A terminal, a browser, a file, your changes',
      body: 'A split holds a row of tabs, and a tab is a terminal, a browser, a file, or Changes, History or Files. So the diff can sit beside the agent that made it, with the plan in front of its terminal. A split is there while it holds a tab, and gone when its last one closes.',
      link: ['Splits and tabs', '/docs/splits'],
      facts: [
        ['A new tab asks', 'The + in a split’s row, or `⌥⌘T`, opens an empty tab that lists what it can become. Click one, or press its first letter.'],
        ['Or skip the list', '`⌘T` is a terminal, `⇧⌘B` a browser, `⇧⌘C` Changes, `⇧⌘H` History and `⇧⌘F` Files.'],
        ['A file is a tab too', 'A file you pick in Changes or Files opens in a preview tab, and the next one you pick takes its place. Double-click it to keep it.'],
      ],
    },
    {
      id: 'windows',
      title: 'More than one window',
      tone: 'Each with a sidebar of its own',
      body: 'Window ▸ New Window `⇧⌘N` opens another. Drag a session onto another window’s sidebar to move it there, or out of the window to give it one of its own. It keeps running as it is, agent and all.',
      link: ['More than one window', '/docs/windows'],
      facts: [
        ['From a session’s menu', 'Move to New Window and Move to Window do the same without a drag.'],
        ['Back to one', 'Window ▸ Merge All Windows puts every session back in one window.'],
        ['Closing asks first', 'Closing one of several windows closes its sessions, and asks first if something is still running in them. The last window only hides, and its sessions keep running.'],
      ],
    },
  ],
  reference: [
    {
      id: 'start',
      title: 'Where it starts',
      blocks: [
        { p: 'A session starts with one split, its terminal, and Wortel opens two more where they have always been: `⌥⌘B` opens Changes and Files in a split at the right edge and closes them again, and `⌘J` takes you to a terminal under the main one, making it if there is none. So there is no layout to build before the window is useful.' },
        { p: 'Nothing is hidden with its tabs kept. When the splits have got away from you, View ▸ Reset Layout puts every tab back where a session starts with it, and closes nothing.' },
      ],
    },
    {
      id: 'keys',
      title: 'The keys',
      blocks: [
        {
          table: {
            head: ['Action', 'Shortcut'],
            mono: 'last',
            rows: [
              ['Split right, with a new terminal', '⌘D'],
              ['Split down, with a new terminal', '⇧⌘D'],
              ['New tab that asks what it should be', '⌥⌘T'],
              ['Focus the next / previous split', '⌘] / ⌘['],
              ['Focus the split to the left / right / above / below', '⌃⌥⌘ ← → ↑ ↓'],
              ['Move the tab in front to the split on that side', '⌃⌘ ← → ↑ ↓'],
              ['Zoom the split you are in, and show all of them again', '⇧⌘↩'],
              ['Make the splits equal', '⌃⌘='],
              ['Show or hide the sidebar', '⌘B'],
              ['New window', '⇧⌘N'],
            ],
          },
        },
        { p: 'The two buttons at the end of a split’s row split it the same two ways, with an empty tab that asks what goes there. A double-click on a tab zooms its split, and the line between two splits drags.' },
      ],
    },
    {
      id: 'command',
      title: 'From a command',
      blocks: [
        { p: 'An agent, a hook or a script can split the window too, with the `wortel` command every session has on its `PATH`.' },
        {
          table: {
            head: ['Command', 'What it does'],
            mono: 'first',
            rows: [
              ['wortel split', 'A new terminal in a split beside the session’s own. The keyboard stays where it is'],
              ['wortel split down -- <command>', 'The same under it, running a command: a dev server, a log'],
            ],
          },
        },
      ],
    },
  ],
  more: [
    { name: 'Documentation', blurb: 'Every shortcut and command, and the parts worth knowing exactly.', href: '/docs' },
    { name: 'Everything around the terminal', blurb: 'Worktrees, the command palette, a browser, and sessions that outlive the app.', href: '/#more' },
  ],
};

// ---- /voice ---------------------------------------------------------------
// A call with a session: you talk, a voice answers, and what needs the code
// goes to the agent. What it does is macos/docs/voice-call.md on the voice
// branch, and docs/decisions.md from 2026-12-11; nothing here says more than
// they do. The card on this page is drawn from VoiceCallCard.swift's own
// numbers (components/voice/Card.astro), as the canvas has no frame of it yet.
//
// The page's three films are written here as scripts (scripts/voice.ts plays
// them): a chapter is the session it happens in, what its terminal shows
// when the chapter starts, and its steps in order. A step is one of
//   you    your words, heard as you say them
//   voice  the voice's words, spoken; `cut` stops it after that many words,
//          as being talked over does
//   look   the card's state and its label (a tool at work, muted, ringing)
//   type   what the voice types into the agent's prompt, left there
//   send   the same, sent: the agent takes it and starts
//   print  lines the agent prints (a line is [kind, text, tool])
//   done   the agent finishes: its answer, then how long it worked
//   hide / show   the card going away (hung up) and coming back (ringing)
//   session  the call moves to another session (End & Answer), and its screen
//   keys   the keys pressed, under the window
// The pace is the app's: a voice speaks about three words a second.

export type VoiceLine = readonly [kind: 'You' | 'Claude' | 'Tool' | 'Result' | 'Worked', text: string, tool?: string];
export type VoiceStep =
  | { you: string } | { voice: string; cut?: number }
  | { look: 'listening' | 'speaking' | 'thinking' | 'muted' | 'sleeping' | 'incoming' | 'waiting' | 'sending' | 'drafting' | 'checking' | 'reading' | 'searching'; label: string }
  | { type: string } | { send: string; status?: string } | { print: readonly VoiceLine[]; status?: string }
  | { done: string; worked: string } | { hide: true } | { show: true } | { session: string; screen: readonly VoiceLine[] } | { keys: string } | { wait: number };
export type VoiceChapter = { name: string; session: string; screen: readonly VoiceLine[]; working?: string; steps: readonly VoiceStep[] };

const HERO_ASK: VoiceLine[] = [['You', 'Make the landing page hero load faster.'], ['Claude', 'The photo was the slow part. I resized it and inlined the critical CSS.']];
const HERO_SENT: VoiceLine[] = [...HERO_ASK, ['You', 'Make the hero’s download button the accent colour. It looks flat next to the window.'], ['Tool', '(web/src/components/home/Hero.astro)', 'Read'], ['Result', 'Read 65 lines']];
const HERO_EDIT: VoiceLine[] = [['Tool', '(web/src/components/home/Hero.astro)', 'Update'], ['Result', 'Updated with 2 additions and 2 removals']];
const HERO_DONE = 'The download button now uses the accent colour, with its hover a step darker. Checked in light and dark.';

/** The film at the top of /voice: one call, start to end. */
export const VOICE_FILM = {
  session: 'Landing page hero',
  chapters: [
    {
      name: 'Ask', session: 'Landing page hero', screen: HERO_ASK,
      steps: [
        { keys: '⌃⌘T' }, { show: true },
        { you: 'The download button on the hero looks flat. Can we make it the accent colour?' },
        { voice: 'Sure, I’ll ask Claude Code.' },
        { look: 'sending', label: 'Sending to the agent' },
        { send: 'Make the hero’s download button the accent colour. It looks flat next to the window.', status: 'Reading…' },
        { look: 'listening', label: 'Listening' },
        { print: [['Tool', '(web/src/components/home/Hero.astro)', 'Read'], ['Result', 'Read 65 lines']], status: 'Editing…' },
      ],
    },
    {
      name: 'Talk over it', session: 'Landing page hero', screen: HERO_SENT, working: 'Editing…',
      steps: [
        { voice: 'While it works: the lead under the button runs to four lines on a phone, so once this lands we could shorten it to', cut: 13 },
        { you: 'Wait, hold on.' },
        { look: 'muted', label: 'Muted' },
        { print: HERO_EDIT, status: 'Checking…' },
        { done: HERO_DONE, worked: 'Worked for 52s' },
      ],
    },
    {
      name: 'Hear back', session: 'Landing page hero', screen: [...HERO_SENT, ...HERO_EDIT, ['Claude', HERO_DONE], ['Worked', 'Worked for 52s']],
      steps: [
        { look: 'muted', label: 'Muted' },
        { wait: 0.6 },
        { you: 'Hey Claude, I’m back.' },
        { voice: 'Claude Code is done. The button uses the accent colour now, in light and dark.' },
      ],
    },
  ] satisfies VoiceChapter[],
} as const;

/** The second film: where a call beats typing, a case a chapter. */
export const VOICE_CASES: VoiceChapter[] = [
  {
    name: 'Check in', session: 'Marketing screenshots', working: 'Capturing…',
    screen: [['You', 'Retake the marketing screenshots in light and dark.'], ['Claude', 'Starting with the light ones, then the dark.'], ['Tool', '(npm run shots -- --theme light)', 'Bash'], ['Result', 'Captured 6 of 9']],
    steps: [
      { you: 'How’s it going?' },
      { look: 'checking', label: 'Checking on the agent' },
      { wait: 0.6 },
      { voice: 'Six of nine are done. It’s on the browser ones now, and nothing has failed.' },
    ],
  },
  {
    name: 'Think it through', session: 'Changelog typography',
    screen: [['You', 'Tighten the changelog’s type.'], ['Claude', 'Headings are on the 8px grid now, and long version numbers no longer wrap.'], ['Worked', 'Worked for 1m 4s']],
    steps: [
      { you: 'Hm. The dates feel loud next to the versions. Maybe smaller, and grey, and on the same line as the version, so a release is one row.' },
      { voice: 'Want me to write that up for Claude Code?' },
      { you: 'Yes, but don’t send it yet.' },
      { look: 'drafting', label: 'Typing for the agent' },
      { type: 'Make each release’s date smaller and grey, on the same line as its version number, so a release reads as one row.' },
      { voice: 'It’s in the box. Send it when you’re happy.' },
    ],
  },
  {
    name: 'Another calls', session: 'Landing page hero',
    screen: [['You', 'Make the landing page hero load faster.'], ['Claude', 'The photo was the slow part. I resized it and inlined the critical CSS.'], ['Worked', 'Worked for 48s']],
    steps: [
      { voice: 'The hero paints in under a second now. The photo was the slow part.' },
      { look: 'waiting', label: 'Marketing screenshots is…' },
      { wait: 1.6 },
      { session: 'Marketing screenshots', screen: [['You', 'Retake the marketing screenshots in light and dark.'], ['Tool', '(npm run shots)', 'Bash'], ['Result', 'Captured 9 of 9'], ['Claude', 'All nine are retaken, in light and dark, and saved over the old ones.'], ['Worked', 'Worked for 2m 40s']] },
      { voice: 'All nine screenshots are done, in light and dark.' },
    ],
  },
  {
    name: 'Call back', session: 'Pricing FAQ copy', working: 'Writing…',
    screen: [['You', 'Draft the pricing questions for the FAQ.'], ['Tool', '(web/src/data/site.ts)', 'Read'], ['Result', 'Read 1,204 lines']],
    steps: [
      { you: 'Call me back when it’s done.' },
      { voice: 'Will do.' },
      { hide: true },
      { print: [['Tool', '(web/src/data/site.ts)', 'Update'], ['Result', 'Updated with 14 additions']] },
      { done: 'It is free, so there are two questions: is it free, and will it stay free. Both are answered in a sentence.', worked: 'Worked for 1m 38s' },
      { look: 'incoming', label: 'Incoming call' },
      { show: true },
      { voice: 'Pricing FAQ copy is done.' },
      { wait: 1.4 },
      { look: 'speaking', label: 'Speaking' },
      { voice: 'It wrote two questions, is it free and will it stay free, each answered in a sentence.' },
    ],
  },
];

const APPCAST_DONE = 'Done. The appcast lists only the last five releases now, newest first. I removed eleven entries that pointed at builds nobody can update from any more, and left their zips on the server, so an old install can still update. The script that writes the feed now refuses an entry without its EdDSA signature, and checks each enclosure’s length against the file. I added a test for both and ran the script against the live feed as a dry run: five items, all signed, all lengths match.';
const APPCAST: VoiceLine[] = [['You', 'Clean up the Sparkle appcast and the script that writes it.'], ['Tool', '(scripts/appcast.sh)', 'Update'], ['Result', 'Updated with 31 additions and 12 removals'], ['Tool', '(./scripts/appcast.sh --dry-run)', 'Bash'], ['Result', '5 items, all signed']];

/** The third film: the agent writes a wall of text, and you hear what
 *  matters, then what you ask for, then what was said before. */
export const VOICE_READ: VoiceChapter[] = [
  {
    name: 'The gist', session: 'Sparkle appcast cleanup', screen: APPCAST, working: 'Checking…',
    steps: [
      { done: APPCAST_DONE, worked: 'Worked for 3m 12s' },
      { wait: 0.4 },
      { voice: 'It’s done. The feed keeps the last five releases, and the script won’t add one without its signature.' },
    ],
  },
  {
    name: 'Ask for more', session: 'Sparkle appcast cleanup', screen: [...APPCAST, ['Claude', APPCAST_DONE], ['Worked', 'Worked for 3m 12s']],
    steps: [
      { you: 'What about the old versions?' },
      { look: 'reading', label: 'Reading the session' },
      { wait: 0.5 },
      { voice: 'Their zips stay on the server, so an old install can still update. Only the feed lost them.' },
    ],
  },
  {
    name: 'From earlier', session: 'Sparkle appcast cleanup', screen: [...APPCAST, ['Claude', APPCAST_DONE], ['Worked', 'Worked for 3m 12s']],
    steps: [
      { you: 'What did we decide about betas this morning?' },
      { look: 'reading', label: 'Reading the session' },
      { wait: 0.5 },
      { voice: 'A beta goes in the same feed on a channel of its own, and only people who opted in see it.' },
    ],
  },
];

/** The card's moments on /voice, each a tile (components/voice/Moments.astro):
 *  the label over it, and the card as it is then. */
export const VOICE_TILES = {
  talk: [
    { cap: 'A thought left hanging', you: 'So the button, I think it should be more like', label: 'Waiting for you to go on', look: 'listening' },
    { cap: 'Talk over it', you: 'Wait, not the green one.', label: 'Listening', look: 'listening' },
    { cap: 'Hold on', you: 'Okay, hold on.', label: 'Muted', look: 'muted' },
  ],
} as const;

/** The models a turn passes through, for the drawing on /voice
 *  (components/voice/Models.astro), with what each is doing as the sample
 *  turn goes by. `model` is what a call uses unless Settings says otherwise,
 *  `or` the others there (Parakeet, Nemotron and Supertonic 3 are downloads).
 *  The speeds are the ones voice-call.md measured. */
export const VOICE_MODELS = {
  terms: { model: 'Model', or: 'Or', speed: 'Speed', now: 'Now' },
  nodes: [
    { id: 'hear', title: 'Hearing', where: 'on this Mac', model: 'Apple speech', or: 'Parakeet, Nemotron', speed: 'as you talk' },
    { id: 'turn', title: 'Turn taking', where: 'on this Mac', model: 'Smart Turn v3.2', or: 'the pause alone', speed: 'answers in 15 ms' },
    { id: 'think', title: 'Thinking', where: 'your agent', model: 'its own default', or: 'any model it has', speed: 'starts as you pause' },
    { id: 'speak', title: 'Speaking', where: 'on this Mac', model: 'Apple’s voices', or: 'Supertonic 3', speed: 'a sentence at a time' },
  ],
  /** One turn on its way through. */
  sample: {
    heard: 'make the button the accent colour',
    unsure: 'not finished',
    sure: 'finished',
    reply: 'Sure, I’ll ask the agent.',
    tool: 'Calls ask_agent.',
    idle: 'waiting',
  },
} as const;

export const VOICE_PAGE: FeaturePage = {
  path: '/voice',
  beta: true,
  name: 'Voice',
  blurb: 'Call a session and talk. A voice answers, hands the work to the agent, and reads you back what it did.',
  /** 47 chars. */
  title: 'Give your agents a voice: voice calls in Wortel',
  /** 150 chars. */
  description:
    'Call a Wortel session and talk. A voice answers out loud, types what needs the code into the agent, and reads you back what it did when it is done.',
  heading: 'Give your agents a voice',
  tone: 'It talks back',
  lead: 'Start a call with a session, `⌃⌘T`, and say what you want. A voice answers out loud, types what needs the code into the agent for you, and reads you back what it did.',
  docs: ['What it can do', '#reference'],
  parts: [
    {
      id: 'cases',
      title: 'Where a call beats typing',
      tone: 'Hands busy, eyes elsewhere',
      body: 'Check in on an agent without leaving what you are doing. Think a change through out loud and have the voice write the prompt. Take a call from another session, or hang up and be rung when the work is done.',
      facts: [
        ['Any agent', 'Claude Code, Codex and Pi tell the call when they finish or need you.'],
        ['It drafts, you send', 'Ask for a prompt in the agent’s box and the voice leaves Return to you.'],
        ['It remembers', 'A call with the same session within half an hour carries on from the last one.'],
      ],
    },
    {
      id: 'read',
      title: 'It reads it back to you',
      tone: 'The gist, not the wall of text',
      body: 'When the agent finishes, the voice reads what it wrote and tells you what matters in a sentence or two. Ask about a part and it reads you that. It can look back through the whole conversation in the session, for what was decided this morning.',
      facts: [
        ['From the agent’s own words', 'It reads the agent’s answer from its own transcript, not off the screen.'],
        ['When there is a gap', 'News waits for you to finish, or for the end of the voice’s own sentence.'],
        ['The call itself', 'Ask what was said earlier in the call, and it finds it.'],
      ],
    },
    {
      id: 'talk',
      title: 'Talk the way you talk',
      tone: 'It waits, and it stops',
      body: 'Think out loud: a sentence left hanging is waited for, and “that’s it” sends it. Talk over the voice and it quietens at once, then stops for you. Say “hold on” to talk to someone in the room, and “Hey Claude” when you are back.',
      facts: [
        ['Short answers', 'One or two sentences, and nothing at all when nothing needs saying.'],
        ['A pause that fits', 'A turn ends about a second after you stop. Settings has a shorter and a longer pause.'],
        ['Its own language', 'A session can be heard in a language of its own, picked on the card.'],
      ],
    },
    {
      id: 'models',
      title: 'The models in between',
      tone: 'Three on your Mac, and your agent’s',
      body: 'A call is four models handing a turn along. One writes down your words as you say them, one hears from the sound of your voice whether you have finished, your agent’s model answers, starting while you pause, and a voice speaks the answer a sentence at a time. Hearing and speaking each come in a better model to download.',
      facts: [
        ['Private where it can be', 'Hearing, turn taking and the voice run on your Mac. Your agent’s model gets your words as text, through your own Claude Code, Pi, Codex, OpenCode or Gemini CLI.'],
        ['Hear it your way', 'Apple’s recognisers are already on your Mac. NVIDIA’s Parakeet and Nemotron are a download, and hear 25 languages.'],
        ['A voice that sounds like one', 'Apple’s voices come with the Mac. Supertonic 3 is a download, and far more natural.'],
      ],
    },
    {
      id: 'card',
      title: 'Out of the way, within reach',
      tone: 'A card above every app',
      body: 'The call is a small card that floats over every app and every Space, full screen too, and never takes the keyboard. Drag it anywhere and it snaps to a corner. Scroll up over it to read back through the call.',
      facts: [
        ['The moon', 'Puts the call to sleep in the wave in the window’s titlebar. It wakes by itself when the agent reports.'],
        ['The mic', 'Mutes the call where the card is. What the agent reports waits until you are back.'],
        ['Close the window', 'The call goes on with Wortel’s window closed, the card still in view.'],
      ],
    },
  ],
  reference: [
    {
      id: 'reference',
      title: 'In a call',
      blocks: [
        {
          table: {
            head: ['To', 'Do'],
            rows: [
              ['Start a call with the session you are in, or end it', '`⌃⌘T`'],
              ['Send what you said now', 'Say “that’s it”'],
              ['Mute the call', 'The mic on the card, or say “hold on”'],
              ['Unmute it, or wake it', 'Say “Hey Claude”, or click the mic or the moon'],
              ['Hear back later', 'Say “call me back” and hang up'],
              ['Read back through the call', 'Scroll up over the card'],
            ],
          },
        },
        { p: 'A call also starts from the wave in the window’s titlebar, and from Wortel in the menu bar. Settings has a Voice page of its own: how it hears, how it speaks, and which model thinks.' },
      ],
    },
    {
      id: 'beta',
      title: 'In beta',
      blocks: [
        { p: 'Voice is new, and changes from one build to the next. It needs macOS 26 or later, and Claude Code, Pi, Codex, OpenCode or Gemini CLI installed and signed in, as the voice thinks through it. The agent in the session can be any: Claude Code, Codex and Pi tell the call when they finish or need you.' },
        { p: 'Wortel keeps no recording and no transcript of a call. The conversation stays in memory for half an hour, so the next call can carry on, and is gone when Wortel quits. What you say goes to your agent’s model, as typing does, and the privacy page says exactly what is sent and kept.' },
      ],
    },
  ],
  more: [
    { name: 'Documentation', blurb: 'Every shortcut and command, and the parts worth knowing exactly.', href: '/docs' },
    { name: 'Everything around the terminal', blurb: 'Worktrees, the command palette, a browser, and sessions that outlive the app.', href: '/#more' },
  ],
};

/** Every feature page, in the order another page lists them. */
export const FEATURE_PAGES: FeaturePage[] = [LAYOUTS_PAGE, MARKUP_PAGE, VOICE_PAGE];

// ==========================================================================
// /learn: Wortel in the order you will need it.
//
// The homepage makes each point once, /docs states it exactly, and a feature
// page shows one feature in depth. /learn is the tour between them:
// from the first agent to the ones still working after you quit, in parts
// that each show the real window and say which keys to press. (It was a
// working day, each part at a time of day; the times read as decoration and
// went.) A part's `steps` are the film's chapters, in order
// (components/learn/Steps.astro follows the film and the film follows them);
// a part with no film has steps that stand on their own. A film's chapter
// tabs are these steps' names (`chapters()`, below), so the two cannot differ.
//
// The page's thread is the name: wortel is root. The window is what is above
// the surface; under it are the branches an agent works on (worktrees) and
// the process that keeps every shell running when the window is gone. The
// last part says so out loud, with the window taken away and put back.
//
// Its windows show other work than the homepage's (`example` below), so the
// page is not the homepage again with steps under it.
//
// pages/learn.astro lays it out, pages/learn.md.ts writes the same words as
// Markdown, and llms-full.txt carries them.
// ==========================================================================
export type Step = {
  /** A word or two over it: with a film, the chapter's own name. */
  name: string;
  /** What is pressed or typed, each chord one item: '⇧⌘C', 'Return', '`claude`'. */
  keys?: string[];
  text: string;
};
export type LearnPart = Head & {
  id: string;
  /** In order. With a film, one per chapter. */
  steps?: Step[];
};
export const LEARN = {
  path: '/learn',
  /** 51 chars. */
  title: 'Learn Wortel: working with agents, a part at a time',
  /** 147 chars. */
  description:
    'A tour of Wortel, a native macOS terminal for coding agents: start an agent, give it a branch, see what it did, and quit while it keeps on working.',
  heading: 'Learn Wortel',
  tone: 'In the order you will need it',
  lead: 'From the first agent you start to the ones still working after you quit. Each part shows the real window, then the keys to try it with.',
  parts: [
    {
      id: 'start',
      title: 'Start an agent',
      tone: 'It is one more command',
      body: 'A session is a real shell, and an agent is whatever you type in it. Tell Settings which one is yours, and every new session opens with it running.',
      link: ['How new sessions start', '/docs/agents'],
      steps: [
        { name: 'A shell', keys: ['`npm test`'], text: 'A session is a shell, with a row of its own in the sidebar. What runs in a terminal runs here.' },
        { name: 'An agent', keys: ['`claude`'], text: 'Type your agent’s command, `claude`, `codex` or `pi`, and it runs right there.' },
        { name: 'Settings', keys: ['⌘,'], text: 'In Settings, “New sessions start with” takes that command, or one Wortel found on your Mac.' },
        { name: 'New sessions', keys: ['⌘N'], text: 'Now every new session opens with your agent running. `⌃⌘N` still opens a terminal without it.' },
      ],
    },
    {
      id: 'branches',
      title: 'Give each agent a branch',
      tone: 'One repository, no collisions',
      body: 'Two agents in one checkout edit the same files. A worktree session checks a branch out in a folder of its own that shares the repository’s history, so each agent has its own files, and it costs a folder rather than a clone.',
      link: ['What a worktree session does', '/docs/worktrees'],
      steps: [
        { name: 'A worktree session', keys: ['⌥⇧⌘N'], text: 'New Worktree Session asks for a branch. A new one forks from the default branch, not from where you are.' },
        { name: 'Or from a command', keys: ['`wortel new --branch refund-webhook`'], text: 'The same from a terminal, so an agent can start one too.' },
        { name: 'Closing keeps it', keys: ['⇧⌘W'], text: 'Closing it keeps the branch and its work, and `⌘P` brings the session back.' },
      ],
    },
    {
      id: 'signals',
      title: 'Read the sidebar',
      tone: 'Colour only when something happened',
      body: 'Every session is a row, named for its work. The only colour in the sidebar is what an agent reported about itself: working, needs you, done or failed. Point at a signal to see where it shows up.',
      link: ['What the marks mean', '/docs/sidebar'],
    },
    {
      id: 'needs-you',
      title: 'Go where you are needed',
      tone: 'One key to the next one waiting',
      body: 'While you work in one session the others carry on. One that needs you out of sight sends a notification with the start of its question, and one key takes you there.',
      link: ['How the agents report', '/docs/attention'],
      steps: [
        { name: 'At work', text: 'You work in one session. The others carry on, each with its status in the sidebar.' },
        { name: 'Needs you', text: 'One stops for your permission: an orange dot, and a notification, because it is out of sight.' },
        { name: 'Go to it', keys: ['⌥⇧⌘↓'], text: 'Takes you to the next session waiting, and its dot goes once you have seen it. A click on the notification or the row does the same.' },
        { name: 'Answered', keys: ['Return'], text: 'Answer, and it gets back to work.' },
      ],
    },
    {
      id: 'review',
      title: 'See what it did',
      tone: 'The diff, the commits, the files',
      body: 'When the dot says done, the work is one key away, in a split beside the terminal: the diff, the commits with their graph, and the project as a tree.',
      link: ['Changes, History and Files', '/docs/review'],
      steps: [
        { name: 'Changes', keys: ['⇧⌘C'], text: 'The working tree file by file, each with its diff, and a place to write the commit.' },
        { name: 'History', keys: ['⇧⌘H'], text: 'The commits, with their branch graph, beside the terminal.' },
        { name: 'Files', keys: ['⇧⌘F'], text: 'The project as a tree. Drag a row into the terminal and its path lands at the prompt.' },
        { name: 'Preview', keys: ['Space'], text: 'A file opens in a preview tab: source, diff or rendered Markdown. Double-click it to keep it.' },
      ],
    },
    {
      id: 'mark-up',
      title: 'Show it what you mean',
      tone: 'Point at it, say it, send it',
      body: '“This one, a bit higher” is hard to type. Mark Up draws on a page, a diff, source or an image, and hands your sentence with its marks to your agent, as text any agent can read.',
      link: ['Everything mark-up does', '/mark-up'],
      steps: [
        { name: 'Point', keys: ['⇧⌘M'], text: 'Mark Up, over the page. Click an element, or drag around anything.' },
        { name: 'Say it', text: 'Write one sentence around the marks. Each sits in it as a chip with its number.' },
        { name: 'Send it', keys: ['⌘Return', 'Return'], text: 'Puts the note in Claude’s prompt, with a picture of each mark, and turns mark-up off. Nothing goes until you press Return. Return on its own copies the note instead.' },
      ],
    },
    {
      id: 'arrange',
      title: 'Make room',
      tone: 'Split it, drag it, zoom it',
      body: 'Everything beside the sidebar is made of splits, and each has its own tabs. Split where you are, drag a tab where you want it, and give one split the whole window for as long as you need it.',
      link: ['Everything a layout does', '/layouts'],
      steps: [
        { name: 'Split', keys: ['⇧⌘D'], text: 'Splits the terminal down, with a new terminal for the dev server. `⌘D` splits to the right.' },
        { name: 'Drag a tab', text: 'A ⌘-click on the address opens the page beside the terminal. Drag its tab onto the middle of a split to join it, or to an edge to make a new one.' },
        { name: 'Zoom', keys: ['⇧⌘↩'], text: 'Gives the split you are in the whole window. Press it again for the rest.' },
      ],
    },
    {
      id: 'together',
      title: 'Let them work together',
      tone: 'The wortel command, in every session',
      body: 'Every session has `wortel` on its `PATH`. One agent can hand another a task, wait for it and read what it said. A hook or a script can open a file, a split or a session the same way.',
      link: ['Every command', '/docs/cli'],
      steps: [
        { name: 'Hand it a task', keys: ['`wortel send`'], text: 'Types into another session as a paste. `--enter` presses Return after it.' },
        { name: 'Wait for it', keys: ['`wortel wait`'], text: 'Waits until that session is idle, or until some text appears on its screen.' },
        { name: 'Read what it said', keys: ['`wortel read`'], text: 'Prints what is on its screen, for the agent that asked.' },
      ],
    },
    {
      id: 'roots',
      title: 'Quit, and it carries on',
      tone: 'Wortel is Dutch for root',
      body: 'The window is what you see. Under it, a small process holds every shell and what it printed. Quit, update or crash: the agents keep working, and the window comes back to them as they are.',
      link: ['The parts underneath', '/docs/internals'],
    },
  ] satisfies LearnPart[],
  /** The worktree diagram (components/learn/Branches.astro): one repository,
   *  and the folders its branches grow into, drawn as a flow. `who` is the
   *  agent that session has in the films too (`waterline.shells`, `example`):
   *  Claude Code on the checkout, Pi on search. `commits` is
   *  where each branch's count starts: it goes up as its agent commits. */
  branches: {
    kinds: { repo: 'repository', tree: 'worktree' },
    terms: { path: 'path', who: 'by', commits: 'commits' },
    command: 'git worktree add',
    repo: { path: '~/Developer/shop', branch: 'main', who: 'You' },
    trees: [
      { path: '~/.wortel/worktrees/shop/refund-webhook', branch: 'refund-webhook', who: 'Codex', commits: 2 },
      { path: '~/.wortel/worktrees/shop/search-suggestions', branch: 'search-suggestions', who: 'Pi', commits: 4 },
      { path: '~/.wortel/worktrees/shop/checkout-safari', branch: 'checkout-safari', who: 'Claude Code', commits: 1 },
    ],
    shared: 'Each folder shares the repository’s history, objects and remotes.',
  },
  /** The sidebar's signals (components/learn/Signals.astro), as DESIGN.md
   *  lists them under "A session, in the sidebar". `dot` is how it is drawn. */
  signals: [
    { dot: 'working', name: 'Working', text: 'Three small dots in a wave: a turn or a long command is running.' },
    { dot: 'attention', name: 'Needs you', text: 'An orange dot: a permission, a question. Also on the Dock and, out of sight, a notification.' },
    { dot: 'done', name: 'Done', text: 'A mint dot: the agent’s turn ended. Your move.' },
    { dot: 'failed', name: 'Failed', text: 'A red dot: the turn or the command ended in an error.' },
    { dot: 'branch', name: 'On a branch', text: 'A small branch mark before the name, and the branch on its tooltip: a worktree session.' },
    { dot: 'folder', name: 'In a folder', text: 'Sessions filed together under one name. Folded, it shows the loudest dot inside it.' },
  ],
  /** The together part's terminal (components/learn/Together.astro): what is
   *  typed in the session in front, and what the other session prints. `to`
   *  is the canvas's row, shown as `example` names it (Gift card copy). */
  together: {
    to: 'Pricing FAQ copy',
    lines: [
      { cmd: 'wortel send Gift "Keep each paragraph to two sentences." --enter' },
      { cmd: 'wortel wait Gift --timeout 5m' },
      { cmd: 'wortel read Gift --lines 2', out: ['⏺ Done. Each paragraph is two sentences now, and', '  the terms still fit on one line.'] },
    ],
  },
  /** The keyboard (components/learn/Keyboard.astro). */
  /** The last part's film (components/learn/Waterline.astro), drawn as a
   *  flow: the app above the surface, and under it the process that holds
   *  every shell, printing on whether the app is there or not. Each shell's
   *  lines are what it prints, a chapter at a time. */
  waterline: {
    above: 'What you see',
    below: 'What keeps it running',
    app: {
      kind: 'app', name: 'Wortel', on: 'running', off: 'not running',
      window: ['window', 'open', 'closed'], sessions: 'sessions', done: 'done',
    },
    keeper: {
      kind: 'process', name: 'wortel-keeper',
      rows: [['holds', 'every terminal and what it printed'], ['outlives', 'a quit, an update, a crash']],
    },
    gone: 'Wortel is not running. The shells are.',
    /** `name` is the canvas's row, shown as `example` names it. */
    shells: [
      { name: 'Landing page hero', agent: 'claude', lines: ['Reproducing the bug in WebKit', 'Opening the popup from the click itself', 'Running the checkout tests', 'Done. Safari pays again.'] },
      { name: 'Pricing FAQ copy', agent: 'codex', lines: ['Reading giftcards.md', 'Rewriting paragraph 2 of 3', 'Putting the terms on one line', 'Done. Three paragraphs, and the terms.'] },
      { name: 'Changelog typography', agent: 'pi', lines: ['Reading the search endpoint', 'Suggesting after two letters', 'Keeping the list to eight', 'Checking it with a slow network'] },
    ],
    /** The film's chapters, and the steps under it. */
    steps: [
      { name: 'At work', text: 'Three agents at work, each in a session of its own.' },
      { name: 'Quit', keys: ['⌘Q'], text: 'The window goes. Nothing under it stops.' },
      { name: 'Still at work', text: 'The shells keep printing, and an agent can finish its turn with nobody watching.' },
      { name: 'Open again', text: 'Each session comes back to the shell it had, with everything it printed meanwhile.' },
    ] satisfies Step[],
  },
  /** Where to go after the tour: the feature pages, then the rest. */
  more: [
    { name: 'Documentation', blurb: 'Each part of this tour on a page of its own, stated exactly.', href: '/docs' },
    { name: 'Keyboard shortcuts', blurb: 'Every one, by what it is for, on a keyboard that lights them as you hold a modifier.', href: '/docs/shortcuts' },
    ...FEATURE_PAGES.map((p) => ({ name: p.name, blurb: p.blurb, href: p.path })),
    { name: 'About', blurb: 'Why Wortel exists, and the six things it will not trade away.', href: '/about' },
  ],
  closing: {
    title: 'Open it again',
    tone: 'Everything where you left it',
    body: 'The sessions are there, with what they printed while the window was closed. The documentation has every key and command, and the feature pages go deeper.',
  },
  /** The work in /learn's windows, so they are not the homepage's: an
   *  online shop, where the homepage's windows work on Wortel itself. The
   *  windows are the canvas's (src/app/gen), whose sessions are the
   *  homepage's: `rows` gives each row the name shown here (and a branch
   *  row its branch), with what it was asked and where its agent got to.
   *  The scenes still find a row by the canvas's name (scripts/app.ts,
   *  Sidebar). `start` and `agents` are the two homepage films' own work
   *  (scripts/scenes.ts). A film whose window shows the canvas's work
   *  itself (the review, mark-up and splits films) keeps that session's
   *  name: pages/learn.astro leaves it out. */
  example: {
    path: '~/Developer/shop',
    rows: {
      'Section web': { name: 'shop' },
      'Section wortel': { name: 'shop' },
      'Quicker panes': { name: 'Product grid on phones', you: 'The product grid is cramped on phones. Make it two columns there.', said: 'Two columns under 640px now, and every photo is square.' },
      'Landing page hero': { name: 'Checkout on Safari', you: 'The pay button does nothing in Safari. Fix it.', said: 'Safari blocked the payment popup. It opens from the click itself now.' },
      'Marketing screenshots': { name: 'Order emails', you: 'Send a plain-text copy with every order email.', said: 'Four of five templates have their plain-text copy. The refund one needs new words first.' },
      'Changelog typography': { name: 'Search suggestions', you: 'Suggest products while someone types in search.', said: 'Suggestions come after two letters, and the list keeps to eight.' },
      'Pricing FAQ copy': { name: 'Gift card copy', you: 'Write the copy for the gift card page.', said: 'Three short paragraphs, and the terms in one line under them.' },
      'Open Graph image refresh': { name: 'Stock sync script', you: 'Make the stock sync safe to run twice.', said: 'It checks the last sync first, so a second run changes nothing.' },
      'Sparkle appcast cleanup': { name: 'Refund webhook', branch: 'refund-webhook', you: 'Handle the payment provider’s refund webhook.', said: 'Refunds mark the order and email the customer. The tests cover a refund sent twice.' },
    },
    /** The start film: a shell, then Claude Code given a task, then three
     *  new sessions, each named for what it was asked. (The homepage's
     *  start film is Codex's: its sections take turns.) */
    start: {
      agent: 'claude',
      folder: 'shop',
      test: 'npm test',
      ticks: [
        ['adds a product to the cart', '4ms'],
        ['keeps the cart after a reload', '11ms'],
        ['applies a gift card at checkout', '7ms'],
        ['refuses a card that expired', '3ms'],
        ['emails the receipt once', '9ms'],
        ['sorts the grid by price', '2ms'],
      ],
      passed: '86',
      time: '2.7s',
      request: 'Make the product grid two columns on phones',
      /** What Claude prints for it, a block at a time, as the agents film
       *  prints the same session (Terminal.print in scripts/app.ts). */
      work: [
        [['Claude', 'I’ll find where the grid is set up first. It looks like one stylesheet, products.css.']],
        [['Tool', '(src/styles/products.css)', 'Read'], ['Result', 'Read 140 lines'], ['Tool', '(pattern: "grid-template-columns")', 'Search'], ['Result', 'Found 3 matches in 2 files']],
        [['Tool', '(src/styles/products.css)', 'Update'], ['Result', 'Updated with 6 additions and 2 removals']],
      ],
      tasks: [
        ['Fix checkout on Safari', 'The pay button does nothing in Safari, fix it'],
        ['Add order emails', 'Send a plain-text copy with every order email'],
        ['Tidy the stock sync', 'Make the stock sync safe to run twice'],
      ],
    },
    /** The agents film: the session in front at work, the one that stops for
     *  you and what it asks, and the one that finishes out of sight. */
    agents: {
      home: [
        ['You', 'The product grid is cramped on phones. Make it two columns there, and keep the photos square.'],
        ['Claude', 'I’ll find where the grid is set up first. It looks like one stylesheet, products.css.'],
        ['Tool', '(src/styles/products.css)', 'Read'],
        ['Result', 'Read 140 lines'],
        ['Tool', '(pattern: "grid-template-columns")', 'Search'],
        ['Result', 'Found 3 matches in 2 files'],
        ['Claude', 'The grid is three columns at every width, and the photos have a fixed height. I’ll make it two columns under 640px and give the photos a square ratio.'],
        ['Tool', '(src/styles/products.css)', 'Update'],
        ['Result', 'Updated with 6 additions and 2 removals'],
        ['Tool', '(src/components/ProductCard.astro)', 'Update'],
        ['Result', 'Updated with 1 addition and 1 removal'],
        ['Tool', '(npm run build)', 'Bash'],
        ['Result', '✓ built in 3.2s'],
        ['Claude', 'Done. Two columns under 640px, three above, and every photo is square. The diff is in the Changes pane.'],
        ['Worked', 'Worked for 54s'],
      ],
      said: 'Safari blocks a popup that does not open from the click itself, and ours waited for the cart to save first. I moved it into the click. I want to run the checkout tests in WebKit.',
      cmd: 'npm run test:safari',
      verb: 'Testing…',
      run: ['Running 6 tests using 3 workers', '✓ checkout › opens the payment popup (1.8s)', '✓ checkout › pays with a saved card (2.1s)', '6 passed (4.2s)'],
      answer: 'All six pass in WebKit. The pay button opens the popup again.',
      worked: 'Worked for 41s',
      note: 'Claude wants to run',
    },
  },
} as const;

/** A film's chapter tabs: the names of the steps under it on /learn, so a
 *  tab and its step are one word (components/films/*.astro). */
export const chapters = (part: (typeof LEARN.parts)[number]['id']): string[] =>
  (LEARN.parts.find((p) => p.id === part) as LearnPart).steps?.map((st) => st.name) ?? [];

// ---- the keys ---------------------------------------------------------------
// Every shortcut, once. /docs/shortcuts lists them by what they are for, the
// keyboard on that page lights them by the modifiers held (KEYMAP, below, is
// this list regrouped), and the Markdown and search index print the same rows.
// Change a shortcut here and nowhere else.
//
// `keys` is the chord as macOS writes it, ⌃⌥⇧⌘ and then the key, named as its
// cap says (components/docs/Keyboard.astro): a letter, a digit, a sign, or
// Return, Tab, Esc and the four arrows. The one exception is ⌘+, written as
// the menu shows it: the keyboard knows it is the = cap. `1…9` is the nine digits. `where` is a
// shortcut that only means this somewhere (a browser tab, while marking up):
// the keyboard leaves those out, since the same keys do something else
// everywhere else.
export const SHORTCUT_TOPICS = ['Sessions', 'Tabs and splits', 'Changes, History and Files', 'Browser and mark-up', 'The terminal', 'The app'] as const;
export type ShortcutTopic = (typeof SHORTCUT_TOPICS)[number];
export type Shortcut = Beta & { keys: string; does: string; topic: ShortcutTopic; where?: string };
const S = (topic: ShortcutTopic, rows: [keys: string, does: string, extra?: Beta & { where?: string }][]): Shortcut[] =>
  rows.map(([keys, does, extra]) => ({ keys, does, topic, ...extra }));
const B = { beta: true } as const;
export const SHORTCUTS: Shortcut[] = [
  ...S('Sessions', [
    ['⌘N', 'New session'],
    ['⌥⌘N', 'New session at home'],
    ['⌥⇧⌘N', 'New worktree session'],
    ['⌘O', 'Open a folder'],
    ['⌃⌘N', 'New terminal, without the command Settings starts'],
    ['⌃⌥⌘N', 'New terminal at home, without the command'],
    ['⌘P', 'Go to a session or a file, or bring back an archived session'],
    ['⇧⌘P', 'Run a command'],
    ['⌘Y', 'Find a prompt you typed to an agent'],
    ['⌥⌘↑', 'Previous session'],
    ['⌥⌘↓', 'Next session'],
    ['⌘1…9', 'Jump to a session by its place in the sidebar'],
    ['⌥⇧⌘↓', 'Jump to the next waiting session'],
    ['⌃⌘[', 'Back through the sessions and tabs you were on'],
    ['⌃⌘]', 'Forward again'],
    ['⌥⌘P', 'Pin or unpin session'],
    ['⌥⌘R', 'Rename session'],
    ['⇧⌘U', 'Mark session as unread'],
    ['⇧⌘W', 'Close session'],
    ['⌃⌘T', 'Start a voice call with the session you are in, or end it', B],
    ['⌃⌘M', 'Mute or unmute your microphone', { ...B, where: 'On a voice call' }],
    ['⌃⌘P', 'Pause or resume the call', { ...B, where: 'On a voice call' }],
    ['⌘B', 'Show or hide the sidebar'],
  ]),
  ...S('Tabs and splits', [
    ['⌘T', 'New terminal tab where you are'],
    ['⌥⌘T', 'New tab that asks what it should be'],
    ['⌘W', 'Close tab'],
    ['⇧⌘T', 'Reopen closed tab'],
    ['⇧⌘]', 'Next tab'],
    ['⇧⌘[', 'Previous tab'],
    ['⌥⌘1…9', 'A tab of the row you are in, by its place'],
    ['⌃Tab', 'Next tab'],
    ['⌃⇧Tab', 'Previous tab'],
    ['⌘D', 'Split right, with a new terminal'],
    ['⇧⌘D', 'Split down, with a new terminal'],
    ['⌘J', 'The terminal below, making one if there is none, and back'],
    ['⌃`', 'The terminal below, making one if there is none, and back'],
    ['⌃⇧`', 'New terminal tab under the main terminal'],
    ['⌘]', 'Focus the next split'],
    ['⌘[', 'Focus the previous split'],
    ['⌃⌥⌘←', 'Focus the split on the left'],
    ['⌃⌥⌘→', 'Focus the split on the right'],
    ['⌃⌥⌘↑', 'Focus the split above'],
    ['⌃⌥⌘↓', 'Focus the split below'],
    ['⌃⌘←', 'Move the tab to the split on the left'],
    ['⌃⌘→', 'Move the tab to the split on the right'],
    ['⌃⌘↑', 'Move the tab to the split above'],
    ['⌃⌘↓', 'Move the tab to the split below'],
    ['⇧⌘Return', 'Zoom the split you are in, and back'],
    ['⌃⌘=', 'Make the splits equal'],
  ]),
  ...S('Changes, History and Files', [
    ['⌥⌘B', 'Changes and Files beside the terminal, or close them'],
    ['⇧⌘C', 'Show Changes'],
    ['⇧⌘H', 'Show History'],
    ['⇧⌘F', 'Show Files'],
    ['⌃⇧G', 'Changes or History, whichever you used last, or close it'],
    ['⌥⌘L', 'Focus the list in Changes, History or Files'],
  ]),
  ...S('Browser and mark-up', [
    ['⇧⌘B', 'New browser tab'],
    ['⌘L', 'Browser: address field'],
    ['⌘R', 'Browser: reload'],
    ['⇧⌘R', 'Reload, skipping the cache', { where: 'In a browser tab' }],
    ['⌥⌘I', 'Show the web inspector', { where: 'In a browser tab' }],
    ['⌘[', 'Back', { where: 'In a browser tab' }],
    ['⌘]', 'Forward', { where: 'In a browser tab' }],
    ['⌥⌘U', 'Browser: a page from a file, its source and back'],
    ['⌘F', 'Find in a file, a PDF or a page'],
    ['⌘G', 'Next match'],
    ['⇧⌘G', 'Previous match'],
    ['⌘E', 'Find what is selected in a page', { where: 'In a browser tab' }],
    ['⇧⌘M', 'Mark up the page or file in front, or your screen from any app, and stop'],
    ['Return', 'Copy the note, and stop', { where: 'While marking up' }],
    ['⌘Return', 'Put the note in the agent’s prompt, and stop', { where: 'While marking up' }],
    ['Esc', 'Stop. Over a preview the note is kept', { where: 'While marking up' }],
    ['Space', 'Hold while drawing to move the mark', { where: 'While marking up' }],
  ]),
  ...S('The terminal', [
    ['⌘↑', 'Jump to the previous prompt'],
    ['⌘↓', 'Jump to the next prompt'],
    ['⌘K', 'Clear the terminal'],
    ['⌘A', 'Clear the input line'],
    ['⇧⌘A', 'Select all'],
    ['⌘+', 'Larger text, in a terminal or a preview'],
    ['⌘-', 'Smaller text'],
    ['⌘0', 'Text at its own size again'],
  ]),
  ...S('The app', [
    ['⇧⌘N', 'New window'],
    ['⌃⌥⌘.', 'Show or hide Wortel, from any app'],
    ['⌃⌘F', 'Full screen'],
    ['⌘,', 'Settings'],
    ['⌘/', 'List every shortcut'],
  ]),
];

/** A chord split into its modifiers and its key: `⌥⇧⌘↓` is `⌥⇧⌘` and `↓`. */
export const chord = (keys: string): { mods: string; key: string } => {
  const m = keys.match(/^([⌃⌥⇧⌘]*)(.+)$/u)!;
  return { mods: m[1], key: m[2] };
};
/** The keyboard's sets, in the order macOS writes them. */
const SETS = ['⌘', '⇧⌘', '⌥⌘', '⌥⇧⌘', '⌃⌘', '⌃⌥⌘', '⌃⇧', '⌃'];
/** SHORTCUTS by the modifiers held, for the keyboard: what each key does with
 *  each set held. Shortcuts that only mean that somewhere are left out. */
export const KEYMAP: Record<string, [key: string, action: string, Beta?][]> = Object.fromEntries(
  SETS.map((set) => [set, SHORTCUTS.filter((s) => !s.where && chord(s.keys).mods === set).map((s): [string, string, Beta?] => [chord(s.keys).key, s.does, s.beta ? B : undefined])]),
);

// ==========================================================================
// /about, /download, the page for an address that leads nowhere, and the
// close of every page. Their templates lay them out; the words are here, so
// the Markdown copies (data/markdown.ts) print the same ones.
// ==========================================================================
const MACOS = 'macOS ' + SITE.minMacOS + ' ' + SITE.minMacOSName + ' or later';

export const ABOUT = {
  path: '/about',
  title: `Roots: about ${SITE.name}`,
  /** 150 chars. */
  description: 'Why Wortel exists, where it comes from, and the six things it will not trade away. A native macOS terminal for coding agents, made in the Netherlands.',
  heading: 'Wortel is Dutch for root',
  lead: 'The root of a plant, the part below the surface that holds everything up. And the root shell, where the real work happens.',
  why: {
    title: 'Why it exists',
    text: [
      'Working with coding agents changed what a terminal is for. You no longer sit in one shell. You keep five going, in five checkouts, and the hard part stops being the typing. It becomes knowing which one is waiting on you, what each one changed, and not losing any of it when you close the lid.',
      'The tools that grew up around this tend to be apps with a terminal tucked inside. Wortel goes the other way: it is the terminal, a real one on Ghostty’s engine, and the rest of the window is arranged around it. Native, quiet, and with next to nothing to configure.',
    ],
  },
  /** The terminal's family tree. Dates are the first release of each. */
  tree: {
    title: 'Family tree',
    tone: 'Sixty years of the same blinking cursor',
    rows: [
      { y: '1963', t: 'Teletype Model 33', d: 'Paper, ink and ten characters a second. The word tty still comes from here.' },
      { y: '1978', t: 'DEC VT100', d: 'A screen instead of paper, and the escape codes every terminal still speaks.' },
      { y: '1984', t: 'xterm', d: 'The terminal becomes a window among other windows.' },
      { y: '1987', t: 'GNU Screen', d: 'Sessions that outlive the connection that started them.' },
      { y: '2001', t: 'Terminal.app', d: 'Mac OS X ships, and a Unix shell comes with every Mac.' },
      { y: '2007', t: 'tmux', d: 'Panes, windows, and detaching on purpose.' },
      { y: '2024', t: 'Ghostty', d: 'Fast, native and correct, with an engine others can build on.' },
      { y: '2026', t: 'Wortel', d: 'Ghostty’s engine in a window made for working next to agents.', us: true },
      { y: 'Now', t: 'You', d: 'Five agents in one window, and you know which one needs you.' },
    ] as { y: string; t: string; d: string; us?: true }[],
  },
  /** The six in docs/product.md, "What it believes", at a sentence or two. */
  beliefs: {
    title: 'What it believes',
    tone: 'Six things it will not trade away',
    rows: [
      ['Native, or nothing', 'AppKit, Metal and the system’s own controls. Where macOS already has a way to do something, Wortel uses it, and it looks like it belongs.'],
      ['Decided once', 'Fonts, colours, keys, scrollback: chosen carefully, then left alone. You get your afternoons back.'],
      ['Calm by default', 'Nothing moves unless something happened. A dot, not a siren. A notification only for a session you are not looking at.'],
      ['The agent is a guest', 'Nothing is installed into an agent and nothing is written into its configuration. Wortel takes an agent’s word for what it is doing.'],
      ['Your work outlives the window', 'Quit, crash, update: the shells keep running, and come back with everything they printed.'],
      ['Less, until it is right', 'Every feature has to earn its place in the window. Most of the work is taking things out.'],
    ] as [string, string][],
  },
  who: { title: 'Who makes it', text: 'Wortel is made in the Netherlands by' },
} as const;

export const DOWNLOAD_PAGE = {
  path: '/download',
  title: `Download ${SITE.name} for macOS`,
  description: `Download ${SITE.name}, a native macOS terminal for coding agents. Free, signed and notarized, one app for Apple silicon and Intel, ${MACOS}.`,
  heading: 'Download Wortel',
  lead: `One app for every Mac on ${MACOS}, signed and notarized by Apple. It is free, and it keeps itself up to date.`,
  macOS: MACOS,
} as const;

export const NOT_FOUND = {
  heading: 'Nothing grows here',
  lead: 'There is no page at this address. It may have moved, or the link was mistyped.',
  links: [
    ['/', 'What Wortel is'],
    ['/learn', 'The tour'],
    ['/docs', 'The docs'],
    ['/updates', 'The changelog'],
    ['/compare', 'How it compares'],
  ] as [string, string][],
} as const;

/** The close of every page (components/Footer.astro). */
export const FOOT = {
  heading: 'Put down roots',
  tone: `Free for ${MACOS}, and it updates itself`,
  sig: 'Wortel is Dutch for root.',
  letter: 'The letter',
} as const;

// ==========================================================================
// /docs: the manual. Its pages are Markdown, in src/content/docs (one file a
// page, content.config.ts says how); this is only what the docs say around
// them: the index's words and the keyboard's.
// ==========================================================================
/** What ⌘K says about the pages nothing else describes in a line (data/search.ts). */
export const SEARCH = {
  placeholder: 'Search Wortel',
  pages: [
    ['About', '/about', 'Why Wortel exists, where it comes from, and the six things it will not trade away. Wortel is Dutch for root.'],
    ['Changelog', '/updates', 'Every release, newest first, and what it changed.'],
    ['The letter', '/letter', 'An email when Wortel ships something big, a few times a year.'],
  ] as [string, string, string][],
} as const;

export const DOCS = {
  /** ~52 chars. */
  title: 'Wortel docs: sessions, worktrees, shortcuts and commands',
  description:
    'How to use Wortel, a page a subject: starting an agent, the sidebar, worktrees, splits, mark-up, every keyboard shortcut and the wortel command.',
  heading: 'Documentation',
  tone: 'Everything Wortel does',
  /** For someone who came here first: the guided tour, with films. */
  tour: {
    title: 'New here? Take the tour',
    text: 'Wortel in the order you will need it, from the first agent to the ones still working after you quit. Each part plays as a film.',
    href: '/learn',
  },
  /** The keyboard on /docs/shortcuts (components/docs/Keyboard.astro). */
  keyboard: {
    hint: 'Hold a modifier, or press one here',
    none: 'Nothing in Wortel on these keys.',
  },
} as const;

// ---- FAQ ------------------------------------------------------------------
// Also the source for the FAQPage JSON-LD. Answers are written to stand alone:
// each one has to make sense as a snippet quoted with no page around it.
//
// AUTHORED IN THEMATIC ORDER, SHIPPED IN LENGTH ORDER. Keep writing them in
// groups down here, where "how is it different from X" sitting next to the
// other two of its kind is what stops the set drifting into three answers to
// the same question. What the page renders is the sorted view below.
const FAQ_AUTHORED: (Beta & { q: string; a: string })[] = [
  {
    q: 'What is Wortel?',
    a: 'Wortel is a native macOS terminal for coding agents. It is a terminal first: an agent is one more command in a session, and `⌘N` can start yours for you. Sessions have names and sit in a sidebar, each agent can have its own git worktree so several work on one repository at once, and the shells keep running after you quit the app. The diff of what an agent did, the commit history and the project’s files open beside its terminal, and a dot in the sidebar says which agent needs you.',
  },
  {
    q: 'Is Wortel free?',
    a: 'Yes. Wortel is free for any use: no price, no account and no paid tier. It is a download for macOS ' + SITE.minMacOS + ' or later, and it updates itself.',
  },
  {
    q: 'Is Wortel open source?',
    a: 'Yes. Wortel is open source under the GNU General Public License, version 3 or later, and the source is on GitHub at github.com/gielcobben/Wortel. The name Wortel and its icon are not part of that licence.',
  },
  {
    q: 'What does “Wortel” mean?',
    a: 'Wortel is Dutch for root: the root of a plant, and the root shell you work in.',
  },
  {
    q: 'How is Wortel different from Ghostty?',
    a: 'Wortel runs Ghostty’s engine, so the terminal behaves the same and is as fast. The difference is the app around it. Ghostty gives you tabs, splits and a configuration file of your own. Wortel arranges the window around agents: a sidebar of named sessions that come back on launch, a git worktree for each agent, shells that keep running after the app quits, Changes, History and Files beside the terminal, a dot that says which agent needs you, and next to nothing to configure. It does not read your Ghostty config.',
  },
  {
    q: 'How is Wortel different from iTerm2, Warp, Kitty or Alacritty?',
    a: 'Wortel has no themes, no plugins and no AI chat box of its own, and its settings are a handful of rows on six pages. What it has is built around running coding agents: named sessions that come back on launch and switch on a click, a git worktree for each agent so several can work on one repository at once, shells that keep running after you quit the app, Changes, History and Files beside the terminal, and a dot and a notification when an agent out of sight needs you.',
  },
  {
    q: 'How is Wortel different from Conductor, Emdash or Paradev?',
    a: 'Those are agent managers: a window holding worktrees, diffs and a review queue, with the terminal as a panel inside it. Wortel is the terminal, and the worktrees and diffs are in it. It is a native Mac app where those three are built on Electron, and it installs nothing into your agents, where Emdash and Paradev (formerly Superset) add hooks to each agent’s config. wortel.sh/compare sets them side by side, answer by answer.',
  },
  {
    q: 'How is Wortel different from Herdr, tmux or Zellij?',
    a: 'Those are multiplexers: a background server plus a client that runs inside whatever terminal you already supply. Wortel is the terminal, and it holds sessions the same way, under a process outside the app, so quitting Wortel does not stop them. What it adds is the part a multiplexer has no window for: the diff of what an agent did, the commit history with its branch graph, the project’s files, previews, and a worktree for each agent, all beside the terminal and not in another tool.',
  },
  {
    q: 'Does Wortel have tabs or split panes?',
    a: 'Both. Everything beside the sidebar is made of splits, each with its own row of tabs, and a tab is a terminal, a browser, a file, or Changes, History or Files. `⌘D` splits where you are to the right and `⇧⌘D` down, and a tab dragged to the edge of a split makes a new one there. Wortel opens two for you where they have always been, Changes and Files beside the terminal on `⌥⌘B` and a second terminal under it on `⌘J`, so there is no layout to build first. A file tab can also be dragged out of the window into a preview window of its own, and back. Switching work is still the sidebar’s job: a split holds tabs, never another session, and `⌘P` finds any session by name.',
  },
  {
    q: 'Can I configure Wortel’s fonts, colours and keybinds?',
    a: 'Only the text size, with `⌘+` and `⌘-`, and light or dark. Everything else about how the terminal looks and types is fixed: there are no themes, its whole configuration is a read-only file inside the app, and your `~/.config/ghostty` is never read. Settings `⌘,` holds eight things that differ per person, such as what a new session starts with, and only Appearance (System, Light or Dark) is about the look. Next to nothing to configure is the design, not a missing feature.',
  },
  {
    q: 'How does Wortel know when a coding agent is waiting for me?',
    a: 'The agent says so. Claude Code, Codex, Pi, opencode and others report their own state through the Program Status Protocol: working, waiting on you, done or failed. Wortel shows what they report and guesses nothing from the screen. An agent that does not report yet shows no status, and one in a version too old to report is marked with the version it needs. Nothing is written into any agent’s configuration to make this work.',
  },
  {
    q: 'Can I run several coding agents on one repository at once?',
    a: 'Yes, with a git worktree for each. A worktree session `⌥⇧⌘N` checks a branch out in a folder of its own, sharing the repository’s history, objects and remotes, so it costs a folder, not a clone. Each agent edits its own files on its own branch, and each session’s Changes shows only that worktree’s work. A branch that already has a worktree opens the one it has, a new branch forks from the repository’s default branch and not from the worktree you opened it in, and the sidebar marks which rows are worktree sessions.',
  },
  {
    q: 'Do my sessions keep running if I quit Wortel?',
    a: 'Yes. Shells run under a small process outside the app, not as its children, so quitting Wortel, or Wortel crashing, does not stop them. An agent that was working when you quit is still working when you launch again, and the session comes back to the shell it already had, with what it printed while you were gone. This is on by default and there is nothing to switch on.',
  },
  {
    q: 'Can I control Wortel from the command line or from an agent?',
    a: 'Yes. A `wortel` command is inside the app and on the `PATH` of every session, with no installer and no admin prompt. It speaks to the running app over a socket: `wortel open` opens a file in a tab, `wortel new --branch` opens a worktree session, `wortel rename` renames the session it was run in, and `wortel notify` raises attention on it. `wortel list`, `read`, `send` and `wait` let one session drive another. That is how Wortel avoids an integration per agent: anything that can run a command can drive it, your own hooks and scripts included.',
  },
  {
    q: 'Does Wortel work with Claude Code, Codex and other coding agents?',
    a: 'Yes. Any agent runs as an ordinary command in any session, with no setup per agent and no changes to its configuration. Each can have its own worktree so several share a repository, and each keeps running when the app is closed. For the agents that report their own state, like Claude Code, Codex, Pi, opencode and Grok, the sidebar also shows which are working and which need you, a notification arrives when one out of sight is done or needs you, and `⌥⇧⌘↓` jumps to the next one waiting.',
  },
  {
    q: 'What are the system requirements?',
    a: 'macOS ' + SITE.minMacOS + ' ' + SITE.minMacOSName + ' or later, on an Apple silicon or Intel Mac. Wortel is a signed and notarized native app. It does not come with an agent: install Claude Code, Codex, Pi or another one the way its own site says, or let the welcome Wortel opens on type its installer for you, and it runs in any session. Worktrees, Changes and History need git, which comes with Apple’s command line tools. On a Mac without them Wortel says so and opens Apple’s installer for you.',
  },
  {
    q: 'Does Wortel read my existing shell configuration?',
    a: 'Yes. Your shell configuration (`.zshrc`, `.bashrc`, fish config) is yours and runs as it always does. Only the terminal’s own configuration is fixed, in a file inside the app, and no terminal config file of yours is loaded.',
  },
  {
    q: 'Does Wortel collect telemetry?',
    a: 'It reports which of its features are used, anonymously, and one switch turns that off: Share anonymous usage data in Settings. Wortel never sends anything about your work: no session names, paths, commands, file names or repository names. A voice call you start goes through your own agent (Claude Code, Pi, Codex, OpenCode or Gemini CLI), under its login. Wortel also checks for updates. There is no account, and wortel.sh/privacy lists every event.',
  },
];

/**
 * The FAQ as it ships: shortest question first.
 *
 * Sorted HERE and not in the template, because three things render this array
 * (the page, the FAQPage node in the JSON-LD, and llms-full.txt) and sorting in
 * one of them would leave the other two in a different order. A model reading
 * the flattened text and a person reading the page should meet these in the
 * same sequence.
 *
 * Sorting is stable in every engine this builds on, so questions of one
 * length keep the order they were authored in.
 */
export const FAQ = [...FAQ_AUTHORED].sort((a, b) => a.q.length - b.q.length);

/** A question's address on the homepage: ⌘K links to it, and the page opens it. */
export const faqId = (q: string) => 'q-' + q.toLowerCase().replace(/[’']/g, '').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');

// ---- specs ----------------------------------------------------------------
export const SPECS: [string, string][] = [
  ['Platform', 'macOS ' + SITE.minMacOS + ' ' + SITE.minMacOSName + ' or later, on Apple silicon and Intel'],
  ['Engine', 'libghostty: Ghostty’s VT parser, Metal renderer and glyph atlas'],
  ['Built with', 'Swift, AppKit and SwiftUI. Native, with no web view under the terminal'],
  ['Sessions', 'Held by a small process outside the app: they outlive it'],
  ['Repositories', 'A git worktree for each agent, on its own branch'],
  ['Scripting', 'A wortel command inside the app, on every session’s PATH, no installer'],
  ['Price', 'Free'],
  ['Source', 'Open, under the GPL (version 3 or later): github.com/gielcobben/Wortel'],
  ['Updates', 'Sparkle, signed and notarized'],
  ['Configuration', 'One short Settings window. The terminal’s own is read-only, inside the app'],
  ['Privacy', 'Nothing about your work leaves the Mac. Anonymous usage data, with one switch to turn it off'],
];
