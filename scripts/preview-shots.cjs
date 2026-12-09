// Screenshots of a preview link: phone 1080x1920 and desktop 1440 wide.
// Usage: node scripts/preview-shots.cjs <preview-link> [outdir]
// Writes <outdir>/phone.png and <outdir>/desktop.png (outdir defaults to preview-shots).
// Cloud sessions already carry Chromium and Playwright, so nothing is installed.
// A fresh preview can take a minute to appear, so it retries for up to 3 minutes.
const fs = require('fs');
const path = require('path');
const { chromium } = require('playwright');

const url = process.argv[2];
const out = process.argv[3] || 'preview-shots';
if (!url) {
  console.error('Usage: node scripts/preview-shots.cjs <preview-link> [outdir]');
  process.exit(1);
}

// Phone is 360x640 CSS pixels at 3x, so the image is 1080x1920 and the page lays out as a phone.
const shots = [
  { name: 'phone', viewport: { width: 360, height: 640 }, deviceScaleFactor: 3, isMobile: true, hasTouch: true },
  { name: 'desktop', viewport: { width: 1440, height: 900 }, deviceScaleFactor: 1 },
];

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

(async () => {
  fs.mkdirSync(out, { recursive: true });
  const browser = await chromium.launch();
  let failed = false;
  for (const s of shots) {
    const ctx = await browser.newContext({
      viewport: s.viewport,
      deviceScaleFactor: s.deviceScaleFactor,
      isMobile: !!s.isMobile,
      hasTouch: !!s.hasTouch,
    });
    const page = await ctx.newPage();
    let status = 0;
    let lastError = '';
    for (let attempt = 1; attempt <= 18; attempt++) {
      try {
        const res = await page.goto(url, { waitUntil: 'load', timeout: 30000 });
        status = res ? res.status() : 0;
        if (status && status < 400) break;
      } catch (e) {
        status = 0;
        lastError = String(e.message || e).split('\n')[0];
      }
      await sleep(10000);
    }
    if (!status || status >= 400) {
      console.error(`${s.name}: ${url} never answered (last status ${status}${lastError ? ', ' + lastError : ''}). If it says ERR_TUNNEL_CONNECTION_FAILED or ERR_PROXY, the session's network blocks pages.dev: tell Swayam.`);
      failed = true;
    } else {
      await page.waitForLoadState('networkidle', { timeout: 10000 }).catch(() => {});
      await sleep(500);
      const file = path.join(out, `${s.name}.png`);
      await page.screenshot({ path: file });
      console.log(file);
    }
    await ctx.close();
  }
  await browser.close();
  process.exit(failed ? 1 : 0);
})();
