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
// The film: you ask, the voice answers and types the request into Claude
// Code, you talk over it and mute it while the agent works, and when you are
// back it tells you the agent is done. Each chapter draws its whole state, so
// the tabs can be pressed in any order.
import { gsap } from 'gsap';
import { Sidebar, Terminal, foldable, named, pressKeys, reduced, sessionScreen, wholeRows } from './app';
import { film, type Film } from './film';
import { VOICE_FILM as V } from '../data/site';

type Look = 'listening' | 'speaking' | 'thinking' | 'muted' | 'sleeping' | 'incoming' | 'sending';
type Who = 'you' | 'voice';

// How fast words come: a voice speaks about two and a half words a second,
// and recognition hands yours over at about the same pace.
const SPOKEN = 0.34, HEARD = 0.26;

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

export function initVoice() {
  const v = document.querySelector<HTMLElement>('[data-film="voice"]');
  if (!v) return;
  const win = v.querySelector<HTMLElement>('.win')!;
  const card = new VoiceCard(v.querySelector<HTMLElement>('[data-vcard]')!);
  const keys = v.querySelector<HTMLElement>('[data-keys="call"]')!;
  const sb = new Sidebar(named(v, 'Sidebar')!);
  const term = new Terminal(named(v, 'Terminal')!);
  const title = named(v, 'Title');
  const HERO = V.session;
  sb.show(['Section Sessions', 'Quicker panes', HERO, 'Marketing screenshots', 'Changelog typography']);
  sb.select(HERO);
  if (title) title.textContent = sb.label(HERO);
  foldable(win, v.querySelector<HTMLTemplateElement>('template[data-tpl="lead"]')?.content);
  wholeRows(v);

  // The session as the call finds it: its last exchange, then the prompt.
  const home = sessionScreen(term, HERO);
  const glyph = term.prompt.firstElementChild!;
  const prompt = (text: string) => {
    while (glyph.nextSibling) glyph.nextSibling.remove();
    if (text) term.prompt.append(text);
    term.fit();
  };
  let working = false;
  const busy = (on: boolean) => { if (working !== on) sb.status(HERO, on ? 'working' : 'none'); working = on; };
  /** Lines printed while the status line is up go above it. */
  const above = (el: HTMLElement) => {
    const status = term.root.querySelector(':scope > [data-name="Status"]');
    if (status) status.before(el);
    term.fit();
    return el;
  };
  const FILE = 'web/src/components/home/Hero.astro';
  // What the agent does with the request, a step at a time.
  const sent = () => { term.idle(); term.swap(home); prompt(''); term.print('You', V.send.typed); term.gap(); term.status('Thinking…', '2s'); busy(true); };
  const read = () => { above(term.print('Tool', `(${FILE})`, 'Read')); above(term.print('Result', 'Read 65 lines')); above(term.gap()); term.status('Editing…', '14s'); };
  const edit = () => { above(term.print('Tool', `(${FILE})`, 'Update')); above(term.print('Result', 'Updated with 2 additions and 2 removals')); above(term.gap()); term.status('Checking…', '38s'); };
  const done = () => { term.idle(); term.print('Claude', V.back.claude); term.gap(); term.print('Worked', V.back.worked); busy(false); };

  const shown = (on: boolean, animate: boolean) => {
    if (!animate || reduced()) { gsap.set(card.el, { autoAlpha: on ? 1 : 0, scale: 1, y: 0, filter: 'blur(0px)' }); return; }
    if (on) gsap.fromTo(card.el, { autoAlpha: 0, scale: 0.97, y: -6, filter: 'blur(3px)' }, { autoAlpha: 1, scale: 1, y: 0, filter: 'blur(0px)', duration: 0.4, ease: 'power3.out', transformOrigin: '50% 0%' });
    else gsap.to(card.el, { autoAlpha: 0, scale: 0.97, duration: 0.22, ease: 'power2.out' });
  };
  const state = (look: Look, label: string) => { card.look(look); card.label(label); };

  film(v, (f) => {
    const at = (fn: () => void, s: number) => f.later(fn, s);
    return [
      // Ask: ⌃⌘T, the card comes up listening, you say what you want, and
      // the voice answers.
      {
        hold: 12,
        enter(animate) {
          term.idle(); term.swap(home); prompt(''); busy(false);
          if (!animate) { shown(true, false); state('speaking', 'Speaking'); card.set('voice', V.ask.voice); return; }
          shown(false, false); card.set('you', ''); state('listening', 'Starting…');
          at(() => pressKeys(gsap.timeline(), keys, 0, 1.1), 0.2);
          at(() => shown(true, true), 0.7);
          at(() => state('listening', 'Listening'), 1.3);
          const heard = card.say(f, 'you', V.ask.you, 1.8);
          at(() => state('thinking', 'Thinking'), heard + 1);
          at(() => state('speaking', 'Speaking'), heard + 1.6);
          const said = card.say(f, 'voice', V.ask.voice, heard + 1.6);
          at(() => state('listening', 'Listening'), said + 0.6);
        },
      },
      // Hand over: the voice types the request into the session and presses
      // Return, and says so; the agent gets to work.
      {
        hold: 10,
        enter(animate) {
          shown(true, false);
          if (!animate) { sent(); read(); state('listening', 'Listening'); card.set('voice', V.send.voice); return; }
          term.idle(); term.swap(home); busy(false);
          card.set('voice', V.ask.voice);
          state('sending', 'Sending to Claude Code');
          const chars = Array.from(V.send.typed);
          chars.forEach((_, k) => at(() => prompt(chars.slice(0, k + 1).join('')), 0.4 + k * 0.014));
          const typed = 0.4 + chars.length * 0.014;
          at(sent, typed + 0.4);
          at(() => state('speaking', 'Speaking'), typed + 0.9);
          const said = card.say(f, 'voice', V.send.voice, typed + 0.9);
          at(read, said + 0.4);
          at(() => state('listening', 'Listening'), said + 0.6);
        },
      },
      // Talk over it: the voice goes on about what is next, you talk over
      // it, it stops, and "hold on" mutes the call while the agent finishes.
      {
        hold: 11,
        enter(animate) {
          shown(true, false);
          sent(); read();
          if (!animate) { edit(); done(); state('muted', 'Muted. Say “Hey Claude” to unmute'); card.set('you', V.over.you); return; }
          state('speaking', 'Speaking');
          const words = V.over.voice.split(' ').length;
          const cut = Math.min(words, 15);
          card.say(f, 'voice', V.over.voice, 0.3, SPOKEN, cut);
          at(edit, 2.4);
          // Talked over: it quietens, then stops; your words take its place.
          const over = 0.3 + (cut - 1) * SPOKEN + 0.2;
          at(() => state('listening', 'Listening'), over + 0.5);
          const heard = card.say(f, 'you', V.over.you, over + 0.3);
          at(() => state('muted', 'Muted. Say “Hey Claude” to unmute'), heard + 0.8);
          // While you are away the agent finishes. The news waits for you.
          at(done, heard + 2.2);
        },
      },
      // Hear back: "Hey Claude" unmutes, and the news it held is the first
      // thing it says.
      {
        hold: 10,
        enter(animate) {
          shown(true, false);
          sent(); read(); edit(); done();
          if (!animate) { state('speaking', 'Speaking'); card.set('voice', V.back.voice); return; }
          state('muted', 'Muted. Say “Hey Claude” to unmute');
          card.set('you', '');
          at(() => state('listening', 'Listening'), 0.8);
          const heard = card.say(f, 'you', V.back.you, 0.8);
          at(() => state('speaking', 'Speaking'), heard + 0.7);
          const said = card.say(f, 'voice', V.back.voice, heard + 0.7);
          at(() => state('listening', 'Listening'), said + 0.6);
        },
      },
    ];
  }, 1);
}
