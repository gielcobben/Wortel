// A film with chapters.
//
// A stage (components/Stage.astro) has a bar: chapter tabs and play/pause. A scene hands film() one function per chapter that puts
// the window in that chapter's state. Chapters play by themselves while the
// stage is on screen, each for its `hold`. Pressing a tab, the arrow keys on
// the row, or anything in the window itself goes there and pauses, so the
// reader is never fought for control; play resumes from where they are.
// Reduced motion: paused from the start, on the scene's most telling chapter.
import { reduced } from './app';

export interface Scene {
  /** Put the window in this chapter's state. `animate` is false on first paint. */
  enter(animate: boolean): void;
  /** Seconds this chapter holds while playing by itself. */
  hold: number;
}

export interface Film {
  /** Run something later in this chapter; dropped if the chapter changes first. */
  later(fn: () => void, seconds: number): void;
  go(i: number, byHand?: boolean): void;
  /** The reader did something in the window: stop playing. */
  pause(): void;
  /** The window is in a state no chapter describes: no tab is the current one. */
  own(): void;
  /** Mark a chapter as the one on screen without entering it. */
  mark(i: number): void;
  readonly current: number;
  readonly playing: boolean;
}

export function film(root: HTMLElement, make: (f: Film) => Scene[], still = 0): Film {
  const tabs = Array.from(root.querySelectorAll<HTMLButtonElement>('[data-chapter]'));
  const row = root.querySelector<HTMLElement>('.chapters .strip');
  const thumb = root.querySelector<HTMLElement>('.thumb');
  const play = root.querySelector<HTMLButtonElement>('[data-play]');
  let current = -1, auto = !reduced(), onScreen = false, seen = false;
  let advance = 0;
  const pending = new Set<number>();

  const setAuto = (on: boolean) => {
    auto = on;
    if (!on) { clearTimeout(advance); root.classList.remove('auto'); }
    play?.setAttribute('aria-pressed', String(!on));
    play?.setAttribute('aria-label', on ? 'Pause' : 'Play');
  };

  // The thumb sits under the current tab.
  const place = () => {
    const t = tabs[current];
    if (!row || !t || root.classList.contains('own')) return;
    row.style.setProperty('--tx', `${t.offsetLeft}px`);
    row.style.setProperty('--tw', `${t.offsetWidth}px`);
  };
  const select = (i: number) => {
    current = i;
    root.classList.remove('own');
    tabs.forEach((t, k) => { t.setAttribute('aria-selected', String(k === i)); t.tabIndex = k === i ? 0 : -1; });
    place();
  };

  const f: Film = {
    get current() { return current; },
    get playing() { return auto; },
    later(fn, seconds) {
      const id = window.setTimeout(() => { pending.delete(id); fn(); }, seconds * 1000);
      pending.add(id);
    },
    pause() { setAuto(false); },
    own() {
      setAuto(false);
      root.classList.add('own');
      tabs.forEach((t) => t.setAttribute('aria-selected', 'false'));
    },
    mark(i) { select(i); },
    go(i, byHand = false) {
      if (byHand) setAuto(false);
      clearTimeout(advance);
      pending.forEach(clearTimeout); pending.clear();
      const first = current < 0;
      select((i + scenes.length) % scenes.length);
      root.style.setProperty('--hold', `${scenes[current].hold}s`);
      scenes[current].enter(!first);
      follow(!first);
      schedule();
    },
  };
  const scenes = make(f);

  // Where the tabs are wider than their pill, the current one is kept in
  // the middle of it, and the words fade at a side that has more (site.css).
  function follow(animate: boolean) {
    if (!row || row.scrollWidth <= row.clientWidth + 1) return;
    const t = tabs[current];
    row.scrollTo({ left: t.offsetLeft - (row.clientWidth - t.offsetWidth) / 2, behavior: animate && !reduced() ? 'smooth' : 'auto' });
  }
  function fade() {
    if (!row) return;
    const more = row.scrollWidth - row.clientWidth;
    row.style.setProperty('--fl', more > 1 && row.scrollLeft > 1 ? '24px' : '0px');
    row.style.setProperty('--fr', more > 1 && row.scrollLeft < more - 1 ? '24px' : '0px');
  }
  row?.addEventListener('scroll', fade, { passive: true });

  function schedule() {
    clearTimeout(advance);
    root.classList.remove('auto');
    if (!auto || !onScreen) return;
    // Restart the thumb's fill from zero.
    void root.offsetWidth; root.classList.add('auto');
    advance = window.setTimeout(() => f.go(current + 1), scenes[current].hold * 1000);
  }

  tabs.forEach((t, i) => {
    t.addEventListener('click', () => f.go(i, true));
    t.addEventListener('keydown', (e) => {
      const d = e.key === 'ArrowRight' ? 1 : e.key === 'ArrowLeft' ? -1 : 0;
      if (!d) return;
      e.preventDefault();
      f.go(current + d, true);
      tabs[current].focus();
    });
  });
  play?.addEventListener('click', () => {
    if (auto) { setAuto(false); return; }
    setAuto(true);
    // From an arrangement of the reader's own, pick the film back up at the start.
    if (root.classList.contains('own')) f.go(0); else schedule();
  });

  if (reduced()) setAuto(false);
  f.go(reduced() ? still : 0);
  // The first placement has nothing to slide from.
  requestAnimationFrame(() => { place(); requestAnimationFrame(() => thumb?.classList.remove('still')); });
  const settle = () => { place(); follow(false); fade(); };
  window.addEventListener('resize', settle);
  document.fonts?.ready.then(settle);
  requestAnimationFrame(fade);

  new IntersectionObserver(([e]) => {
    onScreen = e.isIntersecting;
    // The first chapter was drawn finished, before anyone saw it: the first
    // time the stage is on screen, play it out (a test run streams, an agent
    // works) instead of moving on from its last frame.
    if (onScreen && !seen && auto) { seen = true; f.go(current); return; }
    if (onScreen) schedule(); else { clearTimeout(advance); root.classList.remove('auto'); }
  }, { threshold: 0.45 }).observe(root);
  return f;
}
