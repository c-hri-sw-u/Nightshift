// Makes the picture that X and others show for a link to the site: node share.mjs <the site's address> [out.jpg].
// Needs Google Chrome, and playwright-core (or its path in PLAYWRIGHT). Takes about half a minute: it waits for the second song.
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
const { chromium } = createRequire(import.meta.url)(process.env.PLAYWRIGHT || 'playwright-core');
const site = process.argv[2] || 'http://127.0.0.1:8787/', out = process.argv[3] || fileURLToPath(new URL('../img/share-0.4.1.jpg', import.meta.url));
const browser = await chromium.launch({ channel: 'chrome', args: ['--mute-audio', '--autoplay-policy=no-user-gesture-required'] });
try {
  // The decks in the middle of a mix, with nothing else on the screen
  let p = await browser.newPage({ viewport: { width: 1180, height: 820 }, deviceScaleFactor: 3 });
  await p.goto(site);
  await p.click('#start'); await p.waitForTimeout(1500);
  await p.click('#skip'); await p.waitForTimeout(1500);
  await p.waitForFunction(() => decks[1].has, null, { timeout: 90000 });
  await p.evaluate(() => { press.sync(decks[1]); press.play(decks[1]); });
  await p.waitForTimeout(4000);
  await p.mouse.move(590, 2);
  await p.addStyleTag({ content: '#down,#sound,#tip,#ring,#coach,#nudge,#hint,#fingers,#player,#dock,.stage>:not(.mac),.onmac{visibility:hidden!important}body{background:none!important}' });
  await p.evaluate(() => { document.documentElement.style.background = 'none'; });
  await p.waitForTimeout(300);
  const shot = await p.locator('#screen').screenshot({ omitBackground: true });
  p = await browser.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 2 });
  await p.goto(new URL('tools/share.html', site).href);
  await p.evaluate(async src => { mac.src = src; await mac.decode(); await document.fonts.ready; }, 'data:image/png;base64,' + shot.toString('base64'));
  await p.waitForTimeout(300);
  await p.screenshot({ path: out, type: 'jpeg', quality: 84 });
} finally { await browser.close(); }
