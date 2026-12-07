// The landing: the copy settles, the window comes up, and then a small job
// happens in it from the first keystroke: you type what you want, the agent
// reads, edits and builds, and the Changes pane fills in as files change.
//
// Built the way the product films are: one GSAP timeline, every beat at a named
// time, so the whole sequence can be retimed in one place. ?t=<seconds> seeks
// it and holds (for screenshots); reduced motion skips straight to the end.
import { gsap } from 'gsap';
import { Terminal, fitTerminal, foldable, named, reduced, showSidebar, wholeRows } from './app';

const q = (root: ParentNode, sel: string) => Array.from(root.querySelectorAll<HTMLElement>(sel));

export function playHero() {
  const hero = document.querySelector<HTMLElement>('[data-hero]');
  if (!hero) return;
  const win = hero.querySelector<HTMLElement>('[data-win]')!;
  const term = named(win, 'Terminal')!;
  const changes = named(win, 'Change list');

  // ---- the cast -------------------------------------------------------------
  const lines = Array.from(term.children) as HTMLElement[];
  const firstRule = lines.findIndex((l) => l.dataset.name === 'Rule');
  const youAt = lines.findIndex((l) => l.dataset.name === 'You');
  const you = lines[youAt];
  const body = lines.slice(youAt + 1, firstRule);
  const prompt = named(term, 'Prompt')!;
  const ask = (you.textContent || '').replace(/^❯/, '');

  // A new session: Claude Code's header at the top, the prompt box pinned to
  // the bottom (styles/app.css), and the suggestion it shows before you type.
  const t = new Terminal(term);
  prompt.classList.remove('h-[19px]');
  prompt.classList.add('min-h-[19px]', 'whitespace-pre-wrap', 'pl-[17px]', 'pr-1', '[overflow-wrap:anywhere]');
  const typed = document.createElement('span');
  const caret = document.createElement('span');
  caret.style.cssText = 'display:inline-block;width:8.5px;height:17px;vertical-align:-3px;background:var(--primary)';
  const hint = document.createElement('span');
  hint.className = 'text-[#666666] dark:text-[#999999]';
  hint.textContent = 'Try "edit <filepath> to..."';
  prompt.append(typed, caret, hint);
  // Before you type, it suggests a start; while the agent works the box is
  // empty; when the turn ends it suggests a next step, as Claude Code does.
  const type = (text: string, suggest = '') => {
    typed.textContent = text;
    hint.textContent = suggest;
    hint.hidden = text.length > 0 || !suggest;
  };
  const FIRST = 'Try "edit <filepath> to..."', NEXT = 'commit this';

  // The line Claude's own turn ends with stays hidden until the turn ends.
  const worked = body.find((l) => l.dataset.name === 'Worked');

  const rows = changes ? q(changes, '[data-name$=".swift"], [data-name$=".md"]') : [];
  const header = changes?.querySelector('span');
  const diff = named(win, 'Diff');
  // The first window a visitor sees: four sessions, one of them at work.
  showSidebar(named(win, 'Sessions')!, ['Section Sessions', 'Quicker panes', 'Marketing screenshots', 'Changelog typography', 'Pricing FAQ copy']);
  const sidebarDots = q(win, '[data-name="Working"] > div');

  const live = () => tl.isActive() && !frozen;
  const show = (el?: Element | null) => {
    if (!el) return;
    el.removeAttribute('hidden');
    if (live()) gsap.fromTo(el, { opacity: 0 }, { opacity: 1, duration: 0.22, ease: 'power1.out', clearProps: 'opacity' });
  };
  const hide = (el?: Element | null) => el?.setAttribute('hidden', '');
  // Only whole rows: as lines arrive, the oldest leave the top a row at a time.
  const fit = () => fitTerminal(term);

  // Which change row a tool line brings in.
  const rowFor = (line: HTMLElement) => {
    const t = line.textContent || '';
    if (!/Update\(|Write\(/.test(t)) return null;
    return rows.find((r) => t.includes(r.dataset.name!)) || null;
  };

  // ---- the timeline ---------------------------------------------------------
  let frozen = false;
  const tl = gsap.timeline({ paused: true, defaults: { ease: 'expo.out' } });
  // In reading order: the claim a line at a time, then the rest of the copy;
  // then the lake opens and the window rises; and only once it has settled
  // does anything happen in it, so the eye is already there.
  const at = { copy: 0.15, stage: 1.0, type: 3.0 };

  tl.fromTo(q(hero, '[data-fade]'), { opacity: 0, y: 20, filter: 'blur(8px)' }, { opacity: 1, y: 0, filter: 'blur(0px)', duration: 1.3, stagger: 0.14, clearProps: 'filter' }, at.copy);
  // The stage, its photo and the window come in as every stage does (site.css,
  // Reveal), only at this moment rather than on scroll.
  const stage = hero.querySelector<HTMLElement>('.stage');
  const open = () => stage?.classList.add('in');
  tl.call(open, [], at.stage);

  // Time 0: an idle session. Seeking backwards restores it.
  tl.call(() => {
    hide(you); body.forEach(hide); t.idle(); rows.forEach(hide);
    type('', FIRST);
    if (header) header.textContent = 'Changes (0)';
    if (diff) diff.style.opacity = '0';
    fit();
  }, [], 0);

  // You type.
  const per = 0.019;
  for (let i = 1; i <= ask.length; i++) tl.call(() => type(ask.slice(0, i), FIRST), [], at.type + i * per);
  let beat = at.type + ask.length * per + 0.5;
  // Return: it becomes your message, and the agent starts.
  tl.call(() => { type(''); show(you); t.status('Shaving the open and close curves…', 'thinking'); fit(); }, [], beat);

  let count = 0;
  for (const line of body) {
    if (line.dataset.name === 'Worked') continue;
    const name = line.dataset.name;
    beat += !name ? 0 : name === 'Result' ? 0.32 : name === 'Claude' ? 0.9 : 0.55;
    const row = name === 'Tool' ? rowFor(line) : null;
    tl.call(() => {
      show(line); fit();
      if (!row) return;
      show(row);
      count = rows.filter((r) => !r.hasAttribute('hidden')).length;
      if (header) header.textContent = `Changes (${count})`;
      if (diff && row === rows[0]) gsap.to(diff, { opacity: 1, duration: 0.5 });
    }, [], beat);
  }
  beat += 0.6;
  tl.call(() => { t.idle(); show(worked); type('', NEXT); fit(); }, [], beat);

  // The other sessions keep working in the sidebar: three dots, in turn.
  if (sidebarDots.length && !reduced()) {
    gsap.to(sidebarDots, { opacity: 0.25, duration: 0.5, ease: 'sine.inOut', stagger: { each: 0.18, repeat: -1, yoyo: true } });
  }

  tabs(hero, win, term);
  foldable(win, hero.querySelector<HTMLTemplateElement>('template[data-tpl="lead"]')?.content);
  wholeRows(win);

  // ---- play, or hold a frame ------------------------------------------------
  const params = new URLSearchParams(location.search);
  if (params.has('t')) { frozen = true; tl.seek(Number(params.get('t')), false); open(); fit(); return; }
  if (reduced()) { frozen = true; tl.progress(1); open(); fit(); return; }
  tl.play();
}

// ---- the tabs ---------------------------------------------------------------
// What people choose Wortel for, a click apart in the row of tabs beside the
// sidebar, as the app has them: the agent at work, the plan it works from
// rendered as a preview, and the page it is changing, in a browser tab. The
// film plays on in the agent's tab whichever is in front.
// A tab in front, as the canvas draws one; the others are drawn behind.
const FRONT = ['border-[0.5px]', 'border-input', 'bg-sidebar-accent', 'shadow-[0_1px_1.5px_rgb(0_0_0/0.06)]'];

function tabs(hero: HTMLElement, win: HTMLElement, term: HTMLElement) {
  const tpl = (k: string) => hero.querySelector<HTMLTemplateElement>(`template[data-tpl="hero-${k}"]`)?.content;
  const main = named(win, 'Terminal pane'), planT = tpl('plan'), webT = tpl('web');
  if (!main || !planT || !webT) return;
  const agent = named(main, 'Session tab')!, plan = named(main, 'plan.md tab')!;

  // The canvas draws the page's tab after the plan; the browser pane's own
  // tab stands in if it ever does not.
  const web = named(webT, 'Browser page')!;
  const address = named(web, 'Address')?.querySelector('span');
  if (address) address.textContent = 'localhost:4321';
  let webTab = named(main, 'Wortel: a native macOS terminal tab');
  if (!webTab) { webTab = named(webT, 'Wortel: a native macOS terminal tab')!; plan.after(webTab); }
  term.after(named(planT, 'File page')!, web);

  group([[agent, term], [plan, named(main, 'File page')!], [webTab, web]], named(planT, 'Close')!);
}

/** One row's tabs and what each shows: a click brings one to the front. */
function group(panes: [tab: HTMLElement, pane: HTMLElement][], close: HTMLElement) {
  // A line between two tabs, while neither is in front. One tab wide less
  // its margins, it takes no room, so it comes and goes without moving a tab.
  const row = panes[0][0].parentElement!;
  const line = row.querySelector<HTMLElement>(':scope > [data-name="Tab divider"]');
  row.querySelectorAll(':scope > [data-name="Tab divider"]').forEach((d) => d.remove());
  const lines = line ? panes.slice(1).map(([tab]) => { const d = line.cloneNode(true) as HTMLElement; tab.before(d); return d; }) : [];
  const glyph = (t: HTMLElement) => t.firstElementChild?.firstElementChild as HTMLElement | null;
  const title = (t: HTMLElement) => t.querySelector<HTMLElement>(':scope > span');
  const select = (to: HTMLElement) => {
    panes.forEach(([tab, pane], i) => {
      const on = tab === to;
      pane.style.display = on ? '' : 'none';
      for (const c of FRONT) tab.classList.toggle(c, on);
      glyph(tab)?.classList.toggle('bg-sidebar-foreground', on);
      glyph(tab)?.classList.toggle('bg-sidebar-accent-foreground', !on);
      title(tab)?.classList.toggle('text-sidebar-foreground', on);
      title(tab)?.classList.toggle('text-sidebar-accent-foreground', !on);
      // A file's or a page's tab shows its close button while it is in
      // front; a session's has none.
      const slot = tab.querySelector<HTMLElement>(':scope > .ml-1');
      if (!slot || i === 0) return;
      const empty = document.createElement('div');
      empty.className = 'size-5';
      slot.replaceChildren(on ? close.cloneNode(true) : empty);
    });
    lines.forEach((d, i) => { d.style.display = panes[i][0] === to || panes[i + 1][0] === to ? 'none' : ''; });
  };
  // Only while every tab is in sight: where the row scrolls (a phone has
  // room for the tab in front alone), a tab put in front would leave the
  // others out of reach.
  const all = () => row.dataset.over === undefined;
  for (const [tab] of panes) {
    tab.addEventListener('pointerenter', () => { tab.style.cursor = all() ? 'pointer' : ''; });
    tab.addEventListener('click', () => { if (all()) select(tab); });
  }
  select(panes[0][0]);
}
