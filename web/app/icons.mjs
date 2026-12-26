// Renders icon.svg to the PNG sizes phones ask for. Run after changing the icon: node web/app/icons.mjs (needs Playwright).
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
const { chromium } = createRequire(import.meta.url)('playwright'), dir = new URL('.', import.meta.url).pathname, svg = readFileSync(dir + 'icon.svg', 'utf8');
const b = await chromium.launch(), p = await b.newPage();
for (const [name, size, scale] of [['apple-touch-icon', 180, 1], ['icon-192', 192, 1], ['icon-512', 512, 1], ['icon-maskable-512', 512, .8]]) {
  await p.setViewportSize({ width: size, height: size });
  await p.setContent(`<style>body{margin:0;background:#FFC800}svg{display:block;width:${size}px;height:${size}px;transform:scale(${scale})}</style>${svg}`);
  await p.screenshot({ path: `${dir}${name}.png` });
}
await b.close();
