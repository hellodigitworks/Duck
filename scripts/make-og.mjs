// Renders site/images/og.png: the 1200x630 picture that shows in WhatsApp, iMessage, Slack, LinkedIn and X
// when the link is pasted. The card itself is scripts/og/card.html.
//
//   node scripts/make-og.mjs
//
// Needs Playwright and a Chromium it can find. If Playwright is a global install:
//   PLAYWRIGHT=$(npm root -g)/playwright/index.mjs node scripts/make-og.mjs
//
// Then raise the ?v= on og:image and twitter:image in site/index.html. Chat apps keep a picture by its
// address, so an unchanged number keeps showing the old one.

import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const here = path.dirname(fileURLToPath(import.meta.url));
const out = path.join(here, '..', 'site/images/og.png');
const { chromium } = await import(process.env.PLAYWRIGHT || 'playwright');

const browser = await chromium.launch();
try {
  const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 1 });
  await page.goto(pathToFileURL(path.join(here, 'og', 'card.html')).href, { waitUntil: 'load' });
  await page.evaluate(() => document.fonts.ready);
  const bad = await page.evaluate(() => {
    if (![...document.fonts].every((f) => f.status === 'loaded' || !document.querySelector('h1'))) return 'the font did not load';
    const past = [...document.querySelectorAll('h1, svg')].find((el) => { const r = el.getBoundingClientRect(); return r.left < 325 || r.right > 875; });
    return past ? 'something runs past the middle square' : '';
  });
  if (bad) throw new Error(`${bad}, so og.png is left as it was.`);
  await page.screenshot({ path: out });
  console.log('Wrote ' + out);
} finally {
  await browser.close();
}
