// Renders the simple install poster: node store/social/render-install.js
const path = require('path');
const { chromium } = require('playwright');
(async () => {
  const b = await chromium.launch();
  for (const f of ['portrait', 'square']) {
    const p = await b.newPage({ viewport: { width: 540, height: f === 'square' ? 540 : 675 }, deviceScaleFactor: 2 });
    for (const lang of ['en', 'ur']) {
      await p.goto(`file://${__dirname}/install.html?lang=${lang}&f=${f}`);
      await p.waitForSelector('body[data-ready="1"]');
      await p.screenshot({ path: path.join(__dirname, f, `install-${lang}.png`) });
    }
  }
  await b.close();
})();
