// Makes DarkboxTests/Fixtures: synthetic pictures, and what the web version's engine.js makes of them.
// Usage: node make-fixtures.js <folder with engine.js and luts/>   (needs Playwright with Chromium)
const { chromium } = require('playwright');
const fs = require('fs');
const path = require('path');

const web = path.resolve(process.argv[2]);
const out = path.join(__dirname, '../DarkboxTests/Fixtures');

// Everything below runs in the browser.

/** Draws a made-up landscape. No photograph is used anywhere in the fixtures. */
function drawScene(width, height, evening) {
  const canvas = Object.assign(document.createElement('canvas'), { width, height });
  const c = canvas.getContext('2d');
  const sky = c.createLinearGradient(0, 0, 0, height * 0.62);
  for (const [at, colour] of evening ? [[0, '#27406e'], [0.6, '#c98a86'], [1, '#f6c98a']] : [[0, '#3f78b8'], [1, '#dfeaf0']]) {
    sky.addColorStop(at, colour);
  }
  c.fillStyle = sky;
  c.fillRect(0, 0, width, height);
  c.fillStyle = evening ? '#fff0cf' : '#ffffff';
  c.beginPath();
  c.arc(width * 0.7, height * 0.36, height * 0.07, 0, 7);
  c.fill();
  const hills = evening ? ['#8a7a94', '#5b5674', '#33364a'] : ['#9db3bd', '#6c8c7c', '#3f5f3c'];
  hills.forEach((colour, i) => {
    c.fillStyle = colour;
    c.beginPath();
    c.moveTo(0, height);
    for (let x = 0; x <= width; x += 4) {
      const wave = Math.sin(x / width * (5 + i * 2) + i * 2.1) * 0.06 + Math.sin(x / width * 17 + i) * 0.015;
      c.lineTo(x, height * (0.5 + i * 0.1 + wave));
    }
    c.lineTo(width, height);
    c.fill();
  });
  c.fillStyle = evening ? '#20283a' : '#4f86a0';
  c.fillRect(0, height * 0.82, width, height);
  c.fillStyle = '#8c8c8c';                                   // a neutral grey for the eyedropper
  c.fillRect(width * 0.08, height * 0.7, width * 0.09, height * 0.18);
  c.fillStyle = '#c23b2a';                                   // a red hut
  c.fillRect(width * 0.3, height * 0.66, width * 0.12, height * 0.14);
  c.fillStyle = '#141414';
  c.fillRect(width * 0.34, height * 0.71, width * 0.035, height * 0.09);
  return canvas;
}

/** The scene as a copy-stand picture of a colour negative: black holder, clear orange film edge, picture. */
function drawNegative(evening) {
  const canvas = Object.assign(document.createElement('canvas'), { width: 900, height: 600 });
  const c = canvas.getContext('2d');
  c.fillStyle = '#050505';
  c.fillRect(0, 0, 900, 600);
  const base = [0.86, 0.36, 0.17], gamma = [0.22, 0.5, 0.92];           // light through clear film; slope per layer
  const encode = v => 255 * (v <= 0.0031308 ? v * 12.92 : 1.055 * v ** (1 / 2.4) - 0.055);
  c.fillStyle = `rgb(${base.map(v => Math.round(encode(v)))})`;
  c.fillRect(28, 28, 844, 544);
  const picture = drawScene(810, 510, evening).getContext('2d').getImageData(0, 0, 810, 510);
  for (let i = 0; i < picture.data.length; i += 4) {
    for (let k = 0; k < 3; k++) {
      const light = 0.02 + (picture.data[i + k] / 255) ** 2.2;
      picture.data[i + k] = encode(base[k] * (light / 0.012) ** -gamma[k]);
    }
  }
  c.putImageData(picture, 45, 45);
  return canvas;
}

