// The voice call on /voice: its card (components/voice/Card.astro) made to
// move, and the film at the top of the page (components/films/VoiceFilm.astro).
//
// The card moves as the app's does (VoiceCallCard.swift): a turn's words come
// in one at a time as they are spoken or heard, out of a small blur; a new
// turn takes the old one's place; once a turn is longer than its three lines
// it is held to the bottom under a fade. The meter is five bars that follow
// the mic while you talk and the voice while it speaks, breathe slowly while
// it thinks, and lie flat in a quiet room.
//
// The films (components/voice/CallFilm.astro) play scripts written in
// data/site.ts (VOICE_FILM, VOICE_CASES, VOICE_READ): a chapter is a session,
// what its terminal shows when the chapter starts, and steps in order. Each
// chapter draws its whole state, so the tabs can be pressed in any order.
import { gsap } from 'gsap';
import { Sidebar, Terminal, foldable, named, pressKeys, reduced, wholeRows } from './app';
import { film, type Film } from './film';
import { VOICE_FILM, VOICE_CASES, VOICE_READ, VOICE_MODELS, type VoiceChapter, type VoiceLine, type VoiceStep } from '../data/site';

type Look = Extract<VoiceStep, { look: unknown }>['look'];
type Who = 'you' | 'voice';

// How fast words come: a voice speaks about three words a second, and
// recognition hands yours over a little faster than you would read them.
const SPOKEN = 0.24, HEARD = 0.17;

export class VoiceCard {
  el: HTMLElement;
  private box: HTMLElement;
  private turn: HTMLElement;
  private labelEl: HTMLElement;
  private bars: HTMLElement[];
  /** 0 to 1: how loud the mic or the voice is now. */
  level = 0;
  private raf = 0;
  private onScreen = false;

  constructor(el: HTMLElement) {
    this.el = el;
    this.box = el.querySelector<HTMLElement>('.vc-words')!;
    this.turn = el.querySelector<HTMLElement>('.vc-turn')!;
    this.labelEl = el.querySelector<HTMLElement>('.vc-label')!;
    this.bars = Array.from(el.querySelectorAll<HTMLElement>('.vc-meter i'));
    if (reduced()) return;
    new IntersectionObserver(([e]) => { this.onScreen = e.isIntersecting; if (this.onScreen) this.tick(); }).observe(el);
  }

  look(look: Look) { this.el.dataset.look = look; }
  label(text: string) { this.labelEl.textContent = text; }

  /** A turn, whole, at once. */
  set(who: Who, text: string) {
    this.turn.dataset.who = who;
    this.turn.textContent = text;
    this.turn.style.opacity = '';
    this.fit();
  }

  /** Clear the words, the way a turn leaves: a short fade. */
  clear(animate = true) {
    if (!animate || !this.turn.textContent) { this.set('voice', ''); return; }
    gsap.to(this.turn, { opacity: 0, duration: 0.25, ease: 'power1.out', onComplete: () => this.set('voice', '') });
  }

  /** A turn's words coming in, the first at `at` seconds into the chapter,
   *  `each` apart; `upTo` stops it short, as a voice talked over stops. The
   *  time the last word lands. */
  say(f: Film, who: Who, text: string, at: number, each = who === 'voice' ? SPOKEN : HEARD, upTo?: number) {
    const words = text.split(/(?<= )/);
    const n = upTo ?? words.length;
    f.later(() => {
      gsap.killTweensOf(this.turn);
      this.turn.style.opacity = '';
      this.turn.dataset.who = who;
      this.turn.textContent = '';
    }, at);
    for (let k = 0; k < n; k++) {
      f.later(() => {
        const w = document.createElement('span');
        w.className = 'w';
        w.textContent = words[k];
        this.turn.append(w);
        this.fit();
        // Each word is a little burst of sound on the meter.
        this.level = 0.55 + Math.random() * 0.45;
      }, at + k * each);
    }
    f.later(() => { this.level = 0; }, at + n * each);
    return at + n * each;
  }

  /** Over three lines, the turn is held to the bottom under a fade. */
  private fit() {
    const full = this.turn.offsetHeight > this.box.clientHeight + 1;
    if (full) this.box.dataset.full = ''; else delete this.box.dataset.full;
  }

