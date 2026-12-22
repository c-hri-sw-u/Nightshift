// Saves the README's first picture, the website's pretend Mac in the middle of a mix: node mac.js [the website's address].
// Needs playwright-core and Google Chrome. Takes about half a minute: it waits for the second song.
const path = require('path');
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright-core');
(async () => {
  const browser = await chromium.launch({ channel: 'chrome', args: ['--mute-audio', '--autoplay-policy=no-user-gesture-required'] });
  try {
    const p = await browser.newPage({ viewport: { width: 1308, height: 860 }, deviceScaleFactor: 2 });
    await p.goto(process.argv[2] || 'https://nightshift.gochris.work/');
    await p.click('#start'); await p.waitForTimeout(1500);
    await p.click('#skip'); await p.waitForTimeout(1500);
    await p.click('[data-front="Notes"]');
    // Both records on, the crossfader half way
    await p.waitForFunction(() => decks[1].has, null, { timeout: 90000 });
    await p.evaluate(() => { press.sync(decks[1]); press.play(decks[1]); });
    await p.waitForTimeout(4000);
    await p.mouse.move(654, 5);
    // Only what a Mac would show: no pointers from the tour
    await p.addStyleTag({ content: '#down,#sound,#tip,#ring,#coach,#nudge,#hint,#fingers,.dock span{display:none!important}body{background:none!important}.stage>:not(.mac),.onmac{visibility:hidden}' });
    await p.evaluate(() => { document.documentElement.style.background = 'none'; });
    await p.waitForTimeout(300);
    const clip = await p.locator('#screen').boundingBox();
    await p.screenshot({ path: path.join(__dirname, '..', 'mac.png'), clip, omitBackground: true });
  } finally { await browser.close(); }
})();
