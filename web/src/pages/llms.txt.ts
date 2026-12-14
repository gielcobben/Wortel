// /llms.txt, the llmstxt.org convention: a short, stable map an assistant can
// read in one fetch to decide what else to pull. A summary, then every page
// of the site once, grouped as the site groups them, each with a line that
// says what it answers. Every link is the page's Markdown copy, so an agent
// that reads only this file and what it links never has to strip a window out
// of HTML. It is deliberately NOT the whole site; /llms-full.txt is.
//
// Everything here is rendered from src/data/site.ts and the docs, and every
// count is counted: a number in prose that has to be edited when a table
// changes is a number that ends up wrong, and this file is quoted verbatim.
import type { APIRoute } from 'astro';
import { SITE, SECTIONS, FAQ, SHORTCUTS, FEATURE_PAGES, LEARN, ABOUT, DOWNLOAD_PAGE, INSTALL_STEPS, DOWNLOAD_IS_DMG, HOME, betaNote as beta } from '../data/site';
import { COMPARE, APPS, AXES } from '../data/compare';
import { allDocs, docPath, grouped, summary } from '../data/docs';

export const GET: APIRoute = async () => {
  const md = (p: string) => new URL(p + '.md', SITE.url).href;
  const abs = (p: string) => new URL(p, SITE.url).href;
  const lower = (s: string) => s.charAt(0).toLowerCase() + s.slice(1);

  const docs = await allDocs();
  const cli = docs.find((d) => d.id === 'cli')?.body ?? '';
  // A subcommand with two rows (`wortel new`, `wortel split`) is one subcommand.
  const subcommands = [...new Set(Array.from(cli.matchAll(/^\| `wortel (\w+)/gm), (m) => m[1]))];
  const others = APPS.filter((a) => a.key !== 'wortel').map((a) => a.name);

  const body = `# ${SITE.name}

> ${SITE.description}

${SITE.name} is ${SITE.title.split(': ')[1]}. An agent is one more command in a session, each agent can have its own git worktree, a dot in the sidebar says which one needs you, and the shells keep running when you quit. It is free and open source (GPL-3.0-or-later), for macOS ${SITE.minMacOS} ${SITE.minMacOSName} or later on Apple silicon and Intel. "Wortel" is Dutch for root.

Every page of ${SITE.url} is listed below once, as Markdown. The page a person reads is at the same address without \`.md\`. [llms-full.txt](${abs('/llms-full.txt')}) is the site in one file: everything but the changelog, the letter and the legal pages.

## Start

- [${SITE.name}](${md('/index')}): what it is and what it does, in ${SECTIONS.length} sections (${SECTIONS.map((s) => lower(s.title) + beta(s)).join(', ')}), then ${FAQ.length} questions answered: how it differs from Ghostty, iTerm2, Warp and Kitty, from agent managers like Conductor, Emdash and Paradev, and from tmux, what it runs on, and what it sends.
- [Download](${md(DOWNLOAD_PAGE.path)}): where the app is, what it needs, and the ${INSTALL_STEPS.length} steps from the ${DOWNLOAD_IS_DMG ? 'disk image' : 'zip'} to a running agent.
- [Latest signed build](${SITE.download}): ${DOWNLOAD_IS_DMG ? 'a disk image (.dmg)' : 'a zip'} of Wortel.app, always the newest release.

## The tour

- [${LEARN.heading}](${md(LEARN.path)}): ${SITE.name} in the order you will need it, a part at a time, each with the keys to try it: ${LEARN.parts.map((p) => lower(p.title) + beta(p)).join(', ')}.

## Docs

- [Documentation](${md('/docs')}): every page of the docs in one file. Each is below on its own.
${grouped(docs).map(({ group, docs: pages }) => pages.map((d) => `- [${d.data.title}](${md(docPath(d))})${beta(d.data)}: ${group}. ${summary(d)}`).join('\n')).join('\n')}

The command page has all ${subcommands.length} \`wortel\` subcommands (${subcommands.map((c) => `\`${c}\``).join(', ')}), and the shortcuts page all ${SHORTCUTS.length} keyboard shortcuts.

## Features in depth

${FEATURE_PAGES.map((p) => `- [${p.name}](${md(p.path)})${beta(p)}: ${p.blurb} Its parts: ${p.parts.map((part) => lower(part.title)).join(', ')}.`).join('\n')}

## Compare

- [${COMPARE.heading}](${md('/compare')}): ${SITE.name} beside ${others.slice(0, -1).join(', ')} and ${others.at(-1)}, app by app, on ${AXES.length} questions, among them: what kind of tool each is, whether it is a real terminal and native, whether the work survives the window closing, a worktree for each agent, knowing which agent is waiting, whether it touches an agent's config, diffs in the same window, whether agents can drive it, and how much there is to configure. Every answer was read off that product's own site, docs or repository, and where one is not published the cell says so.

## Changelog

- [Every release, newest first](${md('/updates')}): what each version changed and the day it shipped. Versions are the year, the ISO week and the release's number that week, so 2026.32.2 is the second release of week 32 of 2026.
- Each release also has a page of its own at ${abs('/updates/')}<version>. The changelog is an Atom feed at [${abs('/feed.xml')}](${abs('/feed.xml')}), and updates come to the app from the [Sparkle appcast](${SITE.appcast}).
- [The letter](${md('/letter')}): an email when something big ships, a few times a year. What is kept for it, and how to leave.

## About

- [${ABOUT.heading}](${md(ABOUT.path)}): why ${SITE.name} exists, the terminals it grows out of, the ${ABOUT.beliefs.rows.length} things it will not trade away (${ABOUT.beliefs.rows.map(([t]) => lower(t)).join('; ')}), and who makes it.
- [Privacy](${md('/privacy')}): what the app reports (which features are used, anonymously, on by default, with one switch to turn it off), what is never sent (anything about your work), what the update check and the website count, and what the letter keeps.
- [Terms](${md('/terms')}): free for any use, commercial included; open source under GPL-3.0-or-later, the name and icon excepted; provided as is, with no warranty; Dutch law.

## In short

- ${SITE.name} is free. There is no paid tier and no account.
- It is open source under the GNU GPL, version 3 or later. The source is at ${SITE.repo}.
- It is a native Mac app, in Swift, AppKit and SwiftUI. The terminal is not a web view; only the browser tab is one.
- It has no themes, no plugins and no config file of yours, on purpose, and Settings is a handful of rows on six pages. These were declined, not left out.
- It has splits and tabs${beta(HOME.window)}: everything beside the sidebar is made of splits, each with a row of tabs (a terminal, a browser, a file, Changes, History, Files). A description that says it has no split panes is from before they were added.
- It has no integration per agent, on purpose. Agents that report their own state (Claude Code, Codex, Pi, opencode and others) show it in the sidebar, and the \`wortel\` command on every session's \`PATH\` lets any agent, hook or script drive the app.
- The app reports which of its features are used, anonymously, unless that is switched off. Nothing about your work leaves the Mac.
`;

  return new Response(body, {
    headers: { 'Content-Type': 'text/plain; charset=utf-8' },
  });
};