  /** The meter, as VoiceMeter draws it: a shape, middle bars taller, a
   *  wobble, times the level; thinking is a slow wave; quiet is flat. */
  private tick = () => {
    if (this.raf) return;
    const SHAPE = [0.55, 0.85, 1, 0.85, 0.55];
    let shown = 0;
    const step = () => {
      this.raf = 0;
      if (!this.onScreen) return;
      const t = performance.now() / 1000, look = this.el.dataset.look;
      // Ease towards the level, as the app animates it over 0.12 s.
      shown += (this.level - shown) * 0.25;
      this.bars.forEach((bar, i) => {
        let h = 0;
        const wobble = 0.75 + 0.25 * Math.sin(t * 9 + i * 1.7);
        if (look === 'listening') h = SHAPE[i] * shown * wobble;
        else if (look === 'speaking') h = SHAPE[i] * Math.max(shown, 0.08) * wobble;
        else if (look === 'thinking') h = 0.15 + 0.25 * ((Math.sin(t * 4 - i * 0.8) + 1) / 2);
        bar.style.height = `${3 + 13 * h}px`;
      });
      this.raf = requestAnimationFrame(step);
    };
    this.raf = requestAnimationFrame(step);
  };
}

/** Every card on the page that is not in a film: its meter moves, and a
 *  turn on it is spoken or heard again each time it comes on screen. */
export function initCards() {
  document.querySelectorAll<HTMLElement>('[data-vcard]:not([data-film] [data-vcard])').forEach((el) => {
    const card = new VoiceCard(el);
    const look = el.dataset.look;
    const turn = el.querySelector<HTMLElement>('.vc-turn')!;
    const text = turn.textContent || '';
    const who = (turn.dataset.who as Who) || 'voice';
    if (reduced() || !text) return;
    // A little film of its own: the words come in, and on a card that is
    // talking or listening the meter follows them.
    let timers: number[] = [];
    const f = { later: (fn: () => void, s: number) => { timers.push(window.setTimeout(fn, s * 1000)); } } as Film;
    const play = () => {
      timers.forEach(clearTimeout); timers = [];
      card.say(f, who, text, 0.3);
      // A card that is listening hears nothing more once the words are in.
      if (look === 'muted') card.level = 0;
    };
    new IntersectionObserver(([e]) => {
      if (e.isIntersecting) play(); else { timers.forEach(clearTimeout); timers = []; card.set(who, text); }
    }, { threshold: 0.6 }).observe(el);
  });
}

const SCRIPTS: Record<string, readonly VoiceChapter[]> = { voice: VOICE_FILM.chapters, cases: VOICE_CASES, read: VOICE_READ };

/** Every call film on the page: each plays its script. */
export function initVoice() {
  for (const [key, script] of Object.entries(SCRIPTS)) {
    const v = document.querySelector<HTMLElement>(`[data-film="${key}"]`);
    if (v && !v.dataset.playing) { v.dataset.playing = ''; callFilm(v, script); }
  }
}

