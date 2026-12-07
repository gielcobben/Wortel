// @ts-check
import { defineConfig } from 'astro/config';
import tailwindcss from '@tailwindcss/vite';

// The site is fully static: Astro builds to ./dist, which the Cloudflare Worker
// in wrangler.jsonc serves as static assets at wortel.sh.
//
// Tailwind is here for one reason: the app window on the page is generated
// from the Opmaak canvas (src/app/gen/*.astro), whose markup is Tailwind. The
// site's own styles are plain CSS in src/styles/site.css and per-component
// <style> blocks.
// The docs' Markdown (src/content/docs) in the site's own marks, as the copy
// in data/site.ts is (data/inline.ts):
//   `⇧⌘M`        a key or a chord in backticks is drawn as a key cap;
//   … (beta)     a sentence, a list item or a cell that ends so carries the
//                Beta label instead, which comes off with the beta.
// Only the docs: a release note's HTML is also the update dialog's.
const CHORD = /^(?:[⌘⌥⇧⌃]+(?:Tab|Return|Esc|[^\s⌘⌥⇧⌃]+)|Return|Esc|Tab)$/u;
const BETA = /\s*\(beta\)\s*$/;
function rehypeDocs() {
  /** @param {any} n @returns {string} */
  const text = (n) => (n.type === 'text' ? n.value : (n.children ?? []).map(text).join(''));
  /** @param {string} tagName @param {string[]} className @param {any[]} children */
  const el = (tagName, className, children) => ({ type: 'element', tagName, properties: { className }, children });
  /** @param {string} k */
  const caps = (k) => {
    const m = /** @type {RegExpMatchArray} */ (k.match(/^([⌘⌥⇧⌃]*)(.+)$/u));
    const key = m[2] === 'Return' ? '↩' : m[2] === 'Tab' ? '⇥' : m[2];
    return [...Array.from(m[1]), key].map((g) => el('kbd', g.length > 1 ? ['word'] : [], [{ type: 'text', value: g }]));
  };
  /** @param {any} node @param {any} parent */
  const walk = (node, parent) => {
    // In a sentence a chord is one cap, as the site writes one; in a table,
    // where keys are the point, a cap a glyph.
    if (node.type === 'element' && node.tagName === 'code' && parent?.tagName !== 'pre' && CHORD.test(text(node))) {
      Object.assign(node, parent?.tagName === 'td' ? el('span', ['chord'], caps(text(node))) : el('kbd', [], [{ type: 'text', value: text(node).replace(/Return$/, '↩') }]));
      return;
    }
    if (node.type === 'element' && ['p', 'li', 'td'].includes(node.tagName)) {
      const last = node.children[node.children.length - 1];
      if (last?.type === 'text' && BETA.test(last.value)) {
        last.value = last.value.replace(BETA, '');
        node.children.push({ type: 'text', value: ' ' }, el('span', ['beta'], [{ type: 'text', value: 'Beta' }]));
      }
    }
    for (const c of node.children ?? []) walk(c, node);
  };
  /** @param {any} tree @param {any} file */
  return (tree, file) => {
    const path = String(file.path ?? file.history?.[0] ?? '');
    if (path.includes('/content/docs/')) walk(tree, null);
  };
}

// A link to GitHub opens in a tab of its own, wherever it is written: the
// site's own links to it do (Nav, Footer, the docs' Edit on GitHub), and
// scripts/check.sh fails on a built page with one that does not.
function rehypeGitHub() {
  /** @param {any} node */
  const walk = (node) => {
    if (node.type === 'element' && node.tagName === 'a' && /^https:\/\/(www\.)?github\.com\b/.test(String(node.properties?.href ?? ''))) {
      node.properties.target = '_blank';
      node.properties.rel = ['noopener'];
    }
    for (const c of node.children ?? []) walk(c);
  };
  /** @param {any} tree */
  return (tree) => walk(tree);
}

export default defineConfig({
  markdown: { rehypePlugins: [rehypeDocs, rehypeGitHub] },
  site: 'https://wortel.sh',
  output: 'static',
  server: { port: 4340 },
  devToolbar: { enabled: false },
  vite: { plugins: [tailwindcss()] },
});