async function makeReferences() {
  const canvas = document.getElementById('canvas'), engine = NegEngine(canvas);
  const images = {}, numbers = {};
  const blob = url => fetch(url).then(r => r.blob());
  const neutral = () => ({ ev: 0, con: 0, warm: 0, tint: 0, sat: 0 });
  const frame = (loaded, more) => ({ ...loaded, rot: 0, flip: false, adj: neutral(), base: null, gray: null, ref: null, ...more });
  const solve = (f, stock, pool) => {
    f.stock = stock;
    engine.solve(f, pool);
    const { s, o, lo, hi, g } = f.sol;
    return { slope: s, offset: o, low: lo, high: hi, gamma: g };
  };
  const shoot = (name, f, time, width, height, whole = false, border = null) => {
    engine.draw(f, time, width, height, whole, border);
    images['web_' + name] = canvas.toDataURL('image/png');
  };

  images.neg1 = drawNegative(false).toDataURL('image/png');
  images.neg2 = drawNegative(true).toDataURL('image/png');
  images.photo = drawScene(1200, 800, false).toDataURL('image/png');

  // Negatives
  const a = frame(await engine.load(await blob(images.neg1))), b = frame(await engine.load(await blob(images.neg2)));
  numbers.neg = [a, b].map(f => ({ crop: f.crop, d0: f.d0, base: f.bc, score: f.negScore, warn: f.warn }));
  numbers.pool = engine.fit([a.stat, b.stat]).s;
  numbers.pooled = solve(a, 'roll', numbers.pool);
  numbers.single = solve(a, 'auto', null);
  numbers.gold = [solve(a, 'gold'), solve(b, 'gold')];
  for (const time of [0.51, 0.61, 0.8, 1]) shoot('neg_' + Math.round(time * 100), a, time, 300, 200);
  a.adj = { ev: 40, con: 30, warm: -50, tint: 20, sat: 25 };
  shoot('neg_adjusted', a, 1, 300, 200);
  a.adj = neutral();
  shoot('neg_whole', a, 1, 300, 200, true);
  a.rot = 1;
  shoot('neg_rot1', a, 1, 200, 300);
  Object.assign(a, { rot: 3, flip: true });
  shoot('neg_rot3flip', a, 1, 200, 300);
  Object.assign(a, { rot: 0, flip: false });

  // Borders
  const f135 = engine.border(a, '135', 'GOLD 200', 1, 'pix', 0.8);
  numbers.borderSize = engine.outSize(a, f135, 600);
  numbers.border = { win: f135.win, af: f135.af };
  shoot('neg_border', a, 1, ...numbers.borderSize, false, f135);
  const f120 = engine.border(a, '120', 'GOLD 200', 1, 'pix', 0.8);
  numbers.border120 = { win: f120.win, af: f120.af };

  // Film simulation
  const catalog = await fetch('luts/luts.json').then(r => r.json());
  const photo = frame(await engine.loadPhoto(await blob(images.photo)));
  for (const [name, film, paper, ev, time, size = 300] of [
    ['portra400', 'kodak_portra_400', 'kodak_portra_endura', 0.5, 1],
    ['portra400_neg', 'kodak_portra_400', 'kodak_portra_endura', 0.5, 0.51],
    ['vision500t_2383', 'kodak_vision3_500t', 'kodak_2383', -0.7, 1],
    ['velvia', 'fujifilm_velvia_100', null, 0, 1],
    ['grain', 'kodak_portra_800_push2', 'kodak_portra_endura', 0, 1, 600],     // large enough to show the grain
  ]) {
    const { base = null, grain, halo } = catalog.films.find(f => f.id === film);
    photo.sim = {
      ev, n: catalog.n, gain: catalog.gain, base, grain, halo,
      lp: await engine.lutTex(`luts/${film}__${paper || 'scan'}.png`),
      ln: paper ? await engine.lutTex(`luts/${film}__neg.png`) : null,
    };
    shoot('sim_' + name, photo, time, size, size * 2 / 3);
  }
  return { images, numbers };
}

(async () => {
  const browser = await chromium.launch({ args: ['--use-gl=angle', '--use-angle=swiftshader', '--enable-unsafe-swiftshader', '--ignore-gpu-blocklist'] });
  const page = await browser.newPage();
  const start = `<canvas id="canvas"></canvas><script src="engine.js"></script><script>${drawScene}${drawNegative}${makeReferences}</script>`;
  await page.route('http://fixtures.test/**', route => {
    const file = new URL(route.request().url()).pathname.slice(1);
    return file ? route.fulfill({ path: path.join(web, file) }) : route.fulfill({ contentType: 'text/html', body: start });
  });
  await page.goto('http://fixtures.test/');
  const { images, numbers } = await page.evaluate('makeReferences()');
  for (const [name, url] of Object.entries(images)) {
    fs.writeFileSync(path.join(out, name + '.png'), Buffer.from(url.split(',')[1], 'base64'));
  }
  fs.writeFileSync(path.join(out, 'web.json'), JSON.stringify(numbers, null, 1));
  await browser.close();
})().catch(error => {
  console.error(error);
  process.exit(1);
});