function callFilm(v: HTMLElement, chapters: readonly VoiceChapter[]) {
  const win = v.querySelector<HTMLElement>('.win')!;
  const card = new VoiceCard(v.querySelector<HTMLElement>('[data-vcard]')!);
  const keys = v.querySelector<HTMLElement>('[data-keys="call"]');
  const sb = new Sidebar(named(v, 'Sidebar')!);
  const term = new Terminal(named(v, 'Terminal')!);
  const title = named(v, 'Title');
  const name = card.el.querySelector<HTMLElement>('.vc-name')!;
  const rows = [...new Set(chapters.map((c) => c.session))];
  const others = ['Landing page hero', 'Marketing screenshots', 'Changelog typography', 'Pricing FAQ copy', 'Sparkle appcast cleanup'].filter((r) => !rows.includes(r));
  sb.show(['Section Sessions', ...rows, ...others].slice(0, 6));
  foldable(win, v.querySelector<HTMLTemplateElement>('template[data-tpl="lead"]')?.content);
  wholeRows(v);

  const glyph = term.prompt.firstElementChild!;
  const prompt = (text: string) => {
    while (glyph.nextSibling) glyph.nextSibling.remove();
    if (text) term.prompt.append(text);
    term.fit();
  };
  /** Lines printed while the status line is up go above it. */
  const line = (l: VoiceLine) => {
    const el = term.print(l[0], l[1], l[2]);
    const status = term.root.querySelector(':scope > [data-name="Status"]');
    if (status) status.before(el);
    const g = term.gap();
    el.after(g);
    term.fit();
  };
  const busy = (session: string, on: boolean) => sb.status(session, on ? 'working' : 'none');
  const showCard = (on: boolean, animate: boolean) => {
    if (!animate || reduced()) { gsap.set(card.el, { autoAlpha: on ? 1 : 0, scale: 1, y: 0, filter: 'blur(0px)' }); return; }
    if (on) gsap.fromTo(card.el, { autoAlpha: 0, scale: 0.97, y: -6, filter: 'blur(3px)' }, { autoAlpha: 1, scale: 1, y: 0, filter: 'blur(0px)', duration: 0.35, ease: 'power3.out', transformOrigin: '50% 0%' });
    else gsap.to(card.el, { autoAlpha: 0, scale: 0.97, duration: 0.2, ease: 'power2.out' });
  };
  const state = (look: Look, label: string) => { card.look(look); card.label(label); };

  let currentSession = '';
  const sessionOf = () => currentSession;

  /** The session's screen as a chapter opens on it. */
  const open = (c: VoiceChapter) => {
    sb.select(c.session);
    if (title) title.textContent = sb.label(c.session);
    name.textContent = c.session;
    term.idle();
    const made = term.compose(() => { c.screen.forEach((l) => { term.print(l[0], l[1], l[2]); term.gap(); }); });
    term.swap(made);
    prompt('');
    rows.forEach((r) => busy(r, false));
    if (c.working) { term.status(c.working, '12s'); busy(c.session, true); }
  };

  /** One step, now, without moving: what the chapter's last frame shows. */
  const apply = (c: VoiceChapter, s: VoiceStep, at: { who: 'you' | 'voice'; text: string }) => {
    if ('you' in s) { at.who = 'you'; at.text = s.you; state('listening', 'Listening'); }
    else if ('voice' in s) { at.who = 'voice'; at.text = s.cut ? s.voice.split(' ').slice(0, s.cut).join(' ') : s.voice; if (card.el.dataset.look !== 'incoming') state('speaking', 'Speaking'); }
    else if ('look' in s) state(s.look, s.label);
    else if ('type' in s) prompt(s.type);
    else if ('send' in s) { prompt(''); term.idle(); line(['You', s.send]); term.status(s.status ?? 'Thinking…', '2s'); busy(sessionOf(), true); }
    else if ('print' in s) { s.print.forEach(line); if (s.status) term.status(s.status, '24s'); }
    else if ('done' in s) { term.idle(); line(['Claude', s.done]); line(['Worked', s.worked]); busy(sessionOf(), false); sb.status(sessionOf(), 'done'); }
    else if ('session' in s) { currentSession = s.session; open({ ...c, session: s.session, screen: s.screen, working: undefined }); }
  };
  film(v, (f) => {
    const at = (fn: () => void, s: number) => f.later(fn, s);
    return chapters.map((c) => {
      // How long the chapter's steps take to play, which is how long it holds.
      const timeline: { s: VoiceStep; t: number }[] = [];
      let t = 0.3;
      for (const s of c.steps) {
        timeline.push({ s, t });
        if ('you' in s) t += s.you.split(' ').length * HEARD + 0.45;
        else if ('voice' in s) t += (s.cut ?? s.voice.split(' ').length) * SPOKEN + ('cut' in s && s.cut ? 0.1 : 0.4);
        else if ('wait' in s) t += s.wait;
        else if ('type' in s) t += Math.min(1.2, s.type.length * 0.012) + 0.3;
        else if ('send' in s) t += Math.min(1, s.send.length * 0.01) + 0.5;
        else if ('keys' in s) t += 0.5;
        else if ('show' in s || 'hide' in s) t += 0.6;
        else if ('print' in s || 'done' in s) t += 0.9;
        else if ('look' in s) t += 0.35;
        else t += 0.2;
      }
      return {
        hold: t + 2.2,
        enter(animate) {
          currentSession = c.session;
          open(c);
          const shownAtStart = !c.steps.some((s) => 'show' in s) || c.steps.findIndex((s) => 'show' in s) > c.steps.findIndex((s) => 'hide' in s) && c.steps.some((s) => 'hide' in s);
          showCard(shownAtStart, false);
          state('listening', 'Listening');
          card.set('voice', '');
          if (!animate) {
            // The chapter's last frame, all at once.
            const words = { who: 'voice' as 'you' | 'voice', text: '' };
            for (const s of c.steps) {
              apply(c, s, words);
              if ('session' in s) currentSession = s.session;
              if ('show' in s) showCard(true, false);
              if ('hide' in s) showCard(false, false);
            }
            if (card.el.dataset.look === 'speaking') state('listening', 'Listening');
            if (c.steps.some((s) => 'voice' in s) && card.el.dataset.look === 'listening') state('speaking', 'Speaking');
            card.set(words.who, words.text);
            return;
          }
          timeline.forEach(({ s, t }, k) => {
            const next = timeline[k + 1]?.s;
            if ('you' in s) {
              at(() => state('listening', 'Listening'), t);
              const end = card.say(f, 'you', s.you, t);
              // A turn ends a moment after you stop, and the voice thinks.
              if (next && 'voice' in next) at(() => state('thinking', 'Thinking'), end + 0.05);
            } else if ('voice' in s) {
              at(() => { if (card.el.dataset.look !== 'incoming') state('speaking', 'Speaking'); }, t);
              const end = card.say(f, 'voice', s.voice, t, SPOKEN, s.cut);
              if (!s.cut && (!next || 'you' in next || 'wait' in next || 'print' in next || 'done' in next)) at(() => { if (card.el.dataset.look === 'speaking') state('listening', 'Listening'); }, end + 0.35);
            } else if ('keys' in s) {
              if (keys) at(() => pressKeys(gsap.timeline(), keys, 0, 0.8), t);
            } else if ('show' in s) {
              at(() => showCard(true, true), t);
            } else if ('hide' in s) {
              at(() => showCard(false, true), t);
            } else if ('type' in s) {
              const chars = Array.from(s.type);
              const each = Math.min(1.2, s.type.length * 0.012) / chars.length;
              chars.forEach((_, i) => at(() => prompt(chars.slice(0, i + 1).join('')), t + i * each));
            } else if ('send' in s) {
              const chars = Array.from(s.send);
              const each = Math.min(1, s.send.length * 0.01) / chars.length;
              chars.forEach((_, i) => at(() => prompt(chars.slice(0, i + 1).join('')), t + i * each));
              at(() => apply(c, s, { who: 'voice', text: '' }), t + chars.length * each + 0.2);
            } else if ('session' in s) {
              at(() => { currentSession = s.session; apply(c, s, { who: 'voice', text: '' }); card.set('voice', ''); }, t);
            } else if (!('wait' in s)) {
              at(() => apply(c, s, { who: 'voice', text: '' }), t);
            }
          });
        },
      };
    });
  }, 0);
}

