// What ⌘K finds, on every page of the site (components/Search.astro): every
// page, each part of the long ones, every page of the docs and each of its
// sections, every shortcut, every release and every question the homepage
// answers. Built from the modules the pages render from, so a page cannot be
// missing from search unless it is missing from these. Served at
// /search.json and fetched the first time search opens.
import { getCollection } from 'astro:content';
import { publicRelease, compareVersions } from '../content.config';
import { SITE, HOME, LEARN, FEATURE_PAGES, DOCS, FAQ, SEARCH, SHORTCUTS, INSTALL_STEPS, faqId, type LearnPart } from './site';
import { COMPARE } from './compare';
import { plain as inline } from './inline';
import { docSearch } from './docs';

/** A result: its title, the section in it, what kind of thing it is (shown
 *  over it), where it goes, the words searched besides the title, a
 *  shortcut's keys, and whether it is only in the beta. */
export type Hit = { t: string; h?: string; g: string; u: string; x: string; k?: string; b?: 1 };

/** The homepage's parts, by the anchor each is at. */
const HOME_AT: [keyof typeof HOME, string][] = [
  ['hero', 'what-is-wortel'], ['terminal', 'terminal-first'], ['agents', 'coding-agents'], ['review', 'git-and-files'],
  ['window', 'splits'], ['markup', 'mark-up'], ['glance', 'more'], ['questions', 'faq'],
];
const words = (s?: string) => inline(s ?? '');

export async function siteIndex(): Promise<Hit[]> {
  const hits: Hit[] = [];
  const beta = (b?: { beta?: true }) => (b?.beta ? { b: 1 as const } : {});
  const page = (t: string, u: string, x: string, b?: { beta?: true }) => hits.push({ t, g: 'Page', u, x: words(x), ...beta(b) });

  // The pages, by the name the nav and the footer give them.
  page('Home', '/', SITE.description);
  page(LEARN.heading, LEARN.path, `${LEARN.tone}. ${LEARN.lead}`);
  page(DOCS.heading, '/docs', `${DOCS.tone}. ${DOCS.description}`);
  for (const p of FEATURE_PAGES) page(p.name, p.path, `${p.blurb} ${p.lead}`, p);
  page('Compare', '/compare', `${COMPARE.heading}. ${COMPARE.lead}`);
  for (const [t, u, x] of SEARCH.pages) page(t, u, x);
  page('Download', '/download', INSTALL_STEPS.map(([a, b]) => `${a}. ${b}`).join(' '));
  for (const l of await getCollection('legal')) page(l.data.title, `/${l.id}`, l.data.description);

  // The homepage's parts, and what it answers.
  for (const [key, id] of HOME_AT) {
    const h = HOME[key] as { title: string; tone?: string; body?: string };
    hits.push({ t: 'Home', h: h.title, g: 'Home', u: `/#${id}`, x: words(`${h.tone ?? ''}. ${h.body ?? ''}`), ...beta(h as { beta?: true }) });
  }
  for (const f of FAQ) hits.push({ t: f.q, g: 'Question', u: `/#${faqId(f.q)}`, x: words(f.a), ...beta(f) });

  // The tour, a part at a time, and the feature pages' parts.
  for (const p of LEARN.parts) hits.push({ t: LEARN.heading, h: p.title, g: 'Tour', u: `${LEARN.path}#${p.id}`, x: words(`${p.tone}. ${p.body ?? ''}`), ...beta(p as LearnPart) });
  for (const fp of FEATURE_PAGES) for (const p of fp.parts) hits.push({ t: fp.name, h: p.title, g: fp.name, u: `${fp.path}#${p.id}`, x: words(`${p.tone ?? ''}. ${p.body ?? ''}`), ...beta(fp) });

  // The docs, and every shortcut.
  hits.push(...(await docSearch()));
  for (const s of SHORTCUTS) hits.push({ t: s.does, g: 'Shortcut', u: `/docs/shortcuts#${s.topic.toLowerCase().replace(/[^a-z]+/g, '-').replace(/^-|-$/g, '')}`, x: `${s.topic}${s.where ? `. ${s.where}` : ''}`, k: s.keys, ...(s.beta ? { b: 1 as const } : {}) });

  // Every release, newest first.
  const releases = (await getCollection('releases', publicRelease)).sort((a, b) => compareVersions(b.id, a.id));
  for (const r of releases) hits.push({ t: r.data.title, h: undefined, g: `Changelog · ${r.id}`, u: `/updates/${r.id}`, x: words(`${r.id} ${r.data.summary ?? ''} ${(r.body ?? '').replace(/[#*`>\[\]()|-]/g, ' ').slice(0, 600)}`) });
  return hits;
}
