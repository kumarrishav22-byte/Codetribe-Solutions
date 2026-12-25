// Renders the three app icons from design/icon.svg. Needs Playwright: node scripts/render_icon.js
const fs = require('fs'), path = require('path'), { chromium } = require('playwright');
const root = path.join(__dirname, '..'), out = path.join(root, 'Marginalia/Resources/Assets.xcassets/AppIcon.appiconset');
const svg = fs.readFileSync(path.join(root, 'design/icon.svg'), 'utf8');
const ground = /<rect id="ground"[^>]*>/;
const variants = {
  'icon-light.png': svg,
  // iOS supplies the dark and tinted backgrounds, so those two are transparent.
  'icon-dark.png': svg.replace(ground, '').replace('#22242B', '#ECE7DB').replace('#1F6157', '#86C9BA'),
  'icon-tinted.png': svg.replace(ground, '').replace('#22242B', '#A8A8A8').replace('#1F6157', '#FFFFFF'),
};
(async () => {
  const browser = await chromium.launch(), page = await browser.newPage({ viewport: { width: 1024, height: 1024 } });
  for (const [name, source] of Object.entries(variants)) {
    await page.setContent(`<style>body{margin:0;background:transparent}svg{display:block}</style>${source}`);
    await page.screenshot({ path: path.join(out, name), omitBackground: name !== 'icon-light.png' });
  }
  await browser.close();
})();