/** The models drawing (components/voice/Models.astro): one turn through it,
 *  over and over while it is on screen. */
export function initModels(root: HTMLElement) {
  const M = VOICE_MODELS;
  const now = (id: string) => root.querySelector<HTMLElement>(`[data-node="${id}"] [data-now]`)!;
  const node = (id: string) => root.querySelector<HTMLElement>(`[data-node="${id}"]`)!;
  const packet = (id: string) => root.querySelector<HTMLElement>(`.packet[data-on="${id}"]`);
  const ids = M.nodes.map((n) => n.id);
  // Its last frame, for reduced motion and before it plays.
  const still = () => {
    now('hear').textContent = M.sample.heard;
    now('turn').textContent = M.sample.sure;
    now('think').textContent = `${M.sample.reply} ${M.sample.tool}`;
    now('speak').textContent = M.sample.reply;
  };
  still();
  if (reduced()) return;
  let timers: number[] = [];
  const later = (fn: () => void, s: number) => { timers.push(window.setTimeout(fn, s * 1000)); };
  const stop = () => { timers.forEach(clearTimeout); timers = []; };
  const on = (id: string) => ids.forEach((k) => { if (k === id) node(k).dataset.on = ''; else delete node(k).dataset.on; });
  const go = (id: string) => { const p = packet(id); if (!p) return; delete p.dataset.go; void p.offsetWidth; p.dataset.go = ''; };
  const words = (el: HTMLElement, text: string, at: number, each: number) => {
    const all = text.split(/(?<= )/);
    later(() => { el.textContent = ''; }, at);
    all.forEach((w, k) => later(() => { const s = document.createElement('span'); s.className = 'w'; s.textContent = w; el.append(s); }, at + k * each));
    return at + all.length * each;
  };
  const play = () => {
    stop();
    ids.forEach((k) => { now(k).textContent = M.sample.idle; });
    on('hear');
    // Your words, written down as you say them; turn taking listens along.
    const heard = words(now('hear'), M.sample.heard, 0.2, HEARD);
    later(() => { go('turn'); now('turn').textContent = M.sample.unsure; }, 0.9);
    later(() => on('turn'), heard);
    later(() => { now('turn').textContent = M.sample.sure; }, heard + 0.5);
    // Claude starts as you pause, and hands the work on after its sentence.
    later(() => { go('think'); on('think'); }, heard + 0.7);
    const thought = words(now('think'), M.sample.reply, heard + 1.1, 0.12);
    later(() => { now('think').append(Object.assign(document.createElement('span'), { className: 'w', textContent: ` ${M.sample.tool}` })); }, thought + 0.4);
    // The voice speaks it as the first sentence is whole.
    later(() => { go('speak'); on('speak'); }, heard + 1.6);
    const spoken = words(now('speak'), M.sample.reply, heard + 2, SPOKEN);
    later(() => on(''), spoken + 0.6);
    later(play, spoken + 3);
  };
  new IntersectionObserver(([e]) => { if (e.isIntersecting) play(); else { stop(); still(); } }, { threshold: 0.4 }).observe(root);
}
