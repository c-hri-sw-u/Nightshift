// Saves the README's pictures: node make.js <the website branch's website folder>. Needs playwright-core and Google Chrome.
const fs = require('fs'), path = require('path');
const { chromium } = require(process.env.PLAYWRIGHT || 'playwright-core');
(async () => {
  const site = 'file://' + path.resolve(process.argv[2]), page = path.join(__dirname, '.page.html');
  fs.writeFileSync(page, fs.readFileSync(path.join(__dirname, 'pictures.html'), 'utf8').replaceAll('SITE', site));
  const browser = await chromium.launch({ channel: 'chrome' });
  try {
    const p = await browser.newPage({ viewport: { width: 1280, height: 3200 }, deviceScaleFactor: 2 });
    await p.goto('file://' + page); await p.evaluate(() => document.fonts.ready);
    for (const [id, name] of [['name-dark', 'name-dark'], ['name-light', 'name-light'], ['console', 'console'], ['how', 'how-it-works'], ['how-phone', 'how-it-works-phone'], ['time', 'timeline'], ['time-phone', 'timeline-phone']])
      await p.locator('#' + id).screenshot({ path: path.join(__dirname, '..', name + '.png'), omitBackground: true });
  } finally { await browser.close(); fs.unlinkSync(page); }
})();
