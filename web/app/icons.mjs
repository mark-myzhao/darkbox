// Makes the web icons from the icon of the iOS app. Run after changing it: node web/app/icons.mjs (needs Playwright).
// Chrome notices a new icon only by its name, so give the files new names for a new picture.
import { createRequire } from 'node:module';
import { readFileSync } from 'node:fs';
const { chromium } = createRequire(import.meta.url)('playwright'), dir = new URL('.', import.meta.url).pathname;
const picture = readFileSync(dir + '../../ios/Darkbox/Assets.xcassets/AppIcon.appiconset/icon.png', 'base64');
const browser = await chromium.launch(), page = await browser.newPage();

// The lens fills the middle 94 percent of the picture.
for (const [name, size, style] of [
  ['lens-tab', 64, 'clip-path: circle(28.2%); scale: 1.77'],   // only the glass and its orange ring, to be clear in a tab
  ['lens-touch', 180, ''],                                    // iOS rounds the corners itself
  ['lens-192', 192, 'border-radius: 22%'],
  ['lens-512', 512, 'border-radius: 22%'],
  // Android may cut off all but the middle 80 percent, so the lens is smaller and the leather fades out.
  ['lens-maskable-512', 512, 'scale: .85; mask: radial-gradient(closest-side, #000 95%, transparent)'],
]) {
  await page.setViewportSize({ width: size, height: size });
  await page.setContent(`<style>body { margin: 0; ${name.includes('maskable') ? 'background: #1D1A17;' : ''} } img { display: block; width: 100vw; ${style} }</style><img src="data:image/png;base64,${picture}">`);
  await page.evaluate(() => document.images[0].decode());
  await page.screenshot({ path: `${dir}${name}.png`, omitBackground: true });
}
await browser.close();
